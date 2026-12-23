// sim_soc: +flash=img +max=cycles +until=text +wait=text +in=text +trace=N   (UART text goes to stdout, a summary to stderr)
#ifndef CLKHZ
#define CLKHZ 54000000
#endif
#include "Vtb_soc.h"
#include "Vtb_soc___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <chrono>
static std::string arg(const char*n,const char*d){ std::string p=std::string("+")+n+"="; const char*m=Verilated::commandArgsPlusMatch((std::string(n)+"=").c_str()); return *m? std::string(m+p.size()):std::string(d); }
int main(int ac,char**av){ Verilated::commandArgs(ac,av); Vtb_soc*t=new Vtb_soc; auto*r=t->rootp;
  std::string fl=arg("flash","flash.img"),until=arg("until",""),wait=arg("wait",""),in=arg("in",""); long max=atol(arg("max","100000000").c_str());
  for(size_t i;(i=in.find("\\n"))!=std::string::npos;) in.replace(i,2,"\n");
  FILE*f=fopen(fl.c_str(),"rb"); if(!f){perror(fl.c_str());return 1;} int c; long n=0; while((c=getc(f))!=EOF&&n<8388608) r->tb_soc__DOT__fl__DOT__mem[n++]=c; for(;n<8388608;n++) r->tb_soc__DOT__fl__DOT__mem[n]=0xff; fclose(f);
  for(n=0;n<2097152;n++) r->tb_soc__DOT__ram__DOT__mem[n]=0xAAAAAAAA;
  std::string lfn=arg("log",""),line; FILE*lf=lfn.size()?fopen(lfn.c_str(),"w"):0;   // +log=file: instructions, clock and text of every console line
  t->clk=0;t->rst=1;t->rxd=1; long cyc=0; const double bit=double(CLKHZ)/115200; int rs=0; double rt=0; unsigned sh=0; std::string out; size_t ip=0; int ts=-1; double tt=0; int tch=0; int post=-1; bool stop=false; auto t0=std::chrono::steady_clock::now();
  while(cyc<max&&!Verilated::gotFinish()&&!stop){
    t->clk=1; t->eval(); t->clk=0; t->eval(); cyc++; if(cyc==20) t->rst=0;
    if(t->post!=post){post=t->post;}
    // UART receiver on txd
    if(rs==0){ if(!t->txd&&cyc>30){rs=1;rt=cyc+bit*1.5;sh=0;} } else if(cyc>=rt){ if(rs<=8){sh|=(unsigned)t->txd<<(rs-1);rs++;rt+=bit;} else { rs=0; putchar(sh); if(lf){ if(sh>=32) line+=(char)sh; else if(sh==10){ fprintf(lf,"%ld\t%ld\t%s\n",0L,cyc,line.c_str()); fflush(lf); line.clear(); } } if(sh==10) fflush(stdout); out+=(char)sh; if(out.size()>4096) out.erase(0,2048); if(until.size()&&ip>=in.size()&&out.find(until)!=std::string::npos) stop=true; if(ip>0&&0) ; } }
    // UART transmitter on rxd
    if(ts<0){ if(ip<in.size()&&(wait.empty()||(out.size()>=wait.size()&&out.find(wait)!=std::string::npos))&&(cyc&0xFFFF)==0){ tch=in[ip++]; if(ip==in.size()) out.clear(); ts=0; tt=cyc; t->rxd=0; } }
    else if(cyc>=tt+bit*(ts+1)){ ts++; if(ts<=8) t->rxd=tch>>(ts-1)&1; else if(ts==9) t->rxd=1; else ts=-1; }
  }
  fflush(stdout); double dt=std::chrono::duration<double>(std::chrono::steady_clock::now()-t0).count();
  fprintf(stderr,"\n[sim_soc] %ld clocks (%.3f s), post %02x, %.2f MHz simulated\n",cyc,cyc/double(CLKHZ),post,cyc/dt/1e6); return 0; }
