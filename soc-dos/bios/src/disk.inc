; disk.inc: INT 13h for one fixed disk (80h). On the machine it is the SD card; in the -DPC build an ATA disk.
; disk_read, disk_write: EAX = first sector, CX = count, ES:DI = buffer (normalized here) -> CF, AH = error code
int13:  TR 0x13
        sti
        ENTRY
        cmp dl,0x80
        jne .drv
        cmp ah,0x18
        ja .edd
        movzx si,ah
        add si,si
        jmp [cs:si+.t]
.t:     dw .f0,.f1,.f2,.f3,.f4,.no,.no,.no,.f8,.f0,.no,.no,.fc,.f0,.no,.no,.f0,.f0,.no,.no,.f0,.f15,.no,.no,.no
.drv:   cmp ah,0x15                             ; other drives: none
        je .n15
        cmp ah,8
        jne .no
        test dl,0x80
        jnz .no
        xor ax,ax                               ; diskettes: function 8 answers "none" for them
        mov rBX,ax
        mov rCX,ax
        mov rDX,ax
        mov rAX,ax
        and rFL,0xFE
        LEAVE_
.n15:   mov rAH,0
        and rFL,0xFE
        LEAVE_
.no:    mov ah,1
.err:   mov [B_HDST],ah
        mov rAH,ah
        or rFL,1
        LEAVE_
.end:   jc .err
.ok:    mov ah,0
        mov [B_HDST],ah
        mov rAH,ah
        and rFL,0xFE
        LEAVE_
.f0:    cmp byte [X_TYPE],0                     ; reset, ready, recalibrate: is there a card?
        jne .ok
        mov ah,0xAA
        jmp .err
.f1:    mov ah,[B_HDST]
        mov rAH,ah
        and rFL,0xFE
        or ah,ah
        jz .f1r
        or rFL,1
.f1r:   LEAVE_
.f2:    call chs
        jc .err
        mov di,bx
        call disk_read
        jmp .end
.f3:    call chs
        jc .err
        mov di,bx
        call disk_write
        jmp .end
.fc:    mov al,1                                ; seek
.f4:    call chs                                ; verify: the address is checked, the data is not read
        jmp .end
.f8:    cmp byte [X_TYPE],0
        je .no
        mov cx,[X_CYL]
        dec cx
        xchg cl,ch
        shl cl,6
        or cl,SPT
        mov rCX,cx
        mov rDX,(HEADS-1)<<8|1
        mov rBL,0
        mov rAL,0
        jmp .ok
.f15:   cmp byte [X_TYPE],0
        je .n15
        mov eax,[X_SECS]
        mov rDX,ax
        shr eax,16
        mov rCX,ax
        mov rAH,3
        mov byte [B_HDST],0
        and rFL,0xFE
        LEAVE_
        ; ---- EDD functions with linear addresses
.edd:   cmp ah,0x41
        jb .no
        je .x41
        cmp ah,0x44
        jbe .xrw
        cmp ah,0x47
        je .xseek
        cmp ah,0x48
        jne .no
        cmp byte [X_TYPE],0                     ; 48: drive parameters to DS:SI
        je .no
        mov si,rSI
        mov ax,rDS
        mov es,ax
        cmp word [es:si],26
        jb .no
        mov word [es:si],26
        mov word [es:si+2],2                    ; geometry valid
        movzx eax,word [X_CYL]
        mov [es:si+4],eax
        mov dword [es:si+8],HEADS
        mov dword [es:si+12],SPT
        mov eax,[X_SECS]
        mov [es:si+16],eax
        mov dword [es:si+20],0
        mov word [es:si+24],512
        jmp .ok
.x41:   cmp bx,0x55AA
        jne .no
        mov rBX,0xAA55
        mov rCX,1
        mov byte [B_HDST],0
        mov rAH,0x01
        and rFL,0xFE
        LEAVE_
.xseek: mov dh,1
        jmp .x0
.xrw:   mov dh,0
.x0:    mov dl,ah
        mov si,rSI                              ; packet at DS:SI
        mov ax,rDS
        push ds
        mov ds,ax
        mov cx,[si+2]
        les di,[si+4]
        mov eax,[si+8]
        mov ebx,[si+12]
        pop ds
        or ebx,ebx
        jnz .xbad
        or dh,dh
        jz .x1
        mov cx,1
.x1:    movzx ebx,cx
        add ebx,eax
        jc .xbad
        cmp ebx,[X_SECS]
        ja .xbad
        cmp dl,0x42
        je .xr
        cmp dl,0x43
        jne .ok                                 ; verify, seek
        call disk_write
        jmp .end
.xr:    call disk_read
        jmp .end
.xbad:  mov ah,4
        jmp .err

chs:    ; CX, DH = address, AL = count -> EAX = sector, CX = count. CF = 1 and AH = 4 when outside. BX and ES kept
        push bx
        movzx ebx,ch
        mov bh,cl
        shr bh,6                                ; EBX = cylinder
        cmp bx,[X_CYL]
        jae .bad
        cmp dh,HEADS
        jae .bad
        movzx si,al
        movzx edx,dh
        imul ebx,ebx,HEADS
        add ebx,edx
        imul ebx,ebx,SPT
        and cx,63
        jz .bad
        movzx eax,cx
        lea eax,[eax+ebx-1]
        mov cx,si
        jcxz .bad1
        movzx edx,cx
        add edx,eax
        cmp edx,[X_SECS]
        ja .bad
        pop bx
        clc
        ret
.bad1:  pop bx
        mov ah,1
        stc
        ret
.bad:   pop bx
        mov ah,4
        stc
        ret

norm:   ; ES:DI -> the same address with DI < 16
        push ax
        push bx
        mov ax,di
        shr ax,4
        mov bx,es
        add ax,bx
        mov es,ax
        and di,15
        pop bx
        pop ax
        ret

disk_init: ; find the disk, fill the data area. DS = 40h
        call dev_init                           ; AL type, EDX sectors
        mov [X_TYPE],al
        mov [X_SECS],edx
        mov byte [B_HDN],0
        or al,al
        jz .r
        mov byte [B_HDN],1
        mov eax,edx
        xor edx,edx
        mov ecx,HEADS*SPT
        div ecx
        cmp eax,1024
        jbe .c
        mov ax,1024
.c:     mov [X_CYL],ax
        mov di,X_HDT                            ; parameter table for INT 41h
        mov [di],ax
        mov byte [di+2],HEADS
        mov word [di+5],-1
        mov byte [di+8],8
        mov [di+12],ax
        mov byte [di+14],SPT
        push es
        push 0
        pop es
        mov word [es:0x41*4],X_HDT
        mov word [es:0x41*4+2],0x40
        pop es
.r:     ret
disk_say:
        mov si,s_dsk
        call puts
        mov si,s_nod
        cmp byte [X_TYPE],0
        je .l
        mov eax,[X_SECS]
        shr eax,11
        call dec32
        mov si,s_mb
        call puts
        cmp byte [X_TYPE],2
        jne .h
        mov si,s_hc
        call puts
.h:     cmp byte [X_HS],0
        je .n
        mov si,s_hs
.l:     call puts
.n:     mov si,s_crlf
        jmp puts

%ifndef PC
; ================================================================ SD card
dev_init: ; -> AL type, EDX sectors
        push bx
        push di
        push es
        mov byte [X_HS],0
        call sd_init
        xor edx,edx
        or al,al
        jz .r
        mov bl,al
        sub sp,18
        mov di,sp
        push ss
        pop es
        SDSEL
        xor edx,edx                             ; CMD9: capacity
        mov al,0x49
        call sd_cmd
        or al,al
        jnz .bad
        call sd_token
        jc .bad
        push di
        mov cx,18
.c:     call sd_in
        stosb
        loop .c
        pop di
        test byte [es:di],0x40
        jz .v1
        movzx edx,byte [es:di+7]                ; version 2: (C_SIZE + 1) * 1024 sectors
        and dl,0x3F
        shl edx,16
        mov dh,[es:di+8]
        mov dl,[es:di+9]
        inc edx
        shl edx,10
        jmp .hs
.v1:    mov al,[es:di+6]                        ; version 1: (C_SIZE + 1) << (C_SIZE_MULT + 2 + READ_BL_LEN - 9)
        and ax,3
        shl ax,10
        movzx cx,byte [es:di+7]
        shl cx,2
        or ax,cx
        mov cl,[es:di+8]
        shr cl,6
        or al,cl
        inc ax
        movzx edx,ax
        mov al,[es:di+9]
        and al,3
        add al,al
        mov cl,[es:di+10]
        shr cl,7
        or cl,al
        add cl,2-9
        mov al,[es:di+5]
        and al,15
        add cl,al
        shl edx,cl
.hs:    push edx                                ; CMD6: high-speed timing, for a clock above 25 MHz. Old cards refuse it
        mov edx,0x80FFFFF1
        mov al,0x46
        call sd_cmd
        or al,al
        jnz .hs9
        call sd_token
        jc .hs9
        mov cx,16                               ; byte 16, low half: the function that was chosen
.h0:    call sd_in
        loop .h0
        call sd_in
        and al,15
        cmp al,1
        jne .h1
        mov byte [X_HS],1
.h1:    mov cx,47+2+2                           ; the rest, the checksum and eight clocks for the switch
.h2:    call sd_in
        loop .h2
.hs9:   pop edx
.off:   add sp,18
        SDOFF
        mov al,bl
.r:     pop es
        pop di
        pop bx
        ret
.bad:   mov bl,0
        jmp .off

sd_addr: ; EAX sector -> EDX argument
        mov edx,eax
        cmp byte [X_TYPE],1
        ja .r
        shl edx,9
.r:     ret
disk_read:
        push bp
        push es
        call sd_read
        pop es
        pop bp
        ret
disk_write:
        push bp
        push es
        push ds
        call sd_write
        pop ds
        pop es
        pop bp
        ret
sd_read: ; BP = count, SI counts down
        cmp byte [X_TYPE],0
        je .none
        call norm
        mov bp,cx
        call sd_addr
        SDSEL
        mov al,0x51                             ; CMD17 for one sector, CMD18 for more
        cmp bp,1
        je .c
        inc ax
.c:     call sd_cmd
        or al,al
        jnz .bad
        mov si,bp
.l:     call sd_token
        jc .stop
        call sd_block
        call norm
        dec si
        jnz .l
        clc
.stop:  pushf
        cmp bp,1
        je .one
        xor edx,edx
        mov al,0x4C
        call sd_cmd
        call sd_idle
.one:   SDOFF
        popf
        mov ah,0
        jnc .r
.e:     mov ah,0x20                             ; controller error
        stc
.r:     ret
.bad:   SDOFF
        jmp .e
.none:  mov ah,0xAA                             ; not ready
        stc
        ret
sd_write:
        cmp byte [X_TYPE],0
        je sd_read.none
        call norm
        mov bp,cx
        call sd_addr
        SDSEL
        mov al,0x58                             ; CMD24 or CMD25
        cmp bp,1
        je .c
        inc ax
.c:     call sd_cmd
        or al,al
        jnz sd_read.bad
        mov si,di
        push es
        pop ds
        mov dx,bp
.l:     call sd_idle
        jc .bad
        mov al,0xFE
        cmp bp,1
        je .t
        mov al,0xFC
.t:     out 0xE0,al
        mov cx,512
.b:     lodsb
        out 0xE0,al
        loop .b
        mov al,0xFF                             ; checksum, not checked in SPI mode
        out 0xE0,al
        out 0xE0,al
        call sd_in
        and al,0x1F
        cmp al,5
        jne .bad
        mov ax,si                               ; keep SI small
        shr ax,4
        mov cx,ds
        add ax,cx
        mov ds,ax
        and si,15
        dec dx
        jnz .l
        call .end
        jc sd_read.bad
        SDOFF
        mov ah,0
        ret
.bad:   call .end
        jmp sd_read.bad
.end:   call sd_idle                            ; stop token after a multiple write, then wait for the card
        cmp bp,1
        je .x
        mov al,0xFD
        out 0xE0,al
        call sd_in
        call sd_idle
.x:     ret
%else
; ================================================================ ATA, for emulators
ata_w:  push cx
        mov dx,0x1F7
        xor cx,cx
.w:     in al,dx
        test al,0x80
        jz .r
        loop .w
.r:     test al,8
        pop cx
        ret
ata_go: ; EAX sector, BL command, one sector
        push eax
        call ata_w
        pop eax
        push eax
        mov dx,0x1F6
        shr eax,24
        or al,0xE0
        out dx,al
        mov dx,0x1F2
        mov al,1
        out dx,al
        pop eax
        push eax
        inc dx
        out dx,al
        inc dx
        shr eax,8
        out dx,al
        inc dx
        shr eax,8
        out dx,al
        mov dx,0x1F7
        mov al,bl
        out dx,al
.q:     call ata_w
        jz .q
        pop eax
        ret
dev_init: push bx
        push di
        push es
        sub sp,512
        mov di,sp
        push ss
        pop es
        mov dx,0x3F6
        mov al,2
        out dx,al
        xor eax,eax
        mov bl,0xEC
        call ata_go
        push di
        mov dx,0x1F0
        mov cx,256
        rep insw
        pop di
        mov edx,[es:di+120]
        add sp,512
        mov al,2
        pop es
        pop di
        pop bx
        ret
disk_read:
        push es
        call norm
        mov si,cx
.l:     mov bl,0x20
        call ata_go
        push eax
        mov dx,0x1F0
        mov cx,256
        rep insw
        pop eax
        call norm
        inc eax
        dec si
        jnz .l
        pop es
        mov ah,0
        clc
        ret
disk_write:
        push es
        call norm
        push ds
        push es
        pop ds
        mov si,di
        mov di,cx
.l:     mov bl,0x30
        call ata_go
        push eax
        mov dx,0x1F0
        mov cx,256
        rep outsw
        mov ax,si
        shr ax,4
        mov cx,ds
        add ax,cx
        mov ds,ax
        and si,15
        call ata_w
        pop eax
        inc eax
        dec di
        jnz .l
        pop ds
        pop es
        mov ah,0
        clc
        ret
%endif
