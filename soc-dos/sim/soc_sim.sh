#!/bin/bash
# soc_sim.sh <t1|t2> <milliseconds> [picture prefix]    the whole machine with an SDRAM model that checks the timing rules.
# Prints a line at every POST code with the clocks since the last one; writes each frame as a ppm. t2 needs OPL=1 in the environment to hear the note.
. "$(dirname "$0")/../env.sh"; T=$1; B=$OUT/soc${OPL:+_opl}; mkdir -p "$B"; cd "$B"; R=$H/rtl; core_hex || exit 1; cp "$R"/set2to1.hex "$H"/sim/soc_tb.cc .; for i in $(seq 1024); do echo 0; done > boot.hex
{ echo "read_verilog -sv -DUWORDS=2048 $R/dos_soc.v $R/dio.v $R/dmem.v $R/dvga.v $R/dsb.v $PERIPH $(core_v)"
if [ -n "$OPL" ]; then echo "read_slang --top opl2 $SL $(opl_files)"; else echo "read_verilog -sv $R/opl2_stub.v"; fi
printf '%s\n' "chparam -set INIT_US 2 dos_soc" "hierarchy -top dos_soc" proc flatten opt_clean "write_cxxrtl -g0 -O6 soc.cc"; } > s.ys; ys s.ys
g++ -O2 -DNDEBUG -std=c++17 -I"$(cxr)" -o soc_tb soc_tb.cc 2>&1 | grep -m5 error
nasm -f bin -I"$H/sim/" -o $T.bin "$H/sim/$T.asm" && ./soc_tb $T.bin "$2" $3
