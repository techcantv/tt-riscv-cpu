// Tiny Tapeout cocotb testbench: chip + QSPI Pmod models (flash + 2 PSRAM), program from +prog=<hex>.
`default_nettype none
`timescale 1ns / 1ps
module tb ();
    initial begin
        $dumpfile("tb.vcd");
        $dumpvars(0, tb);
        #1;
    end
    reg clk, rst_n, ena;
    reg  [7:0] ui_in;
    wire [7:0] uo_out, uio_out, uio_oe;
    tri1 [7:0] uio;
    genvar g;
    generate for (g = 0; g < 8; g = g + 1) begin : pads
        assign uio[g] = uio_oe[g] ? uio_out[g] : 1'bz;
    end endgenerate
    tt_um_techcan_rv32i user_project (
        .ui_in(ui_in), .uo_out(uo_out), .uio_in(uio), .uio_out(uio_out), .uio_oe(uio_oe),
        .ena(ena), .clk(clk), .rst_n(rst_n));
    qspi_mem_model #(.IS_FLASH(1), .NAME("flash")) flash (.sck(uio[3]), .cs_n(uio[0]), .sd({uio[5], uio[4], uio[2], uio[1]}));
    qspi_mem_model #(.IS_FLASH(0), .NAME("ramA"))  ramA  (.sck(uio[3]), .cs_n(uio[6]), .sd({uio[5], uio[4], uio[2], uio[1]}));
    qspi_mem_model #(.IS_FLASH(0), .NAME("ramB"))  ramB  (.sck(uio[3]), .cs_n(uio[7]), .sd({uio[5], uio[4], uio[2], uio[1]}));
    reg [1023:0] prog;
    initial if ($value$plusargs("prog=%s", prog)) $readmemh(prog, flash.mem);
endmodule
