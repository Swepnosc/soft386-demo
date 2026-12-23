#!/usr/bin/env python3
"""ucmp.py <rom.json> <bochs output> <t386 output> [-v n] [-c case] [-f name] [-g: group]: compare the records of the unit cases"""
import sys,json,struct,collections
a=sys.argv; opt=lambda k,d=None:a[a.index(k)+1] if k in a else d
J=json.load(open(a[1]))['cases']; TS=0x800
def recs(path):
    b=open(path,'rb').read(); i=b.find(b'\x55\xAA\xC5\xB0'); b=b[i+4:] if 0<=i<4000 else b; u=memoryview(b[:len(b)&~3]).cast('I'); q=0; r=[]
    while q+6<len(u) and len(r)<len(J):
        h=tuple(u[q:q+6]); 
        if h[0]!=len(r): break
        q+=6; d={}
        while u[q]!=0xFFFFFFFF: d[u[q]]=u[q+1]; q+=2
        q+=1; r.append((h,d))
    return r
RG={0x20:'eip',0x24:'efl',0x28:'eax',0x2C:'ecx',0x30:'edx',0x34:'ebx',0x38:'esp',0x3C:'ebp',0x40:'esi',0x44:'edi',0x48:'es',0x4C:'cs',0x50:'ss',0x54:'ds',0x58:'fs',0x5C:'gs',0x60:'ldt'}
def where(o):
    if TS<=o<TS+0x68: return RG.get(o-TS,'tss+%02X'%(o-TS))
    if o<0x200: return 'gdt[%X]+%d'%(o&~7,o&7)
    if 0x400<=o<0x800: return 'idt'
    if 0x1000<=o<0x2000: return 'pte[%X]'%((o-0x1000)>>2)
    if 0x2000<=o<0x3000: return 'pt0[%X]'%((o-0x2000)>>2)
    if 0x10000<=o<0x20000: return 'data+%04X'%(o-0x10000)
    if o>=0x20000: return 'code+%04X'%(o-0x20000)
    return '%X'%o
HN=['num','vec','err','cr2','cr0','dr6']
def diff(j,b,m):
    d=[]
    for i in range(1,6):
        x,y=b[0][i],m[0][i]
        if i==4: x&=~0x10; y&=~0x10
        if i==5: x&=0xE00F; y&=0xE00F
        if x!=y: d.append((HN[i],x,y))
    for o in sorted(set(b[1])|set(m[1])):
        x,y=b[1].get(o,0 if TS<=o<TS+0x60 else -1),m[1].get(o,0 if TS<=o<TS+0x60 else -1)
        if o==TS+0x24: x&=~j['und']; y&=~j['und']
        if x!=y: d.append((where(o),x,y))
    return d
from uknown import known
def main():
    B,M=recs(a[2]),recs(a[3]); n=min(len(B),len(M),len(J)); bad=0; kn=collections.Counter(); grp=collections.defaultdict(list); shown=0; nv=int(opt('-v',10)); one=opt('-c'); ff=opt('-f')
    for i in range(n):
        j=J[i]
        if one is not None and i!=int(one): continue
        if ff and ff not in j['name']: continue
        d=diff(j,B[i],M[i]); 
        if one is None: d=known(j,B[i],M[i],d,kn)
        if d: bad+=1; grp[(j['name'],j['mod'],'vec %d/%d'%(B[i][0][1],M[i][0][1]) if B[i][0][1]!=M[i][0][1] else ' '.join(sorted({x[0].split('+')[0] for x in d})))].append(i)
        if one is not None or d and shown<nv and '-g' not in a:
            shown+=1; v=j['r']
            print('#%d %-14s %s 66:%d 67:%d ssB:%d mem:%d %s cpl%d code %s eip %08X fl %05X und %X memop %s'%(i,j['name'],j['mode'],j['p66'],j['p67'],j['b'],j['mem'],j['mod'],j['cpl'],j['code'],j['eip'],j['fl'],j['und'],j['memop']))
            print('    before '+' '.join('%s %08X'%(q,x) for q,x in zip('eax ecx edx ebx esp ebp esi edi'.split(),v))+' '+' '.join('%s:%s%d/%X'%(s,*g) for s,g in j['segs'].items()))
            for q,r in (('bochs',B[i]),('t386',M[i])): print('    %-6s vec %d err %X cr2 %08X '%(q,r[0][1],r[0][2],r[0][3])+' '.join('%s %08X'%(RG[o],r[1].get(TS+o,0)) for o in sorted(RG) if o<0x48)); 
            print('    '+', '.join('%s %X/%X'%x for x in d[:12]))
    if '-g' in a:
        for k,v in sorted(grp.items(),key=lambda x:-len(x[1])): print('%4d %s  e.g. %s'%(len(v),' | '.join(k),v[:3]))
    vec=collections.Counter(r[0][1] for r in B[:n])
    print('%d cases, %d differ%s; vectors %s'%(n,bad,'' if n==len(J) else ', %d WANTED, bochs %d t386 %d'%(len(J),len(B),len(M)),' '.join('%d:%d'%x for x in sorted(vec.items()))))
    for x,c in kn.items(): print('  known: %s: %d'%(x,c))
    sys.exit(bad!=0 or n!=len(J))
main()
