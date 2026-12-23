// Protected-mode random tests: runs an image of tests/pm (harness + cases) and writes one record per case.
// usage: pm <rom image> <out file> [-s latency seed, 0 = fixed 5,1,3] [-c max cycles] [-n case: trace from that case] [-u]
#include "core.h"
static const uint32_t W=0x200000,TMPL=0x120000,REC=0x130000; static const uint32_t rg[][2]={{0,0x700},{0x1000,0x600},{0x2000,0x200},{0x3000,0x40}};
struct Pm: Core::Io { Core* c; FILE* f; bool done=false; uint32_t ncase=0; uint32_t seed=0; 
  uint32_t rnd(){ seed=seed*1103515245+12345; return seed>>16&0x7FFF; }
  uint32_t in(uint32_t p,int be){ return (p&~3u)==0x1F8? 0x4D4D4D4D : 0xFFFFFFFF; }
  void out(uint32_t p,int be,uint32_t d){ if((p&~3u)!=0x1FC) return; uint8_t* m=&c->mem[0];
    if(d==1){ memcpy(m+W,m+TMPL,0x4000); c->flush_cache(); if(seed){ c->first=1+rnd()%9; c->gap=1+rnd()%3; c->wb=1+rnd()%5; } }
    if(d==2){ fwrite(m+REC,1,0x5C,f); for(auto& r:rg) fwrite(m+W+r[0],1,r[1],f); ncase++; }
    if(d==3) done=true; } };
int main(int argc,char** argv){
  Core c; Vt386___024root* root=c.root; Pm s; s.c=&c; c.io=&s; uint64_t maxc=4000000000ull; uint32_t tn=~0u; bool ut=false; c.first=5;c.gap=1;c.wb=3;
  for(int i=3;i<argc;i++){ std::string a=argv[i]; if(a=="-s") s.seed=atoi(argv[++i]); else if(a=="-c") maxc=strtoull(argv[++i],0,0); else if(a=="-n") tn=atoi(argv[++i]); else if(a=="-u") ut=true; }
  FILE* h=fopen(argv[1],"rb"); std::vector<uint8_t> rom(1<<22); size_t n=fread(&rom[0],1,rom.size(),h); fclose(h);
  memcpy(&c.mem[0x2000000-n],&rom[0],n); memcpy(&c.mem[0xE0000],&rom[n-0x20000],0x20000); s.f=fopen(argv[2],"wb");
  c.reset(); uint32_t last=0; uint64_t t0=0; uint32_t ln=~0u;
  while(!s.done&&c.cyc<maxc&&s.ncase<=tn){ c.tick(); if(s.ncase!=ln){ ln=s.ncase; t0=c.cyc; }
    if(s.ncase==tn){ if(R(trap)) printf("%llu trap %03x lin %08x\n",(unsigned long long)c.cyc,R(tvec),R(lin)); if(R(x_start)!=last) printf("%llu eip %04x:%08x eax %08x ecx %08x edx %08x ebx %08x esp %08x ebp %08x esi %08x edi %08x fl %05x cpl %d ss %04x\n",(unsigned long long)c.cyc,c.row(25),R(x_start),c.row(0),c.row(1),c.row(2),c.row(3),c.row(4),c.row(5),c.row(6),c.row(7),c.eflags(),R(cpl),c.row(26));
      if(ut) printf("  %llu upc %03x s2v %d ms %d me %d mst %d wk %d%d lin %08x A %08x B %08x mdr %08x xtf %d tf %d\n",(unsigned long long)c.cyc,R(upc),R(s2v),R(e_ms),R(e_me),R(mst),R(wk),R(wkw),R(lin),R(A),R(B),R(mdr),R(x_tf),R(f_tf)); }
    last=R(x_start);
    if(R(shdn)||c.cyc-t0>(s.ncase?100000u:20000000u)){ printf("%s at case %u eip %04x:%08x\n",R(shdn)?"SHUTDOWN":"HANG",s.ncase,c.row(25),R(x_start)); fclose(s.f); return 3; } }
  fclose(s.f); printf("%u cases, %llu cycles\n",s.ncase,(unsigned long long)c.cyc); return s.done?0:4; }
