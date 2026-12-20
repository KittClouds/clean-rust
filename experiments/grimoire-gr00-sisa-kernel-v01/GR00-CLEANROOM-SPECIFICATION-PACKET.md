# GR-00 SISA-K0 · Clean-room specification packet (consolidated)

Authorization: OWNER_GO__GRIMOIRE__GR00__CLEANROOM_CLOSURE and OWNER_DIRECTION · GRIMOIRE H11 (section 4).
Governing amendment: GR00-FINAL-READINESS-CONTRACT-AMENDMENT-04.md (recorded before this packet).
Status: consolidated normative text. Freeze and hash it by the custody receipt that accompanies this file. An independent author works only from this file.

Items marked **[DRAFTER DECISION, OWNER TO CONFIRM]** are not fixed by any governing source. The drafter chose the reading shown so that an independent author has a complete rule. The owner may change any of them, and a change must be recorded as a further amendment before the independent author begins.

---

## 0. Scope, precedence and exclusions

### 0.1 What is specified

A program that reads a fixture file and writes the output lines defined in sections 11 and 12. The semantics are the K0 kernel: four-valued evidence over a finite registry, assertions, guarded admission, closed queries, deterministic budgets, and outcome classes.

### 0.2 Precedence

Highest first:

1. This packet.
2. GR00-FINAL-READINESS-CONTRACT-AMENDMENT-04.md (sections 1 to 3 are incorporated below).
3. GR00-FINAL-READINESS-CONTRACT-AMENDMENT-03.md.
4. GR00-PRETERMINAL-HARDENING-CONTRACT.md, sections 1 to 6 and 15 (clarifications A02-C1 and A02-C2 incorporated below).
5. GR00-K0-CONTRACT-V02-ADDENDUM-01.md, where not superseded above.
6. GR00-K0-CONTRACT-V02.md.
7. GR00-CANONICALIZATION-CONTRACT-V01.md, section 1 (identifiers and whitespace) only. Its section 2 surface syntax (`apply`, `eq`, `$v` without `FIXTURE`) is superseded and is not used.
8. GR00-MATH-CONTRACT-V01.md, where not superseded below. Superseded points, with the governing rule:
   - Section 4 (EQUAL on distinct names gives UNKNOWN): superseded. Distinct registered entities give REFUTED (section 7.3 below).
   - Section 7 (an unbound variable inside an empty-domain quantifier is not an error; UNKNOWN_DOMAIN is raised at evaluation time): superseded. Scope and domain checks are static (section 3).

Addendum I-02 (empty `str` is not representable) is superseded by section 1.2 below.

### 0.3 Exclusions

This packet contains no implementation source, no prior reference implementation, no historical output, no development or terminal population, no defect location, and no record of any implementation session. It is complete for the purpose of the independent author. Anything not stated here is either a decision in this packet, marked above, or an ambiguity the author must record and must not resolve by guessing.

---

## 1. Values and types

### 1.1 Types

The closed set of K0 types is `Entity | Bool | I64 | U64 | Str`.

- `Entity`: a registered entity identifier.
- `Bool`: `true` or `false`.
- `I64`: signed 64-bit integer, range −2^63 to 2^63 − 1.
- `U64`: unsigned 64-bit integer, range 0 to 2^64 − 1.
- `Str`: a sequence of bytes that is valid UTF-8.

Concepts are registry objects, not types. A concept may be used only as the second argument of `type`.

The types `Event`, `Time`, `Action`, `Effect`, `Relation`, `Variable<T>`, `Domain<T>`, `Context`, `Query<T>`, `Act`, `Evidence` and `Proposition-as-term` are reserved and are not types in K0. A declaration that names one is rejected (section 6.4). No placeholder behaviour is required.

No implicit coercion exists between types. Every type mismatch is a `TypeMismatch` (section 3.3).

### 1.2 Literal representation

Canonical literal forms:

- `(value bool true)`, `(value bool false)`.
- `(value i64 N)`: `N` is decimal. A leading `-` appears only for negative values. No leading zeros except the single digit `0`.
- `(value u64 N)`: `N` is decimal, same rules, non-negative.
- `(value str empty)`: the empty string, zero bytes.
- `(value str HEX)`: a non-empty string. `HEX` is lowercase hexadecimal of the UTF-8 bytes, even length, from 2 to 512 digits (1 to 256 bytes).

`empty` is a reserved literal payload. It is not hexadecimal, so no non-empty string collides with it, and it cannot be confused with a missing value, which is a missing role filler (`MISSING_ROLE`).

Error classes for literals:

| Situation | Outcome |
|---|---|
| Empty string value `(value str empty)` | Valid `Str` literal. |
| Malformed literal: bad digits, odd length, empty payload, non-canonical number (leading zero, `+`, `-0`) | `InvalidExpression:BAD_LITERAL`. |
| Hex decodes to bytes that are not valid UTF-8 | `InvalidExpression:BAD_UTF8`. |
| Decoded string longer than 256 bytes | `ResourceLimit:LITERAL`. |

The limit counts decoded UTF-8 bytes, not hexadecimal digits.

### 1.3 Equality

- `Str` equality is exact byte equality. No Unicode normalization.
- Literals are equal only when they have the same kind and the same value. Different kinds are never equal and are never coerced.
- An embedded null byte is an ordinary byte in a valid UTF-8 string.

---

## 2. Identifiers, tokens and surface syntax

### 2.1 Identifiers

A name in any identifier position (entity, concept, predicate, domain, context, fixture, role, receipt, assertion) matches `[A-Za-z0-9_][A-Za-z0-9_.:-]*`, ASCII only, with at most 64 bytes. A variable is `$` followed by an identifier. Any other token in a name position is `InvalidExpression:BAD_IDENTIFIER` (an operation error, section 3.5).

A predicate key is `PRED@V`, with `V` an unsigned decimal version. Predicate version `V` is written in decimal without leading zeros except `0`.

A reserved instruction name is still a valid identifier in identifier positions (section 4.1).

### 2.2 Whitespace and tokens

Whitespace is ASCII space, tab, CR, LF and form feed. Vertical tab is not whitespace. Tokens are separated by one or more whitespace characters, and parentheses are single-character tokens.

### 2.3 Surface syntax of propositions

```
P := true | false
   | (rel PRED@V (ROLE TERM)*)
   | (type TERM CONCEPT)
   | (equal TERM TERM)
   | (not P)
   | (and P P P*)          -- at least two operands
   | (or P P P*)           -- at least two operands
   | (exists $x DOMAIN P)
   | (forall $x DOMAIN P)
TERM := $x | (ref ENTITY) | (value bool true|false) | (value i64 N)
      | (value u64 N) | (value str HEX) | (value str empty)
```

- `rel` binding pairs are `(ROLE TERM)`. In `(rel PRED@V ...)` every element after `PRED@V` is a binding pair. Its first element is a role name, its second is a term (section 4.1).
- `DOMAIN` and `CONCEPT` are identifiers.
- A quantifier variable must begin with `$`. Without it the statement is a syntax error.

### 2.4 Exactly one expression

A proposition or query body is exactly one expression. Anything after it is `InvalidExpression:SYNTAX`.

---

## 3. Static validation

`validate(expression, registry generation, context)` is the only way to obtain a closed proposition. A closed proposition is required by evaluation, canonicalization, assertion and admission. Validation rejects, before any evaluation, in this order:

1. Syntax and identifier errors.
2. Instruction heads that are reserved (section 4.2): `UnsupportedInstruction:<head>`.
3. A single left-to-right pass over the tree, checking the following in order at each node:
   - unknown entity, concept, predicate version or domain (`UNKNOWN_ENTITY`, `UNKNOWN_CONCEPT`, `UNKNOWN_PREDICATE`, `UNKNOWN_DOMAIN`), against the named generation and context;
   - unbound variables (`ScopeViolation:UNBOUND_VARIABLE`);
   - type errors (`TypeMismatch`);
   - role errors (`InvalidExpression:DUPLICATE_ROLE | UNDECLARED_ROLE | MISSING_ROLE`), checked left to right, with `MISSING_ROLE` after all bindings of a predicate;
   - connective arity below two (`InvalidExpression:ARITY`).
4. Resource checks that depend on the whole tree (node count, canonical size), section 10.

**Static decision.** Validity is decided statically. Reachability of a branch does not change validity. Type errors and unbound variables are reported even inside a branch that would never be evaluated, including inside an empty-domain quantifier. This supersedes the math contract's laziness rule (section 0.2).

### 3.1 Scope

Variables are bound lexically. An occurrence of `$x` is bound by the nearest enclosing quantifier or FIND that binds `$x`. An occurrence outside every binder's scope is a free variable and is `ScopeViolation:UNBOUND_VARIABLE`. In a FIND body, the FIND binder is the only binder in scope at the root; any other variable that is free there is also `ScopeViolation:UNBOUND_VARIABLE`.

Shadowing is permitted. An inner binder with the same name shadows the outer one. Resolution goes to the innermost binder. Canonicalization makes this capture-free (section 5.1).

### 3.2 Types of terms

- A variable has the member type of its binder's domain.
- `(ref e)` has type `Entity`. `e` must be a registered entity of the named generation.
- `(value ...)` has the type named by its kind.

### 3.3 Type rules

- `(rel P@V (ROLE T)*)`: every role of the signature is bound exactly once, and each filler has the role's type. A wrong-typed filler is `TypeMismatch:ROLE_TYPE`. A term that is wrong for an expression position is `TypeMismatch:TYPE_TERM`.
- `(type T C)`: `T` has type `Entity`, and `C` is a published concept.
- `(equal T1 T2)`: `T1` and `T2` have the same type. Otherwise `TypeMismatch:EQUAL_TYPES`.
- `(exists $x D P)` and `(forall $x D P)`: the binder type is the member type of `D`.
- Connectives and `not` take propositions only.

### 3.4 Role rules

Role errors are `InvalidExpression` classes (DUPLICATE_ROLE, UNDECLARED_ROLE, MISSING_ROLE). Role names are identifiers (section 4.1), so a reserved spelling is a valid role name when declared.

### 3.5 Operation errors and format errors

- An operation error (`OP_ERROR`) is produced by any proposition, term, identifier, literal, registry, admission or budget failure inside a well-formed statement. It does not stop the run.
- A format error stops the run (section 11.4).

---

## 4. Reserved instruction names

### 4.1 Scope of reservation (amendment 04, A04-C1)

Reserved names are rejected only when used in an instruction-head position. Reservation does not prohibit the same spelling in identifier positions.

| Position | Example | Classification |
|---|---|---|
| Fixture statement keyword | a line beginning `event` | Format error (unknown statement). Exit 2. |
| Instruction head: first element of a parenthesized expression in term or proposition position | `(property (ref Key))` used as a term or proposition | `OP_ERROR UnsupportedInstruction:property`. |
| Role name: first element of a binding pair `(ROLE TERM)` inside `rel` | `(property (ref Key))` as a binding of `(rel OWNS@1 ...)` | Role name. Valid when declared for the predicate. |
| Undeclared role name in `rel` | `property` not declared for the predicate | Role error `UNDECLARED_ROLE`. Not `UnsupportedInstruction`. |
| Declared identifier | `ENTITY property`, `PREDICATE property 1 ...`, `(ref property)` | Ordinary identifier. Governed by the identifier and registry rules. |
| Literal payload | `(value str HEX)` whose decoded text is a reserved spelling | Data. Not classified. |

A binding pair is identified by the position its enclosing `rel` form gives it, not by its spelling. A term in term position that is a parenthesized form is an instruction-head candidate, and the head rule applies to its first element.

### 4.2 Reserved heads

The reserved head list is: `event at during before after believes knows knows_answer reports possible necessary hypothesize add remove replace sequence let if request implies count causes permitted resolve property`.

A non-reserved, unregistered token in instruction-head position is `InvalidExpression:SYNTAX`.

### 4.3 Order

Validation order is the order of section 3. Within the pass, the first reserved instruction head is reported.

---

## 5. Canonical form and canonical execution

### 5.1 Normalizer

Applied to a closed proposition, in this order:

1. Binders become de Bruijn indices (index 0 is the innermost binder at the point of reference). Binder names are discarded.
2. Bottom-up, for each `and` and `or`: normalize the children; flatten same-operator children (associativity); encode each operand; sort the operands by the bytes of their encodings (commutativity); remove duplicate operands (idempotence); if exactly one operand remains, replace the connective with that operand.
3. `rel` bindings are sorted by role name bytes (role order is independent of input order).
4. Literal and identifier encodings are fixed (section 5.2).

Not applied, and therefore not identity-preserving: negation removal, double negation, De Morgan, quantifier reordering, operand reordering of `equal`, `not`, `type` and `rel` (other than role ordering), merging of unrelated predicates, context canonicalization. Logical equivalence of non-canonical pairs is established only by evaluation agreement, never by identical canonical form.

### 5.2 Canonical encoding (version `grimoire.canonical.v3`)

Text, ASCII, single spaces, no line breaks.

```
P := true | false
   | (not P)
   | (and P P+) | (or P P+)              -- at least two operands, flattened, sorted, deduplicated
   | (exists D P) | (forall D P)         -- D is a domain identifier
   | (rel PRED@V (ROLE T)*)              -- roles sorted by ROLE bytes
   | (type T CONCEPT)
   | (equal T T)
T := (var I) | (ref ENTITY)
   | (value bool true|false)
   | (value i64 N) | (value u64 N)
   | (value str HEX) | (value str empty)
```

- `I` is the de Bruijn index in decimal.
- `N` is decimal with a leading `-` only for negative `i64`, no leading zeros except `0`.
- `HEX` is lowercase hexadecimal of the UTF-8 bytes. `empty` is the empty string.
- Operand order is lexicographic byte order of the encoded operand.
- The canonical grammar version is `grimoire.canonical.v3`. Every expression admissible under v02 has the same encoding under v3, except that the empty string is now representable.

Canonical size limit: section 10.

### 5.3 Canonical query form

A FIND query `(find $x D P)` has the canonical form

```
Q := (find D P*)
```

where `D` is the domain identifier and `P*` is the normalized body with `$x` as de Bruijn index 0 and encoded with the grammar above. The variable name is discarded (alpha-equivalence). The form begins with `(find` and is therefore distinct from every proposition form.

### 5.4 Canonical execution

ASK and FIND evaluate the canonical form produced by the normalizer above. Steps are counted on that form (section 10.2). Static validation, canonicalization and canonical serialization are not evaluation steps and do not consume budget. Their costs are bounded by the static limits in section 10.1.

Idempotence, commutativity and associativity of the connectives hold over all four statuses, so canonical execution cannot change a semantic status.

Consequences, stated for the author:

1. `and(P,P,Q)`, `and(P,Q)`, `and(Q,P)` and `and(P,and(P,Q))` have identical step counts and statuses under canonical execution.
2. Negation, De Morgan, double negation and quantifier reordering are not normalized. Expressions with equal status under those rewrites may have different step counts.
3. Budget exhaustion is decided on the canonical form.
4. `Incomplete(BUDGET_EXHAUSTED)` never carries a status.

---

## 6. Registry, generations, domains and contexts

### 6.1 Pending builder and publication

- Entities, concepts, predicate versions and domains are declared in a pending builder. Declarations never affect evaluation.
- `PUBLISH` atomically creates registry generation `G+1` by copying the previous immutable snapshot and adding the pending declarations. The new snapshot is validated before it is installed. On any failure, nothing is installed and the pending builder is unchanged.
- Generation 0 is the empty snapshot. Published generations are immutable and remain accessible by number as evaluation targets.
- A `PUBLISH` with no pending declarations creates generation `G+1` (literal reading of the rule above). **[DRAFTER DECISION, OWNER TO CONFIRM]**

### 6.2 Redeclaration

- An identical redeclaration of an entity, concept or predicate version is accepted as a no-op.
- A different definition under the same key is `RegistryRejected:CONFLICTING_DEFINITION`.
- A predicate version is never reinterpreted.
- Predicate signatures: `PREDICATE <id> <version> <role>:<type> ...`. Role definitions are stored sorted by role name bytes. A duplicate role name in one signature is `RegistryRejected:DUPLICATE_ROLE`, raised at publication. Each role has cardinality exactly one. A signature with more than 32 roles is `ResourceLimit:ARITY`.
- A signature has no result-type field. Every `rel` application is a proposition (amendment 03, A03-C1). The canonical signature is `(predicate PRED V (role R T)*)`, roles sorted, `T` in {entity, bool, i64, u64, str}.
- A zero-role predicate **[DRAFTER DECISION, OWNER TO CONFIRM]**: accepted, with an empty role list.

### 6.3 Contexts and domains

- Contexts are isolated namespaces. A context needs no declaration. Its evidence set is empty until something is admitted.
- The registry is shared across contexts. Domains are declared per context: `DOMAIN <ctx> <id> <type> complete|incomplete <member>*`.
- A domain snapshot is `DomainSnapshot {domain_id, context_id, member_type, members, completeness, generation}`.
- Members are sorted ascending by member token bytes and must be distinct. A duplicate member is `RegistryRejected:DUPLICATE_MEMBER`. A member of the wrong kind is `RegistryRejected:MEMBER_TYPE`. An entity member not declared in the new generation is `RegistryRejected:UNKNOWN_ENTITY`. Member sorting by token bytes **[DRAFTER DECISION, OWNER TO CONFIRM]**: the contract says only "sorted".
- Member token forms: an entity domain takes a bare entity identifier. Every other domain takes `<kind>:<value>`, with kind equal to the domain's member type: `bool:true`, `bool:false`, `i64:<N>`, `u64:<N>`, `str:<HEX>` or `str:empty`. (A typed token, so an entity identifier and a literal prefix are never ambiguous.)
- A domain is evaluated at the generation named by the query, which is also its domain generation `G_D`. A domain published at generation 3 and evaluated at generation 7 has `G_D = 7` and the same members. Publication generation is provenance only and is part of no identity.
- An incomplete domain with no members gives UNKNOWN for both quantifiers and evaluates no candidate.

### 6.4 Reserved computational types

A declaration that names a reserved computational type (`Event`, `Time`, `Action`, `Effect`) is rejected. No K1 or K2 behaviour is specified or required (amendment 03, A03-C2). Its outcome class is a `RegistryRejected` for the declaration; the exact code is **[DRAFTER DECISION, OWNER TO CONFIRM]** `RegistryRejected:BAD_IDENTIFIER`, because no reserved-type code is listed in the output taxonomy.

### 6.5 Administrative pending discard (amendment 03, A03-C3)

An administrative operation `discard_pending` discards the entire unpublished declaration batch. It must not:

- modify any published registry generation;
- advance the generation counter;
- modify assertions, admitted evidence or historical snapshots;
- admit evidence or execute any semantic effect.

Repeated discard on an empty builder is idempotent. A failed publication leaves the pending builder unchanged (section 6.1). `discard_pending` is not a fixture statement and is not one of the sixteen instructions. It is an administrative operation for the harness only.

---

## 7. Evidence and the four-valued algebra

### 7.1 Status

A status is a pair `(pos, neg)` of independent booleans.

| Status | pos | neg |
|---|---|---|
| UNKNOWN | 0 | 0 |
| SUPPORTED | 1 | 0 |
| REFUTED | 0 | 1 |
| BOTH | 1 | 1 |

Nothing follows from the absence of a record. The logic is not closed-world. No classical inference: `P and not(P)` establishes no unrelated proposition.

### 7.2 Connectives

- `V(not p) = (p.neg, p.pos)`
- `V(and(p, q)) = (p.pos and q.pos, p.neg or q.neg)`; n-ary: fold, which is associative and commutative.
- `V(or(p, q)) = (p.pos or q.pos, p.neg and q.neg)`
- `true` = SUPPORTED, `false` = REFUTED.
- Connectives evaluate every operand. Nothing short-circuits, so the result does not depend on operand order.

### 7.3 Atoms and equality

- `rel` and `type`: the admitted-evidence status of the ground key in the snapshot context (section 8). No record gives UNKNOWN.
- `equal` is exact typed equality and is never UNKNOWN:
  - Both entities: same identifier gives SUPPORTED; different identifiers give REFUTED (registered identities are distinct objects).
  - Both literals of one kind: equal gives SUPPORTED; unequal gives REFUTED.
  - This decides identity of references and values. It does not decide real-world co-reference. This supersedes the math contract's UNKNOWN rule (section 0.2).

### 7.4 Quantification over a finite domain

For a complete domain with members `m_i`:

- `exists`: fold OR over `V(p[x:=m_i])`, starting from REFUTED. Empty gives REFUTED.
- `forall`: fold AND over `V(p[x:=m_i])`, starting from SUPPORTED. Empty gives SUPPORTED.

For an incomplete domain:

- `exists`: positive support is the OR of positive supports of the members. Negative support is never established (`neg = false`). Empty gives UNKNOWN.
- `forall`: negative support is the OR of negative supports of the members. Positive support is never established (`pos = false`). Empty gives UNKNOWN.

Domain incompleteness and budget exhaustion are distinct (section 10.3).

---

## 8. Assertions, admission and evidence

### 8.1 ASSERT

`ASSERT <ctx> <proposition>` validates the proposition as closed against the latest published generation, computes its identities, and records an assertion `{assertion_id, context, proposition, provenance, registry_generation, ledger_sequence}` in the assertion ledger. It admits no evidence.

Composite assertions are representable. They admit nothing. Admission takes only ground atoms.

An assertion identifier is `A<k>`, where `k` is 1 for the first assertion in that context and increases by one per assertion in that context.

### 8.2 Authority

- `ASSERT`, `ASK` and `FIND` never admit evidence, whatever their text. An `owner:` source in an `ASSERT` creates no evidence.
- `ASK` and `FIND` are read-only. They do not change the registry, the assertion ledger, the evidence store or any receipt.
- `ADMIT` is the only admission statement. It is accepted only from fixture input, which is the harness input for the fixture population. The label in `owner:<label>` is a source label recorded in the receipt digest. It is not authentication, and the packet does not claim that it is.

### 8.3 ADMIT

`ADMIT <ctx> <receipt-id> positive|negative <ground-proposition> <source>`.

- `<source>` is the last whitespace-separated token. The ground proposition is everything between the receipt identifier and that token.
- The ground proposition must be a closed `rel` or `type` proposition (`AdmissionRejected:NOT_GROUND_ATOMIC` otherwise).
- It is validated against the latest published generation (addendum 01, I-06).
- `<source>` is `owner:<label>` (a label, identifier syntax) or `assertion:<id>`. A malformed source is `AdmissionRejected:BAD_SOURCE`.
- An `assertion:<id>` source must exist in the same context, must have the same registry generation as the atom, and must have the same canonical proposition as the atom. Otherwise `AdmissionRejected:SOURCE_MISMATCH`.
- A malformed receipt identifier is `AdmissionRejected:BAD_RECEIPT`.

**Replay.** The replay key is (context, receipt_id). The receipt digest is

```
SHA256("grimoire.receipt.v2\n" + context + "\n" + receipt_id + "\n" + polarity + "\n" + canonical_atom + "\n" + source + "\n" + generation)
```

where `polarity` is `positive` or `negative` and `generation` is the decimal generation named at admission.

- Same key, same digest: `REPLAYED`. No state changes. Returns the original record's sequence.
- Same key, different digest: `AdmissionRejected:RECEIPT_CONFLICT`.
- New key: `ACCEPTED`. Appends one admitted record with the next context-local sequence and advances the context's evidence generation by one.

All checks run before any mutation. A rejected admission mutates nothing.

### 8.4 Status of an atom

The status of a ground key in a context at snapshot evidence generation `E` is `(exists positive record with sequence <= E, exists negative record with sequence <= E)`, mapped through section 7.1. Positive and negative records coexist.

---

## 9. Queries

### 9.1 ASK

`ASK(p, context, generation, budget)` returns an evaluation result with outcome, status (absent when incomplete), context snapshot, source identity, semantic and instance identities, and steps.

### 9.2 FIND

`FIND(x:D, p, context, generation, budget)` is a closed query over `D`.

- `x` is bound to each member of `D` in member-token order (section 6.3).
- Each candidate receives a status.
- The result groups the candidates into four classes: SUPPORTED, REFUTED, UNKNOWN, BOTH. Contradictory candidates (BOTH) are retained.
- It reports execution completeness and domain completeness.
- An incomplete FIND is `Incomplete` and lists the candidates it classified, with the first unclassified member as `next`.
- The result count is at most 4096 (section 10.1).

### 9.3 Identities

**ASK, proposition identities.** With canonical form `C`, referenced predicate keys in ascending bytewise order, and `H_sig(PRED@V) = SHA256("grimoire.signature.v2\n" + canonical-signature)`:

- Source: `SHA256("grimoire.source.v2\n" + S)`, where `S` is the expression text trimmed of ASCII whitespace.
- Semantic: `SHA256("grimoire.semantic.v2\n" + BODY)`, where `BODY = C + "\n" + join("\n", ["sig PRED@V " + H_sig(PRED@V)])`. With no referenced predicates, `BODY = C + "\n"`.
- Instance: `SHA256("grimoire.instance.v2\n" + SEM + "\ncontext " + ctx + "\nregistry " + G + "\nevidence " + E + "\ndomain " + G_D + "\nprovenance " + P)`, where `SEM` is the semantic identity hex, `E` is the context's evidence generation at evaluation, `G_D = G`, and `P` is `fixture:<fixture-id>:line:<n>`.

**FIND, query identities.** The canonical form is the query form `Q` (section 5.3).

- Source: `SHA256("grimoire.query.source.v3\n" + S)`, where `S` is the whole trimmed `(find ...)` text.
- Semantic: `SHA256("grimoire.query.semantic.v3\n" + BODY)`, with `BODY` built as for ASK from `Q`.
- Instance: as for ASK, with the tag `grimoire.query.instance.v3`.

**Properties.**

- Source identity is over the written text. Only leading and trailing ASCII whitespace is removed, so internal whitespace and spelling differences change the source identity.
- Semantic identity is invariant under alpha-renaming of binders, operand reordering, role reordering in `rel`, and duplicate removal in `and`/`or`.
- Instance identity changes with context, registry generation, evidence generation, domain generation and provenance.
- Tags are distinct namespaces. A query digest never equals a proposition digest on identical text.
- A predicate version is part of the key `PRED@V`, so a version change changes the semantic identity.
- Predicate keys are sorted by the bytes of the string `PRED@V`. Versions are not compared numerically. `OWNS@10` precedes `OWNS@2`.
- An unreferenced predicate declared in a new generation changes the instance identity through the registry generation, and leaves the semantic and source identities unchanged (amendment 02, A02-C1).
- SHA-256 collision resistance is assumed. Identities are comparable only within one harness session and one registry lineage. No global uniqueness is claimed (amendment 03, A03-C4).

### 9.4 Snapshot

`ctx:<ctx>;registry:<G>;evidence:<E>;domain:<G_D>`, where `E` is the context's evidence generation at evaluation and `G_D = G`.

---

## 10. Resource limits, budgets and outcomes

### 10.1 Declared limits

| Limit | Value | Breach |
|---|---|---|
| AST nodes per expression | 4096 | `ResourceLimit:NODES` |
| AST depth | 128 | `ResourceLimit:DEPTH` |
| Predicate arity (roles) | 32 | `ResourceLimit:ARITY` |
| Identifier size (bytes) | 64 | `ResourceLimit:IDENTIFIER` |
| String literal size (decoded bytes) | 256 | `ResourceLimit:LITERAL` |
| Domain cardinality | 4096 | `ResourceLimit:DOMAIN` |
| Binder depth | 32 | `ResourceLimit:BINDER_DEPTH` |
| FIND result count | 4096 | `ResourceLimit:RESULTS` |
| Canonical encoding size (bytes) | 65536 | `ResourceLimit:CANONICAL` |
| Default evaluation steps | 1,000,000 | `ResourceLimit:STEPS` when a requested budget exceeds it |

Breach is reported as `ResourceLimit:<LIMIT>` and nothing is truncated.

**Measurement [DRAFTER DECISION, OWNER TO CONFIRM].** AST nodes are the atoms and parenthesized forms of the surface expression. AST depth is the maximum nesting of parenthesized forms on a path. Binder depth is the maximum number of nested quantifiers on a path. Canonical size is the byte length of the canonical encoding of the proposition or query.

The parser checks depth on entry to each list, so recursion never exceeds the declared depth.

### 10.2 Steps

**[DRAFTER DECISION, OWNER TO CONFIRM]** The source states the step rule only at the level of "one step per expression-node visit and one step per quantifier member iteration and per FIND candidate". The following reading is fixed here so the `steps=` values are comparable:

- One step for each node of the canonical form visited during evaluation, propositions and terms both.
- One step for each quantifier member iteration (each `m_i` evaluated).
- One step for each FIND candidate.
- Validation and canonicalization take no steps.

A step is counted only if it is accepted. A step that would exceed the budget is refused and not counted, so a reported `steps` value never exceeds the budget. Exhaustion inside a quantifier returns `Incomplete` with the steps accepted so far.

### 10.3 Budget

- The default budget is 1,000,000 steps. A query may declare `budget=<N>` with `N` no larger than 1,000,000. A larger value is `ResourceLimit:STEPS`.
- A budget of zero **[DRAFTER DECISION, OWNER TO CONFIRM]**: an ASK with budget zero is `Incomplete(BUDGET_EXHAUSTED)` with `steps=0` if it has any step to take, and `Complete` otherwise. Not specified otherwise; record in AMBIGUITIES.md.
- Partial quantification under budget exhaustion yields `Incomplete`, while the domain's completeness remains reported as complete or incomplete.
- Budget exhaustion and domain incompleteness are distinct.

### 10.4 Outcome taxonomy

```
Complete
Incomplete(BUDGET_EXHAUSTED)
InvalidExpression(<code>)
TypeMismatch(<code>)
ScopeViolation(UNBOUND_VARIABLE)
GenerationMismatch
UnsupportedInstruction(<head>)
ResourceLimit(<LIMIT>)
RegistryRejected(<code>)
AdmissionRejected(<code>)
```

`Incomplete` never carries a semantic status. It reports the steps accepted and the cause. A semantic UNKNOWN means a completed computation found neither positive nor negative support. An error or an incomplete execution is never reported as UNKNOWN.

---

## 11. Fixture file: input, statements and format

### 11.1 Input

- A text file, lines separated by LF. A trailing CR on a line is stripped.
- Each line is trimmed of ASCII whitespace. Empty lines and lines beginning with `#` are ignored.
- Line numbers are 1-based physical lines and count every line, including ignored ones.
- Tokens are separated by one or more ASCII spaces.
- At most one statement per line.

### 11.2 Blocks (amendment 04, A04-C2)

A file contains one or more `FIXTURE <id>` blocks. A block runs from its `FIXTURE` line to the line before the next `FIXTURE` line, or to end of file.

Each block initializes a fresh, independent machine state. The following are reset at the start of each block: the registry and its generation counter; pending declarations; the assertion ledger; the evidence store; context-local evidence generations; admission receipt identities; and all fixture-local sequence counters. No state carries across a block boundary. Context isolation applies within a block as in section 3.1 and section 8.

Fixture identifiers are unique within one file. A duplicate is a format error (section 11.4). **[DRAFTER DECISION, OWNER TO CONFIRM]** The duplicate rule is a format error because it can be detected only by reading the whole file.

Identifiers of registry objects and admission receipts may repeat across blocks. Within a block they keep their uniqueness rules.

Operations before the first `FIXTURE` line are a format error.

### 11.3 Statements

Declarations, which print nothing on success:

- `ENTITY <id>`: pending entity declaration.
- `CONCEPT <id>`: pending concept declaration.
- `PREDICATE <id> <version> <role>:<type> ...`: pending predicate declaration. `<version>` is an unsigned decimal. `<type>` is one of `entity`, `bool`, `i64`, `u64`, `str`. Any other type token is a format error.
- `DOMAIN <ctx> <id> <type> complete|incomplete <member>*`: pending domain declaration. `complete` or `incomplete` is the completeness word; any other word is a format error.
- `PUBLISH`: publishes the pending batch as the next generation (section 6.1).

Evidence and queries:

- `ASSERT <ctx> <proposition>`.
- `ADMIT <ctx> <receipt-id> positive|negative <ground-proposition> <source>` (section 8.3).
- `ASK <query-id> <ctx> @<generation> [budget=<N>] <proposition>`.
- `FIND <query-id> <ctx> @<generation> [budget=<N>] (find $x <domain> <proposition>)`.

Inspection:

- `STATE <ctx>`: prints the digest line in section 12.5. It evaluates nothing.

An unknown statement keyword is a format error (`unknown statement <kw>`). A malformed statement is a format error.

**Statement shape [DRAFTER DECISION, OWNER TO CONFIRM].** A statement is well-formed in shape when it has its keyword, the required token positions, `@` followed by an unsigned decimal generation (ASK, FIND), an optional `budget=<digits>` token immediately after the generation, and the proposition or ground proposition as the remainder of the line. Everything inside the proposition, identifier syntax and literal syntax are operation errors, not format errors.

### 11.4 Format errors

A format error stops the run. Nothing is printed to standard output, the reason is written to standard error, and the exit status is 2. A format error is detected anywhere in the file, including a later block. The whole file must be read and validated before any output line is written. A malformed later block therefore produces no output for an earlier block.

Format errors include: a statement before the first `FIXTURE`; an unknown statement keyword; a malformed statement (section 11.3); an unknown type token in `PREDICATE`; a bad completeness word in `DOMAIN`; a non-numeric version or arity; a malformed `@` generation token; a duplicate fixture identifier.

Operation errors (section 3.5) do not stop the run.

---

## 12. Output: exact formats

### 12.1 Line form

Every output line is tab-separated, LF-terminated:

```
<fixture-id> TAB <op> TAB <body>
```

`<op>` is the query identifier for ASK and FIND, the receipt identifier for ADMIT, and `line:<n>` otherwise, where `<n>` is the physical line number of the statement.

Declarations print nothing on success.

### 12.2 ASSERT

Success: `<fixture-id> TAB line:<n> TAB ASSERT TAB RECORDED TAB A<k>`.

### 12.3 ADMIT

Success: `<fixture-id> TAB <receipt-id> TAB ADMIT TAB ACCEPTED TAB <seq>` for a new key, or `... TAB ADMIT TAB REPLAYED TAB <seq>` for a replay. `<seq>` is the context-local evidence sequence (1-based). A replay returns the original record's sequence.

### 12.4 ASK

Complete: `<fixture-id> TAB <qid> TAB ASK TAB COMPLETE TAB <STATUS> TAB steps=<n> TAB snapshot=<snap> TAB source=<hex> TAB semantic=<hex> TAB instance=<hex>`

Incomplete: `<fixture-id> TAB <qid> TAB ASK TAB INCOMPLETE TAB BUDGET_EXHAUSTED TAB steps=<n>`

`<STATUS>` is `SUPPORTED`, `REFUTED`, `UNKNOWN` or `BOTH`. `<snap>` is the snapshot string of section 9.4.

### 12.5 FIND

Complete: `<fixture-id> TAB <qid> TAB FIND TAB COMPLETE TAB domain=<complete|incomplete> TAB steps=<n> TAB snapshot=<snap> TAB source=<hex> TAB semantic=<hex> TAB instance=<hex> TAB classes=<list>`

Incomplete: `<fixture-id> TAB <qid> TAB FIND TAB INCOMPLETE TAB BUDGET_EXHAUSTED TAB domain=<...> TAB steps=<n> TAB snapshot=<...> TAB source=<...> TAB semantic=<...> TAB instance=<...> TAB classes=<list> TAB next=<member-token>`

`<list>` is every candidate in ascending member-token order, written `<member-token>=<STATUS>` and joined by `,`. It is empty when the domain is empty. `next` is the first member not classified.

In FIND, `G` and `G_D` are the generation named by the query.

### 12.6 STATE

`<fixture-id> TAB line:<n> TAB STATE TAB <ctx> TAB registry:<G> TAB registry_digest=<hex> TAB assertions=<ids> TAB admitted=<count> TAB evidence=<E> TAB receipts=<list>`

- `G` is the latest published generation.
- `ids` is the comma-joined assertion identifiers of `<ctx>` in record order. Empty if none.
- `admitted` is the number of accepted admitted records in `<ctx>`. Replays are not counted.
- `E` equals `admitted`.
- `list` is every receipt of `<ctx>` as `<receipt-id>=<receipt-digest>`, ordered by receipt identifier bytewise, joined by `,`. Empty if none.
- For a context with no state: `assertions` is empty, `admitted=0`, `evidence=0`, `receipts` is empty.
- Registry digest: SHA-256 with no tag, over the body `generation <G>\n`, then for each entity identifier ascending bytewise `entity <id>\n`, then each concept ascending `concept <id>\n`, then each predicate key `PRED@V` ascending bytewise `predicate <PRED@V> <canonical-signature>\n`, then for each context and each domain identifier, both ascending bytewise, `domain <ctx> <id> <type> <complete|incomplete> <member-tokens joined by single spaces>\n`. A domain with no members still ends with the single space before the newline.

**[DRAFTER DECISION, OWNER TO CONFIRM]** The STATE line is given the form `<fixture-id> TAB line:<n> TAB STATE ...` to match the operation-column rule of section 12.1. The source leaves the STATE operation column unstated.

### 12.7 Error lines

`<fixture-id> TAB <op> TAB OP_ERROR TAB <Class> TAB <code>`

- `<op>` is `line:<n>` for a declaration, PUBLISH or ASSERT error; the query identifier for ASK and FIND; the receipt identifier for ADMIT.
- `<Class>` and `<code>` are from section 12.8.
- `GenerationMismatch` has an empty code, so its line ends with a tab.

### 12.8 Class and code table

- `ResourceLimit`: `IDENTIFIER`, `LITERAL`, `ARITY`, `NODES`, `DEPTH`, `BINDER_DEPTH`, `DOMAIN`, `RESULTS`, `CANONICAL`, `STEPS`.
- `InvalidExpression`: `SYNTAX`, `BAD_IDENTIFIER`, `BAD_LITERAL`, `BAD_UTF8`, `ARITY`, `DUPLICATE_ROLE`, `UNDECLARED_ROLE`, `MISSING_ROLE`, `UNKNOWN_DOMAIN`, `UNKNOWN_PREDICATE`, `UNKNOWN_ENTITY`, `UNKNOWN_CONCEPT`.
- `TypeMismatch`: `TYPE_TERM`, `ROLE_TYPE`, `EQUAL_TYPES`.
- `ScopeViolation`: `UNBOUND_VARIABLE`.
- `GenerationMismatch`: empty code.
- `UnsupportedInstruction`: the reserved head name, for example `UnsupportedInstruction TAB event`.
- `RegistryRejected`: `UNKNOWN_ENTITY`, `MEMBER_TYPE`, `DUPLICATE_ROLE`, `DUPLICATE_MEMBER`, `CONFLICTING_DEFINITION`, `BAD_IDENTIFIER`.
- `AdmissionRejected`: `NOT_GROUND_ATOMIC`, `SOURCE_MISMATCH`, `BAD_SOURCE`, `BAD_RECEIPT`, `RECEIPT_CONFLICT`.

Where a condition in this packet has no code in the table, the author records it in AMBIGUITIES.md and does not invent a code.

### 12.9 Exit status

0 on success, including when individual statements produced error lines. 2 on a format error, with no standard output.

---

## 13. Requirements the independent author must verify (from amendment 04, sections 1 to 3)

The author constructs and runs its own tests for each of the following. The author records each result with its own fixture text and expected outcome, derived from this packet.

Reserved spellings (A04-C1):

- R1: `property` as a declared role of a predicate is accepted and admitted.
- R2: `property` as a declared entity used through `(ref property)` is accepted.
- R3: `property` as a declared predicate used as `(rel property@1 ...)` is accepted.
- R4: `(property (ref Key))` in term or proposition position gives `UnsupportedInstruction:property`, and the run continues.
- R5: `property` as an undeclared role gives `UNDECLARED_ROLE`, not `UnsupportedInstruction`.
- R6: a reserved instruction nested in a proposition, for example `(and (rel P@1 ...) (event ...))`, gives `UnsupportedInstruction:event`.
- R7: `(value str 70726f7065727479)` is an ordinary string value and is not classified.

Blocks (A04-C2):

- B1: one block, normal output, exit 0.
- B2: two valid blocks, output independent for each, exit 0.
- B3: the same registry identifier in two blocks, accepted in both.
- B4: the same receipt identifier in two blocks, accepted in both, with no collision across blocks.
- B5: evidence admitted in block 1 and absent in block 2; block 1 finds it, block 2 does not.
- B6: a pending declaration in block 1 is not inherited by block 2. Operations in block 2 that depend on it report the undeclared-name error for that object.
- B7: a generation advanced in block 1 leaves block 2 at the initial generation.
- B8: a duplicate fixture identifier gives exit 2 and no output.
- B9: an operation before the first `FIXTURE` gives exit 2 and no output.
- B10: a valid block 1 followed by a malformed block 2 gives exit 2 and no output, including none for block 1.

The author derives the expected output of each case from this packet, before running it.

---

## 14. Open items recorded for the owner

Each **[DRAFTER DECISION, OWNER TO CONFIRM]** marker in this packet is an open item. In summary:

1. `PUBLISH` with an empty batch creates a generation (6.1).
2. Zero-role predicates are accepted (6.2).
3. Member sorting is by member-token bytes (6.3).
4. Reserved computational type declarations use `RegistryRejected:BAD_IDENTIFIER` (6.4).
5. Measurement of nodes, depth, binder depth and canonical size (10.1).
6. Step counting: term nodes count, quantifier and FIND candidate steps (10.2).
7. Budget zero (10.3).
8. Duplicate fixture identifier is a format error (11.2).
9. Statement shape rule for format versus operation errors (11.3).
10. STATE operation column (12.6).

The author records any further silence in AMBIGUITIES.md.
