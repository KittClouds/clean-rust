# Conditional Recruitment Atlas (`AT0..AT7` · `DV-WM-01C` Stage C3)

> **Prospective Freeze Discipline (Binding Refinement 5):** All changed-policy recruitment controllers (`AT3..AT7`) were screened strictly on `DA-REG (326)`. Only exact-parity arms (`AT0`, `AT1`, `AT2`) and prospectively frozen Tier-2 finalists (`AT7_COMPOSITE_CONTROLLER`, `RG_C7_W1_R1_I1`, and `AT5_CONTRADICTION_OVERRIDE_WC_NC38`) were run once on clean `DA-SELECT (160)` (`EXPOSED_DEVELOPMENTAL_SELECT`).

## 1. Screening Matrix on `DA-REG (326)` (Offline Symmetric)
| Arm | Exact / Policy | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | G1 Writes | G2 Exact Exits | G2 Empty Exits | G2 Policy Skips | G2 Queries | G3 Postings | G4 Interv | G4 Flips |
|---|---|---:|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `AT0_FULL_REF` | EXACT (0 diff) | 29.74 | +0.85 | [+0.65, +1.07] | 133/14/49/144 | 63 | 13058 | 0 | 0 | 0 | 13446 | 37449 | 1802 | 315 |
| `AT1_EMPTY_BUCKET_EXIT` | EXACT (0 diff) | 29.74 | +0.85 | [+0.65, +1.07] | 133/14/49/144 | 63 | 13058 | 0 | 250 | 0 | 13196 | 37449 | 1802 | 315 |
| `AT2_EXACT_ELIGIBILITY_EXIT` | EXACT (0 diff) | 29.74 | +0.85 | [+0.65, +1.07] | 133/14/49/144 | 63 | 13058 | 6798 | 250 | 0 | 6398 | 18296 | 1802 | 315 |
| `AT3_AMBIGUITY_ROUTING` | CHANGED_POLICY | 29.70 | +0.80 | [+0.61, +1.01] | 127/14/49/138 | 63 | 13058 | 6798 | 250 | 1037 | 5361 | 14969 | 1457 | 308 |
| `AT4_PROGRESSIVE_STAGED` | CHANGED_POLICY | 29.77 | +0.88 | [+0.67, +1.10] | 137/14/52/149 | 66 | 13058 | 6798 | 250 | 0 | 6398 | 11163 | 1830 | 329 |
| `AT5_CONTRADICTION_OVERRIDE_WC_NC38` | CHANGED_POLICY | 29.78 | +0.89 | [+0.68, +1.12] | 139/14/49/150 | 63 | 13058 | 1317 | 250 | 0 | 11879 | 35837 | 1809 | 322 |
| `AT6_BUDGET_STOPPED_P8_L128` | CHANGED_POLICY | 29.74 | +0.85 | [+0.65, +1.07] | 133/14/49/144 | 63 | 13058 | 6798 | 250 | 0 | 6398 | 13369 | 1802 | 315 |
| `AT7_COMPOSITE_CONTROLLER` | CHANGED_POLICY | 29.85 | +0.96 | [+0.74, +1.19] | 152/17/50/152 | 67 | 13058 | 6798 | 3471 | 328 | 2849 | 16450 | 1646 | 343 |

## 2. Zero-Copy `DD3_CAP3` Demand Engine Expenditure on `DA-REG (326)` (`AT0 -> AT1 -> AT2`)
| Arm | Lookup Attempts | AT2 Exact Exits | AT1 Empty Exits | Active Lookups | Postings Examined | Rels Derived | Parity Diffs vs Phase B |
|---|---:|---:|---:|---:|---:|---:|---:|
| `DD3_CAP3_AT0_NO_STOP` | 13446 | 0 | 0 | 12902 | 103756 | 33209 | 0 |
| `DD3_CAP3_AT1_EMPTY` | 13446 | 0 | 6718 | 12902 | 103756 | 33209 | 0 |
| `DD3_CAP3_AT2_EXACT` | 13446 | 6798 | 3346 | 6290 | 48121 | 15636 | 0 |

## 3. Single-Pass Frozen Evaluation on Clean `DA-SELECT (160)` (`B=2,000, seed=20261206`)
| Arm | Exposure Label | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | CRAFT ExFP | ReDocRED `P_cons` / `P_ver` (`UNK`) | G2 Queries | G3 Postings |
|---|---|---:|---:|---|---|---:|---:|---|---:|---:|
| `AT0_FULL_REF` | `EXACT_IMPLEMENTATION_PARITY` | 35.39 | +0.79 | [+0.34, +1.30] | 31/6/18/34 | 24 | 0 | 38.24% / 39.69% (99) | 4340 | 20684 |
| `AT1_EMPTY_BUCKET_EXIT` | `EXACT_IMPLEMENTATION_PARITY` | 35.39 | +0.79 | [+0.34, +1.30] | 31/6/18/34 | 24 | 0 | 38.24% / 39.69% (99) | 4209 | 20684 |
| `AT2_EXACT_ELIGIBILITY_EXIT` | `EXACT_IMPLEMENTATION_PARITY` | 35.39 | +0.79 | [+0.34, +1.30] | 31/6/18/34 | 24 | 0 | 38.24% / 39.69% (99) | 1907 | 3185 |
| `AT7_COMPOSITE_CONTROLLER` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.36 | +0.75 | [+0.30, +1.24] | 31/8/13/32 | 21 | 0 | 38.25% / 39.69% (98) | 690 | 2259 |
| `RG_C7_W1_R1_I1_OFFLINE` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.33 | +0.73 | [+0.29, +1.25] | 29/6/16/32 | 22 | 0 | 38.17% / 39.61% (99) | 1549 | 2705 |
| `AT5_CONTRADICTION_OVERRIDE_WC_NC38` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.39 | +0.79 | [+0.34, +1.30] | 31/6/18/34 | 24 | 0 | 38.24% / 39.69% (99) | 3186 | 5644 |
