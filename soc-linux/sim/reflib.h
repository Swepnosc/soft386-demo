#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
struct st{ uint32_t gpr[8],eip,fl,sel[6],base[6],cr0,cr2,cr3; };
struct ioev{ uint8_t we,size; uint16_t port; uint32_t data; };
uint8_t*ref_init(const char*bios,const char*direct); void ref_push_io(struct ioev e); void ref_get(struct st*s); void ref_setflags(uint32_t v,uint32_t mask); int ref_code(uint8_t*b,int n);
void ref_step(void); void ref_isr(int vec); int ref_rep_partial(uint32_t ecx_now); void ref_setgpr(int i,uint32_t v); const char*ref_err(void); int ref_code32(void);
#ifdef __cplusplus
}
#endif
