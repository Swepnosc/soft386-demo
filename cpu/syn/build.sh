#!/bin/bash
# build.sh <name> <dir with urom.hex, drom.hex> <verilog files>: synthesis for GW2AR-18 with Yosys. The core is ../rtl/*.v
# SEED=<n> renames and reorders the cells before mapping: the spread over seeds is the noise of the mapper. FLAT= keeps the modules apart, for the area of each
set -e; H="$(cd "$(dirname "$0")" && pwd)"; N=$1; HEX=$2; shift 2; B=${OUT:-$H/../build/syn}/$N; mkdir -p $B/src; rm -f $B/src/*; cp "$@" $B/src/; cp $HEX/urom.hex $HEX/drom.hex $B/; cp $H/top.cst $B/; cd $B
cat > s.ys <<EOY
read_verilog -sv -DSYN -DUWORDS=${UWORDS:-2048} $DEFS $(ls src/*.v | tr '\n' ' ')
# the script of synth_gowin written out, because "share" and "fsm" stop with an assertion in Yosys 0.72 on this kind of code
synth_gowin -family gw2a -top top $NA -no-rw-check -run :coarse
proc
${FLAT-flatten}
tribuf -logic
deminout
opt_expr
opt_clean
opt -nodffe -nosdff
opt
wreduce
peepopt
opt_clean
techmap -map +/mul2dsp.v -D DSP_A_MAXWIDTH=18 -D DSP_B_MAXWIDTH=18 -D DSP_A_MINWIDTH=8 -D DSP_B_MINWIDTH=8 -D DSP_NAME=\$__MUL18X18
chtype -set \$mul t:\$__soft_mul
techmap -map +/gowin/dsp_map.v
alumacc
opt
memory -nosat -nomap -no-rw-check
${SEED:+rename -scramble-name -seed $SEED
sort}
opt_clean
synth_gowin -family gw2a -top top $NA -nowidelut -no-rw-check -run map_ram:
write_json out.json
tee -o stat.txt stat
EOY
${YOSYS:-yowasp-yosys} -q -l synth.log s.ys; python3 $H/summ.py stat.txt
