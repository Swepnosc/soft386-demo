// dio: the DOS machine's byte-wide devices behind one I/O walker: PIC, PIT (channels 0 and 2), PS/2 keyboard controller,
// SPI (flash and SD card), system ports. The Sound Blaster and the VGA hang on the same walker.
`default_nettype none
// ---------------------------------------------------------------- 8254 channel. Modes 0, 2 and 3
module dpit #(parameter CH=0)(input wire clk, input wire rst, input wire tick, input wire gate, input wire wr, input wire rd, input wire [1:0] a, input wire [7:0] d, output wire [7:0] q, output reg out);
reg [15:0] cnt,rel,lat; reg [1:0] rw; reg m0,m3,run,wph,rph,latd,load;
wire [15:0] rv=latd?lat:cnt; assign q=(rw==2||(rw==3&&rph))?rv[15:8]:rv[7:0];
wire sel=(a==CH), ctl=wr&(a==3)&(d[7:6]==CH); wire last= m3? (cnt[15:2]==0&&cnt[1:0]!=0&&cnt[1:0]!=3) : (cnt==1);
always @(posedge clk) begin
  if(tick&run&gate) begin
    if(load|(last&!m0)) begin cnt<= m3? {rel[15:1],1'b0} : rel; load<=0; if(!load) out<= m3? !out : 1'b1; end
    else begin cnt<=cnt-(m3?16'd2:16'd1); if(m0&last) out<=1; if(!m0&!m3&(cnt==2)) out<=0; end end
  if(rd&sel) begin if(rw==3) rph<=!rph; if(rw!=3||rph) latd<=0; end
  if(ctl) begin
    if(d[5:4]==0) begin if(!latd) begin lat<=cnt; latd<=1; end end
    else begin rw<=d[5:4]; m0<=(d[3:1]==0); m3<=(d[2:1]==3); out<=(d[3:1]!=0); run<=0; wph<=0; rph<=0; latd<=0; end end
  if(wr&sel) begin
    if(rw==1|(rw==3&!wph)) rel<={8'd0,d}; else rel[15:8]<=d; if(rw==2) rel[7:0]<=0;
    if(rw==3) wph<=!wph; if(rw!=3|wph) begin run<=1; load<=!run|m0; if(m0) out<=0; end else if(m0) run<=0; end
  if(rst) begin run<=0; out<=0; rw<=3; m0<=0; m3<=0; wph<=0; rph<=0; latd<=0; load<=0; end
end
endmodule
// ---------------------------------------------------------------- 8042 as seen by DOS, with a PS/2 keyboard port (set 2 in, set 1 out)
module dkbd(input wire clk, input wire rst, input wire wr, input wire rd, input wire a, input wire [7:0] d, output wire [7:0] q, output reg irq, output reg a20, output reg reboot,
  input wire ps_c, input wire ps_d, output wire ps_hold);
(* ram_style="block" *) reg [7:0] tr[0:255]; initial $readmemh("set2to1.hex",tr); reg [7:0] tq;
reg [7:0] ob; reg obf; reg [1:0] cmd; reg [7:0] cb; reg [1:0] rn; reg sys;     // rn: controller answers still to give
assign q= a? {4'd1,cmd!=0,sys,1'b0,obf} : ob; assign ps_hold=obf;     // the keyboard waits while a byte is unread
reg [3:0] cf; reg cl; reg cd; reg [10:0] sh; reg [3:0] bn; reg [14:0] to; reg brk; reg [1:0] st;
always @(posedge clk) begin
  irq<=obf&cb[0]; reboot<=0; tq<=tr[sh[8:1]];
  // clock input: eight equal samples, one every 16 clocks
  to<=to+1'b1; if(to[3:0]==0) cf<={cf[2:0],ps_c}; cd<=cl; if(&cf) cl<=1; else if(cf==0) cl<=0;
  if(cd&!cl) begin sh<={ps_d,sh[10:1]}; bn<=bn+1'b1; to<=0; end else if(&to) bn<=0;   // a pause drops a broken frame
  st<={st[0],1'b0}; if(bn==11) begin bn<=0; st[0]<=1; end
  if(st[1]) begin
    if(sh[8:1]==8'hF0) brk<=1;
    else begin brk<=0; if(!cb[4]) begin ob<= sh[8:1]==8'hE0 ? 8'hE0 : {brk|tq[7],tq[6:0]}; obf<=1; if(sh[8:1]==8'hE0) brk<=brk; end end end
  if(rd&!a) begin obf<=0; end
  if(rn!=0&!obf&!st[1]) begin rn<=0; ob<= rn==2? 8'hAA : rn==1? 8'hFA : 8'hFA; obf<=1; if(rn==3) rn<=2; end
  if(wr&a) begin cmd<=0; case(d) 8'hAA:begin ob<=8'h55; obf<=1; sys<=1; end 8'hAB:begin ob<=0; obf<=1; end 8'h20:begin ob<=cb; obf<=1; end 8'h60:cmd<=1; 8'hD1:cmd<=2; 8'hD0:begin ob<={6'd0,a20,1'b1}; obf<=1; end
      8'hAD:cb[4]<=1; 8'hAE:cb[4]<=0; 8'hFE:reboot<=1; default:; endcase end
  if(wr&!a) begin cmd<=0; if(cmd==1) cb<=d; else if(cmd==2) a20<=d[1]; else rn<= (d==8'hFF)? 2'd3 : 2'd1; end
  if(rst) begin obf<=0; cmd<=0; cb<=8'h41; rn<=0; sys<=0; a20<=1; brk<=0; bn<=0; st<=0; to<=0; cl<=1; end
end
endmodule
// ---------------------------------------------------------------- the walker and the small ports
module dio #(parameter CLK_HZ=54000000, PIC2=0, UART=0)(input wire clk, input wire rst,
  input wire valid, input wire we, input wire inta, input wire [15:2] a, input wire [3:0] be, input wire [31:0] wd, output reg done, output reg [31:0] q, output wire intr,
  // shared byte bus to the VGA and the sound block
  output wire [15:0] pa, output wire [7:0] wb, output wire wr, output wire rd, input wire vga_s, input wire [7:0] vga_q, input wire snd_s, input wire [7:0] snd_q, input wire snd_hold, input wire irq_snd, input wire irq_vga,
  input wire ps_c, input wire ps_d, output wire ps_hold, output wire sck, output wire mosi, output reg [1:0] cs_n, input wire [1:0] miso, output wire spk,
  output wire a20, output wire reboot, output reg wp, output reg [7:0] post, output wire txd, input wire rxd);
reg [1:0] st; reg [1:0] ln; reg [1:0] w; assign pa={a,ln}; assign wb= ln==0?wd[7:0]:ln==1?wd[15:8]:ln==2?wd[23:16]:wd[31:24];
localparam [19:0] INC=(64'd1193182<<20)/CLK_HZ; reg [19:0] ph; reg tick; always @(posedge clk) {tick,ph}<={1'b0,ph}+{1'b0,INC};
wire s_pic=(pa[15:1]==15'h0010), s_pc2=(pa[15:1]==15'h0050), s_pit=(pa[15:2]==14'h0010), s_kbd=(pa[15:3]==13'h000C)&!pa[1]&!pa[0], s_61=(pa==16'h0061), s_rtc=(pa==16'h0071), s_92=(pa==16'h0092), s_spi=(pa[15:2]==14'h0038), s_4=(a==14'h0039), s_ua=(pa[15:3]==13'h007F)&(UART!=0);
// SPI: E0 one byte each way, E1 bits 1-0 chip selects (SD, flash), E2 bit 0 slow clock, E4 four bytes at once
reg [31:0] si; reg [7:0] so; reg [5:0] sn; reg sk,slow; reg [6:0] sd; wire sbusy=(sn!=0); assign sck=sk; assign mosi=so[7]; wire ste= !slow|(sd==0);
wire go= (st==1)&be[ln]&(w==0)&!(s_spi&sbusy)&!(snd_s&snd_hold); assign wr=go&we; assign rd=go&!we;
wire t0,t2; reg [1:0] p61; reg rfb; reg [4:0] rfd; wire [7:0] q0,q2,qp,qk,vec,qp2,vec2; wire kirq,kboot; assign spk=t2&p61[1];
dpit #(0) pit0(clk,rst,tick,1'b1,wr&s_pit,rd&s_pit,pa[1:0],wb,q0,t0); dpit #(2) pit2(clk,rst,tick,p61[0],wr&s_pit,rd&s_pit,pa[1:0],wb,q2,t2);
wire uirq,int2; wire [7:0] qu;
pic8259 pic(clk,rst,wr&s_pic,pa[0],wb,qp,{2'd0,irq_snd,uirq,1'b0,PIC2?int2:irq_vga,kirq,t0},intr,(st==3)&(w==0),vec);
generate if(PIC2) begin:g2 wire i2; pic8259 pic2(clk,rst,wr&s_pc2,pa[0],wb,qp2,{6'd0,irq_vga,1'b0},i2,(st==3)&(w==0)&(vec[2:0]==2),vec2); assign int2=i2; end else begin assign qp2=8'hFF; assign int2=0; assign vec2=0; end endgenerate
generate if(UART) begin:gu uart16450 #(CLK_HZ) u(clk,rst,wr&s_ua,rd&s_ua,pa[2:0],wb,qu,uirq,txd,rxd); end else begin assign qu=8'hFF; assign uirq=0; assign txd=1; end endgenerate
dkbd kbd(clk,rst,wr&s_kbd,rd&s_kbd,pa[2],wb,qk,kirq,a20k,kboot,ps_c,ps_d,ps_hold); wire a20k; reg a92,rb92; assign a20=a20k|a92; assign reboot=kboot|rb92;
wire [7:0] rb= vga_s?vga_q: snd_s?snd_q: s_pit?(pa[1]?q2:q0): s_kbd?qk: s_61?{2'd0,t2,rfb,2'd0,p61}: s_92?{6'd0,a92,1'b0}: s_pic?qp: s_pc2?qp2: s_ua?qu: s_rtc?8'h00: s_spi?si[7:0]: 8'hFF;
always @(posedge clk) begin
  done<=0; rb92<=0; if(tick) begin if(rfd==17) begin rfd<=0; rfb<=!rfb; end else rfd<=rfd+1'b1; end   // port 61h bit 4 flips every 15.086 us, as the refresh of an AT does: software times delays with it
  sd<=slow? sd+1'b1 : 7'd0;
  if(sbusy&ste) begin if(!sk) sk<=1; else begin sk<=0; so<={so[6:0],1'b1}; sn<=sn-1'b1; si<={si[30:0],cs_n[1]?miso[0]:miso[1]}; end end
  if(wr&s_spi) case(pa[1:0]) 0:begin so<=wb; sn<=8; end 1:cs_n<=wb[1:0]; 2:slow<=wb[0]; default:; endcase
  if(wr) begin if(s_61) p61<=wb[1:0]; if(pa==16'h0080) post<=wb; if(s_92) begin a92<=wb[1]; rb92<=wb[0]; end if(pa==16'h00EC) wp<=wb[0]; end
  case(st)
  0: if(valid&!done) begin ln<=0; w<=2; q<=32'hFFFFFFFF; st<= inta?2'd3 : (s_4&!we)?2'd2 : 2'd1; if(s_4&!we&!inta) begin so<=8'hFF; sn<=32; end end
  1: if(!be[ln]) begin ln<=ln+1'b1; w<=2; if(ln==3) begin st<=0; done<=1; end end
     else if(w!=0) w<=w-1'b1;
     else if(go) begin if(!we) case(ln) 0:q[7:0]<=rb; 1:q[15:8]<=rb; 2:q[23:16]<=rb; 3:q[31:24]<=rb; endcase
       ln<=ln+1'b1; w<=2; if(ln==3) begin st<=0; done<=1; end end
  2: if(!sbusy) begin q<={si[7:0],si[15:8],si[23:16],si[31:24]}; st<=0; done<=1; end
  3: if(w!=0) w<=w-1'b1; else begin q[7:0]<=(PIC2!=0&&vec[2:0]==2)?vec2:vec; st<=0; done<=1; end
  endcase
  if(rst) begin st<=0; done<=0; post<=0; p61<=0; a92<=0; cs_n<=3; slow<=0; sn<=0; sk<=0; so<=8'hFF; wp<=0; rfb<=0; rfd<=0; end
end
endmodule
`default_nettype wire
