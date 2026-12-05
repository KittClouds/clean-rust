# Rank and Information-Resolution Atlas (`FPI-SEAM-01`)

## 1. Exact GF(3) Oracle Baseline (`DEV_TUNE` Opened Populations)
- **Oracle Verification:** Vectorized exact uniform public-support posterior over all `243` `GF(3)^4 -> GF(3)` affine rules matches independent exhaustive Python enumeration within **`2.384e-7`** max absolute error across steps `(0, 2, 4, 8)`.
- **Analytical `30 B Exact GF(3)` / `972 B Exact Joint Bayes` on `Fresh_Canon_Full_108`:**
  - Step 4: `acc = 0.522569`, `cll = 0.775641 nats`, `kl_regret = 0.0`.
  - Step 8 (full rank 5): `acc = 1.000000`, `cll = 0.000000 nats`, `brier = 0.000000`, `kl_regret = 0.0`.
- **`Coupled_Witness_AB_54` (`Exact_Joint_Bayes_243` at step 4, rank 4):**
  - Correlated queries `q_corr`: `acc = 0.694444`, `cll = 0.549306`, `kl_regret = 0.0`.
  - Ambiguous queries `q_unr`: `acc = 0.388889`, `cll = 0.961286`, `kl_regret = 0.0`.

## 2. `PartialRank_Stratified_162` (Ranks `0..5`, `27 DEV_TUNE` Rules Each)
Mean compatibility count scales strictly as `3^(5 - r)`: `243.0` (`r=0`), `81.0` (`r=1`), `27.0` (`r=2`), `9.0` (`r=3`), `3.0` (`r=4`), `1.0` (`r=5`).

Two-seed mean (`acc / kl_regret / unr_mean_max_conf`) across tested neural arms:

| Arm | `r=0` (`243`) | `r=1` (`81`) | `r=2` (`27`) | `r=3` (`9`) | `r=4` (`3`) | `r=5` (`1`) |
|---|---|---|---|---|---|---|
| `F16` | `0.3449 / 0.0000 / 0.3333` | `0.3287 / 0.0000 / 0.3336` | `0.3333 / 0.0003 / 0.3353` | `0.3553 / 0.0157 / 0.3366` | `0.3507 / 0.2495 / 0.3369` | `0.3125 / 1.0984 / —` |
| `F0` | `0.3449 / 0.0000 / 0.3333` | `0.3241 / 0.0000 / 0.3337` | `0.3194 / 0.0004 / 0.3354` | `0.3275 / 0.0160 / 0.3366` | `0.3183 / 0.2488 / 0.3367` | `0.3252 / 1.1006 / —` |
| `J16` | `0.3449 / 0.0000 / 0.3333` | `0.2859 / 0.0000 / 0.3360` | `0.3113 / 0.0003 / 0.3408` | `0.3160 / 0.0173 / 0.3560` | `0.2894 / 0.2546 / 0.3559` | `0.3090 / 1.1101 / —` |
| `J0` | `0.3449 / 0.0000 / 0.3333` | `0.3090 / 0.0001 / 0.3369` | `0.3102 / 0.0003 / 0.3417` | `0.3056 / 0.0184 / 0.3609` | `0.2928 / 0.2558 / 0.3607` | `0.3009 / 1.1135 / —` |
| `Matched_M11` | `0.3380 / 0.0000 / 0.3337` | `0.3102 / 0.0004 / 0.3360` | `0.3287 / 0.0039 / 0.3436` | `0.3426 / 0.0457 / 0.3630` | `0.3299 / 0.2571 / 0.3562` | `0.3345 / 1.1020 / —` |

**Interpretation:**
- Low `kl_regret` at `r <= 2` (`<= 0.004`) does **not** reflect learned rank tracking; it occurs simply because the exact posterior itself is uniform (`1/3`) on almost all unseen queries when `rank <= 2`, and the models also remain stuck near uniform `[1/3, 1/3, 1/3]`.
- At `r = 5` (where exact oracle predicts deterministically with `0.0` CE), every fitted arm incurs full uniform regret (`~1.0984–1.1135 nats`) and chance accuracy (`0.3009–0.3345`).

## 3. `Coupled_Witness_AB_54` (Joint `Family J` vs Factorized `Family F`)
- **Gate 01 Mathematical Separation (`W3`, fixed target vectors):** Confirmed exact algebraic divergence between `J` (`J_p_y0 = 0.999667, NLL = 0.000333`) and `F` (`F_p_y0 = 0.333333, NLL = 1.098612`).
- **Trained Acquisition (`Gate 07`, 2-seed mean at step 4):**
  - `F16`: `corr_acc = 0.321759`, `corr_cll = 1.098674`, `corr_kl = 0.549349`
  - `J16`: `corr_acc = 0.293982`, `corr_cll = 1.101020`, `corr_kl = 0.551195`
  - `Matched_M11`: `corr_acc = 0.372685`, `corr_cll = 1.097689`, `corr_kl = 0.550184`
- Neither `J16` nor `J0` acquired the step-4 correlated joint rule posterior during the 300-update training run, so Gate 07 empirical separation on trained models stays null (`J16` actually slightly trails `F16` on canonical and coupled CLL).
