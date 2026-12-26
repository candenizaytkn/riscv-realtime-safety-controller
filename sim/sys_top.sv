// sys_top.sv : Verilator stand-in for the Homework 4 block design (generated)
`timescale 1ns/1ps
module sys_top (input logic clk, input logic rstn, output logic uart_tx, output logic [31:0] gpio_o,
                output logic [31:0] scen_o, output logic [31:0] obs_o);
  logic [31:0] awaddr, wdata, araddr, rdata, gpio_in; logic [15:0] irq;
  logic awvalid, awready, wvalid, wready, bvalid, bready, arvalid, arready, rvalid, rready;
  logic [3:0] wstrb; logic [1:0] bresp, rresp; logic [2:0] awprot, arprot;
  uBee_soc #(.IMEM_INIT_FILE("imem.hex"), .DMEM_INIT_FILE("dmem.hex"), .TRACE_ENABLE(1'b0), .DEBUG_ENABLE(1'b0)) soc (
    .clk_i(clk), .rst_ni(rstn), .ext_irq_i(irq), .gpio_in_i(gpio_in), .gpio_out_o(gpio_o), .gpio_oe_o(),
    .uart_tx_o(), .uart_rx_i(1'b1),
    .m_axi_awaddr_o(awaddr), .m_axi_awvalid_o(awvalid), .m_axi_awready_i(awready), .m_axi_awprot_o(awprot),
    .m_axi_wdata_o(wdata), .m_axi_wstrb_o(wstrb), .m_axi_wvalid_o(wvalid), .m_axi_wready_i(wready),
    .m_axi_bresp_i(bresp), .m_axi_bvalid_i(bvalid), .m_axi_bready_o(bready),
    .m_axi_araddr_o(araddr), .m_axi_arvalid_o(arvalid), .m_axi_arready_i(arready), .m_axi_arprot_o(arprot),
    .m_axi_rdata_i(rdata), .m_axi_rresp_i(rresp), .m_axi_rvalid_i(rvalid), .m_axi_rready_o(rready));
  hw4_periph per (.s_axi_aclk(clk), .s_axi_aresetn(rstn),
    .s_axi_awaddr(awaddr), .s_axi_awprot(awprot), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
    .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
    .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
    .s_axi_araddr(araddr), .s_axi_arprot(arprot), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
    .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
    .irq_o(irq), .gpio_in_o(gpio_in), .scen_o(scen_o), .obs_o(obs_o), .uart_tx_o(uart_tx));
endmodule
