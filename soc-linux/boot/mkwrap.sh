#!/bin/bash
# mkwrap.sh <gcc-4.8 root> <kernel headers>/include <C library root> <out>   compiler wrappers for a 386: x386-* builds the kernel, x386u-* static programs with uClibc-ng
#   <gcc-4.8 root>: a folder that holds usr/bin/gcc-4.8 and usr/lib/... , e.g. the packages gcc-4.8, cpp-4.8, gcc-4.8-multilib and binutils of Ubuntu 14.04 unpacked with dpkg -x
set -e; T=$(realpath "$1"); K=$(realpath "$2"); mkdir -p "$3" "$4"; S=$(realpath "$3"); O=$(realpath "$4"); L="export LD_LIBRARY_PATH=$T/usr/lib/x86_64-linux-gnu:$T/usr/lib"; G=$T/usr/lib/gcc/x86_64-linux-gnu/4.8
for t in ar as ld nm objcopy objdump ranlib size strip; do for p in x386 x386u; do printf '#!/bin/sh\n%s\nexec %s/usr/bin/%s "$@"\n' "$L" "$T" $t > "$O/$p-$t"; done; done
printf '#!/bin/sh\n%s\nexec %s/usr/bin/gcc-4.8 -B%s/usr/bin/ "$@"\n' "$L" "$T" "$T" > "$O/x386-gcc"
cat > "$O/x386u-gcc" <<EOT
#!/bin/sh
link=1; for a in "\$@"; do case "\$a" in -r|-nostdlib|-c|-S|-E|-M|-MM|-print*|--version|-v|-dump*) link=0;; esac; done
F="-m32 -march=i386 -nostdinc -isystem $S/usr/include -isystem $G/include -isystem $G/include-fixed -isystem $K -fno-stack-protector -mpreferred-stack-boundary=2"
if [ \$link = 0 ]; then exec $O/x386-gcc \$F "\$@"; fi
exec $O/x386-gcc \$F -nostdlib -static $S/usr/lib/crt1.o $S/usr/lib/crti.o "\$@" -L$S/usr/lib -Wl,--start-group -lc $S/usr/lib/lg386.o -Wl,--end-group $S/usr/lib/crtn.o
EOT
chmod +x "$O"/*
