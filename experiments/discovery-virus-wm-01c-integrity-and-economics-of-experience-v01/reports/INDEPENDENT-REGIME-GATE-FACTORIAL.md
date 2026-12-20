# Independent Observable Regime Gate Factorial (`RG-C0..RG-C7` · `DV-WM-01C` Stage C3)

- **Design:** Complete `2 x 2 x 2 = 8` factorial crossing independent observable regime gating at `G1_WriteGate` (`W`), `G2_RetrievalGate` (`R`), and `G4_InterventionGate` (`I`).
- **Strict Observability & Causality:** Uses ZERO `doc_id` or source-family labels. In `CausalPrefixOnly` mode, `PrefixRegimeAccumulator` uses strictly prefix-only tokens and prior candidates (zero lookahead; preserves `E_entity == empty => Delta_entity == 0`).
- **Tier-2 Fail-Fast Selection:** All `8` cells were screened strictly on `DA-REG (326)`. At most `2` non-dominated finalists (`RG_C2_W0_R1_I0` inside `AT7` and `RG_C7_W1_R1_I1` standalone) were promoted to the single frozen `DA-SELECT (160)` pass (`EXPOSED_DEVELOPMENTAL_SELECT`).

## 1. Full 8-Cell Factorial on `DA-REG (326)` — Offline Symmetric
| Cell | `W` | `R` | `I` | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | G1 Reg-Rej | G2 Reg-Skip | G2 Queries |
|---|---|---|---|---:|---:|---|---|---:|---:|---:|---:|
| `RG_C0_W0_R0_I0` | Off | Off | Off | 29.82 | +0.93 | [+0.71, +1.16] | 149/18/56/158 | 74 | 0 | 0 | 6398 |
| `RG_C1_W0_R0_I1` | Off | Off | On | 29.74 | +0.85 | [+0.65, +1.07] | 133/14/49/144 | 63 | 0 | 0 | 6398 |
| `RG_C2_W0_R1_I0` | Off | On | Off | 29.82 | +0.92 | [+0.70, +1.15] | 146/16/54/155 | 70 | 0 | 328 | 6070 |
| `RG_C3_W0_R1_I1` | Off | On | On | 29.73 | +0.84 | [+0.64, +1.06] | 131/13/48/142 | 61 | 0 | 328 | 6070 |
| `RG_C4_W1_R0_I0` | On | Off | Off | 29.80 | +0.90 | [+0.68, +1.14] | 146/19/55/155 | 74 | 551 | 0 | 6042 |
| `RG_C5_W1_R0_I1` | On | Off | On | 29.72 | +0.83 | [+0.63, +1.05] | 130/14/47/141 | 61 | 551 | 0 | 6042 |
| `RG_C6_W1_R1_I0` | On | On | Off | 29.79 | +0.90 | [+0.68, +1.13] | 143/17/53/152 | 70 | 551 | 328 | 5794 |
| `RG_C7_W1_R1_I1` | On | On | On | 29.71 | +0.82 | [+0.62, +1.04] | 128/13/46/139 | 59 | 551 | 328 | 5794 |

## 2. Full 8-Cell Factorial on `DA-REG (326)` — Strict Causal Prefix-Only
| Cell | `W` | `R` | `I` | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | G1 Reg-Rej | G2 Reg-Skip | G2 Queries |
|---|---|---|---|---:|---:|---|---|---:|---:|---:|---:|
| `RG_C0_W0_R0_I0` | Off | Off | Off | 29.54 | +0.65 | [+0.47, +0.83] | 112/22/39/114 | 61 | 0 | 0 | 3278 |
| `RG_C1_W0_R0_I1` | Off | Off | On | 29.46 | +0.57 | [+0.41, +0.76] | 99/19/36/102 | 55 | 0 | 0 | 3278 |
| `RG_C2_W0_R1_I0` | Off | On | Off | 29.51 | +0.62 | [+0.45, +0.81] | 107/20/37/109 | 57 | 0 | 334 | 3106 |
| `RG_C3_W0_R1_I1` | Off | On | On | 29.45 | +0.56 | [+0.40, +0.73] | 96/18/35/99 | 53 | 0 | 334 | 3106 |
| `RG_C4_W1_R0_I0` | On | Off | Off | 29.52 | +0.62 | [+0.45, +0.82] | 110/23/40/113 | 63 | 1151 | 0 | 3275 |
| `RG_C5_W1_R0_I1` | On | Off | On | 29.44 | +0.55 | [+0.39, +0.74] | 97/20/37/101 | 57 | 1151 | 0 | 3275 |
| `RG_C6_W1_R1_I0` | On | On | Off | 29.49 | +0.59 | [+0.43, +0.79] | 105/22/39/108 | 61 | 1151 | 334 | 3103 |
| `RG_C7_W1_R1_I1` | On | On | On | 29.43 | +0.54 | [+0.38, +0.71] | 94/19/36/98 | 55 | 1151 | 334 | 3103 |

## 3. Frozen `DA-SELECT (160)` Finalists & `CRAFT` OOO-Damping Check
| Arm | Mode | Exposure Label | J_F1 (%) | dJ vs Frz (pp) | `r / l / a / f` | `D` | CRAFT ExFP | CRAFT JFP | G1 Reg-Rej | G2 Reg-Skip |
|---|---|---|---:|---|---|---:|---:|---:|---:|---:|
| `AT2_EXACT_ELIGIBILITY_EXIT` | `OFFLINE_SYMMETRIC` | `EXACT_IMPLEMENTATION_PARITY` | 35.39 | +0.79 | 31/6/18/34 | 24 | 0 | 2 | 0 | 0 |
| `AT7_COMPOSITE_CONTROLLER` | `OFFLINE_SYMMETRIC` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.36 | +0.75 | 31/8/13/32 | 21 | 0 | 2 | 0 | 124 |
| `RG_C7_W1_R1_I1_OFFLINE` | `OFFLINE_SYMMETRIC` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.33 | +0.73 | 29/6/16/32 | 22 | 0 | 0 | 561 | 124 |
| `AT2_EXACT_ELIGIBILITY_CAUSAL` | `CAUSAL_PREFIX_ONLY` | `EXACT_IMPLEMENTATION_PARITY` | 34.82 | +0.21 | 14/7/11/15 | 18 | 0 | 0 | 0 | 0 |
| `AT7_COMPOSITE_CONTROLLER_CAUSAL` | `CAUSAL_PREFIX_ONLY` | `EXPOSED_DEVELOPMENTAL_SELECT` | 34.75 | +0.14 | 13/9/9/14 | 18 | 0 | 0 | 0 | 126 |
| `RG_C7_W1_R1_I1_CAUSAL` | `CAUSAL_PREFIX_ONLY` | `EXPOSED_DEVELOPMENTAL_SELECT` | 34.82 | +0.21 | 14/7/11/15 | 18 | 0 | 0 | 569 | 126 |
