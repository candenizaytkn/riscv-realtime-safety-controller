# Real-Time Safety Controller on a RISC-V Soft Core

A fan cooling and safety controller on the [uBee](https://github.com/GSTL-ITU/uBee) RV32IMC core at 20 MHz. Four periodic tasks run in software. Deadline monitoring and the safe-state path are in hardware, so they work even if the software hangs.

**All results come from simulation (Vivado 2023.2 xsim, Artix-7). Not tested on a board.**

![Block design](docs/block_design.png)

## Modules (`rtl/`)

| Module | Role |
|---|---|
| `task_timer` | Task releases, deadline monitoring, next-task selection |
| `safety_ctrl` | Latches fault causes and drives the safe output |
| `watchdog` | Window watchdog |
| `fan_pwm`, `uart_tx_pl` | Fan PWM, UART transmitter with FIFO |
| `thermal_plant`, `scenario_gen` | Thermal model and fault scenario for testing |
| `axil_xbar` | AXI4-Lite 1-to-7 crossbar |

The task code is RISC-V assembly in `sw/rt_ctrl.s`. Scheduling is non-preemptive with rate-monotonic priorities.

## Results (9 test phases, 1,772 jobs)

- Emergency input to safe output: 3 clock cycles.
- No deadline misses in the phases without injected task faults (1–4 and 8). Worst SAFETY response there: 145 of 160 cycles.
- Phases 5 and 6 cause misses on purpose. Phase 7 (fan failure) has 2 misses in non-critical tasks.
- Software hang: caught by the deadline monitor at 15 µs and by the watchdog at 133 µs.
- Job timing is identical in Vivado and Verilator.

![Schedule](docs/gantt.png)

More: [temperature plot](docs/temperature.png), [waveform](docs/waveform.png), [Vivado log](results/vivado_xsim.log).

## Run

Get the uBee repository first.

- **Verilator 5:** `UBEE_SRC=/path/to/uBee/IP/uBee_soc/src sim/run.sh`
- **Vivado 2023.2:** copy `uBee_soc` to `IP/uBee_soc`, then run `source build_hw4.tcl` in the Tcl console and start the behavioral simulation.

## Notes

Course project, EHB326E Embedded Systems, Istanbul Technical University. The uBee core is not included. Developed with AI assistance.
