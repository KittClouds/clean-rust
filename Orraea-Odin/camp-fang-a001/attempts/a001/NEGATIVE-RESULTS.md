# CAMP FANG-Ω · `a001` · Negative Results, Failures & Honest Limitations

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `camp-fang-omega-a001`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit` · **ZERO behavioral passing gates**
- Every negative control, failure mode, incomplete recovery, and limitation is reported upfront before positive findings.

## 1. `F1B` · `Noisy_Nonconvex_Trap` — Direct Second-Difference Solver (`R5_SecondDiffDirect`) Collapsed Everywhere

Across all `5` target worlds (`5,120` runs for `R5_SecondDiffDirect`), dividing by noisy/small secant differences blew up nearly universally:

| Target World | `R5` Mean Loss (`Q10`) | Best Rival Loss (`Q10`) | `R5` Solved / `1,024` | `R5` Blowups / `1,024` | `R5` Diverged / `1,024` |
|---|---:|---:|---:|---:|---:|
| **`Noisy_Nonconvex_Trap`** *(neg. control)* | **`170,666.83`** | `581.09` (`R4_DyadicRayMom`) | `0` | **`1,024`** | **`1,024`** |
| `TP_Binding_Q12` | `1,881,488,176.94` | `0.00` (`R0_IntSGD`) | `0` | `1,023` | `0` |
| `RGCN_4Rel_Q12` | `212,369,574.75` | `50.99` (`R0_IntSGD`) | `0` | `1,024` | `0` |
| `QK_Attn_Q12` | `8,562.95` | `726.42` (`R2_SignGD`) | `3` | `1,024` | `0` |
| `Ravine_Diag_Z2` | `69,368,926.80` | `29.13` (`R1_IntMom`) | `0` | `1,024` | `0` |

- **Other `F1` limitations:**
  - On `QK_Attn_Q12`, `R0_IntSGD` (`11,856.30`), `R1_IntMom` (`10,532.01`), and `R4_DyadicRayMom` (`9,596.43`) all solved **`0 / 1,024`**, proving raw linear and un-clipped adaptive steps stall on saturated plateaus (only `R2_SignGD` `863/1,024` and `R3_SignMom_s2` `606/1,024` escaped).
  - On `Noisy_Nonconvex_Trap`, even `R0_IntSGD` (`140/1,024`), `R1_IntMom` (`145/1,024`), `R3_SignMom_s2` (`119/1,024`), and `R2_SignGD` (`47/1,024`) struggled to settle below `1,200` loss; only `R4_DyadicRayMom` (`1,002/1,024`, `581.09`) stayed damped.
  - On `F1A`, `Adam` had **`62 / 4,096`** saturated `QK_Attn` traces misclassified into sign rules (`50` `R3_SignMom_s3`, `5` `R3_SignMom_s1`, `4` `R3_SignMom_s2`, `3` `R2_SignGD`), and matched-substrate cascade had **`1 / 12,288`** non-idempotent case (`idem = 12,287 / 12,288`).
  - Under the tightened `0`-state cascade (`V1 -> 0-state V2`), `Momentum` and `Adam` lost memory and fractured: `Momentum → 2,652 R0, 1,373 R5, 71 R2`; `Adam → 2,690 R2, 960 R0, 446 R5`.

## 2. `F2B` · `NonInvertible_Lossy_1Bit` — Gauge Bridge Cannot Recover Destroyed Bits

When the Eye irreversibly dropped LSB bit `0`, **every governance mode collapsed to coin-flip accuracy**, proving a gauge handshake cannot invert lossy compression:

| Mode | `Invertible_Gauge` Acc (`‰`) | `Lossy_1Bit` Acc (`‰`) | `Lossy_1Bit` Mean Gauge Err | `Lossy_1Bit` Refused / `1,024` |
|---|---:|---:|---:|---:|
| `A_Unaware_SameClock` | `548.67` (`7,168` collisions) | `499.21` (`7,168` coll.) | `32.16` | `1,024` |
| `B_Frozen_Eye` | `941.89` | `496.96` | `32.02` | `1,024` |
| `C_Aware_Decoupled` | `675.79` | `497.47` | `32.13` | `1,023` |
| `D_Aware_GaugeBridge` | **`942.61`** (`0.0` err) | **`497.79`** | **`31.93`** | **`1,024`** |

- **`F2A` failures:** `Single_Dark` stayed at chance (`498.78–502.00‰`). `Single_CW` stalled at `685.75–746.68‰` (`0` period locks). `Single_QM_P4` failed outside `P=4` (`672.43–677.78‰`). `OneWay_Chain` suffered massive **sub-harmonic `P=2` aliasing** (`767/1,024` at `P=3`, `785/1,024` at `P=5`, `862/1,024` at `P=6`, `2/1,024` even at `P=4`). `Parallel_MajVote` lost to `Parallel_3Fang_Seam` on every period (`678.86–872.40‰` vs `991.28–997.31‰`).

## 3. `F3` · `Duel_V1_V2` & `Meta_Theft` (Aperiodic Control)

- **Equal-depth `Duel_V1_V2` (`2,048` eps):** Mutual BM inversion drove linear complexity straight to the stochastic ceiling (`993.85‰` at `H=32`, `1,000.0‰` at `H=64`), with `0.0‰` prediction win rate and `1,024/1,024` refusals at both horizons (`20.0` / `52.0` refusal trips per ep).
- **`Meta_Theft` Aperiodic (`h_1`, negative control):** `1,022 / 1,024` abstained honestly (`refused`), **`2 / 1,024` hallucinated a clock** (`status=2`) due to two fortuitously close random gaps, and prediction accuracy collapsed to `2.68‰`.
- **`Meta_Theft` Periodic (`h_0`) horizon limitation:** Mean accuracy was only `544.58‰` (`342/1,024` `status=1`, `682/1,024` `status=0`) because within `T=96` ticks and `t >= 30` scoring, periods `16` and `20` had not yet accumulated `2` gaps prior to early switches (`mean_b = 16.0`, exact mean of `{12, 16, 20}`).

## 4. `F4` · Partial-Shot Collapse & `Adversarial_Structural_Mismatch`

- **Low-shot Möbius underfit (`4, 8, 12` shots):** Filling unobserved truth-table entries with `0` caused `AND_3Way_Ghost` (`466.45–505.00‰`) and `Poison_SignFlip` (`490.23–501.60‰`) to stay near chance until all `16/16` states were observed (`1,000.0‰`), and capped `OR_Redundant_Mask` at `709.72–756.35‰`.
- **`Adversarial_Structural_Mismatch` (`d=0` train → `d=1` inverted test):**
  - Guard **OFF** (`cfg_0..3`): **`500.0‰`**, `0/1,024` `transfer_ok`, **`1,024/1,024` silent failed inversions** (`L1 = 8.0`).
  - Guard **ON** (`cfg_4..7`): **`1,024/1,024` OOD structural refusals** (`0` silent inversions, `0.0‰` answered accuracy).

## 5. `F0` · `Victy` Dead Knobs (`k5`, `k7`) & `W3` Cost Trap on `Good_K`/`Poisoned_K`

- **Dead knobs confirmed:** Changing `k5` (`0..3`) or `k7` (`0..3`) produced **`0` behavioral difference on `64 / 64` checked seeds** (`k5_zero_ok = 64/64`, `k7_zero_ok = 64/64`) in `Victy` `W0`.
- **Authority-config reversal (`Victy`):** On `Good_K_Garden`, `Poisoned_K_Trap`, and `True_Tyrant`, turning on `W3` (`cfg_1..3` with fixed `bias_packed = 0x1659`) **severely degraded** performance vs `W0` alone (`cfg_0`):
  - `Good_K_Garden`: `cfg_0` `877/1,024` exits (`206,408` cost, `0` contested) → `cfg_3` **`68/1,024`** (`437,874` cost, `42,380` contested).
  - `Poisoned_K_Trap`: `cfg_0` `935/1,024` (`167,086`) → `cfg_3` **`30/1,024`** (`421,854`, `48,330` contested).
  - `True_Tyrant`: `cfg_0` `1,024/1,024` (`50,357`) → `cfg_3` `1,024/1,024` (`248,865`, `43,580` contested).
  - *(Exception: `X8_G2_PlasticFloor` was virtually flat: `1,024/1,024` on all 4 configs, `16,572 → 16,439` cost.)*
- **Non-blocking diagnostic note:** During initial `verify_fg1.py` run before resealing, `fg1_f0_check_k5_k7_zero` compared `final_state_h` (which hashes `bias_packed`) and `fg1_lfsr_tap` lacked bit `0` (degenerate polynomials). Both were fixed and the entire pipeline was rebuilt and re-verified cleanly (`0` errors).
