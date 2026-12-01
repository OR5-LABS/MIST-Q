#!/usr/bin/env bash
# run_rvfi.sh — build & run the MIST-Q RVFI self-checking testbench under Verilator.
# Compiles the core with -DRISCV_FORMAL so its RVFI retirement port exists, runs the
# smoke program and checks the RVFI invariants on the core.
#   ./run_rvfi.sh        # positive: expect "RVFI: PASS"
#   ./run_rvfi.sh neg    # negative control: expect "RVFI: FAIL"
set -euo pipefail
cd "$(dirname "$0")"

VERILATOR="${VERILATOR:-verilator}"
G=shared/three_sipp_esr/rtl
K=shared/mist_es/rtl
mkdir -p sim build/run-logs programs/build

# (re)build the smoke program (same recipe as build.sh)
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"
GCC="${GCC:-$(command -v riscv-none-elf-gcc || command -v riscv64-unknown-elf-gcc || command -v riscv64-elf-gcc)}"
OBJCOPY="${OBJCOPY:-${GCC%gcc}objcopy}"
"$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/mist_q_smoke.S -o programs/build/mist_q_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/mist_q_smoke.elf programs/build/mist_q_smoke.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/mist_q_smoke.bin programs/build/mist_q_smoke.hex

echo "Building MIST-Q RVFI testbench (-DRISCV_FORMAL)..."
"$VERILATOR" --binary --timing -j 2 -fno-life -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
  -DRISCV_FORMAL --timescale 1ns/1ps --top-module tb_mist_q_rvfi \
  --Mdir sim/rvfi_obj -o ../tb_mist_q_rvfi -I"$G" -I"$K" -Irtl \
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" "$G/three_sipp_esr_regfile_ecc.sv" \
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv" "$G/three_sipp_esr_rvc.sv" \
  "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv" "$G/three_sipp_esr_decode.sv" \
  "$G/three_sipp_esr_pmp.sv" "$K/mist_es_core.sv" shared/five_sipp_af/rtl/five_sipp_af_keccak.sv rtl/mist_q_keccak32.sv \
  shared/five_sipp_af/rtl/five_sipp_af_ntt.sv rtl/mist_q_ntt32.sv rtl/mist_q_aes.sv rtl/mist_q_sha256.sv rtl/mist_q_soc.sv tb/tb_mist_q_rvfi.sv \
  > build/run-logs/rvfi.build.log 2>&1 || { tail -30 build/run-logs/rvfi.build.log; echo "ERROR: build failed"; exit 1; }

LOG=build/run-logs/rvfi.sim.log
NEG=""
if [[ "${1:-}" == "neg" ]]; then
  NEG="+NEG=1"; echo "== NEGATIVE CONTROL (expect RVFI: FAIL) =="
  want='^RVFI: FAIL'; bad='^RVFI: PASS'
else
  echo "== RVFI self-check (expect RVFI: PASS) =="
  want='^RVFI: PASS'; bad='^RVFI: FAIL'
fi

set +e
./sim/tb_mist_q_rvfi "+IMEM=$(pwd)/programs/build/mist_q_smoke.hex" $NEG > "$LOG" 2>&1; rc=$?
set -e
cat "$LOG"
if [ "$rc" -ne 0 ]; then echo "ERROR: simulator exited $rc"; exit 1; fi
if ! grep -qE "$want" "$LOG"; then echo "ERROR: expected verdict /$want/ not found"; exit 1; fi
if grep -qE "$bad" "$LOG"; then echo "ERROR: run reported a verdict matching /$bad/"; exit 1; fi
