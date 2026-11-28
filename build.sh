#!/usr/bin/env bash
# ============================================================================
# build.sh — build & run MIST-Q (PQC root-of-trust SoC) under Icarus Verilog.
#
#   ./build.sh [sim|security|isa|arch|arch-sim|coremark|dhrystone|bench|clean]
#
#   sim / default   build & run PQC RoT smoke test under Icarus Verilog
#   security        run privilege & security verification (U-mode, Smepmp, CFI)
#   arch            build the signature simulator and run the riscv-arch-test suites
#   isa             run official Berkeley riscv-tests ISA suite
#   dhrystone       run Dhrystone 2.1 benchmark (cycle-accurate Verilator)
#   coremark        run CoreMark 1.0 benchmark (10 iterations via Verilator)
#   bench           run full Verilator benchmark suite (CoreMark + Dhrystone + report)
#   clean           remove simulation and build artifacts
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

IVL="${IVERILOG:-iverilog}"
VVP="${VVP:-vvp}"
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"
ACTION="${1:-sim}"
G=shared/three_sipp_esr/rtl

# ---- Toolchain Auto-Detection ----------------------------------------------
TC="${RISCV_TC:-}"
GCC=""
OBJCOPY=""

if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
  GCC="$TC/riscv-none-elf-gcc"
  OBJCOPY="$TC/riscv-none-elf-objcopy"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
  GCC="$TC/riscv64-unknown-elf-gcc"
  OBJCOPY="$TC/riscv64-unknown-elf-objcopy"
elif command -v riscv-none-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv-none-elf-gcc)
  OBJCOPY=$(command -v riscv-none-elf-objcopy)
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv64-unknown-elf-objcopy)
elif command -v riscv64-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-elf-gcc)
  OBJCOPY=$(command -v riscv64-elf-objcopy)
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv32-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv32-unknown-elf-objcopy)
fi

if [[ "$ACTION" == "clean" ]]; then
  rm -rf sim build programs/build *.vcd
  echo "Cleaned build and simulation artifacts."
  exit 0
fi

if [[ -z "$GCC" ]]; then
  echo "ERROR: RISC-V GCC not found. Install gcc-riscv64-unknown-elf or set RISCV_TC."
  exit 1
fi

mkdir -p sim build programs/build

# ---- RISC-V architecture tests (riscv-arch-test 2.7.4) ---------------------
#   arch-sim  build the signature-dumping simulator (sim/tb_mist_q_arch)
#   arch      build it, then run arch-test/run_arch_test.py (pass runner args
#             after the action, e.g. ./build.sh arch --suite M)
if [[ "$ACTION" == "arch-sim" || "$ACTION" == "arch" ]]; then
  echo "Building the architecture-test simulator..."
  # -fno-life: Verilator 5.024 crashes in its life pass on the PQC blocks
  verilator --binary --timing -j 2 -fno-life -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
    --timescale 1ns/1ps --Mdir sim/arch_obj -o ../tb_mist_q_arch -I"$G" -Irtl \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" "$G/three_sipp_esr_regfile_ecc.sv" "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv" "$G/three_sipp_esr_rvc.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv" "$G/three_sipp_esr_decode.sv" "$G/three_sipp_esr_pmp.sv" shared/mist_es/rtl/mist_es_core.sv rtl/five_sipp_af_keccak.sv rtl/mist_q_keccak32.sv rtl/five_sipp_af_ntt.sv rtl/mist_q_ntt32.sv rtl/mist_q_aes.sv rtl/mist_q_sha256.sv rtl/mist_q_soc.sv tb/tb_mist_q_arch.sv
  if [[ "$ACTION" == "arch" ]]; then
    shift
    exec "$PYTHON" arch-test/run_arch_test.py "$@"
  fi
  exit 0
fi

# ---- Benchmark Targets -----------------------------------------------------
if [[ "$ACTION" == "dhrystone" ]]; then
  bash dhrystone/run_dhrystone.sh
  exit $?
fi

if [[ "$ACTION" == "coremark" ]]; then
  bash coremark/run_coremark_10.sh
  exit $?
fi

if [[ "$ACTION" == "bench" ]]; then
  echo "Running MIST-Q benchmark suite (CoreMark + Dhrystone) via Verilator..."
  make -C bench all \
    ${ITERATIONS:+ITERATIONS="$ITERATIONS"} \
    ${NUM_RUNS:+NUM_RUNS="$NUM_RUNS"}
  exit $?
fi

# ---- Security Target -------------------------------------------------------
if [[ "$ACTION" == "security" ]]; then
  bash security.sh
  exit $?
fi

# ---- ISA Target ------------------------------------------------------------
if [[ "$ACTION" == "isa" ]]; then
  bash run_isa.sh
  exit $?
fi

# ---- Smoke Simulation Target (Default / sim) -------------------------------
build_smoke() {
  # compile the smoke (.text.init at IMEM 0 via the shared link.ld)
  "$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
    -T shared/sw/link.ld programs/mist_q_smoke.S -o programs/build/mist_q_smoke.elf
  "$OBJCOPY" -O binary -j .text programs/build/mist_q_smoke.elf programs/build/mist_q_smoke.bin
  "$PYTHON" shared/sw/bin2hex.py programs/build/mist_q_smoke.bin programs/build/mist_q_smoke.hex

  echo "Building MIST-Q SoC (MIST-ES SECURE + PQC block)..."
  "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_mist_q \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" "$G/three_sipp_esr_regfile_ecc.sv" \
    "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv" "$G/three_sipp_esr_rvc.sv" \
    "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv" "$G/three_sipp_esr_decode.sv" "$G/three_sipp_esr_pmp.sv" \
    shared/mist_es/rtl/mist_es_core.sv \
    rtl/five_sipp_af_keccak.sv rtl/mist_q_keccak32.sv \
    rtl/five_sipp_af_ntt.sv rtl/mist_q_ntt32.sv \
    rtl/mist_q_aes.sv rtl/mist_q_sha256.sv \
    rtl/mist_q_soc.sv tb/tb_mist_q.sv > sim/iverilog.log 2>&1 \
    || { echo "iverilog failed:"; cat sim/iverilog.log; exit 1; }
  grep -viE "sorry|warning" sim/iverilog.log || true

  echo "Running MIST-Q RoT smoke..."
  "$VVP" sim/tb_mist_q +IMEM="$(pwd)/programs/build/mist_q_smoke.hex" | tee sim/mist_q_smoke.log
  # $finish exits 0 even on a failing verdict, so grade the log.
  if grep -q '^\[TB\] PASS' sim/mist_q_smoke.log &&
     ! grep -qE '^\[TB\] (FAIL|TIMEOUT)' sim/mist_q_smoke.log; then
    exit 0
  fi
  echo "SMOKE: FAIL (no [TB] PASS verdict)"; exit 1
}

if [[ "$ACTION" == "sim" ]]; then
  build_smoke
  exit $?
fi

echo "Unknown action: $ACTION"
echo "Usage: ./build.sh [sim|security|isa|coremark|dhrystone|bench|clean]"
exit 1
