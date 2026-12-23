/* 64-bit helpers for -march=i386 user space (the packaged libgcc is built for i686). Own code. */
typedef unsigned long long u64; typedef long long s64; typedef unsigned int u32;
static inline u32 divl(u32 *hi,u32 lo,u32 d){u32 q; __asm__("divl %3":"=a"(q),"=d"(*hi):"0"(lo),"rm"(d),"1"(*hi)); return q;}
static u64 udm(u64 n,u64 d,u64 *r){
  u32 dh=d>>32,dl=d,nh=n>>32,nl=n;
  if(!dh){u32 h=0,q1=divl(&h,nh,dl),q0=divl(&h,nl,dl); if(r)*r=h; return ((u64)q1<<32)|q0;}
  u64 q=0,rem=0; int i; for(i=63;i>=0;i--){rem=(rem<<1)|((n>>i)&1); if(rem>=d){rem-=d;q|=1ULL<<i;}} if(r)*r=rem; return q; }
u64 __udivdi3(u64 a,u64 b){return udm(a,b,0);}
u64 __umoddi3(u64 a,u64 b){u64 r;udm(a,b,&r);return r;}
s64 __divdi3(s64 a,s64 b){int s=(a<0)^(b<0);u64 q=udm(a<0?-(u64)a:a,b<0?-(u64)b:b,0);return s?-q:q;}
s64 __moddi3(s64 a,s64 b){u64 r;udm(a<0?-(u64)a:a,b<0?-(u64)b:b,&r);return a<0?-r:r;}
u32 __bswapsi2(u32 x){return (x>>24)|((x>>8)&0xff00)|((x<<8)&0xff0000)|(x<<24);}
u64 __bswapdi2(u64 x){return ((u64)__bswapsi2(x)<<32)|__bswapsi2(x>>32);}
int __ctzsi2(u32 x){int r;__asm__("bsfl %1,%0":"=r"(r):"r"(x));return r;}
int __clzsi2(u32 x){int r;__asm__("bsrl %1,%0":"=r"(r):"r"(x));return 31-r;}
int __ffssi2(u32 x){return x?__ctzsi2(x)+1:0;}
int __popcountsi2(u32 x){int c=0;while(x){x&=x-1;c++;}return c;}
