"""ucheck.py : checks of the microcode that a single line cannot show. Used by uasmc.py

Every instruction form, vector and proc is followed over all its paths. The state in front of a line says what is valid there: scratch registers with
the width that was written, the operand registers A and B, the last load, results of the shifter, multiplier and divider, and so on. A call is replaced by
the header of the proc:   proc NAME(what it takes) -> what it gives ; uses what it spoils
Rules, with the word in brackets that a message carries; a comment  known(RULE)  on the line turns the error into a note:
  undefined  reads something that no path, or not every path, has set          width   reads more bits than were written
  latch      a condition looks at A or B, but the line before did not set it    call    proc header against its body, and callers against the header
  selector   a table access may fault, and the error code would take xs         keep    xc or xn is not back at its value when an instruction ends
  end        an operation that must not, or must, stand on the last line        wait    reads flags of the multiplier or shifter before it has finished
  depth      more nested calls than the sequencer holds                         ret     ret on a path that no call has entered
  jump       .a on the line of a jump: it is meant for the register alone, but the width of the jump is not then what the line says"""
import re
B,W,OP,D,SS,AS=1,2,4,8,16,32; ALL=63
WR={'op':B|OP,'d':ALL,'w':B|W,'b':B,'ss':B|W|SS,'a':B|W|AS}                # what is valid after a write of this width
NAME={B:'8 bits',W:'16 bits',OP:'the operand size',D:'32 bits',SS:'the stack size',AS:'the address size'}
LOST=('A','B','mdr','ea','tst','shifted','prod','dividend')                # not kept over a call unless the header gives them
class Result: pass
class Checker:
    def __init__(c,p):
        c.p,c.D,c.G=p,p.D,p.nodes; c.err={}; c.rd={}; c.wr={}; c.notes=[]; c.scratch=set(p.D.scratch); D=p.D
        c.reg={v:k for k,v in D.reg.items()}; N=D.name
        c.ms={v:k for k,v in D.msname.items()}; c.sg={v[0]:k for k,v in N['sg'].items()}
        c.sum={}                                                           # proc -> (written, xc and xn at ret)
    def error(c,rule,i,msg,root):
        u=c.G[i]; k=(rule,i,msg)
        c.err.setdefault(k,[]).append(root)
    # ---- one uop
    def reads(c,u):
        if u not in c.rd: c.rd[u]=c.reads_(u)
        return c.rd[u]
    def writes(c,u):
        if u not in c.wr: c.wr[u]=c.writes_(u)
        return c.wr[u]
    def reads_(c,u):
        """[(resource, width)] of the uop, without its condition"""
        f=u.f; g=lambda k: f.get(k,0); r=[]; ag,me,ms,sg,im,bs=g('ag'),g('me'),g('ms'),g('sg'),g('im'),g('bs'); al=f.get('al',8)
        sz={0:OP,1:D,2:W,3:B}[g('sz')]; stack=sg in (1,6); alu=bool('rd' in f and not g('rs') or g('fl') or me in (2,5,6) or any(x[0][-1]=='=' for x in u.form))
        if ag==5 and not me: sz=AS
        if 'ra' in f:
            n='mdr' if g('ra')==0x3F else c.reg[g('ra')]
            if ag in (1,2,3,4,6): w=SS if stack else D
            elif ag==5 and me: w=AS
            elif ms in (c.ms['SGD'],c.ms['SGW']): w=D
            elif not alu and not ms: w=B
            else: w=SS if stack and u.rd else sz
            r.append((n,w))
            if ag in (2,3,4,6) and alu and al not in (8,10,12,13,14,15) and not g('rs'): r.append((n,SS if stack and u.rd else sz))
        if bs==0 and 'rb' in f:
            w=B if al in (12,14) and alu else W if al in (13,15) and alu else D if al==10 else W if ms in (c.ms['SGR'],c.ms['CPL']) and not alu else B if ms==c.ms['TI'] or not alu and not ms and ag not in (1,7) else D if ag==7 else sz
            r.append((c.reg[g('rb')],w))
        if bs==3: r.append(('mdr',B))
        if bs==5:
            s=im>>4
            if s==2: r.append(('shifted',B))
            if s in (3,4): r.append(('prod',B))
            if s in (10,11,12):
                if sg==7 and im&15 in (14,15): r.append(('tmp' if im&15==14 else 'tmp2',B))
                if sg==4: r.append(('ti',B))
        if ag==7 or me and ag==0: r.append(('ea',B))
        if me in (1,2,3,6) and sg==4: r.append(('ti',B))
        if me in (1,2,3,6) and sg==7 and im&15 in (14,15): r.append(('tmp' if im&15==14 else 'tmp2',B))
        if g('rd')==c.D.reg['useg'] or ms in (c.ms['SGD'],c.ms['SGR']) and sg==0: r.append(('cur',B))
        if ms==c.ms['DIVG']: r.append(('dividend',B))
        if ms==c.ms['MULF']: r.append(('prod',B))
        if g('fl')==3: r.append(('shifted',B))
        return r
    def writes_(c,u):
        """{resource: valid widths}; 0 makes it invalid"""
        f=u.f; g=lambda k: f.get(k,0); w={}; ms,ag,me,sg,im=g('ms'),g('ag'),g('me'),g('sg'),g('im')
        if ag: w['ea']=ALL if ag!=5 or me else 0
        if me in (1,3,4): w['mdr']=ALL
        if ms==c.ms['TST']: w['tst']=ALL
        if ms==c.ms['SHIFT']: w['shifted']=ALL
        if ms in (c.ms['MULU'],c.ms['MULS']): w['prod']=ALL; w['shifted']=0
        if ms==c.ms['DIVL']: w['dividend']=ALL; w['prod']=0
        if ms==c.ms['DIVG']: w['prod']=ALL; w['dividend']=0
        if ms==c.ms['TI']: w['ti']=ALL
        if ms==c.ms['SETSEG']: w['cur']=ALL
        if ms in (c.ms['SGD'],c.ms['SGR'],c.ms['SGW']) and sg==7 and im&15 in (14,15): w['tmp' if im&15==14 else 'tmp2']=ALL
        if 'rd' in f:
            k='ss' if sg in (1,6) else 'a' if ag==5 and not me else {0:'op',1:'d',2:'w',3:'b'}[g('sz')]
            w[c.reg[g('rd')]]=WR[k]
        return w
    def step(c,i,st,root,want):
        """state behind uop i; reports what is wrong in front of it when want is set"""
        u=c.G[i]; f=u.f; s=dict(st); say=(lambda rule,msg: c.error(rule,i,msg,root)) if want else lambda *a: None
        ok=lambda r,w: s.get(r,ALL if r not in c.special else 0)&w
        for r,w in c.reads(u):
            v=s.get(r,ALL if r not in c.special else 0)
            if not v: say('undefined',f'reads {r}, which is not set on every path to this line')
            elif not v&w: say('width',f'reads {NAME[w]} of {r}, but only {" or ".join(NAME[b] for b in (B,W,OP,SS,AS) if v&b)} of it were written')
        if u.cond:
            for r in 'AB':
                if not s.get(r) and re.search(rf'\b{r}\b',u.cond): say('latch',f'the condition looks at {r}, which the line before does not set')
            if u.cond.startswith('tst.') and not s.get('tst'): say('undefined','the condition needs a tst that is not set on every path to this line')
        if f.get('me') in (1,2,3,6) and f.get('sg') in (3,4,5,7) and not s.get('xs'): say('selector','a fault of this access reports xs, which is not set on every path to this line')
        ms=f.get('ms',0); busy=s.get('busy',0)
        if f.get('bs')==5: busy=0
        if busy and (ms in (c.ms['MULF'],c.ms['DIVL']) or f.get('fl')==3): say('wait','the unit may still be working: read its result on this line or before')
        if ms in (c.ms['MULU'],c.ms['MULS'],c.ms['SHIFT'],c.ms['DIVG']): busy=1
        s['busy']=busy; s['A']=ALL if u.A else 0; s['B']=ALL if u.B else 0
        for r,v in c.writes(u).items():
            if r in c.special: s[r]=(s.get(r,0)|v) if v and r in c.scratch else v
            if r in c.D.keep: s['='+r]=u.const[0] if u.const and f.get('al',8)==8 and f.get('sz')==1 else None
        if ms==c.ms['SETSZ']:                                              # the operand size is another one now
            for r in c.scratch:
                if s.get(r,0)&OP and not s[r]&D: s[r]&=~OP
        return s
    def call(c,i,s,root,want):
        u=c.G[i]; n=u.nx; q=c.p.r.subs.get(n); s=dict(s)
        if not q: return s
        if want:
            for r in q.takes:
                if not s.get(r,ALL if r not in c.special else 0): c.error('call',i,f'{n} takes {r}, which is not set on every path to this call',root)
        wr,keep=c.sum.get(n,(set(),{}))
        for r in LOST: s[r]=0
        for r in q.uses: s[r]=0
        for r in q.gives: s[r]=ALL
        s['busy']=0
        for r in c.D.keep:
            if r in wr: s['='+r]=keep.get(r)
        return s
    # ---- one root
    def follow(c,root,start,st,proc=None):
        G=c.G; state={start:st}; todo=[start]; waiting={start}
        def join(j,s):
            if j not in state: state[j]=s; todo.append(j); waiting.add(j); return
            o=state[j]; n={}
            if o==s: return
            for r in set(o)|set(s):
                a,b=o.get(r,0 if r[0]!='=' else None),s.get(r,0 if r[0]!='=' else None)
                n[r]=(a if a==b else None) if r[0]=='=' else max(a,b) if r=='busy' else a&b
            if n!=o:
                state[j]=n
                if j not in waiting: todo.append(j); waiting.add(j)
        while todo:
            i=todo.pop(); u=G[i]; waiting.discard(i); s=c.step(i,state[i],root,False)
            if u.f.get('sq')==3: join(u.ret,c.call(i,s,root,False)); continue
            for k,j in enumerate(u.succ):
                t=s
                if u.cond=='mem' and root[-2:]==('.r' if k else '.m'): continue       # each form takes its own side
                if u.cond=='o32' and len(u.succ)==2:                       # the operand size is known from here on
                    t=dict(s)
                    for r in c.scratch:
                        v=t.get(r,0)
                        if v&OP: t[r]=v|(ALL if k else W)
                        elif v&(D if k else W): t[r]=v|OP
                join(j,t)
        rets=[]; ends=[]
        for i in sorted(state):
            u=G[i]; s=c.step(i,state[i],root,True)
            if u.f.get('sq')==3: c.call(i,s,root,True)
            elif u.f.get('sq')==2: rets.append((i,s))
            elif u.f.get('sq')==1: ends.append((i,s))
        for i,s in rets:
            if not proc: c.error('ret',i,'ret, but no call leads here',root); continue
            for r in proc.gives:
                if not s.get(r,ALL if r not in c.special else 0): c.error('call',i,f'{root} promises {r}, which is not set on every path to this ret',root)
        for i,s in ends:
            for r,v in c.D.keep.items():
                if s.get('='+r) not in (v,'in'): c.error('keep',i,f'the instruction ends here with {r} not back at {v}',root)
        return state,rets
    def run(c):
        p=c.p; D=c.D; subs=p.r.subs; G=c.G
        c.special=c.scratch|set(LOST)|{'ti','tmp','tmp2','cur'}
        known=c.special|set(D.reg)|set(D.keep); c.depth=0
        # what belongs to a proc: the lines from which its ret can be reached. A fault leaves for good, its calls start anew
        body={}
        for n in subs:
            seen={p.label[n]}; todo=[p.label[n]]; pred={}; rets=[]
            while todo:
                i=todo.pop(); u=G[i]; rets+=[i]*(u.f.get('sq')==2)
                for j in ([u.ret] if u.f.get('sq')==3 else u.succ):
                    pred.setdefault(j,[]).append(i)
                    if j not in seen: seen.add(j); todo.append(j)
            back=set()
            while rets:
                i=rets.pop()
                if i not in back: back.add(i); rets+=pred.get(i,[])
            body[n]=back
        depth={}; order=[]
        def visit(n,path):
            if n in path: c.error('depth',p.label[n],f'{n} calls itself: {" > ".join(path+(n,))}',n); return 99
            if n not in depth:
                depth[n]=1+max([visit(G[i].nx,path+(n,)) for i in sorted(body[n]) if G[i].f.get('sq')==3 and G[i].nx in subs]+[0]); order.append(n)
            return depth[n]
        for n in subs: visit(n,())
        for i,u in enumerate(G):
            if u.f.get('sq')==3 and depth.get(u.nx,0)>D.depth: c.error('depth',i,f'{u.nx} nests {depth[u.nx]} calls, the sequencer holds {D.depth} return addresses','')
        c.depth=max(depth.values(),default=0)
        base={'='+r:v for r,v in D.keep.items()}
        # procs, callees first
        for n in order:
            q=subs[n]
            for r in q.takes+q.gives+q.uses:
                if r not in known: c.error('call',p.label[n],f'the header of {n} names {r!r}, which is no register or result',n)
            state,rets=c.follow(n,p.label[n],{**{r:ALL for r in q.takes},**{'='+r:'in' for r in D.keep}},q)
            wr={}
            for i in sorted(body[n]):
                u=G[i]
                for r in c.writes(u): wr.setdefault(r,i)
                if u.f.get('sq')==3 and u.nx in subs:
                    for r in subs[u.nx].gives+subs[u.nx].uses: wr.setdefault(r,i)
            for r,i in wr.items():
                if r not in q.gives+q.uses and r not in LOST and r!='zero': c.error('call',i,f'{n} changes {r}, and its header says neither -> {r} nor uses {r}',n)
            for r in q.gives+q.uses:
                if r not in wr and r not in ('A','B') and r not in q.takes: c.notes.append(f'{q.src}: {n} never changes {r}, which its header names')
            rd={r for i in state for r,_ in c.reads(G[i])}|{r for i in state if G[i].f.get('sq')==3 and G[i].nx in subs for r in subs[G[i].nx].takes}
            rd|={'xs'} if any(G[i].f.get('me') in (1,2,3,6) and G[i].f.get('sg') in (3,4,5,7) for i in state) else set()
            for r in q.takes:
                if r not in rd and r not in ('A','B'): c.notes.append(f'{q.src}: {n} never reads {r}, which its header takes')
            keep={r:(rets[0][1].get('='+r) if len({s.get('='+r) for _,s in rets})==1 else None) for r in D.keep} if rets else {}
            c.sum[n]=(set(wr),keep)
            for r,v in keep.items():
                if r not in wr: keep[r]='in'
        for a,_,n in D.vector:
            c.follow('vector '+n,p.label[n],dict(base) if n in ('idle','v_int','gp0','ud','v_ipf') else {'='+r:None for r in D.keep}|({'xs':ALL} if n=='v_dt' else {}))
        for n,i in p.entry.items(): c.follow('insn '+n,i,dict(base))
        # lines on their own
        for i,u in enumerate(G):
            for form,s in u.form:
                e=u.f.get('sq')==1
                if s['last'] and not e: c.error('end',i,f'{form.split("(")[0]} belongs on a line with end: what follows a jump is never executed','')
                if s['alone'] and e: c.error('end',i,f'{form.split("(")[0].rstrip("=")} and end cannot share a line: the next instruction starts before it counts','')
                if s['last'] and u.f.get('ag')==5 and not u.f.get('me'):   # t386_seq.v: e_sz is the address size, for ms=JMP the size of the line, which .a makes 32 bits
                    if s['n']!=c.ms['JMP']: c.error('jump',i,f'.a on this line makes the address size decide how wide the target of {form.split("(")[0]} is, not the operand size','')
                    elif u.f.get('bs')!=c.D.name['bs']['target'][0] and not u.sized: c.error('jump',i,'.a on this line makes the jump 32 bits wide, not as wide as the operand size: write jump.d if that is meant','')
        r=Result(); r.errors=[]; r.notes=c.notes
        for (rule,i,msg),roots in sorted(c.err.items(),key=lambda x:(x[0][1],x[0][0])):
            u=G[i]; roots=list(dict.fromkeys(x for x in roots if x)); where=f' (from {roots[0]}'+(f' and {len(roots)-1} more' if len(roots)>1 else '')+')' if roots else ''
            text=f'[{rule}] {u.text}: {msg}{where}'
            if f'known({rule})' in u.note: r.notes.append(f'{u.src}: known {text}')
            else: r.errors.append((u.src,text))
        return r
def table(p):
    """the procs with what they take, give and spoil, their memory accesses, words and callers"""
    G=p.nodes; sg={v[0]:k for k,v in p.D.name['sg'].items()}; me={v[0]:k for k,v in p.D.name['me'].items()}; r=['| proc | takes | gives | uses | memory | lines | called from |','|---|---|---|---|---|---|---|']
    calls={}; own={}; count={}
    for u in G:
        if u.f.get('sq')==3: calls[u.nx]=calls.get(u.nx,0)+1
    for n,q in p.r.subs.items():
        seen={p.label[n]}; todo=[p.label[n]]; back=set(); pred={}; rets=[]
        while todo:
            i=todo.pop(); u=G[i]; rets+=[i]*(u.f.get('sq')==2)
            for j in ([u.ret] if u.f.get('sq')==3 else u.succ):
                pred.setdefault(j,[]).append(i)
                if j not in seen: seen.add(j); todo.append(j)
        while rets:
            i=rets.pop()
            if i not in back: back.add(i); rets+=pred.get(i,[])
        own[n]=back; count[n]=len(back)
    def mem(n):                                                            # with what the called procs do
        m={}
        for i in sorted(own[n]):
            f=G[i].f
            if f.get('me'): m[f'{me[f["me"]]} {sg[f["sg"]] if f.get("sg") else "operand"}']=1
            if f.get('sq')==3: m.update(mem(G[i].nx))
        return m
    for n,q in p.r.subs.items():
        r.append(f'| {n} | {" ".join(q.takes)} | {" ".join(q.gives)} | {" ".join(q.uses)} | {", ".join(mem(n))} | {count[n]} | {calls.get(n,0)} |')
    return '\n'.join(r)
def run(p): return Checker(p).run()
