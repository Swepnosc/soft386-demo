// dos_soc under cxxrtl with an SDRAM model that checks the timing rules. usage: soc_tb boot.bin seconds_ms [frame prefix]
#include "soc.cc"
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <string>
#include <vector>
using namespace std; typedef uint32_t u32; typedef uint8_t u8;
struct Sdram { vector<u32> m=vector<u32>(1<<21,0); bool act[4]={}; int row[4]={}; long tact[4]={-99,-99,-99,-99},tpre[4]={-99,-99,-99,-99},tref=-99,twr[4]={-99,-99,-99,-99}; long t=0,last=0; bool init=false; u32 p1=0,p2=0; bool v1=false,v2=false; long err=0,nr=0,nw=0,na=0,nref=0;
  void bad(const char*s){ if(err++<20) printf("SDRAM %ld: %s\n",t,s); }
  u32 edge(int c,int ba,int a,int dqm,u32 di,bool oe){ t++; // rising edge of the chip clock; returns what the chip drives until the next one
    v2=v1; p2=p1; v1=false;
    switch(c){ case 3: if(act[ba]) bad("ACT on open bank"); if(t-tpre[ba]<1) bad("tRP"); if(t-tact[ba]<4) bad("tRC"); if(t-tref<4) bad("tRFC"); if(!init) bad("not ready"); act[ba]=true; row[ba]=a; tact[ba]=t; na++; break;
      case 5: if(!act[ba]) bad("READ closed"); if(t-tact[ba]<1) bad("tRCD"); if(a>>10&1) bad("AP"); v1=true; p1=m[(row[ba]<<10)|(ba<<8)|(a&255)]; nr++; break;
      case 4: { if(!act[ba]) bad("WRITE closed"); if(t-tact[ba]<1) bad("tRCD"); if(!oe) bad("no data"); if(v2) bad("bus fight"); u32&w=m[(row[ba]<<10)|(ba<<8)|(a&255)]; for(int i=0;i<4;i++) if(!(dqm>>i&1)) w=(w&~(255u<<8*i))|(di&(255u<<8*i)); twr[ba]=t; nw++; break; }
      case 2: for(int b=0;b<4;b++) if((a>>10&1)||b==ba){ if(act[b]){ if(t-tact[b]<3) bad("tRAS"); if(t-twr[b]<2) bad("tWR"); } act[b]=false; tpre[b]=t; } break;
      case 1: for(int b=0;b<4;b++){ if(act[b]) bad("REF open"); if(t-tpre[b]<1) bad("REF tRP"); } if(t-tref<4) bad("REF tRFC"); if(init&&t-last>1200) bad("refresh late"); last=tref=t; nref++; break;
      case 0: if(a!=0x20) bad("mode"); init=true; break; default:; }
    return v2? p2 : 0xDEADDEADu; } };
struct Kbd { vector<int> q={0x1C,0xF0,0x1C,0xE0,0x75,0xE0,0xF0,0x75,0x76,0x05}; size_t i=0; int bit=-1; long next=0; bool on=false; int fr=0; // 11 bits, 40 us half periods
  template<class T> void run(T&t,long n){ if(!on||i>=q.size()||n<next) return; if(bit<0){ if(t.p_ps__hold.template get<bool>()){ next=n+5400; return; } int d=q[i]; int p=1; for(int k=0;k<8;k++) p^=d>>k&1; fr=(d<<1)|(p<<9)|(1<<10); bit=0; }
    if(bit<22){ if(bit&1) t.p_ps__c.template set<bool>(0); else { t.p_ps__c.template set<bool>(1); t.p_ps__d.template set<bool>(fr>>(bit/2)&1); } bit++; next=n+2160; } else { t.p_ps__c.template set<bool>(1); t.p_ps__d.template set<bool>(1); bit=-1; i++; next=n+10800; } } };
struct Flash { int n=0; int cmd=0,addr=0; bool sck=false; int out=1; int run(bool cs,bool ck,bool di){ if(cs){ n=0; cmd=0; addr=0; sck=ck; return 1; } if(ck&&!sck){ if(n<8) cmd=cmd<<1|di; else if(n<32) addr=addr<<1|di; n++; } if(!ck&&sck&&n>=32){ int a=addr+(n-32)/8; int v=a==0?0x9F:a; out=v>>(7-(n-32)%8)&1; } sck=ck; return out; } };
int main(int ac,char**av){ Kbd kb; Flash fl;
  cxxrtl_design::p_dos__soc t; Sdram s; long ms=ac>2?atol(av[2]):20; string pre=ac>3?av[3]:"";
  FILE*f=fopen(av[1],"rb"); vector<u8> b(4096,0); if(fread(b.data(),1,4096,f)==0) return 1; fclose(f);
  for(int i=0;i<1024;i++) t.memory_p_rom.data[i].set<u32>(b[4*i]|b[4*i+1]<<8|b[4*i+2]<<16|(u32)b[4*i+3]<<24);
  // clocks: 54 MHz and 25.2 MHz; picoseconds
  double tc=0,tp=0; const double Tc=1e6/54,Tp=1e6/25.2; long n=0; bool pvs=false; vector<u8> line,img; int w=0,h=0,fr=0; int post=-1; bool oc=false; u32 dq=0; long N=ms*54000L; long lastn=0,cn[8]={},l[4]={};
  t.p_ps__c.set<bool>(1); t.p_ps__d.set<bool>(1); t.p_miso.set<u32>(3); t.p_rxd.set<bool>(1); t.p_rst__in.set<bool>(1); t.p_prst.set<bool>(1);
  FILE*au=pre.empty()?nullptr:fopen((pre+"_audio.txt").c_str(),"w");
  while(n<N){
    if(tc<=tp){ // system clock: the chip sees the inverted clock, half a period after the last edge
      t.p_sd__di.set<u32>(dq); t.p_clk.set<bool>(0); t.step(); t.p_clk.set<bool>(1); t.step(); n++; tc+=Tc;
      int c=t.p_sd__cs__n.get<bool>()<<3|t.p_sd__ras__n.get<bool>()<<2|t.p_sd__cas__n.get<bool>()<<1|t.p_sd__we__n.get<bool>();
      // commands set at this edge are taken by the chip half a clock later; the data then read is sampled two edges on
      dq=s.edge(c,t.p_sd__ba.get<u32>(),t.p_sd__a.get<u32>(),t.p_sd__dqm.get<u32>(),t.p_sd__do.get<u32>(),t.p_sd__oe.get<bool>());
      if(n==40){ t.p_rst__in.set<bool>(0); t.p_prst.set<bool>(0); }
      { int ms_=t.p_cpu_2e_core_2e_u__mem_2e_mst.get<u32>(),bs=t.p_cpu_2e_core_2e_u__biu_2e_bs.get<u32>(); cn[0]+=ms_==5; cn[1]+=ms_==2; cn[2]+=bs==2; cn[3]+=bs==1; cn[4]+=!t.p_cpu_2e_core_2e_u__seq_2e_uv.get<bool>(); }
      kb.run(t,n); { int so=fl.run(t.p_cs__n.get<u32>()>>1&1,t.p_sck.get<bool>(),t.p_mosi.get<bool>()); t.p_miso.set<u32>(1|so<<1); }
      int p=t.p_post.get<u32>(); if(p==2&&post!=2) kb.on=true; if(p!=post){ printf("%8.3f ms (%ld clk, +%ld) post %02X   before it: load wait %ld, ML %ld, store on bus %ld, read on bus %ld | sdram r %ld w %ld act %ld\n",n/54000.0,n,n-lastn,p,cn[0],cn[1],cn[2],cn[3],s.nr-l[0],s.nw-l[1],s.na-l[2]); memset(cn,0,sizeof cn); l[0]=s.nr;l[1]=s.nw;l[2]=s.na; post=p; lastn=n; fflush(stdout); if(p==0xFF) N=min(N,n+54000*40); if(p==0xEE) break; }
      if(au&&n%1152==0) fprintf(au,"%d\n",(int)(int16_t)t.p_pcm.get<u32>());
    } else { t.p_pclk.set<bool>(0); t.step(); oc=!oc; t.p_pclk.set<bool>(1); if(oc) t.p_oclk.set<bool>(1); else t.p_oclk.set<bool>(0); t.step(); tp+=Tp;
      bool de=t.p_de.get<bool>(),vs=t.p_vs.get<bool>(); if(de){ u32 v=t.p_rgb.get<u32>(); line.push_back((v>>12&63)<<2|(v>>16&3)); line.push_back((v>>6&63)<<2|(v>>10&3)); line.push_back((v&63)<<2|(v>>4&3)); } else if(!line.empty()){ w=line.size()/3; img.insert(img.end(),line.begin(),line.end()); h++; line.clear(); }
      if(vs&&!pvs){ if(h&&!pre.empty()){ char fn[256]; sprintf(fn,"%s_%03d.ppm",pre.c_str(),fr); FILE*o=fopen(fn,"wb"); fprintf(o,"P6 %d %d 255\n",w,(int)(img.size()/3/w)); fwrite(img.data(),1,img.size(),o); fclose(o); } fr++; img.clear(); h=0; } pvs=vs; }
  }
  printf("frames %d, SDRAM errors %ld, reads %ld writes %ld activates %ld refreshes %ld, clocks %ld\n",fr,s.err,s.nr,s.nw,s.na,s.nref,n);
  if(ac>4){ FILE*o=fopen(av[4],"wb"); fwrite(s.m.data(),4,s.m.size(),o); fclose(o); } return s.err!=0; }
