# FPI-00 Stage 0B.2B-I-G — Novelty and Protected-Population Firewall (`Gate 04`)

Audited across the existing opened **`108` `TUNE_R` episodes** (`27` opened `DEV_TUNE` rules) BEFORE any model execution ([ADAPTER-INFORMATION-FIREWALL.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-coordinate-bridge-0b2big-v01/ADAPTER-INFORMATION-FIREWALL.json)).

## 1. Transformed Operation Partition Breakdown (Evaluator-Only Audit)

| Policy | Total `TUNE_R` | `TUNE -> DEV_TRAIN` | **`TUNE -> DEV_TUNE` (Novel Both Frames)** | Excluded: `DEV_PREFLIGHT` | Excluded: `DEV_CONFIRM` (`Sealed`) | Total Admitted |
|---|---:|---:|---:|---:|---:|---:|
| **`G1_lex_canonical`** | `108` | `61` (`976 q`) | **`18` (`288 q`)** | `13` | `16` | **`79`** (`61` unique transformed rules) |
| **`G2_scramble_control`** | `108` | `52` (`832 q`) | **`4` (`64 q`)** | `24` | `28` | **`56`** (`14` unique rules) |
| **`G3_pres_order`** | `108` | `62` (`992 q`) | **`13` (`208 q`)** | `10` | `23` | **`75`** (`60` unique rules) |

## 2. Matched Common Cohorts & Firewall Rules

- **Strict Protected Exclusion:** All episodes whose transformed rule falls into `DEV_PREFLIGHT` or `DEV_CONFIRM` (`54` rules unmaterialized and untouched) are excluded before participant evaluation.
- **Primary Paired `G1 vs G0` Cohort (`Cohort_G1_79`):** All `79 / 108` `G1`-authorized episodes (`1,264` queries), explicitly decomposed into:
  - **`TUNE -> DEV_TRAIN` (`61` eps, `976 q`):** Tests whether normalization maps unfamiliar rules back into seen training rule identities.
  - **`TUNE -> DEV_TUNE` (`18` eps, `288 q` across distinct `DEV_TUNE` rules):** Strict novel-operation stratum unseen during offline training in **both** original and transformed coordinates.
- **3-Way Scramble Intersection (`Cohort_G012_41`):** `41 / 108` common authorized across `G0`, `G1`, and `G2` (`33` `TRAIN`, `8` `TUNE`).
- **Basis Sensitivity Intersection (`Cohort_G13_55`):** `55 / 108` common authorized across `G1` and `G3` (`15` `TUNE`).
- **Authorized `A3` Alternate Operations:** Every alternate operation pair was verified strictly authorized (`DEV_TRAIN | DEV_TUNE`) in BOTH original and `G1`-transformed coordinates.
