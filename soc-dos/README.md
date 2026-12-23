# DOS game machine for the Tang Nano 20K

The t386 core with a register-level VGA (Mode X), Sound Blaster 2.0, OPL2, PS/2 keyboard and SPI for SD card and flash, on one 32-bit bus. State: simulated, synthesized, placed and routed with open-source tools. With the BIOS in `bios/` it boots FreeDOS and runs programs in simulation. Not run on a board.

| File | What it is | Lines |
|---|---|---|
| `rtl/dvga.v` | VGA: registers, CPU window, line renderer, DAC | 201 |
| `rtl/dmem.v` | SDRAM controller, burst length 1, open rows, two ports | 56 |
| `rtl/dio.v` | I/O walker, PIT, keyboard controller, SPI, system ports | 86 |
| `rtl/dsb.v` | Sound Blaster with DMA channel 1, OPL2 timers, mixer, I2S | 89 |
| `rtl/dvi.v`, `rtl/hdmia.sv` | TMDS encoder; the same place with sound (borrowed modules) | 25 |
| `rtl/dos_soc.v`, `rtl/top_dos20k.v` | the machine; pads and PLLs | 93 |
| `sim/snd_test.sh` | compares every sample that sound DMA fetches with memory: address, byte and output | |
| `core.md5` | the files of `../cpu` that the present results were made with | |

System ports beyond a PC's: 80h POST code; 92h bit 1 A20, bit 0 reset, readable; 61h bit 4 flips every 15.086 us as an AT's refresh does; E0h-E4h SPI for the SD card and the flash; ECh bit 0 makes C0000-CFFFF and F0000-FFFFF read-only, while D0000-EFFFF stays RAM that DOS can use as upper memory. The rules for 92h, 61h and ECh changed with the BIOS (`rtl/dio.v`, `rtl/dos_soc.v`); area and the output of `soc_sim.sh` t1 and t2 are the same as before the change (`syn/results.txt`).

The scripts here take the core from `../cpu` unless CORE says otherwise: every file of its `rtl/`, and the two ROM files that they assemble from its `ucode/` each time. The 8259 and 16450 come from `../soc-linux/rtl/periph.v`. The results of 23 December are for the files in `core.md5` (`cd ../cpu && md5sum -c ../soc-dos/core.md5`) and the present `dsb.v`; those of earlier versions, with older cores, are kept below them in `syn/results.txt`. The modules of the core were renamed from `m386` to `t386` after these runs; nothing else in it changed.

```
bash get_ext.sh                        # opl2_fpga and tang20k-pcxt at fixed commits, into $EXT
bash syn/synth.sh A                    # recommended build; also: synth.sh C "PIC2=1 UART=1" with HDMI_AUDIO=1
bash syn/pnr.sh A 54 1                 # name, MHz, seed
bash sim/vga_compare.sh "ModeX"        # dvga against the original, one mode or all
cp $OUT/bios/boot.hex $OUT/A/          # before synth.sh, for the real boot ROM (bios/build.sh makes it); without it the ROM holds stand-in data
bash sim/soc_sim.sh t1 250 y           # drawing speed, pictures y_*.ppm, sound DMA
bash sim/snd_test.sh                   # Sound Blaster DMA against memory, 454 samples
OPL=1 bash sim/soc_sim.sh t2 110 k     # keyboard, flash, timers, OPL2 note (samples in k_audio.txt)
```

Needed: Python with pyosys, nextpnr-himbaechel for Gowin in the version `yowasp-nextpnr-himbaechel-gowin==0.11.1.89.post871.dev0` (0.11.1 itself does not time LUT1 to LUT3 on this chip and reports far too high clocks), g++, nasm, iverilog for `sim/tb_dvi.v`; Verilator 5 for `bios/sim`. Paths are in `env.sh`.

Results are in `syn/results.txt`.

Parameters of `top`: `SND`, `OPL`, `PIC2`, `UART` (0 or 1). Defines: `HDMI_AUDIO`; `CLK_64M8` (64.8 MHz instead of 54) is still in the source, but the present core only just meets 54 MHz.

## Ports

VGA 3B0-3DF, Sound Blaster 220-22F with IRQ 5 and DMA 1 (registers 00-0F and 83h), OPL2 388-389 and 228-229 (each access takes about 1 us, as drivers expect), PIT 40-43 (channels 0 and 2), 61h, keyboard 60h and 64h, 92h (A20, reset), POST 80h, SPI E0h-E7h (E0 data, E1 chip selects, E2 slow clock, E4 four bytes at once), ECh bit 0 write-protects C0000-FFFFF.

## Left out on purpose

Horizontal timing is fixed at 800 dots with 640 shown. 9-dot characters are drawn as 8. CRTC count-by-two and count-by-four, the light pen and the diagnostic bits of 3DAh are missing. In chain 4 the latches load from the word that the data came from. The scan of a line uses the registers as they were when the line before it was shown; DAC writes show at once.

## Licences

`dvga.v`, `dmem.v`, `dio.v`, `dsb.v`, `dvi.v`, `dos_soc.v` and `top_dos20k.v` were written for this folder and are under the licence of the project (Apache-2.0). `dvga.v` was checked against tang20k-pcxt's `vga.sv` (GPL-3.0), whose source was read for its behaviour; no code was copied. opl2_fpga is LGPL-3.0. The build with HDMI sound uses tang20k-pcxt's `rtl/hdmi` (hdl-util/hdmi under MIT or Apache-2.0, wrapper GPL-3.0).
