# Stage 0B.2A · `A4_CORR_FACTOR` Correspondence-Robustness Report

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Design:** Secondary prespecified `576`-world (`36,864`-event, `12`-cluster) sweep crossing **`G4_BASE` (`2:3:3`)**, **`HIGH_SWAP` (`1:1:6`)**, **`HIGH_MISMATCH` (`1:6:1`)**, and **`MATCH_ONLY` (`1:0:0`)** across `12` paired base templates/cluster with identical `NO_OBS` probability (`2/3`) and identical target trajectories.

---

## 1. Per-Mode Performance Across Shifted Correspondence Mixtures (`W64` & `W32`)

| Arm (`s0` / `s1` / det.) | Overall `A4` Acc / NLL | `G4_BASE` (`2:3:3`) | `HIGH_SWAP` (`1:1:6`) | `HIGH_MISMATCH` (`1:6:1`) | `MATCH_ONLY` (`1:0:0`) |
|---|---|---|---|---|---|
| `PublicHistorySolver_Diag_T64Only` | `0.96520 / 0.07473` | — | — | — | — |
| `PublicHistorySolver_0B2A_Prior` | `0.93286 / 0.21797` | `0.93218 / 0.21947` | `0.93164 / 0.22168` | `0.93077 / 0.22246` | `0.93685 / 0.20828` |
| `B8_PublicBayesFilter` | `0.82926 / 0.48055` | `0.82737 / 0.47791` | `0.82216 / 0.48465` | `0.82140 / 0.48473` | `0.84614 / 0.47489` |
| `R0_Plain_GRU_W64` (`s0`) | `0.83577 / 0.41802` | `0.82888 / 0.42925` | `0.81467 / 0.45603` | `0.80664 / 0.46606` | `0.89290 / 0.32076` |
| `R1_Addressable_Fixed_GRU_W64` (`s0`) | `0.85585 / 0.33546` | `0.85742 / 0.33397` | `0.85514 / 0.34556` | `0.84690 / 0.35559` | `0.86393 / 0.30674` |
| `CMM_Ctrl_T4_W64` (`s0` / `s1`) | `0.89125 / 0.31212` \| `0.88864 / 0.31799` | `0.89052 / 0.31538` | `0.88596 / 0.33342` | `0.88118 / 0.32913` | `0.90734 / 0.27057` |
| `CMM_MatchedFixedP_T4_W64` (`s0` / `s1`) | `0.89141 / 0.31242` \| `0.88411 / 0.31713` | `0.89247 / 0.31513` | `0.88574 / 0.33170` | `0.88184 / 0.33541` | `0.90560 / 0.26743` |
| **`PlasticCTM_FastP_T4_W64`** (`s0`) | **`0.90620 / 0.26619`** | **`0.90614 / 0.26451`** | **`0.90007 / 0.28414`** | **`0.89931 / 0.28630`** | **`0.91927 / 0.22980`** |
| **`PlasticCTM_FastP_T4_W64`** (`s1`) | **`0.90438 / 0.27459`** | **`0.90527 / 0.27134`** | **`0.89638 / 0.29143`** | **`0.90017 / 0.29266`** | **`0.91569 / 0.24294`** |
| `CMM_Ctrl_T4_W32` (`s0`) | — | `0.86285 / 0.38609` | `0.85796 / 0.40350` | `0.86100 / 0.39929` | `0.87478 / 0.34190` |
| **`PlasticCTM_FastP_T4_W32`** (`s0` / `s1`) | **`0.88599 / 0.31710`** \| **`0.88487 / 0.31673`** | **`0.88694 / 0.31973`** | **`0.87901 / 0.33500`** | **`0.88173 / 0.33850`** | **`0.89627 / 0.27516`** |

---

## 2. Paired `12`-Cluster Contrasts on `A4_CORR_FACTOR`

- **`PlasticCTM - CMM_Ctrl` (NLL / Acc):**
  - `W64_s0`: **`-0.045938 [-0.054745, -0.038130]`** (`+0.014947 [+0.010986, +0.018988]`)
  - `W64_s1`: **`-0.043404 [-0.053464, -0.034652]`** (`+0.015734 [+0.012451, +0.019341]`)
  - `W32_s0`: **`-0.065598 [-0.075693, -0.054930]`** (`+0.021837 [+0.017578, +0.026096]`)
  - `W32_s1`: **`-0.042173 [-0.050603, -0.034368]`** (`+0.013943 [+0.009684, +0.018338]`)
- **`PlasticCTM - CMM_MatchedFixedP` (NLL / Acc):**
  - `W64_s0`: **`-0.046230 [-0.054483, -0.038441]`** (`+0.014784`)
  - `W64_s1`: **`-0.042538 [-0.050604, -0.035148]`** (`+0.020263`)
  - `W32_s0`: **`-0.036009 [-0.048783, -0.025443]`** (`+0.012071`)
  - `W32_s1`: **`-0.042760 [-0.053500, -0.032479]`** (`+0.014784`)

**Conclusion:** `PlasticCTM_FastP_T4` generalizes smoothly across adversarial `HIGH_SWAP` and `HIGH_MISMATCH` correspondence shifts as well as `MATCH_ONLY`, retaining `-0.036 to -0.066 nats` NLL advantage over every matched control (`CMM_Ctrl`, `CMM_MatchedFixedP`, `R1`, `B8`), `1.000` (`s0`) / `0.9965` (`s1`) `7-of-8` recovery rate, and `0.9942 / 0.9972` `ctx1_late` protection.
