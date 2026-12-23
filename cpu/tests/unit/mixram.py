#!/usr/bin/env python3
"""mixram.py <t386_prims.v>: changes a copy of the block RAM models. A read of the word that the other port writes in the same clock gives each bit from the old or
the new word. Gowin UG285E, 3.1 and 3.3: "Performing read and write operations to the same address at the same time is not allowed." """
import sys
p=sys.argv[1]; s=open(p).read()
a='''  always @(posedge clk) if(ena) begin if(wea) m[aa]<=da; else qa<=m[aa]; end
  always @(posedge clk) if(enb) begin if(web) m[ab]<=db; else qb<=m[ab]; end
'''
assert a in s
s=s.replace(a,'''  // model of UG285E, "read and write operations to the same address at the same time" are "not allowed": such a read gives every bit from the old or from the new
  // word, chosen by chance (one time in four all old, one time in four all new). The write itself is good
  reg [31:0] lf=32'h1234567^(DW*32'd7919+AW*32'd104729); always @(posedge clk) lf<={lf[30:0],lf[31]^lf[21]^lf[1]^lf[0]};
  wire same=ena&&enb&&aa==ab; wire [DW-1:0] mx={(DW/16+1){lf[15:0]^lf[31:16]}}, r=lf[3:2]==0?{DW{1'b0}}:lf[3:2]==1?{DW{1'b1}}:mx;
  reg [31:0] ncol=0, nmix=0; always @(posedge clk) if(same&&(wea^web)) begin ncol<=ncol+1; if((wea?da:db)!=m[aa]) nmix<=nmix+1; end
  always @(posedge clk) if(ena) begin if(wea) m[aa]<=da; else qa<=(same&&web)?(m[aa]&~r|db&r):m[aa]; end
  always @(posedge clk) if(enb) begin if(web) m[ab]<=db; else qb<=(same&&wea)?(m[ab]&~r|da&r):m[ab]; end
`ifdef COLSTAT
  final $display("%m: %0d reads beside a write of the same word, %0d of them of a word that changes",ncol,nmix);
`endif
''')
a="  always @(posedge clk) begin if(we) m[wa]<=wd; if(re) q<=m[ra]; end\nendmodule\n\n// 32x32"
assert a in s
s=s.replace(a,"""  reg [63:0] lf=64'h7654321; always @(posedge clk) lf<={lf[62:0],lf[63]^lf[62]^lf[60]^lf[59]};
  wire same=we&&re&&wa==ra; wire [DW-1:0] r=lf[43:42]==0?{DW{1'b0}}:lf[43:42]==1?{DW{1'b1}}:lf[DW-1:0];
  always @(posedge clk) begin if(we) m[wa]<=wd; if(re) q<=same?(m[ra]&~r|wd&r):m[ra]; end
endmodule

// 32x32""")
open(p,'w').write(s)
