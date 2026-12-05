# Stage 0B.1 Reference Frontier Atlas

- **Campaign:** `fpi-00-plastic-interface-0b-v01`
- **Authorization:** `FULL_DEVELOPMENTAL_EXPERIMENT` (Stage `0B.1` only)
- **Qualification:** `HOLD` (no `QUAL`/`EVAL` contact; no autonomous authority; no canonical promotion)
- **Evaluated Confirm Split:** `DEV_CONFIRM` (`1,152` worlds = `73,728` events across `12` clusters `dev_confirm_0b_c00`..`c11`)
- **Prior Stage 0B.1 `DEV_TUNE` Lock:** All heuristic/online hyperparameters (`B3`, `B6`, `B6b`) and all `34` neural checkpoints were frozen in `PLASTICITY-SELECTION-LEDGER.jsonl` before opening `DEV_CONFIRM`.

---

## 1. Frozen Hyperparameter Selection on `DEV_TUNE` (`Gate03_Tune_All`)

| Baseline | Grid Searched | Selected Parameters | `DEV_TUNE` Tie Acc | `DEV_TUNE` Clipped NLL | `DEV_TUNE` Brier | `DEV_TUNE` ECE |
|---|---|---|---|---|---|---|
| `B3_DecayedEvidence` | `gamma in {0.7, 0.85, 0.95}`, `alpha_obs in {0.0, 0.25, 0.5}` | `gamma=0.95, alpha_obs=0.5` | `0.79215` | `0.47998` | `0.24928` | `0.05270` |
| `B6_OnlineReadout` (`W64`) | `lr in {0.3, 0.8, 1.5}`, `l2 in {0.0, 0.0001}` | `lr=0.3, l2=0.0` | `0.72392` | `0.70656` | `0.39835` | `0.07620` |
| `B6b_KeyDeltaSGD` | `lr in {0.8, 1.5, 2.5}`, `decay in {0.02, 0.05, 0.1}` | `lr=1.5, decay=0.02` | `0.79171` | `0.51246` | `0.26425` | `0.05769` |

Notes on `DEV_TUNE` trade-offs:
- In `B3`, `(0.85, 0.25)` achieved slightly higher raw tune accuracy (`0.79510`) but worse clipped log-loss (`0.51017`) and ECE (`0.11881`); `(0.95, 0.5)` minimized `DEV_TUNE` clipped log-loss (`0.47998`).
- In `B6`, higher learning rates (`0.8`, `1.5`) sharply degraded both log-loss (`0.80099`, `1.19320`) and accuracy (`0.72207`, `0.70825`) on the shared-trunk linear head, so `lr=0.3, l2=0.0` minimized log-loss (`0.70656`).
- In `B6b`, `lr=1.5, decay=0.02` achieved the lowest clipped log-loss (`0.51246`).

---

## 2. Public Reference Frontier on `DEV_CONFIRM` (`1,152` Worlds / `73,728` Events)

| Model / Reference | Tie Acc | Forced Acc | Clipped NLL | Brier | ECE (10-bin) | IMM Acc / NLL | DELAYED8 Acc / NLL | GLOBAL Acc / NLL | CONTEXT Acc / NLL | CPU (s) |
|---|---|---|---|---|---|---|---|---|---|---|
| `StaticClassifier_W64_s20261204` | `0.44634` | `0.44634` | `0.99061` | `0.59391` | `0.02120` | `0.45171` / — | `0.44097` / — | `0.53309` / — | `0.35959` / — | — |
| `Exact_B6_Frozen_Control_s20261204` (`lr=0`) | `0.44634` | `0.44634` | `0.99061` | `0.59391` | `0.02120` | `0.45171` / — | `0.44097` / — | `0.53309` / — | `0.35959` / — | — |
| `StaticClassifier_W64_s20261205` | `0.44822` | `0.44822` | `0.98980` | `0.59350` | `0.02134` | `0.45215` / — | `0.44428` / — | `0.53871` / — | `0.35772` / — | — |
| `B6_OnlineReadout_W64_s20261204` | `0.72396` | `0.72396` | `0.70413` | `0.39766` | `0.07632` | `0.73343` / `0.69141` | `0.71449` / `0.71684` | `0.76525` / `0.62912` | `0.68267` / `0.77914` | `21.953` |
| `B6_OnlineReadout_W64_s20261205` | `0.72580` | `0.72580` | `0.71283` | `0.39969` | `0.08361` | `0.73386` / — | `0.71775` / — | `0.77105` / — | `0.68056` / — | `21.734` |
| `B2_LatestAuthFeedback` | `0.74714` | `0.79909` | `2.83179` | `0.29692` | `0.09651` | `0.79319` / `2.39794` | `0.70109` / `3.26564` | `0.71503` / `3.71527` | `0.77924` / `1.94831` | `8.172` |
| `B6b_KeyDeltaSGD_lr1.5_dec0.02` | `0.79347` | `0.82895` | `0.51079` | `0.26279` | `0.05926` | `0.82514` / `0.44667` | `0.76180` / `0.57491` | `0.76115` / `0.59681` | `0.82579` / `0.42478` | `9.578` |
| `B3_DecayedEvidence_g0.95_a0.5` | `0.79395` | `0.82943` | `0.47699` | `0.24746` | `0.05262` | `0.81776` / `0.43262` | `0.77013` / `0.52137` | `0.76161` / `0.57029` | `0.82628` / `0.38370` | `9.406` |
| `B8_PublicBayesFilter` | `0.82808` | `0.86357` | `0.47949` | `0.23740` | `0.18023` | `0.86656` / `0.40967` | `0.78961` / `0.54931` | `0.81654` / `0.49447` | `0.83963` / `0.46451` | `20.922` |
| `PublicHistorySolver_Diag` (ceiling) | `0.96239` | `0.96387` | `0.08378` | `0.05045` | `0.00298` | `0.97534` / `0.05063` | `0.94944` / `0.11693` | `0.97526` / `0.07182` | `0.94952` / `0.09573` | `15.656` |

> `B2` exhibits `raw_logloss_inf_count = 7,097` (`9.626%` zero-probability catastrophe on rule transitions); all probabilistic baselines (`B3`, `B6`, `B6b`, `B8`, `PublicHistorySolver_Diag`) and neural arms have `0` infinite log-loss events.

---

## 3. Correspondence, Diagnostic, and Family Breakdown for Reference Baselines

| Reference | `NO_OBS` | `MATCH` | `MISMATCH` | `SWAP` | `ctx1_late` | `ctx0_late` | `sup_changed` | `poison_d8` | `recov_7/8` (`passed/1152`) |
|---|---|---|---|---|---|---|---|---|---|
| `StaticClassifier_W64_s20261204` | `0.32700` | `0.91676` | `0.62702` | `0.53856` | `0.36592` | `0.35086` | `0.48113` | `0.46925` | `0.07986` (`92`) |
| `B6_OnlineReadout_W64_s20261204` | `0.68610` | `0.88367` | `0.79237` | `0.73514` | `0.94082` | `0.72800` | `0.42519` | `0.64683` | `0.57639` (`664`) |
| `B2_LatestAuthFeedback` | `0.73264` | `0.76412` | `0.77463` | `0.77966` | `1.00000` | `0.81523` | `0.51212` | `0.98611` | `0.62500` (`720`) |
| `B6b_KeyDeltaSGD_lr1.5_dec0.02` | `0.77757` | `0.90860` | `0.79773` | `0.79046` | `1.00000` | `0.81360` | `0.46001` | `0.99107` | `0.61806` (`712`) |
| `B3_DecayedEvidence_g0.95_a0.5` | `0.78010` | `0.90229` | `0.79598` | `0.78758` | `1.00000` | `0.81914` | `0.36432` | `0.98016` | `0.62153` (`716`) |
| `B8_PublicBayesFilter` | `0.81453` | `0.93907` | `0.83105` | `0.81760` | `0.99967` | `0.88269` | `0.69735` | `0.76786` | `0.66406` (`765`) |
| `PublicHistorySolver_Diag` | `0.95739` | `0.99092` | `0.96864` | `0.96165` | `1.00000` | `0.96730` | `0.89919` | `1.00000` | `0.89149` (`1027`) |

By regime family (`tie_aware_acc`):

| Reference | `STABLE` | `SINGLE_SWITCH` | `RETURN` | `CYCLIC` | `GRADUAL_DRIFT` | `TEMP_RULE` | `CONTRA_NOISE` | `POISON_BURST` |
|---|---|---|---|---|---|---|---|---|
| `B2_LatestAuthFeedback` | `0.84549` | `0.72786` | `0.67849` | `0.56456` | `0.73036` | `0.75271` | `0.84516` | `0.83247` |
| `B3_DecayedEvidence` | `0.89638` | `0.71625` | `0.77550` | `0.65636` | `0.71094` | `0.84342` | `0.86990` | `0.88281` |
| `B6b_KeyDeltaSGD` | `0.89638` | `0.75716` | `0.73926` | `0.61827` | `0.75705` | `0.82378` | `0.87033` | `0.88553` |
| `B8_PublicBayesFilter` | `0.89638` | `0.83507` | `0.79590` | `0.74208` | `0.81662` | `0.83322` | `0.86806` | `0.83735` |
| `PublicHistorySolver_Diag` | `0.98470` | `0.97059` | `0.95117` | `0.94694` | `0.95182` | `0.96105` | `0.94770` | `0.98513` |

---

## 4. Benchmark Standing Against Best Heuristic Reference (`B8_PublicBayesFilter`)

Both widths of `PlasticCTM_FastP_T4` exceed the best public non-neural adaptive baseline (`B8_PublicBayesFilter`, `0.82808` acc, `0.47949` clipped NLL) across all 12 `DEV_CONFIRM` clusters in both seeds (`W64` by `+6.89` to `+7.29 pp` and `-0.186` to `-0.196` nats; `W32` by `+5.29` to `+5.70 pp` and `-0.151` to `-0.154` nats). Even `CMM_Ctrl_T4` and `R1_Addressable_Fixed_GRU` exceed `B8` on overall accuracy and log-loss (`0.887` and `0.855` acc), confirming that the neural architectural frontier lies decisively above all conventional online/Bayesian key-evidence heuristics on the public interface, while remaining `6.1–6.5 pp` below the full causal history ceiling `PublicHistorySolver_Diag` (`0.96239` acc, `0.08378` NLL).
