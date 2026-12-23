# Chat log

This is the conversation in which the core was made, between the owner of this repository ("Human") and Claude. It was not in English: an AI translated it, with some editing for length. D is 22 December 2026.

- **Order.** Long jobs ran as separate "tasks". Their results came in later, so an answer can stand after other messages.
- **Name.** `m386` is the old name of the core, now `t386`.
- **Claude's own marks.** *Measured* means run or counted, *sourced* means taken from a source, and *inferred* means a guess.

> [!NOTE]
> Almost all clock figures (Fmax) from before 01:06 UTC (D+1) are far too high, because of an error in the place-and-route tool. The core alone reached about 62 MHz, not 100 MHz.

1. [Can a 386 fit on this board?](#1-can-a-386-fit-on-this-board)
2. [First boots](#2-first-boots)
3. [A language for the microcode, and measurements](#3-a-language-for-the-microcode-and-measurements)
4. [One bug, and the search for more](#4-one-bug-and-the-search-for-more)
5. [Version 3, a sixth bug and wrong clock figures](#5-version-3-a-sixth-bug-and-wrong-clock-figures)
6. [The 36 differences from a real 386EX](#6-the-36-differences-from-a-real-386ex)
7. [From version 3 to version 4](#7-from-version-3-to-version-4)

## 1. Can a 386 fit on this board?

*06:03 to 08:27 UTC. A survey of what already runs on the board, a first estimate for a 386, and early decisions on devices, the bus and LOCK. The clock figures here are too high.*

**Human** · 06:03 UTC

> Survey the CPUs that have been put on the Tang Nano 20K

**Human** · 06:17 UTC

> Read the z386 CPU source code: if we optimize the uISA and datapath and squeeze in i386-class features, how far can we go?

**Human** · 06:17 UTC

> Also evaluate the expected fmax and what I/O could be integrated in the SoC

**Claude** · 06:18 UTC

I took the target board to be the Tang Nano 20K. By its README, z386 is 15,545 ALMs on Cyclone V, so I don't expect it to fit on this board as it is (inferred).

**Claude** · 06:35 UTC

101 CPUs have a record of running on the Tang Nano 20K, and I found no 386-class one among them.

- **x86:** 5 kinds, from the 8088 to the 80286. The largest, the 286 PC, uses 90% of Logic and 96% of slices at about 25 MHz.
- **Closest precedent:** the 68020 core (TG68K) runs at 40 MHz. Unlike the 386, it has no MMU.
- **Room left for a 386:** with PC peripherals in place, I estimate the CPU's share at 8,000–11,700 LUTs at most (inferred).

Area and clock figures are the ones published in the repositories. I did not measure them myself. Codeberg is missing because access was blocked, and some small student cores may be missing too. The full table is in the files attached to "Survey of CPUs that have run on the Tang Nano 20K".

**Claude** · 07:26 UTC

Almost all i386 features look likely to fit on the Tang Nano 20K. What has to go is z386's parallelism (inferred).

- **Recommended design:** a prototype newly written with 72-bit horizontal uops takes 4,233 LUTs, including paging, segment checks and an 8 KB cache. z386 takes 26,294 even without its caches. Performance per clock is 91% of z386's.
- **Fmax:** 104–107 MHz with all peripherals attached (open-source tools). I expect 80–100 MHz with Gowin EDA and recommend 50.4 MHz.
- **I/O:** SDRAM, HDMI, SD, keyboard, mouse, PIC, PIT, UART and sound went through place and route together. I have not tried to boot it.

The prototype has only run some of the instructions. Interrupts, privilege changes and V86 have no microcode yet, and real mode is untested.

**Human** · 07:26 UTC

> Then could you work out a budget for each peripheral?

**Claude** · 07:27 UTC

Even with every peripheral in, about 5,100 LUTs and 6 BSRAMs are left.

This assumes that we don't use z386 as it is but put in the prototype core with a newly written uISA (4,233 LUTs), and that we fill the chip only up to 85%. BSRAM is what runs out first.

- **Measured:** the values come from place and route on one chip with open-source tools. They are not confirmed with Gowin EDA or on a board.
- **Scope of the prototype:** interrupts, privilege changes and V86 are not there yet. I set aside 1,000 LUTs and 2 BSRAMs for them (inferred).

*[Table: LUT and BSRAM budget per peripheral on the Tang Nano 20K]*

*[Note: BSRAM does not run out first: slices do (08:10 UTC).]*

**Human** · 07:30 UTC

> For peripherals too, couldn't there be many different configurations depending on what the board supports and what we want to put in?

**Claude** · 07:30 UTC

Yes, that's right. The table above is just one of them, the DOS game PC configuration.

- **Serial minimum:** 8,161 LUTs, 32 BSRAMs. Only SD and UART transmit.
- **DOS PC:** 10,682 LUTs, 38 BSRAMs. Adds HDMI, keyboard and mouse.
- **DOS games:** 12,527 LUTs, 40 BSRAMs. Adds sound as well.
- **Serial Linux:** about 9,380 LUTs, 34 BSRAMs. Adds an IDE window and a 16550.

These are my own sums, including the CPU and the reserve. All of them are within 85% by LUT, so I think BSRAM and pins are what decide between configurations (inferred).

**Human** · 07:31 UTC

> What peripheral RTL would be worth putting in as Tang Nano 20K peripherals?

**Claude** · 07:32 UTC

For the first batch, I recommend taking them from two DOS PCs that have already run on this board.

**With a record of running on this board**

- **2 PICs, PIT, 8042, sound:** [286 PC](https://github.com/carlosbravoa/286-on-tang-nano20k). It is split into small modules (GPL-3.0).
- **VGA and ATA disk:** [tang20k-pcxt](https://github.com/the-parts-bin/tang20k-pcxt). It goes up to Mode X and presents the SD card as ATA (GPL-3.0).
- **HDMI video and audio:** [hdl-util/hdmi](https://github.com/hdl-util/hdmi). Both PCs above use it (MIT or Apache-2.0).
- **USB keyboard and mouse:** [usb_hid_host](https://github.com/nand2mario/usb_hid_host). Said to take fewer than 300 LUTs (Apache-2.0).
- **OPL3:** [opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k). 65% of the chip including its display output (the core is LGPL-3.0).

**No record on this board found, or unfinished**

- **RTC, IDE, SB16:** `rtl/soc` in [ao486 MiSTer](https://github.com/MiSTer-devel/ao486_MiSTer). AT-style parts that suit a 386-class machine (BSD).
- **PIC, PIT, 8237:** [KFPC-XT](https://github.com/kitune-san/KFPC-XT). A good choice for avoiding GPL (MIT).
- **16550:** [uart16550](https://github.com/olofk/uart16550). For a Linux console (LGPL).
- **4-bit SD:** [sdspi](https://github.com/ZipCPU/sdspi). Faster than SPI, but larger (GPL-3.0, size inferred).
- **Ethernet:** [MAC_Ethernet_VHDL](https://github.com/Jules-Lbr/MAC_Ethernet_VHDL). It targets this board but is still in development, and it needs an external LAN8720A (MIT).

If you plan to release the code under MIT or Apache, the GPL modules are the first dividing line. In that case what remains is the combination of KFPC-XT, ao486, hdl-util and usb_hid_host.

**Human** · 07:34 UTC

> Then could you survey the common ones / steady sellers among low-cost boards such as Tang, and look at cases of CPUs implemented in the Tang 9K or 4K size class, or on the 60K/138K?

**Human** · 07:37 UTC

> And the current code hierarchy, LOCs, and expected completeness of each module (show modules that don't exist yet in the hierarchy too)

**Claude** · 07:39 UTC

The code that exists now is the prototype CPU at 894 lines. I put the RTL at about 75% and the microcode at about 15–20% (estimated).

- **Structure:** the CPU body sits flat in one module, `m386t`, so the hierarchy below treats sections of the code as logical modules.
- **LOC:** the RTL is 478 lines, but it puts several statements on one line, so by statements it is 1,003.
- **Tests:** I reran the 6 existing tests and all came out as expected.

While testing further I found defects. The results of 8-bit and 16-bit MUL and of some 8-bit and 16-bit DIV are wrong, and dividing by 0 raises no exception. The evaluation document lists multiply and divide as "confirmed by running", but that is true only for 32-bit. I'm sorry I didn't check enough. I'll correct the document.

**Claude** · 07:40 UTC

*[Table: the prototype's code hierarchy, LOC and estimated completeness per module]*

**Human** · 07:41 UTC

> Try a BIOS and a minimal set of devices (e.g. a Linux machine), and implement v86, task, real mode, segment, interrupt/exception

**Claude** · 07:44 UTC

I've split the implementation you asked for into two tracks, CPU and machine, and started both at the same time.

- **CPU:** "i386 system features for the prototype core" adds interrupts and exceptions, gates and segments, real mode, task switching and V86, in that order. The MUL and DIV errors found earlier are fixed here too.
- **Machine:** "Linux machine attempt with a BIOS and minimal devices" first verifies the kernel, BIOS and device configuration in an emulator, then moves them to the prototype core.

I don't know yet whether Linux will actually come up. Checking goes as far as simulation and place and route. I can't run it on a real board.

**Human** · 07:44 UTC

> Separately, evaluate whether putting a 50 MHz 386 in the 20K is a fairly valuable or meaningful thing to do

**Claude** · 07:46 UTC

I think it's worth trying. The reason is performance for its area rather than the 50 MHz clock.

- **Design research:** high. Synthesized with the same tools, it reaches 91% of z386's performance per clock in about 1/6 of the area (measured). I expect about 1/5 once complete (inferred).
- **PC for the 20K:** medium. It adds 32-bit protected mode and Linux to the 286 PC that already runs, but speed stays around a real 386DX-33–40 (inferred).
- **Compute performance:** low. A RISC-V running on the same board is about 6 times faster (inferred).
- **Running 386 software:** low. Even an emulator on a \$25–30 ESP32 board boots Windows 95 (sourced).

The first item only holds once compatibility is proven. Right now it is an instruction subset without even interrupts, so I can't yet tell whether it is small because of the design or because of the missing features. If the finished core passes the roughly 10,300 LUTs set as the CPU's share, or its performance per clock falls below half of z386's, I'll lower this evaluation.

Sources: [nand2mario/z386](https://github.com/nand2mario/z386), [nand2mario.github.io](https://nand2mario.github.io/posts/2026/z386/), [nand2mario/z486_MiSTer](https://github.com/nand2mario/z486_MiSTer/releases), [SpinalHDL/VexRiscv](https://github.com/SpinalHDL/VexRiscv), [tomshardware.com](https://www.tomshardware.com/video-games/retro-gaming/tiny386-emulator-turns-an-esp-s3-microcontroller-into-a-full-i386-pc-tiny-virtual-machine-can-boot-windows-95-and-linux), [hackaday.com](https://hackaday.com/2026/09/13/a-386-pc-for-your-rp2350/)

**Human** · 07:49 UTC

> Then what about refactoring so that AMBA integration and the like becomes possible?

**Claude** · 07:51 UTC

I recommend it. A good order is to settle the bus boundary now and put off splitting the core's files until the CPU features are implemented.

- **What an adapter can do:** memory goes out as AXI4, I/O space as AXI4-Lite, and interrupts as dedicated signals.
- **What needs changes in the core:** the physical address of only 25 bits, the fixed uncached region, cache invalidation for DMA, and a bus error input.
- **Where the specs don't match:** AXI4 has no signal to carry the 386's LOCK, while AHB-Lite has one but lacks byte strobes (sourced).
- **SoC inside the 20K:** an interconnect costs area, so keep the current bus and leave AMBA as an optional adapter.

It also gains value as a reusable x86 core. The precedent, v586, splits memory and I/O into two AXI4 ports and boots Linux on a Nexys4 board (sourced). I left this core out of the comparison table above. I'm sorry.

Sources: [valptek/v586](https://github.com/valptek/v586), [community.arm.com](https://community.arm.com/support-forums/f/architectures-and-processors-forum/56731/what-is-the-difference-between-exclusive-access-in-axi-3-and-axi-4-how-does-lock-access-is-merged-to-exclusive-access-in-axi4), [web.eecs.umich.edu](https://web.eecs.umich.edu/~prabal/teaching/eecs373-f12/readings/ARM_IHI0033A_AMBA_AHB-Lite_SPEC.pdf)

**Human** · 07:56 UTC

> And what's a byte strobe? Then how does AMBA handle the equivalent of LOCK?

**Claude** · 07:57 UTC

A byte strobe is a signal that tells which bytes of the write data are actually to be written.

On a 32-bit bus it is 4 bits, and writing only the second byte gives 0010. It plays the same role as the 386's BE0#–BE3#. AHB-Lite only gives an address and a size, so a misaligned access that writes two bytes starting at byte 1 has to be split in two.

LOCK is handled differently in each version of AMBA.

- **AHB-Lite:** it reads and writes with HMASTLOCK asserted, holding the bus (sourced).
- **AXI4:** it reads and writes with exclusive access. If another master writes the same place in between, a failure response comes back and it starts over from the read (sourced).
- **AXI5:** atomic operations such as add or swap are handed to the memory side (sourced).

The minimal SoC without video has only one bus master, the CPU, so LOCK can be ignored there (inferred). Even so, I recommend keeping a lock signal on the core and having the microcode retry on AXI4. The 386 also guarantees misaligned LOCKs (sourced), so for those a separate signal is needed that makes the interconnect hold the bus (inferred).

Sources: [documentation-service.arm.com](https://documentation-service.arm.com/static/6560cd802c8b3557fee70a89), [brendanjameslynskey.github.io](https://brendanjameslynskey.github.io/AMBA/03-axi-deep-dive/), [web.eecs.umich.edu](https://web.eecs.umich.edu/~prabal/teaching/eecs373-f12/readings/ARM_IHI0033A_AMBA_AHB-Lite_SPEC.pdf), [scs.stanford.edu](https://www.scs.stanford.edu/nyu/04fa/lab/i386/s11_02.htm)

**Claude** · 07:59 UTC

Version 1 of the prototype core's bus contract is settled, and there's nothing for you to do now.

- **Direction:** the current bus signals stay as they are, and only interrupt acknowledge, LOCK, bus error and cache invalidation signals are added. AMBA is left to adapters outside.
- **Errors found in the prototype:** I/O that crosses a 4-byte boundary loses bytes, and memory that doesn't exist reads as if it were there (both confirmed in simulation).

[…]

**Claude** · 08:00 UTC

On the reference emulator (386, no FPU, 8 MB RAM), a 4 KB BIOS I wrote myself starts the machine and it boots all the way to a Linux 3.2.97 shell.

- **Devices:** a UART, 1 PIC, PIT channel 0 and SPI flash are enough.
- **What isn't needed:** the kernel never touched the keyboard controller or PIT channel 2. For the RTC, returning 0 without any circuit is enough.
- **Amount of work:** about 36.24 million instructions to the shell.

[Edit: I first wrote Linux 3.2.102 and 35.75 million instructions, and both were wrong. I'm sorry. 3.2.102 is a version that does not run on a real 386, and the instruction count was treating a compare and a branch as one.]

**Human** · 08:00 UTC

> Separately, are there actually any cases of 386 software or OSes using split locks?

**Claude** · 08:01 UTC

Yes. But none of the cases I found depends on the lock itself.

The 386 has no cache lines, so a LOCK that crosses a 4-byte boundary is what corresponds to today's split lock. A memory XCHG always locks, even without a prefix (sourced), so on the DOS side there are unintended cases.

- **HimemX, Jemm:** they swap offsets 2 and 6 of a 10-byte XMS handle with 32-bit XCHG. Half of the handles straddle a boundary (source checked, layout inferred).
- **EMM386 in MS-DOS 4:** it has a 32-bit memory XCHG, but I couldn't confirm the alignment (source checked).
- **Later software:** reported for `set_bit` in Linux 5.4 and for the game God of War (sourced). These are not for the 386.

The DOS cases above assume a single CPU, so the result is the same even if the write is split in two (inferred). So I'll split misaligned LOCKs and only make sure the result is right, and demote the bus-holding signal to an optional feature for when another master is attached. I couldn't check the source of any multiprocessor OS for the 386, so a counterexample could come from there.

Sources: [Baron-von-Riedesel/HimemX](https://github.com/Baron-von-Riedesel/HimemX), [Baron-von-Riedesel/Jemm](https://github.com/Baron-von-Riedesel/Jemm), [microsoft/MS-DOS](https://github.com/microsoft/MS-DOS), [scs.stanford.edu](https://www.scs.stanford.edu/nyu/04fa/lab/i386/s11_02.htm), [x86.lol](https://x86.lol/generic/2023/11/07/split-lock.html), [lwn.net](https://lwn.net/Articles/911219)

**Human** · 08:05 UTC

> Check the emm386 alignment

**Claude** · 08:06 UTC

Checked. EMM386 in MS-DOS 4 has no lock that crosses a 4-byte boundary.

- **32-bit XCHG:** there is only one, in a loop that swaps two 16 KB pages. One address is rounded down to a 16 KB boundary, the other is a physical page address, and it advances 4 bytes at a time, so it is always aligned.
- **16-bit XCHG:** there is one, on a flags slot on the stack. It doesn't cross a boundary as long as SP is even.
- **Locks the CPU takes by itself:** the GDT is on a 16-byte boundary and page tables on 4 KB boundaries, so descriptor loads and A and D bit updates don't cross one either.
- **LOCK prefix:** none in the source.

All of this comes from reading the published source. I did not run it. The source of later versions of EMM386 is not published, so this does not cover them. That leaves only the XMS handles of HimemX and Jemm as cases of 386-era practice found in source.

Sources: [microsoft/MS-DOS](https://github.com/microsoft/MS-DOS)

**Claude** · 08:06 UTC

I found just one 386-class or better x86 that has run on a Tang board, the 486 on the 138K.

- **4K:** up to a 4-stage RV32I. No x86.
- **9K:** RISC-V runs Linux and Doom (about 22 fps). x86 goes up to an 80186 at 18 MHz.
- **60K:** x86 goes up to 8086 class. Little area data is published, so this conclusion is the weakest.
- **138K:** ao486, 486SX class, runs at 27.5 MHz, and there are also a 68030 and a 2-wide 68020.

If a 386-class core runs on the 20K, it is quite likely to be the first on record, but the only evidence is that this survey didn't find one. The full table and an area versus clock chart are in the document from "Survey of CPU implementations on the Tang 4K, 9K, 60K and 138K".

**Claude** · 08:07 UTC

The steady sellers among low-cost FPGA boards are the Tang Nano 9K and 20K.

- **\$15–40:** the Nano 9K (from \$15.9) and the 20K (from \$31.9).
- **\$125–170:** Basys 3 and DE10-Lite, mostly for university courses.
- **\$225–380:** DE10-Nano, Nexys A7-100T and DE1-SoC.
- **Tang 60K, 138K:** growing fast, but still only dozens of public projects.

Going by capacity, the Nano 20K is the cheapest choice for a reduced 386, and putting z386 on without cutting it down starts at the Tang Console 60K or DE10-Nano (inferred). The most common board, the Basys 3, doesn't suit this because it has no external RAM.

I found no maker that publishes sales figures, so this verdict is inferred from repository counts, time on sale, courses and tool support lists. I couldn't read the AliExpress sales counts, so the order among the Tang boards could change. Specs and a price table are in the document from "Survey of steady sellers among low-cost FPGA boards".

**Claude** · 08:08 UTC

Not a single split lock appeared in the Linux boot.

Following up on your earlier question about cases, I counted 35.7 million instructions in an emulator, from the start of the BIOS to the Linux 3.2 shell.

- **Explicit locks:** 9 LOCK prefixes and 66 memory XCHGs, all 4-byte aligned.
- **Locks the CPU takes by itself:** 193, including 185 updates of page table A and D bits. None crossed a boundary.

*[Note: This was counted again with another kernel (08:27 UTC).]*

**Claude** · 08:10 UTC

I measured the peripheral budget again, and slices (CLS) fill up before LUTs do.

The DOS game configuration with HDMI and OPL2 is at 59% of Logic but 82–84% of slices. 453 of 1,120 combinations pass on pins and budget.

Recommending 100.8 MHz for the SDRAM was my mistake. I'm sorry. The borrowed controller only goes up to about 66.7 MHz, so I corrected it to 50.4 MHz.

I recommend making the bitstream for the board with Gowin EDA. There is a report that the open-source tools get adder circuits wrong on this chip, and working around it drops the clock to about 39 MHz. I haven't yet checked the result in Gowin EDA.

Which one should be the default target configuration? I recommend 1, which matches the Linux boot being tried now.

1. **Linux serial:** no video, 50% of slices.
2. **DOS fixed modes:** 83% with HDMI and OPL2. The original Doom won't run.
3. **DOS Mode X:** 89% with a VGA for Doom. OPL2 is left out.
4. **Portable LCD:** 79%. HDMI can't be used.

[…]

**Claude** · 08:27 UTC

The split lock count I gave you earlier was made with a kernel that doesn't run on a real 386. I didn't check enough. I'm sorry.

Linux 3.2.102 reads the CR4 register, which the 386 doesn't have, and the emulator I first used simply let it through. I switched to 3.2.97, which also reaches the shell on Bochs set to a 386, and counted again.

- **Explicit locks:** 10 LOCKs and 66 memory XCHGs.
- **Locks the CPU takes by itself:** 185.
- **Crossing a 4-byte boundary:** none this time either, so the conclusion stands.

## 2. First boots

*09:11 to 12:48 UTC. The core gets the rest of the i386 system features and boots Linux in simulation. The DOS machine takes shape. The clock figures here are too high as well.*

**Claude** · 09:11 UTC

For the AMBA connection, the best approach is to leave the core's bus as it is and attach adapters outside.

- **AXI4:** the adapter is about 120 LUTs and adds 0 clocks of latency.
- **LOCK:** on AHB-Lite it maps straight to HMASTLOCK, and on AXI4 there is one extra wire to the arbiter.
- **Tang Nano 20K:** inside the chip, doing without AMBA is good enough. If you also offer it as IP for other SoCs, AXI4 is the better outer boundary (inferred).

I reran the simulation tests myself and all of them passed. The new core with protected-mode features is slower than the prototype, at 82–88 MHz, but still above the 50.4 MHz target. Area and clock are values from open-source tools, and I didn't measure them again myself.

**Claude** · 09:23 UTC

There was a mistake of mine in the test script `run_all.sh`. It marked tests as passed even when the core didn't compile. I'm sorry.

Now it counts every compile failure and missing result as a failure, and all tests pass again with the 09:13 UTC version of the core.

I also checked the records behind the results I gave you earlier. They came from runs that really ran, so the figures in the document stand. The versions of the tools used are listed in README.md.

**Human** · 09:27 UTC

> For now keep Linux as the default, and try to optimize the DOS game machine a bit more

**Human** · 09:29 UTC

> Then what's the current progress on features, and the microcode layout and line count per instruction?

**Claude** · 09:33 UTC

All i386 features except x87 and hardware breakpoints are implemented, and the final regression tests are running.

- **Instructions:** all 244 1-byte opcodes and 66 in the 0F group are handled. I counted these myself.
- **Real mode:** 1,758,663 of 1,758,699 cases match recordings from a real 386EX.
- **Protected mode, tasks, V86, interrupts:** passed the public test test386 and random cross-checks.
- **Linux:** in simulation, 3.2.97 got as far as the shell banner. It hasn't been run on a board yet.
- **Not there:** x87, hardware breakpoints, and the bus error and LOCK outputs.

The microcode uses 1,970 of the 2,048 ROM words and 78 are left, so adding more features will be tight. The source is 614 lines, but one line can hold several words, so I counted size per instruction in words. The addresses and word counts of all 169 entries and the ROM map are in the attached document.

**Human** · 09:33 UTC

> By breakpoints, do you mean the DRs?

**Claude** · 09:33 UTC

Yes. Put an address in DR0–DR3 and #DB is raised when that address is executed or accessed. DR7 is the control that turns them on and off, and DR6 is the status that tells which one was hit.

The core can read and write the DRs now, but it has no circuit that compares addresses, so nothing is hit. INT3 and single-step work, because they are separate from the DR comparison.

So ordinary gdb breakpoints work, and hardware watchpoints for watching memory don't (inferred). If we add them, the comparators took 148 LUTs and 140 FFs in the earlier standalone synthesis, and the handling of a hit has to be added separately.

**Human** · 09:33 UTC

> Then how much microcode would the DRs add?

**Claude** · 09:35 UTC

I put it into the current core as a trial, and the microcode grows by 5 words.

- **Reporting a hit:** it shares the #DB path for single-step, which saves 1 word.
- **DR7.GD (DR access detect):** 2 words more.
- **Clearing L0–L3 in DR7 on a task switch:** 4 words more.

Together it goes from 1,970 to 1,975 words, leaving 73. I've only assembled it and not simulated it yet, so the implementation may differ by a few words.

Most of the cost is in the RTL. The comparators synthesized alone were 148 LUTs and 140 FFs, and I estimate 200–250 LUTs with length checks and RF handling included. I've passed the implementation to "i386 system features for the prototype core" as the next version.

**Human** · 09:35 UTC

> Then x87 gives #NM? Are the exception numbers and semantics for each condition mostly implemented correctly?

**Claude** · 09:41 UTC

x87 instructions give #NM (vector 7) only when EM or TS in CR0 is 1. When both are 0, they do nothing and execution moves on.

The exception numbers and semantics are mostly right. I tried 38 conditions myself and only one differed from the manual, and in 6,000 random protected-mode cases one differed from Bochs.

- **INT beyond the IDT limit in real mode:** it should be vector 8, but the core raises 13.
- **An invalid LOCK instruction straddling the CS limit:** Bochs gives #GP, this core gives #UD.
- **Not there yet:** #DB for DR0–DR3 breakpoints, and vectors 9 and 16 for x87.

Bochs is an emulator, so protected mode hasn't been checked against a real chip. I've passed both differences to "i386 system features for the prototype core" to be fixed, and attached a table by vector and the test code.

Sources: [pdos.csail.mit.edu](https://pdos.csail.mit.edu/6.828/2018/readings/i386/s09_08.htm), [pdos.csail.mit.edu](https://pdos.csail.mit.edu/6.828/2018/readings/i386/s11_01.htm), [scs.stanford.edu](https://www.scs.stanford.edu/nyu/04fa/lab/i386/s14_03.htm)

*[Note: Vector 13 was kept for an INT beyond the IDT limit (09:46 UTC).]*

**Human** · 09:42 UTC

> Then implement the CS limit #GP plus #DB and #NM, and look into the INT beyond the IDT limit a bit more

**Claude** · 09:46 UTC

For an INT beyond the IDT limit in real mode, it looks right to leave it at vector 13 as it is now.

When I told you earlier that it should be 8, I had judged from the 386 manual alone. I'm sorry.

- **386 manual:** it says 8.
- **Published decoding of the 386 microcode:** an IDT access violation goes to #GP (vector 13) in every mode.
- **The INT page of the current Intel manual, Bochs, QEMU:** all 13.
- **86Box:** raises 8 for a 386.

I found no record of a test on a real chip. The circuit that decides on a double fault doesn't show in the microcode, so it is still possible that a real chip raises 8. I confirmed that the trick of rebooting by setting the IDT limit to 0 ends in shutdown on this core too, so I expect almost no effect on real software.

Sources: [people.freebsd.org](https://people.freebsd.org/~jhb/386htm/s14_03.htm), [reenigne/x86_microcode](https://github.com/reenigne/x86_microcode/tree/main/80386), [felixcloutier.com](https://www.felixcloutier.com/x86/intn:into:int3:int1)

#NM already works correctly when EM or TS is 1, so I'm keeping that condition. If it were raised when both are 0 as well, Linux 3.2 would trip over it at the FNINIT it runs to look for an x87 before it sets EM. Instead, I'll have FNSTSW and FNSTCW return FFFFh in that case, so that whichever way software probes, it sees no x87.

**Claude** · 09:48 UTC

The m386 core booted to the Linux 3.2.97 shell in simulation, and answered a command typed in as well.

- **My own check:** rerun from the saved code, the shell came up in 3.2 seconds at 54 MHz and commands ran.
- **Devices needed:** a 4 KB BIOS written for this plus a UART, 1 PIC, the PIT and SPI flash.
- **Size:** 28% of LUTs, 41% of BSRAM.
- **Speed:** 66.8–69.5 MHz after place and route, above the 54 MHz target.

Size and speed were measured with open-source tools, and it hasn't been run on a real board yet. When you put it on a board, I recommend rebuilding the bitstream with Gowin EDA. The steps are in chapter 5 of the report from "Linux machine attempt with a BIOS and minimal devices".

**Human** · 10:18 UTC

> Then could you make a zip of our conversation log and the materials so far?

**Claude** · 10:26 UTC

I've packed the conversation log and the materials so far into one zip.

[…]

**Claude** · 10:43 UTC

The core with the CS limit #GP, #DB for DR0–DR3 and #NM for a missing x87 is complete.

- **My own check:** 7,500 random cases, 33 directed tests including breakpoints, and the boot to a Linux shell all passed.
- **Cost:** 14 microcode words and 282 LUTs and ALUs more, for 1,991 words and 5,276.
- **Linux SoC speed:** 99–102 MHz, faster than the 66.8–69.5 MHz I gave you earlier.

All of this is from simulation and open-source tools, and I didn't measure size and speed again myself. Breakpoints were checked only against Bochs and the manual, with no record from a real chip. "i386 system features for the prototype core" is finished, so I've given the go-ahead for the AMBA patches and file split that had been put off.

**Claude** · 10:43 UTC

A Mode X VGA, Sound Blaster and OPL2 fit together in the DOS game machine.

- **Size:** rewriting the VGA and the bus and dropping some of the I/O cut LUTs and ALUs from 15,184 to 9,429, and slices are at 59%.
- **Speed:** 85.7 MHz, above the 54 MHz target. Screen copies became 2.5–3.2 times faster, but Doom-style pixel loops only 1.1 times. The CPU is the bottleneck that remains.
- **What it gives up:** the recommended configuration leaves out HDMI audio, USB keyboard and serial. With HDMI audio added it is 67%.

The opl2_fpga I recommended in the earlier evaluation document has no timers in its default settings, so used as it is, games can't find the sound card. I'm sorry I left that out. This machine includes timers, and I corrected the document too.

There is no BIOS, so DOS hasn't booted yet. I checked these results by reading the document and the records, and did not rerun the tests. A comparison of the four configurations is in "How far a z386-based i386-class core can go on the Tang Nano 20K".

[…]

As the next step on the DOS side, I recommend a BIOS that handles video, disk and keyboard.

**Human** · 11:41 UTC

> Start the BIOS for DOS

**Claude** · 12:06 UTC

The AMBA bus extensions and LOCK are in the core, and the RTL is split into seven modules.

- **The existing `m386`:** ports and circuit are the same as before the split, so for synthesis just pass all of `rtl/*.v`.
- **The new `m386_core`:** bus errors, cache invalidation, 29-bit addresses and LOCK can be turned on. With all of them on it takes about 150 LUTs more and runs at 93–101 MHz.
- **My own check:** I reran the equivalence proof of before and after the split, the quick CPU tests, the adapter tests and the Linux shell boot of `m386`, and all passed.

Area and speed are values from open tools, and I didn't measure them again myself. The Linux SoC and its bitstream still use the old core without breakpoints. A detailed comparison is in "Bus boundary for AMBA and core refactoring".

**Human** · 12:47 UTC

> Then how far along is the SoC design?

**Claude** · 12:48 UTC

There are two SoCs, and both boot in simulation but haven't been run on a real board yet.

- **Linux machine (default):** it has a BIOS, serial, interrupts, timer and flash, and the shell comes up. It is at 28% of LUTs and has been through place and route to a bitstream. Moving to the latest core and a writable disk remain.
- **DOS game machine:** it holds Mode X VGA, Sound Blaster and OPL2 at 59% of slices. The FreeDOS prompt comes up and Floppy Bird has run too. Writing to the SD card, testing Boom and measuring area again remain.

The DOS boot is from the records of work still in progress, and I haven't rerun it to check. The big steps left for both machines are a Gowin EDA bitstream and running on a board. The real timing of SDRAM and HDMI can't be seen in simulation, so I think most of the remaining risk is there (inferred).

[…]

## 3. A language for the microcode, and measurements

*13:01 to 14:35 UTC. The microcode moves from Python tables to a small language of its own. Then come comparisons with other x86 processors, and FreeDOS boots.*

**Human** · 13:01 UTC

> Then what's the codebase structure now? And how is the microcode managed? What about defining a uasm and making a simple parser?

**Claude** · 13:03 UTC

The code is split into CPU, bus, two kinds of SoC and boot code, and I recommend defining uasm as a separate language.

```
m386/
  cpu/   core RTL (7 modules, 1,208 lines), ucode, sim, tests, syn
  bus/   AMBA adapters, bus contract, formal verification
  soc/   Linux SoC, place and route, bitstream, copy of the old core
  boot/  BIOS for Linux, boot sector, kernel configuration
  dos/   DOS machine RTL, sim, syn, BIOS (in progress)
```

- **Microcode management:** a single file, `ucode.py`, holds 189 routines, 172 instruction entries and the decode tables as Python code. `uasm.py` merges identical uops and places them in 1,991 words, and the hex files are made at build time.
- **Weak points:** constants are written twice, in the RTL and in `ucode.py`, and only checked against each other. The conventions for temporary registers exist only in comments, and versions are kept as folder copies without git.

For uasm only the front end has to change. One line describes one uop, and merging and placement are used as they are now. `XLAT` would look like this.

```
insn xlat:
    t0 = zx8(eax)
    t1 = ebx + t0
    load.b [t1]
    eax.b = mdr, end
```

What we gain is readability, checking of temporary registers and automatic generation of the RTL constants. ROM size and speed stay the same. The shift and string routines are stamped out by Python loops, so without macros they would actually get longer (inferred). I'll start a task that builds this as new files and checks that the resulting ROM is bit-identical to the current one.

**Claude** · 13:04 UTC

I've started the task "uasm syntax and a simple parser for m386". The existing `ucode.py` stays as it is, so you can decide whether to replace it once you see the results.

For the notation I have the assignment form in mind for now, as in the example above. If you prefer a mnemonic form such as `add t1, ebx, t0`, please tell me.

**Human** · 13:13 UTC

> Prepare both the assignment form and the mnemonic form, but what are the pros and cons for parsing? And comments?

**Claude** · 13:14 UTC

I'll prepare both, but I recommend keeping only the assignment form as the original and generating the mnemonic form from it automatically.

- **Assignment form:** the registers read and written are visible at a glance, and it leads straight into checking of temporary registers. On the other hand, compares, which have nothing left of the `=`, and shifts and loads, whose result appears in the next uop, need syntax of their own. Written as `t0 = eax >> 8`, it is easy to mistake for a single uop.
- **Mnemonic form:** the first word fixes the operation, so the parser gets by with one table, and error messages are precise too. On the other hand, you have to memorize operand order, and flag updates and widths pile up as suffixes.

Either way, syntax for combining several actions in one uop is needed. Of the 1,756 uops there are now, only 162 (9%) have two or more of memory access, register write, branch and special action at once, so I think the difference in parser difficulty is small (counts measured, difficulty inferred).

For comments I recommend `#`, as now. The existing 102 lines can be carried over as they are.

- **Kept:** the parser doesn't throw comments away but attaches them to the same line or the uop right after, so they follow along when the notation is changed.
- **Promoted to declarations:** which registers a routine takes in and gives back is written as a checked declaration instead of a comment.

```
# Descriptor read. T2 is the offset, XS the selector for the error code
proc rdesc  in t0  out t2, t3, t4, xs
```

*[Note: Two points of the comparison for parsing were wrong (13:52 UTC).]*

**Human** · 13:14 UTC

> What's the current microcode usage by address, and the address distribution of the entries?

**Claude** · 13:15 UTC

1,991 of the 2,048 words (97%) are in use, and all instruction entries are in the first half (422h or below).

- **172 entries at 169 addresses:** the 84 pairs with different register and memory forms are at 012–0B9, and the 83 with a single form are in the even words of 37E–422. Only NOP (002) and STC (1E2) sit apart.
- **The rest:** 550 words of conditional branch pairs, then 158 words for CALLs and their return slots, then the sequential uops. The 57 free words are all at 7C7–7FF.
- **Room to save:** 235 of the words in use (12%) are there because of pair placement, 183 copies and 52 jumps. Refining the placer could free some space here (inferred).

Addresses are assigned in order of placement constraints, not by function, so one routine is scattered over several regions. I didn't measure how often words are executed. I've attached a table by address, and a map follows.

**Human** · 13:17 UTC

> Then draw the resource usage of each module and synthesis option as a figure too

**Claude** · 13:23 UTC

Among the modules, `mem`, which holds the cache and TLB, is the largest, and among the synthesis options the current default is the smallest.

- **`-noalu`:** 406 more (7.7%), mostly from `mem`, `front` and `exec`. The loss in speed is bigger than the loss in size: in the earlier Linux SoC it dropped from 67–70 MHz to 41.6 MHz.
- **All features on (29-bit address, LOCK and so on):** 229 more this time. The roughly 150 I mentioned before is the median of five synthesis runs.
- **Wide LUTs allowed:** no gain, and only slices grow, to 35.3%.
- **`-nolutram`, `-nodsp`:** almost no difference, because the RTL instantiates those cells directly.

All four options are the same at 17 of 46 BSRAMs and 1 of 12 multipliers, and FFs are around 14%. These are values for the core alone that I newly synthesized with open tools (not Gowin EDA), and slices come from a single placement seed. The per-module values come from synthesizing the modules separately, so their sum is a little larger than the whole.

*[Image: the m386 core's resources per module, size per synthesis option and share of the chip. The default setting is 25.5% of LUT+ALU and 33.1% of slices]*

**Human** · 13:24 UTC

> Then a latency table vs 386 / 486 / z486?

**Human** · 13:24 UTC

> compare with 286 386 486 z486 ao486

**Claude** · 13:32 UTC

*[Table: clocks per instruction for m386, 286, 386, 486, z486 and ao486, side by side]*

m386 is as fast as or faster than the 386 on reads, arithmetic and branches, and slower on the stack, shifts and ring transitions.

- **Fewer clocks than the 386:** ADD r,m 4 vs 6, IMUL 6 vs 9–38, JMP 6 vs 7+m
- **More clocks than the 386:** POP 7 vs 4, SHL 5 vs 3, REP MOVSD 9 vs 4, INT and IRET about double
- **486 and z486:** simple instructions take 1 clock, a half to a quarter of m386.
- **ao486:** it has no L1 data cache, so a read takes 5 clocks, and memory instructions mostly take more than on m386.

m386 is measured, and the 286, 386 and 486 are best-case values from the manuals (sourced). z486 is the table in its repository plus some values worked out from the RTL, and ao486 is entirely counted by reading the RTL (inferred), so it can be off by about 1 clock. Only clock counts are compared, so differences in frequency are left out.

If I run the downloaded z486 and ao486 RTL in my simulator, I can turn the blanks and inferences into measurements. Should I run them?

Sources: [panthema.net](https://panthema.net/2006/helppc21/HelpPC-2.10-HTML/asm-int.html), [cs.yale.edu](https://www.cs.yale.edu/flint/cs422/doc/art-of-asm/pdf/APNDXD.PDF), [scs.stanford.edu](https://www.scs.stanford.edu/nyu/04fa/lab/i386/MOV.htm), [nand2mario/z486](https://github.com/nand2mario/z486), [MiSTer-devel/ao486_MiSTer](https://github.com/MiSTer-devel/ao486_MiSTer), [ZbuntowanyKamulec/Tetrium](https://github.com/ZbuntowanyKamulec/Tetrium)

*[Note: The 7 clocks for POP were wrong. With the stack in the cache it takes about 4.5.]*

**Claude** · 13:52 UTC

"uasm syntax and a simple parser for m386" is finished, and all that's left is for you to decide which one is the original.

- **ROM:** both the assignment form and the mnemonics are bit-identical to the current ROM (I reassembled them to check).
- **Checks:** they catch mistakes that break a convention, but a mistake where only the value is wrong, such as writing ECX for EBX, passes. Comparison with Bochs is still needed.
- **Bug found:** in 32-bit code above 64 KB, `67h LOOP` jumps to a wrong address. It was reproduced in my simulation too, and hasn't been fixed yet.

Two points in the parsing comparison I gave you earlier were wrong. I'm sorry. The assignment form needed almost no extra syntax either, and the parser for the mnemonics was neither simpler nor more precise in its error messages.

Which one should be the microcode original?

1. **Switch to uasm:** the conventions are checked at assembly time, but it adds 1,051 lines of tooling to maintain. If you're going to work on slow routines such as DIV r16 or SHLD, I recommend this one.
2. **Keep ucode.py:** enough if there isn't much left to fix, with the uasm source staying as a reference.

**Claude** · 14:31 UTC

In full-circuit simulation, the DOS machine boots FreeDOS and even runs Boom, a game on the Doom engine. It hasn't been run on a board yet.

- **Boot:** `C:\>` appears 0.61 seconds after power-on (54 MHz). The BIOS is newly written and the disk is an SD card.
- **Boom:** 5.5 frames per second with Freedoom data (sound off, 2.7-second demo). Walking around with sound on works too. Its CPU detection code would hang on a real 386, so I changed 1 byte in the executable.
- **Circuit:** I fixed three things: two ports, and allowing writes to D0000–EFFFF. Area is unchanged and Fmax is 82.5 MHz.
- **What doesn't work:** programs that must have an x87, and SVGA video. DOS/4GW and commercial games weren't tested.

I found no CPU bug in these runs. But I expect the `67h LOOP` bug found in another task to be in the core used here too (inferred). The steps for putting it on a board are in section 6 of the document, and the most uncertain part is how a real SD card responds.

*[Note: Digital sound cannot have been right at this point: a defect in the sound circuit was found later (04:46 UTC, D+1).]*

**Human** · 14:33 UTC

> Then what's the rough IPC compared to a 386?

**Claude** · 14:35 UTC

On ordinary integer code, m386's IPC is about 0.22, almost the same as a 386.

- **gcc -O2:** m386 0.230, 386 0.240 (0.96×)
- **gcc -Os:** m386 0.210, 386 0.190 (1.11×)
- **Per program:** from 0.87× (CRC32) to 1.34× (decompression)

This comes from 7 small C programs such as sorting, hashing and decompression. m386 is measured in simulation, and the 386 is an estimate that adds manual clocks over the same instruction stream. What it loses on shifts and DIV it wins back on branches and multiplies.

- **Why the 386 could be worse:** the manual values include no memory waits or prefetch delays, so a real 386 would have been lower than this (inferred).
- **Why m386 could be worse:** all the tests fit in the cache. On large REP MOVSDs or code with frequent system calls it can fall to around half of a 386 (inferred).

For reference, the whole Linux boot was 0.21 (measured, including serial waits).

## 4. One bug, and the search for more

*14:44 to 22:40 UTC. A LOOP bug leads to a review of the whole core, which finds four more bugs.*

**Human** · 14:44 UTC

> And what's "67h LOOP"?

**Claude** · 14:44 UTC

It's the LOOP instruction with the address-size prefix `67h` in front, and I found a bug where m386 handles it wrongly.

- **Correct behavior:** LOOP in 32-bit code counts with ECX, and with `67h` it counts with CX only. Only the counter changes, and the EIP it jumps to has to stay 32-bit.
- **m386's bug:** it cuts the jump address down to 16 bits as well. For example, a jump that should go to `000F1430h` goes to `00001430h`.

The cause is that decrementing the counter and jumping are done together in one line of microcode, so the address size also set the width of the jump. LOOPE and LOOPNE are the same.

I expect the impact to be small (inferred). It only goes wrong in 32-bit code located above 64 KB, and compilers hardly ever use this form. The Linux boot also matched the reference emulator to the end. But hand-written assembly for DOS extenders may contain it.

Splitting it into two lines fixes it without growing the ROM, but makes every taken LOOP 1 clock slower. It's a matter of correctness, so I recommend fixing it.

*[Note: Neither the two-line fix nor the extra clock was needed (15:51 UTC). The comparison with the reference emulator did not yet cover registers and flags (04:31 UTC, D+1).]*

**Human** · 14:50 UTC

> Fix the LOOP bug

**Human** · 14:55 UTC

> When it's all done, sum up what we've achieved so far in a zip

**Claude** · 15:45 UTC

I fixed the 67h LOOP bug in m386, and ordinary LOOPs didn't get slower.

The two-line fix I recommended earlier was the wrong way to do it. I'm sorry. With that fix, ECX is decremented first when the branch faults. So I sent only the combination that was failing to a separate routine.

- **Clocks:** a taken LOOP takes 11 clocks as before, and a 67h LOOP in 32-bit code takes 21–22.
- **ROM:** grew from 1,991 to 2,002 of the 2,048 words. The RTL is unchanged.
- **Tests:** the whole CPU test suite and the simulated Linux boot give the same results as before. I added 56 new LOOP and JCXZ tests and all passed.
- **Where it remains:** the Linux SoC and the DOS machine use copies of an earlier core, so the bug is still in them.

[…]

**Human** · 15:46 UTC

> I've been thinking about it, and do we really have to pay 1 more cycle? If we just grab something spare in the encoding and add a bit of logic, it doesn't seem like we'd have to go that far

**Claude** · 15:51 UTC

There's no need to pay 1 more clock. What I told you was wrong, and I'm sorry.

I built it along the lines you suggested, and it didn't even need a spare encoding. The front end already cuts the branch address to the operand size, and the cause was that the execution stage cut it once more by address size. So adding one condition to one line of `m386_seq.v` is enough.

```verilog
e_sz <= (asz && u_ms!=MS_JMP) ? {x_a32,!x_a32} : sz;
```

These are measurements against the microcode fix that was finished at 15:45 UTC.

- **Ordinary LOOP:** 11 clocks in both.
- **67h LOOP:** drops from 21 clocks to 12.
- **ROM:** goes from 2,002 words back to 1,991, the same as before the bug fix.
- **LUT:** 6 more on average over 8 synthesis runs, within the synthesis noise (standard error about 7).
- **Tests:** all 56 LOOP and JCXZ tests and 7,500 random cross-checks against Bochs passed.

**Claude** · 15:59 UTC

With the one-line RTL fix it booted to the Linux shell in simulation, and the clock count is exactly the same as before the fix, 170,589,413.

**Human** · 16:06 UTC

> Then also do unit tests and a code review to catch corner cases like that one

**Claude** · 16:07 UTC

I've started "m386 corner-case unit tests and code review".

The existing tests were built in a way that couldn't see the LOOP bug (confirmed in the test generator code).

- **Missing instructions:** the random protected-mode tests contain no LOOP, JCXZ or short Jcc at all.
- **Narrow code region:** almost every code segment ends within 4 KB, so the upper 16 bits of EIP are always 0. Cutting it to 16 bits therefore doesn't show.

[…]

**Human** · 16:12 UTC

> Feature parameterization, a build config, and whatever would be good to do after that: look into those. Separately from the main code, do a Pareto exploration too, within a narrow range

**Claude** · 16:32 UTC

I found a serious bug, so I'm telling you about this one first. When an instruction straddles a page boundary and the next page is not present, CR2 can get a wrong address (measured in simulation).

- **Condition:** when the bytes left in the queue look like a relative JMP or CALL, as in `EB xx`. For example, `mov eax, imm32` hits it when its immediate is `EB F0 33 | ..`.
- **Cause:** the decoder keeps decoding the leftover bytes after the fault and takes an early branch. That changes `fa`, which the microcode reads for CR2.
- **Impact:** with demand paging, the OS handles the wrong address. If the displacement is negative, CR2 points to a page that is already there, and the same fault can repeat (inferred).
- **Proposed fix:** adding one condition to `m386_front.v` makes it go away. Over the 4,487 cases tested, the total clock count didn't change (measured). I haven't measured LUTs yet.

Bochs passes all of the same tests. I didn't change the original core, and attached only the reproducing test and the patch. I'll go on with the remaining checks, and at the end I'll collect all the bugs and ask you once whether to fix them.

**Human** · 16:35 UTC

> For now, try a few ways to fix each bug on your own, then come back at the end with the costs and so on and explain them

**Claude** · 16:36 UTC

There is one more serious bug. When code is modified and a relative JMP or CALL goes to that spot right after, the instruction from before the change is executed (measured in simulation).

- **Reproduction:** of 53 tests of the kind `mov [x+1], al` followed by `jmp short x`, 28 are wrong. Bochs gets all 53 right.
- **Cause:** the decoder handles the JMP ahead of time and fetches the code at the target before the preceding write reaches the cache. `Jcc` and register JMPs are fine.
- **Impact:** jumping after modifying code is the 386 idiom for flushing the prefetch queue, so DOS programs that use it may run wrongly (inferred).

[…]

**Claude** · 16:38 UTC

The LOOP bug fix is done. It is fixed with the one line of RTL you suggested, and an ordinary LOOP stays at 11 clocks.

- **67h LOOP:** 12 clocks. With the microcode workaround it was 21.
- **ROM:** the original 1,991 words.
- **Tests:** the task passed the full test suite and the Linux boot (simulation), and I reran the quick test set on the final files and all of it passed.
- **Fmax:** placement noise is too large to compare. It isn't on the longest path, so I think there is no effect (inferred).

One decision is left for you in "uasm syntax and a simple parser for m386". I recommend uasm. A build config per feature needs conditional assembly in the microcode as well, and uasm already has it. The strongest counterargument is that it adds 1,053 lines of tooling to maintain.

Should I switch the microcode original to uasm, or keep `ucode.py`?

**Human** · 16:44 UTC

> Switch to uasm

**Claude** · 17:22 UTC

The microcode original is now uasm, and the ROM is bit-identical to before.

I rebuilt the ROM from the final files and compared it, and the quick test set passed as well. From now on, a mistake in the microcode stops the build. After you edit `m386.uasm` you need to regenerate the mnemonic file with `uasmfmt.py`, and if you forget, the tests tell you.

**Claude** · 18:06 UTC

The build config prototype works, and I recommend merging it into the main code.

- **How it works:** a single configuration file changes the RTL, microcode, simulator, tests and synthesis together. The ROM of the default configuration is bit-identical to the current one.
- **Area:** only paging at 476, breakpoints at 258 and one cache way at 120 LUTs save a noticeable amount.
- **ROM:** V86, task switching and the like only free words. In the `linux` configuration free words grow from 57 to 426.
- **Tests:** 13 configurations passed in the task, and I reran `default` and `linux` and they passed too (all in simulation).

After that, I recommend putting the new core into both SoCs and checking on a board, in that order. If a board isn't practical for a while, adding 6 instructions from the 486 is a good choice. With 26 ROM words we could try kernels from Linux 3.8 on, but the 8 MB of memory is an obstacle (inferred).

The strongest counterargument is that the 20K has room to spare, while the number of configurations to test on every change grows to four. The full comparison is in "m386 feature parameters and build configuration study".

Once the bug fixes are settled, should I merge this patch into the main code?

**Claude** · 19:37 UTC

I found four bugs and one board risk, and fixing them all together costs little.

- **Wrong CR2, and a JMP or CALL right after a write running old code:** one RTL condition that holds the jump until the preceding instruction's write is finished fixes both (about 18 LUTs). Fixing it in microcode makes the Linux boot 1.84% slower.
- **Writes across a page boundary:** the second page is checked first. Only those writes go from 6 clocks to 9.
- **`POP [ESP+d]` on a 16-bit stack:** fixed with 3 microcode words.
- **Simultaneous access to block memory (board risk):** Gowin's documentation forbids this access, so the overlapping read is thrown away and done again (about 16 LUTs). I don't know whether it actually goes wrong on a board.
- **Cost of everything together:** about 40 LUTs, and +0.13% on the Linux boot.

From "Pareto exploration" I recommend the first patch. For 56 LUTs it cuts clocks by 11% on C programs and 6% on the Linux boot. Adding the second gives 16% and 13% for 223 LUTs, but with the core placed alone Fmax falls from 94 to 70 MHz. I ran each patch on top of the bug fixes and the gains were almost unchanged. The interrupt test failure I mentioned a moment ago was due to the test's wait being too short, not to the core.

I checked the clocks and tests again myself in simulation, while LUTs and Fmax are values measured in the tasks. The strongest counterargument is that the first patch touches once more the front part of decoding, where the bugs turned up this time. A comparison of the methods is in section 4 of `review.pdf` from "unit tests and code review". I'll pack the zip after merging.

Should I put the bug fixes, the build config and the first Pareto patch into the main code, in this order?

**Human** · 22:38 UTC

> Apply the patch

**Human** · 22:40 UTC

> Apply the first patch

## 5. Version 3, a sixth bug and wrong clock figures

*23:07 UTC to 02:02 UTC (D+1). The fixes go in, another bug turns up, and the place-and-route tool proves to have reported clocks that were far too high.*

**Human** · 23:07 UTC

> Separately, could you also put together the chat log so far, and get English versions of the documents you've made so far and an English translation of the chat log ready in the zip as well?
>
> […]

**Claude** · 23:09 UTC

[…]

Because this is for the public, I'll leave out the Linux, BusyBox and FreeDOS images and include only the build scripts. GPL images have to come with their source.

Which license should the code made here have? I recommend Apache-2.0. If you publish without choosing one, people who get it can read it, but their right to change it or pass it on isn't clear.

**Human** · 23:15 UTC

> Apache-2.0 + AI disclaimer

**Claude** · 23:16 UTC

The code and documents made here are now under Apache-2.0, and I've written the AI notice.

- **What the notice says:** almost everything was made by AI (Claude), it has only run in simulation, and there is no record of a separate human review. It also says that copyright protection for AI-made work can be weak, depending on the country.
- **Exceptions:** `NOTICE` says that patches to other people's RTL and public fonts follow their original terms.

**Claude** · 23:49 UTC

The core with the five bug fixes is in the main code, and the tests I reran all passed as well.

- **Checked by me:** the quick test set, the new unit tests and the Linux boot (all in simulation). The boot is +0.13%, as expected.
- **Measured in the task:** the full test suite passed too, and the LUT count went from 5,283 to 5,307.
- **Not checked:** the proof that the circuit equals the earlier core couldn't be rerun because the tool isn't available.

The first Pareto patch is going in next. I've left the build configuration out because you haven't answered on it.

The Linux SoC and the DOS machine in the zip you'll publish still contain the old core with the bugs. I recommend switching both to the new core after the Pareto patch and testing them again. The zip will be that much later. Should I switch them?

**Human** · 00:26 UTC (D+1)

> Switch both SoCs too

**Claude** · 00:38 UTC (D+1)

The first Pareto patch is in the main code too, and it passed the tests and the Linux boot that I reran (simulation).

- **Clocks:** the Linux boot takes 160.12 million clocks, 6.3% fewer (checked by me). C programs dropped by 11% and DOS loops by 9% (measured in the task).
- **Cost:** about 65 more LUTs, and the Fmax with the core placed alone fell from 107 to 100 MHz (measured in the task).

**Claude** · 00:44 UTC (D+1)

The sixth core bug has been reproduced, and on my own judgment I've handed over this fix to be merged into the main code.

When a conditional jump isn't taken and a JMP or CALL follows right behind it, an event waiting at that moment is lost.

- **Symptom:** NMIs were lost in 20 of 199 cases and single steps in 1 of 6. An ordinary interrupt only comes one clock later, so the Linux boot isn't affected.
- **Fix:** one word of RTL, and with it both go to 0. The clock count of the Linux boot is unchanged too.

The point is not to publish with a known bug, and the earlier files are kept, so I can go back if you want. The full test suite, LUTs and Fmax aren't checked yet. The zip will include this fix.

I'm sorry. The sixth bug was caused by the first Pareto patch that just went in, and I missed it when I checked that patch.

When I ran the same test on the code just before the patch, neither NMIs nor single steps were lost (measured). It looks as if the patch, by moving jumps one clock earlier, exposed a mismatch of conditions that couldn't be reached before (inferred).

*[Note: The patch did not cause the sixth bug. It was there before (01:35 UTC, D+1).]*

**Claude** · 01:06 UTC (D+1)

It's confirmed. Most of the Fmax values I've given you so far were greatly inflated. I'm sorry.

- **Cause:** on this chip the place-and-route tool nextpnr 0.11.1 counts the delay of LUTs with 1–3 inputs as almost 0. A chain of 16 LUT3s came out at 3,759 MHz, and the repaired test version gives 85 MHz (measured by me).
- **Core placed alone:** not 100 MHz but 62 MHz on average, and 70 MHz before the Pareto patch (measured by me, four seeds).
- **Linux SoC:** 65 MHz, which still meets the 54 MHz target (measured in the task, one seed).

Whether the DOS machine meets 54 MHz can't be told until it's measured again. With the same ratio it's a close call (inferred). The Pareto patch is a gain when the clock is fixed at 54 MHz, but if the core runs at its top clock, the savings in clocks are almost cancelled out (inferred).

Area, clock counts and boot results are unaffected. Every document with an Fmax in it is being measured again and corrected, and I'll pack the zip after that. The values from the new tool haven't been confirmed with Gowin EDA or on a board either.

**Human** · 01:15 UTC (D+1)

> Things are dragging on too much right now. Show me the list of tasks left before the zip is packed, and I'll pick what I need

**Claude** · 01:15 UTC (D+1)

There are 9 items left before the zip, and I recommend doing only 1–5 and packing right away.

**Needed for the zip**

1. **Finish the sixth bug:** the fix is in the code, and the full test suite and the Linux boot (simulation) are running.
2. **Put the final core into both SoCs:** both have booted with the fixed core (simulation in the tasks). Replacing the files and tidying the documents are left.
3. **Bring the English documents up to date:** 14 are out, and only the places changed today have to be carried over.
4. **Fmax warnings:** at the top of the documents with wrong values, a warning and the values measured again so far.
5. **Pack and check:** write the READMEs and check for personal data, GPL images and links.

**Can be dropped if you like**

6. **Measure the key Fmax values again:** the core, the Linux SoC and the DOS machine. This also tells whether the DOS machine meets 54 MHz.
7. **Measure the other Fmax values again:** Pareto, AMBA, build configuration and the study of what fits. It needs dozens of place-and-route runs, so it takes the longest now.
8. **Shrink the DOS machine's circuit:** needed only if it misses 54 MHz.
9. **Touch up the conversation log:** […]

If you choose 6 or 7, those documents don't need the warning of item 4. What you drop moves to the next edition. The weak point of the quick edition is that wrong Fmax values stay in the documents, even with the warnings.

Which numbers should I do? Until you pick, I'll leave the running tasks as they are.

**Human** · 01:16 UTC (D+1)

> Put off 7 and 9, just do 1-6 & 8 if needed, and pack it

**Human** · 01:17 UTC (D+1)

> And before packing the final version, make a snapshot zip right away with a short memo on the current state

**Claude** · 01:35 UTC (D+1)

The Linux SoC now has the fixed core, and when I reran it from the files in the shared folder it booted to the shell as well (simulation).

- **Fmax:** 59–65 MHz with the new tool, which meets the 54 MHz target with a margin of 9–21% (measured in the task, four seeds).
- **Size:** 6,261 LUTs and ALUs, 30% of the chip (measured in the task).

I have to correct the cause of the sixth bug. I said that the Pareto patch brought it in, but it was there before. When I ran the 300 new tests on the old cores, 21 already failed before the patch, and after the patch it was 42. The present code passes all 300.

**Claude** · 01:48 UTC (D+1)

The DOS machine meets 54 MHz in only two of four placements (52.6–57.0 MHz, measured in the task). Because some placements pass, the circuit wasn't shrunk. With a margin of only 5%, it's the shakiest part on a board (inferred).

**Human** · 01:49 UTC (D+1)

> Separately, the 1,758,663 of 1,758,699 passes you reported earlier: which version was that, what was it run with, and how well does the current version agree in a similar verification?

**Claude** · 01:51 UTC (D+1)

The present core gives exactly the same, 1,758,663 of 1,758,699 (99.998 %). I just reran all of it myself (measured), and the instructions behind the 36 mismatches are the same as then.

- **The version then:** the one from 09:12 UTC on 22 December. It was the single-file core before breakpoints were added and the modules were split, with 1,970 words of microcode. That figure was copied from the task's records, not run by me.
- **How it's tested:** the 941 real-mode files of SingleStepTests/80386, a public test collection recorded from a real Intel 386EX, compared with the Verilator simulation of the RTL. It compares registers, memory, EIP and the defined flags, and doesn't look at clock counts.
- **The remaining 36:** 10 are AAM 0, 9 are 8-bit IDIV overflow, 11 are PUSHA and POPA at the boundary, and 6 are IN reading the peripherals built into the 386EX.

Please don't read this figure as overall correctness. It tests one instruction at a time, so it can't catch protected mode, interrupts or neighboring instructions that overlap. The version with all six bugs in it gave the same number. The tests below cover that part. They are all from the task records for the present core, and I haven't rerun them at full scale.

- **Random protected mode (against Bochs):** 59,959 of 60,000 agree (99.93 %), and the other 41 are differences with a known cause.
- **Boundary values by instruction form (against Bochs):** 65,318 of 65,862 agree (99.17 %), and the other 544 are also differences with a known cause.
- **test386:** passed to the end, and all 44,926 lines of output are the same.
- **Linux boot comparison:** 65,375,469 instructions all equal the reference interpreter.

*[Note: The Linux comparator did not compare registers and flags at this point. A repaired one confirmed the figure (04:31 UTC, D+1).]*

**Claude** · 01:53 UTC (D+1)

The DOS machine now has the fixed new core, and there's nothing for you to do.

- **Speed (measured in simulation):** the boot went from 0.61 to 0.58 seconds and Boom from 5.5 to 5.8 frames per second, a small improvement.
- **Tests:** the BIOS, keyboard, disk, JEMM386 and sound tests all passed.
- **54 MHz:** it's tight. Only two of four place-and-route runs met it (56.8 and 57.0 MHz), and the others gave 52.6 and 52.7 MHz. The paths that miss are inside the CPU, so I didn't do item 8.
- **Removed values:** the earlier Fmax and the 64.8 MHz configuration were inflated by the tool error, so they're out of the documents.

The speed of the path into the multiplier, Gowin EDA and a board weren't checked.

*[Note: The sound test missed a defect in the sound circuit (04:46 UTC, D+1).]*

**Claude** · 01:57 UTC (D+1)

I booted the DOS machine again from the files in the shared folder. The prompt appears at 0.584 seconds, and its self-check passed too. The new core's IPC rose from 0.231 to 0.265 on seven small C programs (gcc -O2, measured).

**Claude** · 02:02 UTC (D+1)

The v3 zip […] is finished.

What to know before you put it up:

- **DOS machine speed:** only two of four place-and-route runs met 54 MHz. The paths that miss are inside the CPU, so I didn't do item 8 (shrinking the DOS machine).
- **Not checked:** the new place-and-route tool doesn't count the multiplier's delay either. It hasn't been run through Gowin EDA or on a real board.
- **VGA of the DOS machine:** it's newly written code, but I read the source of tang20k-pcxt, which is under GPL-3.0, and matched its behavior. NOTICE says so.
- **9K document correction:** on the Tang Nano 9K the minimum configuration alone uses all 26 block RAMs. I corrected the places that said there was room.

[…]

## 6. The 36 differences from a real 386EX

*02:42 to 02:59 UTC (D+1). What is behind the last cases that do not match recordings from real hardware, and whether any software depends on them.*

**Human** · 02:42 UTC (D+1)

> So explain the 36 scenarios

**Claude** · 02:46 UTC (D+1)

The 36 come down to five situations, and in none of them does m386 break the manual.

1. **AAM 0 (10 cases):** it divides by 0, so both raise #DE. Only the flags saved on the stack differ. The real chip saves flags changed during the division, and m386 saves the flags from before the instruction. The manual doesn't define this value.
2. **8-bit IDIV (9 cases):** the quotient is below -128 and doesn't fit in AL, so #DE is right. But the real chip leaves AL=80h without an exception. For example, the quotient of 18,432 ÷ -16 is -1,152.
3. **32-bit PUSHA (8 cases):** SP is below 32, so the stack wraps to the end of the segment and #SS is raised. The real chip writes upwards starting with EDI, and m386 writes downwards starting with EAX, as in the manual. So the values left in memory before the exception differ.
4. **POPA (3 cases):** reading hits the end of the segment and #SS is raised. On the real chip the registers read so far have already changed, and m386 changes none of them.
5. **IN (6 cases):** the real chip reads ports 22h and 23h as 7Fh and 42h, and the test environment reads FFh. In the 386EX manual 22h is the place of a configuration register built into the chip, so I don't see this as a CPU difference (inferred).

I see number 2 as an error of the real chip (inferred). The 9 cases where |dividend| - 128 × |divisor| is between 4000h and 40FFh all had no exception, and the other 78 that overflowed on the negative side all raised #DE (measured). It looks as if the checking circuit misses one bit.

I recommend not changing them. 1, 3 and 4 can be seen only when an exception handler looks into the state in the middle, and matching 2 would mean leaving the manual. But if the goal is to behave exactly like the real chip, 1 to 4 can also be counted as defects.

*[Note: The limit is not 40FFh but below 4000h + |divisor| (02:51 UTC, D+1).]*

**Human** · 02:50 UTC (D+1)

> So this isn't one of those things where the behavior differs from the manual but everyone does it the same way, it's just a minor difference along the lines of "not the same as a 386"?

**Claude** · 02:51 UTC (D+1)

Yes, it's not common behavior that software could rely on, and you can see it as a minor difference.

I just compared recordings of a real 286 and the sources of Bochs, QEMU and 86Box.

- **PUSHA, POPA:** they differ by implementation. For PUSHA, the 386EX and QEMU start with EDI, while Bochs, 86Box and m386 start with EAX.
- **8-bit IDIV:** all three emulators raise #DE as in the manual. But a real 286 is wrong in exactly the same way as the 386EX, so it looks like a divider bug carried on since the 286.
- **AAM 0:** here too the real 286 and 386EX leave flags of the same pattern. Bochs and QEMU save the flags from before the instruction, like m386.
- **IN:** that belongs to the devices built into the 386EX, so it doesn't apply here.

The kind of case you mean, "differs from the manual but mostly uniform", is an INT beyond the IDT limit in real mode. The 386 manual says vector 8, but Bochs, QEMU and today's Intel documents say 13, so m386 follows 13 too.

If there is a counterargument, it's IDIV and AAM. Two generations of real chips agree with each other, so if the goal is compatibility with real hardware, it's hard to call them merely minor. I couldn't check real chips from the 486 on.

When I gave 40FFh earlier as the upper limit of the range where IDIV goes wrong, that wasn't exact. By the description that comes with the 286 recordings, below 4000h + |divisor| is right, and all 9 cases fall inside it. I corrected the document and added a table comparing the implementations.

**Human** · 02:57 UTC (D+1)

> Is it a famous quirk that an OS or software sometimes depends on, or a trivial thing nobody really cares about?

**Claude** · 02:59 UTC (D+1)

All 36 are on the trivial side. I searched for cases where an OS or software depends on them and found none.

Even the IDIV bug is no more than an issue filed at this test collection, saying "#DE should be raised but isn't". Bochs, QEMU and 86Box don't imitate this bug. Not finding anything doesn't mean that there is nothing, but I don't think it's a famous quirk (inferred).

The famous ones are these, and they aren't among the 36.

- **The 386's POPAD bug:** certain memory accesses right after POPAD go wrong. Linux 3.2 checks for it at boot. It's a different problem from the 3 POPA cases above.
- **Flags after DIV:** the manual leaves them undefined, but the "5/2 test" that detects a Cyrix without CPUID depends on them. If the flags are unchanged after dividing 5 by 2, it takes the chip for a Cyrix.

While checking, I found that **m386 fails this 5/2 test.** DIV doesn't touch the flags, so it looks like a Cyrix (measured, in simulation). A real 386EX changed the flags in 2,379 of the 2,422 8-bit DIVs that ended normally. The comparison of the 1,758,699 recordings leaves out undefined flags, so it didn't show there.

Linux runs this test only on a 486, so it isn't affected, and CPU detection programs for DOS may wrongly show m386 as a Cyrix such as the Cx486DLC (inferred). It isn't urgent, but it's more worth fixing than the 36. DIV and IDIV would have to change the flags, and if that's done the v3 zip has to be packed again.

Sources: [linux cyrix.c](https://raw.githubusercontent.com/torvalds/linux/v3.2/arch/x86/kernel/cpu/cyrix.c), [linux bugs.c](https://raw.githubusercontent.com/torvalds/linux/v3.2/arch/x86/kernel/cpu/bugs.c), [SingleStepTests/80386 issue 3](https://github.com/SingleStepTests/80386/issues/3)

*[Note: Not only on a 486: Linux 2.4.0 runs a similar test on a 386 too (03:23 UTC, D+1).]*

## 7. From version 3 to version 4

*03:10 to 06:15 UTC (D+1). An independent check of version 3 finds weak tests, and a Linux comparator that never compared registers. Both are repaired, and the core moves closer to a real 386EX.*

**Human** · 03:10 UTC (D+1)

> Check the issues pointed out here. Explain the DIV flag behavior, and just check the list of 8086-486 era identification sequences and how m386 currently does in each scenario
>
> *[Attached: a zip with the results of an independent check of the v3 zip. Its contents are not reproduced here.]*

**Claude** · 03:23 UTC (D+1)

Almost all of the points are right. m386 is identified as a "386DX without CPUID", but three vendor tests get it wrong.

**1. Points of the verification document**

- **Right:** the gaps in the comparators (the SMSW exemption, the mask for 1-bit shifts, "ok" with POST EE alone), the 128 BT checks that were skipped, and the correction to the wording about the carry issue.
- **Where I see it differently:** LUT4 6,839 / ALU 858 don't look like old values but like counts taken after nextpnr's packing (inferred). The table didn't say so.
- **Hidden errors:** I closed the gaps and compared the quick range again, and none came out (measured). I didn't rerun the full version.
- **Not checked:** the November and December comments of apicula 514. Only the September copy opened.

**2. DIV flags**

The manual leaves them undefined, but on a real 386EX they are the flags of the trial subtraction made for the last bit of the quotient. All 1,708 recordings fit this rule (measured). For 5÷2 the last subtraction is 1−2, so AH becomes 97h. m386 leaves the flags alone, so it's 02h.

**3. How m386 currently does in the identification sequences**

- **Generation (8086–486), x87, V86:** the same conclusion as a real 386, except for the length of the prefetch queue.
- **Vendor:** the 5/2 test wrongly gives Cyrix, 5555h÷2 gives NexGen, and ZF after 40h×40h gives NEC V20.
- **Other differences:** there is no UMOV and no 386 LOADALL, and the unused bits of CR0 read as 0. The prefetch queue runs up to 19 bytes of old code (16 bytes on a 386).

What I said earlier about Linux not being affected was wrong. I'm sorry. It holds for 3.2, but 2.4.0 runs the NexGen test on a 386 too, so it would record m386 as a NexGen (inferred from reading the source).

**Human** · 03:39 UTC (D+1)

> What's your list of things to fix?

**Claude** · 03:40 UTC (D+1)

I recommend fixing 1–6 in one go and packing them as v4.

**To fix**

1. **DIV flags (core):** change them to the 386EX rule. The Cyrix and NexGen misidentifications both go away.
2. **Test for DIV flags:** this value is currently left out of the comparison, so add a test that compares it directly with the 386EX recordings.
3. **Lockstep mask:** narrow it so that it no longer overwrites the shift flags the manual defines (CF, and OF for 1 bit).
4. **SMSW exemption:** narrow it in two comparators so that only the destination of that instruction is excused.
5. **test386 verdict:** the full version requires both POST FF and 44,926 matching lines, and BT compares CF only instead of being skipped.
6. **Documents:** correct the basis of the LUT table, the wording on apicula 514, the 128 BT checks, the comparison conditions of the lockstep run and the branch approximation in the IPC.

I expect 1 to cost a few words of microcode and a few more clocks per DIV (inferred, 54 words are left). Because the core changes, the full test suite and synthesis have to be redone, and the resource and Fmax figures in the README measured anew.

**Not urgent**

- **MUL flags:** the V20 test is usually run only on 8086-class chips (inferred). The rule I found also fits only 96–99% of the recordings.

**Leave as they are**

- **IDIV flags:** I haven't found the real chip's rule yet.
- **The 36 cases above, UMOV, 386 LOADALL, the empty bits of CR0, queue length:** I found no software that depends on them.

If you'd rather not touch the core, 3–6 alone settle the points of the verification document. Please pick the numbers you want.

*[Note: EMM386 of MS-DOS 4.0 does execute LOADALL (04:29 UTC, D+1), but only on behalf of another program (06:05 UTC, D+1).]*

**Human** · 03:41 UTC (D+1)

> Apply 1 2 3 4 5, and for things like the queue length or loadall just check what changes and how if they're implemented, and hold off on applying them

**Claude** · 04:29 UTC (D+1)

If anything goes in, only POPA and the IDIV flags are worth doing, and I recommend leaving the rest as it is.

- **16-byte queue:** the range of old code that still runs shrinks from 19 bytes to 15 bytes, and speed and resources are almost the same.
- **386 LOADALL:** 0F 07 loads the whole CPU state. It needs 54 words, and the core with the DIV fix has only 48 left.
- **UMOV:** runs like MOV. No cost and no gain.
- **Empty bits of CR0:** SMSW gives FFE0h. The evidence for the real chip's value is weak, and almost the whole Bochs comparison stops matching.
- **IDIV flags:** become the same as on the 386EX. 6 words and 2–4 clocks.
- **MUL flags:** the V20 misidentification goes away, but it costs about 15 words and 20 clocks (inferred).
- **The 36 cases:** matching the 3 POPA cases saves 6 words, and POPAD gets 5 clocks faster. PUSHAD and AAM 0 can be matched too, but only the cost goes up.

With POPA and IDIV together the word count doesn't grow. The strongest counterargument is that I found no software that needs the two.

Some things I told you earlier were wrong. I'm sorry.

- There is software that uses LOADALL. The EMM386 source of MS-DOS 4.0 executes it.
- m386's IDIV already changes the flags when the number being divided is negative.

*[Note: POPAD gets 6 clocks faster, not 5 (05:38 UTC, D+1).]*

**Claude** · 04:31 UTC (D+1)

1–5 are in the main code, but it's better not to share the v3 zip as it is now.

The Linux comparator in v3 (`lockstep.cpp`) never compared registers or flags at all. The comparison code was buried in a comment, and I confirmed that in the file inside the zip myself. So the README's "compared at every instruction, no difference in 65,375,469" had no basis. I missed it too when I checked the verification document. I'm sorry.

After the comparator was repaired and rerun, the v3 core agreed on all 65,375,469 instructions and the new core on all 65,322,126 (measured in the task).

**Results**

- **DIV flags:** they agree with all 386EX recordings that don't raise #DE. The 5/2 test gives 97h, and the NexGen misidentification is gone too (checked again by me).
- **Cost:** only the microcode grew, by 6 words to 2,000. The RTL is unchanged, and DIV didn't get slower.
- **Tests:** the full test suite and the Linux and DOS boots passed. The narrowed checks brought no new core error to light.
- **Left:** the flags saved on #DE are left out of the comparison because the rule isn't known. The bus tests weren't rerun.

**Still out of date**

- the core and uasm documents and the Linux bitstreams
- "CF is the inverted last bit of the quotient" in the identification document I gave you. It's wrong in about 23%. That's my mistake too.

I recommend correcting the documents (6) as well and packing it as v4. If you also want POPA and the IDIV flags, they should go in before v4, so that tests and documents have to be redone only once. The detailed results are in "DIV flags and verification points 1–5".

What should I do? I can correct only the documents and pack v4, or put in POPA and IDIV as well and then pack.

**Human** · 04:41 UTC (D+1)

> So what issues and decisions are left now? I think 16B is better for the queue, and div/idiv is better fixed. Explain the 36 cases and whatever else remains. It'll probably go out as a repo roughly like this, but the module names aren't final, so don't change them and keep the current code structure
>
> *[Image: a draft of the English README for the public repository, with a name, tables, test results, folder structure and known limitations.]*

**Claude** · 04:46 UTC (D+1)

The 16-byte queue and the IDIV flags are going into the core, and there are three things for you to decide.

Module names and code structure stay as they are. For IDIV only the flags change, and the overflow of the 8-bit IDIV stays as in the manual. Progress is recorded further on in "DIV flags and verification points 1–5".

I'm sorry. I missed the `dsb.v` defect you noted in the draft, and it's still in the present code. The DMA address lines are left open, so digital sound can't have come out right. The playback test that the document lists as "passed" seems to have looked only at timing and interrupts (inferred). No more code buried in a comment like this turned up in the CPU and the two machines (measured).

**For you to decide**

1. **Fix POPA (recommended):** the microcode shrinks by 6 words, POPAD gets 5 clocks faster, and 3 of the 36 cases go away. In return, the Bochs comparison gets one more exemption.
2. **Fix `dsb.v` (recommended):** the fix is one line. A new test that looks at the sound data has to be added and the DOS machine measured again.
3. **Which version goes into the repo (new core recommended):** the draft goes by v3. With the new core, the word count (1,994), "BT flags test skipped", the comparator defect and the resource and clock figures have to be changed.

**The 36 cases (unchanged by the queue and IDIV)**

- **AAM 0, 10 cases:** #DE is raised just the same, and only the flags saved on the stack differ.
- **8-bit IDIV, 9 cases:** the real chip misses the overflow. m386 raises #DE as in the manual.
- **PUSHAD, 8 cases:** when it faults at the stack limit, the values written to memory before that differ.
- **IN, 6 cases:** ports of devices built into the 386EX (22h, 23h), so not a CPU matter (inferred).
- **POPA, 3 cases:** the real chip has already changed registers before the fault.

I found no software that depends on these. Apart from POPA, I recommend leaving them.

**What else is left**

- **Flags:** the rule for the DIV and IDIV flags saved on #DE isn't known. The MUL flags also differ from the real chip.
- **41 differences from Bochs:** 34 are about which exception comes first when several faults coincide, 5 are modified code left in the queue, and 2 are rare stack situations.
- **Board:** it has never run on one, and the bitstream has to be made with Gowin EDA. The DOS machine meets 54 MHz in only 2 of 4 seeds.
- **Features:** LOCK and TR6/TR7 are only partly implemented, and there is no x87.
- **repo:** with only the five folders of the draft taken out, the quick tests of the present core pass (measured). The synthesis script in `bus/` defaults to a prototype folder outside the repo and has to be changed, and the Linux bitstreams in it hold old microcode, so it's better to leave them out.

Should I go with the recommendation on all three?

**Human** · 05:25 UTC (D+1)

> New core, fix dsb. Your explanation of POPA was so sloppy I can't tell what you mean, explain it in detail

**Claude** · 05:38 UTC (D+1)

My explanation was poor. I'm sorry. What the fix changes is the register values you see when POPA is stopped partway by a fault.

**What POPA does**

It reads eight values from the stack in turn and puts them into EDI, ESI, EBP, ESP (discarded), EBX, EDX, ECX and EAX. It reads memory eight times, so it can hit the end of a segment or a missing page on the way and fault.

**How the present m386 and the real chip differ**

- **The present m386:** it reads all eight into temporary registers and moves them all at the end. If it faults on the way, not one register has changed.
- **A real 386EX:** it puts each one in place as soon as it is read. If it faults on the way, the earlier ones already hold their new values.

**An example (just measured in simulation)**

I put the first three values on a present page and the rest on a missing page and ran POPAD. These are the values the #PF handler sees.

- **The present m386:** EDI=A7, ESI=A6, EBP=A5. All are values from before the instruction.
- **The changed copy:** EDI=11111111, ESI=22222222, EBP=33333333. The other five are values from before the instruction.

When the handler fills in the page and returns, POPAD runs again from the start. The final result was then the same on both sides, because ESP changes only at the very end and the same places are read again. So ordinary programs see no difference, only something that looks at the registers at the moment of the fault, like a debugger.

**3 of the 36 cases** are this one. For example, POPAD at SP=FFF2h reads three values, and the fourth crosses FFFFh and raises #SS. On the real chip those three have changed, and on m386 they haven't.

I recommend putting it in. The core is being changed already, so the full test suite can cover it all at once.

- **Gain:** the six lines that moved the values at the end go away, so the microcode shrinks by 6 words and a PUSHAD and POPAD pair goes from 64 clocks to 58 clocks (measured). I said 5 clocks earlier, but measured again it's 6 clocks.
- **Loss:** Bochs, the reference for the comparison, writes the registers after reading everything, like the present m386. So when POPA faults, the registers have to be left out of the comparison with Bochs. That was 1 case in 7,500 random tests. QEMU and 86Box work the same way as the real chip.

The strongest counterargument is that I found no software that needs this. The manual doesn't define the values at that point either, so leaving it alone isn't wrong behavior.

Should POPA go in too?

**Human** · 05:38 UTC (D+1)

> For the lockstep.cpp bug, is it resolved and what's the status

**Claude** · 05:39 UTC (D+1)

The comparator bug is fixed, and the present core was compared again and passed too. But the zip and the documents are still the old ones, and one configuration is left to rerun.

**What was wrong**

A `// …` comment and the comparison code were on the same line, so the whole part that looks at registers, flags, selectors and CRs became a comment. What it really looked at was only RAM (every 200,000 instructions), interrupts and whether it kept going. I confirmed that the code is live in the present file.

**Results after the fix (measured in the task, latest record checked by me)**

- **v3 core:** all 65,375,469 instructions agree.
- **Present core (with the 16-byte queue and IDIV):** all 65,125,527 instructions agree.
- **Whether the comparator catches errors:** a core with CF made wrong on purpose stopped at instruction 553,079.

**Three differences came to light after the fix, and none was an error of the core**

- **FNSTSW AX:** without an x87, m386 returns FFFFh. That's a value chosen in the design, so I matched the reference to it.
- **A bit in the page table:** tiny386, the reference, sets it before the permission check. m386 and Bochs set it only for accesses that are allowed.
- **RF flag:** when an interrupt breaks into a REP, the connecting code on our side cleared RF.

In all three it was the reference that was matched, not the core, so if you review this yourself, it's best to look at this part first.

Three things are still left.

1. **Configuration with 29-bit addresses + LOCK:** the "36,298,509 agree" in `bus/handoff.md` was obtained with the old comparator, and there's no record of a rerun. I've just asked for one.
2. **Keeping it from happening again:** I've asked for a test that feeds in a deliberately wrong core and checks that the run must stop. Right now nothing would tell us if the comparison got switched off again.
3. **zip and documents:** all four zips made so far contain the broken comparator. The 65,375,469 in the README came out the same with the repaired comparator, but it's a figure of the v3 core, so it has to be changed for the new core.

There are also things the comparator doesn't look at by design. For flags the manual leaves undefined it takes over the core's value, and descriptor caches and DRs aren't compared directly. Among the undefined flags, those of DIV and IDIV are compared separately with the 386EX recordings.

**Human** · 05:40 UTC (D+1)

> Then fix POPA as you recommend. Separately, are there actually any cases of LOADALL or some of the unimplemented features being used

**Claude** · 05:42 UTC (D+1)

The sure cases of use are the x87 and LOADALL, and only the x87 really matters for Linux and DOS games.

- **x87 (missing):** there clearly are programs that need it. Quake ends with an error when there is no FPU (checked in the source), and a user's post says that AutoCAD 12 for DOS requires one too. On Linux the kernel does the arithmetic instead, so there's no problem.
- **386 LOADALL (0F 07, missing):** EMM386 of MS-DOS 4.0 executes it directly (checked in the source). A post says that the 1988 ROM of the Compaq DeskPro 386 uses it too. I found nothing else.
- **286 LOADALL (0F 05, never on a 386):** some versions of OS/2 1.0 and 1.1 execute it even on a 386. On real PCs the BIOS handled it for them, and our BIOS doesn't have that.
- **TR6, TR7 (only store the value):** a report at Bochs says that BIOSes of the 386 and 486 use them, but it names no BIOS. 86Box too only stores the values of these two, and our BIOS doesn't use them (checked in the source).
- **UMOV (missing):** an instruction for debugging equipment. I found only one tool, which tries it to identify the CPU.
- **IBTS, XBTS (missing):** instructions that existed only on early 386s and were then removed. It's said that hardly any software ever used them.
- **LOCK (partial):** page table and descriptor accesses aren't locked. That matters only when a device other than the CPU also uses the bus.

Sources: [os2museum.com](https://www.os2museum.com/wp/386-loadall), [MS-DOS EM386LL.ASM](https://raw.githubusercontent.com/microsoft/MS-DOS/main/v4.0/src/MEMM/MEMM/EM386LL.ASM), [Quake sys_dos.c](https://raw.githubusercontent.com/id-Software/Quake/master/WinQuake/sys_dos.c), [classiccmp.org](https://classiccmp.org/mailman3/hyperkitty/list/test-drb%40ccmp.vtda.org/message/DT7A2XGSKEWHGETKVPQ377Z67KQWTMNA), [sourceforge.net](https://sourceforge.net/p/bochs/feature-requests/502/), [pcjs.org](https://www.pcjs.org/documents/manuals/intel/80386/ibts_xbts/)

I recommend leaving all of them as they are. For the repo it's enough to state clearly "no x87 and no LOADALL".

LOADALL needs 54 words, and about 48 are left once POPA is in, so as things stand it doesn't even fit. The strongest counterargument applies if the goal is to run even the EMM386 of MS-DOS 4.0, but as a memory manager JEMM386 already runs (measured, in simulation).

For the x87, a 387 emulator for DOS is more realistic than putting it into the circuit (inferred). I've confirmed that Boom runs with its own emulator, but I haven't yet run an emulator that stays resident separately.

**Human** · 05:43 UTC (D+1)

> Sum up and report the status on CR0/CR2/CR3 and the identification matters. What's the ETA until the code fixes are done? Study LOCK independently of tidying up the zip

**Human** · 05:47 UTC (D+1)

> Check whether LOADALL can be implemented once the -6 from POPA is applied, and whether there's a bit more room to optimize when you go over this and that in the current microcode, and also review things like the field enum assignments and field bit assignments of the uISA

**Human** · 05:48 UTC (D+1)

> For now, with all these things applied, what's the v4 ETA?

**Claude** · 05:48 UTC (D+1)

v4 has two stages left, the last checks of the core and correcting the documents, and I won't promise a time because it would only be a guess.

**1. Last checks of the core (in progress)**

- **Done:** the DIV and IDIV flags, the 16-byte queue, `dsb.v` and POPA. With POPA in it's 2,000 words, and 96 fault positions and 5,000 hardware recordings all came out right (measured in the task).
- **Left:** the comparator's self-test, the lockstep boot of the 29-bit and LOCK configuration, the full test suite and the boots of both machines.
- **Holding it up:** the DOS machine meets 54 MHz in only one of four seeds. In v3 it was two, and the cause is being measured.

**2. Documents and packing (starts once the final figures of 1 are out)**

- Correct the word counts, resources, clocks and lockstep figures in the documents and the READMEs.
- The Linux bitstreams hold old microcode, so remake them or leave them out.
- After packing, unpack into a new folder and check that the tests run.

I recommend keeping the LOCK study, LOADALL, the microcode optimization and any reassignment of uISA fields out of v4. Changing the field assignments means checking all the microcode, the decode circuit and the documents again, which pushes v4 back by that much.

**LOADALL doesn't fit even with the 6 words from POPA.** I just assembled it, and it needs 2,054 words, 6 too many (measured). If 6 more words are saved somewhere it fits, but then the room left is 0.

The microcode and uISA review was interrupted while I was creating the task, so it hasn't started yet. Should I start it on a copy alongside v4?

**Claude** · 05:49 UTC (D+1)

I found no behavior of CR0, CR2 and CR3 that departs from the 386 manual, and in identification only one test, the NEC V20 one, goes wrong.

**CR0/CR2/CR3**

- **Behavior:** I ran new tests one by one for the conditions on PG and PE, LMSW and CLTS, the #GP in ring 3, CR2 and the error code of #PF, and the TLB flush on a write to CR3, and all came out right (measured).
- **Comparison:** the Linux boot also compares CR0, CR2 and CR3 at every instruction, and with the repaired comparator 65,125,527 agree.
- **Remaining difference:** m386 reads the unused bits of CR0 as 0. In the 386EX recordings most of them are 1, but that isn't a value read by an instruction, so the evidence is weak and I recommend leaving it.
- **Not checked:** how the low 12 bits of CR3 read on a real chip. There are no hardware recordings of these instructions either.

**CPU identification (run again on the core with the queue and IDIV)**

- **Generation and type:** it comes out as a "386DX without CPUID" with no x87. The same in V86 mode.
- **Cyrix, NexGen:** both now come out correctly as Intel. The 5/2 test changed from 02h to 97h.
- **NEC V20:** because of ZF after MUL it still looks like a V20. Fixing it would take about 15 words (inferred), and the test is usually run only on 8086-class chips, so I recommend leaving it.
- **Queue length:** the range of old code that still runs shrank from 19 bytes to 15 bytes.
- **Differences that stay:** there is no LOADALL and no UMOV, and the 386's POPAD bug isn't imitated.

I haven't actually run an identification program for DOS yet. The tables by item are in the attached document (3 pages).

**Human** · 05:50 UTC (D+1)

> Separately, of DIV and IDIV, DIV is the one used for detection and for IDIV you haven't confirmed any case, right? Check whether LOADALL can be implemented if IDIV is rolled back, and do a separate study on reducing the microcode size. If there's time try applying it, otherwise skip it for v4

**Claude** · 05:52 UTC (D+1)

Yes, the flags of DIV are used in real detection, and I found no case that uses the flags of IDIV.

- **DIV:** the Cyrix 5/2 test and the NexGen 5555h/2 test are both DIV. Without IDIV both tests still come out right (measured).
- **IDIV:** it isn't in the identification sequences I collected, in the Dr. Dobb's article on detection or in detection code from old newsgroups. That means not found within this range.

**If IDIV is rolled back, LOADALL fits.** 1,994 words plus 54 words make exactly 2,048 words, and all 11 LOADALL tests passed in simulation as well (measured). In return the words left are 0, so there's no room even to fix a single bug later.

So I'll leave IDIV for now and first try to save 6 words. The present ROM has more than 200 words with the same content as another, so I think there's a good chance (inferred). There's a counterargument too. LOADALL is the one with confirmed software that uses it (EMM386 of MS-DOS 4.0), so if in the end only one can go in, LOADALL is more useful.

Sources: [drdobbs.com](https://drdobbs.com/embedded-systems/processor-detection-schemes/184409011), [groups.google.com](https://groups.google.com/g/comp.sys.ibm.pc/c/irWPIdzmCHQ)

**Human** · 06:03 UTC (D+1)

> That's what it says, anyway. Just leave loadall out of v4, and for idiv first decide what to do in v4, then write it up in the quirk/notes part.
>
> *[Image: another review of LOADALL, which recommends leaving it out of v4.]*

**Claude** · 06:05 UTC (D+1)

I've decided to keep IDIV in v4 as it is.

- **The cost is small:** 6 words, and 2–4 clocks per IDIV. In the Linux boot up to the shell, IDIV runs only 68 times (measured).
- **It's already verified:** 14,991 of the 15,000 386EX recordings agree, and the other 9 are the 8-bit overflow we had decided to leave. Rolling it back now means doing the last checks again.
- **Without LOADALL, space isn't pressing either:** with POPA in, it's now 2,000 words, so 48 words are left.

The strongest counterargument is that every signed division pays a few clocks although I found no software that reads these flags. So I'm writing that into the quirk section as it is.

On LOADALL, what you sent is right. EMM386 executes it only when it handles a V86 program's LOADALL on its behalf, and I left that condition out when I told you. I'm sorry.

**Claude** · 06:06 UTC (D+1)

I've written the quirk section and put it right after "Known limitations" in the two README drafts.

- **Same as a real 386EX:** the DIV and IDIV flags, POPA and the 16-byte queue. For IDIV it also gives the cost and says that I found no software that reads them.
- **Different from the real chip:** LOADALL (both kinds raise #UD), the 8-bit IDIV overflow, the MUL flags, the flags pushed by #DE, UMOV, the POPAD bug.
- **Choices:** the behavior without an x87, and an INT beyond the IDT limit.

"Shrinking the microcode" no longer needs to be rushed for v4, so I've made it a candidate for the next edition. So far a copy went from 2,000 words down to 1,981 words and passed the quick tests. The full test suite is still to come.

*[Note: Two sentences of this section were wrong and were corrected later (06:14 UTC, D+1).]*

**Human** · 06:12 UTC (D+1)

> What's the status on the locksteps.cpp 44 issue?

**Claude** · 06:13 UTC (D+1)

It's fixed and in the main code, and the boots rerun with the repaired comparator all agreed as well. I took it that you mean line 44 of `lockstep.cpp`.

- **Cause:** in line 44 of the v3 zip, the code that compares registers and flags stood behind a `//` comment on the same line, so it never ran. In the present file it's live code on line 45 (checked in the file).
- **Self-test of the comparator:** with errors put into the flags and the registers on purpose, the new comparator catches both and the old one misses both. If this happens again, `lockstep_test.sh` shows it.
- **Default core:** with the 2,000-word core that goes into v4, 65,398,715 instructions agreed.
- **Core with 29-bit addresses and LOCK turned on:** 36,490,949 agreed.

What's left is correcting old figures. The README drafts, `linux-machine.md` and `bus/handoff.md` still have numbers obtained with the old comparator, and they'll be changed together in the document stage of v4. The four zips already made still contain the broken comparator, so it's better not to hand them out.

**Human** · 06:13 UTC (D+1)

> So what's the status of v4

**Claude** · 06:14 UTC (D+1)

The code of v4 is final, and one last test, the document corrections and the packing are left.

- **Code:** the 16-byte queue, the DIV and IDIV flags, POPA, `dsb.v` and the comparator fix are all in. The microcode is 2,000 words.
- **Last checks:** the boots of both machines, sound, lockstep and the bus tests passed. Of the 1,758,699 hardware recordings, 1,758,666 agree. Only the tests that place an instruction at edges are still running.
- **DOS machine at 54 MHz:** with the fixed seeds only one of four meets it, and three placements with a shuffled cell order all met it. I see it as a difference between placements rather than the core's doing (inferred), but there's hardly any margin.
- **Left to do:** correcting old figures in the documents, remaking the Linux bitstreams, and testing in a new folder after packing. The code won't change any more, so I'll start now without waiting for the last test.

The quirk section I gave you earlier had two wrong sentences. I'm sorry. MUL changes CF and OF as in the manual (the other four are what it leaves alone), and 15–18 bytes of old code in the queue still run, depending on the address. If you've already pasted it in, please replace it with the corrected file.

**Human** · 06:15 UTC (D+1)

> Then let's put your additional work log in too, tidied up
