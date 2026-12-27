#!/usr/bin/env bash
# run.sh <spike source> <spike build> <work dir> <first seed> <seeds> <instructions per seed>
# The MIST-ES core of MIST-Q against Spike (linked as a library) with random programs: default and SECURE=1, each with a memory
# that is always ready and with random wait states. programs/*.S are for <work dir>/<configuration>/directed.
set -uo pipefail
S=$(realpath "$1") B=$(realpath "$2") W=$(mkdir -p "$3" && realpath "$3") a=$4 n=$5 N=$6; H=$(cd "$(dirname "$0")" && pwd); R=$(realpath "$H/../../shared"); export OBJCACHE=
G=$R/three_sipp_esr/rtl; F=$G/three_sipp_esr_pkg.sv; for m in alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc; do F="$F $G/three_sipp_esr_$m.sv"; done
for s in 0 1; do for w in 0 1; do t=secure${s}_wait$w
  bash "$H/build.sh" "$S" "$B" "$W/$t" "$H" "-fno-life -GSECURE=$s -GSTALL=$w -I$G $F $R/mist_es/rtl/mist_es_core.sv" "-DSECURE=$s" && { echo "== $t"; "$W/$t/sim" $a $n $N; }
done; done
