; Interrupt transparency: the same work in ring 0, ring 3 and virtual 8086 mode, first without and then with INTR and NMI
; at random clocks (sys -irq seed,mean). The checksums must not change. Runs from the reset vector, 128 KB image at E0000h.
; result port E8h: 0 = pass, else the number of the failed check. Text on E9h.
bits 16
org 0
GD equ 0x9000
start:  cli
        xor ax,ax
        mov ss,ax
        mov sp,0x7000
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:0xF0000+pm
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF,0x00CFFB000000FFFF,0x00CFF3000000FFFF
        dw 0x67,0x8000,0x8900,0                                     ; 28 TSS at 8000h
gdtr:   dw 0x2F
        dd 0xF0000+gdt
bits 32
%define F(x) (0xF0000+(x))
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7000
        mov edi,0x1000                                              ; page tables 1000h, 2000h: 4 MB identity, user
        xor eax,eax
        mov ecx,0x800
        rep stosd
        mov dword [0x1000],0x2007
        mov edi,0x2000
        mov eax,7
        mov ecx,1024
.p:     stosd
        add eax,0x1000
        loop .p
        mov eax,0x1000
        mov cr3,eax
        mov edi,0x8000                                              ; TSS
        xor eax,eax
        mov ecx,0x20
        rep stosd
        mov dword [0x8004],0x6F00
        mov dword [0x8008],0x10
        mov dword [0x8064],0x680000
        mov edi,0x8800                                              ; IDT
        mov ecx,256
.i:     mov eax,F(bad)
        mov edx,eax
        and eax,0xFFFF
        or  eax,0x080000
        stosd
        mov eax,edx
        mov ax,0x8E00
        stosd
        loop .i
        mov eax,F(hnmi)
        mov ebx,0x8800+2*8
        call setg
        mov eax,F(hint)
        mov ebx,0x8800+0x40*8
        call setg
        mov eax,F(done3)
        mov ebx,0x8800+0x80*8
        call setg
        mov byte [0x8800+0x80*8+5],0xEE
        lidt [F(idtr)]
        mov ax,0x28
        ltr ax
        mov eax,cr0
        or  eax,0x80000000
        mov cr0,eax
        jmp .f
.f:     xor eax,eax
        mov [cint],eax
        mov [cnmi],eax
        ; first pass, quiet
        call all
        mov eax,[chk0]
        mov [q0],eax
        mov eax,[chk3]
        mov [q3],eax
        mov eax,[chk8]
        mov [q8],eax
        mov dx,0x2EC
        mov eax,1
        out dx,eax
        sti
        mov dword [rep_],12
.again: call all
        mov ebx,1
        mov eax,[chk0]
        cmp eax,[q0]
        jne fail
        inc ebx
        mov eax,[chk3]
        cmp eax,[q3]
        jne fail
        inc ebx
        mov eax,[chk8]
        cmp eax,[q8]
        jne fail
        ; HLT must wait for an interrupt, STI HLT must not lose it
        mov ecx,[cint]
        add ecx,[cnmi]
        sti
        hlt
        mov eax,[cint]
        add eax,[cnmi]
        inc ebx
        cmp eax,ecx
        je  fail
        dec dword [rep_]
        jnz .again
        cli
        mov dx,0x2EC
        xor eax,eax
        out dx,eax
        mov eax,[cint]
        call hex
        mov eax,[cnmi]
        call hex
        xor ebx,ebx
fail:   mov eax,ebx
        out 0xE8,eax
        hlt
bad:    mov ebx,0xBAD
        jmp fail
idtr:   dw 0x7FF
        dd 0x8800
setg:   mov [ebx],ax
        shr eax,16
        mov [ebx+6],ax
        ret
hex:    mov ecx,8
.l:     rol eax,4
        push eax
        and al,15
        add al,'0'
        cmp al,'9'
        jbe .o
        add al,7
.o:     out 0xE9,al
        pop eax
        loop .l
        push eax
        mov al,' '
        out 0xE9,al
        pop eax
        ret
cint equ 0x7100
cnmi equ 0x7104
chk0   equ 0x7108
chk3   equ 0x710C
chk8   equ 0x7110
q0   equ 0x7114
q3   equ 0x7118
q8   equ 0x711C
rep_ equ 0x7120
nin  equ 0x7124
; handlers use other registers and leave everything as it was; they check that they do not nest wrongly
hint:   push eax
        push ds
        mov eax,0x10
        mov ds,eax
        inc dword [cint]
        cld
        cmp dword [nin],0                                           ; INTR may interrupt nothing inside the NMI handler: IF is 0 there
        jne bad
        pop ds
        pop eax
        iretd
hnmi:   push eax
        push ds
        push ecx
        mov eax,0x10
        mov ds,eax
        cmp dword [nin],0                                           ; no NMI inside the NMI handler
        jne bad
        inc dword [nin]
        inc dword [cnmi]
        mov ecx,20
.w:     loop .w
        dec dword [nin]
        pop ecx
        pop ds
        pop eax
        iretd
; ---------------------------------------------------------------- the three runs
all:    mov eax,0x10
        call work
        mov [chk0],eax
        ; ring 3
        mov [0x7130],esp
        push dword 0x23
        push dword 0x7800
        pushfd
        push dword 0x1B
        push dword F(user)
        iretd
user:   mov eax,0x23
        mov ds,eax
        mov es,eax
        call work
        int 0x80
done3:  mov cx,ss                                                   ; back in ring 0, from ring 3 or from V86
        mov ecx,0x10
        mov ds,ecx
        mov es,ecx
        test dword [esp+8],0x20000
        jnz .v
        mov [chk3],eax
        mov esp,[0x7130]

        push dword 0
        push dword 0
        push dword 0                                                ; ds
        push dword 0
        push dword 0x3000
        push dword 0x7F0
        mov eax,[q0]
        push dword 0x23202
        cmp dword [rep_],0
        jne .s
        and dword [esp],~0x200
.s:     push dword 0xF000
        push dword vcode
        jmp .go
.v:     mov [chk8],eax
        mov esp,[0x7130]
        cmp dword [rep_],0
        je  .q
        sti
.q:     ret
.go:    iretd
; work: 32-bit code, checksum in EAX; ESP is switched with MOV SS / MOV ESP inside
work:   mov ebp,0x12345678
        mov edi,0x10000
        mov ecx,400
        mov eax,1
.fill:  imul eax,eax,1103515245
        add eax,12345
        stosd
        loop .fill
        mov edx,30
.l1:    mov esi,0x10000
        mov edi,0x12003
        mov ecx,377
        rep movsb
        mov esi,0x12003
        mov edi,0x10000
        mov ecx,377
        repe cmpsb
        jne .bad
        mov edi,0x14FF5                                             ; crosses a page
        mov ecx,23
        mov eax,ebp
        rep stosd
        mov edi,0x10000
        mov ecx,500
        mov al,0x5A
        repne scasb
        add ebp,ecx
        pushad
        mov eax,ebp
        mul edx
        add ebp,eax
        mov ecx,7
        xor edx,edx
        div ecx
        xor ebp,edx
        mov [0x7128],ebp
        lea ebp,[esp+12]
        enter 24,3
        mov [ebp-20],eax
        call .sub
        leave
        mov ebp,[0x7128]
        mov [esp+8],ebp                                             ; EBP saved by PUSHAD
        popad
        mov ebx,esp                                                 ; the stack is unusable between the two moves
        mov ax,ss
        xor ecx,ecx
        mov ss,ax
        mov esp,ebx
        mov esp,ebx
        rol ebp,5
        std
        mov esi,0x10040
        mov edi,0x10080
        mov ecx,9
        rep movsw
        cld
        bts dword [0x10100],edx
        shld ebp,eax,7
        dec edx
        jnz .l1
        mov eax,ebp
        ret
.sub:   push dword [esp+4]
        pop  dword [0x10200]
        ret 0
.bad:   xor eax,eax
        ret
; virtual 8086 mode, IOPL 0
bits 16
vcode:  mov ax,0x1000
        mov ds,ax
        mov es,ax
        mov ebp,0x1111
        mov bx,40
.l:     xor si,si
        mov di,0x2001
        mov cx,99
        cld
        rep movsw
        mov si,1
        mov di,0x2002
        mov cx,190
        repe cmpsb
        add bp,cx
        mov cx,[si]
        add ebp,ecx
        mov ax,ss                                                   ; other stack for a moment
        mov dx,sp
        mov ss,ax
        mov sp,dx
        push bp
        pushad
        popad
        pop dx
        adc bp,dx
        rol ebp,3
        lodsb
        aam
        add bp,ax
        dec bx
        jnz .l
        mov eax,ebp
        int 0x80
        times 0xFFF0-($-$$) db 0
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
