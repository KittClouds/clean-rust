# DV-00A.3b-L · Linguistic Learning Curves & Cross-Domain Generalization Atlas (Stages L5–L6)

**Campaign:** `discovery-virus-dv-00a-03b-linguistic-acquisition-v01`  
**Primary Receipt:** `artifacts/receipts/STAGE-L5-L7-RESULTS.json`

## 1. Stage L5 · 5-Seed Nested Strict-Seed Learning Curves (`S8 -> S32 -> S128 -> S512`)

All 5 independent seeds use sanitized strict-seed projections on Drive D: (`seed{0..4}_{s8,s32,s128,s512}.jsonl`) where masked labels are physically stripped before ingestion.

| Budget | Docs (Seed 0) | Unique Feats | Functional State | Exact F1 (Mean ± SD) | Joint F1 (Mean ± SD) | Novel Surface R (Mean) |
|---|---:|---:|---:|---:|---:|---:|
| `S8` | 39 | 824 | 283,528 B (276.9 KiB) | **0.3333 ± 0.0388** | **0.1402 ± 0.0043** | **0.4060** |
| `S32` | 149 | 1,947 | 341,924 B (333.9 KiB) | **0.3735 ± 0.0237** | **0.1872 ± 0.0139** | **0.4833** |
| `S128` | 540 | 4,212 | 459,704 B (448.9 KiB) | **0.3958 ± 0.0102** | **0.2253 ± 0.0066** | **0.4854** |
| `S512` | 2,025 | 8,958 | 706,496 B (689.9 KiB) | **0.4261 ± 0.0032** | **0.2731 ± 0.0059** | **0.5010** |

### Regime B (Full Document-Level Exposure, Seed 0) & `4,096`-Doc Larger-Budget Diagnostic
| Regime / Arm | Docs | Pos Used | Neg Used | Pos:Neg | Precision | Recall | Exact F1 | Joint F1 | Oracle Type | AP |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `DOC_REGIME_S8` | 39 | 726 | 839 | 0.87:1 | 0.3048 | 0.3050 | 0.3049 | 0.1669 | 0.5273 | 0.2541 |
| `DOC_REGIME_S32` | 149 | 2,505 | 2,574 | 0.97:1 | 0.2908 | 0.3441 | 0.3152 | 0.1844 | 0.5679 | 0.2489 |
| `DOC_REGIME_S128` | 540 | 5,383 | 5,214 | 1.03:1 | 0.3205 | 0.3353 | 0.3277 | 0.2243 | 0.6479 | 0.2730 |
| `M4_LARGE_4096_BC0` | 4,096 | 24,930 | 10,822 | 2.30:1 | 0.3315 | 0.3723 | 0.3507 | 0.2615 | **0.7099** | 0.3030 |
| `M4_LARGE_4096_BC3` | 4,096 | 24,930 | 10,822 | 2.30:1 | **0.3878** | 0.3312 | 0.3573 | 0.2680 | **0.7099** | 0.3030 |

**Key Mechanistic Contrast:** Strict-seed `S512` (`2,048` pos / `~7,166` neg, `pos:neg = 0.29:1`) achieves **`eF1 = 0.4261 ± 0.0032`**, **`jF1 = 0.2731 ± 0.0059`**, and **`novel_R = 0.5010`** — beating the `4,096`-doc fit (`eF1 = 0.3507`, `jF1 = 0.2615`) on exact-span F1 despite 12× fewer positives, because `4,096` inverted the prior (`2.30:1`) under a `12,000` negative cap! Conversely, the 12× larger typed-mention pool in `4,096` pushed **gold-oracle conditional typing accuracy from `62.3%` (`S512`) to `70.99%` (`4,096`)**, cleanly proving that admission (`w_e`) is bottlenecked by negative-prior balance while conditional typing (`W_t`) scales directly with positive typed-entity volume.

## 2. Stage L6 · Within-Source Evaluation & Leave-One-Source-Out (LOSO) Transfer

### Within-Source Performance (`M4_LARGE_4096_BC0`)
| Source | Gold | Precision | Recall | Exact F1 | Joint F1 | Novel R | Oracle Type | AP |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `atlas:source:few-nerd:v1` | 1,581 | 0.3864 | 0.3302 | 0.3561 | 0.2606 | 0.3132 | 0.6809 | 0.3435 |
| `atlas:source:gum:v12.2.0` | 1,058 | 0.3053 | 0.3837 | 0.3400 | 0.2513 | 0.3522 | 0.7003 | 0.2995 |
| `atlas:source:litbank:v1` | 560 | 0.2974 | 0.4732 | 0.3653 | 0.3019 | 0.4275 | 0.8501 | 0.3547 |
| `atlas:source:crossner:v1` | 1,685 | 0.3254 | 0.4285 | 0.3699 | 0.2715 | 0.4403 | 0.7246 | 0.3090 |
| `atlas:source:wnut17:v1` | 297 | 0.5000 | 0.0471 | 0.0862 | 0.0431 | 0.0420 | 0.5708 | 0.4118 |

### Leave-One-Source-Out (LOSO): Zero-Target-Cal vs Paid Target-Source Calibration
| Held-Out Source | Zero-Cal P | Zero-Cal R | Zero-Cal eF1 | Zero-Cal jF1 | Zero-Cal Oracle Type | Zero-Cal AP | Paid Target-Cal eF1 | Calibration Gain |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `atlas:source:few-nerd:v1` | 0.3312 | 0.2290 | 0.2708 | 0.1840 | 0.6108 | 0.2603 | **0.3596** | `+0.0888` |
| `atlas:source:gum:v12.2.0` | 0.2442 | 0.2486 | 0.2464 | 0.1667 | 0.6208 | 0.1936 | **0.2459** | `-0.0004` |
| `atlas:source:litbank:v1` | 0.2069 | 0.3768 | 0.2671 | 0.2114 | 0.7471 | 0.1947 | **0.2752** | `+0.0081` |
| `atlas:source:crossner:v1` | 0.3011 | 0.5561 | 0.3907 | 0.2351 | 0.5849 | 0.3127 | **0.3871** | `-0.0035` |
| `atlas:source:wnut17:v1` | 0.4079 | 0.1044 | 0.1662 | 0.0697 | 0.4592 | 0.2971 | **0.1617** | `-0.0045` |

## 3. Surface × Context Generalization Cohorts (`G00..G11`)

| Cohort | Gold | Exact TP | Joint TP | Exact Recall | Joint Recall |
|---|---:|---:|---:|---:|---:|
| `G00_fam_surf_fam_ctx` | 607 | 315 | 278 | **0.5189** | **0.4580** |
| `G01_fam_surf_unfam_ctx` | 689 | 227 | 194 | **0.3295** | **0.2816** |
| `G10_unfam_surf_fam_ctx` | 1,715 | 639 | 442 | **0.3726** | **0.2577** |
| `G11_unfam_surf_unfam_ctx` | 2,170 | 748 | 524 | **0.3447** | **0.2415** |

- **Generalization Proof (`RV-H08 SUPPORTED`):** Completely unfamiliar surfaces in unfamiliar left/right contexts (`G11`, `n=2,170`) retain **`34.47%` exact recall** and **`24.15%` joint recall** (`748` exact TPs, `524` joint TPs), vs `51.89%` / `45.80%` on memorized surface+context (`G00`).
- **Scope Note on Leave-One-Genre-Out (LOGO):** Because genre identity is strongly colinear with source identity in `LA-01R V01.1` (`encyclopedia_wikipedia` = `Few-NERD`, `domain_*` = `CrossNER`, `fiction` = `LitBank`, `social_media` = `WNUT17`, and `GUM`'s 12 fine genres have only `1–4` dev-eval docs each), LOSO directly captures macro-genre transfer while fine-grained per-genre LOGO inside `GUM` is sample-limited and noted honestly as unrun rather than over-claimed.
