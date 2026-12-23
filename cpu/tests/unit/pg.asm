; Page protection and the A and D bits: every U/S and R/W of the directory entry and of the table entry, ring 0 and ring 3, read, write, read then write (the second
; one finds the page in the TLB) and read-modify-write. An access that faults leaves the A and D bits as they were. The expected fault, error code and bits are computed below from the rules of the 386, which has no CR0.WP.
; Protected mode with paging, image at F0000h. One line of text for each case on E9h, failed cases to port E8h.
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
PT1  equ 0x12000
IDTB equ 0x3000
TSSB equ 0x3800
bad  equ 0x4000
got  equ 0x4004
gerr equ 0x4008
WIN  equ 0x400000                                                   ; the page of the test, frame 20000h
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF,0x00CFFB000000FFFF,0x00CFF3000000FFFF
        dw 0x67,TSSB,0x8900,0
gdtr:   dw $-gdt-1
        dd F(gdt)
idtr:   dw 0x31*8-1
        dd IDTB
bits 32
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7DF0
        cld
        mov dword [bad],0
        xor eax,eax
        mov edi,PD
        mov ecx,0xC00
        rep stosd
        mov dword [PD],PT0|7
        mov edi,PT0
        mov eax,7
.t:     stosd
        add eax,0x1000
        cmp eax,0x400000
        jb  .t
        mov edi,TSSB
        xor eax,eax
        mov ecx,0x1A
        rep stosd
        mov dword [TSSB+4],0x7DE0
        mov dword [TSSB+8],0x10
        mov edi,IDTB
        mov ecx,0x31
.i:     mov dword [edi],0x00080000+hbad
        mov dword [edi+4],0x000FEE00
        add edi,8
        loop .i
        mov word [IDTB+14*8],h14
        mov word [IDTB+0x30*8],h30
        lidt [F(idtr)]
        mov ax,0x28
        ltr ax
        mov eax,PD
        mov cr3,eax
        mov eax,cr0
        or  eax,0x80000000
        mov cr0,eax
        jmp next0
next0:  mov ebp,F(table)
next:   mov ebx,[ebp]                                               ; code, PDE, PTE, ring, vector, error code, PDE and PTE afterwards
        test ebx,ebx
        jz  done
        movzx eax,byte [ebp+4]
        or  eax,PT1
        mov [PD+4],eax
        movzx eax,byte [ebp+5]
        or  eax,0x20000
        mov [PT1],eax
        mov eax,cr3
        mov cr3,eax
        mov esp,0x7DF0
        cmp byte [ebp+6],0
        je  .r0
        push dword 0x23
        push dword 0x6000
        push dword 2
        push dword 0x1B
        push ebx
        mov eax,0x23
        mov ds,eax
        iretd
.r0:    push dword 2
        push dword 8
        push ebx
        iretd
hbad:   mov eax,99
        jmp back
h14:    pop dword [ss:gerr]
        mov eax,14
        jmp back
h30:    mov eax,0
back:   mov edx,0x10
        mov ds,edx
        mov [got],eax
        mov esp,0x7DF0
        mov esi,F(tbad)
        movzx eax,byte [ebp+7]
        cmp [got],eax
        jne .b
        test eax,eax
        jz  .n
        movzx eax,byte [ebp+8]
        cmp [gerr],eax
        jne .b
        mov eax,cr2
        cmp eax,WIN+4
        jne .b
.n:     mov al,[PD+4]
        cmp al,[ebp+9]
        jne .b
        mov al,[PT1]
        cmp al,[ebp+10]
        jne .b
        mov esi,F(tok)
        jmp .p
.b:     inc dword [bad]
.p:     call puts
        lea esi,[ebp+11]
        call puts
        mov al,10
        out 0xE9,al
.z:     lodsb
        test al,al
        jnz .z
        mov ebp,esi
        jmp next
o0:     mov eax,[WIN+4]
        int 0x30
o1:     mov [WIN+4],eax
        int 0x30
o2:     mov eax,[WIN+4]
        mov [WIN+4],eax
        int 0x30
o3:     add dword [WIN+4],1
        int 0x30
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
%macro T 4                                                          ; operation, ring, PDE, PTE (bits P, R/W, U/S)
%assign %%w (%1!=0)
%assign %%d (%3&%4)
%assign %%us (%2==3)
%assign %%f 0
%assign %%a 0
%if !(%%d&1)
%assign %%f 1
%assign %%w (%1==1)||(%1==3)
%elif %%us && !(%%d&4)
%assign %%f 1
%assign %%w (%1==1)||(%1==3)
%elif %%us && %%w && !(%%d&2)
%assign %%f 1
%if %1==2                                                           ; the read before it was good
%assign %%a 0x20
%endif
%endif
        dd F(o%1)
        db %3,%4,%2
%if %%f
        db 14,(%%d&1)|%%w<<1|%%us<<2,%3|%%a,%4|%%a
%else
        db 0,0,%3|0x20,%4|0x20|%%w<<6
%endif
%if %1==0
        db "read"
%elif %1==1
        db "write"
%elif %1==2
        db "read, write"
%else
        db "read-modify-write"
%endif
        db ", ring ",'0'+%2,", directory entry ",'0'+%3,", table entry ",'0'+%4,0
%endmacro
table:
%assign p 0
%rep 8
%assign q 0
%rep 8
%if (p&1)||(q&1)
%assign o 0
%rep 4
        T o,0,p,q
        T o,3,p,q
%assign o o+1
%endrep
%endif
%assign q q+1
%endrep
%assign p p+1
%endrep
        dd 0
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
