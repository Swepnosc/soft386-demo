// nb_check: checker for the core's native bus (contract.md, rules N1-N9). Simulation: prints and counts errors.
// Formal (`FORMAL defined): core-side rules are asserted, system-side rules are assumed (swap with SWAP=1).
`default_nettype none
module nb_check #(parameter SWAP=0, parameter NAME="nb")(input wire clk, input wire rst,
  input wire bv, input wire bw, input wire bio, input wire bburst, input wire binta, input wire bnc, input wire block, input wire [31:2] ba, input wire [3:0] bbe, input wire [31:0] bd,
  input wire brdy, input wire brv, input wire berr, output reg [31:0] errs);
  reg [2:0] rem; reg pv; reg [72:0] pa;                         // rem: read beats still owed; pa: attributes of a stalled request
  wire [72:0] at={bw,bio,bburst,binta,bnc,bw?bd:32'd0,ba,bburst?4'd0:bbe,block,1'b0};
  wire acc=bv&&brdy; wire [2:0] nbeat= (acc&&!bw)? (bburst?3'd4:3'd1) : 3'd0;
  wire [2:0] avail=rem+nbeat;                                    // beats that may arrive this cycle
  wire okbe = bbe==4'b0001||bbe==4'b0010||bbe==4'b0100||bbe==4'b1000||bbe==4'b0011||bbe==4'b0110||bbe==4'b1100||bbe==4'b0111||bbe==4'b1110||bbe==4'b1111;
  // core side
  wire c1 = !(pv && !bv);                                        // N1 request held until accepted
  wire c2 = !(pv && bv && at!=pa);                               // N1 attributes stable
  wire c3 = !(bv && rem!=0);                                     // N2 one outstanding
  wire c4 = !(bv && bburst && (bw||bio||binta||ba[3:2]!=0));     // N4 bursts are memory line reads from word 0
  wire c5 = !(bv && !bburst && !okbe);                           // N5 contiguous byte enables, never zero
  wire c6 = !(bv && binta && (bw||!bio));                        // N7 INTA is an I/O-space read
  wire c7 = !(bv && bio && ba[31:16]!=0);                        // N6 64 KB of I/O
  wire c8 = !(rem!=0 && at[72:2]!=pa[72:2]);                     // N1 attributes stay until the last read word
  reg pr=1; always @(posedge clk) pr<=rst; wire c9 = !(pr && bv);   // N12 no request in the first clock after reset
  // system side
  wire s1 = !(brv && avail==0);                                  // N3 no data without an accepted read
  wire s2 = !(berr && !brv && !(acc&&bw));                       // N8 error only with a response
  always @(posedge clk) if(rst) begin rem<=0; pv<=0; pa<=0; end else begin rem<= brv? avail-3'd1 : avail; pv<=bv&&!brdy; pa<=at; end
  initial errs=0;
`ifndef FORMAL
  wire [10:0] bad=~{c1,c2,c3,c4,c5,c6,c7,c8,c9,s1,s2};
  always @(posedge clk) if(!rst && bad!=0) begin errs<=errs+1; if(errs<10) $display("%0t %0s contract violation c1..c9,s1,s2=%b ba=%h bbe=%b",$time,NAME,bad,{ba,2'b0},bbe); end
`else
  generate if(!SWAP) begin always @* if(!rst) begin assert(c1); assert(c2); assert(c3); assert(c4); assert(c5); assert(c6); assert(c7); assert(c8); assert(c9); assume(s1); assume(s2); end end
  else begin always @* if(!rst) begin assume(c1); assume(c2); assume(c3); assume(c4); assume(c5); assume(c6); assume(c7); assume(c8); assume(c9); assert(s1); assert(s2); end end endgenerate
`endif
endmodule
`default_nettype wire
