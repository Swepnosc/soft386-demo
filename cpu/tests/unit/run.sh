#!/bin/bash
# tests/unit/run.sh [quick|full] [rtl folder] [microcode folder]: corner cases of the t386 core, one line of result each. Work files go to build/unit/.
# quick: directed tests and 1 of 3 of the generated cases, about a minute on 4 cores. full: every generated case with two seeds and interrupts at every clock of a
# sample, about 5 minutes. Needs verilator, nasm, python3 and bochs 2.7 (the reference).
#   MIX=1   block RAM that gives a mixture of the old and the new word when one port reads what the other one writes (UG285E does not allow that access)
for x in verilator nasm python3; do command -v $x > /dev/null || { echo "$x is needed and was not found" >&2; exit 1; }; done
U="$(cd "$(dirname "$0")" && pwd)"; H="$(cd "$U/../.." && pwd)"; M=${1:-quick}; RTL=$(realpath "${2:-$H/rtl}"); UC=$(realpath "${3:-$H/ucode}"); B=$H/build/unit; mkdir -p $B; bad=0; export U B
say(){ printf '%-66s %s\n' "$1" "$2"; case "$2" in FAIL*) bad=1;; esac; }
if [ -n "$MIX" ]; then mkdir -p $B/mixrtl; cp $RTL/*.v $B/mixrtl/; python3 $U/mixram.py $B/mixrtl/t386_prims.v || exit 1; RTL=$B/mixrtl; fi
for x in "sys $H/sim/sys.cpp" "unit $U/unit.cpp" "a20 $U/a20.cpp"; do set -- $x; BDIR=$B bash $U/build.sh $2 $1 $RTL $UC > $B/build.$1 || { say "build $1" FAIL; cat $B/build.$1; exit 1; }; done; say "microcode and simulator build" "ok, $(grep -o '[0-9]* of 2048' $B/v_unit.uc) words"
cd $B; dir(){ nasm -w-all $4 -f bin $U/$1.asm -o $1.bin || { say "$3" "FAIL, nasm"; return; }; w=0; k=0; for l in 1,1,1 5,1,3 9,3,25; do ./$2 -q -l $1.bin@0xF0000 -l $1.bin@0x1FF0000 -c 80000000 -lat $l > $1.$l.txt & done; wait
  for l in 1,1,1 5,1,3 9,3,25; do n=$(grep -ac "^ok" $1.$l.txt); f=$(grep -ac "^FAIL" $1.$l.txt); k=$((k+n)); w=$((w+f)); grep -aq "result" $1.$l.txt || w=$((w+1)); done
 [ $w = 0 ] && say "$3" "ok, $((k/3)) cases with 3 memory timings" || say "$3" "FAIL, $w of $((k+w)), see build/unit/$1.*.txt"; }
# sim/seq_check.v watches every simulation: an event that is marked as taken has to start its handler
start(){ grep -aq "start violation" *.txt *.irq u*.log 2> /dev/null && say "every instruction and event that is marked as started does start" "FAIL, $(grep -al 'start violation' *.txt *.irq u*.log | head -3 | paste -sd' ' -)" || say "every instruction and event that is marked as started does start" "ok"; }
dir ipf sys "instruction cut by a missing page: CR2"; dir smc sys "relative jump right behind a write to its target"; dir xlt sys "relative jump right behind a change of its page"
dir ud sys "encodings that a 386 does not have"; dir pg sys "page protection, error codes, A and D bits"; dir inh sys "INTR and NMI behind STI, MOV SS and POP SS"
dir split sys "write over a page border into a missing page"; dir a20 a20 "relative jump right behind port 92h (A20)"
dir evj sys "debug exceptions, NMI and INTR in front of a relative jump" $([ $M = full ] && echo -DALL)
one(){ s=$1; i=$2; n=$3; o=$B/u$s.$i; python3 $U/ugen.py $o.rom -part $i/$n -s $s > $o.gen || { echo "gen $o" > $o.txt; return; }; bash $U/bochs.sh $o.rom $o.b > $o.blog 2>&1; ./unit $o.rom $o.m -s $((s+7)) > $o.log; python3 $U/ucmp.py $o.rom.json $o.b $o.m -g > $o.txt; [ "$4" = irq ] && ./unit $o.rom /dev/null -s 3 -irq 5,23 > $o.irq; [ -s $o.txt ] && grep -q " 0 differ;" $o.txt && ! grep -q WANTED $o.txt && rm -f $o.rom $o.b $o.m; true; }
export -f one; rm -f u*.txt u*.irq u*.gen u*.log
command -v bochs > /dev/null || { say "every instruction form on its corners against Bochs" "skipped, no bochs"; start; exit $bad; }
if [ $M = full ]; then for s in 1 2; do for i in $(seq 0 11); do echo $s $i 12 $([ $s = 1 ] && echo irq); done; done; else for i in 0 1 2 3; do echo 9 $i 12; done; fi | xargs -P 4 -L1 bash -c 'one $0 $1 $2 $3'
c=$(cat u*.txt | awk '/ cases, .* differ/{a+=$1;b+=$3} END{print a","b}'); k=$(cat u*.txt | grep "  known" | awk '{s+=$NF} END{print s+0}'); w=$(cat u*.gen | awk '{s+=$1} END{print s}')
[ "$c" = "$w,0" ] && r="ok, ${c%,*} cases, $k known differences" || r="FAIL, ${c#*,} of ${c%,*} cases differ, $w wanted, see build/unit/u*.txt"; say "every instruction form on its corners against Bochs" "$r"
[ $M = full ] && { grep -q "[1-9][0-9]* runs differ\|SHUT\|HANG\|dead" u*.irq && r="FAIL, see build/unit/u*.irq" || r="ok, $(cat u*.irq | awk '{for(i=1;i<NF;i++) if($(i+1)~/^interrupts/) s+=$i} END{print s}') interrupts"; say "INTR and NMI at every clock of a sample of the cases" "$r"; }
start; exit $bad
