# B1 V02 typed observation schema (frozen 2026-12-04 before V02 annotation)

Purpose: source-grounded observations of what a passage asserts, in the Bound Relation Witness form of ROB-02A relation contract section 1. Observations carry no relevance judgment. Unsupported observations are kept.

## Fields per observation
- predicate: one of depends_on, implements, supersedes, derived_from, member_of, merged_into, same_entity, canonical_key_equivalence. Any other relation the passage asserts is recorded as "unsupported:<short label>" and is never mapped to a listed predicate.
- operand1, operand2: {"entity": exact surface name copied from the passage, "kind": a short noun phrase}. Operand order is the order the source fixes (for directional predicates, dependent -> requirement, implementation -> specification, new -> previous, derived -> origin, member -> collection, absorbed -> destination).
- order: "ordered" if the source fixes which operand is which; "unordered" if it gives the pair but not the direction. Symmetric predicates are "unordered".
- granularity1, granularity2: one of "document", "section", "item", "value", "unspecified". "unspecified" when the source does not state it. Granularity is recorded, not inferred.
- scope: the namespace or scope the source states for the relation, or null.
- revision: the version, revision or date the source states for the relation, or null.
- polarity: "asserted" or "negated". Negated when the source denies the relation.
- modality: "established" or "hypothetical". Hypothetical when the source presents the relation as a proposal, option, or condition not asserted to hold.
- authority: null. Annotators must not assign authority ids. Relations requiring authority (same_entity, canonical_key_equivalence) are recorded with authority null; the frozen operator then marks them UNRESOLVED.
- grounding: an exact substring of the passage, at most 40 words, that states the relation.
- note: empty unless needed.

## Coverage categories (recorded per passage, not per observation)
- "observed": one or more observations.
- "no_relation_asserted": annotated, and the passage asserts no relation. Recorded explicitly, with an empty observation list.
- Passages not annotated are recorded as "not_annotated" by the coordinator. They are never counted as no_relation_asserted.

## Procedure
1. Annotators see only the passages, the schema section above, and the procedure. They do not see information needs, queries, grades, prior observations, or the operator.
2. Every passage in the assigned root is annotated, in input order.
3. The coordinator checks that every grounding is an exact substring and at most 40 words, computes the span id "<passage_id>@<start>-<end>" from character offsets, and records failures without dropping them.
