// design_1_wrapper stand-in for Verilator: same ports as the Vivado wrapper
`timescale 1ns/1ps
module design_1_wrapper (input clk_100MHz, input reset_rtl_0, output uart_tx_0,
                         output [31:0] gpio_out_o_0, output [31:0] scen_o_0, output clk_sys_0,
                         output [31:0] obs_o_0);
  logic clk20 = 0;
  always #25 clk20 = ~clk20;           // 20 MHz, as the clocking wizard
  logic rstn_q = 0;
  always @(posedge clk20) rstn_q <= !reset_rtl_0;
  assign clk_sys_0 = clk20;
  sys_top sys (.clk(clk20), .rstn(rstn_q), .uart_tx(uart_tx_0), .gpio_o(gpio_out_o_0), .scen_o(scen_o_0), .obs_o(obs_o_0));
endmodule
