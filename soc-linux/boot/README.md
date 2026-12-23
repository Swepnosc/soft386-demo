# Boot sector, kernel and disk image

What the Linux machine runs after the BIOS, and the scripts that build it. The BIOS itself is in `../bios/`.

| File | Contents |
|---|---|
| `../bios/bios.asm`, `bios.bin`, `bios.hex` | 4 KB real-mode BIOS written for this project. `hex` is the format that synthesis and simulation read |
| `bootsect.asm`, `bootsect.bin`, `bootsect.bin.tab` | Boot sector that uses only INT 13h and INT 15h. `tab` is the position of the table that `mkdisk.py` fills in |
| `mkdisk.py` | Puts the boot sector, the kernel and the initramfs together into one disk image |
| `linux-3.2.97.config`, `linux-3.2.97.frag`, `kbuild.sh` | Kernel configuration (the whole file, and only the chosen lines) and the build script |
| `uclibc.frag`, `bb.frag`, `cfgset.py`, `lg386.c` | uClibc-ng and BusyBox configurations, the script that fills in a configuration, and 64-bit division functions for the 386 |
| `mkwrap.sh` | Makes the wrapper that calls gcc 4.8 as a compiler for the 386 |
| `init`, `mkinitramfs.sh` | The first script that runs after the boot, and the script that packs the initramfs |
| `direct.asm`, `mkdirect.py` | Entry point for a test that goes straight into 32-bit mode without a BIOS |
| `images/` | Where the finished disk image goes. It consists of GPL programs, so it is not in this repository |

## Rebuilding only the BIOS and the boot sector

```
nasm -f bin -o ../bios/bios.bin ../bios/bios.asm
nasm -f bin -o bootsect.bin bootsect.asm
```

`bios.hex` holds `bios.bin` as 32-bit little-endian values, one per line.

```
python3 -c "import struct; b=open('../bios/bios.bin','rb').read(); open('../bios/bios.hex','w').write(''.join('%08x\n'%w for w in struct.unpack('<1024I',b)))"
```

`bios.bin` uses 2,005 bytes. If the table in the boot sector moves, the position in `bootsect.bin.tab` (hexadecimal) has to be changed too.

## Building the disk image from scratch

The versions used are Linux 3.2.97, uClibc-ng commit 38c156d, BusyBox 1.36.1 (commit 1a64f6a), and gcc 4.8.2 with binutils 2.24 (the packages of Ubuntu 14.04). A newer gcc does not build this kernel as it is. `$SRC` is the folder with the three downloaded sources, `$GCC` is the folder where the gcc 4.8 packages were unpacked with `dpkg -x`, and `$W` is the working folder. Run this in this folder (`boot/`).

```
SRC=<source folder>  GCC=<gcc 4.8 folder>  W=<working folder>; mkdir -p $W/hdr $W/bb

# Kernel headers and compiler wrapper
make -s -C $SRC/linux O=$W/hdr ARCH=i386 INSTALL_HDR_PATH=$W/khdr headers_install
bash mkwrap.sh $GCC $W/khdr/include $W/root $W/bin; export PATH=$W/bin:$PATH

# Kernel
bash kbuild.sh $SRC/linux $W/linux linux-3.2.97.frag

# C library
CC386="x386-gcc -m32 -march=i386"
LC="make -s -C $SRC/uclibc-ng ARCH=i386 HOSTCC=gcc AR=x386-ar AS=x386-as LD=x386-ld NM=x386-nm STRIPTOOL=x386-strip RANLIB=x386-ranlib"
$LC CC="$CC386" defconfig
python3 cfgset.py $SRC/uclibc-ng/.config uclibc.frag
sed -i "s|^KERNEL_HEADERS=.*|KERNEL_HEADERS=\"$W/khdr/include\"|" $SRC/uclibc-ng/.config
yes "" | $LC CC="$CC386" oldconfig
$LC CC="$CC386"; $LC CC="$CC386" PREFIX=$W/root install
x386u-gcc -Os -c -o $W/root/usr/lib/lg386.o lg386.c

# BusyBox
BB="make -s -C $SRC/busybox O=$W/bb ARCH=i386 CROSS_COMPILE=x386u- HOSTCC=gcc"
$BB allnoconfig; python3 cfgset.py $W/bb/.config bb.frag; yes "" | $BB oldconfig; $BB

# initramfs (needs root because of the device files) and disk image
bash mkinitramfs.sh $W/bb/busybox init $W/initramfs.gz
mkdir -p images; python3 mkdisk.py bootsect.bin $W/linux/arch/x86/boot/bzImage $W/initramfs.gz images/t386-linux-disk.img "console=ttyS0,115200"
```

On 23 December these steps were run exactly as written, and the resulting image was confirmed to boot to a shell on the reference emulator. The kernel has the same size, 491,648 bytes, and BusyBox is 4 KB larger than the one built first, so the image is 615,424 bytes. The build time goes into the files, so the md5 is different every time. The kernel command line can be changed with the last argument.

In the SPI flash the image goes at the 1 MB point (100000h). By the manual of openFPGALoader this command writes it, but it has not been tried on this board. It overwrites about 600 KB of the flash, so back up anything that is stored there.

```
openFPGALoader -b tangnano20k --external-flash -o 0x100000 images/t386-linux-disk.img
```
