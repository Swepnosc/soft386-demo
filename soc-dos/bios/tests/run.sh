#!/bin/bash
# run.sh <bochs|qemu|ours|soc> <test.asm> <part> <out.txt> [seconds]   runs one part of a test program and keeps what it prints on port E9h.
#   bochs: Bochs with its own BIOS and the LGPL VGABios   qemu: QEMU with SeaBIOS and SeaVGABIOS
#   ours:  QEMU (isapc) with our BIOS, the -DPC build     soc:  the whole machine in RTL (dosim), our BIOS from the flash
W=$1; A=$2; P=$3; O=$4; S=${5:-20}; . "$(dirname "$0")/../../env.sh"; H=$H/bios/tests; BIN=${BIN:-$OUT/bios}; SIM=${SIM:-$OUT}; [ $W = bochs ] && DEFS="$DEFS -DNO07"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT
command -v timeout > /dev/null || timeout(){ perl -e 'alarm shift; exec @ARGV' "$@"; }
nasm -f bin -I"$H/" ${DEFS} -o "$T/t.img" "$H/$A" || exit 1
printf "\\x$(printf %02x $P)" | dd of="$T/t.img" bs=1 seek=$((0x403)) conv=notrunc 2>/dev/null; truncate -s $((16*63*512*20)) "$T/t.img"
case $W in
bochs) cat > "$T/rc" <<E2
megs: 32
romimage: file=/usr/share/bochs/BIOS-bochs-legacy
vgaromimage: file=/usr/share/vgabios/vgabios.bin
display_library: rfb, options="timeout=0"
ata0-master: type=disk, path="$T/t.img", mode=flat, cylinders=20, heads=16, spt=63
boot: disk
port_e9_hack: enabled=1
log: $T/log
speaker: enabled=0
E2
 echo c > "$T/in"; timeout $S bochs -q -f "$T/rc" -rc "$T/in" > "$T/o" 2>&1 & B=$!
 for i in $(seq $((S*5))); do sleep 0.2; grep -aq "END" "$T/o" && break; kill -0 $B 2>/dev/null || break; done; pkill -P $B 2>/dev/null; kill $B 2>/dev/null; grep -a -v "^00000\|^====*$\|^  *Bochs\|^Next at\|^<bochs\|Build\|Compiled" "$T/o" > "$O"; [ -s "$O" ] || tail -5 "$T/log";;
qemu|ours) X="-M pc -vga std"; [ $W = ours ] && { mkdir "$T/r"; cp "$BIN/pc/bios.rom" "$T/r/bios.bin"; X="-M isapc -cpu 486 -vga std -bios $T/r/bios.bin -device loader,file=$BIN/pc/vbios.rom,addr=0xC0000,force-raw=on"; }
 qemu-system-i386 $X -m 8 -display none -no-reboot -drive file="$T/t.img",format=raw,if=ide -debugcon file:"$T/o" -monitor unix:"$T/mon",server,nowait -serial none -parallel none 2>/dev/null & B=$!
 for i in $(seq $((S*5))); do sleep 0.2; grep -aq "END" "$T/o" 2>/dev/null && break; done; kill $B 2>/dev/null; wait $B 2>/dev/null; cp "$T/o" "$O";;
soc) python3 -I -c "import sys; open(sys.argv[2],'wb').write(b'\xff'*0xE0000+open(sys.argv[1],'rb').read())" "$BIN/dosbios.bin" "$T/flash"
 (cd "$SIM" && timeout $S ./dosim -rom "$BIN/bootrom.bin" -flash "$T/flash" -sd "$T/t.img" -ms ${MS:-60000} -stop FF ${EXTRA} > "$T/o"); grep -a -v "POST\|^end " "$T/o" > "$O"; grep -a "^end\|SDRAM\|SD " "$T/o" >&2;;
esac
