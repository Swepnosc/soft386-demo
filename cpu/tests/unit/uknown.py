"""Differences between Bochs 2.7 and t386 that are understood. known() takes out what a rule explains and returns the rest; every rule looks at the values, not only at
the name of the case. Which side is right is not claimed here."""
REG='eax ecx edx ebx esp ebp esi edi'.split()
def et(j,code,k,z):
    """is z the ET bit of the CR0 that this SMSW or MOV r,CR0 has written to its destination k, and nothing else?"""
    p=0
    while code[p] in b'\x26\x2E\x36\x3E\x64\x65\x66\x67\xF2\xF3': p+=1
    if code[p]!=0x0F or code[p+1] not in(0x01,0x20): return False
    rm=code[p+2]
    if code[p+1]==0x20 or rm>>6==3: return k==REG[rm&7] and z==0x10
    o=j['memop'][1]&0xFFFF; return k=='data+%04X'%(o&~3) and z==0x10<<8*(o&3)
def h32(x): x=(x^x>>15)*0x2C1B3C6D&0xFFFFFFFF; x=(x^x>>12)*0x297A2D39&0xFFFFFFFF; return x^x>>15
def popa(j,d):
    """POPA cut by a fault: the registers whose difference is explained. The core writes each one when it is read, as a 386EX does, Bochs all of them after the last read. So in the order of
    the reads the first ones have to hold what lies on the stack (the filling of the data window, template() in ugen.py) and the others what they held before, as all of them do in Bochs"""
    z=4 if (j['mode']=='32')!=bool(j['p66']) else 2; D={k:(x,y) for k,x,y in d}; od=['edi','esi','ebp',None,'ebx','edx','ecx']; new=[]
    for i,r in enumerate(od):
        old=j['r'][REG.index(r)] if r else 0; v=0
        for t in range(z): o=j['r'][4]+i*z+t&0xFFFF; v|=(h32((o&~3)+0x1234567)>>8*(o&3)&255)<<8*t
        new.append((r,old,v if z==4 else old&0xFFFF0000|v))
    for n in range(1,8):
        if all(D.get(r,(old,old))==(old,v if i<n else old) for i,(r,old,v) in enumerate(new) if r): return [r for r in od if r in D]
    return []
def known(j,b,m,d,kn):
    if not d: return d
    n=j['name']; code=bytes.fromhex(j['code']); vb,vm=b[0][1],m[0][1]; same=vb==vm; fault=same and vb in(10,11,12,13,14); ss16=not j['b']; sp=j['r'][4]&0xFFFF
    gate='far' in n or n in('int n','into','int3'); fresh=n[:4] in('iret','retf') or gate; r=[]; tag=[]
    if not same:                                                     # another exception first: one rule has to explain the whole case
        t=None
        if vb==13 and vm==6 and 0xF0 in code[:-1] and len(code)>15: t='more than 15 bytes and a wrong LOCK: #GP or #UD first'
        elif vb in(12,14) and vm==13 and n=='popf' and j['mode']=='v86': t='POPF in V86 with IOPL below 3: #GP before the stack is read'
        elif vb==12 and fresh and ss16 and (sp+0x14&0xFFFF)<0x38: t='IRET, RETF or gate frame that wraps at 64 KB: Bochs checks it as one piece'
        elif vb!=14 and vm==14 and gate and j['mod']=='stk': t='transfer to a conforming segment, read-only stack page: Bochs writes it as ring 0'
        elif vb==14 and vm!=14 and n=='arpl': t='ARPL reads its operand without a write check'
        if t: kn[t]+=1; return []
        return d
    pop=popa(j,d) if n=='popa' and fault and vb in(12,14) else ()
    for k,x,y in d:
        z=x^y if x!=-1 and y!=-1 else None
        if z is not None and n in('smsw','mov r,cr0') and et(j,code,k,z): t='CR0.ET reads as 1 in Bochs'
        elif k in pop: t='POPA cut by a fault: as on a 386EX what was read is in the registers, Bochs writes them after the last read'
        elif k=='esp' and z&0xFFFF==0 and (n=='popa' and ss16 or gate): t='upper half of ESP after a load of SP or of a 16-bit stack'
        elif 'far' in n and k[:4]=='data' and z is not None and x==y&0xFFFF: t='call gate from a 16-bit stack: Bochs pushes SP, t386 the whole ESP'
        elif fault and k[:4]=='gdt[' and k[-2:]=='+4' and (z==0x100 or x==-1): t='accessed bit of a descriptor set before a later fault of the same instruction'
        elif k[:3] in('pte','pt0') and (z is None or z==0x20): t='accessed bit of a page read before a fault or by the prefetch'
        elif k[:3]=='pte' and z==0x40 and n=='arpl': t='ARPL reads its operand without a write check'
        elif fault and vb==13 and n[:4]=='call' and k[:4]=='data' and y==-1 and (j['eip']+len(code)&0xFFFF) in(x&0xFFFF,x>>16): t='near CALL beyond the CS limit: Bochs writes the return address before the #GP'
        elif k=='err' and vb==14 and z==2 and n=='arpl': t='ARPL reads its operand without a write check'
        elif k=='err' and vb==14 and z==4 and gate: t='transfer to a conforming segment, read-only stack page: Bochs writes it as ring 0'
        elif k=='cr2' and vb==14 and (n in('les','lds','lss','lfs','lgs') or fresh or n[:3]=='ret') and (abs(x-y)<=16 or z&0xFFF==0 or not x&0xFFF or not y&0xFFF): t='page fault on both sides of a page border: Bochs reads the selector first'
        else: r.append((k,x,y)); continue
        tag.append(t)
    if r: return d
    kn[tag[0]]+=1; return []
