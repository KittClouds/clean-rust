# Stage 0B.2A Executable Experiment Contract (`FROZEN_DEVELOPMENTAL_TRANSFER_ONLY`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01`
- **Expedition:** `0B.2A_FROZEN_TRANSFER`
- **Science Lead:** Scientist 1 | **Operator:** Antigravity
- **Authorization:** `FROZEN_DEVELOPMENTAL_TRANSFER_ONLY` | **Qualification:** `HOLD`
- **Executable Lock Timestamp:** Pre-`DEV_CONFIRM_0B2A` (`Gate 00` verified `2026-12-02`)

---

## 1. Frozen Parent Integrity & Source Contract

- All `34` Stage `0B.1` `.pt` checkpoints verified byte-identical against `PLASTICITY-SELECTION-LEDGER.jsonl` (`all_ledger_file_sha_match: true`, zero slow-parameter mutation; verified by [FROZEN-CHECKPOINT-INTEGRITY-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/FROZEN-CHECKPOINT-INTEGRITY-RECEIPTS.json)).
- Comparator hyperparameters locked identically from Stage `0B.1`: `B3=(gamma=0.95, alpha_obs=0.5)`, `B6=(lr=0.3, l2=0.0)`, `B6b=(lr=1.5, decay=0.02, alpha_obs=0.5)`.
- Both widths (`W64`, `W32`) and both seeds (`20261204`, `20261205`) retained in full. Zero optimizer steps, zero fine-tuning, zero new architectures or eligibility/rank modifications.

## 2. Frozen Confirmation Population & Numerical Tolerances

- **Manifest:** [FRESH-TRANSFER-POPULATION-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/FRESH-TRANSFER-POPULATION-MANIFEST.json) (`12` clusters `dev_confirm_0b2a_c00..c11`, `0` vocabulary overlap across `63` prior words; `3,024` worlds, `207,360` events).
- **Batched vs Serial Tolerance:** `<= 1e-5` max probability delta (`Gate 00` measured `2.98e-07` on `T64`, `4.47e-07` on `T96`, `2.98e-07` on `Lag12`; `100%` hard-decision agreement).
- **Lexical Renaming Canonical Tolerance:** `<= 1e-12` (`Gate 00` measured `0.0`).
- **Bootstrap Procedure:** `12` independent confirmation clusters, `4,000` paired cluster bootstrap resamples, reported separately per seed and width. Primary proper-score endpoint: `clipped_logloss`, reported alongside `tie_aware_acc`.

## 3. Resource Cap & Failure Preservation Gate

- **Authorized Budget:** `2,400.0 CPU-s` total (`CUDA_VISIBLE_DEVICES="-1"`, `2` threads, `BelowNormal 0x4000`, `<= 2,048 MiB` inc RSS, `>= 2,048 MiB` host avail RAM, `<= 1,800 s` wall/phase).
- **Gate 00 Verified Projection:** `Gate 00 = 118.734 CPU-s` + `1/12` full-matrix representative preflight = `102.953 CPU-s` -> projected total **`1,539.49 CPU-s` (`860.51 CPU-s` headroom <= `2,400.0 CPU-s`)**.
- **Serializer & Recovery Lock:** All metric builders, cluster bootstrap routines, causal interventions (`CI-01`, `CI-02a`, `CI-02b`, `CI-09b`, `CI-09c`), and SVD/Gram accumulators exercised end-to-end on `DEV_PREFLIGHT_0B2A` prior to opening `DEV_CONFIRM_0B2A`.
