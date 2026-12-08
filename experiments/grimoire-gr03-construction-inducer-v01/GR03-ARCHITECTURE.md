# GR-03 · Architecture (A0, V01)

- **Authorization:** `OWNER_GO__GRIMOIRE__GR03__CONSTRUCTION_INDUCER`
- **Campaign:** `grimoire-gr03-construction-inducer-v01`
- **Status:** design only. No GR-03 code exists and nothing has been executed.
- **Companions:** induction calculus, synthesis grammar, observation contract, publication contract, experimental contract.

## 1. Entry boundary: not met

| Dependency | State on 2026-12-08 |
|---|---|
| GR-00 | `GR00_SISA_K0_HOLD`; reference revision R3 outstanding |
| GR-01 | A0 design (with the occurrence `category` amendment); no code |
| GR-02 | A0 design; no code |

A1 onward may not start. If GR-01 or GR-02 closes as `CHARACTERIZED` rather than `QUALIFIED`, that goes back to the owner.

## 2. Pipeline

```text
demonstrations (envelopes + supervision)
 -> alignment and typed anti-unification      -> patterns
 -> type-directed enumeration                 -> bindings x templates
 -> canonical deduplication                   -> H (with completeness record)
 -> restriction by observations (K0, read-only)
 -> qualification on held-out cases
 -> publication as a GR-01 registry object
 -> unmodified GR-01 transducer
```

One crate, `grimoire-induction`, depending on the three earlier crates, `serde` and `serde_json`; `#![forbid(unsafe_code)]`. The learner holds no mutable store and no `TrustedHarness`, and its entry point accepts no gold data. The induced object is plain GR-01 registry data, so nothing in GR-03 is linked at application time.

## 3. What the GR-01 representation allows (design reading, not yet built)

The initial schema can hold an induced construction: `lex` and `slot`/`sub` items, a template `Rel(pred@v, {role: capture})` with any role permutation, and existing guards. No schema extension is proposed.

**But the result category decides what it can compose with.** GR-01 applies negation to a `Property` (a verb phrase awaiting its subject) and quantified phrases as `Subject`. A construction induced as a closed clause, `slot(X) lex(tek) slot(Y)`, composes only with sentence coordination, `ASK`-free assertion and nothing else: no negation, no quantified subject, no `FIND`. The directive's transfer strata (17.2) require the verb-phrase form, `lex(tek) sub(o: Subject)` producing a `Property`.

Demonstrations of simple assertions cannot tell the two forms apart: they yield the same program on every one. See the calculus, section 5, and the open decision in section 4 below.

## 4. Open decision for the owner

**Which result category should be induced when a demonstrated pattern begins with the subject participant?**

Recommended: a declared bias, *generalise as a `Property`* (verb phrase) whenever one participant stands first and the rest of the pattern follows it. It is recorded as supplied knowledge, not as something learned, and the closed-clause form is run as an ablation. Patterns that do not fit this shape stay closed clauses and are reported as not eligible for those transfer strata.

The alternative, showing composed demonstrations so the data decides, spends the compositions that transfer is supposed to test.

## 5. Consequences for GR-02 and GR-03 boundaries

GR-02 learns which predicate an unknown predicate word names, inside a supplied construction. GR-03 treats unfamiliar non-participant words as lexical anchors and learns the whole pattern, binding and template. Which words are participants is supplied by the envelope; GR-03 gets no credit for it.
