// t386_dbg.v : hardware breakpoints of the t386 core
// Four comparators for DR0-3, used by the data access at its hit test and otherwise by the address of the decoded instruction.
`default_nettype none

module t386_dbg(
  input  wire clk, input wire rst,
  // from front
  input  wire qv, dd_st, ddgo, d_drn, input  wire [31:0] dstart,
  // from seq
  input  wire dgo, iack, input  wire [3:0] e_sgi,
  // from exec
  input  wire [31:0] csb, sgw_b, sgw_l, input  wire inh, ev_end, sgw,
  // from mem
  input  wire trap, dacc, isW, input  wire [31:0] lin, input  wire [3:0] lbe,
  // driven here, in the order of each comment
  // data breakpoints on; one hit, which ones match
  output reg bpw, dhp, output reg [3:0] dh,
  // for the decoded instruction: check still running, breakpoint hit, which ones match, general detect
  output reg ckw, q_cbp, output reg [3:0] q_bp, output reg q_gd);

// ================================================================== breakpoints
// DR0-3 and DR7 are kept twice: the segment cache memory answers MOV from DRn, these copies feed the comparators
reg [31:0] dr0, dr1, dr2, dr3;
reg [3:0] bpe;
reg [15:0] bpt;
reg gd;                                                           // enables (L or G), {LEN,RW} of each, general detect
reg bpc;                                                          // a code breakpoint is on
reg ckv;                                                          // clin holds the linear address of the instruction
reg [31:0] clin;
reg [3:0] bpr;                                                    // matches of that address

wire dcmp=bpw&&dacc;                                              // a data access has the comparators, else the decoder
wire [31:2] cma=dcmp? lin[31:2] : clin[31:2];
wire [3:0] cmb=dcmp? lbe : 4'b0001<<clin[1:0];
function bpm(input [31:0] d,input [3:0] t,input [31:2] a,input [3:0] b,input dc,input w); reg [3:0] m; begin
  m= t[3]? 4'hF : t[2]? {{2{d[1]}},{2{!d[1]}}} : 4'b0001<<d[1:0];
  bpm= a==d[31:2] && (b&m)!=0 && (dc? t[0]&(t[1]|w) : t[1:0]==0); end endfunction
wire [3:0] bph={bpm(dr3,bpt[15:12],cma,cmb,dcmp,isW),bpm(dr2,bpt[11:8],cma,cmb,dcmp,isW),bpm(dr1,bpt[7:4],cma,cmb,dcmp,isW),bpm(dr0,bpt[3:0],cma,cmb,dcmp,isW)};
always @(posedge clk) begin
  if(sgw&&e_sgi==7) begin dr0<=sgw_b; dr1<=sgw_l; end
  if(sgw&&e_sgi==12) begin dr2<=sgw_b; dr3<=sgw_l; end
  if(rst) begin bpe<=0; bpt<=0; gd<=0; bpw<=0; bpc<=0; end
  else begin
    if(sgw&&e_sgi==13) begin bpe<={sgw_l[7]|sgw_l[6],sgw_l[5]|sgw_l[4],sgw_l[3]|sgw_l[2],sgw_l[1]|sgw_l[0]}; bpt<=sgw_l[31:16]; gd<=sgw_l[13]; end
    bpw<=(bpe!=0)&(bpt[12]|bpt[8]|bpt[4]|bpt[0]); bpc<=|(bpe&~{bpt[13]|bpt[12],bpt[9]|bpt[8],bpt[5]|bpt[4],bpt[1]|bpt[0]}); end
  // data side: matches collect until the instruction ends
  if(rst|trap|iack|(dgo&!inh)|ev_end) begin dh<=0; dhp<=0; end   // a fault drops them, also one found by microcode
  else if(dcmp) begin dh<=dh|bph; dhp<=dhp|(|(bph&bpe)); end
  // code side: one clock for the address, one for the comparison, only when a code breakpoint is on
  if(rst|!dd_st|ddgo) begin ckw<=bpc&!rst; ckv<=0; bpr<=0; end
  else if(ckw) begin if(!ckv) begin clin<=csb+dstart; ckv<=1; end else if(!dcmp) begin bpr<=bph; ckw<=0; end end
  if(rst) begin q_cbp<=0; q_gd<=0; q_bp<=0; end
  else if(!qv) begin q_bp<=bpr; q_cbp<=|(bpr&bpe); q_gd<=gd&&d_drn; end
end
endmodule
`default_nettype wire
