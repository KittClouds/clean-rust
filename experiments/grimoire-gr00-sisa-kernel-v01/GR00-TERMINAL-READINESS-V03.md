# GR-00 SISA-K0 terminal readiness record, V03 (H09)

Date: 2026-12-07
Campaign: grimoire-gr00-sisa-kernel-v01
Authorization: OWNER_GO__GRIMOIRE__GR00__PRETERMINAL_HARDENING
Disposition: **GR00_SISA_K0_HOLD**

This record is the H09 preterminal readiness gate. It decides whether the terminal population (A4) may be
generated and run. It does not authorize terminal execution by itself.

## Verdict

**HOLD.** The hardening work (H01 to H06) is implemented, tested and replays deterministically on the
development populations. Four material issues remain, and the owner directive says to HOLD while material
issues remain. A4 (terminal population) is therefore not started. A5 (benchmarks) is not started.

## What passed

| Gate | Result | Evidence |
|---|---|---|
| Source custody reconciled before code change | PASS | GR00-H0-CUSTODY-RECONCILIATION.md; manifests/hardening/GR00-H0-SOURCE-MANIFEST.json |
| Prospective amendment before implementation | PASS | GR00-PRETERMINAL-HARDENING-CONTRACT.md section 15 (A02-C1 to A02-C3) |
| H01 empty string, canonical execution, closed FIND identity, admission boundary | PASS | tests/hardening_a02.rs, tests/k0_contract.rs; fixtures/h01-direct-v03.gr00 |
| H02 identity sensitivity and generations | PASS | tests/hardening_a02.rs |
| H03 multi-context evidence and rejection atomicity | PASS (hand-written fixture only) | fixtures/h03-contexts-v03.gr00; receipts/H03-CONTEXTS-DIFFERENTIAL-V03.json |
| H04 declared-limit boundaries | PASS | tests/limits_a02.rs (every declared limit at minus-one, boundary, plus-one) |
| H05 native demonstration of the sixteen instructions and ADMIT | PASS | examples/native_consumer.rs (exit 0); NATIVE-CONSUMER-GUIDE-V03.md |
| H06 fmt, clippy, test | PASS | cargo fmt --check; cargo clippy --offline --all-targets -- -D warnings; cargo test --offline -p grimoire-k0 (all suites pass) |
| H06 deterministic replay | PASS | receipts/H06-REPLAY-DETERMINISM-V03.txt (h01, h03, dev-population-v03 identical across two runs) |
| H06 Rust/reference differential, development populations | PASS | receipts/DEV-DIFFERENTIAL-RECEIPT-V03.json (fresh v03 population, 165 pairs); receipts/H01-DIRECT-DIFFERENTIAL-V03.json; receipts/H03-CONTEXTS-DIFFERENTIAL-V03.json |
| H06 regression of v02 population | Classified, one intended budget-boundary change | receipts/REGRESSION-V02-POPULATION-DIFFERENTIAL-V03.json; receipts/H06-REGRESSION-CLASSIFICATION-V03.txt |

## Regression classification (v02 population)

Of 2052 output lines, 391 differ from the committed v02 baseline. All changes fall into four classes:

- Identity fields added (`source`, `semantic`, `instance`). The v02 runner did not print them.
- Step counts reduced by canonical execution (185 ASK lines, several FIND lines).
- One completion change: `dev-005 q286` moved from `INCOMPLETE BUDGET_EXHAUSTED` to `COMPLETE UNKNOWN` at its budget.
  Canonical execution uses fewer steps, so the same budget now suffices. Recorded as A02-C3.
- One FIND progress change: `dev-013 f708` resolves one more class before its budget is exhausted. It is still `INCOMPLETE`.

No COMPLETE result changed its verdict. No decision value of a SUPPORTED, REFUTED or UNKNOWN result changed.

## Defect injection

The first run (receipts/DEFECT-INJECTION-RECEIPT-V03.json) is **invalid**. The harness copied only the
workspace, so the H03 fixture path did not resolve, every scratch build failed to compile, and the control
was reported as CONTROL_FAIL. Detection requires compilation, so no class could be counted. That run is kept
as history and is superseded.

The harness was corrected to copy the whole experiment tree (mutations and anchors unchanged) and rerun as
receipts/DEFECT-INJECTION-RECEIPT-V03-RUN2.json. Result: control CONTROL_PASS (no failing tests); **15 of 15 defect classes DETECTED**. Each class fails at least one prospectively specified test, and every mutation compiled. D01-D12 are the v02 set, unchanged; D13-D15 are added by the hardening revision.

## Material issues that keep the verdict at HOLD

1. **Reference independence.** The v03 Python reference (reference/gr00_v03_reference.py) is a copy of the v02
   reference with edits made by the same work that changed the Rust. It is not an independent re-derivation.
   The differential agrees, but agreement from a shared origin is weaker evidence than a clean-room reference.
   A terminal claim needs a reference written from the amendment alone, before the Rust outputs are compared.
2. **Multi-context random population not generated.** H03 multi-context coverage rests on one hand-written
   fixture. The development generator produces single-context programs. Context isolation is therefore not
   exercised by random programs.
3. **Predicate result_type absent.** PredicateSignature has no result_type (OG-05.2, PARTIAL). Reserved types
   Event, Time, Action and Effect are unimplemented (OG-06.2, DEFERRED). Neither is needed for the sixteen
   instructions, but the terminal contract lists them.
4. **No discard for pending declarations** (A02-C2). A failed publication leaves the pending builder unchanged,
   which is atomic, but a caller cannot remove an unwanted pending declaration. This is a usability residual
   for the K0 API, recorded rather than fixed.

Additional residuals, not blocking on their own:

- BOTH (contradictory evidence) is rare in the generated population; BOTH behaviour is under-sampled (OG-23.18 PARTIAL).
- Terminal population not generated; A4 not started.
- Benchmarks not started; A5 not started (OG-27.1 DEFERRED).
- Replay verified on development fixtures only, not on terminal or benchmark runs.
- The hardening source snapshot (runs/h00-aNNN) is regenerated only after this record is final; the v02 manifests
  are historical and were not overwritten.

## Conditions to lift HOLD

1. Write an independent reference from the amendment text alone, and run the differential against it.
2. Generate a seeded multi-context random population and classify its results.
3. Decide, and record in an amendment, whether result_type and the reserved types are in or out of K0 scope.
4. Decide whether a discard operation for pending declarations is in scope, and record it.
5. Only then: H09 re-evaluation, and A4 terminal population generation under a new prospective specification.

No terminal population was generated or run. No benchmark was run. No push, merge or tag was made.
