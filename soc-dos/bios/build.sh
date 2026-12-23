#!/bin/bash
# build.sh [outdir]   assembles the BIOS: dosbios.bin (for the card or the flash), boot.hex (the ROM in the FPGA), and pc/ (the test build for Bochs and QEMU)
set -e; H="$(cd "$(dirname "$0")" && pwd)"; O=${1:-$H/bin}; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; mkdir -p "$O/pc"; O="$(cd "$O" && pwd)"; cd "$H/src"
D="$DEF -DDATE_BCD=0x${BDATE_DM:-22122620} -DDATE_US='12/22/26'"      # the date the clock starts with: day month year century, BCD
nasm -f bin $DEF -o "$T/v" -l "$O/vbios.lst" vbios.asm; nasm -f bin -o "$T/r" bootrom.asm
for p in "" pc; do nasm -f bin ${p:+-DPC} $D -o "$T/b" -l "$O/$p/bios.lst" bios.asm 2>&1 | grep -v "^$" || true; [ -s "$T/b" ] || exit 1; python3 -I "$H/tools/mkrom.py" "$T/v" "$T/b" "$T/r" "$O/$p"; done
rm -f "$O"/pc/{boot.hex,bootrom.bin,dosbios.bin}; ls -l "$O" | awk 'NR>1{print $5,$9}'
