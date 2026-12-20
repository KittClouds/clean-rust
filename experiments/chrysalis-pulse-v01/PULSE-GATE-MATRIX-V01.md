# PULSE-GATE-MATRIX-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-06 · Date: 2026-12-06
Status: ai-only, exploratory. Not human-adjudicated.

The gates are the directive's priority criteria (section 44), its confirmation workloads (section 45), its failure and rollback qualification (section 46), and the pre-registered decision rules in the execution manifest. Each row states the result per policy and the evidence. **Pass** means met by the evidence. **Partial** means met for some of the required cases only. **Not run** means not exercised. **Fail** means the evidence contradicts the gate.

## 1. Priority criteria (directive section 44)

| Criterion | P0 (retained) | P1 | P2 | P3 | Evidence |
|---|---|---|---|---|---|
| 1. Logical correctness | Pass (36 of 36 verify `ok`) | Pass (36 of 36) | Pass (36 of 36) | Pass (36 of 36) | Confirmation summary; screening atlas section 1 |
| 2. Failure recovery | Partial (controls only) | Partial | Partial | Partial | Injected rebuild failure in controls; section 46 not run (below) |
| 3. Explicit resource constraints (2 GiB research ceiling) | Pass | Pass | Pass | Pass | Sampled peak 165.9 MB maximum; 0 cells at or above 2 GiB |
| 4. Operational latency (gate, relative to P0) | Pass (reference) | **Fail** (W4, base 50,000) | **Fail** (W1, base 200,000) | **Fail** (W4, base 50,000) | Confirmation responsiveness, `PULSE-POLICY-SELECTION-V01.md` section 3 |
| 5. Required throughput | Not run (no throughput target declared) | Not run | Not run | Not run | Campaign measures proxies and latency only |
| 6. Total computational work (A-02 sum, regret) | 4.248394 | 1.000000 | 7.874631 | 6.839371 | Confirmation summary |
| 7. Architectural simplicity | Pass (no change) | Constant threshold change | Constant threshold change | Proportional threshold (more complex) | Directive section 44 |

**Result under the directive's order.** Criterion 4 precedes criterion 6. P1 is best on criterion 6 and fails criterion 4, so it is not eligible. P0 passes criteria 1, 3 and 4 and is the simplest option under criterion 7. P0 is selected.

## 2. Confirmation workloads (directive section 45)

| Requirement | Status | Note |
|---|---|---|
| Previously unseen seeds or schedules | Pass | Seeds 101–103 unseen during selection |
| Representative production-scale dictionary contents | Not run | Bases 50,000 and 200,000 only, per campaign limits |
| Sustained operation | Not run | One trace per cell (2 × base operations) |
| Transient-state churn | Not run as a separate gate | Not reported separately from the W0–W5 totals |
| Deletion and override pressure | Partial | Deletion pressure in W5 and the deletes-ratio arms. Override accounting is for the map container, which was not run |
| Bulk-operation boundaries | Not run | Bulk paths not exercised by the Pulse harness |
| Long-key resource pressure | Not run | Keys are 8 to 16 bytes |
| Alternating workload phases | Not run | Not in the harness |
| Declared maximum operating envelope | Partial | Base 200,000 is the campaign's largest base, not a declared production maximum |

## 3. Failure and rollback qualification (directive section 46)

| Case | Status |
|---|---|
| Injected reconstruction failure | Controls only. Not run per policy |
| Mutation refusal at a configured small arena limit | Not run |
| Bulk-call refusal after partial application | Not run |
| Failed finish after previously committed bulk calls | Not run |
| Retry following failure | Not run per policy |
| Consolidation at exact trigger boundaries | Partial: differential predicate tests (`predicate_differential_tests.rs`) and controls. Not run through the policies |
| Cancellation around failed operations | Not run per policy. The cancellation horizon is a work measure, not a failure test |

## 4. Pre-registered decision rules (execution manifest)

| Rule | Result |
|---|---|
| Responsiveness gate (A-03, median over seeds, ≤ 1.5 × P0 per cell) | P0 pass; P1, P2 and P3 fail |
| Confirmation bound (P0 maximum regret ≤ screening bound, unrounded) | Pass: 4.248394 ≤ 4.2636344 |
| P5 clause (a): no fixed policy keeps maximum regret ≤ 1.10 | Not met (P1 at 1.000000) |
| P5 clause (b): a workload with regret > 2.0 under every fixed policy | Not met (P1 at 1.00 in every workload) |
| P5 gate | Closed. Recorded as `P5_NOT_REQUIRED` |
| Sensitivity arms selectable? (A-03) | No |
| Amendment A-02 work measure | Applied. Arena bytes not part of the measure |

## 5. Summary

- Criteria 1, 3 and 4 are met by P0. Criterion 2 is partial for every policy. Criterion 5 is not run.
- Sections 2 and 3 identify gates that are not run or only partly run. These are the reason the disposition is `PULSE_PARTIAL`, not `PULSE_INHERITED_QUALIFIED`. See `PULSE-TERMINAL-DISPOSITION-V01.json`.
