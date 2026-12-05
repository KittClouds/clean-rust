# COMPUTATIONAL-INTERFACE-ATLAS · `CLAUDIA-GF-A02 · CS-06`

**Campaign:** `claudia-gf-a02-first-transplant-v01` | **Qualification Readiness:** **`HOLD`**  
**Total Cumulative Resources Used:** `7,107.78 CPU s` (`<= 7,200 s` cap), `4,120.3 s` wall, max peak RSS `1,606.1 MiB` (`<= 2 GiB` incremental ceiling), `CUDA_VISIBLE_DEVICES="-1"` (`cuda_initialized: false`).

---

## 1. Multi-Axis Classification Matrix (`CS-06 §11` + `A02 §12`)

Dispositions are reported strictly per scientific axis (no weighted scalar score):

| Organ / Interface Configuration | CS-06 Evidence Classification | A02 Portability Disposition | Representation / Dynamical Fidelity | Functional Compatibility (`DEV_IN / D / S / FRESH`) | Added Params / Compute Overhead | Developmental & Compositional Potential |
|---|---|---|---|---|---|---|
| **Native `E1` Composer (`S4 x S4`)** | **Exact gauge equivalence (`EXACT_SYMMETRY_VERIFIED`)** | `NATIVE_EXACT` | Exact `<= 4.77e-6` float32 parity across cycles | `0.9922 / 1.0000 / 1.0000 / 0.6328` | `0` / `7.61 ms` | Establishes proven `S4 x S4` channel symmetry basis |
| **Algebraic TP (`S3b`, parameter-free)** | **Structural mathematical mechanism** | `DETERMINISTIC_BRIDGE` (baseline) | Exact `0`-param unweighted matrix propagation | `0.9453 / 0.9961 / 0.9609 / —` | `0` (`0` weights!) | Explains ~95% of random `ORG-01`; insufficient for `B1`/`B4` alone (`-4.69 pp`) |
| **`DONOR_TPV2` + `T0` / `T1` (`R=6`)** | **Stable approximate correspondence (`T1` `WITHIN` on `DEV_FRESH`)** | `DIRECT_FROZEN` (`T0`) / `DETERMINISTIC_BRIDGE` (`T1`) | Rank-1 dominated (`sv4=0.254`); `eps_dyn ~ 0.36` | `0.9893 / 1.0000 / 1.0000 / 0.6328` (`T1`) | `0` / `8.60–8.81 ms` | High (`+19.1 pp` vs standalone `TPv2` on `DEV_FRESH`) |
| **`DONOR_TPV2` + `T4_ridge` / `T5_mlp`** | **Functional translation (beats `S0` on `DEV_FRESH`)** | `LEARNED_BRIDGE` (`T4`/`T5`) | `T4` pure teacher ridge (`0` task labels); `T5` bounded | `0.988–0.989 / 1.000 / 1.000 / 0.6367` | `1,514` (`T4`) / `7,094` (`T5`) / `~8.8 ms` | **Frontier Winner** on efficiency + OOD generalization |
| **`DONOR_TPV3` + `T0` (`R=6` native)** | **Partial inheritance / mild scale mismatch** | `LIMITED` (`UNCERTAIN` on `DEPTH`) | High minor energy (`sv4=2.25`); `2x` logits + caps | `0.9863 / 0.9961 / 0.9922 / 0.6172` | `0` / `8.82 ms` | High `fq` (`0.890` standalone), needs scale calibration |
| **`DONOR_TPV3` + `T2` (`R=6`)** | **Stable approximate correspondence + Partial inheritance** | `DETERMINISTIC_BRIDGE` (`0` task params) | `T2` primitive scale `[0.53..0.62]` + exact recompute | `0.9854 / 1.0000 / 1.0000 / 0.6211` | `0` (8 scalar scales) / `8.41 ms` | Lowers `+4` distractor drift (`0.125` vs `0.180` native) |
| **`DONOR_TPV3` + `T4_ridge` / `T5_mlp`** | **Functional translation + Partial inheritance** | `LEARNED_BRIDGE` | Resolves `2x` logit sharpness cleanly without clamping | `0.9873 / 1.0000 / 1.0000 / 0.6367` | `1,514` / `7,094` / `8.55–16.3 ms` | Best `TPv3` transplant (`+0.39 pp` over native on `DEV_FRESH`) |
| **`TPV2` / `TPV3` + `T6_local` (`node_in`/`edge_in`)** | **Local-development dependency (OOD Overfitting Trap)** | `LIMITED` (OOD regressed on `DEV_FRESH`) | Rewires recipient `E1` biases (`17,040` params) | `0.983–0.984 IN`, crashes `0.5078 / 0.5898 FRESH` | `17,040` / `8.55 ms` | Negative result: memorizes `TRAIN`, breaks `B2` on unseen graphs |
| **`CTRL_PublicOnly_T5_mlp`** | **Blocked without donor (`S3a`+`T5` bypass control)** | `BLOCKED` | Zero donor `39:67` & `tp_edge` | `0.8867 / 0.9141 / 0.8945 / 0.5039` | `7,798` / `6.06 ms` | Proves bounded `T5` bridges require genuine donor TP computation |

---

## 2. Pre-FPI Scientific Implications (`Qualification = HOLD`)

1. **Standardize frozen-recipient seam translation over recipient weight fine-tuning:** Freezing `ORG-02`'s input projections and bridging via a low-parameter `TRAIN`-fitted teacher-state ridge projection (`1,514` params, zero task gradient updates!) matched or exceeded native performance across all 4 evaluation populations including `DEV_FRESH`, whereas `T6` local recipient tuning suffered severe `DEV_FRESH` overfitting (`-12.5 pp`).
2. **Enforce `S4 x S4` channel-group declarations & primitive-state contracts in Organ Registries:** Registering channel equivalence groups, positive-scale constraints (`T2` recomputation vs scaling), and centered singular spectra (`sv1/sv4`) predicts whether independent donors can plug in zero-shot vs require scale/bridge translation.
3. **Dynamical conjugacy (`eps_dyn -> 0`) is unnecessary for compositional FPI:** Independent organs trained under differing horizons (`R=2` vs `R=6`) and caps (`1x` vs `2x`) coexist productively at typed world-projection interfaces without matching step-by-step hidden recurrence trajectories.
4. **Preserve algebraic TP primitives alongside learned refinement:** Unlearned TP bilinear propagation supplies ~95% of `ORG-01`'s structural gain, while tiny learned parameter counts (`~4.5k`) supply the remaining `B1` completeness / `B4` upstream gate specialization (`0.945 -> 0.992`).
