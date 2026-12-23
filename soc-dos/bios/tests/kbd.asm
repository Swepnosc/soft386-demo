; kbd.asm: prints every code INT 16h/10h gives and every change of the shift flags. The keys come from outside (kbd.py).
%include "tlib.inc"
main:   cmp byte [part_no],1
        je old
new:    mov ax,0x40
        mov es,ax
        mov bp,0xFFFF
.l:     call flags
        mov ah,0x11
        int 0x16
        jz .l
        mov ah,0x10
        int 0x16
        call pr
        jmp .l
old:    mov ax,0x40
        mov es,ax
        mov bp,0xFFFF
.l:     call flags
        mov ah,1
        int 0x16
        jz .l
        xor ah,ah
        int 0x16
        call pr
        jmp .l
pr:     push ax
        mov al,'k'
        call outc
        pop ax
        call hex4
        jmp sp_
flags:  mov ax,[es:0x17]                        ; 40:17 and :18, and the low bits of 40:96
        cmp ax,bp
        je .r
        mov bp,ax
        push ax
        mov al,'f'
        call outc
        pop ax
        call hex4
        call sp_
.r:     cmp byte [es:0x71],0
        je .r2
        mov byte [es:0x71],0
        mov al,'B'
        call outc
        call sp_
.r2:    ret
