#!/usr/bin/env bash
# GEN-V4-SCALE-S1c 100K mixed preflight with process-level rotated repeats (three per build, five sweeps).
set -u
ROOTOUT="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-s1c/raw"
B0="D:/s1c-c0/release/s1c_timing.exe"
B1="D:/s1c-c1/release/s1c_timing.exe"
B2="D:/s1c-c2/release/s1c_timing.exe"
bin_for() { case "$1" in c0) echo "$B0";; c1) echo "$B1";; c2) echo "$B2";; esac; }
ORDERS=("c0 c1 c2" "c1 c2 c0" "c2 c0 c1")
for r in 0 1 2; do
  for b in ${ORDERS[$r]}; do
    S1C_REPEATS=1 S1C_SWEEPS=5 S1C_ROT=$r "$(bin_for $b)" scale mixed 102 100000 "$ROOTOUT/scale100k_mixed_${b}_rep${r}.json" && echo "scale100k mixed $b rep$r ok $(date -u +%H:%M:%S)"
  done
done
echo S1C_100K_DONE
