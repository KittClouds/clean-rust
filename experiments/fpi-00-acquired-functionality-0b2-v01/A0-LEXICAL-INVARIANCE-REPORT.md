# Stage 0B.2A · `A0_LEX_ONLY` Lexical Invariance Report

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Authorization:** `FROZEN_DEVELOPMENTAL_TRANSFER_ONLY` | **Qualification:** `HOLD`
- **Split Scope:** `576` worlds (`48`/cluster x `12` clusters, `36,864` events) reproducing the `8` Stage `0B.1` regime families (`T=64`, `G4` `2:3:3` correspondence, `split_offset=16`, balanced `IMMEDIATE` / `DELAYED8`) under **completely disjoint `0B.2A` cluster lexicons**.
- **Interpretive Boundary:** `A0_LEX_ONLY` verifies address-tracking and lexical invariance (`NC_09`), **NOT** novel-rule acquisition.

---

## 1. Frontier & Matched Architecture Ladder on `A0_LEX_ONLY` (`576` Worlds)

| Arm (`W64` / `W32`, seed) | Tie Acc | Clipped NLL | `ctx1_late` Acc | `post_trans` Acc / NLL | `recov_7/8` (Eligible) |
|---|---|---|---|---|---|
| `PublicHistorySolver_Diag_T64Only` | `0.96229` | `0.08316` | — | — | — |
| `PublicHistorySolver_0B2A_Prior` | `0.93734` | `0.20802` | `0.99784` | `0.94313` / `0.21012` | `1.00000` |
| `B8_PublicBayesFilter` | `0.82973` | `0.47848` | `0.99914` | `0.84472` / `0.49341` | `1.00000` |
| `B3_DecayedEvidence_g0.95_a0.5` | `0.79395` | `0.47720` | — | — | — |
| `B6b_KeyDeltaSGD_lr1.5_dec0.02` | `0.79278` | `0.51063` | — | — | — |
| `B6_OnlineReadout_W64` (`s0` / `s1`) | `0.72390` / `0.72550` | `0.70211` / `0.70977` | — | — | — |
| `B2_LatestAuthFeedback` | `0.74688` | `2.82163` | — | — | — |
| `StaticClassifier_W64` (`s0` / `s1`) | `0.45378` / `0.45367` | `0.98836` / `0.98748` | — | — | — |
| `R0_Plain_GRU_W64` (`s0` / `s1`) | `0.83466` / `0.83105` | `0.42103` / `0.42745` | — | — | — |
| `R1_Addressable_Fixed_GRU_W64` (`s0` / `s1`) | `0.85455` / `0.85286` | `0.33729` / `0.33926` | `0.99806` / — | `0.79095` / `0.48922` | `1.00000` |
| `CMM_Ctrl_T4_W64` (`s0` / `s1`) | `0.88919` / `0.88808` | `0.31957` / `0.32445` | `0.98230` / — | `0.81737` / `0.52702` | `1.00000` |
| `CMM_MatchedFixedP_T4_W64` (`s0` / `s1`) | `0.88897` / `0.88292` | `0.31758` / `0.32762` | `0.98165` / — | `0.81543` / `0.52199` | `1.00000` |
| **`PlasticCTM_FastP_T4_W64`** (`s0` / `s1`) | **`0.90335` / `0.89925`** | **`0.27992` / `0.28774`** | `0.99741` / `0.99611` | `0.83814` / `0.47180` (`s0`) | `0.99722` / `1.00000` |
| `PlasticCTM_ZeroP_CI01_W64` (`s0` / `s1`) | `0.84985` / `0.84752` | `0.41180` / `0.41634` | — | — / `0.61448` (`s0`) | — |
| `CMM_Ctrl_T4_W32` (`s0` / `s1`) | `0.86583` / `0.87199` | `0.37546` / `0.36214` | — | — | — |
| `CMM_MatchedFixedP_T4_W32` (`s0` / `s1`) | `0.87362` / `0.87288` | `0.35842` / `0.36448` | — | — | — |
| **`PlasticCTM_FastP_T4_W32`** (`s0` / `s1`) | **`0.88490` / `0.88156`** | **`0.32319` / `0.32609`** | — | — | — |

---

## 2. Paired `12`-Cluster Bootstrap Contrasts on `A0_LEX_ONLY`

- **`PlasticCTM - CMM_Ctrl`:**
  - `W64_s0`: NLL **`-0.039649 [-0.044997, -0.034379]`**, Acc `+0.014160 [+0.011203, +0.017361]`
  - `W64_s1`: NLL **`-0.036710 [-0.041831, -0.031613]`**, Acc `+0.011176 [+0.008952, +0.013346]`
  - `W32_s0`: NLL **`-0.052277 [-0.057676, -0.047329]`**, Acc `+0.019070 [+0.016519, +0.021674]`
  - `W32_s1`: NLL **`-0.036043 [-0.040189, -0.031285]`**, Acc `+0.009576 [+0.007867, +0.011312]`
- **`PlasticCTM - CMM_MatchedFixedP`:**
  - `W64_s0`: NLL **`-0.037659 [-0.042692, -0.032389]`**, Acc `+0.014377`
  - `W64_s1`: NLL **`-0.039875 [-0.045149, -0.034662]`**, Acc `+0.016330`
  - `W32_s0`: NLL **`-0.035235 [-0.039315, -0.031004]`**, Acc `+0.011285`
  - `W32_s1`: NLL **`-0.038386 [-0.043798, -0.032780]`**, Acc `+0.008680`

**Conclusion:** Performance replicates Stage `0B.1` within sampling variance across all `12` fresh unseen cluster lexicons (`0.903 / 0.899` vs `0.901 / 0.897`), and canonical address-renaming parity is exact (`0.0` diff across `216` re-rendered worlds in `CI-09c`).
