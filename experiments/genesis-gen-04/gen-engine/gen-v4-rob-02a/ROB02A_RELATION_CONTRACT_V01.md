# ROB-02A Relation Contract v01

Status: frozen before any ROB-02A instrument, operator run or outcome is examined. Offline. No native code, state or scores are read or modified (H8).

Authority for this flight: owner message "owner go" pasted with the Relation Ridge plan (Scientist 1 proposal). The operator draft `ROB02A_DRAFT_PREREGISTRATION_V01.md` named in that plan is not present in this repository; this contract resolves the six open questions as the plan does.

## 1. Bound Relation Witness

A witness W is a typed observation of what a source asserts:

W = (r, a1, a2, g1, g2, sigma, t, p, m, alpha, rho, text)

- r: predicate (Section 2), or an unsupported predicate label.
- a1, a2: ordered operands. Each has an entity id and an entity kind.
- g1, g2: granularity of each operand.
- sigma: namespace/scope (or None if the source does not state one).
- t: revision or time applicability (or None).
- p: polarity, `asserted` or `negated`.
- m: modality, `established` or `hypothetical`.
- alpha: authority id where the predicate requires one (or None).
- rho: provenance, a list of span ids (empty = missing). Each id is checked against the grounded span set.
- order: `ordered` (operand positions are known) or `unordered` (the source gives the pair but not the direction).
- text: the rendered source sentence (used only for the native lexical score, never for a decision).

A witness carries no relevance judgment and no answer.

## 2. Predicate vocabulary (eight, closed)

| Predicate | Arity | Order | Operand direction | Authority | Notes |
|---|---|---|---|---|---|
| depends_on | 2 | ordered | dependent -> requirement | none | directional |
| implements | 2 | ordered | implementation -> specification | none | cross-kind permitted |
| supersedes | 2 | ordered | new -> previous | none | directional |
| derived_from | 2 | ordered | derived -> origin | none | directional |
| member_of | 2 | ordered | member -> collection | none | directional |
| merged_into | 2 | ordered | absorbed -> destination | none | directional |
| same_entity | 2 | symmetric | - | required | referent identity; no ROB-01B-R contract licenses referent granularity, so it cannot bear |
| canonical_key_equivalence | 2 | symmetric | - | required, one of the three ROB-01B-R authorities | restricted; checked by the ROB-01B-R validator |

Any other predicate observed in a source is recorded as `unsupported:<label>` and is never mapped to the nearest supported predicate.

## 3. Operator contract

Query Q = (r_q, slots, sigma_q, granularity_q, t_q, intent). Each slot is a constant entity id or a variable (`X`). Intent is `verify` (all slots constant) or `find` (at least one variable).

Operator Gamma(Q, W) returns a state and, where applicable, a binding:

Checks are applied in this fixed order; the first failing check fixes the state.

1. Predicate unsupported -> UNRESOLVED (reason `unsupported_predicate`).
2. A constant slot entity is absent from {a1, a2} -> BINDING_MISMATCH (reason `entity_absent`).
3. r != r_q (and both are supported) -> PREDICATE_MISMATCH (reason `predicate_mismatch`).
4. Ordered predicate: a witness whose operand order is unknown (`order` = `unordered`) -> UNRESOLVED (reason `order_unknown`). Otherwise operands must match slot positions. Swapped match -> BINDING_MISMATCH (reason `reversed`). Other mismatch -> BINDING_MISMATCH (reason `binding_mismatch`).
5. Repeated variable in the query: both positions must be the same entity -> otherwise BINDING_MISMATCH (reason `repeated_variable`).
6. sigma_q set and sigma != sigma_q -> UNRESOLVED (`scope_mismatch`).
7. Granularity: each operand's granularity must equal the requested granularity for its slot when one is requested -> UNRESOLVED (`granularity_mismatch`).
8. Time: t_q set and t set and t != t_q -> UNRESOLVED (`time_mismatch`); t_q set and t None -> UNRESOLVED (`time_unknown`); t_q None and t set but a different-revision witness for the same binding asserts the opposite polarity -> UNRESOLVED (`revision_ambiguous`). Different revisions are never treated as conflict.
9. m = hypothetical -> UNRESOLVED (`hypothetical`).
10. rho empty -> UNRESOLVED (`provenance_missing`). Any span in rho not in the grounded set -> UNRESOLVED (`provenance_invalid`).
11. Predicate requires authority and alpha is None -> UNRESOLVED (`authority_missing`). alpha not one of the three ROB-01B-R authorities -> UNRESOLVED (`authority_unknown`). canonical_key_equivalence: the ROB-01B-R validator (frozen) decides on the two operands. REJECT -> UNRESOLVED (`authority_rejects`). EQUIVALENT with p = asserted -> applicable. NOT_EQUIVALENT with p = asserted -> UNRESOLVED (`authority_contradicts`). same_entity -> UNRESOLVED (`authority_rejects`, no contract licenses referent).
12. Polarity accumulation. For a binding theta (the assignment of the query's variables), evidence bits e+ (asserted) and e- (negated) accumulate over applicable witnesses with that theta. Applicable asserted witness -> SUPPORT, or CONFLICT if the same theta also has an applicable negated witness. Applicable negated witness -> OPPOSE, or CONFLICT if the same theta also has an applicable asserted witness.

Bindings are never pooled across different theta. A SUPPORT for X=B and an OPPOSE for X=C do not combine.

## 4. Relevance labels

- strong: state SUPPORT, OPPOSE or CONFLICT for a binding that answers the query.
- contextual: reversed direction on a directional predicate with the same operands (BINDING_MISMATCH `reversed`). Reversal preserves corrective context; it does not oppose the proposition. Reversal does not imply negation.
- none: all other states.

## 5. Native lexical score

The native score used as the baseline ordering is the count of query tokens (lowercased, alphanumeric) that also occur in the witness text. Ties are broken by fixed candidate index. This is an evaluator-constructed baseline standing in for a native ordering; it is not GENESIS's native ranking and no native score is claimed.

## 6. Constraints

- Evaluator-supplied menus only. No native candidate population is used. Any result is an observation under the tested contract, not a native retrieval gain.
- No unrestricted vocabulary, no operand-role inversion, no polarity from operand reversal.
- No minimum positive effect is required for the flight to be successful.
