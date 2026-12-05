# BASELINE-RESOURCE-FRONTIER · `fpi-00-adaptive-frontier-0a3t-v01`

**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Contract Enforced:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), `OMP/MKL_NUM_THREADS=2`, Windows `BelowNormal` (`0x4000`), `<= 2,048 MiB` incremental process-tree RSS, `>= 2,048 MiB` host RAM free, `<= 7,200 s` cumulative CPU, `<= 1,800 s` wall/phase.  
**Qualification:** `HOLD`

---

## 1. Per-Phase Resource Separation Ledger

| Phase | Subprocesses | Wall Time (s) | Peak Inc Tree RSS (MiB) | Min Host RAM Free Observed (MiB) | Contract Compliance |
|---|---:|---:|---:|---:|---|
| Gate 00 + Gate 01 Pilot (`384w`) | 1 | 45.86 | **54.50** (`34.72 -> 89.22`) | 5,240.89 | PASS (`<= 2,048 MiB`, `0x4000`) |
| Gate 02 Deterministic `DEV_TUNE` | 1 | 301.41 | **201.77** | 4,443.40 | PASS |
| Gate 03 `DEV_TRAIN` (`Static` x 2) | 2 | 11.33 / 119.39 | Isolated child `< 250` | 5,454.30 | PASS (864 steps `<= 1,000`) |
| Gate 03 `DEV_TRAIN` (`GRU W32` x 2) | 2 | 165.72 / 184.00 | Isolated child `< 300` | 5,668.20 | PASS (432 steps `<= 1,000`) |
| Gate 03 `DEV_TRAIN` (`GRU W64` x 2) | 2 | 167.54 / 168.49 | Isolated child `< 300` | 6,122.30 | PASS (432 steps `<= 1,000`) |
| Gate 03 `DEV_TUNE` Learned Selection | 1 | 451.41 | **90.11** (inc over PyTorch init) | 13,709.30 | PASS (`NC_07` SHA parity 100%) |
| Gate 04 Single-Shot `DEV_CONFIRM` + `G0` | 1 | 461.95 | **172.79** | 7,436.44 | PASS (458.5s inner eval) |

Total host memory breach events: **0**. Wall timeout breaches (`> 1,800s`): **0**. Aggregate peak RSS remained under **~10% of the `2,048 MiB` incremental cap** across all stages.

---

## 2. Accuracy vs Compute / Parameter Frontier (`DEV_CONFIRM`, 73,728 Events)

| Arm Family | Params | Train Wall (`s0`+`s1`, s) | Confirm Eval Wall (`s`, `73.7k` ev) | Latency (`ms / event`) | CPU Eval Time (s) | Confirm Tie-Aware Acc | Confirm Clipped LL |
|---|---:|---:|---:|---:|---:|---:|---:|
| `A0_Stateless_TrainPrior` | 0 | 0 | 6.028 | 0.0818 | 5.672 | 0.38527 | 1.20781 |
| `B1_LastObs` | 0 | 0 | 7.054 | 0.0957 | 6.625 | 0.69172 | 4.40016 |
| `B2_LatestAuthFeedback` | 0 | 0 | 6.993 | 0.0948 | 6.375 | 0.74702 | 2.82580 |
| `B2b_FeedbackPlusCurrObs` | 0 | 0 | 6.520 | 0.0884 | 6.094 | 0.75964 | 2.81949 |
| `B5_ExactEpisodic_cap32` | 0 | 0 | 6.542 | 0.0887 | 6.062 | 0.78822 | 3.04468 |
| `B3_DecayedEvidence_g0.95_a0.5` | 0 | 0 | 9.557 | 0.1296 | 8.906 | 0.79399 | **0.47667** |
| `PublicHistorySolver_Diag` | 0 | 0 | 18.061 | 0.2450 | 15.875 | **0.96315** | **0.08412** |
| `B8_PublicBayesFilter` | 0 | 0 | 24.022 | 0.3258 | 21.750 | **0.82720** | 0.47967 |
| `StaticClassifier` (`s0`) | 6,467 | 5.43 | 22.306 | 0.3025 | 19.859 | 0.45055 | 0.97891 |
| `B6_OnlineReadout` (`s0`) | 6,488 | 5.43* | 24.884 | 0.3375 | 23.344 | 0.77067 | 0.63234 |
| `B7_GRU_W32` (`s0`) | 11,715 | 154.15 | 41.283 | 0.5599 | 37.500 | 0.80214 | 0.49531 |
| `B7_GRU_W64` (`s0`) | 35,619 | 161.04 | 39.423 | 0.5347 | 37.438 | **0.82811** (`0.83047` `s1`) | **0.42972** (`0.42960` `s1`) |

### Cost-Benefit Summary
- `B3_DecayedEvidence` delivers `0.79399` accuracy and `0.47667` clipped log-loss at `0.130 ms/event` with **zero training time and 0 parameters**.
- `B8_PublicBayesFilter` reaches `0.82720` (`0.99935` `Ctx 1` retention) at `0.326 ms/event` (`24.0s` total on 73,728 events) with **zero training**, faster than `B7_GRU_W64` inference (`0.535 ms/event`, `~40s` eval + `~161s/seed` training) while beating `B7_GRU_W64` on `CONTEXT_BOUND` and OOD `G0_LEGACY`.
