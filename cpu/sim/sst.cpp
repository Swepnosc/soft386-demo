// runs SingleStepTests/80386 (MOO.gz) against the core. usage: sst [-v n] [-m max] files...
#include "core.h"
#include <zlib.h>
#include <map>
#include <set>
#include <unordered_map>
static std::vector<uint8_t> slurp(const char* f){ std::vector<uint8_t> v; gzFile g=gzopen(f,"rb"); if(!g){perror(f);exit(1);} uint8_t b[65536]; int n; while((n=gzread(g,b,sizeof b))>0) v.insert(v.end(),b,b+n); gzclose(g); return v; }
static uint32_t u32(const uint8_t* p){ uint32_t v; memcpy(&v,p,4); return v; }
struct Regs{ uint32_t mask=0,v[20]={0}; };
struct Test{ uint32_t idx; std::string name; std::vector<uint8_t> bytes; Regs i,f,m; std::vector<std::pair<uint32_t,uint8_t>> ri,rf; int exc=-1; uint32_t fa=0; std::string hash; };
static void rregs(const uint8_t* p,Regs& r){ r.mask=u32(p); p+=4; for(int k=0;k<20;k++) if(r.mask>>k&1){ r.v[k]=u32(p); p+=4; } }
static void rram(const uint8_t* p,std::vector<std::pair<uint32_t,uint8_t>>& v){ uint32_t n=u32(p); p+=4; for(uint32_t k=0;k<n;k++,p+=5) v.push_back({u32(p),p[4]}); }
static void chunks(const uint8_t* p,const uint8_t* e,Test& t,int st){
  while(p+8<=e){ std::string id((const char*)p,4); uint32_t n=u32(p+4); const uint8_t* q=p+8;
    if(id=="NAME") t.name.assign((const char*)q+4,u32(q)); else if(id=="BYTS") t.bytes.assign(q+4,q+4+u32(q));
    else if(id=="INIT") chunks(q,q+n,t,1); else if(id=="FINA") chunks(q,q+n,t,2);
    else if(id=="RG32") rregs(q,st==1?t.i:t.f); else if(id=="RM32"){ rregs(q,t.m); } else if(id=="RAM ") rram(q,st==1?t.ri:t.rf);
    else if(id=="EXCP"){ t.exc=q[0]; t.fa=u32(q+1); } else if(id=="HASH"){ char b[3]; for(uint32_t k=0;k<n;k++){ sprintf(b,"%02x",q[k]); t.hash+=b; } }
    p=q+n; } }
static const char* rn[20]={"cr0","cr3","eax","ebx","ecx","edx","esi","edi","ebp","esp","cs","ds","es","fs","gs","ss","eip","eflags","dr6","dr7"};
static const int rowof[20]={-1,-1,0,3,1,2,6,7,5,4,25,27,24,28,29,26,-1,-1,-1,-1};
static int undef=0;                                              // -u: compare the undefined flags too
static std::map<std::string,std::pair<uint32_t,uint32_t>> umask_; // flags to compare per opcode, without and with #DE, from sstmask.py
int main(int argc,char** argv){
  int verb=3; uint32_t maxt=~0u; std::vector<const char*> fs; std::set<std::string> rev; 
  for(int i=1;i<argc;i++){ if(!strcmp(argv[i],"-v")) verb=atoi(argv[++i]); else if(!strcmp(argv[i],"-m")) maxt=strtoul(argv[++i],0,0);
    else if(!strcmp(argv[i],"-k")){ FILE* f=fopen(argv[++i],"r"); char b[64]; unsigned m,e; while(f&&fscanf(f,"%63s %x %x",b,&m,&e)==3) umask_[b]={m,e}; if(f) fclose(f); }
    else if(!strcmp(argv[i],"-u")) undef=1; else if(!strcmp(argv[i],"-r")){ FILE* f=fopen(argv[++i],"r"); char b[256]; while(f&&fscanf(f,"%255s",b)==1) rev.insert(b); if(f) fclose(f);} else fs.push_back(argv[i]); }
  Core c; Vt386___024root* root=c.root; c.reset(); for(int i=0;i<900;i++) c.tick();
  // park the core in HLT
  uint64_t tot=0,ok=0,skip=0;
  std::vector<std::pair<uint32_t,uint8_t>> wl; c.wlog=&wl;
  auto park=[&]{ R(halt)=1; for(int i=0;i<200;i++) c.tick(); };
  park();
  for(auto fn:fs){
    auto d=slurp(fn); const uint8_t* p=d.data(),*e=p+d.size(); Regs gm; uint32_t n=0,pass=0,bad=0; int shown=0; std::string kinds; std::map<std::string,int> why;
    std::string nm=strrchr(fn,'/')?strrchr(fn,'/')+1:fn; nm=nm.substr(0,nm.find(".MOO")); std::pair<uint32_t,uint32_t> um=umask_.count(nm)?umask_[nm]:std::make_pair(0xFFFFu,0xFFFFu);
    while(p+8<=e && n<maxt){ std::string id((const char*)p,4); uint32_t len=u32(p+4); const uint8_t* q=p+8; p=q+len;
      if(id=="RM32") rregs(q,gm); if(id!="TEST") continue;
      Test t; t.idx=u32(q); chunks(q+4,q+len,t,0); if(rev.count(t.hash)){ skip++; continue; }
      n++;
      // set up
      for(int k=0;k<300&&!c.idle();k++) c.tick();
      for(auto& x:t.ri) c.mem[x.first&c.amask]=x.second;
      c.flush_cache();
      R(pe)=0;R(pg)=0;R(cpl)=0;R(nss)=0;R(ssbk)=0; c.setflags(t.i.v[17]); uint32_t cr0=t.i.v[0]; R(cr0m)=cr0>>1&15;
      for(int k=2;k<16;k++) c.setrow(rowof[k],k>=10?t.i.v[k]&0xFFFF:t.i.v[k]);
      c.setrow(21,0); c.setrow(22,13);
      static const int sidx[16]={-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,1,3,0,4,5,2};
      for(int k=10;k<16;k++){ int s=sidx[k]; R(sgb__DOT__m)[s]=(t.i.v[k]&0xFFFF)<<4; R(sgl__DOT__m)[s]=0xFFFF; R(sga__DOT__m)[s]=0x2393; }
      R(sgb__DOT__m)[9]=0; R(sgl__DOT__m)[9]=0x3FF; R(sga__DOT__m)[9]=0x2393;
      R(csb)=(t.i.v[10]&0xFFFF)<<4; R(csl)=0xFFFF; R(csd)=0;
      wl.clear(); c.jump(t.i.v[16]);
      int k=0; for(;k<20000&&!R(halt)&&!R(shdn);k++) c.tick();
      for(int j=0;j<40;j++) c.tick();
      std::string err; char b[200];
      if(R(shdn)) err="shutdown;"; else if(!R(halt)) err="timeout;";
      else {
        uint32_t fm=0x30000|(undef?0xFFFF:t.exc==0?um.second:um.first); bool all=undef||(t.exc!=0&&um.first>>16); if(!all&&gm.mask>>17&1) fm&=gm.v[17]|0xFFFF0000; if(!all&&t.m.mask>>17&1) fm&=t.m.v[17]|0xFFFF0000;
        for(int r=2;r<18;r++){ uint32_t want=t.f.mask>>r&1?t.f.v[r]:t.i.v[r],got= r==16?R(x_next): r==17?c.eflags():c.row(rowof[r]); uint32_t m=0xFFFFFFFF;
          if(r>=10&&r<16) m=0xFFFF; if(r==17) m=fm; else { if(gm.mask>>r&1) m&=gm.v[r]; if(t.m.mask>>r&1) m&=t.m.v[r]; }
          if((want^got)&m){ sprintf(b,"%s want %08x got %08x;",rn[r],want&m,got&m); err+=b; } }
        std::unordered_map<uint32_t,uint8_t> fin; for(auto& x:t.ri) fin[x.first]=x.second; std::unordered_map<uint32_t,uint8_t> ini=fin; for(auto& x:t.rf) fin[x.first]=x.second;
        auto cmp=[&](uint32_t a,uint8_t w){ uint8_t g=c.mem[a&c.amask],m=0xFF; if(t.exc>=0&&(a==t.fa||a==t.fa+1)) m=fm>>(8*(a-t.fa)); if((g^w)&m){ sprintf(b,"[%06x] want %02x got %02x;",a,w,g); err+=b; } };
        for(auto& x:t.rf) cmp(x.first,x.second);
        std::set<uint32_t> seen; for(auto& x:t.rf) seen.insert(x.first);
        for(auto& x:wl) if(!seen.count(x.first)){ seen.insert(x.first); auto it=ini.find(x.first); if(it==ini.end()){ sprintf(b,"stray write [%06x]=%02x;",x.first,x.second); err+=b; } else cmp(x.first,it->second); } }
      if(err.empty()) pass++; else { bad++; std::string key; { size_t z=0; while(z<err.size()){ size_t y=err.find(';',z); std::string w=err.substr(z,y-z); key+=w.substr(0,w.find(' '))[0]=='['?std::string("mem "):w.substr(0,w.find(' '))+" "; z=y+1; } } why[key.substr(0,60)]++;
        if(shown<verb){ shown++; printf("  #%u %s [",t.idx,t.name.c_str()); for(auto x:t.bytes) printf("%02x",x); printf("] exc %d eax %08x ecx %08x edx %08x fl %05x cyc %d\n     %s\n",t.exc,t.i.v[2],t.i.v[4],t.i.v[5],t.i.v[17]&0x3FFFF,k,err.substr(0,400).c_str()); }
        if(R(shdn)){ c.reset(); for(int i=0;i<900;i++) c.tick(); }
        if(!R(halt)) park(); }
      for(auto& x:t.ri) c.mem[x.first&c.amask]=0; for(auto& x:wl) c.mem[x.first&c.amask]=0;
    }
    tot+=n; ok+=pass; printf("%-14s %5u / %5u%s",nm.c_str(),pass,n,bad?"  FAIL ":"\n"); if(bad){ int z=0; for(auto& w:why) if(z++<4) printf(" {%s: %d}",w.first.c_str(),w.second); printf("\n"); }
    fflush(stdout);
  }
  printf("TOTAL %llu passed of %llu, %llu revoked skipped\n",(unsigned long long)ok,(unsigned long long)tot,(unsigned long long)skip); return ok!=tot;
}
