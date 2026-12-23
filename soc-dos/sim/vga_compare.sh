#!/bin/bash
# vga_compare.sh [mode name]   dvga against the register-level VGA of tang20k-pcxt, both compiled with cxxrtl. About 1 to 2 minutes a mode.
# One line of the reference is changed for the test: its latches load from the word that the data came from, as dvga's do.
. "$(dirname "$0")/../env.sh"; B=$OUT/vga; mkdir -p "$B"; cd "$B"; cp "$H"/sim/{cmp.cc,modes.h} "$H"/sim/vgaw.sv .
python3 - "$EXT/tang20k-pcxt/rtl/video/vga.sv" <<'EOP'
import sys
v=open(sys.argv[1]).read(); k="""            else if (mem_wr ? seq_oe : gc_oe)
                cpu_off[0] = 0;
"""
assert v.count(k)==1; open('vga_latch.sv','w').write(v.replace(k,k+"            if (!mem_wr) latch_off = cpu_off;\n"))
EOP
printf '%s\n' "read_slang --top vgaw $SL vga_latch.sv vgaw.sv" "hierarchy -top vgaw" proc flatten opt_clean "write_cxxrtl -g0 -O6 -namespace refv ref.cc" > a.ys; ys a.ys
printf '%s\n' "read_verilog -sv $H/rtl/dvga.v" "hierarchy -top dvga" proc flatten opt_clean "write_cxxrtl -g0 -O6 -namespace newv new.cc" > b.ys; ys b.ys
g++ -O2 -DNDEBUG -std=c++17 -I"$(cxr)" -o cmp cmp.cc 2>&1 | grep -m5 error; ./cmp "$@"
