# Historical Scientific Addendum (`SBP-02` & `SBP-02R`)

Prepared per Stage 0.4 and `note_e42eae2783dd405b` (`FIREFLY IV` independent disposition) without re-running historical geometry campaigns:

1. **Broadened `SBP-02` Temporal Harness Warning (`D1`, `D2`, `D4`, `D5`):**
   - `SBP-02` ([exp01_worlds_cd.py](file:///C:/code%20land/clean-rust/experiments/sbp-02-atlas-selective-change-v01/src/exp01_worlds_cd.py#L267-L324)) initialized `V_cur` outside the `for mk in mechs:` loop and mutated `V_cur[:, tgt] = v_req` in-place while reusing RNG streams inside the loop. Additionally, `G01_naive_additive` and `G02_ordinary_delta` executed identical update lines (`305-308`) on `D1..D5`.
   - **Scope Ruling:** ALL cross-arm causal claims from `SBP-02` `D1`, `D2`, `D4`, and `D5` are treated as invalidated; valid trajectory comparisons must initialize independent copies `V_init.copy()` per comparator and measure drift relative to each arm's own initial functional readout `M_init @ K_clean`.

2. **Correction of Normalized-Ridge Typo in `SBP-02R` Handoff Q5 / `CE2R-01`:**
   - In `SBP-02R` `stage_b_robust.py` `B1` (`two_key_closed_form_rho096_lam010` at `rho=0.96, lambda=0.10`), exact math and code verify:
     - `E_target`: `0.3814147 -> 0.0000000`
     - `u_beta` neighbor leak: **`0.3328710`** (`lambda*rho / ((1+lambda)^2 - rho^2) = 0.096 / 0.2884`)
     - `u_c = u_beta / gain_beta` neighbor leak: **`0.5381166`** (**`1.6166x`** scaling multiplier)
   - `SBP-02R` `SCIENTIST-HANDOFF.md` Q5 and `CE2R-01` mis-transcribed `0.332871 -> 0.538117` (`1.6166x`) as `0.03229 -> 0.3547` (`10.98x`). The analytic `0.3328710 -> 0.5381166` (`1.6166x`) values are governing.

3. **Uncertainty-Misspecification Multiplier & Coverage Reconciliation (`B4`):**
   - `SBP-02R` `UNCERTAINTY-CONTRACT.md` initially drafted `(0.5x, 1.8x)` misspecification multipliers, whereas frozen code `stage_b_robust.py` executed **`(0.4x, 1.9x)`** (`misspecified_under_0.4x`: `15.0%` violation; `misspecified_over_1.9x`: `0.0` coverage, conditional risk **undefined**, never zero). Both contract discrepancy and undefined conditional risk at zero coverage are explicitly recorded here.

4. **Unit Clarification on Scalar Constraint `ell` vs Vector Norm Leakage `L_max`:**
   - `R07_robust_socp` constrained scalar normalized response `|u^T k_i| <= ell = 0.22`, whereas `L_max = ||Delta M k*_i|| = ||dv_est|| * |u^T k*_i|`. Because unit-target revision vectors have `||dv_est|| ~ 1.4-1.8`, scalar response `<= 0.22` corresponds to `L_max ~ 0.40` (accounting for `R07` raw `L_max = 0.406841` at `sigma=0` without violating its scalar constraint).

5. **Inferential Clustering (`N = 120` Episodes) & `A4` Memory Cost:**
   - `H06R` query-level sample sizes (`2,400 = 120 x 20`) are clustered within `N = 120` independent episodes; all `SBP-03` tests run episode-level paired inference (`N = 120`).
   - `A4_selective_anchor_retraction` (`3,840 B` vs `A0` `1,664 B`: `+2,176 B`, `2.31x`) carries an unmatched byte footprint and does not claim fixed-byte dominance.

6. **Preserved Parent Anchor Digests (`6` files):** Verified untouched (`0` modifications across `SBP-00..SBP-02R`).
