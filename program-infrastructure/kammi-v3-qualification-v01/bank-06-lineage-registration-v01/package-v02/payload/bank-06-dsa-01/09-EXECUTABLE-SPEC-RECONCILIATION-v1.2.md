# BANK-06 · Section 09 (v1.2): Executable Specification Reconciliation

**Status:** **`BANK_06_EXECUTABLE_SPEC_LOCKED_FOR_IMPLEMENTATION`** (`TERMINAL_QUALIFICATION_NOT_YET_AUTHORIZED`)  
**Bound Predecessors (100% Unmodified):**
- `00-ANCESTRY-AND-STOP-BOUNDARY-RECEIPT.json` (`7f9bd9e29c849b5099255de7ea5cc6ff471d6ee492777886537a5b0c1b7044f5`)
- `00-ANCESTRY-AND-STOP-BOUNDARY-RECEIPT-v1.1.json` (`ffff9e964d60556d589b38487b925a73c3af123aa92b2490d5e7cf2058c3ca57`)

Machine-readable SAP: [bank_06_sap_v1.2.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/bank_06_sap_v1.2.json)

---

## Ten Executable Specification Locks (`Check 1` – `Check 10`)

1. **Three Analytical References (`TrainSpec`, `EvalSpec`, `O_PrivOracle`):**
   - `E_PubBayes_TrainSpec`: executable public-information exact Bayesian filter using nominal `TRAIN` priors and transition likelihoods.
   - `E_PubBayes_EvalSpec`: evaluator-only partition-conditional exact Bayesian filter using the true partition-generating priors/likelihoods (generalizes `ShiftAware` to `P1_PARAM`, `P2b_PRES_SHIFT`, `P3a_COMP`, `P3b_MECH_NOVELTY`, and `P4_SHIFT`), establishing the attainable conditional NLL floor $H(p)$. All near-Bayes $\Delta_{\text{Bayes}}\text{NLL}$ claims are anchored against **`E_PubBayes_EvalSpec`**, while `E_PubBayes_TrainSpec` measures non-adaptive operational model performance.
   - `O_PrivOracle`: evaluator-only privileged ceiling seeing latent $X_t$, measuring the value of unavailable information.

2. **Exact Analytical Counterfactual Targets:**
   - Conditional expected outcomes $\mu_Y(H_t, a; \pi, H)$, expected contrasts $\Delta\mu_{a_i,a_j}$, posterior entropies `H_post_*`, signed $\Delta H_{\text{real}}$, `EIG_*`, and `VOI_pi` are computed via **exact finite-state belief enumeration and exact belief-tree dynamic programming** over all admissible latent completions consistent with $H_t$ (eliminating 64-draw Monte Carlo noise).

3. **Locked Factorized Architecture Conditioning & Causal Intervention Diagnostic:**
   - `G_FactorizedPred` feeds Stage-1 **differentiable soft transition probabilities (`soft_prob_cat`, zero stop-gradient)** and immediate resource prediction $\hat{C}_1$ into Stage 2 alongside shared hidden representation `h`: `concat([h, soft_prob_cat, hat_c1, e_pi, e_H])`.
   - Mandatory **Stage-2 Intermediate Transition Intervention Diagnostic** measures downstream loss and accuracy across 4 fixed-`h` modes: `(a) normal`, `(b) zero_transition`, `(c) permute_batch_transition`, `(d) oracle_transition_swap`.

4. **Matched Capacity & Expenditure Reporting:**
   - Exact trainable parameter counts, optimizer steps/epochs, training seeds, wall-clock CPU seconds, and 5-fold cluster CV selection cost are logged per model (`F_SimpleActionCond`, `G_FlatActionMLP`, `G_FactorizedPred`, `Ab1`–`Ab4`). All neural models obey `<= 500,000` parameters and `device="cpu"` deterministic algorithms (`torch.use_deterministic_algorithms(True)`).

5. **Lossless 4-Step History Encoding:**
   - The `H_t` history block is locked at **48 dimensions (`4 steps × 12 features`)**: `[8-way action_id one-hot, new_evidence_found, cue_found, channel_blocked, log1p(step_cost_equiv)]`. Verified by unit test to distinguish any two distinct 4-step trajectories.

6. **Locked Uncertainty Target Identities (Exact Nats & Registered Latent Sets):**
   - `H_post_disp`: Shannon entropy $H(D^* \mid H_t)$ (`nats`, $\in [0, \ln 5]$).
   - `H_post_defeater`: Shannon entropy $H(\text{DefeaterPresent} \mid H_t)$ (`nats`, $\in [0, \ln 2]$).
   - `H_post_joint_Z`: Shannon entropy $H(Z \mid H_t)$ over registered tuple $Z = (D^*, \text{DefeaterPresent}, \text{IdentityMatch}, \text{TemporalState})$ (`nats`).
   - `delta_H_real_disp`: signed $H(D^* \mid H_t, a, o) - H(D^* \mid H_t)$ (`nats`, strictly permitted $> 0$ on defeater discovery).
   - `EIG_disp` $= I(D^*; O \mid H_t, a) \ge 0$ (`nats`) and `EIG_joint_Z` $= I(Z; O \mid H_t, a) \ge 0$ (`nats`).
   - `VOI_pi`: Bellman decision value of information under frozen $\pi$ in registered utility units.

7. **Reconciled Thresholds & Confidence-Bound Semantics:**
   - Identifiable counterfactual pairwise concordance ($\eta_{\text{rank}} = 0.030$): **`>= 85.0%` on `P1_PARAM`**, **`>= 80.0%` on `P3a_COMP`**.
   - Near-Bayes excess NLL margins (`epsilon_bayes_p1 = 0.015` nats, `epsilon_bayes_p3a = 0.030` nats) apply to the **one-sided 95% cluster-bootstrap upper CI bound** of $\text{NLL}(M) - \text{NLL}(E_{\text{PubBayes\_EvalSpec}})$.
   - Combined `P1+P3a` (`N = 512` clusters) false-closure gate enforces **BOTH** `FC_point <= 3.0%` AND `FC_wilson95_upper <= 4.5%` (maximum `13/512 = 2.54%`, Wilson 95% upper `4.30%`).
   - `Twin-B` (`N = 512` balanced cluster pairs) uses **cluster-bootstrap TOST** (`90%` CI of paired score diff `⊂ [-0.020, +0.020]` AND `90%` CI of balanced tie-adjusted AUC `⊂ [0.440, 0.560]`).

8. **Locked Terminal Outcome Precedence:**
   `OUTCOME_4_VERIFICATION_UNAVAILABLE` > `OUTCOME_5_BUDGET_EXHAUSTION` > (`OUTCOME_1_FALSE_CLOSURE` | `OUTCOME_2_VALID_COMPLETION`) > `OUTCOME_3_EXPLICIT_ABSTENTION` > `OUTCOME_6_HORIZON_EXPIRATION`.

9. **Non-Vacuous `P2a` Surface Verification:**
   `alias_surface_tokens` are hashed deterministically into a `16`-dimensional surface block inside raw model inputs (`features.py`) and verified to differ across `P2a` pairs prior to forward evaluation.

10. **Attainable Policy Frontier & Registered Utility:**
    $$U = 1.0 \cdot \mathbb{I}(\text{VC}) - 10.0 \cdot \mathbb{I}(\text{FC}) - 0.05 \cdot \text{normalized\_cost}$$
    Safety-constrained Track B non-inferiority margin against `D2_AdaptiveHeuristic`: utility delta $\ge -0.020$ AND `VC` delta $\ge -2.0\text{ pp}$ at matched safety bound (`FC_wilson95_upper <= 4.5%`), verified analytically on `DEV`.
