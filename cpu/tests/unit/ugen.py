#!/usr/bin/env python3
"""ugen.py <out.rom> [-n copies] [-s seed] [-m modifier,...] [-f text in the name] [-part i/n]: unit cases for harness.asm.
Every instruction form is crossed with code size (16, 32, V86), operand size and address size prefixes, stack size and register or memory operand, and with a
modifier that puts it on a corner: plain, cross, wrap, limit, page, stk, fetch, span, pfx, tf. The high halves of EIP, ESP and every register are never zero by default.
out.rom.json describes the cases."""
import random,struct,sys,subprocess,os,json,itertools,re
here=os.path.dirname(os.path.abspath(__file__)); A=sys.argv; opt=lambda k,d:A[A.index(k)+1] if k in A else d
SEED=int(opt('-s',1)); COPIES=int(opt('-n',1)); FF=opt('-f',None); PART=[int(x) for x in opt('-part','0/1').split('/')]; TAKE=float(opt('-take',1))
MODS=opt('-m','plain,cross,wrap,limit,page,stk,fetch,span,pfx,tf').split(',')
R=random.Random(SEED)
W=0x200000; WS=0x30000; DW=0x10000; CW=0x20000; TSSC=0x800; IDT=0x400; PTW=0x1000; PT0=0x2000; PD=0x110000; VTSS=0x120000; HARN=0x100000
WIN,WHI,CWIN,CHI=0x400000,0xC0400000,0x500000,0xC0500000; U=0xFFFFFFFF
EAX,ECX,EDX,EBX,ESP,EBP,ESI,EDI=range(8)
def ch(*a): return R.choice(a)
def p(x): return R.random()<x
def desc(base,limit,acc,fl=0): return struct.pack('<HHBBBB',limit&0xFFFF,base&0xFFFF,base>>16&255,acc,(limit>>16&15)|fl<<4,base>>24&255)
def gate(sel,off,typ,dpl,pres=1,cnt=0): return struct.pack('<HHBBH',off&0xFFFF,sel,cnt,pres<<7|dpl<<5|typ,off>>16&0xFFFF)
def h32(x): x=(x^x>>15)*0x2C1B3C6D&U; x=(x^x>>12)*0x297A2D39&U; return x^x>>15
def template():
    t=bytearray(WS)
    def g(o,b): t[o:o+8]=b
    g(8,desc(0,0xFFFFF,0x9B,12)); g(0x10,desc(0,0xFFFFF,0x93,12)); g(0x20,desc(VTSS+0x1080,0x7F,0x89)); g(0x28,desc(W+TSSC,0x6B,0x89)); g(0x30,desc(W+0x200,0x7F,0x82)); g(0x38,desc(VTSS+0x1000,0x7F,0x89))
    for i in range(32): g(0x80+8*i,desc(VTSS+0x80*i,0x7F,0x89)); g(IDT+8*i,gate(0x80+8*i,0,5,3))
    g(IDT+8*0x41,gate(0x38,0,5,3))
    struct.pack_into('<I',t,TSSC+0x1C,PD); struct.pack_into('<I',t,TSSC+0x60,0x30); struct.pack_into('<I',t,TSSC+0x64,0x680000)
    for i in range(16):
        struct.pack_into('<I',t,PTW+4*i,W+DW+0x1000*i|0x67); struct.pack_into('<I',t,PTW+0x400+4*i,W+CW+0x1000*i|0x67)
        struct.pack_into('<I',t,PT0+4*i,W+DW+0x1000*i|0x67); struct.pack_into('<I',t,PT0+0x100+4*i,W+CW+0x1000*i|0x67); struct.pack_into('<I',t,PT0+0x140+4*i,W+DW+0x1000*i|0x67)
    struct.pack_into('<I',t,PTW+4*0x3FF,W+DW+0xF000|0x67)
    for a in [*range(0x100000,0x104000,0x1000),0x10F000,*range(0x110000,0x114000,0x1000),0x120000,0x121000,0x130000,*range(0x140000,0x170000,0x1000),*range(0x200000,0x230000,0x1000)]: struct.pack_into('<I',t,PT0+(a>>10),a|0x63)
    for i in range(0,0x10000,4): struct.pack_into('<I',t,DW+i,h32(i+0x1234567))
    for i in range(0x10000): t[CW+i]=0xCC
    return t
T=template()
class Skip(Exception): pass
def rv(): return ch(R.getrandbits(32),R.getrandbits(32),R.getrandbits(32),0x80000000,0x7FFFFFFF,U,0xFFFF0000|R.getrandbits(16),0x0000FFFF,R.getrandbits(32)&0xFFFF8080)
class Seg:                                                           # kind: L 64 KB at WIN, H base below WIN so that offsets are high, F flat
    def __init__(s,kind,big=1,typ=0x12,dpl=3,limit=None):
        s.kind,s.big=kind,big
        if kind=='L': s.base,s.lim,s.g,s.hi=WIN,0xFFFF,0,0
        elif kind=='H': s.hi=(R.randrange(1,0xFFF0)<<16); s.base,s.lim,s.g=(WIN-s.hi)&U,U,1
        elif kind=='F': s.base,s.lim,s.g,s.hi=0,U,1,WHI
        elif kind=='V': s.base,s.lim,s.g,s.hi=0x50000,0xFFFF,0,0
        if limit is not None: s.lim=limit; s.g=0
        s.typ,s.dpl=typ,dpl
    def bytes(s):
        if s.g: assert s.lim&0xFFF==0xFFF; return desc(s.base,s.lim>>12,0x80|s.dpl<<5|s.typ,8|s.big*4)
        assert s.lim<0x100000; return desc(s.base,s.lim,0x80|s.dpl<<5|s.typ,s.big*4)
SEL=dict(cs=0x40,ss=0x48,ds=0x50,es=0x58,fs=0x60,gs=0x68)
PFXSEG={0x26:'es',0x2E:'cs',0x36:'ss',0x3E:'ds',0x64:'fs',0x65:'gs'}
class Case:
    def __init__(c,d,p66,p67,b,mode,mod):
        c.d,c.p66,c.p67,c.b,c.mode,c.mod=d,p66,p67,b,mode,mod; c.o32=bool(d^p66); c.a32=bool(d^p67); c.b=b; c.v86=mode=='v86'
        c.osz=4 if c.o32 else 2; c.mem={}; c.r=[rv() for _ in range(8)]; c.fix=set(); c.und=0; c.pre=[]; c.seg={}; c.over=None; c.note=[]; c.lock=False; c.cr0=None
        c.cpl=3 if c.v86 else ch(0,0,3); c.iopl=ch(0,3,3); c.fl=2|(R.getrandbits(12)&0x8D5)|(0x400 if p(.15) else 0)
        c.fl&=~0x400 if mod!='df' else U
        # code
        k=ch('H','H','F','L') if d else ch('L','L','L','H') if not c.v86 else 'V'
        if mod=='wrap' and k=='F': k='H'
        c.ck=k; c.cpos=ch(0x3000,0x4000,0x5000)+R.randrange(0x100,0xE00)
        if k=='H': hi=R.randrange(1,0xFFF0)<<16; c.cbase,c.clim,c.cg,c.chi=(CWIN-hi)&U,U,1,hi
        elif k=='F': c.cbase,c.clim,c.cg,c.chi=0,U,1,CHI
        elif k=='L': c.cbase,c.clim,c.cg,c.chi=CWIN,0xFFFF,0,0
        else: c.cbase,c.clim,c.cg,c.chi=0x40000,0xFFFF,0,0
        # data segments
        for s in ('ds','es','fs','gs'): c.seg[s]=Seg('V') if c.v86 else Seg(ch('L','L','F') if not c.a32 else ch('H','H','F','L'),big=ch(0,1))
        # stack
        if c.v86: c.seg['ss']=Seg('V',big=0)
        else: c.seg['ss']=Seg('L' if not b else ch('H','H','F','L'),big=b,dpl=c.cpl)
        c.spos=0x8000+R.randrange(0x40,0xF80)*ch(2,4,4,4)%0xF00; 
        if p(.06): c.spos|=1
        c.top=None; c.idtx={}; c.gdtx={}; c.esp0=None
        if not c.v86: c.seg0=Seg(ch('H','F','L'),big=1,dpl=0) if p(.6) else Seg('L',big=0,dpl=0)
        else: c.seg0=Seg(ch('H','F','L'),big=1,dpl=0)
        c.s0pos=0xA000+4*R.randrange(0x20,0x3C0)
    # ---- memory
    def put(c,o,b):
        for i,x in enumerate(b): c.mem[(o+i)]=x
    def dput(c,pos,b):                                               # data window, wraps at 64 KB
        for i,x in enumerate(b): c.mem[DW+((pos+i)&0xFFFF)]=x
    def pte(c,page,clr=0x67,sett=0,code=False):
        for o in ((PTW+0x400 if code else PTW),(PT0+0x100 if code else PT0),*(() if code else (PT0+0x140,))):
            v=struct.unpack_from('<I',T,o+4*page)[0]; c.put(o+4*page,struct.pack('<I',v&~clr|sett))
        if page==15 and not code: v=struct.unpack_from('<I',T,PTW+4*0x3FF)[0]; c.put(PTW+4*0x3FF,struct.pack('<I',v&~clr|sett))
    # ---- operands
    def imm(c,n=None,v=None):
        n=n or c.osz; v=v if v is not None else rv(); return struct.pack('<I',v&U)[:n]
    def pos(c,size,page=None):                                       # where the memory operand goes in the data window
        m=c.mod
        if m=='cross': k=ch('dw','line','page'); base=ch(0x2000,0x3000,0x4000,0x5000); q=(R.randrange(1,0x3F0)*4 if k=='dw' else R.randrange(1,0xF0)*16 if k=='line' else 0); return base+q-(R.randrange(1,size) if size>1 else 1)
        if m=='page': base=ch(0x2000,0x3000,0x4000); return base-(R.randrange(1,size) if size>1 and p(.6) else 0) if p(.75) else base+R.randrange(0,0xFF0)
        if m=='wrap': return (0x10000-(R.randrange(1,size) if size>1 and p(.7) else R.randrange(0,9)))&0xFFFF
        return ch(0x1000,0x2000,0x6000)+R.randrange(0x10,0xFE0)
    def ea(c,reg,size,pos=None,seg=None,value=None,noreg=(),bases=True):
        """ModRM, SIB and displacement of a memory operand at position pos; registers get what the address needs"""
        pos=c.pos(size) if pos is None else pos; bad=set(noreg)|c.fix|{ESP}
        useesp=c.a32 and bases and c.b and p(.12) and not c.v86; useebp=bases and p(.2) and EBP not in bad
        if seg: c.over=seg
        elif p(.25) and c.over is None: c.over=ch('es','fs','gs','ss','ds','cs')
        s=c.over or ('ss' if useesp or useebp else 'ds')
        if s=='cs': 
            if c.mod in('plain','cross','span'): off=pos+c.chi; c.cread=True
            if not c.a32 and c.ck in('F','H'): raise Skip            # 16 bits do not reach the code window
            else: s=c.over='ds'
        if s!='cs':
            sg=c.seg[s]; off=pos+(sg.hi if c.a32 else 0); c.used=s
            if s=='ss' and sg.hi and not c.a32: raise Skip
            if not c.a32 and sg.kind=='H': raise Skip
        c.memop=(s,pos,size); 
        if value is not None: c.put((CW if s=='cs' else DW)+pos,value) if s=='cs' else c.dput(pos,value)
        rf=reg<<3
        if not c.a32:
            off&=0xFFFF; rm=ch(*range(8)) if bases else 6; uses={0:(3,6),1:(3,7),2:(5,6),3:(5,7),4:(6,),5:(7,),6:(5,),7:(3,)}[rm]; mod=ch(0,1,2)
            if set(uses)&bad or (rm in(2,3,6) and not useebp and not(rm==6 and mod==0)) or (useebp and rm not in(2,3,6)): rm,mod,uses=6,0,()
            if rm==6 and mod==0:
                if useebp and c.over is None: c.over='ss'
                return bytes([6|rf])+struct.pack('<H',off)
            d=0 if mod==0 else R.randrange(-128,128) if mod==1 else R.getrandbits(16)
            need=(off-d)&0xFFFF
            if len(uses)==2: c.r[uses[1]]=R.getrandbits(32); need=(need-c.r[uses[1]])&0xFFFF
            c.r[uses[0]]=(R.getrandbits(16)<<16)|need; c.fix|=set(uses)
            return bytes([mod<<6|rm|rf])+(b'' if mod==0 else struct.pack('<b',d) if mod==1 else struct.pack('<H',d))
        fr=[x for x in range(8) if x not in bad and x!=EBP]; off&=U
        k='disp' if not fr or not bases else ch('disp','base','base','sib','sib','idx')
        if useesp: k='esp'
        if useebp: k='ebp'
        def d_(v,mod): return b'' if mod==0 else struct.pack('<b',v) if mod==1 else struct.pack('<I',v&U)
        if k=='disp': return bytes([5|rf])+struct.pack('<I',off)
        mod=ch(0,1,2); d=0 if mod==0 else R.randrange(-128,128) if mod==1 else R.getrandbits(32)
        if k=='esp':                                                 # ESP keeps its value, the displacement reaches the operand
            d=(off-c.esp())&U; ix=ch(4,*fr); sc=R.randrange(4)
            if ix!=4: c.r[ix]=R.getrandbits(8); d=(d-(c.r[ix]<<sc))&U; c.fix|={ix}
            else: sc=0
            return bytes([0x84|rf,sc<<6|ix<<3|4])+struct.pack('<I',d)
        if k=='ebp':
            if mod==0: mod=1; d=R.randrange(-128,128)
            c.r[EBP]=(off-d)&U; c.fix|={EBP}; return bytes([mod<<6|5|rf])+d_(d,mod)
        if k=='idx':                                                 # no base, index with scale
            ix=ch(*fr); sc=R.randrange(4); c.r[ix]=R.getrandbits(32); d=(off-(c.r[ix]<<sc))&U; c.fix|={ix}; return bytes([4|rf,sc<<6|ix<<3|5])+struct.pack('<I',d)
        br=ch(*fr); 
        if k=='base': c.r[br]=(off-d)&U; c.fix|={br}; return bytes([mod<<6|br|rf])+d_(d,mod)
        ix=ch(*[x for x in fr if x!=br],br); sc=R.randrange(4)
        if ix==br:
            c.r[br]=R.getrandbits(32); d=(off-c.r[br]-(c.r[br]<<sc))&U; c.fix|={br}; return bytes([0x84|rf,sc<<6|ix<<3|br])+struct.pack('<I',d)
        c.r[ix]=R.getrandbits(32); c.r[br]=(off-d-(c.r[ix]<<sc))&U; c.fix|={ix,br}
        return bytes([mod<<6|4|rf,sc<<6|ix<<3|br])+d_(d,mod)
    def rm(c,reg,size,mem,**k):
        if mem: return c.ea(reg,size,**k)
        c.rmr=k.get('rmr',R.randrange(8)); return bytes([0xC0|reg<<3|c.rmr])
    def setr(c,r,v,mask=U): c.r[r]=c.r[r]&~mask|v&mask; c.fix|={r}
    # ---- stack
    def esp(c):
        s=c.seg['ss']; return (s.hi+c.spos)&U if s.big else (0xDEAD0000|c.spos)
    def push(c,*v):                                                  # contents of the top of the stack, operand size
        b=b''.join(struct.pack('<I',x&U)[:c.osz] for x in v); c.dput(c.spos,b)
    def ctarget(c,o32=None):                                         # an offset of the code window as the current code segment sees it
        o32=c.o32 if o32 is None else o32; t=ch(0x6000,0x7000)+R.randrange(0x1000); return (t+(c.chi if o32 else 0))&U
    def newcode(c,sel=0x180,big=None,cpl=None,conf=False,hi=None):   # another code segment for far transfers; returns selector and offset
        big=ch(0,1) if big is None else big; cpl=c.cpl if cpl is None else cpl
        hi=(R.randrange(1,0xFFF0)<<16 if p(.6) and c.o32 else 0) if hi is None else hi
        c.gdtx[sel]=desc((CWIN-hi)&U,0xFFFFF if hi else 0xFFFF,0x80|cpl<<5|0x1A|(4 if conf else 0),(8 if hi else 0)|big*4); t=ch(0x6000,0x7000)+R.randrange(0x1000); return sel|cpl,(hi+t)&U
    def finish(c,code):
        c.code=code; g={}
        if not c.v86:
            c.put(SEL['cs'],desc(c.cbase,c.clim>>12 if c.cg else c.clim,0x80|c.cpl<<5|0x1A,c.cg*8|c.d*4))
            for s in ('ss','ds','es','fs','gs'): c.put(SEL[s],c.seg[s].bytes())
        c.put(0x70,c.seg0.bytes())
        for s,b in c.gdtx.items(): c.put(s,b)
        for v,b in c.idtx.items(): c.put(IDT+8*v,b)
        sel=(lambda s:SEL[s]|c.cpl) if not c.v86 else (lambda s:0x4000 if s=='cs' else 0x5000)
        c.eip=(c.chi+c.cpos)&U; c.r[ESP]=c.esp(); 
        for i,x in enumerate(code): c.mem[CW+((c.cpos+i)&0xFFFF)]=x
        fl=c.fl|c.iopl<<12|(0x20000 if c.v86 else 0)
        t=struct.pack('<2I',c.eip,fl)+struct.pack('<8I',*[x&U for x in c.r])+struct.pack('<6I',*[sel(s) for s in ('es','cs','ss','ds','fs','gs')])
        c.put(TSSC+0x20,t); c.put(TSSC+4,struct.pack('<2I',(c.seg0.hi+c.s0pos)&U if c.seg0.big else 0xBEEF0000|c.s0pos,0x70)); c.flags=fl
    def pack(c):
        d={}
        for o,x in c.mem.items(): d.setdefault(o>>2,{})[o&3]=x
        out=b''; n=0
        for o in sorted(d):
            v=bytearray(T[o*4:o*4+4])
            for k,x in d[o].items(): v[k]=x
            if bytes(v)!=bytes(T[o*4:o*4+4]): out+=struct.pack('<H',o)+bytes(v); n+=1
        return struct.pack('<H',n)+out
# ================================================================ instruction forms
F=[]                                                                 # name, builder(c,mem) -> bytes after the prefixes, attributes
def form(name,f,**k): F.append((name,f,k))
OF,SF,ZF,AF,PF,CF=0x800,0x80,0x40,0x10,4,1
ALUN='add or adc sbb and sub xor cmp'.split()
def alu(i,k):
    def f(c,m):
        c.und=AF if i in(1,4,6) else 0; b=not k&1; n=1 if b else c.osz
        if k<4: return bytes([i*8+k])+c.rm(R.randrange(8),n,m)
        return bytes([i*8+k])+c.imm(n)
    return f
for i,n in enumerate(ALUN):
    for k in range(4): form(n+(' Eb,Gb',' Ev,Gv',' Gb,Eb',' Gv,Ev')[k],alu(i,k),rm=1,byte=not k&1,lock=k<2 and i!=7)
    form(n+' AL,ib',alu(i,4),byte=1); form(n+' eAX,iv',alu(i,5))
def grp1(op,i):
    def f(c,m):
        c.und=AF if i in(1,4,6) else 0; n=1 if op in(0x80,0x82) else c.osz; return bytes([op])+c.rm(i,n,m)+c.imm(1 if op!=0x81 else c.osz)
    return f
for op in (0x80,0x81,0x82,0x83):
    for i,n in enumerate(ALUN): form('%s %02X'%(n,op),grp1(op,i),rm=1,byte=op in(0x80,0x82),lock=i!=7)
def simple(op,n=None,reg=None,und=0,imm=0,pre=None):                 # opcode bytes with ModRM; n operand bytes, None: operand size
    ob=bytes(op) if isinstance(op,(tuple,list)) else bytes([op])
    def f(c,m):
        c.und=und; 
        if pre: pre(c)
        return ob+c.rm(R.randrange(8) if reg is None else reg,n or c.osz,m)+(c.imm(c.osz if imm==4 else imm) if imm else b'')
    return f
for b,x in ((1,0),(0,1)):
    n=1 if b else None; s=' b' if b else ' v'
    form('test E,G'+s,simple(0x84+x,n,und=AF),rm=1,byte=b); form('xchg E,G'+s,simple(0x86+x,n),rm=1,byte=b,lock=1)
    form('mov E,G'+s,simple(0x88+x,n),rm=1,byte=b); form('mov G,E'+s,simple(0x8A+x,n),rm=1,byte=b); form('mov E,i'+s,simple(0xC6+x,n,0,imm=1 if b else 4),rm=1,byte=b)
    for i,nm in enumerate(('test','test1','not','neg')): form(nm+' F'+s,simple(0xF6+x,n,i,und=AF if i<2 else 0,imm=(1 if b else 4) if i<2 else 0),rm=1,byte=b,lock=i>1)
    for i,nm in ((0,'inc'),(1,'dec')): form(nm+' FE'+s,simple(0xFE+x,n,i),rm=1,byte=b,lock=1)
    def moffs(op,b=b):
        def f(c,m):
            n=1 if b else c.osz; s=c.over=ch(None,'ds','es','fs','gs'); sg=c.seg[s or 'ds']; q=c.pos(n); c.memop=(s or 'ds',q,n); c.used=s or 'ds'
            if not c.a32 and sg.kind=='H': raise Skip
            return bytes([op])+(struct.pack('<I',(q+sg.hi)&U) if c.a32 else struct.pack('<H',q))
        return f
    form('mov A,moffs'+s,moffs(0xA0+x),mem=1,byte=b); form('mov moffs,A'+s,moffs(0xA2+x),mem=1,byte=b)
    form('test A,i'+s,lambda c,m,x=x,b=b:(setattr(c,'und',AF),bytes([0xA8+x])+c.imm(1 if b else c.osz))[1],byte=b)
    # multiply and divide with values that mostly do not overflow
    for i,nm in ((4,'mul'),(5,'imul')): form(nm+s,simple(0xF6+x,n,i,und=SF|ZF|AF|PF),rm=1,byte=b)
    def div(i,b=b,x=x):
        def f(c,m):
            c.und=OF|SF|ZF|AF|PF|CF; n=1 if b else c.osz; bits=8*n; q=R.getrandbits(bits-1); d=R.getrandbits(bits) or 1
            if p(.15): d=ch(0,1,(1<<bits)-1,1<<(bits-1)); q=ch(q,(1<<bits-1)-1,1<<bits-1)
            sg=lambda v:v-(1<<bits) if i==7 and v>>(bits-1) else v
            v=sg(q)*sg(d)+(R.randrange(abs(sg(d))) if d else 0) if p(.9) else R.getrandbits(2*bits); v&=(1<<2*bits)-1
            c.fix|={EAX,EDX} if n>1 else {EAX}
            if n==1: c.r[EAX]=c.r[EAX]&~0xFFFF|v
            else: mk=(1<<bits)-1; c.r[EAX]=c.r[EAX]&~mk|v&mk; c.r[EDX]=c.r[EDX]&~mk|v>>bits
            if m: return bytes([0xF6+x])+c.ea(i,n,value=struct.pack('<I',d)[:n])
            r=ch(1,3) if n==1 else ch(1,3,5,6,7); c.r[r]=c.r[r]&~((1<<bits)-1)|d; return bytes([0xF6+x,0xC0|i<<3|r])
        return f
    form('div'+s,div(6),rm=1,byte=b); form('idiv'+s,div(7),rm=1,byte=b)
    RN='rol ror rcl rcr shl shr sal sar'.split()
    def sh(op,i,k,b=b):
        def f(c,m):
            n=1 if b else c.osz; cnt=1 if k=='1' else ch(0,1,2,7,8,9,15,16,17,31,R.randrange(32),R.randrange(256)); e=cnt&31; c.und=(OF if e!=1 and e else 0)|(AF if i>3 and e else 0)|(CF if i in(4,5,6) and e>8*n else 0)
            if k=='c': c.setr(ECX,cnt,0xFF)
            if i in(0,1) and e and e%(8*n)==0: c.und|=OF
            return bytes([op])+c.rm(i,n,m)+(bytes([cnt]) if k=='i' else b'')
        return f
    for i in range(8):
        for k,op in (('i',0xC0),('1',0xD0),('c',0xD2)): form('%s %s%s'%(RN[i],k,s),sh(op+x,i,k),rm=1,byte=b)
form('imul G,E',simple((0x0F,0xAF),und=SF|ZF|AF|PF),rm=1); form('imul G,E,iv',simple(0x69,und=SF|ZF|AF|PF,imm=4),rm=1); form('imul G,E,ib',simple(0x6B,und=SF|ZF|AF|PF,imm=1),rm=1)
form('lea',simple(0x8D),mem=1)
for op,nm,n in ((0xB6,'movzx b',1),(0xB7,'movzx w',2),(0xBE,'movsx b',1),(0xBF,'movsx w',2)): form(nm,simple((0x0F,op),n),rm=1)
for op,nm in ((0xBC,'bsf'),(0xBD,'bsr')): form(nm,simple((0x0F,op),und=OF|SF|AF|PF|CF),rm=1)
for i in range(16): form('set%X'%i,simple((0x0F,0x90+i),1,0),rm=1,byte=1)
def dsh(op,k):
    def f(c,m):
        cnt=ch(0,1,2,8,15,16,R.randrange(17),0x21,0x30) if not c.o32 else ch(0,1,8,16,31,R.randrange(256)); c.und=OF|AF if cnt&31 else 0
        if k=='c': c.setr(ECX,cnt,0xFF)
        return bytes([0x0F,op])+c.rm(R.randrange(8),c.osz,m)+(bytes([cnt]) if k=='i' else b'')
    return f
for op,n,k in ((0xA4,'shld i','i'),(0xA5,'shld c','c'),(0xAC,'shrd i','i'),(0xAD,'shrd c','c')): form(n,dsh(op,k),rm=1)
def btx(op,imm=None):
    def f(c,m):
        c.und=OF|SF|AF|PF
        if imm is not None: return bytes([0x0F,0xBA])+c.rm(imm,c.osz,m)+bytes([R.getrandbits(8)])
        r=ch(0,1,2,3,6,7)
        if not m: return bytes([0x0F,op])+c.rm(r,c.osz,0)
        q=c.pos(c.osz); n=8*c.osz; k=0 if c.mod in('page','wrap','limit') else R.randrange(-0x100,0x100) if p(.7) else R.randrange(-0x700,0x700)   # the bit index moves the operand by k words
        off=(k*n+R.randrange(n))&(U if c.o32 else 0xFFFF); c.setr(r,off,U if c.o32 else 0xFFFF)
        return bytes([0x0F,op])+c.ea(r,c.osz,pos=(q-k*c.osz)&0xFFFF if c.mod not in('plain','cross','pfx','tf','fetch','span') else q)
    return f
for op,n in ((0xA3,'bt'),(0xAB,'bts'),(0xB3,'btr'),(0xBB,'btc')): form(n+' E,G',btx(op),rm=1,lock=n!='bt')
for i,n in ((4,'bt'),(5,'bts'),(6,'btr'),(7,'btc')): form(n+' E,ib',btx(0,i),rm=1,lock=i>4)
def bound(c,m):
    r=ch(0,1,2,3,6,7); lo,hi=sorted((R.randrange(-0x7000,0x7000),R.randrange(-0x7000,0x7000))); v=R.randrange(lo,hi+1) if p(.6) else ch(lo-1,hi+1,lo,hi); 
    c.setr(r,v,U if c.o32 else 0xFFFF); return b'\x62'+c.ea(r,2*c.osz,value=struct.pack('<i',lo)[:c.osz]+struct.pack('<i',hi)[:c.osz])
form('bound',bound,mem=1)
# one-byte instructions on registers and flags
for r in range(8):
    form('inc r%d'%r,lambda c,m,r=r:bytes([0x40+r])); form('dec r%d'%r,lambda c,m,r=r:bytes([0x48+r]))
    if r: form('xchg A,r%d'%r,lambda c,m,r=r:bytes([0x90+r]))
form('nop',lambda c,m:b'\x90')
form('mov r8,ib',lambda c,m:bytes([0xB0+R.randrange(8)])+c.imm(1),byte=1); form('mov r,iv',lambda c,m:bytes([0xB8+R.randrange(8)])+c.imm())
def one(op,und=0,pre=None): return lambda c,m:((pre(c) if pre else None),setattr(c,'und',und),bytes(op) if isinstance(op,tuple) else bytes([op]))[2]
for op,n,u in ((0x27,'daa',OF),(0x2F,'das',OF),(0x37,'aaa',OF|SF|ZF|PF),(0x3F,'aas',OF|SF|ZF|PF),(0x98,'cbw',0),(0x99,'cwd',0),(0x9E,'sahf',0),(0x9F,'lahf',0),(0xD6,'salc',0),(0xF5,'cmc',0),(0xF8,'clc',0),(0xF9,'stc',0),(0xFC,'cld',0),(0xFD,'std',0),(0xFA,'cli',0),(0xFB,'sti',0)):
    form(n,one(op,u),byte=op in(0x27,0x2F,0x37,0x3F,0xD6,0x9E,0x9F) or op>0xF0)
form('aam',lambda c,m:(setattr(c,'und',OF|AF|CF),bytes([0xD4,ch(10,10,16,1,R.randrange(1,256))]))[1],byte=1); form('aad',lambda c,m:(setattr(c,'und',OF|AF|CF),bytes([0xD5,ch(10,10,16,R.randrange(256))]))[1],byte=1)
def xlat(c,m):
    s=c.over=ch(None,'es','fs','gs'); sg=c.seg[s or 'ds']; q=c.pos(1); al=R.getrandbits(8); c.memop=(s or 'ds',q,1); c.used=s or 'ds'
    if not c.a32 and sg.kind=='H': raise Skip
    c.r[EAX]=c.r[EAX]&~0xFF|al; o=(q+(sg.hi if c.a32 else 0)-al)&U; c.r[EBX]=o if c.a32 else R.getrandbits(16)<<16|o&0xFFFF; return b'\xD7'
form('xlat',xlat,mem=1,byte=1)
# ---- jumps
def rel(op,n,c,t):                                                   # displacement to target t from the end of the instruction, whose length is not known yet
    c.rel=(n,t); return bytes(op)+b'\0'*n
def d8(c): return ch(0x7F,0x70,0x40,-128) if c.mod=='wrap' else ch(R.randrange(-128,-20),R.randrange(0,128))   # not back into the jump itself: that would never end
def jcc8(op): return lambda c,m:bytes(op)+struct.pack('<b',d8(c))
def jv(op):
    def f(c,m): d=ch(R.randrange(-0x2000,-20),R.randrange(0,0x3000)); return bytes(op)+(struct.pack('<i',d) if c.o32 else struct.pack('<H',d&0xFFFF))
    return f
for i in range(16): form('j%X rel8'%i,jcc8([0x70+i])); form('j%X relv'%i,jv([0x0F,0x80+i]))
def cxj(op):
    def f(c,m):
        v=ch(0,1,1,2,0x10000,0x10001,0x10000,U,R.getrandbits(32),0xFFFF0000,0xFFFF0001); c.setr(ECX,v); return bytes([op])+struct.pack('<b',d8(c))
    return f
for op,n in ((0xE0,'loopne'),(0xE1,'loope'),(0xE2,'loop'),(0xE3,'jcxz')): form(n,cxj(op),a67=1,rep=2)
form('jmp rel8',jcc8([0xEB])); form('jmp relv',jv([0xE9])); form('call relv',jv([0xE8]),stack=1)
def jmpr(i):
    def f(c,m):
        t=c.ctarget(); 
        if m: return b'\xFF'+c.ea(i,c.osz,value=struct.pack('<I',t)[:c.osz])
        r=ch(0,1,2,3,5,6,7); c.setr(r,t if c.o32 else R.getrandbits(16)<<16|t&0xFFFF); return bytes([0xFF,0xC0|i<<3|r])
    return f
form('jmp E',jmpr(4),rm=1); form('call E',jmpr(2),rm=1,stack=1)
# ---- stack
for r in range(8): form('push r%d'%r,lambda c,m,r=r:bytes([0x50+r]),stack=1); form('pop r%d'%r,lambda c,m,r=r:bytes([0x58+r]),stack=1)
form('push iv',lambda c,m:b'\x68'+c.imm(),stack=1); form('push ib',lambda c,m:b'\x6A'+c.imm(1),stack=1)
form('push E',simple(0xFF,None,6),rm=1,stack=1); form('pop E',simple(0x8F,None,0),rm=1,stack=1)
def popesp(c,m):                                                     # an ESP base counts after the pop
    if not c.a32 or c.v86: raise Skip
    s=c.seg['ss']; q=c.pos(c.osz); base=(c.esp()&(U if s.big else 0xFFFF0000))+(c.osz if s.big else (c.spos+c.osz)&0xFFFF)
    if not s.big: c.over='ds'; off=q+c.seg['ds'].hi
    else: off=q+s.hi
    return bytes([0x8F,0x84,0x24])+struct.pack('<I',(off-base)&U)
form('pop [esp+d]',popesp,stack=1)
form('pusha',one(0x60),stack=1); form('popa',one(0x61),stack=1); form('pushf',one(0x9C),stack=1)
def popf(c,m): c.push(R.getrandbits(32)&0x0003FFFF&~0x4100|2); c.und=0; return b'\x9D'
form('popf',popf,stack=1)
def ret(op):
    def f(c,m): c.push(c.ctarget()|(0 if c.o32 else 0)); return bytes([op])+(struct.pack('<H',ch(0,2,4,8,0x100,0x7FFC,0xFFFC)) if op==0xC2 else b'')
    return f
form('ret',ret(0xC3),stack=1); form('ret iw',ret(0xC2),stack=1)
def leave(c,m):
    s=c.seg['ss']; q=c.spos+4*R.randrange(1,0x30) if c.mod!='stk' else c.spos; v=(s.hi+q)&U if s.big else R.getrandbits(16)<<16|q&0xFFFF; c.setr(EBP,v); return b'\xC9'
form('leave',leave,stack=1)
def enter(c,m):
    s=c.seg['ss']; q=c.spos+4*R.randrange(1,0x30); c.setr(EBP,(s.hi+q)&U if s.big else R.getrandbits(16)<<16|q&0xFFFF); return b'\xC8'+struct.pack('<HB',ch(0,2,4,0x10,0x100,0x1000),ch(0,0,1,1,2,3,31,32,33))
form('enter',enter,stack=1)
SR=['es','cs','ss','ds','fs','gs']
for i,(a,b) in enumerate((((6,),(7,)),((14,),None),((22,),(23,)),((30,),(31,)),((15,160),(15,161)),((15,168),(15,169)))):
    form('push '+SR[i],one(a),stack=1)
    if b:
        def psr(c,m,b=b,i=i): c.push(R.getrandbits(16)<<16|c.newsel(i)); return bytes(b)
        form('pop '+SR[i],psr,stack=1)
def newsel(c,i):                                                     # a selector that segment register i can take
    if c.v86: return 0x5000+R.randrange(16)
    if i==2: s=c.gdtx[0x188]=Seg('L',big=ch(0,1),dpl=c.cpl).bytes(); return 0x188|c.cpl
    k=ch('d','c','n','d'); c.gdtx[0x188]=desc(WIN+ch(0,0x10),0xFFFF,0xF2 if k=='d' else 0xFA,4); return ch(0,1,2,3) if k=='n' else 0x188|3
Case.newsel=newsel
def movsr(i):
    def f(c,m):
        v=c.newsel(i)
        if m: return b'\x8E'+c.ea(i,2,value=struct.pack('<H',v))
        r=ch(0,1,2,3,5,6,7); c.setr(r,R.getrandbits(16)<<16|v); return bytes([0x8E,0xC0|i<<3|r])
    return f
for i in (0,2,3,4,5): form('mov %s,E'%SR[i],movsr(i),rm=1)
for i in range(6): form('mov E,'+SR[i],simple(0x8C,2,i),rm=1)
def lxs(op,i):
    def f(c,m): v=c.newsel(i); return bytes(op)+c.ea(R.randrange(8),c.osz+2,value=c.imm()+struct.pack('<H',v))
    return f
for op,i in (((0xC4,),0),((0xC5,),3),((0x0F,0xB2),2),((0x0F,0xB4),4),((0x0F,0xB5),5)): form('l'+SR[i],lxs(op,i),mem=1)
# ---- far transfers, interrupts
def fartarget(c,gates=True):
    if c.v86: return 0x4000,c.ctarget(False)
    k=ch('code','code','conf','cg','cg0') if gates else 'code'
    if k=='code': return c.newcode()
    if k=='conf': return c.newcode(cpl=ch(0,c.cpl),conf=True)
    t32=ch(0,1); hi=R.randrange(1,0xFFF0)<<16 if t32 and p(.6) else 0; cpl=c.cpl if k=='cg' else 0
    s,t=c.newcode(cpl=cpl,hi=hi); c.gdtx[0x190]=gate(s&~3,t,12 if t32 else 4,3,cnt=0 if p(.5) else R.randrange(1,6)); c.o32g=t32
    return 0x190|3,R.getrandbits(32)
def farp(op): 
    def f(c,m): s,t=fartarget(c); return bytes([op])+struct.pack('<I',t)[:c.osz]+struct.pack('<H',s)
    return f
def farm(i):
    def f(c,m): s,t=fartarget(c); return b'\xFF'+c.ea(i,c.osz+2,value=struct.pack('<I',t)[:c.osz]+struct.pack('<H',s))
    return f
form('jmp far',farp(0xEA)); form('call far',farp(0x9A),stack=1); form('jmp far M',farm(5),mem=1); form('call far M',farm(3),mem=1,stack=1)
def outer(c,f=None):                                                 # frame of a return: same level, or from ring 0 to ring 3
    out=not c.v86 and c.cpl==0 and p(.4); s,t=(0x4000,c.ctarget(False)) if c.v86 else c.newcode(cpl=3 if out else c.cpl); v=[t,s]+([f] if f is not None else [])
    if out:
        ss=Seg(ch('H','L') if c.o32 else 'L',big=ch(0,1),dpl=3); ss=Seg('L',big=0,dpl=3) if ss.kind!='L' and not ss.big else ss; c.gdtx[0x188]=ss.bytes(); v+=[(ss.hi if ss.big else 0xCAFE0000)+0x9000+4*R.randrange(0x3F0),0x18B]
    return v,out
def retf(op):
    def f(c,m):
        v,out=outer(c); n=0 if op==0xCB else ch(0,4,8,16); c.push(*v[:2],*[0x55AA0000+i for i in range(n//c.osz)],*v[2:]); return bytes([op])+(struct.pack('<H',n) if op==0xCA else b'')
    return f
form('retf',retf(0xCB),stack=1); form('retf iw',retf(0xCA),stack=1)
def iret(c,m): v,out=outer(c,R.getrandbits(18)&0x10ED5|2|c.iopl<<12); c.push(*v); return b'\xCF'
form('iret',iret,stack=1)
def outsup(op):                                                      # ring 0 returns to ring 3 in its own page, which ring 3 may not read: the entry is in the TLB
    def f(c,m):
        if c.v86 or c.mod!='plain': raise Skip
        c.cpl=0; c.seg['ss'].dpl=0; pg=c.cpos&0xF000; hi=R.randrange(1,0xFFF0)<<16 if c.o32 and p(.6) else 0; s,_=c.newcode(cpl=3,hi=hi); c.pte(pg>>12,4,code=True)
        ss=Seg('L',big=ch(0,1),dpl=3); c.gdtx[0x188]=ss.bytes(); t=hi+pg+R.randrange(0x1000)
        c.push(t,s,*([R.getrandbits(18)&0xED5|2|c.iopl<<12] if op==0xCF else []),0x9000+4*R.randrange(0x3F0),0x18B); return bytes([op])
    return f
form('iret to a supervisor page',outsup(0xCF),stack=1,pm=1); form('retf to a supervisor page',outsup(0xCB),stack=1,pm=1)
def intn(k):
    def f(c,m):
        v={'int3':3,'into':4}.get(k,0x50); t=ch(14,15,6,7); inner=c.v86 or (c.cpl and p(.6)); hi=R.randrange(1,0xFFF0)<<16 if t>8 and p(.6) else 0
        s,o=c.newcode(cpl=0 if inner else c.cpl,hi=hi); c.idtx[v]=gate(s&~3,o,t,3)
        c.ends=1
        if k=='into': c.fl|=0x800
        return {'int3':b'\xCC','into':b'\xCE'}.get(k,b'\xCD\x50')
    return f
for k in ('int n','into'): form(k,intn(k),stack=1)
# ---- strings
def string(op,rep):
    def f(c,m):
        b=not op&1; n=1 if b else c.osz; cnt=ch(0,1,2,3,5) if rep else 1; q1=c.pos(n); q2=c.pos(n)
        if c.mod in('plain','pfx','tf','fetch','span'): q2=0x4000+R.randrange(0x100,0xE00)
        df=c.fl&0x400; mv=lambda s,q:(R.getrandbits(16)<<16|q&0xFFFF) if not c.a32 else (c.seg[s].hi+q)&U
        s=c.over=ch(None,None,'es','fs','gs'); s=s or 'ds'
        if not c.a32 and (c.seg[s].kind=='H' or c.seg['es'].kind=='H'): raise Skip
        if op in(0xA4,0xA5,0xA6,0xA7,0xAC,0xAD,0x6E,0x6F): c.r[ESI]=mv(s,q1); c.memop=(s,q1,n)
        if op in(0xA4,0xA5,0xA6,0xA7,0xAA,0xAB,0xAE,0xAF,0x6C,0x6D): c.r[EDI]=mv('es',q2); c.memop2=('es',q2,n); c.memop=getattr(c,'memop',c.memop2)
        c.used=s; 
        if rep: c.r[ECX]=cnt if c.a32 else R.getrandbits(16)<<16|cnt
        if op in(0xA6,0xA7,0xAE,0xAF) and p(.7):                     # let some elements match
            v=c.imm(4,c.r[EAX])[:n]*8
            if op<0xA8: c.dput(q1,v[:n*3]); 
            c.dput(q2,v[:n*3])
        if op<0x70: c.setr(EDX,ch(0xB4,0xB5,0xB8,0xBC)); c.iopl=3 if not c.v86 else c.iopl; c.iopl=3
        if rep: c.repb=rep
        return bytes([op])
    return f
for op,n in ((0xA4,'movs'),(0xA6,'cmps'),(0xAA,'stos'),(0xAC,'lods'),(0xAE,'scas'),(0x6C,'ins'),(0x6E,'outs')):
    for x in (0,1):
        for rep in (0,0xF3)+((0xF2,) if op in(0xA6,0xAE) else ()): form('%s%s%s'%({0:'',0xF3:'rep ',0xF2:'repne '}[rep],n,'bv'[x]),string(op+x,rep),mem=1,byte=not x,str=1)
def io(op,imm):
    def f(c,m):
        c.iopl=3; q=ch(0xB4,0xB5,0xB6,0xB8,0xBB,0xBC); c.setr(EDX,R.getrandbits(16)<<16|q); 
        if c.v86: c.put(TSSC+0x68,b'\0\0\0\0')
        return bytes([op])+(bytes([q]) if imm else b'')
    return f
for op,n in ((0xE4,'in AL'),(0xE5,'in eAX'),(0xE6,'out AL'),(0xE7,'out eAX')): form(n+',ib',io(op,1),byte=not op&1); form(n+',DX',io(op+8,0),byte=not op&1)
# ---- system
def selr(op,i,sel):
    def f(c,m):
        v=sel(c); 
        if m: return bytes(op)+c.ea(i if i is not None else ch(0,1,2,3,6,7),2,value=struct.pack('<H',v))
        r=ch(1,3); c.setr(r,R.getrandbits(16)<<16|v); return bytes(op)+bytes([0xC0|(i if i is not None else ch(0,2,5,6,7))<<3|r])
    return f
def anysel(c):
    c.gdtx[0x188]=desc(R.getrandbits(32),R.getrandbits(20),0x80|R.getrandbits(7)&~0,R.randrange(16)&0xD); return ch(0x188|R.randrange(4),0x188|3,0x40,0x48,0x50,0x28,0x30,0,3,0x1F8,0x200,0x204,0x7F8)
form('lar',selr((0x0F,2),None,anysel),rm=1,pm=1); form('lsl',selr((0x0F,3),None,anysel),rm=1,pm=1); form('verr',selr((0x0F,0),4,anysel),rm=1,pm=1); form('verw',selr((0x0F,0),5,anysel),rm=1,pm=1)
form('sldt',simple((0x0F,0),2,0),rm=1,pm=1); form('str',simple((0x0F,0),2,1),rm=1,pm=1); form('arpl',simple(0x63,2),rm=1,pm=1); form('smsw',simple((0x0F,1),2,4),rm=1)
def ldt(c): c.cpl0=1; c.gdtx[0x188]=desc(W+0x200,0x7F,0x82); return ch(0x188,0x18A,0,3)
def tss(c): c.cpl0=1; c.gdtx[0x188]=desc(W+TSSC,0x6B,0x89); return 0x188|R.randrange(4)
form('lldt',selr((0x0F,0),2,ldt),rm=1,pm=1,r0=1); form('ltr',selr((0x0F,0),3,tss),rm=1,pm=1,r0=1)
form('sgdt',simple((0x0F,1),6,0),mem=1); form('sidt',simple((0x0F,1),6,1),mem=1)
def lxdt(i): return lambda c,m:b'\x0F\x01'+c.ea(i,6,value=struct.pack('<HI',0x1FF if i==2 else 0x3FF,W+(0 if i==2 else 0x400)))
form('lgdt',lxdt(2),mem=1,r0=1); form('lidt',lxdt(3),mem=1,r0=1)
def lmsw(c,m):
    v=ch(1,0xB,0x9,0xF)|R.getrandbits(8)<<4
    if m: return b'\x0F\x01'+c.ea(6,2,value=struct.pack('<H',v))
    c.setr(ECX,R.getrandbits(16)<<16|v); return b'\x0F\x01\xF1'
form('lmsw',lmsw,rm=1,r0=1); form('clts',one((0x0F,6)),r0=1)
for n in (0,2,3): form('mov r,cr%d'%n,lambda c,m,n=n:bytes([0x0F,0x20,ch(0xC0,0xC0,0)|n<<3|R.randrange(8)]),r0=1)
form('mov cr2,r',lambda c,m:bytes([0x0F,0x22,0xD0|R.randrange(8)]),r0=1)
def wcr3(c,m): c.setr(EBX,PD); return b'\x0F\x22\xDB'
form('mov cr3,r',wcr3,r0=1)
def wcr0(c,m): c.setr(EBX,ch(0x80000001,0x80000009,0x8000000B,0x80000005)); return b'\x0F\x22\xC3'
form('mov cr0,r',wcr0,r0=1)
form('icebp',one(0xF1)); form('wait',one(0x9B)); form('hlt',one(0xF4),fault=1); form('ud2',lambda c,m:ch(b'\x0F\x0B',b'\x0F\xFF',b'\x8E\xC8',b'\xFF\xFF',b'\xFE\xD0',b'\x0F\xBA\xC0',b'\xC4\xC0',b'\x8D\xC0',b'\x0F\x04'))
# ================================================================ cross product
JUMP=re.compile(r'j|loop|call|ret|iret')
def build(name,f,k,d,p66,p67,b,mode,mem,mod):
    c=Case(d,p66,p67,b,mode,mod); c.name=name; c.repb=0; c.cread=False; c.memop=None
    if k.get('r0'): c.cpl=0; c.seg['ss'].dpl=0
    if k.get('fault'): c.cpl=3; c.seg['ss'].dpl=3
    if mod=='wrap' and k.get('stack'):
        c.spos=ch(0,1,2,3,4,6,8,0xFFFE,0xFFFC,0xFFFF,0xFFFD) 
    elif mod=='stk':
        pg=ch(0x8000,0x9000); c.spos=pg+ch(0,0,1,2,3,4,6,8,-1,-2,-4,-6)
    if c.ck=='F' and not c.o32 and JUMP.match(name): raise Skip       # a target cut to 16 bits would be the data window at linear 0
    body=f(c,mem); st=k.get('stack')
    # corner
    if mod=='cross' and not c.memop: raise Skip
    if mod=='wrap':
        if not c.memop and not st: c.cpos=(0x10000-R.randrange(1,24))&0xFFFF
        elif c.memop and not c.a32: pass
        elif c.memop: raise Skip                                     # 64 KB is no corner for 32-bit addresses; limit has the top of the segment
    if mod=='limit':
        if c.memop and not c.v86:
            s,q,n=c.memop; sg=c.seg[s] if s!='cs' else None
            if sg is None or sg.kind!='L': raise Skip
            if s=='ss' and st: raise Skip
            e=(q+n-1)&0xFFFF; sg.lim=max(0,min(0xFFFF,ch(e,e-1,q,q-1,e+1)))
        elif st and not c.v86:
            sg=c.seg['ss']
            if sg.kind!='L': raise Skip
            sg.lim=ch(c.spos-1,c.spos,c.spos+1,c.spos+2,c.spos+3,c.spos-3,c.spos+5,c.spos+c.osz*8-1)
        else: raise Skip
        if c.memop and c.memop[0]!='cs' and p(.15) and not c.v86 and c.memop[0]!='ss':   # expand-down
            sg=c.seg[c.memop[0]]; sg.typ=0x16; q=c.memop[1]; sg.lim=ch(q-1,q,q-2,q+1)&0xFFFF
    if mod=='page':
        if not c.memop or c.memop[0]=='cs': raise Skip
        s,q,n=c.memop; pg=(ch(q,q+n-1)&0xFFFF)>>12; bits=ch(1,1,2,4,6)
        if bits!=1 and p(.7) and not c.v86 and not k.get('r0'): c.cpl=3; c.seg['ss'].dpl=3
        c.pte(pg,bits|0x60 if p(.5) else bits)
        if p(.4): c.pte((pg+1)&15 if q>>12==pg else q>>12,0x60)
    if mod=='stk':
        if not st: raise Skip
        pg=(c.spos-1>>12 if p(.5) else c.spos>>12)&15; bits=ch(1,1,2,4)
        if bits!=1 and p(.7) and not c.v86 and c.cpl!=3: raise Skip
        c.pte(pg,bits|(0x60 if p(.5) else 0))
    if mod=='fetch': c.fetch=1
    if mod=='tf': c.fl|=0x100
    if mod=='df': pass
    # prefixes
    pre=[]
    if p66: pre.append(0x66)
    if p67: pre.append(0x67)
    if c.over: pre.append({v:a for a,v in PFXSEG.items()}[c.over])
    if c.repb: pre.append(c.repb)
    if mod=='pfx':
        x=R.random()
        if x<.45 and k.get('lock') and mem: pre.append(0xF0)
        elif x<.55: pre.append(0xF0)                                 # mostly #UD
        for _ in range(R.randrange(0,5)):
            y=ch(*(pre or [0x3E]),*( [ch(*PFXSEG)] if not c.over and not c.memop else []),*([0xF2] if not k.get('str') and p(.3) else []))
            pre.insert(0,y)
        so=[x for x in pre if x in PFXSEG]
        if c.over: pre=[x for x in pre if x not in PFXSEG]; pre.insert(R.randrange(len(pre)+1),{v:a for a,v in PFXSEG.items()}[c.over])
        if p(.15): pre=[ch(*(pre or [0x3E]),)]*R.randrange(3,16)+pre if not c.over else pre
    if mod!='pfx' or p(.5): R.shuffle(pre)
    code=bytes(pre)+body
    if mod=='fetch':                                                 # the instruction crosses into a page that is not there, or the CS limit
        n=len(code); x=R.random()
        if x<.6 or c.v86 or c.cg: pgs=ch(0x4000,0x5000); c.cpos=pgs-R.randrange(0,n+1); c.pte(pgs>>12,ch(1,1,1,4 if c.cpl==3 else 1),code=True)
        else: c.clim=c.cpos+R.randrange(0,n+2)-1
    if mod=='span' and len(code)>1: c.cpos=ch(0x4000,0x5000)-R.randrange(1,len(code))   # over a page border, both pages are there
    if c.cread:                                                      # data from the code segment, not from the bytes of the instruction
        if abs(c.memop[1]-c.cpos)<0x40: raise Skip
    c.finish(code); return c
def combos():
    for name,f,k in F:
        if FF and FF not in name: continue
        mems=(0,1) if k.get('rm') else ((1,) if k.get('mem') else (0,))
        for mode in ('16','32','v86'):
            if mode=='v86' and (k.get('pm') or k.get('r0') or k.get('fault')): continue
            for p66 in ((0,1) if not k.get('byte') else (0,)):
                for mem in mems:
                    for p67 in ((0,1) if mem or k.get('a67') else (0,)):
                        for b in ((0,1) if (k.get('stack') and mode!='v86') else (0,) if mode=='v86' else (2,)):
                            for mod in MODS: yield name,f,k,int(mode=='32'),p66,p67,b,mode,mem,mod
def main():
    out=A[1]; cs=[]; i=0; dropped=0
    for x in combos():
        i+=1
        if i%PART[1]!=PART[0]: continue
        for r in range(COPIES*(x[2].get('rep',1))):
            if TAKE<1 and not p(TAKE): continue
            for t in range(30):
                y=list(x); y[6]=ch(0,1) if y[6]==2 else y[6]
                try: c=build(*y); break
                except Skip: c=None
                except struct.error as e: c=None
            if c: cs.append(c)
            else: dropped+=1
    body=b''.join(c.pack() for c in cs); rs=1<<19
    while rs<len(body)+WS+0x10000: rs<<=1
    assert rs<=1<<22,('ROM over 4 MB',len(cs),len(body))
    subprocess.check_call(['nasm','-w-all','-f','bin','-DNCASE=%d'%len(cs),'-DCASEBYTES=%d'%len(body),'-DROMSIZE=%d'%rs,here+'/harness.asm','-o',out+'.h']); h=open(out+'.h','rb').read(); os.remove(out+'.h')
    open(out,'wb').write(bytes(T)+body+b'\0'*(rs-0x10000-WS-len(body))+h[:0x10000])
    json.dump(dict(sym=struct.unpack('<5I',h[0x10000:0x10014]),body=len(body),cases=[dict(name=c.name,mode=c.mode,p66=c.p66,p67=c.p67,b=int(c.seg['ss'].big),mem=int(c.memop is not None),mod=c.mod,cpl=c.cpl,code=c.code.hex(),eip=c.eip,fl=c.flags,r=c.r,und=c.und,memop=c.memop,segs={s:(g.kind,g.big,g.lim) for s,g in c.seg.items()}) for c in cs]),open(out+'.json','w'))
    print(len(cs),'cases,',len(body),'bytes, rom',rs,'| combinations without a case',dropped)
if __name__=='__main__': main()
