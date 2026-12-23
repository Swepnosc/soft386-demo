#!/bin/bash
# synth.sh <name> ["SND=0 OPL=0 PIC2=1 UART=1"]     HDMI_AUDIO=1 and CLK_64M8=1 in the environment pick those variants
# Yosys through pyosys, for GW2AR-18. The steps of synth_gowin are written out, because "share" and "fsm" fail on this core.
. "$(dirname "$0")/../env.sh"; N=$1; P=$2; B=$OUT/$N; mkdir -p "$B"; cd "$B"; R=$H/rtl
core_hex || exit 1; cp "$R"/set2to1.hex .; [ -f boot.hex ] || for i in $(seq 1024); do printf '%08x\n' $((i*2654435761%4294967296)); done > boot.hex   # stand-in when no boot.hex of ../bios/build.sh is in the folder
{ echo "read_verilog -sv -DSYN -DUWORDS=2048 ${HDMI_AUDIO:+-DHDMI_AUDIO} ${CLK_64M8:+-DCLK_64M8} $R/top_dos20k.v $R/dos_soc.v $R/dio.v $R/dmem.v $R/dvga.v $R/dsb.v $R/dvi.v $PERIPH $(core_v)"
case " $P " in *OPL=0*|*SND=0*) echo "read_verilog -sv $R/opl2_stub.v";; *) echo "read_slang --top opl2 $SL $(opl_files)";; esac
[ -n "$HDMI_AUDIO" ] && echo "read_slang --top dvia $SL $R/hdmia.sv $(ls $EXT/tang20k-pcxt/rtl/hdmi/*.sv | grep -v serializer | tr '\n' ' ')"
for p in $P; do echo "chparam -set ${p%%=*} ${p##*=} top"; done
cat <<EOY
synth_gowin -family gw2a -top top -no-rw-check -run :coarse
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
synth_gowin -family gw2a -top top -no-rw-check -nowidelut -run map_ram:
setundef -undriven -params -zero
hilomap -singleton -hicell VCC V -locell GND G
clean
write_json o.json
tee -o stat.txt stat
EOY
} > s.ys; ys s.ys && python3 "$H/syn/bud.py" o.json
