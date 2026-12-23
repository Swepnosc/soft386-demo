// How lockstep.cpp looks into the core. Names follow cpu/rtl, where t386_core is split into parts; dut_t386.vlt makes them visible.
#pragma once
#define U(n) tb_soc__DOT__s__DOT__u_cpu__DOT__u__DOT__core__DOT__##n
#define DUT_DGO(r) ((r)->U(u_seq__DOT__dgo))
#define DUT_IACK(r) ((r)->U(u_seq__DOT__iack))
#define DUT_ADV1(r) ((r)->U(u_seq__DOT__adv1))
#define DUT_KILL(r) ((r)->U(u_seq__DOT__kill1))
#define DUT_XSTART(r) ((r)->U(u_seq__DOT__x_start))
// ic is an output of t386_exec. Verilator 5.020 keeps it under its name in t386_core, 5.054 under its name in t386_exec: take the one that is there
template<class R> static auto dut_ic(R*r,int)->decltype((int)r->U(ic)){ return (int)r->U(ic); }
template<class R> static auto dut_ic(R*r,long)->decltype((int)r->U(u_exec__DOT__ic)){ return (int)r->U(u_exec__DOT__ic); }
#define DUT_IC(r) dut_ic(r,0)
#define IO(n) tb_soc__DOT__s__DOT__u_bus__DOT__##n
#define DUT_IO_DONE(r) ((r)->IO(io_v)&&(r)->IO(io_done))
#define DUT_IO_INTA(r) ((r)->IO(io_inta))
#define DUT_IO_WE(r) ((r)->IO(io_we))
#define DUT_IO_A(r) ((r)->IO(io_a))
#define DUT_IO_BE(r) ((r)->IO(io_be))
#define DUT_IO_WD(r) ((r)->IO(io_wd))
#define DUT_IO_Q(r) ((r)->IO(io_q))
template<class R> static uint32_t dut_row(R*r,int n){ return (uint32_t)r->tb_soc__DOT__s__DOT__u_cpu__DOT__u__DOT__core__DOT__u_seq__DOT__rf__BRA__0__KET____DOT__l2__DOT__m[n]<<16|(uint32_t)r->tb_soc__DOT__s__DOT__u_cpu__DOT__u__DOT__core__DOT__u_seq__DOT__rf__BRA__0__KET____DOT__l1__DOT__m[n]<<8|r->tb_soc__DOT__s__DOT__u_cpu__DOT__u__DOT__core__DOT__u_seq__DOT__rf__BRA__0__KET____DOT__l0__DOT__m[n]; }
template<class R> static void dut_get(R*r,st&s){ for(int i=0;i<8;i++) s.gpr[i]=dut_row(r,i); for(int i=0;i<6;i++){ s.sel[i]=dut_row(r,24+i)&0xffff; s.base[i]=0; } s.fl=r->U(u_exec__DOT__eflags); s.cr3=dut_row(r,16); s.cr2=dut_row(r,17); s.cr0=(uint32_t)r->U(u_exec__DOT__pg)<<31|(uint32_t)r->U(u_exec__DOT__cr0m)<<1|r->U(u_exec__DOT__pe); s.eip=0; }
