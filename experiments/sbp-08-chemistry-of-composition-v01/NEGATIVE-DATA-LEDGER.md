# NEGATIVE-DATA-LEDGER · FIREFLY X (`SBP-08`)

Honest inventory of negative, null, and gate-failing findings preserved without omission:

1. **`X-C6` Threshold Not Cleared Against `DEV` Strong Simple Baseline:** `typed_cooperative - unified_simple_atomic = +0.0236` (`95% CI [+0.0189, +0.0281]`). Even though statistically above zero with `0.0000` protected errors and `+0.1592` higher coverage, it falls short of the preregistered `>= +0.05` normalized utility bar (`X_C6_gate_vs_simple_pass = False`).
2. **Exact Parity Against Equal-State `unified_full_atomic`:** `typed_cooperative - unified_full_atomic = +0.0000`. Modular separation yields causal inspectability, bandwidth efficiency (`28.0B` vs `162.4B` replay), and compositional OOD reuse (`+0.3125` held-out), NOT superior accuracy over a state-matched monolithic rule.
3. **FIREFLY V Negative Parity Preserved (`0C` & `C3`):** `v_ceiling_parity` yields `+0.0000` difference when keys and norms are clean; V `H02` coverage gate remained `False` (`0.8333` vs `0.9167`).
4. **Global Freshness Under Unseen Revocations Unsolved by Local State Alone (`0B` & `A7`):** Every non-oracle local protocol (`T2`, `T5`, `atomic_cas`, `exact_replay`) suffers `1` `global_stale_commit` when revocation occurs outside its delivered channel between prepare and commit.
5. **Short-Horizon `T=10` Trajectory Variance (`C5`):** On `T=10`, `typed_cooperative` scored `-0.0214` vs `unified_simple_atomic` `-0.0096` due to noisy margin borderline accepts (`wrong_uncond = 0.1094` vs `0.0844`), though `typed_cooperative` stayed at `0.00` protected damage across all horizons `T=1..500`.
6. **Spectral Annex Scope Failure (`E5`):** All dynamic conflict, reassignment, unseen revocation, and partial correlation cases return `SPECTRAL_PRICE_NOT_ESTABLISHED` (`H = unknown`).
