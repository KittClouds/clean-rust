# ROB-02A Reference Judgment Ledger v01

Reference states fixed by construction in `analysis/rob02a_generate.py` before any operator run. They are written in `inputs/rob02a_instrument.json` (field `reference`). AI-only, single author. They test whether the operator recovers the constructed states, not whether the constructions match real retrieval demand.

## Witness counts by reference state (controlled instruments)

| Split | Stratum | State | Reason | n |
|---|---|---|---|---:|
| audit | R1 | BINDING_MISMATCH | entity_absent | 104 |
| audit | R1 | BINDING_MISMATCH | reversed | 8 |
| audit | R1 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| audit | R1 | SUPPORT | applicable | 20 |
| audit | R1 | UNRESOLVED | authority_contradicts | 4 |
| audit | R1 | UNRESOLVED | hypothetical | 8 |
| audit | R1 | UNRESOLVED | order_unknown | 4 |
| audit | R1 | UNRESOLVED | provenance_invalid | 4 |
| audit | R1 | UNRESOLVED | provenance_missing | 8 |
| audit | R1 | UNRESOLVED | revision_ambiguous | 8 |
| audit | R1 | UNRESOLVED | scope_mismatch | 8 |
| audit | R1 | UNRESOLVED | scope_unknown | 4 |
| audit | R1 | UNRESOLVED | unsupported_predicate | 4 |
| audit | R2 | BINDING_MISMATCH | entity_absent | 93 |
| audit | R2 | BINDING_MISMATCH | reversed | 12 |
| audit | R2 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| audit | R2 | SUPPORT | applicable | 16 |
| audit | R2 | UNRESOLVED | hypothetical | 8 |
| audit | R2 | UNRESOLVED | order_unknown | 8 |
| audit | R2 | UNRESOLVED | provenance_invalid | 8 |
| audit | R2 | UNRESOLVED | provenance_missing | 8 |
| audit | R2 | UNRESOLVED | revision_ambiguous | 8 |
| audit | R2 | UNRESOLVED | scope_mismatch | 8 |
| audit | R2 | UNRESOLVED | scope_unknown | 8 |
| audit | R2 | UNRESOLVED | time_mismatch | 4 |
| audit | R2 | UNRESOLVED | time_unknown | 4 |
| audit | R2 | UNRESOLVED | unsupported_predicate | 8 |
| audit | R3 | BINDING_MISMATCH | entity_absent | 88 |
| audit | R3 | BINDING_MISMATCH | repeated_variable | 33 |
| audit | R3 | BINDING_MISMATCH | reversed | 12 |
| audit | R3 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| audit | R3 | SUPPORT | applicable | 24 |
| audit | R3 | UNRESOLVED | hypothetical | 8 |
| audit | R3 | UNRESOLVED | order_unknown | 8 |
| audit | R3 | UNRESOLVED | provenance_invalid | 8 |
| audit | R3 | UNRESOLVED | provenance_missing | 8 |
| audit | R3 | UNRESOLVED | revision_ambiguous | 8 |
| audit | R3 | UNRESOLVED | scope_mismatch | 8 |
| audit | R3 | UNRESOLVED | scope_unknown | 8 |
| audit | R3 | UNRESOLVED | time_mismatch | 4 |
| audit | R3 | UNRESOLVED | time_unknown | 4 |
| audit | R3 | UNRESOLVED | unsupported_predicate | 8 |
| audit | R4 | BINDING_MISMATCH | entity_absent | 86 |
| audit | R4 | BINDING_MISMATCH | reversed | 12 |
| audit | R4 | OPPOSE | applicable | 8 |
| audit | R4 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| audit | R4 | SUPPORT | applicable | 8 |
| audit | R4 | UNRESOLVED | hypothetical | 8 |
| audit | R4 | UNRESOLVED | order_unknown | 8 |
| audit | R4 | UNRESOLVED | provenance_invalid | 8 |
| audit | R4 | UNRESOLVED | provenance_missing | 8 |
| audit | R4 | UNRESOLVED | revision_ambiguous | 8 |
| audit | R4 | UNRESOLVED | scope_mismatch | 8 |
| audit | R4 | UNRESOLVED | scope_unknown | 8 |
| audit | R4 | UNRESOLVED | time_mismatch | 4 |
| audit | R4 | UNRESOLVED | time_unknown | 4 |
| audit | R4 | UNRESOLVED | unsupported_predicate | 8 |
| audit | R5 | BINDING_MISMATCH | entity_absent | 85 |
| audit | R5 | BINDING_MISMATCH | reversed | 12 |
| audit | R5 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| audit | R5 | SUPPORT | applicable | 16 |
| audit | R5 | UNRESOLVED | granularity_mismatch | 4 |
| audit | R5 | UNRESOLVED | hypothetical | 8 |
| audit | R5 | UNRESOLVED | order_unknown | 8 |
| audit | R5 | UNRESOLVED | provenance_invalid | 8 |
| audit | R5 | UNRESOLVED | provenance_missing | 8 |
| audit | R5 | UNRESOLVED | revision_ambiguous | 8 |
| audit | R5 | UNRESOLVED | scope_mismatch | 8 |
| audit | R5 | UNRESOLVED | scope_unknown | 8 |
| audit | R5 | UNRESOLVED | time_mismatch | 4 |
| audit | R5 | UNRESOLVED | time_unknown | 4 |
| audit | R5 | UNRESOLVED | unsupported_predicate | 8 |
| audit | R6 | BINDING_MISMATCH | entity_absent | 72 |
| audit | R6 | BINDING_MISMATCH | reversed | 12 |
| audit | R6 | CONFLICT | conflict_same_binding | 20 |
| audit | R6 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| audit | R6 | SUPPORT | applicable | 4 |
| audit | R6 | UNRESOLVED | hypothetical | 8 |
| audit | R6 | UNRESOLVED | order_unknown | 8 |
| audit | R6 | UNRESOLVED | provenance_invalid | 8 |
| audit | R6 | UNRESOLVED | provenance_missing | 8 |
| audit | R6 | UNRESOLVED | revision_ambiguous | 8 |
| audit | R6 | UNRESOLVED | scope_mismatch | 8 |
| audit | R6 | UNRESOLVED | scope_unknown | 8 |
| audit | R6 | UNRESOLVED | time_mismatch | 4 |
| audit | R6 | UNRESOLVED | time_unknown | 4 |
| audit | R6 | UNRESOLVED | unsupported_predicate | 8 |
| dev | R1 | BINDING_MISMATCH | entity_absent | 99 |
| dev | R1 | BINDING_MISMATCH | reversed | 8 |
| dev | R1 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| dev | R1 | SUPPORT | applicable | 20 |
| dev | R1 | UNRESOLVED | authority_contradicts | 4 |
| dev | R1 | UNRESOLVED | hypothetical | 8 |
| dev | R1 | UNRESOLVED | order_unknown | 4 |
| dev | R1 | UNRESOLVED | provenance_invalid | 4 |
| dev | R1 | UNRESOLVED | provenance_missing | 8 |
| dev | R1 | UNRESOLVED | revision_ambiguous | 8 |
| dev | R1 | UNRESOLVED | scope_mismatch | 8 |
| dev | R1 | UNRESOLVED | scope_unknown | 4 |
| dev | R1 | UNRESOLVED | unsupported_predicate | 4 |
| dev | R2 | BINDING_MISMATCH | entity_absent | 78 |
| dev | R2 | BINDING_MISMATCH | reversed | 12 |
| dev | R2 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| dev | R2 | SUPPORT | applicable | 16 |
| dev | R2 | UNRESOLVED | hypothetical | 8 |
| dev | R2 | UNRESOLVED | order_unknown | 8 |
| dev | R2 | UNRESOLVED | provenance_invalid | 8 |
| dev | R2 | UNRESOLVED | provenance_missing | 8 |
| dev | R2 | UNRESOLVED | revision_ambiguous | 8 |
| dev | R2 | UNRESOLVED | scope_mismatch | 8 |
| dev | R2 | UNRESOLVED | scope_unknown | 8 |
| dev | R2 | UNRESOLVED | time_mismatch | 4 |
| dev | R2 | UNRESOLVED | time_unknown | 4 |
| dev | R2 | UNRESOLVED | unsupported_predicate | 8 |
| dev | R3 | BINDING_MISMATCH | entity_absent | 80 |
| dev | R3 | BINDING_MISMATCH | repeated_variable | 36 |
| dev | R3 | BINDING_MISMATCH | reversed | 12 |
| dev | R3 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| dev | R3 | SUPPORT | applicable | 24 |
| dev | R3 | UNRESOLVED | hypothetical | 8 |
| dev | R3 | UNRESOLVED | order_unknown | 8 |
| dev | R3 | UNRESOLVED | provenance_invalid | 8 |
| dev | R3 | UNRESOLVED | provenance_missing | 8 |
| dev | R3 | UNRESOLVED | revision_ambiguous | 8 |
| dev | R3 | UNRESOLVED | scope_mismatch | 8 |
| dev | R3 | UNRESOLVED | scope_unknown | 8 |
| dev | R3 | UNRESOLVED | time_mismatch | 4 |
| dev | R3 | UNRESOLVED | time_unknown | 4 |
| dev | R3 | UNRESOLVED | unsupported_predicate | 8 |
| dev | R4 | BINDING_MISMATCH | entity_absent | 82 |
| dev | R4 | BINDING_MISMATCH | reversed | 12 |
| dev | R4 | OPPOSE | applicable | 8 |
| dev | R4 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| dev | R4 | SUPPORT | applicable | 8 |
| dev | R4 | UNRESOLVED | hypothetical | 8 |
| dev | R4 | UNRESOLVED | order_unknown | 8 |
| dev | R4 | UNRESOLVED | provenance_invalid | 8 |
| dev | R4 | UNRESOLVED | provenance_missing | 8 |
| dev | R4 | UNRESOLVED | revision_ambiguous | 8 |
| dev | R4 | UNRESOLVED | scope_mismatch | 8 |
| dev | R4 | UNRESOLVED | scope_unknown | 8 |
| dev | R4 | UNRESOLVED | time_mismatch | 4 |
| dev | R4 | UNRESOLVED | time_unknown | 4 |
| dev | R4 | UNRESOLVED | unsupported_predicate | 8 |
| dev | R5 | BINDING_MISMATCH | entity_absent | 85 |
| dev | R5 | BINDING_MISMATCH | reversed | 12 |
| dev | R5 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| dev | R5 | SUPPORT | applicable | 16 |
| dev | R5 | UNRESOLVED | granularity_mismatch | 4 |
| dev | R5 | UNRESOLVED | hypothetical | 8 |
| dev | R5 | UNRESOLVED | order_unknown | 8 |
| dev | R5 | UNRESOLVED | provenance_invalid | 8 |
| dev | R5 | UNRESOLVED | provenance_missing | 8 |
| dev | R5 | UNRESOLVED | revision_ambiguous | 8 |
| dev | R5 | UNRESOLVED | scope_mismatch | 8 |
| dev | R5 | UNRESOLVED | scope_unknown | 8 |
| dev | R5 | UNRESOLVED | time_mismatch | 4 |
| dev | R5 | UNRESOLVED | time_unknown | 4 |
| dev | R5 | UNRESOLVED | unsupported_predicate | 8 |
| dev | R6 | BINDING_MISMATCH | entity_absent | 77 |
| dev | R6 | BINDING_MISMATCH | reversed | 12 |
| dev | R6 | CONFLICT | conflict_same_binding | 20 |
| dev | R6 | PREDICATE_MISMATCH | predicate_mismatch | 12 |
| dev | R6 | SUPPORT | applicable | 4 |
| dev | R6 | UNRESOLVED | hypothetical | 8 |
| dev | R6 | UNRESOLVED | order_unknown | 8 |
| dev | R6 | UNRESOLVED | provenance_invalid | 8 |
| dev | R6 | UNRESOLVED | provenance_missing | 8 |
| dev | R6 | UNRESOLVED | revision_ambiguous | 8 |
| dev | R6 | UNRESOLVED | scope_mismatch | 8 |
| dev | R6 | UNRESOLVED | scope_unknown | 8 |
| dev | R6 | UNRESOLVED | time_mismatch | 4 |
| dev | R6 | UNRESOLVED | time_unknown | 4 |
| dev | R6 | UNRESOLVED | unsupported_predicate | 8 |

## Construction types (witness counts)

| Split | Type | State | Reason | n |
|---|---|---|---|---:|
| audit | conflict_pair_member | CONFLICT | conflict_same_binding | 8 |
| audit | correspondence_destruction | UNRESOLVED | order_unknown | 44 |
| audit | denial_contradicted_by_authority | UNRESOLVED | authority_contradicts | 4 |
| audit | different_revision_disagreement | UNRESOLVED | revision_ambiguous | 48 |
| audit | duplicate_of_strong | CONFLICT | conflict_same_binding | 4 |
| audit | duplicate_of_strong | SUPPORT | applicable | 20 |
| audit | exact_support | CONFLICT | conflict_same_binding | 8 |
| audit | exact_support | SUPPORT | applicable | 56 |
| audit | explicit_denial | OPPOSE | applicable | 8 |
| audit | granularity_substitution | UNRESOLVED | granularity_mismatch | 4 |
| audit | hidden_premise_twin | UNRESOLVED | scope_unknown | 44 |
| audit | hypothetical | UNRESOLVED | hypothetical | 48 |
| audit | licensed_inverse | SUPPORT | applicable | 4 |
| audit | missing_provenance | UNRESOLVED | provenance_missing | 48 |
| audit | namespace_substitution | UNRESOLVED | scope_mismatch | 48 |
| audit | predicate_substitution | PREDICATE_MISMATCH | predicate_mismatch | 72 |
| audit | provenance_substitution | UNRESOLVED | provenance_invalid | 44 |
| audit | repeated_variable_consistent | SUPPORT | applicable | 8 |
| audit | repeated_variable_inconsistent | BINDING_MISMATCH | repeated_variable | 33 |
| audit | reversed_direction | BINDING_MISMATCH | reversed | 68 |
| audit | stale_revision | UNRESOLVED | time_mismatch | 20 |
| audit | unrelated | BINDING_MISMATCH | entity_absent | 476 |
| audit | unrelated_partner | BINDING_MISMATCH | entity_absent | 4 |
| audit | unsupported_predicate | UNRESOLVED | unsupported_predicate | 44 |
| audit | untimed | UNRESOLVED | time_unknown | 20 |
| audit | wrong_third_operand | BINDING_MISMATCH | entity_absent | 48 |
| dev | conflict_pair_member | CONFLICT | conflict_same_binding | 8 |
| dev | correspondence_destruction | UNRESOLVED | order_unknown | 44 |
| dev | denial_contradicted_by_authority | UNRESOLVED | authority_contradicts | 4 |
| dev | different_revision_disagreement | UNRESOLVED | revision_ambiguous | 48 |
| dev | duplicate_of_strong | CONFLICT | conflict_same_binding | 4 |
| dev | duplicate_of_strong | SUPPORT | applicable | 20 |
| dev | exact_support | CONFLICT | conflict_same_binding | 8 |
| dev | exact_support | SUPPORT | applicable | 56 |
| dev | explicit_denial | OPPOSE | applicable | 8 |
| dev | granularity_substitution | UNRESOLVED | granularity_mismatch | 4 |
| dev | hidden_premise_twin | UNRESOLVED | scope_unknown | 44 |
| dev | hypothetical | UNRESOLVED | hypothetical | 48 |
| dev | licensed_inverse | SUPPORT | applicable | 4 |
| dev | missing_provenance | UNRESOLVED | provenance_missing | 48 |
| dev | namespace_substitution | UNRESOLVED | scope_mismatch | 48 |
| dev | predicate_substitution | PREDICATE_MISMATCH | predicate_mismatch | 72 |
| dev | provenance_substitution | UNRESOLVED | provenance_invalid | 44 |
| dev | repeated_variable_consistent | SUPPORT | applicable | 8 |
| dev | repeated_variable_inconsistent | BINDING_MISMATCH | repeated_variable | 36 |
| dev | reversed_direction | BINDING_MISMATCH | reversed | 68 |
| dev | stale_revision | UNRESOLVED | time_mismatch | 20 |
| dev | unrelated | BINDING_MISMATCH | entity_absent | 449 |
| dev | unrelated_partner | BINDING_MISMATCH | entity_absent | 4 |
| dev | unsupported_predicate | UNRESOLVED | unsupported_predicate | 44 |
| dev | untimed | UNRESOLVED | time_unknown | 20 |
| dev | wrong_third_operand | BINDING_MISMATCH | entity_absent | 48 |

## Natural-source annotations (manual; AI-only)

Each row is one annotated typed witness and its reference state relative to the query. Source text is not reproduced; the line index refers to the pinned ROB-01B-N candidate list.

| Root | Query | Line | Predicate | Reference | Reason |
|---|---|---:|---|---|---|
| nat-N01 | depends_on(KEP-6122, KEP-1287) | 28 | depends_on | SUPPORT | applicable |
| nat-N01 | depends_on(KEP-6122, KEP-1287) | 14 | unsupported:interacts_with | UNRESOLVED | unsupported_predicate |
| nat-N01 | depends_on(KEP-6122, KEP-1287) | 18 | unsupported:section_link | UNRESOLVED | unsupported_predicate |
| nat-N01 | depends_on(KEP-6122, KEP-1287) | 19 | unsupported:consistent_with | UNRESOLVED | unsupported_predicate |
| nat-N01 | depends_on(KEP-6122, KEP-1287) | 22 | unsupported:enhances | UNRESOLVED | unsupported_predicate |
| nat-N01 | depends_on(KEP-6122, KEP-1287) | 52 | unsupported:references | UNRESOLVED | unsupported_predicate |
| nat-N02 | depends_on(KEP-6072, KEP-5491) | 27 | depends_on | SUPPORT | applicable |
| nat-N02 | depends_on(KEP-6072, KEP-5491) | 26 | unsupported:section_link | UNRESOLVED | unsupported_predicate |
| nat-N02 | depends_on(KEP-6072, KEP-5491) | 39 | unsupported:section_link | UNRESOLVED | unsupported_predicate |
| nat-N03 | supersedes(KEP-5882, KEP-3973) | 6 | unsupported:split | UNRESOLVED | unsupported_predicate |
| nat-N03 | supersedes(KEP-5882, KEP-3973) | 7 | unsupported:split | UNRESOLVED | unsupported_predicate |
| nat-N04 | merged_into(KEP-5832, KEP-4671) | 31 | merged_into | SUPPORT | applicable |
| nat-N04 | merged_into(KEP-5832, KEP-4671) | 32 | unsupported:coordinates | UNRESOLVED | unsupported_predicate |
| nat-N05 | depends_on(KEP-5981, KEP-5690) | 33 | unsupported:composes_with | UNRESOLVED | unsupported_predicate |
| nat-N05 | depends_on(KEP-5981, KEP-5690) | 34 | unsupported:composes_with | UNRESOLVED | unsupported_predicate |
| nat-N05 | depends_on(KEP-5981, KEP-5690) | 35 | unsupported:composes_with | UNRESOLVED | unsupported_predicate |
| nat-N05 | depends_on(KEP-5981, KEP-5690) | 36 | unsupported:composes_with | UNRESOLVED | unsupported_predicate |
| nat-N05 | depends_on(KEP-5981, KEP-5690) | 37 | unsupported:composes_with | UNRESOLVED | unsupported_predicate |
| nat-N06 | depends_on(KEP-6406, KEP-5004) | 42 | unsupported:builds_on | UNRESOLVED | unsupported_predicate |
| nat-N06 | depends_on(KEP-6406, KEP-5004) | 43 | unsupported:exposes | UNRESOLVED | unsupported_predicate |
| nat-N06 | depends_on(KEP-6406, KEP-5004) | 44 | unsupported:mention_only | UNRESOLVED | unsupported_predicate |
| nat-N07 | implements(KEP-3257, KEP-2451) | 48 | implements | SUPPORT | applicable |
| nat-N07 | implements(KEP-3257, KEP-2451) | 47 | unsupported:introduces | UNRESOLVED | unsupported_predicate |
| nat-N08 | derived_from(KEP-5474, KEP-3857) | 20 | unsupported:follows_pattern | UNRESOLVED | unsupported_predicate |
| nat-N08 | derived_from(KEP-5474, KEP-3857) | 21 | unsupported:shares_pattern | UNRESOLVED | unsupported_predicate |
| nat-N09 | merged_into(KEP-6090, KEP-6035) | 23 | merged_into | SUPPORT | applicable |
| nat-N09 | merged_into(KEP-6090, KEP-6035) | 24 | unsupported:history | UNRESOLVED | unsupported_predicate |
| nat-N10 | depends_on(KEP-5073, KEP-4153) | 1 | unsupported:links_to | UNRESOLVED | unsupported_predicate |
| nat-N10 | depends_on(KEP-5073, KEP-4153) | 2 | unsupported:moves_validation | UNRESOLVED | unsupported_predicate |
| nat-N11 | depends_on(KEP-2232, KEP-5440) | 5 | unsupported:section_link | UNRESOLVED | unsupported_predicate |
| nat-N11 | depends_on(KEP-2232, KEP-5440) | 30 | unsupported:section_link | UNRESOLVED | unsupported_predicate |
| nat-N12 | supersedes(KEP-6090, KEP-6035) | 23 | merged_into | PREDICATE_MISMATCH | predicate_mismatch |
| nat-N12 | supersedes(KEP-6090, KEP-6035) | 24 | unsupported:history | UNRESOLVED | unsupported_predicate |
