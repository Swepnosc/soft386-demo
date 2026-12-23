#include "ref.cc"
#include "new.cc"
#include "modes.h"
#include <cstdio>
#include <cstring>
#include <random>
#include <deque>
using namespace std;
struct Img { int w=0,h=0; vector<u32> p; };
struct Ref {
  refv::p_vgaw t; vector<u32> m=vector<u32>(65536,0); long n=0; int xl=0; deque<pair<int,u32>> dq; bool pact=false; Img cur; vector<u32> line; bool pvs=false; int fcount=0; Img last; int lastframe=0; bool cap=true;
  void idle(){ t.p_io__wr.set<bool>(0); t.p_io__rd.set<bool>(0); t.p_mem__wr.set<bool>(0); }
  void clk(){
    // memory: CPU side latency 3, display 4 clocks
    t.p_clk.set<bool>(0); t.step();
    bool req=t.p_xm__req.get<bool>(); bool ack=false; if(req){ if(++xl>=3){ ack=true; xl=0; u32 a=t.p_xm__a.get<u32>(); if(t.p_xm__we.get<bool>()){ u32 be=t.p_xm__be.get<u32>(),d=t.p_xm__wd.get<u32>(); for(int i=0;i<4;i++) if(be>>i&1) m[a]=(m[a]&~(0xFFu<<8*i))|(d&(0xFFu<<8*i)); } t.p_xm__q.set<u32>(m[a]); } } else xl=0;
    t.p_xm__ack.set<bool>(ack);
    for(auto&e:dq) e.first--; bool dv=false; if(!dq.empty()&&dq.front().first<=0){ dv=true; t.p_xm__disp__q.set<u32>(m[dq.front().second]); dq.pop_front(); }
    t.p_xm__disp__valid.set<bool>(dv); if(t.p_xm__disp__req.get<bool>()) dq.push_back({3,t.p_xm__disp__a.get<u32>()});
    t.step(); 
    // raster
    bool de=t.p_de.get<bool>(), vs=t.p_vs.get<bool>(); if(de) line.push_back(t.p_rgb.get<u32>()); else if(!line.empty()){ if(cur.w==0) cur.w=line.size(); if((int)line.size()==cur.w){ cur.p.insert(cur.p.end(),line.begin(),line.end()); cur.h++; } line.clear(); }
    if(vs&&!pvs){ last=cur; cur=Img(); fcount++; } pvs=vs;
    t.p_clk.set<bool>(1); t.step(); n++;
  }
  void reset(){ idle(); t.p_mem__rd.set<bool>(0); t.p_rst.set<bool>(1); for(int i=0;i<4;i++) clk(); t.p_rst.set<bool>(0); clk(); }
  void out(u16 a,u8 d){ t.p_io__a.set<u32>(a); t.p_io__wdata.set<u32>(d); clk(); t.p_io__wr.set<bool>(1); clk(); t.p_io__wr.set<bool>(0); clk(); }
  u8 in(u16 a){ t.p_io__a.set<u32>(a); t.p_io__rd.set<bool>(1); clk(); clk(); t.p_clk.set<bool>(0); t.step(); bool sel=t.p_io__sel.get<bool>(); u8 v=sel?t.p_io__rdata.get<u32>():0xFF; t.p_io__rd.set<bool>(0); clk(); return v; }
  void wr(u32 a,int n,u32 d){ for(int i=0;i<n;i++){ t.p_mem__a.set<u32>(a+i); t.p_mem__wdata.set<u32>(d>>8*i&255); t.p_mem__wr.set<bool>(1); clk(); t.p_mem__wr.set<bool>(0); clk(); while(t.p_mem__wbusy.get<bool>()) clk(); } }
  u32 rd(u32 a,int n){ u32 v=0; for(int i=0;i<n;i++){ t.p_mem__a.set<u32>(a+i); t.p_clk.set<bool>(0); t.step(); if(!t.p_mem__sel.get<bool>()){ v|=0xFFu<<8*i; continue; } t.p_mem__rd.set<bool>(1); clk(); int k=0; while(!t.p_mem__rdone.get<bool>()&&k++<200) clk(); v|=(t.p_mem__rdata.get<u32>()&255)<<8*i; t.p_mem__rd.set<bool>(0); clk(); clk(); } return v; }
  int frame(){ return t.p_u_2e_frame.get<u32>()&31; }
  void setf(int f){ t.p_u_2e_frame.set<u32>(f&31); }
};
struct New {
  newv::p_dvga t; vector<u32> m=vector<u32>(65536,0); long n=0; mt19937 r{1}; int stall=25;
  struct D{int t; u32 a; int tag;}; deque<D> fq; int crv=0; u32 cq=0; Img cur,last; vector<u32> line; bool pvs=false; int fcount=0; bool wack=false,wrv=false; u32 wq=0; long fw=0;
  void clk(){
    t.p_clk.set<bool>(0); t.p_pclk.set<bool>(0); t.step();
    bool rv=false; if(!fq.empty()){ for(auto&e:fq) e.t--; if(fq.front().t<=0){ rv=true; t.p_f__q.set<u32>(m[fq.front().a]); t.p_f__rt.set<u32>(fq.front().tag); fq.pop_front(); } } t.p_f__rv.set<bool>(rv);
    bool fr=t.p_f__req.get<bool>()&&(int)(r()%100)>=stall; t.p_f__ack.set<bool>(fr); if(fr){ fq.push_back({4,t.p_f__a.get<u32>(),(int)t.p_f__t.get<u32>()}); fw++; }
    bool cr=t.p_c__req.get<bool>()&&!fr&&crv==0; t.p_c__ack.set<bool>(cr); t.p_c__rv.set<bool>(crv==1); if(crv==1) t.p_c__q.set<u32>(cq); if(crv) crv--;
    if(cr){ u32 a=t.p_c__a.get<u32>(); if(t.p_c__we.get<bool>()){ u32 be=t.p_c__be.get<u32>(),d=t.p_c__d.get<u32>(); for(int i=0;i<4;i++) if(be>>i&1) m[a]=(m[a]&~(0xFFu<<8*i))|(d&(0xFFu<<8*i)); } else { crv=4; cq=m[a]; } }
    t.step(); wack=t.p_w__ack.get<bool>(); wrv=t.p_w__rv.get<bool>(); wq=t.p_w__q.get<u32>();
    if(n&1){ bool de=t.p_de.get<bool>(),vs=t.p_vs.get<bool>(); if(de) line.push_back(t.p_rgb.get<u32>()); else if(!line.empty()){ if(cur.w==0) cur.w=line.size(); if((int)line.size()==cur.w){ cur.p.insert(cur.p.end(),line.begin(),line.end()); cur.h++; } line.clear(); } if(vs&&!pvs){ last=cur; cur=Img(); fcount++; } pvs=vs; }
    t.p_clk.set<bool>(1); if(n&1) t.p_pclk.set<bool>(1); t.step(); n++;
  }
  void reset(){ t.p_io__wr.set<bool>(0); t.p_io__rd.set<bool>(0); t.p_w__req.set<bool>(0); t.p_rst.set<bool>(1); t.p_prst.set<bool>(1); for(int i=0;i<8;i++) clk(); t.p_rst.set<bool>(0); t.p_prst.set<bool>(0); clk(); }
  void out(u16 a,u8 d){ t.p_io__a.set<u32>(a); t.p_io__d.set<u32>(d); clk(); clk(); t.p_io__wr.set<bool>(1); clk(); t.p_io__wr.set<bool>(0); clk(); }
  u8 in(u16 a){ t.p_io__a.set<u32>(a); clk(); clk(); t.p_io__rd.set<bool>(1); t.p_clk.set<bool>(0); t.step(); u8 v=t.p_io__sel.get<bool>()?t.p_io__q.get<u32>():0xFF; clk(); t.p_io__rd.set<bool>(0); clk(); return v; }
  void setw(u32 a,int n,u32 d,bool we){ u32 o=a-0xA0000; int s=o&3; t.p_w__a.set<u32>(o>>2); t.p_w__be.set<u32>(((1u<<n)-1)<<s); t.p_w__d.set<u32>(d<<8*s); t.p_w__we.set<bool>(we); t.p_w__req.set<bool>(1); }
  void wr1(u32 a,int n,u32 d){ setw(a,n,d,true); int k=0; do clk(); while(!wack&&k++<1000); t.p_w__req.set<bool>(0); if(k>=1000){printf("new write hang\n"); exit(1);} }
  u32 rd1(u32 a,int n){ setw(a,n,0,false); int k=0; do clk(); while(!wrv&&k++<1000); u32 v=wq>>8*(a&3); t.p_w__req.set<bool>(0); if(k>=1000){printf("new read hang\n"); exit(1);} clk(); return n==4?v:v&((1u<<8*n)-1); }
  void wr(u32 a,int n,u32 d){ int f=4-(a&3); if(n<=f) wr1(a,n,d); else { wr1(a,f,d&((1u<<8*f)-1)); wr1(a+f,n-f,d>>8*f); } }
  u32 rd(u32 a,int n){ int f=4-(a&3); if(n<=f) return rd1(a,n); u32 l=rd1(a,f); return l|rd1(a+f,n-f)<<8*f; }
  int frame(){ return t.p_fr.get<u32>()&31; }
  void setf(int f){ t.p_fr.set<u32>(f&31); }
};
Ref R; New N; mt19937 g(7); int bad=0;
void out(u16 a,u8 d){ R.out(a,d); N.out(a,d); }
void outw(u16 a,u8 i,u8 d){ out(a,i); out(a+1,d); }
u8 in(u16 a,const char*w,u8 mask=0xFF){ u8 x=R.in(a),y=N.in(a); if((x^y)&mask){ if(bad++<40) printf("  IO %s %03X ref %02X new %02X\n",w,a,x,y); } return x; }
void setmode(const Mode&m){ u16 cr=m.misc&1?0x3D4:0x3B4; out(0x3C2,m.misc); for(int i=0;i<5;i++) outw(0x3C4,i,m.seq[i]); outw(cr,0x11,0); for(int i=0;i<25;i++) outw(cr,i,m.crtc[i]); for(int i=0;i<9;i++) outw(0x3CE,i,m.gc[i]); in(cr+6,"3DA",0); for(int i=0;i<21;i++){ out(0x3C0,i); out(0x3C0,m.ac[i]); } out(0x3C0,0x20); }
void wr(u32 a,int n,u32 d){ R.wr(a,n,d); N.wr(a,n,d); }
void rd(u32 a,int n,const char*w){ u32 x=R.rd(a,n),y=N.rd(a,n); if(x!=y&&bad++<40) printf("  RD %s %05X/%d ref %08X new %08X\n",w,a,n,x,y); }
void memcmpv(const char*w){ int c=0,f=-1; for(int i=0;i<65536;i++) if(R.m[i]!=N.m[i]){ if(f<0) f=i; c++; } if(c){ bad++; printf("  VRAM %s: %d words differ, first %04X ref %08X new %08X\n",w,c,f,R.m[f],N.m[f]); } }
void frames(const string&nm,int fw){ // compare the frame shown while the frame counter is fw (or any)
  auto run=[&](auto&X){ int c=X.fcount; while(X.fcount<c+1) X.clk(); if(fw>=0) X.setf(fw+31); while(X.fcount<c+2) X.clk(); if(fw>=0) while(X.frame()!=fw||X.fcount==c) X.clk(); c=X.fcount; while(X.fcount==c) X.clk(); return X.last; };
  Img a=run(R); long f0=N.fw,n0=N.n; Img b=run(N); int c=0,fx=-1,fy=-1; int w=min(a.w,b.w),h=min(a.h,b.h); 
  for(int y=0;y<h;y++) for(int x=0;x<w;x++){ u32 p=a.p[y*a.w+x]; u32 q=(p>>18&63)<<12|(p>>10&63)<<6|(p>>2&63); if(q!=b.p[y*b.w+x]){ if(!c){fx=x;fy=y;} c++; } }
  if(c||a.h!=b.h){ bad++; } printf("  frame %-34s ref %dx%d new %dx%d: %d pixels differ%s\n",nm.c_str(),a.w,a.h,b.w,b.h,c,c?(" first at "+to_string(fx)+","+to_string(fy)).c_str():"");
  if(getenv("DUMP")){ static int k=0; for(int q=0;q<2;q++){ Img&i=q?b:a; char fn[64]; sprintf(fn,"f%02d_%s.ppm",k,q?"new":"ref"); FILE*f=fopen(fn,"wb"); fprintf(f,"P6 %d %d 255\n",i.w,i.h); for(u32 v:i.p){ u8 c3[3]; if(q){ c3[0]=(v>>12&63)*4; c3[1]=(v>>6&63)*4; c3[2]=(v&63)*4; } else { c3[0]=v>>16; c3[1]=v>>8; c3[2]=v; } fwrite(c3,1,3,f);} fclose(f);} k++; } }
void font(){ // random but structured glyphs into plane 2, two fonts
  outw(0x3C4,2,4); outw(0x3C4,4,6); outw(0x3CE,5,0); outw(0x3CE,6,4); for(int f=0;f<2;f++) for(int c=0;c<256;c++) for(int r=0;r<16;r+=4) wr(0xA0000+f*0x4000+c*32+r,4,g()); }
int main(int ac,char**av){ string only=ac>1?av[1]:"";
  R.reset(); N.reset();
  for(int i=0;i<65536;i++){ R.m[i]=N.m[i]=0; }
  for(auto&m:modes){ if(!only.empty()&&m.name.find(only)==string::npos) continue; int b0=bad; u16 cr=m.misc&1?0x3D4:0x3B4;
    printf("mode %s\n",m.name.c_str()); setmode(m);
    if(m.text){ font(); outw(0x3C4,2,m.seq[2]); outw(0x3C4,4,m.seq[4]); outw(0x3CE,5,m.gc[5]); outw(0x3CE,6,m.gc[6]); }
    // palette
    out(0x3C6,0xFF); out(0x3C8,0); for(int i=0;i<768;i++) out(0x3C9,g()&63);
    out(0x3C7,17); for(int i=0;i<40;i++) in(0x3C9,"dac"); in(0x3C7,"dacst"); 
    // registers back
    for(int i=0;i<8;i++){ out(0x3C4,i); in(0x3C4,"seqa"); if(i<5||i==6) in(0x3C5,"seq"); } for(int i=0;i<11;i++){ out(0x3CE,i); in(0x3CE,"gca"); in(0x3CF,"gc"); }
    for(int i=0;i<28;i++){ out(cr,i); in(cr,"crtca"); in(cr+1,"crtc"); } in(0x3CC,"misc"); in(0x3C6,"mask"); in(cr+6,"st",0);
    for(int i=0;i<21;i++){ out(0x3C0,i); in(0x3C0,"aca"); in(0x3C1,"ac"); in(cr+6,"st",0); } out(0x3C0,0x20); in(cr+6,"st",0);
    // memory through the window: normal writes over 16K of offsets, then every write mode
    u32 base= m.gc[6]>>2==1?0xA0000: m.gc[6]>>2==3?0xB8000: m.gc[6]>>2==2?0xB0000:0xA0000; u32 span= base==0xA0000?0x10000:0x8000;
    if(m.text){ for(u32 a=0;a<0x1200;a+=4) wr(base+a,4,g()); for(u32 a=0;a<200;a++) wr(base+(g()%0x1200),1+g()%2,g()); }
    else { for(int pl=0;pl<((m.seq[4]&8)||m.gc[6]>>2==3?1:4);pl++){ if(!(m.seq[4]&8)&&m.gc[6]>>2!=3) outw(0x3C4,2,1<<pl); for(u32 a=0;a<((m.seq[4]&8)?0x10000u:0x4000u);a+=4) wr(base+a,4,g()); } outw(0x3C4,2,m.seq[2]);
      for(int k=0;k<3000;k++){ if(k%12==0){ outw(0x3C4,2,g()&15); outw(0x3CE,0,g()&15); outw(0x3CE,1,g()&15); outw(0x3CE,3,(m.seq[4]&8)?g()&0x1F:g()&0x1F); outw(0x3CE,5,(m.gc[5]&~3)|(g()&3)); outw(0x3CE,8,g()); outw(0x3CE,4,g()&3); outw(0x3CE,2,g()&15); outw(0x3CE,7,g()&15); if(g()%3==0) outw(0x3CE,5,(m.gc[5]&~3)|(g()&3)|8); }
        u32 a=base+(g()%(span-8)); int n=1<<(g()%3); if(g()%2) a&=~(n-1); if(g()%3==0){ rd(a,n,"win"); } else wr(a,n,g()); }
      outw(0x3C4,2,m.seq[2]); for(int i=0;i<9;i++) outw(0x3CE,i,m.gc[i]); }
    for(u32 a=0;a<64;a++) rd(base+g()%(span-4),1+g()%4,"back"); rd(0xB0010,2,"other"); rd(0xB8010,2,"other"); rd(0xA0010,2,"other");
    memcmpv("after writes");
    if(m.text){ outw(cr,14,0); outw(cr,15,85); for(int f:{0,8,16,24}) frames(m.name+" blink "+to_string(f),f); outw(0x3C4,3,5); frames(m.name+" two fonts",8); outw(0x3C4,3,0); }
    else frames(m.name,-1);
    outw(cr,12,0x03); outw(cr,13,0x21); if(!m.text) frames(m.name+" start 0321",-1);
    for(int pn:{1,2,4,6,7}){ if((m.gc[5]&0x40)&&(pn&1)) continue; if(m.text&&pn!=2&&pn!=7) continue; in(cr+6,"st",0); out(0x3C0,0x33); out(0x3C0,m.text&&0?(pn+7)%9:pn); frames(m.name+" pan "+to_string(pn),m.text?8:-1); }
    // split screen at line 200, with the pan kept off below it
    in(cr+6,"st",0); out(0x3C0,0x30); out(0x3C0,m.ac[16]|0x20); outw(cr,0x18,200); outw(cr,7,m.crtc[7]&~0x10); outw(cr,9,m.crtc[9]&~0x40); frames(m.name+" split 200",m.text?8:-1);
    in(cr+6,"st",0); out(0x3C0,0x33); out(0x3C0,0); outw(cr,0x13,m.crtc[0x13]+4); outw(cr,8,3); frames(m.name+" offset+4 row 3",m.text?8:-1); outw(cr,8,0);
    out(0x3C6,0x3F); outw(cr,1,m.crtc[1]-8); in(cr+6,"st",0); out(0x3C0,0x31); out(0x3C0,0x2A); out(0x3C6,0xFF);
    { out(0x3C0,0x34); out(0x3C0,5); in(cr+6,"st",0); out(0x3C0,0x30); out(0x3C0,m.ac[16]|0x80); } frames(m.name+" narrow, colour select",m.text?8:-1);
    printf("  %s\n",bad==b0?"ok":"DIFFERS"); }
  printf("total mismatches %d\n",bad); return bad!=0; }
