#!/bin/bash
# tests/run.sh [all|quick]: every test of the core that the machine can run, one line of result each. Work files go to build/.
# Needs verilator, nasm, python3. Optional, each step is skipped with a note when it is missing:
#   T386=<test386.asm checkout>       https://github.com/barotto/test386.asm (GPLv3, not included)
#   SST=<SingleStepTests/80386 checkout> https://github.com/SingleStepTests/80386 (real 386EX recordings, not included)
#   bochs                             apt install bochs (2.7), the reference of the random protected-mode cases
#   CORE="-GPW=17 -GLOCK=1"           the same tests on the core with 29 address bits and LOCK
for x in verilator nasm python3; do command -v $x > /dev/null || { echo "$x is needed and was not found" >&2; exit 1; }; done
H="$(cd "$(dirname "$0")/.." && pwd)"; cd "$H"; M=${1:-quick}; B=build; export CORE; mkdir -p $B/t; bad=0
say(){ printf '%-58s %s\n' "$1" "$2"; case "$2" in FAIL*) bad=1;; esac; }
CK=../bus/rtl/nb_check.v; [ -f $CK ] && export CHECK=$PWD/$CK
say "constants repeated in the modules" "$(python3 tests/const.py | paste -sd";" -)"
python3 ucode/test_uasm.py > $B/t/uasm 2>&1 && r="ok, all $(sed -n 's/^\([0-9]*\) mistakes, 0 failures/\1/p' $B/t/uasm) mistakes caught" || r="FAIL, $(grep -m1 -E '^FAIL|Error' $B/t/uasm | sed 's/^FAIL //' | cut -c1-200), see build/t/uasm"; say "microcode language: both notations, checks, fresh files" "$r"
for x in sys pm; do bash sim/build.sh sim/$x.cpp $x > $B/t/build.$x || { say "build $x" "FAIL, no simulator"; exit 1; }; done; say "microcode and simulator build" "ok, $(grep -o '[0-9]* of 2048' $B/t/build.sys) words"
( unset CHECK; bash sim/build.sh sim/sst.cpp sst > $B/t/build.sst )
cd $B
nasm -w-all -f bin ../tests/asm/irq.asm -o irq.bin
irq(){ ./sys -q -l irq.bin@0xF0000 -l irq.bin@0x1FF0000 -c 80000000 -irq $1 > t/irq.$1; }
for k in 1,3000 2,2200 3,1500; do irq $k & done; wait
for k in 1,3000 2,2200 3,1500; do grep -aq "result 00000000" t/irq.$k && r="ok, $(grep -ao 'raised.*' t/irq.$k)" || r=FAIL; say "work in ring 0, ring 3, V86 with random INTR and NMI ($k)" "$r"; done
grep -ah "contract violation" t/* > /dev/null 2>&1 && say "bus contract checker" FAIL || { [ -n "$CHECK" ] && say "bus contract checker" "ok, no violation" || say "bus contract checker" "skipped, ../bus/rtl/nb_check.v not found"; } 
for e in 0 1 2; do nasm -w-all -DEND=$e -f bin ../tests/asm/dbg.asm -o t/dbg$e.bin; ./sys -q -l t/dbg$e.bin@0xF0000 -l t/dbg$e.bin@0x1FF0000 -c 2000000 > t/dbg$e; done
n=$(grep -ac "^ok" t/dbg0); { grep -aq "result 00000000" t/dbg0 && ! grep -aq FAIL t/dbg0; } && r="ok, $n checks" || r="FAIL, see build/t/dbg0"; say "breakpoints, #NM and escapes without x87, LOCK" "$r"
nasm -w-all -f bin ../tests/asm/loop.asm -o t/loop.bin; ./sys -q -l t/loop.bin@0xF0000 -l t/loop.bin@0x1FF0000 -c 2000000 > t/loop
n=$(grep -ac "^ok" t/loop); { grep -aq "result 00000000" t/loop && ! grep -aq FAIL t/loop; } && r="ok, $n checks" || r="FAIL, see build/t/loop"; say "LOOP and JCXZ with address and operand size prefixes" "$r"
nasm -w-all -f bin ../tests/asm/divflags.asm -o t/divflags.bin; ./sys -q -l t/divflags.bin@0xF0000 -l t/divflags.bin@0x1FF0000 -c 4000000 > t/divflags
n=$(grep -ac "^ok" t/divflags); { grep -aq "result 00000000" t/divflags && ! grep -aq FAIL t/divflags; } && r="ok, $n groups, 4800 divisions" || r="FAIL, see build/t/divflags"; say "flags after DIV and IDIV as on a 386EX, #DE" "$r"
nasm -w-all -f bin ../tests/asm/queue.asm -o t/queue.bin; ./sys -q -l t/queue.bin@0xF0000 -l t/queue.bin@0x1FF0000 -c 2000000 > t/queue
{ grep -aq "result 00000000" t/queue && [ $(grep -ac "^ok" t/queue) = 4 ]; } && r="ok, $(grep -a "^ok" t/queue | awk '{print $2}' | sort -n | sed -n '1p;$p' | paste -sd- - | sed 's/-/ to /') old bytes behind a store" || r="FAIL, see build/t/queue"; say "prefetch queue of 16 bytes" "$r"
nasm -w-all -f bin ../tests/asm/popa.asm -o t/popa.bin; ./sys -q -l t/popa.bin@0xF0000 -l t/popa.bin@0x1FF0000 -c 2000000 > t/popa
{ grep -aq "result 00000000" t/popa && [ $(grep -ac "^ok" t/popa) = 4 ]; } && r="ok, 4 groups, 96 places" || r="FAIL, see build/t/popa"; say "registers after a fault inside POPA, POPAD" "$r"
[ $(cat t/dbg1 t/dbg2 | grep -ac "^SHUTDOWN") = 2 ] && r="ok, protected and real mode" || r=FAIL; say "LIDT with limit 0 and INT 3 shut the processor down" "$r"
if [ -n "$T386" ]; then
  rm -rf t/t386; mkdir -p t/t386; cp -r "$T386/src" t/t386/; sed -i.bak 's/^POST_PORT.*/POST_PORT equ 0x190/; s/^ROM128.*/ROM128 equ 1/; s/^TEST_UNDEF.*/TEST_UNDEF equ 1/; s/^OUT_PORT.*/OUT_PORT equ 0xE9/' t/t386/src/configuration.asm
  sed -i.bak '/^%macro testBittest[WD]Flags/,/^%endmacro/{s/PS_ARITH/PS_CF/; s/cmp ax, %5/cmp ax, (%5) \& PS_CF/;}' t/t386/src/tests/bit_m.asm       # CF alone after BT, BTC, BTR, BTS: the OF that test386 wants is not the one of a real 386
  (cd t/t386/src && nasm -w-all -i./ -f bin test386.asm -o ../test386.bin)
  c=11000000; [ $M = all ] && c=700000000
  ./sys -l t/t386/test386.bin@0xE0000 -l t/t386/test386.bin@0x1FE0000 -c $c > t/t386.out & P386=$!                # minutes, runs beside the rest
fi
if command -v bochs > /dev/null; then
  s="101 102 103 301 302"; n=1500; [ $M = all ] && s="$(seq 201 224) $(seq 301 316)"; [ -f t/vga.rom ] || python3 -c "
b=bytearray(32768);b[0]=0x55;b[1]=0xaa;b[2]=64;b[3]=0xcb;b[-1]=(-sum(b))&255;open('t/vga.rom','wb').write(b)"
  # seeds above 300 set breakpoints
  one(){ python3 ../tests/pm/gen.py $1 $2 t/pm$1.rom $([ $1 -gt 300 ] && echo dr) > /dev/null; cat > t/bochsrc$1 <<EOF
display_library: rfb, options="timeout=0"
cpu: model=pentium, count=1, ips=50000000, reset_on_triple_fault=0
megs: 32
romimage: file=$PWD/t/pm$1.rom
vgaromimage: file=$PWD/t/vga.rom
port_e9_hack: enabled=1
log: t/bochs$1.log
panic: action=fatal
error: action=ignore
info: action=ignore
debug: action=ignore
sound: waveoutdrv=dummy, waveindrv=dummy, midioutdrv=dummy
plugin_ctrl: unmapped=1, biosdev=0, speaker=0, extfpuirq=0, gameport=0, serial=0, parallel=0, iodebug=0
EOF
    echo c > t/dbg; timeout 60 bochs -q -f t/bochsrc$1 -rc t/dbg > t/pm$1.b 2> /dev/null < /dev/null; ./pm t/pm$1.rom t/pm$1.m -s $1 > t/pm$1.log
    python3 -I ../tests/pm/cmp.py t/pm$1.rom.json t/pm$1.b t/pm$1.m -v 3 > t/pm$1.txt; rm -f t/pm$1.b t/pm$1.m t/pm$1.rom; }
  rm -f t/pm*.txt; command -v timeout > /dev/null || timeout(){ perl -e 'alarm shift; exec @ARGV' "$@"; }
  export -f one $(declare -F timeout); w=$(($(echo $s | wc -w)*n)); echo $s | tr ' ' '\n' | xargs -P 4 -I{} bash -c "one {} $n"
  c=$(cat t/pm[0-9]*.txt | awk '/ cases, .* differ/{a+=$1;b+=$3} END{print a","b}'); k=$(cat t/pm[0-9]*.txt | grep "  known" | awk '{s+=$NF} END{print s+0}')
  [ "$c" = "$w,0" ] && r="ok, ${c%,*} cases, $k known differences" || r="FAIL, ${c#*,} of ${c%,*} cases differ, $w wanted, see build/t/pm*.txt"; say "random protected-mode cases against Bochs" "$r"
else say "random protected-mode cases" "skipped, no bochs"; fi
if [ -n "$SST" ]; then m=100; [ $M = all ] && m=4294967295; bash ../sim/sst.sh "$SST" $m > t/sst.txt; r=$(tail -1 t/sst.txt); say "SingleStepTests 80386, real mode ($m per opcode at most)" "$r"; say "  opcodes with a difference (see README)" "$(cat sst.out.* | awk '/FAIL/{print $1}' | sort | paste -sd' ' -)"
else say "SingleStepTests 80386" "skipped, set SST"; fi
if [ -n "$T386" ]; then wait $P386
  p=$(grep -a -o "^POST .." t/t386.out | tail -1); sed -n '/POST EE/,/POST FF/p' t/t386.out | grep -a -v "^POST\|TIMEOUT\|^HLT" > t/ee; n=$(wc -l < t/ee)
  w=$(wc -l < "$T386/test386-EE-reference.txt"); r="FAIL at $p, $n result lines of $w"
  if [ $M = all ]; then [ "$p" = "POST FF" ] && cmp -s "$T386/test386-EE-reference.txt" t/ee && r="ok, reached $p, all $n result lines are equal"          # the whole program and every line
  else [ "$p" = "POST EE" -o "$p" = "POST FF" ] && [ $n -gt 0 ] && head -n $n "$T386/test386-EE-reference.txt" | cmp -s - t/ee && r="ok, reached $p, the first $n of $w result lines are equal"; fi; say "test386.asm" "$r"
else say test386.asm "skipped, set T386"; fi
grep -aq "start violation" t/* sst.out.* 2> /dev/null && r="FAIL, $(grep -al 'start violation' t/* sst.out.* 2> /dev/null | head -3 | paste -sd' ' -)" || r=ok; say "every instruction and event that is marked as started does start" "$r"   # sim/seq_check.v
bash ../tests/unit/run.sh $([ $M = all ] && echo full || echo quick) || bad=1   # corner cases of every instruction form, tests/unit/README.md
exit $bad
