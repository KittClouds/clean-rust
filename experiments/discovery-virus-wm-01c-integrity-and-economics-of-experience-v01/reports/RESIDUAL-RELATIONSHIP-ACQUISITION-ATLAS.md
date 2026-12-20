# Bounded Residual Relationship Acquisition Atlas (`DV-WM-01C` · Stage C4)

- **Scope Discipline (Binding Refinement 3):** Strictly capped at `<= 2` deterministic, target-blind, zero-gold, zero-pretrained, zero-LLM families screened exclusively on `DA-REG (326)`.
- **Promotion Gate:** A family is promoted to `AT7_COMPOSITE_CONTROLLER` and frozen `DA-SELECT` ONLY if it strictly improves `DA-REG` Joint F1 (`> +0.01 pp`), improves net utility `(r-l)-(a-f)`, and keeps damage increase `<= +4`.

## 1. Residual Opportunity Audit on `DA-REG (326)`
| Metric | Count | Share of Gold Errors (%) |
|---|---:|---:|
| Frozen Pass-1 errors on gold typed spans (deferred or wrong class) | 1675 | 100.0% |
| Already have `DD4` (`AQ0+AQ2`) witness edge | 810 | 48.4% |
| **Lack `DD4` (`AQ0+AQ2`) witness (Residual Opportunity)** | **865** | **51.6%** |
| Residual errors gaining candidate edge from `C4_F1_EXPLICIT_APPOSITIVE_INTRO` | 41 | 2.45% |
| Residual errors gaining candidate edge from `C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS` | 5 | 0.30% |
| Residual errors covered by either `C4_F1` or `C4_F2` | 46 | 2.75% |
| Remaining unbridged residual errors (true singletons / lexical / contextual) | 819 | 48.9% |

## 2. Deterministic C4 Screening on `DA-REG (326)` (Offline Symmetric)
| Arm | J_F1 (%) | dJ vs Frz (pp) | dJ vs `DD4` (pp) | 95% CI vs `DD4` (`B=2,000`) | `r / l / a / f` | `D` | Net Utility | C4 Edges (`F1/F2`) | Disposition |
|---|---:|---:|---:|---|---|---:|---:|---|---|
| `C4_BASE_DD4_AQ0_AQ2_AQ7` | 29.758 | +0.867 | +0.000 | [-0.006, +0.052] | 136/14/45/140 | 59 | +217 | 0/0 | **BASE_ANCHOR** |
| `C4_F1_EXPLICIT_APPOSITIVE_INTRO` | 29.761 | +0.870 | +0.003 | [-0.023, +0.031] | 138/14/56/142 | 70 | +210 | 1478/0 | **OMITTED (negative/neutral)** |
| `C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS` | 29.777 | +0.886 | +0.019 | [-0.002, +0.046] | 139/14/47/142 | 61 | +220 | 0/146 | **PROMOTED** |
| `C4_F1_PLUS_F2_COMBINED` | 29.783 | +0.892 | +0.025 | [-0.009, +0.064] | 141/14/55/144 | 69 | +216 | 1478/146 | **NOT_PROMOTED_AS_PAIR** |

### Stage C4 Scientific Conclusion
- `C4_F1_EXPLICIT_APPOSITIVE_INTRO` generated `1478` deterministic edges on `DA-REG` -> **OMITTED (negative/neutral)** (`dJ_vs_DD4 = +0.003 pp`, `dD = +11`).
- `C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS` generated `146` deterministic edges on `DA-REG` -> **PROMOTED** (`dJ_vs_DD4 = +0.019 pp`, `dD = +2`).
- Surviving `AT7_COMPOSITE_CONTROLLER` configuration uses `C4_F2_STRUCTURAL_HEAD_ALIAS`.
