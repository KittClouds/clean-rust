# DV-00A.3b-R · Admission Ranking, Supervision Geometry & Experience vs Weighting Atlas (Stages R1, R2, R2-B)

**Primary Receipts:** `STAGE-R1-RANKING-ANATOMY.json`, `STAGE-R2-GEOMETRY.json`, `STAGE-R2B-EXPERIENCE-VS-WEIGHTING.json`

## 1. Stage R1 · Retrospective Operating-Point Feasibility & 7-Population Score Census (Exposed `1,540` Panel)

| Model | Scope | AP | Oracle Best eF1 (P / R) | $\max R_{\text{novel}}$ at $P\ge 0.80$ | $\max R_{\text{novel}}$ at $P\ge 0.85$ | $\max P$ at $R_{\text{novel}}\ge 0.60$ | $\max P$ at $R_{\text{novel}}\ge 0.65$ |
|---|---|---:|---:|---:|---:|---:|---:|
| `PARENT_AG0_10822` | Supported Typed | 0.2890 | 0.4029 (0.364/0.452) | 0.0005 | 0.0005 | 0.2392 | 0.2141 |
| `GEOM_GE6` (Parent ABI) | Supported Typed | 0.3269 | 0.4132 (0.392/0.437) | 0.0013 | 0.0008 | 0.2575 | 0.2242 |
| `GEOM_GE6` (Parent ABI) | All Entities | 0.3299 | 0.4165 (0.404/0.430) | 0.0010 | 0.0006 | 0.2355 | 0.1933 |

- **7-Population Logit Separation (`GEOM_GE6`):**
| Population | Count | Mean Logit | p10 | p50 | p90 |
|---|---:|---:|---:|---:|---:|
| `1_EXACT_SUPPORTED_ENTITIES` | 4,337 | -0.585 | -1.963 | -0.528 | +0.772 |
| `2_EXACT_UNSUPPORTED_ENTITIES` | 976 | -1.297 | -3.179 | -1.229 | +0.415 |
| `3_GROUNDED_NON_ENTITIES` | 1,924 | -2.380 | -3.723 | -2.463 | -0.866 |
| `4_INCORRECT_PARTIAL_SPANS` | 21,156 | -2.246 | -3.988 | -1.984 | -0.834 |
| `5_EXPANDED_INTERVALS` | 7,486 | -2.291 | -3.889 | -2.283 | -0.629 |
| `6_DISJOINT_FALSE_POSITIVES` | 23,228 | -3.082 | -4.540 | -3.179 | -1.502 |
| `7_UNRESOLVED_CANDIDATES` | 8 | -1.835 | -2.677 | -1.417 | -0.764 |

**Stage R1 Error Anatomy Verdict:** `RANKING_LIMITED` + `BOUNDARY_DISCRIMINATION_LIMITED` + `REPRESENTATION_LIMITED`. Even at a retrospective oracle threshold on the geometry-corrected Parent-ABI model, $\max R_{\text{novel}}$ at $P \ge 0.80$ is `0.0013` and $\max P$ at $R_{\text{novel}} \ge 0.60$ is `0.2575`, proving that no threshold shift alone can satisfy `AG-G8` (`0.80/0.60`). Notice also that `4_INCORRECT_PARTIAL_SPANS` and `5_EXPANDED_INTERVALS` sit far closer in logit space to `1_EXACT_SUPPORTED_ENTITIES` than `6_DISJOINT_FALSE_POSITIVES`.

## 2. Stage R2 · Nested 3-Seed Ratio Sweep (`24,930` Fixed Positives, Frozen Parent ABI `dim=15,343`)

Strict nesting $N_0 \subseteq N_1 \subseteq N_{3.5} \subseteq N_4 \subseteq N_8$ verified (`AG-NC10: True`); `0` shortfall across all ratios (`max_lawful_neg = 216,018`).

| Arm | Lawful Negs | Pos % | Exposed AP (Mean ± SD) | Exposed eF1 | Exposed jF1 | `AG_DEV_SELECT` AP | Final `||grad||_inf` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `AG0_ORIGINAL_CAP_10822` | 10,822 | 69.73% | **0.3452 ± 0.0000** | 0.4169 | 0.2442 | **0.3348** | `7.63e-03` |
| `AG1_RATIO_1_TO_1` | 24,930 | 50.00% | **0.3586 ± 0.0023** | 0.4295 | 0.2574 | **0.3510** | `1.31e-02` |
| `AG2_RATIO_1_TO_3_5` | 87,255 | 22.22% | **0.3756 ± 0.0032** | 0.4338 | 0.2582 | **0.3662** | `1.65e-03` |
| `AG3_RATIO_1_TO_4` | 99,720 | 20.00% | **0.3744 ± 0.0027** | 0.4335 | 0.2587 | **0.3650** | `1.26e-02` |
| `AG4_RATIO_1_TO_8` | 199,440 | 11.11% | **0.3789 ± 0.0009** | 0.4291 | 0.2541 | **0.3682** | `1.15e-03` |
| `AG5_REPRESENTATIVE_ALL_LAWFUL` | 216,018 | 10.35% | **0.3788 ± 0.0000** | 0.4327 | 0.2568 | **0.3680** | `1.08e-03` |
| **`GE6_AG6_SOURCE_FAMILY_WEIGHTED_RISK`** | 216,018 | weighted | **0.3906** | 0.4244 | 0.2526 | **0.3819** | `9.30e-03` |

## 3. Stage R2-B · Distinct Negative Experience (`GE1`) vs Statistical Weighting (`GE2`) vs Repetition (`GE3`) vs Intercept Shift (`GE5`)

| Treatment | Family | Unique Negs | $\alpha_-$ | Exposed AP | `AG_DEV_SELECT` AP | Exposed eF1 | Exposed P | Exposed R | ECE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `AG0_ORIGINAL_CAP_10822` | `GE0_ORIGINAL_WEIGHTS` | 10,822 | 1.00 | **0.3452** | 0.3348 | 0.4169 | 0.4079 | 0.4264 | 0.0527 |
| `GE2_WEIGHTED_1_TO_1` | `GE2_REWEIGHTED_EXISTING_NEGATIVES` | 10,822 | 2.30 | **0.3581** | 0.3477 | 0.4261 | 0.4114 | 0.4418 | 0.0418 |
| `GE2_WEIGHTED_1_TO_3_5` | `GE2_REWEIGHTED_EXISTING_NEGATIVES` | 10,822 | 8.06 | **0.3711** | 0.3598 | 0.4274 | 0.4266 | 0.4283 | 0.0208 |
| `GE2_WEIGHTED_1_TO_4` | `GE2_REWEIGHTED_EXISTING_NEGATIVES` | 10,822 | 9.21 | **0.3769** | 0.3654 | 0.4296 | 0.4282 | 0.4310 | 0.0182 |
| `GE2_WEIGHTED_1_TO_8` | `GE2_REWEIGHTED_EXISTING_NEGATIVES` | 10,822 | 18.43 | **0.3766** | 0.3636 | 0.4289 | 0.4136 | 0.4453 | 0.0045 |
| `GE3_REPEATED_2X` | `GE3_REPEATED_PRESENTATIONS` | 10,822 | 1.00 | **0.3557** | 0.3454 | 0.4253 | 0.4060 | 0.4464 | 0.0427 |
| `GE3_REPEATED_4X` | `GE3_REPEATED_PRESENTATIONS` | 10,822 | 1.00 | **0.3585** | 0.3486 | 0.4271 | 0.4090 | 0.4468 | 0.0364 |
| `GE3_REPEATED_8X` | `GE3_REPEATED_PRESENTATIONS` | 10,822 | 1.00 | **0.3710** | 0.3598 | 0.4279 | 0.4270 | 0.4287 | 0.0209 |
| `GE5_AG0_RAW_UNSHIFTED` | `GE5_RAW_UNSHIFTED_REF` | — | 1.00 | **0.3452** | — | 0.2569 | 0.1529 | 0.8029 | 0.4178 |
| `GE5_INTERCEPT_PRIOR_CORRECTION` | `GE5_INTERCEPT_PRIOR_CORRECTION` | — | 1.00 | **0.3452** | — | 0.1850 | 0.5082 | 0.1131 | 0.0255 |
| `GE6_AG6_SOURCE_FAMILY_WEIGHTED_RISK` | `GE6_SOURCE_AND_FAMILY_WEIGHTED_RISK` | 216,018 | 1.00 | **0.3906** | 0.3819 | 0.4244 | 0.4586 | 0.3949 | 0.0082 |

### Central Causal Finding (Answering the Owner's Refinement)
- **Exact statistical reweighting (`GE2_1_TO_4`, `10,822` existing negatives, $\alpha_- = 9.21$, ZERO new labels) achieved `AP = 0.3769` (`selAP = 0.3654`, `ECE = 0.0182`) — capturing `94%` of the gain of acquiring `20×` more uniform distinct negatives (`GE1 AG4`: `199,440` negatives, `AP = 0.3789`, `selAP = 0.3682`)!**
- **Repeated presentations (`GE3_8X`, `8×` `10,822` = `3.47:1` ratio) produced `AP = 0.3710` / `selAP = 0.3598`, matching `GE2_1_TO_3_5` (`AP = 0.3711` / `selAP = 0.3598`) to 4 decimal places** — confirming pure repetition adds zero new information.
- **Intercept-only prior correction (`GE5`) left AP identically unchanged (`0.3452 -> 0.3452`, `delta = 0.00e0`), while reducing ECE `16.4×` (`0.4178 -> 0.0255`)** — cleanly separating calibration scale from discrimination ranking (`AG-NC17`).
- **HOWEVER, source- and boundary-family-weighted risk on the full lawful pool (`GE6`) reached `AP = 0.3906` (`selAP = 0.3819`, `+0.0137 AP` above `GE2` and `+0.0117 AP` above uniform `GE1`)**, demonstrating that targeted *distributional quality* (boundary contrasts + per-source prevalence balancing) supplies extra discriminative information beyond uniform weighting.
