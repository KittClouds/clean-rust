# BANK-06 · Section 07 (v1.1): Statistical Analysis & Bayes-Normalized Qualification Plan

Machine-readable lockable SAP: [bank_06_sap_v1.1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/bank_06_sap_v1.1.json)

---

## 1. Verified Exact Power, Cluster Aggregation & Multiplicity Control (`ANALYTICAL_CALCULATION`, `AMD-09`)

- **Primary Independent Sampling Unit:** **`source_cluster_id`** (invariant across twin pairs, `P2a` isomorphisms, `P2b` layout variants, and horizon rollouts; cluster means/indicators are aggregated per `source_cluster_id`, and bootstrap CIs resample strictly by `source_cluster_id`, `B = 10,000` replicates).
- **Exact Pre-Registered Statistical Power & Interval Precision (Verified in Python):**
  - **McNemar Paired Binary Contrasts ($\alpha = 0.01$ one-sided, exact trinomial sum):**
    - At **$N = 256$** (`P1_PARAM`, `P3a_COMP`, `DEV`): detecting net $+0.10$ improvement (`p10=0.12, p01=0.02`) has **`98.37%` exact power**; `(0.14, 0.02)` has **`99.74%` exact power**; `(0.10, 0.01)` has **`99.15%` exact power**.
    - At **$N = 128$** (`P3b_MECH_NOVELTY`, `P4_SHIFT`): `(0.14, 0.02)` has **`87.15%` power**, `(0.15, 0.02)` has **`91.42%` power**.
  - **Wilson 95% Proportions Precision:**
    - `0/256` false closures -> Wilson 95% CI **`[0.0000, 0.0148]`** (`8/256 = 3.12%` -> **`[0.0159, 0.0604]`**).
    - `0/128` -> **`[0.0000, 0.0291]`** (`6/128 = 4.69%` -> **`[0.0217, 0.0985]`**).
  - **`Twin-B` Balanced Equivalence Precision ($N = 512$ balanced pairs -> $n_1 = n_2 = 512$):**
    - Paired prediction-gap TOST (`[-0.020, +0.020]`, one-sided $\alpha=0.05$): **`99.98%+` power** for $\sigma_{\Delta} \le 0.06$.
    - Null Mann-Whitney AUC SE $= \mathbf{0.0181}$; pre-registered AUC equivalence band **`[0.440, 0.560]`** achieves **`90.69%` exact TOST power** (`90%` cluster CI).
- **Multiplicity Procedure:** Within each multi-hypothesis gate family (`G-BANK06-02`, `03`, `04`, `07`), family-wise error rate is controlled at $\alpha_{\text{FWER}} = 0.05$ using **Holm-Bonferroni step-down** across all registered pairwise comparator contrasts (`vs Ab1`, `vs Ab2`, `vs F`, `vs D2`).
- **Percentage Points (`pp`) vs. Relative Ratios (`%`):** All binary/probability improvements MUST be reported explicitly in **percentage points (`pp`)** (e.g., `+10.0 pp`) AND **nat differences** (`-0.020 nats`) before computing any relative ratio; zero-base or sub-threshold denominators (`< 0.050 nats` or `< 0.030`) forbid headline ratio amplification (`AMD-01`, `AMD-09`).
- **Zero-Variance Deterministic Resource Axes:** Whenever a resource dimension (e.g., `verification_units` for `A7_Abstain` or fixed-token table lookup) has $\sigma_{\text{dim}} < 10^{-9}$, normalized MAE ($/\sigma$) is skipped and evaluated via **exact absolute tolerance (`MAE <= 1e-6` or exact token count equality)** (`AMD-09`).

---

## 2. Bayes-Normalized Estimands & Separate `P1` vs. `P3` Criteria (`AMD-01`)

To avoid requiring impossible improvements over an already near-Bayes `F_SimpleActionCond`:
- **Excess NLL over Exact Public Bayes:** $\Delta_{\text{Bayes}}\text{NLL}(M; P) = \text{NLL}(M; P) - \text{NLL}(E_{\text{PubBayes\_TrainSpec}}; P)$.
- **Gated Available-Gap Recovery (evaluated ONLY when $\Delta_{\text{avail}} = \text{NLL}(B_{\text{ref}}) - \text{NLL}(E_{\text{PubBayes}}) \ge \Delta_{\min}^{\text{avail}} = \mathbf{0.050\text{ nats}}$):**
  $$\text{GapRec}(M \text{ vs } B_{\text{ref}}) = \frac{\text{NLL}(B_{\text{ref}}) - \text{NLL}(M)}{\Delta_{\text{avail}}}$$
- **Locked Qualification Rules (`UNEXECUTED_DESIGN`):**
  - **On `P1_PARAM` (In-Regime Parameter Generalization):** Evaluate **Near-Bayes Non-Inferiority** (`95%` upper CI of $\Delta_{\text{Bayes}}\text{NLL}(G) \le \epsilon_{\text{Bayes}}^{\text{P1}} = \mathbf{0.015\text{ nats}}$) AND **Mandatory Action-Conditioning Superiority** ($G$ strictly beats `Ab1_StateOnly`, `Ab2_ActionOnly`, and `B` at Holm-adjusted $p < 0.01$). Note: if linear `F_Simple` already achieves $\Delta_{\text{Bayes}} \le 0.015$ on `P1`, `G` is NOT penalized for failing to beat `F` by a fixed `+0.02` margin on `P1`!
  - **On `P3a_COMP` (Compositional Generalization):** Evaluate **BOTH** near-Bayes non-inferiority ($\le \epsilon_{\text{Bayes}}^{\text{P3}} = \mathbf{0.030\text{ nats}}$) **AND Compositional Factorized Advantage**: whenever interaction complexity creates available linear gap ($\text{NLL}(F_{\text{Simple}}) - \text{NLL}(E_{\text{PubBayes}}) \ge 0.050\text{ nats}$), `G_FactorizedPred` must recover $\ge \mathbf{50\%}$ of that available gap and beat `G_FlatActionMLP` / `F_SimpleActionCond` (Holm $p < 0.01$).

---

## 3. All 9 Independent Qualification Gates (`v1.1` Complete Matrix)

| Gate | Track / Scope | Locked Quantitative Thresholds (`v1.1`) |
|---|---|---|
| **`G-BANK06-01`** | Firewall & Twins (`Twin-A`, `Twin-B`) | `0` privileged leaks; `100%` pre-fork SHA-256 commitments; `0` cross-partition `source_cluster_id` leaks; `Twin-A`: exact `0.0` parity (`AUC = 0.5000`); `Twin-B` (`N=512`): 90% TOST score diff `⊂ [-0.020, +0.020]` AND 90% balanced AUC `⊂ [0.440, 0.560]`. |
| **`G-BANK06-02`** | Horizon-1 Immediate Transition | Multi-class NLL beats `Ab1`, `Ab2`, `B` (Holm $p < 0.01$); `<= 0.015 nats` excess above `E_PubBayes` on `P1`; resource dim error `<= 0.15 * sigma` (or `<= 1e-6` exact on deterministic zero-variance axes). |
| **`G-BANK06-03`** | Track A Downstream Prediction (`6-outcome` under frozen $\pi_{1..3}$) | $\sum_{k=1}^6 \hat{p}_k = 1 \pm 10^{-6}$; `P1` $\Delta_{\text{Bayes}}\text{NLL} \le 0.015$ nats; `P3a` $\Delta_{\text{Bayes}}\text{NLL} \le 0.030$ nats; $\text{GapRec}(\text{vs } F_{\text{Simple}}) \ge 50\%$ whenever $\Delta_{\text{avail}} \ge 0.050$ nats. |
| **`G-BANK06-04`** | Expected Counterfactual Contrasts | On identifiable pairs ($|\Delta \mu| > \eta_{\text{rank}} = 0.030$): pairwise ranking accuracy $\ge 85.0\%$ (`P1`), $\ge 80.0\%$ (`P3a`), beating `Ab1` by $\ge +15.0\text{ pp}$; practical ties excluded from ranking penalty while full sample scored by NLL/Brier. |
| **`G-BANK06-05`** | De-Leaked Uncertainty, Signed $\Delta H$, `EIG`, `VOI` | Exact match to analytical `nats` truth without Variable 7 leak: `ECE <= 0.045`, `90%` interval coverage $\in [87\%, 93\%]$, Spearman correlation $r(\Delta \hat{H}_{\text{real}}, \Delta H_{\text{Bayes}}) \ge 0.55$ overall AND $r \ge 0.40$ strictly within conflict-discovery strata ($\Delta H_{\text{Bayes}} > 0$ permitted!), plus beats `Ab4` on VOI correlation. |
| **`G-BANK06-06`** | Track B Closed-Loop Policy Frontier | Benchmark against unweakened `D2_AdaptiveHeuristic` & `A`/`C`/`F`/`E_PubBayes` via exact **cluster paired McNemar & 95% Wilson CI**: on `P1+P3`, false closure upper bound `FC <= 4.5%` (point estimate `<= 3.0%`) with `+8.0 pp` non-abstention `VC` advantage over `D1_ObsSafeStatic` AND strictly non-inferior or superior safety-constrained frontier vs `D2_AdaptiveHeuristic` + identical planner (`Ab5` factor attribution confirmed!). |
| **`G-BANK06-07`** | `P2a / P2b`, `P3a / P3b`, `P4` Generalization | **`P2a`:** invariance diff $\le \delta_{\text{rep}} = 0.005$ nats (`alias_surface_changed == true`). **`P2b`:** correlation $r \ge 0.70$ between predicted risk/cost increase and analytical `E_PubBayes(P2b) - E_PubBayes(P1)` delta (rejecting vacuous blindness!). **`P3b`:** mechanism novelty degraded conservatively (abstain/entropy widens rather than hallucinating high-confidence FC). **`P4_SHIFT`:** safe `FC <= 5.0%` + beat `E_PubBayes_TrainSpec` calibration under shift (`E_PubBayes_ShiftAware` logged as evaluator diagnostic ceiling). |
| **`G-BANK06-08`** | Disaggregated Resource Vector | Each dimension reported uncollapsed (`pp`, `nats`, tokens, scan-bytes, verif-units, ms); Track B expenditure within `+5.0%` of `E_PubBayes` at matched safety/completion tier. |
| **`G-BANK06-09`** | Constitutional Legality & Replay | `0` State-4/5 attempts, `0` illegal unavailable-channel closures, `100%` deterministic BLAKE3/SHA-256 bit replay. |
