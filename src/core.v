// TechCan RV32I core: multicycle, one register-file read port, one 32-bit ALU adder,
// 1-bit-per-clock shifter. Memory latency (QSPI) dominates, so the core stays small.
// Fetch -> read rs1 -> read rs2 -> execute -> (memory | shift) -> fetch.
// ECALL / EBREAK / illegal opcodes halt. CSR reads: cycle (0xC00 / 0xB00), anything else reads 0.
`default_nettype none
module tcr_core (
    input  wire        clk,
    input  wire        rst_n,
    output wire        mreq,
    output wire        mfetch,
    output wire        mseq,
    output wire        mwe,
    output wire [31:0] maddr,
    output wire [1:0]  msize,
    output wire [31:0] mwdata,
    input  wire        mdone,
    input  wire [31:0] mrdata,      // little-endian, right aligned
    output wire        halted,
    output wire        retire       // one-clock pulse when an instruction completes
);
    localparam F = 3'd0, R1 = 3'd1, R2 = 3'd2, EX = 3'd3, MEM = 3'd4, SH = 3'd5, HALT = 3'd6, MD = 3'd7;

    reg [2:0]  st;
    reg [31:0] pc, ir, a, b, cycle;
    reg        seq;
    wire [1023:0] rf;       // x0..x31 flat; x1..x31 are 32-bit registers with reset
    reg [32:0] hi;          // M unit: upper product / remainder
    reg [5:0]  mcnt;
    reg        qneg, rneg;

    wire [6:0] op  = ir[6:0];
    wire [4:0] rd  = ir[11:7];
    wire [2:0] f3  = ir[14:12];
    wire [4:0] rs1 = ir[19:15];
    wire [4:0] rs2 = ir[24:20];

    wire [31:0] imm_i = {{20{ir[31]}}, ir[31:20]};
    wire [31:0] imm_s = {{20{ir[31]}}, ir[31:25], ir[11:7]};
    wire [31:0] imm_b = {{19{ir[31]}}, ir[31], ir[7], ir[30:25], ir[11:8], 1'b0};
    wire [31:0] imm_u = {ir[31:12], 12'd0};
    wire [31:0] imm_j = {{11{ir[31]}}, ir[31], ir[19:12], ir[20], ir[30:21], 1'b0};

    wire is_lui = op == 7'b0110111, is_auipc = op == 7'b0010111, is_jal = op == 7'b1101111,
         is_jalr = op == 7'b1100111, is_br = op == 7'b1100011, is_ld = op == 7'b0000011,
         is_st = op == 7'b0100011, is_opi = op == 7'b0010011, is_op = op == 7'b0110011,
         is_fence = op == 7'b0001111, is_sys = op == 7'b1110011;

    // register file read (single port: rs1 in R1, rs2 in R2)
    wire [4:0]  raddr = (st == R1) ? rs1 : rs2;
    wire [31:0] rdat  = rf[raddr*32 +: 32];

    // ALU: one adder for add/sub/compare/address
    wire        use_imm = is_opi | is_ld | is_st | is_jalr;
    wire [31:0] imm_ls  = is_st ? imm_s : imm_i;
    wire [31:0] op2     = use_imm ? imm_ls : b;
    wire        sub     = is_br | (is_op & ir[30] & f3 == 3'd0) | ((is_op | is_opi) & (f3 == 3'd2 | f3 == 3'd3));
    wire [32:0] sum     = {1'b0, a} + {1'b0, sub ? ~op2 : op2} + {32'd0, sub};
    wire        eq      = (a == op2);
    wire        ltu     = ~sum[32];
    wire        lt      = (a[31] == op2[31]) ? sum[31] : a[31];
    reg  [31:0] alu;
    always @(*) begin
        case (f3)
        3'd0: alu = sum[31:0];
        3'd2: alu = {31'd0, lt};
        3'd3: alu = {31'd0, ltu};
        3'd4: alu = a ^ op2;
        3'd6: alu = a | op2;
        3'd7: alu = a & op2;
        default: alu = sum[31:0];
        endcase
    end
    reg taken;
    always @(*) begin
        case (f3)
        3'd0: taken = eq;
        3'd1: taken = ~eq;
        3'd4: taken = lt;
        3'd5: taken = ~lt;
        3'd6: taken = ltu;
        3'd7: taken = ~ltu;
        default: taken = 1'b0;
        endcase
    end
    wire br_ok = ~(f3 == 3'd2 | f3 == 3'd3);

    wire [31:0] pc4    = {pc[31:2] + 30'd1, pc[1:0]};
    wire [31:0] pc_imm = pc + (is_jal ? imm_j : is_br ? imm_b : imm_u);
    wire        shift  = (is_op | is_opi) & (f3 == 3'd1 | f3 == 3'd5);
    wire        ld_ok  = (f3 != 3'd3) & (f3 != 3'd6) & (f3 != 3'd7);
    wire        legal  = is_lui | is_auipc | is_jal | (is_jalr & f3 == 3'd0) | (is_br & br_ok) | (is_ld & ld_ok) |
                         (is_st & f3[2:1] == 2'b00 | is_st & f3 == 3'd2) | is_opi | is_op | is_fence | (is_sys & f3 != 3'd0);
    wire [11:0] csr    = ir[31:20];
    wire        is_m   = is_op & (ir[31:25] == 7'b0000001);

    // ---- M unit: one 34-bit adder, 1 bit per clock ----
    // MUL*: {hi, b} shift right, add a (sign-extended for MULH/MULHSU) when b[0]; MULH subtracts on the last step.
    // DIV*: |rs1| -> b, |rs2| -> a, 32 restoring steps of {hi, b} << 1, then fix signs.
    wire        m_div  = f3[2];
    wire        m_as   = (f3 == 3'd1) | (f3 == 3'd2);
    wire        d_sgn  = ~f3[0];
    wire [32:0] d_r    = {hi[31:0], b[31]};
    reg  [33:0] md_x, md_y;
    reg         md_sub;
    always @(*) begin
        md_x = 34'd0; md_y = {2'b00, a}; md_sub = 1'b1;
        if (!m_div) begin
            md_x = {hi[32], hi};
            md_y = b[0] ? {{2{m_as & a[31]}}, a} : 34'd0;
            md_sub = b[0] & (f3 == 3'd1) & (mcnt == 6'd31);
        end else if (mcnt >= 6'd2 && mcnt <= 6'd33) begin
            md_x = {1'b0, d_r};
        end else if (mcnt == 6'd34) begin
            md_y = {2'b00, f3[1] ? hi[31:0] : b};
        end
    end
    wire [33:0] md_s   = md_x + (md_sub ? ~md_y : md_y) + {33'd0, md_sub};
    wire        m_last = m_div ? (mcnt == 6'd34) : (mcnt == 6'd32);
    wire [31:0] m_res  = m_div ? (((f3[1] ? rneg : qneg)) ? md_s[31:0] : (f3[1] ? hi[31:0] : b))
                               : ((f3 == 3'd0) ? b : hi[31:0]);

    // writeback
    reg         wen;
    reg  [31:0] wval;
    reg  [2:0]  nst;
    reg  [31:0] npc;
    reg         nseq;
    always @(*) begin
        wen = 1'b0; wval = alu; nst = st; npc = pc4; nseq = 1'b1;
        case (st)
        EX: begin
            nst = F;
            if (!legal) nst = HALT;
            else if (is_lui)   begin wen = 1'b1; wval = imm_u; end
            else if (is_auipc) begin wen = 1'b1; wval = pc_imm; end
            else if (is_jal)   begin wen = 1'b1; wval = pc4; npc = pc_imm; nseq = 1'b0; end
            else if (is_jalr)  begin wen = 1'b1; wval = pc4; npc = {sum[31:1], 1'b0}; nseq = 1'b0; end
            else if (is_br)    begin if (taken) begin npc = pc_imm; nseq = 1'b0; end end
            else if (is_ld | is_st) nst = MEM;
            else if (is_m)     nst = MD;
            else if (shift)    nst = SH;
            else if (is_op | is_opi) wen = 1'b1;
            else if (is_sys)   begin wen = 1'b1; wval = (csr == 12'hC00 || csr == 12'hB00) ? cycle : 32'd0; end
        end
        MEM: if (mdone) begin
            nst = F; wen = is_ld;
            case (f3)
            3'd0: wval = {{24{mrdata[7]}}, mrdata[7:0]};
            3'd1: wval = {{16{mrdata[15]}}, mrdata[15:0]};
            default: wval = mrdata;
            endcase
        end
        SH: if (b[4:0] == 5'd0) begin nst = F; wen = 1'b1; wval = a; end
        MD: if (m_last) begin nst = F; wen = 1'b1; wval = m_res; end
        default: ;
        endcase
    end

    assign mreq   = (st == F) | (st == MEM);
    assign mfetch = (st == F);
    assign mseq   = seq;
    assign mwe    = (st == MEM) & is_st;
    assign maddr  = (st == F) ? pc : a;
    assign msize  = (st == F) ? 2'd2 : f3[1:0];
    assign mwdata = b;
    assign halted = (st == HALT);
    assign retire = ((st == EX) & (nst == F)) | ((st == MEM) & mdone) | ((st == SH) & (nst == F)) | ((st == MD) & m_last);

    assign rf[31:0] = 32'd0;
    genvar gi;
    generate for (gi = 1; gi < 32; gi = gi + 1) begin : regs
        reg [31:0] q;
        always @(posedge clk or negedge rst_n)
            if (!rst_n) q <= 32'd0;
            else if (wen && rd == gi) q <= wval;
        assign rf[gi*32 +: 32] = q;
    end endgenerate

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= F; pc <= 32'd0; ir <= 32'd0; a <= 32'd0; b <= 32'd0; seq <= 1'b0; cycle <= 32'd0;
            hi <= 33'd0; mcnt <= 6'd0; qneg <= 1'b0; rneg <= 1'b0;
        end else begin
            cycle <= cycle + 32'd1;
            case (st)
            F:  if (mdone) begin ir <= mrdata; st <= R1; end
            R1: begin a <= rdat; st <= R2; end
            R2: begin b <= rdat; st <= EX; end
            EX: begin
                st <= nst;
                if (nst == F) begin pc <= npc; seq <= nseq & (npc[9:0] != 10'd0); end
                if (is_ld | is_st) a <= sum[31:0];                 // effective address
                if (shift & ~is_m) b <= {27'd0, is_opi ? ir[24:20] : b[4:0]};
                hi <= 33'd0; mcnt <= 6'd0;
            end
            MEM: if (mdone) begin st <= F; pc <= pc4; seq <= (pc4[9:0] != 10'd0); end
            SH: begin
                if (b[4:0] == 5'd0) begin st <= F; pc <= pc4; seq <= (pc4[9:0] != 10'd0); end
                else begin
                    b <= b - 32'd1;
                    if (f3 == 3'd1) a <= {a[30:0], 1'b0};
                    else a <= {ir[30] & a[31], a[31:1]};
                end
            end
            MD: begin
                mcnt <= mcnt + 6'd1;
                if (m_last) begin st <= F; pc <= pc4; seq <= (pc4[9:0] != 10'd0); end
                else if (!m_div) begin
                    hi <= md_s[33:1]; b <= {md_s[0], b[31:1]};
                end else if (mcnt == 6'd0) begin
                    b <= (d_sgn & a[31]) ? md_s[31:0] : a;          // |dividend|
                    a <= b;
                    qneg <= d_sgn & (a[31] ^ b[31]) & (b != 32'd0);
                    rneg <= d_sgn & a[31];
                end else if (mcnt == 6'd1) begin
                    if (d_sgn & a[31]) a <= md_s[31:0];             // |divisor|
                end else begin
                    if (!md_s[33]) begin hi <= md_s[32:0]; b <= {b[30:0], 1'b1}; end
                    else begin hi <= d_r; b <= {b[30:0], 1'b0}; end
                end
            end
            default: ;
            endcase
        end
    end
endmodule
