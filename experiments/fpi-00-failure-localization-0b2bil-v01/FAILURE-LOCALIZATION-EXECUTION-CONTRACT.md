# FPI-00 Stage 0B.2B-I-L — Failure Localization Execution Contract

- **Campaign:** `fpi-00-failure-localization-0b2bil-v01`
- **Run ID:** `FPI-00-0B2BI-LOCALIZE-V01`
- **Authorization:** `BOUNDED_ACQUISITION_FAILURE_LOCALIZATION_ONLY`
- **Qualification:** `HOLD`
- **Science Lead:** Scientist 1 | **Operator:** Antigravity

## 1. Mission & Six-Responsibility Localization Scope

Accept Stage `FPI-00-0B2BI-PILOT-V01` (`INSUFFICIENT_ACQUISITION_EVIDENCE`, `HOLD`) intact without re-running or altering its checkpoints, trajectories, or negative receipts. Localize the failure across six computational responsibilities:
1. Implementation and information transport (Gates 00–01),
2. Representational expressivity (Gates 02 & 04–05 `L3`),
3. Retention of support information (Gates 01, 03, & 05–06 `L4`),
4. Readout accessibility (Gate 03 frozen-state probes),
5. Experience-conditioned behavioral execution (Gates 05–07 `L4` & causal `P`),
6. Optimization and developmental generalization (`L3`/`L4` success vs `135`-rule pilot).

## 2. Hard Preserved Boundaries

- **Architectures & Constants:** Exact inheritance of `W64`, `T_within=4`, `8`-slot memory addressing `(27*x0+9*x1+3*x2+x3) % 8`, query-phase freeze, and `ETA_0_DEFAULT = 0.35`, `LAMBDA_P = 0.02`, `Z_MIN_RAW = 0.25`, `Z_SKIP_TOL = 1e-4`, `EPS = 1e-4`, `E_MAX = 4.0`, `P_MAX = 4.0`.
- **No Unapproved Interventions:** Zero changes to plastic update law, no rank regularization, no QR projections, no multi-head `P`, no larger `M`, no probe installation in native inference, and zero broad meta-training campaigns.
- **No Protected Access:** `DEV_CONFIRM_0B2B` (`54` rules) stays completely unmaterialized; all new probes and `L3`/`L4` worlds use strictly authorized `DEV_TRAIN_0B2B` rule IDs.
- **Resource Envelope:** `1,200.0 CPU-s` cap (separate allocation; predecessor margin not transferred), `CUDA_VISIBLE_DEVICES="-1"`, `2` threads, `BelowNormal` (`0x4000`), `<= 2,048 MiB` inc RSS, `>= 2,048 MiB` host avail RAM. Realized total: **`452.547 / 1,200.0 CPU-s`** (`747.453 CPU-s` unused margin), max inc RSS `125.86 MiB` ([LOCALIZATION-RESOURCE-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/fpi-00-failure-localization-0b2bil-v01/LOCALIZATION-RESOURCE-LEDGER.jsonl)).
