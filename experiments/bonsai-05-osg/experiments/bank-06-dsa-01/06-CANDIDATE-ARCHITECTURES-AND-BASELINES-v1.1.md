# BANK-06 · Section 06 (v1.1): Candidate Architectures, Training Specification & Baseline/Reference Ladder

**Key v1.1 Amendments:** `AMD-01` (explicit architectures, feature tensors, objectives, CV ranges; factorized predictor; Bayes-normalized comparators), `AMD-03` (strong unweakened adaptive heuristic `D2`), `AMD-04` (`E_PubBayes_TrainSpec` vs `E_PubBayes_ShiftAware` + `O_PrivOracle`).

---

## 1. Executable Input Representation $\phi(H_t, S_t)$ (Matched Across All Candidates & Fitted Baselines)

All trainable arms (`F`, `G_Flat`, `G_Factorized`, `Ab1..Ab4`) consume the exact same canonical public tensor derived solely from `public_state_schema_v1.1.json`:
- **Static & Coverage Numerics ($d_{\text{num}} = 24$):** normalized visible fractions, header/table counts (`uninformative_heading_count`), observed revision gap, slot status counts, normalized remaining budgets (`log1p(budget)`), `EmpiricalPRGRecord` observed bounds & counts, observable uncertainty indicators (`unsearched_section_fraction`, `conflicting_cue_ratio`, etc. — **ZERO Bayes posterior entropy!**).
- **Ordered History Encoder Summary ($d_{\text{hist}} = 20$):** step count, last-$k$ (`k=4`) executed action family one-hots + `new_evidence_found` flags + marginal yields + prior conflict-cue indicators (`Ab3_Markov_S_Only` zeroes this block cleanly).
- **Surface / Alias Representation Embeddings ($d_{\text{sym}} = 16$):** hashed/learned token representation over `normalized_obligation_slots` and `alias_surface_tokens` (**NOT stripped out prior to model forward pass**, guaranteeing `P2a` invariance & `P2b` sensitivity tests are non-vacuous per `AMD-08`!).
- **Legal Action Vector $e(a_t)$ ($d_{\text{act}} = 16$):** action family ID (`A1..A8`), scope/argument type (`tail_only`, `Supported`, `Contradicted`, etc.), epistemic admissibility bit (`justified` vs `premature_unverified`).

**Strict Input Exclusion Rule (`AMD-02`):** Model forward path receives **0** latent IDs, RNG seeds, `source_cluster_id`, `partition_id`, execution ordinal, or analytical `E_PubBayes` probabilities.

---

## 2. Candidate Predictor Architectures & Hyperparameter Search Protocol (`UNEXECUTED_DESIGN`)

| Model ID | Architecture Family | Inductive Bias & Factorization | Parameter Budget & `DEV`-Only Grid | Fitting Objective |
|---|---|---|---|---|
| **`G_FactorizedPred`** *(Primary Candidate)* | Structured Two-Stage **Factorized Transition-to-Outcome Predictor** (neural MLP/residual encoder `h = Enc(phi(H_t,S_t), e(a))`) | **Stage 1** predicts factored Horizon-1 delta distributions $P_\theta(\Delta S_{t+1} \mid h)$ + action resource vector $\hat{C}_1(h)$ + observability yield $\hat{p}_{\text{new}}(h)$. **Stage 2** conditions downstream 6-outcome $\pi$-indexed distribution $\hat{Y}^\pi_{t:t+H}$ and $\Delta \hat{H}_{\text{real}} / \widehat{\text{EIG}} / \widehat{\text{VOI}}$ on **concat(`[h, stop_or_soft(hat_delta_S), e(pi), e(H)]`)**! | Hidden width `d in {64, 128, 256}`, depth `L in {2, 3, 4}`, LayerNorm + SiLU, dropout `{0.0, 0.1, 0.2}`, AdamW lr `{3e-4, 1e-3, 3e-3}`, weight decay `{1e-4, 1e-3}`, **hard cap `<= 500,000` params**. Early stopping & selection purely on `DEV` proper NLL across `5`-fold cluster CV! | **Strictly Unbiased Multi-Task Proper Scoring:** $\mathcal{L} = \mathcal{L}_{\text{NLL}}^{\text{imm}}(\Delta S) + \mathcal{L}_{\text{CE}}^{6\text{-out}}(Y_{t:t+H}^\pi) + 0.5\mathcal{L}_{\text{NLL}}^{\text{sign+quantile}}(\Delta H_{\text{real}}, \text{EIG}, \text{VOI}) + 0.5\mathcal{L}_{\text{Huber+Pinball}}(C)$ (**zero utility skewing** of probability calibration; optional temperature scaling fit strictly on held-out `DEV` fold!). |
| **`G_FlatActionMLP`** *(Non-Factorized Comparator)* | Monolithic Multi-Head MLP matching `G_FactorizedPred` depth/width without Stage-1 $\to$ Stage-2 structural factorization | Directly maps `[phi(H_t, S_t), e(a), e(pi)]` to all heads in parallel; matched capacity (`<= 500K`). | Same `DEV` CV search grid (`{64, 128, 256}`, `{2, 3, 4}`). | Same objective without intermediate Stage-1 consistency bottleneck -> directly tests whether factorization drives **`P3a_COMP` superiority** (`AMD-01`). |
| **`F_SimpleActionCond`** *(Low-Capacity Interpretable Baseline)* | Penalized Multinomial Logistic / Interaction Linear-Quantile Model | Explicit quadratic interactions (`action_id x {unsearched_header_fraction, revision_gap, doc_length_tier, uninformative_heading_count, budget_ratio, history_a2_done}`). | Ridge/L2 penalty `alpha in {1e-4, 1e-3, 1e-2, 1e-1, 1.0}` tuned strictly on `DEV` cluster CV. | Convex exact multi-class cross-entropy + Huber regression (reproducible global minimum). |

---

## 3. Complete Baseline, Heuristic, Analytical Reference & Ablation Ladder (`AMD-01`, `AMD-03`, `AMD-04`)

| Arm ID | Category | Definition & Strength (`AMD-03` Unweakened Heuristics) |
|---|---|---|
| **`A_FixedStatic`** | Static Policy Baseline | Fixed sequence matching static G9 composition (`A1 -> A5 -> A8`). |
| **`B_RandomLegal`** | Null Floor | Uniform random over $A_{\text{legal}}(S_t)$. |
| **`C_ObligationDriven`** | Obligation Heuristic | Picks first action discharging missing `positive_support` slot -> `A8`. |
| **`D1_ObsSafeStatic`** | Conservative Rule Heuristic | Always searches headers (`A2`) + checks identity (`A3`) before submitting; safe `FC ~ 0` under high budgets, starves on tight `R1_CleanTight`. |
| **`D2_AdaptiveHeuristic`** | **Strong Non-Learning Heuristic** *(AMD-03)* | Explicitly inspects observable regime cues in $S_t$ (`revision_gap`, `uninformative_heading_count`, `candidate_operation_count`, `remaining_resources`): runs fast `A1 -> A8` when low-risk cues hold and budget $= 1$, escalates `A2 -> A3` otherwise! Prevents `G_FactorizedPred` from beating merely naive strawmen. |
| **`E_PubBayes_TrainSpec`** | **Primary Analytical Public-Info Reference** | Exact Bayesian filter & DP over $(H_t, S_t)$ using **`TRAIN/DEV` spec priors & likelihoods** (zero hidden $X_t$, zero `P4` shift knowledge). Runs identical on `P1..P4`. |
| **`E_PubBayes_ShiftAware`** *(Evaluator-Only on `P4`)* | **Evaluator OOD Reference** *(AMD-04)* | Same public $(H_t, S_t)$ observation restriction (zero hidden $X_t$), endowed with **`P4_SHIFT`'s true transition/likelihood table** for evaluator diagnostic separation of shift Bayes error vs model misspecification. **Never exposed to candidates.** |
| **`F_SimpleActionCond`** | Simple Fitted Baseline | Convex linear-interaction baseline (§2). |
| **`G_FlatActionMLP`** / **`G_FactorizedPred`** | Nonlinear & Structured Candidates | §2 candidate family; paired in Track B with shared lookahead risk-bounded planner. |
| **`O_PrivOracle`** *(Evaluator-Only)* | Privileged Oracle Ceiling | Full latent truth $X_t$; reports value of unavailable hidden truth (`gap(E_PubBayes, O_PrivOracle)`). |

**Causal Ablations Retained (`Ab1`–`Ab5`):** `Ab1_StateOnly` (zero $e(a)$), `Ab2_ActionOnly` (zero $\phi(H_t, S_t)$), `Ab3_Markov_S_Only` (zero trajectory $H_t$), `Ab4_UnsignedEntropyOnly` (penalize $+\Delta H_{\text{real}}$), `Ab5_CrossFactor_Planner` (common lookahead planner across `{D2, F, G_Flat, G_Factorized, E_PubBayes_TrainSpec}`).
