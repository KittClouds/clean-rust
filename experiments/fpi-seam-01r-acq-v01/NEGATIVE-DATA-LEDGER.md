# Negative Data & Honest Failure Ledger (`FPI-SEAM-01R`)

## 1. Empirical Negative Findings Preserved Verbatim
1. **Horizon Rescue Alone Fails (`Decision A` Rejected):**
   - Extending `F-S` (`s04/s05`: `0.3391 / 0.3235` on `Arbitrary_108`, `0.3281 / 0.3252` on `Canon_Basis_108`) and `J-S` (`0.3044 / 0.2975` on `Arbitrary_108`) from `300` to `600` updates produced zero liftoff (`F_S u600-u300 = +0.0023 / -0.0012`).
2. **Dense Query Supervision Alone Fails on Arbitrary Support (`Decision B` Not Supported Broadly):**
   - `F-D` (`s04/s05`: `0.3299 / 0.3484` on `Arbitrary_108`, `0.3171 / 0.3553` on `Canon_Basis_108`) and `J-D` (`0.2917 / 0.2951`) stayed at chance. Only canonical prefix `F-KD` showed single-seed asymmetric partial liftoff (`0.4780` on `s20261205` vs `0.3391` on `s20261204`), insufficient for the two-seed Gate 13 screen.
3. **Failure to Generalize to Arbitrary Rank-5 Support or Strict `G1` Coordinates:**
   - **Every** arm — including `F-P` and `F-KP` (`0.89–1.00` on canonical populations!) — failed on `Arbitrary_108` (`0.32–0.35`) and `Coord_G1_108` (`0.30–0.34`). Thus **`SEAM-01R` achieves Canonical Acquisition Support, NOT Broad Acquisition Support**.
4. **Order Sensitivity Between `F-KP` and Unordered `Hist_tune_K_108`:**
   - `F-KP` hits `1.0000` (`s04/s05`) when support starts with `(0,0,0,0)` anchor followed by `{e0..e3}`, yet drops to `0.5260 / 0.4606` when those exact basis points are shuffled inside 8 observations (`Hist_tune_K_108`), whereas shuffled-canonical `F-P` preserves `0.7755 / 0.8987` on `Hist_tune_K_108`.
5. **Family `J` Fails Unseen-Rule Generalization (`Decision E` Rejected):**
   - `J-P` improved modestly on its own `DEV_TRAIN` rules (`0.4141 / 0.4366`), yet remained at chance across all `DEV_TUNE` populations (`0.2940–0.3148`) and on determined `Coupled_RowSpan_Split` queries (`0.3148`).

## 2. Failed Script Attempts Honest Billing (`2 / 6` Total Attempts)
- Attempt #1 (`Gates00_06_08_09_Prep_Anatomy_Preflight`, `2.1875 CPU-s`): `TypeError: integers() got an unexpected keyword argument 'replace'` on `rng_tr_eval.integers(...)`. Fixed and succeeded cleanly on Attempt #2 (`10.7656 CPU-s`).
- Attempt #5 (`Gate17_Full_16Fit_Independent_Verifier`, `4.8281 CPU-s`): off-by-offset byte slice corrupting payload instead of `"FVAL"` header in test #3 (`3_bad_validator_magic_rejected`). Fixed offset `[134:138]` and passed `10 / 10` on Attempt #6 (`5.5469 CPU-s`).
- **Total Billed CPU:** **`662.6563 / 1,800.0` CPU-s** (`1,137.3437 s` headroom remaining); `all_win32_dll_threadpools_le_2: true`.
