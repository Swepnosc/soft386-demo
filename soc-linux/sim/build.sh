#!/bin/bash
# build.sh z386|t386|lock [cpu dir]  -> obj_<name>/sim   (CLKHZ=40500000 for the slower build; lock = t386 against the reference, needs build_refemu.sh first)
set -e; cd "$(dirname "$0")"; N=$1
if [ $N = z386 ]; then Z=${2:-${Z386:?set Z386 to a checkout of https://github.com/nand2mario/z386}}; CPU="-I$Z $Z/z386_pkg.sv $(ls $Z/*.sv | grep -v 'z386_pkg\|alu_alt') cpu_wrap_z386.sv"; TOPX="+define+NOICACHE=0"; else C=${2:-../cpu-used}; CPU="$(ls $C/*.v) cpu_wrap_t386.v"; fi
MAIN=sim_soc.cpp; if [ $N = lock ]; then T=${TINY386:?set TINY386 to a checkout of https://github.com/hchunhui/tiny386 (commit 10003c3)}; B=${TMPDIR:-/tmp}/refemu_build; gcc -O2 -w -I$B -I$T -c reflib.c -o $B/reflib.o; MAIN="dut_t386.vlt lockstep.cpp $B/reflib.o"; fi
rm -f ${OBJ:-obj_$N}/sim
verilator --cc --exe --build -j 4 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-WIDTH -Wno-UNOPTFLAT -Wno-CASEINCOMPLETE -Wno-PINMISSING -Wno-MULTIDRIVEN -Wno-lint -Wno-style -DUWORDS=2048 -DCLKHZ=${CLKHZ:-54000000} -CFLAGS "-O2 -march=native -I$PWD -DCLKHZ=${CLKHZ:-54000000}" --Mdir ${OBJ:-obj_$N} --top-module tb_soc -o sim \
  $CPU ../rtl/soc.v ../rtl/periph.v ../rtl/sdram.v tb_soc.v sdram_model.v flash_model.v $MAIN $XTRA
