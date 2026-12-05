#!/usr/bin/env bash
# GEN-V4-01B: final LONGPROSE run and clean timing passes, strictly sequential (no concurrent load).
set -u
ROOT="C:/code land/clean-rust/experiments/genesis-gen-04"
DEV="$ROOT/gen-engine-v4-01b/target/release/v4_01b_dev.exe"
TIM="$ROOT/gen-engine-v4-01b/target/release/v4_01b_timing.exe"
OUT="$ROOT/gen-engine/gen-v4-01b/raw"
mkdir -p "$OUT/timing"
"$DEV" longprose \
  "$ROOT/gen-engine/fob-v4/bench-dev/LONGPROSE_DEV_V01_SECTIONS.json" \
  "$ROOT/gen-engine/fob-v4/bench-dev/LONGPROSE_DEV_V01_SMOKE_QUERIES.json" \
  "$OUT/dev_longprose.json" > "$OUT/dev_longprose.log" 2>&1
echo "longprose exit=$?"
"$TIM" r23 "$OUT/timing/timing_r23.json" > "$OUT/timing/timing_r23.log" 2>&1
echo "timing r23 exit=$?"
"$TIM" scale S2_docs10k_len64_mixed_g8 10000 64 8 mixed 0.1 0.05 200 102 "$OUT/timing/timing_scale_10k_mixed_g8.json" > "$OUT/timing/timing_scale_10k_mixed_g8.log" 2>&1
echo "timing scale mixed exit=$?"
"$TIM" scale S5_docs10k_len64_ubiquitous_g8 10000 64 8 ubiquitous 0.1 0.05 200 401 "$OUT/timing/timing_scale_10k_ubiquitous_g8.json" > "$OUT/timing/timing_scale_10k_ubiquitous_g8.log" 2>&1
echo "timing scale ubiquitous exit=$?"
echo TIMING_DONE
