// t386_seq.v : microcode sequencer of the t386 core
// S0 reads the uop ROM, S1 selects the next uop and reads the register file and the segment caches, the S2 registers (A, B, e_*) are the uop in execution.
// Here is every decision to stall S1, to start an instruction (dgo) or an event (iack).
`default_nettype none

module t386_seq(
  input  wire clk, input wire rst,
  // bus and pins
  output wire dbg_ret, output wire [31:0] dbg_eip, output wire [10:0] dbg_upc,
  // from front
  input  wire qv, q_hb, q_hi, q_m, q_a32, q_o32, q_lk, q_ej, q_jb, early, ifu, ifp, input  wire [10:0] q_ent,
  input  wire [31:0] q_start, q_next, q_disp, q_imm, q_btgt, fa, input  wire [2:0] q_rm, q_reg, q_base, q_idx, q_seg,
  input  wire [1:0] q_sz, q_sc, q_rep, ifo, input  wire [3:0] q_alu, q_cc,
  // from exec
  input  wire pe, pg, f_df, f_rf, nss, ssbk, ssn, ti, ev, inh, halt, jx, jbad, redir, rf_we, cv, sgw, sgw_lw, input  wire [1:0] cpl, ic,
  input  wire [3:0] cr0m, input  wire [17:0] eflags, input  wire [5:0] dbs, input  wire [31:0] res, sgw_b, sgw_l, input  wire [15:0] sgw_a,
  // from muldiv
  input  wire ubusy, ustart, input  wire [32:0] dR, input  wire [31:0] dQ, shr_res,
  // from mem
  input  wire s2busy, trap, input  wire [10:0] tvec, input  wire [2:0] fcode, input  wire [31:0] flin, mdr,
  // from dbg
  input  wire bpw, q_cbp, q_gd,
  // driven here, in the order of each comment
  // uop and instruction in S1, for the branch conditions
  output wire [4:0] u_cn, output wire [7:0] u_im, output reg [1:0] x_rep, output reg [2:0] x_base, output reg x_hb, x_a32, x_o32, x_m,
  output reg [3:0] x_cc,
  // an instruction starts, an interrupt or trap event starts
  output wire dgo, iack,
  // the decoder may take a jump: S1 and S2 hold nothing that still writes, or that needs the fetch address of a page fault
  output wire ejok,
  // uop in S2: valid, completes now without a trap
  output reg s2v, output wire s2ok,
  // operands and operation
  output reg [31:0] A, B, output reg [1:0] e_sz, output reg [3:0] e_al, output reg [1:0] e_fl, output reg [5:0] e_ms, output reg [7:0] e_im,
  output reg [3:0] e_cc, output reg e_rs, e_we,
  // segment cache entry of the uop
  output reg [3:0] e_sgi, output reg [31:0] e_sb, e_sl, output reg [15:0] e_sa, output reg e_stk, e_dt, e_sup,
  // address and memory operation
  output reg [2:0] e_me, e_ag, output reg [31:0] e_off, output reg [1:0] e_sc, output reg e_a16, e_hidx, e_lk, e_jb);

// ================================================================== micro ROM and uop fields
localparam SQ_END=2'd1, SQ_RET=2'd2, SQ_CALL=2'd3;
localparam V_IDLE=11'd2, V_INT=11'd10;
localparam MS_JMP=6'd1, MS_MULF=6'd2, MS_SGD=6'd9, MS_SETSEG=6'd15, MS_SETSZ=6'd18, MS_CR3=6'd13, MS_CPL=6'd19, MS_SETIP=6'd22, MS_CFOF=6'd23, MS_TI=6'd24, MS_TST=6'd25;
reg [71:0] urom[0:`UWORDS-1];
initial $readmemh("urom.hex",urom);
reg [71:0] u;
reg uv;
reg [10:0] upc;
wire [10:0] u_nx=u[10:0];
assign u_cn=u[15:11];
wire [1:0] u_sq=u[17:16];
wire [5:0] u_ra=u[23:18], u_rb=u[29:24], u_rd=u[35:30];
wire u_am=u[36];
wire [3:0] u_al=u[40:37];
wire [1:0] u_sz=u[42:41], u_fl=u[44:43];
wire [2:0] u_bs=u[47:45];
assign u_im=u[55:48];
wire [2:0] u_me=u[58:56], u_ag=u[61:59], u_sg=u[64:62];
wire u_rs=u[65];
wire [5:0] u_ms=u[71:66];

// ================================================================== executing instruction
reg x_lk;                                                         // LOCK prefix of the executing instruction; its read is in S2
always @(posedge clk) begin if(rst|trap|iack) x_lk<=0; else if(dgo) x_lk<=q_lk; if(adv1) e_lk<=x_lk&&u_me==3; end
reg [2:0] x_rm, x_reg, x_idx, x_seg;
reg [1:0] x_sz, x_sc;
reg x_hi, x_jb;
reg [31:0] x_disp, x_imm, x_next, x_btgt, x_start;
reg [3:0] x_alu;

// ================================================================== S1: sequencing and register read
reg [10:0] lk0, lk1, lk2;                                         // micro return stack

// S1 waits for: S2, the multiplier or divider (SPEC operands), any uop that changes control state, and a pending flag it wants to test
reg e_ser, e_tst, e_flw;
wire cn_f=(u_cn==1||u_cn==6||u_cn==7||u_cn==8||u_cn==31), cn_u=(u_cn==17||u_cn==28);
wire hzd=s2v&(e_ser|(e_flw&(cn_f|(u_bs==3'd5)))|(e_tst&cn_u));
wire s1stall= s2busy | hzd | (uv & (u_bs==3'd5) & (ubusy|ustart));
wire adv1=!s1stall;
wire me6=(u_me==3'd6);
wire isend=uv&&u_sq==SQ_END&&!(me6&&x_hi);
// Events are taken only from the idle uop, when nothing in S2 can still trap or jump. What follows a jump uop is never dispatched.
wire u_jmp=(u_ms==MS_JMP), u_idle=(upc==V_IDLE);
wire u_drn=bpw&!u_idle;                                           // data breakpoints on: the next instruction waits until S2 is empty
wire evb=ev|(q_cbp&!f_rf&!inh)|q_gd|u_drn;
// The decoder takes a relative jump before the sequencer starts it. It may do so only when the older instruction is in its last uop and nothing in S1 or S2 can
// still write: a write to memory, to a port or to CR3 can change the code at the target, its page tables or A20
wire u_w=(|u_me[1:0])&u_me!=3'd1, e_w=(|e_me[1:0])&e_me!=3'd1;
assign ejok= !jx & !(s2v&s2busy&(e_w|e_ms==MS_CR3)) & (!uv | u_idle | (isend & !u_w & u_ms!=MS_CR3));
wire qrdy=qv&!(q_ej&!ejok);
assign dgo = adv1 && isend && !u_jmp && qrdy && !evb && !halt && !redir && !trap && !rst;
assign iack= adv1 && u_idle && uv && qrdy && evb && !redir && !trap && !rst;
assign dbg_ret=dgo; assign dbg_eip=x_start; assign dbg_upc=upc;
wire [10:0] seqn= isend? (!qrdy||u_jmp? V_IDLE : evb? (u_idle? V_INT : V_IDLE) : halt? V_IDLE : q_ent) : u_sq==SQ_RET? lk0 : {u_nx[10:1],u_nx[0]|cv};
wire kill1= redir | trap;
wire [10:0] naddr= trap? tvec : redir? V_IDLE : seqn;
always @(posedge clk) if(rst|adv1|kill1) u<=urom[rst?11'd0:naddr];
always @(posedge clk) begin
  if(rst) begin uv<=0; upc<=0; end else if(adv1|kill1) begin uv<=1; upc<=naddr; end
  if(adv1&&uv&&!kill1) begin
    if(u_sq==SQ_CALL) begin lk0<={upc[10:1],1'b1}; lk1<=lk0; lk2<=lk1; end
    else if(u_sq==SQ_RET) begin lk0<=lk1; lk1<=lk2; end end
end
always @(posedge clk) begin
  if(dgo) begin
    x_rm<=q_rm;x_reg<=q_reg;x_base<=q_base;x_idx<=q_idx;x_seg<=q_seg;x_sz<=q_sz;x_sc<=q_sc;x_rep<=q_rep;x_hb<=q_hb;x_hi<=q_hi;
    x_a32<=q_a32;x_o32<=q_o32;x_m<=q_m;x_disp<=q_disp;x_imm<=q_imm;x_next<=q_next;x_btgt<=q_btgt;x_alu<=q_alu;x_cc<=q_cc;
    x_jb<= early? jbad : q_jb; end
  else if(s2ok) begin
    if(e_ms==MS_SETSEG) x_seg<= e_im[3]? x_reg : e_im[2:0];
    if(e_ms==MS_SETSZ) begin x_sz<= e_im[7]? (B[11]?2'd2:2'd1) : e_im[1:0]; x_o32<= e_im[7]? B[11] : e_im[1]; end end
  if(dgo|iack) x_start<=q_start; else if(trap) x_start<=e_st; else if(s2ok&&e_ms==MS_SETIP) x_start<=res;
end

function [5:0] rsel(input [5:0] s, input rb8, input [11:0] xx, input [2:0] xs); // {high byte, row}
  reg [2:0] r; begin
  case(s[1:0]) 0:r=xx[2:0]; 1:r=xx[5:3]; 2:r=xx[8:6]; 3:r=xx[11:9]; endcase
  if(!s[5]) rsel={1'b0,s[4:0]};
  else if(s[2]) rsel={1'b0,2'b11,s[0]?xs:xx[5:3]};     // selector rows 24..31
  else if(rb8 && !s[1]) rsel={r[2],3'b000,r[1:0]};     // byte registers
  else rsel={1'b0,2'b00,r}; end endfunction
wire [1:0] sz= u_sz==0? x_sz : u_sz==1?2'd2 : u_sz==2?2'd1:2'd0;
wire [11:0] xx={x_idx,x_base,x_reg,x_rm};
wire asz=(u_ag==5&&u_me==0);                                      // address-size register update (SI, DI, CX)
wire idx2=me6&&x_hi;                                              // first half of a two-cycle address: B is the index
wire [5:0] sa=rsel(u_ra,sz==0,xx,x_seg);
wire [5:0] sb=rsel(idx2?6'h23:u_rb,(sz==0&&!idx2)||(u_al==12||u_al==14),xx,x_seg);
wire [5:0] sd=rsel(u_rd,sz==0,xx,x_seg);
wire nowr=(u_rd==6'h3F);
// register file: 32 rows, 2 read copies, byte/byte/word lanes. 0-7 GPR, 8-15 T, 16 CR3, 17 CR2, 18-22 event state, 23 zero, 24-31 selectors
reg [4:0] e_rd;
reg e_hi;
reg [1:0] e_wz;
wire [2:0] lane= {3{rf_we}} & (e_wz==2?3'b111: e_wz==1?3'b011: e_hi?3'b010:3'b001);
wire [31:0] wdat={res[31:16], (e_hi&&e_wz==0)?res[7:0]:res[15:8], res[7:0]};
wire [31:0] qa, qb;
genvar g; generate for(g=0;g<2;g=g+1) begin:rf
  wire [4:0] ra=g?sb[4:0]:sa[4:0]; wire [31:0] q;
  ram_sdp #(5,8)  l0(clk,lane[0],e_rd,wdat[7:0],ra,q[7:0]);
  ram_sdp #(5,8)  l1(clk,lane[1],e_rd,wdat[15:8],ra,q[15:8]);
  ram_sdp #(5,16) l2(clk,lane[2],e_rd,wdat[31:16],ra,q[31:16]);
  if(g==0) assign qa=q; else assign qb=q; end endgenerate
wire ha=(sa[4:0]==e_rd), hb=(sb[4:0]==e_rd);
// The bypass does not wait for the outcome of S2: when S2 is not done S1 stays, and when S2 traps the uop in S1 is dropped, so nobody sees the value
wire [2:0] laneb= {3{s2v&e_we}} & (e_wz==2?3'b111: e_wz==1?3'b011: e_hi?3'b010:3'b001);
wire [31:0] fa_={(ha&laneb[2])?wdat[31:16]:qa[31:16],(ha&laneb[1])?wdat[15:8]:qa[15:8],(ha&laneb[0])?wdat[7:0]:qa[7:0]};
wire [31:0] fb_={(hb&laneb[2])?wdat[31:16]:qb[31:16],(hb&laneb[1])?wdat[15:8]:qb[15:8],(hb&laneb[0])?wdat[7:0]:qb[7:0]};
wire [31:0] rva={fa_[31:8], sa[5]?fa_[15:8]:fa_[7:0]}, rvb={fb_[31:8], sb[5]?fb_[15:8]:fb_[7:0]};
wire [31:0] sg_b, sg_l;
wire [15:0] sg_a;
reg [31:0] spec;
reg [31:0] bmux;
wire u_sgv=u_bs==3'd5&&!idx2&&u_im[7]&&((u_im[6:5]==2'b01)||(u_im[6:4]==3'b100)); // segment cache as operand: joins last, the cache is read late
wire [31:0] sgv=u_im[6]? {9'd0,sg_a[12],6'd0,sg_a[7:0],7'd0,sg_a[8]} : u_im[4]? sg_l : sg_b;
wire [2:0] bsx=idx2?3'd0:u_bs;
always @* case(bsx) 0:bmux=rvb; 1:bmux={{24{u_im[7]}},u_im}; 2:bmux=x_imm; 3:bmux=mdr; 4:bmux=x_btgt; 5:bmux=spec; 6:bmux=x_disp;
  default:bmux=(u_im[0]&f_df)? {{30{1'b1}},x_sz!=2,x_sz==0} : {29'd0,x_sz==2,x_sz==1,x_sz==0}; endcase // operand size, negative when DF counts
// segment caches: 0-5 ES CS SS DS FS GS (SS moves between 2 and 6), 8 GDT, 9 IDT, 10 LDT, 11 TR, 14 scratch, 7 DR0 DR1, 12 DR2 DR3, 13 DR6 DR7
reg [3:0] sgi;
always @* case(u_sg) 0:sgi={1'b0,x_seg|{x_seg==2&&ssbk,2'b0}}; 1:sgi={1'b0,ssbk,2'b10}; 2:sgi=4'd0; 3:sgi=4'd9; 4:sgi={2'b10,ti,1'b0}; 5:sgi=4'd11;
  6:sgi={1'b0,ssn,2'b10}; 7:sgi=u_im[3:0]; endcase

ram_sdp #(4,32) sgb(clk,sgw,e_sgi,sgw_b,sgi,sg_b);
ram_sdp #(4,32) sgl(clk,sgw&sgw_lw,e_sgi,sgw_l,sgi,sg_l);
ram_sdp #(4,16) sga(clk,sgw,e_sgi,sgw_a,sgi,sg_a);                // {-,-,readable,B,flat,expand-down,writable,usable,access byte}
wire s_stk=(u_sg==1)||(u_sg==6)||(u_sg==0&&x_seg==2);
wire s_dt=(u_sg==3)||(u_sg==4)||(u_sg==5)||(u_sg==7);

// ================================================================== S2 registers
reg [31:0] e_st;
always @(posedge clk) begin
  if(rst|kill1) s2v<=0; else if(adv1) s2v<=uv; else if(!s2busy) s2v<=0;
  if(adv1) begin
    A<= (u_ag==1 && !x_hb)? 32'd0 : (u_ra==6'h3F)? mdr : rva; B<= u_sgv? sgv : bmux;
    e_al<=u_am?x_alu:u_al; e_fl<=u_fl; e_me<= me6? (x_hi?3'd0:3'd2) : u_me; e_ag<=u_ag; e_rs<=u_rs; e_we<=!nowr; e_ms<=u_ms; e_im<=u_im;
    // LOOP writes CX or ECX by address size (e_wz) on the line that jumps. e_sz cuts the target, so for a jump it stays the size of the line: EIP goes by operand size
    e_rd<=sd[4:0]; e_hi<=sd[5]; e_sz<=(asz&&!u_jmp)?{x_a32,!x_a32}:sz; e_wz<= asz? {x_a32,!x_a32} : (u_sg==1||u_sg==6)? {sg_a[12],!sg_a[12]} : sz;
    e_sb<=sg_b; e_sl<=sg_l; e_sa<=sg_a; e_sgi<=sgi; e_stk<=s_stk; e_dt<=s_dt; e_sup<=s_dt|(u_sg==6&&nss); e_hidx<=x_hi&&u_ag==1;
    e_off<= u_ag==1? x_disp : (u_ag==2||u_ag==6)? (((u_ag==6?x_sz:sz)==2)?32'hFFFFFFFC:32'hFFFFFFFE) : u_ag==3? {{24{u_im[7]}},u_im} : 32'd0;
    e_sc<= u_ag==1? x_sc : 2'd0;
    e_a16<= (u_ag==1||u_ag==5||u_ag==7)&&!s_dt ? !x_a32 : (u_sg==1||u_sg==6) ? !sg_a[12] : 1'b0;
    e_ser<=(u_ms>=MS_SGD&&u_ms<=MS_CPL)||u_ms==MS_SETIP||u_ms==MS_TI; e_tst<=(u_ms==MS_TST); e_flw<=(u_fl!=0)||u_ms==MS_MULF||u_ms==MS_CFOF;
    e_cc<=x_cc; e_st<=x_start; e_jb<=x_jb; end
end
wire s2done=s2v&!s2busy;
assign s2ok=s2done&!trap;
// SPEC operand: im[7:4] selects, im[3:0] can pick a segment cache entry with sg=7
always @* case(u_im[7:4])
  0:spec=x_next; 1:spec={14'd0,eflags|{1'b0,u_im[0],16'd0}}; 2:spec=shr_res; 3:spec=dQ; 4:spec=dR[31:0]; 5:spec=flin; 6:spec={29'd0,fcode}; 7:spec=x_start;
  8:spec={fa[31:2],ifo}; 9:spec={29'd0,ifu,1'b0,ifp}; 13:spec={pg,26'd0,cr0m,pe};
  14:spec={30'd0,cpl}; default:spec=u_im[0]? {17'd0,dbs[5:4],9'd0,dbs[3:0]} : {30'd0,ic}; endcase
endmodule
`default_nettype wire
