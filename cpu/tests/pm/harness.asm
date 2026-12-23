; Protected-mode random test harness. The same ROM image runs on Bochs and on the t386 simulator.
; Every case: restore the test area W from a template, patch it, enter the case state by IRET, and wait for the
; exception that ends it (the code area is filled with INT3). The handler records the machine state and W is dumped.
; nasm -f bin -DNCASE=n -DCASEBYTES=n -DROMSIZE=n
bits 16
HARN  equ 0x100000
PD    equ 0x110000
TMPL  equ 0x120000                 ; template of W, 4 pages
REC   equ 0x130000
W     equ 0x200000                 ; page 0 tables, 1 stacks and data, 2 code, 3 page table of the window at 0x400000
CASES equ 0x800000
ROML  equ 0x100000000-ROMSIZE
        org 0
        ; layout of the last 64 KB of the ROM: harness here, template at 0x4000, reset vector at 0xFFF0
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
        mov esi,0xF0000            ; harness to RAM
        mov edi,HARN
        mov ecx,0x1000
        rep movsd
        mov esi,0xF4000
        mov edi,TMPL
        mov ecx,0x1000
        rep movsd
        mov esi,ROML
        mov edi,CASES
        mov ecx,(CASEBYTES+3)/4
        rep movsd
        mov edi,PD                 ; page tables: identity for 0-4 and 8-16 MB, window at 4 MB
        xor eax,eax
        mov ecx,0x1000
        rep stosd
        mov dword [PD+0],PD+0x1000+7
        mov dword [PD+4],W+0x3000+7
        mov dword [PD+8],PD+0x2000+3
        mov dword [PD+12],PD+0x3000+3
        mov edi,PD+0x1000
        mov eax,3
        mov ecx,1024
.p0:    stosd
        add eax,0x1000
        loop .p0
        mov eax,CASES+3
        mov ecx,2048
.p2:    stosd
        add eax,0x1000
        loop .p2
        mov edi,PD+0x1000                          ; first 4 MB: only the pages in use are present
        xor eax,eax
        mov ecx,0x100
        rep stosd
        add edi,0x40*4
        mov ecx,0xC0
        rep stosd
        add edi,4*4
        mov ecx,0x1FC
        rep stosd
        or dword [PD+0x1000+0x201*4],4
        or dword [PD+0x1000+0x202*4],4
        mov dword [PD+0x1000+0x10*4],W+0x2000+7     ; V86 aliases: 10000h code, 11000h data and stack
        mov dword [PD+0x1000+0x11*4],W+0x1000+7
        mov dword [PD+0x1000+0x12*4],W+0x1000+5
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
        mov ebx,0xB0C5AA55         ; start mark
        mov [REC],ebx
        cmp word [HARN+simf],0x4D4D
        je  setup
        mov esi,REC
        mov ecx,4
        mov dx,0xE9
        rep outsb
        jmp setup

; ---------------------------------------------------------------- end of a case
%macro STUB 1
        align 16
        push dword %1
        jmp comn
%endmacro
align 16
stubs:
%assign i 0
%rep 32
        STUB i
%assign i i+1
%endrep
comn:
        push eax
        push ds
        mov eax,0x10
        mov ds,eax
        pop dword [REC+0x04]       ; ds
        pop dword [REC+0x08]       ; eax
        pop dword [REC+0x0C]       ; vector
        pushfd
        pop dword [REC+0x10]
        mov [REC+0x14],esp
        mov [REC+0x18],ss
        mov [REC+0x1C],ebx
        mov [REC+0x20],ecx
        mov [REC+0x24],edx
        mov [REC+0x28],esi
        mov [REC+0x2C],edi
        mov [REC+0x30],ebp
        mov [REC+0x34],es
        mov [REC+0x38],fs
        mov [REC+0x3C],gs
        call drsave
        jmp rest
drsave: mov eax,dr7                                ; DR7 off before anything else touches W
        mov [REC+0x58],eax
        xor eax,eax
        mov dr7,eax
        mov eax,dr6
        mov [REC+0x54],eax
        ret
dftask:                                            ; double fault: task gate
        pop dword [REC+0x04]       ; error code
        mov dword [REC+0x0C],8
        pushfd
        pop dword [REC+0x10]
        call drsave
rest:   cld
        mov eax,cr2
        mov [REC+0x40],eax
        mov eax,cr0
        mov [REC+0x44],eax
        str [REC+0x48]
        sldt [REC+0x4C]
        mov eax,cr3
        mov [REC+0x50],eax
        mov eax,0x80000001
        mov cr0,eax
        lgdt [HARN+gdtr]
        lidt [HARN+idtr]
        mov eax,0x10
        mov ds,eax
        mov es,eax
        lss esp,[HARN+hstk]
        push dword 2
        popfd
        ; dump
        mov eax,[HARN+cnum]
        mov [REC],eax
        inc dword [HARN+cnum]
        cmp word [HARN+simf],0x4D4D
        jne .slow
        mov dx,0x1FC
        mov eax,2
        out dx,eax
        jmp .dumped
.slow:  mov dx,0xE9
        mov esi,REC
        mov ecx,0x5C
        rep outsb
        mov ebx,HARN+ranges
.r:     mov esi,[ebx]
        mov ecx,[ebx+4]
        jecxz .dumped
        add esi,W
        rep outsb
        add ebx,8
        jmp .r
.dumped:
        dec dword [HARN+left]
        jz  finish
setup:
        mov edi,REC
        xor eax,eax
        mov ecx,0x18
        rep stosd
        cmp word [HARN+simf],0x4D4D
        jne .slow
        mov dx,0x1FC
        mov eax,1
        out dx,eax
        jmp .copied
.slow:  mov esi,TMPL
        mov edi,W
        mov ecx,0x1000
        rep movsd
.copied:
        xor edx,edx
        xor edi,edi
        mov esi,[HARN+cptr]
        xor ecx,ecx
        lodsw                                      ; number of patches
        mov cx,ax
        jcxz .nop
        xor ebx,ebx
.pl:    lodsw
        mov bx,ax
        lodsd
        mov [W+ebx],eax
        loop .pl
.nop:   mov ebp,esi                                ; state block
        add esi,84
        mov [HARN+cptr],esi
        mov cr2,edi
        mov dr6,edi
        mov eax,PD
        mov cr3,eax
        lgdt [HARN+gdtr]
        lidt [HARN+idtr]
        lldt [ds:ebp+60]
        ltr  [ds:ebp+62]
        mov eax,[ds:ebp+56]                           ; cr0 bits
        mov cr0,eax
        test dword [ds:ebp+40],0x20000
        jnz .v86
        test byte [ds:ebp+36],3
        jnz .outer
        lss esp,[ds:ebp+44]
        jmp .push
.v86:   movzx eax,word [ds:ebp+54]
        push eax
        movzx eax,word [ds:ebp+52]
        push eax
        movzx eax,word [ds:ebp+50]                  ; ds
        push eax
        movzx eax,word [ds:ebp+38]                    ; es
        push eax
.outer: movzx eax,word [ds:ebp+48]
        push eax
        push dword [ds:ebp+44]
.push:  push dword [ds:ebp+40]
        movzx eax,word [ds:ebp+36]
        push eax
        push dword [ds:ebp+32]
        test dword [ds:ebp+40],0x20000
        jnz .noseg
        mov es,[ds:ebp+38]
        mov fs,[ds:ebp+52]
        mov gs,[ds:ebp+54]
        mov ax,[ds:ebp+50]
        jmp .seg
.noseg: xor eax,eax
.seg:   push eax
        mov eax,[ds:ebp+64]
        mov dr0,eax
        mov eax,[ds:ebp+68]
        mov dr1,eax
        mov eax,[ds:ebp+72]
        mov dr2,eax
        mov eax,[ds:ebp+76]
        mov dr3,eax
        mov eax,[ds:ebp+80]
        mov dr7,eax
        mov eax,[ds:ebp+0]
        mov ecx,[ds:ebp+4]
        mov edx,[ds:ebp+8]
        mov ebx,[ds:ebp+12]
        mov esi,[ds:ebp+20]
        mov edi,[ds:ebp+24]
        mov ebp,[ds:ebp+16]
        pop ds
        iretd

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
        loop .l
        jmp .h
bye:    db "Shutdown"
align 4
simf:   dd 0
cptr:   dd 0
left:   dd 0
cnum:   dd 0
hstk:   dd 0x10FF00
        dd 0x10
gdtr:   dw 0xFF
        dd W
idtr:   dw 0x1FF
        dd W+0x200
align 4
ranges: dd 0x0000,0x0700, 0x1000,0x0600, 0x2000,0x0200, 0x3000,0x0040, 0,0
        times 0x4000-($-$$) db 0
; ---------------------------------------------------------------- template of W, page 0
tmpl:                                              ; written by gen.py
        times 0x4000+0x4000-($-$$) db 0
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start16
        times 0x10000-($-$$) db 0
        dd 0,0  ; symbols for gen.py follow and are cut off
        dd stubs-$$, dftask-$$
