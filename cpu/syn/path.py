#!/usr/bin/env python3
# path.py <report.json> [n]: critical path from nextpnr --report, carry chains merged
import sys,re,json
R=json.load(open(sys.argv[1])); P=[x for x in R['critical_paths'] if 'clk' in x['from'] and 'clk' in x['to'] and 'async' not in x['from']+x['to']]
sh=lambda n: re.sub(r'(?<=.)_(LUT\d|ALU|DFF\w*?|MUX\w*)_.*','~',n or '')
for p in P[:1]:
    t=0; ch=0; o=[]
    for s in p['path']:
        d=s['delay']; t+=d
        if d<=0.05: ch+=1; continue
        if ch: o.append('carry%d'%(ch//2)); ch=0
        n=s.get('net') or (s['to'].get('cell') if isinstance(s['to'],dict) else '')
        if s['type']=='routing': o.append('[%.2f %s %.2f]'%(d,sh(n),t))
        else: o.append('%.2f'%d)
    print('%.2f ns: '%t+' '.join(o))
