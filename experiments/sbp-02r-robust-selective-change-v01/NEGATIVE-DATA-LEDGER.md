# Negative Data Ledger (`sbp-02r-robust-selective-change-v01`)

All negative findings, falsifications, and failed gates retained transparently per `EXPEDITION-CONTRACT.md`:

1. **`C2-01` / Candidate Joint Gate Falsified (`0 / 6` DEV Stochastic Conditions):** Across all 6 fresh DEV families (`FAM_A sigma=0..0.15`, `FAM_B rho=0.95`, `FAM_C r=0.12`, `120` paired episodes each), **none** of `R06_directional_cov_penalty`, `R07_robust_socp_strict`, or `R08_robust_socp_soft_fallback` passed all 4 preregistered criteria (`>= 20%` `L_mean` drop, `E_target <= +0.02`, `||u|| <= 1.10x`, `coverage >= -0.02`) relative to `R02_ordinary_ridge`:
   - `R07_robust_socp_strict` hit **`100%` abstention (`coverage = 0.0`)** whenever `sigma >= 0.10`, `rho = 0.95`, or `r = 0.12` at `tau=0.25, ell=0.22` because worst-case Euclidean uncertainty balls become infeasible (`eta * ||u||` saturates `ell`).
   - When feasible (`sigma = 0.0, 0.05`), min-norm SOCP burns allowed protected slack up to `ell = 0.22`, increasing mean protected leakage relative to squared-penalty `R02_ordinary_ridge` (`0.33` / `0.17` vs `0.048` / `0.059`).
   - `R06_directional_cov_penalty` beat `R02` by `51.6%` leakage reduction (`-0.0246`) and `-0.0961` `E_target` at `sigma = 0.0`, yet failed the effort gate (`1.204x > 1.10x` norm) and lost or tied under higher isotropic `sigma >= 0.10`.
2. **`R03_normalized_ridge` Is Not Novel:** Analytic & numerical check (`3.38e-12`) proves `R03` is strictly `u_beta / gain_beta`, amplifying `rho=0.96, lam=0.10` protected leak by `10.98x` vs `R02`.
3. **SBP-02 `D4` (`G08 0.4755`) & `1,024 B` Hybrid `0.7633` Refuted as Measurement Artifacts:**
   - `D4 G08 0.4755` was in-place `V_cur` mutation by preceding mechanisms `G01..G06` in the same loop (isolated clean `G08` gives `0.0`).
   - `1,024 B` sparse `0.3500` included a `+0.0500` `np.argmax(zeros)==0` tie-break hit (`0.3000` repaired); SBP-02's `1,024 B` hybrid illegally consumed `1,504 B`. Under strict `<= 1,024 B` (`992 B`: `16x8` dense + `3` slots), **hybrid accuracy falls to `0.5046`, beaten cleanly by pure `dense_G02` (`1,024 B` = `0.6504`)**!
4. **Online Uncertainty Over-Estimation (`B4`):** `calibrated_online` (`1.35 * sigma_hat + 0.01`) maintained `0.0` violations at the price of cutting coverage (`0.8083 -> 0.4417`); under-specification (`0.4x`) jumped violations to `0.1500`.
5. **Naive Fixed Deadband (`0.25`) Failed Small-Revision Preserving Gate:** Missed `100%` of genuine updates at `||dv|| in {0.08, 0.15}` and `35%` at `||dv|| = 0.25`.
6. **Cache Eviction Stale Resurrection (`Iter2`):** Leaving evicted cache entries un-flushed caused `post_eviction_key0_err = 1.6752` (worse than dense-only `Abl_B = 0.6966`!).
7. **`A3` Recent-Only Public Replay Worsened Unvisited Protection:** Replaying only recent target keys without unvisited key anchoring increased `prot_drift` (`0.2007` vs unanchored `0.1773`), and `A1`/`A2` preserved keys `0,1` by ruining `key 2` (`0.5491`, `0.9294` vs `0.1430`).
8. **`sqrt(T)` Random-Walk Law Did Not Universally Hold:** Even in `uncorrelated_random_walk`, persistent regularized estimator cross-terms drove `alpha = 0.823` (`T=500` cross frac `0.937`), not `0.50`.
