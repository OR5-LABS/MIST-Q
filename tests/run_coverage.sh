#!/usr/bin/env bash
# ==============================================================================
# tests/run_coverage.sh — Aggregated RTL Line Coverage for MIST-Q (Verilator)
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

COVDIR="sim/cov"
mkdir -p "$COVDIR/dats"
rm -f "$COVDIR"/dats/*.dat

G="shared/three_sipp_esr/rtl"
M="shared/mist_es/rtl"
R="rtl"

CELLS=(
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv"
  "$G/three_sipp_esr_regfile_ecc.sv" "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv"
  "$G/three_sipp_esr_rvc.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv"
  "$G/three_sipp_esr_decode.sv" "$G/three_sipp_esr_pmp.sv"
  "$M/mist_es_core.sv"
  "$R/five_sipp_af_keccak.sv" "$R/mist_q_keccak32.sv"
  "$R/five_sipp_af_ntt.sv" "$R/mist_q_ntt32.sv"
  "$R/mist_q_aes.sv" "$R/mist_q_sha256.sv" "$R/mist_q_soc.sv"
)

VFLAGS="--binary --timing --coverage-line -fno-life -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -I$G -I$M -I$R"

build_cov() {
  local name="$1"; shift
  verilator $VFLAGS --Mdir "$COVDIR/${name}_obj" -o "../tb_${name}" "$@" > /dev/null
}

echo "[COV-BUILD] Building coverage simulators..."
build_cov soc "${CELLS[@]}" tb/tb_mist_q.sv --top-module tb_mist_q
build_cov alu "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" tb/tb_three_sipp_esr_alu.sv --top-module tb_three_sipp_esr_alu
build_cov rvc "$G/three_sipp_esr_rvc.sv" tb/tb_three_sipp_esr_rvc.sv --top-module tb_three_sipp_esr_rvc

# 1. Compile test programs
TCP=$(command -v riscv-none-elf-gcc || command -v riscv32-unknown-elf-gcc || command -v riscv64-unknown-elf-gcc)
TCP_DIR=$(dirname "$TCP")
PREFIX=$(basename "$TCP" | sed 's/-gcc$//')
GCC="$TCP_DIR/$PREFIX-gcc"
OBJCOPY="$TCP_DIR/$PREFIX-objcopy"
PYTHON="$(command -v python3 || command -v python)"

mkdir -p programs/build

compile_asm() {
  local src="$1"
  local name="$2"
  local arch="${3:-rv32imc_zba_zbb_zbc_zbs_zicsr}"
  "$GCC" -march="$arch" -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0 "$src" -o "programs/build/${name}.elf"
  "$OBJCOPY" -O binary -j .text "programs/build/${name}.elf" "programs/build/${name}.bin"
  "$PYTHON" shared/sw/bin2hex.py "programs/build/${name}.bin" "programs/build/${name}.hex" > /dev/null
}

compile_asm programs/mist_q_smoke.S mist_q_smoke rv32imac_zicsr
compile_asm programs/mist_q_cov.S   mist_q_cov   rv32imc_zicsr
compile_asm sw/upriv_test.S         upriv        rv32imc_zicsr
compile_asm sw/mml_test.S           mml          rv32imc_zicsr
compile_asm sw/cfi_test.S           cfi          rv32imc_zicsr
compile_asm shared/sw/zbb_test.S     zbb          rv32imc_zba_zbb_zbc_zbs_zicsr
compile_asm shared/sw/zba_zbs_test.S zba_zbs      rv32imc_zba_zbb_zbc_zbs_zicsr
compile_asm shared/sw/zbc_test.S     zbc          rv32imc_zba_zbb_zbc_zbs_zicsr

# 2. Run Unit TBs
echo "[COV-RUN] Running unit testbenches..."
./"$COVDIR"/tb_alu +verilator+coverage+file+"$COVDIR"/dats/alu.dat > /dev/null
./"$COVDIR"/tb_rvc +verilator+coverage+file+"$COVDIR"/dats/rvc.dat > /dev/null

# 3. Run Directed and Security tests
echo "[COV-RUN] Running directed security and coverage tests..."
./"$COVDIR"/tb_soc +IMEM=programs/build/mist_q_smoke.hex +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR"/dats/smoke.dat > /dev/null
./"$COVDIR"/tb_soc +IMEM=programs/build/mist_q_cov.hex   +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR"/dats/mist_q_cov.dat > /dev/null
./"$COVDIR"/tb_soc +IMEM=programs/build/upriv.hex        +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR"/dats/upriv.dat > /dev/null
./"$COVDIR"/tb_soc +IMEM=programs/build/mml.hex          +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR"/dats/mml.dat > /dev/null
./"$COVDIR"/tb_soc +IMEM=programs/build/cfi.hex          +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR"/dats/cfi.dat > /dev/null
./"$COVDIR"/tb_soc +IMEM=programs/build/zbb.hex          +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR"/dats/zbb.dat > /dev/null
./"$COVDIR"/tb_soc +IMEM=programs/build/zba_zbs.hex      +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR"/dats/zba_zbs.dat > /dev/null
./"$COVDIR"/tb_soc +IMEM=programs/build/zbc.hex          +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR"/dats/zbc.dat > /dev/null

# 4. Run ISA tests
echo "[COV-RUN] Running Berkeley ISA suite..."
for hex in build/isa/*.imem.hex; do
  [ -f "$hex" ] || continue
  tname=$(basename "$hex" .imem.hex)
  dram="build/isa/${tname}.dram.hex"
  dmem_arg=""
  [ -f "$dram" ] && dmem_arg="+DMEM=$dram"
  ./"$COVDIR"/tb_soc +IMEM="$hex" $dmem_arg +TIMEOUT=200000 +verilator+coverage+file+"$COVDIR/dats/${tname}.dat" > /dev/null 2>&1 || true
done

# 5. Generate Coverage Report
rm -rf "$COVDIR/ann_all"
mkdir -p "$COVDIR/ann_all"
verilator_coverage --annotate-all --annotate-min 1 --annotate "$COVDIR/ann_all" "$COVDIR"/dats/*.dat > /dev/null

python3 - << 'PY'
import os, re
ann_dir = "sim/cov/ann_all"
total_hit = 0
total_all = 0
for fn in sorted(os.listdir(ann_dir)):
    if not fn.endswith(".sv") or fn.startswith("tb_"): continue
    cov = 0
    total = 0
    with open(os.path.join(ann_dir, fn)) as fp:
        for line in fp:
            m = re.match(r"^(%000000|\s*\d+)\s+", line)
            if m:
                total += 1
                if not m.group(1).startswith("%"):
                    cov += 1
    if total > 0:
        total_hit += cov
        total_all += total
        pct = (cov / total * 100) if total else 0
        print(f"{fn:28s}: {cov:4d}/{total:4d} ({pct:6.2f}%)")
print("-" * 45)
pct = (total_hit / total_all * 100) if total_all else 0
print(f"{'TOTAL RTL':28s}: {total_hit:4d}/{total_all:4d} ({pct:6.2f}%)")
PY
