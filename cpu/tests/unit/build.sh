#!/bin/bash
# build.sh <main.cpp> <output> [verilog folder] [microcode folder]: like sim/build.sh, for a core in another folder (the mutants of mutate.py)
set -e; H="$(cd "$(dirname "$0")/../.." && pwd)"; src=$(realpath "$1"); out=$2; RTL=$(realpath "${3:-$H/rtl}"); UC=$(realpath "${4:-$H/ucode}"); d=${BDIR:-$H/build}; mkdir -p $d; cd $d; o=$d/v_$out
python3 $UC/uasmc.py $UC/t386.uasm -o $d --no-check > $o.uc
verilator -O3 --cc --build -j 4 --exe --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-WIDTH -Wno-UNOPTFLAT -Wno-CASEINCOMPLETE -Wno-BLKSEQ \
  -CFLAGS "-O2 -march=native -I$H/sim" -LDFLAGS "-lz" -DUWORDS=2048 $VDEF --top-module t386 $CORE --Mdir $o -o $out $H/sim/public.vlt $H/sim/seq_check.v $RTL/*.v ${CHECK:+$CHECK $H/sim/bind_check.v} $src > $o.log 2>&1 || { grep -E "rror" -A4 $o.log | head -40; exit 1; }
cp $o/$out $d/
