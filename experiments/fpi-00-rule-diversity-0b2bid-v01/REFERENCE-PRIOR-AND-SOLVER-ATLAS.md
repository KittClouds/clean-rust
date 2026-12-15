# FPI-00 Stage 0B.2B-I-D — Reference Prior and Solver Atlas (`Gate 03`)

Exact mathematical ceilings and support-conditioned solver benchmarks across every principal diagnostic population used in Stage `0B.2B-I-D` ([MATCHED-TRAINING-SCHEDULE-LOCK.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-rule-diversity-0b2bid-v01/MATCHED-TRAINING-SCHEDULE-LOCK.json)).

## 1. Exact Support-Conditioned `GF(3)` Bayes Solver vs Support-Free Ceilings

| Population | Episodes / Queries | Exact Support Rank | Exact `GF(3)` Solver Acc / CLL (`ident`) | Input-Only Support-Free Bayes Ceiling (`S_k`) | Paired / Split Notes |
|---|---:|---:|---:|---:|---|
| `diag_L4` (`r81 vs r83`) | `72 / 1,152` | `5` (`k_supp=8`) | **`1.00000 / 0.00000`** (`1.0`) | **`0.50000 / 0.69315`** (`100%` query disagree) | Paired identical inputs (`36` pairs) |
| `diag_S135` (`135` TRAIN rules) | `270 / 4,320` | `5` (`k_supp=8`) | **`1.00000 / 0.00000`** (`1.0`) | `0.36031 / 1.09535` (over `S135` uniform) | Used for `E0`, `E1`, `E3`, retention rungs |
| `diag_TUNE_fullrank` (`27` TUNE rules) | `108 / 1,728` | `5` (`k_supp=8`) | **`1.00000 / 0.00000`** (`1.0`) | `~0.33–0.44` (`DEV_TUNE` prior) | All queries identifiable after `k=8` |
| `diag_TUNE_orig` (`DEV_TUNE_0B2B`) | `240 / 3,840` | `{3, 4, 5}` (`k=4..32`) | **`0.66172 / 0.55875`** (`ident=1.0, rank5=1.0`) | `0.33125 / 1.09861` (uniform); `1b_TrainPrior=0.32891/1.09869` | Preserved untouched from `0B.2B-I-P`; algebra-matched MW-GF3 = `0.66172 / 0.55929` |

## 2. Attribution Boundary

Any claim of novel-operation acquisition on held-out `E1` or `E2` (`DEV_TUNE`) MUST clear **both**:
1. Exact support-free baseline / matched-input `A2` label-withheld control (`+0.05` acc, `>= 0.02` NLL gain on `DEV_TUNE` rank-5), AND
2. Alternate-rule swap responsiveness (`follows_experienced` > `follows_alternate` on disagreeing queries),
separately from slow-parameter bias (`A1/A2`) and ordinary within-distribution selection (`E0` seen).
