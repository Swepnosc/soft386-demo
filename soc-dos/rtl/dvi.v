// dvi: 640-dot picture to three TMDS channels (DVI signalling, no audio and no packets), 10 bits a dot for OSER10.
`default_nettype none
module tmds(input wire clk, input wire rst, input wire de, input wire [1:0] c, input wire [7:0] d, output reg [9:0] q);
wire [3:0] n1={3'd0,d[0]}+d[1]+d[2]+d[3]+d[4]+d[5]+d[6]+d[7]; wire x=(n1>4)|((n1==4)&!d[0]);
wire [8:0] m; assign m[0]=d[0]; genvar i; generate for(i=1;i<8;i=i+1) begin:g assign m[i]=m[i-1]^d[i]^x; end endgenerate assign m[8]=!x;
reg [8:0] r; reg de1; reg [1:0] c1; reg signed [4:0] cnt;             // cnt: running disparity / 2
reg signed [4:0] df; wire [3:0] m1={3'd0,m[0]}+m[1]+m[2]+m[3]+m[4]+m[5]+m[6]+m[7];
always @(posedge clk) begin r<=m; de1<=de; c1<=c; df<={1'b0,m1}-5'sd4; end
wire z=(cnt==0)|(df==0); wire inv= z? !r[8] : (cnt[4]==df[4]);
always @(posedge clk) begin
  if(!de1) begin q<= c1==0?10'b1101010100: c1==1?10'b0010101011: c1==2?10'b0101010100: 10'b1010101011; cnt<=0; end
  else begin q<={inv,r[8],r[7:0]^{8{inv}}};
    cnt<= z? (r[8]? cnt+df : cnt-df) : inv? cnt+{4'd0,r[8]}-df : cnt-{4'd0,!r[8]}+df; end
  if(rst) cnt<=0;
end
endmodule
module dvi(input wire clk, input wire rst, input wire de, input wire hs, input wire vs, input wire [17:0] rgb, output wire [9:0] b, output wire [9:0] g, output wire [9:0] r);
tmds t0(clk,rst,de,{vs,hs},{rgb[5:0],rgb[5:4]},b); tmds t1(clk,rst,de,2'b00,{rgb[11:6],rgb[11:10]},g); tmds t2(clk,rst,de,2'b00,{rgb[17:12],rgb[17:16]},r);
endmodule
`default_nettype wire
