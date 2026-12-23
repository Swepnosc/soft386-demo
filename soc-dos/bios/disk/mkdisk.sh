#!/bin/bash
# mkdisk.sh <out.img> [extra files or folders for C:\ ...]     the SD card image: MBR, BIOS in sectors 1-193, FAT16 partition with FreeDOS.
# Needs nasm, mtools and the FreeDOS packages (get_freedos.sh). MB=64 sets the size, SKIP=2 the seconds the kernel waits for F5 and F8,
# EMS=1 loads JEMM386 in place of UMBM (upper memory and EMS; never both, since they would share the range).
set -e; H="$(cd "$(dirname "$0")" && pwd)"; FD=${FD:-$HOME/freedos}; BIN=${BIN:-$H/../bin}; OUTF=$1; shift; MB=${MB:-64}; SKIP=${SKIP:-2}
T=$(mktemp -d); trap 'rm -r "$T"' EXIT; export MTOOLS_SKIP_CHECK=1
nasm -f bin -o "$T/mbr" "$H/mbr.asm"; nasm -f bin -DISFAT16 -i"$FD/kernel/SOURCE/KERNEL/boot/" -o "$T/boot" "$FD/kernel/SOURCE/KERNEL/boot/boot.asm"
python3 -I - "$T" "$BIN/dosbios.bin" "$OUTF" "$MB" <<'P'
import sys,struct
t,bios,out,mb=sys.argv[1:]; H,S=255,63; cyl=int(mb)*2048//(H*S); n=cyl*H*S; st=2048
def chs(l): c,h,s=l//(H*S),l//S%H,l%S+1; return bytes([h,s|(c>>8<<6),c&255])
m=open(t+'/mbr','rb').read(); size=n-st
m+=b'\x80'+chs(st)+(b'\x04' if size<65536 else b'\x06')+chs(n-1)+struct.pack('<II',st,size)+bytes(48)+b'\x55\xAA'
b=open(bios,'rb').read(); assert len(m)==512 and 512+len(b)<=st*512
f=open(out,'wb'); f.truncate(n*512); f.write(m+b); f.close(); open(t+'/geo','w').write('%d %d\n'%(st,size))
P
# big clusters: DOS follows the FAT from the start of a file for every seek backwards, which costs games with one big data file tens of seconds
read ST SZ < "$T/geo"; CL=${CL:-$((MB>=256?64:MB>=128?32:MB>=64?16:MB>=32?8:4))}; I="$OUTF@@$((ST*512))"
mformat -i "$I" -T $SZ -h 255 -s 63 -H $ST -c $CL -r 32 -v M386DOS -N 38360000 -B "$T/boot" ::
cp "$FD/kernel/BIN/KERNL386.SYS" "$T/KERNEL.SYS"
python3 -I - "$T/KERNEL.SYS" "$SKIP" <<'P'
import sys                                       # the byte that SYS CONFIG SKIPCONFIGSECONDS= sets
b=bytearray(open(sys.argv[1],'rb').read()); i=b.find(b'CONFIG'); assert i==2; b[i+6+2+2]=int(sys.argv[2])&255; open(sys.argv[1],'wb').write(b)
P
cp "$H/FDCONFIG.SYS" "$T/"; [ "$EMS" = 1 ] && sed -i.bak 's/^DEVICE=\(.*UMBM\)/;DEVICE=\1/;s/^;DEVICE=\(.*JEMM386\)/DEVICE=\1/' "$T/FDCONFIG.SYS"
mcopy -i "$I" "$T/KERNEL.SYS" "$FD/freecom/BIN/COMMAND.COM" "$T/FDCONFIG.SYS" "$H/AUTOEXEC.BAT" ::/
mmd -i "$I" ::/FDOS; mcopy -i "$I" "$FD/himemx/BIN/HimemX.exe" ::/FDOS/HIMEMX.EXE; mcopy -i "$I" "$FD/jemm/BIN/UMBM.EXE" "$FD/jemm/BIN/JEMM386.EXE" "$FD/kernel/BIN/COUNTRY.SYS" ::/FDOS/
for f in "$FD"/mem/BIN/MEM.EXE "$FD"/debug/BIN/DEBUG.COM "$FD"/xcopy/BIN/XCOPY.EXE; do [ -f "$f" ] && mcopy -i "$I" "$f" ::/FDOS/; done
for f in "$@"; do mcopy -s -i "$I" "$f" ::/; done
mdir -i "$I" -/ -b :: 
