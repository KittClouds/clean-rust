# VIABILITY-WITNESS-LEDGER · FIREFLY XII (`SBP-10 Stage A5 & A6`)

- **Viability Fixed Point Iterations (`V_0 -> V_inf`):** `[[0, 1, 2], [0, 1]]` (`3` FAILED excluded initially; `2` OVERCOMMITTED_DOOMED pruned by fixed point; `V_inf = [0, 1]`).
- **Counterexample (Immediate Safe != Viable):** From `0: STABLE_ISOLATED`, action `OVERLOAD` remains inside `K={0,1,2}` under both shocks (`immediately_safe=True`), yet enters doomed state `2` (`viable=False`).

## Partial Observation Belief-Support Safety vs Progress (`A6` Balanced Public Twins)

| Policy | Safety Rate | Valid Progress | Harm Rate | Qualifies | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `forced_blind_commit_left` | 0.50 | 0.50 | 0.50 | False |  |
| `total_suppression_always_defer` | 1.00 | 0.00 | 0.00 | False | Zero progress -> fails liveness gate! |
| `public_probe_then_act_exact` | 1.00 | 1.00 | 0.00 | True | Charges +1 probe step, achieves full safe progress |
