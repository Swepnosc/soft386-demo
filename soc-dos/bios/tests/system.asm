; system.asm: the services that are not video. Part 0: values, disk, memory. Part 1: time (tick rate, INT 15h/86h, clock)
%include "tlib.inc"
%macro  OP 1
        call crlf
        SAY %1," "
%endmacro
%macro  CALLI 1                                 ; the call, with DS = ES = 0 afterwards
        int %1
        push 0
        pop ds
%endmacro
bytes:  lodsb
        call hex2
        loop bytes
        jmp sp_
csum:   ; DS:SI, CX bytes
        pushad
        xor ebx,ebx
.l:     xor eax,eax
        lodsb
        add ebx,eax
        rol ebx,3
        loop .l
        mov eax,ebx
        call sp_
        call hex8
        popad
        ret
main:   cmp byte [part_no],0
        jne time
        OP "11"
        int 0x11
        call hex4
        OP "12"
        int 0x12
        call hex4
        OP "13 00"
        mov dx,0x80
        mov ah,0
        int 0x13
        call regs
        OP "13 08"
        mov dx,0x80
        mov ax,0x0800
        xor di,di
        mov bx,0
        int 0x13
        push cs
        pop es
        call regs
        mov [geo],cx
        mov [geo+2],dx
        OP "13 15"
        mov dx,0x80
        mov ax,0x15FF
        int 0x13
        call regs
        OP "13 41"
        mov dx,0x80
        mov bx,0x55AA
        mov ah,0x41
        mov cx,0
        int 0x13
        call regs
        OP "13 48"
        mov di,buf
        mov cx,20
        mov ax,0xEEEE
        rep stosw
        mov word [buf],26
        mov si,buf
        mov dx,0x80
        mov ax,0x4800
        int 0x13
        jnc .c48
        SAY "C "
.c48:   call hex4
        call sp_
        mov cx,28
        call bytes
        OP "13 02 one sector"
        mov ax,0x0201
        mov bx,buf
        mov cx,1
        mov dx,0x80
        int 0x13
        call regs
        mov si,buf
        mov cx,512
        call csum
        OP "13 02 20 sectors over a track end"
        mov ax,0x0214
        mov bx,buf
        mov cx,0x003A
        mov dx,0x0080
        int 0x13
        call regs
        mov si,buf
        mov cx,20*512
        call csum
        OP "13 42 the same by number"
        mov si,pkt
        mov dx,0x80
        mov ah,0x42
        int 0x13
        call regs
        mov si,buf
        mov cx,20*512
        call csum
        OP "13 02 bad sector 0"
        mov ax,0x0201
        mov bx,buf
        mov cx,0x0000
        mov dx,0x80
        int 0x13
        call regs
        OP "13 01"
        mov dx,0x80
        mov ax,0x0100
        int 0x13
        call regs
        OP "13 42 past the end"
        mov dword [pkt2+8],0x7FFFFFF0
        mov si,pkt2
        mov dx,0x80
        mov ah,0x42
        int 0x13
        call regs
        OP "13 unknown function"
        mov dx,0x80
        mov ax,0x2000
        int 0x13
        call regs
        OP "13 drive 81"
        mov dx,0x81
        mov ax,0x0201
        mov cx,1
        mov bx,buf
        int 0x13
        call regs
        OP "13 03 write and read back"
        mov di,buf
        mov cx,0x0C00/2
        mov ax,0x1234
.w:     stosw
        imul ax,ax,0x6255
        add ax,0x3619
        loop .w
        mov si,buf
        mov cx,0xA00
        call csum
        mov ax,0x0305                           ; five sectors at the end of the first track
        mov bx,buf
        mov cx,0x003C
        mov dx,0x0180
        int 0x13
        call regs
        mov di,buf
        mov cx,0x0C00/2
        xor ax,ax
        rep stosw
        mov ax,0x0205
        mov bx,buf
        mov cx,0x003C
        mov dx,0x0180
        int 0x13
        call regs
        mov si,buf
        mov cx,0xA00
        call csum
        mov ax,0x0301                           ; one sector, from an odd address, over a 64 KB edge
        push 0x3000
        pop es
        mov bx,0xFF01
        mov cx,0x0005
        mov dx,0x0180
        push es
        push ds
        pop es
        pop ds
        push es
        push ds
        pop es
        mov word [0xFF01],0xBEEF
        mov byte [0xFFFF],0x77
        push ds
        push 0x4000
        pop ds
        mov byte [0x0000],0x88
        mov byte [0x0100],0x99
        pop ds
        int 0x13
        pop ds
        push ds
        pop es
        call regs
        mov ax,0x0201
        mov bx,buf
        mov cx,0x0005
        mov dx,0x0180
        int 0x13
        mov ax,[buf]
        call hex4
        mov ax,[buf+0xFE]
        call hex4
        mov al,[buf+0x1FF]
        call hex2
        OP "15 87 block move"
        mov si,gd
        mov dword [gd+0x12],0x93000000+0x8000
        mov dword [gd+0x1A],0x93000000+0x150000
        mov cx,0x1000
        mov ah,0x87
        int 0x15
        call regs
        mov dword [gd+0x12],0x93000000+0x150000
        mov dword [gd+0x1A],0x93000000+buf
        mov cx,0x1000
        mov ah,0x87
        int 0x15
        call regs
        mov si,buf                              ; the code of this test, from A000h on, does not change
        mov di,0x8000
        mov cx,0x0C00
        add si,0x1400
        add di,0x1400
        repe cmpsb
        je .same
        SAY " DIFFERENT"
.same:  SAY " copied"
        OP "15 88"
        mov ah,0x88
        clc
        int 0x15
        call regs
        OP "15 E801"
        mov ax,0xE801
        xor bx,bx
        xor cx,cx
        xor dx,dx
        int 0x15
        call regs
        OP "15 E820"
        xor ebx,ebx
.e8:    mov di,buf
        mov eax,0xE820
        mov edx,0x534D4150
        mov ecx,20
        int 0x15
        jc .e8e
        push ebx
        mov si,buf
        mov eax,[si]
        call hex8
        call sp_
        mov eax,[si+8]
        call hex8
        call sp_
        mov al,[si+16]
        call hex2
        call sp_
        pop ebx
        or ebx,ebx
        jnz .e8
.e8e:   OP "15 24"
        mov ax,0x2403
        int 0x15
        call regs
        mov ax,0x2400
        int 0x15
        mov ax,0x2402
        mov bx,0
        int 0x15
        call regs
        call wrap
        mov ax,0x2401
        int 0x15
        mov ax,0x2402
        int 0x15
        call regs
        call wrap
        mov ax,0x2400
        int 0x15
        call wrap
        OP "15 C0"
        mov ah,0xC0
        int 0x15
        push es
        push ds
        pop es
        jc .nc0
        pop ds
        mov si,bx
        mov cx,10
        call bytes
        push 0
        pop ds
        jmp .c0x
.nc0:   pop es
        SAY "none"
        push 0
        pop es
.c0x:   OP "15 unknown 53 84 C1 C2"
        mov ax,0x5300
        xor bx,bx
        int 0x15
        call cfah
        mov ax,0x8400
        mov dx,1
        int 0x15
        call cfah
        mov ah,0xC1
        int 0x15
        push ds
        pop es
        call cfah
        mov ax,0xC205
        mov bh,3
        int 0x15
        call cfah
        mov ax,0x9000
        int 0x15
        call cfah
        OP "14 no port 3, 17 no port 3"
        mov ax,0x0300
        mov dx,2
        int 0x14
        call hex4
        mov ax,0x0200
        mov dx,2
        int 0x17
        call sp_
        call hex4
        OP "16 01 empty"
        mov ax,0x0100
        int 0x16
        jz .z
        SAY "not "
.z:     SAY "zero"
        OP "16 05 and back"
        mov cx,0x1E61
        mov ah,5
        int 0x16
        call hex2
        mov cx,0x48E0
        mov ah,5
        int 0x16
        mov cx,0xE00D
        mov ah,5
        int 0x16
        mov cx,0x8500
        mov ah,5
        int 0x16
        mov cx,0x4CF0
        mov ah,5
        int 0x16
        mov cx,0x2C7A
        mov ah,5
        int 0x16
        mov cx,5
.k0:    push cx
        mov ah,1
        int 0x16
        jz .k1
        mov ah,0
        int 0x16
        call sp_
        call hex4
.k1:    pop cx
        loop .k0
        mov cx,0x48E0
        mov ah,5
        int 0x16
        mov cx,0xE00D
        mov ah,5
        int 0x16
        mov cx,0x8500
        mov ah,5
        int 0x16
        mov cx,0x4CF0
        mov ah,5
        int 0x16
        mov cx,4
.k2:    push cx
        mov ah,0x11
        int 0x16
        jz .k3
        mov ah,0x10
        int 0x16
        call sp_
        call hex4
.k3:    pop cx
        loop .k2
        OP "16 fill"
        xor si,si
.kf:    mov cx,0x1E61
        mov ah,5
        int 0x16
        or al,al
        jnz .kfe
        inc si
        cmp si,40
        jb .kf
.kfe:   mov ax,si
        call hex4
        OP "vectors 1D 1E 41, model"
        push ds
        lds si,[0x1D*4]
        mov cx,64
        call bytes
        push 0
        pop ds
        lds si,[0x1E*4]
        mov cx,11
        call bytes
        push 0
        pop ds
        lds si,[0x41*4]
        mov cx,16
        call bytes
        push 0xF000
        pop ds
        mov al,[0xFFFE]
        call hex2
        mov si,0xFA6E
        mov cx,1024
        call csum
        pop ds
        OP "ports 21"
        in al,0x21
        call hex2
        call crlf
        jmp quit
cfah:   setc al
        call sp_
        xchg al,ah
        call hex2
        mov al,ah
        jmp hex1
wrap:   ; is address 100000h the same as 0?
        push ds
        push es
        push 0xFFFF
        pop es
        cli
        mov ax,[0x500]
        push ax
        mov word [0x500],0x1111
        mov bx,[es:0x510]
        mov word [es:0x510],0x2222
        mov cx,[0x500]
        mov [es:0x510],bx
        pop ax
        mov [0x500],ax
        sti
        pop es
        pop ds
        cmp cx,0x2222
        je .w
        SAY " separate"
        ret
.w:     SAY " wrapped"
        ret

time:   OP "ticks a second against the refresh bit"
        mov si,1
        call tick
        xor ecx,ecx
        mov ebx,[0x46C]
        add ebx,4
.t:     in al,0x61
        and al,0x10
        cmp al,ah
        je .s
        mov ah,al
        inc ecx
.s:     cmp [0x46C],ebx
        jb .t
        mov eax,ecx                             ; 4 ticks = 219.7 ms = 14563 toggles of 15.086 us
        call hex8
        OP "15 86 for 100 ms, in ticks of the timer chip"
        call tick
        call pit
        mov bx,ax
        mov esi,[0x46C]
        mov cx,1
        mov dx,0x86A0
        mov ah,0x86
        int 0x15
        call pit
        sub bx,ax                               ; the chip counts down
        movzx eax,bx
        mov ecx,[0x46C]
        sub ecx,esi
        call sp_
        push eax
        mov ax,cx
        call hex4
        pop eax
        call sp_
        call hex4
        OP "1A 05 04 03 02"
        mov cx,0x1999
        mov dx,0x1231
        mov ah,5
        int 0x1A
        mov cx,0x2359
        mov dx,0x5800
        mov ah,3
        int 0x1A
        mov ah,2
        int 0x1A
        mov ax,0
        mov bx,0
        call regs
        mov ah,4
        int 0x1A
        mov ax,0
        call regs
        mov cx,60                               ; over midnight, 3.3 seconds
.mn:    call tick
        loop .mn
        mov ah,2
        int 0x1A
        mov ax,0
        call regs
        mov ah,4
        int 0x1A
        mov ax,0
        call regs
        mov ah,0
        int 0x1A
        mov dl,0
        mov dh,0
        call regs
        mov ah,0
        int 0x1A
        call sp_
        call hex2
        OP "days that follow"
        mov si,days
.d:     lodsw
        or ax,ax
        jz .de
        mov cx,ax
        lodsw
        mov dx,ax
        push si
        mov ah,5
        int 0x1A
        mov cx,0x0018                           ; two ticks before midnight
        mov dx,0x00AE
        mov ah,1
        int 0x1A
        call tick
        call tick
        call tick
        mov ah,4
        int 0x1A
        call sp_
        mov ax,cx
        call hex4
        mov ax,dx
        call hex4
        pop si
        jmp .d
.de:    OP "1A 02 at noon"
        mov cx,0x1234
        mov dx,0x5600
        mov ah,3
        int 0x1A
        mov ah,2
        int 0x1A
        mov ax,0
        call regs
        call crlf
        jmp quit
tick:   push eax
        mov eax,[0x46C]
.w:     cmp eax,[0x46C]
        je .w
        pop eax
        ret
pit:    cli
        mov al,0
        out 0x43,al
        in al,0x40
        mov ah,al
        in al,0x40
        xchg al,ah
        sti
        ret
days:   dw 0x2026,0x1222, 0x2028,0x0228, 0x2028,0x0229, 0x2027,0x0228, 0x2100,0x0430, 0x2099,0x1231, 0
geo:    dd 0
pkt:    dw 16,20,buf,0
        dd 57,0
pkt2:   dw 16,1,buf,0
        dd 0,0
        align 16
gd:     times 2 dq 0
        dw 0xFFFF
        db 0,0,0,0x93
        dw 0
        dw 0xFFFF
        db 0,0,0,0x93
        dw 0
        times 2 dq 0
        times 56*512+0x400-($-$$) db 0
buf     equ 0x1000
