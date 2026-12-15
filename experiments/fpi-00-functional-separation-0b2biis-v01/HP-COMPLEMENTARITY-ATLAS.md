# FPI-00 Stage 0B.2B-II-S — `h / M / P` Complementarity & `2×2×2` Factorial Atlas (`Gates 03, 08`)

Complete `2 × 2 × 2` state-separation factorial evaluated at the exact support/query boundary through `K_M11`'s declared `C_omega(h, P) + conv3` execution ABI ([STATE-SEPARATION-FACTORIAL-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/STATE-SEPARATION-FACTORIAL-RESULTS.json)).

## 1. Complete `2 × 2 × 2` Truth Table (`Acc / CLL / Joint_u`)

| Arm (`h, M, P`) | `s20261204 Pop_K` (`108`) | `s20261204 Pop_G` (`79`) | `s20261205 Pop_K` (`108`) | `s20261205 Pop_G` (`79`) |
|---|---|---|---|---|
| **`S111` `(1,1,1)` Native** | `0.6343 / 0.7285 / 0.444` | `0.5752 / 0.7621 / 0.380` | `0.5515 / 0.8119 / 0.333` | `0.5696 / 0.7897 / 0.342` |
| **`S101` `(1,0,1)` `h+P`** | `0.6343 / 0.7285 / 0.444` | `0.5752 / 0.7621 / 0.380` | `0.5515 / 0.8119 / 0.333` | `0.5696 / 0.7897 / 0.342` |
| **`S001` `(0,0,1)` `P-only`** | **`0.6238 / 0.7335 / 0.444`** | **`0.5791 / 0.7621 / 0.380`** | **`0.5625 / 0.8145 / 0.333`** | **`0.5601 / 0.7943 / 0.342`** |
| **`S011` `(0,1,1)` `M+P`** | `0.6238 / 0.7335 / 0.444` | `0.5791 / 0.7621 / 0.380` | `0.5625 / 0.8145 / 0.333` | `0.5601 / 0.7943 / 0.342` |
| **`S100` `(1,0,0)` `h-only`** | `0.3594 / 1.0982 / 0.000` | `0.3394 / 1.0986 / 0.000` | `0.3403 / 1.0987 / 0.000` | `0.3259 / 1.0979 / 0.000` |
| **`S110` `(1,1,0)` `h+M`** | `0.3594 / 1.0982 / 0.000` | `0.3394 / 1.0986 / 0.000` | `0.3403 / 1.0987 / 0.000` | `0.3259 / 1.0979 / 0.000` |
| **`S010` `(0,1,0)` `M-only`** | `0.3617 / 1.0986 / 0.000` | `0.3299 / 1.0986 / 0.013` | `0.3380 / 1.0986 / 0.000` | `0.3347 / 1.0986 / 0.000` |
| **`S000` `(0,0,0)` `Empty`** | `0.3617 / 1.0986 / 0.000` | `0.3299 / 1.0986 / 0.013` | `0.3380 / 1.0986 / 0.000` | `0.3347 / 1.0986 / 0.000` |

*(Note: `S000`/`S010` `joint_u = 0.013` = `1/79` in `s20261204 Pop_G` reflects `C_omega`'s fixed zero-input bias argmax coinciding by `1/243` chance with one episode's transformed rule while `soft_acc = 0.3299`, `CLL = 1.0986 = ln 3`.)*

## 2. Interface Verification & Scientific Interpretation (`Gate 03`)

1. **`S101` (`h+P`) `==` `S111` (`Native`) (`max_prob_diff = 0.0`)** and **`S010` (`M-only`) `==` `S000` (`Empty`) (`max_prob_diff = 0.0`):** Confirms the declared `C_omega(h, P)` query ABI is complete with zero hidden `M` leakage or cached coefficient state.
2. **Causal Asymmetry Between Acquisition & Execution:** A null `M` effect during frozen `C_omega` **query execution** reflects the structured head architecture and **does NOT establish that `M` was irrelevant during support-time acquisition** (where `out_head` and `proj_z` actively read `M_payload` across support ticks `0..7` while writing `P`).
3. **`h`-Only Failure vs `P`-Only Sufficiency:**
   - **`h-only - Empty`:** `-0.23 pp [-3.47, +3.01]` (`s20261204 K`), `+0.98 pp [-2.97, +5.13]` (`s20261204 G`), `-0.45 pp` / `-1.34 pp` (`G-Novel`) — **pure chance, `0` exact operations recovered**.
   - **`h × P` Interaction `((S111 - S100) - (S001 - S000))`:** Statistically indistinguishable from zero across every population (`Pop_K`: `+0.0127 [-0.0208, +0.0457]`; `G-Novel`: `+0.0022 [-0.0893, +0.1027]` and `+0.0290 [-0.0402, +0.1004]`), with small `TV(P-only, Native) = 0.025–0.030` showing `h_end` adds only minor calibration/logit perturbations (often neutral or slightly harmful on `G-Novel`).
4. **Scientific Conclusion:** The transferable executable computational function learned by `K_M11` resides overwhelmingly in the **`16 × 16` matrix `P_ctx0` alone**, rather than requiring a composite `(h, P)` payload!
