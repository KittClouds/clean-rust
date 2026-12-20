# Uncertainty Contract (`SBP-02R`)

1. **Uncertainty Regimes (`B4`):**
   - `known_bound_public`: `eta_i = eta_true` is publicly certified in the input contract (worst-case robust soundness must hold with `0` violation when solver returns `FEASIBLE`).
   - `calibrated_online`: True perturbation `sigma` is unknown; agent estimates `eta_hat` online via leave-one-out / repeated-probe dispersion quantile `(1 + safety_margin) * sigma_hat_q` using only public observations.
   - `misspecified_under`: `eta_hat = 0.5 * eta_true` (under-covers actual perturbations; empirically measures worst-case constraint violation & harmful commit rate).
   - `misspecified_over`: `eta_hat = 1.8 * eta_true` (over-conservative; measures false abstention / infeasibility cost & degraded target fidelity).
   - `hidden_diagnostic`: Clean `K_clean` & `eta_true` ceiling oracle (logged purely as diagnostic reference, never counted as an ordinary comparator).
2. **Defer / Abstention Accounting:**
   - Every solver/gate must report raw action status: `COMMITTED` vs `DEFERRED` (with reason: `NOOP_DEADBAND`, `ROBUST_INFEASIBLE`, `AMBIGUOUS_TWINS`, `EFFORT_EXCEEDED`).
   - Conditional `E_target` and `L_max` on committed episodes MUST always appear next to unconditional population averages and `commitment_coverage`.
3. **Overlapping Uncertainty Sets (`B5`):**
   - When `B_2(khat_j, eta_j)` intersects `B_2(khat_i, eta_i)` and `tau + ell_i < 1`, no single linear direction `u` can simultaneously guarantee `|u^T k_j - 1| <= tau` and `|u^T k_i| <= ell_i` across the uncertainty cross-product. Exact solver returns `INFEASIBLE`; system must defer or gather discriminating evidence rather than misbehaving silently.
