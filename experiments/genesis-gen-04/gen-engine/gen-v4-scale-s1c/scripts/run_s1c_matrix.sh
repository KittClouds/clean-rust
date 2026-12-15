#!/usr/bin/env bash
# GEN-V4-SCALE-S1c decomposition matrix. Sequential, no concurrent load.
# Builds: C0 clean, C1 stage-timed (s1c_timers), C2 work counters (s1c_counters). Each built from the
# same S1c tree into its own target directory.
# Principal dense and sparse regimes: three process-level repeats with rotated build order and rotated
# arm order (S1C_ROT = repeat index), five sweeps per repeat. 100K mixed: see the 100K block.
set -u
ROOTOUT="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-s1c/raw"
B0="D:/s1c-c0/release/s1c_timing.exe"
B1="D:/s1c-c1/release/s1c_timing.exe"
B2="D:/s1c-c2/release/s1c_timing.exe"
bin_for() { case "$1" in c0) echo "$B0";; c1) echo "$B1";; c2) echo "$B2";; esac; }
ORDERS=("c0 c1 c2" "c1 c2 c0" "c2 c0 c1")

# Controls (parity and group-class): one process per build.
for b in c0 c1 c2; do
  "$(bin_for $b)" r23 "$ROOTOUT/r23_${b}.json" && echo "r23 $b ok"
done
for b in c0 c1 c2; do
  "$(bin_for $b)" s01 "$ROOTOUT/s01_${b}.json" && echo "s01 $b ok"
done
for b in c0 c1 c2; do
  "$(bin_for $b)" longprose "$ROOTOUT/longprose_${b}.json" && echo "longprose $b ok"
done

# Principal dense regimes plus rare sparse control: three rotated process repeats per build.
for spec in "moderate 402" "mixed 102" "ubiquitous 401" "rare 403"; do
  set -- $spec
  regime=$1; seed=$2
  for r in 0 1 2; do
    for b in ${ORDERS[$r]}; do
      S1C_REPEATS=1 S1C_SWEEPS=5 S1C_ROT=$r "$(bin_for $b)" scale "$regime" "$seed" 10000 "$ROOTOUT/scale10k_${regime}_${b}_rep${r}.json" && echo "scale10k $regime $b rep$r ok"
    done
  done
done
echo S1C_MATRIX_DONE
