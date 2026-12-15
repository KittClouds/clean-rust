# STAGE-0B-PREREQUISITE-RECONCILIATION · `fpi-00-plastic-interface-0b-v01`

**Campaign:** `fpi-00-plastic-interface-0b-v01`  
**Posture:** `DESIGN_ONLY` · `Qualification: HOLD`  
**Rule:** Reconcile all nine Stage `0A.3-T` methodological items rigorously prior to any Stage `0B` execution. Stage `0A.3-T` historical records and metrics remain 100% unmodified (`preserved unchanged`).

---

## Immutable Stage `0A.3-T` Baseline Evidence Checksums
- [`STAGE-0A3T-DISPOSITION.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-frontier-0a3t-v01/STAGE-0A3T-DISPOSITION.json): `20e56d294023de37f80733b47403501560d638209f1455ba49446bcf6750226c`
- [`SCIENTIST-HANDOFF.md`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-frontier-0a3t-v01/SCIENTIST-HANDOFF.md): `49b8e59da7bdb438d4828f95d6f3322c21d14b41052f9ad4d059fe5a6deb9108`
- [`PARSER-AND-TRUTH-PARITY-RECEIPTS.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-frontier-0a3t-v01/PARSER-AND-TRUTH-PARITY-RECEIPTS.json): `6173655416edf696981246c32eb0191623d3ee7cae90ef003504987233d1a127`
- [`FRESH-ADAPTIVE-WORLD-MANIFEST.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-frontier-0a3t-v01/FRESH-ADAPTIVE-WORLD-MANIFEST.json): `d0cc0053c6906c317a0e4f0e6b83402f0304d70be9b8ed20b2db69ea782ea809`
- [`DELAYED-FEEDBACK-RECEIPTS.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-frontier-0a3t-v01/DELAYED-FEEDBACK-RECEIPTS.json): `f0f5aa4add8092ddbfb29f01acbcb3619a7d7d64bed5467247686f1169edfc88`
- [`BASELINE-SELECTION-LEDGER.jsonl`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-frontier-0a3t-v01/BASELINE-SELECTION-LEDGER.jsonl): `d37dbf9402d3a176c727b3f85dbc295a72114a80b7ea4e7d3e92bdf0871318d2`

---

## 1. Theoretical vs. Actually Reachable Content-State Cardinality
- **Reconciliation:** Stage `0A.3-T` `NC_17` recorded `theoretical_full_8key_states = 3^8 = 6,561` (the full combinatorial ternary lattice of 8 independent keys). Under the declared generator state law `compute_world_state(track, phase, label_rotation)`:
  - Actually reachable distinct **generator states:** **`12`** (`3` under `GLOBAL_RULE`, `9` under `CONTEXT_BOUND`).
  - Actually reachable distinct **world-local first-occurrence recoded 8-tuples** across all `(ctx_perm, ent_perm)` recodings: **`21`**.
  - Wait-state semantics in `B8_PublicBayesFilter`: `B8` allocates `9` latent HMM `(coupling x phase)` beliefs plus an `8 x 3` per-key Dirichlet table (which parameterizes a continuous simplex capable of tracking up to `3^8` arbitrary key assignments if observed, rather than quotienting down to `12`/`21` structural rules — explaining `+13.59 pp` gap vs `PublicHistorySolver_Diag`, whose `960` priors leverage the true 12-state algebraic rules).
- **Stage `0B` Lock:** Report BOTH theoretical full-lattice capacity (`3^8 = 6,561`) AND exact reachable relational state count (`12` generator / `21` local recodings) explicitly in Gate 00 audit.

## 2. Strict vs. Forced-Choice Accuracy (`B8` vs `B7_GRU_W64`)
- **Reconciliation:** On `DEV_CONFIRM` (`73,728` events):
  - `B8_PublicBayesFilter`: strict `0.82720`, forced-choice `0.86224`, ties `0.10579`, cll `0.47967`, Brier `0.23761`.
  - `B7_GRU_W64_seed20261202`: strict `0.82811`, forced-choice `0.82811`, ties `0.0`, cll `0.42972`, Brier `0.23798`.
  - `B7_GRU_W64_seed20261203`: strict `0.83047`, forced-choice `0.83047`, ties `0.0`, cll `0.42960`, Brier `0.23670`.
  - The `+0.000909` (`[-0.001493, +0.003134]`) difference on seed `20261202` tie-aware accuracy is **statistical non-significance, NOT equivalence**, and under **forced-choice accuracy `B8` leads both GRU seeds (`+3.41 pp` vs `s0`, `+3.18 pp` vs `s1`)**.
- **Stage `0B` Lock:** Always report strict tie-aware accuracy, forced-choice accuracy, tie rate, and both per-seed estimates separately without claiming equivalence.

## 3. Calibration and Tie-Handling Conventions
- **Reconciliation:** In Stage `0A.3-T`, `A0_Stateless_Uniform` and `A0_Stateless_TrainPrior` shared **identical** clipped log-loss (`1.20781`) and Brier (`0.62337`), yet `ece_10bin_tie_aware` diverged **`0.31169` vs `0.00793`** because symmetric `[1/3,1/3,1/3]` carries `max_conf = 0.3333` while strict tie-aware scoring assigns `0` hit credit to ties (whereas `ece_10bin_forced` for both was calibrated: `0.00783` vs `0.00793`).
- **Stage `0B` Lock:** Never use `ece_10bin_tie_aware` across tying arms as calibration evidence. Report **calibrated `ece_10bin_forced`** (verifying probability simplex calibration), **`tie_aware` abstention-excluded coverage-vs-accuracy selective risk** (`accuracy on non-tied events` + `tie rate`), AND `NC_08` near-tie perturbation stability + zero-plasticity `eta = 0` parity (`<= 1e-5` under identical checkpoint).

## 4. Exact `B6` Feature, Initialization, and Parameter Contract
- **Reconciliation of `Stage 0A.3-T` accounting:**
  - `StaticClassifierArm`: `32->64->64->3` MLP = `2,112 + 4,160 + 195 = 6,467` fixed params.
  - `B6OnlineReadoutArm`: shared trunk (`2,112 + 4,160 = 6,272`) + fast linear readout `(3 x (64 + 8) = 216` weights + **`3` fast biases** `fast_b`) = **`6,491` effective params** (`Stage 0A.3-T` logged `6,488` because `len(fast_b)=3` was updated online at `lr` without adding `+3` to `self.param_count`!).
  - Furthermore, `B6`'s fast feature `phi_t = [enc(x_t); onehot(qry_addr)]` used the stored `source_handle` representation from `observe` without comparing source-trace reuse vs feature recomputation or logging an exact **`lr=0` frozen `B6` control** (`Static + 0-lr` check).
- **Stage `0B` Lock:** Include exact `Exact_B6_Frozen_Control` (`lr=0.0`), reconcile `6,491 = 6,272 fixed + 219 mutable` weights+biases, verify zero-lr parity against `StaticClassifier` (`<= 1e-5`), and compare source-trace `phi_src` vs live recompute cleanly.

## 5. Causal vs. Cohort-Level Delayed-Feedback Measurements & `B5` Denominator Fix
- **Reconciliation:**
  1. **Cohort-level delayed credit (`Stage 0A.3-T`):** `before_due_feedback_arrived` (`n=2,356` early steps) vs `after_due_feedback_arrived` (`n=29,900` mature steps) measured different time cohorts rather than causal single-delivery counterfactuals. Stage `0B` mandates **paired same-world fork counterfactuals** (`deliver genuine vs withhold vs sham` at identical `due_step`, keeping current step prediction locked).
  2. **`B5_ExactEpisodic_cap32` `raw_ll_inf` denominator error in prior narrative text:** `DEV_TUNE` (`49,152` events) had `5,135` `inf` predictions (`5,135 / 49,152 = 10.447%`). The subsequent `DEV_CONFIRM` narrative (`ONLINE-AND-EPISODIC-ATLAS.md`) cited `5,135 (10.45%)` alongside `DEV_CONFIRM` (`73,728` events). Exact verified **`DEV_CONFIRM` (`73,728` events) counts** are: `B5_cap32`: **`7,814` / `73,728` (`10.598%`)**; `B1_LastObs`: **`11,286` (`15.308%`)**; `B2`: **`7,080` (`9.603%`)**; `B2b`: **`7,101` (`9.631%`)**; `B5_cap8`: **`5,153` (`6.989%`)**; `A0_Uniform` & `A0_TrainPrior`: **`547` (`0.742%`)** (`B3`, `B8`, `Diag`, `Static`, `B6`, `GRU`: **`0`**). Also `B5_cap8`'s `IMMEDIATE (0.47605) < DELAYED8 (0.75228)` inversion will be tested with write-deduplication/replacement ablations rather than left assumed.

## 6. Matched Return-Regime Measurement
- **Reconciliation:** Stage `0A.3-T`'s `Return Delta = return_post_return_36_63 - single_switch_36_63` (`+0.26538` on `B3`) compared two distinct world families at different switch histories (`RETURN` has two switches and returns to `Phase 0`; `SINGLE_SWITCH` has one switch into novel `Phase 1`).
- **Stage `0B` Lock:** Measure return advantage via **matched first-encounter vs. return-encounter pairs** equating elapsed state-exposure count and prior transition depth under counterfactual twin prefixes.

## 7. Complete Persistent-State and Transient-Allocation Accounting
- **Reconciliation:** Stage `0A.3-T` measured `process_tree_inc_rss_mib` (`54.50` / `201.77` / `90.11` / `172.79 MiB`) plus `Static/GRU` isolated workers (`< 300 MiB`, `14.6%` of cap vs `"~10%"` prose shorthand). Per-world persistent content bytes (`M`), mutable transformation bytes (`P`), feedback-trace FIFO bytes, and peak transient activation tensors were not typed separately.
- **Stage `0B` Lock:** Enforced via [`MUTABLE-STATE-ABI.json`](./MUTABLE-STATE-ABI.json) with explicit byte counts for `fixed_params`, `mutable_P`, `retained_M`, `feedback_traces`, and `scratch_activations`.

## 8. Actual Independent Bootstrap Units
- **Reconciliation:** Stage `0A.3-T`'s `B=1,000` bootstrap resampled **`N = 12` disjoint cluster means** (NOT `1,152` worlds or `73,728` events). Tight CI half-widths (`±0.001–0.006`) arise because each cluster already averages `96` factorially balanced worlds (`8 x 2 x 2 x 3`).
- **Stage `0B` Lock:** Preserve independent `N`-cluster bootstrap (`N = 12` `DEV_CONFIRM` clusters), explicitly document cluster-level `df = 11`, never pool across seeds into inflated cluster `N`, and report **both seeds (`seed_0`, `seed_1`) individually**.

## 9. Complete Cumulative Resource Accounting
- **Reconciliation:** `STAGE-0A3T-DISPOSITION.json`'s `total_orchestrator_wall_seconds = 461.971` covered **Gate 04 only**. Verified full sum across all executed Stage `0A.3-T` phases (`PARSER-AND-TRUTH-PARITY-RECEIPTS.json`, `gate02_tune.json`, `6 x train_*.json`, `gate03_tune.json`, `gate04_confirm.json`):
  - `Gate 00 + Gate 01 Pilot (384w)`: `45.863 s` wall / `40.547 s` CPU
  - `Gate 02 Det DEV_TUNE`: `300.050 s` wall / `156.219 s` CPU
  - `Gate 03 DEV_TRAIN (6 subprocesses)`: `766.730 s` wall / `379.704 s` CPU
  - `Gate 03 DEV_TUNE Learned`: `447.029 s` wall / `302.828 s` CPU
  - `Gate 04 DEV_CONFIRM + G0_LEGACY`: `458.500 s` wall / `414.828 s` CPU
  - **Actual Stage `0A.3-T` Cumulative Total:** **`2,018.172 s` wall (~33.64 min)** and **`1,294.126 s` CPU** (`17.97%` of `7,200 s` cap).
- **Stage `0B` Lock:** Cumulative ledger must track summed phase CPU and wall seconds across ALL subprocess invocations from Gate 00 through final Gate 04.
