#!/bin/bash
# bochs.sh <rom> <out>: the image on Bochs 2.7. Its records are what the image writes to port E9h
command -v timeout > /dev/null || timeout(){ perl -e 'alarm shift; exec @ARGV' "$@"; }
r=$(realpath $1); case $2 in /*) o=$2;; *) o=$PWD/$2;; esac; d=$(mktemp -d); python3 -c "
b=bytearray(32768);b[0]=0x55;b[1]=0xaa;b[2]=64;b[3]=0xcb;b[-1]=(-sum(b))&255;open('$d/vga.rom','wb').write(b)"
cat > $d/rc <<X
display_library: rfb, options="timeout=0"
cpu: model=pentium, count=1, ips=50000000, reset_on_triple_fault=0
megs: 32
romimage: file=$r
vgaromimage: file=$d/vga.rom
port_e9_hack: enabled=1
log: $d/log
panic: action=fatal
error: action=ignore
info: action=ignore
debug: action=ignore
sound: waveoutdrv=dummy, waveindrv=dummy, midioutdrv=dummy
plugin_ctrl: unmapped=1, biosdev=0, speaker=0, extfpuirq=0, gameport=0, serial=0, parallel=0, iodebug=0
X
echo c > $d/dbg
[ -n "$RAW" ] && { timeout ${T:-100} bochs -q -f $d/rc -rc $d/dbg > $o 2> $d/err < /dev/null; rm -rf $d; exit; }   # another image: no check
for i in 1 2 3; do timeout ${T:-100} bochs -q -f $d/rc -rc $d/dbg > $o 2> $d/err < /dev/null; tail -c 40 $o > /dev/null; grep -aq "^" $o && python3 -I - $o <<'P' && break
import sys                                                           # a complete run ends with the mark of a last record; a crashed Bochs is run again
b=open(sys.argv[1],'rb').read(); sys.exit(0 if b.rfind(b'\xff\xff\xff\xff')>len(b)-4000 and len(b)>100 else 1)
P
echo "bochs run $i of $1 not complete, again" >&2; done; grep -a "PANIC\|panic" $d/log | head -3; rm -rf $d
