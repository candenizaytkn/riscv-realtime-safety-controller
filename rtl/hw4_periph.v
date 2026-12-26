`timescale 1ns / 1ps
// hw4_periph : Homework 4 peripherals behind one AXI4-Lite slave port (generated
// by tools/gen_systop.py). Address map, slave i at 0x6000_0000 + i * 0x1_0000:
//   0x6000_0000  thermal_plant
//   0x6001_0000  fan_pwm
//   0x6002_0000  watchdog
//   0x6003_0000  safety_ctrl
//   0x6004_0000  scenario_gen
//   0x6005_0000  task_timer
//   0x6006_0000  uart_tx_pl
// irq_o goes to uBee ext_irq_i: PLIC ID 4 safety_ctrl, ID 5 task_timer miss,
// ID 6 task_timer tick (ID i is bit i-1). gpio_in_o goes to uBee gpio_in_i.
module hw4_periph (
    input  wire        s_axi_aclk,
    input  wire        s_axi_aresetn,
    input  wire [31:0] s_axi_awaddr,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output wire        s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [31:0] s_axi_araddr,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output wire [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output wire        s_axi_rvalid,
    input  wire        s_axi_rready,
    output wire [15:0] irq_o,
    output wire [31:0] gpio_in_o,
    output wire [31:0] scen_o,
    output wire [31:0] obs_o,
    output wire        uart_tx_o
);
    wire clk  = s_axi_aclk;
    wire rstn = s_axi_aresetn;
    wire pwm_sig, safe_sig, hot_sig, wd_sig, emg_sig, safe_irq, tt_irq, tick_irq;
    wire [7:0] load_sig;
    wire [3:0] pfault_sig, tt_miss;
    assign irq_o     = {10'd0, tick_irq, tt_irq, safe_irq, 3'd0};
    assign gpio_in_o = scen_o;
    assign s_axi_bresp = 2'b00;
    assign s_axi_rresp = 2'b00;
    wire [31:0] x_awaddr, x_araddr, x_wdata;
    wire [3:0]  x_wstrb;
    wire [223:0] x_rdata;
    wire [6:0] x_awvalid, x_awready, x_wvalid, x_wready, x_bvalid, x_bready,
                x_arvalid, x_arready, x_rvalid, x_rready;
    axil_xbar #(.NS(7)) xbar (.clk(clk), .rstn(rstn),
        .m_awaddr(s_axi_awaddr), .m_awvalid(s_axi_awvalid), .m_awready(s_axi_awready),
        .m_wdata(s_axi_wdata), .m_wstrb(s_axi_wstrb), .m_wvalid(s_axi_wvalid), .m_wready(s_axi_wready),
        .m_bresp(), .m_bvalid(s_axi_bvalid), .m_bready(s_axi_bready),
        .m_araddr(s_axi_araddr), .m_arvalid(s_axi_arvalid), .m_arready(s_axi_arready),
        .m_rdata(s_axi_rdata), .m_rresp(), .m_rvalid(s_axi_rvalid), .m_rready(s_axi_rready),
        .s_awaddr(x_awaddr), .s_awvalid(x_awvalid), .s_awready(x_awready),
        .s_wdata(x_wdata), .s_wstrb(x_wstrb), .s_wvalid(x_wvalid), .s_wready(x_wready),
        .s_bvalid(x_bvalid), .s_bready(x_bready),
        .s_araddr(x_araddr), .s_arvalid(x_arvalid), .s_arready(x_arready),
        .s_rdata(x_rdata), .s_rvalid(x_rvalid), .s_rready(x_rready));
    thermal_plant plant (.s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(x_awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(x_awvalid[0]), .s_axi_awready(x_awready[0]),
        .s_axi_wdata(x_wdata), .s_axi_wstrb(x_wstrb), .s_axi_wvalid(x_wvalid[0]), .s_axi_wready(x_wready[0]),
        .s_axi_bresp(), .s_axi_bvalid(x_bvalid[0]), .s_axi_bready(x_bready[0]),
        .s_axi_araddr(x_araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(x_arvalid[0]), .s_axi_arready(x_arready[0]),
        .s_axi_rdata(x_rdata[31:0]), .s_axi_rresp(), .s_axi_rvalid(x_rvalid[0]), .s_axi_rready(x_rready[0]),
        .pwm_i(pwm_sig), .safe_i(safe_sig), .load_i(load_sig), .fault_i(pfault_sig), .hot_o(hot_sig));
    fan_pwm pwm (.s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(x_awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(x_awvalid[1]), .s_axi_awready(x_awready[1]),
        .s_axi_wdata(x_wdata), .s_axi_wstrb(x_wstrb), .s_axi_wvalid(x_wvalid[1]), .s_axi_wready(x_wready[1]),
        .s_axi_bresp(), .s_axi_bvalid(x_bvalid[1]), .s_axi_bready(x_bready[1]),
        .s_axi_araddr(x_araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(x_arvalid[1]), .s_axi_arready(x_arready[1]),
        .s_axi_rdata(x_rdata[63:32]), .s_axi_rresp(), .s_axi_rvalid(x_rvalid[1]), .s_axi_rready(x_rready[1]),
        .safe_i(safe_sig), .pwm_o(pwm_sig));
    watchdog wdog (.s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(x_awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(x_awvalid[2]), .s_axi_awready(x_awready[2]),
        .s_axi_wdata(x_wdata), .s_axi_wstrb(x_wstrb), .s_axi_wvalid(x_wvalid[2]), .s_axi_wready(x_wready[2]),
        .s_axi_bresp(), .s_axi_bvalid(x_bvalid[2]), .s_axi_bready(x_bready[2]),
        .s_axi_araddr(x_araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(x_arvalid[2]), .s_axi_arready(x_arready[2]),
        .s_axi_rdata(x_rdata[95:64]), .s_axi_rresp(), .s_axi_rvalid(x_rvalid[2]), .s_axi_rready(x_rready[2]),
        .expired_o(wd_sig));
    safety_ctrl safe (.s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(x_awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(x_awvalid[3]), .s_axi_awready(x_awready[3]),
        .s_axi_wdata(x_wdata), .s_axi_wstrb(x_wstrb), .s_axi_wvalid(x_wvalid[3]), .s_axi_wready(x_wready[3]),
        .s_axi_bresp(), .s_axi_bvalid(x_bvalid[3]), .s_axi_bready(x_bready[3]),
        .s_axi_araddr(x_araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(x_arvalid[3]), .s_axi_arready(x_arready[3]),
        .s_axi_rdata(x_rdata[127:96]), .s_axi_rresp(), .s_axi_rvalid(x_rvalid[3]), .s_axi_rready(x_rready[3]),
        .emergency_i(emg_sig), .wd_i(wd_sig), .hot_i(hot_sig), .dlmiss_i(tt_miss[0]), .safe_o(safe_sig), .irq_o(safe_irq));
    scenario_gen scen (.s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(x_awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(x_awvalid[4]), .s_axi_awready(x_awready[4]),
        .s_axi_wdata(x_wdata), .s_axi_wstrb(x_wstrb), .s_axi_wvalid(x_wvalid[4]), .s_axi_wready(x_wready[4]),
        .s_axi_bresp(), .s_axi_bvalid(x_bvalid[4]), .s_axi_bready(x_bready[4]),
        .s_axi_araddr(x_araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(x_arvalid[4]), .s_axi_arready(x_arready[4]),
        .s_axi_rdata(x_rdata[159:128]), .s_axi_rresp(), .s_axi_rvalid(x_rvalid[4]), .s_axi_rready(x_rready[4]),
        .load_o(load_sig), .pfault_o(pfault_sig), .emergency_o(emg_sig), .scen_o(scen_o));
    task_timer ttmr (.s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(x_awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(x_awvalid[5]), .s_axi_awready(x_awready[5]),
        .s_axi_wdata(x_wdata), .s_axi_wstrb(x_wstrb), .s_axi_wvalid(x_wvalid[5]), .s_axi_wready(x_wready[5]),
        .s_axi_bresp(), .s_axi_bvalid(x_bvalid[5]), .s_axi_bready(x_bready[5]),
        .s_axi_araddr(x_araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(x_arvalid[5]), .s_axi_arready(x_arready[5]),
        .s_axi_rdata(x_rdata[191:160]), .s_axi_rresp(), .s_axi_rvalid(x_rvalid[5]), .s_axi_rready(x_rready[5]),
        .irq_o(tt_irq), .tick_irq_o(tick_irq), .miss_o(tt_miss), .obs_o(obs_o));
    uart_tx_pl utx (.s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(x_awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(x_awvalid[6]), .s_axi_awready(x_awready[6]),
        .s_axi_wdata(x_wdata), .s_axi_wstrb(x_wstrb), .s_axi_wvalid(x_wvalid[6]), .s_axi_wready(x_wready[6]),
        .s_axi_bresp(), .s_axi_bvalid(x_bvalid[6]), .s_axi_bready(x_bready[6]),
        .s_axi_araddr(x_araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(x_arvalid[6]), .s_axi_arready(x_arready[6]),
        .s_axi_rdata(x_rdata[223:192]), .s_axi_rresp(), .s_axi_rvalid(x_rvalid[6]), .s_axi_rready(x_rready[6]),
        .tx_o(uart_tx_o));
endmodule
