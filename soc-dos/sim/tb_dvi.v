`timescale 1ns/1ps
module tb; reg clk=0; always #5 clk=~clk; reg rst=1,de=0,hs=0,vs=0; reg [17:0] rgb=0; wire [9:0] b,g,r; dvi d(clk,rst,de,hs,vs,rgb,b,g,r);
integer i,k,err=0,disp[0:2],mx=0; reg [17:0] p[0:3]; reg [3:0] pd=0,ph=0,pv=0; function [7:0] dec(input [9:0] q); reg [7:0] m; integer j; begin m=q[9]?~q[7:0]:q[7:0]; dec[0]=m[0]; for(j=1;j<8;j=j+1) dec[j]= q[8]? m[j]^m[j-1] : ~(m[j]^m[j-1]); end endfunction
function integer ones(input [9:0] q); integer j; begin ones=0; for(j=0;j<10;j=j+1) ones=ones+q[j]; end endfunction
reg [7:0] eb,eg,er;
initial begin disp[0]=0;disp[1]=0;disp[2]=0; repeat(4) @(negedge clk); rst=0;
 for(i=0;i<400000;i=i+1) begin de=(i%800)<640; hs=(i%800)>=656&&(i%800)<752; vs=(i/800)%50==0; if(i%3==0||i<200000) rgb=$random; if((i/800)%7==3) rgb=18'h3FFFF; @(posedge clk); #1;
  p[3]=p[2];p[2]=p[1];p[1]=p[0];p[0]=rgb; pd={pd[2:0],de}; ph={ph[2:0],hs}; pv={pv[2:0],vs};
  if(i>4) begin if(pd[1]) begin eb={p[1][5:0],p[1][5:4]}; eg={p[1][11:6],p[1][11:10]}; er={p[1][17:12],p[1][17:16]}; if(dec(b)!==eb||dec(g)!==eg||dec(r)!==er) err=err+1;
     disp[0]=disp[0]+2*ones(b)-10; disp[1]=disp[1]+2*ones(g)-10; disp[2]=disp[2]+2*ones(r)-10; for(k=0;k<3;k=k+1) if(disp[k]>mx) mx=disp[k]; else if(-disp[k]>mx) mx=-disp[k]; end
   else begin for(k=0;k<3;k=k+1) disp[k]=0; if(b!==(({pv[1],ph[1]}==0)?10'b1101010100:({pv[1],ph[1]}==1)?10'b0010101011:({pv[1],ph[1]}==2)?10'b0101010100:10'b1010101011)) err=err+1; end end
  @(negedge clk); end
 $display("dvi: errors %0d, largest disparity %0d",err,mx); $finish; end endmodule
