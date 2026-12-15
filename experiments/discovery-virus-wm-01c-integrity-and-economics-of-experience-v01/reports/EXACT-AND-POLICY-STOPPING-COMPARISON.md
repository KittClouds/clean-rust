# Exact vs Policy Stopping Comparison (`AT1`/`AT2` vs `AT3..AT7` & `AT5`/`WC-NC38`)

- **Binding Refinement 2 Enforcement:** Exact lossless stopping (`AT1_EMPTY_BUCKET_EXIT`, `AT2_EXACT_ELIGIBILITY_EXIT`) is verified at **`0` disposition diffs** and **`0` probability diffs `> 1e-11`** against Phase B `DR7_SP7_RG3` across ALL `486` authorized docs (Offline & Causal). `AT5_CONTRADICTION_OVERRIDE` (`WC-NC38`) is evaluated strictly as a separate changed-policy comparator and is NEVER conflated with exact `AT2`.

## 1. Controlled `WC-NC38` High-Confidence Contradiction Fixtures (`5/5 PASS`)
| Fixture ID | Scenario | Frozen Target | Exact `AT2` Post (`g`) | Changed-Policy `AT5` Post (`g`, Override) | Verdict |
|---|---|---|---|---|---|
| `WC_NC38_POS_01` | High-conf WRONG Place (p=0.78) corrected to Person by 2 disjoint unanimous witnesses | `EntityTyped(Place)` | `EntityTyped(Place)` (`0.000`) | `EntityTyped(Person)` (`0.864`, `true`) | **PASS** |
| `WC_NC38_NEG_02` | Single contradicting witness (count=1 < 2) blocked from overriding confident target | `EntityTyped(Person)` | `EntityTyped(Person)` (`0.000`) | `EntityTyped(Person)` (`0.000`, `false`) | **PASS** |
| `WC_NC38_NEG_03` | 2 overlapping duplicate witnesses collapse to 1 PhysicalOccurrenceGroup -> AT5 blocked | `EntityTyped(Person)` | `EntityTyped(Person)` (`0.000`) | `EntityTyped(Person)` (`0.000`, `false`) | **PASS** |
| `WC_NC38_NEG_04` | Conflicting witnesses (2 Place vs 1 Org, 67% < 85% consensus) -> AT5 abstains | `EntityTyped(Person)` | `EntityTyped(Person)` (`0.000`) | `EntityTyped(Person)` (`0.000`, `false`) | **PASS** |
| `WC_NC38_RISK_05` | Honest harm control: 2 unanimous WRONG anchors overwrite confident RIGHT target under AT5, shielded by lossless AT2 | `EntityTyped(Person)` | `EntityTyped(Person)` (`0.000`) | `EntityTyped(Place)` (`0.869`, `true`) | **PASS** |

## 2. Natural Corpus Comparison: Exact `AT2` vs Changed-Policy `AT5` (`WC-NC38`)
| Population | Arm | Exposure Label | J_F1 (%) | dJ vs Frz (pp) | dJ vs `AT2` (pp) | 95% CI vs `AT2` (`B=2,000`) | `r / l / a / f` | `D` | High-Conf Probes | AT5 Overrides |
|---|---|---|---:|---:|---:|---|---|---:|---:|---:|
| DA-REG (326) | `AT2_EXACT_ELIGIBILITY_EXIT` | `EXACT_IMPLEMENTATION_PARITY` | 29.74 | +0.85 | +0.00 | [+0.00, +0.00] | 133/14/49/144 | 63 | 0 | 0 |
| DA-REG (326) | `AT5_CONTRADICTION_OVERRIDE_WC_NC38` | `DA_REG_SCREENING` | 29.78 | +0.89 | +0.04 | [+0.01, +0.08] (P>0=0.999) | 139/14/49/150 | 63 | 5481 | 7 |
| DA-SELECT (160) | `AT2_EXACT_ELIGIBILITY_EXIT` | `EXACT_IMPLEMENTATION_PARITY` | 35.39 | +0.79 | +0.00 | [+0.00, +0.00] | 31/6/18/34 | 24 | 0 | 0 |
| DA-SELECT (160) | `AT5_CONTRADICTION_OVERRIDE_WC_NC38` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.39 | +0.79 | +0.00 | [+0.00, +0.00] (P>0=0.000) | 31/6/18/34 | 24 | 1279 | 1 |

### Honest Net Benefit vs Harm Assessment for `AT5` (`WC-NC38`)
- On `DA-REG (326)`: `AT5` probed `5481` high-confidence targets and fired `7` overrides, shifting Joint F1 by `+0.044 pp` vs exact `AT2` (`95% CI [+0.014, +0.079]`) while shifting damage `D` by `+0` (`63 -> 63`).
- On `DA-SELECT (160)` (`EXPOSED_DEVELOPMENTAL_SELECT`): `AT5` probed `1279` high-confidence targets and fired `1` overrides, shifting Joint F1 by `+0.000 pp` vs exact `AT2` (`95% CI [+0.000, +0.000]`) while shifting damage `D` by `+0` (`24 -> 24`).
- **Disposition:** `AT5` works cleanly on controlled `WC-NC38` positive controls (correcting high-confidence errors when 2+ disjoint unanimous anchors disagree), but incurs additional lookup cost and damage risk (`WC_NC38_RISK_05` + natural corpus `D`). Keeping exact `AT2` strictly separate from `AT5` preserves lossless zero-diff acceleration for `SP7`.

## 3. Stage-Escalation & Budget Stopping (`AT3`, `AT4`, `AT6`, `AT7`) on `DA-REG (326)`
| Arm | dJ vs `AT2` (pp) | 95% CI vs `AT2` | `D` vs `AT2` | Queries Saved vs `AT0` | Postings Saved vs `AT0` | Stage Exits (S1/S2/S3) | Budget Truncs |
|---|---:|---|---:|---:|---:|---|---:|
| `AT2_EXACT_ELIGIBILITY_EXIT` | +0.000 | [+0.000, +0.000] | +0 | 52.4% | 51.1% | 0/0/0 | 0 |
| `AT3_AMBIGUITY_ROUTING` | -0.044 | [-0.081, -0.014] | +0 | 60.1% | 60.0% | 0/0/0 | 0 |
| `AT4_PROGRESSIVE_STAGED` | +0.027 | [+0.000, +0.061] | +3 | 52.4% | 70.2% | 126/2200/4072 | 0 |
| `AT6_BUDGET_STOPPED_P8_L128` | +0.000 | [+0.000, +0.000] | +0 | 52.4% | 64.3% | 0/0/0 | 631 |
| `AT7_COMPOSITE_CONTROLLER` | +0.108 | [+0.026, +0.199] | +4 | 78.8% | 56.1% | 0/0/0 | 0 |
