# Target-Blind Information Contract (`Stage B1`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Authorization:** `OWNER_GO__TARGET_BLIND_SITUATIONAL_MEMORY__EXACT_AND_ASSOCIATIVE_SUFFICIENCY`
- **Qualification Status:** `HOLD` (Exploratory Research & Instrument Engineering Only)
- **Frozen Parent Generation:** `DVRVGEN2` (`D:\Kinetic-Kammi\Research-Banks\DV-RV-01\frozen_rendezvous_gen_v2.bin`, `877,755` bytes, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)

## 1. Hard Data-Type & Module Firewall

All operational modules (`src/acquisition/`, `src/exact_register/`, `src/eligibility/`, `src/lifecycle/`, `src/regime/`) accept **ONLY** target-blind `OperationalDocument` and `OperationalCandidate` structs containing:
- `doc_id` (opaque identifier; never inspected for source/corpus branching)
- `generation_id` and `generation_sha256` (pinned to `DVRVGEN2`)
- Raw document `text`, `sentence_spans`, `paragraph_spans`, `section_markers`, and `tokens`
- All `P6_UNION_B02` candidate spans (`start_byte`, `end_byte`, `tok_start`, `tok_end`, `sentence_id`, `paragraph_id`, `section_id`, `surface`, `p6_origin_mask`, `p6_pattern_id`)
- Frozen `DVRVGEN2` Pass-1 outputs (`z_e`, `q`, `z_t`, `r_probs`, `z_u`, `u`, `best_type`, `best_type_prob`, `second_type_prob`, `admitted_pre_bc1`, `bc1_suppressed`, `admitted_post_bc1`, `frozen_disposition`, `feature_digest_u64`, feature counts).

The following fields **DO NOT EXIST** anywhere in the type signatures of the operational modules:
- `GoldOccurrence` / `EvalOccurrence` / gold byte spans / gold entity types
- Gold coreference cluster IDs (`cluster_id`)
- Evaluator masks (`entity_sup`, `type_sup`, `ontology_sup`, `partially_annotated`, `coverage_status`)
- Corpus / source family labels (`source_id`, `la02_partition`, `component_root_id`)
- Accessibility residual oracle labels

Post-execution evaluation (`post_eval` inside `src/bin/wm01b_exact_run.rs`) joins operational predictions to `evaluator_only` JSONLs **exclusively after** all document predictions are finalized and released.

## 2. Operational Relationship Taxonomy (`AQ0..AQ7`)

Every `OperationalRelationship` edge derived by `src/acquisition/mod.rs` carries explicit `origin`, `authority_class` (strictly operational, never gold/oracle), `derivation_rule`, bounded heuristic `strength` in `[0.0, 1.0]` (never claimed as a calibrated probability), `sentence_distance`, `paragraph_distance`, and `causal_for_target`:

| Rule | Origin | Authority Class | Operational Mechanism |
| :--- | :--- | :--- | :--- |
| `AQ0_EXACT_SURFACE` | `ExactSurfaceMatch` | `OP_DETERMINISTIC_EXACT_SURFACE` | Byte-identical eligible surface (excluding stopwords/lowercase pronouns; allows all-caps acronyms like `WHO`) |
| `AQ1_CASE_NORMALIZED` | `CaseFoldedSurfaceMatch` | `OP_DETERMINISTIC_NORMALIZED_SURFACE` | ASCII case-folded surface match where exact bytes differ |
| `AQ2_EXPLICIT_ALIAS` | `ParentheticalAliasPattern`, `AcronymInitialismPattern`, `SurnameSuffixPattern` | `OP_DETERMINISTIC_PATTERN_ALIAS` | Deterministic parenthetical `Long Form (ACR)`, document-wide initialism match, and title/full-name to surname suffix match |
| `AQ3_INTRO_DEFINITION` | `AppositiveCopularPattern` | `OP_DETERMINISTIC_SYNTACTIC_CUE` | Same-sentence appositive/copular cue (`X, a/an/the Y`, `X is/was a Y`, `X known as Y`, `X, or Y`) |
| `AQ4_STRUCTURAL_CONTAINMENT` | `SpanContainmentGeometry` | `OP_DETERMINISTIC_SPAN_GEOMETRY` | Strict byte-interval containment; recorded for structural awareness and excluded from witness corroboration |
| `AQ5_SUPER_ENTITY_RELATION` | `SuperEntityHeadCompatibility` | `OP_DETERMINISTIC_SPAN_GEOMETRY` | Non-overlapping capitalized multi-token phrases sharing head/subphrase structure |
| `AQ6_REPEATED_CONTEXTUAL_COMPAT` | `ContextualWindowOverlap` | `OP_DETERMINISTIC_CONTEXT_HEURISTIC` | Non-overlapping mentions sharing head token and `+/-2` token context overlap |
| `AQ7_COMPETING_CONTRADICTORY` | `FrozenPredictionConflictDetector` | `OP_CONFLICT_SIGNAL` | Linked non-overlapping mentions with conflicting frozen Pass-1 `EntityTyped` or `EntityOutOfOntology` decisions |

## 3. Population Quarantine & Invariance Verification

- **Quarantine Policy:** `StrictCrossBankComponentQuarantine` (`326 DA-REG` = `226 GUM + 100 LitBank`; `160 clean DA-SELECT` = `154 Re-DocRED + 6 CRAFT` after excluding `15040800`, `16110338`, `16579849`, `17022820`; `1,285` Re2 `M1_LLM_ASSISTED` edges stripped; zero access to `*fresh*`, `da_acq*`, `da_cal*`, `Atlas-Q`, `SciER`).
- **Perturbation Invariance:** Verified by `receipts/EVALUATOR-PERTURBATION-RECEIPT.json` that adversarial mutation of gold spans, gold types, gold coref clusters, masks, and source labels produces bit-identical operational outputs, witness states, and relationship graphs.
