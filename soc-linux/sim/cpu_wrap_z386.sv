// Stand-in CPU for checking the SoC before t386 can boot: z386 (Apache-2.0 RTL, cloned separately; its microcode is not part of this folder).
module cpu_wrap(input clk, input rst, output bv, output bw, output bio, output bburst, output binta, output [31:2] ba, output [3:0] bbe, output [31:0] bd, input brdy, input brv, input [31:0] bq, input intr, output shdn);
assign shdn=1'b0;
wire [7:0] bc; wire v,inta,io,w; wire rdy,rv; wire [31:0] din;
// z386 runs the two acknowledge cycles of a real 80386; the first is answered here, the second goes to the PIC.
reg second=0, a1=0; wire first=v&&inta&&!second;
always @(posedge clk) begin a1<=first&&!a1; if(rst) second<=0; else if(first) second<=1; else if(v&&inta&&second&&brdy) second<=0; end
assign bv=v&!first&!a1; assign binta=inta; assign bio=io|inta; assign bw=w; assign bburst=(bc>1); assign rdy=brdy|first; assign rv=brv|a1; assign din=a1?32'd0:bq;
wire [31:2] za; assign ba=binta?30'd0:za; wire [3:0] zbe; assign bbe=binta?4'b0001:zbe;
wire [15:0] cs; wire [31:0] eip; reg [31:0] n=0; integer dbg; initial if(!$value$plusargs("dbg=%d",dbg)) dbg=0; always @(posedge clk) begin n<=n+1; if(dbg!=0&&(n%dbg)==0) $display("[%0d] %h:%h",n,cs,eip); end
z386 #(.DCACHE_SET_BITS(7),.ICACHE_SET_BITS(7)) u(.clk(clk),.reset_n(!rst),.addr(za),.be(zbe),.burstcount(bc),.din(din),.dout(bd),.valid(v),.ready(rdy),.write(w),.io(io),.resp_valid(rv),.intr(intr),.nmi(1'b0),.inta(inta),.snoop_addr(32'd0),.snoop_valid(1'b0),.single_step(1'b0),.dbg_CS(cs),.dbg_EIP(eip),.dbg_CS_base(),.dbg_pe(),.dbg_vm());
endmodule
