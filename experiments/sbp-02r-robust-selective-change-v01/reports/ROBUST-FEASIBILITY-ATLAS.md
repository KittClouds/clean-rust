# Robust Feasibility & Norm Bound Atlas (`B2`, `B3`, `B5`)

## 1. Necessary Norm Bound Verification (`B2`)
| Regime | Max |cos| | ||r_j|| | Necessary LB | Clean Feasible | Actual Min Norm | Valid (`>= LB`) |
|---|---:|---:|---:|:---:|---:|:---:|
| B2_1_exact_feasible | 0.75 | 0.661438 | 1.17169 | True | 1.175949 | True |
| B2_2_exact_infeasible_approx_feasible | 0.3536 | 0.0 | 0.0 | True | 0.75 | True |
| B2_3_excessive_effort_exceeds_Umax | 0.3535 | 0.014998 | 59.569222 | False | None | True |
| B2_4_necessary_lb_strictly_loose | 0.6 | 0.52915 | 1.266181 | True | 1.283828 | True |
| B2_5_in_span_infeasible | 0.3536 | 0.0 | None | False | None | True |
| B2_6_pairwise_cos_blindness | 0.3536 | 0.0 | None | False | None | True |

## 2. Adversarial Verification & Overlapping Balls (`B3` & `B5`)
Evaluated Lorentz-cone SOCP at `tau=0.25, ell=0.25, U_max=6.0` across `rho in [0.50..1.0], eta in [0.0..0.15]`:
- **All `FEASIBLE` points (`adversarial_ball_verified == True`) passed exact worst-case corner verification cleanly (`|u^T k_i| <= ell`, `|u^T k_j - 1| <= tau`).**
- Once balls overlap (`||k0 - k1|| <= 2*eta`) with `tau + ell < 1`, solver strictly returns `INFEASIBLE` with positive minimax margin `gamma* > 0`.
