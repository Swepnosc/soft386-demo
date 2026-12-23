// cov.h : counts what the core executes, for the coverage table (cov.py). core.h of the simulators calls cov.tick() in front of every clock edge.
// One key for each decoded instruction that is started: opcode, /reg of a group, memory or register, prefixes, code size, mode, stack size. A second table
// collects corners for each opcode. COV=<file> gets both at the end of the run.
#pragma once
#include <vector>
struct Cov { std::vector<uint32_t> n,fl,uw; uint32_t q=0,qf=0,cur=0; bool cv=false; Vt386___024root* r=nullptr;
  Cov():n(1u<<23),fl(1u<<13),uw(2048){}
#define FR(x) r->t386__DOT__core__DOT__u_front__DOT__##x
#define SQ(x) r->t386__DOT__core__DOT__u_seq__DOT__##x
#define ME(x) r->t386__DOT__core__DOT__u_mem__DOT__##x
#define EX(x) r->t386__DOT__core__DOT__u_exec__DOT__##x
  uint32_t row(int i){ return r->t386__DOT__core__DOT__u_seq__DOT__rf__BRA__0__KET____DOT__l2__DOT__m[i]; }   // upper half of a register
  static bool grp(uint32_t op){ return (op>=0x80&&op<=0x83)||op==0x8F||op==0xC0||op==0xC1||op==0xC6||op==0xC7||(op>=0xD0&&op<=0xD3)||(op>=0xD8&&op<=0xDF)||op==0xF6||op==0xF7||op==0xFE||op==0xFF||op==0x100||op==0x101||op==0x1BA; }
  void corner(int b){ if(cv) fl[cur]|=1u<<b; }
  void tick(Vt386___024root* root){ r=root;
    if(FR(ddgo)){ uint32_t op=FR(p0f)<<8|FR(dop), m=FR(dhasm), mem=m&&(FR(dmodrm)>>6)!=3; uint32_t e=op<<4|(grp(op)?(FR(dmodrm)>>3&7):0)<<1|mem;
      uint32_t md=EX(vm)?2:EX(pe)?1:0, ssb=SQ(rf__BRA__0__KET____DOT__l0__DOT__m)[0]*0+(SQ(sga__DOT__m)[EX(ssbk)?6:2]>>12&1);
      q=e|FR(p66)<<13|FR(p67)<<14|FR(prep)<<15|FR(plk)<<17|FR(psegv)<<18|EX(csd)<<19|md<<20|ssb<<22; qf=(FR(dfk)!=0);
      uint32_t f=0; if(FR(dstart)>>16) f|=1; if(ssb&&row(4)) f|=2; if((FR(dstart)&0xFFF)>(uint32_t)((FR(deip)-1)&0xFFF)) f|=4; if(EX(cpl)==3) f|=8; if(EX(pg)) f|=16; if(EX(f_tf)) f|=32; if(FR(dlen)>=12) f|=64; qf|=f<<1; }
    if(SQ(dgo)){ if(!(qf&1)){ cur=q&0x1FFF; cv=true; n[q]++; fl[cur]|=qf>>1; } else cv=false; }
    if(ME(mst)==3&&SQ(s2v)&&SQ(e_me)&&!ME(wk)){ if(ME(crossl)&&!ME(second)) corner(8); if(ME(second)&&(ME(lin)&0xFFF)==0) corner(9); if(ME(ea_r)>>16) corner(10); if(SQ(e_stk)&&ME(ea_r)>>16) corner(15); }
    if(ME(trap)){ uint32_t t=ME(tvec); if(t==4) corner(11); if(t==6||t==8) corner(12); }
    if(SQ(iack)) corner(13);
    if(SQ(uv)) uw[SQ(upc)&2047]++;
  }
  ~Cov(){ const char* p=getenv("COV"); if(!p) return; FILE* f=fopen(p,"wb"); for(uint32_t i=0;i<n.size();i++) if(n[i]){ uint32_t x[2]={i,n[i]}; fwrite(x,4,2,f); } uint32_t z[2]={~0u,0}; fwrite(z,4,2,f); fwrite(fl.data(),4,fl.size(),f); fwrite(uw.data(),4,uw.size(),f); fclose(f); } };
static Cov cov;
