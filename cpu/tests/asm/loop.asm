; LOOP, LOOPE, LOOPNE, JCXZ and JECXZ: the address size picks CX or ECX, the operand size the width of the new EIP.
; Flat protected mode, ring 0, 64 KB image at F0000h. A table of cases: the instruction is written to RAM and entered by a far jump. It has to reach the right
; one of two landing places or fault, with the right ECX and the flags as they were. A jump that loses the high half of EIP lands on INT3.
; One line of text for each case on E9h, number of failed cases to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
B16  equ 0x20000                                                    ; 16-bit code, limit FFFFh
B32  equ 0x30000                                                    ; 32-bit code, limit 3Fh
HIGH equ 0x41000                                                    ; flat, above 64 KB
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
        dw 0xFFFF,0,0x9B02,0                                        ; 18 16-bit code at 20000h
        dw 0x003F,0,0x9B03,0x0040                                   ; 20 32-bit code at 30000h, limit 3Fh
gdtr:   dw $-gdt-1
        dd F(gdt)
bits 32
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7FF0
        cld
        mov edi,0x400                                               ; where a cut EIP would go
        mov eax,0xCCCCCCCC
        mov ecx,0x1800
        rep stosd
        mov edi,0x8800                                              ; IDT: 32 entries, stubs of 16 bytes
        mov eax,F(stub)
        mov ecx,32
.i:     mov ebx,eax
        and ebx,0xFFFF
        or  ebx,0x080000
        mov [edi],ebx
        mov ebx,eax
        mov bx,0x8E00
        mov [edi+4],ebx
        add edi,8
        add eax,16
        dec ecx
        jnz .i
        lidt [F(idtr)]
        mov dword [bad],0
        mov ebp,F(table)
next:   cmp dword [ebp],0
        je  near done
        mov ebx,[ebp+4]                                             ; base of the segment
        mov eax,[ebp+12]                                            ; landing place, 16 bits of it in 16-bit code
        cmp dword [ebp],0x18
        jne .l
        and eax,0xFFFF
.l:     lea edi,[ebx+eax]
        mov eax,1
        call land
        mov edi,[ebp+8]
        add edi,ebx
        movzx ecx,byte [ebp+32]
        lea esi,[ebp+33]
        rep movsb                                                   ; the instruction, and behind it the place for a jump not taken
        xor eax,eax
        call land
        mov eax,[ebp+8]
        mov [farp],eax
        mov eax,[ebp]
        mov [farp+4],ax
        mov ecx,[ebp+16]
        push dword [ebp+20]
        popfd
        jmp far [farp]
back:   pushfd                                                      ; eax: 0 not taken, 1 taken, 2 | vector << 8
        pop edx
after:  xor ebx,ebx
        cmp eax,[ebp+24]
        je  .a
        inc ebx
.a:     cmp ecx,[ebp+28]
        je  .b
        inc ebx
.b:     and edx,0x8D5
        mov esi,[ebp+20]
        and esi,0x8D5
        cmp edx,esi
        je  .c
        inc ebx
.c:     cmp al,2
        jne .d
        mov esi,[ebp+8]                                             ; EIP of the fault, or behind the INT3 where a cut EIP should go
        cmp ah,3
        jne .e
        movzx esi,word [ebp+12]
        inc esi
.e:     cmp edi,esi
        je  .d
        inc ebx
.d:     push ecx
        push eax
        mov esi,F(tok)
        test ebx,ebx
        jz  .p
        inc dword [bad]
        mov esi,F(tbad)
.p:     call puts
        movzx eax,byte [ebp+32]
        lea esi,[ebp+33+eax]
        call puts
        pop eax
        pop ecx
        test ebx,ebx
        jz  .n
        push esi
        push ecx
        push eax
        mov esi,F(tgot)
        call puts
        pop eax
        call hex
        pop eax
        call hex
        pop esi
.n:     mov ebp,esi
        mov al,10
        out 0xE9,al
        jmp next
done:   mov eax,[bad]
        mov dx,0xE8
        out dx,eax
        mov dx,0x8900                                               ; ends Bochs
        mov esi,F(bye)
        mov ecx,8
        rep outsb
.h:     hlt
        jmp .h
; ---- writes  mov eax,<eax>; jmp 08:back  to edi, for 16-bit or 32-bit code
land:   mov edx,eax
        mov ecx,[ebp]
        cmp cl,0x18
        jne .a
        mov al,0x66
        stosb
.a:     mov al,0xB8
        stosb
        mov eax,edx
        stosd
        cmp cl,0x18
        jne .b
        mov al,0x66
        stosb
.b:     mov al,0xEA
        stosb
        mov eax,F(back)
        stosd
        mov ax,8
        stosw
        ret
puts:   lodsb
        test al,al
        jz  .x
        out 0xE9,al
        jmp puts
.x:     ret
hex:    mov ecx,8
.l:     rol eax,4
        push eax
        and al,15
        cmp al,10
        sbb al,0x69
        das
        out 0xE9,al
        pop eax
        dec ecx
        jnz .l
        mov al,' '
        out 0xE9,al
        ret
tok:    db "ok    ",0
tbad:   db "FAIL  ",0
tgot:   db "   got ",0
bye:    db "Shutdown"
; ---- exceptions: vector, error, eip, cs, flags on the stack
        align 16
stub:
%assign i 0
%rep 32
        align 16
  %if i=8 || (i>=10 && i<=14)
        nop
        nop
  %else
        push byte 0
  %endif
        push byte i
        jmp near exc
  %assign i i+1
%endrep
exc:    pop eax
        shl eax,8
        pop edx
        or  eax,edx                                                 ; an error code other than 0 is wrong as well
        or  eax,2
        pop edi
        pop edx
        pop edx
        mov esp,0x7FF0
        jmp after
idtr:   dw 0xFF
        dd 0x8800
bad     equ 0x7FF8
farp    equ 0x8000
; ================================================================ cases
%macro C 10+                                                        ; selector, base, start, landing place, instruction, ECX, ZF, result, ECX after, name
        dd %1,%2,%3,%4,%6,2|%7<<6,%8,%9
        db %%e-%%a
%%a:    db %5
%%b:    db (%4-(%3+(%%b-%%a)+1))&0xFF
%%e:    db %10,0
%endmacro
N   equ 0                                                           ; results
Y   equ 1
GP  equ 0xD02
%define H32 0x08,0,HIGH,HIGH+0x40                                   ; 32-bit code above 64 KB
%define H32B 0x08,0,HIGH,HIGH-0x60                                  ;   backwards
%define L32 0x20,B32,0x10,0x60                                      ; the target is beyond the limit
%define L16 0x18,B16,0x200,0x240                                    ; 16-bit code
%define W16 0x18,B16,0xFFD0,0x10010                                 ; the target is beyond FFFFh
%define LOOPNE 0xE0
%define LOOPE 0xE1
%define LOOP 0xE2
%define JCXZ 0xE3
%define A 0x67
%define O 0x66
table:
        C H32, {LOOP},      3,         0,Y,2,         "32-bit code: LOOP"
        C H32B,{LOOP},      3,         1,Y,2,         "32-bit code: LOOP backwards"
        C H32, {LOOP},      1,         0,N,0,         "32-bit code: LOOP, ECX = 1"
        C H32, {LOOP},      0x10001,   0,Y,0x10000,   "32-bit code: LOOP counts ECX"
        C H32, {LOOP},      0,         0,Y,0xFFFFFFFF,"32-bit code: LOOP, ECX = 0"
        C H32, {LOOPE},     3,         1,Y,2,         "32-bit code: LOOPE, ZF = 1"
        C H32, {LOOPE},     3,         0,N,2,         "32-bit code: LOOPE, ZF = 0"
        C H32, {LOOPE},     1,         1,N,0,         "32-bit code: LOOPE, ECX = 1"
        C H32, {LOOPNE},    3,         0,Y,2,         "32-bit code: LOOPNE, ZF = 0"
        C H32, {LOOPNE},    3,         1,N,2,         "32-bit code: LOOPNE, ZF = 1"
        C H32, {LOOPNE},    1,         0,N,0,         "32-bit code: LOOPNE, ECX = 1"
        C H32, {A,LOOP},    0xABCD0003,0,Y,0xABCD0002,"32-bit code: 67h LOOP"
        C H32B,{A,LOOP},    0xABCD0003,1,Y,0xABCD0002,"32-bit code: 67h LOOP backwards"
        C H32, {A,LOOP},    0xABCD0001,0,N,0xABCD0000,"32-bit code: 67h LOOP, CX = 1"
        C H32, {A,LOOP},    0xABCD0000,0,Y,0xABCDFFFF,"32-bit code: 67h LOOP, CX = 0"
        C H32, {A,LOOPE},   0xABCD0003,1,Y,0xABCD0002,"32-bit code: 67h LOOPE, ZF = 1"
        C H32, {A,LOOPE},   0xABCD0003,0,N,0xABCD0002,"32-bit code: 67h LOOPE, ZF = 0"
        C H32, {A,LOOPE},   0xABCD0001,1,N,0xABCD0000,"32-bit code: 67h LOOPE, CX = 1"
        C H32, {A,LOOPNE},  0xABCD0003,0,Y,0xABCD0002,"32-bit code: 67h LOOPNE, ZF = 0"
        C H32, {A,LOOPNE},  0xABCD0003,1,N,0xABCD0002,"32-bit code: 67h LOOPNE, ZF = 1"
        C H32, {A,LOOPNE},  0xABCD0001,0,N,0xABCD0000,"32-bit code: 67h LOOPNE, CX = 1"
        C H32, {JCXZ},      0,         0,Y,0,         "32-bit code: JECXZ, ECX = 0"
        C H32, {JCXZ},      0x10000,   0,N,0x10000,   "32-bit code: JECXZ, CX = 0 only"
        C H32, {A,JCXZ},    0x10000,   0,Y,0x10000,   "32-bit code: 67h JCXZ, CX = 0"
        C H32, {A,JCXZ},    0x10001,   1,N,0x10001,   "32-bit code: 67h JCXZ, CX = 1"
        C H32, {O,LOOP},    3,         0,0x302,2,     "32-bit code: 66h LOOP cuts EIP to 16 bits"
        C H32, {O,A,LOOP},  0xABCD0003,0,0x302,0xABCD0002,"32-bit code: 66h 67h LOOP cuts EIP to 16 bits"
        C L32, {LOOP},      3,         0,GP,3,        "target beyond the limit: LOOP faults, ECX stays"
        C L32, {A,LOOP},    0xABCD0003,0,GP,0xABCD0003,"target beyond the limit: 67h LOOP faults, ECX stays"
        C L32, {LOOPE},     3,         1,GP,3,        "target beyond the limit: LOOPE faults, ECX stays"
        C L32, {A,LOOPE},   0xABCD0003,1,GP,0xABCD0003,"target beyond the limit: 67h LOOPE faults, ECX stays"
        C L32, {LOOPNE},    3,         0,GP,3,        "target beyond the limit: LOOPNE faults, ECX stays"
        C L32, {A,LOOPNE},  0xABCD0003,0,GP,0xABCD0003,"target beyond the limit: 67h LOOPNE faults, ECX stays"
        C L32, {JCXZ},      0,         0,GP,0,        "target beyond the limit: JECXZ faults"
        C L32, {A,JCXZ},    0x10000,   0,GP,0x10000,  "target beyond the limit: 67h JCXZ faults"
        C L32, {LOOP},      1,         0,N,0,         "target beyond the limit, not taken: LOOP"
        C L32, {A,LOOP},    0xABCD0001,0,N,0xABCD0000,"target beyond the limit, not taken: 67h LOOP"
        C L32, {A,LOOPE},   0xABCD0003,0,N,0xABCD0002,"target beyond the limit, not taken: 67h LOOPE"
        C L16, {LOOP},      0xABCD0003,0,Y,0xABCD0002,"16-bit code: LOOP"
        C L16, {LOOP},      0xABCD0001,0,N,0xABCD0000,"16-bit code: LOOP, CX = 1"
        C L16, {A,LOOP},    0x10001,   0,Y,0x10000,   "16-bit code: 67h LOOP counts ECX"
        C L16, {A,LOOP},    1,         0,N,0,         "16-bit code: 67h LOOP, ECX = 1"
        C L16, {LOOPE},     0xABCD0003,1,Y,0xABCD0002,"16-bit code: LOOPE, ZF = 1"
        C L16, {A,LOOPE},   0x10001,   1,Y,0x10000,   "16-bit code: 67h LOOPE, ZF = 1"
        C L16, {A,LOOPNE},  0x10001,   0,Y,0x10000,   "16-bit code: 67h LOOPNE, ZF = 0"
        C L16, {A,LOOPNE},  0x10001,   1,N,0x10000,   "16-bit code: 67h LOOPNE, ZF = 1"
        C L16, {O,LOOP},    0xABCD0003,0,Y,0xABCD0002,"16-bit code: 66h LOOP"
        C L16, {JCXZ},      0x10000,   0,Y,0x10000,   "16-bit code: JCXZ, CX = 0"
        C L16, {A,JCXZ},    0x10000,   0,N,0x10000,   "16-bit code: 67h JECXZ, CX = 0 only"
        C W16, {LOOP},      0xABCD0003,0,Y,0xABCD0002,"16-bit code at FFFFh: LOOP wraps"
        C W16, {A,LOOP},    3,         0,Y,2,         "16-bit code at FFFFh: 67h LOOP wraps"
        C W16, {O,LOOP},    0xABCD0003,0,GP,0xABCD0003,"16-bit code at FFFFh: 66h LOOP faults, ECX stays"
        C W16, {O,A,LOOP},  3,         0,GP,3,        "16-bit code at FFFFh: 66h 67h LOOP faults, ECX stays"
        C W16, {O,LOOP},    0xABCD0001,0,N,0xABCD0000,"16-bit code at FFFFh: 66h LOOP, not taken"
        C W16, {JCXZ},      0,         0,Y,0,         "16-bit code at FFFFh: JCXZ wraps"
        C W16, {O,JCXZ},    0,         0,GP,0,        "16-bit code at FFFFh: 66h JCXZ faults"
        dd 0
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
