`timescale 1ns / 1ps
// uart_tx_pl : transmit-only UART with a 32-entry FIFO (AXI4-Lite slave)
// Used for the reports in place of the native uBee UART. In uBee_uart a push
// and a pop in the same clock both assign tx_count_q and the decrement of the
// pop is lost, so old bytes are sent again (found in simulation). Here push
// and pop are counted in one place, so both can happen in the same clock.
// Frame: 1 start bit, 8 data bits (LSB first), 1 stop bit.
//
// Register map:
//   0x00 ID      R  0x55545850 "UTXP"
//   0x04 DATA    W  push one byte (ignored and counted as lost when full)
//   0x08 STATUS  R  {lost[7:0], 2'd0, level[5:0], 13'd0, busy, full, empty}
//   0x0C BAUDDIV RW clocks per bit (minimum 2), default BAUDDIV
//   0x10 DATA4   W  push 4 bytes, byte 0 first (needs 4 free places). One bus
//                   write for 4 characters: the CPU time of a report drops.
module uart_tx_pl #(
    parameter integer BAUDDIV = 10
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
    output reg         tx_o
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
    reg [7:0]  fifo [0:31];
    reg [4:0]  head, tail;
    reg [5:0]  level;
    reg [15:0] div_q, bcnt;
    reg [3:0]  bit_idx;
    reg [9:0]  shreg;
    reg        busy;
    reg [7:0]  lost;

    wire full  = (level == 6'd32);
    wire empty = (level == 6'd0);
    wire push  = wr_en && wr_addr == 8'h04 && !full;
    wire push4 = wr_en && wr_addr == 8'h10 && level <= 6'd28;
    wire [5:0] n_in = push4 ? 6'd4 : (push ? 6'd1 : 6'd0);
    wire pop   = !busy && !empty;

    always @(posedge clk) begin
        if (!rstn) begin
            head <= 0; tail <= 0; level <= 0;
            div_q <= BAUDDIV; bcnt <= 0; bit_idx <= 0;
            shreg <= 10'h3FF; busy <= 1'b0; tx_o <= 1'b1; lost <= 0;
        end else begin
            if (push) begin
                fifo[head] <= wr_data[7:0];
                head <= head + 5'd1;
            end
            if (push4) begin
                fifo[head]        <= wr_data[7:0];
                fifo[head + 5'd1] <= wr_data[15:8];
                fifo[head + 5'd2] <= wr_data[23:16];
                fifo[head + 5'd3] <= wr_data[31:24];
                head <= head + 5'd4;
            end
            if (((wr_en && wr_addr == 8'h04 && full) || (wr_en && wr_addr == 8'h10 && !push4))
                && lost != 8'hFF)
                lost <= lost + 8'd1;
            if (wr_en && wr_addr == 8'h0C)
                div_q <= (wr_data[15:0] < 16'd2) ? 16'd2 : wr_data[15:0];
            // one counter update for push and pop together
            level <= level + n_in - {5'd0, pop};

            if (pop) begin
                shreg   <= {1'b1, fifo[tail], 1'b0};
                tail    <= tail + 5'd1;
                busy    <= 1'b1;
                bit_idx <= 4'd0;
                bcnt    <= 16'd0;
                tx_o    <= 1'b0;                 // start bit
            end else if (busy) begin
                if (bcnt == div_q - 16'd1) begin
                    bcnt <= 16'd0;
                    if (bit_idx == 4'd9) begin
                        busy <= 1'b0;
                        tx_o <= 1'b1;
                    end else begin
                        bit_idx <= bit_idx + 4'd1;
                        shreg   <= {1'b1, shreg[9:1]};
                        tx_o    <= shreg[1];
                    end
                end else begin
                    bcnt <= bcnt + 16'd1;
                end
            end
        end
    end

    always @(*) begin
        case (rd_addr)
            8'h00:   rd_data = 32'h55545850;
            8'h08:   rd_data = {lost, 2'd0, level, 13'd0, busy, full, empty};
            8'h0C:   rd_data = {16'd0, div_q};
            default: rd_data = 32'h0;
        endcase
    end
endmodule
