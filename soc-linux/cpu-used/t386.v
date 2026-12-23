// t386.v : the t386 core with the basic ports, for a system with one bus master
// No bus errors, invalidations or LOCK; only the video window A0000h-BFFFFh is not cached; addresses are 25 bits wide (PW=13).
// A system that needs more takes t386_core.v, whose ports are the whole contract in ../../bus/contract.md
`default_nettype none

module t386 #(parameter PW=13, parameter LOCK=0)(
  input  wire        clk, input wire rst,
  output wire        bv, output wire bw, output wire bio, output wire bburst,     // bv with address and data until brdy; bburst = 4-word line read
  output wire [31:2] ba, output wire [3:0] bbe, output wire [31:0] bd,
  input  wire        brdy, input wire brv, input wire [31:0] bq,                  // read data on bq with brv
  input  wire        intr, input wire nmi,
  output wire        binta,                // high with bv for an interrupt acknowledge read, vector on bq[7:0]
  input  wire        a20m,                 // 1 forces physical address bit 20 to zero
  output wire        shdn,                 // shutdown (triple fault)
  output wire        dbg_ret, output wire [31:0] dbg_eip, output wire [10:0] dbg_upc);
wire [PW-1:0] pfn;
wire vid=pfn[PW-1:8]==0 && pfn[7:5]==3'b101;
t386_core #(.PW(PW),.LOCK(LOCK)) core(
  .clk(clk),.rst(rst),.bv(bv),.bw(bw),.bio(bio),.bburst(bburst),.ba(ba),.bbe(bbe),.bd(bd),.brdy(brdy),.brv(brv),.bq(bq),.binta(binta),.bnc(),.block(),.berr(1'b0),
  .ivv(1'b0),.iva(8'd0),.ivr(),.attr_pfn(pfn),.attr_nc(vid),.attr_ro(vid),.intr(intr),.nmi(nmi),.a20m(a20m),.shdn(shdn),.dbg_ret(dbg_ret),.dbg_eip(dbg_eip),.dbg_upc(dbg_upc));
endmodule
`default_nettype wire
