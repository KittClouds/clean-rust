# RECOGNITION-FRONTIER · DV VII Complete Natural, Regression & Latency Frontier

## 1. Untouched Fresh Natural Evaluation (`DV7_NATURAL_FRESH`: 1,284 docs)

| Treatment | AP | Exact P | Exact R | Exact F1 | Joint P | Joint F1 | Cond Type | Novel R | ECE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `C00_REF_RF0_ADM__RF0_TYP` | 0.3899 | 0.4667 | 0.3921 | **0.4262** | 0.2654 | **0.2424** | 56.88% | 38.96% | 0.0156 |
| `C01_TYP_RF0_ADM__RF1_TYP` | 0.3899 | 0.4667 | 0.3921 | **0.4262** | 0.2696 | **0.2462** | 57.77% | 38.96% | 0.0156 |
| `C10_ADM_RF3_ADM__RF0_TYP` | 0.4216 | 0.4555 | 0.4555 | **0.4555** | 0.2564 | **0.2564** | 56.31% | 45.11% | 0.0170 |
| `C11_COMPOSED_BC0` | 0.4216 | 0.4555 | 0.4555 | **0.4555** | 0.2608 | **0.2608** | 57.27% | 45.11% | 0.0170 |
| `C11_COMPOSED_BC1` | 0.4216 | 0.4790 | 0.4502 | **0.4641** | 0.2747 | **0.2662** | 57.36% | 44.44% | 0.0170 |
| `DV7_FINAL_COMPOSED_U4_BC1_DEF` | 0.4216 | 0.5046 | 0.4385 | **0.4692** | 0.2533 | **0.2355** | 62.32% | 43.36% | 0.0170 |

- **PR Operating-Point Frontier (`DV7_FINAL` on `DV7_NATURAL_FRESH`):** `max Novel R at P >= 0.80` = **0.0030** (`max P at Novel R >= 0.60` = **0.3298**); simultaneous `(P >= 0.80, Novel R >= 0.60)` **FAIL**.
- **Paired Bootstrap 95% CIs (`1,000` replicates):**
  - `C11_BC1 vs C00`: Exact F1 `+0.0379` `[+0.0302, +0.0460]`, Joint F1 `+0.0238` `[+0.0122, +0.0350]`
  - `C11_BC1 vs C10 (RF3 only)`: Joint F1 `+0.0098` `[-0.0002, +0.0192]`
  - `C11_BC1 vs C01 (RF1 only)`: Exact F1 `+0.0379` `[+0.0302, +0.0460]`, Joint F1 `+0.0200` `[+0.0140, +0.0270]`

## 2. Regression Panels & `DEV_ORIGINAL` Retention

| Panel & Treatment | AP | Exact F1 | Joint F1 | Cond Type | Novel R | Nested Kept |
|---|---:|---:|---:|---:|---:|---:|
| `REG_R_C00` | 0.3879 | 0.4183 | 0.2486 | 59.44% | 37.11% | 0/0 |
| `REG_R_C11_BC1` | 0.4186 | 0.4581 | 0.2723 | 59.44% | 43.60% | 0/0 |
| `REG_R_DV7_FINAL` | 0.4186 | 0.4638 | 0.2454 | 64.46% | 42.11% | 0/0 |
| `REG_L_C11_BC1` | 0.4422 | 0.4503 | 0.2765 | 61.40% | 41.21% | 209/794 |
| `REG_L_DV7_FINAL` | 0.4422 | 0.4540 | 0.2564 | 65.30% | 39.92% | 202/794 |

- **`DEV_ORIGINAL` Retention (`>= 0.9605`):** Pure natural eF1 = `0.5547`, Mixed `DEV_S32` replay eF1 = **0.7403** (`FAIL`).

## 3. Single-Threaded CPU-Only Latency (`3×5×30`, Frozen `.dv7cap`)

- **Host Isolation:** `PROVISIONAL_PARTIAL_ISOLATION` (median CPU = `32.03%`)
- **Shortrun Identity (`W1_shortrun`):** `13872` candidates, exact parity `1210` outputs (HashMap vs Flat Deferred)
- **Shortrun `DV7_COMPOSED_FLAT_DEFERRED`:** **`p50 = 60.72 ms`**, **`p95 = 71.89 ms`** (Inherited targets: `p50 <= 50 ms`, `p95 <= 100 ms`; Stricter: `45/55 ms`)

| Workload | Arm | Cands | Outs | p50 (ms) | p95 (ms) |
|---|---|---:|---:|---:|---:|
| `NL_CROSSNER_TECH` | `DV7_COMPOSED_FLAT_DEFERRED` | 4266 | 409 | 22.04 | 25.32 |
| `NL_CROSSNER_TECH` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 4266 | 409 | 40.09 | 44.39 |
| `NL_ENTITY_FREE` | `DV7_COMPOSED_FLAT_DEFERRED` | 3085 | 110 | 16.41 | 18.84 |
| `NL_ENTITY_FREE` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 3085 | 110 | 24.93 | 28.26 |
| `NL_GUM_NEWS` | `DV7_COMPOSED_FLAT_DEFERRED` | 1508 | 150 | 7.61 | 8.93 |
| `NL_GUM_NEWS` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 1508 | 150 | 13.12 | 14.68 |
| `NL_HIGH_DENSITY` | `DV7_COMPOSED_FLAT_DEFERRED` | 6792 | 711 | 36.72 | 40.12 |
| `NL_HIGH_DENSITY` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 6792 | 711 | 64.87 | 72.27 |
| `NL_LITBANK_NESTED` | `DV7_COMPOSED_FLAT_DEFERRED` | 2587 | 149 | 17.17 | 19.78 |
| `NL_LITBANK_NESTED` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 2587 | 149 | 29.34 | 31.89 |
| `NL_WNUT_UGC_LOWER` | `DV7_COMPOSED_FLAT_DEFERRED` | 5807 | 406 | 23.52 | 27.97 |
| `NL_WNUT_UGC_LOWER` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 5807 | 406 | 40.75 | 44.61 |
| `W0_mechanical_offsets` | `DV7_COMPOSED_FLAT_DEFERRED` | 26 | 2 | 0.04 | 0.07 |
| `W0_mechanical_offsets` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 26 | 2 | 0.06 | 0.13 |
| `W10_nested_overlap_stress` | `DV7_COMPOSED_FLAT_DEFERRED` | 51231 | 1423 | 134.30 | 150.60 |
| `W10_nested_overlap_stress` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 51231 | 1423 | 273.07 | 312.62 |
| `W1_shortrun` | `DV7_COMPOSED_FLAT_DEFERRED` | 13872 | 1210 | 60.72 | 71.89 |
| `W1_shortrun` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 13872 | 1210 | 69.14 | 99.69 |
| `W2_diverse_1x` | `DV7_COMPOSED_FLAT_DEFERRED` | 14517 | 45 | 57.93 | 64.07 |
| `W2_diverse_1x` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 14517 | 45 | 89.21 | 99.44 |
| `W7B_ENTITY_BEARING_ADVERSARIAL` | `DV7_COMPOSED_FLAT_DEFERRED` | 10999 | 1435 | 35.24 | 40.02 |
| `W7B_ENTITY_BEARING_ADVERSARIAL` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 10999 | 1435 | 70.65 | 78.11 |
| `W7_ORIG_RUNON_25K` | `DV7_COMPOSED_FLAT_DEFERRED` | 0 | 0 | 30.19 | 33.24 |
| `W7_ORIG_RUNON_25K` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 0 | 0 | 29.46 | 32.18 |
| `W9_entity_free_background` | `DV7_COMPOSED_FLAT_DEFERRED` | 14203 | 0 | 49.96 | 57.75 |
| `W9_entity_free_background` | `DV7_COMPOSED_HASHMAP_UNDEFERRED` | 14203 | 0 | 85.06 | 94.36 |
