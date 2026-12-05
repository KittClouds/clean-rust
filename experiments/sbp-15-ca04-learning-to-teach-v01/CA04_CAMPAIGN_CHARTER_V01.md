# FIREFLY XVII · CA-4 Campaign Charter (`sbp-15-ca04-learning-to-teach-v01`)

**Expedition:** FIREFLY XVII · CA-4 (*Learning to Teach*)  
**Program:** SBP-15 · Co-Adaptive Acquisition (`Mountain II · Camp VI · The Plastic Collective`)  
**Qualification Posture:** `HOLD` (bounded research campaign; `review: ai_only`)  
**Inherited Baseline:** CA-1, CA-1R, CA-2, CA-2R (`a002`), Stage P (`a002`), CA-3 (`note_3c057a337e364d99`), FPI-SEAM (read-only inheritance via `note_2023d1f0917a4fd8`; zero FPI-SEAM code execution).

---

## 1. Scientific Scope & Information-Access Boundaries

1. **Teacher Admissible Channels:**
   - Lawfully acquired calibration and training examples `(x, y)` explicitly delivered under budget.
   - Public recipient predictions `x^T w` and public update acknowledgements (`updated`, `deferred`, `residual_norm`, `denom_positive`).
   - Previously acquired serialized teaching-response artifacts (when legitimately admitted).
   - Declared public action-space and compatibility contracts.
2. **Teacher Forbidden Channels:**
   - Hidden recipient update matrices `P`, internal state `w` or `d`, evaluator target vectors `theta`, unobserved target labels, hidden developmental modes, future learning outcomes, or evaluator optimal curricula.
   - Any oracle/privileged comparator (`T9`, `D6`) runs exclusively inside labeled isolated oracle reference lanes for upper-bound benchmarking and regret measurement.
3. **Strict Execution Custody:**
   - DEV seeds: `[101, 202, 303]`. All debugging, threshold calibration, budget sizing, negative gate tests, and compiler dry runs finish before freezing.
   - Pre-EVAL Freeze: `CA04_EXECUTION_MANIFEST_V01.json` hashes all frozen sources, contracts, comparator specs, and evaluation budgets prior to any EVAL seed exposure.
   - Locked EVAL seeds: `[404, 505, 606]`. Every EVAL instance is generated fresh after the freeze and logged in `EXPOSURE-LEDGER.jsonl`. No post-EVAL mechanism or threshold tuning.

---

## 2. Phase P0 Operational Prerequisite (`G0`)

Before dependent CA-4 evaluation executes, Phase P0 closes the CA-3 operational seam (`note_3c057a337e364d99`) without repeating Phases B/C/D:
- Genuine independent participant execution `A0 -> B1 -> A2 -> B3` across `d in {3, 4}` (`120` paired episodes per dimension in EVAL: `40` per seed across `[404, 505, 606]`), plus genuine cross-process OS IPC (`--ipc-worker`) verification.
- All `9` independent control forks (`withheld_selector`, `withheld_bridge`, `stale_alignment`, `sham_retaining_accidental`, `malformed_incompatible`, `rank_only_no_canonical_prior`, `forward_only_alignment`, `ordinary_centralized`, `fresh_unrestricted_GL`).
- Distinction of rank-selection validity from canonical-coordinate validity, plus real participant-side drift detection, invalidation, deferral, and reacquisition.
- Complete prefix/wire/fit/commit cost accounting and independent replay. An integrity failure in `G0` halts dependent CA-4 EVAL immediately.

---

## 3. Preregistered Evaluation Parameters, Thresholds & Statistical Contract

- **P1 Exact Geometry (`G1`):** Tolerance `<= 1e-12` against analytical closed-form targets (`P_A`, `P_B` table, `0.59375`, `0.2953344817026962`, `0.8183098861837907`, `262,144`-point angular quadrature Bayes risk table, `P1.4` boundary witness, `P_perp` constrained update).
- **P2 Continuous Response Signatures:** `d = 4`, `kappa in {1, 3, 10, 30}`, calibration noise `sigma in {0.0, 0.01, 0.1, 0.3}`, `100` recipients per `kappa` per seed (`300` recipients per `kappa`, `1,200` total paired recipients) x `32` independent `N(0, I_4)` targets per recipient, all `24` canonical presentation permutations, all `12` comparators `T0..T11`. Computational equivalence between `T3` and `T4` reported explicitly if exact (`|diff| <= 1e-12`).
- **P3 Experience Preparation:** Paired comparisons on `(a)` order-only (exact multiset/budget), `(b)` exact coordinate-frame preparation (`|Ax - y|` preservation `<= 1e-12`, batch equivalence `<= 1e-12`), `(c)` diagonal canonical equivalence vs mixed-action discrimination & deferral.
- **P4 Developmental Context `S = (e, d)`:** Lanes `D0..D6` across abrupt shift, history-conditioned response, gradual shift, and negative-economics rapid-drift regimes.
- **P5 Independent Retained Teaching Artifact (`G6`):** Serialization, source-teacher destruction/isolation, schema/checksum verification, all `8` mandatory controls, separated calibrated-recipient reuse vs unfamiliar-recipient transfer.
- **P6 Reciprocal Teaching (`G7`):** Separate P6-A (mutual acquired teaching `A<->B`) and P6-B (matched initial `B` snapshots across `R0..R7`, zero artificial bonus).
- **P7 Protected Continuity & Amortization (`G8`, `G9`):** Full uncollapsed resource vectors first; preregistered illustrative unit exchange scale (`update_unit = 1.0`, `cal_read_unit = 0.25`, `cal_reset_unit = 0.5`, `label_unit = 1.0`, `reval_unit = 0.5`, `wire_kib_unit = 0.01`) plus explicit sensitivity / separate cost-to-competence Pareto curves across `N in {1, 2, 4, 8, 16, 32, 64, 128}` including non-break-even regimes.
- **Inference Unit:** Independent recipient (never individual targets treated as independent samples). Recipient-level paired difference means with stratified bootstrap (`2,000` resamples, `95%` CI) across seeds, Wilson `95%` CI for proportions. Practical-effect threshold for substantive improvement over fixed/random baseline: paired relative error reduction `>= 5%` with `95%` CI excluding `0`.

---

## 4. Hypothesis & Gate Architecture

- Hypotheses `CA4-H1` through `CA4-H8` receive strictly independent dispositions (`Supported`, `Supported within restricted scope`, `Negative`, `Inconclusive`, `Not executed`).
- Integrity gates `G0` through `G11` verify instrument isolation, mathematical fidelity, genuine state transfer, continuity enforcement, cost completeness, replay match, and scoped Library registration.
