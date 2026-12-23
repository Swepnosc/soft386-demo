// t386_front.v : fetch and decode of the t386 core
// The prefetch queue holds 16 bytes as on a 386, two dwords aligned for the decoder and two behind them. The decoder takes up to 7 bytes a clock. A finished
// instruction waits in the q_* buffer until the sequencer starts it. Relative jumps can be taken from there. The cache and the TLB belong to t386_mem.
`default_nettype none

module t386_front #(parameter PW=17)(
  input  wire clk, input wire rst,
  // bus and pins
  input  wire a20m,
  // from seq
  input  wire dgo, ejok,
  // from exec
  input  wire pg, vm, prot, csd, xl_chg, jx, jbad, redir, input  wire [1:0] cpl, f_iopl, input  wire [31:0] csl, jt, linj,
  // from mem
  input  wire ihit, pb_busy, cclrb, upd, tli, tq_hi, wif, iw_ack, iw_done, iw_flt, input  wire [31:0] ic_q, ent, input  wire [35:0] tq,
  // from dbg
  input  wire ckw,
  // from biu
  input  wire i_acc, fdone, bfi,
  // driven here, in the order of each comment
  // decoded instruction, valid with qv until dgo; q_ej: relative jump or call that the decoder can take, q_jb: its target is beyond the CS limit
  output reg qv, output reg [10:0] q_ent, output reg [31:0] q_start, q_next, output reg [2:0] q_rm, q_reg, q_base, q_idx, q_seg,
  output reg [1:0] q_sz, q_sc, output reg q_hb, q_hi, q_m, q_a32, q_o32, output reg [1:0] q_rep, output reg q_lk, output reg [3:0] q_alu, q_cc,
  output reg [31:0] q_disp, q_imm, q_btgt, output reg q_ej, q_jb,
  // a jump restarts the fetch, taken by S2 or (early) by the decoder
  output wire rdx, early,
  // fetch address; when the fetch hit a page fault, offset of the byte and its U and P bits
  output reg [31:0] fa, output reg [1:0] ifo, output reg ifu, ifp,
  // cache port B: word index, then in the next clock the page frame to compare
  output wire [9:0] ia, output wire [PW-1:0] ipfn,
  // requests: TLB lookup, page walk and line fill for the address fa in frame ifpn
  output reg f_tlreq, iwreq, i_req, output wire [PW-1:0] ifpn,
  // for the breakpoint check: instruction complete and its start, taken into the buffer, moves to or from DRn
  output wire dd_st, output reg [31:0] dstart, output wire ddgo, d_drn);

localparam V_IPF=11'd12, V_IGP=11'd14, V_UD=11'd16;
function [PW-1:0] fold(input [19:0] p); fold = PW==17? {p[19],p[15:0]} : p; endfunction

// ================================================================== prefetch queue
reg f1v;
reg [31:0] f1a;
reg [31:0] w0, w1;
reg v0, v1;
reg [1:0] woff;
reg [1:0] fq_w, fq_r;
reg [2:0] fq_n;
wire [31:0] fq_q;
wire fq_we;
ram_sdp #(4,32) fq(clk,fq_we,{2'b0,fq_w},ic_q,{2'b0,fq_r},fq_q);
reg [2:0] use_n;                                                  // bytes consumed by the decoder this cycle
wire [63:0] ww={w1,w0};
wire [31:0] win= woff==0? ww[31:0] : woff==1? ww[39:8] : woff==2? ww[47:16] : ww[55:24];
wire [3:0] avail=!v0? 4'd0 : (v1?4'd8:4'd4)-{2'b0,woff};
wire [2:0] noff={1'b0,woff}+use_n;
wire wsh=noff[2];
reg ifl;                                                          // instruction page fault pending

// ================================================================== decoder
localparam D0=3'd0,D1=3'd1,DG=3'd2,D2=3'd3,D3=3'd4,DD=3'd5;
reg [2:0] ds;
reg [7:0] dop, dmodrm, dsib;
reg p66, p67, p0f, plk;
reg [1:0] prep;
reg [2:0] pseg;
reg psegv;
reg [31:0] ddisp, dimm;
reg dhasm;
reg [31:0] deip;
reg dfirst;
reg [4:0] dlen;
reg [1:0] dfk;                                                    // dfk: 1 page fault, 2 too long
reg [35:0] drom[0:1023];
initial $readmemh("drom.hex",drom);
reg [35:0] dr;
wire [9:0] dr_ent=dr[9:0];
wire dr_m=dr[10];
wire [2:0] dr_im=dr[13:11];
wire [4:0] dr_gr={dr[28],dr[17:14]};
wire [1:0] dr_sz=dr[19:18];
wire dr_or=dr[20];
wire [3:0] dr_al=dr[24:21];
wire dr_ejx=dr[25];
wire dr_rr=dr[26];
wire dr_lk=dr[27];
wire [2:0] dr_pv=dr[31:29];                                       // 1 CPL 0, 2 protected mode, 3 both, 4 CPL <= IOPL, 5 IOPL 3 in V86
wire o32=csd^p66, a32=csd^p67;
wire p0fe=p0f&&(ds==D0);
wire [7:0] wb=win[7:0];
wire ispfx=!p0fe && (wb==8'h66||wb==8'h67||wb==8'hF0||wb==8'hF2||wb==8'hF3||wb==8'h26||wb==8'h2E||wb==8'h36||wb==8'h3E||wb==8'h64||wb==8'h65);
wire is0f=!p0fe && wb==8'h0F;
wire [1:0] mod=wb[7:6]|{2{dr_rr}};
wire [2:0] rm=wb[2:0];
wire needsib=a32&&rm==4&&mod!=3;
wire [2:0] sbase=win[10:8];
wire d8= mod==1;
wire d32= mod==2 || (mod==0 && (a32? (rm==5 || (needsib&&sbase==5)) : rm==6));
wire [7:0] d8b= needsib? win[23:16]:win[15:8];
reg need32;
reg [2:0] immk;                                                   // 0 none 1 s8 2 16/32 3 u16 4 moffs 5 far pointer 6 u8 7 ENTER
wire [2:0] ik= ds==D1? dr_im : immk;                              // kind of the immediate that this clock can take
wire [2:0] immn= (ik==1||ik==6)?3'd1: (ik==3||ik==7)?3'd2: ik==4?(a32?3'd4:3'd2): (o32?3'd4:3'd2);
wire d1im= !dr_m&&dr_im!=0&&dr_im!=5&&dr_im!=7;                   // the immediate follows the opcode at once: taken in D1
reg dgl;                                                          // the word of a group opcode is on dr in this clock, while the decoder is already further
wire [9:0] xent= dgl?dr_ent:dent;
wire [3:0] xalu= dgl?dr_al:dalu;
wire xlk= dgl?dr_lk:dlk;
wire [2:0] xpv= dgl?dr_pv:dpv;
wire [2:0] dispn= a32?3'd4:3'd2;

reg [9:0] dent;
reg [3:0] dalu;
reg [1:0] dszk;
reg dorg, dlk, dej;
reg [2:0] dpv;
assign dd_st=ds==DD;
wire dnew=(ds==D0)||ddgo;
assign ddgo=dd_st&&!qv&&!ckw;
reg [9:0] dra;
reg dre;
always @* begin
  use_n=0; dra={1'b0,p0fe,wb}; dre=0;
  case(ds)
  D0,DD: if(avail!=0 && dnew && !(ds==D0&&dlen>=15)) begin use_n=1; dre=1; end
  D1: if(dr_m) begin
        if(avail>=(4'd1+{3'b0,needsib}+{3'b0,d8})) use_n=3'd1+{2'b0,needsib}+{2'b0,d8};
        dra={1'b1,1'b0,dr_gr,wb[5:3]}; dre=(use_n!=0); end
      else if(d1im) begin if(avail>={1'b0,immn}) use_n=immn; end
  D2: if(avail>={1'b0,dispn}) use_n=dispn;
  D3: if(avail>={1'b0,immn}) use_n=immn;
  default: ; endcase end
always @(posedge clk) if(dre) dr<=drom[dra];
wire dneed= ds==D0||(ds==D1&&dr_m)||ds==D2||ds==D3;
wire dstv= dneed && use_n==0 && ifl && fq_n==0 && !f1v && !fq_we; // starved behind an instruction page fault
always @(posedge clk) begin
  if(rst||rdx) begin ds<=D0; dgl<=0; p66<=0;p67<=0;p0f<=0;plk<=0;prep<=0;psegv<=0;dfirst<=1;dlen<=0;dfk<=0; end
  else begin
   if(ddgo) begin ds<=D0; p66<=0;p67<=0;p0f<=0;plk<=0;prep<=0;psegv<=0;dfirst<=1;dlen<={2'b0,use_n};dfk<=0; end
   else if(!dlen[4]) dlen<=dlen+{2'b0,use_n};
   if(dgl) begin dgl<=0; dent<=dr_ent; dalu<=dr_al; dlk<=dr_lk; dpv<=dr_pv; end
   case(ds)
   D0,DD: if(dnew) begin if(use_n!=0) begin
        if(dfirst||ds==DD) dstart<=deip;
        dfirst<=0;
        if(ispfx) case(wb) 8'h66:p66<=1; 8'h67:p67<=1; 8'hF2:prep<=2; 8'hF3:prep<=3; 8'hF0:plk<=1;
                  default: begin psegv<=1; pseg<= wb[6]?{2'b10,wb[0]}:{1'b0,wb[4:3]}; end endcase
        else if(is0f) p0f<=1;
        else begin dop<=wb; ds<=D1; dhasm<=0; need32<=0; ddisp<=0; dmodrm<={2'b11,wb[5:0]}; dsib<=8'h20; end end
      else if(ds==D0&&dlen>=15) begin ds<=DD; dfk<=2; end end
   D1: begin
      dent<=dr_ent; dalu<=dr_al; dszk<=dr_sz; dorg<=dr_or; immk<=dr_im; dlk<=dr_lk; dpv<=dr_pv; dej<=dr_ejx;
      if(dr_m) begin if(use_n!=0) begin
           dhasm<=1; dmodrm<={mod,wb[5:0]}; if(needsib) dsib<=win[15:8]; ddisp<={{24{d8b[7]}},d8b}&{32{d8}}; need32<=d32;
           dgl<=dr_gr!=0&&!(dr_gr==5||dr_gr==6);                  // F6 and F7: the group word says whether there is an immediate
           ds<= (dr_gr==5||dr_gr==6)?DG: d32?D2: dr_im!=0?D3:DD; end end
      else if(d1im&&use_n!=0) begin ds<=DD;
        dimm<= ik==1?{{24{win[7]}},win[7:0]}: ik==6?{24'd0,win[7:0]}: immn==4?win:{{16{win[15]&(ik==2)}},win[15:0]};
        if(ik==4) ddisp<= immn==4?win:{16'd0,win[15:0]}; end
      else ds<= dr_im!=0?D3:DD; end
   DG: begin dent<=dr_ent; dalu<=dr_al; dlk<=dr_lk; dpv<=dr_pv; if(dr_im!=0) immk<=dr_im; ds<= need32?D2: (dr_im!=0||immk!=0)?D3:DD; end
   D2: if(use_n!=0) begin ddisp<= a32?win:{16'd0,win[15:0]}; ds<= immk!=0?D3:DD; end
   D3: if(use_n!=0) begin
      dimm<= ik==1?{{24{win[7]}},win[7:0]}: ik==6?{24'd0,win[7:0]}: immn==4?win:{{16{win[15]&(ik==2)}},win[15:0]};
      if(ik==4||ik==5||ik==7) ddisp<= immn==4?win:{16'd0,win[15:0]};
      if(immk==5) immk<=3; else if(immk==7) immk<=6; else ds<=DD; end
   default: ;
   endcase
   if(dstv) begin ds<=DD; dfk<=1; dej<=0; if(dfirst) dstart<=deip; end
  end
  if(rst) deip<=0; else if(rdx) deip<=jt; else deip<=deip+{29'd0,use_n};
end
// next EIP beyond the CS limit
wire [32:0] dld={1'b0,csl}-{1'b0,deip};
wire dlim=dld[32]&&!(&dld[31:0]);
// base/index select
wire [1:0] dmod=dmodrm[7:6];
wire [2:0] drm=dmodrm[2:0];
wire dmem=dhasm && dmod!=3;
wire d_sib=a32&&drm==4;
wire [2:0] db32= d_sib?dsib[2:0]:drm;
wire dhb32= !(dmod==0 && db32==5);
wire [2:0] db16= (drm[2:1]==2'b01||drm==6)?3'd5:3'd3;
wire dhb16= !(drm==6&&dmod==0);
wire [2:0] d_base= a32?db32 : (drm[2]&&!drm[1])? {2'b11,drm[0]} : db16;
wire d_noidx= d_sib&&dsib[5:3]==4;
wire d_sbase= a32&&d_noidx&&dsib[7:6]!=0;                         // no index but a scale: the 386 scales the base
wire d_bv= a32?dhb32:dhb16, d_hb= d_bv&&!d_sbase;
wire [2:0] d_idx= !a32?{2'b11,drm[0]} : d_sbase? dsib[2:0] : dsib[5:3];
wire d_hi= a32? (d_sib&&(!d_noidx||(d_sbase&&d_bv))) : !drm[2];
wire d_ss= dhasm && (a32? (d_bv&&(d_base==4||d_base==5)) : (d_hb&&d_base==5));
// decoded instruction buffer

wire [31:0] btgt=deip+dimm;
// checks that need no operand are made here. Every change of PE, VM, CPL or IOPL that matters to them is followed by a jump
wire bad_ud=(plk&&!(xlk&&dmem)) || ((xpv==2||xpv==3)&&!prot);
wire bad_gp=dfk==2||dlim||dlen[4] || ((xpv==1||xpv==3)&&cpl!=0) || (xpv==4&&cpl>f_iopl) || (xpv==5&&vm&&f_iopl!=3);
assign d_drn=p0f&&dop[7:2]==6'b001000&&dop[0]&&dfk==0&&!bad_ud&&!dlim&&!dlen[4]; // MOV to or from DRn
always @(posedge clk) begin
  if(rst|redir) qv<=0; else if(ddgo) qv<=1; else if(dgo) qv<=0;
  if(rst|redir) q_ej<=0; else if(ddgo) q_ej<=dej&&dfk==0; else if(early) q_ej<=0;
  if(early) q_jb<=jbad;
  if(!qv) begin q_lk<=plk;
    q_rm<= dorg? dop[2:0] : drm; q_reg<=dmodrm[5:3]; q_base<=d_base; q_idx<=d_idx;
    q_hb<=d_hb&dhasm; q_hi<=d_hi&dhasm; q_sc<=a32?dsib[7:6]:2'd0;
    q_sz<= dszk==0?2'd0: dszk==3?2'd2:(o32?2'd2:2'd1); q_a32<=a32; q_o32<=o32; q_m<=dmem; q_disp<=ddisp; q_imm<=dimm;
    q_seg<= psegv?pseg: d_ss?3'd2:3'd3; q_alu<=xalu; q_cc<=dop[3:0]; q_rep<=prep; q_next<=deip; q_start<=dstart;
    q_btgt<= o32? btgt : {16'd0,btgt[15:0]};
    q_ent<= dfk==1? V_IPF : (dfk==0&&bad_ud&&!dlim)? V_UD : bad_gp? V_IGP : {xent,dmem}; end
end

assign early = qv && q_ej && ejok;                                // decode-stage JMP and CALL rel, once no older instruction can write any more
assign rdx = redir|early;

// ================================================================== fetch side
reg wifk;                                                         // the page walk under way is for a fetch that a jump has cancelled
reg ipv;
reg [19:0] ivp;
reg [PW-1:0] ipf;                                                 // one-page instruction translation
wire iphit=!pg||(ipv&&ivp==f1a[31:12]);
wire [PW-1:0] fmsk=~({{(PW-1){1'b0}},a20m}<<8);                   // A20 mask
assign ipfn=(pg?ipf:fold(f1a[31:12]))&fmsk;                       // frame of the address launched one clock ago
assign ifpn=(pg?ipf:fold(fa[31:12]))&fmsk;                        // and of fa, for the line fill
reg ifill, fw_d1;                                                 // line fill under way; one clock ago the cache was being cleared or port A wrote to it: read again
reg f_tlres;                                                      // the TLB entry for fa is on tq

wire space=(fq_n+{2'b0,f1v})<2;                                    // at most two dwords behind w0 and w1: 16 bytes in all
assign ia=rdx? linj[11:2] : fa[11:2];
wire f1ok=f1v&&iphit&&ihit&&!fw_d1;
assign fq_we=f1ok&&!rdx;
wire f1bad=f1v&&!f1ok;
wire goj=!pb_busy;
wire byp=fq_n==0&&fq_we;
wire want=(!v0||!v1||wsh);
wire popq=(fq_n!=0||byp)&&want;
wire [31:0] fqx=byp? ic_q : fq_q;
always @(posedge clk) begin
  fw_d1<=cclrb|upd;
  if(rst) begin fa<=0; f1v<=0; v0<=0;v1<=0;woff<=0;fq_w<=0;fq_r<=0;fq_n<=0;ifl<=0;ifill<=0;i_req<=0;f_tlreq<=0;f_tlres<=0;ipv<=0;iwreq<=0;wifk<=0; end
  else if(rdx) begin
    fa<={linj[31:2],2'b00}+(goj?4:0); f1a<={linj[31:2],2'b00}; f1v<=goj; woff<=linj[1:0]; ifo<=linj[1:0]; v0<=0; v1<=0; fq_w<=0; fq_r<=0; fq_n<=0;
    ifl<=0; ifill<=0; i_req<=0; f_tlreq<=0; f_tlres<=0; iwreq<=0; if(wif) wifk<=1; end
  else begin
    if(i_acc) i_req<=0;
    f_tlres<=f_tlreq&&tli; if(f_tlreq&&tli) f_tlreq<=0;
    if(f_tlres) begin
      if(tq_hi&&(cpl!=3||tq[35])) begin ipv<=1; ivp<=fa[31:12]; ipf<=tq[PW-1:0]; end
      else if(tq_hi) begin ifl<=1; ifu<=1; ifp<=1; end
      else iwreq<=1; end
    if(iwreq&&iw_ack) begin iwreq<=0; wifk<=0; end
    if(iw_done&&!wifk) f_tlreq<=1;
    if(iw_flt&&!wifk) begin ifl<=1; ifu<=(cpl==3); ifp<=ent[0]; end
    if(f1bad) begin fa<=f1a; f1v<=0; if(!iphit) f_tlreq<=1; else if(!fw_d1) begin ifill<=1; i_req<=1; end end
    else if(!ifill&&!ifl&&!f_tlreq&&!f_tlres&&!iwreq&&!wif&&space&&!pb_busy) begin f1v<=1; f1a<=fa; fa<=fa+4; end
    else f1v<=0;
    if(ifill&&fdone&&bfi) ifill<=0;
    if(fq_we) begin fq_w<=fq_w+1; ifo<=0; end
    if(popq) fq_r<=fq_r+1;
    fq_n<=fq_n+fq_we-popq;
    if(use_n!=0) woff<=noff[1:0];
    if(wsh) begin w0<=v1?w1:fqx; v0<=v1||popq; w1<=fqx; v1<=v1&&popq; end
    else if(!v0) begin w0<=fqx; v0<=popq; end
    else if(!v1) begin w1<=fqx; v1<=popq; end
  end
  if(xl_chg) ipv<=0;
end
endmodule
`default_nettype wire
