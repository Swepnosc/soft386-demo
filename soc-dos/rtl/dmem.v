// dmem: controller for the 64 Mbit x32 SDRAM in the GW2AR-18 package (4 banks x 2048 rows x 256 columns).
// Burst length 1 and open rows: a row stays open in every bank, column commands go out one a clock, so the display can
// read any address pattern at full speed and the CPU's stores to the same kilobyte cost one command.
// The chip clock is the inverted controller clock: commands and data have half a period of set-up.
`default_nettype none
module dmem #(parameter CLK_HZ=50400000, INIT_US=200, T_RAS=3, T_RP=1, T_RCD=1, T_WR=2, T_RFC=4, OPEN=1)(
  input wire clk, input wire rst, output reg ready,
  // CPU side: held until ack. burst = four words, 0 to 3
  input wire req, input wire we, input wire burst, input wire [22:2] a, input wire [3:0] be, input wire [31:0] wd, output wire ack, output wire rv, output reg [31:0] q,
  // display: one word address per ack, words come back in order on q with the tag
  input wire f_req, input wire [22:2] f_a, input wire [1:0] f_t, output wire f_ack, output wire f_rv, output wire [1:0] f_rt,
  output reg [10:0] sd_a, output reg [1:0] sd_ba, output wire sd_cke, output reg sd_cs_n, output reg sd_ras_n, output reg sd_cas_n, output reg sd_we_n,
  output reg [3:0] sd_dqm, output reg [31:0] sd_do, output reg sd_oe, input wire [31:0] sd_di);
localparam REFI=CLK_HZ/1000000*15, INITC=CLK_HZ/1000000*INIT_US;
localparam [3:0] NOP=4'b0111,ACT=4'b0011,RD=4'b0101,WRC=4'b0100,PRE=4'b0010,REF=4'b0001,MRS=4'b0000;
initial {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n,sd_oe}=5'b11110;
assign sd_cke=1'b1;
reg [14:0] cnt; reg [2:0] is; reg [9:0] rfc; reg rfp;
(* ram_style="distributed" *) reg [10:0] orow[0:3]; reg [3:0] ov;
// who is served: the display keeps the bus for at most eight words, the CPU for one request
reg [1:0] bc; reg [3:0] vn;                                        // bc: words of a CPU burst already asked for
wire vid= f_req & !(vn[3]&req) & (bc==0);
wire [22:2] ca={a[22:4], (burst&!we)? bc : a[3:2]}; wire [22:2] m= vid? f_a : ca; wire act_req= vid|req|(bc!=0);
wire wr= !vid&we&(bc==0); wire [1:0] bk=m[11:10]; wire hit= ov[bk]&(orow[bk]==m[22:12]);
// timers: tp until PRECHARGE, td until a column or ACTIVATE command, rd pipeline blocks a write until the bus is free
reg [1:0] tp; reg [2:0] td; reg [3:0] rp; reg [1:0] t1,t2,t3; reg [2:0] own;
wire turn= wr&(rp[2:0]!=0);
wire col= ready&act_req&hit&(td==0)&!turn&!rfp;
assign f_ack=col&vid; assign ack=col&!vid&(bc==0);          // the address stays valid until the last word (contract N1)
wire dv=rp[2]; assign rv=dv&!own[2]; assign f_rv=dv&own[2]; assign f_rt=t3;
always @(posedge clk) begin
  {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=NOP; sd_oe<=0; sd_dqm<=0;
  q<=sd_di; rp<={rp[2:0],col&!wr}; own<={own[1:0],vid}; t1<=f_t; t2<=t1; t3<=t2;
  if(tp!=0) tp<=tp-1'b1; if(td!=0) td<=td-1'b1;
  if(rfc==0) begin rfc<=REFI-1; rfp<=ready; end else rfc<=rfc-1'b1;
  if(!ready) begin
    if(cnt!=0) cnt<=cnt-1'b1;
    else begin is<=is+1'b1; cnt<=T_RFC+3; sd_a<=11'h400;
      case(is) 0:{sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=PRE; 1,2:{sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=REF;
        3:begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=MRS; sd_ba<=0; sd_a<=11'b00000100000; end   // CL2, burst 1
        default: ready<=1; endcase end end
  else if(rfp) begin                                                // refresh: close every row first
    if(td==0&&tp==0) begin
      if(ov!=0) begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=PRE; sd_a<=11'h400; ov<=0; td<=T_RP-1; end
      else begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=REF; rfp<=0; td<=T_RFC-1; end end end
  else if(col) begin
    {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<= wr?WRC:RD; sd_ba<=bk; sd_a<={3'b000,m[9:2]}; sd_do<=wd; sd_oe<=wr; if(wr) begin sd_dqm<=~be; tp<=T_WR-1; end
    if(vid) vn<=vn+1'b1; else begin vn<=0; if(!wr&(burst|(bc!=0))) bc<=bc+1'b1; end end
  else if(act_req&(td==0)&!hit) begin
    if(ov[bk]) begin if(tp==0) begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=PRE; sd_ba<=bk; sd_a<=0; ov[bk]<=0; td<=T_RP-1; end end
    else begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=ACT; sd_ba<=bk; sd_a<=m[22:12]; orow[bk]<=m[22:12]; ov[bk]<=1; td<=T_RCD-1; tp<=T_RAS-1; end end
  if(!f_req&!col) vn<=0;
  if(rst) begin ready<=0; cnt<=INITC; is<=0; rfc<=REFI-1; rfp<=0; ov<=0; bc<=0; vn<=0; rp<=0; td<=0; tp<=0; own<=0; end
end
endmodule
`default_nettype wire
