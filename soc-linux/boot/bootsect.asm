; Boot sector: loads a Linux bzImage and an initramfs with BIOS calls only (INT 13h AH=42h, INT 15h AH=87h)
; and enters the kernel's own 16-bit setup code, so the same disk image boots on any BIOS with a hard disk.
; mkdisk.py fills in the table at "tab".
        cpu 386
        bits 16
        org 0x7C00
SETUP   equ 0x9000
start:  cli
        xor ax,ax
        mov ds,ax
        mov es,ax
        mov ss,ax
        mov sp,0x7C00
        sti
        cld
        mov [drv],dl
        ; setup code to 9000:0000 (at most 64 sectors)
        mov eax,[k_lba]
        mov cx,[k_setup]
        mov bx,SETUP
        call rd
        ; protected-mode kernel to 1 MB
        mov esi,[k_lba]
        movzx eax,word [k_setup]
        add esi,eax
        mov ecx,[k_secs]
        mov edi,0x100000
        call high
        ; initramfs
        mov esi,[i_lba]
        mov ecx,[i_secs]
        mov edi,[i_addr]
        jecxz .noi
        call high
.noi:   mov ax,SETUP
        mov es,ax
        mov byte [es:0x210],0xFF        ; type_of_loader: unregistered
        or byte [es:0x211],0x80         ; CAN_USE_HEAP
        mov word [es:0x224],0xDE00      ; heap_end_ptr
        mov eax,[i_addr]
        mov [es:0x218],eax
        mov eax,[i_size]
        mov [es:0x21C],eax
        mov dword [es:0x228],cmdline    ; linear address (segment 0)
        cli
        mov ds,ax
        mov ax,SETUP
        mov ds,ax
        mov fs,ax
        mov gs,ax
        mov ss,ax
        mov sp,0xF000
        jmp SETUP+0x20:0
; read ESI=LBA, ECX=sectors to linear EDI, 32 KB at a time through 1000:0000
high:   push ecx
        cmp ecx,64
        jbe .a
        mov ecx,64
.a:     mov eax,esi
        mov bx,0x1000
        push ecx
        call rd
        pop ecx
        push esi
        mov eax,edi
        mov [gdst+2],ax
        shr eax,16
        mov [gdst+4],al
        push cx
        shl cx,8                        ; sectors -> words
        mov si,gdtb
        mov ah,0x87
        int 0x15
        pop cx
        jc err
        pop esi
        movzx eax,cx
        add esi,eax
        shl eax,9
        add edi,eax
        mov al,'.'
        call tty
        pop ecx
        sub ecx,64
        ja high
        ret
; read CX sectors at LBA EAX to BX:0000
rd:     push si
        mov [dap+2],cx
        mov [dap+6],bx
        mov [dap+8],eax
        mov si,dap
        mov dl,[drv]
        mov ah,0x42
        int 0x13
        pop si
        jc err
        ret
err:    mov al,'!'
        call tty
        hlt
        jmp err
tty:    mov ah,0x0E
        mov bx,7
        int 0x10
        ret
        align 4
dap     db 16,0
        dw 0,0,0
        dd 0,0
gdtb    times 16 db 0
        dw 0xFFFF,0x0000,0x9301,0       ; source 010000
gdst    dw 0xFFFF,0x0000,0x9300,0       ; destination
        times 16 db 0
drv     db 0
        align 4
tab:
k_lba   dd 0
k_setup dd 0
k_secs  dd 0
i_lba   dd 0
i_secs  dd 0
i_addr  dd 0
i_size  dd 0
cmdline times 510-($-$$) db 0
        dw 0xAA55
