# REFINERY III · Negative results and residual ledger

## Negative and mixed findings

- A1-P preserves exact results and reduces retained allocation, but is slower at p50, p95 and p99 and opens somewhat more slowly. Keep it opt-in and memory-specialized.
- Exact-capacity compaction saves bytes, but query-time effects are mixed on S01 and LONGPROSE; no general query speedup is claimed.
- Mapped activation reduces the transient private-memory peak by about 270 MiB in the measured SCALE100K fixture, while costing about 3.8% to 9.9% warm-cache open time. Decoded serving state remains owned and substantial.
- GNRF v1 remains JSON-heavy and the experiment did not produce a new persistent format. The mapped comparison is diagnostic, not a zero-copy query implementation.
- The historical RF0102 file identity/closeout discrepancy remains preserved in the protected parent.

## Verification limits

- The historical GE-03 count of 98 workspace tests versus GE-03C's 95 was not reconstructable from the retained records. Do not invent a reconciliation. Current executions are separately reported: default workspace configuration 60 passed; A1-P feature configuration 65 passed. The difference between those current configurations is known from target-level output, but it does not explain the historical count discrepancy.
- W1-E / IDX-P1 is inherited evidence only; it was not rerun in this flight.
- W1-H / IDX-P1 ran 7,120 golden checks on the feature-gated A1-P open path, with zero mismatches.
- Scoped Clippy with warnings denied failed on inherited genesis-core lint debt. The captured invocation reported 32 diagnostics across the broad core target; no broad lint cleanup was attempted because that would modify unrelated/frozen behavior. A few diagnostics touching treatment edits were repaired, but the original failed lint receipt is retained and no passing Clippy claim is made.
- The test suite passed after the final core changes. Subsequent changes were limited to the diagnostic example; that example was checked and directly executed in both arms. The feature-gated example has no effect on normal runtime dependencies.
- The runner's per-child Job Object commit readback is hard-enforced. Its supplementary private/working-set sampler returned zero samples; per-harness process counters are reported separately. Disk growth is sampled, not a hard volume quota.

## Scope not qualified

No cold-storage measurement, broad heterogeneous-scale profile, sustained concurrent-reader test, long-lived generation replacement, production host integration, crash/reclamation study, cross-platform validation, authenticated publisher identity or universal economic superiority was established. GE-05 lifecycle and suitability work remains separate.
