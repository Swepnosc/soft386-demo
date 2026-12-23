#!/usr/bin/env python3
"""uasmfmt.py : turns a source from one notation into the other. Comments, macros, loops, labels and layout stay

  python3 uasmfmt.py assign|mnemonic IN OUT        python3 uasmfmt.py --check IN...   (there and back again gives the same text)

It works on the text line by line, without expanding anything: {...} is set aside, each operation is read into the common form of notation.py and
written in the other notation."""
import re, sys
from notation import CONTROL, MONO, READ, SHOW, SIGN, UasmError, split

HEAD=re.compile(r'((?:\w|\{[^{}]*\})+:|\.[rm])(\s+)(\S.*)$')
def convert(text,to,name='input'):
    m=re.search(r'^%notation (\w+)',text,re.M); frm=m[1] if m else 'assign'
    scope=[{}]                                                             # what the loops around a line give to a name: in mnemonics 'X t0, t1' may read both or write t0
    def alu(name): return all(v in SIGN or v in MONO for v in next((s[name] for s in reversed(scope) if name in s),()))
    def block(t):
        m=re.fullmatch(r'%for (.*?) in (.*)',t)
        if m: scope.append({a:{(split(v[1:-1]) if v[:1]=='(' else [v])[i] for v in split(m[2])} for i,a in enumerate(split(m[1]))})
        elif re.match(r'%(macro|if)\b',t): scope.append({})
        elif t=='%end': scope.pop()
    more=False                                                             # inside a directive that goes on over several lines
    macros=set(re.findall(r'^\s*%(?:macro|define) (\w+)',text,re.M)); out=[]
    def pieces(t):
        hole=[]
        def aside(m): hole.append(m[0]); return f'__{len(hole)-1}{"" if alu(m[0][1:-1]) else "d"}__'
        def back(s): return re.sub(r'__(\d+)d?__',lambda m: hole[int(m[1])],s)
        r=[]
        for p in split(re.sub(r'\{[^{}]*\}',aside,t),';'):
            m=re.fullmatch(r'(\w+)(?:\(.*\))?',p)
            if CONTROL.match(p) or m and (m[1] in macros or '__' in m[1] and not (re.fullmatch(r'__\d+d?__',m[1]) and '(' in p)): r.append(p)  # {x}_body, {last}: a macro
            else: r.append(SHOW[to](READ[frm](p)))
        return back('; '.join(r))
    joined=text.split('\n')                                                # for block(): the whole list of a loop
    for n,line in enumerate(text.split('\n'),1):
        code,mark,note=line.partition('#'); body=code.rstrip(); t=body.strip(); ind=body[:len(body)-len(t)]
        try:
            if t[:1]=='%':
                k=n; whole=t
                while whole[-1:]==',' and k<len(joined): whole+=' '+joined[k].partition('#')[0].strip(); k+=1
                block(whole)
            if t.startswith('%notation'): new='%notation '+to
            elif t.startswith('%define'):
                m=re.fullmatch(r'(%define \w+(?:\([^)]*\))?\s+)(.*)',t); new=ind+m[1]+pieces(m[2])
            elif not t or more or t[0]=='%' or re.match(r'(op|grp|insn|proc)\b|else\b|\w+\(.*\)$',t) and not ind or t.startswith('else') or re.fullmatch(r'(?:\w|\{[^{}]*\})+:|\.[rm]',t): new=body
            else:
                m=HEAD.match(t); head=m[1]+m[2] if m else ''; new=ind+head+pieces(m[3] if m else t)
        except UasmError as e: raise UasmError(f'{name}:{n}: {e}')
        more=(more or t[:1]=='%') and t[-1:]==','
        if mark:
            col=len(code); new=new.ljust(col) if len(new)<col else new+'  ' if new.strip() else new
            new+='#'+note
        out.append(new)
    return '\n'.join(out)
if __name__=='__main__':
    av=sys.argv[1:]
    try:
        if av[:1]==['--check']:
            for f in av[1:]:
                a=open(f,encoding='utf-8').read(); m=re.search(r'^%notation (\w+)',a,re.M); frm=m[1] if m else 'assign'; other={'assign':'mnemonic','mnemonic':'assign'}[frm]
                b=convert(a,other,f); c=convert(b,frm,f'{f} as {other}'); x=[l.split() for l in a.split('\n')]; y=[l.split() for l in c.split('\n')]
                d=[i+1 for i,(p,q) in enumerate(zip(x,y)) if p!=q]; print(f'{f}: {len(x)} lines, {frm} -> {other} -> {frm} '+('gives the same text' if not d else f'differs in lines {d[:10]}'))
                if d: print(a.split('\n')[d[0]-1],c.split('\n')[d[0]-1],sep='\n'); sys.exit(1)
        else: open(av[2],'w',encoding='utf-8').write(convert(open(av[1],encoding='utf-8').read(),av[0],av[1]))
    except (UasmError,IndexError) as e: print(e if str(e)!='list index out of range' else __doc__,file=sys.stderr); sys.exit(1)
