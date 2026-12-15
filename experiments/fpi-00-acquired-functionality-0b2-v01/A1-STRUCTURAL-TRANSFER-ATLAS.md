# Stage 0B.2A · `A1_GRAPH_STRUCT` Unfamiliar Transition Structure Atlas

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Primary Planned Comparison:** `PlasticCTM_FastP_T4` vs `CMM_Ctrl_T4` & `CMM_MatchedFixedP_T4` on **`A1_GRAPH_STRUCT`** (`clipped_logloss` primary endpoint; `576` worlds, `36,864` events, `12` clusters).
- **Sub-Conditions:** `A1_0_ORIG_REF` (no new edges), `A1_1_STOCH_3STATE` (`K` stochastic kernel at `{16,24,32,40,48}`, new edges `0->2, 2->1`), `A1_2_IRREGULAR_3SWITCH` (`3` switches `[10..50]`, `min_dwell >= 8`), `A1_3_CTX_COUPLED_DIST` (`ctx0` switch triggers `[t_sw, t_sw+16)` false-obs burst `18.3%` in protected `ctx1`, true `ctx1` target unchanged).

---

## 1. Primary Paired `12`-Cluster Contrasts on `A1_GRAPH_STRUCT`

| Width / Seed | `PlasticCTM` Acc / Clipped NLL | `vs CMM_Ctrl` NLL `[95% CI]` (`Acc`) | `vs CMM_MatchedFixedP` NLL `[95% CI]` (`Acc`) | `vs R1_GRU` NLL `[95% CI]` | `vs B8_Bayes` NLL (`Acc`) |
|---|---|---|---|---|---|
| `W64_s20261204` | `0.81679` / `0.57522` | **`-0.038591 [-0.050434, -0.024940]`** (`+0.013048`) | **`-0.019795 [-0.027933, -0.011854]`** (`+0.013482`) | `-0.208408 [-0.222524, -0.193596]` | `+0.021498` (`+0.041151`) |
| `W64_s20261205` | `0.81114` / `0.57820` | **`-0.042101 [-0.050079, -0.033467]`** (`+0.012044`) | **`-0.051647 [-0.063147, -0.039169]`** (`+0.016357`) | `-0.236115 [-0.249242, -0.222304]` | `+0.024472` (`+0.035509`) |
| `W32_s20261204` | `0.79161` / `0.60894` | **`-0.075321 [-0.086613, -0.064395]`** (`+0.020698`) | **`-0.031450 [-0.041809, -0.020848]`** (`+0.010390`) | `-0.174093 [-0.186195, -0.160570]` | `+0.055216` (`+0.015978`) |
| `W32_s20261205` | `0.78377` / `0.62298` | **`-0.036017 [-0.047609, -0.024766]`** (`+0.006131`) | **`-0.035929 [-0.047975, -0.024119]`** (`+0.003038`) | `-0.156956 [-0.170397, -0.143239]` | `+0.069253` (`+0.008138`) |

> **Honest Trade-Off Note vs `B8_PublicBayesFilter` (`0.77563` Acc / `0.55373` NLL):** On `A1_GRAPH_STRUCT`, `PlasticCTM_W64` beats `B8` on **accuracy by `+3.55 to +4.12 pp`**, but `B8` achieves slightly better (`-0.0215 to -0.0245 nats` lower) **clipped log-loss** because neural checkpoints assign sharper overconfident logits during repeated unpredictable switches (`A1_1`, `A1_2`), while `PublicHistorySolver_0B2A_Prior` reaches `0.94488 / 0.18348`. Notice old `PublicHistorySolver_Diag` (`0B.1` prior) fails catastrophically on `A1_1` (`0.76194 / 5.32468`) and `A1_2` (`0.68793 / 7.03114`) due to rigid transition-clock misspecification!

---

## 2. Sub-Condition Breakdown (`A1_0`, `A1_1`, `A1_2`, `A1_3`)

| Arm | `A1_0_ORIG_REF` | `A1_1_STOCH_3STATE` | `A1_2_IRREGULAR_3SWITCH` | `A1_3_CTX_COUPLED_DIST` | `ctx1_late` | `recov_7/8` (Lat.) |
|---|---|---|---|---|---|---|
| `PublicHistorySolver_0B2A_Prior` | `0.95334 / 0.18739` | `0.95139 / 0.11891` | `0.93652 / 0.21809` | `0.93826 / 0.20954` | `1.00000` | `1.00000` (`1.01`) |
| `PublicHistorySolver_Diag` (misspecified) | `0.95855 / 0.08849` | `0.76194 / 5.32468` | `0.68793 / 7.03114` | `0.96094 / 0.13894` | `1.00000` | `0.80279` (`2.02`) |
| `B8_PublicBayesFilter` | `0.78895 / 0.53700` | `0.77062 / 0.55932` | `0.72982 / 0.61591` | `0.81315 / 0.50267` | `0.98224` | `0.99127` (`3.60`) |
| `R0_Plain_GRU_W64` (`s0`) | `0.80078 / 0.50470` | `0.74631 / 0.69346` | `0.67405 / 0.90941` | `0.77094 / 0.55973` | `0.81214` | `0.71030` (`5.67`) |
| `R1_Addressable_Fixed_GRU_W64` (`s0`) | `0.80046 / 0.45313` | `0.67752 / 0.93875` | `0.60015 / 1.30007` | `0.80046 / 0.44258` | `0.98926` | `0.80977` (`7.08`) |
| `CMM_Ctrl_T4_W64` (`s0` / `s1`) | `0.83735 / 0.44759` \| `0.82943 / 0.47209` | `0.79319 / 0.65065` \| `0.79297 / 0.64948` | `0.72016 / 0.97604` \| `0.71539 / 0.96345` | `0.86426 / 0.38098` \| `0.85862 / 0.39617` | `0.96098` / `0.97326` | `0.95113` (`6.42`) / `0.94764` |
| `CMM_MatchedFixedP_T4_W64` (`s0` / `s1`) | `0.83724 / 0.44296` \| `0.82433 / 0.48176` | `0.79677 / 0.63487` \| `0.79134 / 0.65896` | `0.71549 / 0.92947` \| `0.71007 / 0.97967` | `0.86372 / 0.37277` \| `0.85341 / 0.39899` | `0.95594` / `0.97326` | `0.94764` (`6.48`) / `0.94590` |
| **`PlasticCTM_FastP_T4_W64`** (`s0` / `s1`) | **`0.85948 / 0.39491`** \| **`0.85428 / 0.41282`** | **`0.79970 / 0.62476`** \| **`0.79568 / 0.62761`** | **`0.72450 / 0.95491`** \| **`0.71777 / 0.93840`** | **`0.88346 / 0.32632`** \| **`0.87684 / 0.33396`** | **`0.99342` / `0.99408`** | `0.92670` (`5.38`) / `0.92670` (`5.69`) |
| `PlasticCTM_FastP_T4_W32` (`s0`) | `0.82986 / 0.46250` | `0.77832 / 0.65170` | `0.69965 / 0.93843` | `0.85862 / 0.38313` | `0.99605` | `0.91798` (`6.08`) |

**Key Structural Findings:**
1. **`PlasticCTM_FastP_T4` beats `CMM_Ctrl_T4` and `CMM_MatchedFixedP_T4` across ALL 4 sub-conditions on accuracy (`W64` & `W32`), and significantly lowers overall `A1` NLL (`-0.020 to -0.075 nats`, all 12-cluster CIs negative).** Only in `A1_2_IRREGULAR_3SWITCH` `W64_s0` does `CMM_MatchedFixedP_T4` achieve slightly lower raw NLL (`0.92947` vs `0.95491`), whereas `PlasticCTM_s1` (`0.93840` vs `0.97967`) and `PlasticCTM_W32_s0` (`0.93843` vs `0.96726`) reverse it.
2. **Genuine causal plasticity driver (`CI-02a` / `CI-02b` on `A1`):** Freezing `P_t` pre-transition (`CI-02a`) wrecks `A1` NLL by **`+0.141 to +0.248 nats`** (`W64: 0.575 -> 0.720 / 0.578 -> 0.719`; `W32: 0.609 -> 0.784 / 0.623 -> 0.871`) — actually **worse** than `ZeroP` (`0.657 / 0.649`), proving that carrying a stale pre-transition `P_t` under an unseen `A1` transition law hurts unless continued online plasticity (`CI-02b` -> `Native`) remains active!
3. **Selective shielding under `A1_3_CTX_COUPLED_DIST`:** Despite `18.3%` post-switch false observations in `ctx1`, `PlasticCTM` protects `ctx1_late` at **`0.99342 / 0.99408`** (`W64`) and **`0.99605`** (`W32`), above both `CMM_Ctrl` (`0.961 / 0.973`) and `B8` (`0.982`). Notice `R1` also shields `ctx1` (`0.989`), yet collapses on `A1_1` (`0.678 / 0.939`) & `A1_2` (`0.600 / 1.300`), while `PlasticCTM` achieves the lowest `7/8` recovery latency among all neural arms (`5.38–5.69` steps vs `CMM 6.42–6.68`, though `CMM` passes slightly more episodes `95.1%` vs `92.7%`).
