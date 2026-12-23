; clocks of relative jumps behind other instructions, and of writes over a page border: each block repeats a piece of code 100 times, the second pass has warm
; caches. Port E4h marks start and end, sys prints the clocks. Image at F0000h, flat protected mode with paging, ring 0.
%define F(x) (0xF0000+(x))
bits 16
org 0
s:      cli
        lgdt [cs:g]
        mov eax,1
        mov cr0,eax
        jmp dword 8:F(p)
align 8
t:      dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
g:      dw $-t-1
        dd F(t)
bits 32
%macro M 2+                                                         ; name, code
        mov ebx,2
%%l:    mov eax,0xD0010000
        out 0xE4,eax
%rep 100
        %2
%endrep
        mov eax,0xD0020064
        out 0xE4,eax
        dec ebx
        jnz near %%l
        mov esi,F(%%n)
        jmp %%e
%%n:    db %1,10,0
%%e:    call pr
%endmacro
pr:     lodsb
        or al,al
        jz .e
        out 0xE9,al
        jmp pr
.e:     ret
f:      ret
p:      mov eax,16
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7000
        cld
        mov edi,0x10000
        xor eax,eax
        mov ecx,0x400
        rep stosd
        mov dword [0x10000],0x11003
        mov edi,0x11000
        mov eax,3
        mov ecx,1024
.p:     stosd
        add eax,0x1000
        dec ecx
        jnz .p
        mov eax,0x10000
        mov cr3,eax
        mov eax,0x80000001
        mov cr0,eax
        jmp .q
.q:     mov edx,0x8000
        %macro J 0
        jmp short %%a
%%a:
        %endmacro
        %macro A1 0
        add ecx,1
        J
        %endmacro
        %macro A2 0
        mov [edx],ecx
        J
        %endmacro
        %macro A3 0
        mov ecx,[edx]
        J
        %endmacro
        %macro A4 0
        add [edx],ecx
        J
        %endmacro
        %macro A5 0
        push ecx
        call f
        pop ecx
        %endmacro
        %macro A6 0
        push ecx
        push ecx
        push ecx
        call f
        add esp,12
        %endmacro
        %macro A7 0
        call f
        %endmacro
        %macro A8 0
        imul ecx,ecx
        J
        %endmacro
        %macro A9 0
        out 0x80,al
        J
        %endmacro
        M "jmp short",J
        M "add r,i; jmp short",A1
        M "mov [m],r; jmp short",A2
        M "mov r,[m]; jmp short",A3
        M "add [m],r; jmp short",A4
        M "imul; jmp short",A8
        M "out 80h; jmp short",A9
        M "call; ret",A7
        M "push; call; ret; pop",A5
        M "3 push; call; ret; add esp",A6
        M "mov [m],r inside a page",mov [edx],ecx
        M "mov [m],r over a dword border",mov [edx+0x22],ecx
        M "mov [m],r over a page border",mov [edx+0xFFE],ecx
        mov eax,0
        out 0xE8,eax
        jmp $
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:s
        times 0x10000-($-$$) db 0
