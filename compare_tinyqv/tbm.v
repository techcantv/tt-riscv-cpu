`timescale 1ns/100ps
module tbm; // mine: my tb's clocks, 'S' and 'E' seen as writes to the UART register
 wire w=tb_core.dut.core.mwe & tb_core.dut.maddr==32'h80000000 & tb_core.dut.mreq; reg p=0; integer c=0,s=0;
 always @(posedge tb_core.clk) begin c=c+1; p<=w; if(w&!p) begin if(tb_core.dut.mwdata[7:0]=="S"&&s==0) s=c; else if(tb_core.dut.mwdata[7:0]=="E") begin $display("\nCLOCKS %0d",c-s); $finish; end else $write("%c",tb_core.dut.mwdata[7:0]); end end
endmodule
