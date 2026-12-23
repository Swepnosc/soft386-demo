#!/usr/bin/env python3
"""boom386.py <BOOM.EXE> <out.exe>   lets Boom 2.02 start on a real 386.
It finds out the CPU when it first sets a graphics mode (most likely code of its Allegro library). On a 386 (EFLAGS.AC cannot be set) it reads CR0 to look for a 387, and under a DPMI host that runs
programs at ring 3, as CWSDPMI does, that read is a general protection fault. One jump is made unconditional, so that the test is left out."""
import sys
d=bytearray(open(sys.argv[1],'rb').read()); k=bytes.fromhex('75510f20c25280e2ef'); assert d.count(k)==1,'not the BOOM.EXE this was made for'
d[d.find(k)]=0xEB; open(sys.argv[2],'wb').write(d)
