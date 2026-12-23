#!/usr/bin/env python3
# cmp.py <rom.json> <bochs output> <t386 output> [-v n] [-f family] [-c case]: compare the records of the two runs
import sys,json,struct,collections,re
a=sys.argv; J=json.load(open(a[1])); B=open(a[2],'rb').read(); M=open(a[3],'rb').read()
opt=lambda k,d=None:a[a.index(k)+1] if k in a else d
nv=int(opt('-v',5)); ff=opt('-f'); one=opt('-c'); kk=opt('-k')
i=B.find(b'\x55\xAA\xC5\xB0'); assert i>=0,'no start mark'; B=B[i+4:]
RN=['num','ds','eax','vec','hfl','esp','ss','ebx','ecx','edx','esi','edi','ebp','es','fs','gs','cr2','cr0','tr','ldtr','cr3','dr6','dr7']
GR='eax ecx edx ebx esp ebp esi edi'.split()
RG=[(0,0x700),(0x1000,0x600),(0x2000,0x200),(0x3000,0x40)]; L=0x5C+sum(x[1] for x in RG)
def where(o):
    if o<0x100: return 'GDT[%02X]+%d'%(o&~7,o&7)
    if o<0x180: return 'LDT[%02X]+%d'%(o-0x100&~7|4,o&7)
    if o<0x200: return 'TSS2+%02X'%(o-0x180)
    if o<0x400: return 'IDT[%02X]+%d'%((o-0x200)>>3,o&7)
    if o<0x480: return 'TSS0+%02X'%(o-0x400)
    if o<0x500: return 'TSS1+%02X'%(o-0x480)
    if o<0x700: return 'DFT+%02X'%(o-0x500)
    if o<0x3000: return ('stk+%03X' if o<0x2000 else 'code+%03X')%(o&0xFFF)
    return 'PTE%d'%((o-0x3000)>>2)
def mem(r,o): return struct.unpack_from('<I',r,o)[0]
def recs(X): 
    for k in range(len(X)//L): yield X[k*L:k*L+L]
def diff(b,m,j):
    d=[]
    for k,n in enumerate(RN):
        x,y=struct.unpack_from('<I',b,4*k)[0],struct.unpack_from('<I',m,4*k)[0]
        if n=='cr0': x&=~16; y&=~16                                    # ET
        if n=='dr6': x&=0xE00F; y&=0xE00F
        if n=='dr7': x&=0xFFFF23FF; y&=0xFFFF23FF
        if x!=y: d.append((n,x,y))
    p=0x5C
    for o,l in RG:
        if b[p:p+l]!=m[p:p+l]:
            for q in range(0,l,4):
                x,y=mem(b,p+q),mem(m,p+q)
                if o==0 and q<0x180 and q&4 and x^y==0x100 and struct.unpack_from('<I',b,12)[0] not in(3,1): ab[0]+=1; continue   # accessed bit set before a later check of the same instruction failed
                if o==0x3000 and y==x|0x20: pf[0]+=1; continue                                   # page touched by prefetch only
                if x!=y and y==struct.unpack_from('<I',T,o+q)[0] and o==0x1000 and struct.unpack_from('<I',b,12)[0] not in(3,1): res[0]+=1; continue
                if x!=y: d.append((where(o+q),x,y))
        p+=l
    if j['fam']=='sys' and (k:=re.match('(?:66)?0f(?:01e|20c)([0-7])',j['code'])): d=[z for z in d if z[0]!=GR[int(k[1])] or z[1]^z[2]!=16]   # ET, only in the register that SMSW or MOV r,CR0 writes
    dbgd(b,m,j,PJ[0],d); PJ[0]=j
    if any(z[0] in GR for z in d): popa(b,m,j,d)
    k=[z for z in d if esphi(b,m,*z)]; eh[0]+=len(k)
    return [z for z in d if z not in k]
PJ=[J[0]]; kd=collections.Counter(); ab=[0]; pf=[0]; res=[0]; eh=[0]; T=open(a[1][:-5],'rb').read()[-0x10000+0x4000:-0x8000]
def big(r,sel):                                                        # B bit of a stack segment
    if sel&0xFFFC==0 or sel&0xFFF8>=(0x80 if sel&4 else 0x100): return 1
    return wm(r,(0x100 if sel&4 else 0)+(sel&0xFFF8)+4)>>22&1
def esphi(b,m,n,x,y):                                               # upper half of ESP with a 16-bit stack: not defined
    if (x^y)&0xFFFF: return False
    if n.startswith('stk+') and x>>16==0 and y>>16==0x10 and not big(b,int(j['ss'],16)): return True
    ss=struct.unpack_from('<I',b,24)[0]; e=struct.unpack_from('<I',b,20)[0]; v=struct.unpack_from('<I',b,12)[0]
    if n=='ebp' and x>>16==0x10 and y>>16==0: return True
    if n=='esp': return not big(b,ss)
    if n.startswith('stk+'):
        f=0x1000+(e&0xFFFF)+(4 if v in(8,10,11,12,13,14) else 0)
        if int(n[4:],16)|0x1000==f+12&~3: return (wm(b,f+8) or 0)&0x20000 or not big(b,(wm(b,f+16) or 0)&0xFFFF)
    if n in('TSS0+38','TSS1+38'): return True
    return False
def wm(r,o):
    p=0x5C
    for a_,l in RG:
        if a_<=o<a_+l: return mem(r,p+o-a_)
        p+=l
def w4(r,o):                                                           # a dword of the dump at any address
    a_=wm(r,o&~3); b_=wm(r,(o&~3)+4) if o&3 else 0
    return None if a_ is None or b_ is None else ((b_<<32|a_)>>8*(o&3))&0xFFFFFFFF
def popa(b,m,j,d):                                                    # POPA cut by a fault. The core writes each register when it is read, as a 386EX does; Bochs writes them after the last read
    c=bytes.fromhex(j['code']); k=0                                    # taken only when the registers are, in the order of the reads, the stack's up to one place and Bochs's from there on
    while c[k] in(0x66,0x67): k+=1
    if c[k]!=0x61 or mem(b,12)!=mem(m,12) or mem(b,12) not in(12,14) and not (mem(b,12)==1 and w4(b,0x1000+(mem(b,20)&0xFFFF)+4)==8): return   # or a #DB in the handler of that fault
    z=4 if (0x66 in c[:k])!=j['s32'] else 2; ss=int(j['ss'],16); sp=int(j['esp'],16); g=not j['v86'] and big(b,ss); o=(0x100 if ss&4 else 0)+(ss&0xFFF8)
    base=ss*16-0x10000 if j['v86'] else (wm(b,o) or 0)>>16|((wm(b,o+4) or 0)&255)<<16|(wm(b,o+4) or 0)&0xFF000000; base-=0 if j['v86'] else 0x200000
    od=['edi','esi','ebp',None,'ebx','edx','ecx']; X,Y=({n:mem(r,4*RN.index(n)) for n in od if n} for r in (b,m)); N={}
    for i,n in enumerate(od):
        if n:
            q=base+(sp+i*z&(0xFFFFFFFF if g else 0xFFFF)); v=[wm(b,q+t&~3) for t in range(z)]
            N[n]=None if None in v else sum((v[t]>>8*(q+t&3)&255)<<8*t for t in range(z))|(X[n]&0xFFFF0000 if z==2 else 0)
    for n in range(1,8):
        if all(Y[r]==(N[r] if i<n else X[r]) for i,r in enumerate(od) if r):
            for q in [q for q in d if q[0] in od]: d.remove(q)
            kd['POPA cut by a fault: what was read before it is in the registers, as on a 386EX, bochs writes them at the end']+=1; return
def off(j): e=int(j['dr'][4],16); return sum(1<<i for i in range(4) if not e>>2*i&3)
def dbgd(b,m,j,pj,d):                                                  # differences of DR6 and RF that are understood
    if mem(b,12) not in(1,8): return
    sp=mem(b,20)&0xFFFF; nest=mem(b,24)==0x10 or 8 in (w4(b,0x1000+sp+4*i) for i in (0,1,2)); mdr=j['code'][:4] in('0f21','0f23') and int(j['dr'][4],16)&0x2000
    for z in [z for z in d if z[0]=='dr6']:
        x,y=z[1:]; d.remove(z)
        if x&~y&15&off(pj): x&=~(x&~y&15&off(pj)); kd['bochs keeps the match of a breakpoint that is off for the next event']+=1
        if (x^y)&15&off(j): y^=(x^y)&15&off(j); kd['match of a breakpoint that is off']+=1
        if any('wr dr6' in x for x in j['note']) and y&~x: y=x; kd['#DB adds to what the case has written to DR6, bochs replaces it']+=1
        if nest and y&~x&15: y&=~(y&~x&15); kd['second #DB inside the handler: the 386 keeps the old bits, bochs does not']+=1
        if mdr and (x^y)&0x2000 and y&0x2000: y^=0x2000; kd['BD together with a code breakpoint, bochs reports them one after the other']+=1
        if mdr and x&~y==0x4000: y|=0x4000; kd['bochs reports BS with BD before the first instruction has run']+=1
        if x!=y: d.append(('dr6',x,y))
    if int(j['fl'],16)&0x10000 and (mdr or any(x in j['code'][:6] for x in('f2','f3'))):
        for z in [z for z in d if z[0].startswith('stk+') and z[1]^z[2] in(0x10000,0x1000000,1,0x100)]: d.remove(z); kd['RF stays set until the instruction has finished']+=1
    if nest:
        for z in [z for z in d if z[0][:3] in('GDT','LDT') and z[1]^z[2]==0x100]: d.remove(z); ab[0]+=1
        for z in [z for z in d if z[0].startswith('stk+') and z[1]>>16==0x10 and z[2]>>16==0 and z[1]&0xFFFF==z[2]]: d.remove(z); eh[0]+=1
        for z in [z for z in d if z[0].startswith('stk+') and z[2]==struct.unpack_from('<I',T,0x1000+int(z[0][4:],16))[0]]: d.remove(z); res[0]+=1
def own(b,j):
    e=int(j['eip'],16); c=(bytes.fromhex(j['code'])+b'\xCC'*16)[:0x200-e]; p=0x5C+0x700+0x600+e; return b[p:p+len(c)]!=c
def lk(j,m):                                                            # the faulting instruction, by the EIP that was saved, starts with LOCK
    o=((w4(m,0x1000+mem(m,4*RN.index('esp'))) or 0)-int(j['eip'],16)&0xFFFF)*2; return 'f0' in (j['code'][:2],j['code'][2:4],j['code'][o:o+2])
tot=bad=0; kn=collections.Counter(); FC=(10,11,12,13); fam=collections.Counter(); famn=collections.Counter(); shown=0; vec=collections.Counter()
for k,(b,m) in enumerate(zip(recs(B),recs(M))):
    if k>=len(J): break
    j=J[k]; d=diff(b,m,j); tot+=1; famn[j['fam']]+=1; v=mem(b,12); vec[v]+=1
    if d and one is None:                                            # classes of difference that are understood
        vb,vm_=mem(b,12),mem(m,12); t=(mem(b,0x48)&~3); same=t==(mem(m,0x48)&~3)
        if vb in FC and vm_ in FC and same and t!=0x18: kn['task switch with several bad selectors, another one is reported first']+=1; continue
        if (vb,vm_)==(11,12) and any(x.startswith('iret') for x in j['note']): kn['IRET with a stack segment that is not present: #NP (bochs, 386 manual) or #SS']+=1; continue
        if (vb,vm_)==(12,13) and j['fam']=='stack' and any(x.startswith('call') for x in j['note']): kn['near CALL without room on the stack and to an EIP beyond the limit: #SS or #GP first']+=1; continue
        if j['fam']=='string' and j['code'][:2] in('f2','f3') and any(x[0].startswith('code') for x in d): kn['REP that overwrites its own instruction: bochs decodes it again']+=1; continue
        if vb==vm_==1 and t==0x30 and same and mem(m,4*RN.index('dr6'))&0x8000: kn['TSS with the T bit and EIP beyond the limit: #GP or #DB first']+=1; continue
        if vb==vm_==13 and j['v86'] and any(x.startswith('iret') for x in j['note']) and '66' in j['code'][:4]: kn['IRETD in V86 mode to an EIP above FFFFh: #GP after or before the return']+=1; continue
        if all(z[0]=='GDT[%02X]+4'%(mem(b,24)&~7) for z in d): kn['stack of the handler lies over its own descriptor: accessed bit written before or after the pushes']+=1; continue
        if own(b,j): kn['code overwritten just ahead of EIP, without a jump: the prefetch queue still holds the old bytes']+=1; continue
        if vb==vm_==1 and {w4(b,0x1000+(mem(b,20)&0xFFFF))&~15,w4(m,0x1000+(mem(m,20)&0xFFFF))&~15}<={0x100240,0x100250,0x100260,0x100270}: kn['the same, seen from a second #DB in the handler']+=1; continue
        if (vb,vm_)==(12,13) and j['fam'] in('int','far'): kn['gate to the same level, no room on the stack and EIP beyond the limit: #SS or #GP first']+=1; continue
        if (vb,vm_)==(13,1) and t==0x30: kn['TSS with the T bit and EIP beyond the limit: #GP or #DB first']+=1; continue
        if vb==13 and vm_==6 and lk(j,m): kn['LOCK on a wrong opcode at the CS limit: #GP or #UD first']+=1; continue
        if (vb,vm_)==(10,13) and j['fam'] in('int','far'): kn['gate to an inner level, bad stack in the TSS and EIP beyond the limit: #TS or #GP first']+=1; continue
    if not d and str(k)!=one: continue
    if d: bad+=1; fam[j['fam']]+=1
    if (one is None and shown<nv and (ff is None or ff==j['fam']) and (kk is None or kk in ' '.join(x[0] for x in d))) or str(k)==one:
        shown+=1
        print('#%d %s cpl%d%s %s:%s ss:esp %s:%s fl %s cr0 %s segs %s\n   code %s  %s'%(k,j['fam'],j['cpl'],' v86' if j['v86'] else '',j['cs'],j['eip'],j['ss'],j['esp'],j['fl'],j['cr0'],' '.join(j['segs']),j['code'],'; '.join(j['note'])+('' if j['dr'][4]=='0' else '  dr '+' '.join(j['dr']))))
        for n,r in (('bochs',b),('t386',m)):
            g=lambda q:mem(r,4*RN.index(q)); s='   %-5s vec %02X ss:esp %04X:%08X cr2 %08X tr %04X dr6 %04X'%(n,g('vec'),g('ss'),g('esp'),g('cr2'),g('tr'),g('dr6')&0xE00F)
            e=g('esp'); 
            if g('ss')!=0 and e+28<0x600 and g('vec')!=8: s+=' stack '+' '.join('%08X'%x for x in [wm(r,0x1000+(e&~3)+4*i) or 0 for i in range(7)])
            print(s)
        print('   '+', '.join('%s %X/%X'%x for x in d[:14])+(' ... %d'%len(d) if len(d)>14 else ''))
print('%d cases, %d differ; by family %s'%(tot,bad,' '.join('%s %d/%d'%(f,fam[f],famn[f]) for f in famn))); print('ignored: accessed bit set although the instruction faulted later %d, stack written by bochs only before a fault %d, upper ESP of a 16-bit stack %d, page accessed bit set by prefetch %d'%(ab[0],res[0],eh[0],pf[0])); print('vectors',' '.join('%X:%d'%x for x in sorted(vec.items())))
for x,n in kd.items(): print('  debug: %s: %d'%(x,n))
for x,n in kn.items(): print('  known: %s: %d'%(x,n))
