module opl2(input wire clk, input wire clk_host, input wire clk_dac, input wire ic_n, input wire cs_n, input wire rd_n, input wire wr_n, input wire address, input wire [7:0] din, output wire [7:0] dout, output wire sample_valid, output wire signed [23:0] sample, output wire [3:0] led, output wire irq_n);
assign dout=0; assign sample_valid=0; assign sample=0; assign led=0; assign irq_n=1;
endmodule
