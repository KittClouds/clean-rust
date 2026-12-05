# V01 64-Document Discrepancy Adjudication

Scope: denominator 64, limited to the crosswalk-recorded DEV rows in v01. Only selected B1-B8 English inputs and generated gold rows, the public schema, saved blind annotations, and prior reconciliation records were read. No generator source, other DEV/TRAIN rows, model, external retrieval, or R2 qualification material was inspected. V01 was not modified. Judgements are against observable English; neither gold nor blind annotations are treated as truth authority. Outputs remain local and Library-blocked.

Coverage: 64 document rows; 276 prior issue IDs plus 2 carried-forward ambiguity notes; 342 JSONL rows total.

## Counts by category

| Category | Issue rows tagged | Distinct documents |
|---|---:|---:|
| generator_defect | 76 | 44 |
| renderer_defect | 8 | 4 |
| validator_error | 92 | 48 |
| annotation_policy_ambiguity | 212 | 60 |
| schema_limitation | 76 | 52 |
| scoring_alignment_defect | 138 | 40 |
| genuine_linguistic_ambiguity | 20 | 14 |

## Unique causal classes

46 distinct causal classes were identified.

- adjacent_duplicate_name_without_separator
- alias_cluster_split_affects_record
- also_uses_name_alias_cue
- appositive_nominal_span_policy
- carry_context_coverage
- carry_kind_and_role_policy
- condition_in_temporal_scope
- discourse_artifact_mentions
- discourse_record_mentions
- document_wide_evidence_span
- downpour_scope_omitted
- event_directionality_convention
- event_mention_in_temporal_modifier
- event_nominal_coverage
- expletive_it
- explicit_inspection_event_omitted
- explicit_later_scope_dropped
- explicit_sign_claim_missing_from_target
- generic_conditional_entity
- hypothetical_future_temporality
- inside_within_contains_normalization
- interaction_predicate_canonicalization
- location_relation_role_kind_policy
- negative_modal_scope
- nested_human_nominal_policy
- nested_unresolved_nominal_alignment
- no_deontic_modality_value
- non_temporal_scope_value
- open_predicate_role_vocabulary
- protection_kind_role_policy
- relative_clause_span_boundary
- relative_pronoun_coverage
- reported_placement_kind_predicate_policy
- reported_source_as_temporal_scope
- reported_speech_event_omitted
- semantic_record_pairing_by_kind
- send_dispatch_predicate_alias
- source_note_as_temporal_scope
- spoke_with_relation_omitted
- state_time_from_reporting_verb
- subordinate_state_claim_clause_coverage
- temporal_scope_field_misuse
- tense_to_temporal_state_policy
- unresolved_signer_span_alignment
- whole_document_evidence_overbreadth
- word_boundary_name_matcher

## Main findings

- Clear blind validator errors include recognition of concatenated names, carry extraction in context, expletive It, superseded/current state extraction, alias linking, and overly broad evidence spans.
- Clear gold-target omissions include explicit inspection, conversation, speech events, state-clause coverage, and referential event/document mentions.
- Many exact-label mismatches are representational: the schema leaves predicates and roles free-form and does not define canonical predicates, record-kind boundaries, or event directionality.
- Four signer cases remain unresolved in English. Gold and blind both abstain; the prior disagreement was principally span alignment. Two negative-modal cases remain ambiguous between prohibition and epistemic non-occurrence.

## Limits

Only the 64 reviewed DEV documents were adjudicated; no claim is made about the other 3,776. Some differences are policy/schema or alignment artifacts rather than semantic disagreements. Renderer and validator causes are local artifact attributions, not source-code findings. No Library import, qualification, deployment, or protected action occurred.
