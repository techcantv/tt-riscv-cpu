`timescale 1ns/100ps
module tbq;
 reg clk=0, rst_n=1; wire [7:0] uo, uio_out, uio_oe, uio_in; wire [3:0] qi, bd; reg [2:0] lc=1; reg [19:0] db=0;
 wire [3:0] dl = lc==0 ? bd : lc==1 ? db[3:0] : lc==2 ? db[7:4] : lc==3 ? db[11:8] : db[15:12];
 assign qi = rst_n ? dl : {1'b0,lc};
 assign uio_in = {2'b00,qi[3:2],1'b0,qi[1:0],1'b0};
 tt_um_MichaelBell_tinyQV dut(.ui_in(8'h80),.uo_out(uo),.uio_in(uio_in),.uio_out(uio_out),.uio_oe(uio_oe),.ena(1'b1),.clk(clk),.rst_n(rst_n));
 always @(posedge clk) db<={db[15:0],bd};
 sim_qspi_pmod #(.ROM_BITS(11),.RAM_BITS(13)) q(.qspi_data_in({uio_out[5:4],uio_out[2:1]}&{uio_oe[5:4],uio_oe[2:1]}),.qspi_data_out(bd),.qspi_clk(uio_out[3]),
  .qspi_flash_select(uio_out[0]),.qspi_ram_a_select(uio_out[6]),.qspi_ram_b_select(uio_out[7]),.debug_clk(1'b0),.debug_addr(25'd0),.debug_data());
 always #5 clk=~clk;
 reg [1023:0] f; integer n, i, cyc=0, s=0, u=0, st=0, l; reg [9:0] sh;
 initial begin
  n=$value$plusargs("prog=%s",f); n=$value$plusargs("lat=%d",l); lc=l[2:0];
  for(i=0;i<2048;i=i+1) q.rom[i]=0; for(i=0;i<8192;i=i+1) q.ram_a[i]=0;
  $readmemh(f,q.rom); repeat(2) @(posedge clk); rst_n<=0; repeat(10) @(posedge clk); rst_n<=1;
 end
 always @(posedge clk) begin   // debug UART: 16 clocks a bit
  cyc=cyc+1;
  if(cyc>20) begin
   if(u==0) begin if(uo[6]===1'b0) begin u=1; st=cyc; end end
   else begin
    u=u+1; if(u%16==8) sh={uo[6],sh[9:1]};
    if(u==16*9+8) begin u=0;
     if(sh[8:1]=="S" && s==0) s=st; else if(sh[8:1]=="E") begin $display("\nCLOCKS %0d",st-s); $finish; end else $write("%c",sh[8:1]); end
   end
  end
  if(cyc>20000000) begin $display("\nTIMEOUT"); $finish; end
 end
endmodule
