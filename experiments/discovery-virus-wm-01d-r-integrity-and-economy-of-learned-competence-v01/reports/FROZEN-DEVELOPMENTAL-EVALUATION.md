# Stage R4 · Single-Pass Frozen Developmental Evaluation (`DA-SELECT 160`)

- **Frozen Generation:** `D:\Kinetic-Kammi\Research-Banks\DV-WM-01D-R\generations\wm01dr_cand.wm01drgen` (`sha256=0ffc8988bd8f797e73d6a5d92cddf77f95a360236e850cae5991af52ba0986cd`)
| Arm | Exact F1% | Joint F1% | `r/l/a/f` | Net TP | `D_ev` | `D_uniq` | `U_event` `(lam=2)` | `CRAFT +JFP` | Postings | `STOP_CERT` |
|---|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|
| `DA_SELECT_FROZEN_BASE_E3` | 43.250 | 34.605 | `0/0/0/0` | +0 | 0 | 0 | +0 | 0 | 0 | 0 |
| `DA_SELECT_DD4_SP7_OFF` | 43.250 | 35.414 | `30/5/10/30` | +25 | 15 | 10 | +30 | 2 | 1466 | 2302 |
| `DA_SELECT_DD4_SP7_CAU` | 43.250 | 34.775 | `12/7/7/13` | +5 | 14 | 7 | -3 | 0 | 831 | 2302 |
| `DA_SELECT_DD3_CAP3_EXACT` | 43.250 | 35.390 | `31/6/18/34` | +25 | 24 | 19 | +17 | 2 | 11887 | 0 |
| `DA_SELECT_AM3_D128_F32` | 43.250 | 35.208 | `31/11/21/30` | +20 | 32 | 21 | -3 | 2 | 0 | 0 |
| `DA_SELECT_WM01D_PARENT_OFF` | 43.250 | 35.292 | `22/2/2/23` | +20 | 4 | 2 | +37 | 0 | 2360 | 0 |
| `DA_SELECT_WM01D_PARENT_CAU` | 43.250 | 34.843 | `10/3/3/10` | +7 | 6 | 3 | +8 | 0 | 1455 | 0 |
| `DA_SELECT_NR5_L3_ONLY` | 43.250 | 35.525 | `30/3/3/30` | +27 | 6 | 3 | +48 | 0 | 1222 | 1137 |
| `DA_SELECT_NR6_SCALAR_L4_ONLY` | 43.250 | 35.286 | `22/2/3/23` | +20 | 5 | 3 | +35 | 0 | 1466 | 2302 |
| `DA_SELECT_WDR_CAND_OFF` | 43.250 | 35.531 | `31/4/4/32` | +27 | 8 | 4 | +47 | 0 | 1052 | 2302 |
| `DA_SELECT_WDR_CAND_CAU` | 43.250 | 34.877 | `14/6/6/14` | +8 | 12 | 6 | +4 | 0 | 617 | 2302 |
| `DA_SELECT_WDR_ZERO_EVID` | 43.250 | 34.605 | `0/0/0/0` | +0 | 0 | 0 | +0 | 0 | 0 | 0 |
| `DA_SELECT_WDR_DISABLED` | 43.250 | 34.605 | `0/0/0/0` | +0 | 0 | 0 | +0 | 0 | 0 | 0 |

## `B = 2,000` Grouped Component Bootstrap (`DA-SELECT 160`)

```json
[
  {
    "label": "WDR_CAND_OFF_vs_FROZEN",
    "num_components": 159,
    "iters": 2000,
    "delta_joint_f1_pp_mean": 0.9233535584329892,
    "ci95_low_pp": 0.5089651010005913,
    "ci95_high_pp": 1.3592361692510935,
    "prob_gt_0": 1
  },
  {
    "label": "WDR_CAND_OFF_vs_DD4_OFF",
    "num_components": 159,
    "iters": 2000,
    "delta_joint_f1_pp_mean": 0.11870484168571072,
    "ci95_low_pp": -0.04299168624387617,
    "ci95_high_pp": 0.30216394459069984,
    "prob_gt_0": 0.9165
  },
  {
    "label": "WDR_CAND_OFF_vs_AM3_D128",
    "num_components": 159,
    "iters": 2000,
    "delta_joint_f1_pp_mean": 0.3264608900845441,
    "ci95_low_pp": -0.02624939907169832,
    "ci95_high_pp": 0.6903798049314513,
    "prob_gt_0": 0.9625
  },
  {
    "label": "WDR_CAND_OFF_vs_WM01D_PARENT",
    "num_components": 159,
    "iters": 2000,
    "delta_joint_f1_pp_mean": 0.23923451978730037,
    "ci95_low_pp": -0.03335000833749602,
    "ci95_high_pp": 0.5427924974654441,
    "prob_gt_0": 0.955
  },
  {
    "label": "WDR_CAND_CAU_vs_FROZEN",
    "num_components": 159,
    "iters": 2000,
    "delta_joint_f1_pp_mean": 0.2736105683020407,
    "ci95_low_pp": 0,
    "ci95_high_pp": 0.5844937252879545,
    "prob_gt_0": 0.964
  },
  {
    "label": "WDR_CAND_CAU_vs_DD4_CAU",
    "num_components": 159,
    "iters": 2000,
    "delta_joint_f1_pp_mean": 0.1046606838027364,
    "ci95_low_pp": -0.08017238801766857,
    "ci95_high_pp": 0.31945813022956626,
    "prob_gt_0": 0.834
  },
  {
    "label": "WDR_CAND_CAU_vs_WM01D_PARENT_CAU",
    "num_components": 159,
    "iters": 2000,
    "delta_joint_f1_pp_mean": 0.03592665753637157,
    "ci95_low_pp": -0.1346801346801374,
    "ci95_high_pp": 0.21314387211366914,
    "prob_gt_0": 0.5705
  }
]
```

## `DA-REG (326)` Base-Exposed Diagnostic Summary

| Arm | Joint F1% | `r/l/a/f` | `D_ev` | `U_event` | Postings |
|---|---:|---|---:|---:|---:|
| `DA_REG_FROZEN_BASE_E3` | 28.892 | `0/0/0/0` | 0 | +0 | 0 |
| `DA_REG_DD4_SP7_OFF` | 29.757 | `136/14/46/140` | 60 | +156 | 7668 |
| `DA_REG_DD4_SP7_CAU` | 29.459 | `98/19/34/101` | 53 | +93 | 4846 |
| `DA_REG_DD3_CAP3_EXACT` | 29.740 | `133/14/49/144` | 63 | +151 | 42402 |
| `DA_REG_AM3_D128_F32` | 29.944 | `201/50/99/198` | 149 | +101 | 0 |
| `DA_REG_WM01D_PARENT_OFF` | 29.434 | `75/2/2/81` | 4 | +148 | 9715 |
| `DA_REG_WM01D_PARENT_CAU` | 29.381 | `75/9/9/79` | 18 | +118 | 6995 |
| `DA_REG_NR5_L3_ONLY` | 29.677 | `118/12/12/124` | 24 | +194 | 5838 |
| `DA_REG_NR6_SCALAR_L4_ONLY` | 29.442 | `77/2/11/85` | 13 | +136 | 7668 |
| `DA_REG_WDR_CAND_OFF` | 29.781 | `131/11/15/142` | 26 | +221 | 5962 |
| `DA_REG_WDR_CAND_CAU` | 29.599 | `114/18/21/119` | 39 | +155 | 4420 |
| `DA_REG_WDR_ZERO_EVID` | 28.892 | `0/0/0/0` | 0 | +0 | 0 |
| `DA_REG_WDR_DISABLED` | 28.892 | `0/0/0/0` | 0 | +0 | 0 |
