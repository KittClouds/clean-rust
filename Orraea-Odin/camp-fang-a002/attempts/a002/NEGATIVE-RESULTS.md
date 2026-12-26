# CAMP FANG-Ω · `a002` · Negative Results, Reversals & Methodological Disclosures

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `camp-fang-omega-a002`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit` · **ZERO behavioral passing gates**
- Every negative control, failure mode, ambiguous quotient, and methodological flaw discovered in the data is reported upfront.

## 1. `G1` · Non-Conservative Curl Fields — Blind ID Collapse, `Noisy_Curl_Trap` & `G1C` Noise-Cancellation Disclosure

- **`G1A` blind classifier collapsed `ExtraGradient` and `OptimisticAdam` into `GDA`:** While `GDA` (`3,072/3,072`) and `Symplectic` (`3,072/3,072`) separated cleanly, fitting a free scalar `eta_q12` absorbed the `O(eta^2)` midpoint skew: `ExtraGradient` mapped to `2,958 GDA`, `113 Symplectic`, only **`1 ExtraGradient`**; `OptimisticAdam` mapped to `2,531 GDA`, `539 ExtraGradient`, `2 Symplectic`, **`0 OptimisticAdam`**.
- **`G1B` · `Noisy_Curl_Trap` (negative control):** `Int_GDA` diverged `1,022/1,024` (`30,814.10` mean `r^2`) and `NegMom` diverged `856/1,024` (`4,757.76`). Even `Int_ExtraGrad` dropped from `1,024/1,024` (`63.15`) to **`236/1,024` (`615.68`, `20` diverged)** and `CurlGated_Hybrid` dropped to **`200/1,024` (`835.89`, `65` diverged)**.
- **`G1B` · `Pure_Minimax` & `Conservative_Ravine` trade-offs:** `Int_GDA` and `NegMom` diverged `1,024/1,024` on `Pure_Minimax` (`21,198.55` and `3,120.44`). `Int_OptimisticGDA` beat `ExtraGrad` on `Pure_Minimax` (`51.01` vs `63.15`) but lagged sharply on `Conservative_Ravine` (`129.70` vs `0.00`).
- **Methodological disclosure on `G1C` (`1000.0‰` across all 4 noise levels, `0` FP / `0` FN):** In `fg2_curl_witness`, the same noise vector `n2` was passed to both `p_dx` and `p_dy`, so `(fy[0] - f0[0]) - (fx[1] - f0[1])` canceled correlated `n2` components partially and kept noise residuals below the `512` threshold vs true curl `2,048`. Thus `G1C` did **not** successfully break the curl witness under `noise_high` — a follow-on run must pass independent `n_x, n_y` vectors and sweep higher amplitudes to measure the true false-positive knee.

## 2. `G2` · Switching-Geometry — `R2_SignGD` Beat Hysteretic Selectors on Reversed/Shuffled, `R1_IntMom` Exploded on `FastSwitch_Trap`

- **`FastSwitch_Trap`:** `R1_IntMom` collapsed to **`49,753.15` mean loss (`1,925` blowups, `0/1,024` solved)** and `R6_ExtraGrad` solved `0/1,024` (`5,242.39`).
- **Selectors did NOT universally beat static `R2_SignGD`:**
  - `Reversed_4Ph`: static `R2_SignGD` (`157.53`, `1,024/1,024`) beat `S2_Witness_Hyst_Clamp` (`184.96`, `1,023`), `S0_Naive_1Tick` (`336.45`, `874`), and `S1_Witness_Hyst` (`1,022.09`, `453`).
  - `Shuffled_4Ph`: static `R2_SignGD` (`161.98`, `958`) beat `S2` (`227.12`, `936`), `S0` (`239.99`, `910`), and `S1` (`443.34`, `795`).
  - `S0_Naive_1Tick` thrashed heavily (`20.87–33.85` switches/ep), yet beat `S1`/`S2` on `Forward_4Ph` (`15.53` vs `42.68`/`22.09`) and `FastSwitch_Trap` (`87.93` vs `129.94`/`194.83`) because instant switching caught sudden spikes without waiting 3 ticks.
- **`G2B` scale-free blind modern optimizer ID errors:** While `Lion` (`4,096/4,096`) and `RMSProp` (`4,096/4,096`) were exact, `AdamW` misclassified `717/4,096` into `RMSProp` (`82.5%` recall) and `Sophia_Clip` achieved only `2,273/4,096` (`55.5%` recall; `1,296 → AdamW`, `525 → RMSProp`, `2 → Lion`) when unclipped trajectories never hit the clipping plateau.

## 3. `G3` · `GF(257)` Corruption, Partial Chaos Refusal & Un-Guarded Hankel Failure

- **`G3A` · `OneBit_Corrupt` (`4,096` eps):** A single corrupted element collapsed prediction accuracy to **`5.07‰`**, blew `mean_L` up to `12.0` (`0` exact `L`), and triggered `4,096/4,096` rank-ceiling refusals.
- **`G3A` · `Chaos_Logistic_Z257` (`4,096` eps):** Nonlinear logistic dynamics triggered **`2,929/4,096` (`71.5%`) refusals**, leaving **`1,167` un-refused** runs (`mean_acc = 588.65‰`, `128` accidental low-order matches on short orbits).
- **`G3B` · `Chaotic_NLFSR_Trap`:** Un-guarded `Hankel_Order2` (`10,795.54` MAE, `0/1,024` refused) and `Hankel_Order4` (`10,090.09` MAE, `0/1,024` refused) hallucinated wildly; `GF2_BM` (`1,675.07`) and `GF257_BM` (`1,494.82`) also failed to track continuous amplitude. `RankGuarded_Hybrid` refused `1,019/1,024` (`99.5%`), leaving `5` un-refused runs (`5,415.70` MAE on answered steps).
- **`G3B` · `TwoTone_Beat`:** `Hankel_Order2` failed (`310.75`, `0/1,024`), `GF2_BM` failed (`1,166.41`, `0/1,024`), and `GF257_BM` failed (`1,507.80`, `1,024/1,024` refused).

## 4. `G4` · Operator Equivalence Ambiguity & `SL3_Z` Noisy Collision

- **Quotient ambiguity (`clean_ambiguous`):** Over `6,144` clean runs per algebra, **`5,167` (`GF2_Involution_Pair`)**, **`5,282` (`Walsh_Projector_Chain`)**, **`3,822` (`SL3_Z_Unimodular_Pair`)**, and **`5,494` (`Commuting_Equiv_Control`)** had multiple valid factorizations producing the exact same matrix — correctly flagged `status = 2` (ambiguous) rather than asserting false uniqueness.
- **`SL3_Z` noisy-probe collision:** `noisy_refused = 1,674 / 2,048` (`374` perturbed observations accidentally matched another exact shear word when `+1` landed in entry `[0][2]`), vs `2,048/2,048` refused on `GF2`, `Walsh`, and `Commuting`.

## 5. `G5` · Passive Low-Shot Blindness, Unguarded Inversions & `n=6` Conservative Over-Refusal

- **Passive & static strategies failed `AND_3Way_Ghost` and `Poison_Masked_Ghost`:** At `4–12` probes (`n=4` and `n=6`), passive strategies stalled at `482.91–571.97‰` (`0–49 / 1,024` solved); `DualAnchor_Static` solved `0 / 1,024` on every family and dimension.
- **`Adversarial_Structural_Mismatch` unguarded collapse:** `Active_JesterEcho_InfoGain` (guard OFF) suffered **`8,192` silent inversions (`0.0‰`)** at `n=4` and **`32,768` silent inversions (`0.0‰`)** at `n=6` (worse than passive `500.0‰`/`312–437‰` because it locked cleanly onto the inverted `a ^ b` hypothesis).
- **Guard over-refusal nuance at `n=6`:** Because the `5`-probe active splitter solved `OR_Redundant` and `AND_3Way_Ghost` without flipping upper irrelevant bits (`4`, `5`), `Active_JesterEcho_Guarded` flagged those unseen upper bits as OOD and emitted **`49,152` refusals on `n=6` `OR_Redundant`** and **`32,768` refusals on `n=6` `AND_3Way_Ghost`** while still achieving `1,000.0‰` (`1,024/1,024`) on answered points. That is an honest conservatism trade-off to refine in `Tenaea · Rung 1` (distinguish truly causal unobserved bits from irrelevant high-index bits).

## 6. Fixes Logged Before Final Clean Build

1. `fg2_g2b_identify`: replaced hardcoded `lr` thresholds (`5898`, `9175`, `16384`) with scale-free spread & repeated-plateau checks (zero oracle leak).
2. `fg2_g1_curl.odin`: raised rotational `eta_q12` from `520` (`0.984^48 = 0.466`, failed `4×` contraction gate) to `1024` (`0.941^48 = 0.055`; `Conservative_Ravine` stayed `340`).
3. `fg2_types.odin` & `cli_a002/main.odin`: caught `fg2_make_mother()` returning `f4cb2705…` instead of `e1adacbf…`; wired directly to frozen `ml.ml_make_mother()` and added fail-closed `FG2_MOTHER_HEX` check at startup.
