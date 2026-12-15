# Discovery Ledger (`sbp-02r-robust-selective-change-v01`)

1. **Stage A Root-Cause Isolation (`A1` & `A2`):**
   - `SBP-02` `D4 G08` `protected_drift = 0.4755` reproduced cleanly to `0.47546`: exact cause was `V_cur[:, tgt] = v_req` shared in-place across mechanisms (`exp01_worlds_cd.py` line 291), causing dense interference from `G01..G06` to leak into `G08`'s starting state. Isolated `G08` has `0.0000` drift for both zero-increment and unchanged-value no-ops (`sigma=0.05`).
   - `1,024 B` sparse `0.3500` was `+0.0500` spurious index-`0` argmax on `zeros(16)` (`6/20 = 0.3000` once repaired).
   - Strict `<= 1,024 B` enforcement shifts the `H06R` crossover boundary from `1,024 B` up to `~2,048 B` (`dense_G02 0.6504` > `hybrid_992B 0.5046` at `1,024 B`; `hybrid 0.8083` leads at `2,048 B`; `sparse 1.0000` dominates at `4,096 B` & `8,192 B`).
2. **Mathematical & Algorithmic Verifications (`B1`–`B5`):**
   - Sherman-Morrison exact identity between target-constrained ridge `Q^-1 k / (k^T Q^-1 k)` and scaled ordinary ridge `u_beta / (k^T u_beta)` confirmed to `3.38e-12` (`float64`).
   - Relaxed necessary norm bound `||u|| >= max(0, 1 - tau - sum |c_i| ell_i)/||r_j||` passed all 6 geometric regimes cleanly, cleanly separating exact-infeasible/approx-feasible (`r=0, norm=0.75`) from strictly infeasible span & excessive-effort regimes.
   - Pure NumPy `float64` Lorentz-cone log-barrier SOCP solved worst-case Euclidean ball feasibility and returned verified minimax `INFEASIBLE` certificates (`0` adversarial ball violations across all feasible solutions; `0.0000` true violations under `known_bound_public` and `calibrated_online` across 120 DEV episodes each).
3. **Temporal & Structural Tradeoffs (`C1`–`C4`, `Iter2`):**
   - Trajectory variance decomposition `E||D_T||^2 = sum E||eps_t||^2 + 2 sum_{s<t} E<eps_s, eps_t>` held to `0.0` residual across `T=1..500`, distinguishing biased super-diffusive drift (`alpha = 0.8985`) from closed-loop state feedback stabilization (`alpha = 0.2145`, negative cross-covariance `-1.735x`).
   - Flush-on-eviction repaired stale dense resurrection (`1.6752 -> 0.5602` error in `120` paired episodes).
   - Selective anchoring with explicit written-key retraction (`A4`) reduced protected key drift by **`41.0%`** (`0.1773 -> 0.1046`, 95% CIs disjoint) without harming recent legitimate updates (`0.1430` vs `0.1395`), at a `2.31x` byte cost (`3,840 B` vs `1,664 B`).
