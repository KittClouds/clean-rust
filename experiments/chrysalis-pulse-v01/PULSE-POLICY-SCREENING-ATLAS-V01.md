# PULSE-POLICY-SCREENING-ATLAS-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-03 · Date: 2026-12-05
Scope: screening matrix on the set container. Policies P0 (inherited), P1 (adds 2,500), P2 (adds 20,000), P3 (proportional adds, clamp(3n/40, 2,500, 20,000)). Workloads W0–W5, base sizes 50,000 and 200,000, screening seeds 1–3. 144 cells, 144 verify passes and 144 timing passes.

Cell-level data: [`PULSE-SCREENING-CELLS-V01.csv`](PULSE-SCREENING-CELLS-V01.csv). Raw records: `PULSE-BASELINE-RAW-V01.jsonl` (P0) and `receipts/raw/pu03-screen-p1-p3-records.jsonl` (P1–P3).

## 1. Validity

- 144 of 144 verify passes report `ok`.
- Timing and verify passes agree on rebuild count, logical mutations, cancellations and final length in every cell.
- No failed rebuilds, no injected failures, no `counter_inconsistent` status.
- All 144 driver exits are zero.

## 2. Work measures

Two deterministic proxies from `PULSE-METRIC-DICTIONARY-V01.md`:
- **merged keys**: keys written through rebuilds (rebuild cost).
- **span moves**: buffer records present before each applied mutation (buffer cost).

Per amendment A-02 the scalar work is their sum, with equal weight. Regret is a policy's work divided by the best policy's work in the same (workload, base, seed) cell.

## 3. Pareto frontier over totals

Totals over W0–W5, averaged over seeds 1–3.

| Base | Policy | Merged keys (M) | Span moves (M) |
|---|---|---|---|
| 50,000 | P0 | 1.99 | 3,205.8 |
| 50,000 | P1 | 7.34 | 1,455.4 |
| 50,000 | P2 | 1.17 | 4,623.8 |
| 50,000 | P3 | 3.24 | 2,119.6 |
| 200,000 | P0 | 28.57 | 23,878.4 |
| 200,000 | P1 | 113.52 | 15,127.4 |
| 200,000 | P2 | 14.22 | 31,075.2 |
| 200,000 | P3 | 14.68 | 29,796.2 |

At both base sizes all four policies are non-dominated. Each policy is best on one of the two objectives or in a trade-off with a neighbour. P1 has the lowest span movement and the most merging. P2 has the least merging and the most span movement. P0 and P3 sit between them. **The frontier does not eliminate any policy.**

## 4. Regret under the work sum

Maximum regret over the 36 (workload, base, seed) cells:

| Policy | Max regret (sum) |
|---|---|
| P0 | 4.26 |
| P1 | 1.00 |
| P2 | 7.88 |
| P3 | 6.84 |

P1 is best in every screened cell under the sum. The reason is the scale: at these sizes the span-move proxy values are one to two orders of magnitude larger than the merged-key proxy values, so the sum follows the span-move proxy. Both are deterministic instrument counts, not measured physical movement or total computation. The result depends on the equal weighting in A-02, which was fixed after the screening proxy values were observed (see A-02 in the execution manifest).

**Sensitivity to the scalar.** Regret is undefined in several cells when merged keys alone are the measure, because the best policy merges nothing there. Where it is defined:
- Span moves alone: P1 is again best in every cell (max regret 1.00). P0 4.29, P2 8.00, P3 7.70.
- Merged keys alone: P2 has maximum regret 1.03 where defined. P1, P0 and P3 are undefined in cells where the best merges zero keys, and where P1 merges keys while the best merges none its regret is infinite.

The sum and the span-only results agree, and both favour P1 at 1.00. The merged-only view favours P2. The choice between them is a choice about how to weight rebuild cost against buffer cost, which the directive leaves to the scientific review.

## 5. Responsiveness gate (literal)

The pre-registered gate: a candidate's median-over-seeds maximum single-operation latency may not exceed 1.5 × P0 at the same cell.

| Policy | Failing cells | Ratio | Absolute values |
|---|---|---|---|
| P1 | W4, 50,000 | 424.7 | P0 0.2 ms, P1 80.1 ms |
| P2 | W1, 200,000 | 2.74 | P0 0.2 ms, P2 0.6 ms |
| P3 | W1, 200,000 | 2.27 | P0 0.2 ms, P3 0.5 ms |
| P3 | W4, 50,000 | 433.2 | P0 0.2 ms, P3 81.7 ms |

Every fixed candidate fails the literal gate at least once. The two kinds of failure differ:
- **P1 and P3 at W4, 50,000** introduce a real rebuild pause of about 80 ms. P0 has no rebuild in that cell, so its maximum is 0.2 ms and the ratio is very large. The pause is real and is a responsiveness cost.
- **P2 and P3 at W1, 200,000** fail by 0.4 to 0.5 ms in absolute terms. The ratio is large only because P0's maximum is 0.2 ms.

Per A-02 the gate is reported as written and is not changed. The W4 pause is an unambiguous cost. The W1 failures are at the level of timer noise and are reported as sensitivity, not as an exclusion.

## 6. Reading

- No policy dominates on the frontier. The choice depends on how rebuild cost and buffer cost are weighted, and on how much responsiveness is worth.
- Under the sum, P1 is the work-best policy, but it pays a rebuild pause in the W4 cell where P0 has none, and it merges about four times as many keys as P0 at 200,000.
- P2 minimises merging. It has no rebuilds in W2, W4 or W1 at 200,000, and its W2 behaviour is the clearest case where delaying consolidation removes work (see `PULSE-CANCELLATION-HORIZON-V01.md`).
- The literal responsiveness gate, applied as pre-registered, excludes every fixed candidate. P0 is the only policy that passes it. That outcome is a result of the gate's construction as much as of policy behaviour, and this atlas reports it as such.

## 7. Sensitivity arms

The deletion-ratio variants (section 8) and the compaction sweep (section 9) are complete. Each arm is P1 at base 50,000 and 200,000, all six workloads, seeds 1–3: 36 cells, 36 verify passes and 36 timing passes per arm. Every completed arm has 36 of 36 verify passes `ok` and no trace-hash mismatch against the screening P1 cells. These arms are sensitivity analyses. Under amendment A-03 they are not selectable candidates. Their use is in `PULSE-PARETO-FRONTIER-V01.md` and the PU-06 handoff.

## 8. Deletion-ratio sensitivity (P1, adds 2,500, production compaction)

Work is summed over the 36 cells. Work is merged keys plus span moves (A-02).

| Arm (dels_ratio) | Merged keys | Span moves | Work (A-02 sum) | vs 0.30 |
|---|---|---|---|---|
| 0.15 | 366,349,152 | 31,710,176,116 | 32,076,525,268 | −36% |
| 0.30 (screening) | 362,591,457 | 49,748,407,190 | 50,110,998,647 | — |
| 0.45 | 362,816,457 | 68,873,407,190 | 69,236,223,647 | +38% |

- **Per workload (work ratio against 0.30, summed over cells).** At 0.15: W0 1.000, W1 1.000, W2 0.985, W3 1.000, W4 1.000, W5 0.474. At 0.45: W5 1.560, all other workloads 1.000.
- **Per cell.** At 0.15 the work ratio ranges from 0.472 to 1.000, so no cell does more work than at 0.30. At 0.45 the largest ratio is 1.562 (W5, base 200,000, seed 1).
- **Rebuilds.** At 0.15, nine cells differ from 0.30 in rebuild count. At 0.45 every rebuild count equals the 0.30 value.
- **W5 at base 200,000** (identical across seeds 1–3): at 0.15 there are 84 rebuilds, 4 of them deletion-triggered, and 8,802 tombstones pending at end of run. At 0.30 there are 81 rebuilds, 1 deletion-triggered, and 80,000 pending. At 0.45 there are 81 rebuilds, 1 deletion-triggered, and 20,000 pending.
- **Reading.** A lower ratio fires deletion rebuilds sooner. That reduces span cost in W5, at a small increase in merged keys (+1% overall). A higher ratio keeps tombstones in the buffer longer, and span cost rises. The end-of-run residue does not vary monotonically with the ratio. The cause is not identified in this campaign.
- **Regret.** If the 0.15 arm is included in the reference set, the 0.30 policy's regret reaches about 2.1 in its worst W5 cell. Under A-03 the arm is not selectable, so the screening selection is unchanged. The choice of ratio is a question for scientific review.

## 9. Compaction sweep (P1, deletes ratio 0.30)

Arena bytes are not part of the A-02 work measure. The arms below are compared on arena bytes.

| Arm (min_bytes / dead_num:dead_den) | Compactions | Bytes copied | Bytes reclaimed | Mean end data capacity | Merged and span vs production |
|---|---|---|---|---|---|
| 4096 / 1:2 (production) | 111 | 4,545,141 | 4,547,288 | 277,314 | — |
| 1024 / 1:2 | 115 | 4,590,741 | 4,591,911 | 277,314 | identical (36 of 36) |
| 16384 / 1:2 | 94 | 4,520,170 | 4,557,544 | 276,126 | identical (36 of 36) |
| 1024 / 3:4 | 18 | 1,352,777 | 4,058,864 | 277,508 | identical (36 of 36) |
| 4096 / 3:4 | 18 | 1,352,777 | 4,058,864 | 277,508 | identical (36 of 36) |
| 16384 / 3:4 | 18 | 1,352,777 | 4,058,864 | 277,508 | identical (36 of 36) |

- **Work.** Every compaction arm matches production on merged keys and span moves in all 36 cells. Compaction changes arena bytes but not the A-02 work measure. The count of cells whose compaction count differs from production is 2 for 1024/1:2, 6 for 16384/1:2, and 12 for each 3:4 arm.
- **Ratio.** The stricter 3:4 rule cuts compactions from 111 to 18 (−84%) and bytes copied by 70%. It also reclaims about 11% fewer bytes.
- **Floor.** At 3:4 the floor makes no difference across 1024, 4096 and 16384. At 1:2 the floor moves the compaction count: 115, 111 and 94.
- **End-state capacity.** Mean end data capacity barely moves (276,126 to 277,508). End-of-run capacity therefore does not separate these arms. The byte flows do. Peak capacity is not sampled in these records (see `PULSE-CAPACITY-RETENTION-REPORT-V01.md`).
- **Timing.** Single-run maximum single-operation latency is 0.96 to 1.16 s across the sweep arms, against 1.18 s for production. These are single runs, and the maxima are rebuild pauses at base 200,000. They are not a responsiveness result.
