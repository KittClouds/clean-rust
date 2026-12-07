# GR-00 · Math contract (v01)

## 1. Evidence

Evidence is a pair `e = (pos, neg)` of independent booleans.

- `pos`: positive support has been admitted.
- `neg`: refutation has been admitted.

Neither flag implies the other. There are four values:

| value | pos | neg |
|---|---|---|
| UNKNOWN | 0 | 0 |
| SUPPORTED | 1 | 0 |
| REFUTED | 0 | 1 |
| BOTH | 1 | 1 |

Nothing is derived from the absence of an assertion. The logic is not closed-world.

## 2. Connectives

```
NOT(a)    = (a.neg, a.pos)
AND(a, b) = (a.pos ∧ b.pos, a.neg ∨ b.neg)
OR(a, b)  = (a.pos ∨ b.pos, a.neg ∧ b.neg)
```

- AND identity: SUPPORTED. OR identity: REFUTED.
- Checked exhaustively over the four values in `tests/kernel.rs`: commutativity,
  associativity, identities, double negation, and De Morgan in both directions.

## 3. Atoms

`EVAL(APPLY(p, t1..tn), ctx)` is the admitted evidence for `(ctx, p, ground(t1..tn))`.
An atom with no admitted assertion evaluates to UNKNOWN. A negative assertion alone gives
REFUTED. The absence of a negative assertion never produces REFUTED.

## 4. Equality

`EQ(a, b)` is SUPPORTED when the two grounded names are identical. Otherwise it is UNKNOWN.
There is no unique-name assumption, so two distinct names never yield REFUTED.

## 5. Constants

`TRUE` = SUPPORTED. `FALSE` = REFUTED.

## 6. Quantifiers over a finite domain D

Members of D are distinct and sorted. D has a completeness flag.

Complete domain:

- EXISTS x∈D φ: fold OR over the body values, starting from REFUTED. Empty D gives REFUTED.
- FOR_ALL x∈D φ: fold AND over the body values, starting from SUPPORTED. Empty D gives SUPPORTED.

Incomplete domain (witnesses only; membership is not guaranteed complete):

- EXISTS: the same fold, then `neg := false`. Empty D gives UNKNOWN.
- FOR_ALL: the same fold, then `pos := false`. Empty D gives UNKNOWN.

Rationale: an incomplete domain can show a witness, and can show that a member is refuted.
It cannot show that no further member exists, so it must not claim absence.

## 7. Laziness and error order

- A quantifier evaluates its body only for members of D. An unbound variable inside the body
  of a quantifier over an empty domain therefore raises no error.
- Connectives evaluate the left operand, then the right. The first error is reported.
- `UNKNOWN_DOMAIN` is raised when a quantifier is evaluated, before its body.

## 8. Duality (complete domains)

For a complete domain D:

    NOT(EXISTS x∈D φ) = FOR_ALL x∈D NOT φ

This holds exactly, by De Morgan and the identities. It is checked exhaustively over the
64 assertion states of three entities. It is not claimed for incomplete domains.

## 9. Shadowing

A quantifier binds its variable inside its body. An inner binding shadows an outer one with
the same name.
