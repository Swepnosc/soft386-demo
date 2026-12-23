// dos_soc: the DOS game machine without pads and PLLs. One 32-bit native bus (../../bus/contract.md) between the core and
// SDRAM, VGA window, boot ROM and I/O: there is no width converter and no clock crossing on the CPU side.
//   000000-09FFFF, 100000-7BFFFF RAM; 0A0000-0BFFFF VGA window; 0C0000-0FFFFF RAM, of which port ECh bit 0 makes 0Cxxxx and 0Fxxxx read-only (BIOS; the rest can be upper memory for DOS);
//   7C0000-7FFFFF video memory (four planes side by side); 800000-FFFFFF reads as ones; above 16 MB the boot ROM.
`default_nettype none
module dos_soc #(parameter CLK_HZ=54000000, ROM_FILE="boot.hex", INIT_US=200, SND=1, OPL=1, PIC2=0, UART=0)(input wire clk, input wire rst_in, input wire pclk, input wire prst, input wire oclk,
  output wire hs, output wire vs, output wire de, output wire [17:0] rgb, output wire [15:0] pcm, output wire i2s_bck, output wire i2s_ws, output wire i2s_d,
  input wire ps_c, input wire ps_d, output wire ps_hold, output wire sck, output wire mosi, output wire [1:0] cs_n, input wire [1:0] miso, output wire txd, input wire rxd, output wire [7:0] post,
  output wire [10:0] sd_a, output wire [1:0] sd_ba, output wire sd_cke, output wire sd_cs_n, output wire sd_ras_n, output wire sd_cas_n, output wire sd_we_n, output wire [3:0] sd_dqm, output wire [31:0] sd_do, output wire sd_oe, input wire [31:0] sd_di);
wire reboot,shdn,mrdy; reg rst=1,crst=1; always @(posedge clk) begin rst<=rst_in|reboot|(shdn&!crst); crst<=rst|!mrdy; end
wire bv,bw,bio,bburst,binta,brdy,brv,intr,a20; wire [31:2] ba; wire [3:0] bbe; wire [31:0] bd,bq;
t386 cpu(.clk(clk),.rst(crst),.bv(bv),.bw(bw),.bio(bio),.bburst(bburst),.ba(ba),.bbe(bbe),.bd(bd),.brdy(brdy),.brv(brv),.bq(bq),.intr(intr),.nmi(1'b0),.binta(binta),.a20m(!a20),.shdn(shdn),.dbg_ret(),.dbg_eip(),.dbg_upc());
// ---------------------------------------------------------------- who answers
wire wp; wire s_io=bio|binta, s_rom=!s_io&ba[24], s_abs=!s_io&!ba[24]&ba[23], s_vga=!s_io&(ba[24:17]==8'h05); wire s_ram=!s_io&!s_rom&!s_abs&!s_vga;
wire drop=bw&(s_rom|s_abs|(wp&s_ram&(ba[24:18]==7'h03)&(ba[17]==ba[16])));
reg [2:0] left; reg [1:0] own; wire busy=(left!=0);                   // a read on its way: own 0 core, 1 VGA window, 2 sound DMA
// boot ROM and absent memory
reg [31:0] rom[0:1023]; initial $readmemh(ROM_FILE,rom); reg [31:0] rq; reg [9:0] ra; reg [2:0] rn; reg rv1,rabs,rabs1; wire lacc=bv&!busy&(rn==0)&!rv1&(((s_rom|s_abs)&!bw)|drop);
always @(posedge clk) begin rq<=rom[ra]; rv1<=(rn!=0); rabs1<=rabs;
  if(lacc&!bw) begin ra<=ba[11:2]; rn<=bburst?3'd4:3'd1; rabs<=s_abs; end else if(rn!=0) begin rn<=rn-1'b1; ra<=ra+1'b1; end
  if(crst) begin rn<=0; rv1<=0; end end
// memory port: sound DMA first, then the VGA window or the core
wire dreq; wire [22:0] da; wire vreq,vwe; wire [15:0] va; wire [3:0] vbe; wire [31:0] vd; wire wack,wrv; wire [31:0] wq;
wire sd=dreq&!busy, sv=!sd&vreq&!busy, sc=!sd&bv&s_ram&!drop&!busy;
wire mack,mrv; wire mreq=sd|sv|sc; wire [31:0] mq; wire mwe=!sd&bw;
wire [22:2] ma= sd? da[22:2] : s_vga? {5'h1F,va} : ba[22:2];
wire f_req,f_ack,f_rv; wire [15:0] f_a; wire [1:0] f_t,f_rt;
dmem #(.CLK_HZ(CLK_HZ),.INIT_US(INIT_US)) ram(clk,rst,mrdy,mreq,mwe,bburst&!sd&s_ram,ma,s_vga?vbe:bbe,s_vga?vd:bd,mack,mrv,mq,f_req,{5'h1F,f_a},f_t,f_ack,f_rv,f_rt,sd_a,sd_ba,sd_cke,sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n,sd_dqm,sd_do,sd_oe,sd_di);
always @(posedge clk) begin
  if(mack&!mwe) begin own<=sd?2'd2:sv?2'd1:2'd0; left<=(sc&bburst)?3'd4:3'd1; end else if(mrv) left<=left-1'b1;
  if(crst) left<=0; end
wire iod; wire [31:0] ioq;
assign brdy=lacc|(sc&mack)|wack|(wrv&s_vga)|(iod&s_io);
assign brv=(mrv&(own==0))|rv1|(wrv&s_vga)|(iod&s_io&!bw);
assign bq= rv1? (rabs1?32'hFFFFFFFF:rq) : s_io? ioq : s_vga? wq : mq;
// ---------------------------------------------------------------- devices
wire [15:0] pa; wire [7:0] wb; wire iw,ir,vsel; wire [7:0] vq,sq; wire ssel,shold,sirq,virq,spk;
dvga vga(.clk(clk),.rst(crst),.io_wr(iw),.io_rd(ir),.io_a(pa[9:0]),.io_d(wb),.io_q(vq),.io_sel(vsel),.w_req(bv&s_vga&!(busy&(own==2))),.w_we(bw),.w_a(ba[16:2]),.w_be(bbe),.w_d(bd),.w_ack(wack),.w_rv(wrv),.w_q(wq),
  .c_req(vreq),.c_we(vwe),.c_a(va),.c_be(vbe),.c_d(vd),.c_ack(mack&sv),.c_rv(mrv&(own==1)),.c_q(mq),.f_req(f_req),.f_a(f_a),.f_t(f_t),.f_ack(f_ack),.f_rv(f_rv),.f_rt(f_rt),.f_q(mq),.irq(virq),
  .pclk(pclk),.prst(prst),.hs(hs),.vs(vs),.de(de),.rgb(rgb),.pol());
dio #(.CLK_HZ(CLK_HZ),.PIC2(PIC2),.UART(UART)) io(.clk(clk),.rst(crst),.valid(bv&s_io),.we(bw),.inta(binta),.a(ba[15:2]),.be(bbe),.wd(bd),.done(iod),.q(ioq),.intr(intr),.pa(pa),.wb(wb),.wr(iw),.rd(ir),
  .vga_s(vsel&(pa[15:10]==0)),.vga_q(vq),.snd_s(ssel),.snd_q(sq),.snd_hold(shold),.irq_snd(sirq),.irq_vga(virq),.ps_c(ps_c),.ps_d(ps_d),.ps_hold(ps_hold),.sck(sck),.mosi(mosi),.cs_n(cs_n),.miso(miso),.spk(spk),.a20(a20),.reboot(reboot),.wp(wp),.post(post),.txd(txd),.rxd(rxd));
generate if(SND) begin: gs
  dsb #(.CLK_HZ(CLK_HZ),.OPL(OPL)) snd(.clk(clk),.rst(crst),.pa(pa),.d(wb),.wr(iw),.rd(ir),.sel(ssel),.hold(shold),.q(sq),.irq(sirq),.dm_req(dreq),.dm_a(da),.dm_ack(mrv&(own==2)),.dm_q(mq[8*da[1:0]+:8]),
    .spk(spk),.oclk(oclk),.orst(1'b0),.pcm(pcm),.i2s_bck(i2s_bck),.i2s_ws(i2s_ws),.i2s_d(i2s_d));
end else begin assign ssel=0; assign shold=0; assign sq=8'hFF; assign sirq=0; assign dreq=0; assign da=0; assign pcm={3'd0,spk,12'd0}; assign i2s_bck=0; assign i2s_ws=0; assign i2s_d=spk; end endgenerate
endmodule
`default_nettype wire
