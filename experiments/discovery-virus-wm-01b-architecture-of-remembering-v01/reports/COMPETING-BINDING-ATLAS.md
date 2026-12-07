# Competing Binding Atlas (`DR6` & `EvictionPolicy`)

- **Mechanism:** Unlike collapsing registers that overwrite a surface key with a single majority label, `DR6_COMPETING_SCOPED` and `EvictionPolicy::CompetingPreserving` retain distinct bounded `BindingHypothesis` slots (`Person`, `Org`, `Place`, `NamedArtifact`, `OutOfOntology`) per key and protect minority singletons during eviction.

## 1. Eviction Policy Comparison under Tight Capacity (`R=2`, `k_read=4`, `DA-REG` 326 Docs)

| Eviction Policy | Joint F1 | `Delta Joint F1 (95% CI)` | `GUM (226)` | `LitBank (100)` | `r` | `l` (Lost TP) | `a` (Added FP) | `f` (Fixed FP) | Total Damage `D = l+a` |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `FIRST_RELIABLE` | 29.61% | `+0.72 pp [+0.54, +0.89]` | `+0.58 pp` | `+0.93 pp` | 121 | 20 | 54 | 130 | 74 |
| `MOST_RECENT` | 29.58% | `+0.69 pp [+0.51, +0.87]` | `+0.56 pp` | `+0.91 pp` | 120 | 22 | 58 | 128 | 80 |
| `HIGHEST_CONFIDENCE` | 29.70% | `+0.81 pp [+0.54, +1.07]` | `+0.79 pp` | `+0.85 pp` | 146 | 32 | 70 | 158 | 102 |
| `NEAREST_ELIGIBLE` | 29.58% | `+0.69 pp [+0.51, +0.87]` | `+0.56 pp` | `+0.91 pp` | 120 | 22 | 58 | 128 | 80 |
| **`COMPETING_PRESERVING`** | **29.59%** | **`+0.70 pp [+0.55, +0.87]`** | **`+0.55 pp`** | **`+0.94 pp`** | **112** | **13** | **45** | **121** | **58** |

## 2. Diagnostic Insight: Why `COMPETING_PRESERVING` Cuts Damage by `43%`

- Under `R=2`, `HIGHEST_CONFIDENCE` evicts minority hypotheses whenever two high-confidence occurrences of the dominant class appear first, collapsing ambiguous twin surfaces (e.g. `"Jordan"` or `"Washington"`). This causes `D = 102` (`l = 32, a = 70`).
- `COMPETING_PRESERVING` protects at least one witness of any minority `BindingHypothesis` before evicting duplicates of the majority hypothesis, cutting damage to **`D = 58`** (`l = 13, a = 45`, a `43.1%` reduction in damage vs `HIGHEST_CONFIDENCE` and `21.6%` vs `FIRST_RELIABLE`).
- Across `DA-SELECT` (`160` clean docs), `DR6_COMPETING_SCOPED_OFFLINE` achieves `+0.79 pp [+0.30, +1.32]` (`r=46, l=18, a=44, f=48`), matching `DR4` (`+0.80 pp`) while maintaining explicit multi-hypothesis state.
