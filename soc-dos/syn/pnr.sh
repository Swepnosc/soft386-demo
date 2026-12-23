#!/bin/bash
# pnr.sh <name> [MHz] [seed]   place and route, then Fmax and the slices (CLS) used. Take nextpnr 0.11.1.89.post871.dev0: 0.11.1 leaves out the delay of LUT1 to LUT3
. "$(dirname "$0")/../env.sh"; cd "$OUT/$1"; F=${2:-54}; S=${3:-1}
$NPNR --json o.json --write p$S.json --device GW2AR-LV18QN88C8/I7 --vopt family=GW2A-18C --vopt cst="$H/syn/dos.cst" --freq $F --seed $S --timing-allow-fail > p$S.log 2>&1 || grep -m3 ERROR p$S.log
grep "Max freq.*'clk'" p$S.log | tail -1; python3 "$H/syn/cls.py" p$S.json
