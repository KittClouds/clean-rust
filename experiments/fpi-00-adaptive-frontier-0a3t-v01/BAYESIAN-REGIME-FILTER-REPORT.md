# BAYESIAN-REGIME-FILTER-REPORT · `fpi-00-adaptive-frontier-0a3t-v01`

**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Arm:** `B8_PublicBayesFilter` (`p_switch = 0.04`, `obs_trust = 0.88`, fixed-lag `<= 8` rewind & forward propagation)  
**Qualification:** `HOLD`

---

## 1. Architecture & Non-Leakage Scope

`B8_PublicBayesFilter` maintains a 9-state joint latent HMM over `(track_coupling in {GLOBAL_SHIFT, CTX0_MUTABLE, CTX1_MUTABLE} x regime_phase in {0, 1, 2})` plus per-address Dirichlet-Categorical base beliefs (`8 x 3`) keyed strictly by world-local canonical `(local_ctx, local_ent, rel)` addresses.
- **No secret family clocks or seed hashes:** Never uses `split_offset`, `s_delta`, or the 8 specific family schedules (`RETURN`/`CYCLIC`/`TEMPORARY_RULE`/`POISON_BURST`).
- **True source-time delayed update:** When `FeedbackItem(source_handle, source_key, true_value)` matures at `step`, `B8` rewinds its state snapshot to `src_tick` (`lag <= 8`), incorporates authoritative feedback cleanly at `src_tick`, and forward-propagates intermediate observations and Markov transitions to present step `t`.

---

## 2. Quantitative Results (`DEV_CONFIRM`, 1,152 Worlds / 73,728 Events)

| Contrast / Metric | `B8_PublicBayesFilter` | Comparison Benchmark | Paired Cluster Diff / CI (`B=1,000`) |
|---|---:|---:|---|
| Overall Tie-Aware Acc | **0.82720** | `B3_Tuned`: 0.79399 | **`+0.03322`** `[+0.03171, +0.03467]` |
| Overall Tie-Aware Acc vs `B5_cap32` | **0.82720** | `B5_cap32`: 0.78822 | **`+0.03898`** `[+0.03742, +0.04034]` |
| Forced-Choice Acc | **0.86224** | `B3_Tuned`: 0.82902 | — |
| Clipped Log-Loss | 0.47967 | `B3_Tuned`: **0.47667** | `+0.00300` `[+0.00023, +0.00632]` |
| Raw Log-Loss `inf` Count | **0** | `B5_cap32`: 5,135 (`10.45%`) | Complete elimination of zero-prob failures |
| `IMMEDIATE` Feedback Acc | **0.86692** | `B3_Tuned`: 0.81784 | **`+4.91 pp`** |
| `DELAYED8` Feedback Acc | **0.78749** | `B3_Tuned`: 0.77013 | **`+1.74 pp`** |
| `CONTEXT_BOUND` Acc | **0.83900** | `B7_GRU_W64_s0`: 0.72976* | **`+10.92 pp`** over GRU (`s0`: 0.7298, `s1`: 0.7386) |
| Immutable `Context 1` Late Acc | **0.99935** | `B7_GRU_W64_s0`: 0.83353 | **`+16.58 pp` near-zero forgetting** |
| Supersession (`phase>=1 changed`) | **0.69454** | `B3_Tuned`: 0.36519 | **`+32.94 pp` stability-plasticity win** |
| `7/8` Pure-Segment Recovery | **0.66233** (`763/1152`) | `B3_Tuned`: 0.62326 (`718/1152`) | Latency `2.957` steps (vs `6.964` for `B3`) |
| `G0_LEGACY` OOD Continuity (384w) | **0.82711** | `DEV_CONFIRM`: 0.82720 | **`-0.00009` zero OOD degradation** |

*(\*`B7_GRU_W64` seed 20261202 `CONTEXT_BOUND` accuracy; seed 20261203 is `0.73855`.)*

---

## 3. Diagnostic Calibration & Failure Modes

1. **Why ECE is Elevated (`0.21460`) Despite Strong Accuracy:** `B8` updates `key_alpha` with pseudo-count weight `6.0` on feedback while retaining uniform `[1/3,1/3,1/3]` ties (`10.58%` tie rate) on unvisited keys; rapid Dirichlet concentration creates mild overconfidence during unheralded regime transitions before feedback arrives (`DELAYED8` `24..47` = `0.8237`, rising to `0.9887` at `48..63`).
2. **Poison Persistence Under `DELAYED8`:** While `IMMEDIATE` recovery post-poison (`18..31`) hits `1.0000`, `DELAYED8` post-poison (`18..31`) drops to `0.76786` (vs `0.98611` for `B3_Tuned`), because fixed-lag smoothing trusts burst-period observations (`obs_trust=0.88`) until delayed feedback (`lag=8`) matures and rewinds the burst window.
3. **Key Takeaway:** Factorized address-level Bayes + latent track coupling solves supersession (`0.6945` vs `0.3652`), preserves immutable context (`0.99935`), and exhibits zero OOD drop on `G0_LEGACY` (`0.82711`), establishing the strongest structured non-parametric reference ceiling (`0.82720`) prior to Stage `0B`.
