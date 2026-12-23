# Results of the simulation runs

Made on 23 December in the simulation of the whole machine. `boot.log` comes from the present core (`../../core.md5`) and the present sound circuit. The other logs and all pictures come from the core of that morning (release v3) and were not made again. Nothing here has run on a board. What was typed is in `../sim/scripts/`.

| File | What it is |
|---|---|
| `boot.log` | power-on to the prompt, VER, MEM, DIR, SELFTEST (`prompt-ver-mem.png`, `dir.png`, `selftest.png`) |
| `boom-timedemo.log` | Boom plays the 96-tic demo without sound: 582 realtics, 5.8 frames a second, on the core of the morning. Run again on the present core that afternoon: the same 582 realtics |
| `boom-sound.log` | Boom with sound, a walk in the first level, quit with F10 (`boom-1.png`, `boom-2.png`) |
| `boom-3-walk-sound.png` | the same walk on the first version, core of 22 December |
| `jemm386.log` | card made with EMS=1, MEM, Vitetris on top (`vitetris-under-jemm386.png`) |
| `floppy-bird.png`, `vitetris.png` | the two small games |
| `dosbios.bin` | the BIOS alone, for the flash at 0E0000h |
| `boot.hex` | the boot ROM, for synthesis |

The first version, with the core of 22 December, had its prompt at 611.063 ms (584.059 with the core of the morning, 583.452 now) and 611 realtics, 5.5 frames a second.

The card of `boot.log` is an image of 64 MB (`dos.img`, md5 2ece82687869c521db80e5f4c4dc5fc4): MBR, this BIOS in sectors 1-193, FAT16 partition with FreeDOS and SELFTEST.COM. It is not in this repository, because FreeDOS is GPL software of its own project; `../README.md` says how to make the same card. Writing it to a card replaces everything on the card.
The programs on the card are files of the FreeDOS project, unmodified except for one setting byte in KERNEL.SYS (the seconds it waits for F5 and F8, as SYS CONFIG writes it); their licences are in `licenses/`, their source is in the packages that `../disk/get_freedos.sh` fetches, at the commits it names. The games are not included.
All pictures were drawn by the VGA of the simulated machine.
