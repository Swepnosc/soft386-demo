// The reference CPU as a library for lockstep.cpp. I/O data and interrupt vectors come from the RTL, so both sides see the same world.
#define REFEMU_LIB
#include "refemu.c"
#include "reflib.h"
static struct ioev q[4096]; static unsigned qh,qt; static char err[256];
void ref_push_io(struct ioev e){ q[qt++&4095]=e; if(qt-qh>4000) snprintf(err,256,"I/O queue overflow"); }
static uint32_t io(int we,int p,int sz,uint32_t v){ if(qh==qt){ snprintf(err,256,"reference does an I/O %s at port %04x size %d value %x that the RTL did not do",we?"write":"read",p,sz,v); return 0; }
  struct ioev e=q[qh++&4095]; uint32_t m=sz==4?~0u:(1u<<8*sz)-1; if(e.we!=we||e.port!=p||e.size!=sz||(we&&((e.data^v)&m))) snprintf(err,256,"I/O differs: RTL %s %04x size %d %x, reference %s %04x size %d %x",e.we?"OUT":"IN",e.port,e.size,e.data,we?"OUT":"IN",p,sz,v&m); return e.data&m; }
static uint8_t r8(void*o,int p){return io(0,p&0xffff,1,0);} static uint16_t r16(void*o,int p){return io(0,p&0xffff,2,0);} static uint32_t r32(void*o,int p){return io(0,p&0xffff,4,0);}
static void w8(void*o,int p,uint8_t v){io(1,p&0xffff,1,v);} static void w16(void*o,int p,uint16_t v){io(1,p&0xffff,2,v);} static void w32(void*o,int p,uint32_t v){io(1,p&0xffff,4,v);}
uint8_t*ref_init(const char*bios,const char*direct){ FILE*f; ram=calloc(1,RAMSZ+4096); memset(ram,0xAA,RAMSZ); if(bios){f=fopen(bios,"rb"); if(!f||fread(rom,1,4096,f)!=4096) return 0; fclose(f); memcpy(ram+0xFF000,rom,4096);}
  if(direct){f=fopen(direct,"rb"); if(!f||fread(ram,1,RAMSZ,f)<1) return 0; fclose(f);} CPU_CB*cb; cpu=cpui386_new(3,(char*)ram,RAMSZ,&cb); cb->pic_read_irq=pic_ack;
  cb->io_read8=r8;cb->io_read16=r16;cb->io_read32=r32;cb->io_write8=w8;cb->io_write16=w16;cb->io_write32=w32; cb->iomem_read8=im_r;cb->iomem_write8=im_w;cb->iomem_read16=im_r16;cb->iomem_write16=im_w16;cb->iomem_read32=im_r32;cb->iomem_write32=im_w32;
  if(direct) cpui386_reset_pm(cpu,0x10000); cpu->ip=cpu->next_ip; return ram; }
void ref_get(struct st*s){ int i; refresh_flags(cpu); cpu->cc.mask=0; for(i=0;i<8;i++) s->gpr[i]=REGi(i); for(i=0;i<6;i++){s->sel[i]=cpu->seg[i].sel;s->base[i]=cpu->seg[i].base;} s->eip=cpu->next_ip; s->fl=(cpu->flags&0x3FFFF)|2; s->cr0=cpu->cr0; s->cr2=cpu->cr2; s->cr3=cpu->cr3; }
void ref_setflags(uint32_t v,uint32_t mask){ refresh_flags(cpu); cpu->cc.mask=0; cpu->flags=(cpu->flags&~mask)|(v&mask); }
int ref_code(uint8_t*b,int n){ int i; for(i=0;i<n;i++) if(!peek(cpu->next_ip+i,b+i)) break; return i; }
void ref_step(void){ cpu->intr=false; cpu->halt=false; cpu->ip=cpu->next_ip; { uint8_t b[4]; int i=0,n=ref_code(b,4); while(i<n&&(b[i]==0x66||b[i]==0x67)) i++; int iret=i<n&&b[i]==0xCF; cpu_one(); if(!iret) cpu->flags&=~RF; } cpu->ip=cpu->next_ip; }  // every instruction but IRET ends with RF=0
void ref_isr(int vec){ cpu->ip=cpu->next_ip; cpu->halt=false; call_isr(cpu,vec,false,1); cpu->flags&=~RF; cpu->ip=cpu->next_ip; }
// an interrupt in the middle of a REP string instruction: run the reference for the same number of iterations. The instruction has not finished, so an RF that was
// set (back from a page fault in it) is still set and goes to the stack with the interrupt
int ref_rep_partial(uint32_t ecx_now){ uint32_t c=REGi(1),ip=cpu->next_ip,rf=cpu->flags&RF; if(ecx_now>=c) return 0; REGi(1)=c-ecx_now; ref_step(); if(REGi(1)!=0) return -1; REGi(1)=ecx_now; cpu->flags|=rf; cpu->next_ip=cpu->ip=ip; return 1; }
// registers after reset that a program may see and that differ between 386 steppings (EDX)
void ref_setgpr(int i,uint32_t v){ REGi(i)=v; }
const char*ref_err(void){ return err[0]?err:0; }
int ref_code32(void){ return !cpu->code16; }                       // D bit of the code segment
