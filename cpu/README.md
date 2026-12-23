# t386 CPU core

A microcoded core with the system features of an i386. The bus is described in `../bus/contract.md`.

| Place | Contents |
|---|---|
| `rtl/` | The core. See the table below. Define `SYN` and `UWORDS=2048` for synthesis |
| `ucode/` | Microcode. The source is `t386.uasm` and the decode table `decode.uasm`, and names and numbers are in `t386.def`. `python3 ucode/uasmc.py ucode/t386.uasm -o <folder>` runs the checks and makes `urom.hex` and `drom.hex`. `uasm-lang.md`, the description of the language that some comments name, is not in the repository yet. `ucode.py` only passes calls under the old name on to `uasmc.py` |
| `sim/` | Verilator simulators. `sys.cpp` runs and traces images, `pm.cpp` is the random comparison, `sst.cpp` compares with hardware recordings. `seq_check.v` is a checker that looks at every clock whether an instruction or event marked as started really starts, and it is attached to every build. `sig.h` and `public.vlt` record which module each signal is in |
| `sim/soc-lockstep/` | The same `dut_t386.h` and `dut_t386.vlt` as in `../soc-linux/sim/`. They tell the comparison of a Linux boot which module each signal is in |
| `tests/` | `run.sh` runs everything. `pm/` has random protected-mode cases compared with Bochs, `asm/irq.asm` interrupts at arbitrary times, `asm/dbg.asm` the directed tests for breakpoints, #NM and LOCK, `asm/loop.asm` the directed tests for LOOP and JCXZ, `asm/divflags.asm` those for the flags after DIV and IDIV, `asm/queue.asm` those for the length of the prefetch queue, `asm/popa.asm` those for a POPA that faults midway, `asm/clocks.asm` the clocks per instruction, `unit/` the tests that place every instruction at edges (see the `README.md` inside), and `const.py` the check of constants repeated in several modules. `run.sh` also runs the microcode test `ucode/test_uasm.py` |
| `syn/` | Scripts that measure area and Fmax with Yosys and nextpnr. Measuring Fmax needs nextpnr 0.11.1.89.post871 or later. 0.11.1 leaves the delay of LUT1–LUT3 out of its calculation, so its values come out far too high, and `pnr.sh` warns in that case. `top.v` is `t386`, `top_full.v` is `t386_core` with every feature on |

## Modules

| File | What it does |
|---|---|
| `t386.v` | A shell with only the basic ports. Both machines use this one. `../soc-linux/cpu-used/` holds a copy of the core, so a change here has to be made there too |
| `t386_core.v` | Top level with every port. `PW=17` gives 29-bit physical addresses, `PW=13` 25-bit. `LOCK=1` sends locked accesses out to the bus |
| `t386_front.v` | Fetch, prefetch queue, decoder, a buffer that holds one decoded instruction |
| `t386_seq.v` | Micro-ROM and sequencing, register file, segment cache, S2 registers. Every decision to start an instruction or an event is here |
| `t386_exec.v` | ALU, branches, microbranch conditions, applying flags and state |
| `t386_muldiv.v` | Multiply and shift (DSP), divide |
| `t386_mem.v` | Address calculation, segment checks, TLB, page walker, cache, write buffer, traps |
| `t386_biu.v` | Bus unit, LOCK |
| `t386_dbg.v` | Breakpoint comparators |
| `t386_prims.v` | RAMs and multipliers |

The meaning is written at each file's output ports, and the inputs only say which module they come from. Don't pick files; pass all of `rtl/*.v`.

## Cache and TLB

* **Organization.** 8 KB for code and data together, two ways of 4 KB, 16-byte lines. One port serves data accesses, the other instruction fetches and line fills.
* **Addressing.** Virtually indexed, physically tagged (VIPT). The index is bits 11 to 4 of the linear address, which paging does not change, and the tag is the physical page frame. So there are no aliases, and a CR3 write does not empty the cache.
* **Writes.** Write-through with a posted write buffer of one entry. A store that hits updates the line, and a store that misses goes to memory without filling one.
* **Replacement.** One bit for the whole cache picks the way to fill, and it toggles with every bus request except posted writes. It is not LRU.
* **Other bus masters.** The cache sits on the CPU side of the bus and does not snoop. Memory is always up to date apart from the posted write, so another master can read it without a flush. After it writes, the lines have to be invalidated through `ivv` of the core module.
* **TLB.** 512 entries, direct-mapped, shared by code and data. A CR3 write empties it by advancing a generation number.
* **Page walker.** A state machine in `t386_mem.v`, not microcode. It uses the data side of the memory unit and reads the page tables through the cache, so one walk runs at a time and other memory accesses wait for it. A load or store that misses the TLB holds up its instruction. A walk for an instruction fetch starts when the memory unit is free, and operations that do not access memory go on during it. The walker also sets the accessed and dirty bits. Microcode takes over only if the walk ends in a page fault.

## When you connect it

* `urom.hex` and `drom.hex` must be readable from the folder where you run or synthesize. `ucode/uasmc.py` makes them.
* The bus follows `../bus/contract.md`. `binta` is 1 together with `bv` on an interrupt acknowledge read (`bio=1 bw=0 ba=0 bbe=0001`), and the vector is taken from `bq[7:0]`. When `a20m` is 1, bit 20 of the physical address becomes 0. `shdn` becomes 1 on a triple fault.
* The other ports of `t386_core` (`berr`, `ivv`, `attr_*`, `bnc`, `block`) are in the same document. An example of a memory map is `../bus/rtl/t386_memmap.v`.
* The first fetch after reset is at F000:FFF0 with a CS base of FFFF0000h. A ROM has to answer at 1FFFFF0h for `t386`, whose addresses have 25 bits, and at FFFFFFF0h for `t386_core` with `PW=17`.
* An I/O access that crosses a dword boundary is split into two bus cycles.

## Tests

```
bash tests/run.sh                                      # 3–4 minutes
T386=<test386.asm> SST=<80386> bash tests/run.sh all   # with the external tests and the large suites, 25–30 minutes on four cores
CORE="-GPW=17 -GLOCK=1" bash tests/run.sh              # the same tests on a core with 29-bit addresses and LOCK
bash tests/unit/run.sh quick                          # only the edge tests, 1 minute. full takes 5 minutes
```

verilator, a C++ compiler, the zlib headers, nasm and python3 are required. bochs (2.7), [test386.asm](https://github.com/barotto/test386.asm) (GPLv3) and [SingleStepTests/80386](https://github.com/SingleStepTests/80386) are used if present and skipped if not. The last results are in `tests/last-run.txt` (`t386`, run with `all`) and `tests/last-run-full.txt` (29-bit addresses and LOCK, run with `quick`). `all` with 29-bit addresses and LOCK was last run on an earlier version of the core and passed then. The line `proof:` in both files is about a comparison with earlier versions of the core, which are not in this repository. The modules were renamed from `m386` to `t386` after these runs; the logs keep the old name, and nothing else in the core changed.

## Behavior chosen on purpose

* In real mode, an INT beyond the IDT limit is vector 13. The 386 manual says 8 and 86Box follows it, but the published analysis of the 386 microcode, Bochs, QEMU and the present Intel manual have 13. It could not be confirmed on real hardware. INT 3 after an LIDT with limit 0 ends in shutdown in both modes, and this is in the tests for programs that use this method to reset.
* When both EM and TS of CR0 are 0, ESC does not raise #NM. The reason is that on a 386 without an x87, programs such as Linux probe first with FNINIT and FNSTSW. FNSTSW and FNSTCW give FFFFh.
* The undefined flags after DIV and IDIV, and the registers of a POPA that faults midway, follow the recordings of a real 386EX. Old programs that identify a CPU read the flags after DIV. The undefined flags after MUL and the flags that #DE pushes on the stack do not follow it.
* An 8-bit IDIV whose quotient overflows always raises #DE, as the manual says. A 386EX misses some of the negative overflows and leaves 80h in AL.
* LOADALL (0F 05, 0F 07) and UMOV (0F 10–0F 13) were left out and raise #UD. The LOADALL of the 386 needs 54 words, 48 are free, and those are used for bug fixes.
* B0–B3 of DR6 stay until the program clears them. The bits of breakpoints that are not enabled are set too when their conditions match (386 manual).

## Known differences

**From a real 386EX.** 33 of the 1,758,699 SingleStepTests cases differ from the recordings:

| Instruction | Cases | Difference |
|---|---|---|
| AAM 0 | 10 | Undefined bits among the flags that #DE pushes on the stack |
| 8-bit IDIV | 9 | The quotient overflows, so by the manual it is #DE, but the real chip gives a result |
| 32-bit PUSHA | 8 | The order past the end of a 16-bit stack. Both raise #SS after writing some of the registers, but the real chip starts with EDI at the low end and this core with EAX at the high end |
| 32-bit and 16-bit IN | 6 | Responses of peripherals built into the 386EX |

These differ as well, but are not in the count:

* SF, ZF, AF and PF after MUL and OF after BT, BTS, BTR and BTC. Intel does not define them. Because MUL leaves ZF as it was, a program that runs the NEC V20 test without checking for an 8086-class chip first sees a V20.
* When a store overwrites code that is about to run, 15 to 18 bytes of the old code still run, depending on the address of the store, until a jump. How many run on a real chip is not on record.
* The POPAD bug of many 386 chips, which corrupts EAX when the next instruction uses a base and an index register, is not imitated.

**From Bochs.** 41 of the 60,000 random protected-mode cases differ. In 34 of them one instruction has two or more things wrong, and the difference is which one is reported first. 5 overwrite code that is already in the prefetch queue, and 2 are about a stack segment that is not present and a stack that lies on top of its own descriptor. A POPA cut short by a fault differs too, because Bochs writes all the registers at the end; the tests accept that only when the order is the one of the 386EX.
