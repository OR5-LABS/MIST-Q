#!/usr/bin/env bash
# run.sh <spike source> <spike build> <work dir> <first seed> <seeds> <instructions per seed>
# The scalar core of MIST-Q against Spike (linked as a library) with random programs: SECURE=0 and SECURE=1, each with a memory
# that is always ready and with random wait states, and SECURE=1 with wrong bits in the register file.
# programs/*.S are for <work dir>/<configuration>/directed. CONF: some of the configurations, as <SECURE>_<wait states>_<wrong bits>.
set -uo pipefail
S=$(realpath "$1") B=$(realpath "$2") W=$(mkdir -p "$3" && realpath "$3") a=$4 n=$5 N=$6; H=$(cd "$(dirname "$0")" && pwd); export OBJCACHE=
cd "$H/../.."; source rtl/files.sh
for c in ${CONF:-0_0_0 0_1_0 1_0_0 1_1_0 1_1_1}; do IFS=_ read -r s w f <<< $c; t=secure${s}_wait$w; [ $f = 1 ] && t=${t}_flip
  bash "$H/build.sh" "$S" "$B" "$W/$t" "$H" "-fno-life -GSECURE=$s -GSTALL=$w -GFLIP=$f -I$K $F" "-DSECURE=$s" && { echo "== $t"; "$W/$t/sim" $a $n $N; }
done
