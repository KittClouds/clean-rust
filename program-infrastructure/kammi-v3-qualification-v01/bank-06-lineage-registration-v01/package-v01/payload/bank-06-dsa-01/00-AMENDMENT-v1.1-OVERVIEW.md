# BANK-06 · BONSAI-BANK-06 / DSA-01
## Dual-Scientist Pre-Protocol Amendment v1.1 — Master Overview & Verified Analytical Receipts

**Disposition:** `BANK_06_PREPARATION_DIRECTION_ACCEPTED` · `BANK_06_PRE_PROTOCOL_AMENDMENTS_REQUIRED` · `BANK_06_EXECUTION_NOT_AUTHORIZED` · `ENG_IDX_01_INDEPENDENT_ENGINEERING_TRACK` · `G9_NEGATIVE_QUALIFICATION_PERMANENTLY_PRESERVED`  
**Bound Original Receipt (100% Unmodified):** [00-ANCESTRY-AND-STOP-BOUNDARY-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/00-ANCESTRY-AND-STOP-BOUNDARY-RECEIPT.json) (`SHA-256: 7f9bd9e29c849b5099255de7ea5cc6ff471d6ee492777886537a5b0c1b7044f5`)

---

### 1. Epistemic Provenance Classification Used Across All `v1.1` Documents

Every quantitative statement in `v1.1` is explicitly stamped with one of three classes:
- **`ANALYTICAL_CALCULATION`**: Exact closed-form mathematical check computed in Python (`binom_pmf`, Wilson 95% CIs, Trinomial McNemar power, normal TOST power, exact finite-state Bayesian posterior/EIG).
- **`UNEXECUTED_DESIGN`**: Pre-registered architectures, schemas, mechanisms, splits, gates, and profiling protocols awaiting Owner execution authorization.
- **`PRIOR_EMPIRICAL_EVIDENCE`**: Historical measurements carried solely from frozen ancestors (`OSG-03-G9` closeout `f275492d...`, `BANK-v4`/`v5`). Zero new experiments, simulations, training runs, or benchmarks executed here.

---

### 2. Amendment Mapping (`AMD-01` – `AMD-09` + `ENG-IDX-01`)

| Amendment | Core Change Introduced in `v1.1` | Primary Successor Deliverable(s) |
|---|---|---|
| **`AMD-01`** | Defines candidate architectures (`G_FactorizedPred`, `G_FlatActionMLP`, `F_SimpleActionCond`), feature map $\phi(H_t,S_t)$, proper-scoring objectives, DEV CV hyperparameter ranges; adds Bayes-normalized qualification ($\Delta_{\text{Bayes}}\text{NLL}$, gated `GapRec` with $\Delta_{\min}^{\text{avail}}=0.050$ nats, $\epsilon_{\text{Bayes}}^{\text{P1}}=0.015$, $\epsilon_{\text{Bayes}}^{\text{P3}}=0.030$). | `06-CANDIDATE-ARCHITECTURES-AND-BASELINES-v1.1.md`, `07-...-v1.1.md` |
| **`AMD-02`** | Splits indistinguishable twins into **Twin-A** (byte-identical canonical input -> mandatory `0.0` L-inf deterministic parity, balanced `AUC = 0.5000`) and **Twin-B** (surface-distinct probabilistically indistinguishable -> $N=512$ clusters, TOST $|\mu(\Delta \hat{p})| < 0.020$, balanced `AUC` `90%` CI inside `[0.440, 0.560]`). Removes all latent/RNG/ordering metadata from executable inputs. | `02-STATE-SCHEMAS-v1.1.md`, `04-...-v1.1.md`, `07-...-v1.1.md` |
| **`AMD-03`** | Adds context-varying defect regimes (`R1_CleanTight`, `R2_HighDefect`, `R3_BudgetTradeoff`), retains strong adaptive heuristic baseline `D2_AdaptiveHeuristic`, separates constitutional legality vs epistemic admissibility vs utility, and enables controlled synthetic State-3 premature `A8` execution inside simulator forks to measure $Y_{\text{FC}}$. | `03-ACTION-AND-TRANSITION-CONTRACT-v1.1.md`, `05-...-v1.1.md`, `06-...-v1.1.md` |
| **`AMD-04`** | Locks units (`H_post_disp`, `H_post_defeater` in **nats**; `W_credal` dimensionless in `[0, 1]`), separates analytical Bayes entropy truth from partial-ID credal width, and separates `E_PubBayes_TrainSpec` vs evaluator-only `E_PubBayes_ShiftAware` on `P4_SHIFT`. | `02-STATE-SCHEMAS-v1.1.md`, `06-...-v1.1.md` |
| **`AMD-05`** | Separates 6 estimands (conditional expected consequences, realized fork outcomes, expected contrasts, realized paired contrasts, expected regret, realized performance); uses exact analytical expectation / CRN Monte Carlo targets; defines tie margin $\eta_{\text{rank}} = 0.030$. | `04-COUNTERFACTUAL-IDENTIFICATION-PROCEDURE-v1.1.md` |
| **`AMD-06`** | Removes analytical Bayes entropy from `PublicOperationalState` Variable 7 (eliminating tautological self-prediction); defines exact observable coverage/cue ambiguity indicators in `S_t` while registering exact latent variables $Z$ for evaluator-only `Delta_H_real` (signed), `EIG >= 0`, and `VOI`. | `01-...-v1.1.md`, `02-STATE-SCHEMAS-v1.1.md`, `schemas/public_state_schema_v1.1.json`, `schemas/belief_and_history_schema_v1.1.json` |
| **`AMD-07`** | Separates Track A (**Fixed-Continuation Predictive Fidelity** over shared $\pi_{\text{fixed}}$) from Track B (**Closed-Loop Policy Performance**); locks 6 mutually exclusive exhaustive terminal outcomes summing identically to `1.000000`. | `01-...-v1.1.md`, `04-...-v1.1.md`, `schemas/bank_06_sap_v1.1.json` |
| **`AMD-08`** | Splits `P2` into **`P2a_PureReprInvariance`** (iso invariance) vs **`P2b_OperationalPresentationShift`** (predictive sensitivity to cue burial/cost shift) verifying `observable_representation_changed == true`; incorporates single `M6` inside `TRAIN/DEV/P1` while reserving `P3a_PureComp` vs `P3b_MechNovelty`. | `05-WORLD-GEN-AND-EXPOSURE-PARTITIONS-v1.1.md` |
| **`AMD-09`** | Replaces unverified power approximations with exact analytical trinomial McNemar (`98.37%`–`99.91%` at $N=256$, $\alpha=0.01$), Wilson 95% CIs, Twin-B TOST power (`99.98%` continuous, `90.69%` AUC at $N=512$), Holms step-down multiplicity, degenerate resource axis rules, and analytical feasibility frontiers. | `07-STATISTICAL-ANALYSIS-AND-QUALIFICATION-PLAN-v1.1.md`, `schemas/bank_06_sap_v1.1.json` |
| **`ENG-IDX-01`** | Preserves standalone status; forbids quadratic `menu_v07` claims until profiling runs; preserves `SectionSpanTable`, strict UTF-8 validation, and zero blocking dependency for `BANK-06`. | `08-SECTION-INDEX-ENGINEERING-DESIGN-v1.1.md`, `section-index-design/section_index_contract_v1.1.json` |
