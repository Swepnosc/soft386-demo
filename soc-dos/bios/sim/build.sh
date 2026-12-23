#!/bin/bash
# build.sh [OPL=1] [PIC2=1] [UART=1]   Verilate dos_soc with dosim.cpp into $OUT/dosim (plus the option names)
# DSB=<file> in the environment takes another sound card than ../../rtl/dsb.v
# PGO=<card image> in the environment: the compiler first watches a run of that image (it types "selftest") and then compiles again; about 1.5 times as fast, for the long runs
set -e; . "$(dirname "$0")/../../env.sh"; B=$H; P=""; N=dosim; OPL=0; for a in "$@"; do case $a in OPL=1) OPL=1; N=$N-opl;; *) P="$P -G$a"; N=$N-$(echo ${a%=*} | tr A-Z a-z);; esac; done
O=$OUT/v_$N; mkdir -p "$O"; cd "$O"; core_hex; cp "$B"/rtl/set2to1.hex .; for i in $(seq 1024); do echo 0; done > boot.hex
R="$B/rtl/dos_soc.v $B/rtl/dio.v $B/rtl/dmem.v $B/rtl/dvga.v ${DSB:-$B/rtl/dsb.v} $PERIPH $(core_v)"; [ $OPL = 1 ] && R="$(opl_files) $R" || R="$R $B/rtl/opl2_stub.v"
make_it() { verilator -O3 --cc --build -j 4 --exe --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-MULTIDRIVEN -DUWORDS=2048 --timescale 1ns/1ps -GINIT_US=2 -GOPL=$OPL $P --top-module dos_soc \
  -CFLAGS "-O3 -march=native $1" ${1:+-LDFLAGS "$1"} --Mdir "$O/obj" -o "$N" "$B/bios/sim/public.vlt" $R "$B/bios/sim/dosim.cpp" > build.log 2>&1 || { grep -E "rror" -A4 build.log | head -40; exit 1; }; }
if [ -n "$PGO" ]; then rm -rf obj prof; make_it "-fprofile-update=single -fprofile-generate=$O/prof"; printf 'wait C:\\>\ntype selftest\\r\nwaitgfx\nsleep 200\nquit\n' > pgo.s
  ./obj/$N -rom "${BIN:-$OUT/bios}/bootrom.bin" -sd "$PGO" -ms 1600 -script pgo.s > pgo.log; rm -r obj; make_it "-fprofile-use=$O/prof -Wno-missing-profile"; else make_it; fi
cp set2to1.hex urom.hex drom.hex boot.hex "$OUT/"; cp "obj/$N" "$OUT/"; echo "$OUT/$N"
