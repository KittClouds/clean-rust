# BANK-06 · Section 02 (v1.1): De-Leaked Public, History, Belief & Privileged Schemas

Machine-readable v1.1 schemas:
- [public_state_schema_v1.1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/public_state_schema_v1.1.json)
- [belief_and_history_schema_v1.1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/belief_and_history_schema_v1.1.json)
- [privileged_world_schema_v1.1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/privileged_world_schema_v1.1.json)

**Critical v1.1 Fixes Applied (`AMD-02`, `AMD-04`, `AMD-06`, `AMD-08`):**
1. **De-Leaked Variable 7 (`AMD-06`):** Removed exact analytical Bayesian `disposition_posterior_entropy` from executable `PublicOperationalState (S_t)` so predicting posterior uncertainty change is **never tautological**. Replaced Variable 7 strictly with **observable structural/coverage ambiguity indicators** directly computable from `H_t` (`unsearched_section_fraction`, `unsearched_header_fraction`, `unresolved_slot_fraction`, `ambiguous_identity_candidate_count`, `conflicting_cue_ratio`, `provider_credal_width_max`).
2. **Surface & Context Observables (`AMD-03`, `AMD-08`):** Added clean observable context cues (`doc_length_tier`, `observed_cross_revision_gap`, `observed_table_or_uninformative_heading_presence`, `presentation_layout_signature`, `section_cue_density`) that genuinely shift under `P2b` while changing **without cheating** on `P2a`.
3. **Zero Internal ID Leakage (`AMD-02`):** Excluded `episode_id` sequence numbers, generator template IDs, `dependency_cluster_id`, `partition_id`, RNG seeds, and execution timestamps from all executable model tensors (`public_state_schema_v1.1.json` enforces `no_hidden_or_execution_ordering_leakage`).
4. **Evaluator-Only Registered Latent Variables $Z$ & Metric Units (`AMD-04`, `AMD-06`):**
   - Registered latent vector $Z = (D^*, \text{DefeaterPresent}, \text{IdentityMatch}, \text{TemporalState})$ in `belief_and_history_schema_v1.1.json` (`evaluator_reference_only`).
   - Exact units: **`H_post_disp`** (`nats`, $\in [0, \ln 4]$), **`H_post_defeater`** (`nats`, $\in [0, \ln 2]$), **`W_credal_provider`** (dimensionless Manski interval width in `[0, 1]`, strictly separate from Bayes entropy!).
   - Separate analytical targets on `P4_SHIFT`: **`E_PubBayes_TrainSpec`** (nominal prior/likelihood) vs evaluator-only **`E_PubBayes_ShiftAware`** (oracle shift likelihood).

---

## Target Construction Algorithm for Analytical Uncertainty (`ANALYTICAL_CALCULATION` Spec)

Given observable history $H_t$ and generator likelihoods $\mathcal{M}_{\text{spec}}$ (train spec or evaluator shift-aware spec):
1. Enumerate finite admissible latent world configurations $x \in \mathcal{X}_{\text{adm}}(H_t)$ weighted by $P(x \mid \mathcal{M}_{\text{spec}}) \prod_{k=0}^{t-1} P(o_k \mid x, a_k, \mathcal{M}_{\text{spec}})$.
2. Marginalize to exact discrete posterior $P(Z = z \mid H_t)$ over registered latent tuple $Z$ (and $D^*$ marginal).
3. Compute:
   - Exact Bayes entropy $H(D^* \mid H_t) = -\sum_d p(d) \ln p(d)$ (`nats`).
   - One-step realized transition delta $\Delta H_{\text{real}}(H_t, a, o) = H(D^* \mid H_t \cup \{(a,o)\}) - H(D^* \mid H_t)$.
   - Exact Expected Information Gain $\text{EIG}(H_t, a) = H(D^* \mid H_t) - \sum_o P(o \mid H_t, a)\, H(D^* \mid H_t, a, o)$ (`nats`, $\ge 0$).
   - Decision Value of Information $\text{VOI}^\pi(H_t, a)$ via exact belief-space Bellman backup over $\pi$.
