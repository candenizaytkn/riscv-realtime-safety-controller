`timescale 1ns / 1ps
// safety_ctrl : hardware safe state controller (AXI4-Lite slave)
// Collects every reason to enter the safe state and drives safe_o in hardware,
// without waiting for software:
//   bit0 emergency input (asynchronous, 2 FF synchronizer)
//   bit1 watchdog expired (cannot be cleared)
//   bit2 hardware over temperature from the sensor block
//   bit3 software request (SW_SAFE register)
//   bit4 deadline miss of the SAFETY task (pulse from task_timer)
// safe_o forces the fan to 100 % and sheds the heat load.
// irq_o tells the CPU that a new cause arrived, it stays high until ACK.
// The module measures both reaction times in clocks:
//   LAT_HW : emergency pin edge -> safe_o (hardware path)
//   LAT_SW : last new cause -> software ACK (interrupt path)
//
// Register map:
//   0x00 ID      R  0x53414645 "SAFE"
//   0x04 CAUSE   R  latched causes {dl, sw, hot, wd, emg}
//   0x08 CLEAR   W  bit i clears cause i if its source is inactive (wd never)
//   0x0C SW_SAFE W  bit0 = 1 sets the software cause
//   0x10 ACK     W  any write, clears irq_o and stores LAT_SW
//   0x14 RAW     R  current source levels {sw req, hot, wd, emg}
//   0x18 LAT_HW  R  clocks, last emergency
//   0x1C LAT_SW  R  clocks, last acknowledged event
//   0x20 EVENTS  R  number of new causes since reset
module safety_ctrl (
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
    input  wire        emergency_i,
    input  wire        wd_i,
    input  wire        hot_i,
    input  wire        dlmiss_i,
    output wire        safe_o,
    output wire        irq_o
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
    reg  [1:0]  emg_sync;
    reg  [4:0]  cause_q;
    reg         pend_q;
    reg  [31:0] now_q, t_evt_q, t_emg_q, lat_hw_q, lat_sw_q, events_q;
    reg         emg_raw_d;

    wire emg      = emg_sync[1];
    wire sw_set   = wr_en && wr_addr == 8'h0C && wr_data[0];
    wire [4:0] src = {dlmiss_i, sw_set, hot_i, wd_i, emg};
    wire [4:0] clr = (wr_en && wr_addr == 8'h08) ? (wr_data[4:0] & ~{2'b00, hot_i, 1'b1, emg}) : 5'd0;
    wire [4:0] newc = src & ~cause_q;

    assign safe_o = |cause_q;
    assign irq_o  = pend_q;

    always @(posedge clk) begin
        if (!rstn) begin
            emg_sync <= 2'b00; cause_q <= 5'd0; pend_q <= 1'b0;
            now_q <= 32'd0; t_evt_q <= 32'd0; t_emg_q <= 32'd0;
            lat_hw_q <= 32'd0; lat_sw_q <= 32'd0; events_q <= 32'd0; emg_raw_d <= 1'b0;
        end else begin
            now_q     <= now_q + 32'd1;
            emg_sync  <= {emg_sync[0], emergency_i};
            emg_raw_d <= emergency_i;
            if (emergency_i && !emg_raw_d) t_emg_q <= now_q;      // pin edge time
            cause_q <= (cause_q & ~clr) | src;
            if (|newc) begin
                pend_q   <= 1'b1;
                t_evt_q  <= now_q;
                events_q <= events_q + 32'd1;
                if (newc[0]) lat_hw_q <= now_q + 32'd1 - t_emg_q; // safe_o rises next clock
            end
            if (wr_en && wr_addr == 8'h10) begin
                pend_q   <= 1'b0;
                lat_sw_q <= now_q - t_evt_q;
            end
        end
    end

    always @(*) begin
        case (rd_addr)
            8'h00:   rd_data = 32'h53414645;
            8'h04:   rd_data = {27'd0, cause_q};
            8'h14:   rd_data = {28'd0, 1'b0, hot_i, wd_i, emg};
            8'h18:   rd_data = lat_hw_q;
            8'h1C:   rd_data = lat_sw_q;
            8'h20:   rd_data = events_q;
            default: rd_data = 32'h0;
        endcase
    end

    // synthesis translate_off
    always @(posedge clk) begin
        if (rstn && |newc)
            $display("SAFE t=%0d new cause=%b (bit0 emg, bit1 wd, bit2 hot, bit3 sw, bit4 dl)", now_q, newc);
        if (rstn && newc[0])
            $display("SAFE t=%0d emergency pin -> safe_o hw_lat=%0d clk", now_q, now_q + 1 - t_emg_q);
        if (rstn && wr_en && wr_addr == 8'h10)
            $display("SAFE t=%0d software ack, sw_lat=%0d clk", now_q, now_q - t_evt_q);
        if (rstn && wr_en && wr_addr == 8'h08)
            $display("SAFE t=%0d clear request %b -> cause %b", now_q, wr_data[4:0], (cause_q & ~clr) | src);
    end
    // synthesis translate_on
endmodule
