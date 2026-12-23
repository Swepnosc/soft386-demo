// dsb: a small Sound Blaster 2.0 (8-bit playback, no recording, no MIDI) with DMA channel 1, an optional OPL2, a mixer and I2S.
// The six 16-bit counters live in distributed RAM and share one incrementer, since a sample takes thousands of clocks.
`default_nettype none
module dsb #(parameter CLK_HZ=54000000, OPL=1)(input wire clk, input wire rst,
  input wire [15:0] pa, input wire [7:0] d, input wire wr, input wire rd, output wire sel, output wire hold, output reg [7:0] q, output reg irq,
  output reg dm_req, output wire [22:0] dm_a, input wire dm_ack, input wire [7:0] dm_q,
  input wire spk, input wire oclk, input wire orst, output wire [15:0] pcm, output reg i2s_bck, output reg i2s_ws, output reg i2s_d);
wire s_dsp=(pa[15:4]==12'h022)&(pa[3:1]!=4), s_opl=(OPL!=0)&((pa[15:1]==15'h01C4)|(pa[15:1]==15'h0114)), s_dma=(pa[15:4]==12'h000), s_pg=(pa==16'h0083);
assign sel=s_dsp|s_opl|s_dma|s_pg; wire [3:0] a=pa[3:0];
// ---- 0 base address, 1 base count, 2 address, 3 count, 4 left in block, 5 block size
(* ram_style="distributed" *) reg [7:0] rl[0:15]; (* ram_style="distributed" *) reg [7:0] rh[0:15]; reg [2:0] ra; reg wl,wh; reg [15:0] wd; reg [2:0] wa;
wire [15:0] rq={rh[ra],rl[ra]}; always @(posedge clk) begin if(wl) rl[wa]<=wd[7:0]; if(wh) rh[wa]<=wd[15:8]; end
reg [6:0] page; reg ff,mask,aut,tc; reg [7:0] cmd,o0,o1,tst,rate; reg [1:0] on; reg [1:0] np; reg play,loop,paus,spko,stop,rs1; reg [7:0] dac;
reg cpy; reg [3:0] st; reg want; reg uok; assign hold=(st!=0)|cpy|(s_opl&!uok);   // OPL accesses take about 1 us as on an ISA card: drivers count on it
assign dm_a={page,rq};
localparam INC=(64'd1000000<<16)/CLK_HZ; reg [15:0] ph; reg us; reg [7:0] dv;
wire [1:0] need= (d==8'h10|d==8'h40|d==8'hE0|d==8'hE4)?2'd1:(d==8'h14|d==8'h48|d==8'h91)?2'd2:2'd0;
wire dw=wr&s_dsp&(a==12); wire run=play&!paus&!mask; wire [15:0] rx= rq+((st==2)?16'd1:16'hFFFF); wire z=(rq==0);
wire dma23=s_dma&(a[3:1]==1);
always @* begin
  ra= st!=0? (st==1||st==2)?3'd2 : (st==3)?3'd3 : (st==4)?3'd0 : (st==5)?3'd1 : (st==6)?3'd4 : 3'd5 : {1'b0,1'b1,pa[0]};
  q=8'hFF; if(s_pg) q={1'b0,page}; else if(s_dma) q= a==8?{6'd0,tc,1'b0}: ff?rq[15:8]:rq[7:0];
  else if(s_dsp) case(a) 10:q=o0; 14:q={on!=0,7'h7F}; 12:q=8'h7F; default:; endcase
  else if(s_opl) q=ost;
end
// ---- the two OPL2 timers (80 us and 320 us steps): programs find the card by them, and opl2_fpga is built without its own
reg [1:0] ti,te,tm,tf; reg [7:0] r1,r2,c1,c2; reg [6:0] t80; reg [1:0] t4; wire [7:0] ost={|tf,tf[0],tf[1],5'd6}; wire tk=us&(t80==79);
always @(posedge clk) begin
  if(us) t80<=tk?7'd0:t80+1'b1; if(tk) t4<=t4+1'b1;
  if(tk&te[0]) begin if(&c1) begin c1<=r1; if(!tm[0]) tf[0]<=1; end else c1<=c1+1'b1; end
  if(tk&(t4==3)&te[1]) begin if(&c2) begin c2<=r2; if(!tm[1]) tf[1]<=1; end else c2<=c2+1'b1; end
  if(wr&s_opl) begin if(!pa[0]) ti<= (d==4)? 2'd1 : (d[7:1]==1)? d[1:0] : 2'd0;
    else case(ti) 2:r1<=d; 3:r2<=d; 1:if(d[7]) tf<=0; else begin te<=d[1:0]; tm<={d[5],d[6]}; if(d[0]&!te[0]) c1<=r1; if(d[1]&!te[1]) c2<=r2; end default:; endcase end
  if(rst|(OPL==0)) begin te<=0; tm<=0; tf<=0; ti<=0; end
end
always @(posedge clk) begin
  wl<=0; wh<=0; cpy<=0;
  {us,ph}<={1'b0,ph}+INC[15:0]; uok<=s_opl&us; if(us) begin dv<=dv+1'b1; if(&dv) begin dv<=rate; want<=1; end end
  if(cpy) begin wa<={2'b01,wa[0]}; wl<=wl; wh<=wh; end                  // a write of the base also sets the running value
  // ---- one sample: read the byte, then address+1, count-1 (reload), block-1 (interrupt)
  case(st)
  0: if(!run) want<=0; else if(want&!wr&!rd&!cpy) begin want<=0; st<=1; dm_req<=1; end
  1: if(dm_ack) begin dm_req<=0; dac<=dm_q; st<=2; end
  2: begin wa<=2; wd<=rx; wl<=1; wh<=1; st<=3; end
  3: begin wa<=3; wd<=rx; wl<=1; wh<=1; if(z) begin tc<=1; if(aut) st<=4; else begin mask<=1; st<=6; end end else st<=6; end
  4: begin wa<=2; wd<=rq; wl<=1; wh<=1; st<=5; end
  5: begin wa<=3; wd<=rq; wl<=1; wh<=1; st<=6; end
  6: begin wa<=4; wd<=rx; wl<=1; wh<=1; if(z) begin irq<=1; if(loop&!stop) st<=7; else begin play<=0; st<=0; end end else st<=0; end
  7: begin wa<=4; wd<=rq; wl<=1; wh<=1; st<=0; end
  default: st<=0;
  endcase
  // ---- DMA controller, channel 1
  if(wr&s_pg) page<=d[6:0];
  if((wr|rd)&dma23) ff<=!ff;
  if(rd&s_dma&(a==8)) tc<=0;
  if(wr&dma23) begin wa<={2'b00,a[0]}; wd<={d,d}; wl<=!ff; wh<=ff; cpy<=1; end
  if(wr&s_dma) case(a) 10:if(d[1:0]==1) mask<=d[2]; 11:if(d[1:0]==1) aut<=d[4]; 12:ff<=0; 13:begin ff<=0; mask<=1; end default:; endcase
  // ---- DSP
  if(rd&s_dsp&(a==10)&(on!=0)) begin o0<=o1; on<=on-1'b1; end
  if(rd&s_dsp&(a==14)) irq<=0;
  if(wr&s_dsp&(a==6)) begin rs1<=d[0]; if(rs1&!d[0]) begin o0<=8'hAA; on<=1; np<=0; play<=0; paus<=0; spko<=0; irq<=0; dac<=8'h80; end end
  if(dw) begin
    if(np==0) begin cmd<=d; np<=need; case(d)
      8'h1C,8'h90:begin st<=7; play<=1; loop<=1; stop<=0; paus<=0; end
      8'hD0:paus<=1; 8'hD4:paus<=0; 8'hD1:spko<=1; 8'hD3:spko<=0; 8'hD8:begin o0<={8{spko}}; on<=1; end 8'hD9,8'hDA:stop<=1;
      8'hE1:begin o0<=2; o1<=1; on<=2; end 8'hE8:begin o0<=tst; on<=1; end 8'hF2:irq<=1; default:; endcase end
    else begin np<=np-1'b1; case(cmd)
      8'h10:dac<=d; 8'h40:rate<=d; 8'hE0:begin o0<=~d; on<=1; end 8'hE4:tst<=d;
      8'h14,8'h91,8'h48:begin wa<=(cmd==8'h48)?3'd5:3'd4; wd<={d,d}; wl<=(np==2); wh<=(np==1); if(cmd!=8'h48&&np==1) begin play<=1; loop<=0; stop<=0; paus<=0; end end
      default:; endcase end end
  if(rst) begin st<=0; dm_req<=0; mask<=1; ff<=0; aut<=0; tc<=0; on<=0; np<=0; play<=0; loop<=0; paus<=0; stop<=0; spko<=0; rs1<=0; irq<=0; want<=0; dac<=8'h80; rate<=8'd156; page<=0; end
end
// ---- OPL2 (gtaylormb/opl2_fpga) on its own 12.6 MHz clock: the write is held long enough for the slower side
wire signed [15:0] os;
generate if(OPL) begin: go
  reg ow,oa; reg [7:0] od; always @(posedge clk) begin ow<=wr&s_opl; oa<=pa[0]; od<=d; end wire signed [23:0] s24; reg [15:0] s0; wire sv;
  opl2 opl(.clk(oclk),.clk_host(clk),.clk_dac(1'b0),.ic_n(!rst),.cs_n(1'b0),.rd_n(1'b1),.wr_n(!ow),.address(oa),.din(od),.dout(),.sample_valid(sv),.sample(s24),.led(),.irq_n());
  always @(posedge oclk) if(sv) s0<=s24[23:8]; assign os=s0;
end else assign os=0; endgenerate
// ---- mixer (one sample of each source per I2S frame) and I2S, 32 bits a frame at clk/36/32
reg signed [16:0] mx; wire signed [16:0] sm={os[15],os}+{{2{!dac[7]}},dac[6:0],8'd0}; reg [5:0] bd; reg [4:0] bc; reg [15:0] sh,sp; reg [1:0] spk_s;
assign pcm=sp;
always @(posedge clk) begin
  spk_s<={spk_s[0],spk}; mx<=sm+(spk_s[1]?17'sd3072:17'sd0); sp<= (mx[16]!=mx[15])? {mx[16],{15{!mx[16]}}} : mx[15:0];
  if(bd==17) begin bd<=0; i2s_bck<=!i2s_bck; if(i2s_bck) begin bc<=bc+1'b1; i2s_ws<=(bc>=15)&(bc<31); i2s_d<=sh[15]; sh<= (bc[3:0]==15)? sp : {sh[14:0],1'b0}; end end else bd<=bd+1'b1;
  if(rst) begin bd<=0; bc<=0; i2s_bck<=0; i2s_ws<=0; end
end
endmodule
`default_nettype wire
