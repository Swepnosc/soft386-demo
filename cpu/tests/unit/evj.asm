; An event (single step, code or data breakpoint, NMI, INTR) that waits while an instruction ends and a relative JMP or CALL stands decoded behind it. Every event has to
; reach its handler exactly once, at the right address. An instruction (P) that may still jump or trap is put in front of each form of the relative jump (Q), in 32-bit and in
; 16-bit code, once with a full and once with an empty prefetch queue. Protected mode without paging, ring 0, image at F0000h, code segments with that base. One line of
; text for each pair on E9h, failed pairs to port E8h. The letters behind FAIL name what went wrong: S single step, C code breakpoint, D data breakpoint, N NMI, I INTR.
; NMI and INTR come from ports 2F4h and 2F0h of the simulator, a number of clocks after the write that grows until the event comes behind the code under test. Bochs does
; not have them and leaves these two out. Without -DALL they are tried on 90 of the 300 pairs only, the others take single steps and breakpoints. W: the first delay was too long already, make D0 smaller.
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp 0x08:pm
%define D0 60                                                      ; first delay: the event still comes before the code under test
%ifndef DINT
%define DINT 1000                                                  ; clocks until the INTR that ends a HLT behind the NMI. It has to come after the NMI handler, with slow memory
%endif                                                             ; too: taken between its IRET and the HLT it leaves nothing that ends the HLT, on any 386
IDTB equ 0x3000
bad  equ 0x4000
cnt  equ 0x4004                                                     ; NMI, 401Ch: INTR taken
nlog equ 0x4008                                                     ; debug exceptions inside the code under test, and their addresses
lost equ 0x400C                                                     ; letters of the checks that failed
have equ 0x4010                                                     ; the simulator is there
dlyv equ 0x4028
evip equ 0x402C                                                     ; address at which NMI or INTR was taken
CAP  equ 200
DDIV equ 12
backp equ 0x4030
new  equ 0x4034
farp equ 0x4014
cnti equ 0x401C
ssm  equ 0x4020
dbm  equ 0x4024
log  equ 0x4040
align 8
gdt:    dq 0,0x00409B0F0000FFFF,0x00CF93000000FFFF,0x00009B0F0000FFFF
gdtr:   dw $-gdt-1
        dd 0xF0000+gdt
idtr:   dw 65*8-1
        dd IDTB
bits 32
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7DF0
        cld
        xor eax,eax
        mov edi,IDTB
        mov ecx,(65*8+0x1000+0x100)/4
        rep stosd
%macro GATE 2
        mov dword [IDTB+8*%1],0x00080000+%2
        mov dword [IDTB+8*%1+4],0x00008E00
%endmacro
        GATE 0,h_de
        GATE 1,h_db
        GATE 2,h_nmi
        GATE 64,h_int
        lidt [cs:idtr]
        mov dword [ssm],0x10
        mov dx,0x2F0
        in  eax,dx
        cmp eax,0x11223344
        sete [have]
        mov ebp,table
; ---- table: dw code, selector, flags (1: a HLT, only NMI and INTR; 2: a DIV in front, later events; 4: no NMI and INTR), address of the data breakpoint exception, n, n addresses; name
next:   movzx eax,word [cs:ebp]
        test eax,eax
        jz  near done
        mov [farp],eax
        mov ax,[cs:ebp+2]
        mov [farp+4],ax
        mov dword [lost],0
        test byte [cs:ebp+4],1
        jnz near .ev
; single step
        call clr
        pushfd
        or  dword [esp],0x100
        popfd
        call far [farp]
        pushfd
        and dword [esp],~0x100
        popfd
        mov al,'S'
        call chkall
; a code breakpoint on every instruction in turn
        movzx edi,word [cs:ebp+8]
.c:     call clr
        movzx eax,word [cs:ebp+8+2*edi]
        push eax
        add eax,0xF0000
        mov dr0,eax
        mov eax,2
        mov dr7,eax
        call far [farp]
        xor eax,eax
        mov dr7,eax
        pop ebx
        mov al,'C'
        call chkone
        dec edi
        jnz .c
; a data breakpoint
        cmp word [cs:ebp+6],0
        jz  .ev
        call clr
        mov eax,dbm
        mov dr0,eax
        mov eax,ssm
        mov dr1,eax
        mov eax,0x00770000|0x0A                                     ; two words, read or write
        mov dr7,eax
        call far [farp]
        xor eax,eax
        mov dr7,eax
        movzx ebx,word [cs:ebp+6]
        mov al,'D'
        call chkone
; NMI, then INTR, one clock later each time
.ev:    cmp byte [have],0
        je  near .end
        test byte [cs:ebp+4],4
        jnz near .end
        mov eax,.b1
        call first
.n:     call clr
        test byte [cs:ebp+4],1
        jz  .n1
        mov dx,0x2F0                                                ; a HLT behind the NMI: INTR ends it
        mov eax,0x400000+DINT
        out dx,eax
.n1:    mov dx,0x2F4
        mov eax,[dlyv]
        mov ecx,1
        xor ebx,ebx
        out dx,eax
        xor edx,edx
        call far [farp]
.b1:  call wait_
        cmp dword [cnt],1
        mov al,'N'
        call note
        cmp dl,1
        call note
        cli
        mov dx,0x2F0
        xor eax,eax
        out dx,eax
        cmp dword [cnt],1
        je  .n4
        pushfd                                                      ; opens the NMIs again if one was lost
        push cs
        push dword .n4
        iret
.n4:    call more
        jc  .n
        mov eax,.b2
        call first
.i:     call clr
        test byte [cs:ebp+4],1
        jnz .i1
        sti
.i1:    mov dx,0x2F0
        mov eax,[dlyv]
        or  eax,0x400000
        mov ecx,1
        xor ebx,ebx
        out dx,eax
        xor edx,edx
        call far [farp]
.b2:  sti
        call wait_
        cli
        cmp dword [cnti],1
        mov al,'I'
        call note
        cmp dl,1
        call note
        mov dx,0x2F0
        xor eax,eax
        out dx,eax
        call more
        jc  .i
.end:   movzx ecx,word [cs:ebp+8]
        lea ebp,[ebp+10+2*ecx]
        mov esi,tok
        cmp dword [lost],0
        je  .p
        mov esi,tbad
        inc dword [bad]
.p:     call puts
        mov esi,lost
        mov edx,0xE9
.q:     mov al,[esi]
        test al,al
        jz  .r
        out dx,al
        inc esi
        jmp .q
.r:     mov al,' '
        out dx,al
        mov esi,ebp
        call puts
        mov ebp,esi
        mov al,10
        out dx,al
        jmp next
clr:    push eax
        xor eax,eax
        mov [cnt],eax
        mov [cnti],eax
        mov [evip],eax
        mov [nlog],eax
        mov dr6,eax
        mov ecx,1
        xor ebx,ebx
        xor edx,edx
        pop eax
        ret
first:  mov [backp],eax                                             ; eax: where the code under test comes back to
        mov eax,D0
        test byte [cs:ebp+4],2
        jz  .r
        add eax,DDIV                                                ; most of the DIV
.r:     mov [dlyv],eax
        mov byte [new],1
        ret
; next delay. CF is 1 while there is one: the event has not come behind the code yet
more:   cmp byte [new],0
        je  .g
        mov byte [new],0
        test byte [cs:ebp+4],1
        jnz .g
        movzx eax,word [cs:ebp+12]                                  ; the first of all comes at the second address or before it
        cmp eax,[evip]
        jae .g
        or  al,1                                                    ; ZF = 0
        mov al,'W'
        call note
.g:     inc dword [dlyv]
        mov eax,[dlyv]
        test byte [cs:ebp+4],1
        jz  .h
        cmp eax,D0+DDIV+60                                          ; a HLT waits for the event
        ret
.h:     cmp eax,CAP
        jae .r
        cmp dword [evip],code0                                      ; the harness stands before the code
        cmc
        jc  .r
        mov eax,[evip]
        cmp eax,[backp]
.r:     ret
wait_:  push ecx
        mov ecx,8
.w:     dec ecx
        jnz .w
        pop ecx
        ret
; al: letter to add when ZF is 0
note:   je  .r
        push ebx
        xor ebx,ebx
.l:     cmp byte [lost+ebx],al
        je  .d
        cmp byte [lost+ebx],0
        je  .s
        inc ebx
        jmp .l
.s:     mov [lost+ebx],al
.d:     pop ebx
.r:     ret
chkone: cmp dl,1                                                    ; exactly one exception, at ebx
        call note
        cmp dword [nlog],1
        call note
        cmp [log],ebx
        jmp note
chkall: cmp dl,1                                                    ; one exception for each address of the list
        call note
        movzx ecx,word [cs:ebp+8]
        cmp [nlog],ecx
        call note
.l:     movzx ebx,word [cs:ebp+8+2*ecx]
        cmp [log-4+4*ecx],ebx
        call note
        dec ecx
        jnz .l
        ret
puts:   push eax
        push edx
        mov dx,0xE9
.l:     mov al,[cs:esi]
        inc esi
        test al,al
        jz  .e
        out dx,al
        jmp .l
.e:     pop edx
        pop eax
        ret
h_de:   add dword [esp],2                                           ; behind the DIV
        iret
h_db:   push eax
        push ebx
        mov eax,[esp+8]
        cmp eax,code0
        jb  .o
        cmp eax,code1
        jae .o
        mov ebx,[nlog]
        and ebx,15
        mov [log+4*ebx],eax
        inc dword [nlog]
.o:     or  dword [esp+16],0x10000                                  ; RF: the instruction with the breakpoint runs now
        pop ebx
        pop eax
        iret
h_nmi:  inc dword [cnt]
        jmp h_ip
h_int:  inc dword [cnti]
h_ip:   push eax
        mov eax,[esp+4]
        mov [evip],eax
        pop eax
        iret
done:   mov eax,[bad]
        mov dx,0xE8
        out dx,eax
        hlt
        jmp done
tok:    db "ok  ",0
tbad:   db "FAIL ",0
; ---- code under test: [DIV] CMP P Q. P leaves the flags and registers alone, ZF is 1, (E)CX is 1, BX and EDX are 0. I stands before each instruction at which a single
; step ends and a code breakpoint works. Good code ends with DL = 1
%macro I 0
%%a:
%if N=0
%xdefine LIST %%a
%else
%xdefine LIST LIST,%%a
%endif
%assign N N+1
%endmacro
%macro PDEF 1                                                       ; %$n: what follows P, %$x: a place where it must not go
%assign NOI 0
%assign FL 0
%xdefine DBL 0
%if %1=0
%define PN "Jcc short, "
        I
        jnz short %$x
%elif %1=1
%define PN "Jcc near, "
        I
        jnz near %$x
%elif %1=2
%define PN "LOOP, "
        I
        loop %$x
%elif %1=3
%define PN "LOOPE, "
        I
        loope %$x
%elif %1=4
%define PN "JCXZ, "
        I
        jcxz %$x
%elif %1=5
%define PN "Jcc that jumps, "
        I
        jz short %$n
%elif %1=6
%define PN "JMP, "
        I
        jmp short %$n
%elif %1=7
%define PN "RET, "
        I
        push %$n
        I
        ret
%elif %1=8
%define PN "MOV [m], "
        I
        mov [dbm],bx
%xdefine DBL %$n
%elif %1=9
%define PN "MOV [m], Jcc, "
        I
        mov [dbm],bx
%$k:    I
        jnz short %$x
%xdefine DBL %$k
%elif %1=10
%define PN "MOV SS, Jcc, "
        I
        mov ss,[ssm]
        jnz short %$x
%xdefine DBL %$n
%elif %1=11
%define PN "MOV SS, "
        I
        mov ss,[ssm]
%assign NOI 1
%xdefine DBL %$t
%elif %1=12
%define PN "DIV with #DE, "
        I
        div dh
%assign NOI 1
%elif %1=13
%define PN "POP DS, "
        I
        push ds
        I
        pop ds
%elif %1=14
%define PN "POPF, "
        I
        pushf
        I
        popf
%elif %1=15
%define PN "INTO, "
        I
        into
%elif %1=16
%define PN "OUT, "
        I
        out 0xEB,al
%elif %1=17
%define PN "MOV CR0, "
        I
        mov eax,cr0
        I
        mov cr0,eax
%elif %1=18
%define PN "HLT, "
        sti
        hlt
%assign FL 1
%elif %1=19
%define PN "HLT, Jcc, "
        sti
        hlt
        jnz short %$x
%assign FL 1
%endif
%endmacro
%macro QDEF 1
%$n:
%if NOI=0
        I
%endif
%if %1=0
%define QN "JMP short"
%assign K 0
        jmp short %$t
%elif %1=1
%define QN "JMP near"
%assign K 0
        jmp near %$t
%elif %1=2
%define QN "JMP near, 66h"
%assign K 0
%if BT=32
        jmp word %$t
%else
        jmp dword %$t
%endif
%elif %1=3
%define QN "CALL"
%assign K BT/8
        call %$t
%elif %1=4
%define QN "CALL, 66h"
%assign K 6-BT/8
%if BT=32
        call word %$t
%else
        call dword %$t
%endif
%endif
%$x:    or  dl,0x80                                                 ; never
%$t:    I
        lea esp,[byte esp+K]
        I
        inc edx
        I
        o32 retf
%endmacro
%macro CASE 4                                                       ; P Q DIV bits
%push ev
%assign BT %4
%define LIST 0
%assign N 0
section .text
bits BT
%$s:
%if %3
        I
        div ecx
%endif
        I
        cmp bx,bx
        PDEF %1
        QDEF %2
%if BT=32
%define SL 0x08
%define BN " (32-bit code"
%else
%define SL 0x18
%define BN " (16-bit code"
%endif
section .tab
%assign NE 0
%ifndef ALL
%if %4=16 || %2=2 || %2=4 || (%1>12 && %1<18)
%assign NE 4
%endif
%endif
        dw %$s,SL,FL+2*%3+NE,DBL,N,LIST
%if %3
        db PN,QN,BN,", DIV in front)",0
%else
        db PN,QN,BN,")",0
%endif
section .text
%pop
%endmacro
section .tab follows=.text align=1
table:
section .text
code0:
%assign w 0
%rep 3
%assign p 0
%rep 20
%assign q 0
%rep 5
        CASE p,q,(w&1),(32-8*(w&2))
%assign q q+1
%endrep
%assign p p+1
%endrep
%assign w w+1
%endrep
code1:
section .tab
        dw 0
section .rst start=0xFFF0 vstart=0xFFF0
bits 16
        jmp 0xF000:start
        times 16-($-$$) db 0
