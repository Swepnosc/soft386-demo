# t386 Linux SoC

An SoC for the Tang Nano 20K (GW2AR-18) that adds to the t386 core only the devices strictly needed to boot Linux. **It has booted to a shell in simulation and has not been run on a board yet.**

| Path | Contents |
|---|---|
| `rtl/` | `soc.v` (bus and memory map), `periph.v` (PIC, PIT, UART, flash, port decoder), `sdram.v` (SDRAM controller), `top_tn20k.v` (PLL and pins) |
| `bios/` | 4 KB BIOS written for this machine |
| `boot/` | Boot sector, kernel configuration and the scripts that make the disk image. See the `README.md` inside |
| `cpu-used/` | Copy of the core and microcode used here. The version and the md5 sums are in the `README.md` inside, and the original is `../cpu/` |
| `sim/` | Simulation. See the table below |
| `pnr/` | Synthesis (`build.sh`), place and route and bitstream (`pnr.sh`), pin assignment (`top.cst`) |

## Simulation

```
cd sim
bash run_boot.sh t386                                         # to the shell with the SoC alone. 3–4 minutes
TINY386=<tiny386 folder> bash build_refemu.sh                 # reference emulator
TINY386=<tiny386 folder> bash run_boot.sh lock                # boot, compared with the reference after every instruction. About 5 minutes
CLKHZ=40500000 bash run_boot.sh t386                          # at 40.5 MHz, the clock of the version without carry cells
```

Verilator, nasm and python3 are needed. The comparator was built with Verilator 5.020 and 5.054 and passed `lockstep_test.sh` with both (measured). The comparison of the whole boot (65,398,715 instructions) was run with 5.020. The second argument can give the folder of another core (the place where `*.v`, `urom.hex` and `drom.hex` are together). The comparison needs the source of [tiny386](https://github.com/hchunhui/tiny386) (commit 10003c3, BSD-3-Clause), which is not included here. The disk image to boot consists of GPL programs and is not in this repository. Make it first with the steps in `boot/README.md`.

| File | Contents |
|---|---|
| `tb_soc.v`, `sdram_model.v`, `flash_model.v`, `sim_soc.cpp` | Test bench and chip models. `cpu_wrap_t386.v` connects the core |
| `lockstep.cpp`, `reflib.c`, `reflib.h`, `dut_t386.h`, `dut_t386.vlt` | Comparator that runs the reference beside the circuit and compares after every instruction. `dut_t386.*` states for each signal which module of the core it is in; `../cpu/sim/soc-lockstep/` has the same two files |
| `lockstep_test.sh`, `lockstep-test.txt` | A test of the comparator. It puts one mistake at a time into a copy of the core and looks at whether the comparator stops. Needs `TINY386=<tiny386 folder>` and takes about a minute and a half on 4 cores |
| `refemu.c`, `build_refemu.sh` | Reference emulator with the same devices |
| `boot-t386.log`, `boot-t386-lockstep.txt` | Boot screen of the present core and the comparison result |
| `boot-reference.log`, `boot-bochs386.log` | Boot screens of the reference emulator and Bochs (22 December) |
| `boot-ops.txt`, `boot-ports.txt`, `boot-locks.txt`, `direct-ops.txt` | Statistics of the instructions, I/O ports and locked accesses used in the boot (22 December, reference emulator) |


The core was renamed from `m386` to `t386` after these runs, and the logs keep the old name. Nothing else in it changed.

`cpu_wrap_z386.sv` is a wrapper for [z386](https://github.com/nand2mario/z386), used at the start to check the devices alone. The code of z386 is not included.

## Synthesis, place and route

```
cd pnr
bash build.sh alu && bash pnr.sh alu 54 3                        # 54 MHz version with carry cells, seed 3
DEFS=-DCLK_40M5 bash build.sh noalu -noalu && bash pnr.sh noalu 40.5 4        # 40.5 MHz version without carry cells, seed 4
```

* **Check the version of nextpnr.** The official 0.11.1 release leaves the delay of LUT1, LUT2 and LUT3 out of the timing of the paths through them ([fix, commit e677d5c](https://github.com/YosysHQ/nextpnr/commit/e677d5c37378daf4e3f1a28145e5cdd086cf091f)). In this SoC, a circuit that should come out at 65 MHz comes out at 104.5 MHz. The fixed version does not count paths through the multiplier (MULT36X36) either. The values here were measured with `yowasp-nextpnr-himbaechel-gowin` 0.11.1.89.post871.dev0. Another one can be chosen with `NPNR=<executable>`.
* The other tools are `yowasp-yosys` 0.72 and `apycula` 0.35.
* The RTL of the two configurations is the same, and `CLK_40M5` sets the PLL and the UART divisor in `top_tn20k.v` for 40.5 MHz. Without this definition, a circuit checked at 40.5 MHz would run at 54 MHz.
* `pnr.sh` stops without making a bitstream if the target clock is not reached.
