// made by uasmc.py from t386.def, do not edit
// fields of the microcode word: `define for the bit range
`define U_NX  10:0
`define U_CN  15:11
`define U_SQ  17:16
`define U_RA  23:18
`define U_RB  29:24
`define U_RD  35:30
`define U_AM  36:36
`define U_AL  40:37
`define U_SZ  42:41
`define U_FL  44:43
`define U_BS  47:45
`define U_IM  55:48
`define U_ME  58:56
`define U_AG  61:59
`define U_SG  64:62
`define U_RS  65:65
`define U_MS  71:66
// constants, to be included inside a module
localparam V_RESET=11'd0;
localparam V_IDLE=11'd2;
localparam V_PF=11'd4;
localparam V_GP=11'd6;
localparam V_DT=11'd8;
localparam V_INT=11'd10;
localparam V_IPF=11'd12;
localparam V_IGP=11'd14;
localparam V_UD=11'd16;
localparam MS_JMP=6'd1;
localparam MS_MULF=6'd2;
localparam MS_JCC=6'd3;
localparam MS_MULU=6'd4;
localparam MS_MULS=6'd5;
localparam MS_SHIFT=6'd6;
localparam MS_DIVL=6'd7;
localparam MS_DIVG=6'd8;
localparam MS_SGD=6'd9;
localparam MS_SGR=6'd10;
localparam MS_CR0=6'd11;
localparam MS_SGW=6'd12;
localparam MS_CR3=6'd13;
localparam MS_FLG=6'd14;
localparam MS_SETSEG=6'd15;
localparam MS_FOP=6'd16;
localparam MS_HLT=6'd17;
localparam MS_SETSZ=6'd18;
localparam MS_CPL=6'd19;
localparam MS_INTA=6'd20;
localparam MS_CHKJ=6'd21;
localparam MS_SETIP=6'd22;
localparam MS_CFOF=6'd23;
localparam MS_TI=6'd24;
localparam MS_TST=6'd25;
localparam MS_LOCK=6'd26;
localparam SQ_END=2'd1;
localparam SQ_RET=2'd2;
localparam SQ_CALL=2'd3;
localparam SZ_OP=2'd0;
localparam SZ_D=2'd1;
localparam SZ_W=2'd2;
localparam SZ_B=2'd3;
localparam ME_LOAD=3'd1;
localparam ME_STORE=3'd2;
localparam ME_RMW=3'd3;
localparam ME_IN=3'd4;
localparam ME_OUT=3'd5;
localparam ME_STORE1=3'd6;
