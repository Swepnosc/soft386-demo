// dvga: a small register-level VGA for the Tang Nano 20K DOS machine.
// - Line renderer, not a character-clocked one: during line n it draws line n+1 into a two-line buffer, so the SDRAM is
//   read in bursts, repeated lines (200-line and 240-line modes) are drawn once, and no timing is tied to the dot clock.
// - The register file for reading back sits in the free half of the DAC's block RAM; only bits that steer logic are flops.
// - Glyphs are read from plane 2 in SDRAM like the real card does; there is no font copy.
// - The horizontal timing is fixed (800 dots, 640 shown, one 25.2 MHz clock); the vertical timing is the program's.
`default_nettype none
module dvga(input wire clk, input wire rst,
  // byte-wide I/O: io_a is stable two clocks before a strobe; io_q is valid at the strobe
  input wire io_wr, input wire io_rd, input wire [9:0] io_a, input wire [7:0] io_d, output reg [7:0] io_q, output wire io_sel,
  // CPU window A0000-BFFFF, held until w_ack (write) or w_rv (read)
  input wire w_req, input wire w_we, input wire [16:2] w_a, input wire [3:0] w_be, input wire [31:0] w_d, output wire w_ack, output reg w_rv, output reg [31:0] w_q,
  // video memory for the CPU side: one 32-bit word (a byte a plane) per request
  output wire c_req, output wire c_we, output wire [15:0] c_a, output wire [3:0] c_be, output wire [31:0] c_d, input wire c_ack, input wire c_rv, input wire [31:0] c_q,
  // video memory for the display: one address per f_ack; words come back in order with their tag
  output wire f_req, output wire [15:0] f_a, output wire [1:0] f_t, input wire f_ack, input wire f_rv, input wire [1:0] f_rt, input wire [31:0] f_q,
  output wire irq,
  // pixel side
  input wire pclk, input wire prst, output reg hs, output reg vs, output reg de, output wire [17:0] rgb, output wire [1:0] pol);

// ================================================================ registers
reg m_col,m_ram; reg [1:0] m_pol; assign pol=m_pol;
reg [2:0] seq_a; reg seq_hi; reg [3:0] gc_a; reg [5:0] ac_a; reg ac_ff; reg [5:0] crtc_a;
reg s_half,s_off; reg [3:0] s_mask; reg [5:0] s_font; reg s_oe,s_c4;                          // sequencer (s_oe: odd/even off when 1)
reg [3:0] g_sr,g_esr,g_cc,g_dc; reg [2:0] g_rot; reg [1:0] g_fn,g_rmap,g_wm,g_map; reg g_rm,g_oe,g_cga,g_256; reg [7:0] g_bm;
reg a_gfx,a_mono,a_line,a_blink,a_pcomp,a_p54; reg [7:0] a_over; reg [3:0] a_pen; reg [2:0] a_pan; reg [3:0] a_csel;
reg [6:0] c_hde; reg [9:0] c_vt,c_vde,c_vrs,c_lcmp; reg [4:0] c_prs; reg [1:0] c_bpan; reg [4:0] c_msl; reg c_dbl;
reg [4:0] c_cs,c_ce,c_ul; reg c_coff; reg [15:0] c_sa,c_ca; reg [3:0] c_vre; reg c_vclr,c_vdis,c_prot; reg [7:0] c_ofs; reg c_dw; reg [4:0] c_mode; // mode control bits 6 5 3 1 0
wire crtc_p=(io_a[9:4]==(m_col?6'h3D:6'h3B)); wire p3c=(io_a[9:4]==6'h3C); wire [3:0] pa=io_a[3:0];
assign io_sel=p3c|(crtc_p&(pa==4||pa==5||pa==10));
wire w3c=io_wr&p3c; wire ac_wd=w3c&(pa==0)&ac_ff; wire sq_w=w3c&(pa==5), gc_w=w3c&(pa==15), cr_w=io_wr&crtc_p&(pa==5);
wire cr_lock=c_prot&(crtc_a[5:3]==0);
integer i;
always @(posedge clk) begin
  if(w3c) case(pa)
    0: begin ac_ff<=!ac_ff; if(!ac_ff) ac_a<=io_d[5:0]; end
    2: begin m_col<=io_d[0]; m_ram<=io_d[1]; m_pol<=io_d[7:6]; end
    4: begin seq_a<=io_d[2:0]; seq_hi<=|io_d[4:3]; end
    14: gc_a<=io_d[3:0];
    default:; endcase
  if(io_rd&crtc_p&(pa==10)) ac_ff<=0;
  if(io_wr&crtc_p&(pa==4)) crtc_a<=io_d[5:0];
  if(sq_w&!seq_hi) case(seq_a) 1:{s_off,s_half}<={io_d[5],io_d[3]}; 2:s_mask<=io_d[3:0]; 3:s_font<=io_d[5:0]; 4:{s_c4,s_oe}<=io_d[3:2]; default:; endcase
  if(gc_w) case(gc_a) 0:g_sr<=io_d[3:0]; 1:g_esr<=io_d[3:0]; 2:g_cc<=io_d[3:0]; 3:{g_fn,g_rot}<=io_d[4:0]; 4:g_rmap<=io_d[1:0];
    5:{g_256,g_cga,g_oe,g_rm,g_wm}<={io_d[6:3],io_d[1:0]}; 6:g_map<=io_d[3:2]; 7:g_dc<=io_d[3:0]; 8:g_bm<=io_d; default:; endcase
  if(ac_wd&ac_a[4]) case(ac_a[3:0]) 0:{a_p54,a_pcomp,a_blink,a_line,a_mono,a_gfx}<={io_d[7],io_d[5],io_d[3:0]}; 1:a_over<=io_d; 2:a_pen<=io_d[3:0]; 3:a_pan<=io_d[2:0]; 4:a_csel<=io_d[3:0]; default:; endcase
  if(cr_w&!cr_lock) case(crtc_a)
    1:c_hde<=io_d[6:0]; 6:c_vt[7:0]<=io_d; 7:{c_vrs[9],c_vde[9],c_vt[9],c_vrs[8],c_vde[8],c_vt[8]}<={io_d[7:5],io_d[2:0]};
    8:{c_bpan,c_prs}<=io_d[6:0]; 9:{c_dbl,c_lcmp[9],c_msl}<={io_d[7:6],io_d[4:0]}; 10:{c_coff,c_cs}<=io_d[5:0]; 11:c_ce<=io_d[4:0];
    12:c_sa[15:8]<=io_d; 13:c_sa[7:0]<=io_d; 14:c_ca[15:8]<=io_d; 15:c_ca[7:0]<=io_d; 16:c_vrs[7:0]<=io_d;
    17:{c_prot,c_vdis,c_vclr,c_vre}<={io_d[7],io_d[5:0]}; 18:c_vde[7:0]<=io_d; 19:c_ofs<=io_d; 20:{c_dw,c_ul}<={io_d[6],io_d[4:0]};
    23:c_mode<={io_d[6:5],io_d[3],io_d[1:0]}; 24:c_lcmp[7:0]<=io_d; default:; endcase
  if(cr_w&(crtc_a==7)) c_lcmp[8]<=io_d[4];
  if(rst) begin {m_col,m_ram,m_pol,ac_ff,ac_a,c_prot,c_vclr,c_vdis,s_off}<=0; end
end
// ---- palette of the attribute controller
(* ram_style="distributed" *) reg [5:0] pal[0:15]; wire [3:0] pal_ra; wire [5:0] pal_q=pal[pal_ra];
always @(posedge clk) if(ac_wd&!ac_a[4]&!ac_a[5]) pal[ac_a[3:0]]<=io_d[5:0];
// ---- DAC (256 x 18) and, behind it, the copy of every register for reading back
(* ram_style="block" *) reg [17:0] dac[0:1023]; reg [17:0] dq,pq; reg [7:0] da; reg [1:0] dc; reg dst; reg [11:0] drg; reg [7:0] dmask;
wire is_dac=(pa==9);
wire [6:0] sh= crtc_p? {2'b11,(pa==4)?5'h1F:crtc_a[4:0]} : (pa==5)?{4'b0000,seq_a} : (pa==15)?{3'b010,gc_a} : (pa==1||(pa==0&&ac_ff&&io_wr))?{2'b10,ac_a[4:0]} : {3'b001,(pa==12)?4'd2:pa};
wire [9:0] aa= (is_dac&p3c)? {2'b00,da} : {3'b010,sh};
wire bad= crtc_p? (pa==5&&(crtc_a>24)) : (pa==5)?(seq_hi|(seq_a>4)) : (pa==15)?(gc_a>8) : (pa==1)?(ac_a[4:0]>20) : (pa==1)|(pa==11)|(pa==13);
wire shw= io_wr&io_sel&!bad&!(cr_w&cr_lock)&!(p3c&(pa==1));
wire dwe= p3c&is_dac? (io_wr&(dc==2)) : shw;
always @(posedge clk) begin if(dwe) dac[aa]<= (p3c&is_dac)? {drg,io_d[5:0]} : {10'd0, (p3c&(pa==0)&!ac_ff)?{2'b00,io_d[5:0]} : (p3c&pa==4)?{3'd0,io_d[4:0]} : (p3c&pa==14)?{4'd0,io_d[3:0]} : (crtc_p&pa==4)?{2'd0,io_d[5:0]} : (p3c&(pa==0)&!ac_a[4])?{2'b00,io_d[5:0]} : io_d};
  dq<=dac[aa]; end
always @(posedge clk) begin
  if(w3c) case(pa) 6:dmask<=io_d; 7,8:begin da<=io_d; dc<=0; dst<=(pa==7); end 9:if(dc==0) drg[11:6]<=io_d[5:0]; else if(dc==1) drg[5:0]<=io_d[5:0]; default:; endcase
  if((io_wr|io_rd)&p3c&is_dac) begin dc<=(dc==2)?2'd0:dc+1'b1; if(dc==2) da<=da+1'b1; end
  if(rst) begin dmask<=8'hFF; dc<=0; dst<=0; end
end
reg vint,cvs,cva; reg [1:0] hact_s; assign irq=vint;
always @* begin
  io_q=dq[7:0]; if(bad) io_q=8'hFF;
  if(p3c) case(pa) 2:io_q={vint,7'h10}; 7:io_q={6'd0,{2{dst}}}; 8:io_q=da; 9:io_q={2'd0,(dc==0)?dq[17:12]:(dc==1)?dq[11:6]:dq[5:0]}; 10:io_q=0; default:; endcase
  else if(pa==10) io_q={4'd0,cvs,2'd0,!(hact_s[1]&cva)};
  else if((pa==5)&(crtc_a==7)) io_q[4]=c_lcmp[8];
end

// ================================================================ CPU window: write modes, latches, read modes
reg [31:0] lat; reg [3:0] rem; reg rbusy; reg nosel;
wire wsel= m_ram & (g_map==0 | (g_map==1&!w_a[16]) | (g_map[1]&w_a[16]&(w_a[15]==g_map[0])));
wire [3:0] rm= rem!=0? rem : w_be; wire [1:0] ln= rm[0]?2'd0:rm[1]?2'd1:rm[2]?2'd2:2'd3; wire [3:0] rmn= rm&(rm-4'd1);
wire cf= s_c4&(!w_we|(!g_wm[1]&(g_rot==0)));                     // chain 4: all lanes at once, but byte by byte with a rotate or write modes 2 and 3
wire last= cf | (rmn==0);
wire oe= w_we? !s_oe : g_oe;
assign c_a={w_a[15]&!g_map[1],w_a[14:2], s_c4?2'b00:{ln[1],ln[0]&!oe}};
wire [7:0] wb1= ln==0?w_d[7:0]:ln==1?w_d[15:8]:ln==2?w_d[23:16]:w_d[31:24];
wire [15:0] wr2={wb1,wb1}>>g_rot; wire [7:0] wrt=wr2[7:0];
wire [7:0] msk= g_wm==3? (g_bm&wrt) : g_bm;
genvar p; generate for(p=0;p<4;p=p+1) begin: pl
  wire [7:0] s= (g_wm==2)? {8{wb1[p]}} : (g_wm==3|(g_esr[p]&(g_wm==0)))? {8{g_sr[p]}} : cf? w_d[8*p+:8] : wrt;
  wire [7:0] l=lat[8*p+:8];
  assign c_d[8*p+:8]= (g_wm==1)? l : (g_fn==0)? (s&msk)|(l&~msk) : (g_fn==1)? (s|~msk)&l : (g_fn==2)? (s&msk)|l : (s&msk)^l;
  assign c_be[p]= s_mask[p] & (cf? w_be[p] : s_c4? (ln==p[1:0]) : (s_oe | (ln[0]==p[0])));
end endgenerate
wire dowr= w_req&w_we&wsel&(c_be!=0);
assign c_we=w_we; assign c_req= dowr | (w_req&!w_we&wsel&!rbusy&!w_rv);
assign w_ack= w_req&w_we&(!wsel|(last&(c_ack|c_be==0)));
reg [1:0] rln; reg rlast;
wire [1:0] rpl= g_oe? {g_rmap[1],rln[0]} : g_rmap;
wire [31:0] cmp; generate for(p=0;p<4;p=p+1) begin: cc assign cmp[8*p+:8]=(c_q[8*p+:8]^{8{g_cc[p]}})&{8{g_dc[p]}}; end endgenerate
wire [7:0] rb= g_rm? ~(cmp[7:0]|cmp[15:8]|cmp[23:16]|cmp[31:24]) : rpl==0?c_q[7:0]:rpl==1?c_q[15:8]:rpl==2?c_q[23:16]:c_q[31:24];
always @(posedge clk) begin
  w_rv<=0;
  if(w_req&w_we&wsel&(c_ack|c_be==0)) rem<= last?4'd0:rmn;
  if(c_req&!w_we&c_ack) begin rbusy<=1; rln<=ln; rlast<=last; rem<= last?4'd0:rmn; end
  if(c_rv) begin rbusy<=0; lat<=c_q; w_rv<=rlast;
    if(s_c4) w_q<=g_rm? {4{rb}} : c_q; else case(rln) 0:w_q[7:0]<=rb; 1:w_q[15:8]<=rb; 2:w_q[23:16]<=rb; 3:w_q[31:24]<=rb; endcase end
  if(w_req&!w_we&!wsel&!w_rv) begin w_rv<=1; w_q<=32'hFFFFFFFF; end
  if(rst) begin rem<=0; rbusy<=0; w_rv<=0; end
end

// ================================================================ vertical timing (one step a line)
reg [2:0] tk; reg ltog; always @(posedge clk) tk<={tk[1:0],ltog}; wire tick=tk[2]^tk[1];
reg [9:0] vc; reg [4:0] rs; reg rh; reg [15:0] mr,sal; reg [4:0] fr; reg va,vsy,split,rep,wb; reg [1:0] step; reg x2; reg hact;
always @(posedge clk) hact_s<={hact_s[0],hact};
wire cr5=!c_coff&(rs>=c_cs)&(rs<=c_ce);
reg go; wire idle; reg waitgo; reg curow;
always @(posedge clk) begin
  step<={step[0],tick}; go<=0;
  if(!c_vclr) vint<=0;
  if(tick) begin                                                    // line vc starts to be shown: work out the next one
    cvs<=vsy; cva<=va;
    if(vc==c_vt) begin vc<=0; rs<=c_prs; rh<=0; mr<=sal; split<=0; fr<=fr+1'b1; va<=1; rep<=0; end
    else begin vc<=vc+1'b1; if(vc==c_vde) va<=0; rep<=a_gfx&c_mode[1]&c_mode[0];
      if(c_dbl&!rh) rh<=1;
      else begin rh<=0; if(rs==c_msl) begin rs<=0; mr<=mr+{7'd0,c_ofs,1'b0}; rep<=0; end else rs<=rs+1'b1; end end end
  if(step[0]) begin
    if(vc==c_lcmp) begin mr<=0; rs<=0; rh<=0; split<=1; rep<=0; end
    if(vc==c_vrs) begin vsy<=1; sal<=c_sa+{14'd0,c_bpan}; if(!c_vdis&c_vclr) vint<=1; end else if(vc[3:0]==c_vre) vsy<=0; end
  if(step[1]) begin curow<=cr5&fr[3]&!a_gfx; if(va&!rep) waitgo<=1; end
  if(waitgo&idle) begin waitgo<=0; go<=1; wb<=!wb; x2<=g_256|s_half; end
  if(rst) begin vc<=0; vint<=0; vsy<=0; va<=0; wb<=0; fr<=0; waitgo<=0; rep<=0; split<=0; cvs<=0; cva<=0; end
end

// ================================================================ line renderer
reg [15:0] ma; reg [7:0] fc; reg fop; reg [4:0] cred; reg [3:0] fw,frp; (* ram_style="distributed" *) reg [31:0] ff[0:15]; reg [4:0] fn;
wire [31:0] h=ff[frp]; wire hv=(fn!=0);
wire [2:0] pan=(a_pcomp&split)?3'd0:a_pan;
reg [15:0] mx; always @* begin mx= c_dw? {ma[13:0],ma[15:14]} : !c_mode[4]? {ma[14:0],c_mode[3]?ma[15]:ma[13]} : ma; if(!c_mode[0]) mx[13]=rs[0]; if(!c_mode[1]) mx[14]=rs[1]; end
reg gr,gp,gv; reg [7:0] gl;                                       // glyph: wanted, on its way, here
wire [2:0] fnt= h[11]? {s_font[5],s_font[3:2]} : {s_font[4],s_font[1:0]};
wire fwant=fop&(fc!=0)&!cred[4];
assign f_req=gr|fwant; assign f_a= gr? {fnt[1:0],fnt[2],h[7:0],rs} : mx; assign f_t={ma==c_ca,gr};
wire wack=f_ack&!gr; wire wret=f_rv&!f_rt[0]; wire pop;
assign idle=(fc==0)&(cred==0);
always @(posedge clk) begin
  if(go) begin ma<=mr; fc<={1'b0,c_hde}+8'd1+(pan!=0); end else if(wack) begin ma<=ma+1'b1; fc<=fc-1'b1; end
  cred<=cred+wack-pop; fn<=fn+wret-pop; if(wret) begin ff[fw]<={f_q[31:17],a_gfx?f_q[16]:f_rt[1],f_q[15:0]}; fw<=fw+1'b1; end if(pop) frp<=frp+1'b1;
  if(cred<=8) fop<=1; else if(cred[4]|fc==0) fop<=0;               // ask in bursts of eight
  if(rst) begin fc<=0; cred<=0; fn<=0; fw<=0; frp<=0; fop<=0; end
end
// text: glyph of the word at the head of the queue, then eight dots from the working copy
reg [7:0] sg,sa; reg run; reg [2:0] d; reg gask; wire adv; wire tload=gv&(!run|(d==7));
always @(posedge clk) begin
  if(!a_gfx&hv&!gask) begin gr<=1; gask<=1; end
  if(gr&f_ack) gr<=0;
  if(f_rv&f_rt[0]) begin gl<=f_q[23:16]; gv<=1; end
  if(tload) begin gv<=0; gask<=0; sa<=h[15:8]; sg<= (h[16]&curow)? 8'hFF : (a_blink&h[15]&!fr[4])? 8'h00 : (a_mono&(rs==c_ul)&(h[10:8]==3'b001))? 8'hFF : gl; end
  if(rst|a_gfx) begin gr<=0; gask<=0; gv<=0; end
end
assign adv= a_gfx? hv : run; assign pop= a_gfx? (hv&(d==7)) : tload;
reg [10:0] x;
always @(posedge clk) begin
  if(go) begin x<=11'd0-{8'd0,pan}; d<=0; run<=0; end
  else begin if(adv) begin x<=x+1'b1; d<=d+1'b1; end if(tload) run<=1; else if(run&(d==7)) run<=0; end
  if(rst) run<=0;
end
// the dot's four bits
wire [2:0] nd=~d; reg [3:0] ix; wire [7:0] by= d[2:1]==0?h[7:0]:d[2:1]==1?h[15:8]:d[2:1]==2?h[23:16]:h[31:24];
wire [7:0] lo=d[2]?h[15:8]:h[7:0], hi=d[2]?h[31:24]:h[23:16];
always @* if(!a_gfx) ix= sg[nd]? sa[3:0] : {sa[7]&!a_blink,sa[6:4]};
  else if(g_256) ix= d[0]? by[3:0] : by[7:4];
  else ix= a_pen & (g_cga? {hi[{nd[1:0],1'b1}],hi[{nd[1:0],1'b0}],lo[{nd[1:0],1'b1}],lo[{nd[1:0],1'b0}]} : {h[{2'd3,nd}],h[{2'd2,nd}],h[{2'd1,nd}],h[{2'd0,nd}]});
assign pal_ra=ix; wire [5:0] pe=ac_a[5]?pal_q:6'd0;
reg [7:0] px; reg pw; reg [9:0] pwa; reg [3:0] ph;
always @(posedge clk) begin
  ph<=pe[3:0]; px<= g_256? {ph,pe[3:0]} : {a_csel[3:2],a_p54?a_csel[1:0]:pe[5:4],pe[3:0]};
  pw<=adv&!x[10]&(!g_256|d[0]); pwa<= g_256? {1'b0,x[9:1]} : x[9:0];
end
(* ram_style="block" *) reg [7:0] lb[0:2047]; reg [7:0] lq;
always @(posedge clk) if(pw) lb[{wb,pwa}]<=px;

// ================================================================ pixel side
reg [9:0] hc; reg pva,pvs,pb,px2; wire [9:0] hx= px2? {1'b0,hc[9:1]} : hc;
reg dl_de,dl_hs; reg bo; wire [7:0] pi=(bo?a_over:lq)&dmask;
always @(posedge pclk) begin
  if(hc==799) begin hc<=0; ltog<=!ltog; pva<=va&!s_off; pvs<=vsy; pb<=wb; px2<=x2; end else hc<=hc+1'b1;
  hact<=(hc<640);
  lq<=lb[{pb,hx}]; bo<= (s_half? {1'b0,hc[9:4]} : hc[9:3])>c_hde;
  pq<=dac[{2'b00,pi}];
  dl_de<=(hc<640)&pva; dl_hs<=(hc>=656)&(hc<752);
  de<=dl_de; hs<=dl_hs; vs<=pvs;
  if(prst) begin hc<=0; ltog<=0; pva<=0; pvs<=0; end
end
assign rgb=pq;
endmodule
`default_nettype wire
