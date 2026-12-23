; kbd.inc: INT 9 (keyboard interrupt) and INT 16h. The buffer holds the codes of the 101-key BIOS: keys that the old functions
; must not see carry F0h or E0h in the low byte, as in the IBM AT and PS/2 BIOSes.
N       equ 0xFFFF                              ; no code
int09:  ENTRY
        in al,0x60
        mov ah,0x4F                             ; INT 15h/4Fh may change or swallow the key
        stc
        int 0x15
        jnc .eoi
        cli
        cmp al,0xE0
        je .e0
        cmp al,0xE1
        je .e1
        cmp al,0xFA                             ; answers of the keyboard, not keys
        je .eoi
        cmp al,0xFE
        je .eoi
        mov bl,al
        and bl,0x7F                             ; BL key, BH 80h = released
        mov bh,al
        and bh,0x80
        test byte [B_KB3],1
        jnz .pause
        mov cl,[B_KB3]                          ; CL bit 1: E0 prefix
        and byte [B_KB3],0xFD
        test cl,2
        jz .nofake
        cmp bl,0x2A                             ; the keyboard's own shift codes around the grey keys
        je .eoi
        cmp bl,0x36
        je .eoi
.nofake: mov dl,1                               ; ---- shift keys
        cmp bl,0x36
        je .shift
        inc dx
        cmp bl,0x2A
        je .shift
        cmp bl,0x1D
        je .ctrl
        cmp bl,0x38
        je .alt
        cmp bl,0x54
        je .sysrq
        test bh,bh
        jnz .up
        test byte [B_SH2],8                     ; paused: the key only ends the pause
        jz .down
        cmp bl,0x45
        je .eoi
        and byte [B_SH2],0xF7
        jmp .eoi
.down:  mov ch,0x40
        cmp bl,0x3A
        je .lock
        shr ch,1
        cmp bl,0x45
        je .num
        shr ch,1
        cmp bl,0x46
        je .scroll
        cmp bl,0x37
        jne .k0
        test cl,2
        jnz .prt
.k0:    cmp bl,0x53
        jne .k1
        mov al,[B_SH]
        and al,0x0C
        cmp al,0x0C
        je .reset
.k1:    call code                               ; AX = code
        cmp bl,0x52
        jne .k2
        cmp al,'0'                              ; Ins also toggles its state, unless it was typed as 0
        je .k2
        test byte [B_SH],8
        jnz .k2
        test byte [B_SH2],0x80
        jnz .k2
        xor byte [B_SH],0x80
        or byte [B_SH2],0x80
.k2:    cmp ax,N
        je .eoi
.put:   call store
.eoi:   mov al,0x20
        out 0x20,al
        LEAVE_
.e0:    or byte [B_KB3],2
        jmp .eoi
.e1:    or byte [B_KB3],1
        jmp .eoi
.pause: ; E1 1D 45 E1 9D C5
        cmp bl,0x1D
        je .eoi
        and byte [B_KB3],0xFE
        cmp al,0x45
        jne .eoi
.hold:  or byte [B_SH2],8
        mov al,0x20
        out 0x20,al
.hold1: sti
        hlt
        test byte [B_SH2],8
        jnz .hold1
        LEAVE_
.up:    mov ch,0x40                             ; releases that matter
        cmp bl,0x3A
        je .rel
        shr ch,1
        cmp bl,0x45
        je .rel
        shr ch,1
        cmp bl,0x46
        je .rel
        mov ch,0x80
        cmp bl,0x52
        jne .eoi
.rel:   not ch
        and [B_SH2],ch
        jmp .eoi
.shift: ; DL = bit
        or bh,bh
        jnz .shu
        or [B_SH],dl
        jmp .eoi
.shu:   not dl
        and [B_SH],dl
        jmp .eoi
.ctrl:  mov dx,0x0104                           ; DL bit in 17h, DH bit in 18h
        mov ch,4                                ; bit in 96h for the right key
        jmp .ca
.alt:   mov dx,0x0208
        mov ch,8
.ca:    or bh,bh
        jnz .cau
        or [B_SH],dl
        test cl,2
        jnz .car
        or [B_SH2],dh
        jmp .eoi
.car:   or [B_KB3],ch
        jmp .eoi
.cau:   test cl,2
        jnz .cbr
        not dh
        and [B_SH2],dh
        not dh
        jmp .cb
.cbr:   not ch
        and [B_KB3],ch
        not ch
.cb:    test [B_SH2],dh                         ; the other one may still be down
        jnz .eoi
        test [B_KB3],ch
        jnz .eoi
        not dl
        and [B_SH],dl
        cmp bl,0x38
        jne .eoi
        mov ax,0                                ; Alt released: the number typed on the keypad
        xchg al,[B_ALTN]
        or al,al
        jz .eoi
        jmp .put
.sysrq: mov ax,0x8500
        or byte [B_SH2],4
        or bh,bh
        jz .sr
        and byte [B_SH2],0xFB
        inc ax
.sr:    push ax
        mov al,0x20
        out 0x20,al
        pop ax
        sti
        int 0x15
        LEAVE_
.num:   test byte [B_SH],4                      ; Ctrl-NumLock is Pause on the old keyboard
        jz .lock
        test cl,2
        jz .hold
.lock:  test [B_SH2],ch                         ; toggle on the first make only
        jnz .eoi
        or [B_SH2],ch
        xor [B_SH],ch
        mov al,[B_SH]
        shr al,4
        and al,7
        and byte [B_KB4],0xF8
        or [B_KB4],al
        jmp .eoi
.scroll: test byte [B_SH],4                     ; Ctrl-Break
        jz .lock
        mov byte [B_BRK],0x80
        mov ax,[B_KBS]
        mov [B_HEAD],ax
        mov [B_TAIL],ax
        int 0x1B
        xor ax,ax
        jmp .put
.prt:   mov ax,0x7200
        test byte [B_SH],4
        jnz .put
        mov al,0x20
        out 0x20,al
        sti
        int 0x05
        LEAVE_
.reset: mov word [B_WARM],0x1234
        mov al,0xFE                             ; the keyboard controller pulls the reset line
        out 0x64,al
        jmp $

store:  ; AX -> buffer. Lost when it is full
        mov di,[B_TAIL]
        mov si,di
        inc di
        inc di
        cmp di,[B_KBE]
        jb .w
        mov di,[B_KBS]
.w:     cmp di,[B_HEAD]
        je .full
        mov [si],ax
        mov [B_TAIL],di
        mov ax,0x9102
        int 0x15
        clc
        ret
.full:  stc
        ret

code:   ; BL key, CL bit 1 E0 prefix -> AX, or N
        mov dl,[B_SH]
        test cl,2
        jnz .grey
        cmp bl,0x47
        jb .main
        cmp bl,0x53
        jbe .pad
.main:  cmp bl,0x58
        ja .none
        movzx si,bl
        shl si,3
        add si,keytab
        test dl,8
        jnz .a
        test dl,4
        jnz .c
        mov al,dl
        and al,3
        setnz al
        test dl,0x40                            ; Caps Lock turns the shift around, for letters
        jz .s
        mov ah,[cs:si]
        cmp ah,'a'
        jb .s
        cmp ah,'z'
        ja .s
        xor al,1
.s:     or al,al
        jz .t
        inc si
        inc si
        jmp .t
.c:     add si,4
        jmp .t
.a:     add si,6
.t:     mov ax,[cs:si]
        ret
.none:  mov ax,N
        ret
.pad:   ; numeric keypad
        movzx si,bl
        test dl,8
        jz .p1
        mov al,[cs:si+padch-0x47]               ; Alt: digits make a character code
        sub al,'0'
        jb .pa
        cmp al,9
        ja .pa
        mov ah,[B_ALTN]
        xchg al,ah
        mov dh,10
        mov ch,ah
        mul dh
        add al,ch
        mov [B_ALTN],al
        jmp .none
.pa:    mov ah,0x4A                             ; Alt - and +
        cmp bl,ah
        je .pf
        mov ah,0x4E
        cmp bl,ah
        jne .none
.pf:    mov al,0xF0
        ret
.p1:    test dl,4
        jz .p2
        mov ah,[cs:si+padct-0x47]
        mov al,0
        ret
.p2:    mov ah,bl
        mov al,[cs:si+padch-0x47]
        cmp bl,0x4A
        je .pr
        cmp bl,0x4E
        je .pr
        test dl,0x20                            ; Num Lock, turned around by shift
        setnz dh
        test dl,3
        jz .p3
        xor dh,1
.p3:    or dh,dh
        jnz .pr
        mov al,0
        cmp bl,0x4C
        jne .pr
        mov al,0xF0
.pr:    ret
.grey:  ; keys with the E0 prefix
        cmp bl,0x1C
        je .gent
        cmp bl,0x35
        je .gsl
        cmp bl,0x47
        jb .none
        cmp bl,0x53
        ja .none
        movzx si,bl
        mov ah,bl
        mov al,0xE0
        test dl,8
        jnz .ga
        test dl,4
        jz .pr
        mov ah,[cs:si+padct-0x47]
        ret
.ga:    add ah,0x50                             ; Alt: 97h for Home and so on
        mov al,0
        ret
.gent:  mov ax,0xA600
        test dl,8
        jnz .pr
        mov ax,0xE00A
        test dl,4
        jnz .pr
        mov al,0x0D
        ret
.gsl:   mov ax,0xA400
        test dl,8
        jnz .pr
        mov ax,0x9500
        test dl,4
        jnz .pr
        mov ax,0xE02F
        ret
padch:  db "789-456+1230."
padct:  db 0x77,0x8D,0x84,0x8E,0x73,0x8F,0x74,0x90,0x75,0x91,0x76,0x92,0x93
        align 2
; key: plain, shift, Ctrl, Alt
%macro  LET 2                                   ; a row of letters: first scan code, letters
 %assign %%i 0
 %strlen %%n %2
 %rep %%n
  %substr %%c %2 %%i+1
  %assign %%k %1+%%i
        dw %%k<<8|%%c, %%k<<8|(%%c-32), %%k<<8|(%%c-96), %%k<<8
  %assign %%i %%i+1
 %endrep
%endmacro
%macro  FKEY 2
 %assign %%i 0
 %rep %2
        dw (%1+%%i)<<8,(0x54+%1-0x3B+%%i)<<8,(0x5E+%1-0x3B+%%i)<<8,(0x68+%1-0x3B+%%i)<<8
  %assign %%i %%i+1
 %endrep
%endmacro
keytab: dw N,N,N,N
        dw 0x011B,0x011B,0x011B,0x01F0
        dw 0x0231,0x0221,N,0x7800,      0x0332,0x0340,0x0300,0x7900, 0x0433,0x0423,N,0x7A00, 0x0534,0x0524,N,0x7B00, 0x0635,0x0625,N,0x7C00
        dw 0x0736,0x075E,0x071E,0x7D00, 0x0837,0x0826,N,0x7E00,      0x0938,0x092A,N,0x7F00, 0x0A39,0x0A28,N,0x8000, 0x0B30,0x0B29,N,0x8100
        dw 0x0C2D,0x0C5F,0x0C1F,0x8200, 0x0D3D,0x0D2B,N,0x8300,      0x0E08,0x0E08,0x0E7F,0x0EF0, 0x0F09,0x0F00,0x9400,0xA500
        LET 0x10,"qwertyuiop"
        dw 0x1A5B,0x1A7B,0x1A1B,0x1AF0, 0x1B5D,0x1B7D,0x1B1D,0x1BF0, 0x1C0D,0x1C0D,0x1C0A,0x1CF0, N,N,N,N
        LET 0x1E,"asdfghjkl"
        dw 0x273B,0x273A,N,0x27F0, 0x2827,0x2822,N,0x28F0, 0x2960,0x297E,N,0x29F0, N,N,N,N, 0x2B5C,0x2B7C,0x2B1C,0x2BF0
        LET 0x2C,"zxcvbnm"
        dw 0x332C,0x333C,N,0x33F0, 0x342E,0x343E,N,0x34F0, 0x352F,0x353F,N,0x35F0, N,N,N,N, 0x372A,0x372A,0x9600,0x37F0, N,N,N,N
        dw 0x3920,0x3920,0x3920,0x3920, N,N,N,N
        FKEY 0x3B,10
        times (0x56-0x45)*4 dw N
        dw 0x565C,0x567C,N,N, 0x8500,0x8700,0x8900,0x8B00, 0x8600,0x8800,0x8A00,0x8C00
%if ($-keytab)!=0x59*8
 %error "key table"
%endif

; ================================================================ INT 16h
int16:  TR 0x16
        sti
        ENTRY
        cmp ah,0x12
        ja .r
        movzx si,ah
        add si,si
        jmp [cs:si+.t]
.t:     dw .get,.peek,.sh,.ok3,.r,.put,.r,.r,.r,.r,.r,.r,.r,.r,.r,.r,.get,.peek,.shx
.ok3:                                           ; 03: the port cannot send, so the repeat rate stays
.r:     LEAVE_
.get:   cli                                     ; 00, 10
        call .next
        jnz .g1
        sti
        hlt
        mov ah,rAH
        jmp .get
.g1:    call .drop
        mov rAX,ax
        LEAVE_
.peek:  cli                                     ; 01, 11: ZF = 1 when there is nothing
        call .next
        jnz .p1
        or rFL,0x40
        LEAVE_
.p1:    mov rAX,ax
        and rFL,0xBF
        LEAVE_
.next:  ; AH 0 or 1 = old functions. -> AX code, ZF = 1 when the buffer is empty. Old functions drop the new keys
        mov cl,ah
.n0:    mov si,[B_HEAD]
        cmp si,[B_TAIL]
        je .e
        mov ax,[si]
        cmp cl,0x10
        jae .new
        cmp al,0xF0
        je .old0
        cmp ah,0xE0                             ; the grey Enter and slash look like the others
        jne .o1
        mov ah,0x1C
        cmp al,'/'
        jne .hit
        mov ah,0x35
        jmp .hit
.o1:    cmp al,0xE0
        jne .o2
        or ah,ah
        jz .hit
        mov al,0
.o2:    cmp ah,0x84
        jbe .hit
        call .drop
        jmp .n0
.old0:  or ah,ah
        jz .hit
        call .drop
        jmp .n0
.new:   cmp al,0xF0
        jne .hit
        or ah,ah
        jz .hit
        mov al,0
.hit:   or si,si                                ; ZF = 0
.e:     ret
.drop:  push si
        mov si,[B_HEAD]
        inc si
        inc si
        cmp si,[B_KBE]
        jb .d
        mov si,[B_KBS]
.d:     mov [B_HEAD],si
        pop si
        ret
.sh:    mov al,[B_SH]
        mov rAL,al
        LEAVE_
.put:   cli                                     ; 05: CX into the buffer
        mov ax,cx
        call store
        setc al
        mov rAL,al
        LEAVE_
.shx:   mov al,[B_SH]
        mov ah,[B_SH2]
        mov cl,ah
        and ax,0x73FF
        and cl,4
        shl cl,5
        or ah,cl
        mov cl,[B_KB3]
        and cl,0x0C
        or ah,cl
        mov rAX,ax
        LEAVE_
