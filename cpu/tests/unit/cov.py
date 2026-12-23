#!/usr/bin/env python3
"""cov.py <folder with drom.hex, usym.json> -- <old .cov files> -- <new .cov files>: how many instruction forms the tests have executed, and in which circumstances.
A form is an opcode, the /reg field where it belongs to the opcode, and memory or register operand. The forms that exist come from the decode table of the core."""
import sys,struct,collections,json
a=sys.argv; k=a.index('--'); k2=a.index('--',k+1); B=a[1]; OLD,NEW=a[k+1:k2],a[k2+1:]
D=[int(x,16) for x in open(B+'/drom.hex').read().split()]
GRP=lambda op:0x80<=op<=0x83 or op in(0x8F,0xC0,0xC1,0xC6,0xC7,0xD0,0xD1,0xD2,0xD3,0xF6,0xF7,0xFE,0xFF,0x100,0x101,0x1BA) or 0xD8<=op<=0xDF
sym=json.load(open(B+'/usym.json')); UD={v for n,v in (sym.items() if isinstance(sym,dict) else sym) if n in('ud','UD','undef')} if not isinstance(sym,dict) or 'ud' in sym else set()
W=[int(x,16) for x in open(B+'/urom.hex').read().split()]
udnx=None
def ent(op,reg,mem):
    e=D[op]
    if not e>>10&1: return (e&0x3FF,None) if not mem and not reg else None
    if e>>26&1 and mem: return None                                  # register field only (MOV CR)
    g=e>>14&15|(e>>28&1)<<4
    if g: e=D[0x200|g<<3|reg]
    elif reg and GRP(op): pass
    return e&0x3FF,mem
UNDEF=ent(0x10B,0,0)[0]                                              # 0F 0B is undefined on a 386
def isud(op,reg,mem):
    x=ent(op,reg,mem)
    if x is None: return True
    if op in(0x26,0x2E,0x36,0x3E,0x64,0x65,0x66,0x67,0xF0,0xF2,0xF3,0x0F): return True
    if x[0]==UNDEF: return True
    e=x[0]<<1|mem; return W[e]&0x7FF==W[UNDEF<<1]&0x7FF and W[e]>>11==W[UNDEF<<1]>>11
UNI={(op,r,m) for op in range(512) for r in (range(8) if GRP(op) and D[op]>>10&1 else (0,)) for m in (0,1) if not isud(op,r,m) and not 0xD8<=op<=0xDF}
UW=[]
def read(fs):
    n=collections.Counter(); fl=collections.Counter(); uw=set()
    for f in fs:
        b=open(f,'rb').read(); i=0
        while True:
            x,c=struct.unpack_from('<II',b,i); i+=8
            if x==0xFFFFFFFF: break
            n[x]+=c
        for e,v in enumerate(struct.unpack('<8192I',b[i:i+32768])):
            if v: fl[e]|=v
        if len(b)>=i+32768+8192: uw|={k for k,v in enumerate(struct.unpack('<2048I',b[i+32768:i+40960])) if v}
    UW.append(uw); return n,fl
def table(fs):
    n,fl=read(fs); S=collections.defaultdict(set); tot=0
    for x,c in n.items():
        e=x&0x1FFF; u=(e>>4,e>>1&7,e&1); p66,p67,rep,lk,seg,csd,md,ssb=x>>13&1,x>>14&1,x>>15&3,x>>17&1,x>>18&1,x>>19&1,x>>20&3,x>>22&1
        if u not in UNI: continue
        tot+=c; S['any'].add(u)
        S[('real','pm16' if not csd else 'pm32','v86')[md] if md<3 else '?'].add(u)
        if md==1: S['pm%d %s'%(32 if csd else 16,'66' if p66 else '-')].add(u); 
        if p67: S['67'].add(u)
        if p67 and csd and md==1: S['67 in 32'].add(u)
        if p67 and not csd and md==1: S['67 in 16'].add(u)
        if seg: S['seg'].add(u)
        if lk: S['lock'].add(u)
        S['ssB%d'%ssb].add(u)
        S['combos'].add(x&0x7FFFFF&~(7<<16)&~(1<<18))
    for e,v in fl.items():
        u=(e>>4,e>>1&7,e&1)
        if u in UNI:
            for b,t in ((0,'eip hi'),(1,'esp hi'),(2,'insn crosses page'),(3,'cpl3'),(4,'paging'),(5,'tf'),(8,'data crosses dword'),(9,'data crosses page'),(10,'ea hi'),(11,'pf'),(12,'gp'),(13,'irq'),(15,'stack hi')):
                if v>>b&1: S[t].add(u)
    return S,tot
if __name__=='__main__':
    o,to=table(OLD); w,tw=table(NEW); mem={u for u in UNI if u[2]}
    print('forms that exist: %d, %d of them with a memory operand by ModRM; instructions executed %d / %d'%(len(UNI),len(mem),to,tw))
    for t in ('any','real','v86','pm16','pm16 -','pm16 66','pm32','pm32 -','pm32 66','67 in 16','67 in 32','seg','lock','ssB0','ssB1','cpl3','paging','eip hi','esp hi','ea hi','stack hi','insn crosses page','data crosses dword','data crosses page','pf','gp','tf','irq','combos'):
        print('%-20s %6d %6d'%(t,len(o[t]),len(w[t])))
    if UW[1]: print('microcode words that the new tests run: %d; not run: %s'%(len(UW[1]),' '.join('%03X'%i for i,v in enumerate(W) if v and i not in UW[1])))
    miss=sorted(UNI-w['pm32'])
    print('forms the new tests never run in 32-bit code: '+' '.join('%s%02X%s%s'%('0F' if u[0]>255 else '',u[0]&255,'/%d'%u[1] if GRP(u[0]) else '','m' if u[2] else '') for u in miss))
    miss=sorted(UNI-o['eip hi']); print('forms the old tests never ran above 64 KB: %d'%len(miss)); print(' '.join('%s%02X%s%s'%('0F' if u[0]>255 else '',u[0]&255,'/%d'%u[1] if GRP(u[0]) else '','m' if u[2] else '') for u in miss)[:1500])
