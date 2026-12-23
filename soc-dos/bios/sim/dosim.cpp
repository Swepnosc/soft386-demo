// dosim: the whole DOS machine (dos_soc) under Verilator with models of the SDRAM (timing rules checked), an SD card in
// SPI mode, the SPI flash and a PS/2 keyboard. Port E9h, which the machine does not have, prints a character here.
//   dosim -rom boot.bin [-sd card.img [-sdout after.img]] [-flash flash.bin] [-script file] [-ms 1000] [-shot prefix] [-trace file] [-ops file] [-dma file]
// -dma: every sample that the sound DMA reads: time in us, address on the bus of dsb, byte taken, and what the machine plays 200 clocks later (pcm)
// Script lines: wait <text on the text screen> | waitgfx | type <text, \r \e \t \b \x1b> | key <name> [down|up] | sleep <ms> | shot <name> | text | mark <label> | quit
#include "Vdos_soc.h"
#include "Vdos_soc___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <string>
#include <vector>
#include <map>
#include <fstream>
#include <sstream>
#include <chrono>
#include <algorithm>
#include <csignal>
#include <unistd.h>
#include <sys/wait.h>
static volatile sig_atomic_t peek=0;        // kill -USR1 prints the time and the screen, and saves peek.ppm
using namespace std; typedef uint32_t u32; typedef uint8_t u8; typedef uint64_t u64;
#ifndef MHZ
#define MHZ 54.0
#endif
#define S(n) r->dos_soc__DOT__##n
// signals of the core, in the module that declares them (public.vlt makes them visible)
#define X(n) S(cpu__DOT__core__DOT__u_exec__DOT__##n)
#define Q(n) S(cpu__DOT__core__DOT__u_seq__DOT__##n)
static long n=0; static double msnow(){ return n/(MHZ*1000); }
// ---------------------------------------------------------------- SDRAM
struct Sdram { vector<u32> m=vector<u32>(1<<21,0); bool act[4]={}; int row[4]={}; long tact[4]={-99,-99,-99,-99},tpre[4]={-99,-99,-99,-99},tref=-99,twr[4]={-99,-99,-99,-99}; long t=0,last=0; bool init=false; u32 p1=0,p2=0; bool v1=false,v2=false; long err=0;
  void bad(const char*s){ if(err++<20) printf("SDRAM %ld: %s\n",t,s); }
  u32 edge(int c,int ba,int a,int dqm,u32 di,bool oe){ t++; v2=v1; p2=p1; v1=false;
    if(c>=7) return v2? p2 : 0xDEADDEADu;
    switch(c){ case 3: if(act[ba]) bad("ACT on open bank"); if(t-tpre[ba]<1) bad("tRP"); if(t-tact[ba]<4) bad("tRC"); if(t-tref<4) bad("tRFC"); if(!init) bad("not ready"); act[ba]=true; row[ba]=a; tact[ba]=t; break;
      case 5: if(!act[ba]) bad("READ closed"); if(t-tact[ba]<1) bad("tRCD"); if(a>>10&1) bad("AP"); v1=true; p1=m[(row[ba]<<10)|(ba<<8)|(a&255)]; break;
      case 4: { if(!act[ba]) bad("WRITE closed"); if(t-tact[ba]<1) bad("tRCD"); if(!oe) bad("no data"); if(v2) bad("bus fight"); u32&w=m[(row[ba]<<10)|(ba<<8)|(a&255)]; for(int i=0;i<4;i++) if(!(dqm>>i&1)) w=(w&~(255u<<8*i))|(di&(255u<<8*i)); twr[ba]=t; break; }
      case 2: for(int b=0;b<4;b++) if((a>>10&1)||b==ba){ if(act[b]){ if(t-tact[b]<3) bad("tRAS"); if(t-twr[b]<2) bad("tWR"); } act[b]=false; tpre[b]=t; } break;
      case 1: for(int b=0;b<4;b++){ if(act[b]) bad("REF open"); if(t-tpre[b]<1) bad("REF tRP"); } if(t-tref<4) bad("REF tRFC"); if(init&&t-last>1200) bad("refresh late"); last=tref=t; break;
      case 0: if(a!=0x20) bad("mode"); init=true; break; default:; }
    return v2? p2 : 0xDEADDEADu; }
  u8 b(u32 a){ return m[a>>2&0x1FFFFF]>>(8*(a&3)); } };
// ---------------------------------------------------------------- SD card in SPI mode. Every edge of SCK reaches it.
static u8 crc7(const u8*p,int k){ int c=0; for(int i=0;i<k;i++) for(int b=7;b>=0;b--){ int x=(p[i]>>b&1)^(c>>6&1); c=(c<<1&0x7F)^(x?9:0); } return c<<1|1; }
static uint16_t crc16(const u8*p,int k){ int c=0; for(int i=0;i<k;i++){ c^=p[i]<<8; for(int b=0;b<8;b++) c= c&0x8000? (c<<1^0x1021)&0xFFFF : c<<1&0xFFFF; } return c; }
struct SdCard { vector<u8> d; bool present=false, hc=true; int kind=2; // kind 1: version 1 card (CMD8 illegal), 2: version 2
  double lat_rd=300, lat_nx=20, lat_wr=500; int initn=3;     // microseconds: first block of a read, next blocks, programming; ACMD41 polls before ready
  bool sck=false; int bit=0; u8 in=0; int out=0xFF,cur=0xFF; vector<u8> cmd; vector<u8> tx; size_t tp=0; long busy=0; bool app=false,ready=false,idle=false,spi=false,hs=false; int pre=0;
  enum{NONE,RD1,RDN,WR1,WRN} st=NONE; u32 lba=0; long rdy=0; bool data=false; vector<u8> dbuf; bool notrun=false;
  long nrd=0,nwr=0,ncmd=0,err=0,rdcmd=0; long lastedge=0; double minp=1e9; int clocks_before=0;
  void bad(const char*s){ if(err++<20) printf("SD %.3f ms: %s\n",msnow(),s); }
  void resp(initializer_list<u8> v){ tx.push_back(0xFF); for(u8 x:v) tx.push_back(x); }
  long us(double x){ return n+(long)(x*MHZ); }
  void block(u32 l){ const u8*p=&d[(size_t)l*512]; tx.push_back(0xFE); tx.insert(tx.end(),p,p+512); int c=crc16(p,512); tx.push_back(c>>8); tx.push_back(c); nrd++; }
  u8 r1(){ return idle?1:0; }
  void run(){ int c=cmd[0]&63; u32 a=cmd[1]<<24|cmd[2]<<16|cmd[3]<<8|cmd[4]; bool ac=app; app=false; ncmd++; if(crc7(&cmd[0],5)!=cmd[5]&&(c==0||c==8)) { bad("CRC7"); resp({(u8)(r1()|8)}); return; }
    if(c!=0&&!spi){ return; }
    if(st==RDN&&c!=12) bad("command during a multiple read");
    if(ac&&c==41){ if(initn>0) initn--; else { idle=false; ready=true; } resp({r1()}); return; }
    if(ac&&c==23){ resp({r1()}); return; }
    switch(c){ case 0: spi=true; idle=true; ready=false; st=NONE; resp({1}); break;
      case 8: if(kind==1) resp({(u8)(r1()|4)}); else resp({r1(),0,0,(u8)(a>>8&15),(u8)a}); break;
      case 55: app=true; resp({r1()}); break;
      case 58: resp({r1(),(u8)((ready?0x80:0)|(hc&&ready?0x40:0)),0xFF,0x80,0}); break;
      case 59: resp({r1()}); break;
      case 16: if(a!=512) bad("block length"); resp({r1()}); break;
      case 13: resp({r1(),0}); break;
      case 6: { resp({r1()}); u8 s[64]={}; s[0]=0; s[1]=100; s[12]=0x80; s[13]=3; s[16]=a&15; if((a>>31)&&(a&15)==1) hs=true; tx.push_back(0xFF); tx.push_back(0xFE); tx.insert(tx.end(),s,s+64); int k=crc16(s,64); tx.push_back(k>>8); tx.push_back(k); break; }
      case 9: case 10: { u8 s[16]={}; u32 sec=d.size()/512; if(c==9){ if(hc){ u32 z=sec/1024-1; s[0]=0x40; s[1]=0x0E; s[3]=0x5A; s[4]=0x5B; s[5]=0x59; s[7]=z>>16&63; s[8]=z>>8; s[9]=z; } else { // C_SIZE_MULT=7: 512 sectors a unit
          u32 z=sec/512-1; s[0]=0; s[1]=0x26; s[3]=0x32; s[4]=0x5B; s[5]=0x59; s[6]=0x80|(z>>10&3); s[7]=z>>2; s[8]=(z&3)<<6|0x2D; s[9]=0xB7; s[10]=0x80; } }
        else { s[0]=0x1B; memcpy(s+3,"SIMSD",5); } s[15]=crc7(s,15); resp({r1()}); tx.push_back(0xFF); tx.push_back(0xFE); tx.insert(tx.end(),s,s+16); int k=crc16(s,16); tx.push_back(k>>8); tx.push_back(k); break; }
      case 12: st=NONE; tx.clear(); tp=0; tx.push_back(0x7F); resp({0}); busy=us(5); break;
      case 17: case 18: { if(!ready) bad("read before ready"); u32 l=hc?a:a/512; if(!hc&&(a&511)) bad("byte address"); if((size_t)(l+1)*512>d.size()){ resp({0x40}); break; } resp({0}); lba=l; st=c==17?RD1:RDN; rdy=us(lat_rd); rdcmd++; break; }
      case 24: case 25: { u32 l=hc?a:a/512; if(!hc&&(a&511)) bad("byte address"); if((size_t)(l+1)*512>d.size()){ resp({0x40}); break; } resp({0}); lba=l; st=c==24?WR1:WRN; data=false; break; }
      default: resp({(u8)(r1()|4)}); printf("SD: CMD%d not modelled\n",c); } }
  int next(){ // byte the card sends next
    if(tp<tx.size()) { u8 v=tx[tp++]; if(tp==tx.size()){ tx.clear(); tp=0; } return v; }
    if(busy){ if(n<busy) return 0; busy=0; return 0xFF; }
    if((st==RD1||st==RDN)&&n>=rdy){ if((size_t)(lba+1)*512>d.size()){ st=NONE; return 0x08; } block(lba++); if(st==RD1) st=NONE; else rdy=us(lat_nx)+(long)(0); u8 v=tx[tp++]; if(st==RDN) rdy=n+(long)(514*16*1.0)+(long)(lat_nx*MHZ); return v; }
    return 0xFF; }
  void got(u8 v){ if(st==WR1||st==WRN){ if(data){ dbuf.push_back(v); if(dbuf.size()==514){ data=false; if((size_t)(lba+1)*512<=d.size()) memcpy(&d[(size_t)lba*512],&dbuf[0],512); lba++; nwr++; tx.push_back(0xE5); busy=us(lat_wr); if(st==WR1) st=NONE; } return; }
      if(tx.empty()&&!busy&&cmd.empty()){ if(v==(st==WR1?0xFE:0xFC)){ data=true; dbuf.clear(); return; } if(st==WRN&&v==0xFD){ st=NONE; tx.push_back(0xFF); busy=us(lat_wr); return; } } else if(cmd.empty()&&v!=0xFF&&busy) bad("byte while busy"); }
    if(cmd.empty()){ if((v&0xC0)==0x40) cmd.push_back(v); } else { cmd.push_back(v); if(cmd.size()==6){ run(); cmd.clear(); } } }
  int step(bool cs,bool ck,bool di){ if(!present) return 1; if(ck!=sck&&ck){ double p=(n-lastedge)/MHZ; if(!cs&&p<minp) minp=p; lastedge=n; if(cs) clocks_before++; }
    if(cs){ sck=ck; bit=0; cmd.clear(); cur=0xFF; return 1; }
    if(ck&&!sck){ in=in<<1|di; if(++bit==8){ bit=0; if(!spi&&clocks_before<74) bad("less than 74 clocks before CMD0"); got(in); } }
    if(!ck&&sck){ if(bit==0) cur=next(); out=cur>>(7-bit)&1; }
    sck=ck; return out&1; } };
struct Flash { vector<u8> d; int k=0; u32 cmd=0,addr=0; bool sck=false; int out=1; int step(bool cs,bool ck,bool di){ if(cs){ k=0; cmd=0; addr=0; sck=ck; return 1; }
    if(ck&&!sck){ if(k<8) cmd=cmd<<1|di; else if(k<32) addr=addr<<1|di; k++; }
    if(!ck&&sck){ if(cmd==0x9F&&k>=8&&k<32){ u32 id=0xEF4017; out=id>>(31-k)&1; } else if(cmd==3&&k>=32){ size_t a=(addr+(k-32)/8)&0x7FFFFF; int v=a<d.size()?d[a]:0xFF; out=v>>(7-(k-32)%8)&1; } else out=1; } sck=ck; return out; } };
// ---------------------------------------------------------------- PS/2 keyboard, set 2
static const map<string,vector<int>> KEYS={{"esc",{0x76}},{"f1",{0x05}},{"f2",{0x06}},{"f3",{0x04}},{"f4",{0x0C}},{"f5",{0x03}},{"f6",{0x0B}},{"f7",{0x83}},{"f8",{0x0A}},{"f9",{0x01}},{"f10",{0x09}},{"f11",{0x78}},{"f12",{0x07}},{"enter",{0x5A}},{"tab",{0x0D}},{"space",{0x29}},{"bksp",{0x66}},
  {"lshift",{0x12}},{"rshift",{0x59}},{"ctrl",{0x14}},{"alt",{0x11}},{"caps",{0x58}},{"num",{0x77}},{"scroll",{0x7E}},{"rctrl",{0xE0,0x14}},{"ralt",{0xE0,0x11}},{"up",{0xE0,0x75}},{"down",{0xE0,0x72}},{"left",{0xE0,0x6B}},{"right",{0xE0,0x74}},{"home",{0xE0,0x6C}},{"end",{0xE0,0x69}},{"pgup",{0xE0,0x7D}},{"pgdn",{0xE0,0x7A}},{"ins",{0xE0,0x70}},{"del",{0xE0,0x71}},
  {"kp0",{0x70}},{"kp1",{0x69}},{"kp2",{0x72}},{"kp3",{0x7A}},{"kp4",{0x6B}},{"kp5",{0x73}},{"kp6",{0x74}},{"kp7",{0x6C}},{"kp8",{0x75}},{"kp9",{0x7D}},{"kpdot",{0x71}},{"kpenter",{0xE0,0x5A}},{"kpslash",{0xE0,0x4A}},{"kpstar",{0x7C}},{"kpminus",{0x7B}},{"kpplus",{0x79}}};
static const char*PL="`1234567890-=qwertyuiop[]\\asdfghjkl;'zxcvbnm,./", *PS_="~!@#$%^&*()_+QWERTYUIOP{}|ASDFGHJKL:\"ZXCVBNM<>?";
static const int PC[]={0x0E,0x16,0x1E,0x26,0x25,0x2E,0x36,0x3D,0x3E,0x46,0x45,0x4E,0x55,0x15,0x1D,0x24,0x2D,0x2C,0x35,0x3C,0x43,0x44,0x4D,0x54,0x5B,0x5D,0x1C,0x1B,0x23,0x2B,0x34,0x33,0x3B,0x42,0x4B,0x4C,0x52,0x1A,0x22,0x21,0x2A,0x32,0x31,0x3A,0x41,0x49,0x4A};
struct Kbd { vector<int> q; size_t i=0; int bit=-1; long next=0; int fr=0; bool c=1,d=1; long sent=0; double gap=0.5; // ms between keys
  void mk(const vector<int>&v){ for(int x:v) q.push_back(x); q.push_back(-(int)(gap*1000)); } void br(const vector<int>&v){ size_t k=0; if(v[0]==0xE0){ q.push_back(0xE0); k=1; } q.push_back(0xF0); q.push_back(v[k]); q.push_back(-(int)(gap*1000)); }
  void tap(const vector<int>&v){ mk(v); br(v); }
  void type(const string&s){ for(size_t k=0;k<s.size();k++){ char ch=s[k]; if(ch=='\\'&&k+1<s.size()){ char e=s[++k]; const char*nm= e=='r'?"enter":e=='e'?"esc":e=='t'?"tab":e=='b'?"bksp":nullptr; if(nm){ tap(KEYS.at(nm)); continue; } ch=e; }
      if(ch==' '){ tap(KEYS.at("space")); continue; } if(const char*p=strchr(PL,ch)){ tap({PC[p-PL]}); continue; } if(const char*p=strchr(PS_,ch)){ mk(KEYS.at("lshift")); tap({PC[p-PS_]}); br(KEYS.at("lshift")); } } }
  bool idle(){ return i>=q.size(); }
  void step(bool hold){ if(n<next) return; if(i>=q.size()) { if(!q.empty()){ q.clear(); i=0; } return; }
    if(bit<0){ int v=q[i]; if(v<0){ next=n+(long)(-v*MHZ); i++; return; } if(hold){ next=n+(long)(50*MHZ); return; } int p=1; for(int k=0;k<8;k++) p^=v>>k&1; fr=(v<<1)|(p<<9)|(1<<10); bit=0; }
    if(bit<22){ if(bit&1) c=0; else { c=1; d=fr>>(bit/2)&1; } bit++; next=n+(long)(40*MHZ); } else { c=d=1; bit=-1; i++; sent++; next=n+(long)(100*MHZ); } } };
// ---------------------------------------------------------------- main
static vector<u8> load(const string&f){ ifstream s(f,ios::binary); if(!s){ fprintf(stderr,"cannot read %s\n",f.c_str()); exit(2); } return vector<u8>((istreambuf_iterator<char>(s)),istreambuf_iterator<char>()); }
int main(int ac,char**av){
  map<string,string> o; for(int i=1;i+1<ac;i+=2) o[av[i]]=av[i+1]; auto opt=[&](const char*k,const char*d){ return o.count(k)?o[k]:string(d); };
  Vdos_soc*t=new Vdos_soc; auto*r=t->rootp; Sdram s; SdCard sd; Flash fl; Kbd kb; setvbuf(stdout,0,_IOLBF,0);
  if(o.count("-sd")){ sd.d=load(o["-sd"]); sd.present=true; sd.hc=opt("-sdsc","0")!="1"; sd.kind=atoi(opt("-sdver","2").c_str()); } if(o.count("-flash")) fl.d=load(o["-flash"]);
  sd.lat_rd=atof(opt("-lat","300").c_str());
  vector<vector<string>> sc; size_t sp=0; double wake=-1; if(o.count("-script")){ ifstream f(o["-script"]); string l; while(getline(f,l)){ if(l.empty()||l[0]=='#') continue; size_t k=l.find(' '); sc.push_back({l.substr(0,k), k==string::npos?"":l.substr(k+1)}); } }
  long N=(long)(atof(opt("-ms","1000").c_str())*MHZ*1000); string pre=opt("-shot","shot"); FILE*tr=o.count("-trace")?fopen(o["-trace"].c_str(),"w"):nullptr; double trfrom=atof(opt("-tracefrom","0").c_str());
  FILE*dm=o.count("-dma")?fopen(o["-dma"].c_str(),"w"):nullptr; long dmn=-1; u32 dma=0,dmq=0;
  FILE*au=o.count("-audio")?fopen(o["-audio"].c_str(),"wb"):nullptr; bool every=opt("-frames","0")=="1";
  t->ps_c=1; t->ps_d=1; t->miso=3; t->rxd=1; t->rst_in=1; t->prst=1; t->clk=0; t->pclk=0; t->oclk=0; t->eval();
  if(o.count("-rom")){ auto b=load(o["-rom"]); b.resize(4096,0xFF); for(int i=0;i<1024;i++) S(rom)[i]=b[4*i]|b[4*i+1]<<8|b[4*i+2]<<16|(u32)b[4*i+3]<<24; }
  double tc=0,tp=0; const double Tc=1e6/MHZ,Tp=1e6/25.2; u32 dq=0; int post=-1; bool oc=false,pvs=false; vector<u8> line,img,last; int lw=0,lh=0; long fr=0,ret=0,halted=0; string shot; vector<string> failon; vector<string> wantshot; int shotage=0; map<int,long> unk; string e9; map<u32,long> prof; bool doprof=o.count("-prof");
  auto text=[&](){ vector<string> v; int cols=S(vga__DOT__c_ofs)*2; if(cols<=0||cols>132) cols=80; u32 sa=S(vga__DOT__c_sa); int rows=s.b(0x484)+1; if(rows>60||rows<2) rows=25; for(int y=0;y<rows;y++){ string l; for(int x=0;x<cols;x++){ u32 w=s.m[0x1F0000|((sa+y*cols+x)*2&0xFFFF)]; char c=w&255; l+= (c>=32&&c<127)?c:(c?'.':' '); } v.push_back(l); } return v; };
  auto has=[&](const string&w){ if(S(vga__DOT__a_gfx)) return false; for(auto&l:text()) if(l.find(w)!=string::npos) return true; return false; };
  auto save=[&](const string&f){ if(last.empty()) return; FILE*q=fopen(f.c_str(),"wb"); if(!q){ printf("cannot write %s\n",f.c_str()); return; } fprintf(q,"P6 %d %d 255\n",lw,lh); fwrite(last.data(),1,last.size(),q); fclose(q); };
  u32 stopeip=0;   // stop when an instruction at this linear address has run
  struct Ring{ float ms; u32 cs,ip,fl,r[14]; }; size_t ringi=0,ringn=o.count("-ring")?atoi(opt("-ringn","400000").c_str()):0; vector<Ring> ring(ringn);   // -ring file: the last instructions before the end, with the registers before each
  signal(SIGUSR1,[](int){ peek=1; }); auto T0=chrono::steady_clock::now();
  while(n<N){
    if(peek){ peek=0; printf("[%9.3f ms] peek, instructions %ld, SD blocks read %ld\n",msnow(),ret,sd.nrd); for(auto&x:text()) printf("| %s\n",x.c_str()); fflush(stdout); save(pre+"_peek.ppm"); }
    if(tc<=tp){
      t->sd_di=dq; t->clk=0; t->eval(); t->clk=1; t->eval(); n++; tc+=Tc;
      int c=t->sd_cs_n<<3|t->sd_ras_n<<2|t->sd_cas_n<<1|t->sd_we_n; dq=s.edge(c,t->sd_ba,t->sd_a,t->sd_dqm,t->sd_do,t->sd_oe);
      if(n==40){ t->rst_in=0; t->prst=0; }
      if((n&3)==0) { kb.step(t->ps_hold); t->ps_c=kb.c; t->ps_d=kb.d; }
      t->miso= sd.step(t->cs_n&1,t->sck,t->mosi) | fl.step(t->cs_n>>1&1,t->sck,t->mosi)<<1;
      if(t->post!=post){ post=t->post; printf("[%9.3f ms] POST %02X\n",msnow(),post); if(opt("-stop","")!=""&&post==strtol(o["-stop"].c_str(),0,16)) N=n+1000; }
      if(S(io__DOT__wr)){ int p=S(io__DOT__pa),d=S(io__DOT__wb); if(p==0xE9){ putchar(d); if(d==10) fflush(stdout); } }
      if(S(cpu__DOT__dbg_ret)){ ret++; if(tr&&msnow()>=trfrom) fprintf(tr,"%.4f %05X %08X %s\n",msnow(),X(csb),S(cpu__DOT__dbg_eip),X(pe)?(X(vm)?"v":"p"):"r"); if(stopeip&&X(csb)+S(cpu__DOT__dbg_eip)==stopeip){ printf("[%9.3f ms] reached %08X\n",msnow(),stopeip); N=n; } if(ringn){ Ring&g=ring[ringi++%ringn]; g={(float)msnow(),(u32)X(csb),(u32)S(cpu__DOT__dbg_eip),(u32)((X(pe)?1:0)|(X(vm)?2:0)),{}}; for(int j=0;j<14;j++){ int k=j<8?j:j+9; g.r[j]=Q(rf__BRA__0__KET____DOT__l0__DOT__m)[k]|Q(rf__BRA__0__KET____DOT__l1__DOT__m)[k]<<8|Q(rf__BRA__0__KET____DOT__l2__DOT__m)[k]<<16; } } if(doprof) prof[(X(csb)+S(cpu__DOT__dbg_eip))&~15u]++; }
      halted+=X(halt);
      if(au&&n%1152==0){ int16_t v=t->pcm; fwrite(&v,2,1,au); }
      if(dm){ if(S(gs__DOT__snd__DOT__dm_ack)){ dma=S(gs__DOT__snd__DOT__dm_a); dmq=S(gs__DOT__snd__DOT__dm_q); dmn=n+200; } if(n==dmn) fprintf(dm,"%.1f %06X %02X %04X\n",msnow()*1000,dma,dmq,t->pcm&0xFFFF); }
      if((n&0xFFFFF)==0) for(auto&f:failon) if(has(f)){ printf("[%9.3f ms] gave up: %s\n",msnow(),f.c_str()); for(auto&x:text()) printf("| %s\n",x.c_str()); N=n; }
      if((n&0x3FFF)==0&&sp<sc.size()&&(wake<0||msnow()>=wake)){ wake=-1; auto&l=sc[sp]; const string&k=l[0]; const string&a=l[1]; bool done=true;
        if(k=="wait") done=has(a); else if(k=="waitgfx") done=S(vga__DOT__a_gfx); else if(k=="waittext") done=!S(vga__DOT__a_gfx); else if(k=="keys") done=kb.idle(); else if(k=="failon") failon.push_back(a);
        else if(k=="type") kb.type(a); else if(k=="sleep") wake=msnow()+atof(a.c_str());
        else if(k=="key"){ istringstream is(a); string nm,ud; is>>nm>>ud; auto it=KEYS.find(nm); vector<int> v; if(it!=KEYS.end()) v=it->second; else if(const char*p=strchr(PL,nm[0])) v={PC[p-PL]}; if(ud=="down") kb.mk(v); else if(ud=="up") kb.br(v); else kb.tap(v); }
        else if(k=="gap") kb.gap=atof(a.c_str());
        else if(k=="shot"){ wantshot.push_back(a); } else if(k=="text"){ printf("[%9.3f ms] ---- screen\n",msnow()); for(auto&x:text()){ size_t e=x.find_last_not_of(' '); printf("| %s\n",e==string::npos?"":x.substr(0,e+1).c_str()); } }
        else if(k=="snap"){ // a copy of the process waits here: write options ("ring=file ringn=1000000 ms=20000") to <file>.go and it runs on from this point with them, as often as you like
          fflush(stdout); if(fork()==0){ setsid(); { ofstream(a+".pid")<<getpid(); } for(int gen=0;;gen++){ string g=a+".go"; while(access(g.c_str(),R_OK)) usleep(200000); usleep(100000); map<string,string> v; { ifstream f(g); string w; while(f>>w){ size_t e=w.find('='); v[w.substr(0,e)]=e==string::npos?"1":w.substr(e+1); } } unlink(g.c_str()); if(v.count("exit")) _exit(0);
            if(fork()==0){ if(!freopen((a+"."+to_string(gen)+".log").c_str(),"w",stdout)) _exit(1); if(v.count("ring")){ o["-ring"]=v["ring"]; ringn=v.count("ringn")?atol(v["ringn"].c_str()):1000000; ring.assign(ringn,Ring()); ringi=0; } if(v.count("ms")) N=(long)(atof(v["ms"].c_str())*MHZ*1000); if(v.count("trace")) tr=fopen(v["trace"].c_str(),"w"); if(v.count("from")) trfrom=atof(v["from"].c_str()); if(v.count("ram")) o["-ram"]=v["ram"]; if(v.count("eip")) stopeip=strtoul(v["eip"].c_str(),0,16); break; } while(waitpid(-1,nullptr,WNOHANG)>0); } } }
        else if(k=="mark") printf("[%9.3f ms] %s   clocks %ld, instructions %ld, SD blocks read %ld written %ld\n",msnow(),a.c_str(),n,ret,sd.nrd,sd.nwr);
        else if(k=="quit") N=n+1; else printf("script: unknown word %s\n",k.c_str());
        if(k=="shot"&&!wantshot.empty()) wake=msnow()+60; if(done) sp++; }
    } else { oc=!oc; t->pclk=0; t->eval(); t->pclk=1; t->oclk=oc; t->eval(); tp+=Tp;
      if(t->de){ u32 v=t->rgb; line.push_back((v>>12&63)<<2|(v>>16&3)); line.push_back((v>>6&63)<<2|(v>>10&3)); line.push_back((v&63)<<2|(v>>4&3)); } else if(!line.empty()){ lw=line.size()/3; img.insert(img.end(),line.begin(),line.end()); line.clear(); }
      if(t->vs&&!pvs){ if(!img.empty()){ last.swap(img); lh=last.size()/3/lw; if(wantshot.size()&&++shotage>=3){ for(auto&w:wantshot) save((w[0]=='/'?w:pre+w)+".ppm"); wantshot.clear(); shotage=0; } if(every){ char b[256]; sprintf(b,"%s_%05ld.ppm",pre.c_str(),fr); save(b); } } fr++; img.clear(); } pvs=t->vs; }
  }
  double dt=chrono::duration<double>(chrono::steady_clock::now()-T0).count();
  printf("end %.3f ms, clocks %ld, instructions %ld, halted %.1f%%, frames %ld, SDRAM errors %ld | SD commands %ld blocks read %ld written %ld errors %ld shortest clock %.0f ns%s | %.2f Mclk/s | CS base %08X EIP %08X\n",msnow(),n,ret,100.0*halted/n,fr,s.err,sd.ncmd,sd.nrd,sd.nwr,sd.err,sd.minp*1000,sd.hs?" high speed":"",n/dt/1e6,X(csb),S(cpu__DOT__dbg_eip));
  if(sp<sc.size()) printf("script stopped at line %zu: %s %s\n",sp+1,sc[sp][0].c_str(),sc[sp][1].c_str());
  if(ringn){ FILE*f=fopen(o["-ring"].c_str(),"w"); for(size_t i=ringi>ringn?ringi-ringn:0;i<ringi;i++){ Ring&r=ring[i%ringn]; fprintf(f,"%.3f %08X:%08X %c",r.ms,r.cs,r.ip,"rprv"[r.fl]); for(int k=0;k<14;k++) fprintf(f," %08X",r.r[k]); fputc('\n',f); } fclose(f); }
  if(o.count("-lastshot")) save(o["-lastshot"]); if(o.count("-endtext")) for(auto&x:text()) printf("| %s\n",x.c_str());
  if(o.count("-sdout")){ ofstream f(o["-sdout"],ios::binary); f.write((char*)sd.d.data(),sd.d.size()); } if(o.count("-ram")){ ofstream f(o["-ram"],ios::binary); f.write((char*)s.m.data(),s.m.size()*4); }
  if(doprof){ vector<pair<long,u32>> v; for(auto&x:prof) v.push_back({x.second,x.first}); sort(v.rbegin(),v.rend()); for(size_t i=0;i<v.size()&&i<30;i++) printf("%08X %ld\n",v[i].second,v[i].first); }
  delete t; return s.err||sd.err||sp<sc.size(); }
