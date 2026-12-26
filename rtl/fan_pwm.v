`timescale 1ns / 1ps
// fan_pwm : PWM generator for the cooling fan (AXI4-Lite slave)
// Period PERIOD clocks (100 clocks = 5 us = 200 kHz at 20 MHz, time scaled like
// the thermal model). DUTY is in percent, 0..100.
// safe_i forces the output to 100 % in hardware, whatever the software writes.
//
// Register map:
//   0x00 ID     R  0x50574D46 "PWMF"
//   0x04 DUTY   RW duty in percent (values above 100 are taken as 100)
//   0x08 STATUS R  {safe, 15'd0, effective duty[15:0]}
module fan_pwm #(
    parameter integer PERIOD = 100
) (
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
    input  wire        safe_i,
    output reg         pwm_o
);
    wire        wr_en, rd_en;
    wire [7:0]  wr_addr, rd_addr;
    wire [31:0] wr_data;
    reg  [31:0] rd_data;
    axil_slave_if u_if (
        .aclk(s_axi_aclk), .aresetn(s_axi_aresetn),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
        .wr_en_o(wr_en), .wr_addr_o(wr_addr), .wr_data_o(wr_data),
        .rd_en_o(rd_en), .rd_addr_o(rd_addr), .rd_data_i(rd_data));
    wire clk  = s_axi_aclk;
    wire rstn = s_axi_aresetn;
    reg [7:0] duty_q;
    reg [7:0] cnt;
    wire [7:0] duty_lim = (duty_q > PERIOD) ? PERIOD : duty_q;
    wire [7:0] duty_eff = safe_i ? PERIOD : duty_lim;

    always @(posedge clk) begin
        if (!rstn) begin
            duty_q <= 8'd0;
            cnt    <= 8'd0;
            pwm_o  <= 1'b0;
        end else begin
            cnt   <= (cnt == PERIOD - 1) ? 8'd0 : cnt + 8'd1;
            pwm_o <= (cnt < duty_eff);
            if (wr_en && wr_addr == 8'h04)
                duty_q <= wr_data[7:0];
        end
    end

    always @(*) begin
        case (rd_addr)
            8'h00:   rd_data = 32'h50574D46;
            8'h04:   rd_data = {24'd0, duty_q};
            8'h08:   rd_data = {safe_i, 23'd0, duty_eff};
            default: rd_data = 32'h0;
        endcase
    end
endmodule
