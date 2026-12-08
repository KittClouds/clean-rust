# GR-00 SISA-K0 terminal readiness record, V04 (H10-F)

Date: 2026-12-07
Campaign: grimoire-gr00-sisa-kernel-v01
Authorization: OWNER_GO__GRIMOIRE__GR00__FINAL_READINESS_CLOSURE (parent OWNER_GO__GRIMOIRE__GR00__PRETERMINAL_HARDENING)
Baseline: GR00-TERMINAL-READINESS-V03.md (H09, GR00_SISA_K0_HOLD)
Governing amendment: GR00-FINAL-READINESS-CONTRACT-AMENDMENT-03.md

## Verdict

**GR00_SISA_K0_HOLD. A4 (terminal population) is not authorized.**

Three of the four H09 material blockers are closed with verification. The fourth, independent reference
evidence, is open. The clean-room reference was not obtained under an adequate information-access boundary,
and the one runner it produced cannot evaluate either development population. The owner directive says: if an
adequately isolated implementation cannot be obtained, preserve HOLD and report the limitation. That is the
outcome here.

## Blocker classification (H09 material blockers)

| # | Blocker | Status | Governing decision | Verification evidence |
|---|---|---|---|---|
| 1 | Independent reference evidence (clean-room reference) | **OPEN** | Directive H10-C; the isolation requirement | The implementer ran with repository context in its session and no filesystem-enforced boundary. Its runner was smoke-tested only and cannot evaluate either population. See `receipts/GR00-CLEANROOM-REFERENCE-EXPOSURE-RECEIPT.json`. |
| 2 | Multi-context population (no random multi-context population) | **CLOSED** (development evidence) | A03 section 0 and directive H10-D | `scripts/gen_multictx_v04.py`; 128 worlds, 4 contexts, 32 atoms each; stratified status plans; `receipts/GR00-MULTICONTEXT-COVERAGE-RECEIPT-A.json`; 11,904 property checks pass on the candidate (A) and on the v03 reference (B) with 0 failures. The three-way element belongs to blocker 1. |
| 3 | Predicate result type absent | **CLOSED** | A03-C1 | `tests/hardening_a03.rs::signature_has_no_result_field_and_canonical_form_is_unchanged`. Canonical signature unchanged. OG-05.2 reconciled. |
| 4 | No discard for pending declarations (A02-C2) | **CLOSED** | A03-C3 | `Registry::discard_pending`, `Registry::has_pending`. `tests/hardening_a03.rs::pending_discard_conformance_sequence` (ten steps) and `discard_on_fresh_registry_is_a_no_op`. `receipts/GR00-PENDING-DISCARD-CONFORMANCE.json`. Native guide section 9. |

Additional residuals from V03, not H09 material blockers:

| Residual | Status | Basis |
|---|---|---|
| Reserved computational types (Event, Time, Action, Effect) | **OWNER_AUTHORIZED_OUT_OF_SCOPE** (OG-06.2) | A03-C2. Rejected at declaration: `reserved_computational_types_are_rejected_at_declaration`. |
| BOTH rarity | **CLOSED** for development | Planned BOTH atoms are assigned by two admissions (3,072 planned, all with both polarities). |

## New finding that blocks the independent reference

The contract's reserved-head list (v02 section 8) contains `property`. That word is also a role name in the
contract's own fixture grammar (`(rel PRED@V (ROLE TERM)*)`, used in every `OWNS` atom). The clean-room
implementer applied the reserved list to role names, and rejected every atom as `UnsupportedInstruction(property)`.
The contract must say that reserved heads apply to the head of an expression only, not to role names inside a
relation. The contract is also silent on whether one fixture file may hold several `FIXTURE` blocks. The
candidate accepts several; the clean-room runner rejects the second.

These are contract ambiguities. They are not candidate defects. They must be resolved by an owner amendment before
any independent reference can be meaningfully compared.

## Three-way reconciliation status (H10-E)

- Candidate (A, Rust) and regression reference (B, v03 Python): byte-identical on the binder fixture (23 lines) and on the multi-context population (35,041 lines). Receipts: `receipts/H10-THREEWAY-DIFFERENTIAL-H10-BINDERS.json`, `receipts/H10-THREEWAY-DIFFERENTIAL-MULTICONTEXT.json`.
- Clean-room (C): NOT QUALIFIED. 23 of 23 binder lines differ (all rejected as UnsupportedInstruction). It produced no output for the multi-context population (format error at the second FIXTURE).
- Agreement between A and B does not establish mathematical correctness. B was derived from the same lineage as A.
- Hand-derived binder expectations (`fixtures/h10-binders-v04.gr00`) match A and B exactly, and are also enforced by `tests/hardening_a03.rs::nested_binder_fixture_matches_hand_derived_expectations`. C does not match them.

## Full development regression (H10-E)

| Check | Result | Evidence |
|---|---|---|
| Workspace fmt | PASS (after `cargo fmt` applied once) | `cargo fmt --check` exit 0 after apply |
| Workspace clippy `-D warnings` | PASS | `cargo clippy --offline --workspace --all-targets -- -D warnings` exit 0 |
| Workspace tests | PASS | `cargo test --offline --workspace` exit 0 (all binaries) |
| Existing development regressions (dev-population-v03, H01, H03, v02 population) | PASS: A = B byte-identical on all four, rerun on the current tree 2026-12-07 (not run against C) | `receipts/H10-REGRESSION-RERUN-CURRENT-TREE.json` |
| Nested binder fixture | PASS on A and B; C fails | above |
| Registry discard | PASS | `tests/hardening_a03.rs` |
| Fresh multi-context differential | A = B identical; C not run successfully | above |
| Defect injection, 15 current semantic classes | **15 of 15 DETECTED, control PASS** | `receipts/DEFECT-INJECTION-RECEIPT-V04.json` |
| Deterministic replay | PASS for h01, h03, dev-population-v03, h10-binders-v04, multictx-v04 | `receipts/H06-REPLAY-DETERMINISM-V03.txt` and the V04 replay hashes noted in the matrix |
| Source and dependency reconciliation | PASS | Direct dependency: sha2 0.10 only. Lock file: 12 packages (sha2 and its transitive crates, plus the two workspace members). `manifests/hardening/GR00-H10-SOURCE-MANIFEST.json` |

## Items not done, and why

- **A4 terminal generation:** not started. H10 did not pass; the directive forbids terminal generation in that case.
- **A5 benchmarks:** not started. Depends on A4.
- **Independent clean-room reference:** not qualified. Requires an owner decision on the isolation method (see the question below) and an amendment resolving the two contract ambiguities above.

## Conditions to lift HOLD

1. Owner amendment resolving: (a) reserved heads apply to the head of an expression only, so role names such as `property` are legal; (b) whether one fixture file may hold several FIXTURE blocks.
2. An implementation session with an enforced information boundary (filesystem or machine isolation), given only the regenerated packet. Its output must pass the packet's own rules and reach the owner's stated fixture expectations, not only the smoke test.
3. Three-way reconciliation (A, B, C) on the binder fixture and the multi-context population, with every discrepancy classified and recorded under new attempt identities.
4. Re-evaluation of this record. Only then may A4 be considered, under the terminal procedure, with the floors unchanged (10,000 valid, 2,000 invalid, 2,000 metamorphic pairs).

No terminal population was generated or run. No benchmark was run. No push, merge or tag was made.
