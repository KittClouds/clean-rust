#!/usr/bin/env bash
# GEN-V4-SCALE-S1b final matrix: sequential, no concurrent load. C0, C1 and C2 interleaved per population.
set -u
OUT="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-s1/raw/final"
B0="D:/s1b-final-c0/release/s1b_timing.exe"
B1="D:/s1b-final-c1/release/s1b_timing.exe"
B2="D:/s1b-final-c2/release/s1b_timing.exe"
for rep in 1 2; do
  for b in c0 c1 c2; do
    exe_var="B${b#c}"; exe="${!exe_var}"
    "$exe" r23 "$OUT/r23_${b}_rep$rep.json" && echo "r23 $b rep$rep ok"
  done
done
for b in c0 c1 c2; do exe_var="B${b#c}"; exe="${!exe_var}"; "$exe" s01 "$OUT/s01_${b}.json" && echo "s01 $b ok"; done
for b in c0 c1 c2; do exe_var="B${b#c}"; exe="${!exe_var}"; "$exe" longprose "$OUT/longprose_${b}.json" && echo "longprose $b ok"; done
for spec in "rare 403" "moderate 402" "mixed 102" "ubiquitous 401"; do
  set -- $spec
  for b in c0 c1 c2; do exe_var="B${b#c}"; exe="${!exe_var}"; "$exe" scale "$1" "$2" "$OUT/scale10k_${1}_${b}.json" && echo "scale10k $1 $b ok"; done
done
for b in c0 c1 c2; do
  exe_var="B${b#c}"; exe="${!exe_var}"
  S1B_REPEATS=1 S1B_SWEEPS=5 "$exe" scale mixed 102 100000 "$OUT/scale100k_mixed_preflight_${b}.json" && echo "scale100k mixed $b ok"
done
echo S1B_FINAL_DONE
