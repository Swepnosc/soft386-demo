# t386 native bus contract v1.2 (NB386)

This document defines the outer bus of the core. All signals are in `../cpu/rtl/t386_core.v`. `../cpu/rtl/t386.v` is a shell that exposes only the signals not marked “added” in the table below and ties the rest to their defaults; both machines use this shell. Evidence is marked as **measured** (simulation or formal verification), **sourced** (documents) or **inferred**. The test benches and formal scripts behind the measured results are not in this repository. The checker they used is `rtl/nb_check.v`, and `../cpu/tests/run.sh` attaches it to its simulations too.

## Signals

| Signals | Direction | Status | Meaning |
|---|---|---|---|
| `bv` / `brdy` | core → / ← SoC | Present | Request valid / accepted. One request passes in a clock where both signals are 1 |
| `bw`, `bio`, `bburst` | → | Present | Write, I/O space, 16-byte line read |
| `ba[31:2]`, `bbe[3:0]`, `bd[31:0]` | → | Present | Physical address, byte enables, write data |
| `brv`, `bq[31:0]` | ← | Present | One word of read data. The core cannot refuse it |
| `binta` | → | Present | Interrupt acknowledge read. Valid together with `bv` |
| `block` | → | **Added** | LOCK. While it is 1, no other master may touch memory |
| `bnc` | → | **Added** | This request is to an uncacheable region (used for the AMBA memory attributes) |
| `berr` | ← | **Added**, default 0 | This response is a failure (an absent address, for example) |
| `ivv`, `iva[11:4]` / `ivr` | ← / → | **Added**, default 0 | Request to invalidate a line written by another master / accepted. Only the set number is used, and both ways of that set are emptied |
| `attr_pfn` / `attr_nc`, `attr_ro` | → / ← | **Added**, combinational | The physical page number being looked up / uncacheable, read-only. The memory map is outside the core, in `rtl/t386_memmap.v` |
| `a20m` | ← | Present, default 0 | When 1, forces bit 20 of the physical address to 0 (A20 gate) |

## Rules

**N1. A request stays unchanged until it is accepted.** Once `bv` rises, `bv` and the attributes do not change until `brdy` is met. The attributes (`bw`, `bio`, `bburst`, `binta`, `ba`, `bbe`) also stay the same after acceptance until the last read data. An adapter therefore does not need to store the address separately. `brdy` may already be up, independent of `bv`.

**N2. One at a time.** There is no next `bv` until all read data has been received.

**N3. Read data comes in the clock where the request is accepted, or later.** A single read is 1 word and `bburst` is 4 words. Any gap between words is allowed, and a `brv` that comes before acceptance is a violation.

**N4. Bursts are memory reads only, always ascending from word 0 to 3.** `ba[3:2]` is 0. `bbe` has no meaning here.

**N5. In a single access, `bbe` is 1–4 contiguous bytes.** It is never 0. It is valid for reads too, so I/O and uncacheable regions must touch only the enabled bytes. There are 10 possible values, and of these `0110`, `1110` and `0111` cannot be expressed as one aligned transfer.

**N6. I/O is a 64 KB space.** `ba[31:16]` is 0. I/O that crosses a 4-byte boundary is split into two cycles, as on the 80386.

**N7. Interrupt acknowledge is one read cycle.** It is `bv=1, bio=1, binta=1, bw=0, bburst=0, ba=0, bbe=0001`, and the vector comes on `bq[7:0]`. The 80386 issues two acknowledge cycles tied together with LOCK and reads the vector on D7–D0 at the end of the second (sourced), but giving the 8259 its two INTA pulses is the job of the PIC connection on the SoC side. The SoC gives `brv` once a vector with its priority settled is ready.

**N8. `brdy` for a write means “its order is settled”.** Every later access of this core must see the state in which that write is complete. An adapter that wants to accept memory writes early (posted) has to hold back the next read, I/O or acknowledge cycle until that write is finished. **An I/O write gets `brdy` only after it has reached the device.** This rule is needed because of code that writes EOI and then executes STI, and code that writes a DMA descriptor and then hits the start port.

**N9. Errors are reported, not a reason to stop.** `berr` comes together with `brv`, or in the clock where a write is accepted. The 80386 has no bus error input. A read gives the data `FFFFFFFF` and does not put the line in the cache, and a write is discarded. The SoC may raise an NMI from this signal if it wants.

**N10. LOCK.** `block` rises together with the `bv` of the locked read and stays until the `brdy` of the last write. The locked read goes out to the bus even if it hits in the cache. It is asserted for a read-modify-write with a LOCK prefix, a memory XCHG, setting the Accessed bit of a descriptor and setting the Busy bit of a TSS. **For the last two, only the moment of setting the bit is locked.** The check before it, whether the bit may be set, is not, so another master can slip in between the check and the setting (measured). The 80386 locks from the check to the setting (sourced), and additionally locks while loading descriptors, for A and D bit updates of page tables, and for interrupt acknowledge (sourced). Acknowledge is one cycle by N7, so there is nothing to lock, and the first two are not locked by this core.

* **Minimum guarantee:** A read-modify-write within one aligned dword. An SoC with other masters must honor this. On the side of the core there is one exception, given below under known defect.
* **Optional guarantee:** Accesses that cross a 4-byte boundary. The 80386 honors them regardless of alignment (sourced). Connecting `block` to the arbiter honors these as well. Without this guarantee the result of the operation is still correct, but another master can slip in between the two halves, see a mixed value or lose an update.
* **Known defect:** `block` falls too early when the page walker writes an A or D bit between the read and the write. This happens in two cases (both measured). One is a LOCK instruction whose operand crosses a page boundary, the other is LOCK BTS, BTR or BTC when prefetch enters a new page between the read and the write. The second also happens inside an aligned dword, so it is an exception to the minimum guarantee. One update can be lost, or two masters can take the same spinlock.
* **Missing guarantee:** The page walker's A and D writes are not tied to the read before them. The write is one byte (`bbe=0001`), so there is no problem unless another master changes the low byte of the same page table entry. Ordinary DMA does not do that; a second processor does (inferred).

These exceptions and the defect matter only when a core built with `LOCK=1` shares memory with another bus master that uses the same locks. The measurements above come from a simulation of two t386 on one memory. The Linux machine and the DOS machine of this release are both built with `LOCK=0` and have one CPU, so they are not affected. If the core is the only master that writes to memory, ignoring `block` altogether gives the same result (inferred).

**N11. Invalidation.** When another master writes to cacheable memory, `ivv` is raised with the line address after the order of that write is settled. It completes in the clock where `ivr` is also 1. If it overlaps a line fill in progress, the core does not mark that line valid. Software for the 386 has no instruction to empty a cache (INVD and WBINVD came with the 486), so hardware has to do it.

**N12. Reset.** `rst` is synchronous and active at 1. There is no `bv` in the first clock after reset is released. AMBA's `ARESETn` and `HRESETn` are inverted and synchronized once.

**N13. Addresses behind an adapter.** Memory goes out at its physical address. AMBA has no counterpart to the native I/O space, so the port number is added to `IOBASE` (default FE000000h), and interrupt acknowledge goes out as a 1-byte read at `IOBASE+10000h`. The SoC places no other device at FE000000h–FE01FFFFh.

## Physical address width

`PW=17` folds the page number to 17 bits and distinguishes 0–256 MB from F0000000h–FFFFFFFFh. Addresses in between alias onto those two ranges, so the SoC does not use them. Up to this width everything fits in the present TLB (the 4 bits left of its 36) and tag block RAM (18 bits) as they are; the full 32 bits would be 3 bits short in both (from reading the code). `PW=13` is 32 MB and is the default of the shell `t386`.

## Current state

| Item | `t386` (extension signals tied off) | `t386_core` |
|---|---|---|
| N1–N5, N12 | 0 violations in every test (measured) | Same |
| N6 boundary-crossing I/O | Split into two cycles (from reading the code) | Same |
| N7 acknowledge cycle | Present | Same |
| N9 absent memory | Written values read back, so code that sizes memory is fooled (from reading the code) | Data lines are not marked valid (measured) |
| Writes to the ROM region | Only the cached copy changes (from reading the code) | The cached copy does not change either (measured) |
| XCHG in an uncacheable region | Correct (from reading the code) | Correct (measured) |
| N10 LOCK | None | Present, except the page walker, descriptor reads and the checks before Accessed and Busy are set. In two cases the lock is released too early (measured, N10) |
| N11 invalidation | None | Present (measured) |
| Physical address | Folds at 32 MB | 256 MB and the top 256 MB |

If the failed line is code, it is kept in the cache and interpreted as FFh. A program that jumped to an absent address is wrong anyway, and blocking the line would mean reading it again without end (inferred).
