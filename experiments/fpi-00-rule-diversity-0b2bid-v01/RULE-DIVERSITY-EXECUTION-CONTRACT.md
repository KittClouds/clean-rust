# FPI-00 Stage 0B.2B-I-D — Rule Diversity Execution Contract

- **Campaign:** `fpi-00-rule-diversity-0b2bid-v01`
- **Run ID:** `FPI-00-0B2BI-DIVERSITY-V01`
- **Authorization:** `BOUNDED_RULE_DIVERSITY_AND_CURRICULUM_DEVELOPMENT_ONLY`
- **Qualification:** `HOLD`
- **Science Lead:** Scientist 1 | **Operator:** Antigravity

## 1. Mission & Scope

Test whether gradual exposure to nested rule diversity (`S2 c S6 c S18 c S54 c S135`, strictly inside authorized `DEV_TRAIN_0B2B`) enables the unchanged `PlasticCTM_FastP_T4_W64` mechanism to transition from selecting among offline-trained rules (`L4` `99.9–100%`) to acquiring unfamiliar held-out `GF(3)^4 -> GF(3)` affine operations from support experience alone.

## 2. Locked Schedules & Preserved Boundaries ([MATCHED-TRAINING-SCHEDULE-LOCK.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-rule-diversity-0b2bid-v01/MATCHED-TRAINING-SCHEDULE-LOCK.json))

- **Architecture:** Unchanged `PlasticCTM_FastP_T4_W64` (`W64, T_within=4, 8-slot M, 512 P (256 active ctx0 / 256 inactive ctx1), ETA_0_DEFAULT=0.35, LAMBDA_P=0.02, AdamW lr=3e-3, wd=1e-4, clip=2.0`). Zero `P0` training, zero update-law edits, zero rank interventions.
- **Seeds & Initialization Parity:** `20261204`, `20261205`; matched identical initial slow parameter tensors across `D0`, `D1`, and `D2` within each seed.
- **Six Principal Fits (`600` updates x `batch=36` = `21,600` episodes each):**
  - `D0` (Progressive curriculum): `120` updates each across `S2 -> S6 -> S18 -> S54 -> S135`.
  - `D1` (Exposure-matched shuffled): **exact same `600` batches** permuted deterministically (`Counter(rules)` verified identical to `D0`). Isolates ordering within a shared multiset.
  - `D2` (Direct `S135` uniform): `600` updates uniform over all `135` authorized `TRAIN` rules (`min_freq 123–134, max_freq 188–196` vs `D0/D1 min 16–18, max 3223–3255`).
- **Fixed Evaluation Milestones:** Updates `120, 240, 360, 480, 600`, with fixed `update_600` designated as primary schedule endpoint (zero adaptive fitting on TUNE).
- **Non-Disclosure Boundary:** `DEV_CONFIRM_0B2B` (`54` rules) strictly unmaterialized and untouched.
- **Resource Envelope:** `<= 2,400.0 CPU-s` cap (`CUDA_VISIBLE_DEVICES="-1"`, `2` threads, `BelowNormal`), `<= 2,048 MiB` inc RSS, `>= 2,048 MiB` host avail RAM. Pre-fit benchmark projected `1,740.38 CPU-s` inclusive of `320.0 CPU-s` billed honestly for cancelled `task-3582`.
