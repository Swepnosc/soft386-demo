# compare.py <dir> <test>: lines of our BIOS (QEMU, and the RTL machine when it was run) against SeaVGABIOS/SeaBIOS and the Bochs BIOSes
import sys,re,glob,collections
d,t=sys.argv[1:3]; verbose=len(sys.argv)>3
def load(w):
    r=collections.OrderedDict()
    for f in sorted(glob.glob('%s/%s_%s_*.txt'%(d,t,w))):
        part=f[-5]; head='-'; op=''; n=0
        for l in open(f,errors='replace'):
            l=l.rstrip()
            if re.match(r'ALSA|\s+Built|\s+Time|\(0\) \[|END|bx_dbg|Bochs',l) or not l.strip(): continue
            if l.startswith('===='): head=l[5:12]; op='set'; n=0; l=l[12:]
            elif not l.startswith('  '): m=re.match(r'(\S+( [a-z]+(=\d)?)?)',l); op=m.group(1); n=0; l=l[len(op):]
            r[(part,head,op,n)]=l.strip(); n+=1
    return r
R={w:load(w) for w in ('ours','qemu','bochs','soc')}; o=R['ours']; c=collections.Counter(); bad=[]
for k,v in o.items():
    q,b=R['qemu'].get(k),R['bochs'].get(k); s='both' if v==q==b else 'SeaBIOS only' if v==q else 'Bochs only' if v==b else 'neither'
    if s!='both' and b is None and v==q: s='SeaBIOS, no Bochs line'
    c[s]+=1
    if s=='neither' or (verbose and s!='both'): bad.append((s,k,v,q,b))
print(t,'lines of ours:',len(o),dict(c))
if R['soc']:
    m=[k for k,v in o.items() if R['soc'].get(k)!=v]; print('RTL machine: %d lines, %d differ from the same BIOS in QEMU'%(len(R['soc']),len([k for k in m if k in R['soc']])),'missing',len([k for k in m if k not in R['soc']]))
    for k in m[:40]: print(' ',k,'\n    qemu',o[k],'\n    rtl ',R['soc'].get(k))
for s,k,v,q,b in bad: print(s,k,'\n    ours ',v,'\n    sea  ',q if q!=v else '=','\n    bochs',b if b!=v else '=')
