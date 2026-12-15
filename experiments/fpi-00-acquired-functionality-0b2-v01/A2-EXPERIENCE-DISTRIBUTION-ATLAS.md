# Stage 0B.2A · `A2_EXPERIENCE_DISTRIBUTION` Atlas (`L_pre`, Observation Sparsity & Horizon `64` vs `96`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Primary Planned Comparison:** `PlasticCTM_FastP_T4` vs `CMM_Ctrl_T4` & `CMM_MatchedFixedP_T4` on **`A2_EXPERIENCE_DIST`** (`864` worlds = `432` @ `T=64` + `432` @ `T=96` = `69,120` events across `12` clusters).
- **Mean Observation Counts (`p_obs`):** `0.25 -> 19.86 obs`, `0.50 -> 40.00 obs`, `0.75 -> 59.98 obs` (feedback schedule held constant while observation visibility varies).

---

## 1. Primary Paired `12`-Cluster Contrasts on `A2_EXPERIENCE_DIST` (`864` Worlds)

| Width / Seed | `PlasticCTM` Acc / Clipped NLL | `vs CMM_Ctrl` NLL `[95% CI]` (`Acc`) | `vs CMM_MatchedFixedP` NLL `[95% CI]` (`Acc`) | `vs B8_Bayes` NLL (`Acc`) | `vs CI-01 ZeroP` NLL (`Acc`) |
|---|---|---|---|---|---|
| **`W64_s20261204`** | `0.87924` / **`0.36371`** | **`-0.090853 [-0.102160, -0.079895]`** (`+0.027025`) | **`-0.081351 [-0.090787, -0.071729]`** (`+0.026461`) | **`-0.065035`** (`+0.016638`) | `-0.077507` (`+0.033579`) |
| **`W64_s20261205`** | `0.87370` / **`0.36842`** | **`-0.075314 [-0.088291, -0.062694]`** (`+0.021991`) | **`-0.116012 [-0.137032, -0.095703]`** (`+0.027691`) | **`-0.060323`** (`+0.011097`) | `-0.071471` (`+0.031916`) |
| **`W32_s20261204`** | `0.86713` / **`0.37246`** | **`-0.074694 [-0.094236, -0.056279]`** (`+0.018779`) | **`-0.038566 [-0.051415, -0.027347]`** (`+0.010344`) | **`-0.056282`** (`+0.004528`) | `-0.067230` (`+0.017318`) |
| **`W32_s20261205`** | `0.86192` / **`0.38316`** | **`-0.055867 [-0.070412, -0.041464]`** (`+0.012905`) | **`-0.042951 [-0.058353, -0.027556]`** (`+0.007798`) | **`-0.045584`** (`-0.000680`) | `-0.080563` (`+0.022830`) |

> **`A2_EXPERIENCE_DIST` is the strongest Stage `0B.2A` transfer result:** Every `W64` contrast (`s0` & `s1`) clears **both** `+2.0 pp` accuracy (`+2.20 to +2.77 pp`) and **`-0.075 to -0.116 nats`** log-loss beyond `CMM_Ctrl` and `CMM_MatchedFixedP` — roughly **2x larger** than Stage `0B.1`'s in-distribution margin — and beats `B8_PublicBayesFilter` (`0.86260 / 0.42874`) in proper log-loss across every seed & width (`-0.046 to -0.065 nats`).

---

## 2. Informative Observation Density (`p_obs`) & Horizon Scaling (`T=64` vs `T=96`)

| Arm (`s0` / `s1` / det.) | `p_obs = 0.25` (`~19.9 obs`) | `p_obs = 0.50` (`~40.0 obs`) | `p_obs = 0.75` (`~60.0 obs`) | `T64_twin` (`= T96_first64`) | `T96_full` | `T96_tail (64..95)` |
|---|---|---|---|---|---|---|
| `PublicHistorySolver_0B2A` | `0.93911 / 0.20180` | `0.96050 / 0.13355` | `0.97587 / 0.07522` | `0.94817 / 0.15625` | `0.96537 / 0.12393` | `0.99978 / 0.05929` |
| `B8_PublicBayesFilter` | `0.82556 / 0.48263` | `0.86046 / 0.42704` | `0.90178 / 0.37655` | `0.82867 / 0.48134` | `0.88522 / 0.39368` | `0.99834 / 0.21834` |
| `CMM_Ctrl_T4_W64` (`s0`) | `0.84744 / 0.45177` | `0.85608 / 0.45215` | `0.85313 / 0.45975` | `0.82158 / 0.54249` | `0.87264 / 0.39594` | `0.97475 / 0.10285` |
| `CMM_Ctrl_T4_W64` (`s1`) | `0.84748 / 0.44526` | `0.85547 / 0.44379` | `0.85217 / 0.44215` | `0.82024 / 0.52928` | `0.87269 / 0.38670` | `0.97758 / 0.10153` |
| `CMM_MatchedFixedP_W64` (`s0`) | `0.84575 / 0.45031` | `0.85942 / 0.43797` | `0.85317 / 0.44690` | `0.82248 / 0.53002` | `0.87297 / 0.38842` | `0.97396 / 0.10522` |
| `CMM_MatchedFixedP_W64` (`s1`) | `0.84609 / 0.46769` | `0.84783 / 0.49294` | `0.84410 / 0.49266` | `0.81199 / 0.58334` | `0.86868 / 0.41850` | `0.98206 / 0.08881` |
| **`PlasticCTM_FastP_W64`** (`s0`) | **`0.86428 / 0.39825`** | **`0.87604 / 0.37171`** | **`0.89740 / 0.32116`** | **`0.85185 / 0.43921`** | **`0.89750 / 0.31337`** | **`0.98879 / 0.06168`** |
| **`PlasticCTM_FastP_W64`** (`s1`) | **`0.85508 / 0.40977`** | **`0.87235 / 0.37522`** | **`0.89366 / 0.32027`** | **`0.84491 / 0.44494`** | **`0.89289 / 0.31741`** | **`0.98886 / 0.06236`** |
| `CMM_Ctrl_T4_W32` (`s0`) | `0.83898 / 0.47068` | `0.84787 / 0.46145` | `0.85820 / 0.40934` | `0.81395 / 0.53514` | `0.87129 / 0.38850` | `0.98597 / 0.09523` |
| **`PlasticCTM_FastP_W32`** (`s0`) | **`0.85373 / 0.40910`** | **`0.86267 / 0.37895`** | **`0.88498 / 0.32933`** | **`0.83677 / 0.44615`** | **`0.88737 / 0.32333`** | **`0.98857 / 0.07770`** |

*(All `T64_twin == T96_first64` values matched bit-for-bit across every arm, verifying zero lookahead leakage from steps `64..95`.)*

---

## 3. Pre-Switch History Depth (`L_pre in {8, 24, 40}`)

| Arm | `L_pre = 8` Acc / NLL | `L_pre = 24` Acc / NLL | `L_pre = 40` Acc / NLL | `L8 -> L40` Slope |
|---|---|---|---|---|
| `B8_PublicBayesFilter` | `0.85174 / 0.43703` | `0.86476 / 0.42830` | `0.87131 / 0.42090` | `+1.96 pp / -0.016 nats` |
| `CMM_Ctrl_T4_W64` (`s0`) | `0.85104 / 0.48516` | `0.84892 / 0.45136` | `0.85668 / 0.42716` | `+0.56 pp / -0.058 nats` |
| `CMM_MatchedFixedP_W64` (`s0`) | `0.84874 / 0.48253` | `0.85000 / 0.44010` | `0.85959 / 0.41254` | `+1.09 pp / -0.070 nats` |
| **`PlasticCTM_FastP_W64`** (`s0`) | **`0.86615 / 0.41326`** | **`0.88251 / 0.34812`** | **`0.88906 / 0.32974`** | **`+2.29 pp / -0.084 nats`** |
| **`PlasticCTM_FastP_W64`** (`s1`) | **`0.86471 / 0.41121`** | **`0.87339 / 0.35992`** | **`0.88298 / 0.33413`** | **`+1.83 pp / -0.077 nats`** |
| **`PlasticCTM_FastP_W32`** (`s0`) | **`0.86341 / 0.38898`** | **`0.86185 / 0.38170`** | **`0.87613 / 0.34670`** | **`+1.27 pp / -0.042 nats`** |

**Critical Mechanistic Discovery:** On fixed controls (`CMM_Ctrl_W64`, `CMM_MatchedFixedP_W64`), raising observation density `p_obs` from `0.25 -> 0.75` **completely saturates (`0.847 -> 0.853` acc, `0.452 -> 0.460` NLL)** — more informative observations do not unlock better generalization. Conversely, **`PlasticCTM_FastP` smoothly converts richer observations (`0.864 -> 0.897` acc, `0.398 -> 0.321` NLL), deeper pre-switch history (`L=8 -> 40`: `0.413 -> 0.330` NLL), and longer `T=96` extensions (`T96_tail`: `0.9888 / 0.0617` vs `CMM 0.9748 / 0.1029`) into progressively sharper and better-calibrated predictions**, without diverging or saturating over `96` events!
