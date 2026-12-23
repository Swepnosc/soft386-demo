// t386_core.v : horizontally microcoded i386 core for GW2AR-18, every feature of the native bus contract
// 72-bit uop, 3-stage micro-pipeline: S0 uop ROM, S1 register read and branch, S2 execute and commit. Unified 8 KB 2-way VIPT cache, 512-entry TLB, page walker.
//
//   t386_front ---- q_* ----> t386_seq ---- A B e_* ----> t386_exec      flags, mode, events, jumps back to t386_front
//    fetch, decode             S0, S1, registers          t386_muldiv
//        |                                                t386_mem  --- cache, TLB, walker, traps
//        +---- ia, ipfn -----------------------------------> |
//                                                         t386_biu  --- native bus       t386_dbg watches both sides for DR0-3
//
// t386.v wraps this module for a system that needs only the basic ports. The contract is ../../bus/contract.md
//   PW    page frame bits: 17 = 4 GB folded to 29 bits (0-256 MB and F0000000h-FFFFFFFFh), 13 = 32 MB
//   LOCK  1: a locked read goes to the bus and block stays high until the last write. 0: block is never needed (one master)
`default_nettype none

module t386_core #(parameter PW=17, parameter LOCK=1)(
  input  wire        clk, input wire rst,
  // native bus: bv with address and data until brdy; read data on bq with brv; bburst = 4-word line read
  output wire        bv, output wire bw, output wire bio, output wire bburst,
  output wire [31:2] ba, output wire [3:0] bbe, output wire [31:0] bd,
  input  wire        brdy, input wire brv, input wire [31:0] bq,
  output wire        binta,                // with bv: interrupt acknowledge read, vector on bq[7:0]
  output wire        bnc,                  // with bv: the address is outside the cacheable map
  output wire        block,                // LOCK: from the locked read to the last write
  input  wire        berr,                 // with brv: this word failed; the line stays invalid, the program sees no exception
  // another master wrote this line; taken when ivr is high
  input  wire        ivv, input wire [11:4] iva, output wire ivr,
  // memory map of the system, combinational: frame of the access, answered with not cacheable and read only (writes do not change the cache)
  output wire [PW-1:0] attr_pfn, input wire attr_nc, input wire attr_ro,
  input  wire        intr, input wire nmi,
  input  wire        a20m,                 // 1 forces physical address bit 20 to zero
  output wire        shdn,                 // shutdown (triple fault)
  output wire        dbg_ret, output wire [31:0] dbg_eip, output wire [10:0] dbg_upc);

// from front
wire [31:0] fa, dstart, q_disp, q_imm, q_next, q_btgt, q_start;
wire ifu, ifp, ddgo, rdx, early, qv, dd_st, q_hb, q_hi, q_a32, q_o32, q_m, q_ej, q_jb, q_lk, d_drn, iwreq, f_tlreq, i_req;
wire [1:0] ifo, q_sz, q_sc, q_rep; wire [2:0] q_rm, q_reg, q_base, q_idx, q_seg; wire [3:0] q_alu, q_cc; wire [10:0] q_ent; wire [9:0] ia;
wire [PW-1:0] ipfn, ifpn;
// from seq
wire [4:0] u_cn; wire [7:0] u_im, e_im;
wire dgo, iack, ejok, e_lk, x_hb, x_a32, x_o32, x_m, s2v, e_rs, e_we, e_stk, e_dt, e_sup, e_jb, e_hidx, e_a16, s2ok; wire [2:0] x_base, e_me, e_ag;
wire [1:0] x_rep, e_sz, e_fl, e_sc; wire [3:0] x_cc, e_sgi, e_al, e_cc; wire [31:0] A, B, e_sb, e_sl, e_off; wire [5:0] e_ms;
wire [15:0] e_sa;
// from exec
wire pe, pg, vm, csd, f_cf, f_df, f_rf, nss, ssbk, ssn, prot, inh, halt, ev, redir, jx, cv, rf_we, ti, sgw, sgw_lw, msA, jtk, jbad, xl_chg, ev_end;
wire [1:0] cpl, f_iopl, ic; wire [3:0] cr0m; wire [17:0] eflags; wire [31:0] csb, csl, res, sgw_b, sgw_l, alu, jt, linj; wire [PW-1:0] cr3p;
wire [15:0] sgw_a; wire [5:0] dbs;
// from muldiv
wire ubusy, ustart, sh_l, sh_nf, shz, mov, sh_cf; wire [32:0] dR; wire [31:0] dQ, shr_res;
// from mem
wire trap, s2busy, wif, wkg, isW, io, wr, io_ia, tli, tq_hi, cclrb, ivgo, upd, ihit, pb_busy, iw_ack, iw_done, iw_flt, wbv, wbn, wbl, fstk, d_req, unc_r, nc_r, lk_r, dacc;
wire [10:0] tvec; wire [31:0] mdr, ea, lin, ent, ic_q, wrot, wbd, flin; wire [35:0] tq; wire [9:0] pal; wire [3:0] lbe, wbe, wbb;
wire [31:2] wba; wire [2:0] fcode; wire [PW-1:0] dpfn_r;
// from dbg
wire dhp, q_cbp, q_gd, bpw, ckw; wire [3:0] q_bp, dh;
// from biu
wire fillw, tagw, fway, fillb, wb_acc, d_ret, d_acc, bfi, i_acc, fdone; wire [31:0] fillq; wire [9:0] fia; wire [PW:0] tagd;

t386_front #(.PW(PW)) u_front(
  .clk(clk),.rst(rst),.a20m(a20m),.dgo(dgo),.ejok(ejok),.pg(pg),.vm(vm),.csd(csd),.cpl(cpl),.f_iopl(f_iopl),.csl(csl),.prot(prot),.redir(redir),
  .jx(jx),.jt(jt),.jbad(jbad),.linj(linj),.xl_chg(xl_chg),.wif(wif),.ent(ent),.tq(tq),.tli(tli),.tq_hi(tq_hi),.cclrb(cclrb),.upd(upd),.ihit(ihit),
  .ic_q(ic_q),.pb_busy(pb_busy),.iw_ack(iw_ack),.iw_done(iw_done),.iw_flt(iw_flt),.bfi(bfi),.i_acc(i_acc),.fdone(fdone),.ckw(ckw),.fa(fa),
  .ifu(ifu),.ifp(ifp),.ifo(ifo),.ddgo(ddgo),.dstart(dstart),.rdx(rdx),.early(early),.qv(qv),.dd_st(dd_st),.q_rm(q_rm),.q_reg(q_reg),
  .q_base(q_base),.q_idx(q_idx),.q_seg(q_seg),.q_sz(q_sz),.q_sc(q_sc),.q_rep(q_rep),.q_hb(q_hb),.q_hi(q_hi),.q_a32(q_a32),.q_o32(q_o32),
  .q_m(q_m),.q_ej(q_ej),.q_jb(q_jb),.q_lk(q_lk),.q_disp(q_disp),.q_imm(q_imm),.q_next(q_next),.q_btgt(q_btgt),.q_start(q_start),
  .q_alu(q_alu),.q_cc(q_cc),.q_ent(q_ent),.d_drn(d_drn),.iwreq(iwreq),.f_tlreq(f_tlreq),.ia(ia),.ipfn(ipfn),.i_req(i_req),.ifpn(ifpn));
t386_seq u_seq(
  .clk(clk),.rst(rst),.dbg_ret(dbg_ret),.dbg_eip(dbg_eip),.dbg_upc(dbg_upc),.fa(fa),.ifu(ifu),.ifp(ifp),.ifo(ifo),.early(early),.qv(qv),
  .q_rm(q_rm),.q_reg(q_reg),.q_base(q_base),.q_idx(q_idx),.q_seg(q_seg),.q_sz(q_sz),.q_sc(q_sc),.q_rep(q_rep),.q_hb(q_hb),.q_hi(q_hi),
  .q_a32(q_a32),.q_o32(q_o32),.q_m(q_m),.q_ej(q_ej),.q_jb(q_jb),.q_lk(q_lk),.q_disp(q_disp),.q_imm(q_imm),.q_next(q_next),.q_btgt(q_btgt),
  .q_start(q_start),.q_alu(q_alu),.q_cc(q_cc),.q_ent(q_ent),.pe(pe),.pg(pg),.cpl(cpl),.cr0m(cr0m),.f_df(f_df),.f_rf(f_rf),.eflags(eflags),
  .nss(nss),.ssbk(ssbk),.ssn(ssn),.inh(inh),.halt(halt),.ic(ic),.ev(ev),.redir(redir),.jx(jx),.cv(cv),.res(res),.rf_we(rf_we),.ti(ti),
  .sgw(sgw),.sgw_lw(sgw_lw),.sgw_b(sgw_b),.sgw_l(sgw_l),.sgw_a(sgw_a),.jbad(jbad),.dbs(dbs),.ubusy(ubusy),.ustart(ustart),.dR(dR),.dQ(dQ),
  .shr_res(shr_res),.trap(trap),.s2busy(s2busy),.tvec(tvec),.mdr(mdr),.fcode(fcode),.flin(flin),.q_cbp(q_cbp),.q_gd(q_gd),.bpw(bpw),
  .u_cn(u_cn),.u_im(u_im),.dgo(dgo),.iack(iack),.ejok(ejok),.e_lk(e_lk),.x_base(x_base),.x_rep(x_rep),.x_hb(x_hb),.x_a32(x_a32),.x_o32(x_o32),
  .x_m(x_m),.x_cc(x_cc),.s2v(s2v),.e_sz(e_sz),.e_sgi(e_sgi),.A(A),.B(B),.e_al(e_al),.e_fl(e_fl),.e_me(e_me),.e_ag(e_ag),.e_rs(e_rs),
  .e_we(e_we),.e_ms(e_ms),.e_im(e_im),.e_sb(e_sb),.e_sl(e_sl),.e_sa(e_sa),.e_stk(e_stk),.e_dt(e_dt),.e_sup(e_sup),.e_jb(e_jb),
  .e_hidx(e_hidx),.e_off(e_off),.e_sc(e_sc),.e_a16(e_a16),.e_cc(e_cc),.s2ok(s2ok));
t386_exec #(.PW(PW)) u_exec(
  .clk(clk),.rst(rst),.intr(intr),.nmi(nmi),.shdn(shdn),.q_btgt(q_btgt),.u_cn(u_cn),.u_im(u_im),.dgo(dgo),.iack(iack),.x_base(x_base),
  .x_rep(x_rep),.x_hb(x_hb),.x_a32(x_a32),.x_o32(x_o32),.x_m(x_m),.x_cc(x_cc),.s2v(s2v),.e_sz(e_sz),.e_sgi(e_sgi),.A(A),.B(B),.e_al(e_al),
  .e_fl(e_fl),.e_rs(e_rs),.e_we(e_we),.e_ms(e_ms),.e_im(e_im),.e_sa(e_sa),.e_cc(e_cc),.s2ok(s2ok),.sh_l(sh_l),.sh_nf(sh_nf),.shz(shz),
  .mov(mov),.sh_cf(sh_cf),.trap(trap),.s2busy(s2busy),.ea(ea),.fstk(fstk),.dhp(dhp),.q_cbp(q_cbp),.q_gd(q_gd),.q_bp(q_bp),.dh(dh),.pe(pe),
  .pg(pg),.vm(vm),.csd(csd),.cpl(cpl),.cr0m(cr0m),.f_cf(f_cf),.f_df(f_df),.f_rf(f_rf),.f_iopl(f_iopl),.eflags(eflags),.csb(csb),.csl(csl),
  .cr3p(cr3p),.nss(nss),.ssbk(ssbk),.ssn(ssn),.prot(prot),.inh(inh),.halt(halt),.ic(ic),.ev(ev),.redir(redir),.jx(jx),.cv(cv),.res(res),
  .rf_we(rf_we),.ti(ti),.sgw(sgw),.sgw_lw(sgw_lw),.sgw_b(sgw_b),.sgw_l(sgw_l),.sgw_a(sgw_a),.alu(alu),.msA(msA),.jtk(jtk),.jt(jt),
  .jbad(jbad),.linj(linj),.dbs(dbs),.xl_chg(xl_chg),.ev_end(ev_end));
t386_muldiv u_muldiv(
  .clk(clk),.rst(rst),.s2v(s2v),.e_sz(e_sz),.A(A),.B(B),.e_al(e_al),.e_ms(e_ms),.s2ok(s2ok),.f_cf(f_cf),.msA(msA),.ubusy(ubusy),
  .ustart(ustart),.sh_l(sh_l),.sh_nf(sh_nf),.shz(shz),.dR(dR),.dQ(dQ),.mov(mov),.shr_res(shr_res),.sh_cf(sh_cf));
t386_mem #(.PW(PW),.LOCK(LOCK)) u_mem(
  .bpw(bpw),
  .clk(clk),.rst(rst),.bq(bq),.a20m(a20m),.ivv(ivv),.iva(iva),.attr_nc(attr_nc),.attr_ro(attr_ro),.ivr(ivr),.attr_pfn(attr_pfn),.fa(fa),
  .rdx(rdx),.iwreq(iwreq),.f_tlreq(f_tlreq),.ia(ia),.ipfn(ipfn),.e_lk(e_lk),.s2v(s2v),.e_sz(e_sz),.A(A),.B(B),.e_me(e_me),.e_ag(e_ag),
  .e_ms(e_ms),.e_sb(e_sb),.e_sl(e_sl),.e_sa(e_sa),.e_stk(e_stk),.e_dt(e_dt),.e_sup(e_sup),.e_jb(e_jb),.e_hidx(e_hidx),.e_off(e_off),
  .e_sc(e_sc),.e_a16(e_a16),.s2ok(s2ok),.pe(pe),.pg(pg),.cpl(cpl),.cr3p(cr3p),.prot(prot),.alu(alu),.jtk(jtk),.jbad(jbad),.fillw(fillw),
  .tagw(tagw),.fillq(fillq),.fia(fia),.fway(fway),.tagd(tagd),.fillb(fillb),.wb_acc(wb_acc),.d_ret(d_ret),.d_acc(d_acc),.trap(trap),
  .s2busy(s2busy),.tvec(tvec),.mdr(mdr),.ea(ea),.lin(lin),.wif(wif),.ent(ent),.wkg(wkg),.isW(isW),.io(io),.wr(wr),.io_ia(io_ia),.tq(tq),
  .tli(tli),.tq_hi(tq_hi),.pal(pal),.cclrb(cclrb),.ivgo(ivgo),.upd(upd),.ihit(ihit),.ic_q(ic_q),.pb_busy(pb_busy),.iw_ack(iw_ack),.iw_done(iw_done),
  .iw_flt(iw_flt),.wrot(wrot),.lbe(lbe),.wbe(wbe),.wbv(wbv),.wbn(wbn),.wbl(wbl),.wba(wba),.wbb(wbb),.wbd(wbd),.fstk(fstk),.fcode(fcode),
  .flin(flin),.d_req(d_req),.dpfn_r(dpfn_r),.unc_r(unc_r),.nc_r(nc_r),.lk_r(lk_r),.dacc(dacc));
t386_dbg u_dbg(
  .clk(clk),.rst(rst),.ddgo(ddgo),.dstart(dstart),.qv(qv),.dd_st(dd_st),.d_drn(d_drn),.dgo(dgo),.iack(iack),.e_sgi(e_sgi),.csb(csb),
  .inh(inh),.sgw(sgw),.sgw_b(sgw_b),.sgw_l(sgw_l),.ev_end(ev_end),.trap(trap),.lin(lin),.isW(isW),.lbe(lbe),.dacc(dacc),.dhp(dhp),
  .q_cbp(q_cbp),.q_gd(q_gd),.bpw(bpw),.ckw(ckw),.q_bp(q_bp),.dh(dh));
t386_biu #(.PW(PW)) u_biu(
  .clk(clk),.rst(rst),.brdy(brdy),.brv(brv),.bq(bq),.berr(berr),.iva(iva),.bv(bv),.bw(bw),.bio(bio),.bburst(bburst),.ba(ba),.bbe(bbe),
  .bd(bd),.binta(binta),.bnc(bnc),.block(block),.fa(fa),.rdx(rdx),.i_req(i_req),.ifpn(ifpn),.trap(trap),.lin(lin),.wkg(wkg),.io(io),
  .wr(wr),.io_ia(io_ia),.pal(pal),.ivgo(ivgo),.wrot(wrot),.wbe(wbe),.wbv(wbv),.wbn(wbn),.wbl(wbl),.wba(wba),.wbb(wbb),.wbd(wbd),
  .d_req(d_req),.dpfn_r(dpfn_r),.unc_r(unc_r),.nc_r(nc_r),.lk_r(lk_r),.fillw(fillw),.tagw(tagw),.fillq(fillq),.fia(fia),.fway(fway),
  .tagd(tagd),.fillb(fillb),.wb_acc(wb_acc),.d_ret(d_ret),.d_acc(d_acc),.bfi(bfi),.i_acc(i_acc),.fdone(fdone));
endmodule
`default_nettype wire
