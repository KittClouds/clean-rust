# Stage 0B.2A · `A3_SCHED_FACTOR` Delayed-Credit Transfer Report

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Design:** Secondary prespecified factorial crossing `DELAYED_LAG in {4, 8, 12}` x `split_offset in {4, 16, 28}` (`432` worlds, `27,648` events, `12` clusters; same `4` base templates/cluster evaluated across all `9` schedule conditions).
- **Mean Unflushed Terminal Missed Feedback:** `Lag4 -> 4.0`, `Lag8 -> 8.0`, `Lag12 -> 12.0` events per `64`-step world (strictly enforced, zero terminal flush).

---

## 1. Overall & Per-Lag Results (`A3_SCHED_FACTOR`)

| Arm (`W64` / `W32`, seed) | Overall Acc / Clipped NLL | `DELAYED4` Acc / NLL | `DELAYED8` Acc / NLL | `DELAYED12` Acc / NLL | `ctx1_late` |
|---|---|---|---|---|---|
| `PublicHistorySolver_0B2A_Prior` | `0.94390 / 0.23021` | `0.94499 / 0.22329` | `0.94336 / 0.23316` | `0.94336 / 0.23418` | `1.00000` |
| `B8_PublicBayesFilter` | `0.75448 / 0.59142` | `0.76790 / 0.55360` | `0.75857 / 0.58023` | `0.73698 / 0.64043` | `1.00000` |
| `R0_Plain_GRU_W64` (`s0`) | `0.75767 / 0.60916` | `0.74642 / 0.63722` | `0.78288 / 0.54205` | `0.74371 / 0.64821` | — |
| `R1_Addressable_Fixed_GRU_W64` (`s0`) | `0.78197 / 0.58044` | `0.80241 / 0.53759` | `0.79069 / 0.54617` | `0.75282 / 0.65757` | `1.00000` |
| `CMM_Ctrl_T4_W64` (`s0` / `s1`) | `0.80454 / 0.59287` \| `0.80418 / 0.58261` | `0.81934 / 0.54255` | `0.81641 / 0.52798` | `0.77789 / 0.70807` | `0.97719` (`s0`) |
| `CMM_MatchedFixedP_T4_W64` (`s0` / `s1`) | `0.80360 / 0.57255` \| `0.79872 / 0.59364` | `0.81955 / 0.52389` | `0.81359 / 0.50292` | `0.77767 / 0.69083` | `0.96770` (`s0`) |
| **`PlasticCTM_FastP_T4_W64`** (`s0` / `s1`) | **`0.82201 / 0.52808`** \| **`0.81098 / 0.55563`** | **`0.84983 / 0.43530`** (`s0`) \| `0.83746 / 0.44759` (`s1`) | **`0.83073 / 0.48010`** (`s0`) \| `0.82422 / 0.49214` (`s1`) | `0.78548 / 0.66883` (`s0`) \| `0.77127 / 0.72717` (`s1`) | **`0.99763 / 0.99793`** |
| `CMM_Ctrl_T4_W32` (`s0`) | `0.77597 / 0.63845` | `0.79872 / 0.59151` | `0.77865 / 0.60292` | `0.75054 / 0.72092` | — |
| **`PlasticCTM_FastP_T4_W32`** (`s0` / `s1`) | **`0.79673 / 0.57249`** \| **`0.78675 / 0.59389`** | **`0.82552 / 0.47972`** (`s0`) | **`0.79991 / 0.53468`** (`s0`) | `0.76476 / 0.70306` (`s0`) | — |

---

## 2. Paired `12`-Cluster Contrasts & Critical Honest Limitations on `A3`

- **`PlasticCTM` beats `CMM_Ctrl` across all 4 `(W, seed)` pairs on clipped NLL:**
  - `W64_s0`: `-0.064789` (`s0` acc `+0.01747`) | `W64_s1`: `-0.026981 [-0.043826, -0.008208]` (acc `+0.006800`, CI crosses 0 `[-0.002170, +0.016565]`)
  - `W32_s0`: `-0.065960 [-0.077824, -0.055253]` (acc `+0.020761`) | `W32_s1`: `-0.032707 [-0.046721, -0.016870]` (acc `+0.004485`, CI crosses 0)
- **Important Negative & Null Findings on `A3` (`Lag12` & `CI-02a/02b`):**
  1. **Steep `Lag4 -> Lag12` degradation:** Under unseen long delay `DELAYED12`, `PlasticCTM` drops sharply (`W64_s0`: `0.8498 -> 0.7855` acc, `0.4353 -> 0.6688` NLL; `W64_s1`: `0.8375 -> 0.7713` acc, `0.4476 -> 0.7272` NLL — actually worse than `CMM_MatchedFixedP_s0` `0.6908` / `CMM_Ctrl_s1` on `s1`!). Contrastingly, `PublicHistorySolver_0B2A_Prior` stays nearly flat (`0.94499 -> 0.94336`).
  2. **Null post-transition freeze delta on `A3` (`CI-02a`/`CI-02b`):** While `CI-01 ZeroP` degrades `A3` NLL significantly (`+0.049 to +0.058 nats` across both seeds/widths), freezing `P_t` at `first_switch` (`CI-02a`) or post-first-delivery (`CI-02b`) gives **statistically null NLL/accuracy change on `A3`** (`W64_s0`: `0.52808` vs `0.52729 / 0.52763`; `W64_s1`: `0.55563` vs `0.54919 / 0.55210`, slightly negative point estimate). Because no Stage `0B.2A` checkpoint was trained on `DELAYED12` or modified eligibility traces (`Section 7` deferred), frozen post-switch updates help strongly on `Lag4/Lag8` (`A0, A1, A2, A4`) but yield negligible post-switch leverage when `Lag12` dilutes source-time credit across intermediate switches!
  3. Notice also **`W32` vs `R1_Addressable_Fixed_GRU` NLL on `A3`:** `R1_W32` (`0.56276 / 0.55527`) actually beats `PlasticCTM_W32` (`0.57249 / 0.59389`) in clipped NLL on `A3`, though `PlasticCTM_W32` wins in accuracy (`+0.01577 / +0.00839`).
