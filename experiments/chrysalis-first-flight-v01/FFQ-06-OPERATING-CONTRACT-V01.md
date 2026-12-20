# incremental-fst · Operating contract (for owner adoption)

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-06 · Date: 2026-12-06
Status: proposed contract. Owner adoption is pending. Items marked **decision** need an owner answer before the contract can be adopted as written.
Basis: FFQ-00 contract §5 (envelope), with measured values from FFQ-01 to FFQ-05.

## 1. Scope

| Item | Contract |
|---|---|
| Crate | `incremental-fst` 0.1.0, not published |
| Platform | Windows x86-64, tested |
| Compiler | Rust 1.96.0, pinned in `rust-toolchain.toml`. Declared minimum `1.85` is **not verified** |
| Feature set | default (`serde`). `mmap` and `pulse` are outside the contract |

## 2. Cardinality and size

| Item | Contract | Measured |
|---|---|---|
| Base keys | up to 200,000 | measured at 200,000 across all performance runs |
| Logical keys | up to 200,000 | a workload reached 600,000 with no error (W0), at a peak of 55.7 MiB |
| Key length | up to 256 bytes (envelope); admission above that is the consumer's rule (D-08) | the crate is correct to 65,536 bytes (FFQ-02) |
| Bulk call | up to 4,096 keys | measured at 4,096 |
| Heap ceiling | 2 GiB | largest peak 55.7 MiB |

## 3. Concurrency

| Item | Contract | Measured |
|---|---|---|
| Writers | **one active writer recommended**; several are safe but serialised | four writers lost no updates (FFQ-03) |
| Readers | up to four concurrent | four readers saw only consistent snapshots (FFQ-03) |
| Retained snapshots and streams | up to two | a stream holds about 32 bytes per buffered entry (FFQ-04 §10) |
| Searches | a full-range search blocks writers for its duration | about 250 ms at 200,000 keys |

**Decision 2 (R-WRITERS).** Accept "one writer" as an operating recommendation the crate does not enforce, or require the consumer to enforce it.

**Decision 3 (search).** A full-range search blocks writers for about 250 ms at 200,000 keys. Accept it as documented, or require callers to avoid full-range searches while writers are active.

## 4. Performance

All values are at base 200,000 on Windows x86-64, release profile.

| Target | Threshold | Result | Status |
|---|---|---|---|
| T-MEM | peak live heap ≤ 2 GiB | ≤ 55.7 MiB | pass |
| T-LAT | p99 non-rebuild mutation ≤ 1 ms | 27.1 µs | pass |
| T-PAUSE | max rebuild-triggering mutation ≤ 2.0 s | 1,272.6 ms | pass |
| T-BULK | 4,096-key bulk, pre-registered arm (no `finish`): median ≤ 50 ms, max ≤ 100 ms | median 66.0 ms, max 122.5 ms | **fail** |
| T-BULK (supplementary) | same, with `finish` after each call | median 7.4 ms; max 1,328 ms (a finish-triggered rebuild) | reported |
| T-WL | throughput W0 to W5 | reported | recorded |
| T-SUST | 30 minutes: zero errors, end live ≤ 1.10 × minute 5, end-minute throughput ≥ 0.80 × minute 5 | zero errors in 29 printed minutes; live ratio 0.999; throughput ratio 0.809 | pass, narrow |

**Decision 1 (bulk).** T-BULK failed as pre-registered. The options:
- (a) Adopt a contract rule: every bulk call is followed by `finish_bulk_operations_and_rebuild_if_needed`. The supplementary arm meets the median under that rule. Its maximum is a finish-triggered rebuild of 1.33 s, which is within T-PAUSE but is not a single mutation.
- (b) Amend T-BULK by a dated amendment with its reason, recorded in `FFQ-04-TARGETS-V01.md`.
- (c) Accept the failure as recorded.

**Decision 4 (rebuild pauses).** Accept a rebuild pause of up to 1.27 s at base 200,000 as the operating figure, or set a different limit.

**Decision 5 (throughput).** The 30-minute run passed T-SUST with an end-minute throughput ratio of 0.809, against a limit of 0.80. Mean throughput in minutes 12 to 29 was about 11% below minutes 1 to 11. Heap was flat. The cause is not established. Accept the pass, or require a repeat run with host-load capture before adoption.

## 5. Residue and bounds

| Item | Contract |
|---|---|
| Tombstone residue (deletions) | below 3/7 of the live count under the retained deletion ratio of 0.3. At 200,000 keys, at most about 85,714 pending tombstones (W5 reached 80,000) |
| Pending additions | below 10,000 live entries under the retained addition threshold |
| Compaction | production compaction rule (floor 4,096 bytes; dead bytes more than half the arena) |

**Decision 6 (residue bound).** Accept the proportional residue bound (3/7 of the live count) as the qualified limit. Under the retained policy this bound was previously not recorded anywhere; the Pulse handoff said no rule bounds it.

## 6. Persistence and integrity

| Item | Contract |
|---|---|
| Qualified persistence | base bytes from `checkpoint.base_bytes()`, a consumer digest of those bytes, and the buffer serialised with `serde_json`. Restored via `from_data` with `with_initial_buffer` |
| Digest | required before every restore (consumer policy). The smoke test uses CRC-32 for corruption detection only |
| External FST files | not qualified (R-F14). A damaged body can panic when read |
| Durability and interruption | the consumer's responsibility (R-DUR). The crate writes nothing |
| Checkpoints | coherent under concurrent writes (FFQ-03). A checkpoint is a point-in-time state |

## 7. Failure behaviour

| Item | Contract |
|---|---|
| Returned error | the mutation made no change, including when a rebuild fails (rollback tested, FFQ-01 to FFQ-03) |
| Panic | outside the no-change guarantee. Possible only with a damaged base, which the digest rule excludes (R-PANIC) |
| Invalid configuration | returned as `InvalidConfig` (FFQ-02) |
| Unsafe code | none in the qualified build. Enforced by `forbid(unsafe_code)` when `mmap` is off (FFQ-05) |

## 8. Out of contract

- The `mmap` constructors, the `pulse` feature, and external FST import.
- Platforms other than Windows x86-64, and compilers other than 1.96.0 until the MSRV is verified.
- Process working set, page-file use, cold start, and host load. None were measured.
- Release-profile correctness across the whole suite. The concurrency suite was run in release (FFQ-03).

## 9. Open verification items

- **R-MSRV.** Verify the declared `rust-version = "1.85"`. Requires a 1.85 toolchain download, which needs owner approval.
- **R-ADV.** Run an advisory audit. Requires `cargo-audit`, which needs owner approval to install.
- **R-FMT.** 23 pre-FFQ formatting hunks remain in protected candidate source. Decision: dedicated formatting commit, or accept.
- **R-PIN-COMMENT.** The comment in `rust-toolchain.toml` is stale. To be corrected with the release commit (FFQ-07).

## 10. Adoption

This contract takes effect when the owner records decisions 1 to 6 and the open items in §9 in the owner handoff (FFQ-07). Until then it is a proposal.

The decision numbers in this document are its own. They differ from the numbering in `FFQ-04-PERFORMANCE-V01.md` §7, so refer to a decision by its title as well as its number.
