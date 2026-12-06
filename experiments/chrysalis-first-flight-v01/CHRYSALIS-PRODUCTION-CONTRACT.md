# incremental-fst · Production contract (CHRYSALIS first flight, v0.1.0)

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-07 · Closeout: 2026-12-06
Status: **accepted for adoption within this contract** by owner acceptance (`FIRST-FLIGHT-OWNER-ACCEPTANCE.md`). Terminal disposition: `CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED`. Adoption is subject to the dependency advisory recheck (§9).
Identities, package locations and hashes: `FIRST-FLIGHT-RELEASE-MANIFEST.json`. Evidence: `FIRST-FLIGHT-VERIFICATION-RECEIPTS.json`, `receipts/`.

This contract replaces the FFQ-06 draft (`FFQ-06-OPERATING-CONTRACT-V01.md`) for release. That draft stays on record unchanged.

## 1. Scope

| Item | Contract |
|---|---|
| Crate | `incremental-fst` 0.1.0, local only, `publish = false` |
| Platform | Windows x86-64. This is the only tested platform |
| Compiler | Rust 1.96.0, pinned in `rust-toolchain.toml`. The crate declares `rust-version = "1.96.0"`. Older compilers are out of contract |
| Feature set | `default` (`serde`). `mmap` and `pulse` are outside the contract (§8) |
| Dependencies | `fst` 0.4 (required); `serde` 1 with derives (default feature, for the buffer types); `memmap2` 0.9 (`mmap` only). `serde_json` is a dev-dependency used by the tests. The consumer chooses its own serialiser for saved buffers. The lockfile pins all of them. The RustSec advisory check is clean on the locked set (`receipts/ff07-advisory-cargo-audit-v01.json`), and is repeated before adoption (§9) |

## 2. Cardinality and size

| Item | Contract | Measured (frozen run) |
|---|---|---|
| Base keys | up to 200,000 | measured at 200,000 in every performance run |
| Logical keys | up to 200,000 | W0 reached 600,000 with no error (peak heap 55.7 MiB). Above 200,000 is outside the envelope |
| Key length | up to 256 bytes. Longer keys are the consumer's rule to refuse | correct to 65,536 bytes (FFQ-02 suite) |
| Bulk call | up to 4,096 keys, each followed by the finish call (§4, D-1) | measured at 4,096 |
| Heap ceiling | 2 GiB | largest peak 55.7 MiB |

## 3. Concurrency and search

| Item | Contract | Measured |
|---|---|---|
| Mutation ownership | **Serialised at the consumer boundary (owner decision D-2).** The consumer must allow only one mutating caller at a time. The crate serialises mutations internally, and several writers lost no updates in testing | four concurrent writers lost no updates |
| Readers | up to four concurrent | four readers saw only prefix-consistent snapshots and checkpoints during writes |
| Streams | a stream holds no lock. It holds about 32 bytes per buffered entry at the time it is created | 31.9 to 32.1 bytes per entry |
| Full-range search | **Accepted with measured blocking (owner decision D-3).** A full-range search holds the shared lock for its run and blocks writers for that time. Operational implications: schedule full-range searches outside mutation-heavy windows, and prefer bounded or prefix searches where they answer the question | about 210 ms at 200,000 keys. Prefix search 0.21 to 0.39 ms with 302 hits |

## 4. Performance and pauses

Base 200,000, Windows x86-64, release profile, one process per measurement. Full detail and the workload table: `FIRST-FLIGHT-PERFORMANCE-ATLAS.md`.

| Target | Threshold | Frozen result | Verdict |
|---|---|---|---|
| T-MEM | peak live heap ≤ 2 GiB | ≤ 55.7 MiB | pass |
| T-LAT | p99 non-rebuild mutation ≤ 1 ms | 24.8 µs | pass |
| T-PAUSE | max rebuild-triggering mutation ≤ 2.0 s | 1,077 ms | pass |
| T-BULK | 4,096-key `bulk_insert`: median ≤ 50 ms, max ≤ 100 ms | median 8.4 ms, max 14.3 ms | pass |
| T-SUST | 30 minutes: zero errors, end live ≤ 1.10 × minute 5, end throughput ≥ 0.80 × minute 5 | 0 errors; live ratio 1.000; throughput ratio 0.966 | pass |
| T-WL | W0 to W5 throughput | reported (7,097 to 1,531,010 ops/s by workload) | recorded |

**Bulk finish (owner decision D-1).** After each completed bulk batch the caller **must** call `finish_bulk_operations_and_rebuild_if_needed`. That call is a rebuild. Its measured maximum was 1,336 ms. The T-BULK figures are for `bulk_insert` alone.

**Pauses (owner decision D-4).** The qualified operating contract accepts the observed synchronous pauses: rebuild-triggering mutations up to 1,077 ms, and bulk-finish calls up to 1,336 ms, on the qualification host and envelope. These are measured observations. They are **not universal latency guarantees**.

**Sustained operation (owner decision D-5).** The 30-minute qualification run is accepted as completed. No repeat run is required. The FFQ-04 late decline was not reproduced; its cause is unestablished and recorded in the ledger.

## 5. Residue and rebuild policy

| Item | Contract |
|---|---|
| Rebuild policy (retained P0) | additions: rebuild at 10,000 live pending additions. Deletions: rebuild when tombstones reach 0.3 of persisted entries. No minimum interval. Compaction: arena compacts above a 4,096-byte floor when more than half is dead |
| Tombstone residue | **Accepted under retained P0, subject to successful consolidation checks (owner decision D-6).** Below 3/7 of the live count under the 0.3 deletion ratio: about 85,714 at 200,000 keys. Peak observed 80,000 (W5) |
| Pending additions | below 10,000 live entries |

## 6. Persistence and integrity

The crate writes nothing. Persistence belongs to the consumer.

| Item | Contract |
|---|---|
| Save | `checkpoint.base_bytes()`, a digest of those bytes chosen by the consumer, and the buffer serialised with the consumer's serde serialiser (from `checkpoint.buffer()`; the smoke test uses `serde_json`, which the crate lists only as a dev-dependency). Store all three together and atomically |
| Restore | verify the digest before any byte is used. Then `IncrementalFstSet::from_data(Some(base), Some(FstConfigOptions::new().with_initial_buffer(buffer)))`. The map equivalent uses `with_initial_map_buffer` |
| Digest | required before every restore. The smoke test uses CRC-32, which detects corruption only, not tampering. Choose a digest that matches the threat |
| Trusted persisted representations | **Required (owner acceptance).** Only bytes produced by this crate and verified by the digest may be restored. External FST files are not qualified. `from_data` checks only the FST header, so a damaged body can panic when read (R-F14) |
| Coherent checkpoint pairing | **Required (owner acceptance).** The base bytes and the buffer must come from the same checkpoint. Store them together atomically, and restore them together. Do not pair a base from one checkpoint with a buffer from another |
| Durability and interruption | **Consumer responsibility (owner acceptance; R-DUR).** |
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
- Formatting: `cargo fmt --check` reports 23 hunks in inherited baseline lines. They are accepted and unchanged (owner decision D-7).

## 9. Owner decisions and release conditions

Owner decisions, resolved by owner acceptance (full text and interpretation in `FIRST-FLIGHT-OWNER-ACCEPTANCE.md`):

- **D-1** Finish call required after each completed bulk batch (§4).
- **D-2** Serialised mutation ownership required at the consumer boundary (§3).
- **D-3** Full-range search blocking accepted and documented (§3).
- **D-4** Observed synchronous rebuild and bulk-finish pauses accepted within this contract, not as latency guarantees (§4).
- **D-5** Sustained-operation qualification accepted; no repeat run (§4).
- **D-6** Tombstone residue under retained P0 accepted, subject to successful consolidation checks (§5). The checks are read as the FF-G9 retained-policy checks; the candidate's 98-of-98 test run is the record of them.
- **D-7** Inherited formatting discrepancies accepted; qualified source not modified (§8).

Release conditions:

- **Advisory recheck before adoption.** Completed 2026-12-06 on `Cargo.lock` at `e19c5d36`, RustSec commit `7720381b`: 0 vulnerabilities, 0 warnings, 0 yanked crates. Repeat it immediately before any adoption made later, and after any lockfile change. This is the approval A-1 record in `receipts/ff07-advisory-cargo-audit-v01.json`.
- **Consumer obligations** (§6 and `FIRST-FLIGHT-OWNER-ACCEPTANCE.md` section 5).
- **No remote push, public publication or automatic downstream deployment** is authorised.
