# FPI-00 Stage 0B.2B-I-L — Negative Data, Failures & Resource Ledger

## 1. Negative Empirical Findings in `FPI-00-0B2BI-LOCALIZE-V01`

1. **`P0_MatchedFixedP_W64` Fails `L4` Sequential Positive-Control Screen (`Outcome C`):** Despite hitting `100.0%` on fixed `L3`, `P0` scored `0.66927` (`s20261204`) and `0.56250` (`s20261205`) on paired `L4` (screen `>= 0.75`), whereas `A0_indep` reached `0.91580` / `0.66753`. Localizes `P0`'s vulnerability to sequential `0.5*M_old + 0.5*obs_v` erosion during query execution (avoided by `P1`'s query-frozen `P`).
2. **Predecessor Frozen-State Linear Ridge Probes Fail Above-Chance Decoding (`Gate 03`):** Across all `8` predecessor checkpoints (`best_tune` & `ep8`) and all `7` state subsets (`h`, `M`, `P` combinations), rule-held-out `5`-fold CV and `DEV_TUNE` derived query accuracy remained near chance (`0.302–0.357` coef / `0.319–0.368` derived query acc vs `0.320–0.349` withheld/shuffled controls), showing the failed `135`-rule run did not store linearly decodable out-of-distribution affine coefficients.
3. **Stratified Non-Collided Buckets (`occ=1`) Still Fail in Predecessor Checkpoints (`Gate 01`):** Clean single-write buckets (`0.3097–0.3674`) showed no breakout on `DEV_TUNE`, ruling out bucket-collision noise as the sole blocker in Stage `0B.2B-I-P`.

## 2. Operational & Billing Accounting ([LOCALIZATION-RESOURCE-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/fpi-00-failure-localization-0b2bil-v01/LOCALIZATION-RESOURCE-LEDGER.jsonl))

- **Billed Development Bugs (`4.0 CPU-s` estimated):** Two immediate startup failures inside initial `run_0b2bil_gate00_04.py` testing: (a) reversed argument order `(8, 5)` in `generate_support_points_exact_rank(target_rank, num_support)`, (b) `retain_grad()` called on `requires_grad=False` tensors (`P0` unused `Pb` / frozen eval params). Both fixed before Gate 01–04 completed cleanly.
- **Measured Clean Execution (`448.547 CPU-s`):** Gate 00–04 (`82.406s`) + `8` Gate 05–08 microfits & causal evals (`45.375 + 47.109 + 40.406 + 45.625 + 40.641 + 46.016 + 41.406 + 46.141` + harness overhead = `366.141s` phase 2).
- **Cumulative Total:** **`452.547 / 1,200.0 CPU-s`** (`747.453 CPU-s` unused). Predecessor `645.717 CPU-s` kept completely separate (`585.670s` measured + `60.0s` conservative failure estimates + `0.047s` delta).
