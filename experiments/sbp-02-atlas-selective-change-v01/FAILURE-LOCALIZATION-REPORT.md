# FAILURE LOCALIZATION REPORT · `SBP-02`

1. **`SBP-01 exp_c` Dictionary Collapse (`0.0798`):** Localized to `slots.pop(lru_idx)` shifting integer array indices without updating `exact_dict`. Repaired replay using stable slot IDs restores `0.4286` (`360/840`, zero wrong writes).
2. **Dense `G05` Regression on Near-Collinear Protected Neighbors (`CE-04`, `Iter1`):** Localized `G05` leakage (`0.3785` / `0.6013`) to isotropic Tikhonov $\lambda I$ biasing $u_\lambda$ toward target $k_0$, which directly activates $k_1^T k_0 \approx 0.96$. Resolved in `Iter2` (`0.0 / 0.0`) by gating residual $\|r_j\| < 0.50$ into an isolated 1-slot sparse patch rather than regularizing inside dense space.
3. **No-Op Noise Drift (`World D D4`):** Localized `0.0617–0.1537` drift under zero requested change to evaluating `v_req - M q_obs` without a magnitude deadband (`||dv|| > 0.25` in `Iter1/Iter2` reduced `noop_drift` from `0.1041 -> 0.0228 / 0.0000`).
4. **Adaptive Hybrid Ceiling at Large Budget (`4096 B`):** Localized `hybrid_cache_plus_dense` stalling at `0.7908` (below `1.0000` sparse LRU) to its hard-coded `min(4, ...)` cache slot ceiling preventing cache expansion when budget grew to `4096 B`.
