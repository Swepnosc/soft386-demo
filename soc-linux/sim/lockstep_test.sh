#!/bin/bash
# lockstep_test.sh [cpu dir]   Does the comparison of lockstep.cpp work? The machine boots with the core as it is and with one mistake at a time in a copy of it:
#   flag       CF is wrong after a shift or rotate by 5
#   register   bit 7 of the result is wrong after a shift or rotate by 5
# The core as it is has to run without a difference, each mistake has to stop the run with FIRST DIFFERENCE and the right kind of value. About a minute and a half on 4 cores.
# (An earlier lockstep.cpp had its comparison behind a comment on the same line. It passed every boot, and nothing told.)
# Needs verilator, gcc, python3 and TINY386=<dir>, see build_refemu.sh. Leaves refemu and obj_lockt_* in this folder
H="$(cd "$(dirname "$0")" && pwd)"; C="$(cd "${1:-$H/../cpu-used}" && pwd)"; W=$(mktemp -d); trap 'rm -r "$W"' EXIT; export TMPDIR=$W; MAX=${MAX:-30000000}
bash "$H/build_refemu.sh" > "$W/ref.log" 2>&1 || { cat "$W/ref.log"; exit 1; }
python3 -c "open('$W/flash.img','wb').write(b'\xff'*0x100000+open('$H/../boot/images/t386-linux-disk.img','rb').read())"
one(){ n=$1; mkdir "$W/$n"; cp "$C"/*.v "$C"/*.hex "$H/../bios/bios.hex" "$W/$n/"
  if [ $n != none ]; then python3 - "$W/$n/t386_muldiv.v" $n <<'P' || return 1
import sys
p,n=sys.argv[1:]; s=open(p).read(); a,b={'flag':('assign sh_cf= ','assign sh_cf= m5 ^ ('),'register':('assign shr_res= ','assign shr_res= {24\'d0,m5,7\'d0} ^ (')}[n]
i=s.index(a); assert s.count(a)==1; e=s.index(';',i); open(p,'w').write(s[:i]+"reg m5; always @(posedge clk) if(goSH) m5<=(B[4:0]==5'd5);\n"+b+s[i+len(a):e]+')'+s[e:])
P
  fi; OBJ=obj_lockt_$n bash "$H/build.sh" lock "$W/$n" > "$W/$n.log" 2>&1 || { tail -5 "$W/$n.log"; return 1; }
  cd "$W/$n"; "$H/obj_lockt_$n/sim" +flash="$W/flash.img" +bios="$H/../bios/bios.bin" +max=$MAX "+until=no such text" > /dev/null 2> "$W/$n.txt"; }
for n in none flag register; do one $n & done; wait; bad=0
say(){ printf '%-10s %s\n' "$1" "$2"; }
r=$(grep -a "^\[lockstep\]" "$W/none.txt" | tail -1); case "$r" in "[lockstep] OK"*) say none "ok, ${r#*OK: }";; *) say none "FAIL, ${r:-no result}"; bad=1;; esac
for n in flag register; do r=$(grep -a "FIRST DIFFERENCE" "$W/$n.txt" | sed 's/^\[lockstep\] //'); [ $n = flag ] && k='clock [0-9]*: flags .*[13579bdf])$' || k='clock [0-9]*: e[a-ds][xpi]$'
  echo "$r" | grep -q "$k" && say $n "ok, $r" || { say $n "FAIL, ${r:-not noticed: $(grep -a "^\[lockstep\]" "$W/$n.txt" | tail -1)}"; bad=1; }; done; exit $bad
