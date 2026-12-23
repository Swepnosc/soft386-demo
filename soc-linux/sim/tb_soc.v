/* verilator lint_off MULTITOP */
// Simulation top: the SoC with chip models on its pins. FASTINIT shortens the SDRAM power-up wait only.
`ifndef CLKHZ
`define CLKHZ 54000000
`endif
module tb_soc(input clk, input rst, input rxd, output txd, output [7:0] post);
wire [10:0] a; wire [1:0] ba; wire cke,cs,ras,cas,we,oe,fcs,fck,fmo,fmi; wire [3:0] dqm; wire [31:0] d_o,d_i;
soc #(.CLK_HZ(`CLKHZ),.ROM_FILE("bios.hex"),.INIT_US(2)) s(clk,rst,txd,rxd,fcs,fck,fmo,fmi,post,a,ba,cke,cs,ras,cas,we,dqm,d_o,oe,d_i);
sdram_model ram(!clk,cke,cs,ras,cas,we,ba,a,dqm,d_o,oe,d_i);
flash_model fl(fcs,fck,fmo,fmi);
endmodule
