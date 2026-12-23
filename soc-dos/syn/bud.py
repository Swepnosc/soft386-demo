# per-block attribution of a flattened netlist by the instance prefix of each cell's output nets (or registers)
import json,sys,re,collections
d=json.load(open(sys.argv[1])); m=[v for v in d['modules'].values() if len(v.get('cells',{}))>1000][0]
own={}
for n,v in m['netnames'].items():
    p=n.lstrip('\\')
    for b in v['bits']:
        if isinstance(b,int):
            k=p.split('.')
            own.setdefault(b,[]).append(k)
def one(k):
    if k[0]=='s' and len(k)>1:
        c=k[1]
        if c=='gs': return 'opl2' if len(k)>3 and k[3]=='go' else 'sound'
        if c=='io': return 'io.'+k[2] if len(k)>2 and k[2] in('pic','pit0','pit2','kbd','g2','gu') else 'io'
        if c in('cpu','vga','ram'): return c
        r=re.match(r'(ba|bbe|bd|bv|bw|bio|bburst|binta)(_|\[|$)',c)
        return 'cpu' if r else 'bus'
    if k[0]=='enc': return 'video out'
    # nets that Yosys renamed after a port of the top module: SDRAM write data is the VGA's write path, the rest by name
    for p,b in (('d_o','vga'),('pcm','sound'),('i2s','sound'),('cs','io'),('mosi','io'),('sck','io'),('led','io')):
        if re.match(p+r'(_|\[|$)',k[0]): return b
    return None
def blk(ks):
    for k in ks:
        b=one(k)
        if b and b!='bus': return b
    return 'bus' if any(one(k)=='bus' for k in ks) else 'top'
T=collections.defaultdict(lambda:[0]*5)
for n,c in m['cells'].items():
    t=c['type']; outs=[b for p,bs in c['connections'].items() if c.get('port_directions',{}).get(p)=='output' for b in bs if isinstance(b,int)]
    ks=[k for b in outs for k in own.get(b,[])]+[n.lstrip('\\').split('.')]
    b=blk(ks); i=0 if re.match(r'LUT\d|ALU',t) else 1 if t.startswith('RAM16') else 2 if t.startswith('DFF') else 3 if re.match(r'SP|SDP|DP|pROM',t) else None
    if i is not None: T[b][i]+=1
S=[0]*4
for b,v in sorted(T.items(),key=lambda x:-x[1][0]): print('%-10s LUT+ALU %5d SSRAM %4d FF %5d BSRAM %3d  Logic %5d'%(b,*v[:4],v[0]+6*v[1])); S=[a+b for a,b in zip(S,v)]
print('sum',S)
