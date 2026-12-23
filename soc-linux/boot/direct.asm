; Direct entry, no BIOS and no real mode: the core starts here (00010000) in flat 32-bit protected mode with the kernel,
; the initramfs and the zero page already in RAM. It loads the GDT that Linux's 32-bit boot protocol asks for.
        cpu 386
        bits 32
        org 0x10000
        lgdt [gdtr]
        mov eax,0x18
        mov ds,ax
        mov es,ax
        mov fs,ax
        mov gs,ax
        mov ss,ax
        mov esp,0x9000
        jmp 0x10:next
next:   mov esi,0x90000                 ; zero page
        xor ebx,ebx
        xor edi,edi
        xor ebp,ebp
        mov eax,0x100000
        jmp eax
        align 8
gdt     dq 0,0
        dq 0x00CF9B000000FFFF,0x00CF93000000FFFF
gdtr    dw 31
        dd gdt
