# DETERMINISTIC-BASELINE-ATLAS · `fpi-00-adaptive-frontier-0a3t-v01`

**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Stage:** `0A.3-T` (`DEV_CONFIRM` = 1,152 worlds / 73,728 events; tuned on `DEV_TUNE` only)  
**Qualification:** `HOLD`

---

## 1. Deterministic Baseline Roster (`DEV_CONFIRM`, Single-Shot)

| Arm | Tie-Aware Acc | Forced-Choice Acc | Tie Rate | Clipped LL | Raw LL `inf` Rate | Brier | ECE (tie-aware) | Immediate Acc | Delayed-8 Acc |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `A0_Stateless_Uniform` | 0.07978 | 0.38445 | 0.91280 | 1.20781 | 0.00734 | 0.62337 | 0.31169 | 0.07964 | 0.07992 |
| `A0_Stateless_TrainPrior` | 0.38527 | 0.38527 | 0.00000 | 1.20781 | 0.00734 | 0.62337 | 0.00793 | 0.38477 | 0.38577 |
| `B1_LastObs` | 0.69172 | 0.74337 | 0.15521 | 4.40016 | 0.15376 | 0.40962 | 0.20481 | 0.69097 | 0.69246 |
| `B2_LatestAuthFeedback` | 0.74702 | 0.79909 | 0.15696 | 2.82580 | 0.09565 | 0.29669 | 0.14835 | 0.79251 | 0.70152 |
| `B2b_FeedbackPlusCurrObs` | 0.75964 | 0.80869 | 0.14404 | 2.81949 | 0.09562 | 0.28866 | 0.14433 | 0.79723 | 0.72206 |
| `B3_DecayedEvidence_g0.95_a0.5` | **0.79399** | **0.82902** | **0.10579** | **0.47667** | **0.00000** | **0.24744** | **0.08681** | **0.81784** | **0.77013** |

---

## 2. Key Mechanistic Contrasts (`B = 1,000` Paired World-Cluster Bootstrap)

1. **Key-Addressable Observation Memory (`B1_LastObs - A0_Stateless_Uniform`):**
   - Accuracy gain: **`+0.61194`** (`[+0.61027, +0.61355]`), `NO_OBS` accuracy jumps `0.0000 -> 0.67677`.
   - Vulnerability: Hard `[1,0,0]` point predictions suffer catastrophic clipped log-loss **`4.40016`** (`15.38%` `raw_ll = inf`), failing on `CONTRADICTORY_NOISE` (`0.54590`) and `POISON_BURST` post-burst (`0.4871` Immediate, `0.4603` Delayed-8).
2. **Authoritative Source-Ordered Feedback (`B2_LatestAuthFeedback - B1_LastObs`):**
   - Accuracy gain: **`+0.05530`** (`[+0.05364, +0.05699]`), clipped log-loss drops **`-1.574`** (`4.4002 -> 2.8258`).
   - Authoritative feedback eliminates poison persistence completely (`1.0000` Immediate, `0.9901` Delayed-8) and raises `CONTRADICTORY_NOISE` from `0.5459` to `0.8443`, while preserving `1.0000` on unaffected `Context 1` (`CONTEXT_BOUND`).
3. **Current-Match Augmentation (`B2b_FeedbackPlusCurrObs - B2_LatestAuthFeedback`):**
   - Accuracy gain: **`+0.01263`** (`[+0.01198, +0.01331]`) via `MATCH` steps (`0.7701 -> 0.91492`), slightly trading false current matches (`noise = 0.0` on false match steps vs `0.8229`).
4. **Calibrated Source-Time Decayed Evidence (`B3_g0.95_a0.5 - B2`):**
   - Tuned strictly on `DEV_TUNE` over `gamma in {0.7, 0.85, 0.95} x alpha_obs in {0.0, 0.25, 0.5}` -> selected `(gamma=0.95, alpha_obs=0.5)`.
   - Accuracy gain over `B2`: **`+0.04697`** (`[+0.04602, +0.04804]`), clipped log-loss difference **`-2.34914`** (`[-2.36046, -2.33732]`, `0` `inf` predictions!).
   - Weakness exposed by `DEV_CONFIRM`: long half-life `gamma = 0.95` suppresses fast switching (`supersession changed_answer = 0.36519`, `SINGLE_SWITCH = 0.71853` below `B2`'s `0.72928`), demonstrating a classic stability-plasticity trade-off across `STABLE`/`POISON` (`0.8937`/`0.8847`) vs `SINGLE_SWITCH` (`0.7185`).

---

## 3. Separate `G0_LEGACY` Continuity Slice (384 Worlds)

| Arm | `G0_LEGACY` Tie Acc | `G0_LEGACY` Forced Acc | `G0_LEGACY` Clipped LL |
|---|---:|---:|---:|
| `A0_Stateless_Uniform` | 0.32198 | 0.53967 | 1.52975 |
| `B1_LastObs` | 0.76123 | 0.79708 | 3.74728 |
| `B2_LatestAuthFeedback` | 0.71948 | 0.77987 | 2.77616 |
| `B3_DecayedEvidence_g0.95_a0.5` | **0.81372** | **0.84440** | **0.43939** |

Notice that on `G0_LEGACY` (`MATCH`-only visible steps), `B1` beats `B2` (`0.7612` vs `0.7195`) because every visible observation hits the queried key directly, whereas under `G4` (`6/8` `SWAP`/`MISMATCH`), `B2` beats `B1` cleanly. `B3` remains strongly calibrated (`0.43939`) on both slices.
