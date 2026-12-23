#!/bin/bash
# build.sh <main.cpp> <output>: Verilate the core with one C++ main. CORE="-GPW=17 -GLOCK=1" builds it with 29 address bits and LOCK
set -e; cd "$(dirname "$0")/.."; o=build/v_$2; mkdir -p build
python3 ucode/uasmc.py ucode/t386.uasm --rtl rtl -o build                  # stops here on a mistake in the microcode or a constant that rtl/ has otherwise
verilator -O3 --cc --build -j 4 --exe --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-WIDTH -Wno-UNOPTFLAT -Wno-CASEINCOMPLETE -Wno-BLKSEQ \
  -CFLAGS "-O2 -march=native -I$PWD/sim" -LDFLAGS "-lz" -DUWORDS=2048 --top-module t386 $CORE --Mdir $o -o $2 sim/public.vlt sim/seq_check.v rtl/*.v ${CHECK:+$CHECK sim/bind_check.v} $PWD/$1 > $o.log 2>&1 || { grep -E "rror" -A4 $o.log | head -40; exit 1; }
cp $o/$2 build/
