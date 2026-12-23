; Unit test harness of t386: the same ROM image runs on Bochs and on the simulator (unit.cpp).
; A case is a list of patches to the test area W. It starts by a jump to the task TSSC, whose image holds every register, and ends with the first
; exception: vectors 0-31 are task gates, so the end needs no stack of the case and leaves EIP, ESP and all registers with 32 bits in TSSC.
; The record is: case, vector, error code, CR2, CR0, DR6, then offset and value of every dword of W that is not as in the template, then FFFFFFFFh.
; nasm -f bin -DNCASE=n -DCASEBYTES=n -DROMSIZE=n
HARN  equ 0x100000
PD    equ 0x110000
VTSS  equ 0x120000                  ; tasks of the vectors, 128 bytes each; TSSH, the task of the harness, behind them
REC   equ 0x130000
TMPL  equ 0x140000
W     equ 0x200000
WS    equ 0x30000                   ; page 0 GDT LDT IDT TSSC, 1 page table of the windows, 2 page table of 0-4 MB, 64 KB data, 64 KB code
CASES equ 0x800000
ROML  equ 0x100000000-ROMSIZE
bits 16
        org 0
start16:
        cli
        lgdt [cs:gdtr0]
        mov eax,1
        mov cr0,eax
        jmp dword 0x18:start32
align 8
gdt0:   dq 0, 0x00CF9B000000FFFF, 0x00CF93000000FFFF, 0x00409B0F0000FFFF
gdtr0:  dw 31
        dd 0xF0000+gdt0
bits 32
start32:
        mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x10FF00
        cld
        mov esi,0xF0000             ; harness to RAM
        mov edi,HARN
        mov ecx,0x1000
        rep movsd
        mov esi,ROML                ; template, then cases
        mov edi,TMPL
        mov ecx,WS/4
        rep movsd
        mov edi,CASES
        mov ecx,(CASEBYTES+3)/4
        rep movsd
        mov esi,TMPL
        mov edi,W
        mov ecx,WS/4
        rep movsd
        mov edi,PD
        xor eax,eax
        mov ecx,0x1000
        rep stosd
        mov dword [PD+0],W+0x2000+0x67
        mov dword [PD+4],W+0x1000+0x67              ; windows at 4 MB, C0400000h and at the top
        mov dword [PD+0x301*4],W+0x1000+0x67
        mov dword [PD+0x3FF*4],W+0x1000+0x67
        mov dword [PD+8],PD+0x2000+0x63
        mov dword [PD+12],PD+0x3000+0x63
        mov edi,PD+0x2000
        mov eax,CASES+0x63
        mov ecx,2048
.p2:    stosd
        add eax,0x1000
        dec ecx
        jnz .p2
        mov edi,VTSS                                ; one task for each vector
        xor eax,eax
        mov ecx,0x800
        rep stosd
        mov edi,VTSS
        mov eax,HARN+stubs
        mov ecx,33
.v:     mov [edi+0x20],eax
        mov dword [edi+0x1C],PD
        mov dword [edi+0x24],2
        mov dword [edi+0x38],0x10FF00
        mov ebx,0x10
        mov [edi+0x48],ebx
        mov dword [edi+0x4C],8
        mov [edi+0x50],ebx
        mov [edi+0x54],ebx
        mov [edi+0x58],ebx
        mov [edi+0x5C],ebx
        mov dword [edi+0x64],0x680000
        add edi,0x80
        add eax,16
        dec ecx
        jnz .v
        mov dword [VTSS+32*0x80+0x20],HARN+irqt     ; the task that returns at once, for interrupts at every clock
        jmp 0x08:HARN+high
high:   mov eax,PD
        mov cr3,eax
        mov eax,0x80000001
        mov cr0,eax
        xor eax,eax
        mov dx,0x1F8
        in  ax,dx
        mov [HARN+simf],eax
        mov dword [HARN+cptr],CASES
        mov dword [HARN+left],NCASE
        mov dword [REC],0xB0C5AA55                  ; start mark
        cmp word [HARN+simf],0x4D4D
        je  setup
        mov esi,REC
        mov ecx,4
        mov dx,0xE9
        rep outsb
        jmp setup

align 16
stubs:
%assign i 0
%rep 32
        align 16
%if i==8 || (i>=10 && i<=14)
        push dword i
%else
        push dword -1
        push dword i
%endif
        jmp comn
%assign i i+1
%endrep
align 16
irqt:   iretd
        jmp irqt

comn:   cld
        pop dword [REC+4]
        pop dword [REC+8]
        mov eax,cr2
        mov [REC+12],eax
        mov eax,cr0
        mov [REC+16],eax
        mov eax,dr6
        mov [REC+20],eax
        xor eax,eax
        mov dr6,eax
        mov dr7,eax
        mov eax,0x80000001
        mov cr0,eax
        lgdt [HARN+gdtr]
        lidt [HARN+idtr]
        mov eax,[HARN+cnum]
        mov [REC],eax
        inc dword [HARN+cnum]
        cmp word [HARN+simf],0x4D4D
        jne .slow
        mov dx,0x1FC
        mov eax,2
        out dx,eax
        jmp .done
.slow:  mov dx,0xE9
        mov esi,REC
        mov ecx,24
        rep outsb
        mov esi,W
        mov edi,TMPL
        mov ecx,WS/4
.c:     repe cmpsd
        je  .e
        lea eax,[esi-4-W]
        mov ebx,[esi-4]
        mov [REC+24],eax
        mov [REC+28],ebx
        mov eax,[edi-4]
        mov [esi-4],eax
        push esi
        push ecx
        mov esi,REC+24
        mov ecx,8
        rep outsb
        pop ecx
        pop esi
        jecxz .e
        jmp .c
.e:     mov dword [REC+24],-1
        mov esi,REC+24
        mov ecx,4
        rep outsb
.done:  dec dword [HARN+left]
        jz  finish
setup:  mov esp,0x10FF00
        push dword 2                                ; NT off
        popfd
        cmp word [HARN+simf],0x4D4D
        jne .slow
        mov dx,0x1FC
        mov eax,1
        out dx,eax
        jmp .go
.slow:  mov esi,[HARN+cptr]
        lodsw                                       ; number of patches
        movzx ecx,ax
        xor ebx,ebx
.p:     lodsw
        mov bx,ax
        lodsd
        mov [W+ebx*4],eax
        dec ecx
        jnz .p
        mov [HARN+cptr],esi
.go:    xor eax,eax
        mov cr2,eax
        mov eax,PD
        mov cr3,eax
        lgdt [HARN+gdtr]
        lidt [HARN+idtr]
        mov eax,0x30
        lldt ax
        mov eax,0x20
        ltr ax
        jmp 0x28:0

finish: cmp word [HARN+simf],0x4D4D
        jne .b
        mov dx,0x1FC
        mov eax,3
        out dx,eax
.h:     hlt
        jmp .h
.b:     mov esi,HARN+bye
        mov ecx,8
        mov dx,0x8900
.l:     lodsb
        out dx,al
        dec ecx
        jnz .l
        jmp .h
bye:    db "Shutdown"
align 4
simf:   dd 0
cptr:   dd 0
left:   dd 0
cnum:   dd 0
gdtr:   dw 0x1FF
        dd W
idtr:   dw 0x3FF
        dd W+0x400
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start16
        times 0x10000-($-$$) db 0
        dd simf-$$, cptr-$$, left-$$, cnum-$$, irqt-$$
