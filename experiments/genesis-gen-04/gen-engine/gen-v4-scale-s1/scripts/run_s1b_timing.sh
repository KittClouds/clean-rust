#!/usr/bin/env bash
# GEN-V4-SCALE-S1b: strictly sequential timing matrix, C0 and C1 interleaved, two repeats of titled R23.
set -u
OUT="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-s1/raw/timing"
C0="D:/s1b-target-c0/release/s1b_timing.exe"
C1="D:/s1b-target-c1/release/s1b_timing.exe"
for rep in 1 2; do
  "$C0" r23 "$OUT/s1b_r23_c0_rep$rep.json" && echo "r23 c0 rep$rep ok"
  "$C1" r23 "$OUT/s1b_r23_c1_rep$rep.json" && echo "r23 c1 rep$rep ok"
done
for spec in "rare 403" "moderate 402" "mixed 102" "ubiquitous 401"; do
  set -- $spec
  "$C0" scale "$1" "$2" "$OUT/s1b_scale_${1}_c0.json" && echo "scale $1 c0 ok"
  "$C1" scale "$1" "$2" "$OUT/s1b_scale_${1}_c1.json" && echo "scale $1 c1 ok"
done
echo S1B_TIMING_DONE
