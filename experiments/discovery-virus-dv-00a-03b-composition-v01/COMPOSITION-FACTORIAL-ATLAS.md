# COMPOSITION-FACTORIAL-ATLAS · Stage C2 (2×2 Admission × Typing)

Matched `AG_DEV_SELECT` (`750` docs) factorial with identical `24,930` positives (`19123` typed positives for `W_t`), `216,018` GE6 negatives (`w_e`), `cal_1024` Platt calibration, and `P6_UNION_B02` sensing:

| Arm | Adm | Typ | Adm AP | Exact P | Exact R | Exact F1 | Joint F1 | Cond Type | Oracle Type | Novel R | ECE |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `C00_REF_RF0_ADM__RF0_TYP` | RF0 | RF0 | 0.3984 | 0.4558 | 0.3981 | 0.4250 | **0.2351** | 55.33% | 59.04% | 38.59% | 0.0137 |
| `C01_TYP_RF0_ADM__RF1_TYP` | RF0 | RF0+RF1 | 0.3984 | 0.4558 | 0.3981 | 0.4250 | **0.2408** | 56.66% | 59.62% | 38.59% | 0.0137 |
| `C10_ADM_RF3_ADM__RF0_TYP` | RF0+RF3 | RF0 | 0.4343 | 0.4524 | 0.4670 | 0.4596 | **0.2567** | 55.86% | 59.04% | 45.04% | 0.0147 |
| `C11_CMP_RF3_ADM__RF1_TYP` | RF0+RF3 | RF0+RF1 | 0.4343 | 0.4524 | 0.4670 | 0.4596 | **0.2608** | 56.75% | 59.62% | 45.04% | 0.0147 |

- **Interaction Term:** `Delta_inter(Joint F1) = -0.0016` (`Delta_inter(Exact F1) = +0.0000`, `Delta_inter(AP) = +0.0000`).
- **Admitted Cohort Shift (`C00` vs `C10`):** Overlap gold-typed=`671` (`RF0 55.29%` -> `RF1 56.78%`); Newly admitted by `RF3`=`122` (`RF0 59.02%` -> `RF1 56.56%`); Dropped by `RF3`=`5` (`RF0 60.00%` -> `RF1 40.00%`).
