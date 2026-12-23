#!/usr/bin/env python3
"""const.py : the modules of rtl/ repeat the constants they need (no include file). Checks that each name has one value everywhere and that it is the one of ucode/t386.def."""
import re,glob,os,sys
H=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); v={}; bad=[]; n=0
for f in sorted(glob.glob(H+'/rtl/*.v')):
    for lp in re.findall(r'localparam ([^;]*);',open(f).read()):
        for a,b in re.findall(r"(\w+)=\d+'d(\d+)",lp):
            n+=1
            if v.setdefault(a,(b,f))[0]!=b: bad.append(f'{a}: {b} in {os.path.basename(f)}, {v[a][0]} in {os.path.basename(v[a][1])}')
sys.path.insert(0,H+'/ucode'); from uasmc import Defs
k,e=Defs(H+'/ucode/t386.def').check_rtl(H+'/rtl'); bad+=e                 # MS_, V_ and SQ_ names, and the places of the fields in the word
fn={}
for f in glob.glob(H+'/rtl/*.v'):
    for name,body in re.findall(r'function \[[^\]]*\] (fold|unfold)(.*?endfunction)',open(f).read()): fn.setdefault(name,set()).add(body)
bad+=[f'{k}: {len(s)} different versions' for k,s in fn.items() if len(s)>1]
print('\n'.join('FAIL '+b for b in bad) if bad else f'ok, {n} uses of {len(v)} constants, {k} comparisons with t386.def'); sys.exit(bool(bad))
