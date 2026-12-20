# PULSE-NEGATIVE-DATA-LEDGER-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-06 · Date: 2026-12-06
Purpose: every result that is negative, null, withdrawn, corrected or unexplained, in one place. Nothing here is omitted from the other documents, and nothing here is softened in them.

Status: ai-only, exploratory evidence. Not human-adjudicated.

## 1. Measured negatives and nulls

| # | Finding | Where | Effect on the campaign |
|---|---|---|---|
| N-01 | The literal responsiveness gate excludes every fixed candidate except P0. P1 fails at W4, base 50,000 (ratio 424.7; P1 maximum 80.1 ms against P0 0.2 ms). P2 fails at W1, base 200,000 (ratio 2.74; absolute 0.6 ms). P3 fails at W1 and W4 (ratios 2.27 and 433.2). | `PULSE-POLICY-SCREENING-ATLAS-V01.md` section 5 | Under A-03, P0 is the only eligible policy. No candidate is promoted. |
| N-02 | P1 is the best work policy in every screening cell (regret 1.00), but it has a real rebuild pause of about 80 ms at W4 base 50,000, where P0 has none. | Atlas sections 4 and 5 | A work-favoured policy is not eligible under the gate as written. |
| N-03 | The deletes ratio 0.45 increases P1's work by 38% overall and by 56% in W5. It is never better than 0.30. | Atlas section 8 | Raising the deletes ratio is rejected as a direction. |
| N-04 | W5 end-of-run tombstone residue does not fall monotonically with the deletes ratio: 8,802 at 0.15, 80,000 at 0.30, 20,000 at 0.45. The cause is not identified. | Atlas section 8, ledger correction | Open. Affects any claim about residue control. |
| N-05 | The compaction totals in W1 and W2 are identical to production in both deletion arms (57 compactions and 526,961 bytes copied in W2). W1 and W2 at base 200,000 are explained: no deletion-triggered rebuild occurs in any arm there. W2 at base 50,000 under ratio 0.15 has one extra deletion-triggered rebuild per seed, yet its compaction counts and bytes still equal production. That identity is not explained by existing records. | `PULSE-W1-W2-COMPACTION-INVESTIGATION-V01.md`; reclamation atlas section 5 | Partly resolved. The byte totals for W2 at base 50,000 under ratio 0.15 (273,223 bytes copied, screening seeds) are provisional. A lifecycle run would settle the cell (investigation section 5). Selection and gate are not affected: the A-02 work measure excludes arena bytes. |
| N-06 | The 3:4 compaction ratio defers the whole W2 reclaim (528,499 bytes) and reclaims 11% fewer bytes in total. | Reclamation atlas section 3 | Rejected as a stricter default without a cost weighting. |
| N-07 | The compaction floor makes no difference at ratio 3:4 (1024, 4096 and 16384 are identical). | Atlas section 9 | Null result. The floor is not a discriminating parameter at this ratio. |
| N-08 | Merged-only regret is undefined in cells where the best policy merges no keys. The merged-only sensitivity cannot be evaluated over all cells. | Atlas section 4 | The merged-only view is reported, not used for the gate. |
| N-09 | Deferring consolidation past the cancellation horizon (P2, P3 at 200,000) removes all merge-key proxy work, but the summed work proxy falls by only about 4% against P0, because the span-move proxy dominates. | `PULSE-CANCELLATION-HORIZON-V01.md` | Under this workload, deferral does not materially reduce the summed work proxy. This is a statement about deterministic proxies, not about total computation or physical cost. |
| N-10 | P5 is not required under the pre-registered clauses. No adaptive policy was built or measured. | `PULSE-ADAPTIVE-NOT-REQUIRED-V01.md` | Null for adaptive admission under this workload set. |
| N-11 | Capacity held after rebuilds is not released. At deletes ratio 0.45 the largest data capacity is 3.8 MB against a largest live length of 240 KB (about 16 times). | `PULSE-CAPACITY-RETENTION-REPORT-V01.md` | A resource cost not captured by the work measures. |
| N-12 | W5 leaves about 80,000 tombstones pending at the production deletes ratio. The rule does not bound this residue. | `PULSE-DEFERRED-WORK-LEDGER-V01.md` section 3 | Residual risk. Reviewers must judge whether it is acceptable. |
| N-13 | Responsiveness results are single wall-clock runs. Sub-millisecond differences drive several literal gate failures (N-01, the W1 cells). | Atlas section 5 | The gate's sub-millisecond sensitivity is reported, not corrected (A-02). |

## 2. Withdrawn, corrected or superseded claims

| # | What was claimed | What is now true | Where |
|---|---|---|---|
| C-01 | PF-01: the compaction predicate is "at least half". | Withdrawn. The code and the documentation say strictly more than half. The claimed mismatch did not reproduce. | `PULSE-TRIGGER-SEMANTICS-V01.md` |
| C-02 | The f32 deletes-test boundary estimated at about 6.7 × 10⁶, then about 3.36 × 10⁷. | Both estimates were wrong. The first disagreement between exact and f32 comparison is at n = 16,777,217 (2²⁴ + 1). Amendment A-01 records it. | Manifest A-01; `PULSE-TRIGGER-SEMANTICS-V01.md` section 8 |
| C-03 | C-F32 control: the first run failed against the superseded expectation. | The expectation was corrected post hoc before any screening cell. Both receipts are kept. The corrected control passes 23 of 23. | Manifest A-01; `receipts/PULSE-INSTRUMENT-CONTROLS-RAW-V01.json` |
| C-04 | P2 has one deletion trigger per cell at 50,000. | Checked against the data and corrected. | Economics document |
| C-05 | Cancellation ratio at 200,000 stated as 4.2 times. | Corrected to 4.1 times. | Cancellation horizon document |
| C-06 | Ledger tombstone fraction stated without a qualifier. | Corrected to about 0.29 of the post-rebuild base, at ratio 0.30. | Deferred-work ledger |
| C-07 | W5 residue of about 80,000 was stated as a property of every deletes ratio. | Only true at 0.30. Corrected in the deferred-work ledger (sections 2 and 3). | Deferred-work ledger |

## 3. Process and harness problems (not measurement outcomes)

| # | Problem | How it was handled | Effect on data |
|---|---|---|---|
| P-01 | A comma-separated list passed to the driver through `-File` arrived as one string. | The driver splits list parameters. | None. Found before screening. |
| P-02 | `Start-Process` split a path containing a space. | Path quoted, and the driver switched to `ProcessStartInfo`. | None. |
| P-03 | `PeakWorkingSet64` was null after a process exit. | The driver keeps the maximum of samples taken every 10 ms during the run. | Peak values are sampled maxima, not exact. |
| P-04 | The driver's integer parameters convert a comma-separated seed list to one integer (`101,102,103` became 101102103). | Caught by a direct check before any confirmation run. Confirmation runs use a real array from the PowerShell tool. The driver script is not changed. | None. No confirmation run used the malformed value. |
| P-05 | An early N9 manifest check ran from the wrong folder. | Rerun from the repository root. | None. |

## 4. Confirmation seeds (101–103)

Confirmation results are reported in `PULSE-POLICY-SELECTION-V01.md` section 3. Any confirmation-stage negative is added to this ledger in the same form. Rows are added as the runs complete.

All 144 P0–P3 verify passes are `ok` with no fault and no failed rebuild. The P1 0.15 arm has 36 of 36 `ok`. The negatives found on these seeds:

| # | Finding | Where | Effect on the campaign |
|---|---|---|---|
| CN-01 | P1 fails the literal responsiveness gate at W4, base 50,000: median-over-seeds maximum single-operation latency 82.0 ms against P0 0.285 ms (ratio 287.3). | `PULSE-CONFIRMATION-SUMMARY-V01.json`, responsiveness | Confirms N-01. P1 stays operationally ineligible. |
| CN-02 | P3 fails at W4, base 50,000: 89.2 ms against 0.285 ms (ratio 312.4). | same | Confirms N-01. |
| CN-03 | P2 fails at W1, base 200,000: 0.698 ms against 0.380 ms (ratio 1.84). The absolute difference is 0.32 ms, at the sub-millisecond level in N-13. The screening ratio at this cell was 2.74. | same | Confirms the failure. The magnitude is smaller on these seeds. Reported, not corrected (A-02). |
| CN-04 | P1 is again the best work policy: regret 1.000000 in every confirmation cell. It is again excluded by CN-01 and CN-02. | summary, `max_regret_confirmation` | Confirms N-02. |
| CN-05 | P0's maximum regret, 4.248394, is within the unrounded screening bound 4.2636344 by 0.0152. | summary, `screening_bound` and `p0_confirmation_within_screening_bound` | Not a violation. The small margin is recorded so reviewers can see how close it is. |
| CN-06 | The inherited baseline P0 has large single-operation maxima (median over seeds). Base 50,000: W0 268 ms, W2 231 ms, W5 158 ms, W3 104 ms; W1 and W4 under 0.3 ms. Base 200,000: W3 604 ms, W0 1,131 ms, W5 767 ms, W2 554 ms, W4 345 ms; W1 0.38 ms. | summary, `responsiveness_confirmation` (P0 rows) | Residual envelope risk. The gate is relative to P0 and does not bound these values. No absolute production limit exists (`PULSE-PRODUCTION-ENVELOPE-V01.md` section 5). |
| CN-07 | Both P5 clauses fail on confirmation seeds: P1 maximum regret 1.000000 ≤ 1.10, and P1 regret 1.00 in every workload. | `PULSE-ADAPTIVE-NOT-REQUIRED-V01.md` section 4 | Confirms N-10. |
| CN-08 | The P1 0.15 sensitivity arm reached a single-operation maximum of 1,638 ms in one run. Its regret against the selection set is at most 1.000000. | summary, `sensitivity_p1_dels015` (cells and regret) and the arm's timing rows | Not selectable under A-03. Its latencies are reported and are not a responsiveness result. |
| CN-09 | The W2, base 50,000, ratio 0.15 compaction identity repeats on seeds 101–103: one extra deletion-triggered rebuild per seed, with compaction counts and bytes equal to production. | `PULSE-W1-W2-COMPACTION-INVESTIGATION-V01.md`, section 3 | N-05 stays partly open. The 303,429 bytes copied in that cell on confirmation seeds are provisional. |

## 5. Not tested

- Bulk operation paths (`bulk_insert`, `finish_bulk_operations_and_rebuild_if_needed`) under the candidate parameters.
- Concurrent access.
- Wall-clock cost of compaction and capacity release.
- Bases above 200,000, million-key workloads and allocations at 4 GiB or above (all excluded by the directive).
- A mutation test of the differential test module itself.
