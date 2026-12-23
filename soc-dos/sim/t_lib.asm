bits 32
vsync: mov dx,3DAh
%ifdef OLD
 ret
%endif
.a: in al,dx
 test al,8
 jnz .a
.b: in al,dx
 test al,8
 jz .b
 ret
setmode: ; esi: misc, 5 seq, 25 crtc, 9 gc, 21 ac
 cld
 mov dx,3C2h
 lodsb
 out dx,al
 mov dx,3C4h
 xor ecx,ecx
.s: lodsb
 mov ah,al
 mov al,cl
 out dx,ax
 inc ecx
 cmp cl,5
 jne .s
 mov dx,3D4h
 mov ax,0011h
 out dx,ax
 xor ecx,ecx
.c: lodsb
 mov ah,al
 mov al,cl
 out dx,ax
 inc ecx
 cmp cl,25
 jne .c
 mov dx,3CEh
 xor ecx,ecx
.g: lodsb
 mov ah,al
 mov al,cl
 out dx,ax
 inc ecx
 cmp cl,9
 jne .g
 mov dx,3DAh
 in al,dx
 mov dx,3C0h
 xor ecx,ecx
.a: mov al,cl
 out dx,al
 lodsb
 out dx,al
 inc ecx
 cmp cl,21
 jne .a
 mov al,20h
 out dx,al
 ret
palette: ; 256 entries: r = i/4, g = i, b = 63-i/4
 mov dx,3C8h
 xor eax,eax
 out dx,al
 inc edx
 xor ecx,ecx
.p: mov al,cl
 shr al,2
 out dx,al
 mov al,cl
 and al,63
 out dx,al
 mov al,cl
 shr al,2
 xor al,63
 out dx,al
 inc cl
 jnz .p
 ret
text: ; glyphs: a box whose rows depend on the character, through plane 2, then 80x25 cells
 mov dx,3C4h
 mov ax,0402h
 out dx,ax
 mov ax,0604h
 out dx,ax
 mov dx,3CEh
 mov ax,0005h
 out dx,ax
 mov ax,0406h
 out dx,ax
 mov edi,0A0000h
 xor ecx,ecx
.f: mov ebx,0
.r: mov al,cl
 add al,bl
 imul eax,ebx
 xor al,81h
 mov [edi+ebx],al
 inc ebx
 cmp ebx,16
 jne .r
 add edi,32
 inc cl
 jnz .f
 mov dx,3C4h
 mov ax,0302h
 out dx,ax
 mov ax,0204h
 out dx,ax
 mov dx,3CEh
 mov ax,1005h
 out dx,ax
 mov ax,0E06h
 out dx,ax
 mov edi,0B8000h
 xor eax,eax
.t: mov [edi+eax*2],al
 mov dl,al
 shr dl,1
 and dl,7Fh
 mov [edi+eax*2+1],dl
 inc eax
 cmp eax,2000
 jne .t
 ret
%define SBIRQ 13
sound: ; IDT with the sound interrupt, 8-bit auto-init DMA at 22 kHz of a 256-byte saw, and a timer check
 mov edi,1000h
 mov ecx,256
.i: mov eax,P(isr_other)
 mov [edi],ax
 mov word [edi+2],8
 mov word [edi+4],8E00h
 shr eax,16
 mov [edi+6],ax
 add edi,8
 loop .i
 mov eax,P(isr_sb)
 mov [1000h+SBIRQ*8],ax
 mov eax,P(isr_t)
 mov [1000h+8*8],ax
 mov word [500h],7FFh
 mov dword [502h],1000h
 lidt [500h]
 mov al,13h+8+0
 mov al,11h
 out 20h,al
 mov al,8
 out 21h,al
 mov al,4
 out 21h,al
 mov al,1
 out 21h,al
 mov al,0DEh            ; IRQ 0 and 5
 out 21h,al
 mov al,34h
 out 43h,al
 mov al,0A9h            ; 1193 -> 1 kHz
 out 40h,al
 mov al,04h
 out 40h,al
 mov edi,30000h
 xor eax,eax
.s: mov [edi+eax],al
 inc al
 jnz .s
 ; OPL2 answers like a card with timers
 mov dword [600h],0
 mov dword [604h],0
 mov dx,226h
 mov al,1
 out dx,al
 mov ecx,20
.d: loop .d
 xor eax,eax
 out dx,al
 mov dx,22Eh
.q: in al,dx
 test al,80h
 jz .q
 mov dx,22Ah
 in al,dx
 cmp al,0AAh
 jne near fail
 ; DMA channel 1: address 30000, 256 bytes, auto-init, read
 mov al,5
 out 0Ah,al
 out 0Ch,al
 mov al,59h
 out 0Bh,al
 xor eax,eax
 out 02h,al
 out 02h,al
 mov al,3
 out 83h,al
 mov al,255
 out 03h,al
 xor eax,eax
 out 03h,al
 mov al,1
 out 0Ah,al
 mov dx,22Ch
 mov al,0D1h
 out dx,al
 mov al,40h
 out dx,al
 mov al,211            ; 1e6/(256-211) = 22222 Hz
 out dx,al
 mov al,48h
 out dx,al
 mov al,63
 out dx,al
 xor eax,eax
 out dx,al
 mov al,1Ch
 out dx,al
 POST 41h
 sti
.w: cmp dword [600h],4   ; four blocks of 64 samples
 jb .w
 cli
 POST 42h
 mov eax,[604h]          ; timer ticks in that time: about 11.5
 out 80h,al
 cmp al,10
 jb near fail
 cmp al,13
 ja near fail
 in al,02h
 in al,02h
 ret
isr_sb: push eax
 push edx
 mov dx,22Eh
 in al,dx
 inc dword [600h]
 mov al,20h
 out 20h,al
 pop edx
 pop eax
 iretd
isr_t: push eax
 inc dword [604h]
 mov al,20h
 out 20h,al
 pop eax
 iretd
isr_other: POST 0F1h
 jmp isr_other
m13: db 63h, 3,1,0Fh,0,0Eh, 5Fh,4Fh,50h,82h,54h,80h,0BFh,1Fh,0,41h,0,0,0,0,0,0,9Ch,8Eh,8Fh,28h,40h,96h,0B9h,0A3h,0FFh, 0,0,0,0,0,40h,5,0Fh,0FFh, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,41h,0,0Fh,0,0
my:  db 63h, 3,1,0Fh,0,06h, 5Fh,4Fh,50h,82h,54h,80h,0BFh,1Fh,0,41h,0,0,0,0,0,0,9Ch,8Eh,8Fh,28h,00h,96h,0B9h,0E3h,0FFh, 0,0,0,0,0,40h,5,0Fh,0FFh, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,41h,0,0Fh,0,0
m3:  db 67h, 3,1,3,0,2, 5Fh,4Fh,50h,82h,55h,81h,0BFh,1Fh,0,4Fh,0Dh,0Eh,0,0,0,0,9Ch,8Eh,8Fh,28h,1Fh,96h,0B9h,0A3h,0FFh, 0,0,0,0,0,10h,0Eh,0,0FFh, 0,1,2,3,4,5,14h,7,38h,39h,3Ah,3Bh,3Ch,3Dh,3Eh,3Fh,0Ch,0,0Fh,8,0
