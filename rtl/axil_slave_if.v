`timescale 1ns / 1ps
// axil_slave_if : AXI4-Lite slave front end shared by all Homework 4 peripherals.
// Turns the five AXI channels into a simple register interface:
//   wr_en_o  : one cycle pulse, wr_addr_o / wr_data_o valid
//   rd_en_o  : one cycle pulse when a read address is accepted, rd_addr_o valid.
//              The parent drives rd_data_i combinationally in that cycle, it is
//              captured here. A parent may use rd_en_o for read side effects.
// AW and W may arrive in any order. One transaction at a time.
// The ready signals depend only on registers (no wait state when idle):
// a read takes 2 clocks (AR, then R), a write 2 clocks (AW+W, then B).
module axil_slave_if #(
    parameter integer ADDR_W = 32
) (
    input  wire              aclk,
    input  wire              aresetn,
    input  wire [ADDR_W-1:0] s_axi_awaddr,
    input  wire              s_axi_awvalid,
    output wire              s_axi_awready,
    input  wire [31:0]       s_axi_wdata,
    input  wire              s_axi_wvalid,
    output wire              s_axi_wready,
    output wire [1:0]        s_axi_bresp,
    output reg               s_axi_bvalid,
    input  wire              s_axi_bready,
    input  wire [ADDR_W-1:0] s_axi_araddr,
    input  wire              s_axi_arvalid,
    output wire              s_axi_arready,
    output reg  [31:0]       s_axi_rdata,
    output wire [1:0]        s_axi_rresp,
    output reg               s_axi_rvalid,
    input  wire              s_axi_rready,

    output wire              wr_en_o,
    output wire [7:0]        wr_addr_o,
    output wire [31:0]       wr_data_o,
    output wire              rd_en_o,
    output wire [7:0]        rd_addr_o,
    input  wire [31:0]       rd_data_i
);
    assign s_axi_bresp = 2'b00;
    assign s_axi_rresp = 2'b00;

    reg              aw_hold, w_hold;
    reg [ADDR_W-1:0] aw_addr;
    reg [31:0]       w_data;
    wire aw_fire  = s_axi_awvalid && s_axi_awready;
    wire w_fire   = s_axi_wvalid  && s_axi_wready;
    wire have_aw  = aw_hold || aw_fire;
    wire have_w   = w_hold  || w_fire;
    wire do_write = have_aw && have_w && !s_axi_bvalid;
    assign s_axi_awready = !aw_hold && !s_axi_bvalid;
    assign s_axi_wready  = !w_hold  && !s_axi_bvalid;

    assign wr_en_o   = do_write;
    assign wr_addr_o = aw_hold ? aw_addr[7:0] : s_axi_awaddr[7:0];
    assign wr_data_o = w_hold  ? w_data       : s_axi_wdata;

    always @(posedge aclk) begin
        if (!aresetn) begin
            s_axi_bvalid  <= 1'b0;
            aw_hold       <= 1'b0;
            w_hold        <= 1'b0;
            aw_addr       <= {ADDR_W{1'b0}};
            w_data        <= 32'h0;
        end else begin
            if (aw_fire && !do_write) begin aw_hold <= 1'b1; aw_addr <= s_axi_awaddr; end
            if (w_fire  && !do_write) begin w_hold  <= 1'b1; w_data  <= s_axi_wdata;  end
            if (do_write) begin
                aw_hold       <= 1'b0;
                w_hold        <= 1'b0;
                s_axi_bvalid  <= 1'b1;
            end else if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    assign s_axi_arready = !s_axi_rvalid;
    wire ar_fire = s_axi_arvalid && s_axi_arready;
    assign rd_en_o   = ar_fire;
    assign rd_addr_o = s_axi_araddr[7:0];

    always @(posedge aclk) begin
        if (!aresetn) begin
            s_axi_rvalid  <= 1'b0;
            s_axi_rdata   <= 32'h0;
        end else begin
            if (ar_fire) begin
                s_axi_rvalid  <= 1'b1;
                s_axi_rdata   <= rd_data_i;
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
        end
    end
endmodule
