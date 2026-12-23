// Unit cases of t386 (ugen.py, harness.asm) on the simulator.
// usage: unit <rom> <out file> [-s latency seed, 0 = fixed 5,1,3] [-n case: trace it] [-u: every clock] [-irq i,n,max: INTR and NMI at every clock of the cases i, i+n, ...]
#include "core.h"
static const uint32_t W=0x200000,TMPL=0x140000,REC=0x130000,HARN=0x100000,WS=0x30000,CASES=0x800000;
typedef std::vector<uint32_t> Rec;
struct Unit: Core::Io { Core* c; bool done=false; uint32_t seed=0,ncase=0; bool started=false,ended=false; uint32_t cptr=CASES; Rec rec; uint32_t patch_if=0,patch_nmi=0;
  uint32_t rnd(){ seed=seed*1103515245+12345; return seed>>16&0x7FFF; }
  uint32_t in(uint32_t p,int be){ return (p&~3u)==0x1F8? 0x4D4D4D4D : 0xFFFFFFFF; }
  uint32_t m32(uint32_t a){ uint32_t v; memcpy(&v,&c->mem[a],4); return v; } void s32(uint32_t a,uint32_t v){ memcpy(&c->mem[a],&v,4); }
  uint32_t apply(uint32_t q){ uint8_t* m=&c->mem[0]; uint32_t n=m[q]|m[q+1]<<8; q+=2; for(uint32_t i=0;i<n;i++,q+=6) memcpy(m+W+4*(m[q]|m[q+1]<<8),m+q+2,4); return q; }
  void scan(){ rec.clear(); for(int i=0;i<6;i++) rec.push_back(m32(REC+4*i)); for(uint32_t o=0;o<WS;o+=4){ uint32_t a=m32(W+o),b=m32(TMPL+o); if(a!=b){ rec.push_back(o); rec.push_back(a); s32(W+o,b); } } rec.push_back(~0u); c->flush_cache(); }
  void out(uint32_t p,int be,uint32_t d){ if((p&~3u)!=0x1FC) return;
    if(d==1){ cptr=apply(cptr); if(patch_if) s32(W+0x824,m32(W+0x824)|0x200); if(patch_nmi){ s32(W+0x410,m32(W+0x400+8*0x41)); s32(W+0x414,m32(W+0x404+8*0x41)); }
      c->flush_cache(); if(seed){ c->first=1+rnd()%9; c->gap=1+rnd()%3; c->wb=1+rnd()%5; } started=true; }
    if(d==2){ scan(); ncase++; ended=true; }
    if(d==3) done=true; }
  uint8_t inta(){ c->t->intr=0; return 0x41; } };
static Core* gc; static void line(Core& c,Vt386___024root* root){ printf("%llu eip %04x:%08x eax %08x ecx %08x edx %08x ebx %08x esp %08x ebp %08x esi %08x edi %08x fl %05x cpl %d ss %04x tr %04x\n",(unsigned long long)c.cyc,c.row(25),R(x_start),c.row(0),c.row(1),c.row(2),c.row(3),c.row(4),c.row(5),c.row(6),c.row(7),c.eflags(),R(cpl),c.row(26),c.row(30)); }
int main(int argc,char** argv){
  Core c; Vt386___024root* root=c.root; Unit s; s.c=&c; c.io=&s; uint32_t tn=~0u; bool ut=false; int i0=-1,istep=1,imax=100000; c.first=5;c.gap=1;c.wb=3; uint32_t seed=0; const char* symf=nullptr; uint32_t lft=0x560;
  for(int i=3;i<argc;i++){ std::string a=argv[i]; if(a=="-s") seed=s.seed=atoi(argv[++i]); else if(a=="-n") tn=atoi(argv[++i]); else if(a=="-u") ut=true; else if(a=="-irq") sscanf(argv[++i],"%d,%d,%d",&i0,&istep,&imax); }
  FILE* h=fopen(argv[1],"rb"); std::vector<uint8_t> rom(1<<22); size_t n=fread(&rom[0],1,rom.size(),h); fclose(h);
  memcpy(&c.mem[0x2000000-n],&rom[0],n); memcpy(&c.mem[0xF0000],&rom[n-0x10000],0x10000); 
  // the harness would copy template and cases with REP MOVSD; the backdoor does it at once
  FILE* f=fopen(argv[2],"wb"); c.reset(); uint32_t last=0; uint64_t t0=0; 
  { // skip the big copies: run until the paged part starts, memory is filled now, the guest copies the same bytes again
    memcpy(&c.mem[TMPL],&rom[0],WS); memcpy(&c.mem[W],&rom[0],WS); memcpy(&c.mem[CASES],&rom[WS],n-WS-0x10000); }
  auto dead=[&](uint32_t lim){ return R(shdn)||c.cyc-t0>lim; };
  auto trace=[&]{ if(R(trap)) printf("%llu trap %03x lin %08x\n",(unsigned long long)c.cyc,R(tvec),R(lin)); if(R(x_start)!=last) line(c,root); 
    if(ut) printf("  %llu upc %03x s2v %d ms %d me %d mst %d wk %d%d lin %08x A %08x B %08x mdr %08x ds %d qv %d halt %d\n",(unsigned long long)c.cyc,R(upc),R(s2v),R(e_ms),R(e_me),R(mst),R(wk),R(wkw),R(lin),R(A),R(B),R(mdr),R(ds),R(qv),R(halt)); last=R(x_start); };
  auto put=[&]{ fwrite(s.rec.data(),4,s.rec.size(),f); };
  if(i0<0){
    while(!s.done){ c.tick(); if(s.ncase==tn) trace(); if(s.ended){ s.ended=false; put(); t0=c.cyc; if(s.ncase>tn) break; }
      if(dead(s.ncase?100000u:60000000u)){ printf("%s at case %u eip %04x:%08x\n",R(shdn)?"SHUTDOWN":"HANG",s.ncase,c.row(25),R(x_start)); fclose(f); return 3; } }
    fclose(f); printf("%u cases, %llu clocks\n",s.ncase,(unsigned long long)c.cyc); return 0; }
  // interrupts: every case runs once undisturbed, then once for each clock from its first instruction to the start of its last one, with INTR or NMI raised at that
  // clock. The interrupt goes through a task gate to a task that returns at once, so the record has to be the same. The state at the first instruction is kept
  // and put back for each run
  static const uint32_t sr[][2]={{HARN,0x4000},{0x10F000,0x1000},{0x120000,0x2000},{REC,0x1000},{W,WS}};
  std::vector<uint8_t> sroot(sizeof(*root)),smem; Core* cp=&c; struct Cs{ int rem,wt,wbs; uint32_t a0,idx; bool rio; uint32_t rdat; uint64_t cyc; int first,gap,wb; } scs; uint32_t sseed=0;
  auto save=[&]{ memcpy(&sroot[0],(void*)root,sizeof(*root)); smem.clear(); for(auto& r:sr) smem.insert(smem.end(),&c.mem[r[0]],&c.mem[r[0]]+r[1]); scs={c.rem,c.wt,c.wbs,c.a0,c.idx,c.rio,c.rdat,c.cyc,c.first,c.gap,c.wb}; };
  auto load=[&]{ memcpy((void*)root,&sroot[0],sizeof(*root)); size_t q=0; for(auto& r:sr){ memcpy(&c.mem[r[0]],&smem[q],r[1]); q+=r[1]; } c.rem=scs.rem;c.wt=scs.wt;c.wbs=scs.wbs;c.a0=scs.a0;c.idx=scs.idx;c.rio=scs.rio;c.rdat=scs.rdat;c.cyc=scs.cyc;c.first=scs.first;c.gap=scs.gap;c.wb=scs.wb; };
  uint32_t total=0; uint64_t runs=0,taken=0,bad=0; uint32_t cs=0; s.patch_if=s.patch_nmi=1; uint32_t left=HARN+lft;
  while(!s.started){ c.tick(); if(dead(60000000)){ printf("no start\n"); return 3; } }
  uint32_t ncases=s.m32(left); uint32_t start=CASES;
  while(!s.ended) c.tick();                                          // the first case has run without the patches of this mode: thrown away
  auto run=[&](int kind,int at,int& lastg)->bool{ int in=0; bool tk=false; s.ended=false; t0=c.cyc;
    while(!s.ended){ if(in==at){ if(kind==1) c.t->intr=1; else if(kind==2) c.t->nmi=1; } if(kind==2&&in==at+3) c.t->nmi=0;
      if(c.t->dbg_ret&&c.row(30)==0x28) lastg=in; c.tick(); in++; if(c.row(30)==0x38) tk=true; if(cs==tn&&(ut||kind==0)) trace(); if(dead(200000)) return false; }
    c.t->intr=0; c.t->nmi=0; if(tk) taken++; runs++; return true; };
  for(cs=0;cs<ncases;cs++){ uint32_t next=start; { uint8_t* m=&c.mem[0]; next+=2+6*(m[start]|m[start+1]<<8); }
    if((int)(cs%istep)!=i0||(tn!=~0u&&cs!=tn)){ start=next; continue; }
    s.cptr=start; s.s32(left,1000); c.flush_cache(); s.started=false; s.ended=false; t0=c.cyc;
    while(!s.started||c.row(30)!=0x28||!c.t->dbg_ret||R(halt)){ c.tick(); if(dead(200000)||s.ended) break; }
    if(s.ended||dead(200000)){ start=next; continue; }               // it faulted before its first instruction
    save(); int lg=0,dum=0; if(!run(0,-1,lg)){ printf("case %u dead without an interrupt\n",cs); return 3; } Rec base(s.rec.begin()+1,s.rec.end()); int shown=0; int len=lg+4,st=len>imax? (len+imax-1)/imax:1;
    for(int kind=1;kind<=2;kind++) for(int k=0;k<=len;k+=st){ load();
      if(!run(kind,k,dum)){ printf("case %u %s at clock %d: %s\n",cs,kind==1?"INTR":"NMI",k,R(shdn)?"SHUTDOWN":"HANG"); return 3; }
      Rec x(s.rec.begin()+1,s.rec.end()); if(x!=base){ bad++; if(shown++<2){ printf("case %u %s at clock %d of %d:",cs,kind==1?"INTR":"NMI",k,len); size_t a=0,b=0; for(int i=0;i<5;i++) if(x[i]!=base[i]) printf(" r%d %x/%x",i,base[i],x[i]); a=b=5; int m=0;
          while((base[a]!=~0u||x[b]!=~0u)&&m<8){ if(base[a]==x[b]){ if(base[a+1]!=x[b+1]){ printf(" %05x %08x/%08x",base[a],base[a+1],x[b+1]); m++; } a+=2; b+=2; } else if(base[a]<x[b]){ printf(" %05x %08x/-",base[a],base[a+1]); a+=2; m++; } else { printf(" %05x -/%08x",x[b],x[b+1]); b+=2; m++; } } printf("\n"); } } }
    start=next; total++; }
  printf("%u cases, %llu runs, %llu interrupts taken inside the case, %llu runs differ\n",total,(unsigned long long)runs,(unsigned long long)taken,(unsigned long long)bad); fclose(f); return bad!=0; }
