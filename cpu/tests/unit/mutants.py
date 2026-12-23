#!/usr/bin/env python3
"""mutants.py <rtl folder> <out folder>: a copy of the core in which mut.hex (one byte, read at the start like the ROMs) picks one of the mistakes below; 0 is the
core as it was. mutants.py -l lists them. Only for measuring the tests: which mistakes do they notice."""
import os,re,sys
M=[ # number, file, text, the same text with the mistake, what is wrong
(1,'seq','assign ejok= ','assign ejok= mut==1? !jx : ','decoder jumps while older instructions still write (the core once had this bug)'),
(2,'seq','(asz&&!u_jmp)?','((asz&&!u_jmp)||(mut==2&&asz))?','67h LOOP cuts EIP to 16 bits (the LOOP bug)'),
(3,'mem','wire wprb=dpg','wire wprb=mut!=3&&dpg','store over a page border writes before the second page is looked up (the core once had this bug)'),
(4,'front','wire dlim=dld[32]&&!(&dld[31:0]);','wire dlim=dld[32]&&(mut==4||!(&dld[31:0]));','last byte of an instruction at the CS limit faults'),
(5,'front','bad_gp=dfk==2||dlim||dlen[4]','bad_gp=dfk==2||dlim||(dlen[4]&&mut!=5)','16 to 18 byte instructions run'),
(6,'front','(d_bv&&(d_base==4||d_base==5))','(d_bv&&((d_base==4&&mut!=6)||d_base==5))','an ESP base uses DS'),
(7,'front','o32? btgt : {16\'d0,btgt[15:0]}','(o32||mut==7)? btgt : {16\'d0,btgt[15:0]}','a 16-bit relative jump does not wrap at 64 KB'),
(8,'front','if(xl_chg) ipv<=0;','if(xl_chg&&mut!=8) ipv<=0;','fetch keeps its page after MOV CR3'),
(9,'front','(cpl!=3||tq[35])','(cpl!=3||tq[35]||mut==9)','ring 3 runs code of a supervisor page that is in the TLB'),
(10,'front','(plk&&!(xlk&&dmem))','(plk&&!(xlk&&(dmem||mut==10)))','LOCK on a register operand is taken'),
(11,'front','wire d_sbase= ','wire d_sbase= mut!=11&&','SIB without index: base is not scaled'),
(12,'front','ds==D0&&dlen>=15','ds==D0&&dlen>=(mut==12?14:15)','15 byte instructions fault'),
(13,'seq','(cn_f|(u_bs==3\'d5))','(cn_f|(u_bs==3\'d5&&mut!=13))','PUSHF right behind a flag write reads the old flags'),
(14,'seq',': (u_sg==1||u_sg==6) ? !sg_a[12] : 1\'b0;',': (u_sg==1||u_sg==6) ? (mut==14? !x_a32 : !sg_a[12]) : 1\'b0;','stack accesses take the address size from the prefix, not from SS.B'),
(15,'seq','(u_sg==1||u_sg==6)? {sg_a[12],!sg_a[12]} : sz;','((u_sg==1||u_sg==6)&&mut!=15)? {sg_a[12],!sg_a[12]} : sz;','ESP is written with the operand size'),
(16,'seq','(u_ag==6?x_sz:sz)','((u_ag==6&&mut!=16)?x_sz:sz)','size of the pushed element'),
(17,'exec','|x_tf|dhp)&!inh;','|x_tf|dhp)&(!inh|mut==17);','interrupts are taken right behind MOV SS'),
(18,'exec','(intr&f_if&!inhs)','(intr&f_if&(!inhs|mut==18))','interrupts are taken right behind STI'),
(19,'exec','assign jbad=jd[32]','assign jbad=mut!=19&jd[32]','jumps beyond the CS limit are taken'),
(20,'exec','wire dflat=sgw_b==0 &&','wire dflat=(sgw_b==0||mut==20) &&','a segment with 4 GB limit but another base counts as flat'),
(21,'exec','if(iack) begin\n','if(iack&&mut!=21) begin\n','event state is not taken over'),
(22,'exec','if(dgo) begin x_rf<=f_rf; x_tf<=f_tf; f_rf<=0; end','if(dgo) begin x_rf<=f_rf; x_tf<=f_tf; if(mut!=22) f_rf<=0; end','RF stays set'),
(23,'mem','(lchk[31:2]==0 && lchk[1:0]<nb[1:0])','(lchk[31:2]==0 && lchk[1:0]<nb[1:0] && mut!=23)','limit check looks at the first byte only'),
(24,'mem','(|ea_r[31:16] || (&ea_r[15:2] && eahi>3))','(|ea_r[31:16] || (mut!=24 && &ea_r[15:2] && eahi>3))','expand-down segment: end at 64 KB not checked for the last byte'),
(25,'mem','(!wint||tq[34])','(!wint||tq[34]||mut==25)','ring 3 writes to a read-only page that is in the TLB'),
(26,'mem','(wint&&tperm&&!tq[33])','(wint&&tperm&&!tq[33]&&mut!=26)','D bit is not set when the page was read first'),
(27,'mem','{lin[31:2]+30\'d1,2\'b00}','(mut==27? {lin[31:12],lin[11:2]+10\'d1,2\'b00} : {lin[31:2]+30\'d1,2\'b00})','second half of an access over a page border goes to the same page'),
(28,'mem','fcode<={user,wint,','fcode<={user,mut==28?isW:wint,','page fault of a read-modify-write reports a read'),
(29,'mem','((wuw[1]&ent[2])&&','(((wuw[1]|mut==29)&ent[2])&&','U/S of the page directory entry is ignored'),
(30,'mem','if(s2ok&&e_ms==MS_CR3) begin tgen','if(s2ok&&e_ms==MS_CR3&&mut!=30) begin tgen','MOV CR3 does not flush the TLB'),
(31,'muldiv','&&!(e_sz==0&&B[2:0]==0)','&&(mut==31||!(e_sz==0&&B[2:0]==0))','CF of byte shifts by 16 or 24'),
(32,'muldiv','{32{mss}}) :','{32{mss&mut!=32}}) :','CF and OF of a 32-bit IMUL with a negative product'),
(33,'muldiv','sh_nf<=!e_al[2];','sh_nf<=!e_al[2]&&mut!=33;','rotates change SF, ZF and PF'),
(34,'biu','assign i_acc =bs==B0&&!wbv&&','assign i_acc =bs==B0&&(!wbv||mut==34)&&','code is read past a waiting write'),
(35,'exec','if(cpl<=f_iopl||e_im[2]) f_if','if(cpl<=f_iopl||e_im[2]||mut==35) f_if','POPF changes IF without the right to'),
(36,'exec','2:dcls=B[12]&(!B[11]|B[9]);','2:dcls=B[12]&(!B[11]|B[9]|mut==36);','execute-only segments can be loaded into DS'),
(37,'front','(xpv==4&&cpl>f_iopl)','(xpv==4&&cpl>f_iopl&&mut!=37)','CLI and STI ignore IOPL'),
(38,'front','wire dhb16= !(drm==6&&dmod==0);','wire dhb16= !(drm==6&&dmod==0&&mut!=38);','disp16 without base adds BP'),
(39,'mem','{agsum[31:16]&{16{!e_a16}},agsum[15:0]}','{agsum[31:16]&{16{!e_a16|mut==39}},agsum[15:0]}','16-bit addresses do not wrap at 64 KB'),
(40,'dbg','bpm= a==d[31:2] && (b&m)!=0','bpm= a==d[31:2] && ((b&m)!=0||mut==40)','breakpoint matches the whole dword'),
# circuits that were added to save clocks
(41,'front','wire [3:0] xalu= dgl?dr_al:dalu;','wire [3:0] xalu= (dgl&&mut!=41)?dr_al:dalu;','group opcode: the ALU operation comes from the first word'),
(42,'front','wire [9:0] xent= dgl?dr_ent:dent;','wire [9:0] xent= (dgl&&mut!=42)?dr_ent:dent;','group opcode: the microcode entry comes from the first word'),
(43,'front','wire [2:0] xpv= dgl?dr_pv:dpv;','wire [2:0] xpv= (dgl&&mut!=43)?dr_pv:dpv;','group opcode: the privilege check comes from the first word'),
(44,'front','wire xlk= dgl?dr_lk:dlk;','wire xlk= (dgl&&mut!=44)?dr_lk:dlk;','group opcode: whether LOCK is allowed comes from the first word'),
(45,'front','if(ik==4) ddisp<= immn==4?win:{16\'d0,win[15:0]}; end','if(ik==4&&mut!=45) ddisp<= immn==4?win:{16\'d0,win[15:0]}; end','address of MOV AL,[moffs] is lost when it is taken with the opcode'),
(46,'mem','!bpw&&!(crossl&&!second)','!bpw&&!(crossl&&!second&&mut!=46)','a store across a dword ends after its first half'),
(47,'mem','wire fin=wgo&&!wkg&&!bpw','wire fin=wgo&&!wkg&&(!bpw||mut==47)','a store ends before its data breakpoint is looked at'),
(48,'muldiv','dR[31:0]==0 && dQ[31:24]==0','(dR[31:0]==0||mut==48) && dQ[31:24]==0','the divider skips eight bits without looking at the remainder'),
(49,'muldiv','dskip?6\'d8:6\'d1','dskip?(mut==49?6\'d7:6\'d8):6\'d1','the divider counts one bit less for a skip'),
(50,'muldiv','ucnt<=goM;','ucnt<=goM&&mut!=50;','a multiplication is read one clock early'),
(51,'seq','laneb= {3{s2v&e_we}} & (e_wz==2?','laneb= {3{s2v&(e_we|mut==51)}} & (e_wz==2?','the register bypass gives the result of a uop that writes nothing'),
(52,'seq','uv && qrdy && evb','uv && (qrdy|(qv&mut==52)) && evb','an event is marked as taken while a relative jump behind it still has to wait (the core once had this bug)'),
]
if __name__=='__main__':
    if sys.argv[1]=='-l':
        for m in M: print('%2d %-7s %s'%(m[0],m[1],m[4]))
        sys.exit()
    src,out=sys.argv[1:3]; os.makedirs(out,exist_ok=True)
    for f in sorted(os.listdir(src)):
        s=open(src+'/'+f).read(); n=f[5:-2]
        ms=[m for m in M if m[1]==n]
        for m in ms:
            assert s.count(m[2])==(2 if m[0]==12 else 1),(m[0],s.count(m[2])); s=s.replace(m[2],m[3])
        if ms:
            i=s.index(');\n',s.index('module t386_'))
            while s[i+3:i+4] not in('\n','l','f'): i=s.index(');\n',i+1)
            s=s[:i+3]+'reg [7:0] mutm[0:0]; initial $readmemh("mut.hex",mutm); wire [7:0] mut=mutm[0];\n'+s[i+3:]
        open(out+'/'+f,'w').write(s)
