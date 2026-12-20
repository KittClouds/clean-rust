# Stage F — Admission Residual & Calibration Competition Atlas

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipts:** `STAGE-E-FACTORIAL.json`, `STAGE-F-COMPETITION.json`

## 1. Occurrence-Level False Positive & Rejection Residuals

| Tier & Treatment | `TP_exact` | `neFA` (Non-Entity) | Trailing Partial | Left Exp | Right Exp | Disjoint FP | Inaccessible FN | Rejected Accessible FN | Type Error (`on TP`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `AR_FRESH T00` | `60` | `0` | `0` | `0` | `0` | `70` | `900` | `80` | `45` |
| `AR_FRESH T01 (Frozen A3)` | `480` | `0` | **`420`** | `0` | `80` | `140` | `110` | `450` | `390` |
| `AR_FRESH T11_RAW050` | `480` | `0` | **`160`** | `0` | `80` | `140` | `110` | `450` | `382` |
| `AR_FRESH T11_CAL (0.80)` | `220` | `0` | **`0`** | `0` | `0` | **`0`** | `110` | **`710`** | `175` |
| `R5 T01 (Frozen A3)` | `320` | `0` | `16` | `0` | `0` | `84` | `0` | `0` | `176` |
| `R5 T11_RAW050` | `320` | `0` | **`0`** | `0` | `0` | `84` | `0` | `0` | `192` |
| `DEV_ORIGINAL T11_CAL` | `754` | `0` | **`0`** | `0` | `0` | `0` | `0` | `30` | **`0`** |

## 2. Calibration Curve Sensitivity & Boundary Suppression

- On `Split::Calibration` (`T11`), monotonic existence sweep `[0.15, 0.25, 0.35, 0.50, 0.65, 0.80]` climbs from `0.6555` -> `0.6795` -> `0.7195` -> `0.8355` -> `0.9209` -> **`0.9845` (`tau_exist = 0.80`)**, reaching **`eF1 = jF1 = 0.9805` (`P = 1.0000`)** on `DEV_ORIGINAL`.
- Applying that exact frozen `0.80` cutoff to `AR_FRESH` collapses FPs to `0` (`P = 1.0000`) but rejects `710` accessible entities because unseen syntactic contexts shift existence log-odds lower than `Split::Calibration`.
- **Stage F Bounded Nested-Safe Suppression (`T11_STAGE_F_CAL_NESTED_SAFE_SUPPRESS`):** Eliminates weak strictly-subsumed fragments while preserving spans `>= 0.85`. On `AR_FRESH` at `tau = 0.80`, zero FPs remain (`480` predicted on `T11_CAL`? No, `220` predicted on `AR_FRESH`), tying `T11_CAL` cleanly without suppressing any true prediction (`220 == 220`).
- **Non-entity Rejection Intact:** Across ALL `160` explicit `AR_FRESH` non-entities (including capitalized distractors in `AR10`/`AR11`) and `160` `R5` non-entities, `neFA = 0` under EVERY treatment (`T00`, `T01`, `T10`, `T11`)!
