# mkrom.py <vbios.bin> <bios.bin> <bootrom.bin> <outdir>: checksums, and the files that the machine and the emulators take
import sys,struct,os
v,b,r=(bytearray(open(f,'rb').read()) for f in sys.argv[1:4]); o=sys.argv[4]
assert (len(v),len(b),len(r))==(32768,65536,4096),(len(v),len(b),len(r))
v[-1]=-sum(v[:-1])&255; b[-1]=-sum(b[:-1])&255
img=bytes(v+b); s=sum(struct.unpack('<%dI'%(len(img)//4),img))&0xFFFFFFFF
hdr=b'm386BIOS'+struct.pack('<II',len(img)//512,s); hdr+=bytes(512-len(hdr))
w=lambda n,d:open(os.path.join(o,n),'wb').write(d)
w('vbios.rom',v); w('bios.rom',b); w('bootrom.bin',r); w('dosbios.bin',hdr+img)          # dosbios.bin: sectors 1-193 of the card, or flash at 0E0000h
open(os.path.join(o,'boot.hex'),'w').write('\n'.join('%08x'%x for x in struct.unpack('<1024I',bytes(r)))+'\n')
