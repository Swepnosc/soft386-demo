#!/usr/bin/env python3
"""mkdirect.py bzImage vmlinux.bin initramfs out.ram "command line"  - 8 MB RAM image for the direct entry."""
import sys,struct,subprocess,os
bz=open(sys.argv[1],'rb').read(); k=open(sys.argv[2],'rb').read(); i=open(sys.argv[3],'rb').read(); cl=sys.argv[5].encode()+b'\0'
here=os.path.dirname(os.path.abspath(__file__)); subprocess.check_call(['nasm','-f','bin',here+'/direct.asm','-o','/tmp/direct.bin'])
ram=bytearray(8<<20); s=open('/tmp/direct.bin','rb').read(); ram[0x10000:0x10000+len(s)]=s
zp=bytearray(4096); end=0x202+bz[0x201]; zp[0x1f1:end]=bz[0x1f1:end]           # setup header
a=(0x800000-len(i))&~0xfff; zp[0x210]=0xff; zp[0x211]|=1; struct.pack_into('<II',zp,0x218,a,len(i)); struct.pack_into('<I',zp,0x228,0x99000)
m=[(0,0xA0000,1),(0xF0000,0x10000,2),(0x100000,0x700000,1)]; zp[0x1e8]=len(m)
for n,(b,l,t) in enumerate(m): struct.pack_into('<QQI',zp,0x2d0+20*n,b,l,t)
struct.pack_into('<H',zp,2,7168); zp[6]=3; zp[7]=80; zp[0xe]=25; struct.pack_into('<H',zp,0x10,16)
ram[0x90000:0x91000]=zp; ram[0x99000:0x99000+len(cl)]=cl; ram[0x100000:0x100000+len(k)]=k; ram[a:a+len(i)]=i
open(sys.argv[4],'wb').write(ram); print('kernel %d bytes, initramfs at %#x'%(len(k),a))
