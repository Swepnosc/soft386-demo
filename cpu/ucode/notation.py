"""notation.py : the two ways to write an operation, over one common form

  assignment   t1.d = ebx + t0        rm, flags = rm <op> reg        mdr.w = idt:[t1 + 2]
  mnemonic     add.d t1, ebx, t0      alu rm+flags, rm, reg          ld.w idt:[t1 + 2]

An Op is what a piece of a line says; uasmc.py turns it into fields and never sees the text. To change a notation or add a third, change only the
read and show functions here. Labels, goto, call, if, macros and comments are the same in both."""
import re
class UasmError(Exception): pass

class Op:
    """kind   name                     dst               src
    alu    operator, function, pass  results          operands      name of the ALU or shifter operation as in t386.def
    load   load, rmw, lock load, ..                   memory
    addr                             register                        the register takes the address of this line
    ea                                                address       address only
    latch  A or B                                     operand       nothing but the operand register
    seg    desc, real, raw, ...      seg[x]           operands
    do     special operation                          operands
    size: d, w, b or nothing; dst is a list of (name, [ss | nss | a])"""
    def __init__(o,kind,name='',size='',dst=(),src=()): o.kind,o.name,o.size,o.dst,o.src=kind,name,size,list(dst),list(src)
    def __eq__(o,p): return o.__dict__==p.__dict__
    def __repr__(o): return f'Op({o.kind} {o.name!r} .{o.size} {o.dst} <- {o.src})'

# operator in assignments, name in mnemonics. Both readers take both, so that a macro can pass either
NAMES={'+':'add','|':'or','+c':'adc','-c':'sbb','&':'and','-':'sub','^':'xor','cmp':'cmp','&~':'andn','<op>':'alu','<<':'shl','>>':'shr','>>>':'sar','rol':'rol','ror':'ror','rcr':'rcr'}
SIGN={v:k for k,v in NAMES.items()}
UNARY={'pass':'mov','A':'mova','rev':'rev','log2':'log2','swap':'swap','onehot':'onehot','sx8':'sx8','sx16':'sx16','zx8':'zx8','zx16':'zx16'}
MONO={v:k for k,v in UNARY.items()}
SEG=('desc','real','realfull','raw','rawtask')
MEM=re.compile(r'(?:(?:\w+|seg\[\w+\]):)?(?:io|inta)?\[.*\]')
HOLE=re.compile(r'__\d+d?__')                                              # a {...} that the converter has set aside; d: not an ALU operation

def split(t,sep=','):
    """splits at sep outside brackets"""
    r=[]; d=0; c=''
    for ch in t:
        d+=ch in '([{'; d-=ch in ')]}'
        if ch==sep and d==0: r.append(c); c=''
        else: c+=ch
    r.append(c); return [x.strip() for x in r]
def tail(t):
    """name.d.ss -> name, size, [ss]"""
    m=re.fullmatch(r'(.*?[\]\w])((?:\.(?:d|w|b|ss|nss|a|__\d+d?__))*)',t)
    if not m: raise UasmError(f'cannot read {t!r}')
    s=m[2].split('.')[1:]; z=[x for x in s if x in 'dwb' or HOLE.match(x)]
    if len(z)>1: raise UasmError(f'two sizes in {t!r}')
    return m[1],(z or [''])[0],[x for x in s if x not in z]
def args(t): return split(t) if t.strip() else []

# ================================================================ assignment
def read_assign(p):
    l,eq,r=p.partition(' = ')
    if not eq:
        m=re.fullmatch(r'(\w+)((?:\.(?:[dwb]|__\d+d?__))?)(?:\((.*)\))?',p)
        if not m: raise UasmError(f'cannot read {p!r}')
        return Op('do',m[1],m[2][1:],(),args(m[3] or ''))
    r=r.strip(); dst=[]; size=''
    for t in split(l):
        n,z,s=tail(t); dst.append((n,s))
        if z and size and z!=size: raise UasmError(f'two sizes in {l!r}')
        size=size or z
    n=dst[0][0]; one=len(dst)==1; m=re.fullmatch(r'(\w+)\((.*)\)',r)
    if re.fullmatch(r'seg\[\w+\]',n):
        if not (m and m[1] in SEG): raise UasmError(f'a segment cache entry takes {", ".join(s+"()" for s in SEG)}, not {r!r}')
        return Op('seg',m[1],size,dst,split(m[2]))
    k=re.fullmatch(r'(lock )?(rmw )?(.*)',r)
    if MEM.fullmatch(k[3]) or n=='mdr':
        if n!='mdr' or not one or not MEM.fullmatch(k[3]): raise UasmError('a load goes to mdr, and mdr takes only a load: mdr = [address]')
        return Op('load',(k[1] or '')+('rmw' if k[2] else 'load'),size,(),[k[3]])
    if r=='addr': return Op('addr','',size,dst)
    if n=='ea': return Op('ea','',size,(),[r])
    if n in ('A','B'): return Op('latch',n,size,(),[r])
    if m and m[1]!='sx': return Op('alu',MONO.get(m[1],m[1]),size,dst,[m[2].strip()])
    w=r.split()
    if len(w)==1: return Op('alu','pass',size,dst,w)
    if len(w)==3: return Op('alu',SIGN.get(w[1],w[1]),size,dst,[w[0],w[2]])
    raise UasmError(f'cannot read {r!r}: write b, f(b) or a + b, with spaces around the operator')
def show_assign(o):
    z='.'+o.size if o.size else ''
    d=[n+(z if i==0 else '')+''.join('.'+x for x in s) for i,(n,s) in enumerate(o.dst)]; l=', '.join(d)
    if o.kind=='do': return o.name+z+(f'({", ".join(o.src)})' if o.src else '')
    if o.kind=='seg': return f'{l} = {o.name}({", ".join(o.src)})'
    if o.kind=='load': return f'mdr{z} = '+o.name.replace('load','').replace('rmw','rmw ')+o.src[0]
    if o.kind=='addr': return f'{l} = addr'
    if o.kind=='ea': return f'ea{z} = {o.src[0]}'
    if o.kind=='latch': return f'{o.name}{z} = {o.src[0]}'
    if len(o.src)==2: return f'{l} = {o.src[0]} {o.name} {o.src[1]}'
    return f'{l} = '+(o.src[0] if o.name=='pass' else f'{o.name}({o.src[0]})')

# ================================================================ mnemonic
def read_mnemonic(p):
    lock,p=('lock ',p[5:]) if p.startswith('lock ') else ('',p)
    m=re.fullmatch(r'(\w+)((?:\.(?:[dwb]|__\d+d?__))?)(?:\s+(.*))?',p)
    if not m: raise UasmError(f'cannot read {p!r}')
    n,size=m[1],m[2][1:]; a=args(m[3] or '')
    def need(k):
        if len(a)!=k: raise UasmError(f'{n} takes {k} operand{"s"*(k!=1)}, not {len(a)}')
    if n in ('ld','rmw'): need(1); return Op('load',lock+('load' if n=='ld' else 'rmw'),size,(),a)
    if lock: raise UasmError('lock belongs before ld or rmw')
    if n=='adr': need(1); t,_,s=tail(a[0]); return Op('addr','',size,[(t,s)])
    if n=='setea': need(1); return Op('ea','',size,(),a)
    if n in ('opa','opb'): need(1); return Op('latch',n[2].upper(),size,(),a)
    if n in SEG:
        if len(a)<2: raise UasmError(f'{n} takes a segment and its operands')
        return Op('seg',n,size,[(a[0],[])],a[1:])
    hole=HOLE.fullmatch(n) and 'd' not in n
    if n in SIGN or n in MONO or hole:
        if not hole: need(3 if n in SIGN else 2)
        dst=[]
        for t in split(a[0],'+'):
            t,z,s=tail(t); dst.append((t,s))
            if z: raise UasmError(f'the size belongs to the mnemonic: {n}.{z}')
        return Op('alu',SIGN.get(n) or MONO.get(n) or n,size,dst,a[1:])
    return Op('do',n,size,(),a)
def show_mnemonic(o):
    z='.'+o.size if o.size else ''; d='+'.join(n+''.join('.'+x for x in s) for n,s in o.dst); a=lambda n,*x: f'{n}{z} {", ".join(x)}'.rstrip()
    if o.kind=='do': return a(o.name,*o.src)
    if o.kind=='seg': return a(o.name,d,*o.src)
    if o.kind=='load': return a(o.name.replace('load','ld'),*o.src)
    if o.kind=='addr': return a('adr',d)
    if o.kind=='ea': return a('setea',*o.src)
    if o.kind=='latch': return a('op'+o.name.lower(),*o.src)
    return a((NAMES if len(o.src)==2 else UNARY).get(o.name,o.name),d,*o.src)

READ={'assign':read_assign,'mnemonic':read_mnemonic}
SHOW={'assign':show_assign,'mnemonic':show_mnemonic}
CONTROL=re.compile(r'(end|ret)$|field |(goto|call) \S+$|end unless index:$|(if|unless) ')   # the same in both
