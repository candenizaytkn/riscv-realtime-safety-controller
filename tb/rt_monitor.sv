// rt_monitor.sv : independent timing observer (simulation only)
// Watches the task_timer observation bus and measures, for every job:
//   release r  : computed from the schedule (time zero = start, r = t0 + k P)
//   start      : rising edge of the task's ACTIVE bit (taken by the dispatcher)
//   finish     : falling edge of ACTIVE (job closed)
//   response R = finish - r, start latency L = start - r, jitter = max L - min L
//   dropped    : releases that never got their own job (overrun)
// It does not trust the software's own measurements, so it can verify them.
// Results are printed per scenario phase (scen_o[19:16]) and in total.
`timescale 1ns/1ps
module rt_monitor #(
  parameter int NT = 4,
  parameter int P [4] = '{200, 300, 600, 2000},     // clocks at 20 MHz
  parameter int D [4] = '{160, 240, 400, 1600},
  parameter int SYNC_OFS = 0,                       // releases at t0 + k P
  parameter bit VERBOSE = 1
) (
  input logic        clk,
  input logic [31:0] obs,     // task_timer: {started[15], ready[11:8], active[3:0]}
  input logic [31:0] gpio,    // software markers: ISR bits 4..5, mode 16..17
  input logic [31:0] scen
);
  localparam string NAME [4] = '{"SAFETY", "SENSOR", "FAN   ", "UART  "};
  longint cyc = 0, t0 = -1;
  logic [31:0] g_d = 0, s_d = 0, o_d = 0;
  bit   in_job [NT];
  longint rel_cur [NT], last_k [NT], start_cur [NT];
  // per phase statistics
  int  jobs [NT], miss [NT], drops [NT];
  longint maxr [NT], sumr [NT], minl [NT], maxl [NT];
  longint busy, span;
  // totals
  int  t_jobs [NT], t_miss [NT], t_drops [NT];
  longint t_maxr [NT], t_minl [NT], t_maxl [NT];
  longint t_busy, t_span;
  int phase = 0;

  task automatic clear_phase();
    for (int i = 0; i < NT; i++) begin
      jobs[i] = 0; miss[i] = 0; drops[i] = 0; maxr[i] = 0; sumr[i] = 0;
      minl[i] = 64'h7FFFFFFF; maxl[i] = 0;
    end
    busy = 0; span = 0;
  endtask

  task automatic report(input string title, input bit total);
    $display("RTM ==== %s ====", title);
    $display("RTM gorev   is   miss  drop  R_ort  R_max  D    L_min  L_max  jitter (clk, 20 MHz)");
    for (int i = 0; i < NT; i++) begin
      int j  = total ? t_jobs[i]  : jobs[i];
      int m  = total ? t_miss[i]  : miss[i];
      int dr = total ? t_drops[i] : drops[i];
      longint mx = total ? t_maxr[i] : maxr[i];
      longint lmin = total ? t_minl[i] : minl[i];
      longint lmax = total ? t_maxl[i] : maxl[i];
      longint avg = (!total && j > 0) ? sumr[i] / j : -1;
      if (j == 0) lmin = 0;
      $display("RTM %s %4d  %4d  %4d  %5d  %5d  %4d %5d  %5d  %5d",
               NAME[i], j, m, dr, avg, mx, D[i], lmin, lmax, lmax - lmin);
    end
    if (total) $display("RTM CPU kullanimi %0d / %0d clk = %0d %%", t_busy, t_span, (t_busy * 100) / (t_span ? t_span : 1));
    else       $display("RTM CPU kullanimi %0d / %0d clk = %0d %%", busy, span, (busy * 100) / (span ? span : 1));
  endtask

  initial begin
    clear_phase();
    for (int i = 0; i < NT; i++) begin
      in_job[i] = 0; last_k[i] = -1;
      t_jobs[i] = 0; t_miss[i] = 0; t_drops[i] = 0; t_maxr[i] = 0; t_minl[i] = 64'h7FFFFFFF; t_maxl[i] = 0;
    end
    t_busy = 0; t_span = 0;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    g_d <= gpio;
    s_d <= scen;
    o_d <= obs;
    if (obs[15] && !o_d[15]) begin
      t0 = cyc + SYNC_OFS;
      $display("RTM t=%0d schedule time zero", t0);
    end
    if (t0 >= 0) begin
      span++; t_span++;
      if (obs[3:0] != 0 || gpio[5:4] != 0) begin busy++; t_busy++; end
      for (int i = 0; i < NT; i++) begin
        // start of a job
        if (obs[i] && !o_d[i] && !in_job[i]) begin
          longint k = (cyc - t0) / P[i];
          longint r = t0 + k * P[i];
          longint l = cyc - r;
          if (last_k[i] >= 0 && k > last_k[i] + 1) begin
            drops[i] += int'(k - last_k[i] - 1); t_drops[i] += int'(k - last_k[i] - 1);
          end
          last_k[i] = k; rel_cur[i] = r; in_job[i] = 1; start_cur[i] = cyc;
          if (l < minl[i]) minl[i] = l;
          if (l > maxl[i]) maxl[i] = l;
          if (l < t_minl[i]) t_minl[i] = l;
          if (l > t_maxl[i]) t_maxl[i] = l;
        end
        // end of a job (UART: only if no further slice is pending)
        if (!obs[i] && o_d[i] && in_job[i]) begin
          longint rr = cyc - rel_cur[i];
          in_job[i] = 0;
          jobs[i]++; t_jobs[i]++;
          sumr[i] += rr;
          if (rr > maxr[i]) maxr[i] = rr;
          if (rr > t_maxr[i]) t_maxr[i] = rr;
          if (rr > D[i]) begin
            miss[i]++; t_miss[i]++;
            $display("RTM t=%0d MISS %s R=%0d > D=%0d", cyc, NAME[i], rr, D[i]);
          end
          if (VERBOSE)
            $display("JOB %0d %0d %0d %0d %0d", i, rel_cur[i] - t0, start_cur[i] - t0, cyc - t0, rr);
        end
      end
      if (scen[19:16] != s_d[19:16]) begin
        if (phase != 0) report($sformatf("faz %0d sonu, t=%0d us", phase, (cyc - t0) / 20), 0);
        phase = scen[19:16];
        clear_phase();
        $display("RTM t=%0d faz %0d basladi", cyc - t0, phase);
      end
      if (scen[31] && !s_d[31]) begin
        report($sformatf("faz %0d sonu, t=%0d us", phase, (cyc - t0) / 20), 0);
        report("TOPLAM", 1);
        $display("RTM DONE");
        $finish;
      end
    end
  end
endmodule
