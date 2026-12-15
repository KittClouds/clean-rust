# FFQ-04 · Absolute targets (set before measurement)

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-04 · Date: 2026-12-06
Status: targets committed **before** the first FFQ-04 measurement. Changing a threshold after this commit must be recorded as a new dated amendment with its reason. It must not be silent.

## 1. Basis

- Operating envelope (FFQ-00 contract §5): base and logical cardinality up to 200,000; keys up to 256 bytes; bulk up to 4,096 per call; memory ceiling 2 GiB; Windows x86-64.
- Retained policy P0 (contract §3): additions 10,000, deletions ratio 0.3, no minimum interval, production compaction.
- Pulse observations at base 200,000 (for context, not as targets): P0 rebuild pauses 0.3 to 1.1 s; W5 leaves about 80,000 pending tombstones under ratio 0.30.

The directive's envelope gives cardinalities and a memory ceiling. It gives no latency or throughput numbers. The thresholds in section 2 are therefore **proposed by FFQ-04**, and the owner may revise them. The measurement harness, not the result, fixes what is measured.

## 2. Targets

| ID | Quantity | Threshold | Basis |
|---|---|---|---|
| T-MEM | Peak live heap during each workload at base 200,000 | ≤ 2 GiB | Envelope ceiling. The counting allocator measures heap, not process working set. |
| T-LAT | p99 latency of a mutation that does not trigger a rebuild, at base 200,000 | ≤ 1 ms | Proposed. Interactive-update budget for a single key. |
| T-PAUSE | Maximum latency of a mutation that triggers a rebuild, at base 200,000 | ≤ 2.0 s | Proposed. The Pulse maximum was 1.1 s, so this is a 1.8× margin. It is a decision, not a fitted value. |
| T-BULK | Median and maximum latency of `bulk_insert` with 4,096 keys, at base 200,000 | median ≤ 50 ms, maximum ≤ 100 ms | Proposed. About 12 µs per key. |
| T-WL | Throughput of each workload W0 to W5 at base 200,000 | reported, no threshold | Measured for the record and for regression baselining. |
| T-SUST | 30-minute mixed run at base 200,000 | zero errors; live heap at the end ≤ 1.10 × live heap at minute 5; minute throughput at the end ≥ 0.80 × minute 5 | Proposed. Detects leaks and slow decay. |
| T-REG | Future regression | ±20% on T-WL throughput and T-PAUSE, relative to this run's baseline | Acceptance rule for later changes. |

## 3. Method

- Release profile. Single process per measurement. Keys are lowercase ASCII, 8 to 32 bytes, from a fixed-seed SplitMix64 generator.
- Workload semantics follow the Pulse definitions (W0 growth, W1 redundancy, W2 transience, W3 revision, W4 retrieval at 90% reads, W5 phase shift). The generator here is **not** the Pulse trace generator. Its output is not compared with Pulse traces.
- Heap is measured with a counting global allocator inside the measurement binary. Its peak is reset at the start of each workload.
- Latency is measured per call with `std::time::Instant`. Rebuild-triggering calls are identified from `FstChangeType::FstRebuilt`, not inferred from timing.
- The 30-minute run starts only after the other measurements have finished, on an otherwise idle machine. No cargo build runs during it.

## 4. What these targets do not cover

- Process working set and page-file use. The counting allocator reports heap only.
- Cold start and first-build time of the base from scratch on a cold cache.
- Reader contention, which is FFQ-03 §3 and is reported there.
