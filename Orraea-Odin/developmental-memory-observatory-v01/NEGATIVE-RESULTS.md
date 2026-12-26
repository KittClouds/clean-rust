# DMO-00A Negative & Partial Results (Preserved First-Class)

Per charter gate `G7`, negative, partial, tradeoff, and threshold-blind results are retained without tuning them away.

1. **`M9` `D5_CONTRA_SENS` was effectively threshold-blind (`fid_dev = 74`, `ABR = 57,929` vs `D0 = 57,929`, `HELD = 79,443` vs `D0 = 79,444`):**
   - Root cause: surprise incremented only when `|obs * 1,000,000 - p_ppm| > 600,000` (with `-1` decay otherwise). Because `p_ppm` begins near `500,000` ppm (due to `D0`'s heavy prior `n = 200`), even a step to `p* = 230/256 ≈ 0.898` leaves `|obs - p| ≈ 0.50 < 0.60`, so `surp_acc` never fired on `E_ABRUPT` and barely fired on `E_RECURRING` (`101,351` vs `101,441`).
   - Implication: naive per-sample residual thresholds fail to detect regime shifts precisely when a heavily regularized prior pins `p` near `0.5`. Left unmodified in `a001`; any sequential CUSUM/run-length repair belongs in a future attempt (`a002`).

2. **`M9` Stationary Variance Tax (no free lunch across regimes):**
   - Every arm that decisively beat `D0_ORIG_200` on nonstationary shifts paid a substantial error penalty on `E_STATIONARY`:
     - `D3_FIXED_ALPHA`: `25,697` vs `3,083` (`8.33×` worse on stationary), while `3.18×` better on `E_RECURRING` and `2.89×` better on `E_HELDOUT_MIX`.
     - `D4_FORGET_DECAY`: `14,461` vs `3,083` (`4.69×` worse on stationary), while `3.97×` better on `E_ABRUPT`.
     - `D1_REDUCED_8`: `9,212` vs `3,083` (`2.99×` worse on stationary) and `34,913` vs `32,493` (slightly worse on `E_GRADUAL`), while beating `D0` on `E_ABRUPT`, `E_RECURRING`, and `E_HELDOUT_MIX`.
   - Conversely, `D2_INCREASED_800` won `E_STATIONARY` (`1,100`) and paid the highest cost on `E_ABRUPT` (`69,201`).

3. **`M6` Non-Uniqueness of Blind Alignment (`exact_g = false`, `equiv_sz = 4`):**
   - Blind conjugation discovery recovered a representative `G_hat != G_true` that still achieved `8/8` behavioral accuracy because `M` is a $3 \times 3$ Jordan block over $\mathbb F_2$ with centralizer order `4`. Exact internal coordinate identification is fundamentally unidentifiable from manifest input-output conjugation alone when `|C_{GL}(M)| > 1`.

4. **`M6` Initial Comment Error & `G_true` Singularity (caught during preflight/testing, repaired before sealing):**
   - Initial `G_true = 0b110_011_101` had `det = 0` over $\mathbb F_2$ (`r0 ^ r1 ^ r2 = 0`), causing `gf2_mat_inv` to return `false` (`0/8` accuracy). Replaced with invertible `0b111_011_101`.
   - Initial comment labeled `M = 0b110_001_010` as an irreducible cubic (`|C| = 7`); independent GF(2) check proved `M` is a single $3 \times 3$ Jordan block `(x+1)^3` with `|C| = 4`. Comment corrected; exact Odin measurement `equiv_sz = 4` stood unmodified.

5. **`M2` `eq_pred_learners_128` Full-Reachable Output Count (`k0 = 129`, not `1`):**
   - Because all `128` distinct post-update states are reachable from state `0` via `u = 1`, the full reachable FSM has `129` `k=0` output classes (`1` shared pre-state output `0` + `128` distinct post-update outputs) and `256` classes at `k=1` (rather than `[1, 128]`). Pre-update cohort `0..127` still exhibits the exact `1 -> 128` (`0 -> 7` bit) split at `k = 1`, verified by witness `(s0, s1, k=1)`.

6. **First-Run `delayed_divergence` Metric Conflation (repaired before sealing):**
   - Before repair, `delayed_divergence` checked `sr.wit_k` (earliest split of *any* pair in the FSM, almost always `1`) and returned `found = false`. Repaired to track `sr.stab_horizon` (the true stabilization horizon where refinement stops producing new classes), finding `stab_horizon = 4` on `seed = 850d3ff52d32b830`.
