#!/bin/bash
# all.sh <test.asm> <parts> <outdir> [who ...]   every part on every machine, four at a time
H="$(cd "$(dirname "$0")" && pwd)"; A=$1; N=$2; D=$3; shift 3; mkdir -p "$D"; for w in "${@:-qemu ours bochs}"; do for p in $(seq 0 $((N-1))); do echo "$w $p"; done; done | xargs -P 4 -L 1 sh -c "bash $H/run.sh \$0 $A \$1 $D/${A%.asm}_\$0_\$1.txt ${S:-20}" 2>&1 | grep -v "^$"
wc -l "$D"/${A%.asm}_*.txt | tail -20
