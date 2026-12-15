# GR-00 contract reconciliation v01

Authorization: `OWNER_GO__GRIMOIRE__GR00__K0_CONTRACT_COMPLETION`.
Written before any v02 semantic change, as the owner directed.
Companion artifacts: `GR00-K0-COMPLETENESS-MATRIX-V01.json` (291 rows, v01 baseline) and `contracts/GR00-K0-CONTRACT-V02.md` (v02 normative decisions).

## 1. Scope

This document reconciles the v01 development checkpoint (commit `fe81798d`, receipts `b2961479`) against the owner's K0 requirements. It states what v01 does, what it fails to do, and which v02 decisions close each gap. It does not claim qualification. Disposition remains `GR00_SISA_K0_HOLD`.

## 2. Status vocabulary (matrix)

- IMPLEMENTED: the v01 code meets the requirement and a test exercises it.
- PARTIAL: some of the requirement is met; the rest is missing or untested.
- DEFERRED: explicitly out of K0 scope (for example K1/K2 features), recorded so it is not silently dropped.
- NONCONFORMING: the v01 behaviour contradicts the requirement.
- UNVERIFIED: no v01 evidence either way.

Baseline counts (matrix `summary_v01_baseline`): IMPLEMENTED 68, PARTIAL 52, DEFERRED 14, NONCONFORMING 133, UNVERIFIED 24. Total 291.

## 3. Findings by group

The matrix holds the row-level detail. The groups below are the substantive gaps.

### 3.1 Equality semantics (NONCONFORMING)
v01 `EQUAL` on distinct unregistered names returns UNKNOWN. The owner requires exact typed equality, with REFUTED for distinct registered identities. Closed by v02 R-05 and R-07.

### 3.2 Type system (NONCONFORMING, large)
v01 has no types. Entities, values and concepts are untyped strings. Closed by v02 section 1 (K0 types) and section 3 (type rules).

### 3.3 Predicate signatures and roles (NONCONFORMING)
v01 `Signature {name, arity}` with positional bindings. No role labels, no role types, no cardinality, no result type. Closed by v02 R-03 and R-06 (role-labelled, typed, cardinality ONE, duplicate/undeclared/missing role errors).

### 3.4 Scope and static validation (NONCONFORMING)
v01 checks variables lazily during evaluation. Branches that are never evaluated and empty-domain quantifiers can hide unbound variables. Closed by v02 R-09 and section 4: one static pass, ScopeViolation regardless of reachability.

### 3.5 Canonicalization and identities (NONCONFORMING, partial)
v01 has a single formula digest over a surface-level canonical form. No flattening, no commutative sorting, no deduplication, no alpha normalization, no role ordering. One identity exists; three are required. Closed by v02 R-12, R-13, R-14 and section 7.

### 3.6 Generations and snapshots (NONCONFORMING)
v01 has no immutable registry snapshots, no context snapshot, no GenerationMismatch outcome. Closed by v02 R-15, R-16, R-19 and section 9.

### 3.7 Assertions versus evidence (NONCONFORMING, D09 pattern)
v01 `ASSERT` admits evidence directly. The owner requires assertion records separate from admitted evidence. Closed by v02 R-17 and R-18.

### 3.8 Admission idempotence (NONCONFORMING)
v01 has no receipt identity and no replay detection. Closed by v02 R-18 (ACCEPTED, REPLAYED, RECEIPT_CONFLICT; all checks before mutation).

### 3.9 Budgets and outcomes (NONCONFORMING, large)
v01 has no step budget, no Incomplete outcome for budget exhaustion, and no explicit outcome taxonomy. Errors and incomplete runs are not separated from semantic UNKNOWN. Closed by v02 R-20, R-21, R-24 and section 14.

### 3.10 Resource limits (NONCONFORMING)
v01 parser is recursive with no depth limit. No size, arity, literal, or cardinality limits. Closed by v02 R-25 and section 10: declared limits, `ResourceLimit` outcome, depth-bounded parser.

### 3.11 FIND (NONCONFORMING or UNVERIFIED)
v01 has no FIND. Closed by v02 R-22 and section 15.

### 3.12 Instruction coverage (PARTIAL)
v01 has ten operations; the owner's K0 set is sixteen (adds TYPE, VALUE, FIND, plus full ASSERT/ASK semantics). Closed by v02 section 16. Reserved forms (event, believes, add, and others) map to UnsupportedInstruction (R-23).

### 3.13 Four-valued algebra (IMPLEMENTED, retained)
Belnap-style `(pos, neg)` algebra, NOT/AND/OR laws, and the complete-domain fold identities are implemented and exhaustively tested in v01. These carry forward unchanged in v02 (contract section 12 and 13). The incomplete-domain policy is also retained.

### 3.14 Format and error handling (PARTIAL)
v01 treats format errors as fatal (exit 2, no stdout). The owner's K0 contract treats operation errors as recorded outcomes. v02 keeps both classes: format errors stop the run; operation errors print `OP_ERROR <Outcome> <code>`.

### 3.15 Population (UNVERIFIED for v02)
The v01 seed population uses untyped, unregistered names and v01 surface syntax. It cannot be re-run under v02 without changing its meaning. It is kept as historical regression evidence and not re-executed as v02 qualification. New v02 fixtures are required.

## 4. Decisions recorded before v02 code

The full decision list (R-01 to R-26) is in `contracts/GR00-K0-CONTRACT-V02.md`, with the normative text in sections 1 to 17. Each v01 non-conformance above maps to at least one v02 decision.

## 5. Not closed by this reconciliation

- No v02 code exists yet at the time of this document.
- Defect-injection variants D01 to D12 are not yet implemented.
- Terminal generator, terminal population, A4 and A5 are not started. Gate prerequisites are unmet, so the terminal stays HOLD.
- No qualification is claimed. No registration as qualified will be made until every original gate passes.

## 6. Preservation

Failed v01 attempts, the v01 population, and the v01 receipts are kept. v02 results go to new attempt identities. No failed attempt is overwritten.
