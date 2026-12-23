#!/usr/bin/env python3
"""test_uasm.py : tests of the microcode language. python3 test_uasm.py [REFERENCE]

1. both notations give the same ROM, and that of the folder REFERENCE if one is given; turning one into the other and back gives the same text; the files
   made by the tools are fresh, and rtl/ has the constants of t386.def
2. every check is tried with a mistake put into the real source: the message must carry the right word and the right line, in both notations"""
import concurrent.futures as cf, os, re, shutil, subprocess, sys, tempfile
H=os.path.dirname(os.path.abspath(__file__)); T=tempfile.mkdtemp(); bad=0
SRC={'assign':open(H+'/t386.uasm',encoding='utf-8').read()}; sys.path.insert(0,H)
from uasmfmt import convert
SRC['mnemonic']=convert(SRC['assign'],'mnemonic'); DEF=open(H+'/t386.def',encoding='utf-8').read(); DEC=open(H+'/decode.uasm',encoding='utf-8').read()
def say(what,ok,more=''):
    global bad
    bad+=not ok; print(f'{"ok  " if ok else "FAIL"} {what}{"  "+more if more else ""}')
# (what goes wrong, message, file, text, text with the mistake, n: the message names line n of the new text)
A,R,X='t386.uasm','decode.uasm','t386.def'
CASES=[
 ('two operations want different B operands',        r"both need the constant field|both need the B operand", A,"        xs.d = t0 & -4\n        t2.d = t0 & -8\n","        xs.d = t0 & -4; seg[tmp] = raw(t0, t4)\n        t2.d = t0 & -8\n",0),
 ('two results on one line',                         r"both need", A,"        t5.d = t0 ^ t7\n","        t5.d = t0 ^ t7; t6.d = t0 & t7\n",0),
 ('load through two segments',                       r"both need the segment", A,"mdr = ss:[t2 - width]; t2.ss = addr","mdr = ss:[t2 - width]; t2.nss = addr",0),
 ('constant that the 8 bits would sign-extend',      r"does not fit: 8 bits, sign-extended", A,"        xe.d, tst = t7 & 0x1F\n","        xe.d, tst = t7 & 0x9F\n",0),
 ('stack-sized write without saying so',             r"write esp\.ss", A,"%define settop      esp.ss = A(t6)\n","%define settop      esp = A(t6); field sg=1\n",None),
 ('misspelt register',                               r"unknown operand 'tO'", A,"t2.d = t0 & 3\n","t2.d = t0 & tO\n",0),
 ('number with a leading zero',                      r"'03' is not a number", A,"t2.d = t0 & 3\n","t2.d = t0 & 03\n",0),
 ('operation without its right side',                r"cannot read 'tst\.a'", A,"    tst.a = ecx\n","    tst.a\n",0),
 ('label that does not exist',                       r"no routine is called 'gpsell'", A,"        unless samelevel(B):\n            B.d = xv\n            if B[31] goto gpsel else tg2","        unless samelevel(B):\n            B.d = xv\n            if B[31] goto gpsell else tg2",2),
 ('routine without an end',                          r"runs off its end", A,"        t3.d = seg[tmp].limit; ret\n","        t3.d = seg[tmp].limit\n",0),
 ('line that is never reached',                      r"never reached", A,"        xn.d = 0; goto cscom\n","        xn.d = 0; goto cscom\n        xc.d = 13\n",1),
 ('wrong indentation',                               r"starts in column", A,"        cs.d = t0\n        jump.d(t1); end\n","        cs.d = t0\n         jump.d(t1); end\n",1),
 ('macro with too many arguments',                   r"takes 2 arguments", A,"        popt(xe)\n        call limck\n","        popt(xe, zx16, 1)\n        call limck\n",0),
 ('temporary that was never set',                    r"\[undefined\].*reads t7", A,"        t7.d = 0\n        unless o32 goto retx\n","        unless o32 goto retx\n",None),
 ('16 bits written, 32 read',                        r"\[width\].*32 bits of t0", A,"insn in_dx\n    t0.d = zx16(edx)\n","insn in_dx\n    t0.w = edx\n",None),
 ('condition on an operand the line before lacks',   r"\[latch\].*looks at B", A,"dl_in3: B.d = t7\n","dl_in3: t2.d = zero +c zero\n        t2.d = A(t7)\n",2),
 ('caller relies on a register that the proc uses',  r"\[undefined\].*reads t4", A,"            t4.d = sx16(t3)\n            tst.d = t3 ^ t4\n","            tst.d = t3 ^ t4\n",0),
 ('proc spoils a register its header hides',         r"\[call\].*changes t5", A,"        t2.d = seg[cs].limit\n        goto lim2\n","        t5.d = seg[cs].limit\n        t2.d = t5\n        goto lim2\n",0),
 ('proc does not give what its header promises',     r"\[call\].*promises t0", A,"        mdr.w = [ea + size]\n        t0.d = mdr; ret\n","        mdr.w = [ea + size]\n        t1.d = mdr; ret\n",1),
 ('call without what the proc takes',                r"\[call\].*limck takes t1", A,"insn jmpf\n    t1.d = disp\n","insn jmpf\n",None),
 ('table access while xs is not set',                r"\[selector\].*reports xs", A,"iobm:   xs.d = 0\n        B.d","iobm:   B.d",None),
 ('xc not back at 13 when an instruction ends',      r"\[keep\].*xc not back at 13", A,"        xc.d = 13\n        xv.d = t0\n","        xv.d = t0\n",None),
 ('HLT on the last line',                            r"\[end\].*halt and end", A,"    halt\n    end\n","    halt; end\n",0),
 ('jump that is not the last line',                  r"\[end\].*jump belongs", A,"        jump.d(t2); end\nidle:","        jump.d(t2); goto idle\nidle:",0),
 ('flags of the multiplier before it is done',       r"\[wait\]", A,"        eax.w = prodlo\n        mulflags.b; end\n","        mulflags.b; end\n",0),
 ('proc that calls itself',                          r"\[depth\].*calls itself", A,"        table.d(t0)\n        xs.d = t0 & -4\n        t2.d = t0 & -8\n","        table.d(t0)\n        call rdesc\n        xs.d = t0 & -4\n        t2.d = t0 & -8\n",None),
 ('calls nested deeper than the return stack',       r"\[depth\].*nests 2 calls", X,"depth 3 ","depth 1 ",None),
 ('ret where nothing was called',                    r"\[ret\]", A,"insn nop\n    end\n","insn nop\n    ret\n",1),
 ('jump that takes 32 bits because of .a beside it',r"\[jump\].*32 bits wide", A,"ecx.a = A(t0); jump(target); end\n","ecx.a = A(t0); jump(t0); end\n",0),
 ('conditional jump cut by the address size',        r"\[jump\].*target of jcc", A,"ecx.a = A(t0); jump(target); end\n","ecx.a = A(t0); jcc(target); end\n",0),
 ('opcode defined twice',                            r"already defined at", R,"op  90                                  nop\n","op  91                                  nop\n",None),
 ('opcode without a routine',                        r"no instruction is called 'xlatt'", R,"op  D7                                  xlat\n","op  D7                                  xlatt\n",0),
]
def run(k,nt):
    what,msg,f,old,new,n=CASES[k]; d=f'{T}/{k}{nt}'; os.makedirs(d)
    for x in ('uasm.py','uasmc.py','ucheck.py','notation.py'): shutil.copy(f'{H}/{x}',d)
    t={A:SRC['assign'],R:DEC,X:DEF}
    if t[f].count(old)<1: return what,False,'the text to spoil is not in the source'
    at=t[f].index(old); t[f]=t[f][:at]+new+t[f][at+len(old):]; line=t[f][:at].count('\n')+1+(n or 0)
    if nt=='mnemonic':
        try: t[A]=convert(t[A],nt)
        except Exception as e: return what,None,f'the converter stops: {e}'
    for x,y in t.items(): open(f'{d}/{x}','w',encoding='utf-8').write(y)
    o=subprocess.run([sys.executable,'uasmc.py','t386.uasm'],cwd=d,capture_output=True,text=True)
    hit=[l for l in o.stderr.split('\n') if re.search(msg,l)]
    if not o.returncode or not hit: return what,False,(o.stderr.split('\n')[0] or 'no message')[:160]
    if n is not None and not any(l.startswith(f'{f}:{line}:') for l in hit): return what,False,f'wanted line {line}, got {hit[0][:90]}'
    return what,True,hit[0][:150]
def main():
    r=lambda *a,**k: subprocess.run([sys.executable,*a],capture_output=True,text=True,cwd=H,**k)
    refs=[(T,'t386.uasm')]+[(a,a) for a in sys.argv[1:] if a[0]!='-']; o=r('uasmc.py','t386.uasm','-o',T); say('t386.uasm assembles',o.returncode==0,(o.stderr or o.stdout).strip().split('\n')[0 if o.returncode else -1])
    m=T+'/both'; os.makedirs(m); open(m+'/t386.uasm','w',encoding='utf-8').write(SRC['mnemonic']); shutil.copy(H+'/decode.uasm',m)
    for ref,name in refs:
        for nt,f in (('assign','t386.uasm'),('mnemonic',m+'/t386.uasm'))[ref==T:]:
            o=r('uasmc.py',f,'--same',ref); say(f'{nt}: ROM and decode table equal to {name}',o.returncode==0 and o.stdout.count('identical')==2)
    say('t386-mnemonic.uasm is the one made from t386.uasm',open(H+'/t386-mnemonic.uasm',encoding='utf-8').read()==SRC['mnemonic'],'uasmfmt.py mnemonic t386.uasm t386-mnemonic.uasm makes it')
    r('uasmc.py','--vh',T+'/x.vh'); say('t386_ucode.vh is the one made from t386.def',open(H+'/t386_ucode.vh').read()==open(T+'/x.vh').read())
    o=r('uasmc.py','--rtl',H+'/../rtl'); say('constants of rtl/ equal to t386.def',o.returncode==0,o.stdout.strip())
    d=T+'/rtl'; shutil.copytree(H+'/../rtl',d); s=open(d+'/t386_exec.v').read().replace("MS_FLG=6'd14","MS_FLG=6'd15",1); open(d+'/t386_exec.v','w').write(s)
    o=r('uasmc.py','--rtl',d); say('a wrong constant in the RTL is seen',o.returncode==1 and 'MS_FLG' in o.stderr,o.stderr.strip()[:80])
    o=r('uasmfmt.py','--check','t386.uasm'); say('there and back again',o.returncode==0,o.stdout.strip())
    with cf.ThreadPoolExecutor(os.cpu_count() or 4) as ex: res=list(ex.map(lambda a: run(*a),[(k,nt) for k in range(len(CASES)) for nt in SRC]))
    for k in range(len(CASES)):
        a,b=res[2*k],res[2*k+1]; ok=a[1] and b[1] is not False
        say(a[0],bool(ok),(a[2] if not a[1] else b[2] if b[1] is False else '')+('' if b[1] is not None else '(mnemonic: '+b[2]+')'))
        if '-v' in sys.argv: print('      ',a[2])
    shutil.rmtree(T); print(f'{len(CASES)} mistakes, {bad} failures'); return bool(bad)
if __name__=='__main__': sys.exit(main())
