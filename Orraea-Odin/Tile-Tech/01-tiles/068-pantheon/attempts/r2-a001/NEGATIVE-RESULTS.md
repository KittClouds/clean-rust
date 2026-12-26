# PANTHEON-R2-a001 · Negative Results & Honest Boundaries

1. **Red-Marker Negative Control — Uncentered Rigid `+1500` Global Shift (`R2-G4`):**
   Applying a pure `+1500` translation to all `1,024` points (zero relative cluster mixing) triggers **`665` false cross-ball relocations**, **`tide.work = 5,424,287`**, and **`R2_FLAG_RIGID_FALSE_TRIG = true`**. Restoring the mean-centered frame yields **`crossings = 0`**, **`tide.work = 0`**. Downstream callers MUST mean-center before calling `r2_track_moves` if rigid translations are expected.

2. **`2-means` Split vs Box-Midpoint Router Mismatch (Caught During Bring-Up):**
   In the first run, initializing `st.ball_of[i]` from `tree.addrs[i]` (computed by `genesis_build`'s 2-means centroids) while `r2_track_moves` routed against box-midpoint centers caused **`187` spurious self-crossings (`tide.work = 2,271`)** even at zero point displacement. Initializing `st.ball_of[i]` via `r2_assign_nearest_ball` (and initializing `Tide` supply/demand from `st.ball_of`) eliminated this completely (`0` crossings, `0` work).

3. **`G1` Calibrated `W_1` Rank Concordance (`79.6%` vs `85%` Target):**
   `YGG_CAL_TIDE` (`79.6%`) strongly outperformed both `YGG_UNIF_TIDE` (`59.1%`) and `RAW_ID_TIDE` (`59.1%`, **`+20.5 pp`**) with `plan_mismatches = 0`, but landed `5.4 pp` shy of the `85%` target because integer `par_r - my_r` edge weights compress diagonal/boundary distances in 16D relative to exact pairwise Euclidean centroid distances.

4. **`G2` Phase 4 Ratio (`0.318×` vs `0.30×` Target):**
   `ISO_D_TIDE_RENT_PROBE` beat every other arm overall (**`0.461× <= 0.50×`**, **`0 / 12,288` exact errs**, **`Ph3 = 1.040× <= 1.08×`**, **`7/8` resurrections**). On `Ph4`, it landed at `0.318×` (`+0.018×` above `0.30×`) due to the single full `genesis_build` resurrection cost at epoch `36`.

5. **Host & Review Caveats:**
   Microbenchmark p50/p95 timings were captured on a shared desktop host and are reported for orientation only. This run is `proposed` / `HOLD` / `ai_only_self_audit` (no independent human adjudication).
