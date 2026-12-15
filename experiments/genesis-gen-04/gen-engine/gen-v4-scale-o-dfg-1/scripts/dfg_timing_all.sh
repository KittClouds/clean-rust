#!/usr/bin/env bash
set -u
RAW="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-dfg-1/raw"
B0=/d/dfg-0-target/release/osel_timing.exe
B1A=/d/dfg-1a-target/release/osel_timing.exe
B1B=/d/dfg-1b-target/release/osel_timing.exe
bin_for() { case "$1" in dfg0) echo "$B0";; dfg1a) echo "$B1A";; dfg1b) echo "$B1B";; esac; }
ORDERS=("dfg0 dfg1a dfg1b" "dfg1a dfg1b dfg0" "dfg1b dfg0 dfg1a")
for spec in "moderate 402" "ubiquitous 401" "mixed 102" "rare 403"; do
  set -- $spec; regime=$1; seed=$2
  for r in 0 1 2; do
    for b in ${ORDERS[$r]}; do
      OSEL_BUILD_LABEL=$(echo $b | tr a-z A-Z) S1C_REPEATS=1 S1C_SWEEPS=5 S1C_ROT=$r "$(bin_for $b)" scale "$regime" "$seed" 10000 "$RAW/timing_${regime}_${b}_rep${r}.json" > /dev/null 2>&1 && echo "timing $regime $b rep$r ok $(date -u +%H:%M:%S)" || echo "FAIL $regime $b rep$r"
    done
  done
done
for r in 0 1 2; do
  for b in ${ORDERS[$r]}; do
    OSEL_BUILD_LABEL=$(echo $b | tr a-z A-Z) S1C_REPEATS=1 S1C_SWEEPS=5 S1C_ROT=$r "$(bin_for $b)" scale mixed 102 100000 "$RAW/timing_100k_mixed_${b}_rep${r}.json" > /dev/null 2>&1 && echo "timing 100k $b rep$r ok $(date -u +%H:%M:%S)" || echo "FAIL 100k $b rep$r"
  done
done
echo DFG_TIMING_DONE
touch /d/dfg_timing_done.flag
# allocation (principal builds only)
for spec in "moderate 402" "ubiquitous 401" "mixed 102" "rare 403"; do
  set -- $spec
  for b in dfg0 dfg1a dfg1b; do
    case $b in dfg0) E=/d/dfg-0-target/release/osel_alloc.exe;; dfg1a) E=/d/dfg-1a-target/release/osel_alloc.exe;; dfg1b) E=/d/dfg-1b-target/release/osel_alloc.exe;; esac
    OSEL_BUILD_LABEL=$b "$E" $1 $2 10000 "$RAW/alloc_${1}_${b}.json" > /dev/null 2>&1 || echo "FAIL alloc $1 $b"
  done
done
echo DFG_ALLOC_DONE
touch /d/dfg_alloc_done.flag
