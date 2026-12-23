# mkfont.py <vgafonts.h> <outdir>: the public-domain fonts of Joseph Gil's fntcol16 package, as kept in the LGPL VGABios sources, to font8/14/16.bin
import re,sys,os
t=open(sys.argv[1]).read()
for n in (8,14,16):
    b=re.search(r'vgafont%d\[256\*%d\]=\s*\{(.*?)\};'%(n,n),t,re.S).group(1)
    v=bytes(int(x,16) for x in re.findall(r'0x[0-9a-fA-F]+',re.sub(r'/\*.*?\*/','',b,flags=re.S)))
    assert len(v)==256*n,(n,len(v))
    open(os.path.join(sys.argv[2],'font%d.bin'%n),'wb').write(v)
