# CV-03 Exploratory Rescue Protocol V01

**Campaign:** MONOLITH-IV-G3C-CONVERGENCE-V01  
**Status:** Frozen before rescue-treatment execution  
**Classification:** Developmental, exploratory  
**Primary factorial:** CV-04A V01 remains unchanged

## Motivation and scope

The completed CV0–CV3 anatomy shows substantial reconstruction overhead in the compressed arms, while the clean native workload comparison preserves exact outputs but has material latency penalties on SCALE100K. This exploratory flight tests two narrow explanations: (1) whether raw array-of-structures layout itself contributes to traversal/consumer cost, and (2) whether separating exact pair reconstruction from its consumer in small reusable batches changes the diagnostic consumer's cost.

This is a directional engineering experiment, not a replacement timing schedule, qualification, or confirmatory claim. It does not alter the four frozen arms, the native timing data, the query schedule, score mathematics, or any contender configuration. No Slipstream behavior is included.

## Frozen source and profiles

Create `source-cv03-rescue-v01` as a byte-for-byte copy of the frozen `source-convergence` tree, then add only feature-gated diagnostic code and one diagnostic binary. The original tree and its clean timing executables remain unchanged. Use the original Cargo manifest/lock, release flags, and the same shared P2 base lineage. Set a separate D: target directory. Record the complete rescue-source, manifest, lock, compiler, feature, and executable hashes before timed observations.

Build four microbatch profiles matching CV0–CV3 exactly: raw/raw, raw/A1-P, Elias–Fano/raw, and Elias–Fano/A1-P. Build the raw split-stream layout control from the CV0 profile only. Clean timing features and retrieval behavior remain unchanged; all new methods are behind the existing diagnostic feature.

## CV-02D raw layout control

Construct a temporary structure-of-arrays view from the CV0 posting sequence: one `u32` document-ordinal stream, one `u32` exact IEEE-754 impact-bit stream, and a list-range directory. Preserve the original channel, term, posting order, multiplicity, and exact pairs. Do not compact, compress, or otherwise change either stream. Measure its construction and capacity separately; do not charge it to the persistent CV0 representation.

Compare raw interleaved `DensePosting { doc, impact }` traversal with the split view at four levels: identifier-only checksum, impact-bit-only checksum, paired-record checksum, and the same strict-greater-than max-pool consumer used in the original observatory. Alternate which layout runs first across six paired repetitions on each workload. Checksums must match exactly. Report the split temporary bytes and construction cost. This is a diagnostic layout control only, not a fifth production arm or a full native-query substitute.

## CV-03 bounded-pair reconstruction

For each frozen profile and each workload, compare a scalar fused reference (decode one exact pair, immediately apply the unchanged diagnostic consumer) with bounded pair reconstruction at widths 16, 32, 64, and 128. The batch contains separate document and impact-bit arrays, reconstructed in canonical channel/term/posting order, then consumed in that same order. Reuse the same preallocated buffers; no complete posting list is materialized. The consumer keeps the original `f32::from_bits(bits) * q`, strict `candidate > previous`, and assignment order. No floating-point reassociation is permitted.

Report all six measured durations per mode after one untimed warmup, paired output checksums, operations, logical buffer bytes (`8 * width`), actual buffer capacities, and timed-loop allocations (expected zero by construction; disclose if the implementation cannot establish this). Counterbalance scalar-first and batch-first order by repetition. Treat widths and arms as exploratory strata; do not select a favorable width and describe it as a confirmed rescue.

The diagnostic consumer is a deterministic max-pool kernel that exercises exact reconstruction, document-indexed scratch access, multiplication, comparison, and winner replacement. It is not the complete GENESIS grouped accumulator. The CV-04A clean native timing remains the only complete retrieval evidence in this campaign. Any apparent rescue is limited to this diagnostic operator until separately confirmed under a fresh frozen native workload protocol.

## Workloads, containment, and disposition

Use the frozen SCALE100K mixed seed-102 corpus and the same 101-section LONGPROSE V01 population. Do not add queries or populations. Run all builds and executions through the existing supervised Windows Job Object runner, on the established D: target/output/temp roots, without resetting cumulative accounting. Keep the existing 4-GiB process-group, 8-GiB disk-growth, 1-GiB diagnostic-output-growth, and 5,400-second cumulative ceilings. Preserve prior startup failures and do not repeat valid primary cells.

Acceptance for this exploratory instrument: source/build identity is recorded; each mode processes the same logical posting count; checksums are stable across repetitions and equal between scalar and batch variants; CV0 split checksums equal the interleaved reference; timing output preserves every repetition. Any violation is a failed or unresolved diagnostic result, not silently discarded. No minimum speedup is required.

