; mbr.asm: boots the active partition with INT 13h/42h. Sectors 1-193 behind it hold the BIOS (see ../README.md)
        cpu 386
        bits 16
        org 0x600
        cli
        cld
        xor ax,ax
        mov ss,ax
        mov sp,0x7C00
        mov ds,ax
        mov es,ax
        mov si,0x7C00
        mov di,0x600
        mov cx,256
        rep movsw
        jmp 0:.go
.go:    sti
        mov si,0x7BE
        mov cx,4
.l:     cmp byte [si],0x80
        je .f
        add si,16
        loop .l
.no:    mov si,msg
.p:     lodsb
        or al,al
        jz .h
        mov ah,0x0E
        mov bx,7
        int 0x10
        jmp .p
.h:     hlt
        jmp .h
.f:     mov eax,[si+8]
        mov [pkt+8],eax
        push si
        mov si,pkt
        mov ah,0x42
        int 0x13
        pop si
        jc .no
        cmp word [0x7DFE],0xAA55
        jne .no
        jmp 0:0x7C00
msg:    db "No active partition, or it cannot be read",0
        align 4
pkt:    dw 16,1,0x7C00,0
        dd 0,0
        times 446-($-$$) db 0
