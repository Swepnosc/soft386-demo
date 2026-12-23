#!/usr/bin/env python3
# gen.py <seed> <cases> <out.rom> [family,...] [dr]: with dr, breakpoints are set in DR0-3 and DR7. random protected-mode cases for harness.asm; out.rom.json keeps their description
import random,struct,sys,subprocess,os,json
seed,N,out=int(sys.argv[1]),int(sys.argv[2]),sys.argv[3]; DRM=sys.argv[-1]=='dr'; fams=sys.argv[4].split(',') if len(sys.argv)-DRM>4 else None
R=random.Random(seed); here=os.path.dirname(os.path.abspath(__file__))
W=0x200000; P1=W+0x1000; CODE=W+0x2000; WIN=0x400000; PD=0x110000; HARN=0x100000
def ch(*a): return R.choice(a)
def p(x): return R.random()<x
def desc(base,limit,acc,fl=0):                                      # fl: G 8, D 4
    return struct.pack('<HHBBBB',limit&0xFFFF,base&0xFFFF,base>>16&255,acc,(limit>>16&15)|fl<<4,base>>24&255)
def gate(sel,off,typ,dpl,pres=1,cnt=0): return struct.pack('<HHBBH',off&0xFFFF,sel,cnt,pres<<7|dpl<<5|typ,off>>16&0xFFFF)
# selectors of the base set
C32=lambda d:0x40+0x20*d|d; D32=lambda d:0x48+0x20*d|d; C16=lambda d:0x50+0x20*d|d; D16=lambda d:0x58+0x20*d|d
TSS0,LDT,DFT,TSS1,TSS2=0x18,0x20,0x28,0x30,0x38
STK=[0x100,0x180,0x200,0x300]
def template(stubs,dft):
    t=bytearray(0x4000)
    def g(i,b): t[i*8:i*8+8]=b
    g(1,desc(0,0xFFFFF,0x9B,12)); g(2,desc(0,0xFFFFF,0x93,12)); g(3,desc(W+0x400,0x7F,0x89)); g(4,desc(W+0x100,0x7F,0x82)); g(5,desc(W+0x500,0x67,0x89))
    g(6,desc(W+0x480,0x67,0x89)); g(7,desc(W+0x180,0x2B,0x81))
    for d in range(4):
        a=d<<5; g(8+d*4,desc(CODE,0x1FF,0x9A|a,4)); g(9+d*4,desc(P1,0x5FF,0x92|a,4)); g(10+d*4,desc(CODE,0x1FF,0x9A|a,0)); g(11+d*4,desc(P1,0x5FF,0x92|a,0))
    for i in range(32): t[0x200+i*8:0x208+i*8]=gate(8,HARN+stubs+16*i,14,3 if i in(3,4,5) else 0)
    t[0x200+8*8:0x200+8*9]=gate(DFT,0,5,0)
    def tss(o,**k):
        n=['link','esp0','ss0','esp1','ss1','esp2','ss2','cr3','eip','eflags','eax','ecx','edx','ebx','esp','ebp','esi','edi','es','cs','ss','ds','fs','gs','ldt','iom']
        struct.pack_into('<26I',t,o,*[k.get(x,0) for x in n])
    rings=dict(esp0=STK[0],ss0=D32(0),esp1=STK[1],ss1=D32(1),esp2=STK[2],ss2=D32(2),cr3=PD,iom=0x680000,ldt=LDT)
    tss(0x400,**rings); t[0x468:0x480]=b'\0'*24
    r1=dict(rings); r1['esp0']=0x380; tss(0x480,eip=0x100,eflags=2,eax=0x11111111,ecx=0x22222222,edx=0x33333333,ebx=0x44444444,esp=STK[3],ebp=0x2F0,esi=0x390,edi=0x3A0,es=D32(3),cs=C32(3),ss=D32(3),ds=D32(3),fs=0,gs=0,**r1)
    tss(0x500,cr3=PD,eip=HARN+dft,eflags=2,esp=0x10FF00,es=16,cs=8,ss=16,ds=16,fs=16,gs=16,iom=0x680000)
    struct.pack_into('<22H',t,0x180,0,0x380,D16(0),STK[1],D16(1),STK[2],D16(2),0x110,2,0x1111,0x2222,0x3333,0x4444,STK[3],0x2F0,0x390,0x3A0,D16(3),C16(3),D16(3),D16(3),LDT)
    for i in range(0x1380,0x1600,4): struct.pack_into('<I',t,i,(i*0x01030507)&0xFFFFFFFF)
    t[0x2000:0x2200]=b'\xCC'*0x200
    for i in range(16): struct.pack_into('<I',t,0x3000+4*i,(W+0x1000*(i%3))|7)
    return t
class Case:
    def __init__(s): s.b={}; s.note=[]; s.r=[R.getrandbits(32) for _ in range(8)]; s.cr0=0x80000011; s.ldt=LDT; s.tr=TSS0; s.dr=[0]*5; s.dl=[]
    def good(s):                                                    # wild segments that can be loaded into DS at this CPL
        o=[]
        for x,k in s.wildl:
            if k not in('data','code'): continue
            a=s.b[(0x100 if x&4 else 0)+(x&~7)+5]
            if a&0x80 and (a&8==0 or a&2) and ((a>>5&3)>=s.cpl or a&0xC==0xC): o.append(x)
        return o
    def put(s,off,data):
        for i,x in enumerate(data): s.b[off+i]=x
    def w(s,off,v): s.put(off,struct.pack('<H',v&0xFFFF))
    def d(s,off,v): s.put(off,struct.pack('<I',v&0xFFFFFFFF))
def base_addr(): return ch(P1,P1,P1+0x10*R.randrange(16),P1+R.randrange(64),WIN+0x1000*R.randrange(16),WIN+0x1000*R.randrange(16)+0xFF0,WIN+0x1000*R.randrange(16)+R.randrange(4096),W+0x3000 if p(.1) else P1)
def limit(): return ch(0x5FF,0x5FF,0x2FF,0xFFF,0x1FFF,R.randrange(0x600),R.randrange(0x40),0xFFFF)
def wild(c,kind=None,sys_ok=True):
    k=kind or R.choices(['data','code','cg','tss','tg','junk','ldt'],[34,30,20,5,4,5,2])[0]; dpl=ch(0,1,2,3,3); pres=0 if p(.07) else 0x80; a=pres|dpl<<5
    if k=='data':
        t=ch(0x12,0x12,0x12,0x10,0x13,0x16); b=base_addr(); l=limit(); fl=ch(4,4,0)
        if t&4: l=ch(0xFF,0x7F,0x2FF,R.randrange(0x400)); b=ch(P1,P1,WIN+0x1000*R.randrange(16))
        elif p(.12): l=0xFFFFF; fl|=8
        return desc(b,l,a|t,fl),k
    if k=='code':
        t=ch(0x1A,0x1A,0x1A,0x18,0x1E,0x1E,0x1C); return desc(CODE if p(.9) else WIN+0x1000*R.randrange(16),ch(0x1FF,0x1FF,0xFFF,0xFF,R.randrange(0x200)),a|t,ch(4,4,0)),k
    if k=='cg': return gate(pick(c,'code'),target(),ch(12,12,4),dpl,pres>>7,ch(0,0,1,2,3,4,R.randrange(32))|(ch(0x20,0xE0) if p(.05) else 0)),k
    if k=='tss':                                                     # a 386 type on the 286 TSS would load CR3 with garbage
        t=ch(9,9,1,11,3); return desc(W+0x480 if t&8 else ch(W+0x480,W+0x180),ch(0x67,0x67,0x2B,0x66,0x2A),pres|dpl<<5|t),k
    if k=='tg': return gate(ch(TSS1,TSS2,TSS1,TSS0,pick(c,None)),R.getrandbits(32),5,dpl,pres>>7),k
    if k=='ldt': return desc(W+0x100,0x7F,a|2),k
    return desc(base_addr(),limit(),a|ch(0,8,10,13,6,7,14,15,2),ch(0,4)),k
def target(): return ch(0x100,0x100,0x120,0x104,0x1FF,0x200,0x101,R.getrandbits(32) if p(.3) else 0x140)
def pick(c,kind=None,rpl=None):
    x=R.random(); r=R.randrange(4) if rpl is None or p(.25) else rpl
    pool=[s for s,k in c.wildl if kind is None or k==kind] if c.wildl else []
    if x<.6 and pool: return ch(*pool)&~3|r
    if x<.90:
        d=ch(0,1,2,3) if rpl is None or p(.3) else rpl
        if kind=='code': return ch(C32(d),C32(d),C16(d))&~3|r
        if kind=='data': return ch(D32(d),D32(d),D16(d))&~3|r
        return ch(C32(d),D32(d),TSS1,TSS2,LDT,TSS0)&~3|r
    if x<.95: return r if p(.7) else 0
    if x<.98: return R.randrange(0x100,0x10000)
    return R.randrange(0x180)
ALUF=[0,5,0x28>>3,7]
def memop(c,seg32,w32,lim=0x5FF):                                     # one instruction with a memory operand, defined flags only
    b=bytearray(); a32=seg32
    if p(.12): b.append(0x67); a32=not a32
    o=ch('b','w','w','w'); 
    if p(.25): b.append(0x66)
    sp=ch(None,None,None,0x26,0x2E,0x36,0x3E,0x64,0x65)
    if sp: b.append(sp)
    k=ch('mov_r_m','mov_m_r','add_m_r','cmp','inc','mov_m_i','movzx','xchg','push_m','pop_m','test_i','imul3','bts','lea') 
    if p(.04): b.insert(0,0xF0)
    off=ch(0x380+R.randrange(0x280),0x380+4*R.randrange(0xA0),0x5F8+R.randrange(16),0x7E+R.randrange(4),0xFF0+R.randrange(32),0xFFC+R.randrange(6),R.randrange(0x600),0xFFFC+R.randrange(4),0xFFFFFFF8+R.randrange(8))
    c.dl+=[off]; reg=R.randrange(8)
    def ea(r):
        if a32:
            m=ch('disp','base','sib')
            if m=='disp': return bytes([5|r<<3])+struct.pack('<I',off&0xFFFFFFFF)
            br=ch(0,1,2,3,5,6,7); d8=R.randrange(-128,128); c.r[{0:0,1:1,2:2,3:3,5:5,6:6,7:7}[br]]=(off-d8)&0xFFFFFFFF
            if m=='base': return bytes([0x40|br|r<<3,d8&255])
            ix=ch(*[x for x in (0,1,2,3,5,6,7) if x!=br]); s=R.randrange(4); c.r[ix]=R.randrange(0x40); c.r[br]=(off-d8-(c.r[ix]<<s))&0xFFFFFFFF
            return bytes([0x44|r<<3,s<<6|ix<<3|br,d8&255])
        if p(.5): return bytes([6|r<<3])+struct.pack('<H',off&0xFFFF)
        rm=R.randrange(4,8); d8=R.randrange(-128,128); rr={4:6,5:7,6:5,7:3}[rm]; c.r[rr]=(R.getrandbits(16)<<16)|((off-d8)&0xFFFF); return bytes([0x40|rm|r<<3,d8&255])
    osz=2 if ((0x66 in b)!=(not seg32)) else 4
    wb=0 if o=='b' else 1; imm=struct.pack('<I',R.getrandbits(32))[:osz if wb else 1]
    if k=='mov_r_m': b+=bytes([0x8A|wb])+ea(reg)
    elif k=='mov_m_r': b+=bytes([0x88|wb])+ea(reg)
    elif k=='add_m_r': b+=bytes([wb|8*ch(0,2,3,5)])+ea(reg)
    elif k=='cmp': b+=bytes([0x3A|wb])+ea(reg)
    elif k=='inc': b+=bytes([0xFE|wb])+ea(ch(0,1))
    elif k=='mov_m_i': b+=bytes([0xC6|wb])+ea(0)+imm
    elif k=='movzx': b+=bytes([0x0F,ch(0xB6,0xB7,0xBE,0xBF)])+ea(reg)
    elif k=='xchg': b+=bytes([0x86|wb])+ea(reg)
    elif k=='push_m': b+=b'\xFF'+ea(6)
    elif k=='pop_m': b+=b'\x8F'+ea(0)
    elif k=='test_i': b+=bytes([0x80])+ea(7)+imm[:1]
    elif k=='imul3': b+=b'\x62'+ea(reg)                                # BOUND
    elif k=='bts': b+=bytes([0x0F,ch(0xA3,0xAB,0xB3,0xBB)])+ea(reg); c.r[reg]=R.getrandbits(32) if p(.3) else R.randrange(-64,64)&0xFFFFFFFF
    elif k=='lea': b+=b'\x8D'+ea(reg)
    c.note.append(k); return bytes(b)
def stackop(c,s32):
    b=bytearray(); 
    if p(.3): b.append(0x66)
    if p(.05): b.append(0x67)
    k=ch('push','pop','pusha','popa','enter','leave','call','ret','ret_i','pushi','pushi8','pushseg','popseg','pushf','call_r','jmp','retf','jcc')
    o4=(0x66 in b)!=s32; iv=lambda v:struct.pack('<i',v) if o4 else struct.pack('<h',v)
    if k=='push': b+=bytes([0x50+R.randrange(8)])
    elif k=='pop': b+=bytes([0x58+R.randrange(8)])
    elif k=='pusha': b+=b'\x60'
    elif k=='popa': b+=b'\x61'
    elif k=='enter': b+=b'\xC8'+struct.pack('<HB',ch(0,4,0x20,0x100,R.getrandbits(16)),ch(0,0,1,2,3,31,R.randrange(256))); c.r[5]=ch(c.r[4],0x100+R.randrange(0x200))
    elif k=='leave': b+=b'\xC9'; c.r[5]=ch(0x100+R.randrange(0x400),0x5FE,0xFFFE,0x5FC)
    elif k=='call': b+=b'\xE8'+iv(R.randrange(-0x20,0xC0))
    elif k=='jmp': b+=b'\xE9'+iv(R.randrange(0,0xC0) if p(.8) else R.randrange(0,0x400))
    elif k=='jcc': b+=bytes([0x0F,0x80|R.randrange(16)])+iv(R.randrange(0,0xC0) if p(.6) else 0x300)
    elif k=='ret': b+=b'\xC3'
    elif k=='ret_i': b+=b'\xC2'+struct.pack('<H',ch(0,4,8,R.getrandbits(16)))
    elif k=='pushi': b+=b'\x68'+iv(R.randrange(-32768,32768))
    elif k=='pushi8': b+=bytes([0x6A,R.randrange(256)])
    elif k=='pushseg': b+=ch(b'\x06',b'\x0E',b'\x16',b'\x1E',b'\x0F\xA0',b'\x0F\xA8')
    elif k=='popseg': b+=ch(b'\x07',b'\x17',b'\x1F',b'\x0F\xA1',b'\x0F\xA9')
    elif k=='pushf': b+=b'\x9C'
    elif k=='call_r': r=R.randrange(8); b+=bytes([0xFF,0xD0|r]); 
    elif k=='retf': b+=ch(b'\xCB',b'\xCB',b'\xCA\x08\x00')
    if k=='call_r' and r!=4: c.r[r]=target() if not c.v86 else 0x100+R.randrange(0x100)
    c.note.append(k); return bytes(b)
def stringop(c,s32):
    b=bytearray()
    if p(.8): b.append(ch(0xF3,0xF3,0xF2))
    if p(.25): b.append(0x66)
    if p(.1): b.append(0x67)
    if p(.2): b.append(ch(0x26,0x2E,0x36,0x64,0x65))
    k=ch(0xA4,0xA5,0xA5,0xA6,0xA7,0xAA,0xAB,0xAC,0xAD,0xAE,0xAF); b.append(k)
    c.r[1]=(ch(0,1,2,3,5,9,17)) | (R.getrandbits(16)<<16 if p(.1) and not s32 else 0)
    for i in (6,7): c.r[i]=ch(0x380+R.randrange(0x240),0xFE8+R.randrange(24),0x5E0+R.randrange(32),0xFFF0+R.randrange(16) if p(.3) else 0x400)
    c.dl+=[c.r[6]+x for x in range(-8,9,2)]+[c.r[7]+x for x in range(-8,9,2)]; c.note.append('string%02X'%k); return bytes(b)
def segload(c,s32,v86=False):
    b=bytearray(); k=ch('mov','mov','mov','pop','lxs'); s=ch(0,2,2,3,4,5); sel=pick(c,ch('data','data','code',None),c.cpl)
    if k=='mov':
        r=ch(0,1,2,3,5,6,7); c.r[r]=(R.getrandbits(16)<<16)|sel; b+=bytes([0x8E,0xC0|s<<3|r])
    elif k=='pop': c.top=[sel|(R.getrandbits(16)<<16)]; b+={0:b'\x07',2:b'\x17',3:b'\x1F',4:b'\x0F\xA1',5:b'\x0F\xA9'}[s]
    else:
        o=0x3C0; c.d(0x1000+o,R.randrange(0x600)); c.w(0x1000+o+4,sel); c.memseg=True; b+=b'\x36'+{0:b'\xC4',2:b'\x0F\xB2',3:b'\xC5',4:b'\x0F\xB4',5:b'\x0F\xB5'}[s]+(bytes([5|R.randrange(8)<<3])+struct.pack('<I',o) if s32 else bytes([6|R.randrange(8)<<3])+struct.pack('<H',o))
        if not s32: c.w(0x1000+o+2,sel)
    c.note.append('%s %s=%04X'%(k,'ES CS SS DS FS GS'.split()[s],sel))
    x=bytes(b)
    if p(.5): x+=memop(c,s32,True)
    return x
def farxfer(c,s32):
    b=bytearray(); o4=s32
    if p(.2): b.append(0x66); o4=not o4
    sel=pick(c,ch('code','code','cg','cg','cg','tss','tg',None),c.cpl); off=target(); k=ch('call','jmp','callm','jmpm')
    ip=struct.pack('<I',off&0xFFFFFFFF) if o4 else struct.pack('<H',off&0xFFFF)
    if k in('call','jmp'): b+=bytes([0x9A if k=='call' else 0xEA])+ip+struct.pack('<H',sel)
    else:
        c.put(0x13C0,ip+struct.pack('<H',sel)); b+=b'\x36\xFF'+(bytes([5|(24 if k=='callm' else 40)])+struct.pack('<I',0x3C0) if s32 else bytes([6|(24 if k=='callm' else 40)])+struct.pack('<H',0x3C0))
    c.note.append('far %s %04X:%X o%d'%(k,sel,off,32 if o4 else 16)); return bytes(b)
def frame(c,o4,vals): c.topb=b''.join(struct.pack('<I',v&0xFFFFFFFF) if o4 else struct.pack('<H',v&0xFFFF) for v in vals)
def eflags(c): return 2|(0x8D5&R.getrandbits(12))|(0x100 if p(.05) else 0)|(R.getrandbits(1)<<9)|(R.randrange(4)<<12)|(0x4000 if p(.05) else 0)|(0x10000 if p(.3 if DRM else .05) else 0)|(R.getrandbits(1)<<10 if p(.2) else 0)
def farret(c,s32):
    b=bytearray(); o4=s32
    if p(.2): b.append(0x66); o4=not o4
    iret=p(.55); n=0; rpl=ch(c.cpl,c.cpl,3,3,2,1,0); cs=pick(c,'code',rpl); 
    if p(.75): cs=cs&~3|rpl
    r=cs&3; ss=pick(c,'data',r); ss=ss&~3|r if p(.9) else ss; sp=ch(0x200,0x280,0x2F0,0x100+R.randrange(0x200),0x12340200 if p(.2) else 0x300)
    v=[target(),cs|(R.getrandbits(16)<<16 if p(.2) else 0)]
    if iret:
        f=eflags(c)
        if p(.18) and o4:
            f|=0x20000
            if p(.8): v=[0x100,0x1000]
            v+=[f,ch(0x280,0x300),0x1100]+[ch(0x1100,0x1000,0x1108,0x1130) for _ in range(4)]
        else: v+=[f,sp,ss]
        b+=b'\xCF'
    else:
        n=ch(0,0,4,8,0x10); 
        b+=b'\xCB' if not n and p(.8) else b'\xCA'+struct.pack('<H',n)
        frame(c,o4,v+[R.getrandbits(16)]*0); v=v+[]
        pad=[0]*(n//(4 if o4 else 2)); v=v+pad+[sp,ss]
    frame(c,o4,v); c.note.append(('iret' if iret else 'retf %d'%n)+' '+' '.join('%X'%x for x in v)); return bytes(b)
def intn(c,s32):
    k=ch('int','int','int','int','int3','into','icebp' if p(.0) else 'int'); 
    if k=='int': v=R.randrange(32,64) if p(.92) else R.randrange(256); b=bytes([0xCD,v]); c.note.append('int %02X gate %s'%(v,c.idt.get(v))); return b
    c.note.append(k); return {'int3':b'\xCC','into':b'\xCE','icebp':b'\xF1'}[k]
def sysop(c,s32):
    k=ch('lar','lsl','verr','verw','arpl','lldt','ltr','sldt','str','smsw','lmsw','clts','movcr','sgdt','lgdt','hlt','lar','lsl','verr','verw'); b=bytearray()
    if p(.3): b.append(0x66)
    r1,r2=ch(0,1,2,3),ch(5,6,7); sel=pick(c,None,c.cpl); c.r[r2]=sel|(R.getrandbits(16)<<16); m32=bytes([5]) if s32 else bytes([6]); d=struct.pack('<I',0x3C0) if s32 else struct.pack('<H',0x3C0)
    if k in('lar','lsl'): b+=bytes([0x0F,2 if k=='lar' else 3,0xC0|r1<<3|r2])
    elif k in('verr','verw'): b+=bytes([0x0F,0,0xC0|(4 if k=='verr' else 5)<<3|r2])
    elif k=='arpl': b+=bytes([0x63,0xC0|r1<<3|r2])
    elif k=='lldt': 
        if p(.5): c.r[r2]=ch(LDT,LDT|3,0,*([s for s,x in c.wildl if x=='ldt'] or [LDT]))
        b+=bytes([0x0F,0,0xD0|r2])
    elif k=='ltr':
        if p(.6): c.r[r2]=ch(TSS1,TSS2,TSS0,*([s for s,x in c.wildl if x=='tss'] or [TSS1]))
        b+=bytes([0x0F,0,0xD8|r2])
    elif k=='sldt': b+=bytes([0x0F,0,0xC0|r2])
    elif k=='str': b+=bytes([0x0F,0,0xC8|r2])
    elif k=='smsw': b+=bytes([0x0F,1,0xE0|r2]) if not (0x66 in b)!=s32 else b'\x90'
    elif k=='lmsw': c.r[r2]=ch(1,9,0xB,0xD,0xF); b+=bytes([0x0F,1,0xF0|r2])
    elif k=='clts': b+=b'\x0F\x06'
    elif k=='movcr': b+=bytes([0x0F,0x20,0xC0|ch(0,2,3)<<3|r2])
    elif k=='sgdt': b+=b'\x36\x0F\x01'+bytes([m32[0]|ch(0,1)<<3])+d; 
    elif k=='lgdt': c.w(0x13C0,0xFF); c.d(0x13C2,W); b+=b'\x36\x0F\x01'+bytes([m32[0]|2<<3])+d
    elif k=='hlt': b+=b'\xF4' if c.cpl or c.v86 else b'\x90'
    c.note.append('%s %04X'%(k,sel)); return bytes(b)
SAFE=[*range(0x02,0x10),*range(0x84,0x90),*range(0xA8,0xB2),*range(0xB4,0xC0)]             # no device of the Bochs PC reacts badly to these
def ioop(c,s32):
    b=bytearray(); 
    if p(.3): b.append(0x66)
    port=ch(*SAFE,*SAFE,*range(0xB6,0xC0),0x100); c.r[2]=port|(R.getrandbits(16)<<16)
    k=ch(0xEE,0xEF,0xE6,0xE7,0x6E,0x6F,0xFA,0xFB,0x9D,0x9C,0xEE,0xEF,*([0xEC,0xED,0xE4,0xE5,0x6C,0x6D] if port>=0xA8 else [])); 
    for i in range(24): c.b[0x468+i]=ch(0,0,0,0xFF,R.getrandbits(8))
    if p(.3): c.d(0x464,ch(0x68,0x70,0x78,0x7F,0x80,0x66,0x20,0)<<16)
    if k in(0x6C,0x6D,0x6E,0x6F) and p(.4): b.append(0xF3); 
    c.r[1]=ch(0,1,3); c.r[6]=0x380+R.randrange(0x200); c.r[7]=0x380+R.randrange(0x200)
    b.append(k); 
    if k in(0xE4,0xE5,0xE6,0xE7): b.append(port&0xFF if port!=0x100 else 0xB6)
    if k==0x9D: c.top=[eflags(c)|(0x20000 if p(.2) else 0)]
    c.note.append('io %02X port %X'%(k,port)); return bytes(b)
def dbgop(c,s32):                                                     # MOV to and from DRn; anything after MOV SS
    k=ch('rd','rd','wr','wr','ss','ss'); n=ch(0,1,2,3) if k=='rd' else ch(0,1,2,3,6,7)
    if k=='ss': c.note.append('mov ss, x'); return b'\x16\x17'+ch(lambda c,s:memop(c,s,True),stackop,stackop,dbgop)(c,s32)
    r=ch(0,1,2,3,5,6,7); c.r[r]=R.getrandbits(32)&(0xFFFF0FFF if n<6 else 0xE00F if n==6 else 0xCCCC03FF); c.note.append('%s dr%d'%(k,n))
    return bytes([0x0F,0x21 if k=='rd' else 0x23,0xC0|n<<3|r])+(b'' if p(.5) else memop(c,s32,True))
def breakpoints(c):
    b=0x10000 if c.v86 else CODE; d=0x11000 if c.v86 else P1; sp=c.r[4]&0xFFFF; dr7=R.getrandbits(2)<<8|(0x2000 if p(.08 if c.fam!='dbg' else .3) else 0)
    def sb(x):                                                       # base of a segment of the case
        if c.v86: return x*16
        o=(0x100 if x&4 else 0)+(x&0xF8); q=bytes(c.b.get(o+i,TM[o+i]) for i in range(8)); return q[2]|q[3]<<8|q[4]<<16|q[7]<<24
    for i in range(4):
        if p(.35): t=0; l=0; a=b+(ch(c.eip,c.eip,c.eip+len(c.code),c.eip+R.randrange(len(c.code)+3),0x100,0x100,0x120,0x140,0x104) & 0x1FF)
        else:
            t=ch(1,1,3,3,3); l=ch(0,1,3,3); k=R.random()
            if k<.35: a=d+sp+R.randrange(-24,12)
            elif k<.55: a=d+ch(*STK)-4*R.randrange(1,11)+R.randrange(4)*ch(0,1)
            elif k<.9 and c.dl: a=(sb(ch(*c.segs,c.ss)) if p(.5) else d)+(ch(*c.dl)&0xFFFF)+ch(0,0,0,1,2,3,-1,-2)
            elif k<.95: a=d+0x3C0+R.randrange(8)
            else: a=ch(W+0x40,W+0x100,W+0x400,W+0x480)+R.randrange(0x60)   # not the IDT and the system part of the GDT: #DB would never end
        c.dr[i]=a&0xFFFFFFFF; dr7|=(t|l<<2)<<(16+4*i)|ch(1,2,2,3,2,0)<<2*i
    c.dr[4]=dr7
FAM=dict(dbg=dbgop,mem=memop,stack=stackop,string=stringop,seg=segload,far=farxfer,ret=farret,int=intn,sys=sysop,io=ioop)
WGT=dict(**(dict(dbg=10) if DRM else {}),mem=12,stack=12,string=9,seg=12,far=17,ret=15,int=12,sys=8,io=7)
def case():
    c=Case(); c.wildl=[]; c.top=None; c.topb=None; c.memseg=False; c.idt={}
    f=R.choice(fams) if fams else R.choices(list(WGT),list(WGT.values()))[0]
    c.v86=p(.14); c.cpl=3 if c.v86 else ch(0,0,1,2,3,3,3); cpl=c.cpl
    kinds=[]
    for i in range(24): 
        s=0xC0+8*i if i<8 else 4|(i-8)*8; q,k=wild(c); c.put(s&~7 if i<8 else 0x100+(i-8)*8,q); kinds.append((s,k)); c.wildl=kinds[:]
    for v in range(32,64):
        if p(.75): t=ch(14,15,14,15,6,7,5); q=gate(pick(c,'code') if t!=5 else ch(TSS1,TSS1,TSS2,pick(c,None)),target(),t,ch(0,1,2,3,3,3),0 if p(.05) else 1); 
        else: q,t=wild(c)
        c.put(0x200+v*8,q); c.idt[v]=q.hex()
    for i in range(16): c.d(0x3000+4*i,W+0x1000*ch(1,1,1,1,0,2)|(1 if p(.88) else 0)|(2 if p(.75) else 0)|(4 if p(.8) else 0)|(0x20 if p(.4) else 0)|(0x40 if p(.4) else 0))
    # TSS1 and TSS2 variations
    r=ch(0,1,2,3,3); sets=lambda k,r:pick(c,k,r)&~3|r if p(.85) else pick(c,k,r)
    if p(.8):
        cs=C32(r); ss=D32(r)
        if p(.25): cs=sets('code',r)
        if p(.2): ss=sets('data',r)
        c.d(0x480+0x4C,cs); c.d(0x480+0x50,ss)
        for o in (0x48,0x54,0x58,0x5C): c.d(0x480+o,ch(0,D32(3),sets('data',r)))
        c.d(0x480+0x24,eflags(c)|(0x20000 if p(.04) else 0)); c.d(0x480+0x20,target()); c.d(0x480,ch(0,TSS0,TSS2,0x123))
        if p(.06): c.d(0x480+0x64,0x680001)
        if p(.12): c.d(0x480+0x60,pick(c,None))
        cs=C16(r); ss=D16(r)
        if p(.25): cs=sets('code',r)
        if p(.2): ss=sets('data',r)
        c.w(0x180+36,cs); c.w(0x180+38,ss); c.w(0x180+40,ch(0,D16(3),sets('data',r))); c.w(0x180+34,ch(0,D16(3),sets('data',r))); c.w(0x180+16,eflags(c)); c.w(0x180+14,target())
    if p(.10):                                                       # inner stacks of TSS0
        x=ch(0,1,2,0); c.d(0x400+8+8*x,pick(c,'data',x)); 
        if p(.5): c.d(0x400+4+8*x,ch(0,4,8,0x20,0x602,0x600,0xFFFFFFFC))
    if p(.04): c.d(0x400,ch(TSS1,TSS2,TSS0,pick(c,None)))
    fl=eflags(c); s32=p(.6)
    if fl&0x4000: c.d(0x400,ch(TSS1,TSS1,TSS2,TSS0,pick(c,None)))
    if c.v86:
        s32=False; cs=0x1000; ss=ch(0x1100,0x1100,0x1108,0x1200); eip=R.randrange(0x20,0x90); segs=[ch(0x1100,0x1000,0x1108,0x1130,0x1200,0x1140 if p(.2) else 0x1100) for _ in range(4)]; fl|=0x20000; esp=ch(0x300,0x2F0+R.randrange(16),0x280,2,0x600)
    else:
        cs=C32(cpl) if s32 else C16(cpl); ss=ch(D32(cpl),D32(cpl),D16(cpl)); eip=R.randrange(0x20,0x90); esp=STK[cpl]-ch(0x20,0x30,0x40,0x40,0x22,0x31)
        if p(.12): esp=ch(0x5F8+R.randrange(16),R.randrange(12),0x5FE,0xFFFE0000|0x2C0)
        segs=[]
        for _ in range(4):
            x=R.random(); good=c.good()
            segs.append(D32(3) if x<.4 else ch(D32(cpl),D16(cpl)) if x<.6 else 0 if x<.66 else ch(*good)&~3|cpl if good and x<.99 else D32(3))
    c.r[4]=esp
    code=b''
    try: code=FAM[f](c,s32) if f not in('mem',) else memop(c,s32,True)
    except struct.error: code=b'\x90'
    if p(.15): code+=ch(memop(c,s32,True),stackop(c,s32))
    if p(.03): code=b'\xFB'+code
    if p(.04) and not c.v86: eip=0x200-R.randrange(1,len(code)+2)                    # run into the CS limit
    c.put(0x2000+eip,code[:0x200-eip])
    esp=c.r[4]                                                         # memop never picks esp
    spl=(esp if ss in(D32(cpl),) and not c.v86 else esp&0xFFFF)
    data=c.topb if c.topb is not None else b''.join(struct.pack('<I',x) for x in (c.top or []))
    sb=0x1000 if not c.v86 else (ss-0x1100)*16+0x1000
    if spl+len(data)<=0x600 and sb+spl+len(data)<0x1700: c.put(sb+spl,data)
    if p(.03): c.cr0|=ch(8,2,4,10)
    c.fam=f; c.eip,c.cs,c.ss,c.fl,c.segs,c.code,c.s32=eip,cs,ss,fl,segs,code,s32
    if DRM: breakpoints(c)
    return c
def pack(c):
    d={}
    for o,x in c.b.items():
        if o>=0x4000 or o<0: continue
        d.setdefault(o&~3,{})[o&3]=x
    out=b''; n=0
    for o in sorted(d):
        v=bytearray(TM[o:o+4]); 
        for k,x in d[o].items(): v[k]=x
        if bytes(v)!=bytes(TM[o:o+4]): out+=struct.pack('<H',o)+bytes(v); n+=1
    e,ds,fs,gs=c.segs
    st=struct.pack('<8I',*[c.r[i]&0xFFFFFFFF for i in (0,1,2,3,5,6,7,0)])+struct.pack('<IHHIIHHHH',c.eip,c.cs,e,c.fl,c.r[4]&0xFFFFFFFF,c.ss,ds,fs,gs)+struct.pack('<IHH',c.cr0,c.ldt,c.tr)+struct.pack('<5I',*c.dr)
    assert len(st)==84; return struct.pack('<H',n)+out+st
def asm(n,cb,rs):
    subprocess.check_call(['nasm','-w-all','-f','bin','-DNCASE=%d'%n,'-DCASEBYTES=%d'%cb,'-DROMSIZE=%d'%rs,here+'/harness.asm','-o',out+'.h']); h=open(out+'.h','rb').read(); os.remove(out+'.h'); return h
h=asm(1,64,1<<19); stubs,dft=struct.unpack('<II',h[0x10008:0x10010]); TM=template(stubs,dft)
cs=[case() for _ in range(N)]; body=b''.join(pack(c) for c in cs)
rs=1<<17
while rs<len(body)+0x10000: rs<<=1
h=asm(N,len(body),rs); last=bytearray(h[:0x10000]); last[0x4000:0x8000]=TM
rom=body+b'\0'*(rs-0x10000-len(body))+bytes(last); open(out,'wb').write(rom)
json.dump([dict(fam=c.fam,cpl=c.cpl,v86=c.v86,cs='%04X'%c.cs,eip='%X'%c.eip,ss='%04X'%c.ss,esp='%X'%c.r[4],fl='%05X'%c.fl,segs=['%04X'%x for x in c.segs],code=c.code.hex(),note=c.note,cr0='%X'%c.cr0,s32=c.s32,dr=['%X'%x for x in c.dr]) for c in cs],open(out+'.json','w'))
print(N,'cases,',len(body),'bytes, rom',rs)
