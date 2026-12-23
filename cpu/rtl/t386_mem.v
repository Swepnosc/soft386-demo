// t386_mem.v : data side of the t386 core
// Address generation, segment check, TLB with page walker, the unified cache (8 KB, 2 ways, write-through), one posted write, and the traps of the uop in S2.
// The fetch side uses port B of the cache and the free clocks of the TLB. Parameters: PW page frame bits, LOCK=1 locked reads go to the bus.
`default_nettype none

module t386_mem #(parameter PW=17, parameter LOCK=1)(
  input  wire clk, input wire rst,
  // bus and pins
  input  wire [31:0] bq, input  wire a20m, ivv, attr_nc, attr_ro, input  wire [11:4] iva, output wire ivr, output wire [PW-1:0] attr_pfn,
  // from front
  input  wire rdx, f_tlreq, iwreq, input  wire [31:0] fa, input  wire [9:0] ia, input  wire [PW-1:0] ipfn,
  // from seq
  input  wire s2v, s2ok, e_stk, e_dt, e_sup, e_a16, e_hidx, e_lk, e_jb, input  wire [31:0] A, B, e_sb, e_sl, e_off, input  wire [1:0] e_sz, e_sc,
  input  wire [5:0] e_ms, input  wire [15:0] e_sa, input  wire [2:0] e_me, e_ag,
  // from exec
  input  wire pe, pg, prot, jtk, jbad, bpw, input  wire [1:0] cpl, input  wire [PW-1:0] cr3p, input  wire [31:0] alu,
  // from biu
  input  wire wb_acc, d_acc, d_ret, fillw, fway, tagw, fillb, input  wire [31:0] fillq, input  wire [9:0] fia, input  wire [PW:0] tagd,
  // driven here, in the order of each comment
  // the uop in S2 waits; it traps, to this microcode address
  output wire s2busy, trap, output reg [10:0] tvec,
  // cause of the trap: stack segment, page fault code {U,W,P}, linear address
  output reg fstk, output reg [2:0] fcode, output reg [31:0] flin,
  // effective address and load result
  output reg [31:0] ea, mdr,
  // linear address of the access, bytes of this dword, at its hit test, a write
  output reg [31:0] lin, output wire [3:0] lbe, output wire dacc, isW,
  // cache port B: hit and data for ipfn; taken by a fill, clearing or invalidation; port A writes a word
  output wire ihit, output wire [31:0] ic_q, output wire pb_busy, output reg cclrb, output wire ivgo, upd,
  // fetch side of the TLB: lookup accepted, entry read, address matches
  output wire tli, output wire [35:0] tq, output wire tq_hi,
  // page walk for the fetch side: running, can start, done, fault and the entry read last
  output reg wif, output wire iw_ack, iw_done, iw_flt, output reg [31:0] ent,
  // bus read, or I/O write: request, frame and word, no line fill, outside the cacheable map, locked, I/O, interrupt acknowledge, write, page walk, data and bytes
  output reg d_req, output reg [PW-1:0] dpfn_r, output wire [9:0] pal, output reg unc_r, nc_r, lk_r, output wire io, io_ia, wr, wkg,
  output wire [31:0] wrot, output wire [3:0] wbe,
  // posted write: valid, outside the cacheable map, last of the access
  output reg wbv, wbn, wbl, output reg [31:2] wba, output reg [3:0] wbb, output reg [31:0] wbd);

localparam V_PF=11'd4, V_GP=11'd6, V_DT=11'd8, MS_CR0=6'd11, MS_CR3=6'd13, MS_INTA=6'd20, MS_CHKJ=6'd21, MS_LOCK=6'd26;
function [PW-1:0] fold(input [19:0] p); fold = PW==17? {p[19],p[15:0]} : p; endfunction
function [19:0] unfold(input [PW-1:0] p); unfold = PW==17? {{4{p[PW-1]}},p[PW-2:0]} : p; endfunction

// ================================================================== memory pipe with page walker
localparam M0=4'd0,MI=4'd1,ML=4'd2,MT=4'd3,MD=4'd4,MW=4'd5,MX=4'd6,MR=4'd7,WC=4'd8,WT=4'd9;
reg [3:0] mst;
reg [31:0] ea_r, frag, std_;
reg second;
reg [1:0] wk;
reg wkw;
reg [PW-1:0] wpf;
reg [1:0] wuw;
reg [7:0] wlo, pdl;
reg pda;                                                          // walk level, A/D write, walk for fetch, abandoned
assign wkg=(wk!=0);
wire isMem=(e_me!=0), isIO=(e_me==4||e_me==5), wint=(e_me==2||e_me==3);
assign isW=(e_me==2||e_me==5);
assign io=isIO&!wkg, wr=wkw|(isW&!wkg);
assign io_ia=e_ms==MS_INTA;                                       // the I/O read is an interrupt acknowledge
wire flat=e_sa[11]&pe;
wire need_idx= e_ag==1 && e_hidx;
wire [31:0] agsum= (mst==MI||e_ag==7)? ea_r + (B<<e_sc) : A+e_off;
always @* ea = (e_ag==0)? ea_r : {agsum[31:16]&{16{!e_a16}},agsum[15:0]};
wire [2:0] nb= e_sz==2?3'd3: e_sz==1?3'd1:3'd0;
wire [31:0] linsum= second? {lin[31:2]+30'd1,2'b00} : e_sb+ea_r;
wire [32:0] lchk= {1'b0,e_sl}-{1'b0,ea_r};
wire [3:0] eahi={2'b0,ea_r[1:0]}+{1'b0,nb};
wire lviol= !e_sa[10]? (lchk[32] || (lchk[31:2]==0 && lchk[1:0]<nb[1:0]))
           : (!lchk[32] || (e_sa[12]? (&ea_r[31:2] && eahi>3) : (|ea_r[31:16] || (&ea_r[15:2] && eahi>3))));
wire segf= !isIO && (!e_sa[8] || lviol || (prot && !e_dt && ((wint&&!e_sa[9]) || (!isW&&!e_sa[13]))));
wire [31:0] d_lin= (mst==M0||mst==MI)? ea : (mst==MT||mst==MR)? lin : linsum;
wire d_launch= (((mst==M0&&!need_idx)||mst==MI)&&s2v&&isMem&&flat&&!isIO) || mst==ML || mst==MX || mst==MT || mst==MR;
// TLB: 512 entries direct mapped, {U,W,D,V,gen,tag,-,pfn}; a CR3 write advances the generation
reg [3:0] tgen;
reg [9:0] tclr;
reg [1:0] tclq;
wire tclrb=!tclr[9];
wire tbusy=tclrb|(|tclq);
wire [16:0] tlbp=fold(ent[31:12]);
wire tw=(mst==WT)&&!tbusy;
assign tli=!d_launch && f_tlreq && !tw;                           // not in the clock of a write: the block RAM may not read the word it writes
bram_sdp #(9,36) tlb(clk,tw|tclrb,tclrb?tclr[8:0]:lin[20:12],
  tclrb?36'd0:{wuw[1]&ent[2],wuw[0]&ent[1],ent[6]|(wint&!wif),1'b1,tgen,lin[31:21],tlbp},1'b1,tli?fa[20:12]:d_lin[20:12],tq);
wire tq_ok=tq[32]&&tq[31:28]==tgen&&!tbusy;
wire tq_hd=tq_ok&&tq[27:17]==lin[31:21];
assign tq_hi=tq_ok&&tq[27:17]==fa[31:21];
wire user=(cpl==3)&&!e_sup;
wire dpg=pg&!isIO&!wkg;
wire tperm=!user||(tq[35]&&(!wint||tq[34]));
wire dperr=dpg&&tq_hd&&!tperm;
wire dmiss=dpg&&(!tq_hd||(wint&&tperm&&!tq[33]));
wire [PW-1:0] pmsk=~({{(PW-1){1'b0}},a20m}<<8);
wire [PW-1:0] dpfn=(wkg?(wk[0]?cr3p:wpf):dpg?tq[PW-1:0]:fold(lin[31:12]))&pmsk;
assign attr_pfn=dpfn;
assign pal= wkg? (wk[0]?lin[31:22]:lin[21:12]) : lin[11:2];
// cache: 2 ways x 4 KB; port A data side, port B fetch and fill
wire [31:0] c0a, c1a, c0b, c1b;
wire [PW:0] t0a, t1a, t0b, t1b;
reg [7:0] cclr;
wire uw0, uw1;
wire [31:0] updw;

wire [9:0] da=(mst==MT||mst==MR)? pal : d_lin[11:2];
wire [9:0] ib=fillw? fia : ia;
bram_tdp #(10,16) w0l(clk,1'b1,uw0,da,updw[15:0], c0a[15:0], 1'b1,fillw&!fway,ib,fillq[15:0], c0b[15:0]);
bram_tdp #(10,16) w0h(clk,1'b1,uw0,da,updw[31:16],c0a[31:16],1'b1,fillw&!fway,ib,fillq[31:16],c0b[31:16]);
bram_tdp #(10,16) w1l(clk,1'b1,uw1,da,updw[15:0], c1a[15:0], 1'b1,fillw&fway, ib,fillq[15:0], c1b[15:0]);
bram_tdp #(10,16) w1h(clk,1'b1,uw1,da,updw[31:16],c1a[31:16],1'b1,fillw&fway, ib,fillq[31:16],c1b[31:16]);
assign ivr=!fillw&&!cclrb;
assign ivgo=ivv&&ivr;                                             // both ways of the set are cleared, whatever they hold
wire [7:0] tib=cclrb? cclr : ivgo? iva : ib[9:2];
bram_tdp #(8,PW+1) tg0(clk,1'b1,1'b0,da[9:2],{(PW+1){1'b0}},t0a,1'b1,(tagw&!fway)|cclrb|ivgo,tib,(cclrb|ivgo)?{(PW+1){1'b0}}:tagd,t0b);
bram_tdp #(8,PW+1) tg1(clk,1'b1,1'b0,da[9:2],{(PW+1){1'b0}},t1a,1'b1,(tagw&fway)|cclrb|ivgo,tib,(cclrb|ivgo)?{(PW+1){1'b0}}:tagd,t1b);
wire h0=t0a[PW]&&t0a[PW-1:0]==dpfn, h1=t1a[PW]&&t1a[PW-1:0]==dpfn;
wire dhit=h0|h1;
wire lk=LOCK!=0&&!wkg&&(e_lk||(e_ms==MS_LOCK&&(e_me==1||e_me==3)));
wire uncach=attr_nc|lk;                                           // never answered from the cache
wire [31:0] cq=h1?c1a:c0a;
function [31:0] rotr(input [31:0] d,input [1:0] o);
  rotr= o==0?d: o==1?{d[7:0],d[31:8]}: o==2?{d[15:0],d[31:16]}:{d[23:0],d[31:24]}; endfunction
wire crossl=({1'b0,lin[1:0]}+nb)>3'd3 && !wkg;
reg [1:0] off;
wire [1:0] oo=second?off:lin[1:0];
wire [31:0] lraw=(mst==MW)? bq : cq;
wire [31:0] lrot=rotr(lraw,oo);
wire [3:0] hiB=4'b1111<<(3'd4-{1'b0,off});                        // bytes supplied by the second half
wire [31:0] lmrg=second? {hiB[3]?lrot[31:24]:frag[31:24],hiB[2]?lrot[23:16]:frag[23:16],hiB[1]?lrot[15:8]:frag[15:8],hiB[0]?lrot[7:0]:frag[7:0]} : lrot;
wire [31:0] lfin={lmrg[31:16]&{16{e_sz==2}},lmrg[15:8]&{8{e_sz!=0}},lmrg[7:0]};
// fetch side: tags and data of port B are compared with the frame of the address that was launched one clock ago
wire ih0=t0b[PW]&&t0b[PW-1:0]==ipfn, ih1=t1b[PW]&&t1b[PW-1:0]==ipfn;
assign ihit=ih0|ih1;
assign ic_q=ih1?c1b:c0b;
assign pb_busy=fillw||cclrb||ivgo;                                // port B is taken: line fill, clearing, invalidation
assign iw_ack=mst==M0&&!(s2v&&(isMem|need_idx))&&!trap;           // a page walk for the fetch side can start
assign iw_done=wif&&mst==WT&&!tbusy, iw_flt=wif&&wflt;            // it ended, with an entry in the TLB or with a fault
// store side
assign wrot=wkw? {24'd0,wlo} : rotr(std_,2'd0-oo);
wire [7:0] be8={4'd0,(e_sz==2?4'hF: e_sz==1?4'h3:4'h1)}<<oo;
assign lbe=second? be8[7:4] : be8[3:0];                           // bytes of this dword that the access touches
assign wbe=wkw? 4'b0001 : lbe;
assign updw={wbe[3]?wrot[31:24]:cq[31:24],wbe[2]?wrot[23:16]:cq[23:16],wbe[1]?wrot[15:8]:cq[15:8],wbe[0]?wrot[7:0]:cq[7:0]};
// posted write buffer, one entry

// Port B writes a tag: what port A reads in that clock is undefined (UG285E), the hit test waits for the next read. Data words of a line are written only
// between its two tag writes or beside them, when the line does not hit
reg tcol; always @(posedge clk) tcol<=tagw|cclrb|ivgo;
wire mt=(mst==MT)&&!tcol;
// A store that crosses a page border looks up the second page before it writes to the first: second with prb is the lookup, without a write
reg prb;
wire wprb=dpg&&(prb? second : crossl&&!second&&(&lin[11:2]));
wire wgo=mt && wr && !io && !dmiss && !dperr && !wprb && !wbv && !fillb;
assign upd=wgo&&dhit&&!attr_ro; assign uw0=upd&&h0; assign uw1=upd&&h1;
wire rhit=mt && !wr && !io && !dmiss && !dperr && dhit && !uncach;
wire wperm=!(wif?(cpl==3):user)||((wuw[1]&ent[2])&&(wif||!wint||(wuw[0]&ent[1])));
wire wflt=(mst==WC)&&(!ent[0]||(wk[1]&&!wperm));
wire t_seg=mst==ML && !second && s2v && segf;
wire t_pf=(mt&&dperr)|(wflt&&!wif);
wire t_jmp=(jtk&&!s2busy&&jbad)|(s2v&&e_ms==MS_CHKJ&&e_jb&&(mst==M0||!isMem));
wire dtrap=t_seg|t_pf;
assign trap=dtrap|t_jmp;
always @* tvec= t_pf? V_PF : (t_seg&&e_dt)? V_DT : V_GP;
always @(posedge clk) if(trap) begin fstk<=t_seg&e_stk; flin<=lin; fcode<={user,wint,mt|(mst==WC&&ent[0])}; end
// a store ends in the clock that posts it. Data breakpoints need the clock after it
wire fin=wgo&&!wkg&&!bpw&&!(crossl&&!second);
assign s2busy = s2v && ((isMem? mst!=MD&&!fin : (need_idx && mst!=MI)) || ((e_ms==MS_CR0||e_ms==MS_CR3)&&wkg));
always @(posedge clk) begin
  if(s2v && e_ag!=0 && (mst==M0||mst==MI||(!isMem&&!need_idx))) ea_r<=ea;
  if(mst==M0) std_<=alu;
  if(rst|dtrap) begin mst<=M0; second<=0; prb<=0; d_req<=0; wk<=0; wkw<=0; wif<=0; end
  else begin
   if(d_acc) d_req<=0;
   case(mst)
   M0: if(s2v&&(isMem|need_idx)) begin if(!t_jmp) begin lin<=ea; second<=0; mst<= need_idx?MI: (flat&&!isIO)?MT:ML; end end
       else if(iwreq&&!rdx) begin lin<=fa; wif<=1; wk<=1; mst<=MR; end
   MI: begin lin<=ea; mst<= !isMem?M0: (flat&&!isIO)?MT:ML; end
   ML: begin lin<= isIO? {16'd0,ea_r[15:0]} : linsum; mst<=MT; end
   MT: if(mt) begin
        if(!second&&!wkg) off<=lin[1:0];
        if(wkg&&!wkw) begin if(rhit) begin ent<=cq; mst<=WC; end else if(!fillb&&!wbv) begin d_req<=1; mst<=MW; end end
        else if(wkw) begin if(wgo) begin pda<=0; if(pda) begin wk<=1; wlo<=pdl; mst<=MR; end else begin wkw<=0; mst<=WT; end end end
        else if(dmiss) begin wk<=1; mst<=MR; end
        else if(io||(!wr&&!rhit)) begin if(!wbv&&!fillb) begin d_req<=1; mst<=MW; end end
        else if(wr&&wprb) begin prb<=1; second<=!second; mst<= second?ML:MX; end
        else if(!wr||wgo) begin
           prb<=0;
           if(crossl&&!second) begin frag<=lrot; second<=1; mst<=MX; end else begin mst<=MD; if(!wr) mdr<=lfin; end end end
   MX: begin lin<=linsum; mst<=MT; end
   MR: mst<=MT;
   MW: if(d_ret) begin
        if(wkg) begin ent<=bq; mst<=WC; end
        else if(crossl&&!second) begin frag<=lrot; second<=1; mst<=MX; end
        else begin mst<=MD; if(!isW) mdr<=lfin; end end
   WC: if(wflt) begin mst<=M0; wk<=0; wif<=0; end                 // fetch side; the data side traps above
       else begin
        if(wk[0]) begin wpf<=fold(ent[31:12]); wuw<=ent[2:1]; pda<=!ent[5]; pdl<={ent[7:6],1'b1,ent[4:0]}; wk<=2; mst<=MR; end
        else if(!ent[5]||(wint&&!wif&&!ent[6])) begin wkw<=1; wlo<={ent[7],ent[6]|(wint&!wif),1'b1,ent[4:0]}; mst<=MR; end
        else if(pda) begin wkw<=1; wk<=1; wlo<=pdl; pda<=0; mst<=MR; end   // A bits are written only once both levels allow the access
        else mst<=WT; end
   WT: if(!tbusy) begin wk<=0; wif<=0; mst<= wif?M0:MR; end
   MD: begin mst<=M0; second<=0; end
   default: mst<=M0; endcase
   if(fin) begin mst<=M0; second<=0; end end                       // the access ends here, without MD
  if(rst) wbv<=0;
  else if(wgo) begin wbv<=1; wba<={unfold(dpfn),pal}; wbn<=attr_nc; wbl<=!(crossl&&!second); wbb<=wbe; wbd<=wrot; end
  else if(wb_acc) wbv<=0;
end

// the bus unit takes a read after its hit test
always @(posedge clk) if(mt) begin dpfn_r<=dpfn; unc_r<=uncach; nc_r<=attr_nc; lk_r<=lk; end
// clearing after reset, and of the TLB when the generation counter wraps
always @(posedge clk) begin
  if(rst) begin tclr<=0; tgen<=0; cclr<=0; cclrb<=1; tclq<=3; end
  else begin
    tclq<={tclq[0],tclrb};
    if(tclrb) tclr<=tclr+1;
    if(cclrb) begin cclr<=cclr+1; if(&cclr) cclrb<=0; end
    if(s2ok&&e_ms==MS_CR3) begin tgen<=tgen+1; if(&tgen) tclr<=0; end end
end
assign dacc=mt&&!wkg&&!isIO;                                      // a program's memory access is at its hit test
endmodule
`default_nettype wire
