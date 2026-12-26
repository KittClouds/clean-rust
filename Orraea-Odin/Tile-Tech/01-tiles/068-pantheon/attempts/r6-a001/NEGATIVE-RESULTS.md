# PANTHEON-R6-a001 · Negative Results & Honest Boundaries

1. **Raw Bipolar Superposition Collapse (`HOLO_SDM_ONLY`, `ISO_A_SDM_BCH`):**
   Without Walsh-Hadamard orthogonality, both `HOLO_SDM_ONLY` and `ISO_A_SDM_BCH` drop from **`20/20` at `K = 1` to `0/20` for every `K ∈ {2, 3, 5, 8, 16}`**. Adding `BCH64` on top of raw bipolar crosstalk cannot rescue it.

2. **Why `d_healed_all16` Is `0`–`3` Under Single-Frame `±32` Stealth Tamper (`R6-G3`):**
   On a `100%`-full `k = 16` bank with bipolar `{-1, +1}` lanes, adding a single uniform delta `±32` to `frames[0][j]` shifts **every** item's `lanes[j]` by `±2`: items at `+1` flip sign to `-1` (valid in-bounds, uniquely repaired by `BCH64` → `OK_HEALED_ALL`), while items already at `-1` move to `-3` (out-of-bounds, `R6_FLAG_LANE_OOB`, safely refused → `CAUGHT_TAMPER_REFUSED`). Across all `300` attack trials (`coarsen_low4`, `stealth_1lane_32`, `stealth_2lane_32`), both `ISO_C` and `ISO_D` achieved **`100/100` detection and `0` silent wrong**.

3. **`coarsen_low4` on Bipolar `dim = 64` `ISO_B` (`R6-G3`):**
   Zeroing the low `4` bits (`&= ~0x0F`) of frame `0` on `ISO_B` (`dim = 64` bipolar `{-1, +1}`) leaves every item's sign unchanged (`B_sil = 0`), while `ISO_C` and `ISO_D` still detect **`100/100`** (`0` silent wrong) via `R6_FLAG_WV_REM_NONZERO` / `R6_FLAG_LANE_OOB`.

4. **Red-Marker `4`-Lane Adversarial Weight-6 Codeword Miscorrection (`R6-G4`):**
   Injecting `4` bits of a real weight-6 `BCH64` codeword into `4` lanes of `ISO_D` (when all `4` lanes flip sign cleanly inside `{-1, +1}`) triggers **`four_lane_miscorrected = true` (`oob = false`)**, honestly documenting the exact `t = 2` BCH64 decoding ceiling. By contrast, `50/50` random `3`-lane stealth tampers were safely refused (`CAUGHT_TAMPER_REFUSED`, `0` silent wrong).

5. **Host & Review Caveats:**
   Microbenchmark p50/p95 latencies (`141–1,477 ns`) were measured on a shared desktop host and are reported for orientation only. This run is `proposed` / `HOLD` / `ai_only_self_audit`.
