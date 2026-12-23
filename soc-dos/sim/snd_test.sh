#!/bin/bash
# snd_test.sh   Sound data: every sample that DMA channel 1 delivers is compared with the memory it has to come from, address, byte and output. Half a minute.
# The other sound tests (t1.asm, SELFTEST) look at time, counters and interrupts only. DSB=<file> tries another dsb.v.
# Needs verilator 5, nasm, python3
. "$(dirname "$0")/../env.sh"; export OUT=$OUT/snd; mkdir -p "$OUT"; bash "$H/bios/sim/build.sh" > "$OUT/build.txt" || { cat "$OUT/build.txt"; exit 1; }
cd "$OUT"; nasm -f bin -o snd.bin "$H/sim/snd.asm" || exit 1; ./dosim -rom snd.bin -ms 100 -stop EE -dma samples.txt > run.txt; python3 -I "$H/sim/snd_check.py" samples.txt run.txt
