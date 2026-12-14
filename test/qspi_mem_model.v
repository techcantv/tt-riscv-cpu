// Behavioural model of the QSPI Pmod chips: W25Q128JV flash (IS_FLASH=1) or APS6404L PSRAM.
// SPI-mode commands only: 0xEB quad read (6 addr clocks + 6 wait clocks), 0x38 quad write (PSRAM),
// 0x50 + 0x31 volatile SR2 write (flash; quad commands error out until QE is set).
// Samples on SCK rising edges, drives on falling edges. 1 MB array (address wraps).
`timescale 1ns/1ps
module qspi_mem_model #(parameter IS_FLASH = 0, parameter NAME = "mem") (
    input  wire       sck,
    input  wire       cs_n,
    inout  wire [3:0] sd
);
    reg [7:0]  mem [0:(1<<20)-1];
    reg [3:0]  dout;
    reg        doe;
    assign sd = doe ? dout : 4'bzzzz;

    integer    cnt;
    reg [7:0]  cmd;
    reg [23:0] addr;
    reg [3:0]  nib_hi;
    reg        phase_hi;
    reg        qe, vwe;
    reg [2:0]  mode;           // 0 cmd, 1 addr, 2 wait, 3 read data, 4 write data, 5 sr2 data, 6 ignore
    integer    errors;
    integer    i;

    initial begin
        doe = 0; dout = 0; qe = IS_FLASH ? 0 : 1; vwe = 0; errors = 0; mode = 0; cnt = 0;
        for (i = 0; i < (1<<20); i = i + 1) mem[i] = 8'h00;
    end

    always @(posedge cs_n) begin doe <= 0; mode <= 0; cnt <= 0; end
    always @(negedge cs_n) begin doe <= 0; mode <= 0; cnt <= 0; cmd <= 0; end

    always @(posedge sck) if (!cs_n) begin
        case (mode)
        0: begin
            cmd = {cmd[6:0], sd[0]};
            cnt = cnt + 1;
            if (cnt == 8) begin
                cnt = 0;
                case (cmd)
                8'hEB: begin mode = 1; if (!qe) begin errors = errors + 1; $display("[%s] ERROR quad read with QE=0", NAME); end end
                8'h38: begin mode = 1; if (IS_FLASH) begin errors = errors + 1; $display("[%s] ERROR write to flash", NAME); end end
                8'h50: begin mode = 6; vwe = 1; end
                8'h31: begin mode = 5; end
                default: begin mode = 6; errors = errors + 1; $display("[%s] ERROR unknown command %02x", NAME, cmd); end
                endcase
            end
        end
        1: begin
            addr = {addr[19:0], sd};
            cnt = cnt + 1;
            if (cnt == 6) begin cnt = 0; mode = (cmd == 8'h38) ? 4 : 2; phase_hi = 1; end
        end
        2: begin
            cnt = cnt + 1;
            if (cnt <= 2 && IS_FLASH && sd !== 4'hF) $display("[%s] note: mode bits %h", NAME, sd);
            if (cnt == 6) begin cnt = 0; mode = 3; end
        end
        4: begin
            if (phase_hi) nib_hi = sd;
            else begin mem[addr[19:0]] = {nib_hi, sd}; addr = addr + 1; end
            phase_hi = ~phase_hi;
        end
        5: begin
            cnt = cnt + 1;
            nib_hi = {nib_hi[2:0], sd[0]};
            cmd = {cmd[6:0], sd[0]};
            if (cnt == 8) begin
                if (vwe) qe = cmd[1]; else begin errors = errors + 1; $display("[%s] ERROR SR2 write without 0x50", NAME); end
                vwe = 0; mode = 6;
            end
        end
        default: ;
        endcase
    end

    always @(negedge sck) if (!cs_n && mode == 3) begin
        doe <= 1;
        if (phase_hi) dout <= mem[addr[19:0]][7:4];
        else begin dout <= mem[addr[19:0]][3:0]; addr = addr + 1; end
        phase_hi = ~phase_hi;
    end
endmodule
