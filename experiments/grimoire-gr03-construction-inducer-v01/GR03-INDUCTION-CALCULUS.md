# GR-03 · Induction calculus (A0, V01)

Prospective. Not implemented.

## 1. Operator

`Induce(O, K, S, L) -> (H, R)`: observations, existing registries, synthesis grammar, limits; candidate constructions and a receipt. `R` records alignments, generalizations, captures, bindings, templates, prunes with their rule, and a completeness flag for each of: surface generalization, binding enumeration, template synthesis, validation, evaluation.

## 2. Typed anti-unification over demonstrations

A demonstration is a token sequence whose items are either participants (typed, with candidate referents) or lexical items (lemma, form).

For a pre-grouped set of demonstrations:

1. Choose a segmentation of each (alternative occurrences give alternative choices).
2. Align position by position; demonstrations of one candidate pattern have equal length. Unequal length yields no common contiguous pattern for that choice.
3. A position with the same lexical item everywhere becomes `lex`. A position holding participants of one category becomes `slot(c)`. Anything else fails the choice.
4. Two slot positions share a variable only if they hold the same referent in **every** demonstration. A coincidence in one demonstration never merges them; a constant coincidence in all of them is kept as a repeated variable, and the split reading is also kept as a separate candidate.
5. In structural supervision the program is anti-unified jointly: a program leaf becomes capture `v` only where it equals the referent at `v` in every demonstration. Surface and program share one substitution per demonstration.

All admissible segmentations are enumerated. Each successful one gives a pattern; none is preferred.

A participant that is identical in all demonstrations (same entity each time) stays a slot: the grammar has no constant-entity pattern. This is a declared limit.

## 3. Restriction

`Compatible(C, o)` is `COMPATIBLE`, `INCOMPATIBLE` or `UNRESOLVED`, computed by registering `C` alone on top of the current generation in a scratch registry, transducing, and (in denotational supervision) evaluating in K0. Only `INCOMPATIBLE` eliminates. If an observation supplies a meaning and a **complete** transduction yields no program for the candidate, that is `INCOMPATIBLE`; an incomplete one is `UNRESOLVED`. A transduction with several programs is `UNRESOLVED`, recorded as interference.

The survivors are the intersection of per-observation compatible sets, so observation order cannot change them.

One four-valued answer carries at most 2 bits. A procedure that must be able to isolate any of `n` candidates needs at least `ceil(log4 n)` observations in the worst case (3 for 16 predicates in two orientations, `n = 32`); a particular target may need fewer.

## 4. Identity and equivalence

- **Structural identity:** equal canonical JSON after renaming captures in pattern order. Duplicates share one entry and keep all derivations.
- **Proven equivalence** (the only merge allowed beyond identity): same pattern language and result category, and templates equal under K0 canonicalization with captures as distinct symbols. This covers reordered `and`/`or` operands.
- Everything else stays separate, however it behaves on the observations. Symmetric evidence for `R(X,Y)` and `R(Y,X)` is not equivalence.

## 5. Candidates that data cannot separate

Some pairs emit identical programs for every direct instance: a closed clause against the verb-phrase form of the same words (they differ only in composition). If both are generated, no direct observation can leave one survivor, and the directive forbids publication with unresolved alternatives. P0 and P1 avoid this by fixing the category (architecture, section 4). P2 keeps both and ends `UNDERDETERMINED` on direct observations.

In P2 only, additional **composed acquisition observations** (for example a negated instance) may then separate them. They restrict candidates but take no part in anti-unification. An identification reached this way is recorded separately from one reached on direct observations. Qualification and transfer cases are never used for this, and a composed sentence used in acquisition is excluded from both.

Any other such pair found during development is added to this section with its resolution before the freeze.

## 6. Outcomes, in evaluation order

`INCONSISTENT_OBSERVATIONS`, `UNSUPPORTED_TARGET`, `NO_ADMISSIBLE_CONSTRUCTIONS`, `SYNTHESIS_INCOMPLETE`, `EVALUATION_INCOMPLETE`, `HYPOTHESIS_SPACE_EXHAUSTED`, `UNDERDETERMINED`, else identified. Lifecycle (`OBSERVED` … `PUBLISHED`) is reported separately. Any incompleteness blocks publication even with one survivor.

For scoring against the hidden target, the oracle further classifies: not expressible; expressible but not generated; generated but pruned; underdetermined; identified but not qualified; published.

## 7. Description length (design note only)

`L(K, O) = L(K) + L(O|K)` could later rank inventories for reuse. It never authorizes publication and no compression engine is built here.
