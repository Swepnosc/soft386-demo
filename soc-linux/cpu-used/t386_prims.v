// t386_prims.v : memory and multiplier primitives (inferred SSRAM/BSRAM, Gowin MULT36X36 when SYN is defined)
`default_nettype none

// distributed RAM, 1 write + 1 async read
module ram_sdp #(parameter AW=5, DW=8)(
  input wire clk, input wire we, input wire [AW-1:0] wa, input wire [DW-1:0] wd,
  input wire [AW-1:0] ra, output wire [DW-1:0] rd);
  (* ram_style="distributed" *) reg [DW-1:0] m [0:(1<<AW)-1] /*verilator public_flat_rw*/;
  integer i; initial for(i=0;i<(1<<AW);i=i+1) m[i]=0;
  always @(posedge clk) if(we) m[wa]<=wd;
  assign rd=m[ra];
endmodule

// true dual port block RAM, no-change on write
module bram_tdp #(parameter AW=10, DW=16)(
  input wire clk,
  input wire ena, input wire wea, input wire [AW-1:0] aa, input wire [DW-1:0] da, output reg [DW-1:0] qa,
  input wire enb, input wire web, input wire [AW-1:0] ab, input wire [DW-1:0] db, output reg [DW-1:0] qb);
  (* ram_style="block" *) reg [DW-1:0] m [0:(1<<AW)-1] /*verilator public_flat_rw*/;
`ifndef SYN
  integer i; initial for(i=0;i<(1<<AW);i=i+1) m[i]=0;
`endif
  always @(posedge clk) if(ena) begin if(wea) m[aa]<=da; else qa<=m[aa]; end
  always @(posedge clk) if(enb) begin if(web) m[ab]<=db; else qb<=m[ab]; end
endmodule

// simple dual port block RAM
module bram_sdp #(parameter AW=9, DW=36)(
  input wire clk, input wire we, input wire [AW-1:0] wa, input wire [DW-1:0] wd,
  input wire re, input wire [AW-1:0] ra, output reg [DW-1:0] q);
  (* ram_style="block" *) reg [DW-1:0] m [0:(1<<AW)-1];
`ifndef SYN
  integer i; initial for(i=0;i<(1<<AW);i=i+1) m[i]=0;
`endif
  always @(posedge clk) begin if(we) m[wa]<=wd; if(re) q<=m[ra]; end
endmodule

// 32x32 multiplier, operands registered outside, one output register
module mul36(input wire clk, input wire sg, input wire [31:0] a, input wire [31:0] b, output wire [63:0] p);
`ifdef SYN
  wire [71:0] d;
  MULT36X36 #(.AREG(1'b0),.BREG(1'b0),.ASIGN_REG(1'b0),.BSIGN_REG(1'b0),.PIPE_REG(1'b0),.OUT0_REG(1'b1),.OUT1_REG(1'b1)) u(
    .A({{4{sg&a[31]}},a}),.B({{4{sg&b[31]}},b}),.ASIGN(sg),.BSIGN(sg),.CE(1'b1),.CLK(clk),.RESET(1'b0),.DOUT(d));
  assign p=d[63:0];
`else
  reg [63:0] r;
  wire signed [35:0] sa={{4{sg&a[31]}},a}, sb={{4{sg&b[31]}},b};
  wire signed [71:0] m=sa*sb;
  always @(posedge clk) r<=m[63:0];
  assign p=r;
`endif
endmodule
`default_nettype wire
