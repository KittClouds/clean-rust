# GR-00 · SISA-K0 normative contract (v02)

Authorization: `OWNER_GO__GRIMOIRE__GR00__K0_CONTRACT_COMPLETION`. Parent: `OWNER_GO__GRIMOIRE__GR00__SISA_K0`.
Status: normative for the v02 development implementation. Decisions below were recorded before v02 code was written.
The v01 contracts are kept as historical provenance. Where this document differs, this document governs v02.

## 1. Types

Structural types (closed set in K0):

    Entity | Bool | I64 | U64 | Str

- `Entity`: a registered entity identifier.
- `Bool`, `I64` (signed 64-bit), `U64` (unsigned 64-bit), `Str` (UTF-8 bytes).
- Concepts are registry objects, not types. A concept is used only as the second argument of `TYPE`.
- Reserved, not in K0: Event, Time, Action, Effect, Relation, Proposition-as-term, Variable<T>, Domain<T>, Context, Query<T>, Act, Evidence.

No implicit coercion exists between types. Every mismatch is `TypeMismatch`.

## 2. Terms and literals

- Variable: a binder reference. Type = the member type of the binder's domain.
- `REF(e)`: entity term, type Entity. `e` must be an entity published in the expression's registry generation.
- `VALUE(l)`: literal term. `l` is one of `Bool`, `I64`, `U64`, `Str`. Literal range and size limits apply (section 10).
- Equality of literals is exact: same kind and same value. Different kinds are never equal and are never coerced.

## 3. Propositions

| Form | Meaning | Type rule |
|---|---|---|
| `TRUE`, `FALSE` | constants | - |
| `REL(P@v, {r_i: t_i})` | generalized atom over predicate `P`, version `v` | every role of the signature is bound exactly once, each filler has the role's type |
| `TYPE(t, C)` | category membership of entity term `t` in concept `C` | `t` has type Entity; `C` is a published concept |
| `EQUAL(t1, t2)` | exact typed equality | `t1` and `t2` have the same type |
| `NOT(p)` | negation | - |
| `AND(p1..pn)`, `OR(p1..pn)` | n-ary connectives, `n >= 2` | - |
| `EXISTS(x:D, p)`, `FOR_ALL(x:D, p)` | finite quantification over published domain `D` | binder type = member type of `D` |

Predicate signatures: `PredicateSignature {predicate_id, version, role_definitions, result_type}`. Each `RoleDefinition {role_id, type, cardinality=ONE}`. `result_type` is `Proposition` for every predicate. Role ids are identifiers. Role definitions are stored sorted by role id. A duplicate role id in one signature is a definition error (`DUPLICATE_ROLE` at publication).

## 4. Static validation (the validation boundary)

`validate(expression, registry_generation, context)` is the only way to obtain a closed proposition. It rejects, before any evaluation:

1. Syntax and identifier errors.
2. Reserved or unsupported instruction names (section 8).
3. Unknown entity, concept, predicate, predicate version, domain (in the context).
4. Unbound variable at any position, including inside an empty-domain quantifier, a branch that would never be evaluated, and nested quantifiers. Variables are bound lexically; an occurrence outside its binder's scope is a free variable. Free variables are `ScopeViolation`.
5. Type errors at any position, including inside branches that would never be evaluated.
6. Role errors: `DUPLICATE_ROLE`, `UNDECLARED_ROLE`, `MISSING_ROLE`, checked left to right.
7. Connective arity below two (`InvalidExpression:ARITY`).
8. Declared resource limits (section 10).

Validation order: parse, then reserved names, then a single left-to-right pass over the tree, then the resource checks that depend on the whole tree (node count).

Only a validated, closed proposition (`ClosedProposition`) may be passed to evaluation, canonicalization, assertion preparation or admission. The type is constructed only by validation.

Evaluation reachability does not affect validity. Expression validity is decided statically.

## 5. Canonicalization

Applied to a `ClosedProposition`. Transformations, in this order:

1. Binders become de Bruijn indices (index 0 = innermost binder). Binder names are discarded.
2. Bottom-up, for each `AND` / `OR`: normalize the children; flatten same-operator children (associativity); encode each operand; sort the operands by their encoded bytes (commutativity); remove duplicate operands (idempotence); if exactly one operand remains, replace the connective with that operand.
3. `REL` bindings are sorted by role id (role ordering is independent of input order).
4. Literal and identifier encodings are fixed (section 6).

Not applied: negation removal, double-negation elimination, De Morgan, quantifier reordering, operand reordering of `EQUAL`, `NOT`, `TYPE`, `REL` (other than role ordering), merging of unrelated predicates, context canonicalization. These are forbidden or undeclared. Logical equivalence of non-canonical pairs is checked by evaluation agreement only, never by identical canonical identity.

## 6. Canonical encoding (version `grimoire.canonical.v2`)

Text, ASCII, single spaces, no line breaks. Grammar:

```
P := true | false
   | (not P)
   | (and P P+)  | (or P P+)           -- at least two operands, flattened, sorted, deduplicated
   | (exists D P) | (forall D P)        -- D = domain identifier
   | (rel PRED@V (ROLE T)*)             -- roles sorted by ROLE bytes; PRED and ROLE identifiers
   | (type T CONCEPT)
   | (equal T T)
T := (var I) | (ref ENTITY) | (value bool true|false)
   | (value i64 N) | (value u64 N) | (value str HEX)
```

- `I` is the de Bruijn index in decimal.
- `N` is decimal with a leading `-` only for negative `i64`. No leading zeros except `0`.
- `HEX` is lowercase hexadecimal of the UTF-8 bytes. It is non-empty.
- Operand sort order is lexicographic byte order of the encoded operand.

Canonical size limit: section 10.

## 7. Identities

All digests are SHA-256, lowercase hex, over the UTF-8 bytes of the stated input.

- `SourceIdentity` = H(`grimoire.source.v2\n` || S), where S is the expression text exactly as it appears in the fixture line after the operation prefix, with leading and trailing ASCII whitespace removed.
- `SemanticIdentity` = H(`grimoire.semantic.v2\n` || C || `\n` || L), where C is the canonical encoding and L is one line per referenced predicate version in ascending order of `PRED@V`: `sig PRED@V <H_sig>`, where `H_sig` = H(`grimoire.signature.v2\n` || canonical signature), and canonical signature = `(predicate PRED V (role R T)*)` with roles sorted and `T` in {entity, bool, i64, u64, str}.
- `InstanceIdentity` = H(`grimoire.instance.v2\n` || SemanticIdentity || `\n` || `context ` CTX || `\n` || `registry ` G || `\n` || `evidence ` E || `\n` || `domain ` G_D || `\n` || `provenance ` P), where CTX is the context identifier, G the registry generation, E the context's evidence generation, G_D the domain generation (equal to G in K0, see section 9), P the provenance label `fixture:<fixture-id>:line:<n>`.

Identity classes do not substitute for each other. `InstanceIdentity` is never the semantic digest. A matching `SemanticIdentity` does not establish logical equivalence. Canonical equality is an identity claim under this normalizer only.

## 8. Reserved instructions

Surface heads reserved for later kernels (K1, K2) and for K0 candidates not admitted: `event at during before after believes knows knows_answer reports possible necessary hypothesize add remove replace sequence let if request implies count causes permitted resolve property`. Any such head is rejected with `UnsupportedInstruction:<head>` at validation. Unknown non-reserved heads are `InvalidExpression:SYNTAX`.

## 9. Registry generations, domains and contexts

- Entities, concepts, predicate versions, and domains are declared in a pending builder. Declarations never affect evaluation.
- `PUBLISH` atomically creates registry generation `G+1` by copying the previous immutable snapshot and adding the pending declarations. Validation of the new snapshot happens before it is installed. On any failure, nothing is installed and the pending builder is unchanged.
- Published generations are immutable and remain accessible by number (historical access). Generation 0 is the empty snapshot.
- Redeclaration: identical redeclaration is accepted as a no-op. A different definition under the same key is `RegistryRejected:CONFLICTING_DEFINITION`. A predicate version is never reinterpreted.
- An expression, query or admission names the generation it is validated against. If that generation is unpublished, the outcome is `GenerationMismatch`. Historical generations are valid evaluation targets.
- Domains are declared per context: `DomainSnapshot {domain_id, context_id, member_type, members, completeness, generation}`. Members are sorted and distinct; they must be entities of the new generation (for Entity domains) or literals (for value domains). Completeness is explicit: `complete` or `incomplete`.
- Domain generation `G_D` equals the registry generation in which the domain was published. This is a K0 decision: domains are published with registry generations and are not versioned separately.

Contexts are isolated namespaces. A context snapshot is `ContextSnapshot {context_id, registry_generation, evidence_generation, domain_generation}`, taken at the start of each query. The evidence generation is the number of records admitted into that context so far. Evaluation reads only records with sequence at most the snapshot's evidence generation.

## 10. Resource limits (declared, K0)

| Limit | Value |
|---|---|
| Maximum AST nodes per expression | 4096 |
| Maximum AST depth | 128 |
| Maximum predicate arity (roles) | 32 |
| Maximum identifier size (bytes) | 64 |
| Maximum literal size (`Str` bytes) | 256 |
| Maximum domain cardinality | 4096 |
| Maximum binder depth | 32 |
| Maximum evaluation steps (default budget) | 1,000,000 |
| Maximum query result count | 4096 |
| Maximum canonical encoding size (bytes) | 65536 |

Breach produces `ResourceLimit:<LIMIT>`. Nothing is truncated. The parser checks depth on entry to each list, so recursion never exceeds the declared depth.

## 11. Assertions and admitted evidence

- `ASSERT(p)` validates `p` as a closed proposition, computes its identities, and records an `AssertionRecord {assertion_id, context, proposition, provenance, registry_generation, ledger_sequence}` in the assertion ledger. It does not admit evidence. This is `prepare_assertion` followed by recording.
- Composite assertions are representable. They admit nothing: admission takes only ground atoms (section 11.1).
- Evidence admission is a separate guarded operation: `ADMIT`.

### 11.1 Guarded admission

`ADMIT(context, receipt_id, polarity, ground_atom, source)`.

- `ground_atom` must be a closed `REL` or `TYPE` proposition (`NOT_GROUND_ATOMIC` otherwise).
- `source` is `owner:<label>` (an explicit owner or test-harness source) or `assertion:<id>`. An assertion source must exist in the same context, must have the same registry generation as the atom, and must have the same canonical proposition as the atom (`SOURCE_MISMATCH` otherwise).
- Replay key: (context, receipt_id). The content digest is H(`grimoire.receipt.v2\n` || context || `\n` || receipt_id || `\n` || polarity || `\n` || canonical atom || `\n` || source || `\n` || registry generation).
  - Same key, same content digest: `REPLAYED`. No state changes.
  - Same key, different content digest: `AdmissionRejected:RECEIPT_CONFLICT`.
  - New key: `ACCEPTED`. Appends one admitted record (context-local evidence sequence) and advances the context's evidence generation by one.
- All checks run before any mutation. A rejected admission mutates nothing.

Admitted evidence contributes to the atom's status in its context only. Positive and negative records coexist. The status of an atom is `(exists positive record with sequence <= snapshot, exists negative record with sequence <= snapshot)` mapped through section 12.

## 12. Four-valued semantics

Status `(e+, e-)`: UNKNOWN (0,0), SUPPORTED (1,0), REFUTED (0,1), BOTH (1,1).

- `V(NOT p) = (p-, p+)`
- `V(AND(p,q)) = (p+ and q+, p- or q-)`; n-ary: fold, which is associative and commutative.
- `V(OR(p,q)) = (p+ or q+, p- and q-)`
- `TRUE` = (1,0), `FALSE` = (0,1).
- `REL` and `TYPE`: the admitted-evidence status of the ground key in the snapshot context. No record gives UNKNOWN.
- `EQUAL` (exact typed equality, never UNKNOWN): both entities: same identifier gives SUPPORTED, different identifiers give REFUTED (registered identities are distinct objects). Both literals of one kind: equal gives SUPPORTED, unequal gives REFUTED. This decides identity of references and values, not real-world co-reference.

No classical inference: `P AND NOT(P)` establishes no unrelated proposition.

Connectives evaluate every operand. Nothing short-circuits, so the result does not depend on operand order.

## 13. Quantification over finite domains

Complete domain `D` with members `m_i`:

- `EXISTS`: fold OR over `V(p[x:=m_i])`, starting from REFUTED. Empty gives REFUTED.
- `FOR_ALL`: fold AND over `V(p[x:=m_i])`, starting from SUPPORTED. Empty gives SUPPORTED.

Incomplete domain:

- `EXISTS`: positive support is the OR of positive supports of members. Negative support is never established (result neg = false). Empty gives UNKNOWN.
- `FOR_ALL`: negative support is the OR of negative supports of members. Positive support is never established (result pos = false). Empty gives UNKNOWN.

Domain incompleteness and budget exhaustion are distinct (section 14).

## 14. Evaluation budgets and outcomes

Budget: deterministic step counter. One step per expression-node visit and one step per quantifier member iteration and per FIND candidate. The default budget is 1,000,000. A query may declare a smaller budget, never larger than the maximum.

Outcome taxonomy:

```
Complete
Incomplete(BUDGET_EXHAUSTED)
InvalidExpression(<code>)
TypeMismatch(<code>)
ScopeViolation(UNBOUND_VARIABLE)
GenerationMismatch
UnsupportedInstruction(<head>)
ResourceLimit(<LIMIT>)
```

Additional outcomes for registry and admission operations: `RegistryRejected(<code>)`, `AdmissionRejected(<code>)`.

`Incomplete` never carries a semantic status. It reports the number of steps consumed and the execution cause. A semantic `UNKNOWN` means a completed computation found neither positive nor negative support. Errors and incomplete executions are never reported as UNKNOWN.

Partial quantification under budget exhaustion yields `Incomplete`, while the domain's completeness remains reported as Complete or Incomplete.

## 15. Queries

- `ASK(p, context, generation, budget)` returns `EvaluationResult {outcome, status (absent when incomplete), context snapshot, source, semantic and instance identities, steps}`.
- `FIND(x:D, p, context, generation, budget)` evaluates `p` with `x` bound to each member of `D` in sorted order. Each candidate receives a status. The result groups candidates into the four classes SUPPORTED, REFUTED, UNKNOWN, BOTH. It reports execution completeness and domain completeness. The default positive view is the SUPPORTED class. An incomplete FIND is `Incomplete` and lists the candidates it classified, with the first unclassified member. Contradictory candidates (BOTH) are retained.
- Queries are read-only: they do not change the registry, the assertion ledger, the evidence store, or any receipt.

## 16. Instruction coverage (the sixteen K0 instructions)

REF, VAR, VALUE, TYPE, REL, EQUAL, TRUE, FALSE, NOT, AND, OR, EXISTS, FOR_ALL, ASSERT, ASK, FIND. Implemented as in sections 2 to 15. No other executable instruction is authorized.

## 17. Surface notation (fixture notation, not a parser for natural language)

Fixture statements (ASCII, one per line):

```
FIXTURE <id>
ENTITY <id>
CONCEPT <id>
PREDICATE <id> <version> <role>:<type> ...         type in entity|bool|i64|u64|str
DOMAIN <ctx> <id> <type> complete|incomplete <member>*
    member: entity identifier | bool:true | bool:false | i64:<N> | u64:<N> | str:<HEX>
PUBLISH
ASSERT <ctx> <proposition>
ADMIT <ctx> <receipt-id> positive|negative <ground-proposition> owner:<label>|assertion:<id>
ASK <query-id> <ctx> @<generation> [budget=<N>] <proposition>
FIND <query-id> <ctx> @<generation> [budget=<N>] (find $x <domain> <proposition>)
```

Propositions and terms use the grammar in section 3 and section 2:

```
true | false
(rel PRED@V (ROLE TERM)*)   (type TERM CONCEPT)   (equal TERM TERM)
(not P)  (and P P+)  (or P P+)  (exists $x DOMAIN P)  (forall $x DOMAIN P)
TERM := $x | (ref ENTITY) | (value bool true|false) | (value i64 N) | (value u64 N) | (value str HEX)
```

Operation outputs, one line each, tab-separated. Successful declarations print nothing. Errors print `OP_ERROR <Outcome> <code>`. Format errors (unknown statement, malformed statement) stop the run with exit code 2 and no stdout.

## 18. Historical v01 decisions superseded by v02

- Bindings were positional; now role-labelled and typed.
- `EQUAL` on unregistered distinct names gave UNKNOWN; now exact typed equality (REFUTED on distinct registered identities).
- Variables were checked lazily; now statically (section 4).
- `ASSERT` admitted evidence directly; now records an assertion only.
- Only one formula digest existed; now three identities (section 7).
- The v01 population and receipts are historical. They are not re-interpreted under v02.
