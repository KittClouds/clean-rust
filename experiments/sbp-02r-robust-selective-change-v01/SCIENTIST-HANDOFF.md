# Scientist Handoff (`SBP-02R · The Ridge of Selective Stability`)

- **Campaign:** `sbp-02r-robust-selective-change-v01` (`INDEPENDENT_EXPLORATORY_RESEARCH`, `Qualification: HOLD`)
- **Parent:** `SBP-02` (`research:run:sbp-02:firefly3:20261201T2302Z`), verified untouched (`9/9` anchor SHA-256 unchanged).
- **Instrument Tests:** `test_sbp02r_instruments.py` passed `5/5`; all Stage A/B/C runs executed CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), `<= 2` threads, `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`).

---

## Direct Answers to All 22 Section 17 Scientist Handoff Questions

1. **Exact root cause of `G08` `D4` (`0.4755` protected drift with `0` no-op/target error):**
   Replaying [exp01_worlds_cd.py](file:///C:/code%20land/clean-rust/experiments/sbp-02-atlas-selective-change-v01/src/exp01_worlds_cd.py#L266-L291) reproduced `0.47546`. `V_cur` was initialized once per episode and mutated in-place (`V_cur[:, tgt] = v_req`) across prior mechanisms `G01..G06` before `G08` started; `G08` copied already-corrupted `V_cur` (`diff_v_shared_vs_v_init = 16.93` at `step=0`), making internal slot deltas `0.0` while `aft - V_init` measured inherited dense corruption (`0.47546`).
2. **Difference between explicit zero-increment (`dv=0`) and unchanged-value replacement in `G08` on clean isolated state:**
   With isolated fresh `V_init.copy()`, both clean `explicit_zero_increment_noop` and `unchanged_value_replacement_sp_v` recorded `final_target_err = 0.0`, `protected_drift_2_11 = 0.0`, and `noop_err = 0.0` at `sigma = 0.05` (`0/1500` write misroutes).
3. **Why `1,024 B` sparse scored `0.3500` vs `6/20 = 0.3000`, and `8,192 B` completion:**
   Missing evicted items returned `np.zeros(16)` (`line 420`), making `cb @ zeros == 0`; `np.argmax(zeros)` always picked index `0` (`+1/20 = +0.0500` hit -> `0.3500`). Repaired unknown-abstain scores `0.3000` (`1,024 B`), `0.6000` (`2,048 B`), `1.0000` (`4,096 B` & `8,192 B`).
4. **Full accounting including codebook, address tables, metadata, temp solver memory, and strict caps (`H06R`):**
   Every arm shares `1,280 B` codebook; SBP-02's `1,024 B` hybrid illegally used `1,504 B`. Strictly capped inside `<= 1,024 B` (`992 B` = `16x8` dense `512 B` + `3` cache slots `480 B`), `hybrid_strict_budget` drops to **`0.5046`**, beaten by `dense_G02` (`1,024 B` = **`0.6504`**); `hybrid` leads at `2,048 B` (**`0.8083`** vs `0.6558` dense / `0.6000` sparse), and `sparse` leads at `4,096/8,192 B` (**`1.0000`**).
5. **Sherman-Morrison normalized-ridge identity & leakage impact:**
   Max discrepancy between `u_c = Q^-1 k / (k^T Q^-1 k)` and `u_beta / (k^T u_beta)` across `(d, m, beta)` was **`3.38e-12`**. At `rho=0.96, lam=0.10`, normalization shrinks `E_target` to `0.0` at the price of scaling protected neighbor leakage from `0.03229` to `0.3547` (`10.98x`).
6. **Exact necessary norm bound validation across all 6 geometric regimes (`B2`):**
   `6/6` passed (`||u|| >= max(0, 1 - tau - sum|c_i|ell_i)/||r_j||`), verifying exact-infeasible/approx-feasible (`r=0 -> min_norm=0.75`), excessive effort (`r=0.015, lb=59.57 > U_max=5.0 -> INFEASIBLE`), strictly loose lower bound (`lb=1.2662 < min_norm=1.2838`), and pairwise-cos blindness (`max |cos|=0.3536, r=0 -> INFEASIBLE`).
7. **Convex Euclidean uncertainty-ball SOCP performance & adversarial soundness (`B3`, `B5`):**
   Exact pure-NumPy `float64` Lorentz-cone barrier SOCP passed `0` worst-case corner violations on every `FEASIBLE` point and returned certified `gamma* > 0` `INFEASIBLE` proofs whenever balls overlapped (`||k0 - k1|| <= 2*eta`, `tau + ell < 1`).
8. **Uncertainty calibration & misspecification boundaries (`B4`, 120 eps/regime):**
   `known_bound_public` and `calibrated_online` maintained **`0.0000`** bound violations (`coverage = 0.8083` and `0.4417`); `0.4x` under-estimation caused **`0.1500`** violations (`L_max = 0.3655`); `1.9x` over-estimation caused **`1.0000`** abstention (`coverage = 0.0`).
9. **Stage B `R00..R10` stochastic comparison & `C2-01` hypothesis verdict:**
   **`C2-01` falsified as general dominance (`0/6` passed joint candidate gate over `R02_ordinary_ridge`).** `R07` abstained `100%` once `sigma >= 0.10` or `rho = 0.95`; `R06` improved leakage by `51.6%` at `sigma=0.0` (`-0.0246`) while spending `1.204x` norm (`> 1.10x` gate).
10. **CE-09 `0.9899` vs `0.7071` & true twin-history equivalence (`A3`):**
    `0.989949 = sqrt((1 + 0.96)/2)` from correlated keys (`rho=0.96`), vs `0.707107 = sqrt(1/2)` orthonormal. Verified true `TV=0` twin-history fixture enforces `0.50` always-commit Bayes error (`0.0` error when deferring ambiguous twins).
11. **Temporal scaling & covariance decomposition across `T=1..500` (`C1`, `C2`):**
    `E||D_T||^2 = sum E||eps||^2 + 2 sum <eps_s, eps_t>` held with `0.0` residual. Scaling exponents `alpha` over `T=10..500`: `0.8985` (`systematic_directional_bias`, `T=500` cross frac `0.9732`), `0.8230` (`uncorrelated_random_walk` with persistent state), `0.2145` (`closed_loop_state_feedback`, negative cross frac `-1.7346`).
12. **Fixed noisy probe vs true key readout drift (`C1`):**
    Consistently distinct (`uncorr T=500`: true readout `0.8772` vs noisy probe `1.2858`; closed-loop converges `0.1099` vs `0.1103`).
13. **One-event disposable shadow vs cumulative `T=50` closed-loop trajectory & reversal (`C3`):**
    On identical `S_0`, cumulative `T=50` drift exceeded 1-step by `1.7466x` (`R04: 0.0472 -> 0.0825`) and `1.2401x` (`R02: 0.3030 -> 0.3758`); reversal cleanly separated old-map displacement (`R02: 1.5679`, `R07: 1.7314`, `R04: 2.0417`) from new-map error (`R02: 0.4906`, `R07: 0.3281`, `R04: 0.0730`).
14. **Naive fixed deadband vs small legitimate revisions (`C2-02`):**
    Fixed `0.25` deadband blocked `100%` of genuine updates at `||dv|| = 0.08, 0.15` and `35%` at `0.25`. Calibrated `1.5*sigma` gating reduced `0.15` missed updates to **`0.0000`** (`noop_drift = 0.0`), leaving `0.8167` misses only deep inside noise (`0.08`).
15. **`Iter2` causal component ablations (`120` DEV episodes):**
    `no_deadband` raised `noop` (`0.0 -> 0.0570`); `no_residual_cache` spiked `E_target` (`0.0 -> 0.6955`) & `collinear_leak` (`0.0 -> 0.5726`); `wrong_address_stress` induced `0.0083` misrouting; `evict_without_flush` produced **`1.6752`** stale resurrection error, reduced by **`66.6%` (`0.5602`)** with flush-on-evict.
16. **History-aware anchoring without oracle resets (`C4` / `C2-03`):**
    `A4_selective_anchor_retraction` (`3,840 B`) lowered `T=100` protected drift by **`41.0%`** (`0.1773 -> 0.1046`) with unaffected `key 2` responsiveness (`0.1430` vs `A0 0.1395`), whereas `A1` blind reset (`0.5491`) & `A2` EMA (`0.9294`) broke target tracking and `A3` recent-only replay worsened drift (`0.2007`).
17. **Distinction between `C2-05` public identifiability and robust feasibility:**
    Established clean empirical separation: `CE-09` twin histories are unidentifiable (`TV=0`, Bayes error `0.50`) even when geometric bounds hold, while `CE2R-03` overlapping balls are robustly infeasible (`gamma* > 0`) despite distinct `K_clean`.
18. **Parent campaign (`SBP-00`, `SBP-01`, `SBP-02`) immutability status:**
    Verified `9/9` anchor file SHA-256 digests unchanged before and after execution (`REPRODUCTION-RECEIPTS.json`).
19. **Resource and host hygiene compliance:**
    CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), `<= 2` threads, `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`), working set `~35 MiB` (`<= 2 GiB`), `0` `__pycache__` directories, serialized execution (`~260 s` total across Stages A/B/C/D).
20. **Remaining scientific limitations / open seams:**
    Min-norm SOCP vs expected-leakage SOCP objective gap; conservative online ball radius tuning in high `d`; compressing `A4` selective anchoring from `3,840 B` down under `2,048 B`.
21. **Qualification readiness:**
    Strictly **`HOLD`** (`QUALIFICATION-READINESS-REPORT.md`); `H02/H03/H07` Evidence & Commitment requires a separate owner-approved expedition.
22. **Recommended next step:**
    If continuing Camp II before launching `H02/H03/H07`, test expected-leakage robust SOCP + quantized `<= 2,048 B` `A4` anchoring; otherwise proceed to Scoped Expedition Charter design for `H02/H03/H07` cleanly.
