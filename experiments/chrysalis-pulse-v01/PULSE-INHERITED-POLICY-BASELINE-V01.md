# PULSE-INHERITED-POLICY-BASELINE-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-02 · Date: 2026-12-05
Policy: **P0**, the inherited production defaults (fixed adds threshold 10,000; deletes ratio 0.30; production compaction rule 4096 bytes, strictly more than half dead).
Matrix: 6 workloads × 2 base sizes (50,000 and 200,000) × screening seeds 1–3 × 2 passes = 72 cell passes.

## 1. What was run

- Raw records: [`PULSE-BASELINE-RAW-V01.jsonl`](PULSE-BASELINE-RAW-V01.jsonl), one line per cell pass (36 timing, 36 verify).
- Per-checkpoint engine state: [`PULSE-BASELINE-LIFECYCLE-V01.jsonl`](PULSE-BASELINE-LIFECYCLE-V01.jsonl), 360 rows (36 verify cells × 10 checkpoints).
- Peak working set: `receipts/raw/pu02-baseline-p0-peak.jsonl`, one line per process.
- Driver: `harness/scripts/run-cells.ps1`. Harness: `harness/target/release/pulse-harness.exe`.

The run was repeated after two driver fixes. Earlier attempts failed on argument handling (a comma list passed as one string, and an unquoted output path containing a space). Their partial outputs were overwritten and are not used. No cell was dropped or rerun selectively.

## 2. Validity

| Check | Result |
|---|---|
| Verify passes with status `ok` | 36 of 36 |
| Timing and verify agree on rebuild count and final length | 36 of 36 |
| Engine counters consistent with instrument counters (`counters_consistent`) | 36 of 36 (no `counter_inconsistent`) |
| Failed rebuilds | 0 |
| Overdue or forced triggers | 0 |
| Driver exit codes | 72 of 72 zero |
| Peak working set recorded | 72 of 72 |

## 3. Results

All values are means over seeds 1–3. Span moves are in millions of buffer records. Latencies are timing-pass wall time from one run, machine-dependent, and are not used for selection.

| Workload | Base | Rebuilds | Keys merged | Span moves (M) | Compactions | Cancelled | No-ops | p99 (µs) | Max op (ms) | Total (s) | Peak (MB) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| W0 growth | 50k | 10.0 | 1,050,000 | 499.9 | 0 | 0 | 0 | 3.1 | 247.3 | 1.84 | 25 |
| W0 growth | 200k | 40.0 | 16,200,000 | 1,999.8 | 0 | 0 | 0 | 3.8 | 1,070.1 | 28.68 | 73 |
| W1 redundancy | 50k | 0 | 0 | 118.9 | 9.0 | 23,724 | 50,055 | 1.2 | 0.2 | 0.06 | 20 |
| W1 redundancy | 200k | 0 | 0 | 1,898.5 | 9.0 | 95,158 | 199,739 | 3.2 | 0.3 | 0.46 | 61 |
| W2 transience | 50k | 1.0 | 60,000 | 640.8 | 6.7 | 40,000 | 0 | 3.6 | 104.9 | 0.24 | 23 |
| W2 transience | 200k | 5.0 | 1,132,082 | 4,217.6 | 11.0 | 150,000 | 0 | 5.2 | 341.4 | 2.38 | 67 |
| W3 revision | 50k | 5.0 | 350,000 | 1,000.0 | 0 | 0 | 0 | 5.4 | 85.4 | 0.61 | 21 |
| W3 revision | 200k | 20.0 | 4,400,000 | 3,999.8 | 0 | 0 | 0 | 6.5 | 382.9 | 7.47 | 61 |
| W4 retrieval | 50k | 0 | 0 | 46.3 | 0 | 0 | 478 | 2.2 | 0.2 | 0.06 | 20 |
| W4 retrieval | 200k | 1.0 | 220,062 | 362.8 | 0 | 0 | 1,958 | 3.9 | 322.9 | 0.65 | 61 |
| W5 phase shift | 50k | 6.0 | 530,000 | 900.0 | 0 | 0 | 0 | 7.3 | 155.0 | 0.93 | 23 |
| W5 phase shift | 200k | 21.0 | 6,620,000 | 11,399.8 | 0 | 0 | 0 | 33.0 | 749.4 | 13.56 | 68 |

## 4. What the baseline shows

- **Rebuilds dominate latency tails.** For growth and revision, p99 stays in single-digit microseconds, while the maximum single operation reaches hundreds of milliseconds to about one second. The maximum is the rebuild that the threshold forces, which merges the whole base.
- **Rebuild work scales with base size and rebuild count.** W0 at 200k merges 16.2 million keys in 40 rebuilds, against 1.05 million at 50k. Each rebuild costs about the base size, so total merge work grows with the number of rebuilds times N.
- **The span-move proxy is the other large term.** The proxy counts 11.4 billion buffer records in W5 at 200k. It is a count of records, not measured physical movement. Most of the count comes from the sorted span vector being large while the policy lets the buffer grow to 10,000 entries.
- **Redundancy and transience are handled by cancellation, not rebuild.** W1 triggers no rebuild at all. It cancels 23,724 and 95,158 pending entries and compacts 9 times. W2 cancels every transient key that does not survive to a rebuild.
- **Deletions are weak triggers under P0.** W5's second half removes 200,000 base keys and triggers only one deletes rebuild per cell. Tombstones are held in the buffer until the 0.30 ratio is crossed.
- **Compaction runs only where cancellation accumulates.** Compaction is zero for the growth and revision workloads and nonzero for W1 and W2.

## 5. Limits

- Single timing run. Wall-clock figures are not reproduced here and carry no confidence interval.
- Peak working set is a sampled maximum at 10 ms intervals, not a continuous measurement. It includes the harness's own trace and key buffers.
- `span_moves` counts buffer records, not bytes or moves.
- The baseline exercises single mutations only. Bulk insert, finish and the undo-on-failure paths are not in any workload.
- No failure injection in baseline cells. Failure behaviour is covered by control C-FAIL, not by these cells.

## 6. Relation to the next stages

These numbers are the reference for PU-03 and PU-04. A candidate policy must beat P0 on the deterministic work proxies, and must stay within the responsiveness bound in `PULSE-EXECUTION-MANIFEST-V01.json` (no more than 1.5 × P0's maximum single-operation latency at the same cell, median over seeds).
