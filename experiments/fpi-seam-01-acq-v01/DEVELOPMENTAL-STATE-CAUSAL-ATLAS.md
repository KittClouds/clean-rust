# Developmental State Causal Atlas (`Gate 08`)

## 1. Critical Interpretive Boundary
Because neither `F16` (`acc_step8 = 0.337963`, `cll_step8 = 1.100048`) nor `J16` (`acc_step8 = 0.305845`, `cll_step8 = 1.107675`) acquired positive above-chance rule execution within the bounded 300-step public-posterior pilot, Gate 08 **cannot** settle whether `d` contributes positively during successful high-accuracy learning (`H2` remains **unresolved / contingent negative**). What Gate 08 *does* audit cleanly is numerical sensitivity and bounded perturbation invariants of `(e_4, d_4) -> (e_8, d_8)` in the trained weights.

## 2. Primary `Fresh_Canon_Full_108` Interventions (Step 4 -> Step 8)
| Intervention | `F16` (`s20261204`) Acc / CLL / Max `|dP|` | `F16` (`s20261205`) Acc / CLL / Max `|dP|` | `J16` (`s20261204`) Acc / CLL / Max `|dP|` | `J16` (`s20261205`) Acc / CLL / Max `|dP|` |
|---|---|---|---|---|
| `1_full_native` | `0.336806 / 1.101280 / 0.0` | `0.339120 / 1.098817 / 0.0` | `0.304977 / 1.108852 / 0.0` | `0.306713 / 1.106498 / 0.0` |
| `2_zero_d_regrow` | `0.343171 / 1.100841 / 0.023956` | `0.345486 / 1.098968 / 0.026836` | `0.303819 / 1.108836 / 0.002928` | `0.303819 / 1.106602 / 0.002654` |
| `3_zero_d_persistent` | `0.328704 / 1.101178 / 0.033012` | `0.336227 / 1.098894 / 0.045182` | `0.303241 / 1.108794 / 0.003855` | `0.302083 / 1.106691 / 0.004506` |
| `4_cross_rule_shuffle_d` | `0.337963 / 1.100953 / 0.028510` | `0.342014 / 1.099041 / 0.041358` | `0.305556 / 1.108861 / 0.003057` | `0.307292 / 1.106496 / 0.000353` |
| `5_norm_matched_random_d` | `0.342593 / 1.100889 / 0.034251` | `0.348958 / 1.098912 / 0.030674` | `0.302083 / 1.108834 / 0.003291` | `0.303819 / 1.106570 / 0.005414` |
| `6_separately_trained_d0` | `0.333333 / 1.100652 / 0.392009` | `0.335648 / 1.098468 / 0.129844` | `0.300926 / 1.112358 / 0.046822` | `0.296296 / 1.107777 / 0.027180` |
| `7_frozen_e_d_at_step4` | `0.349537 / 1.099707 / 0.082476` | `0.337963 / 1.098765 / 0.088505` | `0.311921 / 1.102657 / 0.043247` | `0.314815 / 1.101848 / 0.031762` |
| `8_withheld_feedback` | `0.324653 / 1.098612 / 0.162639` | `0.324653 / 1.098612 / 0.115833` | `0.324653 / 1.098613 / 0.084071` | `0.324653 / 1.098613 / 0.054835` |

## 3. Secondary `III-H1 Pop_K (216)` Suffix Check (`s20261204`)
- `F16` (`Pop_K`): `acc_step4 = 0.334201 -> acc_res8 = 0.333623` vs `acc_red8 = 0.328414` (`res_cll_gain_ci = -2e-6 [-0.000309, +0.000320]`).
- `J16` (`Pop_K`): `acc_step4 = 0.306134 -> acc_res8 = 0.306713` vs `acc_red8 = 0.305845` (`cll_step4 = 1.103125 -> cll_res8 = 1.109697`, drifting further away from calibrated uniform).
- Notice `d` did become dynamically non-zero (`||d||_2 = 0.8055` for `F16` and `0.8728` for `J16` at step 8) and nudged suffix output probabilities (`|dP| = 0.024–0.045` in `F16`, `0.003–0.005` in `J16`), without creating net rule acquisition.
