// seq_check.v: is what the sequencer marks as started really the next thing in S1? dgo says that an instruction starts, iack that an event (debug exception, NMI, INTR) is
// taken: the latch of the event is cleared in that clock, so an event whose handler does not start is lost and nobody sees it. Attached to every simulated core.
module seq_check(input wire clk, rst, dgo, iack, input wire [10:0] upc, q_ent);
localparam V_INT=11'd10;
reg p_dgo=0, p_iack=0, p_rst=1; reg [10:0] p_ent=0, p_upc=0; integer n=0;
wire b_int= p_iack && upc!=V_INT, b_new= !p_iack && upc==V_INT && p_upc!=V_INT, b_ins= p_dgo && upc!=p_ent;
always @(posedge clk) begin
  p_dgo<=dgo; p_iack<=iack; p_ent<=q_ent; p_upc<=upc; p_rst<=rst;
  if(!rst && !p_rst && (b_int|b_new|b_ins)) begin n<=n+1;
    if(n<3) begin
      if(b_int) $display("start violation: an event is marked as taken, but its handler does not start");
      if(b_new) $display("start violation: the handler of an event starts, but no event is marked as taken");
      if(b_ins) $display("start violation: an instruction is marked as started, but S1 has another word"); end end
end
endmodule
bind t386_seq seq_check u_seq_check(.clk(clk),.rst(rst),.dgo(dgo),.iack(iack),.upc(upc),.q_ent(q_ent));
