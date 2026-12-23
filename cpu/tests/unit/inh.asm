; An interrupt has to wait for one more instruction behind STI, MOV SS and POP SS. The simulator raises INTR or NMI 1 to 64 clocks after a write to port 2F0h or 2F4h, so
; that it falls on every clock of a short sequence. The byte at the interrupted address tells where it was taken: a marker instruction stands where it must not be.
; Flat protected mode without paging, ring 0, image at F0000h. One line of text for each case on E9h, failed cases to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
IDTB equ 0x3000
bad  equ 0x4000
cnt  equ 0x4004
err  equ 0x4008
mark equ 0x400C
dly  equ 0x4010
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
gdtr:   dw $-gdt-1
        dd F(gdt)
idtr:   dw 65*8-1
        dd IDTB
bits 32
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7DF0
        cld
        mov dword [bad],0
        mov edi,IDTB                                                ; 65 interrupt gates, all to one handler
        mov eax,F(hnd)
        mov ecx,65
.i:     mov edx,eax
        and edx,0xFFFF
        or  edx,0x00080000
        mov [edi],edx
        mov edx,eax
        mov dx,0x8E00
        mov [edi+4],edx
        add edi,8
        loop .i
        lidt [F(idtr)]
        mov ebp,F(table)
        mov ebp,F(table)
next:   mov ebx,[ebp]
        test ebx,ebx
        jz  done
        movzx eax,byte [ebp+4]
        mov [mark],eax
        mov dword [cnt],0
        mov dword [err],0
        mov dword [dly],1
.d:     movzx eax,word [dly]
        mov dx,[ebp+6]
        or  eax,0x400000                                            ; vector 40h
        out dx,eax
        mov eax,ss
        call ebx
        mov ecx,64                                                  ; what is still waiting or comes later is taken here: the loop is longer than the 64 clocks
        sti                                                         ; of the last delay on any core, however short the sequence was
        nop
.w:     loop .w
        cli
        xor eax,eax
        mov dx,0x2F0
        out dx,eax
        inc dword [dly]
        cmp dword [dly],65
        jb  .d
        mov esi,F(tok)
        cmp dword [err],0
        jne .b
        cmp dword [cnt],64                                          ; each one was taken once
        je  .p
.b:     mov esi,F(tbad)
        inc dword [bad]
.p:     call puts
        lea esi,[ebp+8]
        call puts
        mov al,10
        out 0xE9,al
.z:     lodsb
        test al,al
        jnz .z
        mov ebp,esi
        jmp next
hnd:    push eax                                                    ; [esp+4]: the interrupted address
        push edx
        inc dword [cnt]
        mov eax,[esp+8]
        movzx eax,byte [eax]
        cmp eax,[mark]
        jne .o
        inc dword [err]
.o:     xor eax,eax
        mov dx,0x2F0                                                ; INTR down
        out dx,eax
        pop edx
        pop eax
        iret
s1:
%rep 12
        sti
        cli
%endrep
        ret
s2:     sti
        cli
        sti
        cmc
        cli
        times 6 nop
        sti
        cmc
        cli
        ret
s3:     sti
        nop
%rep 12
        mov ss,eax
        cmc
%endrep
        cli
        ret
s4:     sti
        nop
%rep 10
        push eax
        pop ss
        cmc
%endrep
        cli
        ret
s5:
%rep 12
        mov ss,eax
        cmc
%endrep
        ret
s6:
%rep 8
        push eax
        pop ss
        cmc
%endrep
        ret
s7:     sti                                                         ; the wait for INTR of every idle loop
        hlt
        cli
        ret
%macro T 4+                                                         ; routine, marker, port, name
        dd F(%1)
        dw %2,%3
        db %4,0
%endmacro
done:   mov eax,[bad]
        mov dx,0xE8
        out dx,eax
        hlt
        jmp done
puts:   push eax
        push edx
        push esi
        mov dx,0xE9
.l:     lodsb
        test al,al
        jz  .e
        out dx,al
        jmp .l
.e:     pop esi
        pop edx
        pop eax
        ret
tok:    db "ok   ",0
tbad:   db "FAIL ",0
table:  T s1,0xFA,0x2F0,"STI, CLI: INTR is never taken between them"
        T s2,0xF5,0x2F0,"STI, CMC, CLI: INTR is not taken before the CMC"
        T s3,0xF5,0x2F0,"MOV SS: INTR waits for the next instruction"
        T s4,0xF5,0x2F0,"POP SS: INTR waits for the next instruction"
        T s5,0xF5,0x2F4,"MOV SS: NMI waits for the next instruction"
        T s6,0xF5,0x2F4,"POP SS: NMI waits for the next instruction"
        T s7,0xF4,0x2F0,"STI, HLT: INTR ends the HLT and is not taken before it"
        dd 0
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
