# DE-01 Complete Cost Frontier

Cost components retain their own units. CPU is measured nanoseconds summed over each candidate timer boundary; B2/B3 policy timers omit separately measured envelope construction, so they are lower-bound candidate CPU totals. Logical bytes are source-coordinate accounting, not OS I/O; refinement acquisition units are stipulated integers; sampled working set is an external process sample.

| Scope | Count | B0 direct CPU | B1 shared exact CPU | B2 fixed CPU | B3 adaptive CPU | Adaptive logical-byte reduction vs B0 | vs B2 |
|---|---:|---:|---:|---:|---:|---:|---:|
| DEV | 7 | 168 | 0.973 | 1.571 | 7.801 | 7.297 | 10.2% | 7.9% |
| SELECT | 7 | 168 | 7.678 | 12.073 | 51.717 | 48.701 | 10.8% | 8.5% |
| SCALE-4096 | 7 | 168 | 30.788 | 48.495 | 198.810 | 190.173 | 9.6% | 7.6% |
| STRESS | 7 | 168 | 160.008 | 253.282 | 843.772 | 759.836 | 11.2% | 9.3% |
| All | 672 tasks | 199.447 ms | 315.421 ms | 1102.101 ms | 1006.007 ms | 10.9% | 9.0% |

Other measured/accounted values:

- Final native peak sampled working set: 61,120,512 bytes across 423 samples; sampled kill gate 1,610,612,736 bytes; exit 0.
- Explicit admission bounds include 16,384 objects, 32 dimensions in this workload, 4,096 finite worlds, planner/search ceilings, 1.5 GiB sampled working-set kill threshold, and checked counts/arithmetic. No Windows Job Object commit/VM limit was applied.
- Build target was `D:\abyss-dynamic-eye-01-target-20261212`; G: had 245,760 free bytes and was reserved by another campaign.
- B4 records exact-query retained payload; B5 cooperative private delivery and B6 construction do not have complete independent end-to-end cost attribution.

Unavailable: physical bytes actually read, controlled cold/warm cache, allocator peak, full process-tree memory, storage write amplification, generation overlap, field invalidation/eviction cost, and evidence transport cost. Do not extrapolate these measurements above 16,384 objects.

Economic result: direct exact is the measured CPU winner for the integrated numeric workload. Adaptive acquisition saves logical bytes relative to the measured B0 accounting but its policy CPU alone does not beat the direct baseline; adding envelope construction widens that disadvantage. The finite planner improvement uses stipulated units and is not a native economic win.
