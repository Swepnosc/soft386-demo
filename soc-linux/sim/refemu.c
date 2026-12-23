// Reference machine: the tiny386 interpreter (BSD-3, https://github.com/hchunhui/tiny386, commit 10003c3) in 386 / no-FPU
// mode, plus C models of exactly the devices that soc.v has. Same BIOS, same flash image, same port map.
//   ./build_refemu.sh [tiny386 dir]                run: refemu bios.bin flash.img [options]
// Time is counted in instructions (IPS per second), so every run is repeatable.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <poll.h>
#include <termios.h>
static int no_sleep(unsigned u){(void)u;return 0;}
#define usleep no_sleep
#define cpu_abort cpu_abort_orig
static void hook_ad(unsigned char*p,int bit,int kind); static void hook_desc(void*c,int sel,unsigned w2,int seg);
#define HOOK_AD(p,b,k) hook_ad(p,b,k)
#define HOOK_DESC(c,s,w,g) hook_desc(c,s,w,g)
// after STI, MOV SS and POP SS the interpreter runs the next instruction in the same step; the lockstep library must not (interrupts come from the RTL there)
#ifdef REFEMU_LIB
#define DESC_WR 1
static unsigned char*ad_p[2]; static int ad_n;     // accessed bits that the present translation has set
#define HOOK_WALK ad_n=0
#define HOOK_DENY while(ad_n) *ad_p[--ad_n]&=~0x20
#define FAULT_RF cpu->flags|=RF   // a 386 pushes RF=1 for faults; tiny386 does not
#define ONE_MORE
#define STI_MORE
#else
#define DESC_WR 0
#define HOOK_WALK
#define HOOK_DENY
#define FAULT_RF
#define ONE_MORE stepcount++;
#define STI_MORE if(cpu->intr||stepcount<2) stepcount=2
#endif
#include "i386_hooked.c"
#undef cpu_abort
#undef usleep
void cpu_abort(CPUI386*c,int code){cpu_abort_orig(c,code);}

static uint8_t *ram; static uint8_t rom[4096]; static uint8_t *flash; static long flash_sz; static uint32_t RAMSZ=8<<20;
static CPUI386 *cpu; static uint64_t T; static uint32_t IPS=9000000; static long n_ins;
static FILE *iolog; static int opstat, quiet;
// ---- statistics: port x direction x phase
enum{PH_BIOS,PH_SETUP,PH_KERN,PH_USER}; static const char*phn[]={"bios","setup","kernel","user"};
static struct{long n[4][2];}pst[65536]; static int phase(void){
  if(cpu->cr0&0x80000000u) return PH_KERN; uint32_t pc=cpu->seg[SEG_CS].base+cpu->ip; if(cpu->cr0&1) return pc<0xF0000||pc>=0x100000?PH_KERN:PH_BIOS;
  return (pc>=0xF0000)?PH_BIOS:PH_SETUP;}
// ---- PIC (one 8259A, edge triggered, no slave)
static struct{uint8_t irr,isr,imr,base,icw,rsel,last;}pic={0,0,0xff,8,0,0,0};
static int pic_off; static void pic_eval(void){ if(pic_off){cpu->intr=false;return;} uint8_t r=pic.irr&~pic.imr; int i; for(i=0;i<8;i++){ if(pic.isr>>i&1) break; if(r>>i&1){ cpu->intr=true; return; } } cpu->intr=false;}
static void pic_line(int n,int v){ if(v&&!(pic.last>>n&1)) pic.irr|=1<<n; if(!v) pic.irr&=~(1<<n); pic.last=(pic.last&~(1<<n))|(v<<n); pic_eval(); }
static int pic_ack(void*o){uint8_t r=pic.irr&~pic.imr; int i; for(i=0;i<8;i++){ if(pic.isr>>i&1) break; if(r>>i&1){ pic.irr&=~(1<<i); pic.isr|=1<<i; pic_eval(); return pic.base+i; } } pic_eval(); return pic.base+7;}
static void pic_w(int a,uint8_t v){
  if(a==0){ if(v&0x10){pic.icw=1;pic.imr=0;pic.isr=0;pic.irr=0;pic.rsel=0;} else if(v&8){ if(v&2) pic.rsel=v&1; }
    else if((v>>5)==1){int i;for(i=0;i<8;i++) if(pic.isr>>i&1){pic.isr&=~(1<<i);break;}} else if((v>>5)==3) pic.isr&=~(1<<(v&7)); }
  else { if(pic.icw==1){pic.base=v&0xf8;pic.icw=2;} else if(pic.icw==2) pic.icw=3; else if(pic.icw==3) pic.icw=0; else pic.imr=v; }
  pic_eval(); }
static uint8_t pic_r(int a){return a?pic.imr:(pic.rsel?pic.isr:pic.irr);}
// ---- PIT channel 0
static int pit_off; static struct{uint32_t reload; uint64_t t0; uint8_t mode,rw,wl,wphase,rphase,latched; uint16_t lat; int armed; uint64_t fired;}pit;
static uint64_t pit_now(void){return T*1193182ull/IPS;}
static uint16_t pit_cnt(void){uint64_t d=pit_now()-pit.t0; uint32_t r=pit.reload?pit.reload:65536; if(pit.mode==2||pit.mode==3){return r-(d%r);} return (uint16_t)(r-d);}
static void pit_w(int a,uint8_t v){
  if(a==3){ if(v>>6) return; if((v>>4&3)==0){ if(!pit.latched){pit.lat=pit_cnt();pit.latched=1;pit.rphase=0;} return;} pit.rw=v>>4&3; pit.mode=v>>1&7; if(pit.mode>5)pit.mode-=4; pit.wphase=pit.rphase=pit.latched=0; pit.armed=0; pic_line(0,pit.mode!=0); }
  else if(a==0){ uint16_t n; if(pit.rw==1) n=v; else if(pit.rw==2) n=v<<8; else if(!pit.wphase){pit.wl=v;pit.wphase=1;return;} else {n=pit.wl|v<<8;pit.wphase=0;}
    pit.reload=n; pit.t0=pit_now(); pit.fired=0; pit.armed=1; if(pit.mode==0) pic_line(0,0);} }
static uint8_t pit_r(int a){ if(a!=0) return 0xff; uint16_t c=pit.latched?pit.lat:pit_cnt(); if(pit.rw==1){pit.latched=0;return c;} if(pit.rw==2){pit.latched=0;return c>>8;} if(!pit.rphase){pit.rphase=1;return c;} pit.rphase=0;pit.latched=0;return c>>8; }
static void pit_tick(void){ if(pit_off||!pit.armed) return; uint64_t d=pit_now()-pit.t0; uint32_t r=pit.reload?pit.reload:65536;
  if(pit.mode==2||pit.mode==3){ uint64_t k=d/r; if(k!=pit.fired){pit.fired=k; pic_line(0,0); pic_line(0,1);} }
  else if(d>=r&&!pit.fired){pit.fired=1; pic_line(0,0); pic_line(0,1);} }
// ---- 16450 UART, IRQ4, no FIFO
static struct{uint8_t ier,lcr,mcr,scr,rbr,dr,thre_ip,dll,dlm; uint64_t txdone;}ua; static char*inq; static size_t inl,inp; static uint64_t in_at; static int tty_in; static const char*waitfor; static char lastout[64];
static int drop4; static void ua_irq(void){ int p=!drop4&&((ua.ier&1&&ua.dr)||(ua.ier&2&&ua.thre_ip)); pic_line(4,p); }
static int txbusy(void){return T<ua.txdone;}
static uint64_t chtime(void){unsigned d=ua.dll|ua.dlm<<8; if(!d)d=1; return (uint64_t)IPS*10*d/115200;}
static uint8_t ua_r(int a){ uint8_t v; switch(a){ case 0: if(ua.lcr&0x80) return ua.dll; ua.dr=0; ua_irq(); return ua.rbr; case 1: return ua.lcr&0x80?ua.dlm:ua.ier;
  case 2: if(ua.ier&1&&ua.dr) return 4; if(ua.ier&2&&ua.thre_ip){ua.thre_ip=0;ua_irq();return 2;} return 1; case 3:return ua.lcr; case 4:return ua.mcr; case 5: v=ua.dr|(txbusy()?0:0x60); return v; case 6:return 0xB0; default:return ua.scr;} }
static void ua_w(int a,uint8_t v){ switch(a){ case 0: if(ua.lcr&0x80){ua.dll=v;break;} if(!quiet||1){ putchar(v); fflush(stdout);} memmove(lastout,lastout+1,62); lastout[62]=v; ua.txdone=T+chtime(); ua.thre_ip=0; ua_irq(); break;
  case 1: if(ua.lcr&0x80){ua.dlm=v;break;} if((v&2)&&!(ua.ier&2)&&!txbusy()) ua.thre_ip=1; ua.ier=v&15; ua_irq(); break; case 3:ua.lcr=v;break; case 4:ua.mcr=v&31;break; case 7:ua.scr=v;break; } }
static void ua_tick(void){ static int was; int b=txbusy(); if(was&&!b){ua.thre_ip=1;ua_irq();} was=b;
  if(!ua.dr&&T>=in_at){ if(inp<inl){ if(waitfor&&!strstr(lastout,waitfor)) {in_at=T+IPS/1000;return;} ua.rbr=inq[inp++]; ua.dr=1; ua_irq(); in_at=T+chtime()*4; }
    else if(tty_in){struct pollfd p={0,POLLIN,0}; if(poll(&p,1,0)>0){char c; if(read(0,&c,1)==1){ua.rbr=c;ua.dr=1;ua_irq();}} in_at=T+IPS/2000;} } }
// ---- SPI flash controller (E0 data, E1 control, E4 stream) with a 25-series flash behind it
static struct{uint8_t cs,stream,rx; int st; uint32_t adr; uint8_t cmd;}sp={1,0,0xff,0,0,0};
static uint8_t spi_x(uint8_t v){ uint8_t r=0xff; static const uint8_t id[3]={0x0B,0x40,0x17}; if(sp.cs) return r; if(sp.st==0){sp.cmd=v;sp.adr=0;} else if(sp.cmd==0x9F) r=id[(sp.st-1)%3]; else if(sp.cmd==3){ if(sp.st<=3) sp.adr=sp.adr<<8|v; else {r=sp.adr<flash_sz?flash[sp.adr]:0xff; sp.adr=(sp.adr+1)&0x7fffff;} } sp.st++; return r; }
static void spi_w(int a,uint8_t v){ if(a==0) sp.rx=spi_x(v); else if(a==1){ if((v&1)&&!sp.cs) sp.st=0; if(!(v&1)&&sp.cs) sp.st=0; sp.cs=v&1; sp.stream=v>>1&1; } }
// ---- port decoder: what is not listed reads as FF, except 71h (no RTC: 00)
static int stop; static int drop; // -drop: 1 RTC port floats (FF), 2 no PIT, 3 no PIC, 4 no UART interrupt, 5 no UART, 6 io delay port ignored anyway
static uint8_t io_r(void*o,int p){ uint8_t v; p&=0xffff; pst[p].n[phase()][0]++; if(phase()==PH_KERN&&cpu->cpl==3) pst[p].n[PH_USER][0]++;
  if((p&~1)==0x20) v=pic_r(p&1); else if((p&~3)==0x40) v=pit_r(p&3); else if((p&~7)==0x3F8) v=ua_r(p&7); else if(p==0xE0) v=sp.rx; else if(p==0x71) v=0; else v=0xff;
  if((drop>>1&1&&p==0x71)||(drop>>2&1&&(p&~3)==0x40)||(drop>>3&1&&(p&~1)==0x20)||(drop>>5&1&&(p&~7)==0x3F8)) v=0xff;
  if(iolog) fprintf(iolog,"%ld R %04x %02x %08x\n",n_ins,p,v,cpu->ip); return v; }
static void io_w(void*o,int p,uint8_t v){ p&=0xffff; pst[p].n[phase()][1]++; if(iolog) fprintf(iolog,"%ld W %04x %02x %08x\n",n_ins,p,v,cpu->ip);
  if((p&~1)==0x20) pic_w(p&1,v); else if((p&~3)==0x40) pit_w(p&3,v); else if((p&~7)==0x3F8) ua_w(p&7,v); else if((p&~1)==0xE0) spi_w(p&1,v); else if(p==0x92&&(v&1)) stop=2; }
static uint16_t io_r16(void*o,int p){return io_r(o,p)|io_r(o,p+1)<<8;} static void io_w16(void*o,int p,uint16_t v){io_w(o,p,v);io_w(o,p+1,v>>8);}
static uint32_t io_r32(void*o,int p){ if(p==0xE4){ uint32_t v=0;int i; pst[p].n[phase()][0]++; for(i=0;i<4;i++) v|=(uint32_t)spi_x(0xff)<<8*i; return v;} return io_r16(o,p)|(uint32_t)io_r16(o,p+2)<<16;} static void io_w32(void*o,int p,uint32_t v){io_w16(o,p,v);io_w16(o,p+2,v>>16);}
// ---- memory above RAM: ROM at the top of the 4 GB space; A0000-BFFFF is plain RAM here
static uint8_t im_r(void*o,uint32_t a){ if(a<0x100000) return ram[a]; if(a>=0xFFFFF000u) return rom[a&0xfff]; return 0xff;} static void im_w(void*o,uint32_t a,uint8_t v){ if(a<0x100000) ram[a]=v; }
static uint16_t im_r16(void*o,uint32_t a){return im_r(o,a)|im_r(o,a+1)<<8;} static uint32_t im_r32(void*o,uint32_t a){return im_r16(o,a)|(uint32_t)im_r16(o,a+2)<<16;}
static void im_w16(void*o,uint32_t a,uint16_t v){im_w(o,a,v);im_w(o,a+1,v>>8);} static void im_w32(void*o,uint32_t a,uint32_t v){im_w16(o,a,v);im_w16(o,a+2,v>>16);}
// ---- opcode statistics: executed forms, by operand size, prefix, 0F page, group field and memory/register
static uint32_t ops[2][2][3][2][256][9][2]; // [cs16/32][o16/32][rep:0,F2,F3][0F][op][1+group][mem]
static int peek(uint32_t off,uint8_t*b){ OptAddr r; uint32_t c2=cpu->cr2; int e=cpu->excno; uint32_t er=cpu->excerr; bool ok=translate8(cpu,&r,1,SEG_CS,off); cpu->cr2=c2;cpu->excno=e;cpu->excerr=er; if(!ok) return 0; *b=load8(cpu,&r); return 1; }
static void opcount(void){ int c32=!!(cpu->seg[SEG_CS].flags&SEG_D_BIT),o32=c32,rep=0,of=0,i=0; uint8_t b; uint32_t ip=cpu->ip;
  for(;i<14;i++){ if(!peek(ip+i,&b)) return; if(b==0x66) o32=!c32; else if(b==0xF2) rep=1; else if(b==0xF3) rep=2; else if(b==0x67||b==0xF0||b==0x26||b==0x2E||b==0x36||b==0x3E||b==0x64||b==0x65); else break; }
  if(b==0x0F){of=1; if(!peek(ip+ ++i,&b)) return;} uint8_t m=0; int g=0,mem=0; peek(ip+i+1,&m);
  int hasm= of? !((b&0xF0)==0x80||b==0xA0||b==0xA1||b==0xA8||b==0xA9||b==6||b==8||b==9||b==0xA2||b==0x0B||(b>=0xC8&&b<=0xCF)) : ((b<0x40&&(b&7)<4)||(b>=0x80&&b<=0x8F)||b==0x62||b==0x63||b==0x69||b==0x6B||b==0xC0||b==0xC1||(b>=0xC4&&b<=0xC7)||(b>=0xD0&&b<=0xD3)||(b>=0xD8&&b<=0xDF)||b==0xF6||b==0xF7||b==0xFE||b==0xFF);
  if(hasm){ mem=(m>>6)!=3; int grp= of?(b==0||b==1||b==0xBA):((b>=0x80&&b<=0x83)||b==0x8F||b==0xC0||b==0xC1||(b>=0xD0&&b<=0xD3)||(b>=0xD8&&b<=0xDF)||b==0xF6||b==0xF7||b>=0xFE); if(grp) g=1+(m>>3&7); }
  ops[c32][o32][rep][of][b][g][mem]++; }
// ---- bus-locked read-modify-writes: explicit LOCK, memory XCHG, and the ones an 80386 locks by itself
enum{LK_PFX,LK_XCHG,LK_DESC,LK_DESCA,LK_PDEA,LK_PTEA,LK_PTED,LK_TSS,LK_N}; static const char*lkn[]={"LOCK prefix, memory operand","XCHG with memory","descriptor load into a segment register","  of these, Accessed bit was still 0","page directory entry, A 0->1","page table entry, A 0->1","page table entry, D 0->1","TSS descriptor, busy bit"};
static long lkc[LK_N][2],lksz[2][3]; static FILE*lkf; static int lockstat; static struct{uint32_t ip,cs;long n;int k;}lkx[4096]; static int lkxn;
static void lk(int k,uint32_t la,int sz){ if(!lockstat) return; int x=(la&3)+sz>4; lkc[k][0]++; if(k<2) lksz[k][sz==1?0:sz==2?1:2]++; if(x){ lkc[k][1]++; int i; for(i=0;i<lkxn&&!(lkx[i].ip==cpu->ip&&lkx[i].k==k&&lkx[i].cs==cpu->seg[SEG_CS].sel);i++); if(i==lkxn&&lkxn<4096){lkx[i].ip=cpu->ip;lkx[i].cs=cpu->seg[SEG_CS].sel;lkx[i].k=k;lkxn++;} if(i<4096) lkx[i].n++; } }
static void hook_ad(unsigned char*p,int bit,int kind){ if(!(*p&bit)) lk(LK_PDEA+kind,(uint32_t)(p-ram)&~3,4);
#ifdef REFEMU_LIB
  if(kind==0) ad_n=0; if(kind<2&&!(*p&bit)) ad_p[ad_n++]=p;
#endif
}
static void hook_desc(void*c,int sel,unsigned w2,int seg){ if(!(sel&~3)) return; uint32_t b=((sel&4)?cpu->seg[SEG_LDT].base:cpu->gdt.base)+(sel&~7)+4; if(seg==SEG_TR){ OptAddr m; lk(LK_TSS,b,4); if(DESC_WR&&!(w2&0x200)&&translate_laddr(cpu,&m,3,b,4,0)) store32(cpu,&m,w2|0x200); return;} if(seg==SEG_LDT) return; lk(LK_DESC,b,4); if(!(w2&0x100)&&(w2&0x1000)){ OptAddr m; lk(LK_DESCA,b,4); if((lockstat||DESC_WR)&&translate_laddr(cpu,&m,3,b,4,0)) store32(cpu,&m,w2|0x100); } } // tiny386 itself writes neither the Accessed bit nor, for LTR, the Busy bit back
static void lockcount(void){ int c32=!!(cpu->seg[SEG_CS].flags&SEG_D_BIT),o32=c32,a32=c32,lock=0,seg=-1,i=0; uint8_t b,m; uint32_t ip=cpu->ip;
  for(;i<14;i++){ if(!peek(ip+i,&b)) return; if(b==0x66) o32=!c32; else if(b==0x67) a32=!c32; else if(b==0xF0) lock=1; else if(b==0x26||b==0x2E||b==0x36||b==0x3E) seg=(b>>3)&3; else if(b==0x64||b==0x65) seg=b&7; else if(b==0xF2||b==0xF3); else break; }
  int x=(b==0x86||b==0x87); if(!lock&&!x) return; int sz=(b&1)?(o32?4:2):1; if(b==0x0F){ peek(ip+ ++i,&b); sz=o32?4:2; }
  if(!peek(ip+i+1,&m)||(m>>6)==3) return; uint32_t sn=cpu->next_ip,ea=0; cpu->next_ip=ip+i+2; int g=(m>>3)&7;
  if(!modsib(cpu,!a32,m>>6,m&7,&ea,&seg)){cpu->next_ip=sn;return;} cpu->next_ip=sn; if(b==0xA3||b==0xAB||b==0xB3||b==0xBB) ea+=((int32_t)REGi(g)>>5)*4; lk(x?LK_XCHG:LK_PFX,cpu->seg[seg].base+ea,sz); }
// tiny386 accepts 486 and Pentium opcodes, CR4 and the AC/ID flags even as a 386. A real 386 raises #UD: do the same here.
static int not386(void){ int i=0; uint8_t b,m; uint32_t ip=cpu->next_ip; for(;i<14;i++){ if(!peek(ip+i,&b)) return 0; if(!(b==0x66||b==0x67||b==0xF0||b==0xF2||b==0xF3||b==0x26||b==0x2E||b==0x36||b==0x3E||b==0x64||b==0x65)) break; } if(b!=0x0F) return 0;
  if(!peek(ip+i+1,&b)||!peek(ip+i+2,&m)) return 0; int g=m>>3&7;
  if((b>=0x80&&b<=0x9F)||(b>=0xB2&&b<=0xB7)||(b>=0xBB&&b<=0xBF)) return 0;
  switch(b){ case 0: return g>5; case 1: return g==5||g==7||(m>>6==3&&g!=4&&g!=6); case 2: case 3: case 6: case 0xA0: case 0xA1: case 0xA3: case 0xA4: case 0xA5: case 0xA8: case 0xA9: case 0xAB: case 0xAC: case 0xAD: case 0xAF: return 0;
    case 0xBA: return g<4; case 0x20: case 0x22: return !(g==0||g==2||g==3); case 0x21: case 0x23: return g==4||g==5; case 0x24: case 0x26: return g<6; } return 1; }
static long ud_n; static uint32_t ud_ip;
static void cpu_one(void){ if(not386()){ ud_n++; ud_ip=cpu->next_ip; cpu->ip=cpu->next_ip; cpu->cycle++; {FAULT_RF;} call_isr(cpu,EX_UD,false,1); cpu->ip=cpu->next_ip; } else cpui386_step(cpu,1); }
static struct termios tio0; static void tio_restore(void){tcsetattr(0,TCSANOW,&tio0);}
#ifndef REFEMU_LIB
int main(int ac,char**av){ long max=2000000000L; const char*direct=0,*sio=0,*sop=0,*until=0; int i; char*in=0;
  if(ac<3){fprintf(stderr,"refemu bios.bin flash.img [-n instructions] [-ips N] [-in text] [-wait prompt] [-until text] [-iolog f] [-ports f] [-ops f] [-locks f] [-direct ram8M] [-drop n] [-tty]\n");return 1;}
  for(i=3;i<ac;i++){ if(!strcmp(av[i],"-n")) max=atol(av[++i]); else if(!strcmp(av[i],"-ips")) IPS=atoi(av[++i]); else if(!strcmp(av[i],"-in")) in=av[++i]; else if(!strcmp(av[i],"-wait")) waitfor=av[++i]; else if(!strcmp(av[i],"-until")) until=av[++i];
    else if(!strcmp(av[i],"-iolog")) iolog=fopen(av[++i],"w"); else if(!strcmp(av[i],"-ports")) sio=av[++i]; else if(!strcmp(av[i],"-ops")) {sop=av[++i];opstat=1;} else if(!strcmp(av[i],"-locks")) {lkf=fopen(av[++i],"w");lockstat=1;} else if(!strcmp(av[i],"-direct")) direct=av[++i]; else if(!strcmp(av[i],"-drop")) {drop|=1<<atoi(av[++i]);} else if(!strcmp(av[i],"-tty")) tty_in=1; }
  if(in){inq=in;inl=strlen(in);} if(tty_in&&isatty(0)){struct termios t; tcgetattr(0,&tio0); t=tio0; t.c_lflag&=~(ICANON|ECHO); tcsetattr(0,TCSANOW,&t); atexit(tio_restore);} 
  ram=calloc(1,RAMSZ+4096); memset(ram,0xAA,RAMSZ); FILE*f=fopen(av[1],"rb"); if(!f||fread(rom,1,4096,f)!=4096){perror(av[1]);return 1;} fclose(f); memcpy(ram+0xFF000,rom,4096);
  f=fopen(av[2],"rb"); if(!f){perror(av[2]);return 1;} fseek(f,0,2); flash_sz=ftell(f); rewind(f); flash=malloc(flash_sz); if(fread(flash,1,flash_sz,f)!=flash_sz) return 1; fclose(f);
  CPU_CB*cb; cpu=cpui386_new(3,(char*)ram,RAMSZ,&cb); cb->pic_read_irq=pic_ack; cb->io_read8=io_r;cb->io_write8=io_w;cb->io_read16=io_r16;cb->io_write16=io_w16;cb->io_read32=io_r32;cb->io_write32=io_w32;
  cb->iomem_read8=im_r;cb->iomem_write8=im_w;cb->iomem_read16=im_r16;cb->iomem_write16=im_w16;cb->iomem_read32=im_r32;cb->iomem_write32=im_w32;
  if(direct){ f=fopen(direct,"rb"); if(!f||fread(ram,1,RAMSZ,f)!=RAMSZ){perror(direct);return 1;} fclose(f); cpui386_reset_pm(cpu,0x10000); ua.dll=1; ua.lcr=3; }
  drop4=drop>>4&1; pit_off=drop>>2&1; pic_off=drop>>3&1;
  long halted=0; uint64_t lt=0; while(n_ins<max&&!stop){ if(T-lt>=16||(T&15)==0){ lt=T; pit_tick();ua_tick(); if(until&&strstr(lastout,until)&&inp>=inl) break;}
    if(cpu->halt&&!(cpu->intr&&(cpu->flags&IF))){ T++; halted++; if(!(cpu->flags&IF)&&halted>50000000) {fprintf(stderr,"halted with interrupts off\n");break;} continue; }
    cpu->ip=cpu->next_ip; if(opstat&&!cpu->halt) opcount(); if(lockstat&&!cpu->halt) lockcount(); { long c0=cpu->cycle; if(cpu->intr&&(cpu->flags&IF)) cpui386_step(cpu,1); else cpu_one(); c0=cpu->cycle-c0; if(c0<1) c0=1; n_ins+=c0; T+=c0; } }
  fprintf(stderr,"\n[refemu] %ld instructions, %.3f s machine time (%.3f s halted), stop=%d, #UD on newer opcodes %ld (last at %08x)\n",n_ins,(double)T/IPS,(double)halted/IPS,stop,ud_n,ud_ip);
  if(sio){FILE*o=fopen(sio,"w"); fprintf(o,"port phase reads writes\n"); int p,h; for(p=0;p<65536;p++) for(h=0;h<4;h++) if(pst[p].n[h][0]|pst[p].n[h][1]) fprintf(o,"%04x %s %ld %ld\n",p,phn[h],pst[p].n[h][0],pst[p].n[h][1]); fclose(o);}
  if(sop){FILE*o=fopen(sop,"w"); fprintf(o,"count cs osz rep opcode /reg rm\n"); int a,b,c,d,e,g,m; for(a=0;a<2;a++)for(b=0;b<2;b++)for(c=0;c<3;c++)for(d=0;d<2;d++)for(e=0;e<256;e++)for(g=0;g<9;g++)for(m=0;m<2;m++){uint32_t n=ops[a][b][c][d][e][g][m]; if(n) fprintf(o,"%u %d %d %s %s%02X %s %s\n",n,a?32:16,b?32:16,c==0?"-":c==1?"F2":"F3",d?"0F":"",e,g?(char[]){'/','0'+g-1,0}:"-",m?"mem":"reg");} fclose(o);}
  if(lkf){ int k; fprintf(lkf,"kind; total; crossing a dword\n"); for(k=0;k<LK_N;k++) fprintf(lkf,"%s; %ld; %ld\n",lkn[k],lkc[k][0],lkc[k][1]); fprintf(lkf,"operand sizes 1/2/4: LOCK %ld/%ld/%ld, XCHG %ld/%ld/%ld\n",lksz[0][0],lksz[0][1],lksz[0][2],lksz[1][0],lksz[1][1],lksz[1][2]);
    for(k=0;k<lkxn;k++) fprintf(lkf,"crossing: %s at %04x:%08x, %ld times\n",lkn[lkx[k].k],lkx[k].cs,lkx[k].ip,lkx[k].n); fclose(lkf);}
  return 0; }
#endif
