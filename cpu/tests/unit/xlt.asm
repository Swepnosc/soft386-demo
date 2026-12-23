; Page tables that are changed right in front of a relative jump. The jump may not use what was true before: a page that has just been mapped is there, and behind
; MOV CR3 the code comes from the new page. Flat protected mode with paging, ring 0, 64 KB image at F0000h. One line of text for each case, failed cases to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
PD   equ 0x10000
PD2  equ 0x12000                                                    ; second set: linear 30000h is the page of B
PT   equ 0x11000
PT2  equ 0x13000
A    equ 0x30000                                                    ; code page: MOV AL,1 / RET, in PD2 the page B: MOV AL,2 / RET
B    equ 0x31000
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
        mov ecx,0x1000
        rep stosd
        mov dword [PD],PT+3
        mov dword [PD2],PT2+3
        mov edi,PT
        mov eax,3
        mov ecx,1024
.p:     mov [edi+0x2000],eax
        stosd
        add eax,0x1000
        dec ecx
        jnz .p
        mov dword [PT2+4*(A>>12)],B+3
        mov ax,0xCCCC
        mov edi,A
        mov ecx,0x1000
        rep stosw
        mov eax,0x00C301B0                                          ; MOV AL,1 / RET
        mov [A+0x100],eax
        mov byte [A+0x101],1
        mov eax,0x00C302B0
        mov [B+0x100],eax
        mov esi,F(same)                                             ; and code that changes its own page: the same bytes in both pages but for one
        mov edi,A+0x200
        mov ecx,same.e-same
        rep movsb
        mov esi,F(same)
        mov edi,B+0x200
        mov ecx,same.e-same
        rep movsb
        mov byte [A+0x200+same.t-same+1],1
        mov byte [B+0x200+same.t-same+1],2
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
        mov dword [cnt],0
        mov dword [err],0
.r:     mov dword [flt],0
        mov dword [PT+4*(A>>12)],A+3
        mov eax,PD
        mov cr3,eax
        test byte [cnt],1                                           ; every second time the code is in the cache and in the TLB
        jz  .c
        mov eax,A+0x100
        call eax
        mov eax,A+0x200+same.t-same
        call eax
.c:     mov ecx,PD2
        mov edx,A+3
        mov [esave],esp
        call ebx
        cmp al,[ebp+4]
        jne .x
        cmp dword [flt],0
        je  .g
.x:     inc dword [err]
.g:     inc dword [cnt]
        cmp dword [cnt],8
        jb  .r
        mov eax,PD
        mov cr3,eax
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
pf:     mov esp,[esave]                                             ; an unexpected page fault ends the case
        sub esp,4
        inc dword [flt]
        mov al,0
        ret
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
flt     equ VAR+8
esave   equ VAR+12
err     equ VAR+16
tok:    db "ok   ",0
tbad:   db "FAIL ",0
%macro T 3                                                          ; label, result, name
        dd F(%1)
        db %2,%3,0
%endmacro
table:  T a1,1,"page mapped by a store, jmp rel32 to it"
        T a2,1,"page mapped by a store, call rel32 to it"
        T a3,1,"page mapped by a store, jmp reg to it"
        T a4,1,"page mapped by REP STOSD, jmp rel32 to it"
        T a5,1,"page mapped by BTS, jmp rel32 to it"
        T a6,1,"page mapped by POP m, jmp rel32 to it"
        T a7,1,"page mapped by a store with base and index, jmp rel32 to it"
        T a8,1,"page mapped by MOVSD, jmp rel32 to it"
        T b1,2,"mov cr3, jmp rel32 to a page that changes"
        T b2,2,"mov cr3, call rel32 to a page that changes"
        T b3,2,"two stores, mov cr3, jmp rel32 to a page that changes"
        T b4,2,"two stores, mov cr3, call rel32 to a page that changes"
        T b5,2,"push, mov cr3, nop, jmp rel32 to a page that changes"
        T b6,2,"xchg with memory, mov cr3, jmp rel32 to a page that changes"
        T b7,2,"two stores, mov cr3, jmp reg to a page that changes"
        T b8,2,"store, shifts, store, mov cr3, jmp short inside the page that changes"
        T b9,2,"mov cr3, jmp short inside the page that changes"
        dd 0
%define TO (A+0x100-0xF0000)
unmap:  mov dword [PT+4*(A>>12)],0
        mov eax,PD
        mov cr3,eax
        ret
b8:     mov eax,A+0x200
        jmp eax
b9:     mov eax,A+0x200+same.n-same
        jmp eax
same:   mov [VAR+0x20],eax                                          ; the second store waits for the first one on the bus, and MOV CR3 behind it
        shl esi,3
        shl esi,3
        mov [VAR+0x24],eax
.n:     mov cr3,ecx
        jmp short .t
        times 16 int3
.t:     mov al,0
        ret
.e:
a1:     call unmap
        mov [PT+4*(A>>12)],edx
        jmp near TO
a2:     call unmap
        mov [PT+4*(A>>12)],edx
        call near TO
        ret
a3:     call unmap
        mov eax,A+0x100
        mov [PT+4*(A>>12)],edx
        jmp eax
a4:     call unmap
        mov eax,edx
        mov edi,PT+4*(A>>12)
        mov ecx,1
        rep stosd
        jmp near TO
a5:     call unmap
        mov eax,A+2
        mov [PT+4*(A>>12)],eax
        bts dword [PT+4*(A>>12)],0
        jmp near TO
a6:     call unmap
        push edx
        pop dword [PT+4*(A>>12)]
        jmp near TO
a7:     call unmap
        mov ecx,A>>12
        mov esi,PT
        mov [esi+ecx*4],edx
        jmp near TO
a8:     call unmap
        mov [VAR+0x20],edx
        mov esi,VAR+0x20
        mov edi,PT+4*(A>>12)
        movsd
        jmp near TO
b1:     mov cr3,ecx
        jmp near TO
b2:     mov cr3,ecx
        call near TO
        ret
b3:     mov [VAR+0x20],eax
        mov [VAR+0x24],eax
        mov cr3,ecx
        jmp near TO
b4:     mov [VAR+0x20],eax
        mov [VAR+0x24],eax
        mov cr3,ecx
        call near TO
        ret
b5:     push eax
        pop edx
        push eax
        mov cr3,ecx
        nop
        call near TO
        pop edx
        ret
b6:     xchg [VAR+0x20],eax
        mov cr3,ecx
        jmp near TO
b7:     mov eax,A+0x100
        mov [VAR+0x20],eax
        mov [VAR+0x24],eax
        mov cr3,ecx
        jmp eax
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
