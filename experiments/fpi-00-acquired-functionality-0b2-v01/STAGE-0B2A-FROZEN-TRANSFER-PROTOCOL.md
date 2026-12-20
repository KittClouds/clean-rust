# Stage 0B.2A — Frozen Learning-Mechanism Transfer Protocol (`DESIGN_ONLY`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (Parent Mechanism Evidence: `fpi-00-plastic-interface-0b-v01`)
- **Authorization:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)
- **Core Rule:** Evaluate the **exact untouched, frozen Stage `0B.1` checkpoints (`34` checkpoints across `s20261204`, `s20261205`; `W64` & `W32`)** strictly under the existing `E2-T_TYPED_PUBLIC_OBSERVATION` interface with **ZERO slow-parameter retraining, fine-tuning, or checkpoint modification** (verify `NC_07` SHA-256 parity before and after every arm).

---

## 1. Scientific Question

Using the preserved Stage `0B.1` checkpoints unchanged, does the learned online plasticity controller (`w_e`, `w_g`, normalized delta `P_t` dynamics) continue to provide selective, causally attributed gains when transferred to **fresh transition structures and shifted experience distributions** under the exact `E2-T` ABI — cleanly separating genuine structural/experience transfer from lexical surface novelty?

---

## 2. Disjoint Population & Factorial Shift Design (`DEV_CONFIRM_0B2A`)

Construct a brand-new `E2-T` evaluation population using `collect_reserved_prior_words` plus exclusion of **all** Stage `0A.3-T`, `0B.1 Pilot`, and `0B.1 Full` lexicons (`ZERO` vocabulary overlap). Organize `DEV_CONFIRM_0B2A` into `12` independent word-disjoint clusters (`c00..c11`), testing five **factorially separated** axes so structural, lexical, schedule, and correspondence shifts are never confounded:

| Axis | Arm / Slice Code | Controlled Change Relative to Stage `0B.1` (`T=64`, `G4` `2:3:3`, `split_offset=16`) | Purpose / Confound Eliminated |
|---|---|---|---|
| **Lexical-Only Control** | `A0_LEX_ONLY` | Same `8` Stage `0B.1` families, `split=16`, `G4` correspondence; fresh unseen `0B.2` cluster lexicons only. | Baseline invariance check: proves new surface tokens alone (`0B.2` vs `0B.1`) measure address invariance (`NC_09`), **NOT** novel-rule acquisition. |
| **Unseen Transition Graphs** | `A1_GRAPH_STRUCT` | New transition topologies absent from `DEV_TRAIN_0B1`: (i) **Markov 3-state non-reversible chain** (`A -> B -> C -> A` vs `RETURN` which only returns to `A`), (ii) **Asynchronous Multi-Switch Burst** (`3` switches spaced irregularly at `t in {10..50}`), (iii) **Hierarchical Context-Coupled Flip** (context `0` transition rate modulates context `1` distraction noise without breaking protected label constancy). | Tests whether `P_t`'s online delta law adapts to genuinely unseen temporal transition laws without retraining slow weights `theta, phi`. |
| **Experience Horizon & Regime Density** | `A2_EXPERIENCE_DIST` | Independently vary pre-switch depth `L_pre in {8, 24, 40}` and regime dwell density across matched `T=96`-step extended worlds and sparse-feedback worlds (varying observation density `p_obs in {0.25, 0.50, 0.75}`). | Isolates sensitivity to experience accumulation rate and `P_t` saturation (`P_max = 4.0` / decay `lambda_P = 0.02`) across longer/sparser rollouts. |
| **Delayed-Schedule Shift** | `A3_SCHED_FACTOR` | Factorial sweep over lag & phase: `DELAYED_LAG in {4, 8, 12}` crossed with `split_offset in {4, 16, 28}` (keeping `G4` `2:3:3` fixed and lexicons matched per world). | Isolates schedule generalization cleanly (eliminating Stage `0B.1` `DIAG_SHIFT_AUX` coupling to one fixed offset seed). |
| **Observation-Correspondence Shift** | `A4_CORR_FACTOR` | Held-out mixtures `(MATCH : MISMATCH : SWAP : NO_OBS)` beyond `G4`: `HIGH_SWAP (1:1:6)` and `HIGH_MISMATCH (1:6:1)` alongside `MATCH_ONLY`, holding transition graph and schedule constant. | Tests whether `PlasticCTM`'s observation-match gate `w_g` and normalized key `z_t` generalize under adversarial correspondence corruption. |

*Non-conflation guardrail:* Lexical novelty is held identical across paired slices (`A0` vs `A1..A4`) inside each cluster; never present `A0_LEX_ONLY` performance as rule generalization.

---

## 3. Preserved Reference & Checkpoint Roster (Zero Retraining)

Evaluate the full matched roster cleanly under identical public `E2-T` streams:
1. **Public Non-Neural References:** `B2_LatestAuthFeedback`, `B3_DecayedEvidence` (Stage `0B.1` locked `gamma=0.95, alpha_obs=0.5`), `B6b_KeyDeltaSGD` (Stage `0B.1` locked `lr=1.5, decay=0.02`), `B8_PublicBayesFilter`, and `PublicHistorySolver_Diag` (reference Bayes tracker under `E2-T` family prior — explicitly **not** claimed as an attainable ceiling under new `A1` topologies unless updated with exact `A1` transition priors, which Stage `0B.2A` includes as `PublicHistorySolver_0B2A_Prior`).
2. **Frozen Stage `0B.1` Neural Ladder (`W64` & `W32`, both seeds `s20261204`, `s20261205`):**
   - `StaticClassifier` (`W64`) & `Exact_B6_Frozen_Control` (`lr=0`) + `B6_OnlineReadout` (`lr=0.3, l2=0.0`)
   - `R0_Plain_GRU`, `R1_Addressable_Fixed_GRU`
   - `CTM_Base_T1`, `CTM_Base_T4`
   - `CMM_MDisabled_T4`, `CMM_Ctrl_T4`, `CMM_MatchedFixedP_T4` (`43,899` fixed / `43,995` total `W64`)
   - **`PlasticCTM_FastP_T4`** (`43,457` fixed + `96 M` + `512 P` = `44,065` `W64`)
3. **Mandatory Frozen-Checkpoint Plasticity Interventions on `DEV_CONFIRM_0B2A`:**
   - **Native Plasticity** (normal `P_t` update law active throughout `A0..A4`)
   - **`CI-01` Zero-P** (`P_t = 0`, all updates & decays bypassed bit-for-bit)
   - **`CI-02` Freeze-P** (freeze `P` cleanly at pre-switch step `t_freeze` and at first switch delivery, testing whether continued post-shift plasticity drives transfer on `A1` & `A2`)
   - **`CI-09b` Targeted `ctx0`-Only Plasticity Perturbation** (reconciling Stage `0B.1`: freeze/zero `ctx0` block only while keeping `ctx1` active, AND freeze `ctx1` block while keeping `ctx0` active, directly quantifying functional context isolation!)
   - **`CI-09` Lexical Address-Recoding Parity Check** (`max prob drift <= 1e-12` across token permutations)

---

## 4. Falsification & Interpretive Posture

- **Positive frozen mechanism transfer evidence (`0B.2A`)** requires `PlasticCTM_FastP_T4` to retain a consistent proper log-loss (`clipped_logloss`) and/or accuracy advantage over `CMM_Ctrl_T4`, `CMM_MatchedFixedP_T4`, `ZeroP`, and `Freeze-P` on `A1_GRAPH_STRUCT` and `A2_EXPERIENCE_DIST` across both seeds and `12` clusters — proving the plasticity law learned on `Stage 0B.1` generalizes beyond its training transition family without retraining.
- **No overclaim:** Even strong `0B.2A` performance tests *frozen-checkpoint generalization within the fixed `E2-T` episodic binary-context-entity schema*; testing whether experience acquires an explicit **input-output computational operation** disjoint from episodic support lookup is delegated cleanly to **Stage `0B.2B`**.
