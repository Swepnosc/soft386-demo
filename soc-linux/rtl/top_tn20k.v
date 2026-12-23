// Tang Nano 20K top level: 27 MHz oscillator -> 54 MHz, embedded SDRAM, configuration flash, BL616 serial port.
`default_nettype none
module top(input wire clk27, input wire s1, output wire uart_tx, input wire uart_rx, output wire flash_cs_n, output wire flash_sck, output wire flash_mosi, input wire flash_miso, output wire [5:0] led_n,
  // these names are the ones that tie the pads to the SDRAM die in the package
  output wire O_sdram_clk, output wire O_sdram_cke, output wire O_sdram_cs_n, output wire O_sdram_cas_n, output wire O_sdram_ras_n, output wire O_sdram_wen_n, inout wire [31:0] IO_sdram_dq, output wire [10:0] O_sdram_addr, output wire [1:0] O_sdram_ba, output wire [3:0] O_sdram_dqm);
wire clk,clkp,lock;
`ifdef CLK_40M5
localparam HZ=40500000; localparam IDIV=1,FBDIV=2;   // 27/2*3, VCO 648 MHz: for the -noalu build, which does not reach 54 MHz
`else
localparam HZ=54000000; localparam IDIV=0,FBDIV=1;   // 27*2, VCO 864 MHz
`endif
rPLL #(.FCLKIN("27"),.DEVICE("GW2AR-18C"),.DYN_IDIV_SEL("false"),.IDIV_SEL(IDIV),.DYN_FBDIV_SEL("false"),.FBDIV_SEL(FBDIV),.DYN_ODIV_SEL("false"),.ODIV_SEL(16),.PSDA_SEL("1000"),.DYN_DA_EN("false"),.DUTYDA_SEL("1000"),
  .CLKOUT_FT_DIR(1'b1),.CLKOUTP_FT_DIR(1'b1),.CLKOUT_DLY_STEP(0),.CLKOUTP_DLY_STEP(0),.CLKFB_SEL("internal"),.CLKOUT_BYPASS("false"),.CLKOUTP_BYPASS("false"),.CLKOUTD_BYPASS("false"),.DYN_SDIV_SEL(2),.CLKOUTD_SRC("CLKOUT"),.CLKOUTD3_SRC("CLKOUT"))
  pll(.CLKOUT(clk),.CLKOUTP(clkp),.LOCK(lock),.CLKOUTD(),.CLKOUTD3(),.RESET(1'b0),.RESET_P(1'b0),.CLKIN(clk27),.CLKFB(1'b0),.FBDSEL(6'd0),.IDSEL(6'd0),.ODSEL(6'd0),.PSDA(4'd0),.DUTYDA(4'd0),.FDLY(4'd0));
assign O_sdram_clk=clkp;                        // CLKOUTP = CLKOUT + 180 degrees: the chip clocks in the middle of the data eye
reg [15:0] rc=0; reg rst=1; reg [1:0] sb; always @(posedge clk) begin sb<={sb[0],s1|!lock}; if(sb[1]) begin rc<=0; rst<=1; end else if(!rc[15]) rc<=rc+1'b1; else rst<=0; end
wire [31:0] d_o; wire oe; wire [7:0] post; wire txd; reg [1:0] rx; always @(posedge clk) rx<={rx[0],uart_rx};
soc #(.CLK_HZ(HZ),.ROM_FILE("bios.hex")) s(clk,rst,txd,rx[1],flash_cs_n,flash_sck,flash_mosi,flash_miso,post,
  O_sdram_addr,O_sdram_ba,O_sdram_cke,O_sdram_cs_n,O_sdram_ras_n,O_sdram_cas_n,O_sdram_wen_n,O_sdram_dqm,d_o,oe,IO_sdram_dq);
assign IO_sdram_dq= oe?d_o:32'bz; assign uart_tx=txd; assign led_n=~{!rst,txd,post[3:0]};
endmodule
`default_nettype wire
