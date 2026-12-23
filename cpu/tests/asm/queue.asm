; Length of the prefetch queue: a store changes a byte n bytes behind itself, without a jump, and the byte is old when the code runs as it was fetched. The queue
; holds 16 bytes as on a 386, in four dwords. On top of them the instructions that the decoder has already taken stay old, here up to two of one byte, so that 15
; to 18 bytes behind the store run old, by its address modulo 4 (each is one case, 40 distances). A queue of 12 bytes gives 11 to 14, one of 20 gives 19 to 22.
; The code runs twice before the store that counts, so that the cache holds it. Flat protected mode, ring 0, image at F0000h. One line of text for each case on
; E9h, number of failed cases to port E8h.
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
bits 32
ROOM    equ 0x20000
N       equ 40
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7FF0
        cld
        xor ebp,ebp                                                 ; failed cases
        xor ebx,ebx                                                 ; start address modulo 4
.a:     push ebx
        xor esi,esi                                                 ; n
        xor ebx,ebx                                                 ; old bytes so far
        mov byte [shape],0
.n:     mov edi,[esp]
        add edi,ROOM
        push edi
        mov eax,0x900002C6                                          ; mov byte [edx],90h
        and eax,0xFFFF
        stosw
        mov al,0x90
        stosb
        mov ecx,N+8
        mov al,0x41                                                 ; inc ecx
        rep stosb
        mov al,0xC3
        stosb
        pop edi
        mov edx,0x9100                                              ; warm up: the store goes elsewhere
        call edi
        call edi
        lea edx,[edi+esi+3]
        xor ecx,ecx
        call edi
        cmp ecx,N+8
        je  .old
        mov byte [shape],1                                          ; new: from here on every byte has to be new
        cmp ecx,N+7
        je  .k
        mov byte [shape],2
        jmp short .k
.old:   inc ebx
        cmp byte [shape],0
        je  .k
        mov byte [shape],2
.k:     inc esi
        cmp esi,N
        jb  .n
        mov esi,F(tok)
        cmp byte [shape],1
        jne .bad
        cmp ebx,LO
        jb  .bad
        cmp ebx,HI
        jbe .say
.bad:   inc ebp
        mov esi,F(tbad)
.say:   call puts
        mov eax,ebx
        aam
        add ax,0x3030
        xchg al,ah
        out 0xE9,al
        mov al,ah
        out 0xE9,al
        mov esi,F(t1)
        call puts
        pop ebx
        inc ebx
        cmp ebx,4
        jb  .a
        mov eax,ebp
        mov dx,0xE8
        out dx,eax
.h:     hlt
        jmp .h
puts:   lodsb
        test al,al
        jz .x
        out 0xE9,al
        jmp puts
.x:     ret
shape   equ 0x9000
LO      equ 15
HI      equ 18
tok:    db "ok    ",0
tbad:   db "FAIL  ",0
t1:     db " bytes of old code behind a store",10,0
        times 0xFFF0-($-$$) db 0xFF
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0xFF
