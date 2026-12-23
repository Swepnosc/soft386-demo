// t386_muldiv.v : multi-clock units of the t386 core
// A 32x32 multiplier in DSP blocks also shifts and rotates (multiplication by a power of two); the divider makes one bit a clock. Started from S2, read
// through the SPEC operand of a later uop.
`default_nettype none

module t386_muldiv(
  input  wire clk, input wire rst,
  // from seq
  input  wire s2v, s2ok, input  wire [31:0] A, B, input  wire [1:0] e_sz, input  wire [3:0] e_al, input  wire [5:0] e_ms,
  // from exec
  input  wire f_cf, msA,
  // driven here, in the order of each comment
  // busy, starts now
  output reg ubusy, output wire ustart,
  // product, or remainder and quotient; the product needs both halves
  output reg [32:0] dR, output reg [31:0] dQ, output wire mov,
  // shift result, its carry, left, flags other than CF stay, count is zero
  output wire [31:0] shr_res, output wire sh_cf, output reg sh_l, sh_nf, shz);

localparam MS_MULU=6'd4, MS_MULS=6'd5, MS_SHIFT=6'd6, MS_DIVL=6'd7, MS_DIVG=6'd8;
assign ustart=s2v&&(e_ms==MS_MULU||e_ms==MS_MULS||e_ms==MS_SHIFT||e_ms==MS_DIVG);

integer k; reg [31:0] ohn;
wire [4:0] rn= (e_al[0]&&e_al!=10)? (5'd0-B[4:0]) : B[4:0];       // odd shift operations go right
always @* for(k=0;k<32;k=k+1) ohn[k]=(rn==k);
// ================================================================== units: DSP multiply and shift, divider
reg [31:0] ma, mb;
reg msg;
wire [63:0] mp;
mul36 m0(clk,msg,ma,mb,mp);
reg [2:0] ucnt;
reg [1:0] umode;                                                  // 1 mul 2 shift 3 div
reg [5:0] shn;
reg sh_ov, sh_rot, sh_sar, sh_sg;                                 // RCR by one is SAR by one with CF as the sign
wire [31:0] rep= e_sz==2?A: e_sz==1?{A[15:0],A[15:0]}:{4{A[7:0]}};
wire goSH=s2ok&&e_ms==MS_SHIFT, goM=s2ok&&(e_ms==MS_MULU||e_ms==MS_MULS), goD=s2ok&&e_ms==MS_DIVG;
wire [5:0] szn= e_sz==2?6'd32: e_sz==1?6'd16:6'd8;
reg [31:0] dD;
reg [5:0] dcnt;
wire [32:0] dsub={dR[31:0],dQ[31]}-{1'b0,dD};
wire dskip= dcnt[5:4]!=0 && dR[31:0]==0 && dQ[31:24]==0;           // eight quotient bits are zero at once
always @(posedge clk) begin
  if(goSH) begin ma<=rep; mb<=ohn; msg<=0; end else if(goM) begin ma<=A; mb<=B; msg<=(e_ms==MS_MULS); end
  if(goSH) begin sh_l<=!e_al[0]; sh_rot<=(e_al[2:1]==0); sh_sar<=(e_al[1:0]==3); sh_sg<= e_al[2]? msA : f_cf; sh_nf<=!e_al[2];
    shn<= e_al[0]? szn-{1'b0,B[4:0]} : {1'b0,B[4:0]}; shz<=(B[4:0]==0); sh_ov<=({1'b0,B[4:0]}>szn)&&e_al[2]&&!(e_sz==0&&B[2:0]==0); end
  if(rst) begin ubusy<=0; ucnt<=0; umode<=0; end
  else if(goSH|goM) begin ubusy<=1; ucnt<=goM; umode<=goM?2'd1:2'd2; end    // a shift is read from the product, a multiplication from dR and dQ one clock later
  else if(goD) begin ubusy<=1; dcnt<=32; umode<=3; ucnt<=0; end
  else if(ubusy) begin if(umode==3) begin dcnt<=dcnt-(dskip?6'd8:6'd1); if(dcnt==1) ubusy<=0; end else if(ucnt==0) ubusy<=0; else ucnt<=ucnt-1; end
  if(s2ok&&e_ms==MS_DIVL) begin dR<={1'b0,A}; dQ<=B; end
  else if(goD) dD<=B;
  else if(ubusy&&umode==3&&dskip) dQ<={dQ[23:0],8'd0};
  else if(ubusy&&umode==3) begin dR<= dsub[32]? {dR[31:0],dQ[31]} : dsub; dQ<={dQ[30:0],!dsub[32]}; end
  else if(ubusy&&umode==1&&ucnt==0) begin dQ<=mp[31:0]; dR<={1'b0,mp[63:32]}; end
end
// CF=OF after multiply: the product does not fit in its low half
wire mss=msg&(e_sz==2?dQ[31]:e_sz==1?dQ[15]:dQ[7]);
assign mov= e_sz==2? (dR[31:0]!={32{mss}}) : e_sz==1? (dQ[31:16]!={16{mss}}) : (dQ[15:8]!={8{mss}});
wire [31:0] rot=mp[31:0]|mp[63:32];
reg [31:0] th;
always @* for(k=0;k<32;k=k+1) th[k]=!(shn[5]&&!sh_l) && (k>=shn[4:0]);
wire shneg= shn[5]&&!sh_l&&(|shn[4:0]);                           // right shift by more than the operand size
wire [31:0] msk= sh_rot?32'hFFFFFFFF : sh_l? th : (shneg?32'd0:~th);
assign shr_res= (rot&msk)|({32{sh_sar&sh_sg}}&~msk);
assign sh_cf= sh_ov? sh_sar&sh_sg : sh_l? rot[0] : rot[31];       // everything shifted out: 0, or the sign for SAR
endmodule
`default_nettype wire
