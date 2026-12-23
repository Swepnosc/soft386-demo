; bootrom.asm: the 4 KB ROM inside the FPGA, at the reset vector. It copies the BIOS (32 KB for C0000h, 64 KB for F0000h)
; from sectors 1-193 of the SD card, or from the SPI flash at 0E0000h, checks its sum and jumps to F000:FFF0.
; POST codes: 01 start, 02 card found, 03 BIOS read from the card, 04 from the flash, E1 no BIOS found (repeats)
        cpu 386
        bits 16
        org 0xF000
FLASH   equ 0x0E0000                            ; the bitstream ends below, the Linux machine's disk image starts at 100000h
SECS    equ 192
%include "sd.inc"
start:  cli
        cld
        xor ax,ax
        mov ds,ax
        mov ss,ax
        mov sp,0x7C00
        mov al,1
        out 0x80,al
        mov al,0
        out 0xEC,al                             ; C0000-FFFFF writable
.again: call sd_init
        or al,al
        jz .flash
        mov bl,al
        mov al,2
        out 0x80,al
        call from_sd
        jc .flash
        mov al,3
        jmp .go
.flash: call from_flash
        jc .none
        mov al,4
.go:    out 0x80,al
        jmp 0xF000:0xFFF0
.none:  mov al,0xE1
        out 0x80,al
        mov cx,20                               ; about a second, then try again: a card can be put in
.d:     push cx
        xor cx,cx
.d1:    in al,0x61
        loop .d1
        pop cx
        loop .d
        mov al,1
        out 0x80,al
        jmp .again

head:   ; header at 0:7E00: "m386BIOS", number of sectors, sum of the image as dwords. CF = 1 when it is something else
        cmp dword [0x7E00],"m386"
        jne .bad
        cmp dword [0x7E04],"BIOS"
        jne .bad
        cmp dword [0x7E08],SECS
        jne .bad
        clc
        ret
.bad:   stc
        ret
seg_of: ; sector BP (0-191) -> ES, DI = 0
        mov ax,bp
        shl ax,5
        add ax,0xC000
        cmp bp,64
        jb .r
        add ax,0xF000-0xC800
.r:     mov es,ax
        xor di,di
        ret
sum:    xor edx,edx
        xor bp,bp
.s:     call seg_of
        mov cx,128
.d:     add edx,[es:di]
        add di,4
        loop .d
        inc bp
        cmp bp,SECS
        jb .s
        cmp edx,[0x7E0C]
        je .r
        stc
.r:     ret

from_sd: ; BL = 1 byte addresses, 2 block addresses
        SDSEL
        mov edx,1
        cmp bl,2
        je .a
        shl edx,9
.a:     mov al,0x52                             ; CMD18: the header, then the image
        call sd_cmd
        or al,al
        jnz .bad
        call sd_token
        jc .bad
        push ds
        pop es
        mov di,0x7E00
        call sd_block
        call head
        jc .stop
        xor bp,bp
.l:     call sd_token
        jc .stop
        call seg_of
        call sd_block
        inc bp
        cmp bp,SECS
        jb .l
        clc
.stop:  pushf
        xor edx,edx
        mov al,0x4C
        call sd_cmd
        call sd_idle
        SDOFF
        popf
        jc .r
        jmp sum
.bad:   SDOFF
        stc
.r:     ret

from_flash:
        mov al,1
        out 0xE1,al
        mov al,0xAB                             ; leave power-down
        out 0xE0,al
        in al,0xE0
        mov al,3
        out 0xE1,al
        mov cx,20
.p:     in al,0x61
        loop .p
        mov al,1
        out 0xE1,al
        mov al,3
        out 0xE0,al
        mov al,FLASH>>16
        out 0xE0,al
        mov al,(FLASH>>8)&0xFF
        out 0xE0,al
        mov al,FLASH&0xFF
        out 0xE0,al
        in al,0xE0
        push ds
        pop es
        mov di,0x7E00
        call .blk
        call head
        jc .off
        xor bp,bp
.l:     call seg_of
        call .blk
        inc bp
        cmp bp,SECS
        jb .l
        clc
.off:   mov al,3
        out 0xE1,al
        jc .r
        jmp sum
.r:     ret
.blk:   mov cx,128
        mov dx,0xE4
        rep insd
        ret
%if ($-$$) > 0xFF0
 %error "boot ROM too large"
%endif
        times 0xFF0-($-$$) db 0xFF
        jmp near start
        times 0x1000-($-$$) db 0
