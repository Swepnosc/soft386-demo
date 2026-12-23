"""Micro assembler for the t386 core.

A uop is a dict of fields. A block is a list of uops; the last one must end the block
(sq=END, sq=RET or nx=...). nx is a label, a nested list, or a pair (if_false, if_true) used with cn.
Identical tails are merged, conditional pairs are placed on even/odd neighbours, and the word
after a CALL is placed next to it because the return address is (address | 1)."""
import json

FIELD = dict(cn=(11,5), sq=(16,2), ra=(18,6), rb=(24,6), rd=(30,6), am=(36,1), al=(37,4), sz=(41,2), fl=(43,2),
             bs=(45,3), im=(48,8), me=(56,3), ag=(59,3), sg=(62,3), rs=(65,1), ms=(66,6))
N, END, RET, CALL = range(4)

class Uasm:
    def __init__(self, words=2048):
        self.words=words; self.blocks={}; self.order=[]; self.pairs={}; self.fixed={}
    def block(self, name, ops):
        assert name not in self.blocks, name
        self.blocks[name]=ops; self.order.append(name)
    def pair(self, name, reg, mem):
        """instruction entry: register form at the even address, memory form at the odd one"""
        self.pairs[name]=(reg,mem)
    def regonly(self, p): return self.pairs[p][1]=='ud' and p!='ud'      # no ModRM memory form can reach the odd word
    def vector(self, addr, name): self.fixed[addr]=name

    # ---- flatten to a graph
    def _flatten(self):
        self.nodes=[]; self.label={}; pend=[]
        def add(ops, where):
            assert ops, where
            first=len(self.nodes)
            for i,o in enumerate(ops):
                o=dict(o); nx=o.pop('nx',None); sq=o.get('sq',N)
                for k in o: assert k in FIELD, (where,k)
                self.nodes.append(dict(f=o, nx=nx, where=f'{where}+{i}', last=i==len(ops)-1))
            for i in range(first, first+len(ops)):
                n=self.nodes[i]; sq=n['f'].get('sq',N); nxt=None if n['last'] else i+1
                if sq==CALL:
                    assert nxt is not None, ('call at end',n['where']); n['succ']=[n['nx']]; n['ret']=nxt
                elif n['nx'] is None:
                    if sq in (END,RET): n['succ']=[]
                    else:
                        assert nxt is not None, ('falls off',n['where']); n['succ']=[nxt]
                else:
                    n['succ']=list(n['nx']) if isinstance(n['nx'],tuple) else [n['nx']]
                    assert n['last'] or isinstance(n['nx'],tuple) and None in n['nx'], ('unreachable code after',n['where'])
                    n['succ']=[nxt if s is None else s for s in n['succ']]
                pend.append(i)
            return first
        for b in self.order: self.label[b]=add(self.blocks[b], b)
        self.ent={}
        for p,(r,m) in self.pairs.items():
            self.ent[p]=tuple(self.label[x] if isinstance(x,str) else add(x,p+s) for x,s in ((r,'.r'),(m,'.m')))
        k=0
        while k<len(pend):
            n=self.nodes[pend[k]]; k+=1; out=[]
            for s in n['succ']:
                if isinstance(s,str): out.append(self.label[s])
                elif isinstance(s,list): out.append(add(s,n['where']+'/'))
                else: out.append(s)
            n['succ']=out
            assert (len(out)==2)==(n['f'].get('cn',0)!=0), ('cn without pair',n['where'])

    # ---- merge equal words (partition refinement)
    def _merge(self):
        def key0(n):
            f=dict(rd=0x3F, al=8); f.update(n['f']); return tuple(f.get(k,0) for k in FIELD)
        cls={}; c=[cls.setdefault(key0(n),len(cls)) for n in self.nodes]
        while True:
            t={}; d=[]
            for i,n in enumerate(self.nodes):
                k=(c[i],tuple(c[s] for s in n['succ']),c[n['ret']] if 'ret' in n else -1); d.append(t.setdefault(k,len(t)))
            if len(t)==len(set(c)): break
            c=d
        self.cls=d; self.rep={}
        for i,k in enumerate(d): self.rep.setdefault(k,i)

    # ---- placement
    def assemble(self):
        self._flatten(); self._merge()
        reach=set(); todo=[self.cls[self.label[v]] for v in self.fixed.values()]+[self.cls[x] for e in self.ent.values() for x in e]
        while todo:
            k=todo.pop()
            if k in reach: continue
            reach.add(k); n=self.nodes[self.rep[k]]
            todo+= [self.cls[s] for s in n['succ']]+([self.cls[n['ret']]] if 'ret' in n else [])
        node=lambda k: self.nodes[self.rep[k]]
        iscall=lambda k: 'ret' in node(k)
        rom={}; self.addr={}; self.why={}
        def put(a,k,copy=True):
            """word k at address a; a CALL that cannot sit here becomes a jump to it"""
            assert a not in rom,a
            rom[a]=('w',k) if copy and not iscall(k) else ('j',k)
            if rom[a][0]=='w': self.addr.setdefault(k,a)
        for a,v in self.fixed.items(): put(a,self.cls[self.label[v]])
        slot=[2*i for i in range(self.words//2)]; pos=0
        def even():
            nonlocal pos
            while pos in rom or pos+1 in rom: pos+=2
            a=pos; pos+=2; return a
        self.pslot={}
        def pslot(f,t):
            if (f,t) not in self.pslot:
                a=even(); self.pslot[(f,t)]=a; put(a,f); put(a+1,t)
            return self.pslot[(f,t)]
        for p,e in self.ent.items():
            if not self.regonly(p): pslot(self.cls[e[0]],self.cls[e[1]])
        for k in sorted(reach):
            n=node(k)
            if len(n['succ'])==2: pslot(self.cls[n['succ'][0]],self.cls[n['succ'][1]])
        for k in sorted(reach):
            if iscall(k):
                a=even(); rom[a]=('w',k); self.addr[k]=a; put(a+1,self.cls[node(k)['ret']])
        # register-only instructions: any even address will do, the odd neighbour stays free for other words
        self.even={}
        for a in sorted(rom):
            if a%2==0 and rom[a][0]=='w': self.even.setdefault(rom[a][1],a)
        for p,e in self.ent.items():
            k=self.cls[e[0]]
            if self.regonly(p) and k not in self.even:
                while pos in rom: pos+=2
                assert not iscall(k); put(pos,k); self.even[k]=pos
        need=len(rom)+sum(k not in self.addr for k in reach)
        assert need<=self.words, ('ROM needs %d words'%need)
        free=iter([a for a in range(self.words) if a not in rom])
        for k in sorted(reach):
            if k not in self.addr: put(next(free),k)
        self.rom=rom
        self.used=len(rom); self.unique=len(reach)
        assert max(rom)<self.words, ('ROM full',max(rom))
        out=[self._enc(rom[a]) if a in rom else self._fill() for a in range(self.words)]
        return out
    def _fill(self): return 16<<66|13<<48|0x3F<<30|8<<37|2        # shutdown
    def _bits(self,f,nx):
        w=nx
        g=dict(rd=0x3F,al=8); g.update(f)
        for k,v in g.items():
            o,l=FIELD[k]; 
            if k=='im': v&=0xFF
            assert 0<=v<(1<<l),(f,k,v); w|=v<<o
        return w
    def _enc(self,e):
        kind,k=e
        if kind=='j': return self._bits({},self.addr[k])
        n=self.nodes[self.rep[k]]; s=[self.cls[x] for x in n['succ']]
        if len(s)==2: nx=self.pslot[(s[0],s[1])]
        elif len(s)==1: nx=self.addr[s[0]]
        else: nx=2
        return self._bits(n['f'],nx)
    def entry(self,p):
        if self.regonly(p): return self.even[self.cls[self.ent[p][0]]]
        return self.pslot[(self.cls[self.ent[p][0]],self.cls[self.ent[p][1]])]
    def symbols(self):
        return {a:('' if k[0]=='w' else 'jump ')+self.nodes[self.rep[k[1]]]['where'] for a,k in self.rom.items()}
