; vbios.asm: the VGA BIOS (INT 10h) of the t386 DOS machine, at C000:0000, 32 KB with its fonts.
; Written for this machine from the register tables of the IBM VGA documentation and Ralf Brown's list. 386 real-mode code.
; It drives any register-compatible VGA, so the same image runs in Bochs and QEMU, where it is compared with other BIOSes.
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
SIZE    equ 0x8000
; The caller's registers on the stack after the entry sequence (SS:BP)
%define rES  word [bp+0]
%define rDS  word [bp+2]
%define rDI  word [bp+4]
%define rSI  word [bp+8]
%define rBP  word [bp+12]
%define rBX  word [bp+20]
%define rBL  byte [bp+20]
%define rBH  byte [bp+21]
%define rDX  word [bp+24]
%define rDL  byte [bp+24]
%define rDH  byte [bp+25]
%define rCX  word [bp+28]
%define rCL  byte [bp+28]
%define rCH  byte [bp+29]
%define rAX  word [bp+32]
%define rAL  byte [bp+32]
%define rAH  byte [bp+33]
; BIOS data area, segment 40h
B_EQ    equ 0x10
B_MODE  equ 0x49
B_COLS  equ 0x4A
B_PGSZ  equ 0x4C
B_PGOF  equ 0x4E
B_CPOS  equ 0x50
B_CTYP  equ 0x60
B_PAGE  equ 0x62
B_CRTC  equ 0x63
B_MSR   equ 0x65
B_PAL   equ 0x66
B_ROWS  equ 0x84
B_CHH   equ 0x85
B_INFO  equ 0x87
B_SW    equ 0x88
B_FLG   equ 0x89
B_DCC   equ 0x8A
B_SAVE  equ 0xA8

%macro  OUTI 2                                  ; index and data in one word write
        mov ax,(%2)<<8|(%1)
        out dx,ax
%endmacro

rom:    dw 0xAA55
        db SIZE/512
        jmp near init                           ; C000:0003, called far by the system BIOS
        jmp near int10                          ; C000:0006, for the old entry at F000:F065
        times 0x1E-($-$$) db 0
        db "IBM VGA compatible BIOS for the m386 DOS machine",13,10,0

; ================================================================ entry
int10:  TR 0x10
        sti
        cld
        cmp ah,0x1D
        jae .no
        pushad
        push ds
        push es
        mov bp,sp
        push 0x40
        pop ds
        movzx si,ah
        add si,si
        call [cs:si+ftab]                       ; AX BX CX DX are still the caller's, DS = 40h
        pop es
        pop ds
        popad
.no:    iret
        align 2
ftab:   dw f_mode,f_cshape,f_setpos,f_getpos,f_pen,f_page,f_scroll,f_scroll,f_rdch,f_wrca,f_wrc,f_cgapal,f_wrpix,f_rdpix,f_tty,f_getmode
        dw f_pal,f_font,f_misc,f_wrstr,none,none,none,none,none,none,f_dcc,f_state,f_save
f_pen:  mov rAH,0                               ; there is no light pen
none:   ret

; ================================================================ tables
; for modes 0-13h: row of the parameter table (400-line text), palette (0 mono, 1 EGA 64, 2 CGA 16, 3 256 colours), kind of memory
K_TXT   equ 0
K_CGA   equ 1                                   ; B800, two interleaved halves
K_PLN   equ 2                                   ; four planes at A000
K_256   equ 3
idxt:   db 0x17,0x17,0x18,0x18,0x04,0x05,0x06,0x19,-1,-1,-1,-1,-1,0x0D,0x0E,0x11,0x12,0x1A,0x1B,0x1C
palt:   db 1,1,1,1,2,2,2,0,0,0,0,0,0,2,2,0,1,1,1,3
kind:   db 0,0,0,0,1,1,1,0,0,0,0,0,0,2,2,2,2,2,2,3
msrt:   db 0x2C,0x28,0x2D,0x29,0x2A,0x2E,0x1E,0x29      ; what the CGA mode register would hold

; one row: columns, rows-1, height, page size | sequencer 1-4 | misc | CRTC 0-18h | attribute 0-13h | graphics 0-8
%define A_CGA  0,1,2,3,4,5,6,7,0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17
%define A_EGA  0,1,2,3,4,5,0x14,7,0x38,0x39,0x3A,0x3B,0x3C,0x3D,0x3E,0x3F
%define A_G4   0,0x13,0x15,0x17,2,4,6,7,0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17
%define A_G6   0,0x17,0x17,0x17,0x17,0x17,0x17,0x17,0x17,0x17,0x17,0x17,0x17,0x17,0x17,0x17
%define A_MDA  0,8,8,8,8,8,8,8,0x10,0x18,0x18,0x18,0x18,0x18,0x18,0x18
%define A_GF   0,8,0,0,0x18,0x18,0,0,0,8,0,0,0,0x18,0,0
%define A_G11  0,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F,0x3F
%define A_LIN  0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
%define H40    0x2D,0x27,0x28,0x90,0x2B
%define H80    0x5F,0x4F,0x50,0x82
%define Z4     0,0,0,0
%define G_TXT  0,0,0,0,0,0x10,0x0E
params:
%macro  T200 2                                  ; text, 200 lines doubled: 1 = columns, 2 = sequencer 1
        db %1,24,8
        dw %1*50/2000*2048
        db %2,3,0,2, 0x63
 %if %1==40
        db H40,0xA0
 %else
        db H80,0x55,0x81
 %endif
        db 0xBF,0x1F,0,0xC7,6,7,Z4,0x9C,0x8E,0x8F,%1/2,0x1F,0x96,0xB9,0xA3,0xFF, A_CGA,8,0,0x0F,0, G_TXT,0,0xFF
%endmacro
%macro  T350 2
        db %1,24,14
        dw %1*50/2000*2048
        db %2,3,0,2, 0xA3
 %if %1==40
        db H40,0xA0
 %else
        db H80,0x55,0x81
 %endif
        db 0xBF,0x1F,0,0x4D,11,12,Z4,0x83,0x85,0x5D,%1/2,0x1F,0x63,0xBA,0xA3,0xFF, A_EGA,8,0,0x0F,0, G_TXT,0,0xFF
%endmacro
%macro  T400 2
        db %1,24,16
        dw %1*50/2000*2048
        db %2,3,0,2, 0x67
 %if %1==40
        db H40,0xA0
 %else
        db H80,0x55,0x81
 %endif
        db 0xBF,0x1F,0,0x4F,13,14,Z4,0x9C,0x8E,0x8F,%1/2,0x1F,0x96,0xB9,0xA3,0xFF, A_EGA,0x0C,0,0x0F,8, G_TXT,0,0xFF
%endmacro
        T200 40,9                               ; 00  mode 0
        T200 40,9                               ; 01
        T200 80,1                               ; 02
        T200 80,1                               ; 03
        db 40,24,8,0,0x40, 9,3,0,2, 0x63, H40,0x80,0xBF,0x1F,0,0xC1,0,0,Z4,0x9C,0x8E,0x8F,0x14,0,0x96,0xB9,0xA2,0xFF, A_G4,1,0,3,0, 0,0,0,0,0,0x30,0x0F,0x0F,0xFF   ; 04
        db 40,24,8,0,0x40, 9,3,0,2, 0x63, H40,0x80,0xBF,0x1F,0,0xC1,0,0,Z4,0x9C,0x8E,0x8F,0x14,0,0x96,0xB9,0xA2,0xFF, A_G4,1,0,3,0, 0,0,0,0,0,0x30,0x0F,0x0F,0xFF   ; 05
        db 80,24,8,0,0x40, 1,1,0,6, 0x63, H80,0x54,0x80,0xBF,0x1F,0,0xC1,0,0,Z4,0x9C,0x8E,0x8F,0x28,0,0x96,0xB9,0xC2,0xFF, A_G6,1,0,1,0, 0,0,0,0,0,0,0x0D,0x0F,0xFF ; 06
        db 80,24,14,0,0x10, 0,3,0,3, 0xA6, H80,0x55,0x81,0xBF,0x1F,0,0x4D,11,12,Z4,0x83,0x85,0x5D,0x28,0x0D,0x63,0xBA,0xA3,0xFF, A_MDA,0x0E,0,0x0F,8, 0,0,0,0,0,0x10,0x0A,0,0xFF ; 07, 350 lines
        times 5*64 db 0                         ; 08-0C  reserved
        db 40,24,8,0,0x20, 9,0x0F,0,6, 0x63, H40,0x80,0xBF,0x1F,0,0xC0,0,0,Z4,0x9C,0x8E,0x8F,0x14,0,0x96,0xB9,0xE3,0xFF, A_CGA,1,0,0x0F,0, 0,0,0,0,0,0,5,0x0F,0xFF ; 0D
        db 80,24,8,0,0x40, 1,0x0F,0,6, 0x63, H80,0x54,0x80,0xBF,0x1F,0,0xC0,0,0,Z4,0x9C,0x8E,0x8F,0x28,0,0x96,0xB9,0xE3,0xFF, A_CGA,1,0,0x0F,0, 0,0,0,0,0,0,5,0x0F,0xFF ; 0E
        times 2*64 db 0                         ; 0F-10  the EGA's 64 KB versions of modes 0Fh and 10h
        db 80,24,14,0,0x80, 1,0x0F,0,6, 0xA2, H80,0x54,0x80,0xBF,0x1F,0,0x40,0,0,Z4,0x83,0x85,0x5D,0x28,0x0F,0x63,0xBA,0xE3,0xFF, A_GF,0x0B,0,5,0, 0,0,0,0,0,0,5,5,0xFF    ; 11  mode 0Fh
        db 80,24,14,0,0x80, 1,0x0F,0,6, 0xA3, H80,0x54,0x80,0xBF,0x1F,0,0x40,0,0,Z4,0x83,0x85,0x5D,0x28,0x0F,0x63,0xBA,0xE3,0xFF, A_EGA,1,0,0x0F,0, 0,0,0,0,0,0,5,0x0F,0xFF ; 12  mode 10h
        T350 40,9                               ; 13  modes 0-3, 350 lines
        T350 40,9
        T350 80,1
        T350 80,1                               ; 16
        T400 40,8                               ; 17  modes 0 and 1, 400 lines
        T400 80,0                               ; 18  modes 2 and 3
        db 80,24,16,0,0x10, 0,3,0,2, 0x66, H80,0x55,0x81,0xBF,0x1F,0,0x4F,13,14,Z4,0x9C,0x8E,0x8F,0x28,0x0F,0x96,0xB9,0xA3,0xFF, A_MDA,0x0E,0,0x0F,8, 0,0,0,0,0,0x10,0x0A,0,0xFF ; 19  mode 7
        db 80,29,16,0,0, 1,0x0F,0,6, 0xE3, H80,0x54,0x80,0x0B,0x3E,0,0x40,0,0,Z4,0xEA,0x8C,0xDF,0x28,0,0xE7,4,0xC3,0xFF, A_G11,1,0,0x0F,0, 0,0,0,0,0,0,5,1,0xFF             ; 1A  mode 11h
        db 80,29,16,0,0, 1,0x0F,0,6, 0xE3, H80,0x54,0x80,0x0B,0x3E,0,0x40,0,0,Z4,0xEA,0x8C,0xDF,0x28,0,0xE7,4,0xE3,0xFF, A_EGA,1,0,0x0F,0, 0,0,0,0,0,0,5,0x0F,0xFF          ; 1B  mode 12h
        db 40,24,8,0,0x20, 1,0x0F,0,0x0E, 0x63, H80,0x54,0x80,0xBF,0x1F,0,0x41,0,0,Z4,0x9C,0x8E,0x8F,0x28,0x40,0x96,0xB9,0xA3,0xFF, A_LIN,0x41,0,0x0F,0, 0,0,0,0,0,0x40,5,0x0F,0xFF ; 1C  mode 13h
%if ($-params)!=29*64
 %error "parameter table"
%endif
savet:  dw params,0xC000, 0,0, 0,0, 0,0, savet2,0xC000, 0,0, 0,0        ; what 40:A8 points to
savet2: dw 26, dcct,0xC000, 0,0, 0,0, 0,0, 0,0, 0,0
dcct:   db 1,1,8,0, 0,0, 7,0, 0,8               ; display combinations: none, VGA mono, VGA colour
stat:   db 0xFF,0xE0,0x0F,0,0,0,0,7,2,8,0xE7,0x0C,0,0,0,0       ; what INT 10h/1Bh can do

; ================================================================ helpers. DS = 40h unless noted
vkind:  movzx si,byte [B_MODE]                  ; AL kept, SI = mode, CX kept; returns the kind in SI
        cmp si,0x13
        ja .z
        movzx si,byte [cs:si+kind]
        ret
.z:     xor si,si
        ret
tseg:   push ax                                 ; ES = text segment
        mov ax,0xB800
        cmp byte [B_MODE],7
        jne .c
        mov ah,0xB0
.c:     mov es,ax
        pop ax
        ret
cell:   ; DH row, DL column, BH page -> DI = offset of the text cell. AX destroyed
        mov al,[B_COLS]
        mul dh
        add al,dl
        adc ah,0
        add ax,ax
        mov di,ax
        push dx
        movzx ax,bh
        mul word [B_PGSZ]
        pop dx
        add di,ax
        ret
getcur: ; BH page -> DX
        push bx
        movzx bx,bh
        and bl,7
        add bx,bx
        mov dx,[bx+B_CPOS]
        pop bx
        ret
putcur: ; BH page, DX position: store, and move the hardware cursor if the page is shown
        push bx
        movzx bx,bh
        and bl,7
        add bx,bx
        mov [bx+B_CPOS],dx
        pop bx
        cmp bh,[B_PAGE]
        jne .r
        push ax
        push cx
        push dx
        mov al,[B_COLS]
        mul dh
        add al,dl
        adc ah,0
        mov cx,[B_PGOF]
        shr cx,1
        add cx,ax
        mov dx,[B_CRTC]
        mov al,0x0E
        mov ah,ch
        out dx,ax
        inc ax
        mov ah,cl
        out dx,ax
        pop dx
        pop cx
        pop ax
.r:     ret
ac_rst: push ax                                 ; next write to 3C0h is an index
        push dx
        mov dx,[B_CRTC]
        add dl,6
        in al,dx
        pop dx
        pop ax
        ret
ac_on:  push ax
        push dx
        call ac_rst
        mov dx,0x3C0
        mov al,0x20
        out dx,al
        pop dx
        pop ax
        ret
ac_wr:  ; attribute register BL = BH. Leaves the screen on
        push ax
        push dx
        call ac_rst
        mov dx,0x3C0
        mov al,bl
        out dx,al
        mov al,bh
        out dx,al
        mov al,0x20
        out dx,al
        pop dx
        pop ax
        ret
ac_rd:  ; AL = attribute register BL
        push dx
        call ac_rst
        mov dx,0x3C0
        mov al,bl
        or al,0x20                              ; the screen stays on
        out dx,al
        inc dx
        in al,dx
        call ac_rst
        pop dx
        ret

; ================================================================ 00: set mode
f_mode: mov cl,al                               ; bit 7: keep the memory
        and al,0x7F
        cmp al,0x13
        ja none
        movzx di,al
        mov ah,[cs:di+idxt]
        cmp ah,-1
        je none
        mov ch,[cs:di+palt]
        cmp al,7
        je .m7
        cmp al,3
        ja .row
        mov bl,[B_FLG]                          ; text: 200, 350 or 400 lines as chosen by INT 10h/12h, BL=30h
        test bl,0x10
        jnz .row
        mov ah,al
        mov ch,2
        test bl,0x80
        jnz .row
        add ah,0x13
        mov ch,1
        jmp .row
.m7:    test byte [B_FLG],0x10
        jnz .row
        mov ah,7
.row:   ; AH parameter row, AL mode, CH palette, CL bit 7
        mov bl,cl
        and bl,0x80
        and byte [B_INFO],0x7F
        or [B_INFO],bl
        mov [B_MODE],al
        mov bl,0x30
        cmp al,6
        jne .a1
        mov bl,0x3F
.a1:    cmp al,7
        jbe .a2
        mov bl,0x20
.a2:    mov rAL,bl
        mov bx,0x3D4                            ; colour or mono addresses and equipment bits
        mov dl,0x20
        cmp al,7
        je .mono
        cmp al,0x0F
        jne .col
.mono:  mov bl,0xB4
        mov dl,0x30
.col:   mov [B_CRTC],bx
        and byte [B_EQ],0xCF
        or [B_EQ],dl
        movzx si,ah
        shl si,6
        add si,params
        push cx
        ; ---- registers: screen off, sequencer, misc, CRTC, attributes, graphics
        mov dx,0x3C4
        OUTI 0,1
        mov ah,[cs:si+5]
        or ah,0x20
        mov al,1
        out dx,ax
        mov cx,3
        lea bx,[si+6]
.sq:    inc ax
        mov ah,[cs:bx]
        inc bx
        out dx,ax
        loop .sq
        mov dx,0x3C2
        mov al,[cs:si+9]
        out dx,al
        mov dx,0x3C4
        OUTI 0,3
        mov dx,[B_CRTC]
        OUTI 0x11,0                             ; open registers 0-7
        xor cx,cx
        lea bx,[si+10]
.cr:    mov al,cl
        mov ah,[cs:bx]
        inc bx
        out dx,ax
        inc cx
        cmp cl,25
        jb .cr
        call ac_rst
        mov dx,0x3C0
        xor cx,cx
.at:    mov al,cl
        out dx,al
        mov al,[cs:bx]
        inc bx
        out dx,al
        inc cx
        cmp cl,20
        jb .at
        mov al,cl
        out dx,al
        mov al,0
        out dx,al
        mov dx,0x3CE
        xor cx,cx
.gc:    mov al,cl
        mov ah,[cs:bx]
        inc bx
        out dx,ax
        inc cx
        cmp cl,9
        jb .gc
        pop cx
        ; ---- colours
        mov dx,0x3C6
        mov al,0xFF
        out dx,al
        test byte [B_FLG],8
        jnz .nopal
        call loadpal
        test byte [B_FLG],2
        jz .nopal
        push cx
        xor bx,bx
        mov cx,256
        call graysum
        pop cx
.nopal: ; ---- data area
        movzx ax,byte [cs:si]
        mov [B_COLS],ax
        mov ax,[cs:si+3]
        or ax,ax
        jnz .ps
        mov ax,0xA000                           ; 640 x 480: one page
.ps:    mov [B_PGSZ],ax
        mov al,[cs:si+1]
        mov [B_ROWS],al
        movzx ax,byte [cs:si+2]
        mov [B_CHH],ax
        push ds
        pop es
        xor ax,ax
        mov [B_PGOF],ax
        mov [B_PAGE],al
        mov di,B_CPOS
        push cx
        mov cx,8
        rep stosw
        pop cx
        movzx di,byte [B_MODE]
        mov al,0x29
        cmp di,7
        ja .ms
        mov al,[cs:di+msrt]
.ms:    mov [B_MSR],al
        mov al,0x30
        cmp di,6
        jne .pl
        mov al,0x3F
.pl:    mov [B_PAL],al
        ; ---- memory
        call vkind
        test cl,0x80
        jnz .keep
        mov ax,0xB800
        cmp si,K_CGA
        je .cga
        jb .txt
        mov ax,0xA000
        cmp si,K_256
        jne .pln
        mov dx,0x3C4                            ; 13h: clear all 256 KB through the planes, so that a switch to Mode X starts black
        push ax
        OUTI 4,6
        pop ax
        mov es,ax
        xor eax,eax
        xor di,di
        mov cx,0x4000
        rep stosd
        OUTI 4,0x0E
        jmp .keep
.pln:   mov es,ax
        xor eax,eax
        mov cx,0x4000
        jmp .clr
.cga:   mov es,ax
        xor eax,eax
        mov cx,0x2000
        jmp .clr
.txt:   call tseg
        mov eax,0x07200720
        mov cx,0x2000
.clr:   xor di,di
        rep stosd
.keep:  call romfont                            ; INT 43h points at the font of this height
        push 0
        pop es
        push si
        mov [es:0x43*4],si
        mov word [es:0x43*4+2],cs
        call vkind
        or si,si
        pop si
        jnz .gfx
        push cs
        pop es
        ; ---- text: font into plane 2, cursor
        xor bl,bl
        mov cx,256
        xor dx,dx
        call loadfont
        mov cx,0x0607
        call setshape
        jmp .on
.gfx:   mov word [B_CTYP],0
        ; ---- screen on
.on:    mov dx,0x3C4
        mov al,1
        out dx,al
        inc dx
        in al,dx
        and al,0xDF
        out dx,al
        call ac_on
        xor bh,bh
        xor dx,dx
        jmp putcur

; ---- palettes. CH: 0 mono, 1 EGA 64, 2 CGA 16, 3 256 colours. Keeps CX and SI
loadpal: pusha
        mov dx,0x3C8
        mov al,0
        out dx,al
        inc dx
        cmp ch,3
        je .p256
        xor bx,bx                               ; BL = index
.n:     cmp bl,64
        jae .zero
        cmp ch,1
        jb .mono
        ja .cga
        mov ah,bl                               ; rgbRGB: 2/3 and 1/3 of full scale
        mov cl,3
.e:     xor al,al
        test ah,4
        jz .e1
        mov al,0x2A
.e1:    test ah,0x20
        jz .e2
        add al,0x15
.e2:    out dx,al
        add ah,ah
        dec cl
        jnz .e
        jmp .nx
.cga:   mov al,bl                               ; bits 2-0 colour, bit 4 bright
        and al,7
        test bl,0x10
        jz .c0
        or al,8
.c0:    call rgb16
        jmp .nx
.mono:  mov al,bl                               ; 00-07 black, 08-0F normal, 10-17 dark, 18-1F bright
        shr al,3
        and al,3
        push bx
        movzx bx,al
        mov al,[cs:bx+monol]
        pop bx
        out dx,al
        out dx,al
        out dx,al
        jmp .nx
.zero:  mov al,0
        out dx,al
        out dx,al
        out dx,al
.nx:    inc bl
        jnz .n
        popa
        ret
.p256:  xor bx,bx                               ; 16 CGA colours, 16 greys, 9 circles of 24 hues, 8 black
.q:     mov al,bl
        call rgb16
        inc bx
        cmp bl,16
        jb .q
        mov si,greys
        mov cx,16
.g:     mov al,[cs:si]
        inc si
        out dx,al
        out dx,al
        out dx,al
        loop .g
        mov si,hues                             ; five levels a circle
        mov cl,9
.h:     mov bx,hueord
        mov ch,24
.k:     mov ah,3
.j:     movzx di,byte [cs:bx]
        inc bx
        add di,si
        mov al,[cs:di]
        out dx,al
        dec ah
        jnz .j
        dec ch
        jnz .k
        add si,5
        dec cl
        jnz .h
        mov cx,24
        mov al,0
.b:     out dx,al
        loop .b
        popa
        ret
rgb16:  ; AL = 0-15 IRGB: three writes to DX
        push bx
        push ax
        mov ah,al
        mov bh,al
        mov bl,3
.r:     xor al,al
        test bh,4
        jz .r1
        mov al,0x2A
.r1:    test ah,8
        jz .r2
        add al,0x15
.r2:    cmp ah,6                        ; brown: half the green
        jne .r3
        cmp bl,2
        jne .r3
        mov al,0x15
.r3:    out dx,al
        add bh,bh
        dec bl
        jnz .r
        pop ax
        pop bx
        ret
monol:  db 0,0x2A,0,0x3F
greys:  db 0,5,8,11,14,17,20,24,28,32,36,40,45,50,56,63
hues:   db 0,0x10,0x1F,0x2F,0x3F, 0x1F,0x27,0x2F,0x37,0x3F, 0x2D,0x31,0x36,0x3A,0x3F
        db 0,7,0x0E,0x15,0x1C, 0x0E,0x11,0x15,0x18,0x1C, 0x14,0x16,0x18,0x1A,0x1C
        db 0,4,8,0x0C,0x10, 8,0x0A,0x0C,0x0E,0x10, 0x0B,0x0C,0x0D,0x0F,0x10
hueord: ; R G B levels: blue, magenta, red, yellow, green, cyan and back, four steps each
        db 0,0,4, 1,0,4, 2,0,4, 3,0,4, 4,0,4, 4,0,3, 4,0,2, 4,0,1
        db 4,0,0, 4,1,0, 4,2,0, 4,3,0, 4,4,0, 3,4,0, 2,4,0, 1,4,0
        db 0,4,0, 0,4,1, 0,4,2, 0,4,3, 0,4,4, 0,3,4, 0,2,4, 0,1,4

; ---- fonts
romfont: ; the ROM font of the present character height: ES:SI, BH = height
        push cs
        pop es
        mov bh,[B_CHH]
        mov si,font8
        cmp bh,8
        je .r
        mov si,font14
        cmp bh,14
        je .r
        mov si,font16
.r:     ret
loadfont: ; ES:SI glyphs of BH bytes, CX of them, first is DX, block BL -> plane 2
        push ds
        pusha
        push cx
        push dx
        mov dx,0x3C4
        OUTI 0,1
        OUTI 2,4
        OUTI 4,7
        OUTI 0,3
        mov dx,0x3CE
        OUTI 4,2
        OUTI 5,0
        OUTI 6,4
        pop dx
        pop cx
        mov al,bl                               ; block: bits 1-0 are 16 KB steps, bit 2 adds 8 KB
        and al,3
        mov ah,al
        shl ah,6
        test bl,4
        jz .b
        add ah,0x20
.b:     mov al,0
        mov di,ax
        shl dx,5
        add di,dx
        push es
        pop ds
        mov ax,0xA000
        mov es,ax
        movzx bp,bh
        mov dx,32
        sub dx,bp
        jcxz .e
.c:     push cx
        mov cx,bp
        rep movsb
        pop cx
        add di,dx
        loop .c
.e:     push 0x40
        pop ds
        mov dx,0x3C4
        OUTI 0,1
        OUTI 2,3
        OUTI 4,2
        OUTI 0,3
        mov dx,0x3CE
        OUTI 4,0
        OUTI 5,0x10
        mov ax,0x0E06
        cmp byte [B_MODE],7
        jne .g
        mov ah,0x0A
.g:     out dx,ax
        popa
        pop ds
        ret

; ================================================================ 01-05: cursor and pages
f_cshape: call setshape
        ret
setshape: ; CH start, CL end. With emulation on (40:87 bit 0 clear) shapes for 8-line characters are scaled
        mov [B_CTYP],cx
        test byte [B_INFO],1
        jnz .w
        mov bh,[B_CHH]
        cmp bh,8
        jbe .w
        test ch,0x20
        jnz .w
        and cx,0x1F1F
        cmp cl,8
        jae .w
        cmp ch,cl
        ja .w
        cmp cl,7                                ; 6-7 is the usual underline: lines 13-14 of 16, 11-12 of 14
        jne .s
        cmp ch,6
        jne .s
        mov cl,bh
        sub cl,2
        mov ch,cl
        dec ch
        jmp .w
.s:     mov al,cl
        inc al
        mul bh
        shr ax,3
        dec al
        mov cl,al
        mov al,ch
        mul bh
        shr ax,3
        mov ch,al
.w:     mov dx,[B_CRTC]
        mov al,0x0A
        mov ah,ch
        out dx,ax
        inc ax
        mov ah,cl
        out dx,ax
        ret
f_setpos: jmp putcur
f_getpos: call getcur
        mov rDX,dx
        mov ax,[B_CTYP]
        mov rCX,ax
        ret
f_page: cmp al,7
        ja .r
        mov [B_PAGE],al
        mov bh,al
        movzx ax,al
        mul word [B_PGSZ]
        mov [B_PGOF],ax
        mov cx,ax
        call vkind
        cmp si,K_PLN
        je .g
        shr cx,1                                ; text: the address counter counts words
.g:     mov dx,[B_CRTC]
        mov al,0x0C
        mov ah,ch
        out dx,ax
        inc ax
        mov ah,cl
        out dx,ax
        call getcur
        jmp putcur
.r:     ret

; ================================================================ 06, 07: scroll. AL lines, BH attribute, CX-DX window
f_scroll: mov bl,ah                             ; 6 up, 7 down
        cmp dl,[B_COLS]
        jb .c
        mov dl,[B_COLS]
        dec dl
.c:     cmp dh,[B_ROWS]
        jbe scroll
        mov dh,[B_ROWS]
scroll: ; also called by teletype. BP frame is not used from here
        cmp ch,dh
        ja .r
        cmp cl,dl
        ja .r
        call vkind
        or si,si
        jnz gscroll
        pusha
        call tseg
        sub dl,cl                               ; DL = width
        inc dl
        sub dh,ch                               ; DH = height
        inc dh
        cmp al,dh
        jbe .n
        mov al,0
.n:     or al,al
        jnz .m
        mov al,dh                               ; 0: blank the window
.m:     mov ah,0
        push ax                                 ; lines
        push dx
        push bx
        mov ax,[B_COLS]                         ; DI = first cell of the first row to fill or move into
        cmp bl,6
        je .u
        add ch,dh
        dec ch
.u:     push ax
        mul ch
        movzx dx,cl
        add ax,dx
        add ax,ax
        add ax,[B_PGOF]
        mov di,ax
        pop bp
        add bp,bp                               ; BP = bytes a row
        pop bx
        pop dx
        pop ax
        cmp bl,6
        je .up
        neg bp
.up:    push ds
        push es
        pop ds
        push ax
        mov si,ax
        imul si,bp
        add si,di
        mov ch,0
        sub dh,al                               ; rows to move
        jz .f
.l:     mov cl,dl
        push si
        push di
        shr cx,1
        rep movsd
        adc cx,cx
        rep movsw
        pop di
        pop si
        add si,bp
        add di,bp
        dec dh
        jnz .l
.f:     pop ax
        mov dh,al
        mov ah,bh
        mov al,' '
.b:     mov cl,dl
        push di
        rep stosw
        pop di
        add di,bp
        dec dh
        jnz .b
        pop ds
        popa
.r:     ret

; graphics: the window is moved scan line by scan line. SI = kind. Locals on the stack:
%define gW word [bp-2]                          ; bytes a line of the window
%define gB word [bp-4]                          ; offset of its first byte in scan line 0
%define gD word [bp-6]                          ; from a line to the line that moves into it
%define gS word [bp-8]                          ; next line: 1 or -1
%define gC byte [bp-10]                         ; fill value
%define gN word [bp-12]                         ; lines to fill
%define gK word [bp-14]                         ; kind
%define gP word [bp-16]                         ; bytes from line to line
gscroll: pushad
        push es
        mov bp,sp
        sub sp,16
        mov gK,si
        mov gC,bh
        mov gS,1
        cmp bl,6
        je .d
        mov gS,-1
.d:     sub dl,cl
        inc dl
        movzx di,cl
        movzx bx,dl
        call gshift                             ; AH = shift from characters to bytes, ES = segment
        xchg cl,ah
        shl di,cl
        shl bx,cl
        mov gW,bx
        add di,[B_PGOF]
        mov gB,di
        mov bx,[B_COLS]
        cmp si,K_256
        jne .p
        mov bx,320
.p:     mov gP,bx
        sub dh,ch
        inc dh
        cmp al,dh
        jbe .n
        mov al,0
.n:     or al,al
        jnz .m
        mov al,dh
.m:     mul byte [B_CHH]
        mov gN,ax
        mov gD,ax
        mov di,ax
        mov al,dh
        mul byte [B_CHH]
        mov si,ax                               ; SI = height of the window
        mov al,ch
        mul byte [B_CHH]
        mov bx,ax                               ; BX = scan line
        mov cx,si
        sub cx,di                               ; CX = lines to move
        cmp gS,1
        je .g
        add bx,si
        dec bx
        neg gD
.g:     push ds
        push es
        pop ds
        cmp gK,K_PLN
        jne .m0
        mov dx,0x3CE
        OUTI 5,1                                ; write mode 1 copies the latches
.m0:    jcxz .fill
.l:     push cx
        add bx,gD
        call .addr
        mov si,ax
        sub bx,gD
        call .addr
        mov di,ax
        mov cx,gW
        cmp gK,K_PLN                            ; planes: a byte at a time through the latches
        je .b
        shr cx,1
        rep movsw
        adc cx,cx
.b:     rep movsb
        add bx,gS
        pop cx
        loop .l
.fill:  cmp gK,K_PLN
        jne .f0
        mov dx,0x3CE
        OUTI 5,0
        mov ah,gC
        mov al,0
        out dx,ax                               ; set/reset = colour, for all planes
        OUTI 1,0x0F
.f0:    call .addr
        mov di,ax
        mov cx,gW
        mov al,gC
        rep stosb
        add bx,gS
        dec gN
        jnz .f0
        cmp gK,K_PLN
        jne .r
        mov dx,0x3CE
        OUTI 1,0
        OUTI 0,0
.r:     pop ds
        mov sp,bp
        pop es
        popad
        ret
.addr:  mov ax,bx                               ; scan line BX -> AX
        cmp gK,K_CGA
        je .c
        mul gP
        add ax,gB
        ret
.c:     shr ax,1
        imul ax,ax,80
        test bl,1
        jz .c1
        add ax,0x2000
.c1:    add ax,gB
        ret
gshift: ; kind SI -> AH = log2 of the bytes a character is wide, ES = segment
        push 0xA000
        pop es
        mov ah,0
        cmp si,K_PLN
        je .r
        mov ah,3
        cmp si,K_256
        je .r
        push 0xB800
        pop es
        mov ah,0
        cmp byte [B_MODE],6
        je .r
        inc ah
.r:     ret

; ---- one character in a graphics mode: AL character, BL colour (bit 7: XOR, but not with 256 colours), BH page, DX position
gputc:  pushad
        push es
        push fs
        call glyph                              ; FS:SI
        mov bp,si
        call vkind
        push ax
        call gshift
        mov cl,ah
        ; first byte: row * height * pitch + column * width + page
        mov al,dh
        mul byte [B_CHH]
        push dx
        mov di,[B_COLS]
        cmp si,K_256
        jne .p
        mov di,320
.p:     cmp si,K_CGA
        jne .p1
        mov di,40                               ; two scan lines share 80 bytes
.p1:    mul di
        pop dx
        movzx dx,dl
        shl dx,cl
        add ax,dx
        push ax
        movzx ax,bh
        mul word [B_PGSZ]
        pop dx
        cmp si,K_PLN
        jne .p2
        add dx,ax
.p2:    xchg di,dx                              ; DI offset, DX pitch
        pop ax
        movzx cx,byte [B_CHH]
        cmp si,K_256
        je .v
        cmp si,K_CGA
        je .c
        ; ---- planes: write mode 2, the glyph is the bit mask
        mov si,bp
        mov bp,dx
        mov dx,0x3CE
        OUTI 5,2
        test bl,0x80
        jz .a
        OUTI 3,0x18
.a:     mov al,8
        test bl,0x80
        jnz .x
        mov ah,0xFF
        out dx,ax
        mov byte [es:di],0
.x:     mov ah,[es:di]                          ; latches
        mov ah,[fs:si]
        inc si
        out dx,ax
        mov [es:di],bl
        add di,bp
        loop .a
        OUTI 3,0
        OUTI 5,0
        OUTI 8,0xFF
        jmp .r
        ; ---- 256 colours
.v:     mov si,bp
.v0:    mov ah,[fs:si]
        inc si
        push cx
        mov cx,8
.v1:    mov al,0
        add ah,ah
        jnc .v2
        mov al,bl
.v2:    stosb
        loop .v1
        pop cx
        add di,320-8
        loop .v0
        jmp .r
        ; ---- CGA memory
.c:     mov si,bp
.c0:    mov al,[fs:si]
        inc si
        cmp byte [B_MODE],6
        je .c6
        push cx                                 ; two bits a dot
        mov cx,8
        mov dx,0
.c1:    add dx,dx
        add dx,dx
        add al,al
        jnc .c2
        mov ah,bl
        and ah,3
        or dl,ah
.c2:    loop .c1
        pop cx
        xchg dl,dh
        test bl,0x80
        jz .c3
        xor dx,[es:di]
.c3:    mov [es:di],dx
        jmp .c5
.c6:    test bl,0x80
        jz .c4
        xor al,[es:di]
.c4:    mov [es:di],al
.c5:    xor di,0x2000
        test di,0x2000
        jnz .cn
        add di,80
.cn:    loop .c0
.r:     pop fs
        pop es
        popad
        ret
glyph:  ; AL character -> FS:SI. The upper half has its own pointer (INT 1Fh) in the CGA modes
        push ax
        push bx
        call vkind
        mov bx,0x43*4
        cmp si,K_CGA
        jne .n
        cmp al,0x80
        jb .n
        and al,0x7F
        mov bx,0x1F*4
.n:     push 0
        pop fs
        mul byte [B_CHH]
        lfs si,[fs:bx]
        add si,ax
        pop bx
        pop ax
        ret

; ================================================================ 08-0A, 0E, 13: characters
f_rdch: call vkind
        or si,si
        jnz .g
        call getcur
        call cell
        call tseg
        mov ax,[es:di]
        mov rAX,ax
        ret
.g:     ; graphics: collect the glyph (a dot counts when it is not colour 0) and look it up
        push fs
        sub sp,32
        mov cx,bp                               ; frame
        mov bp,sp
        push cx
        call getcur
        call gshift
        mov cl,ah
        mov al,dh
        mul byte [B_CHH]
        push dx
        mov di,[B_COLS]
        cmp si,K_256
        jne .p
        mov di,320
.p:     cmp si,K_CGA
        jne .p1
        mov di,40
.p1:    mul di
        pop dx
        push di
        movzx dx,dl
        shl dx,cl
        add ax,dx
        mov di,ax
        movzx ax,bh
        mul word [B_PGSZ]
        cmp si,K_PLN
        jne .p2
        add di,ax
        mov dx,0x3CE
        OUTI 5,8                                ; read mode 1 against colour 0
        OUTI 2,0
        OUTI 7,0x0F
.p2:    pop dx                                  ; pitch
        movzx cx,byte [B_CHH]
        push bp
.l:     cmp si,K_CGA
        je .c
        cmp si,K_256
        je .v
        mov al,[es:di]
        not al
        jmp .s
.v:     push cx
        push di
        mov cx,8
.v0:    cmp byte [es:di],1
        cmc
        adc al,al
        inc di
        loop .v0
        pop di
        pop cx
        jmp .s
.c:     mov al,[es:di]
        cmp byte [B_MODE],6
        je .c1
        push cx
        push dx
        mov dx,[es:di]
        xchg dl,dh
        mov cx,8
.c0:    mov ah,dh
        and ah,0xC0
        cmp ah,1
        cmc
        adc al,al
        shl dx,2
        loop .c0
        pop dx
        pop cx
.c1:    mov [bp],al
        xor di,0x2000
        test di,0x2000
        jnz .n
        add di,80
        jmp .n
.s:     mov [bp],al
        add di,dx
.n:     inc bp
        loop .l
        pop bp
        cmp si,K_PLN
        jne .k
        mov dx,0x3CE
        OUTI 5,0
        OUTI 7,0x0F
.k:     xor bx,bx                               ; compare with 256 glyphs
.k0:    mov al,bl
        call glyph
        movzx cx,byte [B_CHH]
        push bp
.k1:    mov al,[fs:si]
        cmp al,[bp]
        jne .k2
        inc si
        inc bp
        loop .k1
        pop bp
        jmp .hit
.k2:    pop bp
        inc bl
        jnz .k0
.hit:   pop cx                                  ; BL = character, 0 when unknown
        add sp,32
        mov bp,cx
        pop fs
        movzx bx,bl
        mov rAX,bx
        ret

f_wrc:  mov ah,0                                ; 0A: the attribute stays
        jmp wrch
f_wrca: mov ah,1
wrch:   ; AL character, BL attribute or colour, BH page, CX count; the cursor stays
        call getcur
wrch2:  jcxz .r
        call vkind
        or si,si
        jnz .g
        push ax
        call cell
        pop ax
        call tseg
        or ah,ah
        jz .c
        mov ah,bl
        rep stosw
.r:     ret
.c:     stosb
        inc di
        loop .c
        ret
.g:     call gputc
        inc dl
        cmp dl,[B_COLS]
        jae .r
        loop .g
        ret

f_tty:  mov bh,[B_PAGE]
        call getcur
tty:    ; AL character, BL colour in graphics modes, BH page, DX position; ends in putcur
        cmp al,13
        ja .c
        je .cr
        cmp al,10
        je advance.lf
        cmp al,8
        je .bs
        cmp al,7
        je beep
.c:     call vkind
        or si,si
        jnz .g
        push ax
        call cell
        pop ax
        call tseg
        mov [es:di],al
        jmp advance
.g:     call gputc
advance: ; one column on from DX in page BH, scrolling when needed
        inc dl
        cmp dl,[B_COLS]
        jb .s
        mov dl,0
.lf:    inc dh
        cmp dh,[B_ROWS]
        jbe .s
        mov dh,[B_ROWS]
        push bx
        push dx
        call vkind
        mov cl,0
        or si,si
        jnz .z
        call cell                               ; new line in the colour of the cell under the cursor
        call tseg
        mov cl,[es:di+1]
.z:     mov bh,cl
        mov bl,6
        mov al,1
        xor cx,cx
        mov dh,[B_ROWS]
        mov dl,[B_COLS]
        dec dl
        call scroll
        pop dx
        pop bx
.s:     jmp putcur
tty.cr: mov dl,0
        jmp putcur
tty.bs: or dl,dl
        jz .z
        dec dl
.z:     jmp putcur
beep:   mov al,0xB6                             ; 896 Hz for a quarter of a second, timed by the refresh bit of port 61h
        out 0x43,al
        mov al,0x33
        out 0x42,al
        mov al,5
        out 0x42,al
        in al,0x61
        push ax
        or al,3
        out 0x61,al
        mov cx,16572
.w:     in al,0x61
        and al,0x10
        cmp al,ah
        je .w
        mov ah,al
        loop .w
        pop ax
        out 0x61,al
        ret

f_wrstr: ; AL bit 0 move the cursor, bit 1 attributes in the string; BH page, BL attribute, CX length, DX position, ES:BP string
        jcxz .r0
        push fs
        mov si,rES
        mov fs,si
        mov si,rBP
        push dx
        call getcur
        pop di
        push dx                                 ; old position
        mov dx,di
.l:     push ax
        push cx
        mov ah,al
        mov al,[fs:si]
        inc si
        test ah,2
        jz .a
        mov bl,[fs:si]
        inc si
.a:     push si
        cmp al,13
        je .t
        cmp al,10
        je .t
        cmp al,8
        je .t
        cmp al,7
        je .t
        mov ah,1
        mov cx,1
        push dx
        call wrch2
        pop dx
        call advance
        jmp .u
.t:     call tty
.u:     call getcur
        pop si
        pop cx
        pop ax
        loop .l
        pop dx
        pop fs
        test al,1
        jnz .r0
        jmp putcur
.r0:    ret

; ================================================================ 0B-0D, 0F
f_cgapal: ; BH 0: border (background in graphics modes) and intensity, BH 1: palette
        mov cl,[B_PAL]
        cmp bh,1
        je .p
        ja .r
        and cl,0xE0
        and bl,0x1F
        or cl,bl
        mov [B_PAL],cl
        push bx
        mov bh,bl
        and bh,7
        test bl,8
        jz .b
        or bh,0x10
.b:     call vkind
        or si,si
        jz .o
        mov bl,0
        call ac_wr
.o:     mov bl,0x11
        call ac_wr
        pop bx
        or si,si
        jz .r
        mov ch,bl
        and ch,0x10
        mov cl,0xEF
        jmp .three
.p:     and cl,0xDF
        and bl,1
        jz .p0
        or cl,0x20
.p0:    mov [B_PAL],cl
        mov ch,bl
        mov cl,0xFE
.three: mov bl,1                                ; attribute registers 1-3: (old AND CL) OR CH
.l:     call ac_rd
        and al,cl
        or al,ch
        mov bh,al
        call ac_wr
        inc bx
        cmp bl,4
        jb .l
.r:     ret

pixad:  ; CX column, DX row, BH page -> ES:DI and CL = bit position from the right, SI kind. AX, BX kept
        push ax
        push bx
        call vkind
        call gshift
        cmp si,K_CGA
        je .c
        push dx
        cmp si,K_256
        je .v
        mov ax,[B_COLS]
        mul dx
        mov di,ax
        movzx ax,bh
        mul word [B_PGSZ]
        add di,ax
        mov ax,cx
        shr ax,3
        add di,ax
        not cl
        and cl,7
        jmp .r
.v:     imul di,dx,320
        add di,cx
.r:     pop dx
        pop bx
        pop ax
        ret
.c:     mov di,dx
        shr di,1
        imul di,di,80
        test dl,1
        jz .c1
        add di,0x2000
.c1:    mov bx,cx
        not cl
        cmp byte [B_MODE],6
        je .c6
        shr bx,2
        and cl,3
        add cl,cl
        jmp .c2
.c6:    shr bx,3
        and cl,7
.c2:    add di,bx
        pop bx
        pop ax
        ret
f_wrpix: call pixad
        cmp si,K_TXT
        je .r
        cmp si,K_CGA
        je .c
        cmp si,K_256
        jne .p
        mov [es:di],al                          ; 256 colours: bit 7 is part of the colour, not XOR
.r:     ret
.p:     mov bl,al
        mov dx,0x3CE
        mov ah,1
        shl ah,cl
        mov al,8
        out dx,ax
        OUTI 5,2
        test bl,0x80
        jz .p1
        OUTI 3,0x18
.p1:    mov al,[es:di]
        mov [es:di],bl
        OUTI 3,0
        OUTI 5,0
        OUTI 8,0xFF
        ret
.c:     mov bl,al
        mov ah,1
        cmp byte [B_MODE],6
        je .c1
        mov ah,3
.c1:    and al,ah
        shl al,cl
        shl ah,cl
        test bl,0x80
        jnz .c2
        not ah
        and [es:di],ah
.c2:    xor [es:di],al
        ret
f_rdpix: call pixad
        cmp si,K_TXT
        je .r
        mov al,[es:di]
        cmp si,K_256
        je .s
        cmp si,K_CGA
        je .c
        mov dx,0x3CE
        mov bx,0x0304                           ; plane 3 first
.p:     mov ax,bx
        out dx,ax
        mov al,[es:di]
        shr al,cl
        shr al,1
        adc ch,ch
        sub bh,1
        jnc .p
        OUTI 4,0
        mov al,ch
        and al,15
.s:     mov rAL,al
.r:     ret
.c:     shr al,cl
        mov ah,1
        cmp byte [B_MODE],6
        je .c1
        mov ah,3
.c1:    and al,ah
        jmp .s

f_getmode: mov al,[B_INFO]
        and al,0x80
        or al,[B_MODE]
        mov rAL,al
        mov al,[B_COLS]
        mov rAH,al
        mov al,[B_PAGE]
        mov rBH,al
        ret

; ================================================================ 10: palette
f_pal:  cmp al,0x1B
        ja .r
        movzx si,al
        add si,si
        jmp [cs:si+.t]
.t:     dw .s0,.s1,.s2,.s3,.r,.r,.r,.s7,.s8,.s9,.r,.r,.r,.r,.r,.r
        dw .s10,.r,.s12,.s13,.r,.s15,.r,.s17,.s18,.s19,.s1a,.s1b
.r:     ret
.s1:    mov bl,0x11                             ; 01 border = BH
.s0:    cmp bl,0x14                             ; 00 register BL = BH
        ja .r
        jmp ac_wr
.s2:    push fs                                 ; 02 sixteen registers and the border from ES:DX
        mov si,rES
        mov fs,si
        mov si,dx
        mov bl,0
.s2l:   mov bh,[fs:si]
        inc si
        call ac_wr
        inc bx
        cmp bl,16
        jb .s2l
        mov bh,[fs:si]
        mov bl,0x11
        call ac_wr
        pop fs
        ret
.s3:    mov cl,bl                               ; 03 bit 7 of the attribute: BL 0 bright background, 1 blink
        mov bl,0x10
        call ac_rd
        and al,0xF7
        and cl,1
        shl cl,3
        or al,cl
        mov bh,al
        and byte [B_MSR],0xDF
        shl cl,2
        or [B_MSR],cl
        jmp ac_wr
.s8:    mov bl,0x11                             ; 08 read the border
.s7:    cmp bl,0x14                             ; 07 read a register
        ja .r
        call ac_rd
        mov rBH,al
        ret
.s9:    push fs
        mov si,rES
        mov fs,si
        mov si,dx
        mov bl,0
.s9l:   call ac_rd
        mov [fs:si],al
        inc si
        inc bx
        cmp bl,16
        jb .s9l
        mov bl,0x11
        call ac_rd
        mov [fs:si],al
        pop fs
        ret
.s10:   mov ax,dx                               ; 10 DAC register BX: DH red, CH green, CL blue
        mov dx,0x3C8
        mov al,bl
        out dx,al
        inc dx
        test byte [B_FLG],2
        mov al,ah
        jnz .s10g
        out dx,al
        mov al,ch
        out dx,al
        mov al,cl
        out dx,al
        ret
.s10g:  out dx,al
        mov al,ch
        out dx,al
        mov al,cl
        out dx,al
        mov cx,1
        jmp graysum
.s12:   push ds                                 ; 12 block of CX registers from BX on, from ES:DX
        mov si,rES
        mov ds,si
        mov si,dx
        mov al,bl
        mov dx,0x3C8
        out dx,al
        inc dx
        push bx
        push cx
        mov ax,cx
        add cx,cx
        add cx,ax
        rep outsb
        pop cx
        pop bx
        pop ds
        test byte [B_FLG],2
        jnz graysum
        ret
.s13:   mov cl,bl                               ; 13 BL 0: page size BH, BL 1: page BH
        push bx
        mov bl,0x10
        call ac_rd
        pop bx
        or cl,cl
        jnz .s13p
        and al,0x7F
        shl bh,7
        or al,bh
        mov bh,al
        mov bl,0x10
        jmp ac_wr
.s13p:  test al,0x80
        jnz .s13q
        shl bh,2
.s13q:  and bh,15
        mov bl,0x14
        jmp ac_wr
.s15:   mov al,bl                               ; 15 read DAC register BX
        mov dx,0x3C7
        out dx,al
        add dl,2
        in al,dx
        mov rDH,al
        in al,dx
        mov rCH,al
        in al,dx
        mov rCL,al
        ret
.s17:   mov ax,rES                              ; 17 read a block to ES:DX
        mov es,ax
        mov di,dx
        mov al,bl
        mov dx,0x3C7
        out dx,al
        add dl,2
        mov ax,cx
        add cx,cx
        add cx,ax
        rep insb
        ret
.s18:   mov dx,0x3C6                            ; 18, 19 DAC mask
        mov al,bl
        out dx,al
        ret
.s19:   mov dx,0x3C6
        in al,dx
        mov rBL,al
        ret
.s1a:   mov bl,0x10                             ; 1A colour page: BL size, BH page
        call ac_rd
        mov cl,al
        shr cl,7
        mov bl,0x14
        call ac_rd
        and al,15
        or cl,cl
        jnz .s1a1
        shr al,2
.s1a1:  mov rBL,cl
        mov rBH,al
        ret
.s1b:   ; 1B sum to grey: CX registers from BX on. Weights 30, 59, 11 %
graysum: jcxz .r
        pusha
.l:     push cx
        mov dx,0x3C7
        mov al,bl
        out dx,al
        add dl,2
        in al,dx
        mov ah,77
        mul ah
        mov cx,ax
        in al,dx
        mov ah,151
        mul ah
        add cx,ax
        in al,dx
        mov ah,28
        mul ah
        add cx,ax
        add cx,0x80
        dec dx
        mov al,bl
        out dx,al
        inc dx
        mov al,ch
        cmp al,0x3F
        jbe .m
        mov al,0x3F
.m:     out dx,al
        out dx,al
        out dx,al
        inc bx
        pop cx
        loop .l
        popa
.r:     ret

; ================================================================ 11: fonts
f_font: mov ah,al
        and ah,0x0F
        cmp al,0x15
        jae .gfx
        cmp ah,3
        je .spec
        cmp ah,4
        ja .r
        cmp ah,0
        jne .rom
        mov si,rES                              ; 00, 10: the caller's glyphs at ES:BP
        mov es,si
        mov si,rBP
        jmp .load
.rom:   push cs
        pop es
        mov cx,256
        xor dx,dx
        mov bh,14
        mov si,font14
        cmp ah,1
        je .load
        mov bh,8
        mov si,font8
        cmp ah,2
        je .load
        mov bh,16
        mov si,font16
.load:  push ax
        call loadfont
        pop ax
        test al,0x10
        jz .r
        ; ---- 10-14: the screen follows the new height
        movzx cx,bh
        mov [B_CHH],cx
        mov dx,[B_CRTC]
        mov al,9
        out dx,al
        inc dx
        in al,dx
        and al,0xE0
        dec bh
        or al,bh
        out dx,al
        inc bh
        call lines                              ; AX = 200, 350, 400
        push ax
        xor dx,dx
        div cx
        dec ax
        mov [B_ROWS],al
        inc ax
        push ax
        mul cx                                  ; shown lines: whole rows only
        pop cx
        pop bx
        cmp bx,200
        jne .v
        add ax,ax
.v:     dec ax
        mov dx,[B_CRTC]
        mov ah,al
        mov al,0x12
        out dx,ax
        mov ax,[B_COLS]
        mul cx
        add ax,ax
        add ax,0x7FF                            ; page size in steps of 2 KB
        and ax,0xF800
        mov [B_PGSZ],ax
        mov cx,0x0607
        jmp setshape
.r:     ret
.spec:  mov dx,0x3C4                            ; 03: block specifier
        OUTI 0,1
        mov ah,bl
        mov al,3
        out dx,ax
        OUTI 0,3
        ret
.gfx:   sub al,0x20
        jb .r
        push 0
        pop es
        mov si,rES
        jne .g1
        mov di,rBP
        mov [es:0x1F*4],di                      ; 20: INT 1Fh
        mov [es:0x1F*4+2],si
        ret
.g1:    cmp al,0x10
        je .info
        cmp al,4
        ja .r
        mov di,rBP
        cmp al,1
        je .g2                                  ; 21: the caller's font, CX bytes a character
        push cs
        pop si
        mov cx,14
        mov di,font14
        cmp al,2
        je .g2
        mov cx,8
        mov di,font8
        cmp al,3
        je .g2
        mov cx,16
        mov di,font16
.g2:    mov [es:0x43*4],di
        mov [es:0x43*4+2],si
        mov [B_CHH],cx
        mov al,dl                               ; rows: BL 0 = DL, 1 = 14, 2 = 25, 3 = 43
        or bl,bl
        jz .g3
        mov al,14
        cmp bl,1
        je .g3
        mov al,43
        cmp bl,3
        je .g3
        mov al,25
.g3:    dec al
        mov [B_ROWS],al
        ret
.info:  mov ax,[B_CHH]
        mov rCX,ax
        mov al,[B_ROWS]
        mov rDL,al
        cmp bh,7
        ja .r
        cmp bh,1
        ja .i2
        mov di,0x1F*4
        jb .i1
        mov di,0x43*4
.i1:    les di,[es:di]
        mov rBP,di
        mov rES,es
        ret
.i2:    movzx si,bh
        add si,si
        mov si,[cs:si+.ptr-4]
        mov rBP,si
        mov rES,cs
        ret
.ptr:   dw font14,font8,font8+1024,nofont,font16,nofont
nofont: db 0                                    ; there are no 9-dot glyphs: every character is eight dots wide on this machine
lines:  ; scan lines of the present mode, 200-line modes counted once -> AX
        push bx
        push dx
        mov dx,[B_CRTC]
        mov al,7
        out dx,al
        inc dx
        in al,dx
        mov bl,al                               ; bits 1 and 6: bits 8 and 9 of the last line shown
        shr bl,1
        and bl,1
        shr al,5
        and al,2
        or bl,al
        dec dx
        mov al,9
        out dx,al
        inc dx
        in al,dx
        mov bh,al
        dec dx
        mov al,0x12
        out dx,al
        inc dx
        in al,dx
        mov ah,bl
        mov dx,ax
        mov ax,200
        test bh,0x80
        jnz .x
        cmp byte [B_MODE],0x13
        je .x
        mov ax,350
        cmp dx,380
        jb .x
        mov ax,400
        cmp dx,464
        jb .x
        mov ax,480
.x:     pop dx
        pop bx
        ret

; ================================================================ 12: switches
f_misc: cmp bl,0x10
        je .i10
        mov cl,bl
        sub cl,0x30
        jb .r
        cmp cl,6
        ja .r
        movzx si,cl
        add si,si
        jmp [cs:si+.t]
.t:     dw .i30,.i31,.i32,.i33,.i34,.i35,.i36
.i10:   mov ax,[B_CRTC]                         ; 10: BH 0 colour or 1 mono, BL 3 = 256 KB, CH feature bits, CL switches
        mov bh,0
        cmp al,0xD4
        je .c
        inc bh
.c:     mov rBH,bh
        mov rBL,3
        mov al,[B_SW]
        mov ah,al
        shr ah,4
        and al,15
        mov rCL,al
        mov rCH,ah
.r:     ret
.i30:   cmp al,2                                ; 30: lines of the text modes from the next mode set on
        ja .r
        mov ah,[B_FLG]
        and ah,0x6F
        mov bl,[B_SW]
        and bl,0xF0
        cmp al,1
        ja .l4
        je .l3
        or ah,0x80
        or bl,8
        jmp .l
.l4:    or ah,0x10
.l3:    or bl,9
.l:     mov [B_FLG],ah
        mov [B_SW],bl
        jmp .ok
.i31:   mov ah,8                                ; 31: load the palette at a mode set, AL 0 = yes
        jmp .flag
.i33:   mov ah,2                                ; 33: sum to grey, AL 0 = yes
        xor al,1
.flag:  cmp al,1
        ja .r
        mov bl,[B_FLG]
        not ah
        and bl,ah
        not ah
        or al,al
        jz .f0
        or bl,ah
.f0:    mov [B_FLG],bl
        jmp .ok
.i32:   mov ah,al                               ; 32: CPU access to video memory, AL 0 = on
        cmp al,1
        ja .r
        mov dx,0x3CC
        in al,dx
        and al,0xFD
        or ah,ah
        jnz .w
        or al,2
.w:     mov dl,0xC2
        out dx,al
        jmp .ok
.i34:   cmp al,1                                ; 34: cursor emulation, AL 0 = on
        ja .r
        and byte [B_INFO],0xFE
        or [B_INFO],al
        jmp .ok
.i36:   cmp al,1                                ; 36: AL 1 = screen off
        ja .r
        mov ah,al
        shl ah,5
        mov dx,0x3C4
        mov al,1
        out dx,al
        inc dx
        in al,dx
        and al,0xDF
        or al,ah
        out dx,al
.i35:
.ok:    mov rAL,0x12
        ret

; ================================================================ 1A-1C
f_dcc:  cmp al,1
        ja .r
        je .w
        mov al,2                                ; 00: BL active display, BH the other
        cmp byte [B_DCC],0
        je .z
        mov al,8
.z:     mov rBL,al
        mov rBH,0
        jmp .ok
.w:     mov al,0
        cmp bl,8
        jne .w1
        mov al,2
.w1:    mov [B_DCC],al
.ok:    mov rAL,0x1A
.r:     ret

f_state: or bx,bx
        jnz .r
        mov ax,rES
        mov es,ax
        push di
        mov ax,stat                             ; 00 the table of what is supported
        stosw
        mov ax,cs
        stosw
        mov si,B_MODE                           ; 04 mode ... 21 CGA palette, as in the data area
        mov cx,30
        rep movsb
        mov al,[B_ROWS]                         ; 22 rows, 23 height
        inc al
        stosb
        mov ax,[B_CHH]
        stosw
        mov ax,8                                ; 25 displays
        stosw
        call vkind
        mov ax,16                               ; 27 colours
        cmp byte [B_MODE],0x13
        jne .c1
        mov ax,256
.c1:    cmp byte [B_MODE],4
        je .c4
        cmp byte [B_MODE],5
        je .c4
        cmp byte [B_MODE],6
        je .c2
        cmp byte [B_MODE],0x11
        je .c2
        cmp byte [B_MODE],0x0F
        je .c0
        cmp byte [B_MODE],7
        jne .co
.c0:    mov ax,0
        jmp .co
.c2:    mov ax,2
        jmp .co
.c4:    mov ax,4
.co:    stosw
        mov ax,0x8000                           ; 29 pages
        cmp si,K_PLN
        ja .p1
        mov cx,[B_PGSZ]
        jcxz .p1
        cmp si,K_CGA
        je .p1
        xor dx,dx                               ; 32 KB of text or 64 KB a plane
        jb .pd
        inc dx
        xor ax,ax
.pd:    div cx
        cmp ax,8
        jbe .p
        mov ax,8
        jmp .p
.p1:    mov ax,1
.p:     stosb
        call lines                              ; 2A scan lines: 0 200, 1 350, 2 400, 3 480
        mov bl,0
        cmp ax,200
        je .s
        inc bx
        cmp ax,350
        je .s
        inc bx
        cmp ax,400
        je .s
        inc bx
.s:     mov al,bl
        stosb
        mov ax,0                                ; 2B, 2C font blocks
        stosw
        mov al,[B_FLG]                          ; 2D flags
        mov ah,0x01
        test byte [B_INFO],1
        jnz .e
        or ah,0x10
.e:     test al,2
        jz .e1
        or ah,2
.e1:    mov al,ah
        stosb
        xor ax,ax
        stosb
        stosw
        mov al,3                                ; 31 256 KB
        stosb
        mov cx,14
        mov al,0
        rep stosb
        pop di
        mov rAL,0x1B
.r:     ret

; 1C: AL 0 size, 1 save, 2 restore. CX bits: 0 registers, 1 data area, 2 colours. ES:BX buffer
f_save: cmp al,2
        ja f_state.r
        mov rAL,0x1C
        and cx,7
        or al,al
        jnz .go
        mov ax,63
        test cl,1
        jz .z1
        add ax,64
.z1:    test cl,2
        jz .z2
        add ax,96
.z2:    test cl,4
        jz .z3
        add ax,772
.z3:    shr ax,6
        mov rBX,ax
        ret
.go:    mov di,bx
        mov si,rES
        mov es,si
        cmp al,2
        je .rest
        test cl,1
        jz .s2
        push cx
        mov dx,0x3C4                            ; 5 sequencer, misc, 25 CRTC, 20 attribute, 9 graphics
        mov cx,5
        call .rds
        mov dx,0x3CC
        insb
        mov dx,[B_CRTC]
        mov cx,25
        call .rds
        mov bl,0
.sa:    call ac_rd
        stosb
        inc bx
        cmp bl,20
        jb .sa
        mov dx,0x3CE
        mov cx,9
        call .rds
        add di,4
        pop cx
.s2:    test cl,2
        jz .s4
        push cx
        mov si,B_MODE
        mov cx,30
        rep movsb
        mov si,B_ROWS
        mov cx,7
        rep movsb
        push ds
        push 0
        pop ds
        mov si,0x1F*4
        movsd
        mov si,0x43*4
        movsd
        pop ds
        add di,96-45
        pop cx
.s4:    test cl,4
        jz .r
        mov dx,0x3C6
        insb
        mov al,0
        inc dx
        out dx,al
        add dl,2
        mov cx,768
        rep insb
.r:     ret
.rds:   mov ah,0
.rd:    mov al,ah
        out dx,al
        inc dx
        in al,dx
        stosb
        dec dx
        inc ah
        loop .rd
        ret
.rest:  mov si,di
        test cl,2                               ; the data area first: it holds the CRTC address
        jz .t1
        push cx
        push si
        test cl,1
        jz .t0
        add si,64
.t0:    push ds
        push es
        push ds
        pop es
        pop ds
        mov di,B_MODE
        mov cx,30
        rep movsb
        mov di,B_ROWS
        mov cx,7
        rep movsb
        push 0
        pop es
        mov di,0x1F*4
        movsd
        mov di,0x43*4
        movsd
        push ds
        pop es
        pop ds
        pop si
        pop cx
.t1:    test cl,1
        jz .t2
        push cx
        mov dx,0x3C4
        OUTI 0,1
        mov cx,5
        push si
        call .wrs
        pop si
        add si,5
        mov dx,0x3C2
        es lodsb
        out dx,al
        mov dx,0x3C4
        OUTI 0,3
        mov dx,[B_CRTC]
        OUTI 0x11,0
        mov cx,25
        call .wrs
        mov bl,0
.ta:    es lodsb
        mov bh,al
        call ac_wr
        inc bx
        cmp bl,20
        jb .ta
        mov dx,0x3CE
        mov cx,9
        call .wrs
        add si,4
        pop cx
.t2:    test cl,2
        jz .t3
        add si,96
.t3:    test cl,4
        jz .r
        mov dx,0x3C6
        es lodsb
        out dx,al
        add dl,2
        mov al,0
        out dx,al
        inc dx
        mov cx,768
        es rep outsb
        ret
.wrs:   mov bl,0
.wr:    mov al,bl
        mov ah,[es:si]
        inc si
        out dx,ax
        inc bx
        loop .wr
        ret

; ================================================================ power-on
init:   pushad
        push ds
        push es
        push 0
        pop es
        push 0x40
        pop ds
        mov ax,cs
        shl eax,16
        mov ax,int10
        mov [es:0x10*4],eax
        mov ax,font8+1024
        mov [es:0x1F*4],eax
        mov ax,font8
        mov [es:0x43*4],eax
        mov ax,int10
        mov [es:0x42*4],eax
        mov [es:0x6D*4],eax
        mov byte [B_INFO],0x60                  ; 256 KB, cursor emulation on
        mov byte [B_SW],0xF9
        mov byte [B_FLG],0x11                   ; VGA, 400-line text
        mov byte [B_DCC],2
        mov ax,savet
        mov [B_SAVE],eax
        mov dx,0x3C3                            ; wake the card
        mov al,1
        out dx,al
        mov dx,0x3C2
        mov al,0x67
        out dx,al
        mov ax,3
        int 0x10
        pop es
        pop ds
        popad
        retf

        align 16
font8:  incbin "font8.bin"
font14: incbin "font14.bin"
font16: incbin "font16.bin"
used    equ $-$$
        times SIZE-1-($-$$) db 0
        db 0                                    ; checksum, set by mkrom.py
