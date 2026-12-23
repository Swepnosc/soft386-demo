// top.v for t386_core with every bus feature: 29 address bits, LOCK, bus errors, invalidation and the memory map of ../../bus/rtl/t386_memmap.v
module top(input wire clk, input wire rst_n, input wire si, output reg so, output reg [2:0] led);
reg [39:0] sh; always @(posedge clk) sh<={sh[38:0],si}; reg rst; always @(posedge clk) rst<=!rst_n;
reg [31:0] bq; reg brdy,brv,intr,nmi,a20m; always @(posedge clk) begin bq<=sh[31:0]; {a20m,brdy,brv,intr,nmi}<={sh[37],sh[35:32]}; end
wire bv,bw,bio,bb,inta,ret,shdn; wire [31:2] ba; wire [3:0] be; wire [31:0] bd,eip; wire [10:0] upc;
wire [16:0] pfn; wire nc,ro,ivr,bnc,block; t386_memmap #(.PW(17)) mm(.pfn(pfn),.nc(nc),.ro(ro));
t386_core #(.PW(17),.LOCK(1)) u(.bnc(bnc),.block(block),.berr(sh[38]),.ivv(sh[39]),.iva(sh[15:8]),.ivr(ivr),.attr_pfn(pfn),.attr_nc(nc),.attr_ro(ro),
  .clk(clk),.rst(rst),.bv(bv),.bw(bw),.bio(bio),.bburst(bb),.ba(ba),.bbe(be),.bd(bd),.brdy(brdy),.brv(brv),.bq(bq),.intr(intr),.nmi(nmi),.binta(inta),.a20m(a20m),.shdn(shdn),.dbg_ret(ret),.dbg_eip(eip),.dbg_upc(upc));
reg [70:0] o; always @(posedge clk) begin o<= sh[36]? {shdn,ba,be,bd,bv,bw,bio,bb} : o<<1; so<=o[70]; led<={inta^bnc,ret^ivr,bv^block}; end
endmodule
