# Attention Risk-Coverage Frontier (`DA-REG 326` · `DV-WM-01C` Stage C3)

- **Scope:** Strictly swept on `DA-REG (326)` (`13,446` admitted post-BC1 mentions) to characterize coverage, compute cost (`queries`, `postings`), selective damage risk (`D`, `D/intervened`), Joint F1 utility, and Pareto non-dominance.

| Operating Point | Query Coverage (% Admitted) | Interv Coverage (%) | Queries | Postings | J_F1 (%) | dJ vs Frz (pp) | `r / l / a / f` | Damage `D` | Risk `D/Interv` (%) | Regret vs `AT0` (pp) | Pareto Non-Dom |
|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---|
| `DR0_FROZEN_BASELINE` | 0.00% | 0.00% | 0 | 0 | 28.89 | +0.00 | 0/0/0/0 | 0 | 0.00% | +0.848 | YES (Anchor) |
| `RC_00_DEFERRED_ONLY` | 1.03% | 0.36% | 138 | 381 | 28.88 | -0.01 | 4/0/35/0 | 35 | 72.92% | +0.860 | **YES** |
| `RC_01_TP45_M10` | 13.57% | 3.62% | 1824 | 5339 | 29.42 | +0.53 | 82/6/41/93 | 47 | 9.65% | +0.316 | **YES** |
| `RC_02_TP50_M15` | 22.14% | 5.76% | 2977 | 8236 | 29.63 | +0.74 | 113/9/44/124 | 53 | 6.84% | +0.110 | **YES** |
| `RC_03_TP54_M20` | 30.86% | 8.13% | 4150 | 11439 | 29.67 | +0.77 | 120/11/46/131 | 57 | 5.22% | +0.073 | **YES** |
| `RC_04_AT3_TP58_M25` | 39.87% | 10.84% | 5361 | 14969 | 29.70 | +0.80 | 127/14/49/138 | 63 | 4.32% | +0.044 | dominated |
| `RC_05_TP63_M30` | 47.08% | 13.19% | 6330 | 18009 | 29.74 | +0.85 | 133/14/49/144 | 63 | 3.55% | +0.000 | dominated |
| `RC_06_AT2_EXACT_SP7` | 47.58% | 13.40% | 6398 | 18296 | 29.74 | +0.85 | 133/14/49/144 | 63 | 3.50% | +0.000 | dominated |
| `RC_07_AT6_BUDGET_P2_L32` | 44.15% | 12.49% | 5936 | 5398 | 29.56 | +0.67 | 123/29/61/134 | 90 | 5.36% | +0.180 | **YES** |
| `RC_08_AT6_BUDGET_P4_L64` | 47.42% | 13.36% | 6376 | 9293 | 29.74 | +0.85 | 133/14/49/144 | 63 | 3.51% | +0.000 | **YES** |
| `RC_09_AT6_BUDGET_P8_L128` | 47.58% | 13.40% | 6398 | 13369 | 29.74 | +0.85 | 133/14/49/144 | 63 | 3.50% | +0.000 | dominated |
| `RC_10_AT4_PROGRESSIVE` | 47.58% | 13.61% | 6398 | 11163 | 29.77 | +0.88 | 137/14/52/149 | 66 | 3.61% | -0.027 | **YES** |
| `RC_11_AT5_CONTRADICTION` | 88.35% | 13.45% | 11879 | 35837 | 29.78 | +0.89 | 139/14/49/150 | 63 | 3.48% | -0.044 | **YES** |
