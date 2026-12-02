# BANK-06 · Section 06: Baseline, Analytical Reference & Ablation Ladder

To ensure `BANK-06` measures **genuine counterfactual consequence prediction** rather than policy memorization or extra information privileges, all arms operate strictly on public `(H_t, S_t)` and identical action mask $A_{\text{legal}}(S_t)$ (except evaluator-only Oracle `O`).

---

## 1. Registered Arm & Reference Ladder (`A` through `O`)

| Arm ID | Class | Information Privilege | Consequence Predictor | Decision Policy | Scientific Role |
|---|---|---|---|---|---|
| **`A_FixedStatic`** | Baseline | `(S_t, H_t)` | None | Fixed static G9-style schedule (`A1 -> A5 -> A8` without explicit `A2`/`A3` prediction) | Static non-predictive baseline (`Arm E/Ab4` successor) |
| **`B_RandomLegal`** | Null Floor | `(S_t, H_t)` | Uniform uninformative | Uniform random selection over $A_{\text{legal}}(S_t)$ | Mandatory lower bound & sanity floor (`AUDIT` baseline) |
| **`C_ObligationDriven`** | Heuristic | `(S_t, H_t)` | Coverage-gap tracker only | Greedily executes action covering first missing positive slot (`pub_clause_*` analogue) | Reproduces G9's obligation-driven baseline (**Knowing what to do != Knowing what it causes**) |
| **`D_GreedyObservable`** | Heuristic | `(S_t, H_t)` | Fixed hand-authored rules on `S_t` | Deterministic safety-priority rule (`A2` before `A1` if unsearched, `A3` if ambiguous, else `A8`) | Non-learning structured heuristic comparator |
| **`E_PubBayes_Exact`** | **Analytical Public-Info Reference** | `(S_t, H_t)` + known generator likelihood model $P(o \mid X, a)$ (**ZERO hidden $X_t$**) | Exact Bayesian belief filter $b_t(X) = P(X_t \mid H_t)$ + forward DP rollout under $\pi$ | Bayes-risk bounded policy respecting $A_{\text{legal}}(S_t)$ | **Non-learning theoretical ceiling under genuine partial observability** (measures optimal calibration & Bayes safety under incomplete observation) |
| **`F_SimpleActionCond`** | Simple Fitted Baseline | `(S_t, H_t)` (`TRAIN` fitted) | Calibrated linear/tabular action-conditioned logistic & quantile regressor | Expected risk-constrained utility maximization | Tests whether lightweight interpretable fit matches candidate `G` |
| **`G_BANK_Candidate`** | **Candidate Predictive Planner** | `(S_t, H_t)` (`TRAIN` fitted) | Multi-head State-Action Consequence Predictor $P_\theta(S_{t+1}, Y_{t:t+H}^\pi \mid H_t, a)$ | Risk-constrained two-horizon lookahead planner over legal actions | Primary experimental target |
| **`O_PrivOracle`** | **Evaluator-Only Ceiling** | **Full privileged $X_t$** *(never runnable as candidate)* | Exact latent outcome evaluation | Exact optimal sequence given latent world truth | Measures **value of unavailable information** (`gap(E, O)` = irreducible partial-observability price) |

---

## 2. Mandatory Causal & Predictive Ablations (`Ab-1` to `Ab-6`)

| Ablation ID | Factor Isolated | Construction | What It Falsifies If Passed/Matched |
|---|---|---|---|
| **`Ab1_StateOnly_NoAction`** | Action conditioning | Same architecture as `G`, zeroing `a_t` embedding / input | Falsifies `H-BANK06-01` if `G` does not beat `Ab1` on counterfactual pairwise contrasts |
| **`Ab2_ActionOnly_Marginal`** | History/state conditioning | Predicts outcome solely from action family `a_t` + partition prior | Exposes trivial action-prior shortcuts (e.g., always predicting low risk for `A2`) |
| **`Ab3_Markov_S_Only_NoHistory`** | Markov sufficiency (`S_t` vs `H_t`) | Drops trajectory history `H_t`; observes `S_t` only | Directly tests Section 02 question: whether `S_t` is Markov-sufficient or trajectory memory adds gain |
| **`Ab4_UnsignedEntropyOnly`** | Uncertainty target (`Delta W` sign) | Trains uncertainty head to reward strict entropy reduction ($\max -\Delta W$) | Tests whether enforcing uncertainty reduction hurts defeater discovery (`BBT`: *Unc reduction != Improvement*) |
| **`Ab5_Swap_Planner_CrossFactor`** | Predictor vs. planner separation | Crosses `{D_Rule, F_Simple, G_Pred, E_PubBayes}` predictors $\times$ `{Greedy1Step, SafeLookaheadH}` planners | Proves planner gain comes from predictor quality (`H-BANK06-05`) rather than planner constraints |
| **`Ab6_NoHardSafetyFirewall`** *(Audit Diag Only)* | Legality vs. utility boundary | Removes `legal_action_constraints` block in ranking (evaluated offline only) | Quantifies exact safety protection contributed by the hard legality mask vs calibrated risk head |
