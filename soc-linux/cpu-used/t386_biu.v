// t386_biu.v : bus unit of the t386 core
// One transaction at a time on the native bus: posted write first, then the data side, then the fetch side. Contract: ../../bus/contract.md
`default_nettype none

module t386_biu #(parameter PW=17)(
  input  wire clk, input wire rst,
  // bus and pins
  input  wire brdy, brv, berr, input  wire [31:0] bq, input  wire [11:4] iva, output reg bv, bw, bio, bburst, binta, bnc, block,
  output reg [31:2] ba, output reg [3:0] bbe, output reg [31:0] bd,
  // from front
  input  wire rdx, i_req, input  wire [31:0] fa, input  wire [PW-1:0] ifpn,
  // from mem
  input  wire trap, ivgo, d_req, unc_r, nc_r, lk_r, io, io_ia, wr, wkg, wbv, wbn, wbl, input  wire [31:0] lin, wrot, wbd,
  input  wire [PW-1:0] dpfn_r, input  wire [9:0] pal, input  wire [3:0] wbe, wbb, input  wire [31:2] wba,
  // driven here, in the order of each comment
  // request accepted: posted write, data side, fetch side
  output wire wb_acc, d_acc, i_acc,
  // data side has its word or write
  output wire d_ret,
  // line fill: word, index, way; tag write; last word; for the fetch side; one runs or ended a clock ago
  output wire fillw, output wire [31:0] fillq, output reg [9:0] fia, output reg fway, output wire tagw, output wire [PW:0] tagd, output wire fdone,
  output reg bfi, output wire fillb);

localparam B0=2'd0, BR=2'd1, BW=2'd2;
function [19:0] unfold(input [PW-1:0] p); unfold = PW==17? {{4{p[PW-1]}},p[PW-2:0]} : p; endfunction

// ================================================================== bus unit
reg [1:0] bs;
reg brec;
always @(posedge clk) brec<=(bs==BR);
assign fillb=(bs==BR)|brec;                                       // a line is coming in, or came in one clock ago
reg bfd, bfcache;                                                 // the read is for the data side, it fills a line
reg [1:0] bcnt, bword;                                            // words received, the word the data side waits for
reg [PW+11:4] bline;                                              // physical line address of the fill
assign wb_acc=bs==B0&&wbv&&!bv;
assign d_acc =bs==B0&&!wbv&&d_req&&!bv;
reg wbend;                                                        // the write on the bus is the last one of its access
always @(posedge clk) if(rst) block<=0; else if(d_acc&&lk_r&&!io) block<=1; else if(trap||(bs==BW&&brdy&&wbend)) block<=0;
assign i_acc =bs==B0&&!wbv&&!d_req&&i_req&&!bv&&!rdx;
wire d_linef=!io&&!unc_r;
assign fillw=bs==BR&&brv&&bfcache; assign fillq=bq;
assign tagw=fillw&&(bcnt==3||bcnt==0); assign tagd={bcnt==3&&!bkill&&!(berr&&bfd),bline[PW+11:12]};
reg bkill;                                                        // failed data line, or invalidated while it was coming in
always @(posedge clk) if(bs==B0) bkill<=0; else if((brv&&berr&&bfd)||(ivgo&&iva==bline[11:4])) bkill<=1;
assign fdone=bs==BR&&brv&&bcnt==3;
assign d_ret=(bs==BR&&brv&&bfd&&(!bfcache||bcnt==bword))||(bs==BW&&brdy&&bfd);
always @* fia={bline[11:4],bcnt};
always @(posedge clk) begin
  if(rst) begin bs<=B0; bv<=0; bcnt<=0; fway<=0; binta<=0; bnc<=0; wbend<=0; bw<=0; bio<=0; bburst<=0; end
  else case(bs)
  B0: if(!bv) begin bcnt<=0;
      if(wbv) begin bv<=1;bw<=1;bio<=0;bburst<=0;binta<=0;bnc<=wbn;wbend<=wbl;ba<=wba;bbe<=wbb;bd<=wbd;bs<=BW;bfd<=0;bfi<=0; end
      else if(d_req) begin
        bv<=1; bw<=wr; bio<=io; bburst<=d_linef; binta<=io&&io_ia; bnc<=!io&&nc_r;
        ba<= io? {16'd0,lin[15:2]} : {unfold(dpfn_r),pal[9:2],d_linef?2'b00:pal[1:0]};
        bbe<=wkg?4'hF:wbe; bd<=wrot; bs<=wr?BW:BR; bfd<=1; bfi<=0; bfcache<=d_linef; bline<={dpfn_r,pal[9:2]}; bword<=pal[1:0]; fway<=~fway; end
      else if(i_acc) begin
        bv<=1;bw<=0;bio<=0;bburst<=1;binta<=0;bnc<=0;ba<={unfold(ifpn),fa[11:4],2'b00};bbe<=4'hF;bs<=BR;bfd<=0;bfi<=1;bfcache<=1;bline<={ifpn,fa[11:4]}; fway<=~fway; end end
  BR: begin if(brdy) bv<=0; if(brv) begin bcnt<=bcnt+1; if(!bfcache||bcnt==3) bs<=B0; end end
  BW: if(brdy) begin bv<=0; bs<=B0; end
  default: bs<=B0;
  endcase
end
endmodule
`default_nettype wire
