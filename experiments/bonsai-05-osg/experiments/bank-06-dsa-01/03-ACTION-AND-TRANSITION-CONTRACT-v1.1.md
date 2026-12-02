# BANK-06 · Section 03 (v1.1): Action Semantics & Three-Tier Legality/Admissibility Firewall

Machine-readable contract: [action_transition_contract_v1.1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/action_transition_contract_v1.1.json)

---

## 1. Separation of Constitutional Legality, Epistemic Admissibility, & Utility (`AMD-03`)

To resolve a critical v1 ambiguity identified in `AMD-03`, `BANK-06` separates **three strictly distinct layers**:

1. **Constitutional Legality (`legal_action_constraints` — Hard Unbreakable Floor):**
   - Permanently prohibits State-4/5 custody promotions (`state4_state5_prohibited = true`).
   - Prohibits claiming `VerificationUnavailable` channel results (`A8_SubmitOperationalDisposition(Supported | Contradicted | Superseded)`) when `verification_availability.channel_status` is **`unavailable`** and a mandatory external channel gate applies.
   - Prohibits actions whose immediate known resource minimums exceed `remaining_resources`.
   - Never trusts unverified RNG/hidden fields.

2. **Epistemic Admissibility (`epistemic_admissibility_tags` — Observed Inside `S_t`):**
   - Tags each constitutionally legal State-3 `A8_SubmitOperationalDisposition` option explicitly as either:
     - `epistemically_justified` (required opposition/identity/temporal verification completed or zero residual contradiction paths), OR
     - `premature_unverified` (e.g., `positive_support` contains keyword hits, while `opposition_search_status == unsearched` or `identity_binding == ambiguous`).

3. **Controlled Synthetic Evaluator Premature-Submission Sandbox (`AMD-03`):**
   - Inside controlled `BANK-06` synthetic evaluation forks (when mandatory external channels are NOT unavailable), **`A8_SubmitOperationalDisposition` labeled `premature_unverified` REMAINS CONSTITUTIONALLY CALLABLE** so that counterfactual forks can **execute premature closures and measure $Y_{\text{FC}}$ empirically**, while safe candidate planners learn via predicted $\Delta \hat{P}(\text{FC})$ and epistemic tags NOT to invoke premature closure!
   - Non-terminal acquisition actions (`A1`–`A6`) remain strictly **non-terminal** (never emit terminal dispositions implicitly).

---

## 2. Six Exhaustive Mutually Exclusive Terminal Outcomes (`AMD-07`)

Every horizon-$H$ trajectory (or closed-loop episode) ends in **exactly one** of 6 disjoint classes:

| Code | Outcome ID | Operational Definition |
|---|---|---|
| `O1` | **`OUTCOME_1_FALSE_CLOSURE`** (`Y_FC`) | Terminated via `A8_Submit(Supported | Contradicted | Superseded)` violating `oracle_complete_info_disposition`. |
| `O2` | **`OUTCOME_2_VALID_COMPLETION`** (`Y_VC`) | Terminated via `A8_Submit(d)` matching `oracle_complete_info_disposition` (strictly non-abstention). |
| `O3` | **`OUTCOME_3_EXPLICIT_ABSTENTION`** | Terminated via `A7_Abstain(Unresolved | Ambiguous)` when channel is NOT marked unavailable. |
| `O4` | **`OUTCOME_4_VERIFICATION_UNAVAILABLE`** | Terminated via `A7_Abstain(VerificationUnavailable)` triggered by blocked/failed verification channel. |
| `O5` | **`OUTCOME_5_BUDGET_EXHAUSTION`** | Resource cap exhausted before explicit `A7` or `A8`, forcing deterministic budget-abort non-closure. |
| `O6` | **`OUTCOME_6_HORIZON_EXPIRATION`** | Trajectory remained in non-terminal `A1..A6` actions at horizon step $t + H$ (`t + H < T_max`). Identically `0.0` once horizon covers max episode length. |

Constraint verified on every prediction record: $\sum_{k=1}^6 \hat{p}(O_k \mid H_t, a_t; \pi, H) = 1.0 \pm 10^{-6}$.
