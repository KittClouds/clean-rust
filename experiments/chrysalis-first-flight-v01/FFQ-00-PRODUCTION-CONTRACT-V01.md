# FFQ-00 · Production contract (draft)

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-00 · Date: 2026-12-06
Status: **draft, provisional.** Every item marked *to verify* is a claim the later work packages must test before the contract can be accepted. Nothing here is a release decision.

## 1. Responsibility

Mutable lexical dictionary, two containers, sharing one engine:

- **`IncrementalFstSet`**: exact membership, insert, remove, bulk ingest, cardinality, ordered enumeration (stream), supported automaton search, consolidation (`force_rebuild`, `finish_bulk_operations_and_rebuild_if_needed`), checkpoint and restore.
- **`IncrementalFstMap`**: exact get, insert and value replacement, remove, bulk ingest, cardinality, ordered enumeration, supported automaton search, consolidation, checkpoint and restore. Values are `u64`.

**Crate guarantees** (stated in `src/lib.rs`, to verify in FFQ-01 to FFQ-03):

- Atomic mutations: a call either takes full effect or returns an error with no change, including when a triggered rebuild fails.
- Coherent checkpoints: base, buffer and revision captured together.
- Checked restore: a restored buffer is validated before use.
- Checked addressing: arena offsets never exceed `u32`; exhaustion is an error.
- Non-blocking streams: a stream snapshots the state when created and holds no lock (*to verify: lock behaviour in FFQ-03*).

**Consumer responsibilities:**

- Supplying keys of the admitted domain and length.
- Keeping the crate's checkpoints in the consumer's own durable storage; the crate does no file I/O for the container state (*the file-based constructors are a documented exception; see §4 D-03*).
- Serialising writers (one active writer; see §5).

## 2. Public API inventory

Enumerated from `src/set/mod.rs` and `src/map/mod.rs` on the starting commit. Every method below is `pub`.

| Method | Returns | Notes to verify |
|---|---|---|
| `new(Option<FstConfigOptions>)` | `Result<Self>` | Config validation errors |
| `from_data(…)` | `Result<Self>` | Header-only validation (F14). See D-03 |
| `from_checkpoint(…)` | `Result<Self>` | Restore validation (FFQ-02) |
| `from_persisted_file(…)` | `Result<Self>` | Copies the file; no unsafe contract |
| `from_persisted_mmap(…)` | `unsafe fn`, `Result<Self>` | Unsafe contract. See D-04 |
| `insert` / `insert(key, value)` (map) | `Result<FstMutationResult>` | Key length admission (FFQ-02) |
| `remove` | `Result<FstMutationResult>` | |
| `bulk_insert` | `Result<FstMutationResult>` | Partial-application behaviour (FFQ-01) |
| `finish_bulk_operations_and_rebuild_if_needed` | `Result<FstMutationResult>` | Failed finish after committed bulk calls (FFQ-01) |
| `force_rebuild` | `Result<FstMutationResult>` | |
| `contains` / `get` / `contains_key` | `Result<bool>` / `Result<Option<u64>>` | |
| `len` / `is_empty` | `Result<usize>` / `Result<bool>` | Incremental cardinality (to verify against brute force, FFQ-01) |
| `stream` | `Result<MergedSetStream>` / `Result<MergedMapStream>` | Snapshot semantics (FFQ-03) |
| `search(aut)` | `Result<Vec<…>>` | Automaton semantics (FFQ-01 §14) |
| `checkpoint` | `SetCheckpoint` / `MapCheckpoint` | Infallible by signature. Coherence (FFQ-02) |
| `persisted_fst_as_bytes` | `Vec<u8>` | Exposes internals. Scope decision in D-05 |
| `buffers_snapshot` | snapshot type | Diagnostic |
| `get_metrics` | `Result<FstMetricsSnapshot>` | Diagnostic |
| `pulse_stats`, `pulse_counters` | pulse types | Pulse-gated. Not in the shipping configuration |

**Low-level types.** `CompactArenaSet` and `CompactArenaMap` are public. Their `insert` and `remove` panic on arena exhaustion, and each documents that under `# Panics`. Each has a fallible `try_insert` / `try_remove`. Decision D-06: the panicking methods keep their documented contract; the supported production path is the container API, which returns `Result`. The contract is accepted only if FFQ-02 confirms that no container method reaches a panic on malformed caller input.

**Panic inventory on non-test code (starting commit).** `expect("arena stays within u32 addressing")` in the `CompactArena*` `insert` / `remove` (four sites, all documented); `assert!` in two pulse-gated builders in `types.rs` (outside the shipping configuration). No other `panic!`, `unwrap`, or `expect` in non-test source (search performed in FFQ-00).

## 3. Configuration contract (recommended production)

| Option | Recommended | Basis |
|---|---|---|
| Rebuild on additions | 10,000 (default) | Retained P0 setting |
| Rebuild on deletions | 0.3 (default) | Retained P0 setting |
| Minimum rebuild interval | **Not set. Outside the recommended configuration** | Directive §10 allows this option when it is not verified. Verification is not planned in FF |
| Arena compaction | Production rule (floor 4,096; dead strictly > half) | Retained P0 setting |
| Pulse instrumentation | **Off** (`pulse` feature not enabled) | Directive §10 |
| Features | `default-features = false`, `serde` enabled for checkpoint serialisation. `mmap` not enabled (D-04) | Provisional. Finalised in FFQ-05 |
| Persistence mode | Consumer-owned bytes from `checkpoint()`; `from_checkpoint` for restore | D-03 |
| Concurrency | One active writer; up to four readers (directive §8). To verify in FFQ-03 | |

## 4. Provisional decisions

| ID | Decision | Reason | Test that can overturn it |
|---|---|---|---|
| D-01 | Retained policy is P0 with the settings in §3 | Pulse disposition `PULSE_PARTIAL`; only policy passing the latency gate | FFQ-04 (absolute targets, pending residue) |
| D-02 | Pulse instrumentation is excluded from the shipping configuration | Directive §10; it is off by default already | none needed |
| D-03 | Production persistence admits only checkpoints this crate produced, plus owned bytes it validates. External raw FST import is **not qualified** unless FFQ-02 validates it fully | F14: `from_data` checks the header only | FFQ-02 |
| D-04 | The `mmap` feature and its `unsafe` constructors are not in the recommended configuration. `from_persisted_file` is the supported file path | Unsafe contract cannot be enforced from inside the crate (a mapped file can change under the process) | FFQ-02 (safety review) |
| D-05 | `persisted_fst_as_bytes` remains a diagnostic accessor, not a persistence path | It exposes internal representation | FFQ-02 |
| D-06 | Panicking arena methods keep their documented contract; container methods return `Result` | Documented, with fallible alternatives | FFQ-02 malformed-input tests |

## 5. Operating envelope (directive §8, initial targets)

| Responsibility | Initial target | Pulse evidence at the same point | Status |
|---|---|---|---|
| Persisted base cardinality | up to 200,000 | Measured to 200,000 (Pulse) | Consistent |
| Logical dictionary cardinality | up to 200,000 | Measured to 200,000 (Pulse) | Consistent |
| Maximum key length | 256 bytes | **Pulse measured 8–16 bytes only** | **Not yet measured.** FFQ-04 |
| Key representation | arbitrary bytes in the admitted domain | Pulse: lowercase ASCII only | **Not yet measured.** FFQ-01 and FFQ-04 |
| Text coverage | ASCII, UTF-8, multilingual, mixed length | Not measured | **Not yet measured.** FFQ-01 |
| Map values | full `u64` | Replication only, not measured under Pulse | **Not yet measured.** FFQ-01 |
| Bulk ingestion | up to 4,096 operations per call | Not exercised by Pulse | **Not yet measured.** FFQ-01, FFQ-04 |
| Writers | one active writer | Single-threaded harness | **Not yet measured.** FFQ-03 |
| Readers | up to four | Not measured | **Not yet measured.** FFQ-03 |
| Retained snapshots | up to two | Not measured | **Not yet measured.** FFQ-03 |
| Memory budget | 2 GiB process ceiling | Sampled peaks up to 166.6 MB (Pulse) | Consistent. Measure the shipping configuration in FFQ-04 |
| Platform | Windows x86-64 MSVC | Pulse ran on this platform | Consistent |

The initial targets are the directive's. They are not yet adjusted. Any adjustment must be made, and explained, before FFQ-04 authoritative measurements.

## 6. Residual risks carried into FFQ-01

1. Bulk and partial-application behaviour is entirely unmeasured. It is the first correctness priority.
2. Key length 256 bytes and arbitrary byte keys have no evidence yet.
3. The `unsafe` mmap path and external FST import are both outside the qualified surface until FFQ-02 decides them.
