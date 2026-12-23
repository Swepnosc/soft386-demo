; Flags after DIV and IDIV. The manual leaves them undefined; a 386EX leaves those of its last step. DIV: the last trial subtraction, CMP S,D, where S is the
; remainder plus the divisor when the last quotient bit is 1 and the remainder alone when it is 0, cut to the operand size. IDIV: CMP R,D when the signed remainder
; and the divisor have the same sign, ADD R,D when not; for a negative dividend a remainder of 0 counts as minus the absolute divisor. The rules fit every DIV and
; IDIV without #DE in SingleStepTests/80386 (sim/sstmask.py compares them there); this file needs no recordings. The expected flags come from CMP and ADD.
; Also: #DE leaves EAX and EDX as they were, and two sequences that tell a Cyrix and a NexGen from an Intel. Flat protected mode, ring 0, image at F0000h.
; One line of text for each group on E9h, number of failed groups to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
gdtr:   dw $-gdt-1
        dd F(gdt)
idtr:   dw 7
        dd 0x8800
bits 32
seed equ 0x9000
bad  equ 0x9004
errs equ 0x9008
n_lo equ 0x9010                                                     ; dividend, divisor, results
n_hi equ 0x9014
d_   equ 0x9018
q_   equ 0x901C
r_   equ 0x9020
got  equ 0x9024
de_  equ 0x9028
rnd:    mov eax,[seed]                                              ; xorshift
        mov edx,eax
        shl edx,13
        xor eax,edx
        mov edx,eax
        shr edx,17
        xor eax,edx
        mov edx,eax
        shl edx,5
        xor eax,edx
        mov [seed],eax
        ret
corner: call rnd                                                    ; EAX: a random value, or one time in two a corner
        test al,0x10
        jz .r
        shr eax,8
        and eax,7
        mov eax,[F(ctab)+eax*4]
.r:     ret
ctab:   dd 1,2,3,0x7F7F7F7F,0x80808080,0x81818181,0xFFFFFFFE,0xFFFFFFFF
%macro CUT 2                                                        ; the low bits of a register
  %if %2=8
        and %1,0xFF
  %elif %2=16
        and %1,0xFFFF
  %endif
%endmacro
; %1 width, %2 0 register or 1 memory operand, %3 name
%macro GRP 3
        mov dword [errs],0
        mov ebp,400
%%n:    call corner
        CUT eax,%1
        jz near %%n
        mov [d_],eax
        call corner                                                 ; high half: below the divisor
        CUT eax,%1
        xor edx,edx
        div dword [d_]
        mov [n_hi],edx
        call corner
        CUT eax,%1
        mov [n_lo],eax
        call rnd
        and eax,0x8D5
        push eax
        mov eax,[n_lo]
        mov edx,[n_hi]
        mov ebx,[d_]
  %if %1=8
        mov ah,dl
        mov edx,0xA5A5A5A5
        popfd
    %if %2
        div byte [d_]
    %else
        div bl
    %endif
        pushfd
        pop dword [got]
        movzx ecx,al
        movzx eax,ah
  %elif %1=16
        popfd
    %if %2
        div word [d_]
    %else
        div bx
    %endif
        pushfd
        pop dword [got]
        movzx ecx,ax
        movzx eax,dx
  %else
        popfd
    %if %2
        div dword [d_]
    %else
        div ebx
    %endif
        pushfd
        pop dword [got]
        mov ecx,eax
        mov eax,edx
  %endif
        mov [q_],ecx
        mov [r_],eax
        test ecx,1                                                  ; S
        jz %%z
        add eax,ebx
%%z:
  %if %1=8
        cmp al,bl
  %elif %1=16
        cmp ax,bx
  %else
        cmp eax,ebx
  %endif
        pushfd
        pop eax
        xor eax,[got]
        test eax,0x8D5
        jnz %%b
        cmp [r_],ebx                                                ; R < D and Q * D + R = N
        jae %%b
        mov eax,ecx
        mul ebx
        add eax,[r_]
        adc edx,0
        mov ecx,[n_hi]
  %if %1=32
        cmp edx,ecx
        jne %%b
        cmp eax,[n_lo]
        jne %%b
  %else
        shl ecx,%1
        or  ecx,[n_lo]
        cmp eax,ecx
        jne %%b
  %endif
        jmp short %%c
%%b:    inc dword [errs]
%%c:    dec ebp
        jnz near %%n
        mov esi,F(%%t)
        call line
        jmp short %%e
%%t:    db %3,0
%%e:
%endmacro
%macro SEXT 1                                                       ; EAX from the low %1 bits
  %if %1=8
        movsx eax,al
  %elif %1=16
        cwde
  %endif
%endmacro
scorn:  call rnd                                                    ; EAX: a random value, or one time in two a corner from the table at ESI
        test al,0x10
        jz .r
        shr eax,8
        and eax,7
        mov eax,[esi+eax*4]
.r:     ret
stab8:  dd 0,1,-1,2,-2,0x7F,0x80,0x40
stab16: dd 0,1,-1,2,-2,0x7FFF,0x8000,0x4000
stab32: dd 0,1,-1,2,-2,0x7FFFFFFF,0x80000000,0x40000000
; %1 width, %2 0 register or 1 memory operand, %3 name. Quotient, divisor and the size of the remainder are chosen, the dividend follows from them
%macro SGRP 3
        mov dword [errs],0
        mov ebp,400
%%n:    mov esi,F(stab%1)
        call scorn
        SEXT %1
        test eax,eax
        jz near %%n
        mov [d_],eax
        call scorn
        SEXT %1
        mov [q_],eax
        call scorn                                                  ; remainder: below the absolute divisor
        CUT eax,%1
        mov ebx,[d_]
        test ebx,ebx
        jns %%p
        neg ebx
%%p:    xor edx,edx
        div ebx
        mov [r_],edx
        mov eax,[q_]                                                ; with the sign of the dividend, which is that of Q * D
        xor eax,[d_]
        cmp dword [q_],0
        jne %%q
        call rnd                                                    ; quotient 0: any sign
%%q:    test eax,eax
        jns %%s
        neg dword [r_]
%%s:    mov eax,[q_]
        imul dword [d_]
        mov ecx,eax
        mov ebx,edx
        mov eax,[r_]
        cdq
        add ecx,eax
        adc ebx,edx
        mov [n_lo],ecx
        mov [n_hi],ebx
        call rnd
        and eax,0x8D5
        push eax
        mov eax,[n_lo]
        mov edx,[n_hi]
        mov ebx,[d_]
  %if %1=8
        and eax,0xFFFF
  %elif %1=16
        mov edx,eax
        shr edx,16
        and eax,0xFFFF
  %endif
        popfd
  %if %1=8
    %if %2
        idiv byte [d_]
    %else
        idiv bl
    %endif
        pushfd
        pop dword [got]
        movsx ecx,al
        movsx eax,ah
  %elif %1=16
    %if %2
        idiv word [d_]
    %else
        idiv bx
    %endif
        pushfd
        pop dword [got]
        movsx ecx,ax
        movsx eax,dx
  %else
    %if %2
        idiv dword [d_]
    %else
        idiv ebx
    %endif
        pushfd
        pop dword [got]
        mov ecx,eax
        mov eax,edx
  %endif
        cmp ecx,[q_]
        jne %%b
        cmp eax,[r_]
        jne %%b
        mov ecx,[n_hi]
        test ecx,ecx
        jns %%f
        test eax,eax
        jnz %%f
        mov eax,ebx                                                 ; even, negative dividend: minus the absolute divisor
        test eax,eax
        js  %%f
        neg eax
%%f:    xor ecx,ebx
        js  %%a
  %if %1=8
        cmp al,bl
  %elif %1=16
        cmp ax,bx
  %else
        cmp eax,ebx
  %endif
        jmp short %%w
%%a:
  %if %1=8
        add al,bl
  %elif %1=16
        add ax,bx
  %else
        add eax,ebx
  %endif
%%w:    pushfd
        pop eax
        xor eax,[got]
        test eax,0x8D5
        jz  %%c
%%b:    inc dword [errs]
%%c:    dec ebp
        jnz near %%n
        mov esi,F(%%t)
        call line
        jmp short %%e
%%t:    db %3,0
%%e:
%endmacro
; %1 name, %2 instruction with EBX, %3 EAX, %4 EDX, %5 EBX: has to end in #DE with nothing changed
%macro DE 5
        mov dword [errs],0
        mov dword [de_],F(%%r)
        mov eax,%3
        mov edx,%4
        mov ebx,%5
        mov esp,0x7FF0
        %2
        inc dword [errs]
        jmp short %%s
%%r:    cmp eax,%3
        jne %%x
        cmp edx,%4
        je  %%s
%%x:    inc dword [errs]
%%s:    mov esp,0x7FF0
        mov esi,F(%%t)
        call line
        jmp short %%e
%%t:    db %1,0
%%e:
%endmacro
line:   push esi                                                    ; "ok" or "FAIL" and the text at ESI
        mov esi,F(tok)
        cmp dword [errs],0
        je .o
        inc dword [bad]
        mov esi,F(tbad)
.o:     call puts
        pop esi
        call puts
        mov al,10
        out 0xE9,al
        ret
puts:   lodsb
        test al,al
        jz .x
        out 0xE9,al
        jmp puts
.x:     ret
tok:    db "ok    ",0
tbad:   db "FAIL  ",0
dvec:   mov esp,0x7FF0                                              ; vector 0
        jmp [de_]
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7FF0
        cld
        mov dword [seed],0x12345678
        mov dword [bad],0
        mov eax,F(dvec)
        mov edx,eax
        and eax,0xFFFF
        or  eax,0x080000
        mov dx,0x8E00
        mov [0x8800],eax
        mov [0x8804],edx
        lidt [F(idtr)]
        GRP 8,0,"DIV r8, 400 pairs"
        GRP 8,1,"DIV m8, 400 pairs"
        GRP 16,0,"DIV r16, 400 pairs"
        GRP 16,1,"DIV m16, 400 pairs"
        GRP 32,0,"DIV r32, 400 pairs"
        GRP 32,1,"DIV m32, 400 pairs"
        SGRP 8,0,"IDIV r8, 400 pairs"
        SGRP 8,1,"IDIV m8, 400 pairs"
        SGRP 16,0,"IDIV r16, 400 pairs"
        SGRP 16,1,"IDIV m16, 400 pairs"
        SGRP 32,0,"IDIV r32, 400 pairs"
        SGRP 32,1,"IDIV m32, 400 pairs"
        DE "#DE, DIV BL by 0",div bl,0x12345678,0x9ABCDEF0,0x11111100
        DE "#DE, DIV BL, quotient 100h",div bl,0x12340500,0x9ABCDEF0,0x11111105
        DE "#DE, DIV BX, quotient 10000h",div bx,0x12345678,0x9ABCDEF0,0x1111DEF0
        DE "#DE, DIV EBX by 0",div ebx,0x12345678,0,0
        DE "#DE, DIV EBX, quotient 100000000h",div ebx,0,0x9ABCDEF0,0x9ABCDEF0
        DE "#DE, IDIV BL by 0",idiv bl,0x12345678,0x9ABCDEF0,0x11111100
        DE "#DE, IDIV BL, quotient 80h",idiv bl,0x12340280,0x9ABCDEF0,0x11111105
        DE "#DE, IDIV BL, quotient -81h",idiv bl,0x1234FD7B,0x9ABCDEF0,0x11111105
        DE "#DE, IDIV BX, quotient 8000h",idiv bx,0x12340000,0x9ABC2000,0x11114000
        DE "#DE, IDIV EBX, 80000000h by -1",idiv ebx,0x80000000,0xFFFFFFFF,0xFFFFFFFF
        DE "#DE, IDIV EBX by 0",idiv ebx,0x12345678,0,0
        mov dword [errs],0                                          ; Cyrix: the flags stay as SAHF has set them, 02h
        xor eax,eax
        sahf
        mov eax,5
        mov ebx,2
        div bl
        lahf
        cmp ah,0x97
        je .c
        inc dword [errs]
.c:     mov esi,F(t1)
        call line
        mov dword [errs],0                                          ; NexGen: ZF stays 1
        mov eax,0x5555
        xor edx,edx
        mov ecx,2
        div cx
        jnz .n
        inc dword [errs]
.n:     mov esi,F(t2)
        call line
        mov eax,[bad]
        mov dx,0xE8
        out dx,eax
        mov dx,0x8900                                               ; ends Bochs
        mov esi,F(bye)
        mov ecx,8
        rep outsb
.h:     hlt
        jmp .h
t1:     db "5 / 2 after SAHF with 0: LAHF gives 97h",0
t2:     db "5555h / 2 after XOR EDX,EDX: ZF is 0",0
bye:    db "Shutdown"
        times 0xFFF0-($-$$) db 0xFF
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0xFF
