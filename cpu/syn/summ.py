import sys,re
for fn in sys.argv[1:]:
    print('##',fn)
    cur=None;d={}
    for l in open(fn):
        m=re.match(r'=== (\S+) ===',l) or re.match(r'=== (design hierarchy) ===',l)
        if m: cur=m.group(1);d[cur]={};continue
        m=re.match(r'\s+(\d+)\s+(\S+)$',l)
        if m and cur: d[cur][m.group(2)]=d[cur].get(m.group(2),0)+int(m.group(1))
    T=[0]*6
    for k,v in d.items():
        if k=='design hierarchy': continue
        lut=sum(v.get('LUT%d'%i,0) for i in range(1,5)); alu=v.get('ALU',0)
        ram=sum(n for t,n in v.items() if t.startswith('RAM16')); mx=sum(n for t,n in v.items() if t.startswith('MUX2'))
        ff=sum(n for t,n in v.items() if t.startswith('DFF')); br=sum(n for t,n in v.items() if t[:2] in('SP','SD','DP','pR','pROM'[:2]))
        dsp=sum(n for t,n in v.items() if t.startswith('MULT'))
        r=[lut,alu,ram,ff,br,dsp]
        # RAM16SDP4 occupies 6 LUT-sites on GW2A (4 data + 2 for write addressing) -> count separately
        T=[a+b for a,b in zip(T,r)]
        print(f"{k[:44]:44s} LUT {lut:6d} ALU {alu:5d} L+A {lut+alu:6d} RAM16 {ram:4d} FF {ff:5d} BSRAM {br:3d} DSP {dsp:2d} MUX {mx}")
    print(f"{'TOTAL':44s} LUT {T[0]:6d} ALU {T[1]:5d} L+A {T[0]+T[1]:6d} RAM16 {T[2]:4d} FF {T[3]:5d} BSRAM {T[4]:3d} DSP {T[5]:2d}")
