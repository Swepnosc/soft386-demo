#!/bin/sh
# mkinitramfs.sh <busybox> <init script> <out.cpio.gz>  - needs root for the device nodes
set -e; d=$(mktemp -d); mkdir -p $d/bin $d/dev $d/proc $d/tmp
cp "$1" $d/bin/busybox; for a in sh cat date dd echo head ls md5sum mkdir rm sleep uname wc grep dmesg hexdump mount free ps uptime; do ln -s busybox $d/bin/$a; done
cp "$2" $d/init; chmod 755 $d/init $d/bin/busybox
mknod $d/dev/console c 5 1; mknod $d/dev/ttyS0 c 4 64; mknod $d/dev/null c 1 3; mknod $d/dev/kmsg c 1 11
(cd $d; find . | sort | cpio -o -H newc --quiet) | gzip -9n > "$3"; rm -r "$d"
