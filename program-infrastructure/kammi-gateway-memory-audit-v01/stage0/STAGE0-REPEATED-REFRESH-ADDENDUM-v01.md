# Stage 0 Addendum: Same-Process Refresh and Hot-Swap Check

**Date:** 2026-12-02  
**Disposition:** `STAGE0_REPEAT_CHECK_COMPLETE_OLD_GENERATIONS_RELEASED_MEMORY_GROWTH_UNATTRIBUTED`

## Scope and method

This addendum records the requested three back-to-back refresh and hot-swap cycles in one isolated profiler process. It ran for 139.6 seconds, sampled process memory 1,096 times, and checked the same five frozen queries after each swap. Every cycle used the scratch SQLite snapshot and scratch generation store. The live gateway on port 4196 was not used for refresh or search operations.

Each refresh reused all 10,002 vectors and created zero new embeddings. All five query results retained exact ranked-hit parity after every cycle. The instrumentation deliberately paused at each phase marker for 400 ms, so the reported refresh timings are diagnostic only and are not performance measurements.

## Cycle results

Memory figures below are MiB (1,048,576 bytes). “Post-query” is sampled after the five parity queries and a three-second wait, not immediately after the swap.

| Cycle | Refresh result | Reused / new | Query parity | Peak private / WS | Post-query private / WS |
|---:|---|---:|---:|---:|---:|
| 1 | Published `live-20261202T084929251Z` | 10,002 / 0 | 5 of 5 exact | 884.6 / 900.5 | 533.3 / 570.8 |
| 2 | Published `live-20261202T084948549Z` | 10,002 / 0 | 5 of 5 exact | 914.9 / 936.9 | 593.4 / 616.1 |
| 3 | Published `live-20261202T085007880Z` | 10,002 / 0 | 5 of 5 exact | 952.4 / 974.9 | 601.2 / 621.3 |

The warmed baseline before the first cycle was 476.7 MiB private bytes. The three post-query readings rose by 56.6, 116.7, and 124.5 MiB over that baseline.

## Refresh and swap checkpoints

These are first observed samples at the named phase markers, except the “build peak” and “reload peak” columns, which are maxima across their marked intervals. Phase samples are diagnostic snapshots, not allocator attribution.

| Cycle | After raw snapshot | After repair | After reuse pool | Generation-build interval peak | After refresh temporaries dropped | Engine-reload interval peak | After old engine dropped |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 505.8 | 523.6 | 556.3 | 884.6 | 511.9 | 715.0 | 528.8 |
| 2 | 551.9 | 558.3 | 595.3 | 914.9 | 557.8 | 752.7 | 589.4 |
| 3 | 611.2 | 617.4 | 626.2 | 952.4 | 587.5 | 780.8 | 596.5 |

After each refresh returned, its `raw_snap`, repaired snapshot and `ReusePool` were no longer in scope. At each hot swap, the old generation’s `Arc` strong count was 1 before dropping the old engine, and a `Weak` reference to that engine could not be upgraded afterward. This rules against old `LoadedGeneration` Arcs remaining reachable through the tested swap path.

## What the memory trend establishes

Private bytes increased across the three short post-query checkpoints, while the old engine and generation references were released. The observed rise therefore is **not evidence of an old-generation Arc leak**. It remains unattributed between allocator/high-water retention, ONNX/runtime state, and other process-level allocations; this run does not distinguish those causes.

The final 20-second idle phase stayed near 601.2 MiB for most of its duration. Its last sample fell to 367.9 MiB while the profiler was returning and shutting down. That shutdown-edge sample is excluded as evidence of a serving process reclaiming memory. A longer idle observation with the runtime kept alive would be needed to measure in-service settling.

The single-process peak was 952.4 MiB private bytes and 974.9 MiB working set, during the generation-build interval of cycle 3. The prior isolated refresh showed a 877.7 MiB private peak; the repeated test therefore confirms that refresh/build overlap can push the scratch process higher, without proving why the live long-running gateway reached its larger value.

## Existing per-field inventory

The retained field inventory is `profiles/run-01/HYBRID-MEASURE-v02.json`, SHA-256 `b0e527a9bad19df320d161d130284d2fa95511ffdfdc4f09658940dca494729a`. It describes the earlier generation `live-20261202T075535193Z` with 9,957 spans, not the 10,002-span repeated-refresh generation. Its values are capacities, structure estimates and mapped-file lengths; they should not be summed as an explanation of private bytes.

| Resident structure | Recorded estimate or size |
|---|---:|
| Snapshot owned capacity estimate | 23,413,754 B (9,644,864 B vector capacity; string capacities: documents 313,837 B, sections 1,628,385 B, spans 11,826,668 B) |
| QPS index estimate | 22,552,863 B |
| WILD-02 passage text and nested strings | 7,919,878 B |
| WILD-02 lower-text heap | 7,091,654 B |
| WILD-02 discourse estimate | 20,837,404 B |
| WILD-02 graph estimate | 23,045,576 B (9,957 nodes, 329,178 edges) |
| WILD-02 IDF key strings | 582,520 B (44,697 terms) |
| C2 span-info structs / revision strings | 1,274,496 B / 1,408,391 B |
| Lookup maps | each 9,957 entries, capacity 14,336; numeric slot estimate 229,376 B; span-ID key heap 209,097 B |
| Mapped backing-file lengths | PHXE1 31,544,192 B; TQ4 3,944,704 B; TQ2 2,032,384 B |

The file-backed lengths are not private-heap allocations or resident-page measurements.

## Restoration and live-service check

The temporary feature, phase hooks and helper source were removed. `service.rs`, `live_refresh.rs`, and `lib.rs` match the pre-profile SHA-256 values in the Stage 0 source baseline. The live gateway remained on PID 22672 at `127.0.0.1:4196` and returned `status=ok`; the live queue was not read or touched.

## Cleanup limitation

The temporary scratch folder is `D:\phoenix-target-overgraph\kammi-gateway-stage0-profile-scratch\run-01` (102 files, 1,370,879,701 bytes; no reparse points). The execution tool rejected the recursive deletion command as blocked by policy. The folder remains in place; no alternate deletion mechanism was used. The saved profile outputs contain metadata and hashes, not document or query bodies.

Machine-readable results and artifact hashes are in `STAGE0-REPEATED-REFRESH-RECEIPT-v01.json`.
