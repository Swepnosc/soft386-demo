// dvi replacement with sound in the HDMI signal, on hdl-util/hdmi as wrapped in the 286 machine (hdmi_out)
module dvia(input wire clk, input wire rst, input wire de, input wire hs, input wire vs, input wire [17:0] rgb, input wire [15:0] pcm, output wire [9:0] b, output wire [9:0] g, output wire [9:0] r);
 reg h1; reg av; reg [15:0] p0,p1; always_ff @(posedge clk) begin h1<=hs; av<=hs&!h1; p0<=pcm; p1<=p0; end
 wire [9:0] tm[2:0]; hdmi_out #(.AUDIO(1)) h(.clk(clk),.rst(rst),.rgb({rgb[17:12],rgb[17:16],rgb[11:6],rgb[11:10],rgb[5:0],rgb[5:4]}),.blank(!de),.hs(hs),.vs(vs),.pol(2'b00),.aud_valid(av),.aud_l(p1),.aud_r(p1),.tmds(tm)); assign b=tm[0]; assign g=tm[1]; assign r=tm[2];
endmodule
