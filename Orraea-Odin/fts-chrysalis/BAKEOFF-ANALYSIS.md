# Chrysalis Odin · Bake-off analysis

**Disposition:** useful native implementation and bounded parity evidence; **do not replace the Rust incumbent yet**. Odin wins several ordered-scan and batch paths, while the Rust incumbent remains faster on point lookup and incremental mutation. This is an engineering comparison on synthetic integer keys, not a production qualification.

## Implementation delivered

The Odin candidate now has a suffix-minimized byte transducer, output-pushed `u64` map values, a base-relative sorted mutation overlay, no-op/cancel behavior, threshold rebuilds, atomic bulk insertion, sorted detached streams, four named search predicates, and a validated version-2 checkpoint. The builder recycles closed frontier nodes and arcs. Checkpoint corruption checks include topology, normalized outputs, overflow, correspondence bounds and a whole-checkpoint FNV-1a checksum. FNV is for accidental-corruption detection, not authentication.

The implementation is self-contained in Odin’s standard library. The Rust candidate is used as an unchanged path dependency. No Rust product source was modified.

## Verification

- Odin: **14/14 tests passed**. Coverage includes byte edge cases, map output pushing, overlays/rebuilds, bulk changes, checkpoint corruption/round-trip, independent randomized set and map oracles, and four readers synchronized with a writer performing repeated rebuilds.
- Rust incumbent: its full suite had previously passed **98/98 tests** on this checkout. The bake-off also rebuilt the release comparator against the same incumbent source path.
- Bake-off parity: **61 matched pairs** (12 scenarios × 5 repetitions plus one 200k capacity pair). Every pair matched count, checksum, final logical length and rebuild count. Stream/search correctness is also exercised by the Odin tests and inherited Rust suite.
- No memory samples were missing. Peak working set is an OS process peak covering setup through exit, not live heap attributed to the index.

## Reproducible bake-off

The repeated matrix used the same 50,000 eight-byte little-endian integer keys, fixed operation seeds and equivalent operations. Each sample ran in its own process; engine order alternated within each paired scenario. Timed operations excluded key-pool generation and prebuilt-base setup, except `build`, which includes insertion and automatic/final compaction. Each cell reports the median of five runs. “Odin/Rust” below is a ratio of those medians; values below 1 favor Odin.

| Workload | Rust median | Odin median | Odin/Rust | Max process peak Rust / Odin |
|---|---:|---:|---:|---:|
| Set build, 50k | 223.49 ms | 364.53 ms | 1.63× | 5.70 / 8.10 MiB |
| Set lookup, 500k | 44.03 ms | 79.69 ms | 1.81× | 6.05 / 7.95 MiB |
| Set mixed, 100k | 72.34 ms | 227.24 ms | 3.14× | 6.03 / 6.02 MiB |
| Map lookup, 500k | 55.87 ms | 90.66 ms | 1.62× | 5.82 / 7.63 MiB |
| Map mixed, 100k | 329.73 ms | 609.15 ms | 1.85× | 8.19 / 9.75 MiB |
| Prefix search, 100 calls | 8.30 ms | 2.92 ms | 0.35× | 5.69 / 8.09 MiB |
| Byte-substring search, 20 calls | 184.14 ms | 123.66 ms | 0.67× | 5.71 / 8.12 MiB |
| Match all, one result set | 25.16 ms | 7.80 ms | 0.31× | 8.14 / 8.11 MiB |
| Match none | 0.01 ms | 0.01 ms | 1.04× | 5.72 / 7.58 MiB |
| Full sorted stream, 50k | 15.83 ms | 6.40 ms | 0.40× | 5.69 / 8.10 MiB |
| Bulk insert, 4,096 keys | 2.44 ms | 0.76 ms | 0.31× | 5.72 / 8.12 MiB |
| Threshold-triggering rebuild insert | 49.30 ms | 30.59 ms | 0.62× | 5.77 / 8.09 MiB |

The match-none time is at the timer’s practical floor and should be read as equivalent for this fixture. Bulk timing ends when the batch is applied; the separately recorded finish medians were 500 ns for Rust and 100 ns for Odin, with no rebuild due at that point.

### Capacity diagnostic

One additional matched process pair built a 200,000-key set and then a 200,000-entry map sequentially. It verified 201 sampled map values and matching final counts, checksums and rebuild totals (42 combined). This is one observation, not a statistical comparison:

| Phase | Rust | Odin |
|---|---:|---:|
| Set construction | 1.969 s | 2.038 s |
| Map construction | 2.242 s | 2.048 s |
| Combined construction | 4.211 s | 4.086 s |
| Process peak working set | 7.41 MiB | 16.75 MiB |

The key family is unusually compressible consecutive integer IDs. It establishes that this candidate operated at the inherited 200k population for this fixture; it does not establish comparable performance for varied text keys or production populations.

## What the results say

Odin’s ordered scan, prefix/substring collection, stream, bulk and rebuild paths are promising. The sorted enumeration makes those workloads predictable and contiguous. The matched point-lookup and mutation results are not competitive yet: Odin is 1.6–1.8× slower for single-key lookups and about 1.9× slower for map mixed operations; the set mixed trace is 3.1× slower. The sorted overlay shifts entries on insertion/removal, a likely cost center for mutation-heavy traces. Do not infer causation solely from these timings; use profiling before changing the design.

The frontier-recycling and map-output-pushing changes reduced the earlier sampled Odin process peak substantially: the 50k map-lookup peak fell from about 36 MiB after frontier recycling alone to about 8 MiB after both changes; the first unoptimized builder sample was about 46 MiB. These are preserved development receipts, not a controlled isolated attribution experiment. In the final 200k diagnostic, Odin’s peak was still about 2.26× Rust’s.

The `base_bytes` fields intentionally are not presented as a direct size ratio. Rust reports serialized `fst` bytes; Odin reports allocated capacity of its runtime node and arc arrays. In the 200k sample those were 2,891/4,960 bytes for Rust set/map and 16,768/16,768 bytes for Odin set/map. Different encoding and allocation semantics make them descriptive only. Peak working set is the more comparable process-level measure here, but it includes input setup and does not isolate retained index memory.

## Boundaries and reproducibility notes

- Odin provides `Match_All`, `Match_None`, `Prefix` and byte `Substring`; it does **not** implement Rust’s generic arbitrary `fst::Automaton` interface.
- Odin’s checkpoint is a versioned owned serialization, not Rust `fst` bytes. Checkpoint serialization/restore latency was not compared because the Rust API checkpoint shares the FST in-process and clones its mutation buffer; those are different operations.
- The benchmark uses Rust’s accepted crate as a path dependency. Its isolated benchmark lock resolves Serde 1.0.230, while the incumbent crate lock uses 1.0.229. The hot traces do not call Serde; the difference is recorded rather than hidden.
- Both compilers used optimized builds, but Rust release and Odin `-o:speed` flags are not identical. No allocation profiler, CPU counter or cold-storage I/O measurement was used.
- Reader/writer coverage is a bounded correctness test, not a contention or throughput benchmark. Windows x64 only; mmap/pulse, external FST import and generic automaton search are outside this candidate.
- The successful 200k diagnostic and 256-byte-key test do not qualify 2 GiB maximum live heap or every possible key distribution. No production corpus was used.

## Artifacts

- Artifact manifest: `results/paired-20261217T030328Z/ARTIFACT-MANIFEST.json` (hashes the report, receipts, runner, benchmark binaries and documentation; the manifest file does not hash itself)
- Paired receipt: `results/paired-20261217T030328Z/BAKEOFF-RECEIPT.json`
- Receipt SHA-256: `5910c98bab3ec2e1fc17b46292dbbff08933859d688447d66164400bd07df8f1`
- Odin test receipt: `results/paired-20261217T030328Z/ODIN-TEST-RECEIPT.json` (SHA-256 `c43f44155938e7d0ac7bac5f3da1eab56ddd6804ec8d13cd665dd6b836b6f0b7`)
- Rust benchmark executable SHA-256: `10412a4da7e36dc1a49be85af2e7a29628607b8801312630ba6eebce521d625`
- Odin benchmark executable SHA-256: `9e06528f4a35bd6e21279e77e73c5882a048b7819c6c49e990ff3f0afaa71ac5`
- The receipt includes 56 source/configuration hashes, toolchain versions, workload samples, process peaks and both executable identities.

Measured on Windows x64, AMD Ryzen 7 5800X3D, 16 logical processors; Odin `dev-2026-12-nightly:709b1cf`, Rust/Cargo 1.96.0. Executables and Cargo targets were placed on C:.
