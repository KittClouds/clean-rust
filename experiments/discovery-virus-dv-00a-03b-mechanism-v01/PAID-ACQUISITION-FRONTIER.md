# Paid Acquisition Frontier (`160 + 0/+8/+16/+32 · GA-H06`)

**Artifact:** [STAGE-M5-SUPERVISION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M5-SUPERVISION.json) (`paid_acquisition_ladder_160_plus`)

## 1. Marginal Competence Return vs Acquisition Cost

Starting from the grounded source base (`S32 = 160`, `0` new-target docs -> `eF1 = 0.3303, AP = 0.6136`), we measure exact marginal exact-F1 return across matched `+8`, `+16`, and `+32` acquisition increments under informative (`INFORMATIVE_SG4`) vs redundant (`REDUNDANT_SG5`) policies:

| Added Docs | Strategy | Derived Negatives Added | Selection Ops | Train (ms) | Retained Bytes | Exact P | Exact R | Exact F1 | Eval AP |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `+0` (`160`) | `BASE_SG0` | `0` | `0` | `76.72` | `204,112` | `0.6434` | `0.2222` | `0.3303` | `0.6136` |
| `+8` | `INFORMATIVE_SG4` | `40` | `3,806` | `84.14` | `211,812` | `0.6257` | `0.2826` | `0.3894` | `0.6080` |
| `+8` | `REDUNDANT_SG5` | `32` | `9` | `77.65` | `211,636` | `0.5945` | `0.3152` | **`0.4120`** | `0.5856` |
| `+16` | `INFORMATIVE_SG4` | `80` | `3,806` | `86.51` | `214,848` | `0.6487` | **`0.6111`** | **`0.6294`** | `0.5666` |
| `+16` | `REDUNDANT_SG5` | `64` | `17` | `85.13` | `212,560` | `0.6044` | `0.3007` | `0.4016` | `0.5621` |
| `+32` | `INFORMATIVE_SG4` | `160` | `3,806` | `94.94` | `221,316` | `0.5643` | `0.5568` | **`0.5605`** | `0.5333` |
| `+32` | `REDUNDANT_SG5` | `128` | `33` | `89.24` | `214,804` | `0.6242` | `0.3611` | `0.4575` | `0.5474` |

## 2. Empirical Interpretation (`GA-H06 = SUPPORTED_WITHIN_SCOPE`)

- **`+8` boundary:** At only `+8` documents, redundant repetition (`0.4120` eF1) slightly edged informative selection (`0.3894` eF1) before covering enough independent new directions.
- **`+16` & `+32` breakout:** Once informative diversity crosses `+16` documents (`0.6294` eF1 vs `0.4016` redundant, `+0.2278` delta), informative acquisition unlocks `+0.2991` exact F1 over zero-new-target baseline (`0.3303 -> 0.6294`) and maintains a clear `+0.1030` lead at `+32` (`0.5605` vs `0.4575`), validating FIREFLY `CA-3` rank-coverage predictions within synthetic acquisition bounds (full pooled `M4` at `384` `GA_ACQ` docs reaches `0.8813` eF1).
