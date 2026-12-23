#!/usr/bin/env python3
"""uasmc.py : assembler for the t386 microcode language (uasm-lang.md)

  python3 uasmc.py t386.uasm -o DIR      writes urom.hex, drom.hex, usym.json and the listing urom.lst
      --same DIR     compares the two hex files with those in DIR
      --rtl DIR      compares the constants of DIR/*.v with t386.def, and writes no ROM if one differs
      --vh FILE      writes the constants as localparams
      --procs        prints the calling conventions as a table
      --no-check     skips the checks of ucheck.py

Steps: expand (macros, loops) -> Reader (lines to uops) -> uasm.Uasm (merging and placement, unchanged) -> decode table.
The notation of a line is in Line.piece() alone; nothing else knows how an operation is written."""
import ast, glob, json, os, re, sys
from uasm import Uasm, FIELD
from notation import CONTROL, HOLE, READ, SHOW, UasmError, split

HERE=os.path.dirname(os.path.abspath(__file__))
errors=[]; notes=[]
class Src:
    """place in a file; via is the macro call or loop pass that produced the line"""
    def __init__(s,file,line,via=''): s.file,s.line,s.via=file,line,via
    def __str__(s): return f'{s.file}:{s.line}'
def error(src,msg):
    errors.append(f'{src}: {msg}'+(f'\n    {src.via}' if getattr(src,'via','') else ''))
class BadNumber(UasmError,ValueError): pass
def num(t):
    try: return int(t,0)
    except ValueError: raise BadNumber(f'{t!r} is not a number: decimal without leading zeros, or 0x')

# ================================================================ t386.def
class Defs:
    def __init__(d,path):
        d.path=path; d.field={}; d.default={}; d.name={k:{} for k in ('sq','sz','areg','bs','spec','alu','shift','fl','me','ag','sg')}
        d.reg={}; d.segent={}; d.ms={}; d.msname={}; d.cond={}; d.vector=[]; d.keep={}; d.scratch=[]; d.dfield={}; d.dattr={}; d.depth=9
        for n,t in enumerate(open(path,encoding='utf-8'),1):
            w=t.split('#')[0].split()
            if not w: continue
            try: d.line(w)
            except (ValueError,KeyError,IndexError) as e: raise UasmError(f'{path}:{n}: cannot read this definition ({e!r})')
        if d.field!=FIELD|{'nx':(0,11)}: raise UasmError(f'{path}: the word layout differs from FIELD in uasm.py')
    @staticmethod
    def claims(ws):
        c=[]
        for w in ws:
            m=re.fullmatch(r'im(?:&(\w+))?=(\w+)',w)
            if m: c.append((num(m[1]) if m[1] else 255, m[2] if m[2]=='n' else num(m[2])))
        return c
    def line(d,w):
        k=w[0]
        if k=='field': d.field[w[1]]=(int(w[2]),int(w[3])); d.default[w[1]]=num(w[4])
        elif k=='reg': d.reg.update({r:int(w[1])+i for i,r in enumerate(w[2:])})
        elif k=='segent': d.segent.update({r:int(w[1])+i for i,r in enumerate(w[2:])})
        elif k=='areg': d.name[k][w[2]]=num(w[1])
        elif k=='ms':
            form=w[3]; c=d.claims(w[4:]); d.msname[int(w[1])]=w[2]
            d.ms[form]=dict(n=int(w[1]),im=c,last='last' in w,alone='alone' in w)
        elif k=='cond': d.cond[w[2]]=(int(w[1]),d.claims(w[3:]))
        elif k=='vector': d.vector.append((int(w[1]),w[2],w[3]))
        elif k=='keep': d.keep={a:num(b) for a,b in (x.split('=') for x in w[1:])}
        elif k=='scratch': d.scratch=w[1:]
        elif k=='depth': d.depth=int(w[1])
        elif k=='dfield': d.dfield[w[1]]=(int(w[2]),int(w[3]))
        elif k=='dattr': a,b=w[2].split('='); d.dattr[w[1]]=(a,int(b))
        else:
            for x in w[2:]:
                if '=' in x and x[:2]=='im': continue
                d.name[k][x]=(num(w[1]),d.claims(w[3:]))
    # ---- constants for the RTL
    def constants(d):
        """name -> (width, value); MS_ and V_ are the names that rtl/*.v use, the others follow the same pattern"""
        c={f'V_{n[2:]}':(11,a) for a,n,_ in d.vector}
        c.update({f'MS_{n}':(6,v) for v,n in d.msname.items()})
        for k,w in (('sq',2),('sz',2),('me',3)): c.update({f'{k.upper()}_{n.upper()}':(w,v[0]) for n,v in d.name[k].items()})
        return c
    def vh(d):
        r=['// made by uasmc.py from t386.def, do not edit','// fields of the microcode word: `define for the bit range']
        r+=[f'`define U_{f.upper():3} {o+w-1}:{o}' for f,(o,w) in d.field.items()]
        r+=['// constants, to be included inside a module']+[f"localparam {k}={w}'d{v};" for k,(w,v) in d.constants().items()]
        return '\n'.join(r)+'\n'
    def check_rtl(d,folder):
        """constants and field positions of rtl/*.v against this file; returns the number of comparisons and the differences"""
        c=d.constants(); n=0; bad=[]
        for f in sorted(glob.glob(folder+'/*.v')):
            t=open(f).read(); b=os.path.basename(f)
            for lp in re.findall(r'localparam ([^;]*);',t):
                for a,w,v in re.findall(r"(\w+)=(\d+)'d(\d+)",lp):
                    if not re.match('MS_|V_|SQ_',a): continue
                    n+=1
                    if c.get(a)!=(int(w),int(v)): bad.append(f"{b}: {a}={w}'d{v}, t386.def has {c.get(a)}")
            for a,h,l in re.findall(r'\bu_(\w+)=u\[(\d+)(?::(\d+))?\]',t):
                n+=1; l=int(l or h); g=(l,int(h)-l+1)
                if d.field.get(a)!=g: bad.append(f'{b}: u_{a} is at {g}, t386.def has {d.field.get(a)}')
        return n,bad

# ================================================================ macros and loops
def evaluate(text,env):
    """compile-time expression of {...} and %if: numbers, strings, names of env, arithmetic, comparison, a if c else b"""
    ok=(ast.Expression,ast.Constant,ast.Name,ast.Load,ast.BinOp,ast.UnaryOp,ast.BoolOp,ast.Compare,ast.IfExp,ast.operator,ast.unaryop,ast.boolop,ast.cmpop)
    t=ast.parse(text.strip(),mode='eval')
    for n in ast.walk(t):
        if not isinstance(n,ok): raise UasmError(f'{text!r} is not a compile-time expression')
        if isinstance(n,ast.Name) and n.id not in env: raise UasmError(f'{n.id!r} has no value here')
    return eval(compile(t,'','eval'),{'__builtins__':{}},env)
def value(t):
    t=t.strip()
    if t=="''": return ''
    try: return num(t)
    except ValueError: return t
class Ln:
    def __init__(s,col,text,src,note=''): s.col,s.text,s.src,s.note=col,text,src,note   # note: the comment behind it
HEAD=re.compile(r'((?:\w|\{[^{}]*\})+:|\.[rm])(\s+)(\S.*)$')

class Expander:
    def __init__(x): x.macros={}; x.out=[]; x.used=set(); x.sets={}; x.notation=None
    def file(x,path,name=None):
        ls=[]
        for n,t in enumerate(open(path,encoding='utf-8'),1):
            t,_,c=t.expandtabs().partition('#'); t=t.rstrip()
            if ls and ls[-1].text[0]=='%' and ls[-1].text[-1]==',': ls[-1].text+=' '+t.strip(); continue             # a directive that ends with a comma goes on
            if t.strip(): ls.append(Ln(len(t)-len(t.lstrip()),t.strip(),Src(name or os.path.basename(path),n),c.strip()))
        x.dir=os.path.dirname(os.path.abspath(path)); x.run(ls,{},0,'')
        return x.out
    def close(x,ls,i):
        """index of the %end that belongs to the directive at i, and of its %else"""
        d=0; e=None
        for j in range(i,len(ls)):
            t=ls[j].text
            if re.match(r'%(macro|for|if)\b',t): d+=1
            elif t=='%else' and d==1: e=j
            elif t=='%end':
                d-=1
                if d==0: return j,e
        raise UasmError(f'{ls[i].src}: no %end for {ls[i].text!r}')
    def bind(x,name,params,args):
        env={}; kw={}; names=[p for p,_ in params]
        for t in args[:]:
            m=re.fullmatch(r'(\w+)=(.*)',t)
            if m and m[1] in names: kw[m[1]]=value(m[2]); args.remove(t)
        if len(args)>len(params): raise UasmError(f'{name} takes {len(params)} arguments, not {len(args)}')
        for k,(p,dflt) in enumerate(params):
            if p in kw: env[p]=kw[p]
            elif k<len(args): env[p]=value(args[k])
            elif dflt is None: raise UasmError(f'{name} needs a value for {p!r}')
            else: env[p]=value(dflt)
        return env
    def fill(x,t,env): return re.sub(r'\{([^{}]*)\}',lambda m: format(evaluate(m[1].split(':')[0],{**x.sets,**env}),m[1].partition(':')[2]),t)
    def items(x,t):
        r=[]
        for it in split(t):
            m=re.fullmatch(r'(-?\w+)\.\.(-?\w+)',it)
            if m: r+=[(v,) for v in range(num(m[1]),num(m[2])+1)]
            else: r.append(tuple(value(v) for v in split(it[1:-1])) if it[:1]=='(' else (value(it),))
        return r
    def run(x,ls,env,shift,via,depth=0):
        if depth>20: raise UasmError(f'{ls[0].src}: macros call each other without end')
        i=0
        while i<len(ls):
            l=ls[i]; src=Src(l.src.file,l.src.line,via)
            try: i=x.one(ls,i,l,src,env,shift,via,depth)
            except UasmError as e:
                if ls[i].text[0]=='%' and re.match(r'%(macro|for|if)\b',l.text): raise UasmError(f'{src}: {e}') if not str(e).startswith(src.file) else e
                error(src,str(e)); i+=1
            except SyntaxError: error(src,f'cannot read the expression in {l.text!r}'); i+=1
    def one(x,ls,i,l,src,env,shift,via,depth):
        t=l.text; w=t.split(None,1); arg=w[1] if len(w)>1 else ''
        if t[0]!='%':
            m=HEAD.match(t)
            if m and x.fill(m[1],env)!='else:':                            # label and first uop on one line
                x.out.append(Ln(l.col+shift,x.fill(m[1],env),src)); l=Ln(l.col+m.end(2),m[3],src,l.note)
            x.line(Ln(l.col+shift,x.fill(l.text,env),src,l.note),env,depth); return i+1
        if w[0]=='%include':
            y=Expander(); y.macros=x.macros; y.out=x.out; y.used=x.used; y.sets=x.sets; y.notation=x.notation; y.file(os.path.join(x.dir,arg.strip('"'))); return i+1
        if w[0]=='%notation':
            if arg not in READ or x.notation not in (None,arg): raise UasmError(f'%notation {" or ".join(READ)}, the same in all files')
            x.notation=arg; return i+1
        if w[0]=='%set':                                                   # %set NAME expression
            m=re.fullmatch(r'(\w+)\s+(.*)',arg)
            if not m or m[1] in x.sets: raise UasmError('%set NAME value, once for each name')
            x.sets[m[1]]=evaluate(m[2],{**x.sets,**env}); return i+1
        if w[0]=='%define':                                                # %define name(params) pieces
            m=re.fullmatch(r'(\w+)(?:\(([^)]*)\))?\s+(.*)',arg)
            if not m: raise UasmError('%define name(parameters) operations')
            x.macros[m[1]]=(x.params(m[2]),m[3],None,src); return i+1
        if w[0]=='%macro':
            j,_=x.close(ls,i); m=re.fullmatch(r'(\w+)(?:\(([^)]*)\))?',arg)
            if not m: raise UasmError('%macro name(parameters)')
            x.macros[m[1]]=(x.params(m[2]),None,ls[i+1:j],src); return j+1
        if w[0]=='%for':
            j,_=x.close(ls,i); m=re.fullmatch(r'([\w, ]+?)\s+in\s+(.*)',arg)
            if not m: raise UasmError('%for names in values')
            names=split(m[1])
            for it in x.items(x.fill(m[2],env)):
                if len(it)!=len(names): raise UasmError(f'{len(names)} names but {len(it)} values in {it}')
                e=dict(env,**dict(zip(names,it))); at=', '.join(f'{a}={b}' for a,b in zip(names,it))
                x.run(ls[i+1:j],e,shift,(via+'; ' if via else '')+f'in the loop of line {src.line} with {at}',depth+1)
            return j+1
        if w[0]=='%if':
            j,e=x.close(ls,i); c=evaluate(arg,{**x.sets,**env})
            x.run(ls[i+1:e or j] if c else ls[e+1:j] if e else [],env,shift,via,depth+1) ; return j+1
        raise UasmError(f'unknown directive {w[0]}')
    def params(x,t): return [(a.strip(),b.strip() if '=' in p else None) for p in split(t or '') if p for a,_,b in [p.partition('=')]]
    def line(x,l,env,depth):
        m=re.fullmatch(r'(\w+)(?:\((.*)\))?',l.text)
        if m and m[1] in x.macros and x.macros[m[1]][1] is None:           # a macro of several lines
            params,_,body,_=x.macros[m[1]]; x.used.add(m[1])
            e=x.bind(m[1],params,split(m[2]) if m[2] else [])
            if body: x.run(body,e,l.col-min(b.col for b in body if b.text[0]!='%'),f'in {m[1]}, called at {l.src}'+(f' ({l.src.via})' if l.src.via else ''),depth+1)
            return
        ps=[]
        for p in split(l.text,';'):                                        # %define: replaced inside the line
            for _ in range(9):
                m=re.fullmatch(r'(\w+)(?:\((.*)\))?',p)
                if not (m and m[1] in x.macros): break
                params,text,_,_=x.macros[m[1]]; x.used.add(m[1])
                if text is None: raise UasmError(f'{m[1]} makes several uops and must stand alone on its line')
                p=x.fill(text,x.bind(m[1],params,split(m[2]) if m[2] else []))
                q=split(p,';')
                if len(q)>1: ps+=q[:-1]; p=q[-1]
            ps.append(p)
        x.out.append(Ln(l.col,'; '.join(ps),l.src,l.note))

# ================================================================ one line -> one uop
FN={'ra':'the A operand','rb':'the B operand','bs':'the B operand','rd':'the destination','al':'the ALU','am':'the ALU','sz':'the size','fl':'the flags','im':'the constant field',
    'me':'the memory operation','ag':'the address','sg':'the segment','rs':'the destination value','ms':'the special operation','sq':'the end of the line','cn':'the condition'}
class Line:
    """fields of one uop. Every piece claims the fields it needs; two claims of a field must agree in the bits both care about"""
    def __init__(u,D,l,notation):
        u.D,u.text,u.src,u.note=D,l.text,l.src,l.note; u.f={}; u.by={}; u.nx=None; u.open=None; u.A=u.B=False; u.suffix=set(); u.cond=''; u.form=[]; u.rd=None; u.const=None; u.offset=0; u.sized=False
        for p in split(l.text,';'):
            if not p: raise UasmError('empty piece between ;')
            u.now=p
            if CONTROL.match(p): u.control(p)
            else: u.op(READ[notation](p))
        u.finish()
    def claim(u,k,v,mask=None):
        lo,w=u.D.field[k]; mask=(1<<w)-1 if mask is None else mask
        for m,o,p in u.by.get(k,[]):
            if (o^v)&m&mask: raise UasmError(f'{u.now!r} and {p!r} both need {FN[k]} ({k}={v&mask:#x} against {o&m:#x}), so they cannot share a line' if p!=u.now else f'{p!r} needs {FN[k]} twice ({k}={v&mask:#x} and {o&m:#x})')
        u.by.setdefault(k,[]).append((mask,v&mask,u.now)); u.f[k]=u.f.get(k,0)|(v&mask)
    def ims(u,cl,n=0):
        for m,v in cl: u.claim('im',n if v=='n' else v,m)
    # ---- operands
    def a(u,t):
        r=u.D.reg.get(t,u.D.name['areg'].get(t)); u.A=True
        if r is None: raise UasmError(f'{t!r} cannot be an A operand (left of an operator, or an address)')
        u.claim('ra',r)
    def b(u,t):
        D=u.D; N=D.name; u.B=True
        if t in D.reg: u.claim('bs',0); u.claim('rb',D.reg[t]); return
        m=re.fullmatch(r'(?:sx\()?(-?(?:0x[0-9a-fA-F]+|\d+))\)?',t)
        if m: u.claim('bs',N['bs']['const'][0]); v=num(m[1]); u.const=(v,t); u.claim('im',v&255); return
        m=re.fullmatch(r'seg\[(\w+)\](\.\w+)',t)
        if m and m[2] in N['spec']: u.claim('bs',N['bs']['special'][0]); u.claim('im',N['spec'][m[2]][0]<<4,0xF0); u.seg(m[1]); return
        if t in N['spec'] and t[0]!='.': s=N['spec'][t]; u.claim('bs',N['bs']['special'][0]); u.claim('im',s[0]<<4,0xF0); u.ims(s[1]); return
        if t in N['bs'] and t not in ('const','special'): s=N['bs'][t]; u.claim('bs',s[0]); u.ims(s[1]); return
        raise UasmError(f'unknown operand {t!r}')
    def seg(u,t):
        """segment cache entry: cur ss nss tss dt go through the segment field, the others are numbered entries"""
        D=u.D; s=D.name['sg']
        if t in ('cur','ss','nss','tss','dt'): u.claim('sg',s[t][0]); return
        n=D.segent.get(t, int(t) if t.isdigit() and int(t)<16 else None)
        if n is None: raise UasmError(f'unknown segment {t!r}')
        u.claim('sg',s['index'][0]); u.claim('im',n,15)
    # ---- memory
    def addr(u,t):
        ag={k:v[0] for k,v in u.D.name['ag'].items()}; w=t.split()
        if t=='ea': u.claim('ag',ag['[ea]'])
        elif t in ('modrm','modrm1','moffs'): u.claim('ag',ag['[modrm]']); u.a('base'); t=='modrm' and u.b('idx')
        elif len(w)==1 and t.endswith('.a'): u.claim('ag',ag['[A.a]']); u.a(t[:-2])
        elif len(w)==1: u.claim('ag',ag['[A]']); u.a(t)
        elif len(w)==3 and w[0]=='ea' and w[1]=='+': u.claim('ag',ag['[ea+B]']); u.b(w[2])
        elif len(w)==3 and w[1]=='-' and w[2] in ('width','size'): u.claim('ag',ag[f'[A-{w[2]}]']); u.a(w[0])
        elif len(w)==3 and w[1]=='+' and re.fullmatch(r'0x[0-9a-fA-F]+|\d+',w[2]): u.claim('ag',ag['[A+const]']); u.a(w[0]); u.offset=num(w[2]); u.claim('im',num(w[2]))
        else: raise UasmError(f'unknown address [{t}]')
    def mem(u,t,me):
        """[seg:][address] of a load (me=load, rmw) or a store"""
        M=u.D.name['me']; m=re.fullmatch(r'(io|inta)\[(\w+)\]',t)
        if m:
            u.claim('me',M['out' if me=='store' else 'in'][0]); u.claim('ag',u.D.name['ag']['[A]'][0]); u.a(m[2])
            if m[1]=='inta': u.claim('ms',u.D.ms['inta']['n'])
            return
        m=re.fullmatch(r'(?:(\w+|seg\[\w+\]):)?\[(.*)\]',t)
        if not m: raise UasmError(f'cannot read the memory operand {t!r}')
        if m[1] and m[1][:4]=='seg[': u.seg(m[1][4:-1])
        elif m[1]:
            if m[1] not in u.D.name['sg'] or m[1] in ('cur','index'): raise UasmError(f'unknown segment {m[1]!r}')
            u.claim('sg',u.D.name['sg'][m[1]][0])
        else: u.claim('sg',0)
        u.claim('me',M['store1' if m[2]=='modrm1' and me=='store' else me][0]); u.addr(m[2])
    # ---- operation -> fields
    def special(u,form,args):
        s=u.D.ms.get(form)
        if not s: raise UasmError(f'unknown operation {form.split("(")[0]!r}')
        params=split(form[form.index('(')+1:-1]) if form[-2:]!='()' and form[-1]==')' else []
        if len(params)!=len(args): raise UasmError(f'{form} takes {len(params)} operands, not {len(args)}')
        u.claim('ms',s['n']); u.ims(s['im']); u.form.append((form,s))
        for a,t in zip(params,args):
            if a!='S': (u.a if a=='A' else u.b)(t); continue
            n=u.D.segent.get(t)
            if n is None or n>5: raise UasmError(f'unknown segment {t!r}')
            u.claim('im',n,15)
    def op(u,o):
        D=u.D; N=D.name; k=o.kind
        for t,sfx in o.dst:
            for s in sfx:
                if s=='a': u.claim('ag',N['ag']['[A.a]'][0]); u.claim('sz',1)
                else: u.claim('sg',N['sg'][s][0])
            u.suffix|=set(sfx)
            if k=='seg': u.seg(t[4:-1])
            elif t[-1]==']':
                if k!='alu': raise UasmError('a store takes the ALU result')
                u.mem(t,'store')
            elif t in N['fl']: u.claim('fl',N['fl'][t][0])
            elif t+'=' in D.ms: u.special(t+'=',[])
            elif t in D.reg: u.claim('rd',D.reg[t]); u.rd=(t,sfx)
            else: raise UasmError(f'unknown destination {t!r}')
        if o.size: u.claim('sz',N['sz'][o.size][0]); u.sized=True
        if k=='addr': u.claim('rs',1)
        elif k=='ea': u.addr(o.src[0])
        elif k=='latch': (u.a if o.name=='A' else u.b)(o.src[0])
        elif k=='load':
            u.mem(o.src[0],'rmw' if 'rmw' in o.name else 'load')
            if 'lock' in o.name: u.claim('ms',D.ms['lock']['n'])
        elif k in ('do','seg'):
            f=[x for x in D.ms if x.startswith(('seg=' if k=='seg' else '')+o.name+'(')]
            if not f: raise UasmError(f'unknown operation {o.name!r}')
            u.special(f[0],o.src)
        elif k=='alu':
            sh=any(t=='shifter' for t,_ in o.dst); T=N['shift' if sh else 'alu']; n=o.name
            if n=='<op>': u.claim('am',1)
            else:
                s=T.get(n+'()' if len(o.src)==1 and n!='pass' else n)
                if not s or sh and len(o.src)==1: raise UasmError(f'the {"shifter" if sh else "ALU"} has no operation {n!r} for {len(o.src)} operands')
                u.claim('al',s[0]); u.ims(s[1])
            if len(o.src)==2: u.a(o.src[0]); u.b(o.src[1])
            else: (u.a if n=='A' else u.b)(o.src[0])
    # ---- end, goto, call, if
    def control(u,p):
        N=u.D.name; w=p.split()
        if w[0]=='field':                                                  # what the notations have no words for
            m=re.fullmatch(r'field (\w+)=(\w+)',p)
            if not m or m[1] not in u.D.field or num(m[2])>>u.D.field[m[1]][1]: raise UasmError('field NAME=VALUE, within the width of the field')
            u.claim(m[1],num(m[2]))
        elif p in ('end','ret'): u.claim('sq',N['sq'][p][0])
        elif w[0]=='goto': u.go(w[1])
        elif w[0]=='call': u.claim('sq',N['sq']['call'][0]); u.go(w[1])
        elif w[0]=='end': u.claim('sq',N['sq']['end'][0]); u.open=('then',None)
        else:
            m=re.fullmatch(r'(if|unless) (.*?)(?::| goto (\w+)(?: else (\w+))?)$',p)
            if not m: raise UasmError(f'cannot read {p!r}: if CONDITION: or if CONDITION goto LABEL [else LABEL]')
            u.test(m[1]=='if',m[2],m[3],m[4])
    def go(u,label):
        if u.nx is not None or u.cond: raise UasmError('two targets on one line')
        u.nx=label
    def test(u,sense,cond,to,other):
        c=cond.replace(' ',''); D=u.D; n=0; m=re.fullmatch(r'B\[(\d+)\]',c)
        if m: n=int(m[1]); c='B[n]'
        m=re.fullmatch(r'B&(\d+)',c)
        if m and bin(int(m[1])).count('1')==1: n=int(m[1]).bit_length()-1; c='B[n]'
        if c not in D.cond or n>31: raise UasmError(f'unknown condition {cond!r}')
        if u.nx is not None or u.cond: raise UasmError('two targets on one line')
        v,im=D.cond[c]; u.claim('cn',v); u.ims(im,n); u.cond=c
        if to is None: u.open=('if' if sense else 'unless',None)
        else: u.nx=(other,to) if sense else (to,other)
    # ---- what only the whole line can tell
    def finish(u):
        f=u.f; N=u.D.name; sg={v[0]:k for k,v in N['sg'].items()}
        if u.const:
            v,t=u.const; hi=255 if f.get('sz')==3 or t[:3]=='sx(' else 127
            if not -128<=v<=hi: raise UasmError(f'constant {t} does not fit: 8 bits, sign-extended'+(f'. Write {v-256} or sx({t})' if 127<v<256 else ''))
        if u.offset>127: raise UasmError(f'offset {u.offset:#x} does not fit: 8 bits, sign-extended')
        if u.rd:
            d,sfx=u.rd; s=sg.get(f.get('sg',0))
            if s in ('ss','nss') and s not in sfx: raise UasmError(f'{s}: on this line makes the stack size decide how much of {d} is written, so write {d}.{s}')
            if f.get('ag')==5 and not f.get('me') and 'a' not in sfx: raise UasmError(f'the address size decides how much of {d} is written, so write {d}.a')
        if 'a' in u.suffix and f.get('me'): raise UasmError('.a on a destination does not work together with a memory operation')
        if (f.get('sq')==1 and u.open is not None)!=(f.get('me')==6): raise UasmError("'end unless index:' belongs to [modrm1] and only to it")
        if f.get('sq') in (1,2) and (u.nx is not None or f.get('cn')): raise UasmError('end and ret have no target')
        if f.get('sq')==3 and f.get('cn'): raise UasmError('a call cannot be conditional')
        if f.get('rs') and not f.get('ag'): raise UasmError('addr needs an address on the line')
    def ends(u): return u.f.get('sq') in (1,2) and u.open is None or isinstance(u.nx,(str,list)) and u.f.get('sq')!=3 or isinstance(u.nx,tuple) and None not in u.nx
    def low(u):
        o=dict(u.f); lo=lambda x: [y.low() for y in x] if isinstance(x,list) else x
        if u.nx is not None: o['nx']=tuple(map(lo,u.nx)) if isinstance(u.nx,tuple) else lo(u.nx)
        return o

# ================================================================ lines -> routines, instructions, decode rows
class Sub:
    def __init__(s,takes,gives,uses,src): s.takes,s.gives,s.uses,s.src=takes,gives,uses,src
class Reader:
    def __init__(r,D,lines,notation):
        r.D,r.ls,r.i,r.notation=D,lines,0,notation; r.blocks={}; r.insns={}; r.subs={}; r.rows=[]; r.src={}
        while r.i<len(r.ls):
            l=r.ls[r.i]; r.i+=1
            try: r.top(l)
            except UasmError as e: error(l.src,str(e)); r.skip(l.col)
    def skip(r,col):
        while r.i<len(r.ls) and r.ls[r.i].col>col: r.i+=1
    def top(r,l):
        t=l.text; m=re.fullmatch(r'(\w+):',t)
        if m: r.block(m[1],l); return
        m=re.fullmatch(r'proc (\w+)\(([^)]*)\)(?: *-> *([^;]*))?(?: *; *uses (.*))?',t)
        if m:
            f=lambda x: [y for y in re.split(r'[,\s]+',x or '') if y]
            r.subs[m[1]]=Sub(f(m[2]),f(m[3]),f(m[4]),l.src); r.block(m[1],l); return
        m=re.fullmatch(r'insn (\w+)(?: = (\w+))?',t)
        if m:
            if m[1] in r.insns: raise UasmError(f'instruction {m[1]} is already at {r.src["insn "+m[1]]}')
            r.src['insn '+m[1]]=l.src; form={'.r':'ud','.m':'ud'}
            if m[2]: r.insns[m[1]]=(m[2],m[2]); return
            if r.i<len(r.ls) and r.ls[r.i].col>l.col and r.ls[r.i].text not in form: form['.r']=r.body(l)
            while r.i<len(r.ls) and r.ls[r.i].col>l.col:
                k=r.ls[r.i]; r.i+=1
                if form.get(k.text)!='ud': raise UasmError(f'{k.src}: expected .r or .m once each')
                form[k.text]=r.body(k)
            if form['.r']==form['.m']: raise UasmError('instruction without uops')
            r.insns[m[1]]=(form['.r'],form['.m']); return
        if t.split()[0] in ('op','grp'): r.rows.append((t,l.src)); return
        raise UasmError(f'expected a label, proc, insn, op or grp, not {t!r}')
    def block(r,name,l):
        if name in r.blocks: raise UasmError(f'{name} is already at {r.src[name]}')
        r.src[name]=l.src; r.blocks[name]=r.body(l)
    def body(r,head):
        """the uops deeper than head; all start in one column"""
        if r.i>=len(r.ls) or r.ls[r.i].col<=head.col: raise UasmError(f'no uop after {head.text!r}')
        col=r.ls[r.i].col; ops=[]
        while r.i<len(r.ls) and r.ls[r.i].col>head.col:
            l=r.ls[r.i]; r.i+=1; u=None
            if l.col!=col: error(l.src,f'this line starts in column {l.col+1}, its neighbours in {col+1}'); r.skip(head.col); break
            if re.match(r'else\b',l.text): error(l.src,'else without an if'); r.skip(col); continue
            try: u=Line(r.D,l,r.notation)
            except UasmError as e: error(l.src,str(e))
            if ops and ops[-1] and ops[-1].ends(): error(l.src,f'never reached: the line before ({ops[-1].src}) does not go on')
            opened=u.open if u else (r.i<len(r.ls) and r.ls[r.i].col>col and ('?',None))
            if opened: r.arms(u,opened,l,col)
            ops.append(u)
        if ops and ops[-1] and not ops[-1].ends(): error(ops[-1].src,'the routine runs off its end here: end, ret or goto is missing')
        return [u for u in ops if u]
    def arms(r,u,opened,l,col):
        kind,_=opened; arm=r.body(l); other=None
        if kind!='then' and r.i<len(r.ls) and r.ls[r.i].col==col:
            e=r.ls[r.i]; m=re.fullmatch(r'else(:| goto (\w+))',e.text)
            if m: r.i+=1; other=m[2] or r.body(e)
        if u: u.nx=arm if kind=='then' else (other,arm) if kind=='if' else (arm,other)

# ================================================================ assemble
class Program:
    def __init__(p,D,path):
        p.D=D; x=Expander(); ls=x.file(path); p.stop(); r=p.r=Reader(D,ls,x.notation or 'assign')
        for n,m in x.macros.items():
            if n not in x.used: notes.append(f'{m[3]}: macro {n} is not used')
        p.check_labels(); p.stop()
        P=p.P=Uasm(2048)
        for a,_,n in D.vector: P.vector(a,n)
        for n,b in r.blocks.items(): P.block(n,[u.low() for u in b])
        for n,(a,b) in r.insns.items(): P.pair(n,*(f if isinstance(f,str) else [u.low() for u in f] for f in (a,b)))
        p.graph()
        try: p.urom=P.assemble()
        except AssertionError as e: raise UasmError(f'placement: {e}')
        if len(p.nodes)!=len(P.nodes) or any(a.f!=b['f'] for a,b in zip(p.nodes,P.nodes)): raise UasmError('internal: graph and uasm.py disagree')
        p.drom=p.decode(); p.stop()
    @staticmethod
    def stop():
        if errors: raise UasmError('')
    def walk(p,ops):
        for u in ops:
            yield u
            for x in (u.nx if isinstance(u.nx,tuple) else (u.nx,)):
                if isinstance(x,list): yield from p.walk(x)
    def check_labels(p):
        r=p.r; used={n for _,_,n in p.D.vector}|{x for i in r.insns.values() for x in i if isinstance(x,str)}
        for ops in list(r.blocks.values())+[x for i in r.insns.values() for x in i if isinstance(x,list)]:
            for u in p.walk(ops):
                for x in (u.nx if isinstance(u.nx,tuple) else (u.nx,)):
                    if isinstance(x,str):
                        used.add(x)
                        if x not in r.blocks: error(u.src,f'no routine is called {x!r}')
                        if u.f.get('sq')==3 and x in r.blocks and x not in r.subs: error(u.src,f'{x} is called but not declared with proc ({r.src[x]})')
        for n in r.blocks:
            if n not in used: notes.append(f'{r.src[n]}: {n} is never used')
        for _,_,n in p.D.vector:
            if n not in r.blocks: raise UasmError(f'{p.D.path}: vector {n} has no routine')
    def graph(p):
        """nodes in the order of Uasm._flatten, but with the source lines: succ [next] or [false, true], ret after a call"""
        p.nodes=[]; p.label={}; r=p.r
        def add(ops):
            k=len(p.nodes); p.nodes.extend(ops)
            for i,u in enumerate(ops): u.next=k+i+1 if i+1<len(ops) else None
            return k
        for n,b in r.blocks.items(): p.label[n]=add(b)
        p.entry={n+s:p.label[f] if isinstance(f,str) else add(f) for n,i in r.insns.items() for s,f in zip(('.r','.m'),i)}
        k=0
        while k<len(p.nodes):
            u=p.nodes[k]; k+=1; sq=u.f.get('sq',0); u.ret=None
            s=u.nx if isinstance(u.nx,tuple) else (u.nx,)
            if sq==3: u.ret=u.next
            if u.nx is None and sq in (1,2): s=()
            u.succ=[u.next if x is None else p.label[x] if isinstance(x,str) else add(x) for x in s]
    # ---- decode table
    def decode(p):
        D=p.D; al={**D.name['alu'],**D.name['shift']}; rows={}; used=set()
        def word(kv):
            w=0
            for k,v in kv.items(): o,n=D.dfield[k]; assert v<1<<n; w|=v<<o
            return w
        def ent(n):
            if n not in p.P.pairs: raise UasmError(f'no instruction is called {n!r}')
            used.add(n); return p.P.entry(n)>>1
        def put(a,kv,src):
            if a in rows: raise UasmError(f'already defined at {rows[a][1]}')
            rows[a]=(word(kv),src)
        for t,src in p.r.rows:
            try:
                w=t.split(); kind=w[0]; at=w[1]; w=w[2:]; page=0
                if kind=='op' and at=='0F' and w and re.match('[0-9A-F]{2}',w[0]): page=256; at=w.pop(0)
                kv=dict(sz=1); name=None; k=0
                while k<len(w):
                    x=w[k]; k+=1
                    if x in D.dattr:
                        a,v=D.dattr[x]
                        if kv.get(a) not in (None,1 if a=='sz' else None): raise UasmError(f'{x} disagrees with another attribute')
                        kv[a]=v
                    elif x[:4]=='alu=': kv['al']=int(x[4:]) if x[4:].isdigit() else al[x[4:]][0]
                    elif x=='group' and k<len(w): g=int(w[k]); k+=1; kv.update(gr=g&15,gh=g>>4,m=1)
                    elif name is None: name=x
                    else: raise UasmError(f'cannot read {x!r}')
                if name is None and 'gr' in kv: name='ud'                   # the rows of the group name the instructions
                if name is None: raise UasmError('no instruction named')
                kv['ent']=ent(name)
                if kind=='grp':
                    m=re.fullmatch(r'(\d+)/([0-7])(?:\.\.([0-7]))?',at)
                    if not m: raise UasmError('grp number/reg')
                    for j in range(int(m[2]),int(m[3] or m[2])+1): put(512+8*int(m[1])+j,kv,src)
                    continue
                m=re.fullmatch(r'([0-9A-F]{2})(?:\+(w|r|cc)|\.\.([0-9A-F]{2}))?',at)
                if not m: raise UasmError(f'cannot read the opcode {at!r}')
                o=page+int(m[1],16)
                if m[2]=='w': put(o,dict(kv,sz=0),src); put(o+1,kv,src)
                else:
                    if m[2]=='r': kv['or']=1
                    for j in range(o,page+int(m[3],16)+1 if m[3] else o+{'r':8,'cc':16,None:1}[m[2]]): put(j,kv,src)
            except (UasmError,KeyError,IndexError,ValueError) as e: error(src,str(e) if isinstance(e,UasmError) else f'cannot read {t!r} ({e!r})')
        for n in p.P.pairs:
            if n not in used and n!='ud': notes.append(f'{p.r.src["insn "+n]}: no opcode leads to {n}')
        dflt=word(dict(sz=1,ent=p.P.entry('ud')>>1))
        p.defined=len(rows)
        return [rows[a][0] if a in rows else dflt for a in range(1024)]
    def listing(p):
        """address, word, source line and text of every word of the ROM"""
        P=p.P; first={}
        for i,u in enumerate(p.nodes): first.setdefault(P.cls[i],[]).append(i)
        name={}
        for n,i in list(p.label.items())+[('insn '+k,v) for k,v in p.entry.items()]: name.setdefault(i,n)
        def places(us):
            s=list(dict.fromkeys(str(p.nodes[i].src) for i in us)); return ', '.join(s[:3])+(f' and {len(s)-3} more' if len(s)>3 else '')
        r=[]
        for a in range(P.words):
            if a not in P.rom: r.append(f'{a:03x}  {p.urom[a]:018x}  -'); continue
            kind,k=P.rom[a]; us=first[k]; u=p.nodes[us[0]]
            if kind=='j': r.append(f'{a:03x}  {p.urom[a]:018x}  goto {P.addr[k]:03x}   # {u.src}'); continue
            r.append(f'{a:03x}  {p.urom[a]:018x}  {u.text:60}  # {places(us)}'+(f'  {name[us[0]]}' if us[0] in name else ''))
        return '\n'.join(r)+'\n'

def main(av):
    opt={}; files=[]; k=0
    while k<len(av):
        if av[k] in ('-o','--same','--rtl','--vh'): opt[av[k]]=av[k+1]; k+=2
        elif av[k] in ('--no-check','--procs'): opt[av[k]]=1; k+=1
        else: files.append(av[k]); k+=1
    ok=True
    try:
        D=Defs(os.path.join(HERE,'t386.def'))
        if '--vh' in opt: open(opt['--vh'],'w').write(D.vh())
        if '--rtl' in opt:
            n,bad=D.check_rtl(opt['--rtl'])
            if bad: print('\n'.join('FAIL '+b for b in bad)+('\nno ROM written' if files else ''),file=sys.stderr); return 1
            print(f'RTL constants: {n} comparisons, all equal')
        if not files: return 0
        p=Program(D,files[0])
        if '--no-check' not in opt:
            import ucheck; res=ucheck.run(p)
            for s,m in res.errors: error(s,m)
            p.stop(); notes.extend(res.notes)
            if '--procs' in opt: print(ucheck.table(p))
    except UasmError as e:
        if str(e): errors.append(str(e))
        print('\n'.join(errors[:40])+(f'\n... {len(errors)-40} more' if len(errors)>40 else ''),file=sys.stderr); print(f'{len(errors)} errors, no ROM written',file=sys.stderr); return 1
    for n in notes: print('note:',n)
    print('ROM words %d of 2048 (%d different uops), entries %d'%(p.P.used,p.P.unique,len(p.P.pairs)))
    hexs={'urom.hex':'\n'.join('%018x'%w for w in p.urom)+'\n','drom.hex':'\n'.join('%09x'%w for w in p.drom)+'\n'}
    if '-o' in opt:
        os.makedirs(opt['-o'],exist_ok=True)
        for n,t in {**hexs,'usym.json':json.dumps({str(a):n for a,n in p.P.symbols().items()}),'urom.lst':p.listing()}.items(): open(os.path.join(opt['-o'],n),'w').write(t)
    if '--same' in opt:
        for n,t in hexs.items():
            q=open(os.path.join(opt['--same'],n)).read(); s=q==t; ok&=s
            print(f'{n}: '+('identical' if s else f'{sum(a!=b for a,b in zip(q.split(),t.split()))} words differ'))
    return 0 if ok else 1
if __name__=='__main__': sys.exit(main(sys.argv[1:]))
