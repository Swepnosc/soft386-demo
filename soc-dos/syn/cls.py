import json,collections,re,sys
for f in sys.argv[1:]:
    d=json.load(open(f)); m=[v for v in d['modules'].values() if len(v.get('cells',{}))>1000][0]
    use=collections.defaultdict(lambda: collections.defaultdict(set))
    for n,c in m['cells'].items():
        b=c['attributes'].get('NEXTPNR_BEL')
        if not b: continue
        mm=re.match(r'X(\d+)Y(\d+)/(\w+)',b); bel=mm.group(3); k=re.sub(r'\d+$','',bel)
        t=(int(mm.group(1)),int(mm.group(2)))
        if k in('LUT','DFF','ALU','RAMW','RAM'): use[t][k].add(int(re.search(r'\d+$',bel).group()) if re.search(r'\d+$',bel) else 0)
    s=set()
    for t,u in use.items():
        occ=u['LUT']|u['ALU']|u['DFF']
        if u.get('RAM') or u.get('RAMW'): occ=occ|set(range(6))
        s|={(t,i//2) for i in occ}
    print(f,'CLS',len(s),'%.1f%%'%(len(s)/103.68))
