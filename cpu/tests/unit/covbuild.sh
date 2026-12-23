#!/bin/bash
# covbuild.sh <main.cpp> <out> [rtl]: a simulator that counts what it executes (cov.h), in build/cov
set -e; U="$(cd "$(dirname "$0")" && pwd)"; H=$U/../..; B=$H/build/cov; mkdir -p $B/sim; cp $H/sim/*.h $H/sim/public.vlt $U/cov.h $B/sim/; cp $1 $B/sim/$2.cpp
sed -i.bak 's/^#define R(x)/#include "cov.h"\n#define R(x)/; s|    // sample outputs before the edge|    cov.tick(root);|' $B/sim/core.h; grep -q "cov.tick" $B/sim/core.h
python3 $H/ucode/uasmc.py $H/ucode/t386.uasm -o $B --no-check > /dev/null
verilator -O3 --cc --build -j 4 --exe --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-WIDTH -Wno-UNOPTFLAT -Wno-CASEINCOMPLETE -Wno-BLKSEQ -CFLAGS "-O2 -march=native -I$B/sim" \
  -LDFLAGS "-lz" -DUWORDS=2048 --top-module t386 --Mdir $B/v_$2 -o $2 $B/sim/public.vlt $U/cov.vlt ${3:-$H/rtl}/*.v $B/sim/$2.cpp > $B/$2.log 2>&1 || { grep -E "rror" -A4 $B/$2.log | head -30; exit 1; }
cp $B/v_$2/$2 $B/
