; Page fault in the middle of an instruction: CR2 has to be the first byte of the page that is not there, whatever the bytes in front of it look like.
; A decoder that goes on behind the fault can take them for a JMP or CALL and move the fetch address before the microcode has read it.
; Flat protected mode with paging, ring 0, 64 KB image at F0000h. One line of text for each case on E9h, number of failed cases to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
PD   equ 0x10000
PT0  equ 0x11000
CODE equ 0x20000                                                    ; the page behind it, 21000h, is not present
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
        mov ecx,0x800
        rep stosd
        mov dword [PD],PT0+3
        mov edi,PT0
        mov eax,3
        mov ecx,1024
.p:     stosd
        add eax,0x1000
        dec ecx
        jnz .p
        mov dword [PT0+0x21*4],0
        lidt [F(idtr)]
        mov eax,PD
        mov cr3,eax
        mov eax,0x80000001
        mov cr0,eax
        mov dword [bad],0
        mov ebp,F(table)
next:   movzx ecx,byte [ebp]                                        ; bytes in front of the page border
        test ecx,ecx
        jz  done
        movzx eax,byte [ebp+1]
        mov [skip],eax
        lea esi,[ebp+2]
        mov edi,CODE+0x1000
        sub edi,ecx
        mov ebx,edi
        mov edx,ecx
        rep movsb
        lea ebp,[ebp+2+edx]
        mov eax,cr3                                                 ; a jump behind the write, so that the queue holds the new bytes
        mov cr3,eax
        jmp ebx
pf:     add esp,4
        pop edi                                                     ; EIP
        add esp,8
        mov eax,cr2
        mov esi,F(tok)
        cmp eax,CODE+0x1000
        jne .b
        add ebx,[skip]
        cmp edi,ebx
        je  .o
.b:     mov esi,F(tbad)
        inc dword [bad]
.o:     push eax
        call puts
        mov esi,ebp
        call puts
.z:     lodsb
        test al,al
        jnz .z
        mov ebp,esi
        mov esi,F(tcr2)
        call puts
        pop eax
        mov ecx,8
.h:     rol eax,4
        push eax
        and al,15
        cmp al,10
        sbb al,69h
        das
        mov dx,0xE9
        out dx,al
        pop eax
        dec ecx
        jnz .h
        mov al,10
        out dx,al
        jmp next
done:   mov eax,[bad]
        mov dx,0xE8
        out dx,eax
        hlt
        jmp done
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
bad     equ 0x7FF8
skip    equ 0x7FF4
mem     equ 0x7C00
tok:    db "ok   ",0
tbad:   db "FAIL ",0
tcr2:   db "  CR2 ",0
%macro C 2+                                                         ; name, bytes in front of the border
%%a:    db %%c-%%b,0
%%b:    db %2
%%c:    db %1,0
%endmacro
%macro D 3+                                                         ; name, bytes of whole instructions, then of the one that is cut
%%a:    db %%c-%%b,%2
%%b:    db %3
%%c:    db %1,0
%endmacro
table:  C "mov eax,imm32, imm 11 22 33 |",                0xB8,0x11,0x22,0x33
        C "mov eax,imm32, imm EB 70 33 |",                0xB8,0xEB,0x70,0x33
        C "mov eax,imm32, imm 11 EB 70 |",                0xB8,0x11,0xEB,0x70
        C "mov eax,imm32, imm 90 90 EB | (the next byte is not there)", 0xB8,0x90,0x90,0xEB
        C "mov eax,imm32, imm EB F0 33 | (a jump back into the page that is there)", 0xB8,0xEB,0xF0,0x33
        C "add eax,imm32, imm 2E EB F0 |",                0x05,0x2E,0xEB,0xF0
        C "mov eax,[disp32], disp EB FE 00 |",            0xA1,0xEB,0xFE,0x00
        C "mov ecx,[ecx+disp32], disp 90 EB 10 |",        0x8B,0x89,0x90,0xEB,0x10
        C "mov dword [ecx+disp32],imm32, disp EB 01 | ",  0xC7,0x81,0xEB,0x01
        C "mov dword [ecx+disp32],imm32, imm 00 EB 7F |", 0xC7,0x81,0,0,0,0,0x00,0xEB,0x7F
        C "call rel32, displacement EB 05 00 |",          0xE8,0xEB,0x05,0x00
        C "jmp far ptr16:32, offset EB 70 00 00 selector 08 |", 0xEA,0xEB,0x70,0x00,0x00,0x08
        C "jmp far ptr16:32, offset 00 00 EB 33 selector 08 |", 0xEA,0x00,0x00,0xEB,0x33,0x08
        C "jmp far ptr16:32, offset E9 10 00 00 selector 00 |", 0xEA,0xE9,0x10,0x00,0x00,0x00
        C "two-byte opcode 0F | ",                        0x0F
        C "prefixes 66 2E |",                             0x66,0x2E
        D "mul ecx; mov [m],eax; then mov eax,imm32, imm EB F0 33 |", 7,  0xF7,0xE1,0xA3,mem&255,mem>>8,0,0, 0xB8,0xEB,0xF0,0x33
        D "mul ecx; push eax; then mov eax,imm32, imm EB F0 33 |", 3,     0xF7,0xE1,0x50, 0xB8,0xEB,0xF0,0x33
        D "mul ecx; add [m],eax; then mov eax,imm32, imm EB F0 33 |", 8,  0xF7,0xE1,0x01,0x05,mem&255,mem>>8,0,0, 0xB8,0xEB,0xF0,0x33
        D "mul ecx; three writes; then mov eax,imm32, imm EB F0 33 |", 5, 0xF7,0xE1,0x50,0x50,0x50, 0xB8,0xEB,0xF0,0x33
        D "mul ecx; mov [m],eax; add [m+4],eax; then mov eax,imm32, imm EB F0 33 |", 13, 0xF7,0xE1,0xA3,mem&255,mem>>8,0,0,0x01,0x05,(mem+4)&255,mem>>8,0,0, 0xB8,0xEB,0xF0,0x33
        D "push; push; add [m],eax; then mov eax,imm32, imm EB F0 33 |", 8, 0x50,0x50,0x01,0x05,mem&255,mem>>8,0,0, 0xB8,0xEB,0xF0,0x33
        D "push; add [m],eax; shl; then mov eax,imm32, imm EB F0 33 |", 10, 0x50,0x01,0x05,mem&255,mem>>8,0,0,0xC1,0xE6,3, 0xB8,0xEB,0xF0,0x33
        db 0
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
