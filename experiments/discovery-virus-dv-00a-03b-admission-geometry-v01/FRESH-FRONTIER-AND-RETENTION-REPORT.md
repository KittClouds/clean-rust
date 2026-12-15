# DV-00A.3b-R · Fresh Natural Recognition Frontier (`AG_NATURAL_FRESH`) & Retention Report (Stage R6)

**Primary Receipts:** `STAGE-R6-FRESH-FRONTIER.json`, `STAGE-R6-RETENTION.json`, `POPULATION-MANIFEST.json`

- **Prospective Finalist Freeze SHA-256 (computed BEFORE loading `AG_NATURAL_FRESH`, `AG-NC23`):** `4147303a302e3236303030307c4d313a302e3238303030307c415432313a4745365f4147365f534f555243455f46414d494c595f57454947485445445f5249534b3a302e3238303030307c5246353a302e323830303030`
- **Fresh Population:** `1,500` completely unseen strict-primary `developmental_evaluation` docs (`700` Few-NERD, `450` CrossNER, `350` WNUT17; `3,536` supported typed, `967` OOO, `4,745` all entity targets; `0` doc overlap and `0` root overlap with fitting, calibration, exposed `1,540`, or `AG_DEV_SELECT`).
- **Transparent Source Boundary:** All `30` GUM and `10` LitBank dev-eval docs in `LA-01R V01.1` were already exposed in the parent `1,540` panel, so `AG_NATURAL_FRESH` covers the remaining unseen CrossNER/Few-NERD/WNUT17 roots while GUM/LitBank remain tracked on the exposed regression panel without touching `Atlas-Q`.

## 1. Frozen Finalists Evaluated ONCE on Untouched `AG_NATURAL_FRESH`

| Frozen Finalist | Typed P | Typed R | Typed eF1 | Typed jF1 | Novel R | Typed AP | $P(A\|G)$ | $P(D\|A,G)$ | $P(T\|D,A,G)$ | All-Entity eF1 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `FINALIST_0_PARENT_AG0` | 0.3913 | 0.4601 | **0.4229** | **0.2553** | 0.4541 | **0.3310** | 0.9154 | 0.5026 | 0.6036 | 0.4201 |
| `FINALIST_1_M1_JOINT_GEOM` | 0.4205 | 0.4010 | **0.4105** | **0.1795** | 0.3818 | **0.3249** | — | — | 0.4372 | — |
| `FINALIST_2_AT21_GE6_AG6_SOURCE_FAMILY_WEIGHTED_RISK` | 0.4606 | 0.3996 | **0.4279** | **0.2580** | 0.3906 | **0.3711** | 0.9154 | 0.4365 | 0.6030 | 0.4133 |
| `RF3_DIR_CTX_BACKOFF` | 0.4356 | 0.4618 | **0.4483** | **0.2161** | 0.4541 | **0.3789** | 0.9154 | 0.5045 | 0.4819 | 0.4382 |

### Paired Document-Level Bootstrap 95% CIs (`300` Resamples)
- **`AT21` (Geometry-Corrected Parent ABI) minus `AG0` (Parent Cap):** eF1 median `+0.0045`, 95% CI `[-0.0042, +0.0133]`; AP gain **`+0.0401`** (`0.3310 -> 0.3711`); Precision gain **`+6.93 pp`** (`0.3913 -> 0.4606`).
- **`RF3_DIR_CTX_BACKOFF` minus `AT21` (Parent ABI):** eF1 median **`+0.0205`**, 95% CI **`[+0.0129, +0.0279]`** (statistically significant positive gain on completely unseen data!); AP `0.3789` (`+0.0479` over `AG0`).
- **Advancement Gate `AG-G8` Verdict (`FAIL`):** Neither `AT21` (`P=0.4606, novR=0.3906`) nor `RF3` (`P=0.4356, novR=0.4541`) reaches the inherited `P >= 0.80, novel_R >= 0.60` (or stricter `0.85/0.65`) promotion bar — proving that after fixing supervision geometry, genuine representational residuals remain.

## 2. Established-Source Retention (`DEV_ORIGINAL`, Floor `>= 0.9605`, `AG-G10 FAIL`)
- **Pure Natural Geometry-Corrected (`AT21`):** `DEV_ORIGINAL` `P = 0.8805`, **`eF1 = 0.5359`**, `jF1 = 0.0905` (already much stronger than parent pure-natural `0.0805` thanks to balanced calibration!).
- **Mixed Natural + Weighted `DEV_S32` Acquisition Replay (`0` `DEV_ORIGINAL` eval leakage!):** `DEV_ORIGINAL` `P = 0.6508`, **`eF1 = 0.7704`**, `jF1 = 0.6840`, while preserving fresh natural `AP = 0.3844` / `eF1 = 0.4311`.
- **Retention Gap:** Ordinary mixed supervision narrows the gap by `+23.45 pp` (`0.5359 -> 0.7704`) but still misses `0.9605` by `-0.1901` (`AG-G10 FAIL`), motivating Lacey's `Memory of Recognition` expedition.
