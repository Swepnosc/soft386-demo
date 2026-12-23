; dos_soc bring-up and drawing speed test. 4 KB image that answers at FFFFF000 and is copied to 000FF000.
%macro POST 1
 mov al,%1
 out 80h,al
%endmacro
bits 16
org 0F000h
start:
 cli
 POST 1
 xor ax,ax
 mov ds,ax
 mov ax,0F000h
 mov es,ax
 mov cx,1024
 mov si,0F000h
 mov di,si
 cld
.c: mov eax,[cs:si]
 mov [es:di],eax
 add si,4
 add di,4
 loop .c
 jmp 0F000h:go
gdt: dq 0, 0x00CF9A000000FFFF, 0x00CF92000000FFFF
gdtr: dw 23
 dd 0F0000h+gdt
go:
 mov al,1
 out 0ECh,al
 mov al,2
 out 92h,al          ; A20 on
 lgdt [cs:gdtr]
 mov eax,cr0
 or al,1
 mov cr0,eax
 jmp dword 8:0F0000h+pm
bits 32
%define P(x) (0F0000h+(x))
pm: mov ax,10h
 mov ds,ax
 mov es,ax
 mov ss,ax
 mov esp,90000h
 POST 2
 ; RAM check through the aliases the controller cares about
 mov edi,100000h
 mov ecx,4096
 mov eax,12345678h
.w: mov [edi],eax
 add edi,1028
 add eax,9E3779B1h
 loop .w
 mov edi,100000h
 mov ecx,4096
 mov eax,12345678h
.r: cmp [edi],eax
 jne near fail
 add edi,1028
 add eax,9E3779B1h
 loop .r
 mov dword [0FF800h],0   ; write-protected
 mov eax,[7FFFFCh]
%ifndef OLD
 mov eax,[900000h]
 inc eax
 jnz near fail
%endif
 mov esi,P(m13)
 call setmode
 call palette
 POST 10h                ; mode 13h fill, rep stosd, 64000 bytes
 mov edi,0A0000h
 mov ecx,16000
 mov eax,01010101h
 rep stosd
 POST 11h                ; back buffer in RAM: xor pattern, byte loop
 mov edi,200000h
 xor edx,edx
.y: xor ecx,ecx
.x: mov al,cl
 xor al,dl
 mov [edi],al
 inc edi
 inc ecx
 cmp ecx,320
 jne .x
 inc edx
 cmp edx,200
 jne .y
 POST 12h                ; back buffer to mode 13h, rep movsd, 64000 bytes
 mov esi,200000h
 mov edi,0A0000h
 mov ecx,16000
 rep movsd
 POST 13h                ; RAM to RAM, rep movsd, 64000 bytes
 mov esi,200000h
 mov edi,220000h
 mov ecx,16000
 rep movsd
 POST 14h                ; RAM fill, rep stosd, 64000 bytes
 mov edi,240000h
 mov ecx,16000
 rep stosd
 POST 15h                ; read the screen back, rep movsd
 mov esi,0A0000h
 mov edi,240000h
 mov ecx,16000
 rep movsd
 POST 16h
 mov esi,200000h
 mov edi,240000h
 mov ecx,16000
 repe cmpsd
 jne near fail
 POST 20h                ; the picture stays for a frame
 call vsync
 call vsync
 ; ---- mode Y: planes, latches, write modes
 mov esi,P(my)
 call setmode
 mov dx,3C4h
 mov ax,0F02h
 out dx,ax
 POST 21h                ; clear one page: all planes, rep stosd, 16000 bytes
 mov edi,0A0000h
 mov ecx,4000
 mov eax,10101010h
 rep stosd
 POST 22h                ; back buffer to four planes, byte loop (320x200)
 mov ebx,0
.pl: mov cl,bl
 mov ax,0102h
 shl ah,cl
 mov dx,3C4h
 out dx,ax
 lea esi,[ebx+200000h]
 mov edi,0A0000h
 mov ecx,16000
.b: mov al,[esi]
 add esi,4
 mov [edi],al
 inc edi
 dec ecx
 jnz .b
 inc ebx
 cmp ebx,4
 jne .pl
 POST 23h                ; latch copy of a page, write mode 1, rep movsb, 16000 bytes
 mov dx,3C4h
 mov ax,0F02h
 out dx,ax
 mov dx,3CEh
 mov ax,4105h
 out dx,ax
 mov esi,0A0000h
 mov edi,0A4000h
 mov ecx,16000
 rep movsb
 mov ax,4005h
 out dx,ax
 POST 24h                ; Doom's column loop: 320 columns of 168 texels through a colour map into page 1
 mov esi,250000h         ; colour map: identity plus 7
 xor eax,eax
.m: lea edx,[eax+7]
 mov [esi+eax],dl
 inc al
 jnz .m
 xor ebx,ebx             ; column
.col: mov ecx,ebx
 and cl,3
 mov ax,0102h
 shl ah,cl
 mov dx,3C4h
 out dx,ax
 mov edi,ebx
 shr edi,2
 add edi,0A4000h+16*80
 push ebx
 imul esi,ebx,128
 and esi,3FFFh
 add esi,200000h         ; texture column
 mov ebp,12345h
 mov ecx,168
 xor eax,eax
.t: mov ebx,ebp          ; R_DrawColumn, plain form
 shr ebx,16
 and ebx,127
 mov al,[esi+ebx]
 mov al,[eax+250000h]
 mov [edi],al
 add ebp,0C000h
 add edi,80
 dec ecx
 jnz .t
 pop ebx
 inc ebx
 cmp ebx,320
 jne .col
 POST 25h                ; show page 1 from the next retrace, then scroll with a split
 mov dx,3D4h
 mov ax,400Ch
 out dx,ax
 mov ax,000Dh
 out dx,ax
 call vsync
 call vsync
 mov dx,3D4h
 mov ax,0018h+(120<<8)*1
 mov ax,7818h
 out dx,ax
 mov ax,0F07h
 out dx,ax
 mov ax,0109h
 out dx,ax
 mov ax,540Ch
 out dx,ax
 call vsync
 call vsync
%ifdef OLD
 POST 0EEh
 jmp hang
%endif
 ; ---- text mode with a font made here
 mov esi,P(m3)
 call setmode
 POST 30h
 call text
 call vsync
 call vsync
 POST 40h
 call sound
 call vsync
 POST 0EEh
hang: jmp hang
fail: POST 0F0h
 jmp hang
%include "t_lib.asm"
times 0FF0h-($-$$) db 0
bits 16
 jmp start
times 1000h-($-$$) db 0
