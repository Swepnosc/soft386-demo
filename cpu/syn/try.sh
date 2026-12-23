#!/bin/bash
# try.sh <name> [seeds]: synthesize the core and place it (no routing) for a quick timing estimate. TOP=top_full.v takes t386_core with every bus feature
cd "$(dirname "$0")"; n=$1; shift; ${NPNR:-yowasp-nextpnr-himbaechel-gowin} --version 2>&1 | grep -q "nextpnr-0\.11\.1)" && echo "warning: this nextpnr reports far too high an Fmax, see pnr.sh" >&2; mkdir -p ../build; python3 ../ucode/uasmc.py ../ucode/t386.uasm --rtl ../rtl -o ../build > /dev/null || exit 1; bash build.sh $n ../build ../rtl/*.v $([ "$TOP" = top_full.v ] && echo ../../bus/rtl/t386_memmap.v) ${TOP:-top.v} 2>&1 | tail -1
for s in ${*:-1 2 3}; do (NARG=--no-route bash pnr.sh $n 110 $s > /dev/null 2>&1; echo "seed $s $(grep 'Max freq' ../build/syn/$n/p$s.log | tail -1 | sed 's/.*clk.*: //')") & done; wait
