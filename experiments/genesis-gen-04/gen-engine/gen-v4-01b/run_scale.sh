#!/usr/bin/env bash
# GEN-V4-01B: run the 15 executed SCALE-DEV-V01 configurations (groups <= 32) on the isolated tree.
# Arguments mirror the registered run records in fob-v4/bench-dev (corpus params and seed).
set -u
BIN="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-v4-01b/target/release/v4_01b_dev.exe"
OUT="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-01b/raw/scale"
mkdir -p "$OUT"
run() {
  local label="$1"; shift
  "$BIN" scale "$label" "$@" "$OUT/$label.json" > "$OUT/$label.log" 2>&1
  echo "$label exit=$?"
}
run S1_docs1k_len64_mixed_g32      1000   64  32 mixed     0.1 0.05 200 101
run S1_docs1k_len64_mixed_g8       1000   64   8 mixed     0.1 0.05 200 101
run S2_docs100k_len64_mixed_g8   100000   64   8 mixed     0.1 0.05 200 103
run S2_docs10k_len64_mixed_g8     10000   64   8 mixed     0.1 0.05 200 102
run S3_docs10k_len512_mixed_g8    10000  512   8 mixed     0.1 0.05 200 201
run S3_docs10k_len1500_mixed_g8   10000 1500   8 mixed     0.1 0.05 200 202
run S4_docs10k_len64_mixed_g32    10000   64  32 mixed     0.1 0.05 200 301
run S4_docs10k_len64_mixed_g8     10000   64   8 mixed     0.1 0.05 200 301
run S5_docs10k_len64_moderate_g8  10000   64   8 moderate  0.1 0.05 200 402
run S5_docs10k_len64_rare_g8      10000   64   8 rare      0.1 0.05 200 403
run S5_docs10k_len64_ubiquitous_g8 10000  64   8 ubiquitous 0.1 0.05 200 401
run S6_docs10k_len64_burst05_g8   10000   64   8 mixed     0.5 0.05 200 501
run S6_docs10k_len64_burst0_g8    10000   64   8 mixed     0.0 0.05 200 501
run S7_docs10k_len64_id05_g8      10000   64   8 mixed     0.1 0.5  200 601
run S7_docs10k_len64_id0_g8       10000   64   8 mixed     0.1 0.0  200 601
echo DONE
