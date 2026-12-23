// runs a flat image on the core. usage: sys [-l file@addr]... [-r file@addr (read-only)]... [-c max cycles] [-t trace from] [-T trace to] [-lat first,gap,wb] [-q] [-irq seed,mean clocks: random INTR (vector 40h) and NMI]
// I/O: 190h/80h POST code, E9h text, E4h/E8h prototype test ports, 2F0h interrupt after n clocks, 2F4h NMI after n clocks
#include "core.h"
#include <map>
struct Sys: Core::Io {
  Core* c; int post=-1; bool quiet=false,done=false,irqon=false; uint32_t result=0; uint64_t irq_at=0,nmi_at=0; uint8_t vec=0x20; std::string txt; uint64_t t0=0; std::map<uint32_t,uint32_t> regs;
  uint32_t in(uint32_t p,int be){ if((p&~3u)==0x2F8) return regs[p&~3u]; return p==0x2F0? 0x11223344:0xFFFFFFFF; }
  void out(uint32_t p,int be,uint32_t d){ p&=0xFFFC;
    for(int i=0;i<4;i++) if(be>>i&1){ uint32_t a=p+i; uint8_t v=d>>(8*i); if(a==0x190||a==0x80){ post=v; if(!quiet) printf("POST %02X  cyc %llu eip %08x\n",v,(unsigned long long)c->cyc,c->t->dbg_eip); } else if(a==0xE9) putchar(v); }
    if(p==0xE8&&be==15){ result=d; done=true; } if(p==0xE4&&be==15){ if(d>>16==0xD001) t0=c->cyc; if(d>>16==0xD002) printf("loop %llu clocks, %.1f per iteration\n",(unsigned long long)(c->cyc-t0),(double)(c->cyc-t0)/(d&0xFFFF)); }
    if(p==0x2F0){ if(be&1){ c->t->intr=0; irq_at= d&0xFFFF? c->cyc+(d&0xFFFF):0; if(be&4) vec=d>>16; } } if(p==0x2F4){ nmi_at=c->cyc+(d&0xFFFF); }
    if(p==0x90&&be>>2&1) c->t->a20m=!(d>>17&1);                       // port 92h: bit 1 opens A20
    if(p==0x2F8) regs[p]=d; if(p==0x2EC) irqon=d&1; }
  uint8_t inta(){ c->t->intr=0; return vec; } };
int main(int argc,char** argv){
  Core c; Vt386___024root* root=c.root; Sys s; s.c=&c; c.io=&s; uint64_t maxc=20000000,tf=~0ull,tt=~0ull; bool ut=false; unsigned iseed=0,imean=0; uint64_t ni=0,nn=0,nexti=0,nextn=0; uint32_t rs=1;
  auto rnd=[&]{ rs^=rs<<13; rs^=rs>>17; rs^=rs<<5; return rs; };
  c.first=5;c.gap=1;c.wb=3;
  for(int i=1;i<argc;i++){ std::string a=argv[i];
    if(a=="-l"||a=="-r"){ std::string f=argv[++i]; size_t k=f.find('@'); uint32_t ad=strtoul(f.c_str()+k+1,0,0); FILE* h=fopen(f.substr(0,k).c_str(),"rb"); if(!h){perror(f.c_str());return 2;} size_t n=fread(&c.mem[ad&c.amask],1,c.mem.size()-(ad&c.amask),h); fclose(h); if(a=="-r"){ c.rom_lo=ad&c.amask; c.rom_hi=(ad&c.amask)+n; } }
    else if(a=="-c") maxc=strtoull(argv[++i],0,0); else if(a=="-t") tf=strtoull(argv[++i],0,0); else if(a=="-T") tt=strtoull(argv[++i],0,0); else if(a=="-q") s.quiet=true; else if(a=="-u") ut=true;
    else if(a=="-irq"){ sscanf(argv[++i],"%u,%u",&iseed,&imean); rs=iseed*2654435761u|1; s.vec=0x40; } else if(a=="-lat") sscanf(argv[++i],"%d,%d,%d",&c.first,&c.gap,&c.wb); }
  c.reset(); uint64_t ins=0; uint32_t last=0; int hl=0;
  while(c.cyc<maxc&&!s.done){
    if(s.irq_at&&c.cyc>=s.irq_at){ c.t->intr=1; s.irq_at=0; } if(s.nmi_at&&c.cyc>=s.nmi_at){ c.t->nmi=1; if(c.cyc>=s.nmi_at+4){ c.t->nmi=0; s.nmi_at=0; } }
    if(imean&&s.irqon){ if(c.cyc>=nexti&&!c.t->intr){ c.t->intr=1; ni++; nexti=c.cyc+1+rnd()%(2*imean); } if(c.cyc>=nextn){ if(!c.t->nmi){ c.t->nmi=1; nn++; nextn=c.cyc+3; } else { c.t->nmi=0; nextn=c.cyc+1+rnd()%(8*imean); } }
      c.first=1+rnd()%7; c.gap=1+rnd()%2; c.wb=1+rnd()%4; }
    bool g=c.t->dbg_ret; c.tick(); if(R(dgo)){}
    if(c.cyc>=tf&&c.cyc<=tt){ if(R(trap)) printf("%llu trap %03x\n",(unsigned long long)c.cyc,R(tvec)); if(R(x_start)!=last) printf("%llu eip %04x:%08x eax %08x ecx %08x edx %08x ebx %08x esp %08x ebp %08x esi %08x edi %08x fl %05x cpl %d\n",(unsigned long long)c.cyc,c.row(25),R(x_start),c.row(0),c.row(1),c.row(2),c.row(3),c.row(4),c.row(5),c.row(6),c.row(7),c.eflags(),R(cpl)); }
    if(ut&&c.cyc>=tf&&c.cyc<=tt) printf("  %llu upc %03x s2v %d ms %d me %d mst %d wk %d%d wif %d lin %08x A %08x B %08x mdr %08x ds %d qv %d fq %d fa %08x ifl %d ifill %d iw %d tl %d%d bs %d dreq %d\n",(unsigned long long)c.cyc,R(upc),R(s2v),R(e_ms),R(e_me),R(mst),R(wk),R(wkw),R(wif),R(lin),R(A),R(B),R(mdr),R(ds),R(qv),R(fq_n),R(fa),R(ifl),R(ifill),R(iwreq),R(f_tlreq),R(f_tlres),R(bs),R(d_req));
    last=R(x_start); if(g) ins++;
    if(R(shdn)){ printf("SHUTDOWN eip %04x:%08x cyc %llu\n",c.row(25),R(x_start),(unsigned long long)c.cyc); return 3; }
    if(R(halt)&&!s.irqon&&!s.irq_at&&!s.nmi_at&&!c.t->intr){ if(++hl>50){ printf("HLT cs:eip %04x:%08x cyc %llu ins %llu post %02X\n",c.row(25),R(x_start),(unsigned long long)c.cyc,(unsigned long long)ins,s.post); return s.post==0xFF?0:1; } } else hl=0; }
  if(imean) printf("raised %llu INTR, %llu NMI\n",(unsigned long long)ni,(unsigned long long)nn);
  if(s.done){ printf("result %08x  cyc %llu ins %llu\n",s.result,(unsigned long long)c.cyc,(unsigned long long)ins); return s.result!=0; }
  printf("TIMEOUT cs:eip %04x:%08x cyc %llu post %02X\n",c.row(25),R(x_start),(unsigned long long)c.cyc,s.post); return 4; }
