#!/bin/bash
# pnr.sh <name> [freq] [seed]: place and route with nextpnr. NPNR=<command> picks the version. nextpnr 0.11.1 itself is no good for Fmax: it has no delays for LUT1 to LUT3
# on this chip and reports far too much. Take yowasp-nextpnr-himbaechel-gowin 0.11.1.89.post871.dev0 or later
H="$(cd "$(dirname "$0")" && pwd)"; f=${2:-110}; s=${3:-1}; cd ${OUT:-$H/../build/syn}/$1
P=${NPNR:-yowasp-nextpnr-himbaechel-gowin}; $P --version 2>&1 | grep -q "nextpnr-0\.11\.1)" && echo "warning: nextpnr 0.11.1 does not time LUT1 to LUT3, the Fmax is far too high; set NPNR to 0.11.1.89.post871 or later" >&2
$P --json out.json --write p$s.json --device GW2AR-LV18QN88C8/I7 --vopt family=GW2A-18C --vopt cst=top.cst --freq $f --seed $s --timing-allow-fail --report r$s.json $NARG > p$s.log 2>&1
echo "$1 seed $s $(grep 'Max freq' p$s.log | tail -1 | sed 's/.*clk.*: //') $(python3 $H/cls.py p$s.json 2>/dev/null)"; grep -m2 ERROR p$s.log
