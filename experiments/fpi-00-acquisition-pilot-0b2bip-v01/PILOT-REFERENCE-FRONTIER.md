# FPI-00 Stage 0B.2B-I-P — Pilot Reference Frontier

Exact mathematical and algorithmic baselines measured on materialized `DEV_TRAIN_0B2B` (`17,280` queries across `1,080` episodes) and `DEV_TUNE_0B2B` (`3,840` queries across `240` episodes) from `gate00_04_receipt.json`. `exact_parity_100pct = true` on both splits (`17,280/17,280` and `3,840/3,840`).

## 1. `DEV_TRAIN_0B2B` Reference Frontier (`1,080` episodes, `17,280` queries)

| Reference Model | Forced Acc | Clipped NLL | Brier | Coverage | Ident Acc / NLL | Unres Acc / NLL | Rank-5 Acc / NLL |
|---|---:|---:|---:|---:|---:|---:|---:|
| `1_NoSupport_FullUniform` | `0.33530` | `1.09861` | `0.66667` | `0.00000` | `0.33401 / 1.09861` | `0.33651 / 1.09861` | `0.34100 / 1.09861` |
| `1b_NoSupport_TrainPrior` | `0.33843` | `1.09859` | `0.66665` | `1.00000` | `0.33807 / 1.09858` | `0.33876 / 1.09860` | `0.33608 / 1.09861` |
| `1c_NoSupport_EvalOnlySplitOpt` | `0.36308` | `1.09530` | `0.66448` | `1.00000` | `0.36399 / 1.09518` | `0.36222 / 1.09542` | `0.36473 / 1.09478` |
| `2_ExactEpisodicLookup` | `0.33530` | `1.09861` | `0.66667` | `0.00000` | `0.33401 / 1.09861` | `0.33651 / 1.09861` | `0.34100 / 1.09861` |
| `3/4/5_GF3_ExactBayes` (`3,4,5` identical) | `0.65307` | `0.56641` | `0.34371` | `0.48443` | `1.00000 / 0.00000` | `0.32708 / 1.09861` | `1.00000 / 0.00000` |
| `6_NegativeCtrl_RealLinearLMS` | `0.31997` | `1.18697` | `0.71852` | `1.00000` | `0.31669 / 1.17326` | `0.32304 / 1.19984` | `0.31134 / 1.16332` |
| `7_AlgebraMatched_MW_GF3` | `0.65307` | `0.56690` | `0.34372` | `1.00000` | `1.00000 / 0.00102` | `0.32708 / 1.09861` | `1.00000 / 0.00012` |
| `EvalOnly_ExactSplitHypBank` | `0.76134` | `0.39711` | `0.25487` | `0.56296` | `1.00000 / 0.00000` | `0.53710 / 0.77023` | `1.00000 / 0.00000` |

## 2. `DEV_TUNE_0B2B` Reference Frontier (`240` episodes, `3,840` queries)

| Reference Model | Forced Acc | Clipped NLL | Brier | Coverage | Ident Acc / NLL | Unres Acc / NLL | Rank-5 Acc / NLL |
|---|---:|---:|---:|---:|---:|---:|---:|
| `1_NoSupport_FullUniform` | `0.33125` | `1.09861` | `0.66667` | `0.00000` | `0.33015 / 1.09861` | `0.33231 / 1.09861` | `0.31771 / 1.09861` |
| `1b_NoSupport_TrainPrior` | `0.32891` | `1.09869` | `0.66672` | `1.00000` | `0.32591 / 1.09876` | `0.33180 / 1.09863` | `0.32422 / 1.09868` |
| `1c_NoSupport_EvalOnlySplitOpt` | `0.43698` | `1.06273` | `0.64253` | `1.00000` | `0.43977 / 1.06040` | `0.43429 / 1.06498` | `0.43099 / 1.06636` |
| `2_ExactEpisodicLookup` | `0.33125` | `1.09861` | `0.66667` | `0.00000` | `0.33015 / 1.09861` | `0.33231 / 1.09861` | `0.31771 / 1.09861` |
| `3/4/5_GF3_ExactBayes` (`3,4,5` identical) | `0.66172` | `0.55875` | `0.33906` | `0.49141` | `1.00000 / 0.00000` | `0.33487 / 1.09861` | `1.00000 / 0.00000` |
| `6_NegativeCtrl_RealLinearLMS` | `0.34505` | `1.17628` | `0.71108` | `1.00000` | `0.34605 / 1.15834` | `0.34409 / 1.19362` | `0.34701 / 1.13764` |
| `7_AlgebraMatched_MW_GF3` | `0.66172` | `0.55929` | `0.33907` | `1.00000` | `1.00000 / 0.00111` | `0.33487 / 1.09861` | `1.00000 / 0.00015` |
| `EvalOnly_ExactSplitHypBank` | `0.92786` | `0.10684` | `0.07461` | `0.85156` | `1.00000 / 0.00000` | `0.85817 / 0.21006` | `1.00000 / 0.00000` |

## 3. Structural Key Takeaways from the Reference Frontier

1. **Exact separation of memory vs acquisition:** `2_ExactEpisodicLookup` sits strictly at uniform (`1.09861` NLL, `0.33125` `TUNE` acc), confirming disjoint query sets have zero verbatim support leakage.
2. **Real-linear control fails:** `6_NegativeCtrl_RealLinearLMS` hurts calibration (`1.17628` `TUNE` NLL vs `1.09861` uniform), confirming `mod 3` rules are genuinely non-linear in $\mathbb{R}^4$.
3. **Train-rule-memorization warning ceiling:** Notice `EvalOnly_ExactSplitHypBank` reaches `0.76134` (`TRAIN`) and `0.92786` (`TUNE` only if restricted oracle-like to `27` TUNE rules), whereas `1c_NoSupport_EvalOnlySplitOpt` reaches `0.36308` (`TRAIN`) simply from split-marginal bias—demonstrating why training-only accuracy improvement (`~0.33 -> 0.396`) can occur purely from `DEV_TRAIN` rule memorization without generalizing to `DEV_TUNE`.
