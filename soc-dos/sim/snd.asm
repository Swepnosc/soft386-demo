; Sound data through DMA channel 1: page register, address, end of a 64 KB page, auto-init, and a block that goes on where the last one ended. 4 KB image that
; answers at FFFFF000 and is copied to 000FF000, like t1.asm. The bytes in memory depend on the whole address, so a sample tells where it came from.
; snd_test.sh runs it in dosim, which writes down every sample; snd_check.py holds the expected list. Here only counters, status and interrupts are checked.
%macro POST 1
        mov al,%1
        out 80h,al
%endmacro
%macro OUTB 2
        mov dx,%1
        mov al,%2
        out dx,al
%endmacro
bits 16
org 0F000h
start:  cli
        xor ax,ax
        mov ds,ax
        mov ax,0F000h
        mov es,ax
        mov cx,1024
        mov si,0F000h
        mov di,si
        cld
.c:     mov eax,[cs:si]
        mov [es:di],eax
        add si,4
        add di,4
        loop .c
        jmp 0F000h:go
gdt:    dq 0, 0x00CF9A000000FFFF, 0x00CF92000000FFFF
gdtr:   dw 23
        dd 0F0000h+gdt
go:     mov al,2
        out 92h,al                                      ; A20 on
        lgdt [cs:gdtr]
        mov eax,cr0
        or al,1
        mov cr0,eax
        jmp dword 8:0F0000h+pm
bits 32
%define P(x) (0F0000h+(x))
PIC1M   equ 0DFh                                        ; IRQ 5 alone, polled at the PIC: no interrupt is taken
pm:     mov ax,10h
        mov ds,ax
        mov es,ax
        mov ss,ax
        mov esp,90000h
        POST 1
        mov esi,P(areas)                                ; byte at a = a + 3*(a>>8) + 7*(a>>16) + 55h
.a:     lodsd
        mov edi,eax
        test eax,eax
        jz .z
        mov ecx,512
        call fill
        jmp .a
.z:
        mov byte [0],0EEh                               ; what an address of 0 would give
        mov al,11h                                      ; PIC: edge, ICW4
        out 20h,al
        mov al,8
        out 21h,al
        mov al,4
        out 21h,al
        mov al,1
        out 21h,al
        mov al,PIC1M
        out 21h,al
        OUTB 226h,1                                     ; DSP reset
        mov ecx,40
.d:     loop .d
        OUTB 226h,0
        mov dx,22Eh
.q:     in al,dx
        test al,80h
        jz .q
        mov dx,22Ah
        in al,dx
        cmp al,0AAh
        jne near fail
        mov bl,0D1h                                     ; speaker on, 45 kHz: 22 us a sample
        call dsp
        mov bl,40h
        call dsp
        mov bl,234
        call dsp
        POST 10h                                        ; 1: page 3, address 1235h, 100 samples, one block
        mov esi,031235h
        mov ecx,100
        mov ah,49h
        call dma
        mov ecx,100
        call single
        call irq
        call atend
        POST 20h                                        ; 2: page 12h, above 1 MB, address FEh: 70 samples over a carry into the high byte
        mov esi,1200FEh
        mov ecx,70
        mov ah,49h
        call dma
        mov ecx,70
        call single
        call irq
        call atend
        POST 30h                                        ; 3: end of a page: address FFE1h, 64 samples. The page register does not count, the address goes on at 0
        mov esi,05FFE1h
        mov ecx,64
        mov ah,49h
        call dma
        mov ecx,64
        call single
        call irq
        call atend
        POST 40h                                        ; 4: one DMA buffer of 60 bytes in three DSP blocks of 20
        mov esi,034002h
        mov ecx,60
        mov ah,49h
        call dma
        mov edi,3
.b:     mov ecx,20
        call single
        call irq
        dec edi
        jnz .b
        call atend
        POST 50h                                        ; 5: auto-init on both sides: buffer of 48 bytes, blocks of 16, ten blocks
        mov esi,12FFD0h                                 ; the buffer ends with its page
        mov ecx,48
        mov ah,59h
        call dma
        mov bl,48h
        call dsp
        mov bl,15
        call dsp
        xor bl,bl
        call dsp
        mov bl,1Ch
        call dsp
        mov edi,9
.i:     call irq
        dec edi
        jnz .i
        mov bl,0DAh                                     ; ends with the block that plays
        call dsp
        call irq
        call count                                      ; 160 = 3*48+16 samples: 48-16-1 are left
        cmp ax,31
        jne near fail
        in al,08h                                       ; auto-init: the channel stays open, the end of the buffer was seen
        test al,2
        jz near fail
        mov ecx,3000                                    ; nothing may follow
.w:     loop .w
        call count
        cmp ax,31
        jne near fail
        POST 0EEh
.h:     jmp .h
fail:   POST 0F0h
.h:     jmp .h
areas:  dd 031200h,120000h,05FE00h,050000h,060000h,034000h,12FE00h,130000h,0        ; also what lies behind the end of a page
fill:   mov eax,edi
        mov ebx,edi
        shr ebx,8
        lea eax,[eax+ebx*2+55h]
        add eax,ebx
        shr ebx,8
        lea edx,[ebx*8]
        sub edx,ebx
        add eax,edx
        mov [edi],al
        inc edi
        loop fill
        ret
dsp:    push edx                                        ; BL to the DSP
        mov dx,22Ch
.b:     in al,dx
        test al,80h
        jnz .b
        mov al,bl
        out dx,al
        pop edx
        ret
dma:    mov al,5                                        ; ESI address, ECX bytes, AH mode
        out 0Ah,al
        out 0Ch,al
        mov al,ah
        out 0Bh,al
        mov eax,esi
        out 02h,al
        mov al,ah
        out 02h,al
        shr eax,16
        out 83h,al
        lea eax,[ecx-1]
        out 03h,al
        mov al,ah
        out 03h,al
        out 0Ch,al
        in al,02h                                       ; the address reads back
        mov ah,al
        in al,02h
        xchg al,ah
        cmp ax,si
        jne near fail
        in al,08h                                       ; clears the end marks
        mov al,1
        out 0Ah,al
        ret
single: mov bl,14h                                      ; a block of ECX samples
        call dsp
        lea eax,[ecx-1]
        mov bl,al
        call dsp
        mov bl,ah
        jmp dsp
irq:    mov ecx,200000                                  ; waits for IRQ 5
.w:     mov al,0Ah
        out 20h,al
        in al,20h
        test al,20h
        jnz .g
        loop .w
        jmp fail
.g:     mov dx,22Eh
        in al,dx
        ret
count:  out 0Ch,al                                      ; AX: DMA count left
        in al,03h
        mov ah,al
        in al,03h
        xchg al,ah
        ret
atend:  call count                                      ; the buffer has been played: count FFFFh, end mark set
        cmp ax,0FFFFh
        jne near fail
        in al,08h
        test al,2
        jz near fail
        ret
        times 0FF0h-($-$$) db 0
bits 16
        jmp start
        times 1000h-($-$$) db 0
