# Negative Data & Failure Boundaries (`FPI-SEAM-01G`)

All negative findings, scope boundaries, and rejected hypotheses are preserved without pooling or reinterpretation.

1. **`G00` & `G01` Raw Coordinates Fail Entirely (`0.3275–0.3478`):**
   - Presenting arbitrary rank-5 observations in raw coordinates (`G00`) or simply reordering raw operands basis-first (`G01`) fails across all `4` frozen specimens and both `Hist_K_M11` checkpoints.
2. **`G06` Fixed Scramble Fails Entirely (`0.3218–0.3374`):**
   - Arbitrary invertible `GF(3)` affine scrambling fails completely, confirming canonical unit-basis alignment—not mere bijection invertibility—drives acquisition.
3. **`F-KP` Collapses Under Non-Prefix Ordering (`G02` & `G08`):**
   - Under `G02` (Lex frame, original unscheduled order) and `G08` (Lex frame, shuffled order), `F-KP` drops by **`-44 to -56 pp`** (`0.5521 / 0.4369` on `G02`, `0.5324 / 0.4583` on `G08`, CLL `1.97–2.34 nats`), failing its unscheduled screen cleanly (`Decision B` confirmed: scheduling is essential for `F-KP` under Lex framing).
4. **Joint Strict Intersection (`Lex ∩ Arrival`) Is Sparse (`4 / 648`):**
   - While `Fresh_Geom_648` achieves `67` strict Lex and `62` strict Arrival `TUNE -> TUNE` episodes (`>= 54` threshold), only `4 / 648` episodes satisfy both frames staying in `DEV_TUNE` simultaneously (so cross-frame strict comparison uses those `4` jointly admitted worlds alongside `648` unconditional worlds).
5. **No Claim of Streaming Online or Native Arbitrary Elimination:**
   - `G03` and `G02` buffer all `8` public operands before choosing `t = sorted[0]`, and `F-P` loses ~`3–7 pp` to `F-KP` on `G03` (`0.8970 / 0.9317` vs `0.9948 / 1.0000`, `G03_strong_rescue_Arb108: false` for `F-P` due to `CLL = 0.32–0.43 > 0.15`), while `d` trajectories diverge across valid bases (`||d_G03 - d_G05||_2 ~ 3.73–3.75`).
6. **Failed Attempts Billed Count:** `0` failed script invocations in `FPI-SEAM-01G` (`2 / 2` succeeded, `33.6719 CPU-s` cumulative).
