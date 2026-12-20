# FPI-00 Stage 0B.2B-I-G — Negative Data, Limitations & Resource Ledger

## 1. Scientific Negative Findings & Scope Boundaries (`FPI-00-0B2BI-COORDINATE-V01`)

1. **Non-Streaming Buffering Requirement (`Gate 03`):** `G1_lex_canonical` requires full advance visibility into all `8` support operands `{x_0..x_7}` (`streaming_online_preserved: false`), and explicitly executes `4 x 4` `GF(3)` geometric matrix inversion inside the adapter (`<= 36 B` frame state).
2. **Population Shrinkage Under Firewall (`Gate 04`):** Auditing `108` `TUNE_R` episodes under `G1` excludes `29` episodes (`13` `DEV_PREFLIGHT`, `16` sealed `DEV_CONFIRM`), leaving `79` authorized (`61` `TUNE->TRAIN`, `18` strict unseen `TUNE->TUNE`), and `41` across the `G0/G1/G2` intersection (`33` `TRAIN`, `8` `TUNE`).
3. **Strong Basis-Choice & Presentation Sensitivity (`Gate 09`, `Decision C`):** Changing lawful public frames (`G1` vs `G3`) yields only `44.43%` (`s20261204`) and `40.34%` (`s20261205`) query hard agreement (`TV = 0.2972 / 0.2404`), and fixed-frame support order permutation yields `TV = 0.0691 / 0.0703` (`hard_agree = 67.6% / 60.5%`). Furthermore, transformed accuracy plateaus around `57%–60%` (`joint_omega = 34%–39%` vs exact `100%` oracle), confirming canonical slot interference/order decay remains unresolved.
4. **Marginal Pushforward Failure (`Gate 07`):** Factorizing induced `x`-space marginals diverges from true `243`-rule joint pushforward by `0.5856 / 0.6352` probability units.
5. **Predecessor `0B.2B-I-CM` Noncompliant Host-RAM Breach Reconciled (`Gate 00`):** Documented `739.55 MiB < 2,048 MiB` excursion at `Fit_R_M01_s20261204` (`COMPOSITIONAL-PREDECESSOR-RECONCILIATION.md`).

## 2. Execution Resource Ledger ([RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-coordinate-bridge-0b2big-v01/RESOURCE-LEDGER.jsonl))

- **Failed Dev Attempt 1:** `run_0b2big_eval.py` asserted exact `0.0` float32 equality on an `8`-episode slice vs `79`-episode batched BLAS evaluation (`assert meta_parity_diff == 0.0` tripped on `K_M10_s20261205` BLAS roundoff `~6e-8` -> relaxed cleanly to `< 1e-6`, `0.0` observed on `K_M11`) — billed conservatively **`7.0 CPU-s`**.
- **Clean Execution:** Gates `00–04` (`0.9219 s`) + all `16` frozen checkpoint evals (`~29.97 s`) = `30.8907 CPU-s` clean + `7.0 CPU-s` billed failed dev = **`37.8907 / 600.0 CPU-s`** total (`562.1093 s` unused), `max_inc_rss = 38.26 MiB`, **`min_avail_ram = 6,963.68 MiB >= 2,048 MiB`** (`all_phases_resource_compliant = true`).
