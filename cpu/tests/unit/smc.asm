; Code that is written and then reached by a jump. The manual asks for a jump behind the write and promises the new bytes when a jump comes after the write,
; so every form of write followed by JMP rel, CALL rel, Jcc, JMP reg or RET has to run the new code, whatever is in the cache and however long the write takes.
; Flat protected mode, ring 0, 64 KB image at F0000h. One line of text for each case on E9h, number of failed cases to port E8h.
%define F(x) (0xF0000+(x))
bits 16
org 0
start:  cli
        lgdt [cs:gdtr]
        mov eax,1
        mov cr0,eax
        jmp dword 0x08:F(pm)
align 8
gdt:    dq 0,0x00CF9B000000FFFF,0x00CF93000000FFFF
gdtr:   dw $-gdt-1
        dd F(gdt)
bits 32
ROOM    equ 0x20000                                                 ; the code of a case is copied here
pm:     mov eax,0x10
        mov ds,eax
        mov es,eax
        mov ss,eax
        mov esp,0x7FF0
        cld
        mov dword [bad],0
        mov ebp,F(table)
next:   mov esi,[ebp]
        test esi,esi
        jz  done
        mov dword [round],0
        xor ebx,ebx                                                 ; wrong results of this case
.r:     mov esi,[ebp]                                               ; six rounds: the writes start on another boundary, with a cold and a warm cache
        mov ecx,[ebp+4]
        mov edi,[round]
        and edi,6
        lea edi,[edi*2+edi+ROOM]
        mov [room],edi
        rep movsb
        push ebx
        push ebp
        mov ebx,[room]
        mov edx,[ebp+8]                                             ; offset of the byte that is changed: the immediate of MOV AL
        add edx,ebx
        mov ebp,3
.w:     mov eax,0x01010101                                          ; warm up: the old value has to come back
        call go
        cmp al,1
        jne .no
        dec ebp
        jnz .w
        mov eax,0x02020202
        call go
        cmp al,2
.no:    pop ebp
        pop ebx
        je  .g
        inc ebx
.g:     inc dword [round]
        cmp dword [round],8
        jb  .r
        mov esi,F(tok)
        test ebx,ebx
        jz  .p
        mov esi,F(tbad)
        inc dword [bad]
.p:     call puts
        lea esi,[ebp+12]
        call puts
        mov al,10
        out 0xE9,al
.z:     lodsb
        test al,al
        jnz .z
        mov ebp,esi
        jmp next
go:     pushad                                                      ; runs the case at EBX with the new value in EAX and its address in EDX; result in AL
        mov edi,edx
        mov ecx,1
        lea esi,[edx-1]
        mov [val],eax
        mov [esave],esp
        call ebx
        mov [esp+28],al
        popad
        ret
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
bad     equ 0x7FF8
round   equ 0x7FF4+0x100
room    equ 0x7FF4+0x104
val     equ 0x7FF4+0x108
esave   equ 0x7FF4+0x10C
tok:    db "ok   ",0
tbad:   db "FAIL ",0
; a case: write, jump to t. t is MOV AL,imm8 / RET and its imm8 is the byte at EDX = EDI
table:
        dd F(s0),e0-s0,t0-s0+1
        db "mov [edx],al, jmp short",0
        dd F(s1),e1-s1,t1-s1+1
        db "mov [edx],al, jmp rel32",0
        dd F(s2),e2-s2,t2-s2+1
        db "mov [edx],al, call rel32",0
        dd F(s3),e3-s3,t3-s3+1
        db "mov [edx],al, nop, jmp short",0
        dd F(s4),e4-s4,t4-s4+1
        db "mov [edx],al, jz, taken",0
        dd F(s5),e5-s5,t5-s5+1
        db "mov [edx],al, jmp reg",0
        dd F(s6),e6-s6,t6-s6+1
        db "mov [edx-1],ax (word, opcode and imm), jmp short",0
        dd F(s7),e7-s7,t7-s7+1
        db "mov [edx-1],ax (word, opcode and imm), jmp rel32",0
        dd F(s8),e8-s8,t8-s8+1
        db "mov [edx-1],ax (word, opcode and imm), call rel32",0
        dd F(s9),e9-s9,t9-s9+1
        db "mov [edx-1],ax (word, opcode and imm), nop, jmp short",0
        dd F(s10),e10-s10,t10-s10+1
        db "mov [edx-1],ax (word, opcode and imm), jz, taken",0
        dd F(s11),e11-s11,t11-s11+1
        db "mov [edx-1],ax (word, opcode and imm), jmp reg",0
        dd F(s12),e12-s12,t12-s12+1
        db "stosb, jmp short",0
        dd F(s13),e13-s13,t13-s13+1
        db "stosb, jmp rel32",0
        dd F(s14),e14-s14,t14-s14+1
        db "stosb, call rel32",0
        dd F(s15),e15-s15,t15-s15+1
        db "stosb, nop, jmp short",0
        dd F(s16),e16-s16,t16-s16+1
        db "stosb, jz, taken",0
        dd F(s17),e17-s17,t17-s17+1
        db "stosb, jmp reg",0
        dd F(s18),e18-s18,t18-s18+1
        db "rep stosb, one round, jmp short",0
        dd F(s19),e19-s19,t19-s19+1
        db "rep stosb, one round, jmp rel32",0
        dd F(s20),e20-s20,t20-s20+1
        db "rep stosb, one round, call rel32",0
        dd F(s21),e21-s21,t21-s21+1
        db "rep stosb, one round, nop, jmp short",0
        dd F(s22),e22-s22,t22-s22+1
        db "rep stosb, one round, jz, taken",0
        dd F(s23),e23-s23,t23-s23+1
        db "rep stosb, one round, jmp reg",0
        dd F(s24),e24-s24,t24-s24+1
        db "xchg [edx],al, jmp short",0
        dd F(s25),e25-s25,t25-s25+1
        db "xchg [edx],al, jmp rel32",0
        dd F(s26),e26-s26,t26-s26+1
        db "xchg [edx],al, call rel32",0
        dd F(s27),e27-s27,t27-s27+1
        db "xchg [edx],al, nop, jmp short",0
        dd F(s28),e28-s28,t28-s28+1
        db "xchg [edx],al, jz, taken",0
        dd F(s29),e29-s29,t29-s29+1
        db "xchg [edx],al, jmp reg",0
        dd F(s30),e30-s30,t30-s30+1
        db "and [edx],0 / or [edx],al, jmp short",0
        dd F(s31),e31-s31,t31-s31+1
        db "and [edx],0 / or [edx],al, jmp rel32",0
        dd F(s32),e32-s32,t32-s32+1
        db "and [edx],0 / or [edx],al, call rel32",0
        dd F(s33),e33-s33,t33-s33+1
        db "and [edx],0 / or [edx],al, nop, jmp short",0
        dd F(s34),e34-s34,t34-s34+1
        db "and [edx],0 / or [edx],al, jz, taken",0
        dd F(s35),e35-s35,t35-s35+1
        db "and [edx],0 / or [edx],al, jmp reg",0
        dd F(s36),e36-s36,t36-s36+1
        db "mov [edx],al behind two other stores, jmp short",0
        dd F(s37),e37-s37,t37-s37+1
        db "mov [edx],al behind two other stores, jmp rel32",0
        dd F(s38),e38-s38,t38-s38+1
        db "mov [edx],al behind two other stores, call rel32",0
        dd F(s39),e39-s39,t39-s39+1
        db "mov [edx],al behind two other stores, nop, jmp short",0
        dd F(s40),e40-s40,t40-s40+1
        db "mov [edx],al behind two other stores, jz, taken",0
        dd F(s41),e41-s41,t41-s41+1
        db "mov [edx],al behind two other stores, jmp reg",0
        dd F(s42),e42-s42,t42-s42+1
        db "push ax over the code, jmp short",0
        dd F(s43),e43-s43,t43-s43+1
        db "push ax over the code, jmp rel32",0
        dd F(s44),e44-s44,t44-s44+1
        db "push ax over the code, nop, jmp short",0
        dd F(s45),e45-s45,t45-s45+1
        db "push ax over the code, jz, taken",0
        dd F(s46),e46-s46,t46-s46+1
        db "push ax over the code, jmp reg",0
        dd F(s47),e47-s47,t47-s47+1
        db "mov [edx+ecx-1],al, jmp short",0
        dd F(s48),e48-s48,t48-s48+1
        db "mov [edx+ecx-1],al, jmp rel32",0
        dd F(s49),e49-s49,t49-s49+1
        db "mov [edx+ecx-1],al, call rel32",0
        dd F(s50),e50-s50,t50-s50+1
        db "mov [edx+ecx-1],al, nop, jmp short",0
        dd F(s51),e51-s51,t51-s51+1
        db "mov [edx+ecx-1],al, jz, taken",0
        dd F(s52),e52-s52,t52-s52+1
        db "mov [edx+ecx-1],al, jmp reg",0
        dd 0
s0:
 mov [edx],al
 jmp short t0
 times 3 int3
t0: mov al,0
 ret
e0:
s1:
 mov [edx],al
 jmp near t1
 times 3 int3
t1: mov al,0
 ret
e1:
s2:
 mov [edx],al
 call t2
 ret
 times 3 int3
t2: mov al,0
 ret
e2:
s3:
 mov [edx],al
 nop
 jmp short t3
 times 3 int3
t3: mov al,0
 ret
e3:
s4:
 cmp eax,eax
 mov [edx],al
 jz near t4
 jmp near t4
 times 3 int3
t4: mov al,0
 ret
e4:
s5:
 mov [edx],al
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t5: mov al,0
 ret
e5:
s6:
 mov ah,al
 mov al,0B0h
 mov [edx-1],ax
 jmp short t6
 times 3 int3
t6: mov al,0
 ret
e6:
s7:
 mov ah,al
 mov al,0B0h
 mov [edx-1],ax
 jmp near t7
 times 3 int3
t7: mov al,0
 ret
e7:
s8:
 mov ah,al
 mov al,0B0h
 mov [edx-1],ax
 call t8
 ret
 times 3 int3
t8: mov al,0
 ret
e8:
s9:
 mov ah,al
 mov al,0B0h
 mov [edx-1],ax
 nop
 jmp short t9
 times 3 int3
t9: mov al,0
 ret
e9:
s10:
 cmp eax,eax
 mov ah,al
 mov al,0B0h
 mov [edx-1],ax
 jz near t10
 jmp near t10
 times 3 int3
t10: mov al,0
 ret
e10:
s11:
 mov ah,al
 mov al,0B0h
 mov [edx-1],ax
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t11: mov al,0
 ret
e11:
s12:
 stosb
 jmp short t12
 times 3 int3
t12: mov al,0
 ret
e12:
s13:
 stosb
 jmp near t13
 times 3 int3
t13: mov al,0
 ret
e13:
s14:
 stosb
 call t14
 ret
 times 3 int3
t14: mov al,0
 ret
e14:
s15:
 stosb
 nop
 jmp short t15
 times 3 int3
t15: mov al,0
 ret
e15:
s16:
 cmp eax,eax
 stosb
 jz near t16
 jmp near t16
 times 3 int3
t16: mov al,0
 ret
e16:
s17:
 stosb
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t17: mov al,0
 ret
e17:
s18:
 rep stosb
 jmp short t18
 times 3 int3
t18: mov al,0
 ret
e18:
s19:
 rep stosb
 jmp near t19
 times 3 int3
t19: mov al,0
 ret
e19:
s20:
 rep stosb
 call t20
 ret
 times 3 int3
t20: mov al,0
 ret
e20:
s21:
 rep stosb
 nop
 jmp short t21
 times 3 int3
t21: mov al,0
 ret
e21:
s22:
 cmp eax,eax
 rep stosb
 jz near t22
 jmp near t22
 times 3 int3
t22: mov al,0
 ret
e22:
s23:
 rep stosb
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t23: mov al,0
 ret
e23:
s24:
 xchg [edx],al
 jmp short t24
 times 3 int3
t24: mov al,0
 ret
e24:
s25:
 xchg [edx],al
 jmp near t25
 times 3 int3
t25: mov al,0
 ret
e25:
s26:
 xchg [edx],al
 call t26
 ret
 times 3 int3
t26: mov al,0
 ret
e26:
s27:
 xchg [edx],al
 nop
 jmp short t27
 times 3 int3
t27: mov al,0
 ret
e27:
s28:
 cmp eax,eax
 xchg [edx],al
 jz near t28
 jmp near t28
 times 3 int3
t28: mov al,0
 ret
e28:
s29:
 xchg [edx],al
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t29: mov al,0
 ret
e29:
s30:
 and byte [edx],0
 or [edx],al
 jmp short t30
 times 3 int3
t30: mov al,0
 ret
e30:
s31:
 and byte [edx],0
 or [edx],al
 jmp near t31
 times 3 int3
t31: mov al,0
 ret
e31:
s32:
 and byte [edx],0
 or [edx],al
 call t32
 ret
 times 3 int3
t32: mov al,0
 ret
e32:
s33:
 and byte [edx],0
 or [edx],al
 nop
 jmp short t33
 times 3 int3
t33: mov al,0
 ret
e33:
s34:
 and byte [edx],0
 or [edx],al
 cmp eax,eax
 jz near t34
 jmp near t34
 times 3 int3
t34: mov al,0
 ret
e34:
s35:
 and byte [edx],0
 or [edx],al
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t35: mov al,0
 ret
e35:
s36:
 mov [7F00h],eax
 mov [7F04h],eax
 mov [edx],al
 jmp short t36
 times 3 int3
t36: mov al,0
 ret
e36:
s37:
 mov [7F00h],eax
 mov [7F04h],eax
 mov [edx],al
 jmp near t37
 times 3 int3
t37: mov al,0
 ret
e37:
s38:
 mov [7F00h],eax
 mov [7F04h],eax
 mov [edx],al
 call t38
 ret
 times 3 int3
t38: mov al,0
 ret
e38:
s39:
 mov [7F00h],eax
 mov [7F04h],eax
 mov [edx],al
 nop
 jmp short t39
 times 3 int3
t39: mov al,0
 ret
e39:
s40:
 cmp eax,eax
 mov [7F00h],eax
 mov [7F04h],eax
 mov [edx],al
 jz near t40
 jmp near t40
 times 3 int3
t40: mov al,0
 ret
e40:
s41:
 mov [7F00h],eax
 mov [7F04h],eax
 mov [edx],al
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t41: mov al,0
 ret
e41:
s42:
 mov ah,0EBh
 lea esp,[edx+2]
 push ax
 jmp short t42
 times 3 int3
t42: mov al,0
 jmp short r42
 times 6 nop
r42: mov esp,[esave]
 sub esp,4
 ret
e42:
s43:
 mov ah,0EBh
 lea esp,[edx+2]
 push ax
 jmp near t43
 times 3 int3
t43: mov al,0
 jmp short r43
 times 6 nop
r43: mov esp,[esave]
 sub esp,4
 ret
e43:
s44:
 mov ah,0EBh
 lea esp,[edx+2]
 push ax
 nop
 jmp short t44
 times 3 int3
t44: mov al,0
 jmp short r44
 times 6 nop
r44: mov esp,[esave]
 sub esp,4
 ret
e44:
s45:
 cmp eax,eax
 mov ah,0EBh
 lea esp,[edx+2]
 push ax
 jz near t45
 jmp near t45
 times 3 int3
t45: mov al,0
 jmp short r45
 times 6 nop
r45: mov esp,[esave]
 sub esp,4
 ret
e45:
s46:
 mov ah,0EBh
 lea esp,[edx+2]
 push ax
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t46: mov al,0
 jmp short r46
 times 6 nop
r46: mov esp,[esave]
 sub esp,4
 ret
e46:
s47:
 mov [edx+ecx-1],al
 jmp short t47
 times 3 int3
t47: mov al,0
 ret
e47:
s48:
 mov [edx+ecx-1],al
 jmp near t48
 times 3 int3
t48: mov al,0
 ret
e48:
s49:
 mov [edx+ecx-1],al
 call t49
 ret
 times 3 int3
t49: mov al,0
 ret
e49:
s50:
 mov [edx+ecx-1],al
 nop
 jmp short t50
 times 3 int3
t50: mov al,0
 ret
e50:
s51:
 cmp eax,eax
 mov [edx+ecx-1],al
 jz near t51
 jmp near t51
 times 3 int3
t51: mov al,0
 ret
e51:
s52:
 mov [edx+ecx-1],al
 lea ebx,[edx-1]
 jmp ebx
 times 3 int3
t52: mov al,0
 ret
e52:
        times 0xFFF0-($-$$) db 0
bits 16
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
