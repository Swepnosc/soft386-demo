// access to the core's architectural state from C++ (Verilator), memory and bus model
#pragma once
#include "Vt386.h"
#include "Vt386___024root.h"
#include "verilated.h"
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <string>
#include "sig.h"
#define CAT2(a,b) a##b
#define CAT(a,b) CAT2(a,b)
#define R(x) root->CAT(t386__DOT__core__DOT__,AT_##x)        // the variable x of the core
struct Core {
  Vt386* t; Vt386___024root* root; uint64_t cyc=0;
  std::vector<uint8_t> mem; uint32_t amask;
  int first=1,gap=0,wb=0;                      // memory timing: clocks to the first word, between words, after a write
  // bus state
  int rem=0,wt=0,wbs=0; uint32_t a0=0,idx=0; bool rio=false; uint32_t rdat=0;
  struct Io { virtual uint32_t in(uint32_t port,int be){return 0xFFFFFFFF;} virtual void out(uint32_t port,int be,uint32_t d){} virtual uint8_t inta(){return 0xFF;} };
  Io* io; Io dio; std::vector<std::pair<uint32_t,uint8_t>>* wlog=nullptr; uint32_t rom_lo=~0u,rom_hi=0;
  Core(uint32_t size=1u<<25){ t=new Vt386; root=t->rootp; mem.assign(size,0); amask=size-1; io=&dio; t->clk=0;t->rst=1;t->intr=0;t->nmi=0;t->a20m=0;t->brdy=0;t->brv=0;t->bq=0; }
  uint32_t rd32(uint32_t a){ a&=amask&~3u; uint32_t v; memcpy(&v,&mem[a],4); return v; }
  void tick(){
    t->clk=0; t->eval();
    // sample outputs before the edge
    bool brdy=t->brdy; int nbrv=0; uint32_t nbq=t->bq;
    if(t->bv && brdy){
      if(t->bio){ if(t->bw) io->out(t->ba<<2,t->bbe,t->bd); else { rio=true; rdat=t->binta? io->inta():io->in(t->ba<<2,t->bbe); rem=1; wt=first-1; } }
      else if(t->bw){ uint32_t a=(t->ba<<2)&amask; if(a<rom_lo||a>=rom_hi) for(int i=0;i<4;i++) if(t->bbe>>i&1){ mem[a+i]=t->bd>>(8*i); if(wlog) wlog->push_back({a+i,(uint8_t)(t->bd>>(8*i))}); } wbs=wb; }
      else { rio=false; a0=t->ba; rem=t->bburst?4:1; idx=0; wt=first-1; } }
    else { if(wbs) wbs--; if(rem){ if(wt>0) wt--; else { nbrv=1; nbq=rio?rdat:rd32((a0+idx)<<2); idx++; rem--; wt=gap; } } }
    int nbrdy=!(t->bv&&brdy)&&rem==0&&wbs<=1;
    t->clk=1; t->eval();
    t->brv=nbrv; t->bq=nbq; t->brdy=nbrdy; cyc++;
  }
  void reset(){ t->rst=1; for(int i=0;i<4;i++) tick(); t->rst=0; }
  uint32_t row(int r){ return R(rf__BRA__0__KET____DOT__l0__DOT__m)[r]|R(rf__BRA__0__KET____DOT__l1__DOT__m)[r]<<8|R(rf__BRA__0__KET____DOT__l2__DOT__m)[r]<<16; }
  void setrow(int r,uint32_t v){
    R(rf__BRA__0__KET____DOT__l0__DOT__m)[r]=v; R(rf__BRA__0__KET____DOT__l1__DOT__m)[r]=v>>8; R(rf__BRA__0__KET____DOT__l2__DOT__m)[r]=v>>16;
    R(rf__BRA__1__KET____DOT__l0__DOT__m)[r]=v; R(rf__BRA__1__KET____DOT__l1__DOT__m)[r]=v>>8; R(rf__BRA__1__KET____DOT__l2__DOT__m)[r]=v>>16; }
  uint32_t eflags(){ return R(eflags); }
  void setflags(uint32_t f){ R(f_cf)=f&1;R(f_pf)=f>>2&1;R(f_af)=f>>4&1;R(f_zf)=f>>6&1;R(f_sf)=f>>7&1;R(f_tf)=f>>8&1;R(f_if)=f>>9&1;R(f_df)=f>>10&1;R(f_of)=f>>11&1;R(f_iopl)=f>>12&3;R(f_nt)=f>>14&1;R(f_rf)=f>>16&1;R(vm)=f>>17&1;R(f_lz)=0; }
  void flush_cache(){ for(int i=0;i<256;i++) R(tg0__DOT__m)[i]=R(tg1__DOT__m)[i]=0; }
  bool idle(){ return R(bs)==0&&!t->bv&&!R(wbv)&&rem==0&&R(mst)==0&&!R(i_req); }
  void jump(uint32_t eip){                     // restart instruction fetch at CS:eip, as a redirect would
    uint32_t l=R(csb)+eip; R(halt)=0; R(fa)=l&~3u; R(woff)=l&3; R(ifo)=l&3; R(f1v)=0;R(v0)=0;R(v1)=0;R(fq_w)=0;R(fq_r)=0;R(fq_n)=0;R(ifl)=0;R(ifill)=0;R(i_req)=0;R(f_tlreq)=0;R(f_tlres)=0;R(ipv)=0;R(iwreq)=0;
    R(ds)=0;R(p66)=0;R(p67)=0;R(p0f)=0;R(plk)=0;R(prep)=0;R(psegv)=0;R(dfirst)=1;R(dlen)=0;R(dfk)=0;R(deip)=eip;R(qv)=0;R(q_ej)=0;R(inh)=0;R(x_tf)=0; }
};
