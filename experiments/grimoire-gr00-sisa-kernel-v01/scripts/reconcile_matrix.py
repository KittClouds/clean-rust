#!/usr/bin/env python3
"""Adds v02 status fields to the GR-00 completeness matrix. v01 fields are not altered.

Usage: python -I reconcile_matrix.py <experiment-root>
Every 't:NAME' evidence reference must name a test function present in k0_contract.rs.
Defect rows take their status from receipts/DEFECT-INJECTION-RECEIPT-V02.json.
"""
import json
import os
import re
import sys
from collections import Counter

ROOT = sys.argv[1]
MATRIX = os.path.join(ROOT, "GR00-K0-COMPLETENESS-MATRIX-V01.json")
TESTS = os.path.join(ROOT, "workspace", "crates", "grimoire-k0", "tests", "k0_contract.rs")
DEFECT = os.path.join(ROOT, "receipts", "DEFECT-INJECTION-RECEIPT-V02.json")
VOCAB = {"IMPLEMENTED", "PARTIAL", "DEFERRED", "NONCONFORMING", "UNVERIFIED"}
DIFF = "receipts/DEV-DIFFERENTIAL-RECEIPT-V02.json"
GATE = "receipts/GR00-V02-GATE-E-CHECKS.json"
MANV = "manifests/GR00-V02-SOURCE-MANIFEST-VERIFY.json"

# Row data: ID | STATUS | IMPLEMENTATION | EVIDENCE (comma-separated; t:NAME = test, DIFF/GATE/MANV = receipts) | NOTE
ROWS = """
OG-02.1|IMPLEMENTED|workspace/Cargo.toml|GATE,t:algebra_laws_hold_exhaustively|two-member workspace builds offline
OG-02.2|IMPLEMENTED|contracts/ (GR00-ARCHITECTURE-V01, GR00-MATH-CONTRACT-V01, GR00-CANONICALIZATION-CONTRACT-V01, GR00-CONFORMANCE-CONTRACT-V01, GR00-AUTHORITY-BOUNDARY-V01, GR00-K0-CONTRACT-V02 and ADDENDUM-01)|contract documents present|authority is documented as a boundary; no authority grant is implemented
OG-02.3|IMPLEMENTED|manifests/GR00-V02-SOURCE-MANIFEST.json|MANV|recomputed and matched for every listed file
OG-02.4|PARTIAL|fixtures/dev-population-v02.gr00|manifests/GR00-V02-FIXTURE-MANIFEST.json|development population only; terminal population not generated
OG-02.5|IMPLEMENTED|reference/gr00_v02_reference.py|DIFF|byte-equal on the development population
OG-02.6|PARTIAL|workspace/crates/grimoire-k0|GATE,DIFF|K0 subset; terminal scope and reserved extensions not implemented
OG-02.7|PARTIAL|scripts/compare_v02.py, scripts/defect_inject_v02.py, workspace tests|DIFF,GATE|terminal verification harness not built
OG-02.8|DEFERRED|none|none|benchmark harness not started; follows correctness qualification (owner order)
OG-02.9|PARTIAL|receipts/ (differential, defect, gate, manifests)|DIFF,GATE|performance, terminal and integrity receipts not produced
OG-02.10|IMPLEMENTED|manifests/GR00-EXPOSURE-LEDGER-V01.json|manifests/GR00-EXPOSURE-LEDGER-V01.json|records no network, credentials, pushes or custody writes; Library write recorded separately when made
OG-02.11|IMPLEMENTED|GR00-TERMINAL-READINESS-V02.md|GR00-TERMINAL-READINESS-V02.md|disposition GR00_SISA_K0_HOLD recorded
OG-02.12|IMPLEMENTED|experiment folder only|GR00-EXPOSURE-LEDGER-V01|no push, merge, tag or writes to other projects
OG-02.13|IMPLEMENTED|manifests/GR00-DEPENDENCY-MANIFEST-V01.json|GATE,manifests/GR00-DEPENDENCY-MANIFEST-V01.json|external crates are the sha2 0.10 closure; no cross-project dependency
OG-02.14|IMPLEMENTED|workspace/crates/grimoire-k0/src/lib.rs|GATE|#![forbid(unsafe_code)] present; no unsafe in source
OG-02.15|IMPLEMENTED|manifests/GR00-DEPENDENCY-MANIFEST-V01.json|GATE|no GPU, model or neural crate in the closure
OG-03.1|PARTIAL|src/validate.rs, src/store.rs, src/eval.rs|t:assert_does_not_admit_evidence,t:free_variable_at_expression_root_is_rejected|closed propositions have private fields and assertions and evidence are separate stores; no distinct UnvalidatedExpression type
OG-04.1|IMPLEMENTED|contracts/GR00-K0-CONTRACT-V02.md, contracts/GR00-K0-CONTRACT-V02-ADDENDUM-01.md|commit 789ca0d0 precedes implementation|contract v02 committed before implementation; addendum recorded before the reference and defect runs
OG-04.2|IMPLEMENTED|contracts/GR00-K0-CONTRACT-V02-ADDENDUM-01.md|none|no fundamental ambiguity arose; each interpretation is recorded (I-01 to I-14), not silently chosen
OG-05.1|IMPLEMENTED|src/ir.rs (Prop::Rel), src/validate.rs|t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|
OG-05.2|PARTIAL|src/signature.rs (predicate, version, roles)|t:predicate_arity_and_type_violations_are_rejected_before_evaluation|no result_type field; K0 predicates yield propositions
OG-05.3|PARTIAL|src/signature.rs (Role id and type)|t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|cardinality is fixed at exactly one (K0)
OG-05.4|IMPLEMENTED|src/validate.rs (MISSING_ROLE, DUPLICATE_ROLE)|t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|
OG-05.5|IMPLEMENTED|src/validate.rs (UNKNOWN_PREDICATE)|t:predicate_arity_and_type_violations_are_rejected_before_evaluation|
OG-05.6|IMPLEMENTED|src/validate.rs (MISSING_ROLE)|t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|
OG-05.7|IMPLEMENTED|src/validate.rs (DUPLICATE_ROLE)|t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|
OG-05.8|IMPLEMENTED|src/validate.rs (UNDECLARED_ROLE)|t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|
OG-05.9|IMPLEMENTED|src/validate.rs (ROLE_TYPE)|t:predicate_arity_and_type_violations_are_rejected_before_evaluation|
OG-05.10|IMPLEMENTED|src/registry.rs (GenerationMismatch)|t:unpublished_generation_is_a_mismatch,t:published_generations_are_immutable_and_replayable|
OG-05.11|IMPLEMENTED|src/validate.rs (UNBOUND_VARIABLE)|t:lexical_scope_rejects_unbound_variables_even_in_empty_domains|
OG-05.12|IMPLEMENTED|src/ident.rs (MAX_ARITY 32), src/syntax.rs|t:arity_identifier_and_literal_limits_are_declared_outcomes|arbitrary finite arity within the declared limit
OG-05.13|IMPLEMENTED|src/signature.rs, src/validate.rs|DIFF|predicate R@1 with three roles in the population; no triple shape hard-coded
OG-06.1|PARTIAL|src/types.rs (Entity, Bool, I64, U64, Str), src/registry.rs|t:equality_is_exact_and_typed|Concept, Relation, Domain and Context are registry or syntactic objects, not typed values; no Variable<T> or Query type
OG-06.2|DEFERRED|src/syntax.rs (reserved heads rejected)|t:reserved_and_unknown_heads_are_distinct|Event, Time, Action, Effect are rejected as unsupported; boundary only, not implemented
OG-06.3|IMPLEMENTED|src/registry.rs (concepts)|t:unknown_entity_and_concept_are_rejected,t:published_concept_type_membership_is_evidence_based|
OG-06.4|IMPLEMENTED|src/signature.rs, src/registry.rs|t:predicate_arity_and_type_violations_are_rejected_before_evaluation|
OG-06.5|IMPLEMENTED|src/eval.rs (generic over signatures; no per-predicate code)|DIFF|population declares P, Q and R with no change to the evaluator
OG-06.6|UNVERIFIED|src/registry.rs|none|no test asserts that a declared predicate yields no symmetry or transitivity
OG-06.7|IMPLEMENTED|src/types.rs (Bool, I64, U64, Str)|t:literal_rules_are_exact|Str is hex-encoded in canonical form; empty string not representable (R-28, addendum I-02)
OG-06.8|IMPLEMENTED|src/eval.rs, src/validate.rs (EQUAL_TYPES)|t:equality_is_exact_and_typed|
OG-06.9|IMPLEMENTED|src/validate.rs (EQUAL_TYPES, ROLE_TYPE; no coercion)|t:equality_is_exact_and_typed,t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|
OG-07.1|IMPLEMENTED|src/ir.rs (Term::Ref), src/validate.rs|t:unknown_entity_and_concept_are_rejected|
OG-07.2|IMPLEMENTED|src/ir.rs (Term::Var, de Bruijn index), src/validate.rs|t:nested_quantifier_and_shadowing_resolve_to_innermost_binder|
OG-07.3|IMPLEMENTED|src/types.rs, src/syntax.rs (value forms)|t:literal_rules_are_exact|
OG-07.4|IMPLEMENTED|src/ir.rs (Prop::Type), src/validate.rs (UNKNOWN_CONCEPT, TYPE_TERM), src/eval.rs|t:published_concept_type_membership_is_evidence_based|
OG-07.5|IMPLEMENTED|src/ir.rs (Prop::Rel), src/eval.rs|t:absent_atom_is_unknown_not_refuted,t:negation_swaps_supported_and_refuted_in_evaluation|
OG-07.6|IMPLEMENTED|src/ir.rs (Prop::Equal), src/validate.rs (EQUAL_TYPES)|t:equality_is_exact_and_typed|
OG-07.7|IMPLEMENTED|src/ir.rs (Prop::True), src/eval.rs|DIFF|true is generated in populated ASK queries and agrees with the reference
OG-07.8|IMPLEMENTED|src/ir.rs (Prop::False), src/eval.rs|DIFF|false is generated in populated ASK queries and agrees with the reference
OG-07.9|IMPLEMENTED|src/eval.rs (Prop::Not), src/algebra.rs|t:negation_swaps_supported_and_refuted_in_evaluation,t:double_negation_agrees_in_evaluation_for_every_status|
OG-07.10|IMPLEMENTED|src/eval.rs, src/canon.rs (flatten, sort, deduplicate)|t:and_is_commutative_flattened_and_deduplicated|binary and n-ary accepted (n-ary by flattening)
OG-07.11|IMPLEMENTED|src/eval.rs, src/algebra.rs|t:or_table_matches_definition_for_all_sixteen_cases,t:algebra_truth_tables_are_exact|binary and n-ary accepted
OG-07.12|IMPLEMENTED|src/eval.rs (complete and incomplete policies)|t:complete_domain_existential_refutation,t:incomplete_domain_never_refutes_existential|
OG-07.13|IMPLEMENTED|src/eval.rs (complete and incomplete policies)|t:complete_domain_universal_support,t:incomplete_domain_never_supports_universal|
OG-07.14|IMPLEMENTED|src/store.rs (record_assertion)|t:assert_does_not_admit_evidence|
OG-07.15|IMPLEMENTED|src/eval.rs (ask)|DIFF,t:known_existential_witness_is_supported|
OG-07.16|IMPLEMENTED|src/eval.rs (find)|t:find_classifies_each_candidate,t:find_reports_contradictions_as_both|default SUPPORTED-only view is a residual gap (OG-14.3)
OG-07.17|IMPLEMENTED|src/syntax.rs (translation accepts only listed heads)|t:reserved_and_unknown_heads_are_distinct|
OG-08.1|IMPLEMENTED|src/syntax.rs (UnsupportedInstruction)|t:reserved_and_unknown_heads_are_distinct|
OG-08.2|IMPLEMENTED|src/syntax.rs (no placeholder evaluation)|t:reserved_and_unknown_heads_are_distinct|reserved heads return an error, not a value
OG-09.1|IMPLEMENTED|src/ir.rs (typed enums)|t:canonical_form_matches_contract_grammar|
OG-09.2|PARTIAL|src/validate.rs (ClosedProposition, OpenFind)|t:free_variable_at_expression_root_is_rejected|no separate UnvalidatedExpression type; raw text is the unvalidated form
OG-09.3|IMPLEMENTED|src/validate.rs (only validate_closed produces ClosedProposition; private fields); src/eval.rs takes ClosedProposition|t:lexical_scope_rejects_unbound_variables_even_in_empty_domains|enforced by the type system; no compile-fail test
OG-09.4|IMPLEMENTED|src/syntax.rs, src/fixture.rs|DIFF|
OG-09.5|IMPLEMENTED|src/syntax.rs (S-expression only); no parser dependency|GATE|no natural-language parser in the closure
OG-10.1|IMPLEMENTED|src/algebra.rs|t:algebra_truth_tables_are_exact|
OG-10.2|IMPLEMENTED|src/algebra.rs (not)|t:algebra_truth_tables_are_exact,t:negation_swaps_supported_and_refuted_in_evaluation|all four NOT cases asserted explicitly
OG-10.3|IMPLEMENTED|src/algebra.rs|t:and_table_matches_definition_for_all_sixteen_cases,t:or_table_matches_definition_for_all_sixteen_cases|all sixteen AND and sixteen OR cases asserted against hand-derived tables
OG-10.4|IMPLEMENTED|src/algebra.rs|t:double_negation_agrees_in_evaluation_for_every_status,t:algebra_laws_hold_exhaustively|
OG-10.5|IMPLEMENTED|src/algebra.rs|t:algebra_truth_tables_are_exact|commutativity checked over all 16 pairs
OG-10.6|IMPLEMENTED|src/algebra.rs|t:algebra_laws_hold_exhaustively|
OG-10.7|IMPLEMENTED|src/algebra.rs|t:algebra_laws_hold_exhaustively|
OG-10.8|IMPLEMENTED|src/algebra.rs|t:algebra_truth_tables_are_exact|De Morgan checked over all 16 pairs
OG-10.9|IMPLEMENTED|src/algebra.rs|t:algebra_laws_hold_exhaustively|absorption asserted with BOTH and UNKNOWN
OG-10.10|IMPLEMENTED|src/algebra.rs|t:algebra_laws_hold_exhaustively|
OG-10.11|IMPLEMENTED|src/algebra.rs|t:algebra_laws_hold_exhaustively|monotonicity checked over all 64 triples
OG-10.12|IMPLEMENTED|src/eval.rs|t:contradiction_does_not_infer_unrelated_propositions|
OG-11.1|PARTIAL|src/store.rs (AssertionRecord; ids A<n>)|t:assert_does_not_admit_evidence|record fields differ from the row (no ledger_sequence field)
OG-11.2|IMPLEMENTED|src/store.rs (separate assertion and admitted stores)|t:assert_does_not_admit_evidence|
OG-11.3|IMPLEMENTED|src/store.rs (prepare_assertion accepts any closed proposition)|DIFF|population records composite ASSERT forms
OG-11.4|PARTIAL|src/store.rs|t:assert_does_not_admit_evidence|verified for atomic propositions; composite case holds by construction only
OG-11.5|PARTIAL|src/store.rs (AdmittedRecord: sequence, key, positive, receipt, source, generation)|t:receipt_replay_is_idempotent_and_conflicts_are_refused|field names differ; context held per ContextState; evidence_id is the sequence
OG-11.6|IMPLEMENTED|src/store.rs (admit, AdmitRequest)|t:admission_requires_ground_atomic_and_valid_source|
OG-11.7|IMPLEMENTED|src/store.rs|t:receipt_replay_is_idempotent_and_conflicts_are_refused|
OG-11.8|IMPLEMENTED|src/store.rs, src/algebra.rs|t:positive_admission_gives_supported_and_negative_gives_both|
OG-11.9|IMPLEMENTED|src/eval.rs|t:positive_admission_gives_supported_and_negative_gives_both|
OG-11.10|IMPLEMENTED|src/eval.rs|t:absent_atom_is_unknown_not_refuted|
OG-11.11|IMPLEMENTED|src/eval.rs|t:absent_atom_is_unknown_not_refuted,t:positive_admission_gives_supported_and_negative_gives_both|
OG-12.1|IMPLEMENTED|src/eval.rs (ContextSnapshot)|DIFF|ASK reports context, registry, evidence and domain generations
OG-12.2|IMPLEMENTED|src/store.rs (status at sequence), src/eval.rs|t:evidence_generation_snapshot_excludes_later_records,t:published_generations_are_immutable_and_replayable|
OG-12.3|IMPLEMENTED|src/store.rs (context map)|t:contexts_are_isolated|
OG-12.4|IMPLEMENTED|src/store.rs|t:contexts_are_isolated|defect D05 detected (DEFECT receipt)
OG-12.5|IMPLEMENTED|src/store.rs|t:contexts_are_isolated|
OG-13.1|IMPLEMENTED|src/validate.rs (scope stack)|t:quantifier_binder_takes_domain_member_type,t:lexical_scope_rejects_unbound_variables_even_in_empty_domains|
OG-13.2|IMPLEMENTED|src/eval.rs|t:nested_quantification_is_evaluated|
OG-13.3|IMPLEMENTED|src/validate.rs, src/eval.rs|t:shadowed_binder_in_nested_forall_uses_inner_value,t:nested_quantifier_and_shadowing_resolve_to_innermost_binder|addendum I-01
OG-13.4|IMPLEMENTED|src/ir.rs (de Bruijn indices), src/eval.rs (environment)|t:nested_quantifier_and_shadowing_resolve_to_innermost_binder|no substitution operation exists, so capture cannot occur
OG-13.5|IMPLEMENTED|src/canon.rs|t:alpha_equivalent_binders_have_identical_identity|
OG-13.6|IMPLEMENTED|src/validate.rs|t:free_variable_at_expression_root_is_rejected|
OG-13.7|PARTIAL|src/registry.rs (Domain member_type, complete, members; snapshot by context)|t:duplicate_domain_members_and_wrong_member_type_are_refused|no domain_id field; generation is the registry generation (addendum I-12)
OG-13.8|IMPLEMENTED|src/registry.rs, src/eval.rs|t:incomplete_domain_never_refutes_existential|
OG-13.9|IMPLEMENTED|src/registry.rs (flag declared, not counted)|t:incomplete_domain_existential_witness_supports|
OG-13.10|IMPLEMENTED|src/eval.rs|t:complete_domain_existential_refutation,t:complete_domain_universal_support|
OG-13.11|IMPLEMENTED|src/eval.rs|t:complete_domain_empty_identities|
OG-13.12|IMPLEMENTED|src/eval.rs|t:incomplete_domain_never_refutes_existential,t:incomplete_domain_never_supports_universal,t:incomplete_empty_domain_is_unknown|
OG-13.13|IMPLEMENTED|src/eval.rs (Completion::Incomplete(Cause) separate from the domain flag)|t:budget_exhaustion_yields_incomplete_not_unknown|
OG-14.1|IMPLEMENTED|src/eval.rs (AskReport), src/fixture.rs (output)|DIFF|ASK output carries status, completeness, snapshot and identities
OG-14.2|IMPLEMENTED|src/eval.rs (find)|t:find_classifies_each_candidate|
OG-14.3|PARTIAL|src/eval.rs (FindReport::bucket)|t:find_classifies_each_candidate|no default SUPPORTED-only view; buckets exposed by method only
OG-14.4|IMPLEMENTED|src/eval.rs|t:find_reports_contradictions_as_both|
OG-14.5|IMPLEMENTED|src/eval.rs (ask and find take &Store)|t:find_is_read_only|
OG-15.1|IMPLEMENTED|src/canon.rs, src/signature.rs (roles sorted by id bytes)|t:role_order_in_input_does_not_change_canonical_identity|
OG-15.2|IMPLEMENTED|src/canon.rs|t:alpha_equivalent_binders_have_identical_identity|
OG-15.3|IMPLEMENTED|src/types.rs (canonical literal), src/canon.rs|t:canonical_form_matches_contract_grammar,t:literal_rules_are_exact|
OG-15.4|IMPLEMENTED|src/ident.rs (identifier checks)|t:arity_identifier_and_literal_limits_are_declared_outcomes|
OG-15.5|IMPLEMENTED|src/canon.rs (normalize)|t:and_is_commutative_flattened_and_deduplicated|
OG-15.6|IMPLEMENTED|src/canon.rs (normalize)|t:and_is_commutative_flattened_and_deduplicated|
OG-15.7|IMPLEMENTED|src/canon.rs (normalize)|t:and_is_commutative_flattened_and_deduplicated|
OG-15.8|PARTIAL|contracts/GR00-K0-CONTRACT-V02.md section 7; src/canon.rs|t:canonical_form_matches_contract_grammar|order of transformations stated in contract; the order itself is not tested separately
OG-15.9|IMPLEMENTED|src/store.rs, src/canon.rs (source text kept with source identity)|t:source_text_changes_source_identity_but_not_semantic_identity|
OG-15.10|IMPLEMENTED|src/canon.rs (no negation normalization)|t:negation_is_not_canonicalized,t:distinct_expressions_keep_distinct_canonical_forms|
OG-15.11|IMPLEMENTED|src/canon.rs (source_identity)|t:source_identity_is_sha256_of_tag_and_trimmed_source|
OG-15.12|PARTIAL|src/canon.rs (semantic_identity: canonical expression plus sig lines)|t:source_text_changes_source_identity_but_not_semantic_identity,DEFECT D12|binding to signature lines is not tested directly
OG-15.13|PARTIAL|src/canon.rs (instance_identity)|DIFF|instance lines present; no test varies context, generation or provenance and checks the identity changes
OG-15.14|IMPLEMENTED|src/canon.rs (sha2 0.10)|t:sha256_known_answer_matches_standard_vector|
OG-15.15|IMPLEMENTED|src/canon.rs (grimoire.*.v2 tags)|t:source_identity_is_sha256_of_tag_and_trimmed_source|
OG-15.16|IMPLEMENTED|src/canon.rs (tagged digests)|t:source_identity_is_sha256_of_tag_and_trimmed_source|
OG-15.17|PARTIAL|contracts/GR00-K0-CONTRACT-V02.md section 7|none|stated in the contract; no test; no universal equivalence is claimed in any receipt
OG-16.1|IMPLEMENTED|src/registry.rs|t:unknown_entity_and_concept_are_rejected|
OG-16.2|IMPLEMENTED|src/registry.rs|t:published_concept_type_membership_is_evidence_based|
OG-16.3|IMPLEMENTED|src/registry.rs|t:predicate_arity_and_type_violations_are_rejected_before_evaluation|
OG-16.4|PARTIAL|src/signature.rs|t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|roles are part of predicate signatures; no separate role registry
OG-16.5|IMPLEMENTED|src/registry.rs|t:duplicate_domain_members_and_wrong_member_type_are_refused|
OG-16.6|IMPLEMENTED|src/registry.rs (sorted, deterministic publication)|GATE|deterministic replay verified on the development population
OG-16.7|IMPLEMENTED|src/registry.rs (history of snapshots)|t:published_generations_are_immutable_and_replayable|
OG-16.8|IMPLEMENTED|src/signature.rs (Signature::new checks)|t:arity_identifier_and_literal_limits_are_declared_outcomes,t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|
OG-16.9|IMPLEMENTED|src/canon.rs, src/signature.rs|t:alpha_equivalent_binders_have_identical_identity,t:role_order_in_input_does_not_change_canonical_identity|
OG-16.10|IMPLEMENTED|src/registry.rs|t:conflicting_redeclaration_is_refused_and_identical_is_a_no_op|
OG-16.11|IMPLEMENTED|src/registry.rs (CONFLICTING_DEFINITION)|t:conflicting_redeclaration_is_refused_and_identical_is_a_no_op|
OG-16.12|IMPLEMENTED|src/registry.rs (publish)|t:failed_publish_installs_nothing_and_keeps_pending|
OG-16.13|IMPLEMENTED|src/registry.rs (snapshot(g))|t:published_generations_are_immutable_and_replayable|
OG-16.14|IMPLEMENTED|src/registry.rs|t:unpublished_generation_is_a_mismatch|
OG-16.15|PARTIAL|src/registry.rs (refused redeclaration; closed propositions carry their generation)|t:conflicting_redeclaration_is_refused_and_identical_is_a_no_op|no test redefines a predicate across generations and re-checks an earlier sealed expression
OG-16.16|IMPLEMENTED|src/registry.rs (no implicit declaration)|t:unknown_entity_and_concept_are_rejected|
OG-17.1|IMPLEMENTED|src/validate.rs (validate_closed, validate_find)|t:lexical_scope_rejects_unbound_variables_even_in_empty_domains|
OG-17.2|IMPLEMENTED|src/canon.rs (identities of ClosedProposition)|t:canonical_form_matches_contract_grammar|
OG-17.3|IMPLEMENTED|src/eval.rs (ask with budget)|t:budget_exhaustion_yields_incomplete_not_unknown|
OG-17.4|IMPLEMENTED|src/eval.rs (find with budget)|t:find_is_read_only,t:find_interrupted_by_budget_lists_next_candidate|
OG-17.5|IMPLEMENTED|src/store.rs (prepare_assertion)|t:assert_does_not_admit_evidence|
OG-17.6|IMPLEMENTED|src/store.rs|t:assert_does_not_admit_evidence|
OG-17.7|IMPLEMENTED|src/store.rs (admit)|t:admission_requires_ground_atomic_and_valid_source|
OG-17.8|IMPLEMENTED|src/error.rs (Class), src/eval.rs (Completion)|t:unknown_domain_in_quantifier_is_rejected,t:budget_exhaustion_yields_incomplete_not_unknown|
OG-17.9|IMPLEMENTED|src/eval.rs|t:budget_exhaustion_yields_incomplete_not_unknown|DEFECT D10 detected
OG-18.1|PARTIAL|src/ident.rs (declared constants)|t:depth_and_node_limits_are_declared_outcomes,t:arity_identifier_and_literal_limits_are_declared_outcomes|canonical size, domain cardinality and result count are declared but not tested
OG-18.2|IMPLEMENTED|src/eval.rs (Meter)|t:budget_above_declared_maximum_is_refused,t:find_interrupted_by_budget_lists_next_candidate|
OG-18.3|IMPLEMENTED|src/error.rs (ResourceLimit)|t:depth_and_node_limits_are_declared_outcomes|
OG-18.4|UNVERIFIED|none|none|no code path truncates on inspection; no test asserts it
OG-18.5|PARTIAL|src/registry.rs (atomic publish)|t:failed_publish_installs_nothing_and_keeps_pending|not tested for store admission or assertion rejection (CT-08i)
OG-18.6|IMPLEMENTED|src/syntax.rs (MAX_DEPTH 128, MAX_NODES 4096)|t:depth_and_node_limits_are_declared_outcomes|
OG-18.7|DEFERRED|src/eval.rs (steps counted)|none|memory and wall-clock cost not recorded; belongs to the benchmark phase
OG-20.1|IMPLEMENTED|reference/gr00_v02_reference.py|DIFF|
OG-20.2|IMPLEMENTED|reference/gr00_v02_reference.py|DIFF|equality forms generated and compared
OG-20.3|IMPLEMENTED|reference/gr00_v02_reference.py|DIFF|
OG-20.4|IMPLEMENTED|reference/gr00_v02_reference.py|DIFF|nested quantifiers generated and compared
OG-20.5|IMPLEMENTED|reference/gr00_v02_reference.py|DIFF|complete and incomplete domains compared
OG-20.6|PARTIAL|reference/gr00_v02_reference.py|DIFF|the population uses one context, so isolation is not exercised by the differential run
OG-20.7|IMPLEMENTED|reference/gr00_v02_reference.py (standard library only; no call into the Rust runner)|source inspection|
OG-20.8|PARTIAL|reference/, scripts/gen_population_v02.py|DIFF|frozen for development only; terminal freeze not done
OG-20.9|PARTIAL|scripts/compare_v02.py|DIFF|development population only; terminal differential not run
OG-21.1|PARTIAL|src/registry.rs|t:published_concept_type_membership_is_evidence_based|concept registration is exercised by tests; no demonstration artifact
OG-21.2|PARTIAL|src/registry.rs|t:predicate_arity_and_type_violations_are_rejected_before_evaluation|predicate registration is exercised by tests; no demonstration artifact
OG-21.3|PARTIAL|fixtures/dev-population-v02.gr00 (ternary R@1)|DIFF|no demonstration artifact; higher arity covered only by the arity limit test
OG-21.4|IMPLEMENTED|src/validate.rs|t:bindings_missing_duplicate_undeclared_and_mistyped_are_rejected|
OG-21.5|IMPLEMENTED|src/canon.rs|t:role_order_in_input_does_not_change_canonical_identity|
OG-21.6|IMPLEMENTED|src/canon.rs|t:alpha_equivalent_binders_have_identical_identity|
OG-21.7|IMPLEMENTED|src/canon.rs, src/eval.rs|t:role_reversal_is_not_equivalent|
OG-21.8|IMPLEMENTED|src/registry.rs|t:published_generations_are_immutable_and_replayable|
OG-21.9|IMPLEMENTED|src/registry.rs|t:unpublished_generation_is_a_mismatch|
OG-21.10|IMPLEMENTED|src/canon.rs (source identity)|t:source_identity_is_sha256_of_tag_and_trimmed_source|
OG-22.1|IMPLEMENTED|src/store.rs|t:assert_does_not_admit_evidence|
OG-22.2|IMPLEMENTED|src/eval.rs|t:positive_admission_gives_supported_and_negative_gives_both|
OG-22.3|IMPLEMENTED|src/eval.rs|t:positive_admission_gives_supported_and_negative_gives_both|
OG-22.4|IMPLEMENTED|src/eval.rs|t:absent_atom_is_unknown_not_refuted|
OG-22.5|IMPLEMENTED|src/eval.rs|t:negation_swaps_supported_and_refuted_in_evaluation|
OG-22.6|IMPLEMENTED|src/eval.rs|t:contradiction_does_not_infer_unrelated_propositions|
OG-23.1|IMPLEMENTED|src/validate.rs, src/eval.rs|t:quantifier_binder_takes_domain_member_type|
OG-23.2|IMPLEMENTED|src/ir.rs (de Bruijn indices)|t:nested_quantifier_and_shadowing_resolve_to_innermost_binder|same mechanism as OG-13.4
OG-23.3|IMPLEMENTED|src/eval.rs|t:complete_domain_universal_support|
OG-23.4|IMPLEMENTED|src/eval.rs|t:incomplete_domain_existential_witness_supports|
OG-23.5|IMPLEMENTED|src/eval.rs|t:complete_domain_existential_refutation|
OG-23.6|IMPLEMENTED|src/eval.rs|t:known_universal_counterexample_refutes_complete_forall|
OG-23.7|IMPLEMENTED|src/eval.rs (ask)|DIFF|
OG-23.8|IMPLEMENTED|src/eval.rs (find)|t:find_classifies_each_candidate|default view residual (OG-14.3)
OG-23.9|IMPLEMENTED|src/eval.rs (Completion)|t:budget_exhaustion_yields_incomplete_not_unknown|
OG-23.10|IMPLEMENTED|src/eval.rs|t:known_existential_witness_is_supported|
OG-23.11|IMPLEMENTED|src/eval.rs|t:complete_domain_existential_refutation|
OG-23.12|IMPLEMENTED|src/eval.rs|t:known_universal_counterexample_refutes_complete_forall|
OG-23.13|IMPLEMENTED|src/eval.rs|t:complete_domain_universal_support|
OG-23.14|IMPLEMENTED|src/eval.rs|t:complete_domain_empty_identities|
OG-23.15|IMPLEMENTED|src/eval.rs|t:incomplete_domain_never_refutes_existential,t:incomplete_domain_never_supports_universal|
OG-23.16|IMPLEMENTED|src/eval.rs|t:nested_quantification_is_evaluated|
OG-23.17|IMPLEMENTED|src/eval.rs|t:shadowed_binder_in_nested_forall_uses_inner_value|
OG-23.18|PARTIAL|src/eval.rs|DIFF|population generates contradictory member evidence; no unit test asserts a BOTH member under a quantifier
OG-23.19|IMPLEMENTED|src/eval.rs|t:budget_exhaustion_yields_incomplete_not_unknown|
OG-23.20|IMPLEMENTED|src/eval.rs|t:find_interrupted_by_budget_lists_next_candidate,t:find_classifies_each_candidate|
OG-24.1|PARTIAL|fixtures/dev-population-v02.gr00|manifests/GR00-V02-FIXTURE-MANIFEST.json|development population only; terminal population not generated
OG-24.2|IMPLEMENTED|tests/k0_contract.rs (handcrafted boundary cases)|GATE|
OG-24.3|IMPLEMENTED|scripts/gen_population_v02.py|DIFF,manifests/GR00-V02-FIXTURE-MANIFEST.json|development generated programs
OG-24.4|DEFERRED|none|none|BLOCKED: entry condition A4 not met (no sealed terminal generator or population)
OG-24.5|DEFERRED|none|none|BLOCKED: depends on OG-24.4
OG-24.6|IMPLEMENTED|manifests/GR00-V02-FIXTURE-MANIFEST.json|manifests/GR00-V02-FIXTURE-MANIFEST.json|seed, generator and SHA-256 recorded for the development population
OG-25.1|IMPLEMENTED|src/canon.rs|t:role_order_in_input_does_not_change_canonical_identity|
OG-25.2|IMPLEMENTED|src/canon.rs|t:alpha_equivalent_binders_have_identical_identity|
OG-25.3|IMPLEMENTED|src/canon.rs|t:and_is_commutative_flattened_and_deduplicated|
OG-25.4|IMPLEMENTED|src/eval.rs|t:double_negation_agrees_in_evaluation_for_every_status|
OG-25.5|IMPLEMENTED|src/canon.rs, src/eval.rs|t:role_reversal_is_not_equivalent|
OG-25.6|IMPLEMENTED|src/store.rs, src/eval.rs|t:assert_does_not_admit_evidence|ASSERT(P) leaves ASK(P) unsupported
OG-25.7|IMPLEMENTED|src/store.rs|t:contexts_are_isolated|
OG-25.8|PARTIAL|src/canon.rs|t:source_text_changes_source_identity_but_not_semantic_identity|instance-identity distinction not tested directly (OG-15.13)
OG-27.1|DEFERRED|none|none|benchmark not started; follows correctness qualification
OG-28.A|PARTIAL|contracts/, workspace/crates/grimoire-k0|GATE|gate not sealed; terminal qualification not run
OG-28.B|PARTIAL|src/algebra.rs, src/eval.rs, src/store.rs|t:algebra_laws_hold_exhaustively,t:contradiction_does_not_infer_unrelated_propositions,t:contexts_are_isolated|gate not sealed
OG-28.C|PARTIAL|src/eval.rs, src/validate.rs|t:complete_domain_existential_refutation,t:find_interrupted_by_budget_lists_next_candidate|gate not sealed
OG-28.D|DEFERRED|none|none|BLOCKED: terminal conformance not run
OG-28.E|IMPLEMENTED|workspace (cargo fmt, clippy, test)|GATE|all checks pass in the gate receipt
OG-28.E2|IMPLEMENTED|manifests/GR00-V02-SOURCE-MANIFEST.json|MANV|recomputed and matched
OG-28.E3|DEFERRED|none|none|terminal fixture custody applies once a terminal population exists
OG-28.E4|PARTIAL|fixtures/dev-population-v02.gr00|GATE|deterministic replay verified on the development population; terminal replay not run
OG-28.E5|DEFERRED|none|none|benchmark not started
OG-28.E6|IMPLEMENTED|manifests/GR00-DEPENDENCY-MANIFEST-V01.json|GATE|
OG-28.E7|UNVERIFIED|none|none|no access log; writes observed only inside the experiment folder and session scratch
OG-28.E8|UNVERIFIED|none|none|exposure ledger records no effects; no independent audit has been done
OG-28.E9|IMPLEMENTED|cargo --offline for all builds and tests|GATE|
OG-30.1|IMPLEMENTED|contracts/ (six A0 documents, plus v02 contract and addendum)|contract files present|
OG-30.2|PARTIAL|manifests/GR00-V02-SOURCE-MANIFEST.json|MANV|v02 manifest uses a different name from the row; v01 manifest kept
OG-30.3|IMPLEMENTED|manifests/GR00-DEPENDENCY-MANIFEST-V01.json|manifests/GR00-DEPENDENCY-MANIFEST-V01.json|
OG-30.4|PARTIAL|manifests/GR00-V02-FIXTURE-MANIFEST.json|manifests/GR00-V02-FIXTURE-MANIFEST.json|v02 name; development only
OG-30.5|IMPLEMENTED|manifests/GR00-EXPOSURE-LEDGER-V01.json|manifests/GR00-EXPOSURE-LEDGER-V01.json|
OG-30.6|PARTIAL|receipts/DEV-DIFFERENTIAL-RECEIPT-V02.json|DIFF|reconciliation for the development population only; no separately named file
OG-30.7|DEFERRED|none|none|canonicalization receipt not produced as a separate artifact; identities are covered by tests
OG-30.8|DEFERRED|none|none|logic conformance receipt not produced as a separate artifact
OG-30.9|DEFERRED|none|none|quantification conformance receipt not produced as a separate artifact
OG-30.10|IMPLEMENTED|receipts/DEFECT-INJECTION-RECEIPT-V02.json|DEFECT|file uses the v02 suffix
OG-30.11|DEFERRED|none|none|resource conformance receipt not produced
OG-30.12|DEFERRED|none|none|performance receipt not produced (benchmark not started)
OG-30.13|DEFERRED|none|none|integrity receipt not produced; source and fixture manifests exist (OG-28.E2)
OG-30.14|DEFERRED|none|none|native consumer guide not written
OG-30.15|DEFERRED|none|none|semantic examples not written
OG-30.16|DEFERRED|none|none|RESULTS.md not written
OG-30.17|DEFERRED|none|none|BLOCKED: terminal receipt requires A4 and A5
OG-31.1|IMPLEMENTED|GR00-TERMINAL-READINESS-V02.md|GR00-TERMINAL-READINESS-V02.md|HOLD vocabulary recorded
OG-32.1|IMPLEMENTED|manifests/GR00-DEPENDENCY-MANIFEST-V01.json|GATE,manifests/GR00-DEPENDENCY-MANIFEST-V01.json|no Pharos, Reality, Zipper, neural or learning component; no natural-language parser
CT-01|PARTIAL|v01 checkpoints 789ca0d0, f90fa784, b2961479|none|v02 checkpoint commit pending
CT-02|IMPLEMENTED|receipts/*V01* and artifacts/*v01* files|none|v01 receipts and failed attempts retained
CT-03|IMPLEMENTED|GR00-CONTRACT-RECONCILIATION-V01.md|commit 789ca0d0 precedes v02 implementation|
CT-04|IMPLEMENTED|src/eval.rs, src/validate.rs|t:equality_is_exact_and_typed|
CT-05a|IMPLEMENTED|src/validate.rs|t:free_variable_at_expression_root_is_rejected|
CT-05b|IMPLEMENTED|src/validate.rs|t:lexical_scope_rejects_unbound_variables_even_in_empty_domains|
CT-05c|IMPLEMENTED|src/validate.rs|t:free_variable_in_short_circuitable_branch_is_rejected|
CT-05d|IMPLEMENTED|src/validate.rs|t:free_variable_in_nested_quantification_is_rejected|
CT-05e|IMPLEMENTED|src/validate.rs|t:variable_escaping_its_binder_is_rejected|
CT-05f|IMPLEMENTED|src/validate.rs|t:type_error_in_unevaluated_branch_is_rejected|
CT-05g|IMPLEMENTED|src/validate.rs, src/eval.rs|t:complete_domain_empty_identities,t:nested_quantification_is_evaluated,t:shadowed_binder_in_nested_forall_uses_inner_value,t:alpha_equivalent_binders_have_identical_identity|
CT-06a|IMPLEMENTED|src/validate.rs, src/eval.rs|t:published_concept_type_membership_is_evidence_based|
CT-06b|IMPLEMENTED|src/types.rs|t:equality_is_exact_and_typed,t:literal_rules_are_exact|
CT-06c|IMPLEMENTED|src/eval.rs (find)|t:find_classifies_each_candidate,t:find_is_read_only|default SUPPORTED-only view is a residual gap (OG-14.3)
CT-07a|IMPLEMENTED|src/canon.rs|t:and_is_commutative_flattened_and_deduplicated,t:role_order_in_input_does_not_change_canonical_identity,t:alpha_equivalent_binders_have_identical_identity|
CT-07b|IMPLEMENTED|src/canon.rs|t:source_identity_is_sha256_of_tag_and_trimmed_source|
CT-08a|IMPLEMENTED|src/registry.rs|t:published_generations_are_immutable_and_replayable|
CT-08b|IMPLEMENTED|src/registry.rs|t:unpublished_generation_is_a_mismatch|
CT-08c|IMPLEMENTED|src/store.rs|t:contexts_are_isolated,t:receipt_replay_is_idempotent_and_conflicts_are_refused|
CT-08d|IMPLEMENTED|src/store.rs|t:assert_does_not_admit_evidence|
CT-08e|IMPLEMENTED|src/store.rs|t:receipt_replay_is_idempotent_and_conflicts_are_refused|
CT-08f|IMPLEMENTED|src/eval.rs|t:budget_exhaustion_yields_incomplete_not_unknown|
CT-08g|IMPLEMENTED|src/eval.rs|t:budget_above_declared_maximum_is_refused,t:find_interrupted_by_budget_lists_next_candidate|
CT-08h|PARTIAL|src/ident.rs, src/syntax.rs|t:depth_and_node_limits_are_declared_outcomes,t:arity_identifier_and_literal_limits_are_declared_outcomes|canonical size, domain cardinality and result count untested
CT-08i|PARTIAL|src/registry.rs|t:failed_publish_installs_nothing_and_keeps_pending|registry only; store rejection untested
CT-09|PARTIAL|this checkpoint's gate and defect steps|GATE,DEFECT|renewed development qualification run; terminal items not run
CT-10|DEFERRED|none|none|BLOCKED: A4 and A5 not started
CT-11|PARTIAL|GR00-TERMINAL-READINESS-V02.md, manifests/, receipts/|GATE,MANV|not all seven continuation artifacts exist yet
"""

DEFECT_ROWS = {
    "D01": ("OG-26.D01", "swap semantic roles"),
    "D02": ("OG-26.D02", "treat UNKNOWN as REFUTED"),
    "D03": ("OG-26.D03", "collapse BOTH to SUPPORTED"),
    "D04": ("OG-26.D04", "incorrect negation"),
    "D05": ("OG-26.D05", "export evidence across contexts"),
    "D06": ("OG-26.D06", "ignore predicate type violations"),
    "D07": ("OG-26.D07", "permit an unbound variable"),
    "D08": ("OG-26.D08", "treat incomplete domains as complete"),
    "D09": ("OG-26.D09", "ASSERT directly into admitted evidence"),
    "D10": ("OG-26.D10", "budget exhaustion as completed UNKNOWN"),
    "D11": ("OG-26.D11", "accept a registry-generation mismatch"),
    "D12": ("OG-26.D12", "collapse distinct canonical forms"),
}


def main():
    matrix = json.load(open(MATRIX, encoding="utf-8"))
    test_src = open(TESTS, encoding="utf-8").read()
    test_names = set(re.findall(r"fn (\w+)\(", test_src))
    defect = json.load(open(DEFECT, encoding="utf-8"))
    detected = {e["defect"]: e["verdict"] == "DETECTED" for e in defect["entries"] if e["defect"].startswith("D")}

    table = {}
    errors = []
    for line in ROWS.strip().splitlines():
        parts = line.split("|")
        if len(parts) != 5:
            errors.append("bad line: " + line[:60])
            continue
        rid, status, impl, evidence, note = parts
        if status not in VOCAB:
            errors.append("bad status %s for %s" % (status, rid))
        for ref in evidence.split(","):
            if ref.startswith("t:") and ref[2:] not in test_names:
                errors.append("unknown test %s cited by %s" % (ref[2:], rid))
        if rid in table:
            errors.append("duplicate row " + rid)
        table[rid] = (status, impl, evidence, note)

    for code, (rid, desc) in DEFECT_ROWS.items():
        ok = detected.get(code, False) and defect["all_detected"] and defect["control_verdict"] == "CONTROL_PASS"
        table[rid] = (
            "IMPLEMENTED" if ok else "PARTIAL",
            "scripts/defect_inject_v02.py applied to a scratch copy (%s)" % desc,
            "receipts/DEFECT-INJECTION-RECEIPT-V02.json entry %s" % code,
            "" if ok else "defect not detected in the current receipt",
        )

    ids = [r["id"] for r in matrix["rows"]]
    missing = [i for i in ids if i not in table]
    extra = [i for i in table if i not in ids]
    if missing:
        errors.append("rows without v02 status: %s" % missing)
    if extra:
        errors.append("v02 rows not in matrix: %s" % extra)
    if errors:
        for e in errors:
            print("ERROR", e)
        return 1

    counts = Counter()
    for r in matrix["rows"]:
        status, impl, evidence, note = table[r["id"]]
        r["status_v02"] = status
        r["v02_implementation"] = impl
        r["v02_evidence"] = evidence
        r["v02_note"] = note
        counts[status] += 1

    matrix["v02_reconciliation"] = {
        "date": "2026-12-07",
        "scope": "GR-00 SISA-K0 v02 development checkpoint; v01 fields are unchanged",
        "rule": "IMPLEMENTED only where a named test, receipt or check supports the row. Terminal and benchmark items are DEFERRED, with BLOCKED stated in the note (BLOCKED is not a vocabulary value).",
        "status_vocabulary": sorted(VOCAB),
        "summary_v02": {k: counts.get(k, 0) for k in ["IMPLEMENTED", "PARTIAL", "DEFERRED", "NONCONFORMING", "UNVERIFIED"]},
        "total_rows": len(matrix["rows"]),
        "receipts": [DIFF, GATE, MANV, "receipts/DEFECT-INJECTION-RECEIPT-V02.json", "manifests/GR00-V02-SOURCE-MANIFEST.json",
                     "manifests/GR00-V02-FIXTURE-MANIFEST.json", "manifests/GR00-DEPENDENCY-MANIFEST-V01.json",
                     "manifests/GR00-EXPOSURE-LEDGER-V01.json", "GR00-TERMINAL-READINESS-V02.md"],
    }
    with open(MATRIX, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(matrix, fh, indent=2, ensure_ascii=False)
        fh.write("\n")
    print("summary_v02:", dict(counts))
    return 0


if __name__ == "__main__":
    sys.exit(main())
