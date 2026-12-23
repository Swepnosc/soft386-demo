; sd.inc: SD card in SPI mode on ports E0h-E2h and E4h. Shared by the boot ROM and the BIOS. No memory is used but the stack.
;   E0 byte out / byte in, E1 chip selects (bit 0 SD, bit 1 flash, low = selected), E2 bit 0 slow clock (211 kHz), E4 four bytes at once
%macro  SDSEL 0
        mov al,2
        out 0xE1,al
%endmacro
%macro  SDOFF 0
        mov al,3
        out 0xE1,al
        mov al,0xFF                             ; eight clocks more let the card release its output
        out 0xE0,al
%endmacro
sd_in:  mov al,0xFF                             ; next byte from the card
        out 0xE0,al
        in al,0xE0
        ret
sd_idle: ; wait until the card is not busy. CF = 1 after about half a second at full speed. ECX and AL used
        mov ecx,600000
.w:     call sd_in
        cmp al,0xFF
        je .r
        dec ecx
        jnz .w
        stc
        ret
.r:     clc
        ret
sd_cmd: ; AL = 40h + command, EDX = argument -> AL = R1, FFh when there is no answer. EDX and ECX kept
        push ecx
        push edx
        cmp al,0x4C                             ; CMD12 comes in the middle of data: no waiting
        je .go
        push ax
        call sd_idle
        pop ax
.go:    out 0xE0,al
        mov ah,al
        mov cx,4
.a:     rol edx,8
        mov al,dl
        out 0xE0,al
        loop .a
        mov al,0x95                             ; the checksum matters for CMD0 and CMD8 only
        cmp ah,0x40
        je .c
        mov al,0x87
.c:     out 0xE0,al
        cmp ah,0x4C
        jne .r
        call sd_in                              ; CMD12: one byte of the stopped block
.r:     mov cx,16
.p:     call sd_in
        test al,0x80
        jz .x
        loop .p
.x:     pop edx
        pop ecx
        ret
sd_acmd: ; the same after CMD55
        push ax
        push edx
        xor edx,edx
        mov al,0x77
        call sd_cmd
        pop edx
        pop ax
        jmp sd_cmd
sd_init: ; -> AL = 0 no card, 1 byte addresses, 2 block addresses (SDHC). The card is left deselected at full speed
        push ecx
        push edx
        push bx
        mov al,1
        out 0xE2,al
        mov al,3
        out 0xE1,al
        mov cx,12                               ; at least 74 clocks before the first command
.k:     call sd_in
        loop .k
        SDSEL
        xor edx,edx
        mov bx,8
.c0:    mov al,0x40
        push cx
        mov cx,8                                ; CMD0 must not wait for a card that is not there
        call sd_go
        pop cx
        cmp al,1
        je .c8
        dec bx
        jnz .c0
        jmp .none
.c8:    mov edx,0x1AA                           ; version 2 cards answer CMD8
        mov al,0x48
        call sd_cmd
        xor edx,edx
        test al,4
        jnz .v1
        call sd_in
        call sd_in
        call sd_in
        call sd_in
        cmp al,0xAA
        jne .none
        mov edx,0x40000000                      ; we know about block addresses
.v1:    mov bx,2000                             ; ACMD41 until ready: more than a second at the slow clock
.w:     mov al,0x69
        call sd_acmd
        cmp al,0
        je .up
        cmp al,1
        jne .none
        dec bx
        jnz .w
        jmp .none
.up:    mov bl,1
        or edx,edx
        jz .len
        xor edx,edx
        mov al,0x7A                             ; CMD58: bit 30 of the OCR is CCS
        call sd_cmd
        call sd_in
        mov ah,al
        call sd_in
        call sd_in
        call sd_in
        test ah,0x40
        jz .len
        inc bx
        jmp .ok
.len:   mov edx,512
        mov al,0x50
        call sd_cmd
.ok:    mov al,0
        out 0xE2,al
        SDOFF
        mov al,bl
        jmp .r
.none:  mov al,0
        out 0xE2,al
        SDOFF
        mov al,0
.r:     pop bx
        pop edx
        pop ecx
        ret
sd_go:  push ecx                                ; sd_cmd without the wait
        push edx
        jmp sd_cmd.go
sd_token: ; wait for the start of a data block. CF = 1 on an error token or after about 0.3 s
        push ecx
        mov ecx,400000
.w:     call sd_in
        cmp al,0xFF
        jne .t
        dec ecx
        jnz .w
.e:     pop ecx
        stc
        ret
.t:     cmp al,0xFE
        jne .e
        pop ecx
        clc
        ret
sd_block: ; 512 bytes and the checksum -> ES:DI, DI += 512. DF = 0. CX, DX used
        mov cx,128
        mov dx,0xE4
        rep insd
        call sd_in
        jmp sd_in
