#!/usr/bin/env bash
set -u
RAW="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-mdf-1/raw"
B0=/d/mdf-0-target/release/osel_timing.exe
B1=/d/mdf-1-target/release/osel_timing.exe
bin_for() { case "$1" in mdf0) echo "$B0";; mdf1) echo "$B1";; esac; }
ORDERS=("mdf0 mdf1" "mdf1 mdf0" "mdf0 mdf1")
for spec in "moderate 402" "ubiquitous 401" "mixed 102" "rare 403"; do
  set -- $spec; regime=$1; seed=$2
  for r in 0 1 2; do
    for b in ${ORDERS[$r]}; do
      OSEL_BUILD_LABEL=$(echo $b | tr a-z A-Z) S1C_REPEATS=1 S1C_SWEEPS=5 S1C_ROT=$r "$(bin_for $b)" scale "$regime" "$seed" 10000 "$RAW/timing_${regime}_${b}_rep${r}.json" > /dev/null 2>&1 && echo "timing $regime $b rep$r ok $(date -u +%H:%M:%S)"
    done
  done
done
for r in 0 1 2; do
  for b in ${ORDERS[$r]}; do
    OSEL_BUILD_LABEL=$(echo $b | tr a-z A-Z) S1C_REPEATS=1 S1C_SWEEPS=5 S1C_ROT=$r "$(bin_for $b)" scale mixed 102 100000 "$RAW/timing_100k_mixed_${b}_rep${r}.json" > /dev/null 2>&1 && echo "timing 100k mixed $b rep$r ok $(date -u +%H:%M:%S)"
  done
done
echo MDF_TIMING_DONE
touch /d/mdf_timing_done.flag
