# Stage 0B.1 Reconciliation Report (Non-Retrospective Technical Audit)

- **Scope:** Reconciles every technical, numerical, naming, procedural, and resource-accounting item identified in Scientist 1's independent review (`note_9ee822f456614344`) across Stage `0B.1` (`fpi-00-plastic-interface-0b-v01`).
- **Non-Retrospective Preservation Lock:** Zero Stage `0B.1` checkpoints, `eval_cache` outputs, selection ledgers, historical predictions, or `STAGE-0B1-DISPOSITION.json` verdicts are edited or overwritten. Pilot `SCIENTIST-HANDOFF.md` (`ae032bea...`) and all Stage `0B.1` artifacts stay byte-identical.

---

## 1. Fixed-Transformation Parameter & Active-Element Census Reconciliation

Scientist 1 identified a `442`-element conflict between `MATCHED-ARCHITECTURE-ATLAS.md` Section 1 (`43,457` fixed reported for `CMM_MatchedFixedP_T4_W64`) and Gate `00` (`43,899` fixed / `43,995` total). Direct inspection of `fpi_0b1_models.py`, `fpi_0b1_full_models.py`, and the saved `.pt` state dicts on disk resolves this exactly:

| Architecture (`W64` / `W32`) | Fixed Trainable Elements (`.pt` State Dict) | Retained Slow Associative `M_t` (Allocated / Active in Forward) | Mutable Fast `P_t` Elements | Total Accounted Elements (`fixed + M + P`) | Delta vs `PlasticCTM_FastP` Total |
|---|---|---|---|---|---|
| `StaticClassifier` (`W64`) | `6,467` | `0` | `0` | `6,467` | `-37,598` |
| `R0_Plain_GRU` (`W64` / `W32`) | `35,619` / `11,715` | `0` | `0` | `35,619` / `11,715` | `-8,446` / `-5,118` |
| `R1_Addressable_Fixed_GRU` (`W64` / `W32`) | `35,619` / `11,715` | `0` | `0` | `35,619` / `11,715` | `-8,446` / `-5,118` |
| `CTM_Base_T1` & `CTM_Base_T4` (`W64` / `W32`) | `41,931` / `15,211` | `0` | `0` | `41,931` / `15,211` | `-2,134` / `-1,622` |
| `CMM_MDisabled_T4` (`W64` / `W32`) | `43,387` / `16,155` | `0` (`M` disabled) | `0` | `43,387` / `16,155` | `-678` / `-678` |
| `CMM_Ctrl_T4` (`W64` / `W32`) | `43,387` / `16,155` | `96` (`64` payload + `32` meta; `72` active) | `0` | `43,483` / `16,251` | `-582` / `-582` |
| **`CMM_MatchedFixedP_T4`** (`W64` / `W32`) | **`43,899` / `16,667`** (`+512 fixed_P`) | `96` (`64` payload + `32` meta; `72` active) | `0` (`fixed_P` is trainable slow `theta`) | **`43,995` / `16,763`** | **`-70` / `-70`** |
| **`PlasticCTM_FastP_T4`** (`W64` / `W32`) | **`43,457` / `16,225`** (`+70 w_e/w_g`) | `96` (`64` payload + `32` meta; `72` active) | `512` (`2x16x16`) | **`44,065` / `16,833`** | `0` |

**Exact Reconciliation:**
1. **`442` fixed discrepancy (`43,899 - 43,457 = 442`):** `MATCHED-ARCHITECTURE-ATLAS.md` accidentally copied `43,457` (`PlasticCTM`'s fixed count: `43,387` core + `48+16` `w_e` + `5+1` `w_g`) onto `CMM_MatchedFixedP_T4_W64`. In reality, `CMM_MatchedFixedP` adds `512` fixed `fixed_P[2,16,16]` weights to `43,387` (`= 43,899`), while omitting `w_e` & `w_g` (`70` params).
2. **`70`-element total difference (`43,995` vs `44,065`):** `CMM_MatchedFixedP` matches the `512`-element `P` matrix as static parameters (`43,899 + 96 M = 43,995`), leaving `70` fewer total elements than `PlasticCTM_FastP` (`43,457 + 96 M + 512 P = 44,065`) because `CMM_MatchedFixedP` needs no `w_e`/`w_g` plasticity controller. Note also that `M_meta` (`[8, 4] = 32` elements) allocates `4` metadata floats per slot while `UnifiedCMMCtrlW64` actively writes only `[:, :, 0]` (`8` floats + `64` payload = `72` active `M` floats) and `PlasticCTM` writes `[:, :, 0..2]` (`88` active floats).
3. **Correction on `W32` `CMM_MatchedFixedP`:** In `W32`, `CMM_MatchedFixedP` achieved `0.87183` (`s0`) / `0.87127` (`s1`) vs `CMM_Ctrl` `0.86461` / `0.87059` (`+0.722 pp` / `+0.068 pp`, NLL `-0.01524` in `s0`, `+0.00136` in `s1`). Stage `0B.1` atlas prose stating "zero benefit" holds only for `W64` (`+0.033 pp` / `-0.479 pp`), NOT universally across `W32` `s0`.

---

## 2. Confirmation Retry Chronology, First-Attempt Exposure, and RAM Guard

1. **Pre-`Gate03` Host RAM Pause (`Pause_Preserved_Host_RAM_Transient_681.52MiB`):**
   - All `34/34` `DEV_TRAIN` subprocesses finished cleanly at `cum_cpu = 7,367.501 s` (`Train_StaticClassifier_W64_s20261205`).
   - Prior to spawning `Gate03_Tune_All`, the supervisor check in `run_fpi_0b1_experiment.py` line `1083` (`assert ram["avail_mib"] >= 2048`) detected host available RAM transiently below `2,048 MiB` (`681.52 MiB` system-wide background load) and halted **idle pre-spawn** (`0.0 s` wasted CPU). No checkpoint or process was running when paused. Once host available RAM returned to `10,430.61 MiB`, `--phase resume_tune_and_freeze` resumed from the `34` saved train JSON receipts, ran `Gate03_Tune_All` (`344.453 s` CPU / `330.851 s` wall), and froze `PLASTICITY-SELECTION-LEDGER.jsonl` (`cum_cpu = 7,711.97 s`).
2. **Gate `04` Locked Retry (`Gate04_Aborted_Attempt_TelemetryKeyError`):**
   - Attempt #1 (`--phase gate04_confirm --include-w32`) ran in-memory `DEV_CONFIRM` & CI passes until crashing with a Python `KeyError` during post-eval telemetry assembly at `~305.0 s` elapsed.
   - **First-attempt output exposure:** Attempt #1 crashed *before* writing `gate04_full.json` (lines `1059` was never reached; `eval_cache/` holds only `gate03_tune.json` at `mtime 1796219370` and retry #2's `gate04_full.json` at `mtime 1796220216`) and before printing the summary block (`line 1060`).
   - **No outcome-dependent changes:** Only the crashing telemetry lookup key was fixed; all `34` model checkpoints (`PLASTICITY-SELECTION-LEDGER.jsonl` SHAs) and `DEV_TUNE` hyperparameters (`B3=(0.95,0.5)`, `B6=(0.3,0.0)`, `B6b=(1.5,0.02)`) remained identically locked.
   - **Conservative CPU accounting:** Attempt #1's full `305.0 s` was added cleanly (`7,711.97 -> 8,016.97 s`) before retry #2 completed (`653.875 s` CPU / `507.787 s` supervisor wall, `total = 8,670.845 / 10,800.0 s`).
   - **Honest labeling:** Stage `0B.1` Gate `04` is therefore documented as a **locked-checkpoint confirm retry with conservatively billed aborted first attempt (`+305.0 s`)**, not an uninterrupted single-process execution.

---

## 3. Actual Per-Arm Lifecycle Computational Costs (`W64` & `W32`)

Combining `FULL-LIFECYCLE-RESOURCE-LEDGER.jsonl` (`DEV_TRAIN`) and `gate04_full.json` (`eval_timings` on `DEV_CONFIRM`, excluding shared `CI-01..10` probe loops inside Gate 04's `653.875 s` total):

| Architecture / Baseline | Width | Seed `20261204` (`s0`) Train CPU (Wall) | Seed `20261205` (`s1`) Train CPU (Wall) | `DEV_CONFIRM` Eval CPU (`s0` / `s1` or det.) | Combined Per-Arm 2-Seed Lifecycle CPU |
|---|---|---|---|---|---|
| `B2_LatestAuthFeedback` | — | `0.000` (non-trained) | — | `8.172 s` (`wall 8.336 s`) | `8.172 s` (+ tune share) |
| `B3_DecayedEvidence_g0.95_a0.5` | — | `0.000` (tuned on `DEV_TUNE`) | — | `9.406 s` (`wall 9.563 s`) | `9.406 s` (+ tune grid share) |
| `B6b_KeyDeltaSGD_lr1.5_dec0.02` | — | `0.000` (tuned on `DEV_TUNE`) | — | `9.578 s` (`wall 9.909 s`) | `9.578 s` (+ tune grid share) |
| `B8_PublicBayesFilter` | — | `0.000` | — | `20.922 s` (`wall 21.342 s`) | `20.922 s` |
| `PublicHistorySolver_Diag` | — | `0.000` | — | `15.656 s` (`wall 16.095 s`) | `15.656 s` |
| `StaticClassifier` / `B6_Online` | `W64` | `5.250 s` (`5.094 s`) | `5.250 s` (`4.880 s`) | `Static` unlogged (~ms) / `B6` `21.953 / 21.734 s` | `10.500 s` (`Static`) + `43.687 s` (`B6`) |
| `R0_Plain_GRU` | `W64` | `67.875 s` (`37.173 s`) | `68.562 s` (`37.189 s`) | `0.719 s` / `0.688 s` | `137.844 s` |
| `R0_Plain_GRU` | `W32` | `65.000 s` (`36.685 s`) | `67.594 s` (`36.985 s`) | `0.531 s` / `0.547 s` | `133.672 s` |
| `R1_Addressable_Fixed_GRU` | `W64` | `104.797 s` (`55.370 s`) | `105.203 s` (`55.285 s`) | `1.109 s` / `1.109 s` | `212.218 s` |
| `R1_Addressable_Fixed_GRU` | `W32` | `106.891 s` (`57.228 s`) | `105.844 s` (`56.908 s`) | `0.891 s` / `0.906 s` | `214.532 s` |
| `CTM_Base_T1` | `W64` | `75.062 s` (`40.135 s`) | `77.828 s` (`42.459 s`) | `0.859 s` / `0.812 s` | `154.561 s` |
| `CTM_Base_T1` | `W32` | `75.422 s` (`40.588 s`) | `73.984 s` (`39.950 s`) | `0.688 s` / `0.719 s` | `150.813 s` |
| `CTM_Base_T4` | `W64` | `182.188 s` (`97.303 s`) | `173.234 s` (`89.692 s`) | `2.016 s` / `1.906 s` | `359.344 s` |
| `CTM_Base_T4` | `W32` | `173.219 s` (`101.173 s`) | `162.797 s` (`85.200 s`) | `1.547 s` / `1.531 s` | `339.094 s` |
| `CMM_MDisabled_T4` | `W64` | `197.266 s` (`102.552 s`) | `194.891 s` (`101.248 s`) | `2.391 s` / `2.422 s` | `396.970 s` |
| `CMM_MDisabled_T4` | `W32` | `193.375 s` (`102.207 s`) | `198.016 s` (`129.963 s`) | `2.000 s` / `2.000 s` | `395.391 s` |
| `CMM_Ctrl_T4` | `W64` | `247.891 s` (`130.708 s`) | `269.641 s` (`139.649 s`) | `2.938 s` / `2.953 s` | `523.423 s` |
| `CMM_Ctrl_T4` | `W32` | `252.812 s` (`141.214 s`) | `245.562 s` (`128.077 s`) | `2.500 s` / `2.453 s` | `503.327 s` |
| `CMM_MatchedFixedP_T4` | `W64` | `378.172 s` (`198.222 s`) | `374.781 s` (`195.324 s`) | `3.344 s` / `3.438 s` | `759.735 s` |
| `CMM_MatchedFixedP_T4` | `W32` | `379.297 s` (`240.177 s`) | `351.812 s` (`188.085 s`) | `2.891 s` / `3.000 s` | `737.000 s` |
| **`PlasticCTM_FastP_T4`** | `W64` | **`546.797 s`** (`280.450 s`) | **`555.016 s`** (`286.844 s`) | **`8.000 s` / `7.703 s`** | **`1,117.516 s`** (`~2.14x` `CMM_Ctrl`) |
| **`PlasticCTM_FastP_T4`** | `W32` | **`572.469 s`** (`294.052 s`) | **`575.609 s`** (`295.425 s`) | **`7.547 s` / `7.406 s`** | **`1,163.031 s`** (`~2.31x` `CMM_Ctrl`) |

*Note:* Stage `0B.1` makes **no cost-superiority claim**: `PlasticCTM_FastP_T4` requires ~`2.1x–2.3x` the CPU lifecycle cost of `CMM_Ctrl` and ~`1.5x` that of `CMM_MatchedFixedP`. Shared `Gate03_Tune_All` (`344.453 s`) covered heuristic grids (`B3`, `B6`, `B6b`) plus all `34` neural `DEV_TUNE` validations.

---

## 4. Effective-Rank Definition & Spectral Interpretation Caveat

- **Exact Implementation (`fpi_0b1_models.py` lines `46–57`):**
  ```text
  p_i = sigma_i / sum_j sigma_j   (L1-normalized singular values, NOT squared energy)
  eff_rank(P_63) = exp(- sum_i p_i * log(p_i))
  ```
- **Caveats Reconciled:**
  1. `eff_rank_step63` (`2.6462 ± 0.5229` `s0`, `2.5632 ± 0.5480` `s1`) is the Shannon perplexity over **normalized linear singular values $\sigma_i$**, averaged across `1,152 worlds x 2 blocks = 2,304` `16x16` blocks per seed. Because `L1` normalization down-weights tail energy less sharply than `L2` ($\sigma_i^2$), energy-based effective rank (`exp(H(sigma_i^2 / sum sigma_j^2))`) is smaller than linear Shannon rank, and computing squared ratios of the *mean* singular spectrum (`>99.96%` top-3 squared energy ratio) does not equal the mean per-world energy fraction nor prove rank-3 sufficiency under downstream nonlinearities.
  2. Concentration into top modes can partly reflect `3`-class output geometry (`e_post` driven by `3`-dim prediction error `delta_err`, `rank <= 3` per update before decay/nonlinearity mix) rather than semantic rule abstraction. Both linear (`eff_rank_1`) and squared-energy (`eff_rank_2`) metrics will be reported per block cleanly in Stage `0B.2`.

---

## 5. `CI-06` Intervention Naming & Causal Intervention Limitations (`CI-07`, `CI-09`, `CI-10`)

| Protocol ID | Contract Name (`CAUSAL-INTERVENTION-CONTRACT.md`) | Informal Atlas Drift (`CAUSAL-INTERVENTION-ATLAS.md`) | Reconciled Designation & Scope Caveats |
|---|---|---|---|
| **`CI-06`** | **Matched Fixed-Transformation Retraining** (`CMM_MatchedFixedP_T4`) | Mislabelled `P_t` structural anatomy as `CI-06` | **`CI-06` strictly refers to independently trained `CMM_MatchedFixedP_T4`**. Structural `P_t` telemetry (`p_anatomy_atlas`) is separately designated **`ANAT-01` (`P_t` Structural Anatomy)** — original `CI-06` findings are preserved intact. |
| **`CI-07`** | **Paired Delayed-Feedback Delivery Counterfactual** (`steps 33..40`, `192` `DELAYED8` worlds, `s0` only) | Summarized sham drop without flagging `genuine <= withhold` | **`CI-07` produced a NULL marginal source-key result for the single `t=32` feedback item (`genuine 0.73030` vs `withhold 0.73333`, `-0.30 pp`; `overall 0.75391 == 0.75391`)**. Why: later feedback events `t=33..40` still delivered genuine `M`, `h`, and `P` updates across both `genuine` and `withhold`, confounding `t=32` `P`-only delivery credit (`genuine 0.99740 > withhold 0.98698` on `ctx1` also reflects `M` + `h` + `P`, not `P`-only). |
| **`CI-09`** | **Address Recoding & Selective Context Isolation** | Equated `PlasticCTM vs ZeroP` KL/TV with selective context protection | `CI-09` compared full plasticity against **global `ZeroP`** (`CI-01`, all contexts `P=0`), NOT a targeted **`ctx0`-only plasticity ablation leaving `ctx1` untouched**. Thus `KL=0.1597/0.1590`, `TV=0.1397/0.1432`, `max_prob_shift=0.981/0.909` measure global `P` effect rather than zero cross-context leakage (`R1` also hit `ctx1_late = 0.99740/0.99762`). Stage `0B.2` mandates explicit `ctx0`-only perturbation & recoding parity receipts (`<=1e-12`). |
| **`CI-10`** | **Matched First-Encounter vs Return** (`s0` only) | Presented `+0.03559` slope (`RETURN 8..15` vs `SINGLE_SWITCH 8..15`) as general return uplift | Reconciled as exploratory single-seed slice (`s20261204` only, missing `s1` and 12-cluster CIs): matched only by `off in 0..7, 8..15` after first switch (`SINGLE_SWITCH`) vs first return (`RETURN`), not exact world history depth; note `B8_PublicBayesFilter` (`0.95226`) exceeded `PlasticCTM` (`0.91319`) on `return_8_15`, proving fast weights still lag exact Bayesian return inference here. |
