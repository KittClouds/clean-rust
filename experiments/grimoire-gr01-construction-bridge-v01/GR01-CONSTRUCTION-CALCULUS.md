# GR-01 · Construction calculus (A0, V01)

Status: prospective specification. Not implemented.

## 1. The object

A construction is `C = (M, B, T, G, E)`, stored as data.

| Part | Field | Content |
|---|---|---|
| identity | `construction_id`, `version` | Identifier in the K0 identifier alphabet; positive integer. Published versions are immutable. |
| M | `pattern` | Ordered pattern items (section 3). |
| M | `result` | Category produced (section 2). |
| B | `captures`, `bindings` | Named captures with categories; map from semantic role to capture or subject position. |
| T | `template` | Typed semantic template (section 4). |
| G | `guards` | Named predicates over captures and the snapshot (section 5). |
| E | `support` | Author, date, example sentences, directive family. |

A registry **generation** is an immutable set of `(construction_id, version)` with a SHA-256 over its canonical JSON. Every interpretation records the generation used. Adding a construction changes data only.

## 2. Categories

Capture categories from the directive: `EntityOccurrence`, `EntityReference`, `ConceptReference`, `PredicateReference`, `LiteralValue`, `Proposition`, `DomainReference`, `BoundVariable`, `Query`.

Added (decision D2): `Property`, a proposition with one open subject position. Composition-only categories: `Subject` (an entity reference or a quantifier phrase) and `Act` (top level: `ASK`, `FIND` or assertion proposal).

None of these extends the K0 type system. Only a closed `Proposition`, or a closed `FIND`, is rendered.

## 3. Patterns

| Item | Meaning |
|---|---|
| `lex(lemma, form?)` | Exact lexical anchor, matched on lemma and optional form tag. |
| `slot(name, category)` | One occurrence of that `category`, with or without candidates. With none, the match proceeds structurally and records an unresolved reference; guards that need the referent are deferred and no program is rendered. |
| `sub(name, category)` | A subordinate construction match producing that category. |
| `alt([seq, ...])` | Explicit alternatives. Each alternative must bind the same capture names. |
| `opt(seq, effect)` | Optional part. `effect` is `none` or a named template switch, and must be declared. |

No repetition, no wildcards, no regular expressions. **Every construction must contain at least one `lex` anchor or at least two `slot`/`sub` items**, so each child spans strictly less than its parent and matching terminates.

## 4. Templates

```text
P ::= Rel(pred@v, {role: t}) | Type(t, concept) | Equal(t, t)
    | Not(P) | And(P, P) | Or(P, P)
    | Quant(EXISTS|FOR_ALL, domain, P)      -- introduces one binder
    | Apply(propertyCapture, t)             -- fill an open subject
    | Use(propositionCapture)
t ::= Capture(name) | Subject | Bound(i) | Literal
result ::= Proposition(P) | Property(lambda Subject. P) | Subject(lambda Property. P)
         | Ask(P) | Assert(P) | Find(domain, Property)
```

Rules:

- `Apply` substitutes with index shifting, so an argument's binder is never captured.
- A quantifier phrase is `lambda Pr. Quant(q, D, Apply(Pr, Bound(0)))`.
- Templates cannot admit evidence, call code, or name anything not in the snapshot.

## 5. Guards

`captures_complete`, `predicate_exists(p@v)`, `role_type(capture, p@v, role)`, `concept_exists`, `domain_exists(context)`, `generation_matches`, `anchor_predicate(capture)` (the predicate comes from the anchor's candidates, not from the construction).

A failed guard rejects that candidate only, and is recorded with its name and the captures involved. A role-type guard failure is not replaced by another binding.

## 6. Construction bank (initial)

Notation: `x`, `y` entities; `P`, `Q` properties; `D` domain.

| ID | Pattern | Result |
|---|---|---|
| `vp.active` | `slot(R:predicate) sub(o:Subject)` | `λs. o(λk. R(first=s, second=k))` |
| `vp.passive` | `lex(be) slot(R:predicate, form=participle) lex(by) sub(a:Subject)` | `λs. a(λk. R(first=k, second=s))` |
| `vp.category` | `lex(be) lex(a) slot(c:concept)` | `λs. Type(s, c)` |
| `vp.neg` | `lex(do) lex(not) sub(P:Property)` | `λs. Not(P s)` |
| `vp.neg.be` | `lex(be) lex(not) lex(a) slot(c:concept)` | `λs. Not(Type(s, c))` |
| `vp.and` / `vp.or` | `sub(P) lex(and|or) sub(Q)` | `λs. P s ∧|∨ Q s` |
| `obj.and` / `obj.or` | `slot(a:entity) lex(and|or) slot(b:entity)` | `λP. P a ∧|∨ P b` |
| `np.entity` | `slot(a:entity)` (unit, see below) | `λP. P a` |
| `np.every` | `lex(every) slot(n:concept)` | `λP. FOR_ALL x∈dom(n). P x` |
| `np.some` | `lex(a) slot(n:concept)` | `λP. EXISTS x∈dom(n). P x` |
| `s.clause` | `sub(sj:Subject) sub(P:Property)` | `sj(P)` |
| `s.identity` | `slot(a) lex(and) slot(b) lex(refer) lex(to) lex(the) lex(same) lex(registered) lex(identity)` | `Equal(a, b)` |
| `s.and` / `s.or` | `sub(S) lex(and|or) sub(T)` | `S ∧|∨ T` |
| `s.passive.inverse` | `sub(sj:Subject) lex(be) slot(R:predicate, form=participle) lex(by) sub(a:Subject)` | `a(λs. sj(λk. R(first=s, second=k)))` |
| `s.wide-exists` | `lex(there) lex(be) lex(a) slot(n) lex(that) sub(sj) slot(R:predicate)` | `EXISTS k∈dom(n). sj(λs. R(first=s, second=k))` |
| `act.assert` | `sub(S) lex(.)` | `Assert(S)` |
| `act.ask.yn` | `lex(do) sub(sj) sub(P) lex(?)` | `Ask(sj P)` |
| `act.find.who` | `lex(who) sub(P) lex(?)` | `Find(env.who_domain, P)` |

- `first` and `second` are not positions in K0. The interpretation environment declares, per predicate, which of its named roles the active form's subject and object fill (for example `OWNS@1`: first `owner`, second `property`). Passive swaps the assignment explicitly.
- `np.entity` is the one unit rule. It is a category lift applied once, before binary matching, so the termination rule holds.
- The bank covers the eight directive families. Forms outside it are unknown or unsupported by design.

### Scope

`Every courier owns a key.` composes `np.every` over `vp.active(np.some)`: `FOR_ALL c. EXISTS k.`
`There is a key that every courier owns.` composes `s.wide-exists`: `EXISTS k. FOR_ALL c.`

Genuine ambiguity is declared by registering a second construction, not by guessing. The form `A key is owned by every courier.` has two registered readings (`s.clause` over `vp.passive` gives `EXISTS k. FOR_ALL c.`; `s.passive.inverse` gives `FOR_ALL c. EXISTS k.`) and must return both. With two named entities the two derivations render the same program, so `Key is owned by Alice.` stays `RESOLVED`.

Unregistered, hence `UNSUPPORTED_SEMANTIC_TARGET` or `UNKNOWN_CONSTRUCTION`: relative-clause restriction, `no N`, cardinality, tense, modality, belief, implication. A small **unsupported-marker list** (`if`, `before`, `after`, `believes`, `must`, `might`, `two`, ...) distinguishes "meaning outside K0" from "form never registered"; the marker comes from the envelope as an anchor class.

## 7. Matching and outcome

Matching is a bottom-up chart over the occurrence lattice: spans in order of increasing width, constructions in `(id, version)` order, candidates in occurrence-id order. This order fixes determinism.

A **candidate** is a match covering the whole input with result `Act`. It records construction ids and versions, a derivation tree, captures with occurrence ids and spans, role assignments, the rendered program, guard outcomes, unresolved references and K0's validation result.

Outcome, evaluated in this order:

1. A search limit was hit → `INCOMPLETE`. Candidates found are returned, marked partial.
2. Two or more distinct valid programs → `AMBIGUOUS`.
3. One valid program and at least one structurally complete match with an unresolved reference → `AMBIGUOUS`, with the unresolved match listed.
4. Exactly one valid program → `RESOLVED`.
5. A structurally complete match lacks a reference → `UNRESOLVED_REFERENCE`.
6. A complete match needs meaning K0 lacks, or an unsupported marker blocks coverage → `UNSUPPORTED_SEMANTIC_TARGET`.
7. Complete matches exist but all fail guards or K0 validation → `INVALID_CANDIDATE`.
8. The search completed with no complete match → `UNKNOWN_CONSTRUCTION`.

Several reference candidates on one occurrence produce one candidate program each. None is ranked or dropped. Recognition provenance and any recognition score are carried through and never used to choose.

If the envelope declares recognition incomplete, outcomes 4 and 8 carry the flag `recognition_incomplete`. They are not turned into `INCOMPLETE`, which refers only to GR-01's own search.

## 8. Search limits

| Limit | Value |
|---|---|
| Tokens per envelope | 64 |
| Occurrences | 256 |
| Reference candidates per occurrence | 8 |
| Chart entries (construction matches) | 4096 |
| Composition depth | 16 |
| Final candidates | 64 |
| Search work (match attempts) | 100,000 |
| Emitted program | K0 limits; additionally 512 AST nodes |

Exceeding any of these gives `INCOMPLETE` with the limit's name. An oversized envelope is rejected before search.
