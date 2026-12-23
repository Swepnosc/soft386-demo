// t386_memmap: example memory map for the core's attr_* ports, combinational. PC layout: video window and high addresses not cached, BIOS ROM cached but never written.
// The page number is the core's folded form: PW=17 has address bits 27-12 in [15:0] and bit 16 set for F0000000h and up.
`default_nettype none
module t386_memmap #(parameter PW=17, parameter ROM_NC=0, parameter HI_NC=1, parameter [7:0] NC_LO=8'hA0, parameter [7:0] NC_HI=8'hBF, parameter [7:0] RO_LO=8'hF0)(input wire [PW-1:0] pfn, output wire nc, output wire ro);
  wire low = pfn[PW-1:8]==0; wire hi = PW==17 && pfn[PW-1];
  wire rom = low && pfn[7:0]>=RO_LO;
  assign nc = (low && pfn[7:0]>=NC_LO && pfn[7:0]<=NC_HI) || (hi&&HI_NC) || (rom&&ROM_NC), ro = rom;
endmodule
`default_nettype wire
