// Tang Nano 20K pads and clocks for dos_soc. CPU, bus and SDRAM run at 54 MHz (27 x 2, the same plan as the Linux machine);
// the picture has its own 25.2 MHz (27 x 14 / 3 / 5). The two sides share only the line buffer, the DAC and a few slow flags.
`default_nettype none
module top(input wire clk27, input wire s1,
  output wire [2:0] tmds_d_p, output wire [2:0] tmds_d_n, output wire tmds_c_p, output wire tmds_c_n,
  output wire i2s_bck, output wire i2s_ws, output wire i2s_d, output wire pa_en,
  inout wire ps2_c, input wire ps2_d, output wire sd_clk, output wire sd_cmd, input wire sd_dat0, output wire sd_dat3,
  output wire flash_cs_n, output wire flash_sck, output wire flash_mosi, input wire flash_miso, output wire uart_tx, input wire uart_rx, output wire [5:0] led_n,
  output wire O_sdram_clk, output wire O_sdram_cke, output wire O_sdram_cs_n, output wire O_sdram_cas_n, output wire O_sdram_ras_n, output wire O_sdram_wen_n, inout wire [31:0] IO_sdram_dq, output wire [10:0] O_sdram_addr, output wire [1:0] O_sdram_ba, output wire [3:0] O_sdram_dqm);
parameter SND=1, OPL=1, PIC2=0, UART=0;
wire clk,clkp,l1,l2,f126,pclk;
`ifdef CLK_64M8
localparam HZ=64800000, IDIV=4, FBDIV=11, ODIV=8;    // 27 x 12 / 5: the clock NESTang runs the same SDRAM at
`else
localparam HZ=54000000, IDIV=0, FBDIV=1, ODIV=16;
`endif
rPLL #(.FCLKIN("27"),.DEVICE("GW2AR-18C"),.DYN_IDIV_SEL("false"),.IDIV_SEL(IDIV),.DYN_FBDIV_SEL("false"),.FBDIV_SEL(FBDIV),.DYN_ODIV_SEL("false"),.ODIV_SEL(ODIV),.PSDA_SEL("1000"),.DYN_DA_EN("false"),.DUTYDA_SEL("1000"),
  .CLKOUT_FT_DIR(1'b1),.CLKOUTP_FT_DIR(1'b1),.CLKOUT_DLY_STEP(0),.CLKOUTP_DLY_STEP(0),.CLKFB_SEL("internal"),.CLKOUT_BYPASS("false"),.CLKOUTP_BYPASS("false"),.CLKOUTD_BYPASS("false"),.DYN_SDIV_SEL(2),.CLKOUTD_SRC("CLKOUT"),.CLKOUTD3_SRC("CLKOUT"))
  pll(.CLKOUT(clk),.CLKOUTP(clkp),.LOCK(l1),.CLKOUTD(),.CLKOUTD3(),.RESET(1'b0),.RESET_P(1'b0),.CLKIN(clk27),.CLKFB(1'b0),.FBDSEL(6'd0),.IDSEL(6'd0),.ODSEL(6'd0),.PSDA(4'd0),.DUTYDA(4'd0),.FDLY(4'd0));
rPLL #(.FCLKIN("27"),.DEVICE("GW2AR-18C"),.DYN_IDIV_SEL("false"),.IDIV_SEL(2),.DYN_FBDIV_SEL("false"),.FBDIV_SEL(13),.DYN_ODIV_SEL("false"),.ODIV_SEL(8),.PSDA_SEL("0000"),.DYN_DA_EN("false"),.DUTYDA_SEL("1000"),
  .CLKOUT_FT_DIR(1'b1),.CLKOUTP_FT_DIR(1'b1),.CLKOUT_DLY_STEP(0),.CLKOUTP_DLY_STEP(0),.CLKFB_SEL("internal"),.CLKOUT_BYPASS("false"),.CLKOUTP_BYPASS("false"),.CLKOUTD_BYPASS("false"),.DYN_SDIV_SEL(2),.CLKOUTD_SRC("CLKOUT"),.CLKOUTD3_SRC("CLKOUT"))
  pllv(.CLKOUT(f126),.CLKOUTP(),.LOCK(l2),.CLKOUTD(),.CLKOUTD3(),.RESET(1'b0),.RESET_P(1'b0),.CLKIN(clk27),.CLKFB(1'b0),.FBDSEL(6'd0),.IDSEL(6'd0),.ODSEL(6'd0),.PSDA(4'd0),.DUTYDA(4'd0),.FDLY(4'd0));
CLKDIV #(.DIV_MODE("5"),.GSREN("false")) div(.CLKOUT(pclk),.HCLKIN(f126),.RESETN(l2),.CALIB(1'b1));
assign O_sdram_clk=clkp;
reg [15:0] rc=0; reg rst=1; reg [1:0] sb; always @(posedge clk) begin sb<={sb[0],s1|!l1}; if(sb[1]) begin rc<=0; rst<=1; end else if(!rc[15]) rc<=rc+1'b1; else rst<=0; end
reg [2:0] pr=7; always @(posedge pclk) pr<={pr[1:0],!l2|rst}; reg oclk; always @(posedge pclk) oclk<=!oclk;
wire hs,vs,de; wire [17:0] rgb; wire [15:0] pcm; wire [9:0] tb,tg,tr; wire [31:0] d_o; wire oe; wire [7:0] post; wire hold; reg [1:0] pc,pd,rx; wire sck,mosi; wire [1:0] cs; wire txd;
always @(posedge clk) begin pc<={pc[0],ps2_c}; pd<={pd[0],ps2_d}; rx<={rx[0],uart_rx}; end
assign ps2_c= hold? 1'b0 : 1'bz; assign sd_clk=sck; assign flash_sck=sck; assign sd_cmd=mosi; assign flash_mosi=mosi; assign sd_dat3=cs[0]; assign flash_cs_n=cs[1]; assign pa_en=1'b1; assign uart_tx=txd; assign led_n=~{!rst,1'b0,post[3:0]};
dos_soc #(.CLK_HZ(HZ),.SND(SND),.OPL(OPL),.PIC2(PIC2),.UART(UART)) s(.clk(clk),.rst_in(rst),.pclk(pclk),.prst(pr[2]),.oclk(oclk),.hs(hs),.vs(vs),.de(de),.rgb(rgb),.pcm(pcm),.i2s_bck(i2s_bck),.i2s_ws(i2s_ws),.i2s_d(i2s_d),
  .ps_c(pc[1]),.ps_d(pd[1]),.ps_hold(hold),.sck(sck),.mosi(mosi),.cs_n(cs),.miso({flash_miso,sd_dat0}),.txd(txd),.rxd(rx[1]),.post(post),
  .sd_a(O_sdram_addr),.sd_ba(O_sdram_ba),.sd_cke(O_sdram_cke),.sd_cs_n(O_sdram_cs_n),.sd_ras_n(O_sdram_ras_n),.sd_cas_n(O_sdram_cas_n),.sd_we_n(O_sdram_wen_n),.sd_dqm(O_sdram_dqm),.sd_do(d_o),.sd_oe(oe),.sd_di(IO_sdram_dq));
assign IO_sdram_dq= oe? d_o : 32'bz;
`ifdef HDMI_AUDIO
dvia enc(.pcm(pcm),.clk(pclk),.rst(pr[2]),.de(de),.hs(hs),.vs(vs),.rgb(rgb),.b(tb),.g(tg),.r(tr));
`else
dvi enc(.clk(pclk),.rst(pr[2]),.de(de),.hs(hs),.vs(vs),.rgb(rgb),.b(tb),.g(tg),.r(tr));
`endif
wire [3:0] ser; ser10 s0(f126,pclk,pr[2],tb,ser[0]); ser10 s1_(f126,pclk,pr[2],tg,ser[1]); ser10 s2(f126,pclk,pr[2],tr,ser[2]); ser10 s3(f126,pclk,pr[2],10'b0000011111,ser[3]);
ELVDS_OBUF b0(.I(ser[0]),.O(tmds_d_p[0]),.OB(tmds_d_n[0])); ELVDS_OBUF b1(.I(ser[1]),.O(tmds_d_p[1]),.OB(tmds_d_n[1])); ELVDS_OBUF b2(.I(ser[2]),.O(tmds_d_p[2]),.OB(tmds_d_n[2])); ELVDS_OBUF b3(.I(ser[3]),.O(tmds_c_p),.OB(tmds_c_n));
endmodule
module ser10(input wire f, input wire p, input wire r, input wire [9:0] d, output wire q);
OSER10 #(.GSREN("false"),.LSREN("true")) o(.Q(q),.D0(d[0]),.D1(d[1]),.D2(d[2]),.D3(d[3]),.D4(d[4]),.D5(d[5]),.D6(d[6]),.D7(d[7]),.D8(d[8]),.D9(d[9]),.PCLK(p),.FCLK(f),.RESET(r));
endmodule
`default_nettype wire
