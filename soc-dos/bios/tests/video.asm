; video.asm: every INT 10h service in every VGA mode, with the registers, the data area and sums of the video memory after each call
%include "tlib.inc"
mode:   db 0
gfx:    db 0                                    ; 0 text, 1 CGA, 2 planes, 3 mode 13h
; ---- sum of the video memory -> prints 8 digits (4 x for planes)
vsum:   pushad
        push es
        push ds
        cmp byte [gfx],2
        je .p
        mov ax,0xB800
        mov cx,0x4000/4
        cmp byte [mode],7
        jne .n7
        mov ax,0xB000
.n7:    cmp byte [gfx],0
        je .t
        cmp byte [gfx],1
        je .t
        mov ax,0xA000
        mov cx,64000/4
.t:     mov ds,ax
        call sum
        jmp .r
.p:     xor bx,bx
.pl:    mov dx,0x3CE
        mov ah,bl
        mov al,4
        out dx,ax
        mov cx,0x9600/4
        mov ax,0xA000
        mov ds,ax
        call sum
        call sp_
        inc bx
        cmp bl,4
        jb .pl
        mov dx,0x3CE
        mov ax,4
        out dx,ax
.r:     pop ds
        pop es
        popad
        ret
sum:    xor si,si                               ; DS:0, CX dwords
sum2:   xor edx,edx
.l:     lodsd
        add edx,eax
        rol edx,5
        loop .l
        mov eax,edx
        jmp hex8
; ---- all VGA registers
rset:   ; DX index port, CX count, from register AH
        push ax
.l:     mov al,ah
        out dx,al
        inc dx
        in al,dx
        dec dx
        call hex2
        inc ah
        loop .l
        pop ax
        jmp sp_
dump:   pushad
        SAY "  misc "
        mov dx,0x3CC
        in al,dx
        call hex2
        SAY " seq "
        mov dx,0x3C4
        mov ah,1
        mov cx,4
        call rset
        SAY "crtc "
        mov dx,[0x463]
        mov ah,0
        mov cx,25
        call rset
        SAY 10,"  attr "
        call attr
        SAY " gc "
        mov dx,0x3CE
        mov ah,0
        mov cx,9
        call rset
        popad
        ret
attr:   pushad
        mov bl,0
.a:     mov dx,[0x463]
        add dl,6
        in al,dx
        mov dx,0x3C0
        mov al,bl
        or al,0x20
        out dx,al
        inc dx
        in al,dx
        call hex2
        inc bl
        cmp bl,21
        jb .a
        mov dx,[0x463]
        add dl,6
        in al,dx
        mov dx,0x3C0
        mov al,0x20
        out dx,al
        popad
        ret
bda:    pushad
        SAY 10,"  bda "
        mov si,0x449
        mov cx,30
.l:     lodsb
        call hex2
        loop .l
        call sp_
        mov si,0x484
        mov cx,6
.m:     lodsb
        call hex2
        loop .m
        mov al,[0x410]
        and al,0x30
        call sp_
        call hex2
        popad
        ret
dac:    pushad
        SAY " dac "
        mov dx,0x3C7
        mov al,0
        out dx,al
        mov dx,0x3C9
        xor ebx,ebx
        mov cx,768
.l:     xor eax,eax
        in al,dx
        add ebx,eax
        rol ebx,3
        loop .l
        mov eax,ebx
        call hex8
        popad
        ret
fsum:   ; ES:BP, CX bytes a character: 256 of them (128 when DL = 1)
        pushad
        push ds
        mov ax,cx
        mov cl,8
        cmp dl,1
        jne .n
        dec cl
.n:     shl ax,cl
        mov cx,ax
        shr cx,2
        mov ax,es
        mov ds,ax
        mov si,bp
        call sum2
        pop ds
        popad
        ret
fonts:  pushad
        push es
        SAY " int43 "
        les bp,[0x43*4]
        mov cx,[0x485]
        mov dl,0
        call fsum
        SAY " int1F "
        les bp,[0x1F*4]
        mov cx,8
        mov dl,1
        call fsum
        cmp byte [gfx],0
        jne .r
        SAY " plane2 "
        mov dx,0x3C4
        mov ax,0x0704
        out dx,ax
        mov dx,0x3CE
        mov ax,0x0204
        out dx,ax
        mov ax,0x0005
        out dx,ax
        mov ax,0x0406
        out dx,ax
        xor ebx,ebx                             ; the first lines of each glyph only: the rest of its 32 bytes is left over
        mov ax,0xA000
        mov es,ax
        xor di,di
.g:     push di
        mov cx,[0x485]
.g1:    movzx eax,byte [es:di]
        inc di
        add ebx,eax
        rol ebx,3
        loop .g1
        pop di
        add di,32
        cmp di,0x2000
        jb .g
        mov eax,ebx
        call hex8
        mov dx,0x3C4
        mov ax,0x0204
        out dx,ax
        mov dx,0x3CE
        mov ax,0x0004
        out dx,ax
        mov ax,0x1005
        out dx,ax
        mov ax,0x0E06
        cmp byte [mode],7
        jne .c
        mov ah,0x0A
.c:     out dx,ax
.r:     pop es
        popad
        ret
pos:    push ax
        push bx
        push cx
        push dx
        SAY " pos "
        mov ah,3
        mov bh,[0x462]
        int 0x10
        mov ax,dx
        call hex4
        call sp_
        mov ax,cx
        call hex4
        SAY " hw "
        mov dx,[0x463]
        mov ah,0x0E
        mov cx,2
        call rset
        pop dx
        pop cx
        pop bx
        pop ax
        ret
goto:   ; DX position on page 0
        push ax
        push bx
        mov ah,2
        mov bh,0
        int 0x10
        pop bx
        pop ax
        ret
print:  ; the string after the call, by teletype, colour BL
        pop si
.l:     lodsb
        or al,al
        jz .e
        mov ah,0x0E
        int 0x10
        jmp .l
.e:     jmp si
%macro  OP 1
        call crlf
        SAY %1," "
%endmacro

modes:  db 0,1,2,3, 4,5,6,7, 0x0D,0x0E,0x0F,0x10, 0x11,0x12,0x13,0xFF
kinds:  db 0,0,0,0, 1,1,1,0, 2,2,2,2, 2,2,3

main:   mov al,[part_no]
        cmp al,4
        jae more
        movzx si,al
        shl si,2
        add si,modes
        mov cx,4
.l:     lodsb
        cmp al,0xFF
        je quit
        mov ah,[si+kinds-modes-1]
        mov [mode],al
        mov [gfx],ah
        push si
        push cx
        call onemode
        pop cx
        pop si
        loop .l
        jmp quit

onemode:
        SAY 10,"==== mode "
        call hex2
        mov ah,0
        int 0x10
        SAY " al="
        call hex2
        call crlf
        call dump
        call bda
        call dac
        SAY 10,"  "
        call fonts
        SAY " vram "
        call vsum
        OP "0F"
        mov ah,0x0F
        mov bx,0
        int 0x10
        mov cx,0
        mov dx,0
        call regs
        OP "02"
        mov dx,0x050A
        call goto
        call pos
        OP "09"
        mov bx,0x001E
        mov cx,5
        mov ax,0x0941
        int 0x10
        call pos
        call vsum
        OP "08"
        mov bh,0
        mov ah,8
        int 0x10
        call hex4
        mov dx,0x0610                           ; an empty cell
        call goto
        mov ah,8
        int 0x10
        call sp_
        call hex4
        OP "0A"
        mov dx,0x050C
        call goto
        mov bx,0x0003
        mov cx,3
        mov ax,0x0A7A
        int 0x10
        call vsum
        mov bh,0
        mov ah,8
        int 0x10
        call sp_
        call hex4
        OP "09 high half"
        mov dx,0x0700
        call goto
        mov bx,0x0005
        mov cx,2
        mov ax,0x09E1
        int 0x10
        call vsum
        mov bh,0
        mov ah,8
        int 0x10
        call sp_
        call hex4
        OP "0E"
        mov dx,0x0820
        call goto
        mov bx,0x0006
        call print
        db "Hello",13,10,"World",8,8,"!",0
        call pos
        call vsum
        OP "0E wrap"
        mov dx,0x0900
        mov dl,[0x44A]
        sub dl,2
        call goto
        mov bx,0x0007
        call print
        db "wrap",0
        call pos
        call vsum
        OP "13 al=0"
        mov bp,s1
        mov cx,s1e-s1
        mov dx,0x0B02
        mov bx,0x0003
        mov ax,0x1300
        int 0x10
        call pos
        call vsum
        OP "13 al=1"
        mov dx,0x0C02
        mov ax,0x1301
        int 0x10
        call pos
        call vsum
        OP "13 al=3"
        mov bp,s2
        mov cx,(s2e-s2)/2
        mov dx,0x0E02
        mov ax,0x1303
        int 0x10
        call pos
        call vsum
        OP "06"
        mov ax,0x0602
        mov bh,0x4E
        cmp byte [gfx],0
        je .s1
        mov bh,5
.s1:    mov cx,0x0203
        mov dx,0x0A1E
        int 0x10
        call vsum
%ifdef NO07
        cmp byte [gfx],0                        ; the Bochs VGA BIOS never comes back from this one in graphics modes
        jne .no7
%endif
        OP "07"
        mov ax,0x0703
        mov bh,0x17
        cmp byte [gfx],0
        je .s2
        mov bh,2
.s2:    mov cx,0x0000
        mov dx,0x1827
        int 0x10
        call vsum
.no7:   OP "06 al=0"
        mov ax,0x0600
        mov bh,0x21
        cmp byte [gfx],0
        je .s3
        mov bh,3
.s3:    mov cx,0x0505
        mov dx,0x070C
        int 0x10
        call vsum
        OP "0E scroll"
        mov dh,[0x484]
        mov dl,[0x44A]
        sub dl,3
        call goto
        mov bx,0x0002
        call print
        db "abcdef",0
        call pos
        call vsum
        OP "09 run"                             ; across the end of a line
        cmp byte [gfx],0
        jne .nr
        mov dl,[0x44A]
        dec dl
        mov dh,3
        call goto
        mov ax,0x092D
        mov bx,0x0070
        mov cx,4
        int 0x10
        call vsum
.nr:    OP "05"
        mov al,[mode]
        cmp al,0x0F
        ja .np
        cmp byte [gfx],1
        je .np
        mov ax,0x0501
        int 0x10
        call bda
        call pos
        mov dx,[0x463]
        mov ah,0x0C
        mov cx,2
        call rset
        mov ax,0x0950                           ; one character on page 1
        mov bx,0x0107
        mov cx,1
        int 0x10
        mov ah,8
        mov bh,1
        int 0x10
        call hex4
%ifdef DBG
        push ds
        push word [0x44C]
        push word 0xA000
        pop ds
        pop si
        mov cx,40*3
        call bytes
        xor si,si
        mov cx,8
        call bytes
        pop ds
%endif
        mov ax,0x0500
        int 0x10
        call vsum
.np:    cmp byte [gfx],0
        je .text
        mov al,[mode]                           ; on an empty screen again
        mov ah,0
        int 0x10
        OP "0C"
        mov si,pix
.px:    lodsw
        cmp ax,-1
        je .pxe
        mov cx,ax
        lodsw
        mov dx,ax
        lodsb
        mov ah,0x0C
        mov bh,0
        int 0x10
        jmp .px
.pxe:   call vsum
        OP "0D"
        mov si,pix
.py:    lodsw
        cmp ax,-1
        je .pye
        mov cx,ax
        lodsw
        mov dx,ax
        lodsb
        mov ax,0x0D55
        mov bh,0
        int 0x10
        call hex2
        call sp_
        jmp .py
.pye:   cmp byte [gfx],3
        je .xo
        OP "09 xor"
        mov dx,0x0101
        call goto
        mov ax,0x0958
        mov bx,0x008F
        mov cx,2
        int 0x10
        call vsum
.xo:    OP "0B"
        mov ah,0x0B
        mov bx,0x0012
        int 0x10
        call attr
        mov al,[0x466]
        call sp_
        call hex2
        mov ah,0x0B
        mov bx,0x0101
        int 0x10
        call sp_
        call attr
        mov al,[0x466]
        call sp_
        call hex2
        mov ah,0x0B
        mov bx,0x0100
        int 0x10
        call sp_
        call attr
        call crlf
        ret
.text:  OP "0B"
        mov ah,0x0B
        mov bx,0x0005
        int 0x10
        call attr
        call crlf
        ret
s1:     db "String",13,10,"next"
s1e:
s2:     db 'a',0x1F,'b',0x2E,'c',0x3D
s2e:
pix:    dw 0,0
        db 1
        dw 5,7
        db 3
        dw 100,50
        db 2
        dw 101,50
        db 1
        dw 319,199
        db 3
        dw 160,101
        db 0x0F
        dw 160,101
        db 0x85
        dw 33,120
        db 0x83
        dw -1

; ================================================================ parts 4 and 5: the services that do not depend on the mode
more:   ja more5
        mov byte [mode],3
        mov byte [gfx],0
        mov ax,3
        int 0x10
        OP "01"
        mov si,shapes
.sh:    lodsw
        cmp ax,-1
        je .she
        mov cx,ax
        call hex4
        mov ah,1
        int 0x10
        mov al,'>'
        call outc
        mov dx,[0x463]
        mov ah,0x0A
        push cx
        mov cx,2
        call rset
        pop cx
        jmp .sh
.she:   mov ax,3
        int 0x10
        OP "1000"
        mov ax,0x1000
        mov bx,0x2A03
        int 0x10
        call attr
        OP "1001"
        mov ax,0x1001
        mov bx,0x0B00
        int 0x10
        call attr
        OP "1002"
        mov ax,0x1002
        mov dx,pals
        int 0x10
        call attr
        OP "1003"
        mov ax,0x1003
        mov bx,0
        int 0x10
        call attr
        mov al,[0x465]
        call sp_
        call hex2
        mov ax,0x1003
        mov bx,1
        int 0x10
        call sp_
        call attr
        mov al,[0x465]
        call sp_
        call hex2
        OP "1007"
        mov ax,0x1007
        mov bx,5
        int 0x10
        mov ax,bx
        call hex4
        OP "1008"
        mov ax,0x1008
        mov bx,0
        int 0x10
        mov ax,bx
        call hex4
        OP "1009"
        mov di,buf
        mov dx,di
        mov ax,0x1009
        int 0x10
        mov si,buf
        mov cx,17
        call bytes
        OP "1010/15"
        mov ax,0x1010
        mov bx,0x0042
        mov dh,0x11
        mov cx,0x2233
        int 0x10
        xor cx,cx
        xor dx,dx
        mov ax,0x1015
        mov bx,0x0042
        int 0x10
        call regs
        OP "1012/17"
        mov ax,0x1012
        mov bx,0x0080
        mov cx,5
        mov dx,pals
        int 0x10
        mov ax,0x1017
        mov bx,0x007F
        mov cx,7
        mov dx,buf
        int 0x10
        mov si,buf
        mov cx,21
        call bytes
        OP "1013/1A"
        mov ax,0x1013
        mov bx,0x0100
        int 0x10
        call attr
        mov ax,0x1013
        mov bx,0x0301
        int 0x10
        call sp_
        call attr
        mov ax,0x101A
        mov bx,0
        int 0x10
        call sp_
        mov ax,bx
        call hex4
        mov ax,0x1013
        mov bx,0x0000
        int 0x10
        mov ax,0x1013
        mov bx,0x0201
        int 0x10
        call sp_
        call attr
        mov ax,0x101A
        mov bx,0
        int 0x10
        call sp_
        mov ax,bx
        call hex4
        OP "1018/19"
        mov ax,0x1018
        mov bx,0x003F
        int 0x10
        mov ax,0x1019
        mov bx,0
        int 0x10
        mov ax,bx
        call hex4
        mov ax,0x1018
        mov bx,0x00FF
        int 0x10
        OP "101B"
        mov ax,0x101B
        mov bx,0x0000
        mov cx,64
        int 0x10
        mov ax,0x1017
        mov bx,0
        mov cx,64
        mov dx,buf
        int 0x10
        mov si,buf
        mov cx,192
        call bytes
        ; ---- fonts
        mov si,fnt
.f:     lodsw
        cmp ax,-1
        je .fe
        push si
        push ax
        mov ax,3
        int 0x10
        pop ax
        call crlf
        SAY "11"
        call hex2
        mov ah,0x11
        mov bx,0
        mov dl,0
        int 0x10
        call crlf
        call dump
        call bda
        call fonts
        mov bx,7
        mov dx,0x1800
        call goto
        call print
        db "last",10,"line",0
        call pos
        call vsum
        pop si
        jmp .f
.fe:    mov ax,3
        int 0x10
        OP "1130"
        mov bh,0
.i:     push bx
        mov ax,0x1130
        mov cx,0
        mov dx,0
        int 0x10
        push es
        call sp_
        mov ax,cx
        call hex4
        mov ax,dx
        call hex4
        mov al,':'
        call outc
        pop es
        pop bx
        push bx
        mov cx,8
        cmp bh,3
        je .i8
        cmp bh,4
        je .i8h
        mov cx,14
        cmp bh,2
        je .i8
        mov cx,16
        cmp bh,6
        je .i8
        cmp bh,1
        je .i8
        cmp bh,0
        jne .in
        mov cx,8
.i8h:   mov dl,1
        call fsum
        jmp .in
.i8:    mov dl,0
        call fsum
.in:    push ds
        pop es
        pop bx
        inc bh
        cmp bh,8
        jb .i
        jmp quit

more5:  mov byte [mode],3
        mov byte [gfx],0
        mov ax,3
        int 0x10
        OP "1210"
        mov ax,0x1200
        mov bx,0xFF10
        mov cx,0xFFFF
        int 0x10
        mov dx,0
        call regs
        mov si,sw                               ; switches 30h-36h: AL back and the data area
.w:     lodsw
        cmp ax,-1
        je .we
        mov bx,ax
        lodsb
        call crlf
        SAY "12 "
        push ax
        mov al,bl
        call hex2
        pop ax
        call sp_
        call hex2
        mov ah,0x12
        push si
        int 0x10
        pop si
        SAY " > "
        call hex2
        push si
        mov si,0x487
        mov cx,3
        call bytes
        mov dx,0x3CC
        in al,dx
        call hex2
        mov dx,0x3C4
        mov al,1
        out dx,al
        inc dx
        in al,dx
        call hex2
        pop si
        cmp bl,0x30                             ; the text mode that follows from the number of lines
        jne .w
        push si
        mov ax,3
        int 0x10
        call crlf
        call dump
        call bda
        call dac
        call fonts
        pop si
        jmp .w
.we:    mov ax,0x1202
        mov bx,0x30
        int 0x10
        mov ax,0x1201                           ; mode set without loading the palette
        mov bx,0x31
        int 0x10
        mov ax,0x1010
        mov bx,1
        mov dx,0x1500
        mov cx,0x1617
        int 0x10
        mov ax,3
        int 0x10
        OP "12 31 palette kept"
        call dac
        mov ax,0x1200
        mov bx,0x31
        int 0x10
        mov ax,0x1200                           ; mode set with grey
        mov bx,0x33
        int 0x10
        mov ax,3
        int 0x10
        OP "12 33 grey"
        call dac
        mov ax,0x1201
        mov bx,0x33
        int 0x10
        mov ax,3
        int 0x10
        OP "1A00"
        mov ax,0x1A00
        mov bx,0xFFFF
        int 0x10
        mov cx,0
        mov dx,0
        call regs
        mov si,smodes
.st:    lodsb
        cmp al,-1
        je .se
        push si
        push ax
        call crlf
        SAY "1B in mode "
        call hex2
        call sp_
        mov ah,0
        int 0x10
        mov di,buf
        mov cx,40
        mov ax,0x5555
        rep stosw
        mov di,buf
        mov bx,0
        mov ax,0x1B00
        int 0x10
        call hex2
        call sp_
        mov si,buf+4
        mov cx,60
        call bytes
        les di,[buf]
        push ds
        push es
        pop ds
        mov si,di
        mov cx,16
        SAY " static "
        call bytes
        pop ds
        push ds
        pop es
        pop ax
        pop si
        jmp .st
.se:    mov ax,0x93                             ; bit 7: memory kept
        int 0x10
        OP "mode 93"
        mov ah,0x0F
        mov bx,0
        int 0x10
        call hex4
        mov al,[0x487]
        call sp_
        call hex2
        mov ax,3
        int 0x10
        OP "modes that a VGA does not have"
        mov ax,0x0009
        int 0x10
        mov ax,0x0063
        int 0x10
        mov ah,0x0F
        int 0x10
        call hex4
        OP "4F00"
        mov ax,0x4F00
        mov di,buf
        int 0x10
        cmp ax,0x004F
        jne .nv
        SAY "VBE present"
        jmp .vv
.nv:    SAY "no VBE"
.vv:    OP "42 vector and F065"
        mov dx,0x0102
        call goto
        mov ax,0x0E51
        mov bx,7
        pushf
        call 0xF000:0xF065
        call pos
        mov dx,0x0102
        call goto
        mov ah,8
        mov bh,0
        int 0x10
        call hex4
        ; ---- 1C: does a mode survive a trip through another one?
        mov ax,0x0D
        int 0x10
        mov byte [mode],0x0D
        mov byte [gfx],2
        mov ax,0x1010
        mov bx,3
        mov dx,0x1500
        mov cx,0x1617
        int 0x10
        call dump
        call bda
        call dac
        mov ax,0x1C00
        mov cx,7
        int 0x10
        push bx
        SAY " blocks "
        mov ax,bx
        call hex4
        mov ax,0x1C01
        mov cx,7
        mov bx,buf
        int 0x10
        mov ax,3
        int 0x10
        mov ax,0x1C02
        mov cx,7
        mov bx,buf
        int 0x10
        OP "1C back"
        call dump
        call bda
        call dac
        pop bx
        mov ax,3
        int 0x10
        jmp quit
bytes:  lodsb
        call hex2
        loop bytes
        jmp sp_
shapes: dw 0x0607,0x0007,0x2000,0x2607,0x0506,0x0407,0x0D0E,0x0B0C,0x0306,0x0707,0x0003,0x0E0F,-1
pals:   db 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24
fnt:    dw 0x10+1,0x10+2,0x10+4,1,2,4,-1
sw:     dw 0x30
        db 0
        dw 0x30
        db 1
        dw 0x30
        db 2
        dw 0x31
        db 1
        dw 0x31
        db 0
        dw 0x32
        db 1
        dw 0x32
        db 0
        dw 0x33
        db 0
        dw 0x33
        db 1
        dw 0x34
        db 1
        dw 0x34
        db 0
        dw 0x36
        db 1
        dw 0x36
        db 0
        dw 0x37
        db 0
        dw -1
smodes: db 3,0x0D,0x10,0x12,0x13,4,6,7,-1
        times 56*512+0x400-($-$$) db 0
buf     equ 0x4000
