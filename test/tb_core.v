// Stand-alone testbench: chip + flash + 2 PSRAM + UART monitor. Plain iverilog (fast, used by run_tests.py).
// +prog=<hex> flash image, +uartdiv=N, +sig=<file> (RAM A 0x10000.. dump at halt), +trace=<file> (RTL only),
// +maxcyc=N, +vcd=<file>
`timescale 1ns/1ps
`default_nettype none
module tb_core;
    reg clk = 0, rst_n = 0;
    always #10 clk = ~clk;                 // 50 MHz
    reg  [7:0] ui_in = 8'h5A;
    wire [7:0] uo_out, uio_out, uio_oe;
    tri1 [7:0] uio;
    genvar g;
    generate for (g = 0; g < 8; g = g + 1) begin : pads
        assign uio[g] = uio_oe[g] ? uio_out[g] : 1'bz;
    end endgenerate

    tt_um_techcan_rv32i dut (.ui_in(ui_in), .uo_out(uo_out), .uio_in(uio), .uio_out(uio_out), .uio_oe(uio_oe),
                             .ena(1'b1), .clk(clk), .rst_n(rst_n));

    qspi_mem_model #(.IS_FLASH(1), .NAME("flash")) flash (.sck(uio[3]), .cs_n(uio[0]), .sd({uio[5], uio[4], uio[2], uio[1]}));
    qspi_mem_model #(.IS_FLASH(0), .NAME("ramA"))  ramA  (.sck(uio[3]), .cs_n(uio[6]), .sd({uio[5], uio[4], uio[2], uio[1]}));
    qspi_mem_model #(.IS_FLASH(0), .NAME("ramB"))  ramB  (.sck(uio[3]), .cs_n(uio[7]), .sd({uio[5], uio[4], uio[2], uio[1]}));

    integer maxcyc, cyc, tf, n_ret, contention, vevery, vwin, vraw;
    // UART monitor on uo[4]
    integer div, k, uf, ul;
    reg [7:0] ch;
    initial begin
        if (!$value$plusargs("uartdiv=%d", div)) div = 433;
        uf = $fopen("uart.out", "w");
        ul = $fopen("uart_log.txt", "w");
        forever begin
            @(negedge uo_out[4]);
            repeat ((div + 1) + (div + 1) / 2) @(posedge clk);
            for (k = 0; k < 8; k = k + 1) begin ch[k] = uo_out[4]; repeat (div + 1) @(posedge clk); end
            $write("%c", ch); $fwrite(uf, "%c", ch); $fflush(uf);
            if (ul) $fwrite(ul, "%0d %0d\n", cyc, ch);
        end
    end

    reg [1023:0] prog, sigf, tracef, vcdf;
    initial begin
        if (!$value$plusargs("prog=%s", prog)) prog = "prog.hex";
        if (!$value$plusargs("maxcyc=%d", maxcyc)) maxcyc = 2000000;
        $readmemh(prog, flash.mem);
        tf = 0;
        if ($value$plusargs("trace=%s", tracef)) tf = $fopen(tracef, "w");
        if ($value$plusargs("vcd=%s", vcdf)) begin
            $dumpfile(vcdf); $dumpvars(0, dut);
            if ($value$plusargs("vcdevery=%d", vevery)) begin
                if (!$value$plusargs("vcdwin=%d", vwin)) vwin = 64;
                if (!$value$plusargs("vcdraw=%d", vraw)) vraw = 0;
                if (vraw == 0) $dumpoff;
                fork
                    begin
                    if (vraw > 0) begin repeat (vraw + 5) @(posedge clk); $dumpoff; end
                    forever begin
                        repeat (vevery - vwin) @(posedge clk);
                        $dumpon; repeat (vwin) @(posedge clk); $dumpoff;
                    end
                    end
                join_none
            end
        end
        repeat (5) @(posedge clk);
        rst_n = 1;
        cyc = 0; n_ret = 0; contention = 0;
        while (!uo_out[7] && cyc < maxcyc) begin @(posedge clk); cyc = cyc + 1; end
        repeat (2000 + 12 * (div + 1)) @(posedge clk);
        $display("\n[tb] %s after %0d cycles, %0d retired, model errors %0d/%0d/%0d, contention %0d",
                 uo_out[7] ? "HALTED" : "TIMEOUT", cyc, n_ret, flash.errors, ramA.errors, ramB.errors, contention);
        if ($value$plusargs("sig=%s", sigf)) $writememh(sigf, ramA.mem, 20'h10000, 20'h101FF);
        $finish;
    end

    // bus contention check: chip drives a data line while a memory drives it
    always @(posedge clk) if (rst_n) begin
        if ((flash.doe | ramA.doe | ramB.doe) && (uio_oe[1] | uio_oe[2] | uio_oe[4] | uio_oe[5])) contention = contention + 1;
    end

`ifndef GL_TEST
    always @(posedge clk) if (dut.core.retire) begin
        n_ret = n_ret + 1;
        if (tf) $fwrite(tf, "%08x %0d %08x %08x\n", dut.core.pc, dut.core.wen && dut.core.rd != 0 ? dut.core.rd : 0,
                        dut.core.wval, dut.core.cycle);
    end
`endif
endmodule
