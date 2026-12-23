; bios.asm: the system BIOS of the t386 DOS machine, F000:0000-FFFF. 386 real-mode code.
; Built with -DPC it runs on an ordinary PC emulator instead (ATA disk, CMOS memory size): that build is for tests only.
        cpu 386
%macro TR 1                                     ; -DTRACE (only for counting in an emulator): FEh, interrupt, AH, AL to port E9h
%ifdef TRACE
        push ax
        push ax
        mov al,0xFE
        out 0xE9,al
        mov al,%1
        out 0xE9,al
        mov al,ah
        out 0xE9,al
        pop ax
        out 0xE9,al
        pop ax
%endif
%endmacro
        bits 16
        org 0
%ifndef PC
TOPMEM  equ 0x7C0000                            ; the last 256 KB of the 8 MB are the video memory
%endif
HEADS   equ 255                                 ; one geometry for every card, so an image fits cards of any size
SPT     equ 63
; the caller's registers after ENTRY
%define rES  word [bp+0]
%define rDS  word [bp+2]
%define rDI  word [bp+4]
%define rSI  word [bp+8]
%define rEBX dword [bp+20]
%define rBX  word [bp+20]
%define rBL  byte [bp+20]
%define rBH  byte [bp+21]
%define rDX  word [bp+24]
%define rDL  byte [bp+24]
%define rDH  byte [bp+25]
%define rECX dword [bp+28]
%define rCX  word [bp+28]
%define rCL  byte [bp+28]
%define rCH  byte [bp+29]
%define rEAX dword [bp+32]
%define rAX  word [bp+32]
%define rAL  byte [bp+32]
%define rAH  byte [bp+33]
%define rFL  byte [bp+40]
%macro  ENTRY 0                                 ; DS = 40h, SS:BP = the caller's registers; the live ones are still the caller's
        cld
        pushad
        push ds
        push es
        mov bp,sp
        push 0x40
        pop ds
%endmacro
%macro  LEAVE_ 0
        pop es
        pop ds
        popad
        iret
%endmacro
; data area, segment 40h
B_COM   equ 0x00
B_EQ    equ 0x10
B_MEM   equ 0x13
B_SH    equ 0x17                                ; shift states
B_SH2   equ 0x18
B_ALTN  equ 0x19
B_HEAD  equ 0x1A
B_TAIL  equ 0x1C
B_KBUF  equ 0x1E
B_MOT   equ 0x40
B_TICK  equ 0x6C
B_MID   equ 0x70
B_BRK   equ 0x71
B_WARM  equ 0x72
B_HDST  equ 0x74
B_HDN   equ 0x75
B_KBS   equ 0x80
B_KBE   equ 0x82
B_KB3   equ 0x96
B_KB4   equ 0x97
; ours, in the part of the data area that nobody else uses
X_TYPE  equ 0xC0                                ; disk: 0 none, 1 byte addresses, 2 block addresses
X_PIC2  equ 0xC1
X_HS    equ 0xC2                                ; card in high-speed mode
X_SECS  equ 0xC4                                ; dword: sectors
X_CYL   equ 0xC8                                ; word: cylinders
X_DAYS  equ 0xCA                                ; days that passed since the date below was set
X_DATE  equ 0xCC                                ; BCD century, year, month, day
X_HDT   equ 0xD8                                ; 16 bytes: the fixed disk parameter table

rom:
%include "sd.inc"

; ================================================================ power-on
post:   cli
        cld
        xor ax,ax
        mov ss,ax
        mov sp,0x7C00
        mov ds,ax
        mov es,ax
        mov al,0x10
        out 0x80,al
%ifndef PC
        mov al,1
        out 0xEC,al                             ; C0000-CFFFF and F0000-FFFFF are ROM from here on
%endif
        ; ---- vectors: 0-1Fh and 40-77h have handlers, the others up to 5Fh a bare IRET, 60h up nothing
        xor di,di
        mov cx,0x78
        mov ax,iret_
        mov bx,cs
.v:     stosw
        xchg ax,bx
        stosw
        xchg ax,bx
        loop .v
        mov cx,0x100-0x78
        xor eax,eax
        rep stosd
        mov si,vecs
.v1:    cs lodsw                                ; pairs: vector number, offset
        cmp ax,-1
        je .v2
        mov di,ax
        shl di,2
        cs movsw
        jmp .v1
.v2:    xor ax,ax                               ; data area
        mov di,0x400
        mov cx,0x80
        rep stosw
        push 0x40
        pop ds
        mov word [B_EQ],0x0020                  ; 80 x 25 colour, no floppy, no coprocessor, no ports
        mov word [B_MEM],640
        mov ax,B_KBUF
        mov [B_HEAD],ax
        mov [B_TAIL],ax
        mov [B_KBS],ax
        mov word [B_KBE],B_KBUF+32
        mov byte [B_KB3],0x10                   ; 101-key keyboard
        mov dword [X_DATE],DATE_BCD
        ; ---- interrupt controller(s)
        mov al,0x11
        out 0x20,al
        out 0xA0,al
        mov al,0x08
        out 0x21,al
        mov al,0x70
        out 0xA1,al
        mov al,4
        out 0x21,al
        mov al,2
        out 0xA1,al
        mov al,1
        out 0x21,al
        out 0xA1,al
        mov al,0x5A                             ; is there a second one?
        out 0xA1,al
        in al,0xA1
        cmp al,0x5A
        sete [X_PIC2]
        mov al,0xFF
        out 0xA1,al
        mov al,0xB8                             ; timer, keyboard, cascade and (as on an AT) line 6
        out 0x21,al
        ; ---- timer: channel 0 at 18.2 Hz, channel 2 ready for the speaker
        mov al,0x36
        out 0x43,al
        mov al,0
        out 0x40,al
        out 0x40,al
        in al,0x61
        and al,0xFC
        out 0x61,al
        ; ---- keyboard controller: interrupt on, translation on, A20 left to port 92h
        mov cx,16
.k:     in al,0x60
        loop .k
        mov al,0xAA
        call kbc
        call kbget
        mov al,0x60
        call kbc
        mov al,0x45
        out 0x60,al
        mov al,0xD1
        call kbc
        mov al,0xDD
        out 0x60,al
        call kbw
        mov al,0xAE
        call kbc
        mov al,0
        out 0x92,al
        mov al,0x11
        out 0x80,al
        ; ---- serial port, when the machine was built with one
        mov dx,0x3FF
        mov al,0x5A
        out dx,al
        in al,dx
        cmp al,0x5A
        jne .noser
        mov word [B_COM],0x3F8
        or word [B_EQ],0x0200
        mov ax,0x00E3
        xor dx,dx
        int 0x14
.noser: ; ---- video BIOS
        push 0xC000
        pop es
        cmp word [es:0],0xAA55
        jne .novid
        call 0xC000:0x0003
.novid: cld
        mov al,0x12
        out 0x80,al
        mov si,s_ban
        call puts
        ; ---- extended memory
        call memsize                            ; EAX = KB above 1 MB that answered
        push eax
        mov si,s_mem
        call puts
        mov eax,640
        call dec32
        mov al,'+'
        call putc
        pop eax
        call dec32
        mov si,s_kb
        call puts
        mov al,0x13
        out 0x80,al
        sti
        ; ---- disk
        call disk_init
        call disk_say
        mov al,0x14
        out 0x80,al
        int 0x19

kbw:    push cx                                 ; wait until the controller takes a byte
        xor cx,cx
.w:     in al,0x64
        test al,2
        jz .r
        loop .w
.r:     pop cx
        ret
kbc:    push ax
        call kbw
        pop ax
        out 0x64,al
        jmp kbw
kbget:  xor cx,cx
.w:     in al,0x64
        test al,1
        jnz .r
        loop .w
.r:     in al,0x60
        ret

s_ban:  db "m386 DOS machine BIOS 1.0",13,10,13,10,0
s_mem:  db "Memory  ",0
s_kb:   db " KB",13,10,0
s_dsk:  db "Disk C  ",0
s_mb:   db " MB SD card",0
s_hc:   db ", block addresses",0
s_hs:   db ", high speed",0
s_nod:  db "no card",0
s_nob:  db 13,10,"No system on the card. Put in a card with DOS and press a key.",13,10,0
s_crlf: db 13,10,0

putc:   pusha
        mov ah,0x0E
        mov bx,7
        int 0x10
        popa
        ret
puts:   ; CS:SI
        cs lodsb
        or al,al
        jz .r
        call putc
        jmp puts
.r:     ret
dec32:  ; EAX in decimal
        pushad
        mov ebx,10
        xor cx,cx
.a:     xor edx,edx
        div ebx
        push dx
        inc cx
        or eax,eax
        jnz .a
.b:     pop ax
        add al,'0'
        call putc
        loop .b
        popad
        ret

; ---- memory. Every 64 KB one dword above 1 MB is written, then all are read back
memsize:
%ifdef PC
        mov al,0x18
        out 0x70,al
        in al,0x71
        mov ah,al
        mov al,0x17
        out 0x70,al
        in al,0x71
        movzx eax,ax
        ret
%else
        cli
        in al,0x92
        and al,0xFE                             ; bit 0 would reset the machine
        push ax
        or al,2
        out 0x92,al
        push ds
        push es
        call pm_on
        mov edi,0x100000
.w:     mov [edi],edi
        mov eax,edi
        not eax
        mov [edi+4],eax
        add edi,0x10000
        cmp edi,TOPMEM
        jb .w
        mov edi,0x100000
.r:     cmp [edi],edi
        jne .x
        mov eax,edi
        not eax
        cmp [edi+4],eax
        jne .x
        add edi,0x10000
        cmp edi,TOPMEM
        jb .r
.x:     sub edi,0x100000
        shr edi,10
        call pm_off
        pop es
        pop ds
        pop ax
        out 0x92,al
        mov [X_XMEM],di
        movzx eax,di
        ret
%endif
X_XMEM  equ 0xD2                                ; word: KB above 1 MB
        align 2
vecs:   dw 0x05,int05, 0x08,int08, 0x09,int09, 0x0A,int0x, 0x0B,int0x, 0x0C,int0x, 0x0D,int0x, 0x0E,int0x, 0x0F,int0x
        dw 0x11,int11, 0x12,int12, 0x13,int13, 0x14,int14, 0x15,int15, 0x16,int16, 0x17,int17, 0x18,int18, 0x19,int19, 0x1A,int1a
        dw 0x1D,crtab, 0x1E,dpt, 0x40,int13, 0x41,hdtab, 0x46,hdtab
        dw 0x70,int7x, 0x71,int7x, 0x72,int7x, 0x73,int7x, 0x74,int7x, 0x75,int7x, 0x76,int7x, 0x77,int7x, -1
        align 8
gdt:    dq 0
        dw 0xFFFF,0,0x9300,0x00CF               ; 08 flat data
        dw 0xFFFF,0,0x9300,0                    ; 10 64 KB data, as in real mode
        dw 0xFFFF,0,0x9B0F,0                    ; 18 this segment
gdt_e:
gdtr:   dw gdt_e-gdt-1
        dd 0xF0000+gdt
pm_on:  ; interrupts off. DS and ES become flat, SS stays. EAX destroyed
        o32 lgdt [cs:gdtr]
        mov eax,cr0
        or al,1
        mov cr0,eax
        jmp 0x18:.p
.p:     mov ax,8
        mov ds,ax
        mov es,ax
        ret
pm_off: mov ax,0x10
        mov ds,ax
        mov es,ax
        mov eax,cr0
        and al,0xFE
        mov cr0,eax
        jmp 0xF000:.r
.r:     ret

; ================================================================ 18, 19: start the system
int18:  sti
        push 0x40
        pop ds
        mov si,s_nob
        call puts
        mov ah,0
        int 0x16
        call disk_init
int19:  cli
        cld
        xor ax,ax
        mov ss,ax
        mov sp,0x7C00
        mov es,ax
        sti
        mov ax,0x0201
        mov bx,0x7C00
        mov cx,1
        mov dx,0x80
        int 0x13
        jc int18
        cmp word [es:0x7DFE],0xAA55
        jne int18
        mov al,0x15
        out 0x80,al
        xor ax,ax
        mov ds,ax
        mov dx,0x80
        jmp 0:0x7C00

; ================================================================ 08: timer
int08:  push ds
        push ax
        push dx
        push 0x40
        pop ds
        inc dword [B_TICK]
        cmp dword [B_TICK],0x1800B0
        jb .n
        mov dword [B_TICK],0
        mov byte [B_MID],1
        inc word [X_DAYS]
.n:     cmp byte [B_MOT],0
        je .m
        dec byte [B_MOT]
.m:     int 0x1C
        cli
        mov al,0x20
        out 0x20,al
        pop dx
        pop ax
        pop ds
        iret
; unexpected hardware interrupts: acknowledge and mask the line
int0x:  push ax
        push ds
        push 0x40
        pop ds
        mov al,0x0B
        out 0x20,al
        in al,0x20
        or al,al
        jz .r                                   ; a software INT
        mov ah,al
        in al,0x21
        and ah,0xFB                             ; never the cascade
        or al,ah
        out 0x21,al
        mov al,0x20
        out 0x20,al
.r:     pop ds
        pop ax
        iret
int7x:  push ax                                 ; second controller
        mov al,0x20
        out 0xA0,al
        out 0x20,al
        pop ax
iret_:  iret

; ================================================================ 11, 12, 14, 17, 05
int11:  TR 0x11
        push ds
        push 0x40
        pop ds
        mov ax,[B_EQ]
        pop ds
        iret
int12:  TR 0x12
        push ds
        push 0x40
        pop ds
        mov ax,[B_MEM]
        pop ds
        iret
int05:  push ds                                 ; no printer: print screen is "done"
        push 0x50
        pop ds
        mov byte [0],0
        pop ds
        iret
int17:  TR 0x17
        mov ah,1                                ; time-out: there is no printer port
        iret
int14:  TR 0x14
        sti
        ENTRY
        mov dx,[B_COM]
        cmp rDX,0
        jne .no
        or dx,dx
        jz .no
        cmp ah,1
        jb .ini
        je .tx
        cmp ah,3
        je .st
        ja .no
        call .wait1                             ; 02 receive
        jc .to
        mov dx,[B_COM]
        in al,dx
        mov rAL,al
        mov rAH,ah
        jmp .r
.wait1: ; DR within a second or so -> AH = errors
        add dx,5
        mov cx,33000
.w0:    in al,0x61
        and al,0x10
        cmp al,bl
        je .w1
        mov bl,al
        dec cx
        jz .wt
.w1:    in al,dx
        test al,1
        jz .w0
        mov ah,al
        and ah,0x1E
        clc
        ret
.wt:    stc
        ret
.tx:    mov cl,al
        add dx,5
        mov bx,60000
.t0:    in al,dx
        test al,0x20
        jnz .t1
        dec bx
        jnz .t0
.to:    or rAH,0x80
        jmp .r
.t1:    mov al,cl
        sub dx,5
        out dx,al
        mov dx,[B_COM]
        add dx,5
        in al,dx
        and al,0x7F
        mov rAH,al
        jmp .r
.ini:   mov cl,al
        movzx bx,al
        shr bx,5
        add bx,bx
        add dx,3
        mov al,0x80
        out dx,al
        sub dx,3
        mov ax,[cs:bx+.baud]
        out dx,al
        inc dx
        mov al,ah
        out dx,al
        add dx,2
        mov al,cl
        and al,0x1F
        out dx,al
        sub dx,2
        mov al,0
        out dx,al
        add dx,3
        mov al,3
        out dx,al
        mov dx,[B_COM]
.st:    add dx,5
        in al,dx
        mov rAH,al
        inc dx
        in al,dx
        mov rAL,al
.r:     LEAVE_
.no:    or rAH,0x80
        jmp .r
.baud:  dw 1047,768,384,192,96,48,24,12

; ================================================================ 1A: time and date. The clock has no battery: it starts at 0:00 on the build date
int1a:  TR 0x1A
        sti
        ENTRY
        cmp ah,5
        ja .bad
        movzx si,ah
        add si,si
        jmp [cs:si+.t]
.t:     dw .f0,.f1,.f2,.f3,.f4,.f5
.bad:   or rFL,1
        LEAVE_
.f0:    cli
        mov ax,[B_TICK]
        mov rDX,ax
        mov ax,[B_TICK+2]
        mov rCX,ax
        mov al,[B_MID]
        mov byte [B_MID],0
        mov rAL,al
        jmp .ok
.f1:    cli
        mov [B_TICK],dx
        mov [B_TICK+2],cx
        mov byte [B_MID],0
.ok:    and rFL,0xFE
        LEAVE_
.f2:    mov eax,[B_TICK]                        ; seconds = ticks * 65536 / 1193182
        mov edx,65536
        mul edx
        mov ebx,1193182
        div ebx
        xor edx,edx
        mov ebx,3600
        div ebx
        call bcd
        mov rCH,al
        mov ax,dx
        mov bl,60
        div bl
        push ax
        call bcd
        mov rCL,al
        pop ax
        mov al,ah
        call bcd
        mov rDH,al
        mov rDL,0
        jmp .ok
.f3:    mov al,dh                               ; CH hours, CL minutes, DH seconds
        call unbcd
        movzx ebx,al
        mov al,cl
        call unbcd
        movzx eax,al
        imul eax,eax,60
        add ebx,eax
        mov al,ch
        call unbcd
        movzx eax,al
        imul eax,eax,3600
        add eax,ebx
        cmp eax,86400
        jae .bad
        mov edx,1193182
        mul edx
        shrd eax,edx,16
        inc eax
        mov [B_TICK],eax
        jmp .ok
.f4:    cli
        call newday
        mov ax,[X_DATE]
        mov rCH,al
        mov rCL,ah
        mov ax,[X_DATE+2]
        mov rDH,al
        mov rDL,ah
        jmp .ok
.f5:    mov [X_DATE],ch
        mov [X_DATE+1],cl
        mov [X_DATE+2],dh
        mov [X_DATE+3],dl
        mov word [X_DAYS],0
        jmp .ok
bcd:    aam                                     ; AL 0-99 -> BCD
        shl ah,4
        or al,ah
        ret
unbcd:  mov ah,al
        shr ah,4
        and al,15
        aad
        mov ah,0
        ret
newday: ; carry the days that passed into the date
        cmp word [X_DAYS],0
        je .r
        dec word [X_DAYS]
        mov al,[X_DATE+2]
        call unbcd
        mov bx,ax
        mov cl,[cs:bx+.len-1]
        cmp bl,2
        jne .d
        mov al,[X_DATE+1]
        call unbcd
        test al,3
        jnz .d
        inc cx
.d:     mov al,[X_DATE+3]
        call unbcd
        inc ax
        cmp al,cl
        jbe .sd
        mov al,1
        inc bx
.sd:    call bcd
        mov [X_DATE+3],al
        cmp bl,12
        jbe .sm
        mov bl,1
        mov al,[X_DATE+1]
        call unbcd
        inc ax
        cmp al,100
        jb .sy
        mov al,[X_DATE]
        add al,1
        daa
        mov [X_DATE],al
        mov al,0
.sy:    call bcd
        mov [X_DATE+1],al
.sm:    mov al,bl
        call bcd
        mov [X_DATE+2],al
        jmp newday
.r:     ret
.len:   db 31,28,31,30,31,30,31,31,30,31,30,31

; ================================================================ 15: system services
int15:  TR 0x15
        cmp ah,0x4F                             ; keyboard intercept: the key goes on as it is
        je .key
        ENTRY
        cmp ax,0x2400
        jb .low
        cmp ax,0x2403
        jbe .a20
.low:   cmp ah,0x86
        je .wait
        cmp ah,0x87
        je .move
        cmp ah,0x88
        je .ext
        cmp ah,0xC0
        je .conf
        cmp ax,0xE801
        je .e801
        cmp ax,0xE820
        je .e820
        cmp ah,0x80
        jb .no
        cmp ah,0x82
        jbe .fine
        cmp ah,0x85
        je .fine
        cmp ah,0x90
        je .fine
        cmp ah,0x91
        je .fine
.no:    mov rAH,0x86
.bad:   or rFL,1
        LEAVE_
.fine:  mov rAH,0
.ok:    and rFL,0xFE
        LEAVE_
.key:   push bp
        mov bp,sp
        or byte [bp+6],1
        pop bp
        iret
.a20:   mov ah,al
        cmp al,1
        ja .a2
        call a20set
        jmp .fine
.a2:    cmp al,3
        je .a3
        in al,0x92
        shr al,1
        and al,1
        mov rAL,al
        jmp .fine
.a3:    mov rBX,3                               ; both the keyboard controller and port 92h do it
        jmp .fine
.wait:  sti                                     ; 86: CX:DX microseconds, counted by the refresh bit (15.086 us)
        mov ax,cx
        shl eax,16
        mov ax,dx
        mov edx,1112126                         ; 2^24 / 15.0857
        mul edx
        shrd eax,edx,24
        mov ecx,eax
        jecxz .fine
        in al,0x61
        and al,0x10
        mov ah,al
.w:     in al,0x61
        and al,0x10
        cmp al,ah
        je .w
        mov ah,al
        dec ecx
        jnz .w
        jmp .fine
.ext:   call xmem
        mov rAX,ax
        jmp .ok
.e801:  call xmem
        mov rAX,ax                              ; all of it is below 16 MB
        mov rCX,ax
        mov rBX,0
        mov rDX,0
        jmp .ok
.conf:  mov rBX,conf
        mov rES,cs
        cmp byte [X_PIC2],0
        je .fine
        mov rBX,conf2
        jmp .fine
.e820:  cmp edx,0x534D4150
        jne .no
        cmp ecx,20
        jb .no
        cmp ebx,3
        ja .no
        imul si,bx,20
        add si,.map
        mov cx,5
        cs rep movsd
        cmp bx,3
        jne .e1
        call xmem                               ; the last entry is as long as the memory
        movzx eax,ax
        shl eax,10
        mov [es:di-12],eax
        mov ebx,-1
.e1:    inc ebx
        mov rEBX,ebx
        mov rEAX,0x534D4150
        mov rECX,20
        jmp .ok
        align 4
.map:   dd 0,0,0xA0000,0,1, 0xC0000,0,0x10000,0,2, 0xF0000,0,0x10000,0,2, 0x100000,0,0,0,1
.move:  ; 87: CX words, ES:SI = descriptor table; entries 2 and 3 hold the addresses
        cli
        in al,0x92
        and al,0xFE                             ; bit 0 would reset the machine
        push ax
        or al,2
        out 0x92,al
        mov ebx,[es:si+0x12]
        mov edi,[es:si+0x1A]
        and ebx,0xFFFFFF
        and edi,0xFFFFFF
        mov al,[es:si+0x17]
        shl eax,24
        or ebx,eax
        mov al,[es:si+0x1F]
        shl eax,24
        or edi,eax
        mov esi,ebx
        movzx ecx,cx
        call pm_on
        shr ecx,1
        a32 rep movsd
        adc ecx,ecx
        a32 rep movsw
        call pm_off
        pop ax
        out 0x92,al
        jmp .fine
a20set: ; AL 0 off, 1 on
        push ax
        cmp al,0
        jne .p
        cli                                     ; the keyboard controller may hold it open as well
        mov al,0xD1
        call kbc
        mov al,0xDD
        out 0x60,al
        call kbw
.p:     pop ax
        add al,al
        mov ah,al
        in al,0x92
        and al,0xFC
        or al,ah
        out 0x92,al
        ret
xmem:
%ifdef PC
        call memsize
%else
        mov ax,[X_XMEM]
%endif
        ret
        align 2
conf:   dw 8                                    ; one 8259, no clock chip, INT 15h/4Fh is called
        db 0xFC,1,0, 0x10,0,0,0,0
conf2:  dw 8
        db 0xFC,1,0, 0x50,0,0,0,0

%include "kbd.inc"
%include "disk.inc"

; ================================================================ places that old programs know
        times 0xE05B-($-$$) db 0
        jmp near post
        times 0xE2C3-($-$$) db 0
        jmp near int0x
        times 0xE3FE-($-$$) db 0
        jmp near int13
        times 0xE401-($-$$) db 0
hdtab:  times 16 db 0
        times 0xE6F2-($-$$) db 0
        jmp near int19
        times 0xE739-($-$$) db 0
        jmp near int14
        times 0xE82E-($-$$) db 0
        jmp near int16
        times 0xE987-($-$$) db 0
        jmp near int09
        times 0xEC59-($-$$) db 0
        jmp near int13
        times 0xEFC7-($-$$) db 0
dpt:    db 0xAF,2,0x25,2,18,0x1B,0xFF,0x6C,0xF6,15,8
        times 0xEFD2-($-$$) db 0
        jmp near int17
        times 0xF065-($-$$) db 0
        jmp 0xC000:0x0006                       ; the old INT 10h entry
        times 0xF0A4-($-$$) db 0
crtab:  db 0x38,0x28,0x2D,0x0A,0x1F,6,0x19,0x1C,2,7,6,7,0,0,0,0, 0x71,0x50,0x5A,0x0A,0x1F,6,0x19,0x1C,2,7,6,7,0,0,0,0
        db 0x38,0x28,0x2D,0x0A,0x7F,6,0x64,0x70,2,1,6,7,0,0,0,0, 0x61,0x50,0x52,0x0F,0x19,6,0x19,0x19,2,13,11,12,0,0,0,0
        dw 2048,4096,16384,16384
        db 40,40,80,80,40,40,80,80, 0x2C,0x28,0x2D,0x29,0x2A,0x2E,0x1E,0x29
        times 0xF841-($-$$) db 0
        jmp near int12
        times 0xF84D-($-$$) db 0
        jmp near int11
        times 0xF859-($-$$) db 0
        jmp near int15
        times 0xFA6E-($-$$) db 0
        incbin "font8.bin",0,1024               ; the lower half of the 8 x 8 font
        times 0xFE6E-($-$$) db 0
        jmp near int1a
        times 0xFEA5-($-$$) db 0
        jmp near int08
        times 0xFF53-($-$$) db 0
        iret
        jmp near int05
        times 0xFFF0-($-$$) db 0
        jmp 0xF000:post
        db DATE_US                              ; FFF5
        db 0
        db 0xFC                                 ; FFFE: AT
        db 0                                    ; checksum, set by mkrom.py
