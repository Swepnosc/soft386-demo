// The four devices that the BIOS and Linux really use. All registers are eight bits wide on a simple strobe interface:
// rd/wr is one clock long, q is valid in the same clock as rd.
`default_nettype none
// ---------------------------------------------------------------- 8259A, master only, edge triggered
module pic8259(input wire clk, input wire rst, input wire wr, input wire a, input wire [7:0] d, output wire [7:0] q,
  input wire [7:0] irq, output reg intr, input wire inta, output wire [7:0] vec);
reg [7:0] irr,isr,imr,last; reg [4:0] base; reg [1:0] icw; reg rsel;
wire [7:0] p=irr&~imr; wire [7:0] pl=p&(~p+8'd1), sl=isr&(~isr+8'd1);   // lowest set bit = highest priority
wire act=(p!=0)&&((isr==0)||(pl<sl));
wire [2:0] n={|pl[7:4],|{pl[7:6],pl[3:2]},|{pl[7],pl[5],pl[3],pl[1]}};
assign vec={base,act?n:3'd7}; assign q=a?imr:(rsel?isr:irr);
always @(posedge clk) begin
  last<=irq; irr<=(irr|(irq&~last))&irq; intr<=act&!inta;
  if(inta&&act) begin irr<=(irr|(irq&~last))&irq&~pl; isr<=isr|pl; end
  if(wr) begin
    if(!a) begin
      if(d[4]) begin icw<=1; imr<=0; isr<=0; irr<=0; rsel<=0; end
      else if(d[3]) begin if(d[1]) rsel<=d[0]; end
      else if(d[7:5]==3'b001) isr<=isr&~sl;
      else if(d[7:5]==3'b011) isr<=isr&~(8'd1<<d[2:0]);
    end else case(icw) 0:imr<=d; 1:begin base<=d[7:3]; icw<=2; end 2:icw<=3; 3:icw<=0; endcase
  end
  if(rst) begin irr<=0; isr<=0; imr<=8'hFF; icw<=0; base<=1; rsel<=0; intr<=0; last<=0; end
end
endmodule
// ---------------------------------------------------------------- 8254 channel 0 (modes 0, 2, 3)
module pit8254 #(parameter CLK_HZ=54000000)(input wire clk, input wire rst, input wire wr, input wire rd, input wire [1:0] a, input wire [7:0] d, output wire [7:0] q, output reg out);
localparam [19:0] INC=(64'd1193182<<20)/CLK_HZ;
reg [19:0] ph; reg tick; always @(posedge clk) {tick,ph}<={1'b0,ph}+{1'b0,INC};
reg [15:0] cnt,rel,lat; reg [7:0] wl; reg [1:0] rw; reg m0,run,wph,rph,latd,load;
wire [15:0] rv=latd?lat:cnt; assign q= a!=0?8'hFF : (rw==2||(rw==3&&rph))?rv[15:8]:rv[7:0];
always @(posedge clk) begin
  if(tick&&run) begin
    if(load) begin cnt<=rel; load<=0; end
    else if(!m0 && cnt==1) begin cnt<=rel; out<=1; end
    else begin cnt<=cnt-1'b1; if(m0) begin if(cnt==1) out<=1; end else if(cnt==16'd2) out<=0; end end
  if(rd&&a==0) begin if(rw==3) rph<=!rph; if(rw!=3||rph) latd<=0; end
  if(wr) begin
    if(a==3) begin if(d[7:6]==0) begin
        if(d[5:4]==0) begin if(!latd) begin lat<=cnt; latd<=1; rph<=0; end end
        else begin rw<=d[5:4]; m0<=(d[3:1]==0); out<=(d[3:1]!=0); run<=0; wph<=0; rph<=0; latd<=0; end end end
    else if(a==0) begin
        if(rw==3&&!wph) begin wl<=d; wph<=1; end
        else begin rel<= rw==1?{8'd0,d}: rw==2?{d,8'd0}:{d,wl}; wph<=0; run<=1; load<=1; if(m0) out<=0; end end end
  if(rst) begin run<=0; out<=0; rw<=3; m0<=0; wph<=0; rph<=0; latd<=0; load<=0; cnt<=0; end
end
endmodule
// ---------------------------------------------------------------- 16450 (no FIFO). Modem inputs are tied to "ready".
module uart16450 #(parameter CLK_HZ=54000000)(input wire clk, input wire rst, input wire wr, input wire rd, input wire [2:0] a, input wire [7:0] d, output reg [7:0] q, output wire irq, output wire txd, input wire rxd);
localparam [19:0] INC=(64'd1843200<<20)/CLK_HZ;     // 16 x 115200 at divisor 1
reg [19:0] ph; reg ce; always @(posedge clk) {ce,ph}<={1'b0,ph}+{1'b0,INC};
reg [15:0] dv,dc; reg t16; reg [3:0] ier; reg [7:0] lcr,scr,rbr; reg [4:0] mcr; reg dr,oe,fe,tip;
reg [9:0] ts; reg [3:0] tb,tc; reg [7:0] thr; reg thre; reg [2:0] rx; reg [3:0] rb,rc; reg [7:0] rs; reg ract;
wire dlab=lcr[7]; wire tidle=(tb==0); assign txd=ts[0];
wire i_ls=ier[2]&(oe|fe), i_rx=ier[0]&dr, i_tx=ier[1]&tip; assign irq=i_ls|i_rx|i_tx;
wire [7:0] iir= i_ls?8'd6: i_rx?8'd4: i_tx?8'd2: 8'd1;
always @* case(a) 0:q=dlab?dv[7:0]:rbr; 1:q=dlab?dv[15:8]:{4'd0,ier}; 2:q=iir; 3:q=lcr; 4:q={3'd0,mcr}; 5:q={1'b0,tidle&thre,thre,1'b0,fe,1'b0,oe,dr}; 6:q=8'hB0; default:q=scr; endcase
always @(posedge clk) begin
  t16<=0; if(ce) begin if(dc<=1) begin dc<=dv; t16<=1; end else dc<=dc-1'b1; end
  // transmitter: holding register + shift register, eight data bits
  if(t16) begin tc<=tc+1'b1; if(tc==15) begin if(!tidle) begin ts<={1'b1,ts[9:1]}; tb<=tb-1'b1; end end end
  if(tidle&&!thre) begin ts<={1'b1,thr,1'b0}; tb<=10; tc<=0; thre<=1; tip<=1; end
  // receiver
  rx<={rx[1:0],rxd};
  if(!ract) begin if(!rx[2]) begin ract<=1; rc<=0; rb<=0; end end
  else if(t16) begin rc<=rc+1'b1; if(rc==7) begin rb<=rb+1'b1;
      if(rb==0) begin if(rx[2]) ract<=0; end
      else if(rb==9) begin ract<=0; rbr<=rs; dr<=1; oe<=oe|dr; fe<=!rx[2]; end
      else rs<={rx[2],rs[7:1]}; end end
  if(rd) case(a) 0:if(!dlab) dr<=0; 2:if(iir==2) tip<=0; 5:begin oe<=0; fe<=0; end default:; endcase
  if(wr) case(a)
    0:if(dlab) dv[7:0]<=d; else begin thr<=d; thre<=0; tip<=0; end
    1:if(dlab) dv[15:8]<=d; else begin ier<=d[3:0]; if(d[1]&!ier[1]&thre) tip<=1; end
    3:lcr<=d; 4:mcr<=d[4:0]; 7:scr<=d; default:; endcase
  if(rst) begin dv<=1; dc<=1; ier<=0; lcr<=3; scr<=0; mcr<=0; dr<=0; oe<=0; fe<=0; tip<=0; ts<=10'h3FF; tb<=0; tc<=0; thre<=1; rx<=7; ract<=0; rb<=0; rc<=0; end
end
endmodule
// ---------------------------------------------------------------- SPI flash: E0 one byte each way, E1 bit0=CS# bit1=stream, E4 next four bytes
module spiflash(input wire clk, input wire rst, input wire wr_d, input wire wr_c, input wire rd_s, input wire [7:0] d,
  output wire [31:0] q, output wire busy, output reg cs_n, output reg sck, output wire mosi, input wire miso);
// SCK = clk/2. MOSI changes on the falling edge, MISO is taken at the clock edge that lowers SCK.
reg [7:0] so; reg [31:0] si; reg [5:0] n; reg stream; reg s1; assign mosi=so[7];
assign busy=(n!=0); // bytes arrive first-byte-lowest
assign q=si;
wire [31:0] nx={si[30:0],miso};
reg [2:0] bitn; reg [1:0] byn; 
always @(posedge clk) begin
  if(n!=0) begin
    if(!sck) sck<=1;
    else begin sck<=0; so<={so[6:0],1'b1}; n<=n-1'b1; bitn<=bitn-1'b1; if(bitn==0) byn<=byn+1'b1; si[{byn,bitn}]<=miso; end end
  if(wr_d) begin so<=d; n<=8; bitn<=7; byn<=0; end
  if(wr_c) begin cs_n<=d[0]; stream<=d[1]; if(d[1]) begin n<=32; bitn<=7; byn<=0; so<=8'hFF; end end
  if(rd_s) begin n<=32; bitn<=7; byn<=0; end
  if(rst) begin cs_n<=1; sck<=0; n<=0; stream<=0; so<=8'hFF; end
end
endmodule
`default_nettype wire
