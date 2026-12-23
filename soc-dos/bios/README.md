# BIOS for the DOS machine

A PC BIOS written for this machine: a 4 KB boot ROM in the FPGA, a VGA BIOS at C0000 and a system BIOS at F0000. It boots FreeDOS from an SD card in the simulation of the whole machine. Nothing here has run on a board.

| Path | What it is |
|---|---|
| `src/bootrom.asm`, `sd.inc` | reset vector, SD card start, copies the BIOS from the card or the flash and checks its sum (724 bytes of 4 KB used) |
| `src/vbios.asm`, `font*.bin` | INT 10h with the parameter, save and font tables that games read (17 KB of 32 KB used, 9.5 KB of it fonts) |
| `src/bios.asm`, `kbd.inc`, `disk.inc` | power-on, INT 05 08 09 11–1A, extended memory, the old fixed entry points |
| `build.sh`, `tools/mkrom.py` | assemble, checksums, `dosbios.bin`, `boot.hex` |
| `disk/` | `get_freedos.sh`, `mkdisk.sh` (card image), `games.sh` (Boom, Floppy Bird and Vitetris for it), `mbr.asm`, DOS configuration, `tools/selftest.asm`, `tools/boom386.py`, `tools/short.lmp` (the demo that was timed) |
| `sim/` | `dosim.cpp`: the whole RTL machine with Verilator, SDRAM timing checker, SD card, flash and PS/2 keyboard models, pictures; `scripts/`: what is typed in the runs of `result/` |
| `tests/` | the same test programs on our BIOS (QEMU and RTL), SeaBIOS and Bochs, and scripts that compare |
| `result/` | logs and pictures of runs in the simulation, licences of what is on the card |

## Making the card image

FreeDOS is GPL software of its own project, so the image is not part of the published files. These commands make it, from this folder:

```
bash build.sh ~/dos/bios                                  # the BIOS; needs nasm
bash disk/get_freedos.sh                                  # FreeDOS packages at fixed commits, into $FD (default ~/freedos); needs git
nasm -f bin -o ~/dos/SELFTEST.COM disk/tools/selftest.asm
BIN=~/dos/bios bash disk/mkdisk.sh ~/dos/dos.img ~/dos/SELFTEST.COM      # needs mtools and python3
```

`dos.img` (64 MB) goes on a card whole, for example with `dd` or an image writer; that replaces everything on the card. MB=128 makes a larger one, SKIP=0 leaves out the 2 seconds in which the kernel waits for F5 and F8 (the simulations use that), EMS=1 loads JEMM386 in place of UMBM. With the games:

```
bash disk/get_freedos.sh games; bash disk/games.sh ~/dos/games
MB=128 BIN=~/dos/bios bash disk/mkdisk.sh ~/dos/games.img ~/dos/SELFTEST.COM ~/dos/games/*
```

Done again from fresh downloads on 23 December: every file on the card is the same as on the card of `result/`, only the times in the directory differ.

## Simulating and testing

```
export OUT=~/dos                                          # results; the BIOS above is in $OUT/bios
bash sim/build.sh                                         # needs verilator 5; OPL=1 bash sim/build.sh OPL=1 with the sound chip
S=$PWD/sim/scripts; (cd $OUT && ./dosim -rom bios/bootrom.bin -sd dos.img -ms 20000 -script $S/boot.txt)    # script words are listed in dosim.cpp; the others in sim/scripts need games.img and the build with OPL=1
bash tests/all.sh video.asm 6 out ours qemu bochs soc; python3 tests/compare.py out video
python3 tests/kbd.py soc 0 a.txt; python3 tests/kbd.py qemu 0 b.txt; python3 tests/kbd.py cmp a.txt b.txt
bash tests/files.sh $OUT/dos.img out hc: v1:"-sdsc 1 -sdver 1"    # needs fsck.fat (dosfstools)
```

Core used: `../../cpu` of 23 December, md5 sums in `../core.md5`. `CORE` names another folder with `rtl/` and `ucode/`. For long runs `PGO=<card image>` in front of `sim/build.sh` makes the simulator about 1.5 times as fast. `DEF=-DTRACE bash build.sh dir` makes a build that reports every BIOS call on port E9h, for counting in an emulator. `BDATE_DM=22122620` (day, month, year, century) sets the date that the clock starts with; there is no battery clock.

POST codes on port 80h: 01 boot ROM, 02 card ready, 03 BIOS loaded from the card, 04 from the flash, E1 found on neither (tries again), 10 BIOS starts, 11 interrupts and timer set up, 12 screen on, 13 memory tested, 14 disk ready, 15 boot sector read.

Licence: `src/`, `tests/`, `sim/`, `disk/` are new code under the licence of the project (Apache-2.0). The three fonts are the public-domain ones of Joseph Gil's fntcol16, taken from the LGPL VGABios source. FreeDOS and the games keep their own licences, see `disk/get_freedos.sh`.
