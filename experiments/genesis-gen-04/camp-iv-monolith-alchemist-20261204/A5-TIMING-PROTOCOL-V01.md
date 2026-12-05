# A5 Timing Protocol V01 — frozen before the clean paired series

Classification: developmental engineering measurement. No inferential or release-qualified claim is made.

## Frozen workload and procedure

- SCALE100K mixed, seed 102, 100,000 documents, 64 tokens per document.
- Query generator and corpus generator match `idx_anatomy.rs`; 160 fixed queries per block, five query terms, same candidate cap 150, menu depth 24, and 24-item / 32-KiB / 1,500-token packing budget.
- Warm the first 32 queries, then time 160 complete `GenEngine::run` calls with telemetry disabled. Each run builds the same corpus/index and applies the same exact-capacity compaction; build time is reported separately from query latency.
- Six paired blocks. Each block uses the same seed and query order for P2 and A1-P. Alternate launch order: P2 then A1-P on odd blocks; A1-P then P2 on even blocks.
- Preserve each process result, per-query latency vector, completion digest, and first-32 ranked-candidate digest. Any digest mismatch invalidates the parity comparison for that block.
- Report per-block p50/p95/p99 and paired ratios; summarize medians across six blocks. Keep all raw observations. Do not add or remove queries after inspecting results.

## Practical latency margin

For general-purpose continued consideration, the A1-P candidate should have median paired p50 and p95 ratios no greater than 1.10 and median paired p99 ratio no greater than 1.20 versus compacted P2. These are engineering decision margins, not statistical tests. A candidate exceeding a margin may still be reported as memory-specialized, but must be labeled with the measured access trade-off rather than described as generally superior.

## Prior diagnostic pilot disclosure

One single-block timing pilot preceded this frozen protocol and is development-only: P2 p50/p95/p99 were 4.464/8.091/9.809 ms; A1-P was 6.514/16.105/19.576 ms. The pilot's ranked-candidate and output digests matched. Because the protocol had not yet been frozen and this was one pair only, these numbers are not part of the six-block series. They motivated a decoder implementation optimization that preserves the selected A1-P on-disk/in-memory byte format; they did not change codec-family selection. The pilot artifacts and results remain preserved.
