import re,sys
c={}
for l in open(sys.argv[1]):
    m=re.match(r'\s*(?:(\w+)\s+(\d+)|(\d+)\s+(?:\S+\s+)?(\w+))\s*$',l)
    if m: k,v=(m[1],m[2]) if m[1] else (m[4],m[3]); c[k]=int(v)
g=lambda p:sum(v for k,v in c.items() if re.fullmatch(p,k))
print('LUT %d  ALU %d  (sum %d)  MUX2 %d  FF %d  SSRAM %d  BSRAM %d  MULT %d'%(g(r'LUT[1-4]'),g('ALU'),g(r'LUT[1-4]|ALU'),g(r'MUX2_\w+'),g(r'DFF\w*'),g(r'RAM16S\w+'),g(r'(SDPB|SDPX9B|DPB|DPX9B|SP|SPX9|pROM|pROMX9)'),g(r'MULT\w+')))
