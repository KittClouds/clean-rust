# Teaching Competence & Causal Enabling Results (Stage E)

## E1 · Donor Execution Competence vs Downstream Full Competence (2,880 noisy links)

- Donor exec OK & Recip OK: `1270`
- Donor exec OK & Recip FAIL: `1610` (demonstrates execution competence does NOT guarantee teaching competence!)
- Donor exec FAIL & Recip OK: `0`
- Donor exec FAIL & Recip FAIL: `0`

## E2 · Matched Perturbation Orientation (`eps = 0.001`)

- `kappa=30`: Strong-dir med `relF = 0.01102` vs Weak-dir med `relF = 0.01263`.
- `kappa=100`: Strong-dir med `relF = 0.03464` vs Weak-dir med `relF = 0.03911`.

## E3 · Stateful Causal Forks (`2 x 360 = 720` transitions through `LearnerWorker`)

- `k10_s0.001`: actual comp `83.6%` (med `relF=0.01601`) vs sham comp `0.0%`; `remove_rejected=True`, `withheld_rejected=True`, `donor_off_denied=True`, `retention_ok=True`.
- `k30_s0.001`: actual comp `37.5%` (med `relF=0.10103`) vs sham comp `0.0%`; `remove_rejected=True`, `withheld_rejected=True`, `donor_off_denied=True`, `retention_ok=True`.

## E5 & E6 · Bi-Directional Enabling & Public Indicator Discrimination

- `A->B` full competence: `46.6%`; `B->A`: `39.1%`.
- Public `smin(H_prev X)` AUC: `0.9408`, `inv_cond(H_prev X)` AUC: `0.9363`.
