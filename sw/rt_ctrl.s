# rt_ctrl.s  (generated from rt_ctrl.s.in by tools/gen4.py, edit the template)
# EHB326E Homework 4 : real time cooling and safety controller on microBee
#
# Timing budget: 20 MHz and about 2 clocks per instruction, so the CPU runs
# about 10 instructions per microsecond. The SAFETY task period (10 us) is
# 100 instructions for everything. Releases and deadlines are therefore kept
# in the task_timer peripheral and the dispatcher is a single bus read.
#
#   dispatcher  : NEXT (task_timer) gives the highest priority ready task.
#                 Non preemptive fixed priority, rate monotonic order. The next
#                 NEXT read closes the previous job in hardware.
#   tasks       : SAFETY 10 us, SENSOR 15 us, FAN 30 us, UART 100 us (sliced)
#   misses      : SAFETY -> safety_ctrl in hardware (safe state at once),
#                 SENSOR, FAN, UART -> counters polled by the UART task
#   safe ISR    : safety_ctrl reports a new safe state cause -> log, mode S
#   The ISRs run in the shadow register bank, nothing is saved.
#
# Register use in the main program
#   s0 GPIO  s1 TTMR  s2 PL UART  s3 vars  s4 PLANT  s5 PWM
#   s6 WDOG  s7 SAFE  s8 next UART slice (0 = none)  s9 filtered temperature (Q8.8)
#   s10 SAFETY runs, s11 SENSOR runs, tp FAN runs (watchdog alive check in UART)
#   gp  integral of the PI controller
        .equ GPIO,           0x40002000
        .equ TIMER,          0x40003000
        .equ UARTN,          0x40004000
        .equ PLIC,           0x40001000
        .equ PLANT,          0x60000000
        .equ PWM,            0x60010000
        .equ WDOG,           0x60020000
        .equ SAFE,           0x60030000
        .equ SCEN,           0x60040000
        .equ TTMR,           0x60050000
        .equ UTX,            0x60060000
        .equ G_IN,           0x00
        .equ G_SET,          0x08
        .equ G_CLR,          0x0C
        .equ G_OE,           0x14
        .equ T_CTRL,         0x00
        .equ T_PRESCALE,     0x04
        .equ T_COUNT_LO,     0x08
        .equ T_CMP0_LO,      0x10
        .equ T_CMP0_HI,      0x14
        .equ T_STATUS,       0x28
        .equ U_DATA,         0x04
        .equ U_STATUS,       0x08
        .equ U_BAUD,         0x0C
        .equ U_DATA4,        0x10
        .equ PL_TEMP,        0x04
        .equ PL_FAN,         0x08
        .equ PWM_DUTY,       0x04
        .equ WD_CTRL,        0x04
        .equ WD_TO,          0x08
        .equ WD_WIN,         0x0C
        .equ WD_KICK,        0x10
        .equ SF_CAUSE,       0x04
        .equ SF_CLEAR,       0x08
        .equ SF_SWSAFE,      0x0C
        .equ SF_ACK,         0x10
        .equ SC_CTRL,        0x04
        .equ TT_CTRL,        0x04
        .equ TT_NEXT,        0x0C
        .equ TT_DONE,        0x10
        .equ TT_MISS,        0x14
        .equ TT_OVR,         0x18
        .equ TT_IRQEN,       0x1C
        .equ TT_VEC,         0x80
        .equ TT_SLACK,       0x90
        .equ TT_MISSCNT3,    0x5C
        .equ TT_TAKE0,       0x94
        .equ TT_MISSPK,      0x98
        .equ TIMER_PLIC_ID,  2
        .equ SAFE_PLIC_ID,   4
        .equ TT_PLIC_ID,     5
        .equ TICK_PLIC_ID,   6
        .equ T_AMB_Q,        6400
        .equ G_RUN0,         0
        .equ G_ISR_T,        4
        .equ G_ISR_S,        5
        .equ G_MISS,         6
        .equ G_READY0,       8
        .equ G_SYNC,         15
        .equ G_MODE0,        16
        .equ MODE_N,         0
        .equ MODE_H,         1
        .equ MODE_D,         2
        .equ MODE_S,         3
        .equ T_SET_Q,        10240
        .equ T_WARN_Q,       15360
        .equ T_HYST_Q,       14080
        .equ T_CRIT_Q,       20480
        .equ T_REC_Q,        12800
        .equ MAX_STEP_Q,     1536
        .equ SENS_BAD_MAX,   3
        .equ SENS_GOOD_REC,  10
        .equ STALL_CNT,      5
        .equ SAFE_HOLD,      10
        .equ FAN_MISS_MAX,   2
        .equ DUTY_MIN,       20
        .equ DUTY_BASE,      30
        .equ INTEG_MAX,      286720
        .equ INTEG_MIN,      -122880
        .equ WD_TIMEOUT,     4000
        .equ WD_WIN_MIN,     100
        .equ UART_BAUDDIV,   10
        .equ LOG_BUF_OFS,    -64
        .equ MODE4_OFS,      32
        .equ HEX_CHR_OFS,    48
        .equ DECF_OFS,       80
        .equ SW_SENS_OVERRUN, 1
        .equ SW_HANG,        2
        .equ SW_UART_VERBOSE, 4
        .equ V_MISSMASK,     0
        .equ V_MISSPK,       4
        .equ V_MODE,         8
        .equ V_TFILT,        12
        .equ V_ECAUSE,       16
        .equ V_OVRCNT,       20
        .equ V_REL2,         24
        .equ V_REL3,         28
        .equ V_NEXT0,        32
        .equ V_NEXT1,        36
        .equ V_NEXT2,        40
        .equ V_NEXT3,        44
        .equ V_MISS0,        48
        .equ V_MISS1,        52
        .equ V_MISS2,        56
        .equ V_MISS3,        60
        .equ V_OVR0,         64
        .equ V_OVR1,         68
        .equ V_OVR2,         72
        .equ V_OVR3,         76
        .equ V_MAXR0,        80
        .equ V_MAXR1,        84
        .equ V_MAXR2,        88
        .equ V_MAXR3,        92
        .equ V_JOBS0,        96
        .equ V_JOBS1,        100
        .equ V_JOBS2,        104
        .equ V_JOBS3,        108
        .equ V_ALIVE,        112
        .equ V_DUTY,         116
        .equ V_INTEG,        120
        .equ V_LASTSEQ,      124
        .equ V_BADCNT,       128
        .equ V_GOODCNT,      132
        .equ V_STALLCNT,     136
        .equ V_SAFEHOLD,     140
        .equ V_FANMISS,      144
        .equ V_UART_PTR,     148
        .equ V_UART_END,     152
        .equ V_UART_LEN,     156
        .equ V_LOG_HEAD,     160
        .equ V_LOG_TAIL,     164
        .equ V_LOG_DROP,     168
        .equ V_LAST_T,       172

        .text
        .globl _start
_start:
        li      sp, 0x2000FFF0
        li      s0, GPIO
        li      s1, TTMR
        li      s2, UTX
        la      s3, vars
        li      s4, PLANT
        li      s5, PWM
        li      s6, WDOG
        li      s7, SAFE
        li      s8, 0
        li      s9, T_AMB_Q
        li      s10, 0
        li      s11, 0
        li      tp, 0
        li      gp, 0
        la      a6, tx_buf              # fixed for the UART task
        la      a5, decT

        li      t0, -1                  # GPIO: all outputs, cleared
        sw      t0, G_OE(s0)
        sw      t0, G_CLR(s0)
        li      t0, UART_BAUDDIV        # PL UART, 2 Mbaud
        sw      t0, U_BAUD(s2)
        li      t0, DUTY_BASE
        sw      t0, PWM_DUTY(s5)

        # PLIC: safety_ctrl ID 4, priority 7, level. The task_timer miss
        # interrupt (ID 5) stays disabled, the misses are polled (uart_miss).
        li      a0, PLIC
        li      t0, 7
        sw      t0, 0x010(a0)
        li      t0, 0x0C0
        sw      t0, 0x104(a0)
        sw      zero, 0x300(a0)
        li      t0, 0x10
        sw      t0, 0x180(a0)
        la      t0, isr
        csrw    mtvec, t0
        li      t0, 0x800
        csrs    mie, t0

        li      t0, WD_TIMEOUT          # watchdog, enabled for good
        sw      t0, WD_TO(s6)
        li      t0, WD_WIN_MIN
        sw      t0, WD_WIN(s6)
        li      t0, 3
        sw      t0, WD_CTRL(s6)

        la      t0, task_safety         # vector table of the hardware dispatcher
        sw      t0, TT_VEC + 0(s1)
        la      t0, task_sensor
        sw      t0, TT_VEC + 4(s1)
        la      t0, task_fan
        sw      t0, TT_VEC + 8(s1)
        la      t0, task_uart
        sw      t0, TT_VEC + 12(s1)

        li      t0, 1
        li      t1, SCEN
        sw      t0, SC_CTRL(t1)         # scenario start
        sw      t0, TT_CTRL(s1)         # task_timer start: every task released at 0
        csrsi   mstatus, 8

# ---------------------------------------------------------------------------
# dispatcher
# ---------------------------------------------------------------------------
dispatch:
        csrci   mstatus, 8              # no interrupt between the end of a job and
        lw      t0, TT_NEXT(s1)         # NEXT: this read closes the previous job,
        csrsi   mstatus, 8              # an ISR here would count as job time
        bgez    t0, no_task             # entry address of the next task, none is 0
        jr      t0                      # (IMEM is at 0x8000_0000, so negative)
no_task:
        beqz    s8, nt_idle             # idle time continues the UART report
        jr      s8
nt_idle:
        lw      t1, G_IN(s0)            # injected fault: software hang
        andi    t1, t1, SW_HANG
        beqz    t1, dispatch
hang:   j       hang                    # interrupts still run, tasks never do


# ---------------------------------------------------------------------------
# TASK 0 : SAFETY (10 us, deadline 8 us)
#   critical temperature, fan stall (commanded but not turning)
# ---------------------------------------------------------------------------
task_safety:
        addi    s10, s10, 1
        lw      t0, V_MODE(s3)
        li      t1, MODE_S
        beq     t0, t1, dispatch        # already safe, the hardware holds the fan
        li      t1, T_CRIT_Q
        bge     s9, t1, ts_request
        andi    t1, s10, 3              # fan check every 4th run (40 us) only:
        bnez    t1, dispatch            # the tachometer read is a bus access
        lw      t2, V_DUTY(s3)          # stall: speed below half of the speed
        slli    t1, t2, 2               # expected for the duty (tach 0..1023 is
        add     t1, t1, t2              # about 10 x duty, limit 5 x duty)
        lw      t2, PL_FAN(s4)
        bge     t2, t1, ts_ok
        lw      t2, V_STALLCNT(s3)
        addi    t2, t2, 1
        sw      t2, V_STALLCNT(s3)
        li      t1, STALL_CNT
        blt     t2, t1, dispatch        # the FAN task logs "FS" in mode S
ts_request:                             # last action of the job, with the
        csrci   mstatus, 8              # interrupts off: the safe ISR runs
        li      t0, 1                   # after the NEXT read that closes this
        sw      t0, SF_SWSAFE(s7)       # job (dispatch turns them on again)
        j       dispatch
ts_ok:  sw      zero, V_STALLCNT(s3)
        j       dispatch

# ---------------------------------------------------------------------------
# TASK 1 : SENSOR (15 us, deadline 12 us)
#   read, check (valid bit, fresh sample, believable step), filter
# ---------------------------------------------------------------------------
task_sensor:
        addi    s11, s11, 1
        lw      t1, G_IN(s0)
        andi    t1, t1, SW_SENS_OVERRUN
        bnez    t1, tn_ovr
tn_read:
        lw      t0, PL_TEMP(s4)         # {invalid, stale, .., T}
        srli    t1, t0, 30              # both flags in one test
        bnez    t1, tn_flag
        slli    t0, t0, 16
        srli    t0, t0, 16              # T in Q8.8
        sub     t3, t0, s9
        bgez    t3, tn_abs
        neg     t3, t3
tn_abs: li      t4, MAX_STEP_Q
        bgt     t3, t4, tn_step
tn_take:
        slli    t3, s9, 1               # tfilt = (3 tfilt + T) / 4
        add     t3, t3, s9
        add     t3, t3, t0
        srai    s9, t3, 2
        lw      t1, V_BADCNT(s3)
        beqz    t1, dispatch            # fast path ends here
        sw      zero, V_BADCNT(s3)      # a good sample: the FAN task leaves D
        j       dispatch
tn_ovr: lw      t1, V_OVRCNT(s3)        # injected fault: every 4th job overruns
        addi    t1, t1, 1
        sw      t1, V_OVRCNT(s3)
        andi    t1, t1, 3
        bnez    t1, tn_read
tn_spin0:
        li      t1, 160                 # about 480 clocks, more than the period
tn_spin:
        addi    t1, t1, -1
        bnez    t1, tn_spin
        j       tn_read
tn_flag:
        li      a1, '2'                 # 1 = stale (stuck), 2 or 3 = invalid
        li      t2, 1
        beq     t1, t2, tn_bad
        li      a1, '3'
        j       tn_bad
tn_step:
        li      a1, '1'
        lw      t5, V_BADCNT(s3)        # after SENS_BAD_MAX rejections the new
        li      t6, SENS_BAD_MAX        # level is believed (re-synchronisation)
        blt     t5, t6, tn_bad
        mv      s9, t0
        j       tn_take
tn_bad:                                 # the fault path is kept short too: one
        lw      t1, V_BADCNT(s3)        # log entry for the first bad sample, the
        addi    t1, t1, 1               # change to D without an extra entry (the
        sw      t1, V_BADCNT(s3)        # mode letter is in every report)
        li      t2, 1
        bne     t1, t2, tn_bad2
        li      a0, 'S'
        call    log_event               # a1 = reason: 1 step, 2 stale, 3 invalid
        j       dispatch
tn_bad2:
        li      t2, SENS_BAD_MAX
        bne     t1, t2, dispatch
        lw      t1, V_MODE(s3)          # N or H -> D (S is left alone)
        li      t2, MODE_D
        bge     t1, t2, dispatch
        li      a0, MODE_D
        call    set_mode_force
        j       dispatch

# ---------------------------------------------------------------------------
# TASK 2 : FAN (30 us, deadline 20 us)
#   mode machine, PI control, watchdog kick, recovery from SAFE
# ---------------------------------------------------------------------------
task_fan:
        addi    tp, tp, 1               # FAN alive counter for the watchdog
        lw      t0, V_MODE(s3)
        bnez    t0, tf_special          # NORMAL (0) is the fast path
        li      t3, T_WARN_Q
        bge     s9, t3, tf_high
tf_pi:  li      t3, T_SET_Q             # PI: duty = 30 + 5 %/C * e + integral
        sub     t3, s9, t3
        add     gp, gp, t3              # integral in gp, clamped
        li      t5, INTEG_MAX
        ble     gp, t5, tf_i1
        mv      gp, t5
tf_i1:  li      t5, INTEG_MIN
        bge     gp, t5, tf_i2
        mv      gp, t5
tf_i2:  srai    t4, gp, 12
        slli    t5, t3, 2
        add     t5, t5, t3
        srai    t5, t5, 8
        add     t5, t5, t4
        addi    t5, t5, DUTY_BASE
        li      t6, DUTY_MIN
        bge     t5, t6, tf_c1
        mv      t5, t6
tf_c1:  li      t6, 100
        ble     t5, t6, tf_write
        mv      t5, t6
tf_write:
        lw      t1, V_DUTY(s3)
        beq     t1, t5, dispatch        # unchanged: no bus write
        sw      t5, V_DUTY(s3)
        sw      t5, PWM_DUTY(s5)
        j       dispatch
tf_special:
        li      t1, MODE_S
        beq     t0, t1, tf_safe
        li      t1, MODE_D
        beq     t0, t1, tf_degr
        li      t3, T_HYST_Q            # HIGH: stay until below the hysteresis
        bge     s9, t3, tf_full
        li      a0, MODE_N
        call    set_mode_force
        j       tf_pi
tf_degr:                                # DEGRADED: fan 100 % until the sensor
        lw      t1, V_BADCNT(s3)        # gives good samples again and the FAN
        bnez    t1, tf_full             # task meets its deadlines
        lw      t1, V_FANMISS(s3)
        bnez    t1, tf_full
        li      a0, MODE_N
        call    set_mode_force
        j       tf_pi
tf_high:
        li      a0, MODE_H
        call    set_mode
tf_full:
        li      t5, 100
        j       tf_write

tf_safe:                                # SAFE: hardware holds 100 %, try to recover
        li      t5, 100                 # in two FAN jobs (each job stays short)
        sw      t5, V_DUTY(s3)
        lw      t0, V_SAFEHOLD(s3)
        bltz    t0, tf_rec2
        bnez    t0, tf_hold
        lw      t1, V_STALLCNT(s3)      # first job in S: a fan stall was the
        li      t2, STALL_CNT           # reason -> log "FS" here (the SAFETY
        blt     t1, t2, tf_hold         # job stays short)
        sw      zero, V_STALLCNT(s3)
        li      a0, 'F'
        li      a1, 'S'
        call    log_event
        lw      t0, V_SAFEHOLD(s3)
tf_hold:
        addi    t0, t0, 1
        sw      t0, V_SAFEHOLD(s3)
        li      t1, SAFE_HOLD
        blt     t0, t1, dispatch
        li      t3, T_REC_Q
        bge     s9, t3, dispatch
        li      t1, 0x1D                # 1st job: clear all causes except the
        sw      t1, SF_CLEAR(s7)        # watchdog (latched until reset)
        li      t0, -1
        sw      t0, V_SAFEHOLD(s3)
        j       dispatch
tf_rec2:
        sw      zero, V_SAFEHOLD(s3)    # 2nd job: back to N only if no cause is
        lw      t0, SF_CAUSE(s7)        # left (emergency or hot still active, or
        bnez    t0, dispatch            # watchdog: stay S and hold again)
        sw      zero, V_STALLCNT(s3)
        li      gp, 0
        sw      zero, V_BADCNT(s3)
        li      a0, MODE_N
        call    set_mode_force
        li      a0, 'R'
        li      a1, 'N'
        call    log_event
        j       dispatch

# ---------------------------------------------------------------------------
# TASK 3 : UART (100 us, deadline 80 us)
#   The job is cut into short slices so that a higher priority task waits at
#   most one slice (non preemptive blocking). s8 holds the next slice entry,
#   the dispatcher runs it only when no other task is ready.
#     slice A : watchdog kick, interrupt re-arm, UART miss count, fault check
#     slice A2: frame words "N T=" "044C" " 048" from tables (one load and
#               one store per word, no digit loops)
#     slice B : second line "!xy": deadline misses first ("!D<mask>"), then
#               new safe state causes ("!E<cause>"), then one log entry
#     slice C : room check, first 8 characters into the TX FIFO of the PL
#               UART (uart_tx_pl), 4 characters per bus write (DATA4)
#     slice D : the rest of the frame (16 or 20 characters), then DONE
#   Frame: "N T=044C 048%" mode, temperature (C), fan duty (%), then "!xy".
#     The native uBee UART is not used: a push and a pop in the same clock
#     lose the pop's decrement of tx_count_q, and old bytes are sent again
#     (seen in simulation as extra characters and empty lines).
#     The job ends when the whole frame is in the FIFO, the line then needs
#     100 clk per character (2 Mbaud).
#   The job is closed with DONE after the last character.
# ---------------------------------------------------------------------------
task_uart:
        bnez    s8, dispatch            # previous report still sending: skip this one
        beqz    s10, tu_nokick          # watchdog: only if SAFETY, SENSOR and FAN
        beqz    s11, tu_nokick          # all ran since the last kick
        beqz    tp, tu_nokick
        li      t1, 0xC0DE
        sw      t1, WD_KICK(s6)
        li      s10, 0
        li      s11, 0
        li      tp, 0
tu_nokick:
        lw      t1, G_IN(s0)
        andi    t1, t1, SW_UART_VERBOSE
        bnez    t1, tu_verbose
        la      s8, uart_a2
        lw      t1, TT_MISSPK(s1)       # deadline misses since the last report?
        lw      t2, V_MISSPK(s3)
        beq     t1, t2, dispatch
        la      s8, uart_miss           # yes: one more slice handles them
        j       dispatch

# Deadline misses of SENSOR, FAN and UART are polled here every 100 us. The
# SAFETY miss is handled at once in hardware (safety_ctrl, cause dl). An
# interrupt for the others was tried first: its ISR (about 130 clocks) came
# at the release time of a SAFETY job and made that job miss too (cascade).
#   SENSOR misses : counted as missing samples (BADCNT)
#   FAN misses    : FANMISS += n, FAN_MISS_MAX or more -> mode D, fan 100 %,
#                   a report period without a FAN miss clears FANMISS
#   any miss      : line "!D<hex mask>" in the next report
uart_miss:
        lw      a2, TT_MISSPK(s1)       # 4 x 8 bit counters, task 3..0 (new: a2)
        lw      a4, V_MISSPK(s3)        # old: a4
        sw      a2, V_MISSPK(s3)
        xor     t3, a2, a4              # a changed byte = new misses of that task
        li      a1, 0                   # mask of the tasks with new misses
        andi    t4, t3, 255             # SAFETY (handled in hardware, log only)
        beqz    t4, um_1
        ori     a1, a1, 1
um_1:   srli    t4, t3, 8               # SENSOR: a missing sample
        andi    t4, t4, 255
        beqz    t4, um_3
        ori     a1, a1, 2
        lw      t4, V_BADCNT(s3)
        addi    t4, t4, 1
        sw      t4, V_BADCNT(s3)
um_3:   srli    t4, t3, 24              # UART
        beqz    t4, um_2
        ori     a1, a1, 8
um_2:   srli    t4, a2, 16              # FAN: count the new misses
        srli    t5, a4, 16
        sub     t4, t4, t5
        andi    t4, t4, 255
        lw      t5, V_FANMISS(s3)
        add     t5, t5, t4
        bnez    t4, um_2b
        li      t5, 0                   # a report period without FAN miss
um_2b:  sw      t5, V_FANMISS(s3)
        sw      a1, V_MISSMASK(s3)      # uart_b puts "!D<mask>" into the frame
        la      s8, uart_a2
        beqz    t4, dispatch
        ori     a1, a1, 4
        sw      a1, V_MISSMASK(s3)
        li      t4, FAN_MISS_MAX
        blt     t5, t4, dispatch
        lw      t4, V_MODE(s3)
        li      t5, MODE_D
        bge     t4, t5, dispatch        # already D or S
        la      s8, uart_fand
        j       dispatch

uart_fand:                              # FAN missed FAN_MISS_MAX times: mode D,
        li      t5, 100                 # fan 100 %
        sw      t5, V_DUTY(s3)
        sw      t5, PWM_DUTY(s5)
        li      a0, MODE_D
        call    set_mode
        la      s8, uart_a2
        j       dispatch

uart_a2:                                # frame words 0..2 from tables
        lw      t0, V_MODE(s3)          # a6 = tx_buf, a5 = decT (fixed registers)
        slli    t0, t0, 2
        add     t0, t0, a6
        lw      t1, MODE4_OFS(t0)       # "N T=" "H T=" "D T=" "S T="
        sw      t1, 0(a6)
        srai    t0, s9, 8               # integer degC
        slli    t0, t0, 2
        add     t0, t0, a5
        lw      t1, 0(t0)               # "044C"
        sw      t1, 4(a6)
        lw      t0, V_DUTY(s3)
        slli    t0, t0, 2
        add     t0, t0, a6
        lw      t1, DECF_OFS(t0)        # " 048", word 3 is always "%\r\r\n"
        sw      t1, 8(a6)
        la      s8, uart_b
        j       dispatch

uart_b: li      a3, 20                  # frame length 16, or 20 with a log line
        lw      t0, V_MISSMASK(s3)      # deadline misses first: "!D<mask>"
        beqz    t0, ub_ring
        sw      zero, V_MISSMASK(s3)
        li      t2, 'D'
        j       ub_put
ub_ring:
        csrci   mstatus, 8              # new safe state causes: "!E<cause>"
        lw      t0, V_ECAUSE(s3)        # (read and clear without the ISR)
        sw      zero, V_ECAUSE(s3)
        csrsi   mstatus, 8
        li      t2, 'E'
        bnez    t0, ub_put
        lw      t0, V_LOG_TAIL(s3)      # else one entry of the event log
        lw      t1, V_LOG_HEAD(s3)
        li      a3, 16
        beq     t0, t1, ub_len
        slli    t4, t0, 1
        add     t3, a6, t4
        lbu     t4, LOG_BUF_OFS(t3)     # log_buf is just before tx_buf
        sb      t4, 17(a6)
        lbu     t4, LOG_BUF_OFS+1(t3)
        sb      t4, 18(a6)
        addi    t0, t0, 1
        andi    t0, t0, 31
        sw      t0, V_LOG_TAIL(s3)
        li      a3, 20
        j       ub_len
ub_put: add     t1, a6, t0              # code t2, argument as one base 32 digit
        lbu     t1, HEX_CHR_OFS(t1)
        sb      t2, 17(a6)
        sb      t1, 18(a6)
ub_len: sw      a3, V_UART_LEN(s3)
        la      s8, uart_c
        j       dispatch

uart_c: lw      t4, U_STATUS(s2)        # the whole frame must fit in the FIFO
        srli    t4, t4, 16              # FIFO level, bits 21..16
        andi    t4, t4, 63
        lw      a3, V_UART_LEN(s3)
        add     t4, t4, a3
        addi    t4, t4, -32
        bgtz    t4, dispatch            # no room yet: try again in idle time
        lw      t4, 0(a6)               # 4 characters per bus write (DATA4)
        sw      t4, U_DATA4(s2)
        lw      t4, 4(a6)
        sw      t4, U_DATA4(s2)
        la      s8, uart_d
        j       dispatch

uart_d: lw      t4, 8(a6)
        sw      t4, U_DATA4(s2)
        lw      t4, 12(a6)
        sw      t4, U_DATA4(s2)
        lw      a3, V_UART_LEN(s3)
        li      t0, 16
        beq     a3, t0, ud_end
        lw      t4, 16(a6)
        sw      t4, U_DATA4(s2)
ud_end: li      s8, 0
        li      t0, 3
        sw      t0, TT_DONE(s1)         # close the UART job
        j       dispatch

tu_verbose:                             # injected fault: one long blocking report
        la      t2, s_verbose
tv_loop:
        lbu     t4, 0(t2)
        beqz    t4, tv_end
tv_wait:
        lw      t3, U_STATUS(s2)
        andi    t3, t3, 2               # full
        bnez    t3, tv_wait
        sw      t4, U_DATA(s2)
        addi    t2, t2, 1
        j       tv_loop
tv_end: li      t0, 3
        sw      t0, TT_DONE(s1)
        j       dispatch

# ---------------------------------------------------------------------------
# set_mode : a0 = new mode, GPIO bits 16..17. Never leaves S.
# set_mode_force : same without the S check. No log entry: the mode letter is
# in every report, and a log call would make the calling job longer.
# ---------------------------------------------------------------------------
set_mode:
        lw      t0, V_MODE(s3)
        li      t1, MODE_S
        bne     t0, t1, set_mode_force
        ret
set_mode_force:
        sw      a0, V_MODE(s3)
        li      t1, 3 << G_MODE0
        sw      t1, G_CLR(s0)
        slli    t1, a0, G_MODE0
        sw      t1, G_SET(s0)
        ret

# log_event : a0 = code, a1 = argument character. Ring of 32 entries.
log_event:                              # only the main program logs (no ISR)
        lw      t0, V_LOG_HEAD(s3)
        lw      t1, V_LOG_TAIL(s3)
        addi    t2, t0, 1
        andi    t2, t2, 31
        beq     t2, t1, le_full
        slli    t0, t0, 1
        add     t0, t0, a6              # log_buf = a6 + LOG_BUF_OFS
        sb      a0, LOG_BUF_OFS(t0)
        sb      a1, LOG_BUF_OFS+1(t0)
        sw      t2, V_LOG_HEAD(s3)
        ret
le_full:
        lw      t0, V_LOG_DROP(s3)
        addi    t0, t0, 1
        sw      t0, V_LOG_DROP(s3)
        ret

# ---------------------------------------------------------------------------
# ISR (shadow register bank)
# ---------------------------------------------------------------------------
        .align  2
isr:
        li      a0, PLIC
isr_loop:
        lw      t0, 0x304(a0)           # claim
        beqz    t0, isr_done
        la      a2, vars
        li      a3, GPIO
        li      t1, SAFE_PLIC_ID
        beq     t0, t1, isr_safe
        sw      t0, 0x308(a0)
        j       isr_loop

# safety_ctrl: a new reason for the safe state
isr_safe:
        li      t1, 1 << G_ISR_S
        sw      t1, G_SET(a3)
        li      a1, SAFE
        lw      t2, SF_CAUSE(a1)
        sw      t2, SF_ACK(a1)          # ack first: LAT_SW is measured here
        li      t1, MODE_S
        sw      t1, V_MODE(a2)
        sw      zero, V_SAFEHOLD(a2)
        li      t1, 3 << G_MODE0
        sw      t1, G_SET(a3)
        lw      t1, V_ECAUSE(a2)        # reported by the UART task ("!E<cause>"),
        or      t1, t1, t2              # no logging work in the ISR
        sw      t1, V_ECAUSE(a2)
        li      t1, 1 << G_ISR_S
        sw      t1, G_CLR(a3)
        sw      t0, 0x308(a0)
        j       isr_loop

isr_done:
        mret

# ---------------------------------------------------------------------------
        .data
        .align  2
vars:
        .word 0         # missmask
        .word 0         # misspk
        .word 0         # mode
        .word 6400      # tfilt
        .word 0         # ecause
        .word 0         # ovrcnt
        .word 0         # rel2
        .word 0         # rel3
        .word 0         # next0
        .word 0         # next1
        .word 0         # next2
        .word 0         # next3
        .word 0         # miss0
        .word 0         # miss1
        .word 0         # miss2
        .word 0         # miss3
        .word 0         # ovr0
        .word 0         # ovr1
        .word 0         # ovr2
        .word 0         # ovr3
        .word 0         # maxr0
        .word 0         # maxr1
        .word 0         # maxr2
        .word 0         # maxr3
        .word 0         # jobs0
        .word 0         # jobs1
        .word 0         # jobs2
        .word 0         # jobs3
        .word 0         # alive
        .word 30        # duty
        .word 0         # integ
        .word 511       # lastseq
        .word 0         # badcnt
        .word 0         # goodcnt
        .word 0         # stallcnt
        .word 0         # safehold
        .word 0         # fanmiss
        .word 0         # uart_ptr
        .word 0         # uart_end
        .word 0         # uart_len
        .word 0         # log_head
        .word 0         # log_tail
        .word 0         # log_drop
        .word 0         # last_t
log_buf:  .zero 64                     # LOG_BUF_OFS = log_buf - tx_buf
tx_buf:   .ascii "N T=000C 000%\r\r\n!xy\n"   # 5 words
          .zero 12
mode4:    .ascii "N T=H T=D T=S T="     # MODE4_OFS = mode4 - tx_buf
hex_chr:  .ascii "0123456789ABCDEFGHIJKLMNOPQRSTUV" # base 32, HEX_CHR_OFS
decF:     .ascii " 000 001 002 003 004 005 006 007 008 009 010 011 012 013 014 015 016 017 018 019 020 021 022 023 024 025 026 027 028 029 030 031 032 033 034 035 036 037 038 039 040 041 042 043 044 045 046 047 048 049 050 051 052 053 054 055 056 057 058 059 060 061 062 063 064 065 066 067 068 069 070 071 072 073 074 075 076 077 078 079 080 081 082 083 084 085 086 087 088 089 090 091 092 093 094 095 096 097 098 099 100"               # " 000".." 100", DECF_OFS
decT:     .ascii "000C001C002C003C004C005C006C007C008C009C010C011C012C013C014C015C016C017C018C019C020C021C022C023C024C025C026C027C028C029C030C031C032C033C034C035C036C037C038C039C040C041C042C043C044C045C046C047C048C049C050C051C052C053C054C055C056C057C058C059C060C061C062C063C064C065C066C067C068C069C070C071C072C073C074C075C076C077C078C079C080C081C082C083C084C085C086C087C088C089C090C091C092C093C094C095C096C097C098C099C100C101C102C103C104C105C106C107C108C109C110C111C112C113C114C115C116C117C118C119C120C121C122C123C124C125C126C127C128C129C130C131C132C133C134C135C136C137C138C139C140C141C142C143C144C145C146C147C148C149C150C151C152C153C154C155C156C157C158C159C160C161C162C163C164C165C166C167C168C169C170C171C172C173C174C175C176C177C178C179C180C181C182C183C184C185C186C187C188C189C190C191C192C193C194C195C196C197C198C199C200C201C202C203C204C205C206C207C208C209C210C211C212C213C214C215C216C217C218C219C220C221C222C223C224C225C226C227C228C229C230C231C232C233C234C235C236C237C238C239C240C241C242C243C244C245C246C247C248C249C250C251C252C253C254C255C"               # "000C".."255C" (a5)
s_verbose: .asciz "DIAG: tum sayaclar ve durum dokumu.....\n"
