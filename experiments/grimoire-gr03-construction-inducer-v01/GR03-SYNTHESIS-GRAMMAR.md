# GR-03 · Synthesis grammar and limits (A0, V01)

```text
pattern  ::= item{2..7}                    contiguous; at least one lex
                                           (P0: after the subject participant, which the
                                            Property interface takes; it is still capture 1)
item     ::= lex(lemma, form) | slot(entity) | sub(Subject)
captures ::= 2 (initial) or 3 (only if a qualified ternary signature exists)
result   ::= Property (P0) | Proposition (P1) | either (P2)    supplied, not induced
template ::= Rel(p@v, {role: capture})
           | Not(Rel) | And(Rel, Rel) | Or(Rel, Rel)      shallow, at most 2 atoms
binding  ::= every type-compatible bijection of captures onto roles
guards   ::= captures_complete, role_type, predicate_exists, generation_matches
```

Not in the grammar: optional or alternative items, constant entities, quantifiers or binders inside an induced template, recursion, new guards, discontinuous patterns. A target needing any of these is **not expressible** and is reported so.

`Not`/`And`/`Or` templates are the "bounded application of supplied operators". They enlarge the space considerably: with `m = 16` binary predicates and 2 orientations there are 32 atoms, 32 negations and about 1,000 unordered two-atom combinations per connective. They are enabled only in a separately reported joint sub-stratum.

## Limits

| Limit | Value |
|---|---|
| Demonstrations per trial | 2 to 16 |
| Lexical anchors per pattern | 4 |
| Segmentation choices per trial | 64 |
| Candidate constructions | 4,096 |
| Observations per trial | 32 |
| K0 steps per evaluation | 10,000 |
| Synthesis work units | 1,000,000 |

Hitting any limit sets the matching incompleteness flag. The exhaustive enumerator is the reference; any later pruning must reproduce its survivors on tractable cases.
