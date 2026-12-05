# Stage 0B.1 Plastic Transformation Anatomy (`P_t` Atlas)

- **Campaign:** `fpi-00-plastic-interface-0b-v01`
- **Target Architecture:** `PlasticCTM_FastP_T4_W64` (`43,457` fixed + `96 M_t` + `512 P_t`, `2x16x16` block-diagonal delta-rule fast weights)
- **Evaluated Split:** `DEV_CONFIRM` (`1,152` worlds = `73,728` events; `69,120` realized fast-weight update steps per seed on trainable worlds / feedback steps)

---

## 1. Global Update Telemetry & Contraction Guarantee

| Telemetry Metric (`W64`) | `s20261204` (`s0`) | `s20261205` (`s1`) | Interpretation |
|---|---|---|---|
| Realized updates / skipped | `69,120` / `0` | `69,120` / `0` | Update gate remains active without degenerate stall |
| Norm-clip hits (`rate`) | `33` (`0.000477` = `0.048%`) | `0` (`0.000000` = `0.0%`) | Learned stability inside Frobenius bound with near-zero clipping |
| Max contraction identity error | `7.2e-07` | `7.2e-07` | Exact float32 unit-key normalized contraction verified (`Lock 01`) |
| Normalized key `||z||` mean | `1.00000` | `1.00000` | Consistent source-time normalized key operand |
| Error vector `||e||` mean | `2.45419` | `2.63802` | Bounded non-trivial error-correcting delta updates |
| Realized `||Delta P_t||_F` mean / max | `0.58066` / `1.69817` | `0.53035` / `1.33436` | Smooth controlled plasticity without explosions |
| Mean `||P_t||_F` across rollout | `1.94211` | `1.84522` | Stable sub-bound operating regime |
| Consecutive update cosine alignment | `+0.04863` | `+0.06052` | Weak positive persistence; mostly orthogonal task/rule refinements |
| Step-63 effective rank (`mean ± std`) | `2.6462 ± 0.5229` | `2.5632 ± 0.5480` | Low-dimensional structured rank (~`2.56–2.65` out of `16`) |
| Step-63 spectral norm (`mean`) | `2.1575` | `2.1704` | Tight cross-seed spectral invariance |

---

## 2. Step-63 Singular Value Spectrum (`16`-dim Mean)

Both seeds organize `P_63` into the exact same sharp `3`-mode functional hierarchy followed by an exponential residual tail (`sigma_4..16 < 0.041`):

| Mode Index | `s20261204` (`sigma_i`) | `s20261205` (`sigma_i`) |
|---|---|---|
| `1` | `2.15753` | `2.17043` |
| `2` | `0.95633` | `0.84519` |
| `3` | `0.44809` | `0.39928` |
| `4` | `0.04065` | `0.03819` |
| `5` | `0.01903` | `0.01816` |
| `6` | `0.00889` | `0.00868` |
| `7` | `0.00415` | `0.00392` |
| `8` | `0.00177` | `0.00171` |
| `9` | `0.00066` | `0.00074` |
| `10` | `0.00023` | `0.00033` |
| `11` | `0.00009` | `0.00014` |
| `12` | `0.00004` | `0.00005` |
| `13` | `0.00001` | `0.00002` |
| `14` | `0.00000` | `0.00001` |
| `15`–`16` | `0.00000` | `0.00000` |

---

## 3. Experience Trajectory of `||P_t||_F` Across Tracks and Contexts

Across world age `t in {0, 12, 24, 36, 48, 63}`, `PlasticCTM` grows its fast transform continuously on active mutable rules while **plateauing early on the immutable protected `ctx1` regime**:

| Step `t` | `GLOBAL_RULE` (`s0` / `s1`) | Mutable `ctx0` (`s0` / `s1`) | Protected `ctx1` (`s0` / `s1`) |
|---|---|---|---|
| `0` | `0.1990` / `0.1683` | `0.2488` / `0.2020` | `0.2079` / `0.1696` |
| `12` | `1.2578` / `1.1347` | `1.4306` / `1.2258` | `1.4927` / `1.2807` |
| `24` | `1.7645` / `1.6886` | `1.8106` / `1.6567` | `1.8213` / `1.6521` |
| `36` | `2.1635` / `2.1182` | `2.0641` / `1.9211` | `1.8460` / `1.7882` |
| `48` | `2.4991` / `2.4137` | `2.3166` / `2.1822` | `1.9075` / `1.9143` |
| `63` | `2.7050` / `2.6423` | `2.4154` / `2.3337` | `1.9870` / `2.0350` |

Key structural observation: From step `24` to `63`, protected `ctx1` norm changes by only `+0.166` (`s0`) / `+0.383` (`s1`), whereas mutable `ctx0` grows `+0.605` / `+0.677` and `GLOBAL_RULE` grows `+0.941` / `+0.954`.

---

## 4. Regime-Family Stratification at Step `63`

Non-stationary families recruit significantly higher effective rank than stationary/decoupled regimes in both seeds:

| Regime Family | `eff_rank_63` (`s0` / `s1`) | `||P_63||_F` (`s0` / `s1`) |
|---|---|---|
| `STABLE` | `2.2089` / `2.1048` | `2.3607` / `2.4021` |
| `POISON_BURST` | `2.3327` / `2.2219` | `2.3389` / `2.3995` |
| `CONTRADICTORY_NOISE` | `2.5578` / `2.3767` | `2.4081` / `2.4789` |
| `TEMPORARY_RULE` | `2.6232` / `2.5514` | `2.4617` / `2.4007` |
| `SINGLE_SWITCH` | `2.7409` / `2.7147` | `2.3658` / `2.2976` |
| `RETURN` | `2.8007` / `2.7242` | `2.5646` / `2.4704` |
| `GRADUAL_DRIFT` | `2.8060` / `2.7430` | `2.4023` / `2.3078` |
| `CYCLIC` | **`3.0993` / `3.0691`** | **`2.7227` / `2.5497`** |

This aligns monotonically with `DEV_CONFIRM` performance: `CYCLIC` and `RETURN` exhibit both the highest effective `P_63` rank (`3.07–3.10`, `2.72–2.80`) and the largest empirical gains of `PlasticCTM` over `CMM_Ctrl`/`CMM_MatchedFixedP` (`+2.6 to +3.7 pp` in `CYCLIC`).
