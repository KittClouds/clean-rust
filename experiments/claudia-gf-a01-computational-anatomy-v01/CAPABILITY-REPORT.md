# CAPABILITY-REPORT · `CLAUDIA-GF-A01`

**Campaign:** `claudia-gf-a01-computational-anatomy-v01` | **Posture:** Exploratory Mechanistic Anatomy (`HOLD`)  
**Policy:** Non-scalarized multi-axis assessment (no single composite metric).

---

## 1. Demonstrated Capabilities Across Benchmarks & Curricula

### 1.1 Structured Epistemic Reasoning (`gf_curriculum_v01` `DEV_IN`, `DEV_EXTRAP_DEPTH`, `DEV_EXTRAP_SIZE`)
From [DEVELOPMENTAL-CAPABILITY-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/DEVELOPMENTAL-CAPABILITY-ATLAS.md):

| Model | Params | `DEV_IN fq` | `DEV_IN cand` | `DEV_IN root` | `DEPTH root` | `SIZE root` | `B4 pair_ex` | `cpu_2t ms/root` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `e1_tp_to_rgcn` | 1,079,347 | 0.9993 | 0.9995 | 0.9922 | 1.0000 | 1.0000 | 1.0000 | 7.313 |
| `extracted_e1 (ORG-01->02->03)` | 1,079,347 | 0.9993 | 0.9995 | 0.9922 | 1.0000 | 1.0000 | — | 7.645 |
| `rgcn_v3` | 954,534 | 0.9990 | 0.9991 | 0.9873 | 1.0000 | 1.0000 | 1.0000 | 5.658 |
| `e4_coupled_recurrent` | 1,179,133 | 0.9989 | 0.9996 | 0.9873 | 1.0000 | 1.0000 | 1.0000 | 9.981 |
| `tp_v3` | 1,338,908 | 0.9987 | 0.9979 | 0.9756 | 1.0000 | 1.0000 | 1.0000 | 4.441 |
| `rgcn_v2` | 952,582 | 0.9994 | 0.9996 | 0.9932 | 1.0000 | 0.5430 | 1.0000 | — |
| `e3_parallel_fusion` | 1,305,293 | 0.9996 | 0.9991 | 0.9922 | 0.9844 | 0.9922 | 1.0000 | — |
| `e2_rgcn_to_tp` | 1,214,640 | 0.9989 | 0.9958 | 0.9697 | 0.9883 | 1.0000 | 1.0000 | — |
| `ruler_baseline` | 293,265 | 0.9719 | 0.7121 | 0.1729 | 0.2695 | 0.3867 | 0.2109 | — |
| `typed_mlp` | 457,105 | 0.7130 | 0.6750 | 0.0693 | 0.2109 | 0.1445 | 0.0000 | — |
| `gf_oracle` (comparator) | 0 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | — | 1.454 |

### 1.2 Multi-Domain `BANK-v4` (`3,584` roots) & `BANK-v5` (`10,240` roots) Under `NC-A04` Guard
From [FUNCTIONAL-COMPLEMENTARITY-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/FUNCTIONAL-COMPLEMENTARITY-ATLAS.md) and [DOWNSTREAM-FAILURE-LOCALIZATION.md](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/DOWNSTREAM-FAILURE-LOCALIZATION.md):

| Model (`BankUnifiedModel`) | `V4 mode` | `V4 ACT_opt` | `V4 ground` | `V4 Soko ACT` | `V5 mode` | `V5 ACT_opt` | `V5 ground` | `V5 PZU mode` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `rgcn_v3` | 0.9721 | 0.9681 | 0.9989 | 0.5851 | 0.9324 | 0.9357 | 0.9867 | 0.8125 |
| `e1_tp_to_rgcn` | 0.9113 | 0.9719 | 1.0000 | 0.5851 | 0.9353 | 0.9335 | 1.0000 | 0.8125 |
| `e4_coupled_recurrent` | 0.9406 | 0.9676 | 1.0000 | 0.5957 | 0.9359 | 0.9451 | 0.9995 | 0.8125 |
| `ruler_baseline` | 0.9302 | 0.8654 | 0.8119 | 0.5638 | 0.8438 | 0.9230 | 0.9641 | 0.5547 |
| `tp_v2` | 0.7952 | 0.7894 | 0.8119 | 0.5638 | 0.8169 | 0.9159 | 0.9711 | 0.6875 |
| `typed_mlp` | 0.7952 | 0.7720 | 0.8114 | 0.5319 | 0.8152 | 0.9181 | 0.9711 | 0.5508 |

## 2. Genuine Strengths vs Bounded Failures

1. **Exact CPU Reproduction:** All 14 audited `gf_curriculum` & `BANK-v4/v5` checkpoints reproduce CUDA receipts on CPU 2-threads with `0.000000` metric delta.
2. **Real Architecture Complementarity:** `rgcn_v3` (`0.9721`) vs `e1` (`0.9113`) on `BANK-v4` `mode_acc` share `JaccardErr = 0.0296` (`306` unique `rgcn_v3`, `88` unique `e1`). Domain leaders invert cleanly across lanes (`ruler` `1.0000` vs `rgcn_v3` `0.9457` on `BANK-v4 policy_tools`; `e4` `0.9634` vs `e1` `0.9133` on `BANK-v5 resource_scheduling`).
3. **Unresolved Downstream Gaps:** `BANK-v4 Sokoban` remains bottlenecked on multi-step consequence state rollouts (`full next_state = 0.0391..0.1445`, `ACT in_opt = 0.5319..0.5957`, though `Rank<=3 = 0.9787`), and `BANK-v5 PZU` (`512` roots: `284 ACT`, `188 ASK`, `40 ABSTAIN`) shows `ACT` over-prediction (`364/512` predicted `ACT`, `Pred-ACT prec = 0.7582`) despite `1.0000` `cand_leg_ok`.
