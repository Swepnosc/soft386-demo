; SELFTEST.COM: does what DOS games do on this machine and prints what it saw. nasm -f bin -o SELFTEST.COM selftest.asm
; memory, mode 13h, Mode X with page flips, a 1000 Hz timer, a keyboard interrupt of its own, Sound Blaster DMA, AdLib timers, file I/O
        cpu 386
        org 0x100
%macro SAY 1+
        mov dx,%%s
        mov ah,9
        int 0x21
        jmp %%e
%%s:    db %1,'$'
%%e:
%endmacro
start:  cld
        mov ax,cs                               ; keep 64 KB, a second block of 64 KB as buffer
        mov es,ax
        mov bx,0x2000
        mov ah,0x4A
        int 0x21
        jc nomem
        mov ax,cs
        add ax,0x1000
        mov [buf],ax
; ---- mode 13h: full screens written in one second
        mov ax,0x13
        int 0x10
        push word 0xA000
        pop es
        call sync
        xor bp,bp
.f13:   xor di,di
        mov ax,bp
        mov ah,al
        shl eax,16
        mov ax,bp
        mov ah,al
        mov cx,16000
        rep stosd
        inc bp
        call past
        jb .f13
        mov [v13],bp
; ---- Mode X: 320x240, two pages, a bar that moves, a flip each frame
        mov ax,0x13
        int 0x10
        mov dx,0x3C4
        mov ax,0x0604                           ; chain 4 off
        out dx,ax
        mov ax,0x0100
        out dx,ax
        mov dx,0x3C2
        mov al,0xE3
        out dx,al
        mov dx,0x3C4
        mov ax,0x0300
        out dx,ax
        mov dx,0x3D4
        mov al,0x11
        out dx,al
        inc dx
        in al,dx
        and al,0x7F
        out dx,al
        dec dx
        mov si,crtx
        mov cx,10
.x:     lodsw
        out dx,ax
        loop .x
        push cs
        pop ds
        call sync
        xor bp,bp
.xf:    mov di,[page]
        push di
        mov dx,0x3C4                            ; background: all four planes at once
        mov ax,0x0F02
        out dx,ax
        mov eax,0x03030303
        mov cx,4800
        rep stosd
        pop di
        push di
        mov ax,bp                               ; bar, 32 lines high
        and ax,127
        imul ax,80
        add di,ax
        mov eax,0x2C2C2C2C
        mov cx,640
        rep stosd
        pop bx
        mov dx,0x3D4                            ; show it from the next frame on
        mov al,0x0C
        mov ah,bh
        out dx,ax
        mov al,0x0D
        mov ah,bl
        out dx,ax
        mov dx,0x3DA
.v1:    in al,dx
        test al,8
        jnz .v1
.v2:    in al,dx
        test al,8
        jz .v2
        xor word [page],0x5000
        inc bp
        call past
        jb .xf
        mov [vx],bp
        mov ax,3
        int 0x10
        push cs
        pop es
        SAY "m386 DOS machine self test",13,10,"Memory below 640 KB: "
        int 0x12
        call dec
        SAY " KB, XMS free: "
        mov ax,0x4300
        int 0x2F
        cmp al,0x80
        jne .nox
        mov ax,0x4310
        int 0x2F
        mov [xms],bx
        mov [xms+2],es
        push cs
        pop es
        mov ah,8
        call far [xms]
        mov ax,dx
.nox:   call dec
        SAY " KB, CPU: "
        smsw ax
        test al,1
        jz .real
        SAY "V86 mode"
        jmp .cpu
.real:  SAY "real mode"
.cpu:   SAY 13,10
        SAY "Mode 13h: "
        mov ax,[v13]
        call dec
        SAY " full screens a second. Mode X 320x240: "
        mov ax,[vx]
        call dec
        SAY " page flips a second",13,10
; ---- a timer interrupt of its own at 1000 Hz, the BIOS clock keeps running
        mov ax,0x3508
        int 0x21
        mov [old8],bx
        mov [old8+2],es
        mov dx,new8
        mov ax,0x2508
        int 0x21
        cli
        mov al,0x36
        out 0x43,al
        mov al,1193&255
        out 0x40,al
        mov al,1193>>8
        out 0x40,al
        sti
        call sync
        mov bp,[cnt8]
.t:     call past
        jb .t
        mov ax,[cnt8]
        sub ax,bp
        push ax
        cli
        mov al,0x36
        out 0x43,al
        xor al,al
        out 0x40,al
        out 0x40,al
        sti
        push ds
        lds dx,[old8]
        mov ax,0x2508
        int 0x21
        pop ds
        push cs
        pop es
        SAY "Timer set to 1000 Hz: "
        pop ax
        call dec
        SAY " interrupts a second",13,10
; ---- AdLib: the timer test every game uses to find it
        mov si,opl1
        call oplw
        call opls
        mov bh,al
        mov si,opl2
        call oplw
        mov cx,200
.ow:    call us15
        loop .ow
        call opls
        mov bl,al
        mov si,opl1
        call oplw
        and bx,0xE0E0
        cmp bx,0x00C0
        jne .noopl
        SAY "AdLib (OPL2) at 388h: found",13,10
        jmp .sb
.noopl: SAY "AdLib (OPL2) at 388h: not found",13,10
; ---- Sound Blaster: reset, version, 4000 samples at 11111 Hz through DMA channel 1 and IRQ 5
.sb:    mov dx,0x226
        mov al,1
        out dx,al
        call us15
        call us15
        xor al,al
        out dx,al
        mov cx,2000
.sr:    call us15
        mov dx,0x22E
        in al,dx
        test al,0x80
        loopz .sr
        jz .nosb
        mov dx,0x22A
        in al,dx
        cmp al,0xAA
        je .sbok
.nosb:  SAY "Sound Blaster at 220h: not found",13,10
        jmp .file
.sbok:  SAY "Sound Blaster at 220h: DSP version "
        mov al,0xE1
        call dspw
        call dspr
        xor ah,ah
        call dec
        mov dl,'.'
        mov ah,2
        int 0x21
        call dspr
        xor ah,ah
        call dec
        mov ax,0x350D
        int 0x21
        mov [old5],bx
        mov [old5+2],es
        push cs
        pop es
        mov dx,new5
        mov ax,0x250D
        int 0x21
        mov es,[buf]                            ; a triangle wave
        xor di,di
        mov cx,4000
.tri:   mov ax,di
        shl al,3
        jnc .tr2
        not al
.tr2:   test di,32
        jz .tr3
        not al
.tr3:   stosb
        loop .tri
        push cs
        pop es
        in al,0x21
        push ax
        and al,0xDF
        out 0x21,al
        movzx eax,word [buf]
        shl eax,4
        mov ebx,eax                             ; the block must not cross a 64 KB line
        add bx,3999
        jnc .dma
        add eax,4000
.dma:   mov ebx,eax
        mov al,5
        out 0x0A,al
        out 0x0C,al
        mov al,0x49
        out 0x0B,al
        mov al,bl
        out 0x02,al
        mov al,bh
        out 0x02,al
        shr ebx,16
        mov al,bl
        out 0x83,al
        mov al,3999&255
        out 0x03,al
        mov al,3999>>8
        out 0x03,al
        mov al,1
        out 0x0A,al
        mov al,0xD1
        call dspw
        mov al,0x40
        call dspw
        mov al,256-90
        call dspw
        mov al,0x14
        call dspw
        mov al,3999&255
        call dspw
        mov al,3999>>8
        call dspw
        xor cx,cx                               ; time with the refresh bit, 15.086 us each
        in al,0x61
        and al,0x10
        mov ah,al
.wi:    cmp byte [irq5],0
        jne .got
        in al,0x61
        and al,0x10
        cmp al,ah
        je .wi
        mov ah,al
        inc cx
        jnz .wi
        SAY ", no interrupt from the DMA block",13,10
        jmp .sbx
.got:   push cx
        SAY ", 4000 samples at 11111 Hz took "
        pop ax
        mov cx,15086
        mul cx
        mov cx,1000
        call div32                              ; us
        mov cx,1000
        call div32
        call dec
        SAY " ms",13,10
.sbx:   mov al,0xD3
        call dspw
        pop ax
        out 0x21,al
        push ds
        lds dx,[old5]
        mov ax,0x250D
        int 0x21
        pop ds
; ---- 512 KB written to a file and read back
.file:  mov es,[buf]
        mov ah,0x3C
        xor cx,cx
        mov dx,fname
        int 0x21
        jc .fe
        mov [hnd],ax
        call sync0
        mov bp,16
.fw:    mov ax,bp
        call pat
        mov ah,0x40
        call rw
        jc .fe
        cmp ax,0x8000
        jne .fe
        dec bp
        jnz .fw
        mov ah,0x3E
        mov bx,[hnd]
        int 0x21
        call since
        mov [tw],ax
        mov dx,fname
        mov ax,0x3D00
        int 0x21
        jc .fe
        mov [hnd],ax
        call sync0
        mov bp,16
.fr:    mov ah,0x3F
        call rw
        jc .fe
        dec bp
        jnz .fr
        call since
        mov [tr],ax
        xor cx,cx
        xor dx,dx
        mov bx,[hnd]
        mov ax,0x4200
        int 0x21
        mov bp,16
.fc:    mov ah,0x3F
        call rw
        mov ax,bp
        call cmpat
        jne .fe
        dec bp
        jnz .fc
        mov ah,0x3E
        mov bx,[hnd]
        int 0x21
        mov ah,0x41
        mov dx,fname
        int 0x21
        SAY "File of 512 KB: written at "
        mov ax,[tw]
        call kbs
        SAY " KB/s, read at "
        mov ax,[tr]
        call kbs
        SAY " KB/s, contents equal",13,10
        jmp .key
.fe:    SAY "File of 512 KB: ERROR",13,10
; ---- a keyboard interrupt of its own
.key:   SAY "Keyboard: press a key ... "
        mov ax,0x3509
        int 0x21
        mov [old9],bx
        mov [old9+2],es
        push cs
        pop es
        mov dx,new9
        mov ax,0x2509
        int 0x21
.kw:    cmp byte [ups],0
        je .kw
        push ds
        lds dx,[old9]
        mov ax,0x2509
        int 0x21
        pop ds
        SAY "scan codes "
        mov al,[mk]
        call hex
        SAY " "
        mov al,[ups]
        call hex
        SAY 13,10,"End of self test",13,10
        mov ax,0x4C00
        int 0x21
nomem:  SAY "not enough memory",13,10
        mov ax,0x4C01
        int 0x21
; ---- interrupts
new8:   push ax
        inc word [cs:cnt8]
        add word [cs:acc8],1193
        jnc .e
        pop ax
        jmp far [cs:old8]
.e:     mov al,0x20
        out 0x20,al
        pop ax
        iret
new9:   push ax
        in al,0x60
        test al,0x80
        jnz .u
        mov [cs:mk],al
        jmp .e
.u:     cmp byte [cs:mk],0                      ; the release of the Enter key that started the program does not count
        je .e
        mov [cs:ups],al
.e:     mov al,0x20
        out 0x20,al
        pop ax
        iret
new5:   push ax
        push dx
        mov dx,0x22E
        in al,dx
        mov byte [cs:irq5],1
        mov al,0x20
        out 0x20,al
        pop dx
        pop ax
        iret
; ---- helpers
sync0:  push es                                 ; note the time
        call tick
        mov [t0],eax
        pop es
        ret
tick:   push ds                                 ; EAX = BIOS clock
        push word 0x40
        pop ds
        mov eax,[0x6C]
        pop ds
        ret
sync:   call tick                               ; wait for a tick, then note it
        mov ebx,eax
.w:     call tick
        cmp eax,ebx
        je .w
        mov [t0],eax
        ret
past:   call tick                               ; flags: below while less than 18 ticks (0.989 s) have passed
        sub eax,[t0]
        cmp eax,18
        ret
since:  call tick
        sub eax,[t0]
        ret
rw:     push ds                                 ; AH function, 32 KB at buf:0
        mov bx,[hnd]
        mov ds,[buf]
        xor dx,dx
        mov cx,0x8000
        int 0x21
        pop ds
        ret
pat:    xor di,di                               ; a pattern that differs from block to block
        mov cx,0x4000
.p:     stosw
        add ax,0x9E37
        loop .p
        ret
cmpat:  xor di,di
        mov cx,0x4000
.p:     scasw
        jne .r
        add ax,0x9E37
        loop .p
        cmp ax,ax
.r:     ret
kbs:    mov cx,ax                               ; 512 KB in AX ticks
        jcxz .z
        mov ax,9322
        xor dx,dx
        div cx
.z:     jmp dec
us15:   push ax                                 ; at least 15 us
        in al,0x61
        and al,0x10
        mov ah,al
.w:     in al,0x61
        and al,0x10
        cmp al,ah
        je .w
        pop ax
        ret
oplw:   mov dx,0x388                            ; pairs from SI until FFh
.n:     lodsb
        cmp al,0xFF
        je .r
        out dx,al
        call us15
        inc dx
        lodsb
        out dx,al
        dec dx
        call us15
        call us15
        call us15
        jmp .n
.r:     ret
opls:   mov dx,0x388
        in al,dx
        ret
dspw:   push cx
        push ax
        mov dx,0x22C
        mov cx,0xFFFF
.w:     in al,dx
        test al,0x80
        loopnz .w
        pop ax
        out dx,al
        pop cx
        ret
dspr:   push cx
        mov dx,0x22E
        mov cx,0xFFFF
.w:     in al,dx
        test al,0x80
        loopz .w
        mov dx,0x22A
        in al,dx
        pop cx
        ret
div32:  push bx                                 ; DX:AX = DX:AX / CX
        mov bx,ax
        mov ax,dx
        xor dx,dx
        div cx
        xchg ax,bx
        div cx
        mov dx,bx
        pop bx
        ret
dec:    pusha
        xor cx,cx
        mov bx,10
.d:     xor dx,dx
        div bx
        push dx
        inc cx
        test ax,ax
        jnz .d
.p:     pop dx
        add dl,'0'
        mov ah,2
        int 0x21
        loop .p
        popa
        ret
hex:    push ax
        shr al,4
        call .n
        pop ax
        and al,15
.n:     cmp al,10
        jb .d
        add al,7
.d:     add al,'0'
        mov dl,al
        mov ah,2
        int 0x21
        ret
crtx:   dw 0x0D06,0x3E07,0x4109,0xEA10,0xAC11,0xDF12,0x0014,0xE715,0x0616,0xE317
opl1:   db 4,0x60,4,0x80,0xFF
opl2:   db 2,0xFF,4,0x21,0xFF
fname:  db 'C:\SELFTEST.TMP',0
page:   dw 0
cnt8:   dw 0
acc8:   dw 0
irq5:   db 0
mk:     db 0
ups:    db 0
        alignb 4
buf:    dw 0
xms:    dd 0
v13:    dw 0
vx:     dw 0
t0:     dd 0
old8:   dd 0
old9:   dd 0
old5:   dd 0
hnd:    dw 0
tw:     dw 0
tr:     dw 0
