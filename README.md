![Thin386, a small microcoded i386 core for FPGAs: a map of its 2,000 microcode words, 72 bits each. The core takes 5.4K LUT4s on a Gowin GW2AR-18.](assets/banner.png)

# Can a 386 fit on a Tang Nano 20K?

**Thin386** is a microcoded i386 core for the Tang Nano 20K, designed by Claude Opus 5.6. The core itself takes about a quarter of the FPGA's LUTs. It has been implemented and simulated with open-source tools, booting both Linux 3.2 and FreeDOS, but has not run on a real board yet.

The repository contains the core (`t386` in the sources), a Linux machine and a DOS machine built around it, and the tests.

Claude wrote almost all of the RTL, microcode and tests, with high-level direction from a human. The code is published in its working form, without refactoring for readability. The design, with RTL and microcode written from scratch, was shaped by a close study of [z386](https://github.com/nand2mario/z386), an open-source 386 core for larger FPGAs. See the [AI disclaimer](AI-DISCLAIMER.md) and the [chat log](docs/chat-log.md) for details.

> [!NOTE]
> This is a demo snapshot, adapted from the original working codebase: the directories have been reorganized and earlier revisions left out. Development may move to a separate repository, in which case this README will link to it.

## At a glance

### Core features

- i386 instruction set, without x87
- 2,000 words of 72-bit microcode
- 8 KB, 2-way unified cache, 16-byte lines, write-through (no write-allocate)
- 512-entry, direct-mapped TLB

The cache is inside the core and is virtually indexed and physically tagged (VIPT). On a TLB miss, a hardware state machine walks the page tables. The walk is blocking: the access that missed waits for it, and so do other memory accesses.

### Performance

| Benchmark | Score | At 54 MHz | IPC | 80386 IPC (estimate) |
|---|---|---|---|---|
| Dhrystone 2.2 | 0.299 DMIPS/MHz | 16.1 DMIPS | 0.212 | 0.212 |
| CoreMark 1.0 | 0.838 CoreMark/MHz | 45.3 CoreMark | 0.288 | 0.256 |

<sub>Measured in RTL simulation of the core, with programs built by gcc 13.3.0 at `-O2` (Dhrystone also with `-fno-inline`). The CoreMark run is shorter than the 10 seconds its rules require, so this is not an official score. The 80386 column adds up the clock counts in Intel's manual and leaves out memory waits.</sub>

### Implementation results

Resource use and estimated clock on the Gowin GW2AR-18 (20,736 LUT4s, 46 block RAMs), after synthesis in Yosys and place and route in nextpnr:

| Design | LUT4 + ALU | Block RAM | Clock estimate |
|---|---|---|---|
| Core alone | 5,368 (26%) | 17 (37%) | 56.1 to 58.9 MHz |
| Linux machine | 6,230 (30%) | 19 (41%) | 61.7 to 65.6 MHz |
| DOS machine | 9,823 (47%) | 24 (52%) | 51.2 to 55.7 MHz |

<sub>Clock ranges cover five placement seeds for the core and four for each machine. The target for both machines is 54 MHz: the Linux machine meets it with every seed, the DOS machine with one of four. Placement alone shifts a result by several MHz, which is why the core alone can come out slower than the Linux machine.</sub>

## Project status

Everything below has been run in simulation only.

### Feature coverage

| Feature | Status | Tested with |
|---|---|---|
| Integer instructions | Implemented | SingleStepTests, test386.asm |
| Real mode | Implemented | SingleStepTests, FreeDOS |
| Protected mode | Implemented | test386.asm, Bochs |
| Paging | Implemented | test386.asm, Bochs, Linux |
| V86 mode | Implemented | test386.asm, Bochs, JEMM386 |
| Hardware breakpoints | Implemented | Directed tests, Bochs |
| LOCK | Partial | Directed tests |
| TLB test registers | Partial | |
| x87 | Not implemented | |

### Peripheral support

| Peripheral | Status | Machine |
|---|---|---|
| 8259 interrupt controller | Implemented | Linux, DOS |
| 8254 timer | Implemented | Linux, DOS |
| SPI flash | Implemented | Linux, DOS |
| 16450 serial port | Implemented | Linux |
| PS/2 keyboard | Implemented | DOS |
| SD card | Implemented | DOS |
| VGA | Implemented | DOS |
| OPL2 | Implemented | DOS |
| Sound Blaster 2.0 | Partial | DOS |

[Known limitations](#known-limitations) explains the partial entries.

### Simulation results

| Test | Result |
|---|---|
| Linux 3.2.97 | Boots to a shell in 158,558,578 clocks (2.9 s at 54 MHz) and answers a typed command |
| Linux boot in lockstep with [tiny386](https://github.com/hchunhui/tiny386) | 65,398,715 instructions compared, registers and flags included, without a difference |
| FreeDOS | Boots to the prompt. Boom, a Doom engine, plays a Freedoom demo at 5.8 frames per second with sound off, after a [one-byte patch](soc-dos/bios/disk/tools/boom386.py) |
| [SingleStepTests](https://github.com/SingleStepTests/80386), recorded on a real 386EX | 1,758,666 of 1,758,699 agree. Real mode only |
| [test386.asm](https://github.com/barotto/test386.asm) | Runs to the end (POST code FF). The flag checks after the BT instructions compare CF only |
| Random protected-mode cases against Bochs | 41 of 60,000 differ, each with a known cause |

The remaining differences are corner cases, including undefined behavior and points on which the references disagree. They are listed in [cpu/README.md](cpu/README.md#known-differences).

## Getting started

You need:

- Verilator 5.020 or later (the quick tests pass with 5.020 and 5.054)
- A C++ compiler and the zlib headers
- NASM
- Python 3.9.6 or later

```
brew install verilator nasm                       # macOS, with the Xcode command line tools
sudo apt install verilator nasm g++ zlib1g-dev    # Ubuntu 24.04 or later
```

This assembles the microcode, builds the simulator and runs the quick tests:

```
cd cpu
bash tests/run.sh quick
```

Comparisons with Bochs 2.7 are skipped if it is not installed. To boot Linux or FreeDOS yourself, build a disk image first: see [soc-linux/boot/](soc-linux/boot/README.md) and [soc-dos/bios/](soc-dos/bios/README.md).

## Repository structure

| Folder | Contents |
|---|---|
| [cpu/](cpu/README.md) | The core: Verilog, microcode and its assembler, simulators, tests, synthesis scripts |
| [bus/](bus/contract.md) | The bus between the core and everything else |
| [soc-linux/](soc-linux/README.md) | The Linux machine, its BIOS, and scripts that build the disk image |
| [soc-dos/](soc-dos/README.md) | The DOS machine, its BIOS, and scripts that build the disk image |
| [docs/](docs/chat-log.md) | The chat log: the conversation in which the core was made, translated and shortened |

The design documents may follow once they have been edited.

## Known limitations

### Hardware

- The SDRAM, SPI flash and SD card are only models in the simulation, so timing against the real parts is unchecked.
- No bitstreams are included.

### Toolchain

- A circuit built for this FPGA with the open-source tools has been [reported](https://github.com/YosysHQ/apicula/issues/514) to compute wrong values on a real chip. The nextpnr version used here contains a later fix.
- With such a fix, smaller circuits in the same report passed on a Tang Nano 20K, but a larger one still failed with some seeds.
- Gowin EDA should be the safer choice for a first build, although it has not been tried with this design.

### Clock estimates

- nextpnr does not time paths through the multiplier, so the clock figures do not account for them.
- To reproduce the figures, use nextpnr 0.11.1.89.post871.dev0 or later. Release 0.11.1 ignores the delay of small LUTs and reports much higher clocks.
- The DOS machine has little margin at 54 MHz. Three more placements, with the cells shuffled, reached 54.1 to 57.0 MHz.

### Testing

- Six bugs were found in the core after it had booted Linux. All six have been fixed, but more are likely.
- Versions that contained those bugs scored almost the same on SingleStepTests.
- Windows, commercial DOS games and DOS/4GW have not been tried.

### CPU core

- LOCK has gaps. The bus lock does not cover descriptor reads, the page walker's writes or the checks made before an accessed or busy bit is set, and in two cases it is released too early. This matters only with a second bus master that uses the same locks. Both machines here have one CPU and leave the lock off.
- The TLB test registers, TR6 and TR7, hold the value written to them but do not access the TLB.

### Peripherals

- The Sound Blaster has no recording or MIDI.
- The DOS machine has no SVGA, mouse, joystick or floppy.
- The Linux machine runs from a RAM disk, so files are lost on a restart.

## Related projects

- [tang20k-pcat](https://github.com/the-parts-bin/tang20k-pcat) by ThePartsBin is a 386 PC/AT for the same board, made independently and a little earlier. It runs MS-DOS, Doom and Ultima VII on real hardware, and is a more complete system than this demo.
- [z386](https://github.com/nand2mario/z386) by nand2mario is a 386 core for larger FPGAs, built around Intel's original 386 microcode.

## Acknowledgments

- **Design.** [z386](https://github.com/nand2mario/z386) by nand2mario was the main influence, though none of its RTL or microcode is used. The [80386 microcode analysis](https://github.com/reenigne/x86_microcode/tree/main/80386) by reenigne helped settle an exception case on which the manual and other sources disagree.
- **Testing.** [SingleStepTests](https://github.com/SingleStepTests/80386) supplied recordings from a real 386EX and [test386.asm](https://github.com/barotto/test386.asm) a broad self-test. [Bochs](https://bochs.sourceforge.io/) and [tiny386](https://github.com/hchunhui/tiny386) served as reference emulators, and [SeaBIOS](https://www.seabios.org/), SeaVGABIOS and VGABios as references for the DOS machine's BIOS.
- **Sound and display.** The DOS machine uses [opl2_fpga](https://github.com/gtaylormb/opl2_fpga) for OPL2 and, as an option, [hdl-util/hdmi](https://github.com/hdl-util/hdmi) for HDMI audio. Its VGA is new code, written and checked with the one in [tang20k-pcxt](https://github.com/the-parts-bin/tang20k-pcxt) as the reference. The BIOS fonts are from Joseph Gil's fntcol16.
- **Software.** The machines were tested with Linux, [BusyBox](https://busybox.net/), [uClibc-ng](https://uclibc-ng.org/), [FreeDOS](https://www.freedos.org/), [Jemm](https://github.com/Baron-von-Riedesel/Jemm), Boom and [Freedoom](https://freedoom.github.io/).
- **Tools.** [Yosys](https://github.com/YosysHQ/yosys), [nextpnr](https://github.com/YosysHQ/nextpnr), [Project Apicula](https://github.com/YosysHQ/apicula), [Verilator](https://github.com/verilator/verilator) and [NASM](https://www.nasm.us/).

## License

Apache-2.0 for the work made for this project ([LICENSE](LICENSE)). [NOTICE](NOTICE) lists the exceptions.
