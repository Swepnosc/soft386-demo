; POPA and POPAD that fault in the middle, at a missing page (#PF) and at the limit of the stack segment (#SS). Like a 386 the core writes each register as soon as it is
; read, in the order EDI, ESI, EBP, (ESP skipped), EBX, EDX, ECX, EAX; ESP changes last. So the handler has to see the new values of what was read before the fault, the
; old values of the rest and the old ESP, and the restarted instruction has to give every register. The manual does not say what a fault leaves in the registers; the
; recordings of a 386EX with a POPA at the end of the segment do (opcodes 61 and 66 61 of SingleStepTests/80386).
; The stack begins 0 to 31 bytes (POPA: 0 to 15) in front of address 21000h, so that the cut falls between two reads and inside each. Flat protected mode, ring 0, image
; at F0000h. One line of text for each group on E9h, number of failed groups to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF,0x0042930000000FFF      ; 18h: stack segment that ends at 20FFFh
gdtr:   dw $-gdt-1
        dd F(gdt)
idtr:   dw 15*8-1
        dd 0x8800
bits 32
CUT     equ 0x21000
sav     equ 0x9000                                                  ; what the handler saw: EDI ESI EBP ESP EBX EDX ECX EAX
vec     equ 0x9020
ecode   equ 0x9024
cr2_    equ 0x9028
nflt    equ 0x902C
aft     equ 0x9040                                                  ; registers behind the instruction, the same order
old     equ 0x9060                                                  ; registers in front of it, the same order, and what they should be
new     equ 0x9080
off     equ 0x90A0
bad     equ 0x90A4
errs    equ 0x90A8
esp_    equ 0x90AC
PTE     equ 0x2000+(CUT>>12)*4
%macro SAVE 1
        mov [%1],edi
        mov [%1+4],esi
        mov [%1+8],ebp
        mov [%1+12],esp
        mov [%1+16],ebx
        mov [%1+20],edx
        mov [%1+24],ecx
        mov [%1+28],eax
%endmacro
h_ss:   SAVE sav
        mov dword [vec],12
        mov eax,0x10                                                ; a stack segment without the limit
        mov ss,eax
        jmp short h
h_pf:   SAVE sav
        mov dword [vec],14
        mov eax,cr2
        mov [cr2_],eax
        mov dword [PTE],CUT+3
        mov eax,cr3
        mov cr3,eax
h:      inc dword [nflt]
        pop dword [ecode]
        mov edi,[sav]
        mov esi,[sav+4]
        mov ebp,[sav+8]
        mov ebx,[sav+16]
        mov edx,[sav+20]
        mov ecx,[sav+24]
        mov eax,[sav+28]
        iretd
; %1 32 or 16, %2 vector, %3 name
%macro GRP 3
        mov dword [errs],0
        mov dword [off],0
%%n:    xor ecx,ecx                                                 ; what is on the stack, and the registers before
%%f:    mov eax,ecx
        imul eax,eax,0x01234567
        add eax,0x81C3A5E7
        mov [new+4*ecx],eax
        imul eax,ecx,0x01010101
        add eax,0xF0E0D0C0
        mov [old+4*ecx],eax
        inc ecx
        cmp ecx,8
        jb  %%f
        mov edi,CUT
        sub edi,[off]
        mov [esp_],edi
        mov [old+12],edi
        mov dword [PTE],CUT+3
        mov eax,cr3
        mov cr3,eax
        xor ecx,ecx
%%g:    mov eax,[new+4*ecx]
  %if %1=32
        stosd
  %else
        stosw
        mov edx,[old+4*ecx]                                         ; the upper half stays
        shr edx,16
        mov [new+4*ecx+2],dx
  %endif
        inc ecx
        cmp ecx,8
        jb  %%g
        mov [new+12],edi                                            ; ESP behind the instruction
        xor eax,eax
        mov [nflt],eax
        mov [vec],eax
        mov [cr2_],eax
        dec eax
        mov [ecode],eax
  %if %2=14
        mov dword [PTE],0
        mov eax,cr3
        mov cr3,eax
  %else
        mov eax,0x18
        mov ss,eax
  %endif
        mov edi,[old]
        mov esi,[old+4]
        mov ebp,[old+8]
        mov esp,[old+12]
        mov ebx,[old+16]
        mov edx,[old+20]
        mov ecx,[old+24]
        mov eax,[old+28]
  %if %1=32
        popad
  %else
        popaw
  %endif
        SAVE aft
        mov eax,0x10
        mov ss,eax
        mov esp,0x7000
        cmp dword [nflt],1                                          ; one fault, the right one
        jne near %%b
        cmp dword [vec],%2
        jne near %%b
        cmp dword [ecode],0
        jne near %%b
  %if %2=14
        cmp dword [cr2_],CUT
        jne near %%b
  %endif
        mov eax,[old+12]                                            ; the handler: ESP old, less the frame of four dwords
        sub eax,16
        cmp [sav+12],eax
        jne near %%b
        mov ebx,[off]                                               ; reads that were complete
        shr ebx,%1/16
        xor ecx,ecx
%%h:    cmp ecx,3
        je  %%s
        mov eax,[new+4*ecx]
        cmp ecx,ebx
        jb  %%w
        mov eax,[old+4*ecx]
%%w:    cmp eax,[sav+4*ecx]
        jne %%b
%%s:    mov eax,[new+4*ecx]                                         ; behind the instruction
        cmp eax,[aft+4*ecx]
        jne %%b
        inc ecx
        cmp ecx,8
        jb  %%h
        jmp short %%k
%%b:    inc dword [errs]
%%k:    inc dword [off]
        cmp dword [off],%1
        jb  near %%n
        mov esi,F(%%t)
        call line
        jmp short %%e
%%t:    db %3,0
%%e:
%endmacro
line:   push esi                                                    ; "ok" or "FAIL" and the text at ESI
        mov esi,F(tok)
        cmp dword [errs],0
        je .o
        inc dword [bad]
        mov esi,F(tbad)
.o:     call puts
        pop esi
        call puts
        mov al,10
        out 0xE9,al
        ret
puts:   lodsb
        test al,al
        jz .x
        out 0xE9,al
        jmp puts
.x:     ret
tok:    db "ok    ",0
tbad:   db "FAIL  ",0
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7000
        cld
        mov dword [bad],0
%macro GATE 2
        mov eax,F(%2)
        mov edx,eax
        and eax,0xFFFF
        or  eax,0x080000
        mov dx,0x8E00
        mov [0x8800+8*%1],eax
        mov [0x8804+8*%1],edx
%endmacro
        GATE 12,h_ss
        GATE 14,h_pf
        lidt [F(idtr)]
        mov edi,0x1000                                              ; the first 4 MB, one to one
        mov ecx,1024
        xor eax,eax
        rep stosd
        mov dword [0x1000],0x2003
        mov edi,0x2000
        mov eax,3
        mov ecx,1024
.m:     stosd
        add eax,0x1000
        loop .m
        mov eax,0x1000
        mov cr3,eax
        mov eax,cr0
        or  eax,0x80000000
        mov cr0,eax
        jmp short $+2
        GRP 32,14,"POPAD into a missing page, 32 places"
        GRP 16,14,"POPA into a missing page, 16 places"
        GRP 32,12,"POPAD over the limit of the stack segment, 32 places"
        GRP 16,12,"POPA over the limit of the stack segment, 16 places"
        mov eax,[bad]
        mov dx,0xE8
        out dx,eax
        mov dx,0x8900                                               ; ends Bochs
        mov esi,F(bye)
        mov ecx,8
        rep outsb
.h:     hlt
        jmp .h
bye:    db "Shutdown"
        times 0xFFF0-($-$$) db 0xFF
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0xFF
