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
