#!/bin/bash
# build_refemu.sh [tiny386 dir]  - the hooks for the lock statistics are added to a temporary copy of i386.c
# HOOK_WALK and HOOK_DENY (lockstep only): an access that is not allowed leaves the accessed bits alone, as in the core and in Bochs; tiny386 sets them before the check
set -e; T=$(realpath "${1:-${TINY386:?set TINY386 to a checkout of https://github.com/hchunhui/tiny386 (commit 10003c3)}}"); cd "$(dirname "$0")"; B=${TMPDIR:-/tmp}/refemu_build; mkdir -p $B
sed -e 's|^\tmem\[base_addr + i \* 4\] .= 1 << 5;|\tHOOK_AD(\&mem[base_addr + i * 4],0x20,0);&|' \
    -e 's|^\tmem\[base_addr2 + j \* 4\] .= 1 << 5;|\tHOOK_AD(\&mem[base_addr2 + j * 4],0x20,1);&|' \
    -e 's|^\t\t\*(ent->ppte) .= 1 << 6;|\t\tHOOK_AD(ent->ppte,0x40,2);&|' \
    -e 's|^\t*struct tlb_entry \*ent = &(cpu->tlb.tab\[lpgno % tlb_size\]);|& HOOK_WALK;|' \
    -e 's|^\t*if (!tlb_refill(cpu, ent, lpgno)) {|& HOOK_DENY;|' -e 's|^\t*if (ent->pte_lookup\[.*\]) {|& HOOK_DENY;|' \
    -e '/^static bool set_seg(/,/^}/s|^\tTRY(read_desc(cpu, sel, &w1, &w2));|&\n\tHOOK_DESC(cpu,sel,w2,seg);|' $T/i386.c | sed -e '/^noinline void IRAM_ATTR try_jcc8/,/^{/s|^{|{ return; // keep CMP and Jcc two separate steps|' | sed -e 's/stepcount++;/ONE_MORE;/' -e 's/^\tif (cpu->intr || stepcount < 2) stepcount = 2;/\tSTI_MORE;/' -e 's/^\t\tTRY1(call_isr(cpu, cpu->excno, pusherr, 1));/\t\tFAULT_RF; &/' > $B/i386_hooked.c
[ $(grep -c 'return; // keep CMP' $B/i386_hooked.c) = 1 ]
[ $(grep -c "ONE_MORE\|STI_MORE" $B/i386_hooked.c) = 3 ]
[ $(grep -c FAULT_RF $B/i386_hooked.c) = 1 ]
[ $(grep -c "HOOK_WALK" $B/i386_hooked.c) = 2 ]; [ $(grep -c "HOOK_DENY" $B/i386_hooked.c) = 4 ]
[ $(grep -c "HOOK_AD\|HOOK_DESC" $B/i386_hooked.c) = 4 ]
gcc -O2 -w -I$B -I$T -o refemu refemu.c
