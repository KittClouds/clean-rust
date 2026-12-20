# CV-04A · Clean Timing Protocol V01

Status: protocol frozen before any clean candidate timing results were inspected.
Campaign: MONOLITH IV-G3C Convergence, developmental research.

## Arms and controlled features

All arms use the same isolated Convergence source tree, Rust release profile, dependency lock, P2 positional store, DirectDenseScratch execution, V3-A/B retrieval profile, query plan, exact-capacity compaction, corpus and query schedule. `idx_p2_quicksilver`, `qs_access_counters`, timer/counter features, `ig01m_instrument`, and Slipstream are disabled in clean timing builds.

| Arm | Document identities | Impact values | Features |
| --- | --- | --- | --- |
| CV0 | Raw internal ordinals | Raw exact `f32` bits | `idx_p2` |
| CV1 | Raw internal ordinals | A1-P exact palettes | `idx_p2,idx_p2_alchemist` |
| CV2 | Elias-Fano where specified by CT1 | Raw exact `f32` bits | `ct1_ef` |
| CV3 | Elias-Fano where specified by CT1 | A1-P exact palettes | `ct1_ef,idx_p2_alchemist` |

CV2/CV3 retain raw internal ordinals for alias, morph, and compound channels, as specified by CT1; lexical and stem channels use Elias-Fano. Positional information, external identities, scoring order, menu/packing contract, supported domain and refusal behavior are common. CV3 is a new composition in the isolated tree and must pass the same exact qualification before timing.

## Workloads and samples

* SCALE100K mixed seed 102: deterministic 100,000-document, 64-token corpus; a fixed 160-query schedule derived from that corpus with the frozen five-term query generator and seed 102. Warm the first 32 schedule queries, then measure all 160 in the same order (the 32 warmup queries are therefore repeated in the measured phase). The same query IDs, texts, and order repeat across arms and blocks.
* LONGPROSE: frozen 101-section corpus and 36 frozen unique queries. Run one complete warmup pass over the 36 queries, then five measured passes in fixed query order (180 measured query rows per invocation). Query text is not written to result files; stable public query IDs and query-text SHA-256 digests are recorded.

The invocation design is six complete blocks per workload, each containing CV0–CV3, for 48 total principal invocations. Each invocation constructs the engine, applies the same exact-capacity treatment, creates reusable query workspace, warms up, then records per-query latency and exact output fingerprints. Construction and warmup durations are reported separately from measured query latency.

## Counterbalanced arm order

Use these orders as written; do not change them after observing timing:

| Block | Order |
| --- | --- |
| 1 | CV0, CV1, CV2, CV3 |
| 2 | CV1, CV2, CV3, CV0 |
| 3 | CV2, CV3, CV0, CV1 |
| 4 | CV3, CV0, CV1, CV2 |
| 5 | CV0, CV1, CV2, CV3 |
| 6 | CV2, CV3, CV0, CV1 |

This is near-balanced, not perfectly balanced: the repeated first and third rotations give some arm/order cells one additional observation. Preserve actual start/end time, host load snapshot, power mode if observable, and any interruptions; do not pin affinity or alter system settings.

## Required output and comparisons

Write one append-only result file per invocation with, for every measured row: block, arm, workload, query ID, pass index, query digest, latency in nanoseconds, status, candidate/menu/packed IDs, and a deterministic result fingerprint. Retain a query-level output digest and the exact build/source/lock/configuration identities. Failed or mismatched invocations remain preserved and are excluded from paired economic comparisons.

Report absolute p50/p95/p99, query-paired and block-paired ratios against CV0, per-query differences, block variation, construction/compaction costs and sample limitations. Compute the identity × impact factorial interaction only on matching query IDs and blocks. Do not treat repeated queries as independent samples or infer a universal latency penalty.

Preferred latency screens are CVx/CV0 ≤1.10 at p50, ≤1.10 at p95, and ≤1.20 at p99. Missing a screen retains an exact memory-specialized candidate as a measured trade-off; it does not invalidate exactness.

## Execution gate

Before the first clean timing invocation, create and hash a separate execution-binding receipt naming the final common source-tree digest, Cargo lock digest, compiler version, and four per-arm executable SHA-256 values. The receipt must confirm all four golden and ordered-record qualifications, successful allocator controls, and zero diagnostic feature flags in timing binaries. No timing result may be used to choose or revise this protocol.

Clean timing must run through the campaign's supervised runner under the cumulative resource envelope. No additional repetitions may be added after outcome inspection. Conditional CV4, CV0-S, or CV-03 rescue has a separate scope and cannot be folded into these 48 runs.
