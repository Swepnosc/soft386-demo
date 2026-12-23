; tlib.inc: a test program that runs without DOS. The boot sector loads 64 sectors to 0:8000h. Results go to port E9h as text,
; which Bochs, QEMU (isa-debugcon) and dosim all print.
        cpu 386
        bits 16
        org 0x7C00
        cli
        cld
        xor ax,ax
        mov ds,ax
        mov es,ax
        mov ss,ax
        mov sp,0x7C00
        sti
        mov [0x7000],dl

        mov bp,0x8000>>4
        mov cx,3                                ; sector 3 = 0:8000h
        mov dh,0
.l:     mov es,bp
        xor bx,bx
        mov ax,0x0201
        mov dl,[0x7000]
        int 0x13
        jc .e
        add bp,32
        inc cx
        cmp cx,59
        jb .l
        xor ax,ax
        mov es,ax
        jmp 0:0x8000
.e:     mov al,'!'
        out 0xE9,al
        jmp $
        times 510-($-$$) db 0
        dw 0xAA55
        times 0x400-($-$$) db 0
; ---- 0:8000h
part:   jmp near main
part_no: db 0
outc:   out 0xE9,al
        ret
crlf:   push ax
        mov al,10
        call outc
        pop ax
        ret
hex1:   and al,15
        cmp al,10
        jb .d
        add al,7
.d:     add al,'0'
        jmp outc
hex2:   push ax
        shr al,4
        call hex1
        pop ax
        push ax
        call hex1
        pop ax
        ret
hex4:   xchg al,ah
        call hex2
        xchg al,ah
        jmp hex2
hex8:   push eax
        shr eax,16
        call hex4
        pop eax
        jmp hex4
sp_:    push ax
        mov al,' '
        call outc
        pop ax
        ret
%macro  SAY 1+
        push si
        push ax
        call %%n
        db %1,0
%%n:    pop si
        call says
        pop ax
        pop si
%endmacro
says:   lodsb
        or al,al
        jz .r
        call outc
        jmp says
.r:     ret
; AX BX CX DX and the carry and zero flags as they came back
regs:   pushf
        push ax
        SAY " ax="
        call hex4
        SAY " bx="
        mov ax,bx
        call hex4
        SAY " cx="
        mov ax,cx
        call hex4
        SAY " dx="
        mov ax,dx
        call hex4
        pop ax
        popf
        pushf
        push ax
        mov al,'-'
        jnc .c
        mov al,'C'
.c:     call sp_
        call outc
        pop ax
        popf
        ret
quit:   SAY "END",10
        mov al,0xFF
        out 0x80,al
        cli
.h:     hlt
        jmp .h
