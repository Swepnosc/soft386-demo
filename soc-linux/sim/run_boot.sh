#!/bin/bash
# run_boot.sh lock|t386 [cpu dir with rtl and hex files] [extra +args]   build the simulator and boot the disk image to the shell
#   lock: every instruction is compared with the reference (needs the tiny386 sources, TINY386=<dir>, run build_refemu.sh first)
#   t386: the SoC alone.   Console on stdout; a boot with one shell command takes about 3 minutes, the simulator runs at about 1 MHz
set -e; H="$(cd "$(dirname "$0")" && pwd)"; N=$1; C="${2:-$H/../cpu-used}"; C="$(cd "$C" && pwd)"; shift; shift || true
bash "$H/build.sh" $N "$C" > /dev/null; W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; cp "$C"/*.hex "$H/../bios/bios.hex" "$W"; cd "$W"
python3 -c "open('flash.img','wb').write(b'\xff'*0x100000+open('$H/../boot/images/t386-linux-disk.img','rb').read())"
"$H/obj_$N/sim" +flash=flash.img +bios="$H/../bios/bios.bin" +max=3000000000 "+wait=turned off" '+in=echo done $((6*7))\n' "+until=done 42" "$@"
