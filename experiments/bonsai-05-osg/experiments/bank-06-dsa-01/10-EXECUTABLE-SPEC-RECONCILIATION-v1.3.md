# BANK-06 · Section 10 (v1.3): Additive Executable Specification & Qualification Reconciliation

**Date:** `2026-11-26`  
**Disposition:** `BANK_06_EXECUTABLE_SPEC_V1_3_LOCKED` · `TERMINAL_EXECUTION_NOT_AUTHORIZED` (`terminal_splits_generated = false`, `terminal_partition_files_on_disk = 0`)  
**Machine-Readable SAP:** [bank_06_sap_v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/bank_06_sap_v1.3.json)

## 00. Bound Immutable Predecessors (Zero Edits Permitted)

All prior manifests, codebases, weights, schemas, closeouts, and audit receipts remain 100% unmodified:
- `00-ANCESTRY-AND-STOP-BOUNDARY-RECEIPT.json` (`v1`): `7f9bd9e29c849b5099255de7ea5cc6ff471d6ee492777886537a5b0c1b7044f5` (`14` deliverables)
- `00-ANCESTRY-AND-STOP-BOUNDARY-RECEIPT-v1.1.json` (`v1.1`): `ffff9e964d60556d589b38487b925a73c3af123aa92b2490d5e7cf2058c3ca57` (`15` deliverables)
- `BANK-06-EXECUTABLE-COMMITMENT-MANIFEST.json` (`v1.2`): `6934f6f78e855ef7bbedc0a3283afffb19785194d03b901bea44dcf9b9f804e9` (`25` deliverables, including all of `bank06_impl/` and its committed `.pt` weights)
- `ENG-IDX-01-CLOSEOUT-MANIFEST.json` (`ENG-IDX-01`, permanently frozen): `a28a7f1d7a01f1e19c15b424a31e2de772e81e1bb396b1e63760c0a06eec7b2e` (`12` deliverables)
- `BANK-06-TERMINAL-READINESS-AUDIT.md`: `9b101894d2d5c6c98194830382a937ffca41ed0fe98f90efda529c5a46163d5c`
- `BANK-06-TERMINAL-READINESS-AUDIT.json`: `2489e133ad31fbfadec8ec503741ac76bdbee3ac54fe6908c97141c766246b7f`
- `OSG-03-G9-CLOSEOUT-MANIFEST.json`: `f275492d5951f8dc6be5e55db8e82eee4457949378751a74d2c2b4ee3355c6ca`

All `v1.3` implementations reside in the isolated sibling package `bank06_impl_v1_3/` (`bank06_impl/` remains untouched).

---

## Section 01 — Twin-B Regime Stratification

**Audit Finding Preserved:** In `v1.2`, `DEV_TWIN_B` (`256` pairs) balanced clean/defeater across `canon` and `perm` surfaces, but random regime sampling created a chance `EVEN`/`ODD` regime imbalance (`EVEN` had more high-risk `R2`/`R3` clusters than `ODD`), interacting with shrinkage on unseen permuted surface tokens to shift balanced AUC to `0.4767` (`90%` paired CI `[0.4674, 0.4846]`).

**`v1.3` Amendment:**
- `generate_twin_b_pairs()` explicitly regime-stratifies canonical/permuted surface assignments across clean and defeater labels:
  - Both halves (`canon=clean, perm=defeat` and `canon=defeat, perm=clean`) receive **exact matched `(R1_CleanTight, R2_HighDefectOrAlias, R3_BudgetTradeoff_Rich)` quotas**:
    - `DEV_TWIN_B` (`N = 256`, `128` per half): `(44, 44, 40)` per half.
    - `TWIN_B_TERMINAL` (`N = 512`, `256` per half): `(87, 87, 82)` per half.
- Surface token tuples across `ALIAS_VOCAB_CANONICAL` and `ALIAS_VOCAB_PERMUTED` are balanced across both halves.
- Independent `source_cluster_id` sampling, conditional surface indistinguishability, paired cluster-bootstrap TOST, and original `v1.2` equivalence margins (`paired score diff 90% CI subset of [-0.020, +0.020]` AND `balanced AUC 90% CI subset of [0.440, 0.560]`) are strictly preserved.
- **Explicit Claim Ceiling:** Zero detected Twin-B asymmetry or leakage indicates no asymmetry/leakage was detected under the tested contrast and representation probe; it is NOT a mathematical proof that every conceivable leakage pathway is eliminated.

---

## Section 02 — `DEFECT-01`: Exact Average-Rank Tie-Handled Spearman

**Historical Defect Preserved:** `bank06_impl/metrics.py:spearman_corr` used `np.argsort(np.argsort(x))`, assigning arbitrary ascending integers to exact-zero ties (`92.84%` of `DEV` `expected_pos_entropy_shock` rows are `0.0`), artificially collapsing `r_shock (all)` (`0.1958` reported vs `0.4376` average-rank tie-corrected on `G_FactorizedPred`).

**`v1.3` Amendment:**
- `bank06_impl_v1_3/metrics.py:spearman_corr` computes exact average mid-ranks for ties within `tol = 1e-12` (`0.5 * (start + end - 1)` across sorted equal blocks).
- Returns `None` (`UNDEFINED_CONSTANT` in serialized summaries) when `len(x) < 3` or `np.std(x) < 1e-12` or `np.std(y) < 1e-12` (never returns `0.0` for constant vectors).
- Verified by unit tests against an independent $O(N^2)$ naive rank-by-counting reference across tied, untied, constant, negative-correlated, and randomly permuted vectors.
- All `v1.3` DEV reports preserve **original `v1.2` (`argsort`), tie-corrected `v1.2` weights, and retrained `v1.3` metrics side-by-side**.

---

## Section 03 — `DEFECT-02`: Non-Crossing `[q05, q50, q95]` Quantile Head & Discrete-Mass Feasibility

**Explicit Quantile Target Identity:**
- Target: realized signed entropy change under the true observation transition:
  $$\Delta H_{\text{real}}(H_t, a, o) = H(D^* \mid H_t, a, o) - H(D^* \mid H_t) \quad (\text{nats})$$
- Output: explicit non-crossing `[q05, q50, q95]` bounds emitted by all predictors (`F_SimpleActionCond`, `G_FlatActionMLP`, `G_FactorizedPred`, `Ab1`–`Ab4`):
  - `q50 = q_raw[:, 1:2] * non_term`
  - `q05 = (q_raw[:, 1:2] - softplus(q_raw[:, 0:1])) * non_term`
  - `q95 = (q_raw[:, 1:2] + softplus(q_raw[:, 2:3])) * non_term`
  - Guarantees `q05 <= q50 <= q95` everywhere (`0` quantile crossings) and exact `[0.0, 0.0, 0.0]` on terminal actions `A7_Abstain` and `A8_SubmitOperationalDisposition`.
- Training Objective: exact analytical expected pinball loss summed over the exact discrete observation distribution $(o \sim P(o \mid H_t, a))$ computed by finite-state enumeration:
  $$\mathcal{L}_{\text{pinball}} = \frac{1}{3}\sum_{\tau \in \{0.05, 0.50, 0.95\}} \sum_{o} P(o \mid H_t, a)\, \rho_\tau\!\left(\Delta H_{\text{real}}(H_t, a, o) - \hat{q}_\tau(H_t, a)\right)$$

**Six Distinct Uncertainty Quantities (Never Conflated):**
1. `delta_H_real`: signed realized one-step disposition entropy change $H(D^* \mid H_t, a, o) - H(D^* \mid H_t)$ (`[q05, q50, q95]` targets).
2. `expected_delta_H_disp`: signed expectation $\mathbb{E}_o[\Delta H_{\text{real}}] = -\text{EIG}_{\text{disp}} \le 0$.
3. `expected_pos_entropy_shock`: $\mathbb{E}_o[\max(0, \Delta H_{\text{real}})] \ge 0$ (upward uncertainty shock magnitude).
4. `p_entropy_increase`: $P_o(\Delta H_{\text{real}} > 10^{-6}) \in [0, 1]$.
5. `EIG_disp` / `EIG_joint_Z`: mutual information $I(D^*; O \mid H_t, a) \ge 0$ and $I(Z; O \mid H_t, a) \ge 0$.
6. `VOI_pi`: Bellman decision value of information under continuation policy $\pi$.

**Discrete-Mass Analytical Feasibility Receipt (`DEV` Audit, Clarification A):**
- On `DEV` (`5,297` distinct `(state, action)` forks across `256` clusters):
  - `4,142` (`78.2%`) transitions are deterministic (`1` atom, width `= 0.0 nats`, exact coverage `= 100.0%`).
  - `1,155` (`21.8%`) transitions are stochastic (`2–4` discrete atoms).
  - Exact analytical Bayes `[q05_exact, q95_exact]` achieves: **`99.94%` coverage on `ALL`**, **`99.74%` on `STOCHASTIC_ONLY`** (mean width `0.6238 nats`), and **`99.39%` on `A2_SearchPotentialDefeaters`** (mean width `0.5441 nats`).
- Because 2–4 atom discrete point masses place `>= 5%` probability on boundary atoms, well-calibrated `[q05, q95]` intervals legitimately cover `> 93%`. We preserve the historical `[87%, 93%]` continuous-target note for provenance, do **NOT** force deliberate miscalibration to pull Bayes/model coverage down into `87–93%`, and lock the discrete-aware `G-BANK06-05 v1.3` quantile criteria:
  1. `0` quantile crossings (`q05 <= q50 <= q95` on 100% of rows);
  2. Exact `[0, 0, 0]` (`abs_tol <= 1e-6`) on terminal `A7`/`A8` actions;
  3. 3-quantile expected pinball loss excess vs `E_PubBayes_EvalSpec` (`95%` cluster-bootstrap upper CI): `<= 0.015 nats` (`ALL`) AND `<= 0.030 nats` (`STOCHASTIC_ONLY`);
  4. Coverage (`analytical` and `realized`): `>= 87.0%` on `ALL`, `STOCHASTIC_ONLY`, and `A2_ONLY`;
  5. **Sharpness / Anti-Triviality Guard:** on `STOCHASTIC_ONLY`, `|mean_width(M) - mean_width(E_PubBayes)| <= 0.150 nats`, AND on `DETERMINISTIC_ONLY`, `mean_width(M) <= 0.050 nats`.

---

## Section 04 — `G-BANK06-06 v1.3` Policy-Frontier Reconciliation (Pre-Terminal Amendment)

**Historical Criterion Preserved:** `G-BANK06-06 v1.2` required `VC(cand) >= VC(D1) + 8.0 pp`. On `DEV`, `34/256` (`13.28%`) clusters are `VerificationUnavailable` (capping physical oracle non-abstention completion at `86.72%`, with `Max-VC PubBayes` at `85.55%` and `D1` at `81.64%`), making `D1 + 8.0 pp = 89.64%` mathematically impossible regardless of predictor quality (`AUDIT-BANK06-03`).

**Adopted `G-BANK06-06 v1.3` Pre-Terminal Qualification Rule (Combined `P1 + P3a`, `N = 512`):**
1. **Safety Point Estimate:** `FC_point <= 0.030` (`3.0%`).
2. **Safety Upper Confidence Bound:** `FC_wilson95_upper <= 0.045` (`4.5%`).
3. **Utility Superiority vs `D2_AdaptiveHeuristic`:** Paired cluster mean utility delta `U(cand) - U(D2) >= +0.25` with one-sided paired cluster Holm-adjusted $p < 0.01$.
4. **FC Superiority vs `D1` & `D2` (with Explicit Zero-Event / Near-Optimal Fallback):**
   - If comparator `FC_comp > 0.010` (`> 1.0%`): require `FC_cand < FC_comp` AND exact one-sided McNemar Holm-adjusted $p < 0.01$.
   - Deterministic fallback if `FC_comp <= 0.010` (`<= 1.0%` near-zero regime): strict `<` may have zero statistical power, so require **safety non-inferiority** (`FC_cand <= FC_comp + 0.010` AND `FC_cand <= 0.030`), explicitly recorded as `near_optimal_noninferiority_fallback`.
5. **VC Parity vs Operational Bayes:** `VC_cand >= VC(E_PubBayes_TrainSpec) - 0.040` (`-4.0 pp`).
6. **VC Parity vs Heuristic Envelope:** `VC_cand >= max(VC(D1), VC(D2)) - 0.020` (`-2.0 pp`).

---

## Section 05 — `DEFECT-03`: Complete Terminal Execution Commitment (`bank06_impl_v1_3/`)

Three complete deterministic scripts are committed and sealed inside `bank06_impl_v1_3/` **before** any Owner GO or terminal split generation:
- `generate_terminal_splits.py` — hard-guarded by `--confirm-owner-terminal-go` + `--owner-go-receipt` (exits code `2` with `TERMINAL_EXECUTION_NOT_AUTHORIZED` without explicit flag). Supports generating all 8 sealed partitions (`P1_PARAM`, `P2a_PURE_REPR`, `P2b_PRES_SHIFT`, `P3a_COMP`, `P3b_MECH_NOVELTY`, `P4_SHIFT`, `TWIN_A_TERMINAL`, `TWIN_B_TERMINAL`) with partition-conditional `EvalSpec` likelihood profiles. **Zero terminal partition files exist on disk at `v1.3` sealing.**
- `run_terminal_qualification.py` — orchestrates frozen `v1.3` models, `E_PubBayes_TrainSpec`, evaluator-only `E_PubBayes_EvalSpec`, `O_PrivOracle`, Stage-2 causal interventions, `P2a`/`P2b`/`P3b`/`P4`/`Twin-A`/`Twin-B`, Track B closed-loop rollouts, and SHA-256 deterministic replay verification. Verified end-to-end strictly on `DEV` dry-run fixtures.
- `score_terminal_gates.py` — scores all 9 gates (`G-BANK06-01` through `G-BANK06-09`) deterministically against `schemas/bank_06_sap_v1.3.json`, verified strictly on `DEV` dry-run outputs.

### `P2b` Shift-Sensitivity Probe Lock & Preserved Limitation (`ND-BANK06-V13-01`)
- **`p2b_shift_sensitivity_primary_probe`:** `G-BANK06-07` evaluates `r >= 0.70` on predicted premature-closure risk increase under presentation shift (`A1_AcquirePositiveEvidence` under `pi1_greedy_obligation`: `spearman(pred_FC(P2b) - pred_FC(P1), Bayes_FC(P2b) - Bayes_FC(P1))`), where `G_FactorizedPred v1.3` achieves `0.7596` on `DEV` (mean `+0.0537` vs Bayes `+0.1206`; `v1.2` achieved `0.6213`).
- **`ND-BANK06-V13-01` (Negative Data Preserved):** Under `1.4x` `known_total_tokens` presentation bloat (`P2b`), the secondary scan-token cost extrapolation probe (`A2_SearchPotentialDefeaters` under `pi3_pubbayes_threshold`) yields `r = -0.6705` in `v1.3` (`+11.1` predicted vs `+940.4` Bayes; `v1.2` already had `r = -0.6060`, `+8.3` vs `+940.4`) because `features.py` squashes `known_total_tokens` via `log1p(x)/10` (`+0.033` input shift) and `models.py` trains `scan_tokens` scaled by `1/1000` with `smooth_l1_loss`. This negative OOD token-scaling limitation is logged explicitly without modifying `features.py` or `models.py`.
