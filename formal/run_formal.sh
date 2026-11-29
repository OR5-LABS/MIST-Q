#!/usr/bin/env bash
# formal/run_formal.sh — Run SymbiYosys BMC / Verilator formal elaboration check
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v sby &>/dev/null; then
  echo "Running SymbiYosys bounded model check..."
  sby -f formal/mist_q.sby
else
  echo "sby not on PATH; running Verilator --lint-only formal SVA elaboration check..."
  G=shared/three_sipp_esr/rtl
  M=shared/mist_es/rtl
  verilator --lint-only -Wall -DFORMAL -DRISCV_FORMAL \
    -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINMISSING -Wno-TIMESCALEMOD -Wno-UNDRIVEN -Wno-PINCONNECTEMPTY \
    -I$G -I$M -Irtl \
    $G/three_sipp_esr_pkg.sv \
    $G/three_sipp_esr_alu.sv \
    $G/three_sipp_esr_regfile.sv \
    $G/three_sipp_esr_regfile_ecc.sv \
    $G/three_sipp_esr_muldiv.sv \
    $G/three_sipp_esr_csr.sv \
    $G/three_sipp_esr_rvc.sv \
    $G/three_sipp_esr_immgen.sv \
    $G/three_sipp_esr_branch.sv \
    $G/three_sipp_esr_decode.sv \
    $G/three_sipp_esr_pmp.sv \
    $M/mist_es_core.sv \
    formal/mist_q_formal.sv --top-module mist_q_formal
  echo "FORMAL ELABORATION: PASS (install sby + z3 to execute full BMC depth=25)"
fi
