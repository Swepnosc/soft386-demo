#!/usr/bin/env python3
"""ucode.py [DIR] : not a source any more. The microcode is t386.uasm with decode.uasm, and uasmc.py assembles it. This file only passes the call on, for scripts
that still say ucode.py."""
import os, sys
H=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,H)
import uasmc
if __name__=='__main__': sys.exit(uasmc.main([H+'/t386.uasm','-o',sys.argv[1] if len(sys.argv)>1 else '.']))
