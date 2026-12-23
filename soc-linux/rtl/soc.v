// t386 minimum machine: native core bus (contract v1) -> SDRAM, BIOS ROM and one I/O decoder with four devices.
`default_nettype none
// ---------------------------------------------------------------- I/O side: every device sits behind this one decoder
module soc_io #(parameter CLK_HZ=54000000)(input wire clk, input wire rst,
  // one I/O or interrupt-acknowledge request at a time; valid is held until done
  input wire valid, input wire we, input wire inta, input wire [15:2] a, input wire [3:0] be, input wire [31:0] wd, output reg done, output reg [31:0] q, output wire intr,
  output wire txd, input wire rxd, output wire f_cs_n, output wire f_sck, output wire f_mosi, input wire f_miso, output reg [7:0] post, output reg reboot);
// Devices are eight bits wide: walk the enabled byte lanes one at a time, as a PC bus does.
reg [2:0] st; reg [1:0] ln; wire [15:0] pa={a,ln}; wire [7:0] wb= ln==0?wd[7:0]:ln==1?wd[15:8]:ln==2?wd[23:16]:wd[31:24];
wire spi_busy; wire [31:0] spi_q; wire stream=(a=={14'h0039}); // E4
wire is_spi=(a[15:2]==14'h0038); wire go= st==1 && be[ln] && !(is_spi&&spi_busy); wire wr=go&we, rd=go&!we;
wire s_pic=(pa[15:1]==15'h0010), s_pit=(pa[15:2]==14'h0010), s_uart=(pa[15:3]==13'h007F), s_rtc=(pa==16'h0071);
wire [7:0] q_pic,q_pit,q_uart,vec; wire t0,u_irq;
pic8259 u_pic(clk,rst,wr&s_pic,pa[0],wb,q_pic,{3'd0,u_irq,3'd0,t0},intr,st==3,vec);
pit8254 #(CLK_HZ) u_pit(clk,rst,wr&s_pit,rd&s_pit,pa[1:0],wb,q_pit,t0);
uart16450 #(CLK_HZ) u_uart(clk,rst,wr&s_uart,rd&s_uart,pa[2:0],wb,q_uart,u_irq,txd,rxd);
spiflash u_spi(clk,rst,wr&is_spi&(ln==0),wr&is_spi&(ln==1),st==2&!spi_busy,wb,spi_q,spi_busy,f_cs_n,f_sck,f_mosi,f_miso);
wire [7:0] rb= s_pic?q_pic: s_pit?q_pit: s_uart?q_uart: is_spi?spi_q[7:0]: s_rtc?8'h00 : 8'hFF; // no RTC: 71h must not read as FF
always @(posedge clk) begin
  done<=0; reboot<=0;
  case(st)
  0: if(valid&&!done) begin ln<=0; q<=32'hFFFFFFFF; st<= inta?3 : (stream&&!we)?2 : 1; end
  1: if(go||!be[ln]) begin
       if(rd) case(ln) 0:q[7:0]<=rb; 1:q[15:8]<=rb; 2:q[23:16]<=rb; 3:q[31:24]<=rb; endcase
       if(wr&&pa==16'h0080) post<=wb; if(wr&&pa==16'h0092&&wb[0]) reboot<=1;
       ln<=ln+1'b1; if(ln==3) begin st<=0; done<=1; end end
  2: if(!spi_busy) begin q<=spi_q; st<=0; done<=1; end
  3: begin q[7:0]<=vec; st<=0; done<=1; end
  default: st<=0; endcase
  if(rst) begin st<=0; done<=0; post<=0; reboot<=0; end
end
endmodule
// ---------------------------------------------------------------- bus: memory, ROM and I/O
module soc_bus #(parameter ROM_FILE="bios.hex", CLK_HZ=54000000)(input wire clk, input wire rst,
  input wire bv, input wire bw, input wire bio, input wire bburst, input wire binta, input wire [31:2] ba, input wire [3:0] bbe, input wire [31:0] bd, output wire brdy, output wire brv, output wire [31:0] bq,
  output wire m_req, output wire m_wr, output wire m_burst, output wire [22:2] m_a, output wire [3:0] m_be, output wire [31:0] m_wd, input wire m_ack, input wire m_rv, input wire [31:0] m_q,
  output wire io_v, output wire io_we, output wire io_inta, output wire [15:2] io_a, output wire [3:0] io_be, output wire [31:0] io_wd, input wire io_done, input wire [31:0] io_q);
// The ROM answers at 000FF000-000FFFFF and at the top of the address space (bit 24 is set in every address above 16 MB that
// the core can form). RAM is 8 MB; 8-16 MB reads as FFFFFFFF and ignores writes.
wire s_rom=!bio&&(ba[24]||ba[24:12]==13'h00FF), s_abs=!bio&&!ba[24]&&ba[23]; wire s_ram=!bio&&!s_rom&&!s_abs;
reg [31:0] rom[0:1023]; initial $readmemh(ROM_FILE,rom); reg [31:0] rq; reg [9:0] ra; reg [2:0] rn; reg rv1,rabs,busy; reg rabs1;
wire idle=!busy; wire lacc=bv&&idle&&(s_rom||s_abs);     // accepted by the ROM / absent-memory side
assign m_req=bv&&idle&&s_ram; assign m_wr=bw; assign m_burst=bburst; assign m_a=ba[22:2]; assign m_be=bbe; assign m_wd=bd;
assign io_v=bv&&idle&&(bio||binta); assign io_we=bw; assign io_inta=binta; assign io_a=ba[15:2]; assign io_be=bbe; assign io_wd=bd;
assign brdy=(m_req&m_ack)|lacc|(io_v&io_done);
assign brv=m_rv|rv1|(io_v&io_done&!bw);
assign bq= m_rv?m_q : rv1?(rabs1?32'hFFFFFFFF:rq) : io_q;
reg [2:0] mleft;
always @(posedge clk) begin
  rq<=rom[ra]; rv1<=(rn!=0); rabs1<=rabs;
  if(lacc&&!bw) begin ra<=ba[11:2]; rn<=bburst?3'd4:3'd1; rabs<=s_abs; busy<=1; end
  else if(rn!=0) begin rn<=rn-1'b1; ra<=ra+1'b1; if(rn==1) busy<=0; end
  if(m_req&&m_ack&&!bw) begin busy<=1; mleft<=bburst?3'd4:3'd1; end
  else if(m_rv) begin mleft<=mleft-1'b1; if(mleft==1) busy<=0; end
  if(rst) begin rn<=0; busy<=0; rv1<=0; mleft<=0; end
end
endmodule
// ---------------------------------------------------------------- the machine without pads and PLL
module soc #(parameter CLK_HZ=54000000, ROM_FILE="bios.hex", INIT_US=200)(input wire clk, input wire rst_in,
  output wire txd, input wire rxd, output wire f_cs_n, output wire f_sck, output wire f_mosi, input wire f_miso, output wire [7:0] post,
  output wire [10:0] sd_a, output wire [1:0] sd_ba, output wire sd_cke, output wire sd_cs_n, output wire sd_ras_n, output wire sd_cas_n, output wire sd_we_n, output wire [3:0] sd_dqm, output wire [31:0] sd_do, output wire sd_oe, input wire [31:0] sd_di);
wire reboot,shdn,mem_ready; reg rst=1,crst=1; always @(posedge clk) rst<=rst_in|reboot|(shdn&!crst); always @(posedge clk) crst<=rst|!mem_ready;
wire bv,bw,bio,bburst,binta,brdy,brv,intr; wire [31:2] ba; wire [3:0] bbe; wire [31:0] bd,bq;
cpu_wrap u_cpu(.clk(clk),.rst(crst),.bv(bv),.bw(bw),.bio(bio),.bburst(bburst),.binta(binta),.ba(ba),.bbe(bbe),.bd(bd),.brdy(brdy),.brv(brv),.bq(bq),.intr(intr),.shdn(shdn));
wire m_req,m_wr,m_burst,m_ack,m_rv; wire [22:2] m_a; wire [3:0] m_be; wire [31:0] m_wd,m_q; wire io_v,io_we,io_inta,io_done; wire [15:2] io_a; wire [3:0] io_be; wire [31:0] io_wd,io_q;
soc_bus #(ROM_FILE,CLK_HZ) u_bus(clk,crst,bv,bw,bio,bburst,binta,ba,bbe,bd,brdy,brv,bq,m_req,m_wr,m_burst,m_a,m_be,m_wd,m_ack,m_rv,m_q,io_v,io_we,io_inta,io_a,io_be,io_wd,io_done,io_q);
sdram #(.CLK_HZ(CLK_HZ),.INIT_US(INIT_US)) u_ram(clk,rst,m_req,m_wr,m_burst,m_a,m_be,m_wd,m_ack,m_rv,m_q,mem_ready,sd_a,sd_ba,sd_cke,sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n,sd_dqm,sd_do,sd_oe,sd_di);
soc_io #(CLK_HZ) u_io(clk,crst,io_v,io_we,io_inta,io_a,io_be,io_wd,io_done,io_q,intr,txd,rxd,f_cs_n,f_sck,f_mosi,f_miso,post,reboot);
endmodule
`default_nettype wire
