#!/usr/bin/env bash
# GEN-V4-SCALE-O-SEL-1 timing matrix. Sequential, no concurrent load.
# SEL0 = S1c tree reference build; SEL1 = O-SEL-1 candidate build. Three process repeats with
# rotated build order (ORDERS) and arm order (S1C_ROT), five sweeps per repeat.
set -u
ROOTOUT="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-sel-1/raw"
B0="/d/osel-ref-target/release/osel_timing.exe"
B1="/d/osel-new-target/release/osel_timing.exe"
bin_for() { case "$1" in sel0) echo "$B0";; sel1) echo "$B1";; esac; }
ORDERS=("sel0 sel1" "sel1 sel0" "sel0 sel1")
for spec in "moderate 402" "ubiquitous 401" "mixed 102" "rare 403"; do
  set -- $spec
  regime=$1; seed=$2
  for r in 0 1 2; do
    for b in ${ORDERS[$r]}; do
      OSEL_BUILD_LABEL=$(echo $b | tr a-z A-Z) S1C_REPEATS=1 S1C_SWEEPS=5 S1C_ROT=$r "$(bin_for $b)" scale "$regime" "$seed" 10000 "$ROOTOUT/scale10k_${regime}_${b}_rep${r}.json" && echo "scale10k $regime $b rep$r ok $(date -u +%H:%M:%S)"
    done
  done
done
for r in 0 1 2; do
  for b in ${ORDERS[$r]}; do
    OSEL_BUILD_LABEL=$(echo $b | tr a-z A-Z) S1C_REPEATS=1 S1C_SWEEPS=5 S1C_ROT=$r "$(bin_for $b)" scale mixed 102 100000 "$ROOTOUT/scale100k_mixed_${b}_rep${r}.json" && echo "scale100k mixed $b rep$r ok $(date -u +%H:%M:%S)"
  done
done
echo OSEL_MATRIX_DONE
