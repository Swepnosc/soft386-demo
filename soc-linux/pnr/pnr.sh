#!/bin/bash
# pnr.sh <name> [freq] [seed]   place, route and pack
H="$(cd "$(dirname "$0")" && pwd)"; cd ${OUT:-$H/build}/$1; F=${2:-54}; S=${3:-1}
${NPNR:-yowasp-nextpnr-himbaechel-gowin} --json out.json --write p$S.json --report r$S.json --device GW2AR-LV18QN88C8/I7 --vopt family=GW2A-18C --vopt cst=$H/top.cst --freq $F --seed $S > p$S.log 2>&1 || { grep -m5 "ERROR" p$S.log; exit 1; }
grep "Max freq" p$S.log | tail -2; grep -A40 "Device utilisation" p$S.log | grep -v " 0%" | head -20
gowin_pack -d GW2A-18C --mspi_as_gpio --sspi_as_gpio -o soc_s$S.fs p$S.json && ls -l soc_s$S.fs
