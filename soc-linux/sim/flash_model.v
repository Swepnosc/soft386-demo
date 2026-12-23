// 25-series SPI flash: 9F (ID), AB, 03 (read). Mode 0.
module flash_model(input cs_n, input sck, input mosi, output reg miso);
reg [7:0] mem[0:8388607] /*verilator public_flat*/; reg [7:0] cmd=0,sh=0; reg [31:0] n=0; reg [23:0] adr=0; reg [7:0] ob=8'hFF; reg [23:0] id=24'h0B4017;
always @(posedge sck or posedge cs_n) if(cs_n) begin n<=0; cmd<=0; end else begin n<=n+1; sh<={sh[6:0],mosi}; if(n==7) cmd<={sh[6:0],mosi}; if(n>=8&&n<32&&cmd==3) adr<={adr[22:0],mosi}; else if(n>=32&&cmd==3&&n[2:0]==7) adr<=adr+1; end
always @(negedge sck or posedge cs_n) if(cs_n) miso<=1; else if(cmd==8'h9F) miso<= n<32? id[23-((n-8)%24)] : 1; else if(cmd==3&&n>=32) miso<=mem[adr[22:0]][7-n[2:0]]; else miso<=1;
endmodule
