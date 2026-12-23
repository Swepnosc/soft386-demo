; clocks per instruction: each block repeats a piece of code 100 times. Port E4h marks start and end, sys prints the clocks.
; image at F0000h, flat protected mode, ring 0, paging off
bits 16
org 0
%define F(x) (0xF0000+(x))
s:      cli
        lgdt [cs:g]
        mov eax,1
        mov cr0,eax
        jmp dword 8:0xF0000+p
align 8
t:      dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF,0x00CFFB000000FFFF,0x00CFF3000000FFFF
        dw 0x67,0x8000,0x8900,0                                     ; 28 TSS
        dw 0x67,0x8100,0x8900,0                                     ; 30 TSS2
        dw ret_,8,0xEC00,0xF                            ; 38 call gate to ring 0, DPL 3
g:      dw $-t-1
        dd 0xF0000+t
bits 32
%macro M 2+                                                         ; name, code
        mov ecx,2                                                   ; the second time around the caches are warm
%%l:    mov eax,0xD0010000
        out 0xE4,eax
%rep 100
        %2
%endrep
        mov eax,0xD0020064
        out 0xE4,eax
        dec ecx
        jnz %%l
        mov esi,%%n
        jmp %%e
%%n:    db %1,10,0
%%e:    call pr
%endmacro
pr:     add esi,0xF0000
.l:     lodsb
        or al,al
        jz .e
        out 0xE9,al
        jmp .l
.e:     ret
ret_:   retf
p:      mov eax,16
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7000
        mov edi,0x8000
        xor eax,eax
        mov ecx,0x200
        rep stosd
        mov dword [0x8004],0x6000
        mov dword [0x8008],0x10
        mov eax,F(hi)                                               ; vector 40h
        and eax,0xFFFF
        or eax,0x80000
        mov [0x8800+0x40*8],eax
        mov dword [0x8804+0x40*8],0xFEE00
        lidt [F(id)]
        mov ax,0x28
        ltr ax
        mov ebx,0x9000
        mov edx,3
        M "nop",nop
        M "mov r,r",mov edx,ebx
        M "add r,r",add edx,ebx
        M "mov r,m",mov edx,[ebx]
        M "add r,m",add edx,[ebx+4]
        M "mov m,r",mov [ebx],edx
        M "add m,r",add [ebx],edx
        M "mov r,[b+i*4+d]",mov edx,[ebx+ecx*4+8]
        M "lea r,[b+i*4+d]",lea edx,[ebx+ecx*4+8]
        M "push r",push edx,
        add esp,400
        M "shl r,3",shl edx,3
        M "shr r,cl",shr edx,cl
        M "imul r,r",imul edx,ebx
        mov edx,1
        mov ebp,7
        %macro D 0
        xor edx,edx
        div ebp
        %endmacro
        M "xor + div r32",D
        M "jmp short",jmp short $+2
        M "jc not taken (clc)",{jc $+2}
        %macro CR 0
        call near rr
        %endmacro
        M "call + ret",CR
        %macro LM 0
        xchg esi,ebp
        mov esi,0x9000
        mov edi,0xA000
        xchg eax,ebp
        mov ecx,16
        rep movsd
        mov ecx,1
        %endmacro
        mov ebp,0x10
        M "mov ds,r (protected mode)",mov ds,bp
        M "int + iret, same ring",int 0x40
        %macro FC 0
        call 0x08:F(ret_)
        %endmacro
        M "far call + retf, same ring",FC
        mov dword [0x8120],F(tsk)                                   ; second task
        mov dword [0x8124],2
        mov dword [0x8138],0x5000
        mov dword [0x8148],0x10
        mov dword [0x814C],8
        mov dword [0x8150],0x10
        mov dword [0x8154],0x10
        %macro TS 0
        call 0x30:0
        %endmacro
        M "call TSS + iret (two task switches)",TS
        mov byte [0x8800+0x40*8+5],0xEE
        mov byte [0x8800+0x41*8+5],0
        push dword 0x23
        push dword 0x7800
        push dword 0x3002
        push dword 0x1B
        push dword F(u3)
        iretd
u3:     mov eax,0x23
        mov ds,eax
        mov es,eax
        M "int + iret, ring 3 to 0",int 0x40
        %macro CG 0
        call 0x38:0
        %endmacro
        M "call gate + retf, ring 3 to 0",CG
        mov eax,0
        out 0xE8,eax
        jmp $
tsk:    iretd
        jmp tsk
rr:     ret
hi:     iretd
id:     dw 0x7FF
        dd 0x8800
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:s
        times 0x10000-($-$$) db 0
