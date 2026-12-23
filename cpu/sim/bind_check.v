// attaches the bus checker of ../bus/rtl/nb_check.v to every core (build.sh with CHECK=<path of nb_check.v>)
bind t386_core nb_check #(.NAME("cpu")) u_chk(.clk(clk),.rst(rst),.bv(bv),.bw(bw),.bio(bio),.bburst(bburst),.binta(binta),.bnc(bnc),.block(block),
  .ba(ba),.bbe(bbe),.bd(bd),.brdy(brdy),.brv(brv),.berr(berr),.errs());
