; Breakpoints (DR0-3, DR6, DR7), coprocessor escapes without an x87, LOCK at the CS limit, and the reset by LIDT with limit 0.
; Flat protected mode, ring 0, 64 KB image at F0000h. One line of text for each check on E9h, number of failed checks to port E8h.
; -DEND=1 ends with LIDT limit 0 and INT 3 in protected mode, -DEND=2 in real mode: the processor has to shut down.
%ifndef END
%define END 0
%endif
%define F(x) (0xF0000+(x))
D   equ 0x5000                                                      ; data
CS2 equ 0x5800                                                      ; short code segment
LOG equ 0x7000                                                      ; count, then 8 dwords for each event: vector eip flags dr6 dr7 ecx error
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
        dw 0x67,0x8000,0x8900,0, 0x67,0x8100,0x8900,0               ; 18, 20 TSS
        dw 0x0F,CS2,0x9B00,0x0040                                   ; 28 code, limit 0Fh
        dw 0xFFFF,0,0x9B0F,0, 0xFFFF,0,0x9300,0                     ; 30, 38 real-mode like code and data
gdtr:   dw $-gdt-1
        dd F(gdt)
bits 32
%macro CHK 5+                                                       ; events, eip, DR6, ecx (-1: any), name
        call chk
        dd %1,%2,%3,%4
        db %5,0
%endmacro
%macro SET 2                                                        ; DR0 (address), DR7
        mov eax,%1
        mov dr0,eax
        mov eax,%2
        mov dr7,eax
%endmacro
%define RW(n,t,l) (((t)|(l)<<2)<<(16+4*(n)))                        ; t: 0 execute 1 write 3 read or write; l: 0 1 byte 1 2 bytes 3 4 bytes
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x4FF0
        mov edi,0x5000
        xor eax,eax
        mov ecx,0x1000
        cld
        rep stosd
        mov edi,0x8800                                              ; IDT: 32 entries, stubs of 16 bytes
        mov eax,F(stub)
        mov ecx,32
.i:     mov ebx,eax
        and ebx,0xFFFF
        or  ebx,0x080000
        mov [edi],ebx
        mov ebx,eax
        mov bx,0x8E00
        mov [edi+4],ebx
        add edi,8
        add eax,16
        loop .i
        lidt [F(idtr)]
        mov esi,F(gdt)                                              ; GDT in RAM: a task switch writes the busy bits
        mov edi,0x8A00
        mov ecx,(gdtr-gdt)/4
        rep movsd
        lgdt [F(gdtr2)]
        mov dword [0x8100+0x1C],0                                   ; the other task
        mov dword [0x8100+0x20],F(task2)
        mov dword [0x8100+0x24],2
        mov dword [0x8100+0x38],0x4800
        mov dword [0x8100+0x48],0x10
        mov dword [0x8100+0x4C],8
        mov dword [0x8100+0x50],0x10
        mov dword [0x8100+0x54],0x10
        mov dword [0x8100+0x64],0x680000
        mov dword [0x8064],0x680000
        mov eax,0x18
        ltr ax
        mov dword [resume],F(unexp)
; ---- instruction breakpoints
        SET F(.a),1
.a:     nop
        CHK 1,F(.a),1,-1,"DR0 execute, local enable"
        mov eax,F(.b)
        mov dr1,eax
        mov eax,8
        mov dr7,eax
.b:     inc edx
        CHK 1,F(.b),2,-1,"DR1 execute, global enable"
        mov eax,F(.c)
        mov dr2,eax
        mov eax,F(.d)
        mov dr3,eax
        mov eax,0x90
        mov dr7,eax
.c:     nop
.d:     push eax
        pop eax
        CHK 2,F(.c),4,-1,"DR2 and DR3 execute"
        SET F(.e),0
.e:     nop
        CHK 0,0,0,-1,"DR0 set but not enabled"
        SET F(.f)+1,1
.f:     mov eax,0x12345678
        CHK 0,0,0,-1,"address inside an instruction does not match"
        SET F(.g),1
        jmp short .g
        nop
.g:     nop
        CHK 1,F(.g),1,-1,"target of a jump"
; ---- data breakpoints
        SET D,1|RW(0,1,0)
        mov byte [D],1
.h:     nop
        CHK 1,F(.h),1,-1,"write of a byte"
        SET D,1|RW(0,1,0)
        mov al,[D]
        mov [D+1],al
        CHK 0,0,0,-1,"write breakpoint: a read and the next byte do not match"
        SET D,1|RW(0,3,0)
        mov eax,[D]
.j:     nop
        CHK 1,F(.j),1,-1,"read and write breakpoint: read of a dword that holds the byte"
        SET D+3,1|RW(0,1,1)
        mov [D+1],al
        mov [D+2],al
.k:     nop
        CHK 1,F(.k),1,-1,"2 bytes: the low address bit is ignored"
        SET D+4,1|RW(0,1,3)
        mov [D+3],al
        mov [D+8],al
        mov [D+7],al
.l:     nop
        CHK 1,F(.l),1,-1,"4 bytes: neighbours do not match"
        SET D+6,1|RW(0,1,0)
        mov [D+3],eax
.m:     nop
        CHK 1,F(.m),1,-1,"dword across a dword boundary, hit in the second half"
        SET D+3,1|RW(0,3,0)
        mov eax,[D+3]
.n:     nop
        CHK 1,F(.n),1,-1,"dword across a dword boundary, hit in the first half"
        mov eax,D+8
        mov dr1,eax
        SET D+10,1|RW(0,1,0)|RW(1,3,3)
        inc dword [D+8]
.o:     nop
        CHK 1,F(.o),3,-1,"two matches at once, the second one not enabled"
        SET 0x4FEC,2|RW(0,1,3)
        push eax
.p:     pop eax
        xor eax,eax
        mov dr7,eax
        CHK 1,F(.p),1,-1,"push"
        SET D+0x20,1|RW(0,1,0)
        mov ebx,D+0x20
        pusha
        mov byte [ebx],7
.p2:    popa
        nop
        CHK 1,F(.p2),1,-1,"the event comes before the next instruction"
; ---- repeated string instructions
        SET D+0x48,1|RW(0,1,3)
        mov edi,D+0x40
        mov ecx,8
        mov eax,0x55AA55AA
.q:     rep stosd
        CHK 1,F(.q),1,5,"REP STOSD stops after the iteration that hit"
        SET D+0x43,1|RW(0,3,0)
        mov esi,D+0x40
        mov edi,D+0x80
        mov ecx,8
.r:     rep movsb
        CHK 1,F(.r),1,4,"REP MOVSB, read of the source"
        SET D+0x47,1|RW(0,3,0)
        mov esi,D+0x40
        mov edi,D+0x80
        mov ecx,8
        rep movsb
.s:     nop
        CHK 1,F(.s),1,0,"REP MOVSB, hit in the last iteration"
        cmp dword [D+0x84],0x55AA55AA
        setne al
        movzx eax,al
        add [LOG-4],eax
; ---- MOV SS
        mov dword [D],0x10
        SET D,1|RW(0,3,1)
        mov ss,[D]
        nop
.t:     nop
        CHK 1,F(.t),1,-1,"MOV SS holds a data breakpoint back for one instruction"
        SET F(.u),1
        mov ss,[D]
.u:     nop
        CHK 0,0,0,-1,"no instruction breakpoint right after MOV SS"
; ---- single step, general detect, task switch
        SET D,1|RW(0,1,0)
        pushfd
        or  dword [esp],0x100
        popfd
        mov byte [D],3
.v:     pushfd
        and dword [esp],~0x100
        popfd
        cmp dword [LOG+4+12],0x4001
        CHK 4,F(.v),0x4001,-1,"single step and data breakpoint in one event"
        SET 0,0x2000
.w:     mov eax,dr3
        mov ebx,dr7
        CHK 1,F(.w),0x2000,-1,"general detect, off again in the handler"
        SET 0x12345678,0x305                                        ; L0 L1 LE GE
        mov eax,0x30A                                               ; then G0 G1 LE GE as well
        mov ebx,dr7
        or  eax,ebx
        mov dr7,eax
        call 0x20:0
        mov eax,dr7
        and eax,0x3FF
        mov [LOG],eax
        CHK 0x20A,0,0,-1,"a task switch clears L0-L3 and LE only"
; ---- no x87: EM = TS = 0
        mov dword [D],0x5A5A5A5A
        xor eax,eax
        clts                                                        ; the task switch has set TS
        fninit
        fnstsw ax
        mov [LOG],eax
        CHK 0xFFFF,0,0,-1,"FNSTSW AX reads FFFFh"
        fnstsw [D]
        mov eax,[D]
        mov [LOG],eax
        CHK 0x5A5AFFFF,0,0,-1,"FNSTSW m16"
        mov dword [D],0x5A5A5A5A
        fnstcw [D+1]
        mov eax,[D]
        mov [LOG],eax
        CHK 0x5AFFFF5A,0,0,-1,"FNSTCW m16"
        mov eax,cr0
        or  eax,4
        mov cr0,eax
        mov dword [resume],F(.x2)
.x1:    fnstsw ax
.x2:    CHK 1,F(.x1),0x700,-1,"EM = 1: #NM"
        mov eax,cr0
        and eax,~4
        or  eax,8
        mov cr0,eax
        mov dword [resume],F(.y2)
.y1:    fnstcw [D]
.y2:    CHK 1,F(.y1),0x700,-1,"TS = 1: #NM"
        mov dword [resume],F(.z2)
        fwait                                                       ; MP = 0
        mov eax,cr0
        or  eax,2
        mov cr0,eax
.z1:    fwait
.z2:    CHK 1,F(.z1),0x700,-1,"WAIT: #NM with TS and MP only"
        clts
; ---- LOCK on an instruction that does not take it
        mov dword [CS2+4],0x90F0                                    ; LOCK NOP inside the limit
        mov dword [resume],F(.aa)
        jmp 0x28:4
.aa:    CHK 1,4,0x600,-1,"wrong LOCK: #UD"
        mov word [CS2+0xE],0xBFF0                                   ; LOCK MOV EDI,imm32, runs past the limit
        mov dword [resume],F(.ab)
        jmp 0x28:0xE
.ab:    CHK 1,0xE,0xD00,-1,"wrong LOCK past the CS limit: #GP"
        mov word [CS2+0xE],0xFF0F                                   ; undefined opcode that ends at the limit
        mov dword [resume],F(.ac)
        jmp 0x28:0xE
.ac:    CHK 1,0xE,0x600,-1,"undefined opcode at the limit: #UD"
%if END=1
        lidt [F(idt0)]
        int3
%elif END=2
        jmp 0x30:.r16
bits 16
.r16:   mov ax,0x38
        mov ss,ax
        mov ds,ax
        mov eax,0
        mov cr0,eax
        jmp 0xF000:.r2
.r2:    xor ax,ax
        mov ss,ax
        mov sp,0x4000
        lidt [cs:idt0]
        int3
bits 32
%endif
        mov eax,[LOG-4]
        mov dx,0xE8
        out dx,eax
.end:   hlt
        jmp .end
unexp:  CHK -1,0,0,-1,"unexpected exception"
        mov eax,1
        out 0xE8,eax
        hlt
task2:  iretd
        jmp task2
; ---------------------------------------------------------------- compare the log with what stands behind the call
chk:    push eax
        xor eax,eax
        mov dr7,eax
        mov dr6,eax
        pop eax
        pushfd
        pusha
        mov esi,[esp+36]
        mov edi,LOG
        mov edx,1
        mov eax,[esi]
        cmp eax,[LOG]                                               ; events
        jne .bad
        test eax,eax
        jz  .ok
        cmp eax,32
        ja  .ok
        mov eax,[esi+4]
        cmp eax,[LOG+4+4]
        jne .bad
        mov eax,[esi+8]
        test eax,0xF00                                              ; vector << 8 for the other exceptions
        jz  .dr6
        shr eax,8
        cmp eax,[LOG+4]
        jne .bad
        jmp .ok
.dr6:   mov ebx,[LOG+4+12]
        and ebx,0xE00F
        cmp eax,ebx
        jne .bad
        mov eax,[esi+12]
        cmp eax,-1
        je  .ok
        cmp eax,[LOG+4+20]
        jne .bad
.ok:    xor edx,edx
.bad:   mov ebx,F(tok)
        test edx,edx
        jz  .p
        inc dword [LOG-4]
        mov ebx,F(tbad)
.p:     call puts
        lea ebx,[esi+16]
        call puts
        mov esi,ebx
        test edx,edx
        jz  .nl
        mov ebx,F(tgot)
        call puts
        mov ebp,LOG
        mov ecx,8
.h:     mov eax,[ebp]
        call hex
        add ebp,4
        loop .h
.nl:    mov ebx,F(nl)
        call puts
        mov dword [LOG],0
        mov [esp+36],esi
        popa
        popfd
        ret
puts:   push eax
.l:     mov al,[ebx]
        inc ebx
        test al,al
        jz  .x
        out 0xE9,al
        jmp .l
.x:     pop eax
        ret
hex:    push ecx
        mov ecx,8
.l:     rol eax,4
        push eax
        and al,15
        cmp al,10
        sbb al,0x69
        das
        out 0xE9,al
        pop eax
        loop .l
        mov al,' '
        out 0xE9,al
        pop ecx
        ret
tok:    db "ok    ",0
tbad:   db "FAIL  ",0
tgot:   db "   got ",0
nl:     db 10,0
; ---------------------------------------------------------------- exceptions
resume  equ LOG-8
        align 16
stub:
%assign i 0
%rep 32
        align 16
  %if i=8 || (i>=10 && i<=14)
        nop
        nop
  %else
        push byte 0
  %endif
        push byte i
        jmp near exc
  %assign i i+1
%endrep
exc:    push ds                                                     ; [esp]: ds vector error eip cs flags
        push eax
        push ebx
        mov eax,0x10
        mov ds,eax
        mov ebx,[LOG]
        inc dword [LOG]
        shl ebx,5
        add ebx,LOG+4
        mov eax,[esp+12]
        mov [ebx],eax
        mov eax,[esp+20]
        mov [ebx+4],eax
        mov eax,[esp+28]
        mov [ebx+8],eax
        mov eax,dr6
        mov [ebx+12],eax
        mov eax,dr7
        mov [ebx+16],eax
        mov [ebx+20],ecx
        xor eax,eax
        mov dr6,eax
        cmp dword [esp+12],1
        jne .f
        or  dword [esp+28],0x10000                                  ; RF: do not stop at the same place again
        pop ebx
        pop eax
        pop ds
        add esp,8
        iretd
.f:     mov eax,[resume]
        mov [esp+20],eax
        mov dword [esp+24],8
        pop ebx
        pop eax
        pop ds
        add esp,8
        iretd
idtr:   dw 0xFF
        dd 0x8800
gdtr2:  dw gdtr-gdt-1
        dd 0x8A00
idt0:   dw 0
        dd 0
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
