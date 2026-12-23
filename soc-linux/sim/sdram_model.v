// 64 Mbit x32 SDR SDRAM model with the timing rules that the controller must keep. clk is the chip clock.
module sdram_model #(parameter tRCD=1,tRP=1,tRC=4,tRFC=4,tWR=2,tMRD=2)(input clk, input cke, input cs_n, input ras_n, input cas_n, input we_n, input [1:0] ba, input [10:0] a, input [3:0] dqm, input [31:0] di, input oe, output reg [31:0] do_);
reg [31:0] mem[0:2097151] /*verilator public_flat*/;
reg [10:0] row[0:3]; reg act[0:3]; integer tact[0:3], tpre[0:3]; integer t=0, tref=0, tmrs=0, nref=0; reg [10:0] mode=0; integer i;
reg [20:0] rp0; reg [2:0] rn=0; reg [20:0] ra; reg r1v=0; reg [31:0] r1; integer lastref=0; reg init=0;
initial for(i=0;i<4;i=i+1) begin act[i]=0; tact[i]=-100; tpre[i]=-100; row[i]=0; end
task bad(input [8*40-1:0] s); begin $display("SDRAM VIOLATION at %0d: %0s",t,s); $stop; end endtask
wire [3:0] c={cs_n,ras_n,cas_n,we_n};
always @(posedge clk) begin t<=t+1;
  r1v<=0; do_<=32'hDEADDEAD;
  if(rn!=0) begin do_<=mem[ra]; rn<=rn-1; ra<={ra[20:2],ra[1:0]+2'd1}; end   // CL2: driven one clock after READ, sampled by the user half a clock later
  case(c)
  4'b0011: begin if(act[ba]) bad("ACT on open bank"); if(t-tpre[ba]<tRP) bad("tRP"); if(t-tact[ba]<tRC) bad("tRC"); if(t-tref<tRFC) bad("tRFC"); if(!init) bad("no mode register"); act[ba]<=1; row[ba]<=a; tact[ba]<=t; end
  4'b0101: begin if(!act[ba]) bad("READ on closed bank"); if(t-tact[ba]<tRCD) bad("tRCD"); if(!a[10]) bad("no auto precharge"); if(rn>1) bad("read collides"); ra<={row[ba],ba,a[7:0]}; rn<=4; act[ba]<=0; tpre[ba]<=t+4; end
  4'b0100: begin if(!act[ba]) bad("WRITE on closed bank"); if(t-tact[ba]<tRCD) bad("tRCD"); if(!oe) bad("no write data"); if(rn!=0) bad("bus fight"); act[ba]<=0; tpre[ba]<=t+tWR;
      for(i=0;i<4;i=i+1) if(!dqm[i]) mem[{row[ba],ba,a[7:0]}][8*i+:8]<=di[8*i+:8]; end
  4'b0010: for(i=0;i<4;i=i+1) begin act[i]<=0; tpre[i]<=t; end
  4'b0001: begin for(i=0;i<4;i=i+1) begin if(act[i]) bad("REF with open bank"); if(t-tpre[i]<tRP) bad("REF tRP"); end if(t-tref<tRFC) bad("REF tRFC"); if(init&&t-tref>1200) bad("refresh late"); tref<=t; nref<=nref+1; end
  4'b0000: begin if(nref<2) bad("MRS before refresh"); if(a!==11'b01000100010) bad("mode value"); init<=1; end
  default: ; endcase
end
endmodule
