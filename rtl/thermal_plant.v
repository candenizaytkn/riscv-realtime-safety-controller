`timescale 1ns / 1ps
// thermal_plant : temperature model of the cooled unit, temperature sensor and
//                 fan (AXI4-Lite slave). Simulation stand-in for the real plant.
//
// Fan     : first order inertia driven by the PWM pin. Each clock
//           speed += (pwm ? 65535 : 0) - speed) >> FAN_SH. FAN_SH = 10 gives a
//           time constant of 1024 clocks (51 us at 20 MHz). A stalled fan spins down.
// Thermal : updated every UPD_DIV clocks (1 us at 20 MHz).
//           T += (P - G(speed) * (T - T_amb)) / C
//           G = 1.0 + 2.3 * speed (non linear in duty because of the fan inertia
//           and the T - T_amb product). C = 1024 us.
//           Time constant 1024 us with the fan off, about 310 us at full speed.
//           Steady state: T = T_amb + P / G.
// Sensor  : sampled every update. Faults: stuck (sample frozen), spike (+40 C),
//           fail (valid bit 0). hot_o is the independent hardware limit (90 C).
// Safe    : safe_i halves the heat input (load shedding).
//
// Register map:
//   0x00 ID      R  0x5448524D "THRM"
//   0x04 TEMP    R  {invalid, stale, 6'd0, seq[7:0], T[15:0]}  T in Q8.8 degC
//                   stale = no new sample since the previous TEMP read (sensor
//                   stuck). Both flags 0 means a good sample, one test in software.
//   0x08 FAN     R  fan speed 0..1023 (tachometer)
//   0x0C STATUS  R  {27'd0, fail, spike, stuck, stall, hot}
//   0x10 TRUE_T  R  true temperature Q8.8 (for the report only)
//   0x14 LOAD    R  effective heat input
module thermal_plant #(
    parameter integer UPD_DIV  = 20,     // clocks per model update (1 us at 20 MHz)
    parameter integer FAN_SH   = 10,
    parameter integer T_AMB    = 25,     // degC
    parameter integer HW_LIMIT = 90,     // degC, hardware over temperature
    parameter integer LOG_US   = 10      // simulation trace period in us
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
    input  wire        pwm_i,            // from fan_pwm
    input  wire        safe_i,           // from safety_ctrl (load shedding)
    input  wire [7:0]  load_i,           // heat input, from scenario_gen
    input  wire [3:0]  fault_i,          // {fail, spike, stuck, fan stall}
    output reg         hot_o             // to safety_ctrl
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
    localparam integer TA_ACC = T_AMB << 18;   // T_acc unit is 2^-18 degC

    reg  signed [31:0] t_acc;
    reg         [15:0] speed;
    reg         [15:0] t_sample;
    reg         [7:0]  seq;
    reg                fresh;
    reg         [7:0]  div_cnt;
    reg         [31:0] us_cnt;

    wire stall = fault_i[0];
    wire stuck = fault_i[1];
    wire spike = fault_i[2];
    wire fail  = fault_i[3];

    // fan inertia
    wire signed [17:0] fan_target = (pwm_i && !stall) ? 18'sd65535 : 18'sd0;
    wire signed [17:0] fan_diff   = fan_target - $signed({2'b00, speed});

    // thermal step
    wire [7:0]         load_eff = safe_i ? {1'b0, load_i[7:1]} : load_i;
    wire signed [31:0] p_q      = $signed({16'd0, load_eff, 8'd0});
    wire        [31:0] g_mul    = 32'd589 * speed;
    wire signed [31:0] g_q      = 32'sd256 + $signed({16'd0, g_mul[31:16]});
    wire signed [31:0] diff_q   = (t_acc - TA_ACC) >>> 10;          // Q8.8
    wire signed [31:0] term_q   = (g_q * diff_q) >>> 8;              // Q8.8
    wire signed [31:0] t_q88    = t_acc >>> 10;
    wire signed [17:0] sp_next  = $signed({2'b00, speed}) + (fan_diff >>> FAN_SH);
    wire signed [31:0] t_spike  = t_q88 + (40 << 8);

    always @(posedge clk) begin
        if (!rstn) begin
            t_acc    <= TA_ACC;
            speed    <= 16'd0;
            t_sample <= T_AMB << 8;
            seq      <= 8'd0;
            fresh    <= 1'b0;
            div_cnt  <= 8'd0;
            us_cnt   <= 32'd0;
            hot_o    <= 1'b0;
        end else begin
            speed <= sp_next[15:0];
            hot_o <= (t_q88 >= (HW_LIMIT << 8));
            if (div_cnt == UPD_DIV - 1) begin
                div_cnt <= 8'd0;
                us_cnt  <= us_cnt + 32'd1;
                t_acc   <= t_acc + (p_q - term_q);
                if (!stuck) begin
                    t_sample <= spike ? t_spike[15:0] : t_q88[15:0];
                    seq      <= seq + 8'd1;
                    fresh    <= 1'b1;
                end
            end else begin
                div_cnt <= div_cnt + 8'd1;
            end
            if (rd_en && rd_addr == 8'h04 && !(div_cnt == UPD_DIV - 1 && !stuck))
                fresh <= 1'b0;
        end
    end

    always @(*) begin
        case (rd_addr)
            8'h00:   rd_data = 32'h5448524D;
            8'h04:   rd_data = {fail, !fresh, 6'd0, seq, t_sample};
            8'h08:   rd_data = {22'd0, speed[15:6]};
            8'h0C:   rd_data = {27'd0, fail, spike, stuck, stall, hot_o};
            8'h10:   rd_data = t_q88;
            8'h14:   rd_data = {24'd0, load_eff};
            default: rd_data = 32'h0;
        endcase
    end

    // synthesis translate_off
    reg signed [63:0] t64;
    integer t100;
    always @(posedge clk) begin
        if (rstn && div_cnt == UPD_DIV - 1 && (us_cnt % LOG_US) == 0) begin
            t64  = t_acc;
            t100 = (t64 * 100) >>> 18;
            $display("PLANT us=%0d T=%0d.%02d fan=%0d load=%0d safe=%0d fault=%01h",
                     us_cnt, t100 / 100, t100 % 100, speed[15:6], load_eff, safe_i, fault_i);
        end
    end
    // synthesis translate_on
endmodule
