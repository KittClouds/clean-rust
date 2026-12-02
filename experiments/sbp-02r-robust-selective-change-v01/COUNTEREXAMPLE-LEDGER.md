# Counterexample Ledger (`CE2R-01` through `CE2R-12`)

Every Stage B/C counterexample was independently reproduced and verified in `stage_b_robust.py` (`CE2R-01..06`) and `stage_c_temporal.py` (`CE2R-07..12`).

| ID | Failure / Principle Exposed | Observed Quantitative Metric | Root Cause Category |
|---|---|---|---|
| `CE2R-01` | Target-normalized ridge equals rescaled ordinary ridge (`u_c = u_beta / (k^T u_beta)`) | `sm_max_abs_diff = 3.38e-12`; `rho=0.96, lam=0.10` leak grows `0.03229 -> 0.3547` (`10.98x`) | Analytic equivalence / scale amplification |
| `CE2R-02` | Necessary norm bound satisfied trivially in-span yet problem infeasible | `r_norm = 0.0`, `slack_sum = 0.30 < 0.75`, `socp_feasible = False` | Linear span infeasibility (missing slack) |
| `CE2R-03` | Overlapping uncertainty balls cause universal-response infeasibility | `||k0-k1|| = 0.173 < 2*eta = 0.24`, `exact_clean_r = 0.1726`, `socp_feasible = False`, `gamma* > 0` | Uncertainty ball intersection (`tau + ell < 1`) |
| `CE2R-04` | Under-specified uncertainty radius breaks worst-case leakage bound | `eta_declared = 0.03` vs `actual = 0.12` -> promised `0.15` broken (realized leak `> 0.15`) | Model misspecification (`eta_hat < ||eps||`) |
| `CE2R-05` | Over-conservative radius forces 100% abstention while simple ridge works cleanly | `eta = 0.35 -> infeasible`, while `R02` gives gain `0.90` & small leak | Over-conservative uncertainty radius |
| `CE2R-06` | Conditional-only reporting masks extreme abstention cost | Conditional `E_target = 0.18` vs unconditional `0.918` under `90%` defer | Selective metric omission |
| `CE2R-07` | Cumulative drift breaks `sqrt(T)` under systematic directional bias | `uncorr alpha = 0.823`, `bias alpha = 0.8985` (`T=500` cross frac `0.9732`) | Positive inter-step error covariance |
| `CE2R-08` | Naive fixed deadband `0.25` suppresses 100% of genuine small revisions | `mag = 0.15` missed `1.0000` (vs `0.0000` with calibrated `1.5*sigma` gate) | Fixed magnitude threshold vs variable noise floor |
| `CE2R-09` | Wrong-address routing (`j_hat != j*`) corrupts wrong hybrid cache slot | `wrong_slot_rate = 0.0083`, `immediate_E_target = 0.0110`, `coll = 0.0108` | Unverified argmax routing under collision |
| `CE2R-10` | Cache eviction without flush resurrects stale overwritten dense state | `evict_no_flush post_evict_err = 1.6752` vs `repaired_flush = 0.5602` | Cache/base coherency gap on LRU eviction |
| `CE2R-11` | Blind periodic reset preserves protected keys by destroying recent updates | `A1_blind_reset legit_tgt2_err = 0.5491` vs `A4_selective = 0.1430` | History-unaware global weight damping |
| `CE2R-12` | One-step shadow impulse diverges sharply from closed-loop `T=50` trajectory | `R04 1-step = 0.0472` vs `cum50 = 0.0825` (`1.75x`); `R02 0.3030 -> 0.3758` | Closed-loop state feedback & step interference |
