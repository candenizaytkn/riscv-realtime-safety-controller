`timescale 1ns / 1ps
// watchdog : window watchdog (AXI4-Lite slave)
// Once enabled it cannot be switched off (protects against runaway code).
// The software must write the key 0x0000C0DE to KICK before TIMEOUT clocks.
// With the window enabled, a kick earlier than WIN_MIN clocks is also a fault
// (catches a loop that kicks too often). A wrong key is a fault as well.
// A fault latches expired_o, it is cleared only by reset.
//
// Register map:
//   0x00 ID      R  0x57444F47 "WDOG"
//   0x04 CTRL    RW bit0 enable (sticky), bit1 window enable
//   0x08 TIMEOUT RW clocks
//   0x0C WIN_MIN RW clocks
//   0x10 KICK    W  key 0x0000C0DE
//   0x14 STATUS  R  {29'd0, bad_key, early, expired}
//   0x18 COUNT   R  clocks since the last kick
module watchdog (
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
    output wire        expired_o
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
    localparam [31:0] KEY = 32'h0000C0DE;
    reg        en_q, win_q, exp_q, early_q, badkey_q;
    reg [31:0] timeout_q, winmin_q, cnt_q;
    assign expired_o = exp_q;

    wire kick     = wr_en && wr_addr == 8'h10;
    wire kick_ok  = kick && wr_data == KEY;
    wire too_soon = win_q && (cnt_q < winmin_q);

    always @(posedge clk) begin
        if (!rstn) begin
            en_q <= 1'b0; win_q <= 1'b0; exp_q <= 1'b0; early_q <= 1'b0; badkey_q <= 1'b0;
            timeout_q <= 32'd2000; winmin_q <= 32'd0; cnt_q <= 32'd0;
        end else begin
            if (wr_en && wr_addr == 8'h04) begin
                en_q  <= en_q | wr_data[0];
                win_q <= wr_data[1];
            end
            if (wr_en && wr_addr == 8'h08) timeout_q <= wr_data;
            if (wr_en && wr_addr == 8'h0C) winmin_q  <= wr_data;
            if (en_q && !exp_q) begin
                if (kick_ok && !too_soon) begin
                    cnt_q <= 32'd0;
                end else if (kick_ok && too_soon) begin
                    early_q <= 1'b1; exp_q <= 1'b1;
                end else if (kick) begin
                    badkey_q <= 1'b1; exp_q <= 1'b1;
                end else begin
                    cnt_q <= cnt_q + 32'd1;
                    if (cnt_q >= timeout_q) exp_q <= 1'b1;
                end
            end
        end
    end

    always @(*) begin
        case (rd_addr)
            8'h00:   rd_data = 32'h57444F47;
            8'h04:   rd_data = {30'd0, win_q, en_q};
            8'h08:   rd_data = timeout_q;
            8'h0C:   rd_data = winmin_q;
            8'h14:   rd_data = {29'd0, badkey_q, early_q, exp_q};
            8'h18:   rd_data = cnt_q;
            default: rd_data = 32'h0;
        endcase
    end

    // synthesis translate_off
    reg exp_d = 1'b0;
    always @(posedge clk) begin
        exp_d <= exp_q;
        if (exp_q && !exp_d)
            $display("WDOG expired early=%0d badkey=%0d count=%0d", early_q, badkey_q, cnt_q);
    end
    // synthesis translate_on
endmodule
