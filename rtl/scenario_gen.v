`timescale 1ns / 1ps
// scenario_gen : test source of Homework 4 (AXI4-Lite slave)
// Plays the steps of scenario_rom4 on a 1 us time base after the CPU writes
// START. A step waits delay_us, then executes one command:
//   0 PHASE  arg = phase number (shown on scen_o[19:16])
//   1 LOAD   arg = heat input of the plant
//   2 EMG    arg = emergency pulse width in us
//   3 PFAULT arg = plant faults {fail, spike, stuck, fan stall}
//   4 SWFAULT arg = software fault injection bits (to uBee gpio_in)
//  15 END    scen_o[31] goes high
// scen_o = {done, 11'd0, phase[3:0], 8'd0, swfault[7:0]} drives uBee gpio_in_i
// and is also visible to the testbench.
//
// Register map:
//   0x00 ID     R  0x5343454E "SCEN"
//   0x04 CTRL   W  bit0 start
//   0x08 STATUS R  {running, done, 22'd0, phase}
//   0x0C NOW_US R  microseconds since start
//   0x10 LOG    W  simulation only, printed as SWLOG
module scenario_gen #(
    parameter integer UPD_DIV = 20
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
    output reg  [7:0]  load_o,
    output reg  [3:0]  pfault_o,
    output reg         emergency_o,
    output wire [31:0] scen_o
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
    reg  [7:0]  pc;
    reg         run_q, done_q, loaded_q;
    reg  [7:0]  div_cnt;
    reg  [31:0] now_us;
    reg  [15:0] wait_us, emg_us;
    reg  [3:0]  phase_q;
    reg  [7:0]  swf_q;
    wire [15:0] st_delay;
    wire [3:0]  st_cmd;
    wire [11:0] st_arg;

    scenario_rom4 rom (.addr_i(pc), .delay_o(st_delay), .cmd_o(st_cmd), .arg_o(st_arg));

    assign scen_o = {done_q, 11'd0, phase_q, 8'd0, swf_q};
    wire tick = (div_cnt == UPD_DIV - 1);

    always @(posedge clk) begin
        if (!rstn) begin
            pc <= 8'd0; run_q <= 1'b0; done_q <= 1'b0; loaded_q <= 1'b0;
            div_cnt <= 8'd0; now_us <= 32'd0; wait_us <= 16'd0; emg_us <= 16'd0;
            phase_q <= 4'd0; swf_q <= 8'd0;
            load_o <= 8'd0; pfault_o <= 4'd0; emergency_o <= 1'b0;
        end else begin
            if (wr_en && wr_addr == 8'h04 && wr_data[0]) run_q <= 1'b1;
            if (run_q) begin
                div_cnt <= tick ? 8'd0 : div_cnt + 8'd1;
                if (tick) begin
                    now_us <= now_us + 32'd1;
                    if (emg_us != 16'd0) emg_us <= emg_us - 16'd1;
                    else emergency_o <= 1'b0;
                end
                if (!loaded_q && !done_q) begin
                    wait_us  <= st_delay;
                    loaded_q <= 1'b1;
                end else if (loaded_q && tick) begin
                    if (wait_us != 16'd0) begin
                        wait_us <= wait_us - 16'd1;
                    end else begin
                        loaded_q <= 1'b0;
                        pc <= pc + 8'd1;
                        case (st_cmd)
                            4'd0: phase_q  <= st_arg[3:0];
                            4'd1: load_o   <= st_arg[7:0];
                            4'd2: begin emergency_o <= 1'b1; emg_us <= st_arg[11:0]; end
                            4'd3: pfault_o <= st_arg[3:0];
                            4'd4: swf_q    <= st_arg[7:0];
                            4'd15: begin done_q <= 1'b1; loaded_q <= 1'b1; pc <= pc; end
                            default: ;
                        endcase
                    end
                end
            end
        end
    end

    always @(*) begin
        case (rd_addr)
            8'h00:   rd_data = 32'h5343454E;
            8'h08:   rd_data = {run_q, done_q, 26'd0, phase_q};
            8'h0C:   rd_data = now_us;
            default: rd_data = 32'h0;
        endcase
    end

    // synthesis translate_off
    always @(posedge clk) begin
        if (rstn && run_q && loaded_q && tick && wait_us == 16'd0 && !done_q)
            $display("SCEN us=%0d cmd=%0d arg=%0d", now_us, st_cmd, st_arg);
        if (rstn && wr_en && wr_addr == 8'h10)
            $display("SWLOG %08h", wr_data);
    end
    // synthesis translate_on
endmodule
