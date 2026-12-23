; Writes across a page border whose second page is not present. The page fault may leave nothing written, and after the handler has mapped the page the
; instruction gives the same result as without a fault, also when its source overlaps the destination. Flat protected mode with paging, ring 0, image at F0000h.
; Every case runs twice, with both pages there and with the second one missing. One line of text for each case, failed cases to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
PD   equ 0x10000
PT   equ 0x11000
A    equ 0x31000                                                    ; page border; the page behind it comes and goes
SAVE equ 0x14000
VAR  equ 0x7E00
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
gdtr:   dw $-gdt-1
        dd F(gdt)
idt:    times 14 dq 0
        dw pf-start,8,0x8E00,0x000F
idtr:   dw $-idt-1
        dd F(idt)
bits 32
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7DF0
        cld
        mov edi,PD
        xor eax,eax
        mov ecx,0x400
        rep stosd
        mov dword [PD],PT+3
        mov edi,PT
        mov eax,3
        mov ecx,1024
.p:     stosd
        add eax,0x1000
        dec ecx
        jnz .p
        lidt [F(idtr)]
        mov eax,PD
        mov cr3,eax
        mov eax,0x80000001
        mov cr0,eax
        mov dword [bad],0
        mov ebp,F(table)
next:   mov ebx,[ebp]
        test ebx,ebx
        jz  done
        mov dword [err],0
        mov dword [flt],0
        call run                                                    ; both pages there: the result to compare with
        mov esi,A-0x40
        mov edi,SAVE
        mov ecx,0x20
        rep movsd
        mov esi,SAVE                                                ; the sum of the result, known from Bochs
        xor edx,edx
        mov ecx,0x20
.s:     lodsd
        rol edx,3
        add edx,eax
        dec ecx
        jnz .s
        mov [sum],edx
        cmp edx,[ebp+4]
        je  .s2
        or  dword [err],8                                           ; wrong without a fault too
.s2:    call init
        mov eax,[A-4]                                               ; the bytes in front of the border before the instruction
        mov [old],eax
        mov dword [PT+4*(A>>12)],0
        mov eax,cr3
        mov cr3,eax
        call go
        cmp dword [flt],1
        jne .x
        mov esi,A-0x40
        mov edi,SAVE
        mov ecx,0x20
        repe cmpsd
        je  .c
        or  dword [err],1                                           ; another result
.c:     cmp ebx,F(a8)                                               ; here whole elements are in front of the border
        je  .p1
        mov eax,[old]
        cmp eax,[snap]
        je  .p1
        or  dword [err],2                                           ; something was written before the fault
        jmp .p1
.x:     or  dword [err],4
.p1:    mov esi,F(tok)
        cmp dword [err],0
        je  .p2
        mov esi,F(tbad)
        inc dword [bad]
.p2:    call puts
        mov eax,[err]
        add al,'0'
        out 0xE9,al
        mov al,' '
        out 0xE9,al
        lea esi,[ebp+8]
        call puts
        mov eax,[sum]
        call hex
        mov al,10
        out 0xE9,al
.z:     lodsb
        test al,al
        jnz .z
        mov ebp,esi
        jmp next
run:    call init
go:     mov [esave],esp
        mov eax,0x44332211
        mov esi,A-4
        mov edi,A-2
        mov edx,A
        jmp ebx
back:   mov esp,[esave]
        cld
        ret
init:   mov edi,A-0x40
        mov eax,0xF0E1D2C3
        mov ecx,0x20
.i:     stosd
        add eax,0x05070B0D
        dec ecx
        jnz .i
        ret
pf:     push eax                                                    ; map the page and go on
        inc dword [flt]
        mov eax,[A-4]
        mov [snap],eax
        mov dword [PT+4*(A>>12)],A+3
        pop eax
        add esp,4
        iretd
done:   mov eax,[bad]
        mov dx,0xE8
        out dx,eax
        hlt
        jmp done
hex:    mov ecx,8
        push eax
        mov al,' '
        out 0xE9,al
        pop eax
.h:     rol eax,4
        push eax
        and al,15
        cmp al,10
        sbb al,69h
        das
        out 0xE9,al
        pop eax
        dec ecx
        jnz .h
        ret
puts:   push eax
        push edx
        push esi
        mov dx,0xE9
.l:     lodsb
        test al,al
        jz  .e
        out dx,al
        jmp .l
.e:     pop esi
        pop edx
        pop eax
        ret
bad     equ VAR
flt     equ VAR+4
esave   equ VAR+8
err     equ VAR+12
old     equ VAR+16
snap    equ VAR+20
sum     equ VAR+24
tok:    db "ok   ",0
tbad:   db "FAIL ",0
%macro T 3                                                          ; label, sum of the result, name
        dd F(%1),%2
        db %3,0
%endmacro
table:  T a1,0xE4A9FE36,"mov [m],eax, 2 bytes in each page"
        T a2,0xC588AD8D,"mov [m],eax, 3 and 1 bytes"
        T a3,0x2C8449C0,"mov [m],ax"
        T a4,0xE2AB43F8,"mov dword [m],imm32"
        T a5,0xE4A9FE36,"stosd"
        T a6,0xE3ADE303,"movsd, source and destination 2 bytes apart"
        T a7,0x3A87B7B5,"movsd, source and destination 1 byte apart"
        T a8,0x0C332492,"rep movsd that spreads two bytes"
        T b3,0xE4A9FE36,"pop dword [m]"
        T b4,0x35FC98D1,"add [m],eax"
        T b5,0xE4A9FE36,"xchg [m],eax"
        T b6,0x2A7151A5,"shld [m],eax,5"
        T b8,0x228449BE,"mov [m],eax with base, index and scale"
        T b9,0xB3DAD5C7,"add [m],eax, 1 and 3 bytes"
        dd 0
a1:     mov [A-2],eax
        jmp back
a2:     mov [A-3],eax
        jmp back
a3:     mov [A-1],ax
        jmp back
a4:     mov dword [edx-1],0x12345678
        jmp back
a5:     stosd
        jmp back
a6:     movsd
        jmp back
a7:     dec edi
        movsd
        jmp back
a8:     sub esi,8
        sub edi,8
        mov ecx,5
        rep movsd
        jmp back
b3:     push eax
        pop dword [edx-2]
        jmp back
b4:     add [edx-2],eax
        jmp back
b5:     xchg [edx-2],eax
        jmp back
b6:     shld [edx-2],eax,5
        jmp back
b8:     mov ecx,3
        mov [edx+ecx*4-13],eax
        jmp back
b9:     add [edx-1],eax
        jmp back
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
