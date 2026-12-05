# SCIENTIST-HANDOFF · FPI-00 Stage `0A.3-T` (`fpi-00-adaptive-frontier-0a3t-v01`)

**To:** Scientist 1 & Owner  
**From:** Operator (Antigravity)  
**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Stage:** `0A.3-T — The Adaptive Baseline Frontier`  
**Posture:** Exploratory mechanistic development (`Qualification: HOLD`)

---

## 1. Gate Completion Status (`ALL GATES 00–04 PASSED, HELD AT STAGE 0A.3-T`)

- **Gate 00 (`E2-T_TYPED_PUBLIC_OBSERVATION`):** All **17 negative controls (`NC_01..NC_17`)**, Instruments A–D, `BelowNormal` (`0x4000`) 2-thread CPU config, 196,608-event parser roundtrip parity (`0` parse errors across `3,072` `G4` worlds), and reachable-state audit (`3^8 = 6,561`) **PASSED** (`PARSER-AND-TRUTH-PARITY-RECEIPTS.json`).
- **Gate 01 (4-Cluster Pilot + Disjoint World Lock):** Executed 4-cluster Pilot (`384` worlds, `36.53s`, `54.50 MiB` inc RSS), verified `0` collisions against reserved prior tokens and cross-split vocabularies (`128` fresh synthetic words across `12` `DEV_TRAIN` / `8` `DEV_TUNE` / `12` `DEV_CONFIRM` clusters), and locked `FRESH-ADAPTIVE-WORLD-MANIFEST.json`.
- **Gates 02 & 03 (`DEV_TRAIN`/`DEV_TUNE` Freeze):** Tuned `B3` (`gamma=0.95, alpha_obs=0.5`) and `B6` (`lr=0.8, l2=0.0`) strictly on `DEV_TUNE`, trained 2 seeds each (`20261202, 20261203`) of `StaticClassifier` (`6,467` params, 864 steps), `B7_GRU_W32` (`11,715` params, 432 steps), and `B7_GRU_W64` (`35,619` params, 432 steps) on CPU (`<= 50k` params, `<= 12` epochs, `<= 1,000` steps), verified `NC_07` freeze hashes, and sealed `BASELINE-SELECTION-LEDGER.jsonl` prior to opening `DEV_CONFIRM`.
- **Gate 04 (Single-Shot `DEV_CONFIRM` + `G0_LEGACY`):** Evaluated all 19 baseline instances once on untouched `DEV_CONFIRM` (`1,152` worlds = `73,728` events) plus `G0_LEGACY` (`384` worlds = `24,576` events), `B=1,000` paired cluster CIs, and separated diagnostics (`458.5s`, `172.79 MiB` inc RSS). No composite score or forced winner declared.

---

## 2. Headline Frontier Table (`DEV_CONFIRM`, Single-Shot)

| Arm | Tie-Aware Acc | Forced Acc | Clipped LL | Brier | ECE | Imm Acc | Del-8 Acc | `GLOBAL` / `CTX_BND` | `Ctx1` Late | `7/8` Recov | `G0` OOD |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| `A0_Stateless_Uniform` | 0.0798 | 0.3845 | 1.2078 | 0.6234 | 0.3117 | 0.0796 | 0.0799 | `0.0801 / 0.0795` | 0.0817 | 0.0000 | 0.3220 |
| `A0_Stateless_TrainPrior` | 0.3853 | 0.3853 | 1.2078 | 0.6234 | 0.0079 | 0.3848 | 0.3858 | `0.3855 / 0.3850` | 0.3898 | 0.0990 | — |
| `B1_LastObs` | 0.6917 | 0.7434 | 4.4002 | 0.4096 | 0.2048 | 0.6910 | 0.6925 | `0.6611 / 0.7224` | 0.9555 | 0.6172 | 0.7612 |
| `B2_LatestAuthFeedback` | 0.7470 | 0.7991 | 2.8258 | 0.2967 | 0.1484 | 0.7925 | 0.7015 | `0.7150 / 0.7791` | **1.0000** | 0.6250 | 0.7195 |
| `B2b_FeedbackPlusCurrObs` | 0.7596 | 0.8087 | 2.8195 | 0.2887 | 0.1443 | 0.7972 | 0.7221 | `0.7301 / 0.7892` | 0.9959 | 0.6259 | — |
| `B3_Tuned_g0.95_a0.5` | 0.7940 | 0.8290 | **0.4767** | 0.2474 | 0.0868 | 0.8178 | 0.7701 | `0.7615 / 0.8265` | **1.0000** | 0.6233 | 0.8137 |
| `B4_BoundedWindow_W8` | 0.4279 | 0.6024 | 1.7866 | 0.4396 | 0.2198 | 0.5371 | 0.3186 | `0.4226 / 0.4332` | 0.4551 | 0.0712 | — |
| `B5_ExactEpisodic_cap32` | 0.7882 | 0.8233 | 3.0447 | 0.2825 | 0.1413 | 0.8188 | 0.7577 | `0.7628 / 0.8137` | 0.9842 | 0.6389 | 0.8053 |
| **`B8_PublicBayesFilter`** | **0.8272** | **0.8622** | 0.4797 | **0.2376** | 0.2146 | **0.8669** | 0.7875 | `0.8154 / 0.8390` | **0.9994** | **0.6623** | **0.8271** |
| `StaticClassifier` (`s0`) | 0.4506 | 0.4506 | 0.9789 | 0.5876 | 0.0201 | 0.4516 | 0.4495 | `0.5342 / 0.3669` | 0.3756 | 0.0781 | 0.5304 |
| `B6_OnlineReadout` (`s0`) | 0.7707 | 0.7707 | 0.6323 | 0.3331 | 0.0405 | 0.7945 | 0.7468 | `0.7795 / 0.7619` | 0.9770 | 0.6094 | 0.7603 |
| `B7_GRU_W32` (`s0`/`s1`) | 0.8021/0.8161 | same | 0.4953/0.4669 | 0.2756/0.2578 | 0.0120/0.0162 | 0.8198/0.8320 | 0.7845/0.8001 | `0.9056/0.6987` (`s0`) | 0.7613/0.7832 | 0.5356/0.5477 | 0.7352 |
| **`B7_GRU_W64`** (`s0`/`s1`) | **0.8281/0.8305** | same | **0.4297/0.4296** | **0.2380/0.2367** | **0.0133/0.0103** | 0.8481/0.8502 | **0.8081/0.8108** | **`0.9265/0.7298`** (`s0`) | **0.8335/0.8290** | 0.5668/0.5590 | **0.7207** |
| `PublicHistorySolver_Diag` | **0.9632** | 0.9640 | **0.0841** | **0.0506** | **0.0047** | 0.9762 | 0.9501 | `0.9758 / 0.9506` | **1.0000** | **0.9037** | — |

---

## 3. Core Scientific Decision Material

1. **Ordinary monolithic recurrence (`B7_GRU_W64`) creates a deceptive tie on aggregate accuracy (`0.8305` vs `B8 0.8272`), masking an 18–20 pp structural gap:** `B7_GRU_W64` memorizes global regime schedules (`GLOBAL_RULE = 0.9265 / 0.9224`) but drops to `0.7298 / 0.7386` on `CONTEXT_BOUND`, corrupts `16.6–17.1%` of unaffected `Context 1`, loses `-10.7 pp` OOD on `G0_LEGACY` (`0.7207`), and falls `-10.3 pp` behind `B8` on `7/8` segment recovery (`0.5590–0.5668` vs `0.6623`).
2. **Online fast-weight plasticity (`B6_OnlineReadout`) rescues `StaticClassifier` by `+32.01 pp`** (`[+0.3142, +0.3259]`) with zero OOD collapse (`0.7603` on `G0_LEGACY`) and `97.7%` `Context 1` retention using just per-episode linear SGD at `due_step`.
3. **Structured Bayes (`B8_PublicBayesFilter`) sets the clean non-parametric adaptive reference (`0.8272` overall, `0.9994` `Ctx 1` retention, `0.8271` OOD `G0_LEGACY`), yet leaves `+13.59 pp` headroom below `PublicHistorySolver_Diag` (`0.9632`).**
4. **Next Action:** Hold cleanly here (`HOLD`). Submit [`PROPOSED-STAGE-0B-READINESS.md`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-frontier-0a3t-v01/PROPOSED-STAGE-0B-READINESS.md) (`DESIGN_ONLY`) for Owner & Scientist 1 review prior to authorizing any Stage `0B` candidate architecture.
