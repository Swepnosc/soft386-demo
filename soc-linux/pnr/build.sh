#!/bin/bash
# build.sh <name> [-noalu] [cpu.v ...]   synthesis for GW2AR-18; CPU files default to ../cpu-used, which also holds the microcode images
set -e; H="$(cd "$(dirname "$0")" && pwd)"; N=$1; shift; NA=""; [ "$1" = -noalu ] && { NA=-noalu; shift; }
B=${OUT:-$H/build}/$N; mkdir -p $B; C=("$@"); [ ${#C[@]} = 0 ] && C=($H/../cpu-used/*.v); C=($(realpath "${C[@]}")); rm -rf $B/src; cd $B
mkdir -p src; cp "${C[@]}" $H/../sim/cpu_wrap_t386.v $H/../rtl/*.v src/; cp $H/../bios/bios.hex .; for f in urom.hex drom.hex; do D=$(dirname "${C[0]}"); for d in $HEX $D $D/../build; do [ -f $d/$f ] && cp $d/$f . && break; done; done
cat > s.ys <<EOY
read_verilog -sv -DSYN -DUWORDS=2048 $DEFS $(cd $B; ls src/*.v | tr '\n' ' ')
# the script of synth_gowin written out, because "share" and "fsm" fail on this core (assertion in Yosys 0.72)
synth_gowin -family gw2a -top top $NA -no-rw-check -run :coarse
proc
flatten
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
opt_clean
synth_gowin -family gw2a -top top $NA -nowidelut -no-rw-check -run map_ram:
write_json out.json
tee -o stat.txt stat
EOY
${YOSYS:-yowasp-yosys} -q -l synth.log s.ys; python3 $H/summ.py stat.txt
