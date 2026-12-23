#!/usr/bin/env python3
"""mkdisk.py bootsect.bin bzImage initramfs out.img "command line" [ram_top_hex]  - sector 0, kernel, initramfs."""
import sys,struct
bs=bytearray(open(sys.argv[1],'rb').read()); k=open(sys.argv[2],'rb').read(); i=open(sys.argv[3],'rb').read(); cl=sys.argv[5].encode()
top=int(sys.argv[6],16) if len(sys.argv)>6 else 0x800000
assert k[0x202:0x206]==b'HdrS'
ss=(k[0x1f1] or 4)+1; pad=lambda b:b+b'\0'*(-len(b)%512)
setup=k[:ss*512]; pm=pad(k[ss*512:]); ip=pad(i)
klba=1; ilba=klba+ss+len(pm)//512; addr=(top-len(i))&~0xfff
t=struct.pack('<7I',klba,ss,len(pm)//512,ilba,len(ip)//512,addr,len(i))
p=bs.rfind(b'\0'*28,0,510); lst=int(open(sys.argv[1]+'.tab').read(),16)
assert not any(bs[lst:lst+28]); bs[lst:lst+28]=t
assert lst+28+len(cl)<510, 'command line too long: %d bytes free'%(510-lst-29)
bs[lst+28:lst+28+len(cl)]=cl
out=bytes(bs)+pad(setup)+pm+ip
open(sys.argv[4],'wb').write(out)
print('setup %d sectors, kernel %d, initramfs %d bytes at %#x, image %d bytes'%(ss,len(pm)//512,len(i),addr,len(out)))
