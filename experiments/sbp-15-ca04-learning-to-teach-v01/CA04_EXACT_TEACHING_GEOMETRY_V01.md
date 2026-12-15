# CA-4 Phase P1 · Exact Teaching Geometry (`sbp-15-ca04-learning-to-teach-v01`)

- **Gate G1 Disposition:** `PASS`

## 1. P1.1 Noncommuting Acquisition (`w_0 = 0`, `theta ~ N(0, I_2)`)

| Recipient | `e1` then `e2` | `e2` then `e1` | Batch Solve | Commutator `||T2 T1 - T1 T2||_F` |
|---|---:|---:|---:|---:|
| `P_A` | 1.062500 | 0.125000 | 0.00e+00 | 1.089725 |
| `P_B` | 0.125000 | 1.062500 | 0.00e+00 | 1.089725 |
| `diag(3,5)` | 0.000000 | 0.000000 | 0.00e+00 | 0.000000 |

## 2. P1.2 & P1.3 Public Calibration & Strong Ordinary Bayes Planning

- **Public calibration `f(e1)=1 -> predict(e2)`:** `A = 0.250000`, `B = 1.000000`
- **Fixed-order expected risk:** `0.593750` | **Optimal cold label-conditioned risk:** `0.295334481703` (MC 4000: `0.277916`)
- **Profile-only threshold `q*`:** `0.818309886184` (`81.8310%`)

| `q` | Combined Bayes (262,144-pt) | Profile-Only | Difference |
|---:|---:|---:|---:|
| 0.50 | 0.29533448 | 0.593750 | +0.29841552 |
| 0.60 | 0.28841183 | 0.500000 | +0.21158817 |
| 0.75 | 0.25205502 | 0.359375 | +0.10731998 |
| 0.80 | 0.23296754 | 0.312500 | +0.07953246 |
| 0.90 | 0.18401302 | 0.218750 | +0.03473698 |
| 0.95 | 0.15380327 | 0.171875 | +0.01807173 |
| 1.00 | 0.11918280 | 0.125000 | +0.00581720 |

## 3. P1.4 Action-Space Identification Boundary (`diag(1,1)` vs `diag(1,9)`)

- Under canonical calibration `f(e1)=1 -> e2`: `d1 = 0.000000`, `d2 = 0.000000` (exact canonical blindness).
- Under mixed calibration `f((e1+e2)/sqrt(2))=1 -> (e1, e2)`: `d1 = (0.7071, 0.7071)`, `d2 = (0.1414, 1.2728)`, mixed `(x_mix, e1)` expected risk: `d1 = 0.500000`, `d2 = 0.820000`.
