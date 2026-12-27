#!/usr/bin/env bash
# build.sh <repo root> <out dir on an executable file system> [SECURE 0|1] [extra verilator args]
set -euo pipefail
R=$(realpath "$1")/shared; O=$2; SEC=${3:-0}; shift 2; shift || true; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$O"
G=$R/three_sipp_esr/rtl; F=$G/three_sipp_esr_pkg.sv; for m in alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc; do F="$F $G/three_sipp_esr_$m.sv"; done
verilator --cc --exe --build -j "${J:-1}" -O3 -fno-life --assert -DRISCV_FORMAL -CFLAGS -O2 --top vtop -GSECURE="$SEC" -Wno-fatal -Wno-lint "$@" \
  -I$G --Mdir "$O/obj" -o vtop $F $R/mist_es/rtl/mist_es_core.sv $H/vtop.sv $H/vtop.cpp > "$O/build.log" 2>&1 || { grep -m12 rror "$O/build.log"; exit 1; }
