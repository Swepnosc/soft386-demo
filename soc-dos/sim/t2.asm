; second test: keyboard, SPI, OPL2, port 61h, PIT read-back
%macro POST 1
 mov al,%1
 out 80h,al
%endmacro
bits 16
org 0F000h
start: cli
 POST 1
 xor ax,ax
 mov ds,ax
 mov ss,ax
 mov sp,7000h
 cld
 ; the reset vector's code segment has to be left before memory below 1 MB is used for code
 mov ax,0F000h
 mov es,ax
 mov cx,1024
 mov si,0F000h
.c: mov eax,[cs:si]
 mov [es:si],eax
 add si,4
 loop .c
 jmp 0F000h:go
go: ; ---- keyboard: self test, interface test, scan codes sent by the bench
 mov al,0AAh
 out 64h,al
.k1: in al,64h
 test al,1
 jz .k1
 in al,60h
 out 80h,al              ; 55
 mov al,60h
 out 64h,al
 mov al,45h
 out 60h,al
 mov al,0EDh             ; lights: acknowledged
 out 60h,al
.k2: in al,64h
 test al,1
 jz .k2
 in al,60h
 out 80h,al              ; FA
 POST 2                  ; the bench starts typing
 mov cx,8
.k3: in al,64h
 test al,1
 jz .k3
 in al,60h
 out 80h,al
 loop .k3
 POST 3
 ; ---- SPI flash: command 03 000000, then a four-byte read
 mov al,1                ; flash select low (bit 1), SD high
 out 0E1h,al
 mov al,3
 out 0E0h,al
 xor al,al
 out 0E0h,al
 out 0E0h,al
 out 0E0h,al
 mov dx,0E4h
 in eax,dx
 mov ecx,4
.s: out 80h,al           ; 9F 01 02 03 as stored
 shr eax,8
 loop .s
 mov al,3
 out 0E1h,al
 POST 4
 ; ---- timer: latch channel 0 twice, the count goes down
 mov al,34h
 out 43h,al
 xor al,al
 out 40h,al
 out 40h,al
 mov al,0
 out 43h,al
 in al,40h
 mov ah,al
 in al,40h
 xchg al,ah
 mov bx,ax
 mov cx,200
.d: loop .d
 mov al,0
 out 43h,al
 in al,40h
 mov ah,al
 in al,40h
 xchg al,ah
 sub bx,ax
 mov al,bl
 out 80h,al              ; ticks taken by the loop
 ; ---- speaker timer: mode 3, 1 kHz, wait for the output to toggle twice
 mov al,0B6h
 out 43h,al
 mov al,0A9h
 out 42h,al
 mov al,4
 out 42h,al
 in al,61h
 or al,1
 out 61h,al
.p: in al,61h
 test al,20h
 jz .p
.q: in al,61h
 test al,20h
 jnz .q
 POST 5
 ; ---- OPL2: detection as games do it, then A4 (440 Hz) on channel 0
 mov dx,388h
%macro OPL 2
 mov ax,%1 | (%2<<8)
 call opl
%endmacro
 OPL 4,60h
 OPL 4,80h
 in al,dx
 mov bl,al
 OPL 2,0FFh
 OPL 4,21h
 mov cx,2000
.o: loop .o
 in al,dx
 out 80h,al              ; status after timer 1: C0 expected in the top bits
 OPL 4,60h
 OPL 4,80h
 OPL 20h,21h
 OPL 23h,21h
 OPL 40h,3Fh
 OPL 43h,0
 OPL 60h,0F0h
 OPL 63h,0F0h
 OPL 80h,0Fh
 OPL 83h,0Fh
 OPL 0C0h,1
 OPL 0A0h,41h            ; fnum 577 = 241h, block 4: 49716*577/2^16 = 437.7 Hz
 OPL 0B0h,32h
 POST 6
 mov cx,60               ; about 60 ms
.w: push cx
 mov cx,9000
.v: loop .v
 pop cx
 loop .w
 POST 0EEh
 jmp $
opl: out dx,al
 mov cx,6
.a: in al,dx
 loop .a
 inc dx
 mov al,ah
 out dx,al
 dec dx
 mov cx,35
.b: in al,dx
 loop .b
 ret
times 0FF0h-($-$$) db 0
 jmp start
times 1000h-($-$$) db 0
