# ROB-02A Predicate Signatures v01

Frozen with the relation contract. Machine-readable form: `analysis/rob02a_operator.py`, `SIGNATURES`.

| Predicate | Operand 1 role | Operand 2 role | Order | Kinds | Authority | Symmetric licensed inverse |
|---|---|---|---|---|---|---|
| depends_on | dependent | requirement | ordered | any | none | no |
| implements | implementation | specification | ordered | cross-kind permitted | none | no |
| supersedes | new | previous | ordered | any | none | no |
| derived_from | derived | origin | ordered | any | none | no |
| member_of | member | collection | ordered | any | none | no |
| merged_into | absorbed | destination | ordered | any | none | no |
| same_entity | entity | entity | symmetric | any | required; no contract licenses referent | yes (swap allowed) |
| canonical_key_equivalence | value | value | symmetric | per authority | required; ROB-01B-R validator | yes (swap allowed) |

Notes:
- A directional predicate never implies its negation under operand reversal. Reversal is a BINDING_MISMATCH(reversed), not OPPOSE.
- Unsupported predicates (for example split, fork, reference, enhances, adopts, excludes, builds_on, duplicates) are recorded as `unsupported:<label>` and are not mapped to any supported predicate.
- Authority identifiers accepted: `pypa-name-normalization`, `unicode-PropertyValueAliases`, `rfc9562-representation` (frozen ROB-01B-R contracts).
