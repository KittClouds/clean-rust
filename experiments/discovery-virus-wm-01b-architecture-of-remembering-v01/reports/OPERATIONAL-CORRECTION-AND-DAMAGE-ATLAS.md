# Operational Correction and Damage Atlas (`SP0–SP7`, `Y`, `D`, `BC1` Cascades)

- **Accounting Identity Verified:** Every policy satisfies exact occurrence accounting `TP' = TP_0 + r - l`, `FP' = FP_0 + a - f`, and `UNK' = UNK_0 + u_add - u_rem` across all `245,935` P6 candidates (`200,783` `DA-REG` + `45,152` `DA-SELECT`).
- **Yield (`Y`):** `joint_r` (newly correct `EntityTyped` hits).
- **Damage (`D`):** `joint_l + joint_a` (baseline correct hits broken + new verified FPs introduced).

## 1. `DA-REG` (`326` Docs) Selective Policy Frontier (`DR7`, Offline)

| Policy | Joint F1 | `Delta Joint F1 (95% CI)` | `r` (`Y`) | `l` | `a` | `f` | Damage `D` | Net `Delta TP` | Net `Delta FP` | `rho` (Disp Changed) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `SP0_NONE` | 28.89% | `+0.00 pp` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0.00000 |
| `SP1_NAIVE_NEAREST` | 29.50% | `+0.61 pp [+0.09, +1.12]` | 296 | 201 | 297 | 311 | 498 | +95 | -14 | 0.00553 |
| `SP2_STRONGEST` | 29.28% | `+0.39 pp [+0.16, +0.62]` | 109 | 54 | 69 | 112 | 123 | +55 | -43 | 0.00146 |
| `SP3_CONFIDENCE_WEIGHTED` | 29.95% | `+1.05 pp [+0.82, +1.30]` | 178 | 29 | 70 | 183 | 99 | +149 | -113 | 0.00208 |
| `SP4_COMPETING_ABSTENTION` | 29.53% | `+0.64 pp [+0.48, +0.81]` | 119 | 24 | 92 | 128 | 116 | +95 | -36 | 0.00190 |
| `SP5_MULTI_WITNESS_AGREEMENT` | 29.77% | `+0.88 pp [+0.67, +1.10]` | 139 | 15 | 50 | 147 | 65 | +124 | -97 | 0.00159 |
| `SP6_CONTRADICTORY_CORRECTION` | 29.37% | `+0.47 pp [+0.34, +0.61]` | 77 | 1 | 69 | 70 | 70 | +76 | -1 | 0.00094 |
| `SP7_SELECTIVE_PRESERVATION` | 29.82% | `+0.93 pp [+0.71, +1.15]` | 149 | 18 | 56 | 158 | 74 | +131 | -102 | 0.00174 |
| `SP7_RESCUE` (`alpha_e=1.25`) | 30.28% | `+1.39 pp [+1.12, +1.67]` | 238 | 18 | 144 | 158 | 162 | +220 | -14 | 0.00268 |

## 2. `DA-SELECT` (`160` Clean Docs) Exact vs Joint & Partial-Annotation Bounds

- **Baseline `DR0_SP0_FROZEN_OFFICIAL`:**
  - Exact Span: `TP=2,310`, `FP_ver=1,899`, `UNK=131`, `P_cons=53.23%`, `P_ver=54.88%`, `R=36.42%`, `F1=43.25%`.
  - Joint Typed: `TP=1,016`, `FP_ver=2,005`, `UNK=97`, `P_cons=32.58%`, `P_ver=33.63%`, `R=36.89%`, `F1=34.60%`.
  - `CRAFT_clean (6)`: `Exact P=32.87%`, `Joint_pred=405` (OOO biomedical concepts, zero `K=4` typed gold).
- **Admission Rescue & Downstream `BC1` Cascade Effects:**
  - `DR7_SP7_RESCUE_OFFLINE` (`alpha_exist=1.25`, `rescue_q_min=0.12`):
    - On `DA-REG`: lifts Exact Span F1 **`37.48% -> 37.85%`** (`+0.37 pp`, `exact_r=98`, `exact_a=90`) and Joint Typed F1 **`28.89% -> 30.28%`** (`+1.39 pp [+1.12, +1.67]`), triggering **`1`** downstream `BC1` cascade suppression (`2` in Causal mode).
    - On `DA-SELECT`: lifts `Re-DocRED` Joint Typed F1 **`37.17% -> 38.10%`**, overall `34.60% -> 35.38%` (`+0.78 pp [+0.26, +1.30]`), triggering **`1`** downstream `BC1` cascade suppression, while adding `17` Exact FPs on `CRAFT_clean` (`CRAFT Exact P: 32.87% -> 32.44%`).
- **Typing-Only `DR7_SP7_RG3_CONTINUOUS_MODULATED_OFFLINE` (Best Risk-Adjusted Incumbent):**
  - Zero `CRAFT` exact FP leakage (`CRAFT Exact P = 32.87% -> 32.87%`, `Joint_pred = 407` vs `405` baseline).
  - Joint Typed F1 on `DA-SELECT`: **`34.60% -> 35.39%`** (`+0.78 pp [+0.32, +1.28]`, `P(>0) = 1.000`, `r=31, l=6, a=18, f=34`, `rho=0.00208`).
  - `Re-DocRED (154)` Joint Typed F1: **`37.17% -> 38.02%`**, `P_cons=38.24%`, `P_ver=39.69%`, `UNK=99`.
  - `OA10` (`use_deferral=false`) diagnostic comparator on `DA-SELECT`: `33.90% -> 34.69%` (`r=33, l=9, a=9, f=33`).
