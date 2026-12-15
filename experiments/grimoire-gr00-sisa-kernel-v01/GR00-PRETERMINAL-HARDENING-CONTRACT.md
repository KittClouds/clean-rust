# GR-00 SISA-K0 · preterminal hardening contract (amendment 02)

Authorization: `OWNER_GO__GRIMOIRE__GR00__PRETERMINAL_HARDENING`
Parent: `OWNER_GO__GRIMOIRE__GR00__K0_CONTRACT_COMPLETION`
Baseline: development checkpoints `12afd463` (v02 implementation) and `c4e86049` (matrix correction).
Status of this document: **prospective**. It was written before any change to the kernel, the reference
evaluator or the fixtures. Where it changes v02 behaviour, the affected identity values are listed in section 8.

Disposition while this amendment is open: `GR00_SISA_K0_HOLD`.

This amendment supersedes the following v02 clauses only where stated:

| v02 clause | Superseded by |
|---|---|
| Section 5 (canonicalization applies to evaluation) | Section 2 (canonical execution policy) |
| Section 6 (literal grammar, `HEX` non-empty) | Section 1 (empty string literal) |
| Section 7 (FIND identities not defined; FIND source identity uses `grimoire.source.v2`) | Section 3 (closed query identity) |
| Section 9 (domain generation wording) | Section 5 (domain generation resolved) |
| Section 11.1 (`owner:<label>` as admission source authority) | Section 4 (trusted harness boundary) |
| Addendum I-02 (empty `str` literal not representable) | Section 1 |
| Addendum I-08 (FIND reports source identity only) | Section 3 |

Everything else in v02 and the addendum remains in force.

---

## 1. H01-A · Empty UTF-8 values and literal representation

### 1.1 Representation

- The empty string is a valid typed value of type `str`.
- Canonical literal forms:
  - `(value str empty)` for the empty string (zero bytes).
  - `(value str HEX)` for a non-empty string, where `HEX` is lowercase hexadecimal of the UTF-8 bytes, even length, one to 512 digits (1 to 256 bytes).
- `empty` is a reserved literal payload. It is not hexadecimal, so no non-empty string can collide with it, and it cannot be confused with a missing value, because a missing value is a missing role filler (`MISSING_ROLE`), not a literal.
- Fixture member token forms: `str:empty` and `str:<HEX>`.

### 1.2 Required distinctions (normative)

| Situation | Outcome |
|---|---|
| Empty string value `(value str empty)` | A valid `str` literal. Equal only to the same empty string. |
| Missing value (a declared role with no filler) | `InvalidExpression:MISSING_ROLE`. Not a literal. |
| Unresolved reference `(ref e)` with `e` not declared | `InvalidExpression:UNKNOWN_ENTITY`. |
| Invalid UTF-8 (hex decodes to bytes that are not UTF-8) | `InvalidExpression:BAD_UTF8`. (v02 reported `BAD_LITERAL`. Changed: see section 8.) |
| Unknown predicate (no declared signature) | `InvalidExpression:UNKNOWN_PREDICATE`. |
| Unknown proposition (declared predicate, no admitted evidence) | Semantic `UNKNOWN`, a completed result. Not an error. |
| Malformed literal (bad digits, odd length, empty payload, non-canonical number) | `InvalidExpression:BAD_LITERAL`. |

### 1.3 Limits

- A string literal of 0 to 256 bytes is accepted. A 257-byte string is `ResourceLimit:LITERAL`. The limit counts decoded UTF-8 bytes, not hexadecimal digits.

### 1.4 Equality and no coercion

- `str` equality is exact byte equality of the UTF-8 sequence.
- No Unicode normalization is applied. Two canonically equivalent but byte-different strings are distinct.
- No implicit conversion exists between `str` and any other type. `EQUAL` across types is `TypeMismatch:EQUAL_TYPES` even when the other value is empty, zero or `false`.
- An embedded null byte (`00`) is an ordinary byte in a valid UTF-8 string.

### 1.5 Encoding version

- Canonical grammar version: `grimoire.canonical.v3`. The only grammar change is the added `empty` payload.
- Canonical encodings of every expression that v02 accepted are byte-identical under v3. Therefore every v02 semantic and instance digest whose canonical text contains no empty string is unchanged. The identity tags `grimoire.semantic.v2` and `grimoire.instance.v2` are kept, because their bodies are unchanged. This is a claim to verify, not assume: section 9 requires identity values from the v02 population to be reproduced exactly.

---

## 2. H01-B · Semantic identity, evaluation and step accounting

### 2.1 Facts about the v02 implementation

- v02 validated the source into a `Prop` AST and evaluated that AST directly. Canonicalization was computed only to produce the canonical text and identities.
- Consequently `AND(P,P,Q)` and `AND(P,Q)` had different step counts, although their semantic identities were equal under the normalizer.

### 2.2 Policy adopted

- **Canonical execution.** ASK and FIND evaluate the canonical form produced by the declared normalizer (flatten, sort by canonical bytes, deduplicate, collapse single operands, role ordering). Steps are counted on that form.
- **Costs reported separately.** Static validation, canonicalization and canonical serialization are not evaluation steps and do not consume budget. They are bounded by the declared static limits (4096 AST nodes, 128 depth, 65536 canonical bytes) and are reported separately in benchmarks (phase A5).
- The four-valued result is unchanged. Idempotence, commutativity and associativity of the connectives were verified over all four statuses (`algebra_laws_hold_exhaustively`), so canonical execution cannot change a semantic status.

### 2.3 Implications (documented, not hidden)

1. `AND(P,P,Q)`, `AND(P,Q)`, `AND(Q,P)`, `AND(P,AND(P,Q))` and every other reordered, reassociated or duplicated spelling have **identical** step counts and identical statuses under canonical execution.
2. Negation, De Morgan, double negation and quantifier reordering are **not** normalized (contract section 5). Expressions with equal status under those rewrites may have different step counts. Equal semantics is not identical operational cost.
3. Budget exhaustion is decided on the canonical form. A query that exhausts its budget in one spelling exhausts it at the same step in every spelling with the same canonical form.
4. `Incomplete(BUDGET_EXHAUSTED)` still never carries a semantic status.
5. Under canonical execution the reported step count can be lower than v02's count for the same text, because duplicates are removed. This is a deliberate change (section 8).

### 2.4 Required comparison fixtures

For each group: the steps and statuses must be equal within the group.

- `AND(P,P,Q)` vs `AND(P,Q)`
- `AND(P,Q,R)` vs `AND(R,Q,P)` vs `AND(P,AND(Q,R))`
- `OR` analogues.
- `NOT(NOT(P))` vs `P`: same status; steps differ (2 negation nodes). Recorded as a non-cost-equivalence example.

---

## 3. H01-C · Closed query identity for FIND

### 3.1 Closed query object

A FIND expression `(find $x D P)` is a **closed query**. The variable `$x` is bound by the query, so the query has no free variables. Its body `P` is open relative to `$x` only.

Canonical query form (version `grimoire.query.v3`):

```
Q := (find D P*)           where P* is the canonical body
```

- `D` is the domain identifier.
- `P*` is the normalized body (section 2 normalizer) with `$x` as de Bruijn index 0. The body is encoded with the proposition grammar of `grimoire.canonical.v3`. Variable references in `P*` are `(var 0)` for `$x` and deeper indices for inner binders.
- The variable name is discarded (alpha-equivalence).
- The query form is distinct from every proposition form, because it begins with `(find`.

### 3.2 Identity classes

- **Source identity**: `H("grimoire.query.source.v3\n" || S)`, where `S` is the trimmed expression text as written. This replaces the v02 FIND source identity, which used the proposition tag `grimoire.source.v2`.
- **Semantic identity**: `H("grimoire.query.semantic.v3\n" || Q || "\n" || L)`, where `L` has one line `sig PRED@V <H_sig>` per referenced predicate, in the same form as propositions. The H_sig is the proposition signature digest (`grimoire.signature.v2`).
- **Instance identity**: `H("grimoire.query.instance.v3\n" || semantic || "\ncontext " CTX || "\nregistry " G || "\nevidence " E || "\ndomain " G_D || "\nprovenance " P)`, with G, E, G_D and P defined as for propositions.

The tags `grimoire.query.*.v3` are disjoint from every proposition tag, so a query digest can never equal a proposition digest even on identical text.

### 3.3 Required properties (verified by tests in section 9)

- Alpha-equivalence (binder name): semantic and instance identical; source different.
- Domain distinction: different `D` gives different semantic identity.
- Role reversal inside the body: different semantic identity.
- Context distinction: semantic identical, instance different.
- Registry generation binding: semantic identical when the referenced signatures are unchanged, instance different.
- Evidence and domain generation: instance different, semantic identical.

### 3.4 Not a new instruction

FIND already exists in the sixteen instructions. Closed query identity adds no executable instruction.

---

## 4. H01-D · Authority boundary

### 4.1 Problem

v02 accepted any `ADMIT` whose source text began with `owner:`. The `owner:<label>` string is a label. It is not authentication, and any caller that can write the text can produce it.

### 4.2 Decision

- **Trusted harness boundary.** Admission (`Store::admit`) requires a `TrustedHarness` value. The value is produced only by `TrustedHarness::acquire(label)`. This constructor is the documented trust root for the isolated K0 harness: the crate cannot authenticate its caller, and the capability is **not** a credential. Production authentication infrastructure is outside scope.
- **Ordinary operations take no capability.** `prepare_assertion`, `record_assertion`, `validate_closed`, `validate_find`, `ask` and `find` do not accept a `TrustedHarness`. They cannot produce admitted evidence. A `ASSERT` or `ASK` or `FIND` statement cannot admit, whatever its text.
- **Fixture harness.** The fixture runner acquires one `TrustedHarness` per run and uses it for `ADMIT` statements only. The fixture file is the harness input; it is the trusted boundary for the fixture population.
- **Provenance label.** `owner:<label>` remains valid syntax. It is recorded as a source label in the receipt digest. It is not an authority check. Receipts state explicitly that the label is not authentication.
- `assertion:<id>` sources keep their same-context and same-proposition checks.

### 4.3 Verification required

- An `ASSERT` whose text names an `owner:` source creates no admitted evidence.
- `ASK` and `FIND` cannot change the evidence store (the store is taken by shared reference).
- The `admit` interface cannot be called without a `TrustedHarness` (type-level invariant; the Rust signature requires it).

### 4.4 Limits of this boundary (stated)

- The boundary is a documented harness boundary. It does not prevent a Rust caller from calling `TrustedHarness::acquire`. A native consumer that acquires the capability is, by declaration, acting as the trusted harness.

---

## 5. H02 · Domain generation resolved

v02 section 9 said `G_D` is "the registry generation in which the domain was published". The implementation copies domains forward into each new snapshot, so a domain published at generation 3 is evaluated at generation 7 with the same members.

**Resolution.** `G_D` is the registry generation named by the query or expression (the snapshot in which the domain is evaluated). It equals the registry generation `G` of the same snapshot. Publication generation of the domain is recorded as provenance only and is not part of any identity. This is the behaviour of the implementation and of the addendum (I-12). Tests verify a carried-forward domain reports `G_D` equal to the query generation.

---

## 6. H02 · Identity scope

- **Instance identities are session-local.** An instance identity is meaningful within one harness session (one fixture run or one native process) that holds one registry and one store. Generation numbers and evidence sequences are session-local counters.
- Two independent machines that publish the same declarations can hold different snapshot contents under the same generation number. Equal generation numbers do not establish equal snapshot contents.
- **No global uniqueness is claimed.** No instance identity is claimed unique across machines or sessions. A portable identity would require a snapshot-content digest, which is not part of K0.

---

## 7. H03 · Harness inspection statement (not a K0 instruction)

- `STATE <ctx>` prints a deterministic digest of one context: registry latest generation, assertion count, assertion identifiers with canonical digests, admitted-record count, evidence generation, and receipt keys with digests. It is a fixture-harness inspection statement used to check rejection atomicity. It is not one of the sixteen instructions and performs no evaluation.
- Historical **evidence** snapshots are not queryable by number. Evidence generation is read at query time. Evidence filtering by snapshot sequence is covered by the store-level test `evidence_generation_snapshot_excludes_later_records`.

---

## 8. Changed behaviour and affected identity values

| Item | v02 value or behaviour | Hardening value or behaviour | Class |
|---|---|---|---|
| Empty string canonical form | rejected (`BAD_LITERAL`) | `(value str empty)` accepted | new accepted input |
| Invalid UTF-8 error code | `InvalidExpression:BAD_LITERAL` | `InvalidExpression:BAD_UTF8` | error code |
| ASK step count | counted on validated AST | counted on canonical form | step values change; statuses and identities do not |
| Proposition semantic identity | `grimoire.semantic.v2` | unchanged | no change for v02-admissible expressions |
| Proposition instance identity | `grimoire.instance.v2` | unchanged | no change for v02-admissible expressions |
| Proposition source identity | `grimoire.source.v2` | unchanged | no change |
| FIND source identity | `grimoire.source.v2` over the find text | `grimoire.query.source.v3` | changes for every FIND |
| FIND semantic and instance identities | not reported | `grimoire.query.semantic.v3`, `grimoire.query.instance.v3` | new fields |
| ADMIT authority | any `owner:` source accepted through the fixture | admission requires `TrustedHarness`; fixture harness only | behaviour of ordinary operations unchanged; native admission now explicit |
| Grammar version label | `grimoire.canonical.v2` | `grimoire.canonical.v3` | label only for v02-admissible text |

The v02 development differential receipt is retained as a historical record. Its step values and FIND source values are superseded. The hardening differential must show that every proposition semantic and instance identity, and every status, is unchanged for the v02 population. Step values are expected to change only where canonical execution removes duplicated operands or reorders operands.

---

## 9. Verification plan (H02 to H06)

- **Direct expected-result fixtures** (hand-derived, stored with their expected outcome before any run): fixture file `fixtures/h01-direct-v03.gr00` with `fixtures/h01-direct-v03.expect.json`.
- **Identity sensitivity** (H02): fixture file `fixtures/h02-identity-v03.gr00` with one expectation row per coordinate (section 10).
- **Multi-context bank** (H03): fixture file `fixtures/h03-contexts-v03.gr00` with independently stated expectations.
- **Resource boundaries** (H04): Rust tests at boundary-minus-one, boundary and boundary-plus-one for every declared limit, and a fixture file for the same limits.
- **Native consumer** (H05): example `examples/native_consumer.rs` exercising the sixteen instructions, with expected output stored in `receipts`.
- **Regression**: the v02 development population is re-run. Statuses and proposition identities must be equal, and step differences must be explained by section 2.
- **Python reference**: updated independently from this text, not from the Rust source.

---

## 10. H02 · Identity-sensitivity coordinates and expected classes

Each row varies one coordinate from a base case. "Preserved" means the value is equal. "Changed" means it differs. Coupled coordinates are listed separately.

| # | Coordinate varied | Source | Semantic | Instance |
|---|---|---|---|---|
| 1 | Source representation (whitespace only) | changed | preserved | preserved |
| 2 | Binder name | changed | preserved | preserved |
| 3 | Role input order | changed | preserved | preserved |
| 4 | Role assignment (which entity fills which role) | changed | changed | changed |
| 5 | Literal value (`u64 1` to `u64 2`) | changed | changed | changed |
| 6 | Predicate identity (`P@1` to `Q@1`, same role types) | changed | changed | changed |
| 7 | Predicate version (`P@1` to `P@2`, same signature) | changed | changed | changed |
| 8 | Predicate signature at a new version, referenced predicate | changed | changed | changed |
| 9 | Predicate signature of an unreferenced predicate | preserved | preserved | preserved |
| 10 | Context identity | preserved | preserved | changed |
| 11 | Registry generation (same signatures) | preserved | preserved | changed |
| 12 | Evidence generation | preserved | preserved | changed |
| 13 | Domain generation (see coupling C2) | preserved | preserved | changed |
| 14 | Provenance | preserved | preserved | changed |

Coupled coordinates, documented rather than claimed as independent experimental variation:

- **C1 Literal type and role type.** K0 has no coercion, so a literal's type is fixed by the role it fills. Varying literal type alone always produces `TypeMismatch`. The only valid variation changes the role or the predicate.
- **C2 Domain generation and registry generation.** `G_D = G` by construction (section 5). They cannot be varied independently. Row 13 is therefore varied together with row 11 and is verified only as an equality.
- **C3 Predicate version and predicate key.** The key `PRED@V` includes the version. Changing the version changes the key (row 7), so the semantic identity cannot isolate the version from the key.
- **C4 Evidence generation and admitted evidence.** The evidence generation counts admissions. It changes only with an admission, so row 12 is varied by admitting an unrelated atom.
- **C5 Source and canonical form.** Whitespace changes the source identity only (row 1), because the canonical form is independent of whitespace.

---

## 11. H04 · Resource limits: relationships and boundary plan

| Limit | Value | Boundary plan | Relationship |
|---|---|---|---|
| Canonical encoding bytes | 65,536 | 65,535, 65,536, 65,537 via padded string literals | reachable by 256-byte strings before the node limit |
| Domain cardinality | 4,096 | 4,095, 4,096, 4,097 | enforced at declaration |
| FIND result count | 4,096 | 4,096 (ok), and demonstration that 4,097 is unreachable | results are one per domain member, so the result limit equals the domain limit and cannot be reached independently. Documented as `RESULTS` unreachable under `DOMAIN` |
| AST node count | 4,096 | 4,095, 4,096, 4,097 nodes | reader counts atoms and lists |
| AST depth | 128 | 127, 128, 129 nested `not` | reachable by nested negation |
| Predicate arity (roles) | 32 | 31, 32, 33 roles | enforced at declaration and in `rel` |
| Binder depth | 32 | 31, 32, 33 nested binders | reachable before AST depth 128 for pure quantifier nesting: binder depth 32 is reached while the AST is only depth 33 |
| Identifier bytes | 64 | 63, 64, 65 | enforced |
| String literal bytes | 256 | 255, 256, 257 | enforced on decoded bytes |
| Default evaluation steps | 1,000,000 | budget 999,999, 1,000,000 (ok), 1,000,001 refused | budget above maximum is refused |

Rules:

- A breach produces `ResourceLimit:<LIMIT>`. Nothing is truncated.
- No boundary is met by changing a limit. Limits are not revised by this amendment.
- Partial mutation: every rejection leaves registry, ledger and admitted-evidence state unchanged. Verified with `STATE` snapshots (H03).
- Stack: depth is bounded before recursion, so no stack overflow is reachable within the declared depth.

---

## 12. H05 · Structural representation requirements

- **Predicate result type.** Fixed to a proposition status in K0. Represented by construction: `rel`, `type`, `equal` evaluate to a four-valued `Status`; no other result type can be produced. Not a runtime field.
- **Role cardinality.** Fixed to exactly one filler per declared role. Enforced by validation: `DUPLICATE_ROLE`, `UNDECLARED_ROLE`, `MISSING_ROLE`. Represented by the check, not by a stored cardinality field. This equivalence is claimed only because the checks enforce the invariant.
- **Registry identifiers.** Entities, concepts, predicates and domains are registry objects. Their identities are the declared identifiers.

---

## 13. Native consumer surface (H05)

The sixteen instructions are REF, VAR, VALUE, TYPE, REL, EQUAL, TRUE, FALSE, NOT, AND, OR, EXISTS, FOR_ALL, ASSERT, ASK and FIND. `ADMIT` is the guarded evidence operation and is **not** among the sixteen. It is reachable only through `TrustedHarness` (section 4).

---

## 14. Disposition

This amendment does not change the disposition. The disposition remains `GR00_SISA_K0_HOLD` until the readiness gate (phase H09) is met. Readiness requires the verifications in section 9 to pass against the locked candidate, and the original gates in the owner's qualification record to remain untouched.

---

## 15. Clarifications recorded during implementation (no expectation changed silently)

### A02-C1 · Row 9 of section 10 (unreferenced predicate)

Row 9 marks the instance identity as "preserved". That holds only within one registry generation.
Declaring a predicate requires publishing a new generation, and the instance identity includes the
registry generation (row 11). So an unreferenced predicate changes the instance identity through the
generation, and the semantic and source identities are preserved. The H02 tests check exactly this.
Row 9 is not otherwise altered.

### A02-C2 · Failed publication leaves the pending builder in place (residual, not a defect)

Contract section 9 (`PUBLISH`) says that on any failure nothing is installed and the pending builder is
unchanged. The implementation complies. Consequence: a rejected pending batch stays queued and later
publishes fail until the pending declarations are corrected. K0 has no operation that discards pending
declarations. This is recorded as a residual limit for the readiness gate (H09). It is not weakened.

### A02-C3 · Canonical execution can move a budget boundary (observed in the regression run)

Section 2.3 said canonical execution changes step counts. It did not say that a budget-limited result can
change completion. Because steps are counted on the canonical form, a query whose canonical form fits the
budget completes even when the v02 AST form did not. Observed on the v02 development population against
the committed v02 tree (`c4e86049`):

- `dev-005 q286` (`budget=12`): v02 `INCOMPLETE BUDGET_EXHAUSTED steps=12`; v03 `COMPLETE UNKNOWN steps=12`.
  The status is UNKNOWN, the same status the v02 engine gives this proposition when it has budget to finish.
  The result is not a new truth value. It is a budget boundary that the canonical cost now meets.
- `dev-013 f708` (FIND, `budget=20`, incomplete domain): the candidate `e3` is now classified (UNKNOWN)
  within the same budget, so `next` moves from `e3` to `e4`. Every class in the v02 output is preserved.

All other v02 population lines match: 1,021 COMPLETE ASK lines have equal status and identities, 205 FIND lines
keep their baseline classes as a prefix, and 74 of 75 INCOMPLETE ASK lines remain INCOMPLETE. These changes are
recorded here and in the regression receipt. The budget rule is unchanged: `Incomplete(BUDGET_EXHAUSTED)` never
carries a status, and budgets above 1,000,000 are still refused.
