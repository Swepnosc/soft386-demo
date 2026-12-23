; Encodings that a 386 does not have, or has with a memory operand only: each has to give #UD with the address of its first byte and no error code, and change nothing.
; Flat protected mode without paging, ring 0, image at F0000h. One line of text for each case on E9h, failed cases to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
BUF  equ 0x2000                                                     ; the instruction runs here
IDTB equ 0x3000
bad  equ 0x4000
vec  equ 0x4004
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
gdtr:   dw $-gdt-1
        dd F(gdt)
idtr:   dw 32*8-1
        dd IDTB
bits 32
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7DF0
        cld
        mov dword [bad],0
        mov edi,IDTB                                                ; 32 interrupt gates
        mov eax,F(vecs)
        mov ecx,32
.i:     mov edx,eax
        and edx,0xFFFF
        or  edx,0x00080000
        mov [edi],edx
        mov edx,eax
        mov dx,0x8E00
        mov [edi+4],edx
        add edi,8
        add eax,8
        loop .i
        lidt [F(idtr)]
        mov ebp,F(table)
next:   movzx ecx,byte [ebp]
        test ecx,ecx
        jz  done
        mov edi,BUF
        mov eax,0xCCCCCCCC                                          ; INT3 behind it: an instruction that runs is seen
        mov [edi],eax
        mov [edi+4],eax
        mov [edi+8],eax
        lea esi,[ebp+1]
        rep movsb
        mov ebp,esi
        mov ebx,0x5000                                              ; every memory operand is good memory
        mov eax,0x5000
        mov ecx,0x5000
        mov edx,0x5000
        mov esi,0x5000
        mov edi,0x5000
        push ebp
        mov esp,0x7DE0
        mov eax,BUF
        jmp eax
back:   cmp dword [vec],6                                           ; [vec] and [esp]: EIP, CS, EFLAGS of the fault
        jne .b
        cmp dword [esp],BUF
        jne .b
        cmp dword [esp+4],8
        jne .b
        cmp esp,0x7DE0-12
        jne .b
        cmp ecx,0x5000
        jne .b
        cmp edx,ecx
        jne .b
        cmp ebx,ecx
        jne .b
        cmp esi,ecx
        jne .b
        cmp edi,ecx
        jne .b
        mov esi,F(tok)
        jmp .p
.b:     mov esi,F(tbad)
        inc dword [bad]
.p:     mov ebp,[0x7DEC]
        mov esp,0x7DF0
        call puts
        mov esi,ebp
        call puts
        mov al,10
        out 0xE9,al
.z:     lodsb
        test al,al
        jnz .z
        mov ebp,esi
        jmp next
vecs:
%assign v 0
%rep 32
        push byte v
        jmp near vcom
        nop
%assign v v+1
%endrep
vcom:   pop dword [vec]
        jmp back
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
tok:    db "ok   ",0
tbad:   db "FAIL ",0
%macro U 2+                                                         ; name, bytes
        db %%e-%%b
%%b:    db %2
%%e:    db %1,0
%endmacro
%macro T2 2                                                         ; 0F first to 0F last
%assign v %1
%rep %2-%1+1
        db 3,0x0F,v,0x00,"0F ",'0'+(v>>4)+((v>>4)/10)*7,'0'+(v&15)+((v&15)/10)*7,0
%assign v v+1
%endrep
%endmacro
%macro G 5+                                                         ; name, first and last /reg, ModRM without /reg, opcode bytes
%assign v %2
%rep %3-%2+1
        db %%e%[v]-%%b%[v]
%%b%[v]: db %5,%4|v<<3
%%e%[v]: db %1," /",'0'+v
%if %4<0x40
        db ", memory",0
%else
        db ", register",0
%endif
%assign v v+1
%endrep
%endmacro
table:  T2 0x04,0x05
        T2 0x08,0x1F
        T2 0x25,0x25
        T2 0x27,0x7F
        T2 0xA2,0xA2
        T2 0xA6,0xA7
        T2 0xAA,0xAA
        T2 0xAE,0xAE
        T2 0xB0,0xB1
        T2 0xB8,0xB9
        T2 0xC0,0xFF
        G "0F 00",6,7,0x03,0x0F,0x00
        G "0F 00",6,7,0xC3,0x0F,0x00
        G "0F 01",5,5,0x03,0x0F,0x01
        G "0F 01",5,5,0xC3,0x0F,0x01
        G "0F 01",7,7,0x03,0x0F,0x01
        G "0F 01",7,7,0xC3,0x0F,0x01
        G "0F 01, descriptor table from a register",0,3,0xC3,0x0F,0x01
        G "0F BA",0,3,0x03,0x0F,0xBA
        G "0F BA",0,3,0xC3,0x0F,0xBA
        G "FE",2,7,0x03,0xFE
        G "FE",2,7,0xC3,0xFE
        G "FF",7,7,0x03,0xFF
        G "FF",7,7,0xC3,0xFF
        G "FF, far through a register",3,3,0xC3,0xFF
        G "FF, far through a register",5,5,0xC3,0xFF
        G "MOV from a segment register that does not exist, 8C",6,7,0xC3,0x8C
        G "MOV to a segment register that does not exist, 8E",6,7,0xC3,0x8E
        G "MOV to CS, 8E",1,1,0xC3,0x8E
        U "BOUND with a register",0x62,0xC3
        U "LEA of a register",0x8D,0xC3
        U "LES of a register",0xC4,0xC3
        U "LDS of a register",0xC5,0xC3
        U "LSS of a register",0x0F,0xB2,0xC3
        U "LFS of a register",0x0F,0xB4,0xC3
        U "LGS of a register",0x0F,0xB5,0xC3
        U "66 F2 0F 0B, three prefixes and an opcode that does not exist",0x66,0xF2,0x2E,0x0F,0x0B
        db 0
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
