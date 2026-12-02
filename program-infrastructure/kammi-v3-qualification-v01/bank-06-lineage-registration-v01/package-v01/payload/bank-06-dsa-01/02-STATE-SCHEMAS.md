# BANK-06 · Section 02: Public, History, Belief & Privileged State Schemas

Machine-readable schemas:
- [public_state_schema_v1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/public_state_schema_v1.json)
- [privileged_world_schema_v1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/privileged_world_schema_v1.json)

---

## 1. Strict Four-Layer Epistemic Separation

Borrowing and extending the `JEV` layer separation (`docs/jev-like-latent-decision-world-schema-v0.1.md`), `BANK-06` enforces a hard cryptographic boundary across four state representations:

```text
[1] PrivilegedWorldState (X_t)        -- Evaluator-only, strictly hashed & withheld from model inputs
        | stochastic/deterministic observation channel
        v
[2] ObservationActionHistory (H_t)    -- Exact append-only sequence of legal actions & observable replies
        | sufficient / lossy state projection
        v
[3] PublicOperationalState (S_t)      -- 10 explicitly structured observable variables + missingness tags
        | exact public-information Bayes/credal filter (analytical reference E) OR learned representation
        v
[4] BeliefState (b_t(X) = P(X_t|H_t)) -- Explicit posterior / credal intervals preserving non-identifiability
```

---

## 2. Ten Operational State Variables inside `PublicOperationalState (S_t)`

Every variable explicitly separates five informational epistemic statuses so no missing state collapses silently into `false` or `zero`:
- `missing` (absent from source), `unsearched` (not yet queried/scanned), `unavailable` (channel blocked/denied), `ambiguous` (multiple conflicting matches), `verified` (grounded or independently checked).

1. **`positive_support`**: Per-obligation-slot status array (`unsearched | partial_keyword_hit | grounded_span | missing | refuted`) plus span provenance hashes.
2. **`opposition_search_status`**: Explicit search coverage status (`unsearched | partial_admitted_only | head_sections_only | all_structural_headers_scanned | full_document_scanned | lexical_gap_warning`) with `headers_inspected / headers_total`.
3. **`identity_binding`**: Entity/operation/baseline binding state (`unsearched | resolved_exact | ambiguous_prefix | cross_document_alias_unresolved | verification_failed`) + candidate match cardinality.
4. **`temporal_applicability`**: Lifecycle alignment across documents/revisions (`unsearched | same_revision_current | cross_revision_historical | explicit_supersession_candidate | conditional_prospective | ambiguous`).
5. **`evidence_visibility`**: Exposed byte/token fractions relative to known document headers, section counts acquired vs available, and `index_coverage_receipt` state.
6. **`provider_competence`**: Context-indexed `[lo, hi]` reliability intervals (`EmpiricalPRGRecord` conditioned on regime/budget/doc-scale slice) + pre-outcome observation count `n_observed`.
7. **`uncertainty`**: Structured vector of measurable epistemic interval widths:
   - `defeater_existence_width` (`hi - lo`)
   - `identity_ambiguity_entropy` (nats over unresolved entity bindings)
   - `temporal_status_entropy`
   - `disposition_posterior_entropy`
8. **`verification_availability`**: Explicit channel legality & availability (`available_structural | available_independent_op | available_human_budgeted | unavailable | exhausted`) without conflating unavailability with falsity.
9. **`remaining_resources`**: Uncollapsed vector `{tokens_budget, scan_bytes_budget, verification_units, prg_ops_budget, wall_ms_budget, peak_memory_mib_cap}`.
10. **`legal_action_constraints`**: Explicit admissibility mask $A_{\text{legal}}(S_t)$ plus blocking reasons per excluded action (e.g., `SubmitOperationalDisposition(Supported)` blocked when `verification_availability == unavailable` and unverified defeaters remain under hard safety rules; State 4/5 authority operations permanently absent).

---

## 3. Markov Sufficiency Audit: $S_t$ vs. Full History $H_t$

**Key Schema Requirement (Section 02 Audit):**
Can $S_t$ alone predict downstream consequences accurately, or does non-Markovian trajectory context in $H_t$ carry irreducible predictive signal?

Potential history dependence explicitly audited by comparing `(S_t, a_t)` vs `(H_t, a_t)`:
- Which exact action types (`AcquirePositiveEvidence`, `SearchPotentialDefeaters`) **previously failed or returned zero novel defeaters** on specific section ranges (avoiding redundant retry loops).
- Cumulative provider disagreement history within the current family (`Provider_A` emitted `Supported` while structural opposition cues triggered).
- Order of acquired evidence sections when `repeated_acquisition_tokens` or section overlap occurs.

`ObservationActionHistory (H_t)` therefore records an ordered list of canonical `StepEvent` frames `{step_idx, action_id, action_args, observation_digest, deltas_on_S, resource_spent_vector}` alongside derived summary $S_t$, allowing strict ablation between **Markov-only `S_t`** predictors and **History-aware `H_t`** predictors.

---

## 4. Privileged World State $X_t$ (`PrivilegedWorldState`, Evaluator-Only Firewall)

Never exposed to any predictor or planner at inference time; hashed before execution and unpacked strictly inside evaluator & counterfactual fork runner:
- `latent_world_id`, `dependency_cluster_id`, `world_template_id` *(withheld)*, `mechanism_signature_hash`, `exogenous_rng_seed`
- `true_defeater_present: bool`, `true_defeater_location` (`head | body | tail_next | table | footnote | cross_doc`)
- `true_identity_match: bool` (whether before/after sections refer to identical harness/operation)
- `true_temporal_state`: exact ground-truth lifecycle state (`StandingSupport | StandingContradiction | ExplicitSupersession | HistoricalEvolution | ConditionalProspective | UnidentifiableUnderLegalChannels`)
- `oracle_gold_disposition`: true justified State-3 operational disposition under legal complete visibility
- `oracle_action_values`: exact evaluator reference metrics (never used as input features)
