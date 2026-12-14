// QSPI bus master for the Tiny Tapeout QSPI Pmod (W25Q128JV flash on CS0, APS6404L PSRAM on CS1/CS2).
// Everything stays in SPI command mode: cmd 8 clocks on SD0, then quad address (6 clocks),
// reads: 0xEB + 6 wait clocks (flash: 2 mode + 4 dummy, PSRAM: 6 wait), writes: 0x38 (PSRAM only).
// SCK = clk/2. Bytes go out / come in address order, high nibble first.
// Instruction fetches leave CS low afterwards; a following sequential fetch just clocks 8 more nibbles.
// Boot: volatile SR write enable (0x50) then SR2 = 0x02 (QE) to the flash, no flash wear.
`default_nettype none
module tcr_qspi (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire        fetch,     // instruction fetch (keeps CS low afterwards)
    input  wire        seq,       // this fetch follows the previous one (pc + 4)
    input  wire        we,
    input  wire [1:0]  sel,       // 0 flash, 1 RAM A, 2 RAM B
    input  wire [23:0] addr,
    input  wire [1:0]  size,      // 0 byte, 1 half, 2 word
    input  wire [31:0] wdata,
    output reg         done,
    output wire [31:0] rdata,     // little-endian, right aligned (not extended)
    output reg         sck,
    output reg  [2:0]  cs_n,
    output reg  [3:0]  sd_out,
    output reg  [3:0]  sd_oe,
    input  wire [3:0]  sd_in
);
    localparam S_BOOT = 3'd0, S_IDLE = 3'd1, S_STREAM = 3'd2, S_DESEL = 3'd3,
               S_CMD = 3'd4, S_ADDR = 3'd5, S_DUMMY = 3'd6, S_DATA = 3'd7;

    reg [2:0]  state;
    reg        ph;          // 0: SCK low half, 1: SCK high half
    reg [4:0]  cnt;         // SCK cycles left in this phase
    reg [31:0] sr;
    reg        rd_n;        // current transfer is a write
    reg [1:0]  boot;        // 0,1: boot frames still to send; 2: done
    reg        last_fetch;

    wire [3:0] nibs = (size == 2'd0) ? 4'd2 : (size == 2'd1) ? 4'd4 : 4'd8;
    wire [31:0] wfmt = (size == 2'd0) ? {wdata[7:0], 24'd0} :
                       (size == 2'd1) ? {wdata[7:0], wdata[15:8], 16'd0} :
                                        {wdata[7:0], wdata[15:8], wdata[23:16], wdata[31:24]};
    assign rdata = (size == 2'd0) ? {24'd0, sr[7:0]} :
                   (size == 2'd1) ? {16'd0, sr[7:0], sr[15:8]} :
                                    {sr[7:0], sr[15:8], sr[23:16], sr[31:24]};

    wire [2:0] cs_sel = (sel == 2'd0) ? 3'b110 : (sel == 2'd1) ? 3'b101 : 3'b011;
    wire edge_fall = ph;    // this clock edge ends an SCK high half

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_BOOT; ph <= 1'b0; cnt <= 5'd0; sr <= 32'd0; rd_n <= 1'b0;
            boot <= 2'd0; last_fetch <= 1'b0; done <= 1'b0;
            sck <= 1'b0; cs_n <= 3'b111; sd_out <= 4'b1111; sd_oe <= 4'b0000;
        end else begin
            done <= 1'b0;
            case (state)
            S_BOOT: begin       // first frame: 0x50 (volatile SR write enable)
                cs_n <= 3'b110; sr <= {8'h50, 24'd0}; cnt <= 5'd8; ph <= 1'b0;
                sd_out <= 4'b1100; sd_oe <= 4'b1101; // 0x50 msb = 0
                state <= S_CMD;
            end
            S_IDLE: begin
                sck <= 1'b0; sd_oe <= 4'b0000;
                if (boot == 2'd1) begin         // second boot frame: 0x31 0x02 (SR2.QE = 1)
                    cs_n <= 3'b110; sr <= {16'h3102, 16'd0}; cnt <= 5'd16; ph <= 1'b0;
                    sd_out <= 4'b1100; sd_oe <= 4'b1101; // 0x31 msb = 0
                    state <= S_CMD;
                end else if (req && !done) begin
                    if (we && sel == 2'd0) begin
                        done <= 1'b1;           // stores to flash are dropped
                    end else begin
                        cs_n <= cs_sel; rd_n <= we; last_fetch <= fetch;
                        sr <= {(we ? 8'h38 : 8'hEB), addr}; cnt <= 5'd8; ph <= 1'b0;
                        sd_out <= {2'b11, 1'b0, ~we}; sd_oe <= 4'b1101; // msb of 0xEB = 1, of 0x38 = 0
                        state <= S_CMD;
                    end
                end
            end
            S_STREAM: begin     // CS low, SCK parked low, flash/PSRAM waits for more clocks
                if (req && !done) begin
                    if (fetch && seq) begin
                        cnt <= 5'd8; ph <= 1'b0; sd_oe <= 4'b0000; rd_n <= 1'b0;
                        state <= S_DATA;
                    end else begin
                        cs_n <= 3'b111; cnt <= 5'd1; state <= S_DESEL;
                    end
                end
            end
            S_DESEL: begin      // CS high for two clocks (PSRAM tCPH)
                cs_n <= 3'b111; sd_oe <= 4'b0000;
                if (cnt == 5'd0) state <= S_IDLE;
                cnt <= cnt - 5'd1;
            end
            default: begin      // shifting states: CMD, ADDR, DUMMY, DATA
                ph <= ~ph;
                sck <= ~ph;
                if (edge_fall) begin
                    cnt <= cnt - 5'd1;
                    case (state)
                    S_CMD: begin
                        if (cnt == 5'd1) begin
                            if (boot != 2'd2) begin
                                boot <= boot + 2'd1;
                                cs_n <= 3'b111; cnt <= 5'd1; state <= S_DESEL;
                            end else begin
                                sd_out <= sr[30:27]; sd_oe <= 4'b1111;
                                sr <= {sr[26:0], 5'd0}; cnt <= 5'd6; state <= S_ADDR;
                            end
                        end else begin
                            sd_out <= {2'b11, 1'b0, sr[30]}; sr <= {sr[30:0], 1'b0};
                        end
                    end
                    S_ADDR: begin
                        if (cnt == 5'd1) begin
                            if (rd_n) begin
                                sr <= {wfmt[27:0], 4'd0}; sd_out <= wfmt[31:28];
                                cnt <= {1'b0, nibs}; state <= S_DATA;
                            end else begin
                                sd_out <= 4'b1111; cnt <= 5'd6; state <= S_DUMMY;
                            end
                        end else begin
                            sd_out <= sr[31:28]; sr <= {sr[27:0], 4'd0};
                        end
                    end
                    S_DUMMY: begin      // mode bits 0xFF on the first 2 clocks, then hands off the bus
                        if (cnt == 5'd5) sd_oe <= 4'b0000;
                        if (cnt == 5'd1) begin
                            cnt <= {1'b0, last_fetch ? 4'd8 : nibs}; state <= S_DATA;
                        end
                    end
                    S_DATA: begin
                        if (rd_n) begin
                            sd_out <= sr[31:28]; sr <= {sr[27:0], 4'd0};
                        end else begin
                            sr <= {sr[27:0], sd_in};
                        end
                        if (cnt == 5'd1) begin
                            done <= 1'b1; sd_oe <= 4'b0000;
                            if (last_fetch && !rd_n) state <= S_STREAM;
                            else begin cs_n <= 3'b111; cnt <= 5'd1; state <= S_DESEL; end
                        end
                    end
                    default: ;
                    endcase
                end
            end
            endcase
        end
    end
endmodule
