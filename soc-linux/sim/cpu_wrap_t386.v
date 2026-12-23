// CPU socket for t386 (cpu/rtl). A triple fault resets the machine, as the chip set of a PC does.
module cpu_wrap(input clk, input rst, output bv, output bw, output bio, output bburst, output binta, output [31:2] ba, output [3:0] bbe, output [31:0] bd, input brdy, input brv, input [31:0] bq, input intr, output shdn);
t386 u(.clk(clk),.rst(rst),.bv(bv),.bw(bw),.bio(bio),.bburst(bburst),.ba(ba),.bbe(bbe),.bd(bd),.brdy(brdy),.brv(brv),.bq(bq),.intr(intr),.nmi(1'b0),.binta(binta),.a20m(1'b0),.shdn(shdn),
 .dbg_ret(),.dbg_eip(),.dbg_upc());
endmodule
