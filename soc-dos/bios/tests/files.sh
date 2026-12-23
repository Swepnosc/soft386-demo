#!/bin/bash
# files.sh <disk.img> <outdir> [name:dosim options ...]   DOS copies, renames and deletes files on the RTL machine; the card is checked here afterwards
. "$(dirname "$0")/../../env.sh"; H=$H/bios/tests; I=$1; O=$2; shift 2; SIM=${SIM:-$OUT}; BIN=${BIN:-$OUT/bios}; mkdir -p "$O"; O=$(cd "$O" && pwd); export MTOOLS_SKIP_CHECK=1
cp "$I" "$O/in.img"; sed 's/$/\r/' "$H/files.bat" > "$O/FILES.BAT"; mcopy -o -i "$O/in.img@@1048576" "$O/FILES.BAT" ::/
printf 'wait C:\\>\ntype files\\r\nwait FILES DONE\nsleep 150\ntext\nquit\n' > "$O/s"
one() { n=${1%%:*}; o=${1#*:}; (cd "$SIM"; ./dosim -rom "$BIN/bootrom.bin" -sd "$O/in.img" -sdout "$O/$n.img" -ms 20000 -script "$O/s" $o > "$O/$n.log")
 R=$O/$n.d; mkdir -p "$R"; mcopy -n -s -i "$O/$n.img@@1048576" '::/T' ::/COMMAND.COM ::/KERNEL.SYS ::/FDOS "$R/"; dd if="$O/$n.img" of="$O/$n.fat" bs=1M skip=1 status=none
 cat "$R/COMMAND.COM" "$R/KERNEL.SYS" > "$R/b"; cat "$R/b" "$R/b" > "$R/d"; { cmp "$R/COMMAND.COM" "$R/T/A.COM" && cmp "$R/d" "$R/T/D.BIN" && diff -r "$R/FDOS" "$R/T/F" && grep -q "hello from the m386" "$R/T/HELLO.TXT" && [ ! -e "$R/T/C.BIN" ] && echo "$n: files equal"; } || echo "$n: FILES DIFFER"
 echo "$n: $(fsck.fat -n "$O/$n.fat" | tail -1)"; echo "$n: $(grep -a '^end' "$O/$n.log")"; rm "$O/$n.fat"; }
for v in "$@"; do one "$v" & done; wait
