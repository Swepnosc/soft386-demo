; t386 BIOS: 4 KB, 16-bit real mode, serial console, SPI-flash disk.
; Build: nasm -f bin bios.asm -o bios.bin      (exactly 4096 bytes, F000:F000 - F000:FFFF)
; It uses 386 instructions only and no RAM below 0x400 other than the vector table.
        cpu 386
        bits 16
%ifndef DISK_FLASH_OFFSET
%define DISK_FLASH_OFFSET 0x100000      ; the disk image starts 1 MB into the flash (the bitstream is below)
%endif
%ifndef DISK_SECTORS
%define DISK_SECTORS 14336              ; 7 MB
%endif
%ifndef RAM_MB
%define RAM_MB 8
%endif
COM     equ 0x3F8
SPI_D   equ 0xE0                        ; byte: write shifts one byte out, read gives the byte shifted in
SPI_C   equ 0xE1                        ; bit0 = CS# level, bit1 = stream mode
SPI_S   equ 0xE4                        ; dword: next four flash bytes in stream mode
HEADS   equ 16
SPT     equ 63

        org 0xF000
s_ban   db 13,10,"m386 BIOS 0.1",13,10,0
s_mem   db "Memory ",0
s_memk  db " KB OK",13,10,0
s_memf  db "Memory error at ",0
s_fl    db "Flash ID ",0
s_boot  db "Booting from flash disk",13,10,0
s_nob   db "No bootable disk",13,10,0

        align 8
gdt     dq 0
        dw 0xFFFF,0x0000,0x9300,0x00CF  ; 08 flat data
        dw 0xFFFF,0x0000,0x9300,0x0000  ; 10 real-mode compatible data (64 KB, base 0)
        dw 0xFFFF,0x0000,0x9B0F,0x0000  ; 18 16-bit code, base F0000
gdt_end:
gdtr    dw gdt_end-gdt-1
        dd 0xF0000+gdt

        align 4
e820    dd 0x00000000,0, 0x000A0000,0, 1
        dd 0x000F0000,0, 0x00010000,0, 2
        dd 0x00100000,0, (RAM_MB-1)<<20,0, 1
e820_n  equ ($-e820)/20

; vectors 08h-1Ah handled here; all others point at a bare IRET
vecs    dw irq0,irqx,irqx,irqx,irqx,irqx,irqx,irqx      ; 08-0F
        dw i10,i11,i12,i13,i14,i15,i16,iretq            ; 10-17
        dw i18,i19,i1a                                  ; 18-1A
vecs_n  equ ($-vecs)/2

; ------------------------------------------------------------------ power-on
start:  cli
        cld
        mov ax,cs
        mov ds,ax
        xor ax,ax
        mov ss,ax
        mov sp,0x7000
        mov al,0x01
        out 0x80,al
        ; UART: 115200 8N1, no interrupts
        mov dx,COM+3
        mov al,0x80
        out dx,al
        mov dx,COM
        mov al,1
        out dx,al
        inc dx
        mov al,0
        out dx,al
        mov dx,COM+3
        mov al,3
        out dx,al
        mov dx,COM+1
        mov al,0
        out dx,al
        mov dx,COM+4
        mov al,3
        out dx,al
        mov si,s_ban
        call puts
        ; vectors
        xor ax,ax
        mov es,ax
        xor di,di
        mov cx,256
.v0:    mov ax,iretq
        stosw
        mov ax,cs
        stosw
        loop .v0
        mov di,8*4
        mov si,vecs
        mov cx,vecs_n
.v1:    lodsw
        stosw
        inc di
        inc di
        loop .v1
        ; BIOS data area
        mov di,0x400
        mov cx,0x80
        xor ax,ax
        rep stosw
        mov word [es:0x400],COM
        mov word [es:0x410],0x0220      ; one serial port, 80x25
        mov word [es:0x413],640
        mov byte [es:0x449],3
        mov word [es:0x44A],80
        mov byte [es:0x475],1
        mov byte [es:0x484],24
        mov word [es:0x485],16
        ; PIC: IRQ0-7 -> 08h-0Fh, only the timer open. PIT channel 0: 18.2 Hz
        mov al,0x11
        out 0x20,al
        mov al,0x08
        out 0x21,al
        mov al,0x04
        out 0x21,al
        mov al,0x01
        out 0x21,al
        mov al,0xFE
        out 0x21,al
        mov al,0x34
        out 0x43,al
        mov al,0
        out 0x40,al
        out 0x40,al
        ; memory: write a tag every 4 KB from 1 MB to the top, then read them back
        mov si,s_mem
        call puts
        call memtest
        jnc .mok
        push eax
        mov si,s_memf
        call puts
        pop eax
        call hex8
        jmp halt
.mok:   mov eax,RAM_MB*1024
        call dec4
        mov si,s_memk
        call puts
        ; flash: leave power-down, read the JEDEC ID
        mov si,s_fl
        call puts
        mov al,0xAB
        call spi_cmd
        call spi_end
        mov al,0x9F
        call spi_cmd
        mov cx,3
.id:    mov al,0
        out SPI_D,al
        in al,SPI_D
        call hex2
        loop .id
        call spi_end
        call crlf
        sti
        int 0x19
halt:   hlt
        jmp halt

; ------------------------------------------------------------------ console
putc:   push dx
        push ax
        mov dx,COM+5
.w:     in al,dx
        test al,0x20
        jz .w
        pop ax
        mov dx,COM
        out dx,al
        pop dx
        ret
puts:   ; CS:SI
        push ax
.l:     mov al,[cs:si]
        inc si
        or al,al
        jz .e
        call putc
        jmp .l
.e:     pop ax
        ret
crlf:   mov al,13
        call putc
        mov al,10
        jmp putc
hex8:   push eax
        shr eax,16
        call hex4
        pop eax
hex4:   push ax
        mov al,ah
        call hex2
        pop ax
hex2:   push ax
        shr al,4
        call .n
        pop ax
.n:     push ax
        and al,15
        cmp al,10
        jb .d
        add al,7
.d:     add al,'0'
        call putc
        pop ax
        ret
dec4:   ; AX in decimal, no leading zeros
        push ax
        push bx
        push cx
        push dx
        xor cx,cx
        mov bx,10
.a:     xor dx,dx
        div bx
        push dx
        inc cx
        or ax,ax
        jnz .a
.b:     pop ax
        add al,'0'
        call putc
        loop .b
        pop dx
        pop cx
        pop bx
        pop ax
        ret

; ------------------------------------------------------------------ protected-mode helpers
; Enter with interrupts off. DS and ES become flat; SS stays as it is. pm_off puts 64 KB limits back.
pm_on:  o32 lgdt [cs:gdtr]
        mov eax,cr0
        or al,1
        mov cr0,eax
        jmp 0x18:.p
.p:     mov ax,0x08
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
.r:     xor ax,ax
        mov ds,ax
        mov es,ax
        ret
memtest: ; CF=1 and EAX = address on error
        call pm_on
        mov edi,0x100000
.w:     mov [edi],edi
        mov eax,edi
        not eax
        mov [edi+0xFFC],eax
        add edi,0x1000
        cmp edi,RAM_MB<<20
        jb .w
        mov edi,0x100000
.r:     cmp [edi],edi
        jne .bad
        mov eax,edi
        not eax
        cmp [edi+0xFFC],eax
        jne .bad
        add edi,0x1000
        cmp edi,RAM_MB<<20
        jb .r
        call pm_off
        clc
        ret
.bad:   push edi
        call pm_off
        pop eax
        stc
        ret

; ------------------------------------------------------------------ SPI flash
spi_cmd: ; AL = command; chip select stays low
        push ax
        mov al,0
        out SPI_C,al
        pop ax
spi_b:  out SPI_D,al
        ret
spi_end: push ax
        mov al,1
        out SPI_C,al
        pop ax
        ret
; read CX sectors from LBA EAX to ES:BX (any offset; the pointer is normalized)
flash_read:
        pushad
        push es
        shl eax,9
        add eax,DISK_FLASH_OFFSET
        mov edx,eax
        mov al,0x03
        call spi_cmd
        mov eax,edx
        shr eax,16
        call spi_b
        mov al,dh
        call spi_b
        mov al,dl
        call spi_b
        in al,SPI_D                     ; wait for the last address byte
        mov al,2
        out SPI_C,al                    ; stream on, CS# low
        movzx edi,bx
        mov dx,cx
        mov ax,di                       ; ES:BX -> ES+(BX>>4) : BX&15
        shr ax,4
        mov bx,es
        add ax,bx
        mov es,ax
        and di,15
        cld
.s:     mov cx,128
        push di
.d:     in eax,SPI_S
        stosd
        loop .d
        pop di
        mov ax,es
        add ax,32
        mov es,ax
        dec dx
        jnz .s
        call spi_end
        pop es
        popad
        ret

; ------------------------------------------------------------------ interrupt services
; Services return CF through the FLAGS image that the INT pushed.
%macro  RETCF 1                         ; 0 clear, 1 set
        push bp
        mov bp,sp
 %if %1
        or byte [bp+6],1
 %else
        and byte [bp+6],0xFE
 %endif
        pop bp
        iret
%endmacro
irq0:   push ax
        push ds
        xor ax,ax
        mov ds,ax
        inc dword [0x46C]
        cmp dword [0x46C],0x1800B0
        jb .n
        mov dword [0x46C],0
        inc byte [0x470]
.n:     int 0x1C
        mov al,0x20
        out 0x20,al
        pop ds
        pop ax
        iret
irqx:   push ax
        mov al,0x20
        out 0x20,al
        pop ax
iretq:  iret

i11:    push ds
        push 0
        pop ds
        mov ax,[0x410]
        pop ds
        iret
i12:    push ds
        push 0
        pop ds
        mov ax,[0x413]
        pop ds
        iret

i10:    cmp ah,0x0E
        je .tty
        cmp ah,0x0F
        je .gm
        cmp ah,0x03
        je .gc
        cmp ah,0x09
        je .tty
        cmp ah,0x0A
        je .tty
        cmp ah,0x13
        je .str
        iret                            ; everything else: no such display, registers unchanged
.tty:   call putc
        iret
.gm:    mov ax,0x5003
        mov bh,0
        iret
.gc:    mov cx,0x0607
        xor dx,dx
        iret
.str:   push si
        push cx
        push ax
        mov si,bp
        jcxz .se
.sl:    mov al,[es:si]
        inc si
        call putc
        loop .sl
.se:    pop ax
        pop cx
        pop si
        iret

i14:    sti
        push dx
        cmp ah,1
        je .tx
        cmp ah,2
        je .rx
        mov dx,COM+5
        in al,dx
        mov ah,al
        inc dx
        in al,dx
        pop dx
        iret
.tx:    call putc
        mov ah,0x60
        pop dx
        iret
.rx:    mov dx,COM+5
.r:     in al,dx
        test al,1
        jz .r
        mov dx,COM
        in al,dx
        mov ah,0
        pop dx
        iret

; keyboard = serial receiver; one character of look-ahead at 0040:001E, count at 0040:001A
kpoll:  ; ZF=1 when nothing is waiting; DS = 0 on return
        push 0
        pop ds
        cmp byte [0x41A],0
        jne .y
        push dx
        push ax
        mov dx,COM+5
        in al,dx
        test al,1
        jz .z
        mov dx,COM
        in al,dx
        mov ah,0x1C
        cmp al,13
        je .p
        mov ah,0x01
.p:     mov [0x41E],ax
        mov byte [0x41A],1
        or al,1
.z:     pop ax
        pop dx
.y:     ret
i16:    sti
        push ds
        cmp ah,0x05
        jae .ext
        cmp ah,0
        je .get
        cmp ah,1
        je .peek
        cmp ah,2
        jne .out
        mov al,0
.out:   pop ds
        iret
.ext:   cmp ah,0x10
        je .get
        cmp ah,0x11
        je .peek
        pop ds
        iret
.get:   call kpoll
        jz .get
        mov ax,[0x41E]
        mov byte [0x41A],0
        pop ds
        iret
.peek:  call kpoll
        jz .no
        mov ax,[0x41E]
        pop ds
        push bp
        mov bp,sp
        and byte [bp+6],0xBF
        pop bp
        iret
.no:    pop ds
        push bp
        mov bp,sp
        or byte [bp+6],0x40
        pop bp
        iret

i1a:    cmp ah,0
        je .t
        cmp ah,1
        je .s
        RETCF 1                         ; no real-time clock
.t:     push ds
        push 0
        pop ds
        mov dx,[0x46C]
        mov cx,[0x46E]
        mov al,[0x470]
        mov byte [0x470],0
        pop ds
        RETCF 0
.s:     push ds
        push 0
        pop ds
        mov [0x46C],dx
        mov [0x46E],cx
        mov byte [0x470],0
        pop ds
        RETCF 0

i15:    cmp ax,0xE820
        je .e820
        cmp ax,0xE801
        je .e801
        cmp ah,0x88
        je .x88
        cmp ah,0x87
        je .x87
        cmp ah,0x24
        je .a20
        mov ah,0x86                     ; unsupported (also MCA C0h, APM 53h, SpeedStep E9h)
        RETCF 1
.a20:   mov ah,0                        ; A20 is always open
        cmp al,2
        jb .a1
        mov al,1
        mov bx,0
.a1:    RETCF 0
.e801:  mov ax,(RAM_MB-1)*1024
        mov cx,ax
        xor bx,bx
        xor dx,dx
        RETCF 0
.x88:   mov ax,(RAM_MB-1)*1024
        RETCF 0
.e820:  cmp edx,0x534D4150
        jne .ebad
        cmp ebx,e820_n
        jae .ebad
        cmp ecx,20
        jb .ebad
        push ds
        push si
        push di
        push cs
        pop ds
        imul si,bx,20
        add si,e820
        mov cx,5
        cld
        rep movsd
        pop di
        pop si
        pop ds
        inc bx
        cmp bx,e820_n
        jb .em
        xor ebx,ebx
.em:    mov eax,0x534D4150
        mov ecx,20
        RETCF 0
.ebad:  mov ah,0x86
        RETCF 1
.x87:   ; block move: ES:SI -> descriptors, CX = words. Bases come from the caller's table.
        pushad
        push ds
        push es
        cli
        movzx ecx,cx
        mov ebx,[es:si+0x12]
        and ebx,0xFFFFFF
        mov edi,[es:si+0x1A]
        and edi,0xFFFFFF
        push word [es:si+0x1E]          ; bits 31:24 sit in the top byte
        push word [es:si+0x16]
        pop ax
        mov al,0
        shl eax,16
        or ebx,eax
        pop ax
        mov al,0
        shl eax,16
        or edi,eax
        mov esi,ebx
        push ecx
        call pm_on
        pop ecx
        cld
        shr ecx,1
        a32 rep movsd
        adc ecx,ecx
        a32 rep movsw
        call pm_off
        pop es
        pop ds
        popad
        mov ah,0
        RETCF 0

i13:    sti
        cmp dl,0x80
        jne .bad
        cmp ah,0x00
        je .ok
        cmp ah,0x02
        je .rd
        cmp ah,0x04
        je .ok
        cmp ah,0x08
        je .par
        cmp ah,0x15
        je .typ
        cmp ah,0x41
        je .chk
        cmp ah,0x42
        je .ext
        cmp ah,0x48
        je .ep
        cmp ah,0x03
        je .wp
        cmp ah,0x43
        je .wp
.bad:   mov ah,1
        RETCF 1
.wp:    mov ah,3                        ; write protected
        RETCF 1
.ok:    mov ah,0
        RETCF 0
.par:   mov ax,0
        mov bl,0
        mov cx,(((DISK_SECTORS/(HEADS*SPT)-1)&0xFF)<<8)|SPT
        mov dx,((HEADS-1)<<8)|1
        RETCF 0
.typ:   mov ax,0x0300
        mov cx,0
        mov dx,DISK_SECTORS
        RETCF 0
.chk:   cmp bx,0x55AA
        jne .bad
        mov bx,0xAA55
        mov ah,0x01
        mov cx,1
        RETCF 0
.rd:    ; CHS: LBA = (C*HEADS+H)*SPT + S-1
        pushad
        mov bp,cx
        mov si,ax                       ; AL = count
        movzx eax,ch
        mov ah,cl
        shr ah,6
        shl ax,4                        ; *HEADS
        mov cl,dh
        mov ch,0
        add ax,cx
        imul eax,eax,SPT
        and bp,63
        jz .rbad
        movzx ebp,bp
        lea eax,[eax+ebp-1]
        mov cx,si
        mov ch,0
        jcxz .rok
        movzx edx,cx
        add edx,eax
        cmp edx,DISK_SECTORS
        ja .rbad
        call flash_read
.rok:   popad
        mov ah,0
        RETCF 0
.rbad:  popad
        mov ax,0x0400                   ; sector not found
        RETCF 1
.ext:   ; DS:SI -> packet: size, 0, count, offset, segment, LBA (64 bit)
        pushad
        push es
        mov cx,[si+2]
        les bx,[si+4]
        mov eax,[si+8]
        jcxz .xok
        movzx edx,cx
        add edx,eax
        jc .xbad
        cmp edx,DISK_SECTORS
        ja .xbad
        call flash_read
.xok:   pop es
        popad
        mov ah,0
        RETCF 0
.xbad:  pop es
        popad
        mov ax,0x0400
        RETCF 1
.ep:    push eax
        mov word [si],26
        mov word [si+2],2
        mov dword [si+4],DISK_SECTORS/(HEADS*SPT)
        mov dword [si+8],HEADS
        mov dword [si+12],SPT
        mov dword [si+16],DISK_SECTORS
        xor eax,eax
        mov [si+20],eax
        mov word [si+24],512
        pop eax
        mov ah,0
        RETCF 0

i18:    mov si,s_nob
        call puts
        jmp halt
i19:    xor ax,ax
        mov ds,ax
        mov es,ax
        mov ss,ax
        mov sp,0x7000
        sti
        mov si,s_boot
        call puts
        mov ax,0x0201
        mov bx,0x7C00
        mov cx,0x0001
        mov dx,0x0080
        int 0x13
        jc i18
        cmp word [es:0x7DFE],0xAA55
        jne i18
        mov dl,0x80
        jmp 0x0000:0x7C00

code_end:
%if ($-$$) > 0xFF0
 %error "BIOS too large"
%endif
        times 0xFF0-($-$$) db 0xFF
        jmp 0xF000:start
        db "12/22/26"                   ; FFF5
        times 0xFFE-($-$$) db 0
        db 0xFC,0                       ; model byte
