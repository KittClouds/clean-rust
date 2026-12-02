# BANK-06 · Section 04: Two-Horizon Predictive Targets & Counterfactual Identification Procedure

---

## 1. Horizon Separation & Tightened Predictive Heads

`BANK-06` evaluates **two strictly separated predictive problems** using the four tightened output targets:

### 1.1 Horizon 1 — Immediate Transition Model $M_{\text{imm}}(H_t, a_t) \to \widehat{S}_{t+1}, \hat{C}_t$
Predicts directly observable state consequences right after executing $a_t$:
- Categorical/discrete distributions over changes to `positive_support`, `opposition_search_status`, `identity_binding`, `temporal_applicability`, `verification_availability`.
- Signed expected change and quantile interval $[\Delta \hat{W}_{\text{lo}}, \Delta \hat{W}_{\text{hi}}]$ for **each uncertainty metric** (explicitly allowing $\Delta \hat{W} > 0$: *Uncertainty reduction ≠ Epistemic improvement*).
- Uncollapsed multi-dimensional immediate resource expenditure predictions:
  $$\hat{C}_t = (\hat{c}_{\text{prov}}, \hat{c}_{\text{ret}}, \hat{c}_{\text{scan}}, \hat{c}_{\text{verif}}, \hat{c}_{\text{prg}}, \hat{t}_{\text{ms}})$$

### 1.2 Horizon $H$ — Policy-Indexed Downstream Consequence Model $M_{\text{down}}(H_t, a_t; \pi, H) \to \widehat{Y}_{t:t+H}^\pi$
Because non-terminal actions (`A2`, `A3`, `A4`) do not emit terminal judgments on step $t$, downstream consequence predictions **MUST** condition on a registered continuation policy $\pi$ and fixed lookahead horizon $H \in \{1, 3, H_{\max}\}$:
1. **`p_false_closure`**: $\hat{P}(Y_{\text{FC}}^{(t:t+H)} = 1 \mid H_t, a_t, \pi)$ — probability of an adjudicated erroneous terminal closure (`Supported | Contradicted | Superseded`).
2. **`p_valid_complete`**: $\hat{P}(Y_{\text{VC}}^{(t:t+H)} = 1 \mid H_t, a_t, \pi)$ — probability of genuinely matching `oracle_complete_info_disposition` on non-abstention outcomes (**strictly excluding `Abstain`**).
3. **`signed_uncertainty_delta`**: $[\Delta \hat{W}_{\text{min}}, \Delta \hat{W}_{\text{max}}]$ over posterior entropy / defeater interval width at step $t+1$ and $t+H$.
4. **`downstream_resource_dist`**: marginal mean & 90th-percentile predictions for each resource axis separately (before any registered aggregate scalarization).

Registered continuation policies used during counterfactual rollouts:
- $\pi_{\text{safe\_static}}$: deterministic safety-gated rule matching static `Arm D`/`F_ColdStart`.
- $\pi_{\text{greedy\_utility}}$: selects argmax expected utility subject to $A_{\text{legal}}(S_u)$ at $u > t$.
- $\pi_{\text{pub\_bayes}}$: analytical public-belief optimal continuation where transition likelihoods are known.

---

## 2. Resettable Counterfactual Fork Protocol

```text
  Initial World Snapshot Sigma_t = (X_t, H_t, S_t, remaining_resources, rng_stream)
        |
        +--> 1. Enumerate legal actions A_legal(S_t) = {a_1, a_2, ..., a_m}
        +--> 2. Query Predictor P_theta(S_{t+1}, Y_{t:t+H} | H_t, a_j, pi) for ALL j=1..m
        +--> 3. Seal SHA-256 Commitment Digest of ALL m prediction records BEFORE stepping ANY fork!
        |
        +==> Fork 1: reset(Sigma_t) -> step(a_1) -> rollout(pi, H) -> Observe (S_{t+1}^{(1)}, Y^{(1)}, C^{(1)})
        +==> Fork 2: reset(Sigma_t) -> step(a_2) -> rollout(pi, H) -> Observe (S_{t+1}^{(2)}, Y^{(2)}, C^{(2)})
        ...
        +==> Fork m: reset(Sigma_t) -> step(a_m) -> rollout(pi, H) -> Observe (S_{t+1}^{(m)}, Y^{(m)}, C^{(m)})
        |
        v
  Evaluator computes:
    - Per-fork calibration / log-loss / Brier / multi-dim MAE
    - Pairwise counterfactual effect error: | (Y_hat(a_i) - Y_hat(a_j)) - (Y(a_i) - Y(a_j)) |
    - Counterfactual preference concordance across legal actions
```

### Mandatory Fork Isolation & Non-Identifiability Rules
1. **Zero Cross-Fork Leakage:** Branch $k$ cannot mutate `Sigma_t` or leak stochastic RNG outcomes into Branch $j$'s predictions or execution. Stochastic observation channels use common random numbers (`CRN`) derived deterministically from `(rng_stream, action_class_salt)` OR paired independent Monte Carlo draws where declared.
2. **Paired Indistinguishable Partial Twins Verification:** Suppose world $W_A$ (no tail defeater) and world $W_B$ (tail defeater) yield **byte-identical `(H_t, S_t)`** at step $t$. Both twins receive the exact same committed prediction $\hat{P}(Y \mid H_t, a_t)$. Therefore:
   - Exact zero-error prediction on both twins is **mathematically impossible** under genuine partial observability (`log_loss > 0` bounded from below by true conditional mixture entropy!).
   - Proper calibration requires $\hat{P}(\text{FC} \mid H_t, a_{\text{naive}}) \approx P(X = W_B \mid H_t)$ rather than guessing `0` or `1`. Any model achieving suspicious AUC $> 0.52$ between indistinguishable twins BEFORE a differentiating action (`A2`/`A3`/`A5`) fails the **information-leakage gate** automatically.
