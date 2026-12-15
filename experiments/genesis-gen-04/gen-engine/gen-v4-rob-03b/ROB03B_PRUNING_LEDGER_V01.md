# ROB-03B Pruning Ledger v01

| Direction | Decision | Reason |
|---|---|---|
| Widen MAX_GROUPS from 32 to 128 with u128 group masks | Kept as the experimental candidate (C128) | Exact on H1, H2 and H8 checks (FINDINGS section 1). Acceptance of 33–128 raw tokens is an availability change, not a parity failure. |
| Widen integer types indiscriminately (u64 → u128 everywhere) | Pruned | Only the group-mask sites with a real domain above 64 were widened. Other sites keep their types (B0 ledger). |
| C64 as a separate implementation | Pruned as an implementation; kept as a configured input limit | C64 is the C128 binary with input limit 64. No separate code path was needed. |
| Group-bit truncation to 64 (D-TRUNC64) as an authoritative configuration | Pruned | Diagnostic defect control only. Detected by downstream digests at widths ≥ 65. Not detected by the coordinate oracle (FINDINGS section 2). |
| Coordinate oracle as the only mask-level check | Pruned as sufficient | Blind to mask aliasing (TRUNC64 gives 0 oracle mismatches). Downstream digests are also needed. The oracle extension is open work. |
| High-water winner storage at widths above 32 | Kept as measured; flagged for schedules | Retains 5·N·g bytes and never shrinks after a wide query (FINDINGS 3.3). |
| Reclaiming storage (C128-E) as the default | Not promoted; kept as a candidate for a further design pass | Reclaims to 5·N·g for the most recent width in every schedule. Its counters and latency were not measured (FINDINGS 3.4). |
| Raising K_A above 150 | Pruned | K_A = 8 closure is exact (0 mismatches). K_A is not a capacity bottleneck in these runs; K_R = 24 is the binding structural limit (B3 W1/W2 failures are structural-depth competition). |
| Raising K_R above 24 | Not pursued in this flight | Out of scope. The directive fixes K_R. The W1/W2 failure mode points to K_R competition, which a separate design would have to address. |
| Natural-source B3 roots at widths 33–128 | Not run | Curator authorship of 33–128-group natural needs is outside this flight (preregistration section 6). |
| Width-128 B3 queries | Not run (post-hoc deviation) | The instrument's width grid does not include 128 (FINDINGS section 7). Contrast (a) cannot be tested as written. |
| 100K targeted follow-up | Not run | Declared in advance; the 10K matrix did not leave margin for it. |
| Latency optimization of C128 | Pruned | ROB-03B is not an optimisation campaign (directive). Latency is reported as a frontier, not improved. |
| Fallback winner storage retention | Not measured | Not in the W1 report; recorded as an open measurement (FINDINGS 3.4). |
