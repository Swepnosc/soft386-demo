// t386_exec.v : execution of the uop in S2 and the architectural state of the t386 core
// ALU, jumps, the conditions of micro-branches, then the commit: flags, mode bits, CS copy, event state. t386_mem supplies addresses and load data,
// t386_muldiv the results that take more than one clock.
`default_nettype none

module t386_exec #(parameter PW=17)(
  input  wire clk, input wire rst,
  // bus and pins
  input  wire intr, nmi, output reg shdn,
  // from front
  input  wire [31:0] q_btgt,
  // from seq
  input  wire [4:0] u_cn, input  wire [7:0] u_im, e_im, input  wire [1:0] x_rep, e_sz, e_fl, input  wire [2:0] x_base,
  input  wire x_hb, x_a32, x_o32, x_m, dgo, iack, s2v, s2ok, e_rs, e_we, input  wire [3:0] x_cc, e_al, e_cc, e_sgi, input  wire [31:0] A, B,
  input  wire [5:0] e_ms, input  wire [15:0] e_sa,
  // from muldiv
  input  wire mov, sh_cf, sh_l, sh_nf, shz,
  // from mem
  input  wire s2busy, trap, fstk, input  wire [31:0] ea,
  // from dbg
  input  wire dhp, q_cbp, q_gd, input  wire [3:0] dh, q_bp,
  // driven here, in the order of each comment
  // mode; cr0m is ET TS EM MP, cr3p the frame of the page directory; a write to CR0, CR3 or CPL
  output reg pe, pg, vm, output wire prot, output reg csd, output reg [1:0] cpl, output reg [3:0] cr0m, output reg [PW-1:0] cr3p, output wire xl_chg,
  // flags
  output wire [17:0] eflags, output reg f_cf, f_df, f_rf, output reg [1:0] f_iopl,
  // code segment
  output reg [31:0] csb, csl,
  // stack segment: new stack in use, bank of the SS entry, next bank; table bit of the selector
  output reg nss, ssbk, ssn, ti,
  // events: one is waiting, held off for an instruction, halted, class of the one taken (0 debug, 1 NMI, 2 INTR), its DR6 bits, handler entered
  output wire ev, output reg inh, halt, output reg [1:0] ic, output reg [5:0] dbs, output wire ev_end,
  // jump in S2: present, wanted, target, beyond the CS limit, taken, linear address
  output wire jx, jtk, output wire [31:0] jt, output wire jbad, redir, output wire [31:0] linj,
  // results: value and register write, ALU alone, sign of A, micro-branch condition
  output reg [31:0] res, output wire rf_we, output reg [31:0] alu, output wire msA, output reg cv,
  // segment cache write
  output wire sgw, sgw_lw, output wire [31:0] sgw_b, sgw_l, output wire [15:0] sgw_a);

localparam MS_JMP=6'd1, MS_MULF=6'd2, MS_JCC=6'd3, MS_SGD=6'd9, MS_SGR=6'd10, MS_CR0=6'd11, MS_SGW=6'd12, MS_CR3=6'd13, MS_FLG=6'd14, MS_FOP=6'd16,
           MS_HLT=6'd17, MS_CPL=6'd19, MS_CFOF=6'd23, MS_TI=6'd24, MS_TST=6'd25;
function [PW-1:0] fold(input [19:0] p); fold = PW==17? {p[19],p[15:0]} : p; endfunction

// ================================================================== architectural control state
reg f_af, f_of, f_zf, f_sf, f_pf, f_lz, f_tf, f_if, f_nt;
reg [31:0] fr;
reg [7:0] frp;                                                    // last result for lazy ZF SF PF
wire zf=f_lz? (fr==0) : f_zf;
wire sf=f_lz? fr[31]  : f_sf;
wire pf=f_lz? ~^frp   : f_pf;
assign eflags={vm,f_rf,1'b0,f_nt,f_iopl,f_of,f_df,f_if,f_tf,sf,zf,1'b0,f_af,1'b0,pf,1'b1,f_cf};
assign prot=pe&!vm;
// event state
reg nmi_q, nmi_p, nmi_m, inhs, x_tf;
wire ev_nmi=nmi_p&!nmi_m;
assign ev=(ev_nmi|(intr&f_if&!inhs)|x_tf|dhp)&!inh;               // inh: after a load of SS, inhs: after STI

reg uz, uc;                                                       // result zero and carry of the last MS_TST uop

// ================================================================== ALU
wire al_sub=(e_al==5||e_al==7||e_al==3);
wire al_log=(e_al==1||e_al==4||e_al==6||e_al==9);
wire [31:0] Bi=B^{32{al_sub}};
wire cin= e_al==2? f_cf : e_al==3? ~f_cf : al_sub;
wire [32:0] sum={1'b0,A}+{1'b0,Bi}+{32'd0,cin};
reg [31:0] lg;
always @* case({e_al[3],e_al[1:0]}) 3'b001: lg=A|B; 3'b000: lg=A&B; 3'b010: lg=A^B; default: lg=A&~B; endcase
// auxiliary operations: bit reverse, one-hot to index, halfword swap, index to one-hot
reg [31:0] aux;
reg [4:0] enc;
integer k;
always @* begin enc=0; for(k=0;k<32;k=k+1) if(B[k]) enc=enc|k[4:0]; end
always @* case(e_im[1:0]) 0: for(k=0;k<32;k=k+1) aux[k]=B[31-k]; 1: aux={27'd0,enc}; 2: aux={B[15:0],B[31:16]}; 3: for(k=0;k<32;k=k+1) aux[k]=(B[4:0]==k); endcase   // own decoder: the one of the shifter comes after an adder
reg [31:0] ex;
always @* case(e_al) 4'd10:ex=aux; 4'd12:ex={{24{B[7]}},B[7:0]}; 4'd13:ex={{16{B[15]}},B[15:0]}; 4'd14:ex={24'd0,B[7:0]};
  4'd15:ex={16'd0,B[15:0]}; 4'd11:ex=A; default:ex=B; endcase
always @* if(al_log) alu=lg; else if(e_al[3]) alu=ex; else alu=sum[31:0];
always @* res=e_rs?ea:alu;
wire cy=sum[32], c8=A[8]^Bi[8]^sum[8], c16=A[16]^Bi[16]^sum[16];
wire cout=(e_sz==2?cy:e_sz==1?c16:c8)^al_sub;
wire msB=e_sz==2?Bi[31]:e_sz==1?Bi[15]:Bi[7], msR=e_sz==2?sum[31]:e_sz==1?sum[15]:sum[7];
assign msA=e_sz==2?A[31]:e_sz==1?A[15]:A[7];
wire arith=!al_log&&!e_al[3];
wire [31:0] frn= e_sz==2?res: e_sz==1?{res[15:0],16'd0}:{res[7:0],24'd0};

// ================================================================== jumps and micro-branch conditions
function ccf(input [2:0] c, input o, input cy_, input z, input s, input p);
  case(c) 0:ccf=o; 1:ccf=cy_; 2:ccf=z; 3:ccf=cy_|z; 4:ccf=s; 5:ccf=p; 6:ccf=s^o; 7:ccf=z|(s^o); endcase endfunction
wire ccx=ccf(e_cc[3:1],f_of,f_cf,zf,sf,pf)^e_cc[0];
wire ccs=ccf(x_cc[3:1],f_of,f_cf,zf,sf,pf)^x_cc[0];
assign jtk= s2v & (e_ms==MS_JMP | (e_ms==MS_JCC & ccx));          // jump requested by the uop in S2
assign jx = s2v & (e_ms==MS_JMP|e_ms==MS_JCC);                    // S2 owns the target adder and the limit check, taken or not
assign jt= !jx? q_btgt : e_sz==1? {16'd0,B[15:0]} : B;
wire [32:0] jd={1'b0,csl}-{1'b0,jt};
assign jbad=jd[32]&!(jx&e_im[3]);                                 // im[3]: refetch of the next instruction, whose own fetch is checked
assign linj=csb+jt;
assign redir = jtk & !s2busy & !jbad;
// bit test of B, or with im[5] a descriptor class test (B high dword, A selector)
wire pl_ge=(B[14:13]>=cpl)&&(B[14:13]>=A[1:0]), pl_eq=(B[14:13]==cpl), pl_le=(B[14:13]<=cpl);
reg dcls;
always @* case(u_im[3:0])
  0:dcls=B[12]&B[11];                                             // code
  1:dcls=B[12]&!B[11]&B[9];                                       // writable data
  2:dcls=B[12]&(!B[11]|B[9]);                                     // readable
  3:dcls=(B[12]&B[11]&B[10])|pl_ge;                                 // conforming code, or DPL >= max(CPL, RPL)
  4:dcls=!B[12]&!B[10]&!B[9]&B[8];                                // available TSS
  5:dcls=!B[12]&!B[10]&B[9]&B[8];                                 // busy TSS
  6:dcls=!B[12]&!B[11]&!B[10]&B[9]&!B[8];                         // LDT
  7:dcls=!B[12]&B[10]&B[9];                                       // interrupt or trap gate
  8:dcls=!B[12]&!B[11]&B[10]&!B[9]&B[8];                          // task gate
  9:dcls=!B[12]&B[10]&!B[9]&!B[8];                                // call gate
  10:dcls=B[10]? pl_le : (A[1:0]<=cpl)&&pl_eq;                    // far JMP or CALL to code
  11:dcls=B[10]? (B[14:13]<=A[1:0]) : (A[1:0]==B[14:13]);         // far return to code
  12:dcls=(A[1:0]==cpl)&&pl_eq;                                   // stack segment
  default:dcls=B[10]|pl_eq; endcase                               // gate target runs at the current level
wire btst=u_im[5]? dcls : B[u_im[4:0]];
always @* case(u_cn)
  0:cv=0; 1:cv=ccs; 2:cv=prot; 3:cv=vm; 4:cv=(cpl==0); 5:cv=x_rep[1]; 6:cv=zf; 7:cv=f_cf; 8:cv=sf; 9:cv=x_o32; 10:cv=x_a32; 11:cv=x_rep[0];
  12:cv=ev; 13:cv=(cpl<=f_iopl); 14:cv=pe; 15:cv=x_m; 16:cv=btst; 17:cv=uz; 18:cv=f_nt; 19:cv=fstk;
  20:cv=pl_ge; 21:cv=pl_eq; 22:cv=pl_le; 23:cv=(A[1:0]==B[14:13]); 24:cv=(A[15:2]==0); 25:cv=(A[1:0]<=cpl); 26:cv=(A[1:0]==cpl);
  27:cv=(A[14:13]==B[14:13]); 28:cv=uc; 29:cv=(x_hb&&x_base==4&&x_a32); 30:cv=(B[14:13]<=A[1:0]); 31:cv=f_af; endcase

reg x_rf;                                                         // DR6 bits of the event, RF as the instruction found it
wire evd=x_tf|dhp|q_gd|(q_cbp&!f_rf);

// ================================================================== commit
assign rf_we=s2ok&&e_we;
assign sgw=s2ok&&(e_ms==MS_SGD||e_ms==MS_SGR||e_ms==MS_SGW);
wire sgfull=vm|e_im[7];                                           // real mode keeps the limit and attributes, V86 and reset set them
assign sgw_lw=!(e_ms==MS_SGR&&!sgfull);
assign sgw_b=e_ms==MS_SGW? A : e_ms==MS_SGR? {12'd0,B[15:0],4'd0} : {A[31:24],A[7:0],B[31:16]};
assign sgw_l=e_ms==MS_SGW? {B[31:14],B[13]&!(e_sgi==13&&e_im[7]),B[12:9],B[8:0]&~({9{e_sgi==13&&e_im[7:4]==1}}&9'h155)} :   // DR7: a #DB clears GD, a task switch L0-L3 and LE
   e_ms==MS_SGR? 32'h0000FFFF : A[23]? {A[19:16],B[15:0],12'hFFF} : {12'd0,A[19:16],B[15:0]};
wire dcode=A[11], ddat=!A[11];
wire dflat=sgw_b==0 && (&sgw_l) && A[15] && ddat && A[9] && !A[10] && A[12];
assign sgw_a=e_ms==MS_SGR? (sgfull? {3'b001,1'b0,4'b0011,1'b1,vm,vm,5'h13} : {e_sa[15:12],1'b0,e_sa[10:9],1'b1,e_sa[7:0]})
            : e_ms==MS_SGW? {e_sa[15:12],1'b0,e_sa[10:9],1'b1,e_sa[7:0]}
            : {2'b00,ddat|A[9],A[22],dflat,ddat&A[10]&A[12],ddat&A[9],A[15],A[15:8]};
wire ldcs=sgw&&e_sgi==1;
assign xl_chg=s2ok&&(e_ms==MS_CR0||e_ms==MS_CR3||e_ms==MS_CPL);   // the page translation of the fetch may change
assign ev_end=s2ok&&e_ms==MS_FOP&&e_im[4:0]==12;                  // microcode has entered the handler of an event
always @(posedge clk) begin
  nmi_q<=nmi;
  if(rst) begin
    pe<=0;pg<=0;vm<=0;csd<=0;cpl<=0;cr0m<=0;halt<=0;uz<=0;uc<=0;f_lz<=0;f_cf<=0;f_af<=0;f_of<=0;f_zf<=0;f_sf<=0;f_pf<=0;f_tf<=0;f_if<=0;f_df<=0;
    f_nt<=0;f_rf<=0;f_iopl<=0;csb<=32'hFFFF0000;csl<=32'h0000FFFF;cr3p<=0;nss<=0;ssbk<=0;ssn<=0;ti<=0;nmi_p<=0;nmi_m<=0;inh<=0;inhs<=0;x_tf<=0;ic<=0;shdn<=0; end
  else begin
   if(nmi&!nmi_q) nmi_p<=1;
   if(dgo|iack) begin inh<=0; inhs<=0; end
   if(dgo) begin x_rf<=f_rf; x_tf<=f_tf; f_rf<=0; end
   if(iack) begin
     ic<= evd?2'd0: ev_nmi?2'd1:2'd2; x_tf<=0; halt<=0; dbs<={x_tf&!inh,q_gd,dh|(q_bp&{4{!f_rf}})};
     if(!evd&&ev_nmi) begin nmi_p<=0; nmi_m<=1; end end
   if(trap) x_tf<=0;
   if(s2ok) begin
    if(e_fl==3) begin if(!shz) begin
        f_cf<=sh_cf; f_of<=frn[31]^(sh_l?sh_cf:frn[30]); if(!sh_nf) begin f_af<=1; f_lz<=1; fr<=frn; frp<=res[7:0]; end end end
    else if(e_fl!=0) begin
        fr<=frn; frp<=res[7:0]; f_lz<=1;
        if(!(e_fl==2&&!arith)) begin f_af<=arith&(A[4]^B[4]^sum[4]); f_of<=arith&(msA==msB)&(msR!=msA); end
        if(e_fl==1) f_cf<=arith&cout; end
    if(e_ms==MS_TST) begin uz<=(frn==0); uc<=cout; end
    if(ldcs) begin csb<=sgw_b; if(sgw_lw) begin csl<=sgw_l; csd<=sgw_a[12]; end end
    case(e_ms)
    MS_MULF: begin f_cf<=mov; f_of<=mov; end
    MS_CR0:  begin pe<=res[0]; pg<=res[31]; cr0m<=res[4:1]; end
    MS_CR3:  cr3p<=fold(res[31:12]);
    MS_FLG:  begin                                                // im[0]: arithmetic only, im[1]: also RF and VM, im[2]: task switch, no privilege checks
        f_cf<=res[0]; f_pf<=res[2]; f_af<=res[4]; f_zf<=res[6]; f_sf<=res[7]; f_lz<=0;
        if(!e_im[0]) begin
          f_tf<=res[8]; f_df<=res[10]; f_of<=res[11]; f_nt<=res[14];
          if(cpl<=f_iopl||e_im[2]) f_if<=res[9];
          if(cpl==0||e_im[2]) f_iopl<=res[13:12];
          if(e_im[1]) begin f_rf<=res[16]; if((cpl==0||e_im[2])&&pe) vm<=res[17]; end end end
    MS_FOP: case(e_im[4:0])
        0:f_cf<=0; 1:f_cf<=1; 2:f_if<=0; 3:begin f_if<=1; if(!f_if) inhs<=1; end 4:f_df<=0; 5:f_df<=1; 6:f_cf<=!f_cf;
        7:begin f_tf<=0; f_nt<=0; vm<=0; f_rf<=0; x_tf<=0; end
        8:nmi_m<=0; 9:inh<=1; 10:begin nss<=1; ssn<=!ssbk; end 11:begin ssbk<=ssn; nss<=0; end 12:begin nss<=0; ssn<=ssbk; x_tf<=0; end 13:shdn<=1; 14:begin f_tf<=0; f_rf<=0; end 15:f_rf<=x_rf;
        default: ; endcase
    MS_HLT:  halt<=1;
    MS_CPL:  cpl<= e_im[0]? B[14:13] : B[1:0];
    MS_CFOF: begin f_cf<=cout; f_of<=(msA==msB)&(msR!=msA); end
    MS_TI:   ti<=B[2];
    default: ; endcase
   end end end
endmodule
`default_nettype wire
