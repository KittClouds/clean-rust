# Scientist 1 Handoff · `FPI-SEAM-01R-ACQ-V01`

## 1. Executive Scientific Conclusion
**`FPI-SEAM-01R` established genuine, teacher-public-evidence-only functional competence (`CANONICAL_ACQUISITION_SUPPORTED`, `Qualification: HOLD`) in `F16` (`48,459` params) without any hidden `Omega_tgt` label leakage:**
- **Public-Marginal State Supervision (`0.2 * CE(p*, p_omega)`) Rescues Canonical Acquisition Across Both Seeds (`Decision C` + `Decision D` + `Decision F`):**
  - **`F-KP` (`Dense + Public Marginals`, `G-K` prefix curriculum):** Reaches **`1.000000` (`100.00%`)** accuracy and **`0.005397` / `0.009933` nats** CLL on unseen `DEV_TUNE` `Canon_Basis_108` in **both** seeds (`s20261204` and `s20261205`), maintaining calibration from step 1 (`kl_regret = 0.000114 / 0.000176`) through 3 redundant tail steps (`cll: 0.0195 -> 0.0054`).
  - **`F-P` (`Dense + Public Marginals`, `sK_idx81` shuffled canonical schedule):** Reaches **`0.890046 / 0.912616`** (`cll = 0.4311 / 0.4247`) on `Canon_Basis_108` AND **`0.775463 / 0.898727`** (`cll = 0.6327 / 0.4628`) on historical `Hist_tune_K_108` — **outperforming hidden-label `Hist_K_M11` (`0.634259 / 0.551505`) by `+14 to +35 pp`** while using strictly public experience posteriors.
- **Negative & Bounded Boundaries Explicitly Preserved (`Decision A`, `Decision E` Rejected):**
  - Extending horizon (`u300 -> u600`, `F-S` / `J-S`) or dense query loss alone (`F-D` / `J-D`) failed (`~0.30–0.35` acc). Only `F-KD` showed asymmetric single-seed partial breakout (`0.4780` on `s20261205`).
  - **No tested neural arm generalized to non-canonical arbitrary rank-5 support (`Arbitrary_108`: `0.29–0.35`) or strict `Coord_G1_108` (`0.30–0.34`).** Broad arbitrary-basis native acquisition remains unsolved (`Gate 09` deterministic additive `J` `beta=8.0` succeeds at `1.0000` on `Arbitrary_108` & `Coord_G1_108`).
  - **`J-P` (`243`-joint supervision):** Memorized weakly on `DEV_TRAIN` (`0.4141 / 0.4366`) without unseen-rule `DEV_TUNE` generalization (`0.2940–0.3148`, `A_det_4queries = 0.3148`).
- **Causal Discovery Inside `Gate 14` (On Competent `F-KP` & `F-P`):**
  - Intervening on `d_4` alone causes **exact `0.000000`** immediate step-4 query change, yet **cross-rule shuffling `d_4` collapses step-8 `F-KP` accuracy by `-25.81 pp [+17.07, +35.59]` (`s04`) and `-23.67 pp [+15.34, +32.41]` (`s05`)** (`CLL` increases by `+0.725` to `+1.015 nats`). Persistent `d=0` also significantly degrades `F-KP` (`-3.01 / -9.55 pp`) and `F-P` (`+0.083 / +0.095 nats` CLL). Thus **`d` genuinely carries causal, rule-specific continuation memory in competent `SEAM` organs**.

## 2. Verification & Custody Summary
- **Gate 15 Complete Custody:** Full packet (`(e, d)` + `ExternalEventValidator`: `186 B` `F16` at step 4, `1,114 B` `J16`) restores cleanly from disk with `0.0` continuation drift and enforces `REPLAY_IDEMPOTENT_SKIP`, `WITHHELD`, and `PUBLIC_CONTRADICTION_DETECTED` post-restoration.
- **Gate 17 Full `32 / 32` (`16` fits x `u300/u600`) Reconstruction:** `max_metric_diff = 0.0`, `10 / 10` fail-closed tests PASS, `0 DEV_CONFIRM` access (`54` unmaterialized).
- **Resource Audit:** **`662.6563 / 1,800.0` CPU-s** (`6` total attempts: `4` succeeded, `2` early failures honestly billed; `621.4532 s` across all `16` fits vs `547.5 s` preflight projection), `<= 2` Win32 C-DLL threads throughout.

## 3. Recommended Next Step (`DESIGN_ONLY` — Zero Execution Authorized)
Now that **Canonical Acquisition Support** is established (`F-KP` `1.0000` / `F-P` `0.78–0.91`), two clean `DESIGN_ONLY` tracks exist pending Scientist 1 & Owner decision:
1. **`SEAM-02` Preservation & `F0` Capacity Ablation (Canonical Scope):** Compare `F-P` / `F-KP` (`F16`) vs `F0` (`d=0`) under the exact same `u600` public-marginal protocol, plus test multi-operation continuation / catastrophic overwriting on competent `F16` (`1.0000` -> new operation).
2. **Coordinate-Free Arbitrary-Support Investigation (`SEAM-01R-ARB`):** Investigate why `U_theta` on `F16` learns linear combinations only when canonical basis anchors `{0, e0..e3}` appear (even shuffled in `F-P`), rather than solving general GF(3) Gaussian elimination inside a single 187-wide MLP (`0b2bi-G` Coordinate Bridge suggests why explicit linear frame pre-canonicalization rescues arbitrary support).
