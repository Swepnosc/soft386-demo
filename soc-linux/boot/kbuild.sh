#!/bin/bash
# kbuild.sh <src> <out> <frag> [make targets]
# x386-gcc etc. are wrappers of Ubuntu gcc 4.8.2 / binutils 2.24 (-m32); any gcc of that age works, newer ones need patches for this kernel
set -e; S=$(realpath "$1"); mkdir -p "$2"; O=$(realpath "$2"); F=$(realpath "$3"); shift 3
# XBIN: the folder with these wrappers, if it is not on the PATH
export PATH=${XBIN:+$XBIN:}$PATH
if [ ! -f $O/.config ] || [ $F -nt $O/.config ]; then
 make -s -C $S O=$O ARCH=i386 CROSS_COMPILE=x386- HOSTCFLAGS="-O2 -fcommon -std=gnu89 -w" KCONFIG_ALLCONFIG=$F allnoconfig >/dev/null
fi
make -s -j${J:-2} -C $S O=$O ARCH=i386 CROSS_COMPILE=x386- HOSTCFLAGS="-O2 -fcommon -std=gnu89 -w" ${@:-bzImage}
