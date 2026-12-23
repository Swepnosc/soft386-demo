// Lockstep: the SoC RTL with t386 against the reference interpreter, instruction by instruction.
// The RTL leads. When the first uop of the next instruction enters S2, everything before it has committed: registers, flags,
// selectors, CR0/2/3 and EIP are compared there. All 8 MB of RAM are compared every +memchk instructions.
// +flash=img +bios=bios.bin | +ram=direct.ram   +max=clocks +until=text +wait=text +in=text +memchk=N +hist=N
#ifndef CLKHZ
#define CLKHZ 54000000
#endif
#include "Vtb_soc.h"
#include "Vtb_soc___024root.h"
#include "verilated.h"
#include "reflib.h"
#include "dut_t386.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <chrono>
static std::string arg(const char*n,const char*d){ std::string p=std::string("+")+n+"="; const char*m=Verilated::commandArgsPlusMatch((std::string(n)+"=").c_str()); return *m? std::string(m+p.size()):std::string(d); }
static const char*rn[]={"eax","ecx","edx","ebx","esp","ebp","esi","edi"}; static const char*sn[]={"es","cs","ss","ds","fs","gs"};
static void show(const char*t,const st&s){ fprintf(stderr,"%s eip %08x",t,s.eip); for(int i=0;i<8;i++) fprintf(stderr," %s %08x",rn[i],s.gpr[i]); fprintf(stderr,"\n    fl %05x",s.fl); for(int i=0;i<6;i++) fprintf(stderr," %s %04x",sn[i],s.sel[i]); fprintf(stderr," cr0 %08x cr2 %08x cr3 %08x\n",s.cr0,s.cr2,s.cr3); }
// count of the shift with its ModRM at m, for the forms with an immediate: the byte behind the memory operand. -1: not in the bytes that could be read
static int immcount(const uint8_t*b,int m,int n,bool a32){ if(m>=n) return -1; int md=b[m]>>6,rm=b[m]&7,p=m+1;
  if(md!=3){ if(a32){ if(rm==4){ if(p>=n) return -1; if(md==0&&(b[p]&7)==5) p+=4; p++; } else if(md==0&&rm==5) p+=4; if(md) p+=md==1?1:4; } else if(md==0&&rm==6) p+=2; else p+=md; } return p<n? b[p]&31 : -1; }
// what the 80386 manual leaves undefined after a shift or rotate by c: AF after a shift, OF unless c is 1; a double shift leaves OF always, and by more than its operand everything.
// Count 0 changes no flag. CF is defined whenever the count is not 0.
static uint32_t undef_shift(int c,bool shift,bool dbl,int size){ const uint32_t A=16,O=0x800; if(c==0) return 0; if(c<0) return A|O; if(dbl) return c>=size&&size==16? 0x8D5 : A|O; return (shift?A:0)|(c==1?0:O); }
// flags that the 80386 manual leaves undefined after the instruction at b (the RTL's value is then taken over). d32: 32-bit code segment, cl: CL in front of the instruction
static uint32_t undef(const uint8_t*b,int n,bool d32,int cl){ int i=0; bool a32=d32,o32=d32; for(int k=0;k<n;k++){ if(b[k]==0x67) a32=!d32; else if(b[k]==0x66) o32=!d32; else if(b[k]!=0xF0&&b[k]!=0xF2&&b[k]!=0xF3&&b[k]!=0x26&&b[k]!=0x2E&&b[k]!=0x36&&b[k]!=0x3E&&b[k]!=0x64&&b[k]!=0x65) break; } cl&=31; while(i<n&&(b[i]==0x66||b[i]==0x67||b[i]==0xF0||b[i]==0xF2||b[i]==0xF3||b[i]==0x26||b[i]==0x2E||b[i]==0x36||b[i]==0x3E||b[i]==0x64||b[i]==0x65)) i++; if(i>=n) return 0; uint8_t o=b[i],m=i+1<n?b[i+1]:0; int g=m>>3&7; const uint32_t C=1,P=4,A=16,Z=64,S=128,O=0x800;
  if(o==0x0F){ o=m; if(o==0xA3||o==0xAB||o==0xB3||o==0xBB||o==0xBA) return P|A|S|O|Z; if(o==0xBC||o==0xBD) return C|P|A|S|O; if(o==0xAF) return P|A|Z|S; if(o==0xA4||o==0xA5||o==0xAC||o==0xAD) return undef_shift(o&1?cl:immcount(b,i+2,n,a32),true,true,o32?32:16); return 0; }
  if((o<0x40&&(o&7)<6&&((o>>3)==1||(o>>3)==4||(o>>3)==6))||o==0x84||o==0x85||o==0xA8||o==0xA9) return A; if(o>=0x80&&o<=0x83&&(g==1||g==4||g==6)) return A;
  if(o==0xF6||o==0xF7){ if(g<2) return A; if(g==4||g==5) return P|A|Z|S; if(g>=6) return C|P|A|Z|S|O; } if(o==0x69||o==0x6B) return P|A|Z|S;
  if(o==0xC0||o==0xC1||(o>=0xD0&&o<=0xD3)) return undef_shift(o<0xD0? immcount(b,i+1,n,a32) : o<0xD2? 1 : cl,g>=4,false,0); if(o==0x27||o==0x2F) return O; if(o==0x37||o==0x3F) return O|S|Z|P; if(o==0xD4||o==0xD5) return O|A|C; return 0; }
// FNSTSW AX. Without an x87 the core gives FFFFh (a choice, ../../cpu/README.md), the reference leaves AX as it is; the reference is made to follow
static bool fnstsw(const uint8_t*b,int n){ int i=0; while(i<n&&(b[i]==0x66||b[i]==0x67)) i++; return i+1<n&&b[i]==0xDF&&b[i+1]==0xE0; }
int main(int ac,char**av){ Verilated::commandArgs(ac,av); Vtb_soc*t=new Vtb_soc; auto*r=t->rootp;
  std::string fl=arg("flash",""),ramf=arg("ram",""),bios=arg("bios",""),until=arg("until",""),wait=arg("wait",""),in=arg("in",""); long max=atol(arg("max","100000000").c_str()),memchk=atol(arg("memchk","200000").c_str()); int hist=atoi(arg("hist","24").c_str()); bool nosel=atoi(arg("nosel","0").c_str());
  for(size_t i;(i=in.find("\\n"))!=std::string::npos;) in.replace(i,2,"\n");
  uint8_t*ref=ref_init(bios.size()?bios.c_str():0,ramf.size()?ramf.c_str():0); if(!ref){fprintf(stderr,"cannot read the images\n");return 1;}
  long n=0; int c; if(fl.size()){ FILE*f=fopen(fl.c_str(),"rb"); if(!f){perror(fl.c_str());return 1;} while((c=getc(f))!=EOF&&n<8388608) r->tb_soc__DOT__fl__DOT__mem[n++]=c; fclose(f);} for(;n<8388608;n++) r->tb_soc__DOT__fl__DOT__mem[n]=0xff;
  auto&mem=r->tb_soc__DOT__ram__DOT__mem; for(n=0;n<2097152;n++) mem[n]=((uint32_t*)ref)[n]; if(!ramf.size()) for(n=0xFF000/4;n<0x100000/4;n++) mem[n]=0xAAAAAAAA;
  std::string lfn=arg("log",""),line; FILE*lf=lfn.size()?fopen(lfn.c_str(),"w"):0;   // +log=file: instructions, clock and text of every console line
  t->clk=0;t->rst=1;t->rxd=1; long cyc=0,ins=0,isrs=0,rest=0,nextchk=memchk; const double bit=double(CLKHZ)/115200; int rs=0; double rt=0; unsigned sh=0; std::string out; size_t ip=0; int ts=-1; double tt=0; int tch=0; bool stop=false,bad=false; auto t0=std::chrono::steady_clock::now();
  bool pend=false,pia=false,evt=false,first=true; uint32_t peip=0; int vec=-1; st R,D; struct H{uint32_t eip;uint8_t b[12];uint8_t n;uint32_t eax,esp;}; std::vector<H> hv(hist); long hn=0; uint32_t badw=~0u; int badn=0; long idle=0;
  while(cyc<max&&!Verilated::gotFinish()&&!stop&&!bad){
    bool ia=DUT_IACK(r),dgo=DUT_DGO(r)||ia,adv=DUT_ADV1(r),kill=DUT_KILL(r),iod=DUT_IO_DONE(r); ioev e; bool inta=false; if(iod){ inta=DUT_IO_INTA(r); uint32_t be=DUT_IO_BE(r),d=DUT_IO_WE(r)?DUT_IO_WD(r):DUT_IO_Q(r); int l=be&1?0:be&2?1:be&4?2:3; e.we=DUT_IO_WE(r); e.port=DUT_IO_A(r)*4+l; e.size=__builtin_popcount(be); e.data=d>>8*l; }
    t->clk=1; t->eval(); bool cf=false; if(pend){ if(kill) pend=false; else if(adv){ pend=false; cf=true; } } uint32_t ceip=peip; bool cia=pia; if(iod){ if(inta) vec=DUT_IO_Q(r)&255; else ref_push_io(e); } if(dgo){ pend=true; pia=ia; peip=DUT_XSTART(r); }
    if(cf&&lf){ static bool a,b,u; const char*w=0; if(!a&&ceip>=0x100000&&ceip<0x800000){a=true;w="<32-bit code at 1 MB: decompressor>";} if(!b&&ceip>=0xC0000000u){b=true;w="<kernel at C0000000>";} if(!u&&b&&ceip>=0x8000000&&ceip<0xC0000000u){u=true;w="<first user instruction>";} if(w) fprintf(lf,"%ld\t%ld\t%s\n",ins,cyc,w); }
    if(cf){ idle=0; dut_get(r,D); D.eip=ceip; uint8_t b[12]; int nb=0; uint32_t um=0;
      if(first){ first=false; if(bios.size()) ref_setgpr(2,D.gpr[2]); ref_get(&R); }
      else if(evt){ evt=false; if(vec<0){ fprintf(stderr,"\n[lockstep] the RTL took an event that is not INTR (ic=%d), clock %ld\n",DUT_IC(r),cyc); show("  RTL      ",D); show("  reference",(ref_get(&R),R)); for(long k=hn>hist?hn-hist:0;k<hn;k++){ H&h=hv[k%hist]; fprintf(stderr,"    %08x eax %08x esp %08x ",h.eip,h.eax,h.esp); for(int i=0;i<h.n;i++) fprintf(stderr," %02x",h.b[i]); fprintf(stderr,"\n"); } bad=true; break; } ref_isr(vec); vec=-1; isrs++; ref_get(&R); }   // first instruction of the handler
      else { ref_get(&R); if(!cia) { R.fl&=~0x10000u; D.fl&=~0x10000u; } bool same=D.eip==R.eip&&!memcmp(D.gpr,R.gpr,32)&&D.fl==R.fl&&(nosel||!memcmp(D.sel,R.sel,24)); if(same&&!cia) {rest++; goto next;} nb=ref_code(b,12); if(cia&&D.eip==R.eip&&D.gpr[1]!=R.gpr[1]&&ref_rep_partial(D.gpr[1])==1){ ref_get(&R); evt=true; goto cmp; } H&h=hv[hn++%hist]; h.eip=R.eip;h.n=nb;memcpy(h.b,b,12);h.eax=R.gpr[0];h.esp=R.gpr[4]; um=undef(b,nb,ref_code32(),R.gpr[1]&255); ref_step(); if(fnstsw(b,nb)) ref_setgpr(0,R.gpr[0]|0xFFFF); ins++; ref_get(&R); if(um&&((D.fl^R.fl)&~um)==0&&D.fl!=R.fl){ ref_setflags(D.fl,um); ref_get(&R); } if(cia) evt=true; }
      cmp: if(!cia) { R.fl&=~0x10000u; D.fl&=~0x10000u; } { const char*why=0; char buf[64];   // RF set by IRET is visible only when an event comes before the next instruction
        if(ref_err()) why=ref_err(); else if(D.eip!=R.eip) why="EIP"; else { for(int i=0;i<8&&!why;i++) if(D.gpr[i]!=R.gpr[i]) why=rn[i]; if(!why&&D.fl!=R.fl){sprintf(buf,"flags (RTL xor reference = %x)",D.fl^R.fl);why=buf;} for(int i=0;i<6&&!why&&!nosel;i++) if(D.sel[i]!=R.sel[i]) why=sn[i]; if(!why&&((D.cr0^R.cr0)&0x8000000F)) why="cr0"; if(!why&&(D.cr3^R.cr3)&~0xFFF) why="cr3"; if(!why&&D.cr2!=R.cr2) why="cr2"; }
        if(why){ fflush(stdout); fprintf(stderr,"\n[lockstep] FIRST DIFFERENCE after %ld instructions, clock %ld: %s\n",ins,cyc,why); show("  RTL      ",D); show("  reference",R); fprintf(stderr,"  last instructions (oldest first; the last one is the suspect):\n"); for(long k=hn>hist?hn-hist:0;k<hn;k++){ H&h=hv[k%hist]; fprintf(stderr,"    %08x eax %08x esp %08x ",h.eip,h.eax,h.esp); for(int i=0;i<h.n;i++) fprintf(stderr," %02x",h.b[i]); fprintf(stderr,"\n"); } bad=true; } }
      if(!bad&&ins>=nextchk){ nextchk=ins+memchk; uint32_t*w=(uint32_t*)ref; long k; for(k=0;k<2097152;k++) if(mem[k]!=w[k]&&!(k>=0xFF000/4&&k<0x100000/4)) break; if(k<2097152){ if(badw==(uint32_t)k&&++badn>=3){ fprintf(stderr,"\n[lockstep] MEMORY DIFFERS after %ld instructions at %08lx: RTL %08x reference %08x (last good check %ld instructions earlier)\n",ins,k*4,mem[k],w[k],memchk); bad=true; } if(badw!=(uint32_t)k){badw=k;badn=1;} nextchk=ins+50; } else badw=~0u; }
    }
    next: t->clk=0; t->eval(); cyc++; if(cyc==20) t->rst=0; if(++idle>20000000){fprintf(stderr,"\n[lockstep] no instruction for 20M clocks\n");bad=true;}
    if(rs==0){ if(!t->txd&&cyc>30){rs=1;rt=cyc+bit*1.5;sh=0;} } else if(cyc>=rt){ if(rs<=8){sh|=(unsigned)t->txd<<(rs-1);rs++;rt+=bit;} else { rs=0; putchar(sh); if(lf){ if(sh>=32) line+=(char)sh; else if(sh==10){ fprintf(lf,"%ld\t%ld\t%s\n",ins,cyc,line.c_str()); fflush(lf); line.clear(); } } if(sh==10) fflush(stdout); out+=(char)sh; if(out.size()>4096) out.erase(0,2048); if(until.size()&&ip>=in.size()&&out.find(until)!=std::string::npos) stop=true; } }
    if(ts<0){ if(ip<in.size()&&(wait.empty()||out.find(wait)!=std::string::npos)&&(cyc&0xFFFF)==0){ tch=in[ip++]; if(ip==in.size()) out.clear(); ts=0; tt=cyc; t->rxd=0; } } else if(cyc>=tt+bit*(ts+1)){ ts++; if(ts<=8) t->rxd=tch>>(ts-1)&1; else if(ts==9) t->rxd=1; else ts=-1; }
  }
  fflush(stdout); double dt=std::chrono::duration<double>(std::chrono::steady_clock::now()-t0).count(); if(!bad) { ref_get(&R); }
  fprintf(stderr,"\n[lockstep] %s: %ld instructions agreed, %ld interrupts, %ld restarts, %ld clocks (CPI %.2f), eip %08x, %.2f MHz\n",bad?"STOPPED":"OK",ins-(bad?1:0),isrs,rest,cyc,ins?(double)cyc/ins:0,R.eip,cyc/dt/1e6); return bad; }
