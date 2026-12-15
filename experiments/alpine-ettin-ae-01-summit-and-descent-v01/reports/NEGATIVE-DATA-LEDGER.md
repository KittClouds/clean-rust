# NEGATIVE-DATA-LEDGER · AE-01

Honest documentation of all failed hypotheses, regressions, and deficits encountered in AE-01:

1. **Flat Neural `shuffled_correspondence` Invariance Deficit (`AE-NC15`):**
   - While `ExactS0` drops from `1.000` (`full`) to `0.250` (`shuffled_correspondence`), all flat `W64` neural specimens (`S1..S4`) retained near-identical aggregate accuracy (`0.3484` full vs `0.3472` shuffled_corr on `S3_FPI`) and even with `typed_role_slots` (`0.4038` full vs `0.4038` shuffled_corr). Causal cause: additive support pooling (`sup_fuse([txt, init_pool, trans_pool])`) lacks explicit multiplicative `(verb_key ⊗ transition_delta)` associative storage (`AF06/AF07`).
2. **Unseen L1 Composition Collapse on `AE-CONFIRM`:**
   - Across `250` unseen composite skeletons in `AE-CONFIRM`, every neural family collapsed (`L1 = 0.044 – 0.088`) compared to `AE-DEV` (`0.22 – 0.365`) and `ExactS0` (`1.000`), confirming failure of out-of-skeleton compositional generalization (`AF08`).
3. **`W32` Capacity Floor Collapse:**
   - Reducing hidden width from `W64` to `W32` collapsed `AE-SELECT` accuracy across all four families (`S1_GRU: 0.1937`, `S2_CMM: 0.1962`, `S3_FPI: 0.2013`, `S4_PLASTIC_CTM: 0.1925`, `L0 = 0.084–0.126`, `L1 = 0.045`).
4. **Additional Internal Ticks (`T=8`) Degrade L2 (`AE-H06`) & `EX8` Clock-II Drift:**
   - Increasing ticks from `T=1 -> T=8` degraded `S4_PLASTIC_CTM` `AE-SELECT` (`0.3597 -> 0.3409`, `L2: 0.352 -> 0.320`) and `S3_FPI` (`0.3409 -> 0.3371`). Under repeated unguarded `EX8` ticks (`H=32`), `S1_GRU` dropped `-16.67 pp` (`0.625 -> 0.4583`) and `S4` dropped `-4.17 pp` (`0.625 -> 0.5833`).
5. **`EX3` Noisy Corroboration Sensitivity & `EX6` Drift (`S3_FPI / S3_SEAM`):**
   - `S3_FPI` and `S3_SEAM` degraded from `0.6667` (`H=0`) to `0.5833` (`H=32`) under noisy `EX3` corroboration and `0.625` under `EX6` semantic drift.
6. **Sequential Forgetting & Distractor Entity Sensitivity (`S4_PLASTIC_CTM`):**
   - In `A -> B -> C`, `S4_PLASTIC_CTM` (`S4-GUARDED`) lost `-10.0 pp` on task `A` (`0.75 -> 0.65`) after acquiring `B`; on `n=6` distractor entities (`AE-STRESS`), `S4` dropped to `0.2344` vs `S2/S3_SEAM` `0.3125`.
7. **Benchmark Host CPU Load (`PROVISIONAL_PARTIAL_ISOLATION`):**
   - 3-process CPU timing benchmark ran at `median_host_cpu_busy_pct = 55.0%` (`> 15.0%` quiet-host threshold), so timing figures carry provisional partial-isolation status.
