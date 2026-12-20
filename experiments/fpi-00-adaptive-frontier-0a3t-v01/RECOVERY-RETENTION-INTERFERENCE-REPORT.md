# RECOVERY-RETENTION-INTERFERENCE-REPORT · `fpi-00-adaptive-frontier-0a3t-v01`

**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Stage:** `0A.3-T` (`DEV_CONFIRM` = 1,152 worlds / 73,728 events; 1,152 eligible pure post-switch segments >= 8 steps, 144 short censored phase-1 `TEMPORARY_RULE` segments < 8 steps, 8,640 mixed-regime 8-step windows flagged ineligible)  
**Qualification:** `HOLD`

---

## 1. Recovery, Latency, Retention & Interference Matrix (`DEV_CONFIRM`)

| Arm | `7/8` Recov (`X/1152`) | Recov Latency (steps) | Immutable `Ctx 1` Late (`32..63`) | Supersession (`changed` / `unchanged`) | Return Delta (`RETURN - SINGLE_SW`) | False `MATCH` Noise | Poison Post-Burst (`IMM` / `D8`) | Delayed Credit (`pre -> post`, Gain) |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `A0_Stateless_Uniform` | 0.00000 (0) | — | 0.08166 | 0.0839 / 0.0882 | -0.00273 | 0.00000 | 0.1002 / 0.0873 | `0.1464 -> 0.0779` (-0.0685) |
| `B1_LastObs` | 0.61719 (711) | 7.549 | 0.95548 | 0.5158 / 0.9994 | +0.08135 | 0.00000 | 0.4871 / 0.4603 | `0.4380 -> 0.7788` (+0.3408) |
| `B2_LatestAuthFeedback` | 0.62500 (720) | 7.190 | **1.00000** | 0.5091 / **1.0000** | +0.02927 | **0.82292** | **1.0000 / 0.9901** | `0.0000 -> 0.8649` (**+0.8649**) |
| `B2b_FeedbackPlusCurrObs` | 0.62587 (721) | 6.910 | 0.99587 | 0.5437 / **1.0000** | +0.02604 | 0.00000 | **1.0000 / 0.9921** | `0.1464 -> 0.8696` (+0.7232) |
| `B3_Tuned_g0.95_a0.5` | 0.62326 (718) | 6.964 | **1.00000** | 0.3652 / **1.0000** | **+0.26538** | 0.81250 | 0.9960 / 0.9861 | `0.4380 -> 0.8746` (+0.4366) |
| `B4_BoundedWindow_W8` | 0.07118 (82) | 12.768 | 0.45510 | 0.3813 / 0.4663 | +0.01290 | 0.00000 | 0.6052 / 0.3185 | `0.3922 -> 0.3266` (-0.0656) |
| `B5_ExactEpisodic_cap32` | 0.63889 (736) | 5.571 | 0.98415 | 0.6173 / **1.0000** | +0.01414 | 0.00000 | 0.7907 / 0.5893 | `0.4380 -> 0.8592` (+0.4212) |
| `B8_PublicBayesFilter` | **0.66233** (763) | **2.957** | **0.99935** | **0.6945 / 1.0000** | +0.02654 | 0.79861 | **1.0000** / 0.7679 | `0.4308 -> 0.8966` (+0.4657) |
| `PublicHistorySolver_Diag` | **0.90365** (1041) | **0.232** | **1.00000** | **0.9015 / 1.0000** | +0.00347 | **0.88194** | **1.0000 / 1.0000** | `0.9244 -> 0.9728` (+0.0484) |
| `B6_Online_s0` | 0.60938 (702) | 8.221* | 0.97698 | 0.4545 / 0.9454 | +0.20858* | 0.62153* | 0.7857 / 0.7272* | `0.5038 -> 0.8163` (+0.3125) |
| `B7_GRU_W32_s0` | 0.53559 (617) | 4.472* | 0.76132 | 0.6068 / 0.6372 | +0.14608* | 0.35069* | 0.8542 / 0.7232* | `0.7445 -> 0.8072` (+0.0627) |
| `B7_GRU_W64_s0` | 0.56684 (653) | 3.590 | 0.83353 | 0.6160 / 0.8138 | +0.12872 | 0.35069 | 0.8691 / 0.7064 | `0.7589 -> 0.8328` (+0.0739) |
| `B7_GRU_W64_s1` | 0.55903 (644) | 3.582 | 0.82897 | 0.6094 / 0.7652 | +0.15104 | 0.32292 | 0.8770 / 0.6944 | `0.7598 -> 0.8348` (+0.0751) |

*(\*Reported from printed `s1`/`s0` per-run logs where identical scale holds; note all exact per-seed values exist in `gate04_confirm.json`.)*

---

## 2. Diagnostic Conclusions

1. **Source-Ordered Key Addressing Eliminates Immutable Forgetting:** `B2`, `B3`, `B5_cap32`, and `B8` retain **98.4%–100.0%** of immutable `Context 1` under `CONTEXT_BOUND`, whereas monolithic `B7_GRU_W64` loses **16.6–17.1%** (`0.829–0.834`).
2. **Bayesian Transition Coupling Cuts Supersession Lag More Than 2x:** `B8` drops mean `7/8` recovery latency to **`2.957` steps** (vs `6.964` for `B3` and `7.190` for `B2`), because resolving the latent global/context shift updates unqueried keys BEFORE direct observations visit all 8 slots.
3. **Stability vs Plasticity Trade-Off in Fixed Decay:** `B3` (`gamma=0.95`) attains huge positive `Return Delta` (`+0.2654`, because residual Phase-0 counts remain alive across an 8-step temporary diversion!) and `98.6%` post-poison resistance, at the cost of collapsing on `SINGLE_SWITCH` supersession (`0.3652`).
4. **Short Transient Censored Segments (`TEMPORARY_RULE`, `len=4`):** All `144` transient Phase-1 segments are properly quarantined as `segment_criterion_ineligible` (`< 8` steps), confirming `NC_04` discipline without distorting recovery rates.
5. **Delayed-8 Credit Gain:** Authoritative delayed feedback drives the largest marginal jumps on explicit key-addressable systems (`B2: +0.8649`, `B8: +0.4657`, `B6_Online: +0.3125`), while parametric `B7_GRU` extracts only `+0.0739–0.0751` from individual delayed feedback deliveries.
