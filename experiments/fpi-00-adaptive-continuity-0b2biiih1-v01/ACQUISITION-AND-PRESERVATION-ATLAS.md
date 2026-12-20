# Acquisition and Preservation Atlas (`Gate 16`)

Compares **new learning (`initially_unresolved_8q`)**, **preservation (`initially_determined_8q`)**, and **domain/operator recovery (`joint_omega_u`, `all-81`)** separately across arms:

## 1. Same-Checkpoint Preservation vs Acquisition (`Resolving B4`)

| Seed & Cohort | Arm | `unr_acc` (`H4`) | `det_acc` (`H4`) | `det_cll_delta vs H0` | `joint_omega_u` | `all-81 acc` |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `04 Pop_K (216)` | `H00 Intact` / `H05 Replay` | `0.631366` | `0.662616` | `+0.018491` | `0.444444` | `0.630887` |
| `04 Pop_K (216)` | **`H01 Clean Own P`** | **`0.640625`** | **`0.660880`** | **`+0.016761`** | `0.444444` | `0.629458` |
| `04 Pop_K (216)` | `H02 Visible Only` | `0.640625` | `0.651620` | `+0.023920` | `0.439815` | `0.626829` |
| `04 Pop_K (216)` | `H03 Vis+RndNull` | `0.641782` | `0.648727` | `+0.026035` | `0.444444` | `0.629344` |
| `04 Pop_K (216)` | `H06 Frozen` / `H07 Withheld` | `0.325231` | `0.651042` | `0.000000` | `0.125000` | `0.417295` |

## 2. Cross-Seed Preservation vs Interference (`Joint Admitted B4`)

- **`X01_G09_Reader_Bridge`:** Preserves `det_acc` poorly in CLL (`det_cll_delta = +0.0353 to +0.0553` nats) while suffering severe new-query interference (`unr_acc = 0.2132–0.2544`, `unr_cll = 1.365–1.426`).
- **`X02_G10_Hybrid_Bridge`:** Preserves `det` slightly better in 3 of 4 panels (`det_cll_delta = +0.0342 to +0.0636`; `05->04 G` `det_acc = 0.5853` vs `0.5603` `X01`) and improves `unr_cll` by `-0.125 to -0.130` nats vs `X01`, though `X06_Recip_Clean_P` (`0.563–0.644`) stays far ahead.
- **`X04_G05_Gauge_Bridge`:** Low initial `det` (`0.421–0.488`) causes poor preservation, yet allows `unr` learning (`0.427–0.456`).
- **`Pop_Arb_Rank4_54` (`Same-Ckpt Diagnostic`):** Native `H01` hits `0.469907` (`20261204`) and `0.395833` (`20261205`) vs `0.3333 / 0.3380` frozen — lower than canonical `0.641 / 0.564` because `C_omega`'s factorized 5x3 softmax cannot represent correlated `(w2, w3)` posteriors.
