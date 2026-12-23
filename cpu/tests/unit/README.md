# tests/unit: tests that place every instruction at edges

`bash tests/unit/run.sh quick` runs all the directed tests and a third of the generated cases. `full` runs all the generated cases with two seeds and also interrupts a sample of them at every clock. To run with other RTL or microcode, add the folders at the end (`run.sh quick /tmp/x/rtl /tmp/x/ucode`). Results and logs stay in `build/unit/`. verilator, nasm and python3 are required, and the reference is Bochs 2.7.

| File | What it does |
|---|---|
| `ipf.asm`, `smc.asm`, `xlt.asm`, `split.asm`, `a20.asm` | 113 directed cases. One line of `ok` or `FAIL` for each |
| `ud.asm` | Whether all 238 instructions that a 386 does not have raise #UD. The Pentium model of Bochs executes the 27 of them that were introduced from the 486 on, so this is the one test that does not use Bochs as its reference |
| `pg.asm` | 384 cases that read and write from ring 0 and ring 3 for each combination of U/S and R/W in the directory and the table. Faults, error codes, and the A and D bits |
| `inh.asm` | 7 cases on whether INTR and NMI wait one instruction right after STI, MOV SS and POP SS, with the moment of the interrupt moved over 1–64 clocks. Interrupts stay enabled for more than 64 clocks after the instruction under test, so a late interrupt is not missed on a faster core either |
| `evj.asm` | 300 cases with an event waiting right in front of a relative jump. For each of twenty preceding instructions, five forms of JMP and CALL, and 32-bit and 16-bit code, a single step, code and data breakpoints, an NMI and an INTR are set up, and the test looks at whether each is taken exactly once and at the right address. The letters after `FAIL` are explained at the top of the file. `quick` sets up NMI and INTR in only 90 cases, `full` in all of them. NMI and INTR exist only in the simulator, so they are left out in Bochs |
| `ugen.py`, `harness.asm` | The generated tests. For each instruction form it multiplies code size, stack size and operands, and gives one edge at a time. A case runs as a task, and the TSS and the memory are compared after it ends |
| `ucmp.py`, `uknown.py` | Compares with Bochs. Differences with a known reason are counted separately by the rules in `uknown.py`. The rules look at the instruction and at the results of both sides; do not widen them without a reason |
| `unit.cpp` | Simulator. `-irq a,b` interrupts a case with INTR or NMI at each clock and compares with the result of the uninterrupted run |
| `a20.cpp` | A simulator with port 92h |
| `mixram.py` | `MIX=1`. A block memory that gives a mix of the old and the new value when one port reads the word that the other port writes |
| `mutants.py` | 52 mistakes to insert on purpose. Numbers 41–51 are mistakes in circuits that were added to save clocks, and number 52 is a bug that the core once had: an event waiting in front of a jump was lost. Used only to check whether the tests catch them, and requires the present `rtl/` |
| `cov.h`, `cov.vlt`, `cov.py`, `covbuild.sh` | Counts which forms ran under which conditions, and which words of the microcode ran |
| `jmpclk.asm` | Clock counts depending on what comes before a jump |

There are two places in `ugen.py` for adding cases, the list of forms (instructions) and the list of edges (where they are placed). To look at just one again, generate it with `ugen.py out.rom -f form -m edge` (without `-m`, all edges).
