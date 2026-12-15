# GR-00 SISA-K0 · native consumer guide (hardening amendment 02, section 13)

Status: development guide for the K0 crate `grimoire-k0` at the hardening checkpoint.
Disposition: `GR00_SISA_K0_HOLD`. This guide describes the implemented K0 surface. It does not claim terminal qualification.

Runnable example: `workspace/crates/grimoire-k0/examples/native_consumer.rs`
(`cargo run --offline -p grimoire-k0 --example native_consumer`). It asserts every result below.

## 1. The surface

| Step | API | Notes |
|---|---|---|
| Declare | `Registry::declare_entity`, `declare_concept`, `declare_predicate`, `declare_domain` | Pending until published. Identical redeclaration is a no-op; a different definition is `CONFLICTING_DEFINITION`. |
| Publish | `Registry::publish` | Creates generation `G+1` atomically. On failure nothing is installed and the pending builder is unchanged (contract section 9). |
| Discard | `Registry::discard_pending`, `Registry::has_pending` | Administrative recovery (amendment 03, A03-C3). Discards the entire unpublished batch. Never changes a published generation, the generation counter, assertions, admitted evidence or historical snapshots. Idempotent on an empty builder. Not a SISA instruction. |
| Assert | `Store::prepare_assertion`, then `Store::record_assertion` | Records an assertion. Admits no evidence. |
| Admit | `Store::admit(&TrustedHarness, &Registry, &AdmitRequest)` | Guarded evidence. Requires a `TrustedHarness`, obtained only through `TrustedHarness::acquire(label)`. See section 3. |
| Ask | `eval::ask(&Registry, &Store, ctx, generation, budget, src, provenance)` | One closed proposition. Returns `AskReport { completion, steps, snapshot, identities }`. |
| Find | `eval::find(&Registry, &Store, ctx, generation, budget, src, provenance)` | One closed query `(find $x DOMAIN BODY)`. Returns `FindReport`. |

The sixteen instructions are `REF`, `VAR`, `VALUE`, `TYPE`, `REL`, `EQUAL`, `TRUE`, `FALSE`, `NOT`, `AND`, `OR`,
`EXISTS`, `FOR_ALL`, `ASSERT`, `ASK` and `FIND`. `ADMIT` is the guarded evidence operation and is not one of the sixteen.

## 2. Statuses

Results are four-valued: `UNKNOWN` (neither), `SUPPORTED` (positive only), `REFUTED` (negative only), `BOTH` (contradictory evidence).

- `Completion::Complete(status)`: a semantic result.
- `Completion::Incomplete(Cause::BudgetExhausted)`: the step budget was exhausted. It never carries a status.
- `FindReport::bucket(status)` lists candidates with that status, in member order.
- `FindReport::supported()` is the explicit SUPPORTED-only convenience view. It excludes `BOTH`, `REFUTED` and `UNKNOWN`.

## 3. Admission authority

`Store::admit` requires a `TrustedHarness`. The value is a type-level boundary for the K0 harness, not a credential
and not authentication: the crate cannot authenticate its caller. Ordinary `prepare_assertion`, `record_assertion`,
`ask` and `find` never take the capability, so they cannot create evidence. The `owner:<label>` source text is a label
recorded in receipts; it is not an authority check.

## 4. Canonical execution and budgets

- `ask` and `find` evaluate the **normalized** form of the expression. Duplicated and reordered operands of `AND`
  and `OR` therefore have equal step counts and equal statuses.
- Negation, De Morgan and quantifier reordering are not normalized. Two expressions with equal status may cost different steps.
- Budgets default to `1,000,000` steps. A budget above that is `ResourceLimit(STEPS)`.
- Static validation and canonicalization are not evaluation steps and are not counted.

## 5. Identities

Every `ask` returns `source`, `semantic` and `instance` identities (propositions use the `grimoire.*.v2` tags).
A `find` returns the same three classes with the `grimoire.query.*.v3` tags.

- `source`: the trimmed text as written. Whitespace changes it.
- `semantic`: the canonical form and referenced predicate signatures. Alpha-equivalent binder names and role order do not change it.
- `instance`: semantic identity plus context, registry generation, evidence generation, domain generation and provenance.

Identities are meaningful within one harness session. No global uniqueness is claimed (amendment 02, section 6).

## 6. Errors

Errors are `Class(CODE)`, for example `InvalidExpression(UNKNOWN_ENTITY)`, `ResourceLimit(CANONICAL)`,
`RegistryRejected(CONFLICTING_DEFINITION)`, `AdmissionRejected(SOURCE_MISMATCH)`. A rejected operation leaves the
registry, assertions, evidence and receipts unchanged.

## 7. Limits (declared, not raised)

| Limit | Value |
|---|---|
| AST nodes (atoms and lists) | 4096 |
| List depth | 128 |
| Predicate arity | 32 |
| Identifier bytes | 64 |
| String literal decoded bytes | 256 (empty string allowed) |
| Binder depth (including a FIND variable) | 32 |
| Domain members | 4096 |
| FIND results | 4096 (unreachable above the domain limit) |
| Canonical bytes | 65536 |
| Evaluation steps | 1,000,000 |

Boundary tests for each limit are in `workspace/crates/grimoire-k0/tests/limits_a02.rs`.

## 8. What the crate does not do

- No natural-language transduction, learning, production integration or cross-project runtime dependency.
- No predicate result types other than four-valued propositions. Reserved extension types are rejected as unsupported.
- Discard of a pending batch is administrative only. It is not a sixteenth instruction and it has no fixture statement; it is verified directly by `tests/hardening_a03.rs` (amendment 03, A03-C3).
- No benchmark results. Benchmarks follow correctness qualification.

## 9. Recovery sequence after a failed publish (amendment 03)

```rust
// Publication fails atomically: generation and pending batch are unchanged.
assert!(reg.publish().is_err());
assert!(reg.has_pending());
// Administrative recovery: discard the whole unpublished batch. Published state is untouched.
reg.discard_pending();
reg.discard_pending(); // idempotent
// A new valid batch publishes as the next generation.
reg.declare_entity("carol").unwrap();
let generation = reg.publish().unwrap();
```

Verified by `tests/hardening_a03.rs::pending_discard_conformance_sequence` (ten steps, amendment 03 section 3).
