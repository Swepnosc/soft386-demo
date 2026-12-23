; Port 92h opens or closes A20 and a relative jump follows at once: the jump has to see the new state. Flat protected mode without paging, ring 0, image at F0000h.
; One line of text for each case on E9h, failed cases to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
LO   equ 0x030100                                                   ; MOV AL,2 / RET
HI   equ 0x130100                                                   ; MOV AL,1 / RET, the same place while A20 is closed
VAR  equ 0x7E00
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
gdtr:   dw $-gdt-1
        dd F(gdt)
bits 32
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7DF0
        cld
        mov al,2
        out 0x92,al
        jmp eip1
eip1:   mov dword [HI],0x00C301B0
        mov dword [LO],0x00C302B0
        mov dword [HI+0x80],0x00C301B0
        mov dword [LO+0x80],0x00C302B0
        mov dword [bad],0
        mov ebp,F(table)
next:   mov ebx,[ebp]
        test ebx,ebx
        jz  done
        mov dword [cnt],0
        mov dword [err],0
.r:     test byte [cnt],1                                           ; every second time both are in the cache
        jz  .c
        mov ecx,HI
        call ecx
        mov ecx,LO
        call ecx
.c:     call ebx
        cmp al,[ebp+4]
        je  .g
        inc dword [err]
.g:     mov al,2
        out 0x92,al
        inc dword [cnt]
        cmp dword [cnt],8
        jb  .r
        mov esi,F(tok)
        cmp dword [err],0
        je  .p2
        mov esi,F(tbad)
        inc dword [bad]
.p2:    call puts
        lea esi,[ebp+5]
        call puts
        mov al,10
        out 0xE9,al
.z:     lodsb
        test al,al
        jnz .z
        mov ebp,esi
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
bad     equ VAR
cnt     equ VAR+4
err     equ VAR+8
tok:    db "ok   ",0
tbad:   db "FAIL ",0
%macro T 3                                                          ; label, result, name
        dd F(%1)
        db %2,%3,0
%endmacro
table:  T a1,2,"A20 closed, jmp rel32 to an address above 1 MB"
        T a2,2,"A20 closed, call rel32 to an address above 1 MB"
        T a3,1,"A20 opened, jmp rel32 to an address above 1 MB"
        T a4,1,"A20 opened, call rel32 to an address above 1 MB"
        T a5,1,"A20 opened, nop, jmp rel32 to an address above 1 MB"
        T a6,1,"A20 opened, jmp reg to an address above 1 MB"
        dd 0
a1:     mov al,0
        out 0x92,al
        jmp near HI-0xF0000
a2:     mov al,0
        out 0x92,al
        call near HI-0xF0000
        ret
a3:     mov al,0
        out 0x92,al
        shl ecx,5
        shl ecx,5
        mov al,2
        out 0x92,al
        jmp near HI-0xF0000
a4:     mov al,0
        out 0x92,al
        shl ecx,5
        shl ecx,5
        mov al,2
        out 0x92,al
        call near HI-0xF0000
        ret
a5:     mov al,0
        out 0x92,al
        mov al,2
        out 0x92,al
        nop
        jmp near HI-0xF0000
a6:     mov al,0
        out 0x92,al
        mov al,2
        mov ecx,HI
        out 0x92,al
        jmp ecx
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
