`timescale 1ns / 1ps
// task_timer : periodic task release and deadline unit (AXI4-Lite slave)
//
// Why in hardware: on microBee one instruction takes about 2 clocks. A software
// tickless timer ISR needed about 117 clocks per release, while releases of the
// four tasks come every 100 clocks on average at 20 MHz. The CPU never left the
// ISR. This unit does the same job without CPU time:
//   * NT channels, each with PERIOD and DEADLINE in clocks. After START every
//     channel releases at time 0 and then every PERIOD (exact, no jitter).
//   * NEXT (read) returns the highest priority ready task (channel 0 first) and
//     marks it running. The next NEXT read means the running task has finished
//     (the dispatcher is non preemptive), so no extra bus write is needed.
//     Channels in EXPLICIT mask (the sliced UART task) finish only by DONE.
//   * A job that is not finished at release + DEADLINE is a deadline miss.
//     It is flagged at that moment (not when the job ends), so the software
//     can react even if the job never ends. A release while the previous job
//     of the same task is still open is an overrun.
//   * irq_o is high while MISS or OVR has unread bits of an armed task (to the
//     PLIC). Reading MISS disarms the interrupt, so a miss storm costs at most
//     one ISR until the software re-arms it with IRQ_EN (the UART task does it
//     every 100 us). Without this, each ISR made the next job late and the CPU
//     ended up in the ISR all the time (livelock, seen in simulation).
//     Counting goes on in MISSCNT. miss_o pulses for the hardware safety path.
//
// Register map:
//   0x00 ID       R  0x54544D52 "TTMR"
//   0x04 CTRL     W  bit0 start (time 0, every channel released)
//   0x08 NOW      R  clocks since start
//   0x0C NEXT     R  entry address of the highest priority ready task (VEC_i),
//                    0 if none. The read takes the task (hardware vectored
//                    dispatch: the software only does lw + bgez + jr)
//   0x1C CUR      R  {valid, 5'd0, task[1:0], 4'd0, rel[19:0]} of that task
//            IRQ_EN W  interrupt enable mask (bit i for task i)
//   0x10 DONE     W  task id, ends an EXPLICIT task
//   0x14 MISS     R  deadline miss bits since last read (read clears)
//   0x18 OVR      R  overrun bits since last read (read clears)
//   0x20+4i PERIOD_i  RW clocks
//   0x30+4i DEADL_i   RW clocks
//   0x40+4i MAXR_i    R  longest response time (clocks)
//   0x50+4i MISSCNT_i R
//   0x60+4i LASTR_i   R  last response time
//   0x70+4i JOBS_i    R  finished jobs
//   0x80+4i VEC_i     RW entry address of task i
//   0x90 SLACK    R  clocks to the next release of tasks 0..2 (registered)
//   0x94 TAKE0    R  the tick ISR takes task 0 (returns its release time)
//   0x98 MISSPK   R  low 8 bits of the four MISSCNT in one word (task 3..0):
//                    one bus read gives the new misses of every task
//
// Option (PREEMPT = 4'b0001, EXPLICIT = 4'b1001): task 0 is released by
// tick_irq_o (to the PLIC) instead of NEXT. The ISR reads TAKE0, runs the job
// and writes DONE = 0, so SAFETY preempts every other task. Tried and not
// used: the ISR path costs about 65 clocks against 40 for the dispatched job
// (+12 % CPU) and the SENSOR task then missed its deadline.
// obs_o = {16'd0, started, 3'd0, ready[3:0], 4'd0, active[3:0]} for the testbench
module task_timer #(
    parameter [3:0] EXPLICIT = 4'b1000,   // ended by DONE (UART)
    parameter [3:0] PREEMPT  = 4'b0000,   // released by interrupt, not by NEXT
    parameter [3:0] IRQ_EN0  = 4'b0000,   // miss interrupt off: SAFETY misses go to
                                          // safety_ctrl, the others are polled
    parameter [31:0] P0 = 200,  P1 = 300,  P2 = 600,  P3 = 2000,
    parameter [31:0] D0 = 160,  D1 = 240,  D2 = 400,  D3 = 1600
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
    output wire        irq_o,
    output wire        tick_irq_o,        // a PREEMPT task is ready (level)
    output reg  [3:0]  miss_o,
    output wire [31:0] obs_o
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
    localparam NT = 4;
    reg         started;
    reg  [31:0] now;
    reg  [31:0] period [0:NT-1];
    reg  [31:0] deadl  [0:NT-1];
    reg  [31:0] next_r [0:NT-1];
    reg  [31:0] rel    [0:NT-1];   // release of the newest job
    reg  [31:0] dl_abs [0:NT-1];
    reg  [31:0] maxr   [0:NT-1];
    reg  [31:0] lastr  [0:NT-1];
    reg  [31:0] misscnt[0:NT-1];
    reg  [31:0] jobs   [0:NT-1];
    reg  [31:0] vec    [0:NT-1];
    reg  [NT-1:0] ready, active, open_q, missed_q, miss_f, ovr_f, irq_en;
    reg  [1:0]  cur;              // last task handed out by NEXT
    reg         cur_v;

    assign irq_o = |((miss_f | ovr_f) & irq_en);

    // time to the next release of the three periodic control tasks
    wire [31:0] sl0 = next_r[0] - now;
    wire [31:0] sl1 = next_r[1] - now;
    wire [31:0] sl2 = next_r[2] - now;
    wire [31:0] sl01 = (sl0 < sl1) ? sl0 : sl1;
    wire [31:0] slmin = (sl01 < sl2) ? sl01 : sl2;
    reg  [31:0] slack_q;
    always @(posedge clk) slack_q <= (rstn && started) ? slmin : 32'd0;
    assign obs_o = {16'd0, started, 3'd0, ready, 4'd0, active};

    // highest priority ready task among the non preemptive ones
    wire [NT-1:0] ready_np = ready & ~PREEMPT;
    assign tick_irq_o = |(ready & PREEMPT);
    reg [1:0] pick;
    reg       pick_v;
    always @(*) begin
        pick_v = |ready_np;
        casez (ready_np)
            4'b???1: pick = 2'd0;
            4'b??10: pick = 2'd1;
            4'b?100: pick = 2'd2;
            default: pick = 2'd3;
        endcase
    end

    wire take   = rd_en && rd_addr == 8'h0C;
    wire take0  = rd_en && rd_addr == 8'h94;                  // ISR takes task 0
    wire impl_end = take && cur_v && !EXPLICIT[cur];          // implicit finish
    wire expl_end = wr_en && wr_addr == 8'h10;
    wire [1:0] end_id = expl_end ? wr_data[1:0] : cur;
    wire job_end = impl_end || (expl_end && active[wr_data[1:0]]);

    integer i;
    always @(posedge clk) begin
        if (!rstn) begin
            started <= 1'b0; now <= 32'd0; cur <= 2'd0; cur_v <= 1'b0;
            ready <= 0; active <= 0; open_q <= 0; missed_q <= 0; miss_f <= 0; ovr_f <= 0;
            irq_en <= IRQ_EN0; miss_o <= 4'b0000;
            period[0] <= P0; period[1] <= P1; period[2] <= P2; period[3] <= P3;
            deadl[0]  <= D0; deadl[1]  <= D1; deadl[2]  <= D2; deadl[3]  <= D3;
            for (i = 0; i < NT; i = i + 1) begin
                next_r[i] <= 32'd0; rel[i] <= 32'd0; dl_abs[i] <= 32'd0;
                maxr[i] <= 32'd0; lastr[i] <= 32'd0; misscnt[i] <= 32'd0; jobs[i] <= 32'd0;
                vec[i] <= 32'd0;
            end
        end else begin
            if (wr_en && wr_addr[7:4] == 4'h2) period[wr_addr[3:2]] <= wr_data;
            if (wr_en && wr_addr[7:4] == 4'h3) deadl[wr_addr[3:2]]  <= wr_data;
            if (wr_en && wr_addr[7:4] == 4'h8) vec[wr_addr[3:2]]    <= wr_data;
            if (wr_en && wr_addr == 8'h04 && wr_data[0]) started <= 1'b1;
            if (started) now <= now + 32'd1;
            miss_o <= 4'b0000;
            if (wr_en && wr_addr == 8'h1C) irq_en <= wr_data[3:0];

            // job end (implicit or explicit) : response time statistics
            if (job_end) begin
                active[end_id] <= 1'b0;
                open_q[end_id] <= 1'b0;
                lastr[end_id]  <= now - rel[end_id];
                jobs[end_id]   <= jobs[end_id] + 32'd1;
                if (now - rel[end_id] > maxr[end_id]) maxr[end_id] <= now - rel[end_id];
            end
            if (take) cur_v <= 1'b0;
            if (take0 && ready[0]) begin
                ready[0]  <= 1'b0;
                active[0] <= 1'b1;
            end
            // NEXT read hands out the highest priority ready task
            if (take && pick_v) begin
                ready[pick]  <= 1'b0;
                active[pick] <= 1'b1;
                cur   <= pick;
                cur_v <= 1'b1;
            end

            for (i = 0; i < NT; i = i + 1) begin
                // release
                if (started && now == next_r[i]) begin
                    if (open_q[i] && !(job_end && end_id == i)) ovr_f[i] <= 1'b1;
                    ready[i]  <= 1'b1;
                    open_q[i] <= 1'b1;
                    missed_q[i] <= 1'b0;
                    rel[i]    <= now;
                    dl_abs[i] <= now + deadl[i];
                    next_r[i] <= now + period[i];
                end
                // deadline passed and the job is still open
                if (started && open_q[i] && !missed_q[i] && now == dl_abs[i] &&
                    !(job_end && end_id == i)) begin
                    missed_q[i]  <= 1'b1;
                    miss_f[i]    <= 1'b1;
                    miss_o[i]    <= 1'b1;
                    misscnt[i]   <= misscnt[i] + 32'd1;
                end
            end
            if (rd_en && rd_addr == 8'h14) begin miss_f <= 0; irq_en <= 4'b0000; end
            if (rd_en && rd_addr == 8'h18) ovr_f <= 0;
        end
    end

    always @(*) begin
        rd_data = 32'h0;
        case (rd_addr[7:4])
            4'h0: case (rd_addr[3:0])
                      4'h0: rd_data = 32'h54544D52;
                      4'h8: rd_data = now;
                      4'hC: rd_data = pick_v ? vec[pick] : 32'd0;
                      default: rd_data = 32'h0;
                  endcase
            4'h1: case (rd_addr[3:0])
                      4'h4: rd_data = {28'd0, miss_f};
                      4'h8: rd_data = {28'd0, ovr_f};
                      4'hC: rd_data = {pick_v, 5'd0, pick, 4'd0, rel[pick][19:0]};
                      default: rd_data = 32'h0;
                  endcase
            4'h2: rd_data = period[rd_addr[3:2]];
            4'h3: rd_data = deadl[rd_addr[3:2]];
            4'h4: rd_data = maxr[rd_addr[3:2]];
            4'h5: rd_data = misscnt[rd_addr[3:2]];
            4'h6: rd_data = lastr[rd_addr[3:2]];
            4'h7: rd_data = jobs[rd_addr[3:2]];
            4'h8: rd_data = vec[rd_addr[3:2]];
            4'h9: case (rd_addr[3:0])
                      4'h0: rd_data = slack_q;
                      4'h4: rd_data = rel[0];
                      4'h8: rd_data = {misscnt[3][7:0], misscnt[2][7:0],
                                       misscnt[1][7:0], misscnt[0][7:0]};
                      default: rd_data = 32'h0;
                  endcase
            default: rd_data = 32'h0;
        endcase
    end

    // synthesis translate_off
    always @(posedge clk) begin
        if (rstn && started) begin
            for (i = 0; i < NT; i = i + 1)
                if (open_q[i] && !missed_q[i] && now == dl_abs[i] && !(job_end && end_id == i))
                    $display("TTMR t=%0d deadline miss task %0d (released %0d)", now, i, rel[i]);
            if (job_end)
                $display("JOBHW %0d %0d %0d", end_id, rel[end_id], now - rel[end_id]);
        end
    end
    // synthesis translate_on
endmodule
