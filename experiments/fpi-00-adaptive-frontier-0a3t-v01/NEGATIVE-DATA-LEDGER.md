# NEGATIVE-DATA-LEDGER · `fpi-00-adaptive-frontier-0a3t-v01`

**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Posture:** Exploratory mechanistic development (`Qualification: HOLD`)  
**Rule:** Preserve all negative controls, regressions, capacity bottlenecks, calibration failures, and OOD collapses honestly.

---

## 1. Empirical Limitations & Negative Baseline Observations (`DEV_CONFIRM` + `G0_LEGACY`)

| Observation ID | Subject Arm / System | Verified Empirical Deficit / Limitation | Measured Scope & Magnitude | Root Cause |
|---|---|---|---|---|
| `ND-0A3T-01` | `A0_Stateless_Uniform` vs Forced Choice | Extreme forced-choice score inflation via random tie-breaking | `tie_aware = 0.07978` vs `forced_choice = 0.38445` (`+30.47 pp` inflation, `91.28%` ties) | Symmetric `[1/3,1/3,1/3]` abstentions on `SWAP`/`MISMATCH`/`NO_OBS` become random 1/3 guesses under forced choice (`NC_08`). |
| `ND-0A3T-02` | Hard Point Predictors (`B1`, `B2`, `B2b`, `B5`) | Catastrophic zero-probability log-loss under noise/poison/switches | `B1`: `4.40016` (`15.38%` `raw=inf`), `B5_cap32`: `3.04468` (`10.45%` `inf`), `B2`: `2.82580` | Deterministic `[1,0,0]` point predictions assign `0.0` probability to true class during transitions and poison/noise corruption (`CONTRADICTORY_NOISE`, `POISON_BURST`). |
| `ND-0A3T-03` | `B1_LastObs` (Obs-Only Memory) | Severe vulnerability to persistent false observations | `CONTRADICTORY_NOISE` false match = `0.0000`, `POISON_BURST` post-burst `18..31` = `0.4871` (`IMM`) / `0.4603` (`D8`) | Public observations lack truthfulness authority; burst corruption persists until overwritten. |
| `ND-0A3T-04` | `B4_BoundedWindow` (`W=1, 4, 8`) | Horizon truncation cliff under delayed feedback | `W1=0.0798`, `W4=0.2551`, `W8=0.4279` (`DELAYED8`: `W4=0.1853`, `W8=0.3186`) | Fixed chronological FIFO shorter than `lag=8` + `8`-key cycle evicts source slots before feedback delivery and loses older keys. |
| `ND-0A3T-05` | `B5_ExactEpisodic_cap8` | Write-amplification capacity inversion (`IMMEDIATE < DELAYED8`) | `IMMEDIATE = 0.47605` vs `DELAYED8 = 0.75228` (`-27.62 pp`!) | Under `IMMEDIATE`, both obs and feedback push on same tick, double-filling the 8-slot cache and evicting other keys prematurely. |
| `ND-0A3T-06` | `B3_DecayedEvidence_g0.95_a0.5` | Supersession sluggishness from slow forgetting | `supersession changed_answer = 0.36519`, `SINGLE_SWITCH = 0.71853` (`< B2 0.72928`) | Long `gamma=0.95` decay preserves `STABLE`/`POISON` (`0.8937`/`0.8847`) but anchors stale Phase-0 evidence through genuine switches. |
| `ND-0A3T-07` | `StaticClassifier` (`s0`, `s1`) | Memoryless collapse on `NO_OBS` & `CONTEXT_BOUND` | Overall `0.45055 / 0.45089`, `NO_OBS = 0.33231 / 0.33524`, `Ctx1_late = 0.3756 / 0.3800` | Fixed offline MLP has zero cross-step state. |
| `ND-0A3T-08` | `B7_GRU_W32` & `B7_GRU_W64` (Ordinary Recurrence) | **Catastrophic Selective-Context Failure, Interference & OOD Collapse** | `GLOBAL_RULE = 0.9224` (`s1`) vs `CONTEXT_BOUND = 0.7386`; `Ctx1_late = 0.8290-0.8335`; `sup_unchg = 0.7652-0.8138`; `SWAP/MISMATCH = 0.6873/0.6949`; `d8_late = 0.8906-0.8990` (vs `B8 0.9887`); `G0_LEGACY OOD = 0.7207` (`-10.74 pp`!) | Monolithic dense BPTT recurrence memorizes `DEV_TRAIN`'s global regime clock (`split_offset=16`) rather than learning isolated slot-addressable updates, causing cross-key entanglement and OOD failure. |
| `ND-0A3T-09` | `B8_PublicBayesFilter` | `DELAYED8` poison persistence & high calibration ECE | `poison_post_d8 = 0.76786` (vs `B2 0.9901`); `ece_10bin = 0.21460` | Fixed `obs_trust=0.88` absorbs consecutive poison burst (`12..17`) prior to delayed feedback rewind maturation (`18..25`). |

---

## 2. Engineering Incidents Fixed Prior to Locked Evaluation

- **`SetPriorityClass` ctypes handle truncation (Gate 00 Run 1):** Initial run reported `priority_hex=0x0` because `kernel32.GetCurrentProcess.restype` was left default 32-bit int; fixed cleanly by declaring `wt.HANDLE` argtypes/restype, re-verified `priority_hex=0x4000` (`BelowNormal`) on Gate 00/01 and all subsequent Gate 02–04 phases. Zero Gate 04 re-runs or split leaks occurred.
