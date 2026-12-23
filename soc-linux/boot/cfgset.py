#!/usr/bin/env python3
"""cfgset.py .config fragment  - puts the CONFIG_X=value lines of the fragment into a BusyBox or uClibc-ng .config"""
import re,sys
c=open(sys.argv[1]).read()
for l in open(sys.argv[2]):
    l=l.strip()
    if not l or l[0]=="#": continue
    k,v=l.split('=',1)
    c,n=re.subn(r'(?m)^(# )?%s(=.*| is not set)$'%k, (k+'='+v) if v!='n' else '# %s is not set'%k, c)
    if not n: c+= l+'\n'
open(sys.argv[1],'w').write(c)
