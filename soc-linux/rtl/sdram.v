// SDRAM controller for the 64 Mbit x32 die inside the GW2AR-18 (4 banks x 2048 rows x 256 columns).
// Closed page: every request is ACTIVATE + READ/WRITE with auto-precharge. Reads always run a burst of four (mode
// register: CL2, burst 4, single-location write); a single read uses the first word only.
// The chip clock is the inverted controller clock, so every command and data line has half a period of set-up.
`default_nettype none
module sdram #(parameter CLK_HZ=54000000, T_RCD=1, T_RP=1, T_RFC=4, T_WR=2, INIT_US=200)(
  input wire clk, input wire rst,
  // request: held until ack
  input wire req, input wire wr, input wire burst, input wire [22:2] a, input wire [3:0] be, input wire [31:0] wd,
  output wire ack, output reg rv, output reg [31:0] q, output reg ready,
  // chip
  output reg [10:0] sd_a, output reg [1:0] sd_ba, output wire sd_cke, output reg sd_cs_n, output reg sd_ras_n, output reg sd_cas_n, output reg sd_we_n,
  output reg [3:0] sd_dqm, output reg [31:0] sd_do, output reg sd_oe, input wire [31:0] sd_di);
initial {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n,sd_oe}=5'b11110; // NOP from configuration on
localparam REFI=CLK_HZ/1000000*15; // 4096 refreshes in 64 ms would be 15.6 us
localparam INITC=CLK_HZ/1000000*INIT_US;
localparam [3:0] NOP=4'b0111,ACT=4'b0011,RD=4'b0101,WRC=4'b0100,PRE=4'b0010,REF=4'b0001,MRS=4'b0000;
assign sd_cke=1'b1;
reg [2:0] st; localparam S_INIT=0,S_IDLE=1,S_RCD=2,S_RD=3,S_WAIT=4,S_CAS=5;
reg [14:0] cnt; reg [9:0] rfc; reg rfp; reg [3:0] w; reg [2:0] istep;
reg cwr,cbu; reg [7:0] col; reg [3:0] cbe; reg [5:0] rp; // rp: read data pipeline
assign ack = st==S_IDLE && !rfp && req;
always @(posedge clk) begin
  {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=NOP; sd_oe<=0; sd_dqm<=4'b0000;
  // READ leaves at edge t, the chip takes it at t+1/2 and drives word 0 from t+3/2 (+tAC) to t+5/2: it is sampled at t+2
  rp<={rp[4:0],1'b0}; q<=sd_di; rv<= rp[1] | (cbu&(rp[2]|rp[3]|rp[4]));
  if(rfc==0) begin rfc<=REFI-1; if(st!=S_INIT) rfp<=1; end else rfc<=rfc-1'b1;
  case(st)
  S_INIT: begin
    if(cnt!=0) cnt<=cnt-1'b1;
    else begin istep<=istep+1'b1; cnt<=T_RFC+3;
      case(istep)
      0: begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=PRE; sd_a<=11'h400; end
      1,2: {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=REF;
      3: begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=MRS; sd_ba<=0; sd_a<=11'b01_000_10_0_010_ & 11'h7FF; sd_a<={1'b0,1'b1,2'b00,3'b010,1'b0,3'b010}; end // A9=1 single write, CL2, BL4
      default: begin st<=S_IDLE; ready<=1; end
      endcase end end
  S_IDLE: if(rfp) begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=REF; rfp<=0; w<=T_RFC-1; st<=S_WAIT; end
    else if(req) begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=ACT; sd_ba<=a[11:10]; sd_a<=a[22:12]; cwr<=wr; cbu<=burst; col<=a[9:2]; cbe<=be; sd_do<=wd; w<=T_RCD-1; st<= T_RCD==1?S_CAS:S_RCD; end
  S_RCD: if(w==1) st<=S_CAS; else w<=w-1'b1;
  S_CAS: begin sd_a<={3'b100,col}; if(cwr) begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=WRC; sd_oe<=1; sd_dqm<=~cbe; w<=T_WR+T_RP-1; end
         else begin {sd_cs_n,sd_ras_n,sd_cas_n,sd_we_n}<=RD; rp[0]<=1; w<=3+T_RP; end st<=S_WAIT; end
  S_WAIT: if(w==0) st<=S_IDLE; else w<=w-1'b1;
  default: st<=S_IDLE;
  endcase
  if(rst) begin st<=S_INIT; cnt<=INITC; istep<=0; rfc<=REFI-1; rfp<=0; rp<=0; rv<=0; ready<=0; sd_a<=0; sd_ba<=0; end
end
endmodule
`default_nettype wire
