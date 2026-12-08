# GR-00 final readiness contract amendment 03 (H10-A)

Authorization: `OWNER_GO__GRIMOIRE__GR00__FINAL_READINESS_CLOSURE`
Parent: `OWNER_GO__GRIMOIRE__GR00__PRETERMINAL_HARDENING`
Campaign: `grimoire-gr00-sisa-kernel-v01`
Baseline: `GR00-TERMINAL-READINESS-V03.md` (H09, `GR00_SISA_K0_HOLD`)
Recorded: 2026-12-07, before the implementation changes that it governs.

## 0. Precedence

Where documents conflict, the following order governs (highest first):

1. This amendment (03), for the decisions it names.
2. `GR00-PRETERMINAL-HARDENING-CONTRACT.md` (amendment 02 and its section 15 clarifications).
3. `contracts/GR00-K0-CONTRACT-V02-ADDENDUM-01.md`.
4. `contracts/GR00-K0-CONTRACT-V02.md`.

Consequence recorded explicitly: addendum I-02 ("empty `str` literals are not representable") is superseded by
amendment 02 section 1 (`(value str empty)` is the representation of the empty string). The v02 contract text
"HEX is non-empty" is superseded by the same amendment. No other addendum item is changed by this amendment.

## 1. A03-C1 · Predicate result type

**Decision.** Every admitted K0 predicate application constructs a proposition. A runtime `result_type` field is
not required, because the result type cannot vary. The distinction is preserved:

```
Apply(Signature, Bindings)  ->  Proposition
Evaluate(Proposition, Context)  ->  EvidenceStatus
```

The fixed result type is `Proposition`, not `EvidenceStatus`. A type-level or construction-level invariant is
accepted as equivalent to a redundant stored field. The contract text in v02 section 3 that lists `result_type`
in `PredicateSignature` is reconciled by this decision: the field is an invariant of the construction, not data.

**Verification required.**
- The `Signature` type has no result-type field, and the canonical signature encoding (contract section 7) is
  unchanged. Verified by `tests/hardening_a03.rs::signature_has_no_result_field_and_canonical_form_is_unchanged`.
- Every `REL` construction yields a `Prop` value (type-level; verified by compilation of the validator).
- OG-05.2 is reconciled as CLOSED by this decision, with the verification above.

## 2. A03-C2 · Reserved computational types

**Decision.** `Event`, `Time`, `Action` and `Effect` remain reserved outside executable K0. No implementation,
placeholder struct, executable behaviour or unused enum variant is required. Explicit unsupported-operation
rejection satisfies the K0 extension boundary.

**Classification.** OG-06.2 is reconciled as an owner-authorized deferred extension (`OWNER_AUTHORIZED_OUT_OF_SCOPE`),
not as a mandatory terminal blocker. No K1 or K2 implementation is authorized.

**Verification required.** A declaration that names a reserved computational type is rejected, not silently
accepted: `tests/hardening_a03.rs::reserved_computational_types_are_rejected_at_declaration`.

## 3. A03-C3 · Pending declaration discard

**Decision.** A narrow registry-administration operation is authorized:

```
Registry::discard_pending()
```

It discards the entire unpublished declaration batch. It must not:
- modify any published registry generation;
- advance the generation counter;
- modify assertions;
- modify admitted evidence;
- alter historical snapshots;
- admit evidence or execute a semantic effect.

Repeated discard on an empty builder is idempotent. The existing atomic failed-publication behaviour is preserved
(contract section 9: a failed publication leaves the pending builder unchanged).

The operation is explicit administrative recovery. It is not a SISA instruction and does not expand the
sixteen-instruction inventory. It is not part of the fixture statement grammar (see section 6).

**Verification required:** the ten-step conformance sequence in H10-B, executed in `tests/hardening_a03.rs` and
recorded in `receipts/GR00-PENDING-DISCARD-CONFORMANCE.json`.

## 4. A03-C4 · Identity wording

**Decision.** Domain-separated hash tags (`grimoire.source.v2`, `grimoire.semantic.v2`, `grimoire.instance.v2`,
`grimoire.signature.v2`, `grimoire.receipt.v2`, and the `grimoire.query.*.v3` tags) establish **distinct input
namespaces**. They do not establish a mathematical impossibility of cryptographic collisions. SHA-256 collision
resistance is assumed, not proven here.

The session-local `InstanceIdentity` contract (amendment 02, section 6; contract section 7) is preserved. K0 does
not introduce portable global identities. Identities are comparable only within one implementation and one
registry lineage.

**Verification:** documentary. Reconciled by this section; no behaviour change.

## 5. A03-C5 · Nested binder semantics

**Decision.** De Bruijn index zero denotes the innermost binder at the point of reference. A `FIND` binder
referenced inside a nested quantifier therefore has a higher index (index 1 inside one nested quantifier, and so
on). Correct existing binder behaviour is not altered to accommodate imprecise documentation wording. The
implementation already computes the index as the distance from the innermost binder (`validate.rs`, `term`).

**Verification required.** Direct expected-result fixtures for nested `FIND` and quantifier combinations, with
expectations derived by hand before the runs, in `fixtures/h10-binders-v04.gr00`. Their expected outcomes are
written in the fixture comments. They are not regenerated from any implementation output.

## 6. Fixture notation

No fixture statement is added for `discard_pending`. The owner decision permits fixture notation as a
harness-administration statement, and none is needed to verify it: the Rust conformance tests exercise the
operation directly. Consequence: the three-way differential does not exercise discard. This limitation is recorded,
not hidden, in the reconciliation record.

## 7. Clean-room reference: scope of the independence claim

A clean-room reference is independent only if the information-access boundary of the implementer supports the claim
(owner directive, H10-C). This amendment does not establish that boundary. Its status is determined in
`GR00-CLEANROOM-REFERENCE-EXPOSURE-RECEIPT.json`.

## 8. Items not changed by this amendment

K1, K2, natural-language transduction, acquisition, neural components, production integration, and any change to
the sixteen-instruction inventory remain unauthorized. The terminal floors (10,000 valid, 2,000 invalid,
2,000 metamorphic pairs) are unchanged.
