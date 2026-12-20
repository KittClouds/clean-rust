# COMPLETE RESOURCE FRONTIER — `sbp-11-anatomy-of-plasticity-v01`

- **Primary Frozen Cap:** Persistent `<= 16384 B`, Peak `<= 32768 B` (includes `384 B` + `128 B` 4-responsibility foundation + exact `float64`/constraint allocations).
- **Tighter Secondary Cap (`4,096 B / 8,192 B`):** Passed by ALL `Stage E2` mechanisms (`True`).

| Mechanism | Persistent (B) | Peak (B) | Primary Cap Violations | Fits `4KiB/8KiB` |
|---|---:|---:|---:|---|
| `exact_lookup` | `1632` | `1632` | `0` | `True` |
| `fixed_hypothesis_bank` | `3696` | `3696` | `0` | `True` |
| `frozen_default` | `592` | `592` | `0` | `True` |
| `frozen_p_with_context` | `1632` | `1632` | `0` | `True` |
| `incremental_gf2_p` | `1008` | `1120` | `0` | `True` |
| `normalized_lms` | `608` | `688` | `0` | `True` |
| `retained_constraints_solver` | `1504` | `1904` | `0` | `True` |
| `rls_ridge` | `960` | `1088` | `0` | `True` |
| `signed_fast_weights` | `608` | `688` | `0` | `True` |
| `simple_mistake_flip` | `608` | `688` | `0` | `True` |
| `temporal_corr_S` | `848` | `1168` | `0` | `True` |
