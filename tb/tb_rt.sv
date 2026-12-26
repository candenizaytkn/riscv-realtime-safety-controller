`timescale 1ns/1ps
// tb_rt : Vivado behavioral testbench for EHB326E Homework 4
//   * 100 MHz board clock and active high reset into design_1_wrapper
//   * the clocking wizard makes the 20 MHz system clock (clk_sys_0)
//   * decodes the report UART line of uart_tx_pl (2 Mbaud = 10 system clocks
//     per bit) and prints one "UART t=<clk> | <line>" per line
//   * rt_monitor measures every job from the task_timer observation bus
//   The simulation ends when the scenario reports done.
module tb_rt;
  reg  clk_100MHz  = 1'b0;
  reg  reset_rtl_0 = 1'b1;
  wire uart_tx;
  wire clk_sys;
  wire [31:0] gpio_out, scen, obs;

  always #5 clk_100MHz = ~clk_100MHz;

  design_1_wrapper dut (
    .clk_100MHz   (clk_100MHz),
    .reset_rtl_0  (reset_rtl_0),
    .uart_tx_0    (uart_tx),
    .gpio_out_o_0 (gpio_out),
    .scen_o_0     (scen),
    .clk_sys_0    (clk_sys),
    .obs_o_0      (obs)
  );

  rt_monitor #(.VERBOSE(1)) mon (.clk(clk_sys), .obs(obs), .gpio(gpio_out), .scen(scen));

  // UART receiver, 10 system clocks per bit
  integer cyc = 0;
  always @(posedge clk_sys) cyc <= cyc + 1;
  reg [7:0] ch;
  string line = "";
  initial begin
    forever begin
      @(negedge uart_tx);
      repeat (15) @(posedge clk_sys);
      for (int b = 0; b < 8; b++) begin
        ch[b] = uart_tx;
        repeat (10) @(posedge clk_sys);
      end
      if (ch == 8'h0A) begin
        $display("UART t=%0d | %s", cyc, line);
        line = "";
      end else if (ch != 8'h0D) begin
        line = {line, string'(ch)};
      end
    end
  end

  initial begin
    $display("TB: Homework 4 real time test start");
    repeat (2000) @(posedge clk_100MHz);
    reset_rtl_0 = 1'b0;
    #50ms;
    $display("TB: TIMEOUT");
    $finish;
  end
endmodule
