`timescale 1ns / 1ps
// axil_xbar : AXI4-Lite 1 master -> NS slaves, address decode on addr[18:16]
// (slave i at 0x6000_0000 + i * 0x1_0000). Used in place of the Xilinx AXI
// Interconnect: the address and handshake paths are combinational, so a bus
// access costs the same number of clocks in Verilator and in Vivado and the
// timing analysis of the tasks holds on both. One transaction per direction
// at a time (the uBee master issues one access at a time).
module axil_xbar #(
    parameter integer NS = 7
) (
    input  wire             clk,
    input  wire             rstn,
    // master side (from uBee m_axi)
    input  wire [31:0]      m_awaddr,
    input  wire             m_awvalid,
    output wire             m_awready,
    input  wire [31:0]      m_wdata,
    input  wire [3:0]       m_wstrb,
    input  wire             m_wvalid,
    output wire             m_wready,
    output wire [1:0]       m_bresp,
    output wire             m_bvalid,
    input  wire             m_bready,
    input  wire [31:0]      m_araddr,
    input  wire             m_arvalid,
    output wire             m_arready,
    output wire [31:0]      m_rdata,
    output wire [1:0]       m_rresp,
    output wire             m_rvalid,
    input  wire             m_rready,
    // slave side, NS ports packed
    output wire [31:0]      s_awaddr,
    output wire [NS-1:0]    s_awvalid,
    input  wire [NS-1:0]    s_awready,
    output wire [31:0]      s_wdata,
    output wire [3:0]       s_wstrb,
    output wire [NS-1:0]    s_wvalid,
    input  wire [NS-1:0]    s_wready,
    input  wire [NS-1:0]    s_bvalid,
    output wire [NS-1:0]    s_bready,
    output wire [31:0]      s_araddr,
    output wire [NS-1:0]    s_arvalid,
    input  wire [NS-1:0]    s_arready,
    input  wire [32*NS-1:0] s_rdata,
    input  wire [NS-1:0]    s_rvalid,
    output wire [NS-1:0]    s_rready
);
    // ---------------- read ----------------
    reg        r_busy;
    reg  [2:0] rsel_q;
    wire [2:0] rsel_a = m_araddr[18:16];
    wire       ar_ok  = (rsel_a < NS);
    wire [NS-1:0] rsel_oh_a = ar_ok ? ({{(NS-1){1'b0}}, 1'b1} << rsel_a) : {NS{1'b0}};
    wire [NS-1:0] rsel_oh_q = {{(NS-1){1'b0}}, 1'b1} << rsel_q;

    assign s_araddr  = m_araddr;
    assign s_arvalid = (m_arvalid && !r_busy) ? rsel_oh_a : {NS{1'b0}};
    assign m_arready = !r_busy && ar_ok && |(s_arready & rsel_oh_a);
    assign m_rvalid  = r_busy && |(s_rvalid & rsel_oh_q);
    assign m_rdata   = s_rdata[32*rsel_q +: 32];
    assign m_rresp   = 2'b00;
    assign s_rready  = r_busy ? (rsel_oh_q & {NS{m_rready}}) : {NS{1'b0}};

    always @(posedge clk) begin
        if (!rstn) begin
            r_busy <= 1'b0; rsel_q <= 3'd0;
        end else if (!r_busy) begin
            if (m_arvalid && m_arready) begin r_busy <= 1'b1; rsel_q <= rsel_a; end
        end else if (m_rvalid && m_rready) begin
            r_busy <= 1'b0;
        end
    end

    // ---------------- write ---------------
    reg        aw_done, w_done;
    reg  [2:0] wsel_q;
    wire [2:0] wsel_a = aw_done ? wsel_q : m_awaddr[18:16];
    wire       aw_ok  = (wsel_a < NS);
    wire [NS-1:0] wsel_oh = aw_ok ? ({{(NS-1){1'b0}}, 1'b1} << wsel_a) : {NS{1'b0}};

    assign s_awaddr  = m_awaddr;
    assign s_wdata   = m_wdata;
    assign s_wstrb   = m_wstrb;
    assign s_awvalid = (m_awvalid && !aw_done) ? wsel_oh : {NS{1'b0}};
    assign m_awready = !aw_done && |(s_awready & wsel_oh);
    // W goes to the slave selected by AW (same clock or later)
    assign s_wvalid  = (m_wvalid && !w_done && (aw_done || m_awvalid)) ? wsel_oh : {NS{1'b0}};
    assign m_wready  = !w_done && (aw_done || m_awvalid) && |(s_wready & wsel_oh);
    assign m_bvalid  = |(s_bvalid & wsel_oh) && aw_done;
    assign m_bresp   = 2'b00;
    assign s_bready  = aw_done ? (wsel_oh & {NS{m_bready}}) : {NS{1'b0}};

    always @(posedge clk) begin
        if (!rstn) begin
            aw_done <= 1'b0; w_done <= 1'b0; wsel_q <= 3'd0;
        end else begin
            if (m_awvalid && m_awready) begin aw_done <= 1'b1; wsel_q <= m_awaddr[18:16]; end
            if (m_wvalid && m_wready) w_done <= 1'b1;
            if (m_bvalid && m_bready) begin aw_done <= 1'b0; w_done <= 1'b0; end
        end
    end
endmodule
