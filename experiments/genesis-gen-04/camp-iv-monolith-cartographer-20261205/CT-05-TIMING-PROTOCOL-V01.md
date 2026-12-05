# MONOLITH IV-G3B Cartographer — Native Timing Protocol V01

Status: frozen before Cartographer candidate timing.
Classification: developmental; descriptive comparisons only.

## Arms and isolation

- **CT0:** inherited compacted P2, raw internal `u32` document ordinals, raw impact bits.
- **CT1:** the same Q0 source and engine with channel-specific Elias–Fano document ordinals; CT1-S sequential cursor is the principal access path. Impacts, P2 positions, scoring, query plan, source mapping, and all other mechanisms remain unchanged.
- Timing builds omit access counters, census instrumentation, and detailed tracing. Diagnostic measurements are separate.
- CT2 is not in this timing protocol. It may be added only by an append-only amendment if CT-01 establishes a material native access responsibility unanswered by the principal EF treatment.

Before executing timing, a separate lock must bind CT0 and CT1 executable hashes, source/dependency hashes, compiler/profile, input hashes, and the clean-output identity checks. No candidate timing is inspected before that lock is recorded.

## SCALE100K mixed workload

- Deterministic generator, regime `scale100k_mixed`, seed 102, 100,000 documents.
- 160 measured queries and 32 warm-up queries; five lexical groups; candidate limit 150; menu depth 24; 24 items, 32,768 bytes, and 1,500 tokens.
- Six paired blocks. Same source/query seeds within each pair. Fixed order alternates by block: CT0→CT1, CT1→CT0, then repeats this two-block cycle. No outcome-dependent ordering or repetition.
- Retain each per-query latency vector, p50/p95/p99, output fingerprint, first-32 ranked-candidate fingerprint, construction and capacity-compaction times, and paired ratios.

## LONGPROSE developmental workload

- Frozen V01 input files and source-bound hashes from the foundation preflight; expected 101 sections and 36 queries.
- Preserve query text/order and the existing plan: limit 150, menu depth 24, 24 items, 32,768 bytes, and 1,500 tokens.
- One full warm-up pass, then five measured repeats of the fixed 36 queries (180 executions) per arm per block.
- Six paired blocks using the same alternating CT0/CT1 order. Preserve query and result fingerprints, per-block percentiles, paired ratios, and failures.
- This is the exposed development workload; no protected material is accessed.

## Frozen interpretation

Inherited practical latency margins relative to CT0 are p50 ≤1.10×, p95 ≤1.10×, and p99 ≤1.20×. Report all six paired block ratios and their median/range; these are not inferential guarantees. If block variability prevents a stable conclusion, report latency as unresolved. No post-outcome repeats or workload changes.

Report CT1 relative to CT0 for all percentiles. A memory result is evaluated separately from latency. The 75% realization of the offline identifier-saving model is a preferred objective, not an acceptance gate: modeled document-ID saving 16,574,744 B; 75% is 12,431,058 B; conditional complete CT1 retained allocation is 91,323,034 B from the inherited CT0 value. Use compatible contemporaneous CT0/CT1 allocator-live measurements for the actual comparison.

Clean timing excludes construction and cold activation. Those costs are reported separately. Output fingerprints must agree exactly with CT0 for every paired run before timing summaries are treated as valid. Any mismatch invalidates the affected result and is preserved as a failed attempt.

This protocol authorizes neither CT2 nor a combined numerical/document-ID treatment, larger ATLAS populations, cloud use, production integration, or merging into REFINERY.
