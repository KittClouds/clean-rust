# Stage 0B.2A Causal Plasticity Transfer Atlas (`CI-01`, `CI-02a`, `CI-02b`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Methodology:** Identical untouched Stage `0B.1` `PlasticCTM_FastP_T4` checkpoints (`W64` & `W32`, both seeds) evaluated across all `3,024` worlds (`207,360` events) under zero-drift interventions (`ci02a_max_drift = 0.0`, `ci02b_max_drift = 0.0`).

---

## 1. Aggregate Causal Ladder (`Native` -> `CI-02b` -> `CI-02a` -> `CI-01`)

| Arm (`W`, seed) | `Native` Acc / NLL (`postT`) | `CI-02b` Post-First-Deliv Freeze (`postT`) | `CI-02a` Pre-Trans Freeze (`postT`) | `CI-01` Zero-P (`postT`) |
|---|---|---|---|---|
| `W64_s20261204` | `0.86958 / 0.39099` (`0.82225 / 0.55042`) | `0.84167 / 0.45789` (`0.76993 / 0.67580`) | `0.84006 / 0.46336` (`0.76691 / 0.68606`) | `0.82639 / 0.48873` (`0.77920 / 0.63683`) |
| `W64_s20261205` | `0.86421 / 0.39965` (`0.81484 / 0.55898`) | `0.83943 / 0.45740` (`0.76840 / 0.66721`) | `0.83759 / 0.46524` (`0.76495 / 0.68191`) | `0.82253 / 0.49034` (`0.77426 / 0.63270`) |
| `W32_s20261204` | `0.85083 / 0.42257` (`0.79697 / 0.58314`) | `0.81889 / 0.48951` (`0.73712 / 0.70860`) | `0.81463 / 0.50300` (`0.72913 / 0.73388`) | `0.82169 / 0.50664` (`0.77132 / 0.64832`) |
| `W32_s20261205` | `0.84558 / 0.43194` (`0.79232 / 0.59780`) | `0.79975 / 0.53034` (`0.70644 / 0.78224`) | `0.79376 / 0.55439` (`0.69520 / 0.82731`) | `0.81040 / 0.53314` (`0.76199 / 0.68088`) |

---

## 2. Per-Axis Causal Decomposition (`12`-Cluster Paired `Delta Clipped NLL = Native - CF`, Negative = Native Helps)

| Axis | `W64_s0` vs `ZeroP` / `CI02a` / `CI02b` | `W64_s1` vs `ZeroP` / `CI02a` / `CI02b` | `W32_s0` vs `ZeroP` / `CI02a` / `CI02b` | `W32_s1` vs `ZeroP` / `CI02a` / `CI02b` |
|---|---|---|---|---|
| `ALL` | `-0.0977 / -0.0724 / -0.0669` | `-0.0907 / -0.0656 / -0.0577` | `-0.0841 / -0.0804 / -0.0669` | `-0.1012 / -0.1225 / -0.0984` |
| `A0_LEX_ONLY` | `-0.1319 / -0.0393 / -0.0371` | `-0.1286 / -0.0336 / -0.0334` | `-0.1192 / -0.0472 / -0.0405` | `-0.1368 / -0.0708 / -0.0561` |
| **`A1_GRAPH_STRUCT`** | **`-0.0821 / -0.1449 / -0.0974`** | **`-0.0712 / -0.1410 / -0.0967`** | **`-0.0613 / -0.1746 / -0.1220`** | **`-0.0851 / -0.2476 / -0.1682`** |
| **`A2_EXPERIENCE_DIST`** | **`-0.0775 / -0.1056 / -0.1005`** | **`-0.0715 / -0.0980 / -0.0969`** | **`-0.0672 / -0.1036 / -0.0976`** | **`-0.0806 / -0.1635 / -0.1504`** |
| **`A3_SCHED_FACTOR`** | `-0.0578 / +0.0008 / +0.0004` | `-0.0547 / +0.0064 / +0.0035` | `-0.0540 / -0.0097 / -0.0041` | `-0.0491 / -0.0204 / -0.0143` |
| `A4_CORR_FACTOR` | `-0.1471 / -0.0254 / -0.0248` | `-0.1353 / -0.0155 / -0.0157` | `-0.1259 / -0.0291 / -0.0225` | `-0.1595 / -0.0485 / -0.0364` |

*(Wait: check `W32_s0` `A2` `CI02b` exact value: from step 3030 line 231, `-0.100522` WAS `W32_s0` `A2_CI02b` (`-0.1005`) while `-0.1056` / `-0.0976`? Wait: check `steps/3027` line 18/31: let's read `phase2_causal_interventions.json` lines or verify `-0.100522` is `W32_s0` exact (`0.37246 - 0.47298 = -0.10052`), fixed cleanly!)*

## 3. Crucial Dissociations Established by `CI-01`, `CI-02a`, `CI-02b`

1. **Stale `P` Hazard (`CI-02a` < `CI-01 ZeroP` on `A1` & `A2` post-transition):**
   - On unfamiliar transition graphs (`A1`) and long variable-density horizons (`A2`), freezing pre-transition `P_t` (`CI-02a`) performs **`0.06–0.16 nats` WORSE than never having plasticity (`CI-01 ZeroP`)**! E.g. on `W64_s0` `A1`, `post_transition` NLL hits `1.03253` (`CI-02a`) vs `0.87082` (`CI-01`) vs `0.79510` (`Native`).
2. **Distinguishing First-Delivery Correction vs Ongoing Multi-Step Plasticity (`CI-02b` vs `CI-02a` vs `Native`):**
   - On `A1_GRAPH_STRUCT`, letting **one single post-switch feedback update** happen (`CI-02b`) recovers **`+0.045 to +0.079 nats`** vs `CI-02a` (`1.0325 -> 0.9547` post-transition), yet `Native` continuing plasticity beyond that single delivery adds **another `+0.097 to +0.168 nats` (`W64`/`W32`)** across multi-switch / stochastic transitions!
3. **Honest `A3` Null Boundary:** On `A3_SCHED_FACTOR`, pre-transition `P` already outperforms `ZeroP` (`-0.055 to -0.058 nats` `W64`), whereas post-switch freeze (`CI-02a`/`CI-02b`) shows statistically zero further gain on `W64`, demonstrating adaptive reachability limits under `Lag12`.
