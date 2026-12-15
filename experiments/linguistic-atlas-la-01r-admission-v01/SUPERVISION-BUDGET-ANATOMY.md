# Supervision Budget Anatomy & Exposure Accounting (`V01` vs `V01.1`)

**Receipt:** [V01-VS-V01.1-BUDGET-AUDIT.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/overlays/la-01r-v01.1/receipts/V01-VS-V01.1-BUDGET-AUDIT.json)

## 1. Defects Found in Original V01 Budgets (`budget_s8..s512_refs.json`)

While V01 budgets were nested (`S8 ⊂ S32 ⊂ S128 ⊂ S512`) and drew exclusively from `acquisition` (`0` non-acq), they contained **`K1` (`MultiCoNER v2`) contamination** and **cross-partition near-duplicate documents**:

| V01 Budget | Total | Nested? | `K1` MultiCoNER | Near-Dup Leaks | `D1` GUM Non-Entities |
|---|---:|:---:|---:|---:|---:|
| `S8` | `40` | `true` | `3` | `0` | `8` |
| `S32` | `160` | `true` | `9` | `3` | `32` |
| `S128` | `640` | `true` | `43` | `8` | `128` |
| `S512` | `2,560` | `true` | `163` | `26` | `512` |

## 2. Clean `V01.1` Strict-Primary 5-Seed Nested Budgets (`seed_0..seed_4`)

Constructed exclusively from partition-closed **`H1/H2`** acquisition observations (`0` `K1`, `0` near-dup leaks) plus explicitly separated **`D1`** GUM acquisition non-entities (`overlays/la-01r-v01.1/budgets/strict_primary_{s8,s32,s128,s512}_seed{0..4}.json`), verified strictly nested (`S8 ⊂ S32 ⊂ S128 ⊂ S512`) across all `5` seeds:

| `seed_0` Budget | Selected Total | `H1/H2` 4-Class | `D1` Non-Entity | Docs Accessed | Other Masked Obs in Docs | `K1` / Leaks |
|---|---:|---:|---:|---:|---:|---:|
| `S8` | `40` | `32` | `8` | `39` | `2,888` | `0 / 0` |
| `S32` | `160` | `128` | `32` | `149` | `8,300` | `0 / 0` |
| `S128` | `640` | `512` | `128` | `540` | `13,776` | `0 / 0` |
| `S512` | `2,560` | `2,048` | `512` | `2,025` | `29,324` | `0 / 0` |

## 3. `Atlas-C` Exposure Guard

- `DEV_ORIGINAL (eval)`, `R5_EXPOSED`, and `AR_FRESH`: locked **`EXPOSED_REGRESSION_ONLY_NEVER_TRAIN`**.
- `DEV_ORIGINAL (acquisition + calibration)`: **`PERMISSIBLE_SYNTHETIC_TRAINING_CONTROL_ONLY`**.
