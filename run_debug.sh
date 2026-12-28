#!/usr/bin/env bash
# run_debug.sh — build & run the JTAG / RISC-V Debug-Module self-check for MIST-Q
# under Verilator.  The MIST-Q SoC ties its debug port off, so the testbench drives
# the debug module of the vendored mist_es_soc wrapper (built with -DMIST_ES_SECURE).
#   ./run_debug.sh        # main self-check (expect DEBUG: PASS)
#   ./run_debug.sh neg    # negative control (expect DEBUG: FAIL)
set -euo pipefail
cd "$(dirname "$0")"

VERILATOR="${VERILATOR:-verilator}"
source rtl/files.sh
mkdir -p sim build/run-logs

echo "Building MIST-Q debug-module testbench..."
"$VERILATOR" --binary --timing -j 2 -fno-life -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
  -DMIST_ES_SECURE --timescale 1ns/1ps --top-module tb_mist_q_debug \
  --Mdir sim/debug_obj -o ../tb_mist_q_debug -I"$K" \
  $F "$K/mist_es_debug.sv" "$K/mist_es_soc.sv" \
  tb/tb_mist_q_debug.sv > build/run-logs/debug.build.log 2>&1 || { tail -30 build/run-logs/debug.build.log; echo "ERROR: build failed"; exit 1; }

LOG=build/run-logs/debug.sim.log
NEG=""
if [[ "${1:-}" == "neg" ]]; then
  NEG="+NEG=1"; echo "== NEGATIVE CONTROL (expect DEBUG: FAIL) =="
  want='^DEBUG: FAIL'; bad='^DEBUG: PASS'
else
  echo "== Debug-Module self-check (expect DEBUG: PASS) =="
  want='^DEBUG: PASS'; bad='^DEBUG: FAIL'
fi

set +e
./sim/tb_mist_q_debug $NEG > "$LOG" 2>&1; rc=$?
set -e
cat "$LOG"
if [ "$rc" -ne 0 ]; then echo "ERROR: simulator exited $rc"; exit 1; fi
if ! grep -qE "$want" "$LOG"; then echo "ERROR: expected verdict /$want/ not found"; exit 1; fi
if grep -qE "$bad" "$LOG"; then echo "ERROR: run reported a verdict matching /$bad/"; exit 1; fi
