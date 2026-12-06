# incremental-fst · Production contract (CHRYSALIS first flight, v0.1.0)

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-07 · Date: 2026-12-06
Status: release candidate. Terminal disposition: CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED, within the restriction in §1 (`FIRST-FLIGHT-TERMINAL-DISPOSITION.json`). Adoption is the owner's decision. The decisions in §9 are not yet recorded.
Identities, package locations and hashes: `FIRST-FLIGHT-RELEASE-MANIFEST.json`. Evidence: `FIRST-FLIGHT-VERIFICATION-RECEIPTS.json`, `receipts/`.

This contract replaces the FFQ-06 draft (`FFQ-06-OPERATING-CONTRACT-V01.md`) for release. That draft stays on record unchanged.

## 1. Scope

| Item | Contract |
|---|---|
| Crate | `incremental-fst` 0.1.0, local only, `publish = false` |
| Platform | Windows x86-64. This is the only tested platform |
| Compiler | Rust 1.96.0, pinned in `rust-toolchain.toml`. The crate declares `rust-version = "1.96.0"`. Older compilers are out of contract |
| Feature set | `default` (`serde`). `mmap` and `pulse` are outside the contract (§8) |
| Dependencies | `fst` 0.4 (required); `serde` 1 with derives (default feature, for the buffer types); `memmap2` 0.9 (`mmap` only). `serde_json` is a dev-dependency used by the tests. The consumer chooses its own serialiser for saved buffers. The lockfile pins all of them. The RustSec advisory check is clean (`receipts/ff07-advisory-cargo-audit-v01.json`) |

## 2. Cardinality and size

| Item | Contract | Measured (frozen run) |
|---|---|---|
| Base keys | up to 200,000 | measured at 200,000 in every performance run |
| Logical keys | up to 200,000 | W0 reached 600,000 with no error (peak heap 55.7 MiB). Above 200,000 is outside the envelope |
| Key length | up to 256 bytes. Longer keys are the consumer's rule to refuse | correct to 65,536 bytes (FFQ-02 suite) |
| Bulk call | up to 4,096 keys | measured at 4,096 |
| Heap ceiling | 2 GiB | largest peak 55.7 MiB |

## 3. Concurrency

| Item | Contract | Measured |
|---|---|---|
| Writers | one active writer is recommended. Several writers are safe, but mutations are serialised (decision D-2) | four concurrent writers lost no updates |
| Readers | up to four concurrent | four readers saw only prefix-consistent snapshots and checkpoints during writes |
| Streams | a stream holds no lock. It holds about 32 bytes per buffered entry at the time it is created | 31.9 to 32.1 bytes per entry |
| Searches | a full-range search holds the shared lock for its run and blocks writers for that time (decision D-3) | about 210 ms at 200,000 keys |

## 4. Performance

Base 200,000, Windows x86-64, release profile, one process per measurement. Full detail and the workload table: `FIRST-FLIGHT-PERFORMANCE-ATLAS.md`.

| Target | Threshold | Frozen result | Verdict |
|---|---|---|---|
| T-MEM | peak live heap ≤ 2 GiB | ≤ 55.7 MiB | pass |
| T-LAT | p99 non-rebuild mutation ≤ 1 ms | 24.8 µs | pass |
| T-PAUSE | max rebuild-triggering mutation ≤ 2.0 s | 1,077 ms | pass |
| T-BULK | 4,096-key `bulk_insert`: median ≤ 50 ms, max ≤ 100 ms | median 8.4 ms, max 14.3 ms | pass |
| T-SUST | 30 minutes: zero errors, end live ≤ 1.10 × minute 5, end throughput ≥ 0.80 × minute 5 | 0 errors; live ratio 1.000; throughput ratio 0.966 | pass |
| T-WL | W0 to W5 throughput | reported (7,097 to 1,531,010 ops/s by workload) | recorded |

The bulk figures are for `bulk_insert` alone. After each bulk batch the caller should call `finish_bulk_operations_and_rebuild_if_needed`. That call is a rebuild. Its measured maximum was 1,336 ms (decision D-1).

## 5. Residue and rebuild policy

| Item | Contract |
|---|---|
| Rebuild policy (retained P0) | additions: rebuild at 10,000 live pending additions. Deletions: rebuild when tombstones reach 0.3 of persisted entries. No minimum interval. Compaction: arena compacts above a 4,096-byte floor when more than half is dead |
| Tombstone residue | below 3/7 of the live count under the 0.3 deletion ratio. About 85,714 at 200,000 keys. W5 peaked at 80,000 (decision D-6) |
| Pending additions | below 10,000 live entries |

## 6. Persistence and integrity

The crate writes nothing. Persistence belongs to the consumer.

| Item | Contract |
|---|---|
| Save | `checkpoint.base_bytes()`, a digest of those bytes chosen by the consumer, and the buffer serialised with the consumer's serde serialiser (from `checkpoint.buffer()`; the smoke test uses `serde_json`, which the crate lists only as a dev-dependency). Store all three together and atomically |
| Restore | verify the digest before any byte is used. Then `IncrementalFstSet::from_data(Some(base), Some(FstConfigOptions::new().with_initial_buffer(buffer)))`. The map equivalent uses `with_initial_map_buffer` |
| Digest | required before every restore. The smoke test uses CRC-32 for corruption detection only |
| External FST files | not qualified. `from_data` checks only the FST header, so a damaged body can panic when read (residual R-F14) |
| Durability and interruption | consumer responsibility (R-DUR) |
| Checkpoints | point-in-time and coherent under concurrent writes |

## 7. Failure behaviour

| Item | Contract |
|---|---|
| Returned error | the mutation made no change. This includes a rebuild that fails. Tested by the rollback and arena-refusal suites |
| Panic | outside the no-change guarantee. Only a damaged base can cause it, and the digest rule excludes that (R-PANIC) |
| Invalid configuration | returned as `InvalidConfig` |
| Arena limit | returned as `ArenaLimitExceeded`, with no change. Tested at a lowered limit |
| Unsafe code | none in the qualified build. `forbid(unsafe_code)` is enforced unless `mmap` is enabled |

## 8. Outside the contract

- The `mmap` feature and its `unsafe` constructors, the `pulse` experiment feature, and external FST import.
- Platforms other than Windows x86-64, and compilers other than 1.96.0.
- Process working set, page-file use, cold start, and multi-host behaviour. None was measured (see `FIRST-FLIGHT-RESIDUAL-LEDGER.md` §D).
- Arena limits at full 2³² size. Refusal is tested with a lowered limit, and the envelope is far below the real limit.

## 9. Decisions and approvals that remain open

Owner decisions (recorded in the handoff, not here):

- **D-1** Require `finish_bulk_operations_and_rebuild_if_needed` after each bulk batch, or accept the no-finish arm.
- **D-2** Accept "one writer" as a recommendation, or require the consumer to enforce it.
- **D-3** Accept full-range search blocking, or forbid full-range searches while writers are active.
- **D-4** Accept a rebuild pause of up to about 1.3 s as the operating figure.
- **D-5** Accept the sustained run as passing, or require a repeat with host-load capture.
- **D-6** Accept the 3/7 residue bound as the qualified limit.
- **D-7** Accept the 23 baseline formatting hunks, or require a formatting commit.

Approvals:

- **A-1** Closed. With the owner's permission, cargo-audit 0.23.0 ran against `Cargo.lock`: 0 vulnerabilities, 0 warnings, 0 yanked crates (`receipts/ff07-advisory-cargo-audit-v01.json`). Re-run when the lockfile changes or before adoption. The earlier GitHub advisory lookup (`receipts/ff07-advisory-github-db-v01.json`) is supplementary.

Closed in this release: the declared minimum compiler (see §1), T-BULK, and the sustained throughput margin.
