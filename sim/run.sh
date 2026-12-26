#!/bin/bash
# Usage: UBEE_SRC=/path/to/uBee_soc/src sim/run.sh   (needs Verilator 5)
set -e
: "${UBEE_SRC:?set UBEE_SRC to the uBee_soc src folder}"
UBEE_SRC=$(cd "$UBEE_SRC" && pwd)
cd "$(dirname "$0")"
cp ../mem/*.hex .
verilator --binary --timing -j 2 -O2 --top-module tb_rt -Wno-fatal -Wno-lint -Wno-style \
  --unroll-count 4096 --unroll-stmts 100000 -Wno-PINMISSING -Wno-TIMESCALEMOD +incdir+"$UBEE_SRC" "$UBEE_SRC"/*.sv \
  sys_top.sv vtest_wrapper.sv ../tb/rt_monitor.sv ../tb/tb_rt.sv ../rtl/*.v -Mdir obj
./obj/Vtb_rt | tee run.log | grep '^RTM'
