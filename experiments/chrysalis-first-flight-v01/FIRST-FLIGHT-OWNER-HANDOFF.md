# FIRST FLIGHT · Owner handoff

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Date: 2026-12-06
Crate: `incremental-fst` 0.1.0 · Candidate commit: `e19c5d36c0cd7d1008ba5ae73b1671be2640ccd3` · Branch: `lexicon-chrysalis-first-flight-v01`
Release commit: the commit tagged `chrysalis-first-flight-v01` (local annotated tag, not pushed). It carries these documents. Its hash is given in the chat reply, and `git rev-parse chrysalis-first-flight-v01` returns it.

## Disposition: CHRYSALIS_PRODUCTION_BLOCKED

One material requirement is unmet. Everything else is PASS or PASS_SCOPED. No gate has failed.

- **Blocker (A-1).** The advisory check, FF-G13, has not been run. It is `cargo-audit` against `rust/incremental-fst/Cargo.lock`. The tool is not installed. Installing it, and the advisory database it reads, means downloading files. I need your permission before I do that.
- **Partial evidence.** A GitHub Advisory Database lookup for the 14 locked crates returned 0 advisories. The lookup returns advisories for a control crate, so the empty result is real. This supports the expected outcome but does not clear the gate (`receipts/ff07-advisory-github-db-v01.json`).
- **If you approve.** I will run the audit. If it finds no unresolved advisory, the disposition becomes `CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED`. Any finding becomes an engineering correction that opens a new candidate.

## 1. Is Chrysalis ready for production?

Not yet. The crate is ready for a restricted use within the contract below, once the advisory check is done. Until then, do not describe it as production-qualified.

## 2. Which exact version is qualified?

- Crate `incremental-fst` 0.1.0, `publish = false`.
- Candidate commit `e19c5d36c0cd7d1008ba5ae73b1671be2640ccd3`. Crate tree `e3b5bd3fecba8e971a09fd8816357b1e911f1ebc`. Source tree `5cd86e4e0f069fc92f02d87c1a47cee86a7695af`.
- Package `experiments/chrysalis-first-flight-v01/release/incremental-fst-0.1.0.crate`. 73,370 bytes, 35 files, SHA-256 `d6e0d2b79e4097737b24ac719ab5e22a682a513207930a2440b22c06464396ea`. Two packaging passes gave identical bytes.
- Toolchain Rust 1.96.0 (`rustc 1.96.0 (ac68faa20 2026-05-25)`), pinned in `rust/incremental-fst/rust-toolchain.toml`.
- Release tag `chrysalis-first-flight-v01` on the release commit.

## 3. What can the owner safely use it for?

An in-process ordered set or map over byte keys, within the envelope in question 4. The crate writes nothing to disk. Typical use is an index that changes often and serves lookups and searches. Rebuilds run inside the mutation call that triggers them, so that call pauses (1,077 ms at most, measured). It was measured with mixed insert, remove, search and bulk workloads.

Outside that use: untrusted or damaged FST files; durable storage inside the crate; more than 200,000 logical keys; hosts other than Windows x86-64; and any `mmap` or `pulse` configuration.

## 4. What operating limits apply?

From `CHRYSALIS-PRODUCTION-CONTRACT.md`:

- **Size.** Up to 200,000 base keys and 200,000 logical keys. Keys up to 256 bytes. The crate was correct to 65,536 bytes. Bulk calls up to 4,096 keys.
- **Bulk.** Call `finish_bulk_operations_and_rebuild_if_needed` after each bulk batch. Without it the rebuild is deferred (see D-1).
- **Writers.** One active writer is recommended. Several writers are safe but serialised. Up to four readers.
- **Searches.** A full-range search holds the shared lock for about 210 ms at 200,000 keys, and writers wait for it (D-3).
- **Streams.** A retained stream holds about 32 bytes per buffered entry.
- **Residue.** Tombstones stay below 3/7 of the live count under the 0.3 deletion ratio, about 85,714 at 200,000 keys (D-6).
- **Failure.** A mutation that returns an error made no change. A panic is outside that guarantee, and only a damaged base can cause one.
- **Restore.** Verify a digest before every restore. The crate does not check the body of an external FST file.

## 5. Which configurations are supported?

- **Supported.** Windows x86-64. Rust 1.96.0. Default features (`serde`).
- **Tested, but outside contract.** `no-default-features` (81 tests pass). `mmap` (adds `unsafe` constructors, 99 tests pass). `pulse` (experiment-only, 98 tests pass). `all-features` (99 tests pass).
- **Not supported.** Other platforms. Other compilers. Lower `rust-version` values, which were never verified.

## 6. What performance was demonstrated?

Measured at `5a24e3df` in release mode, base 200,000, on one Windows x86-64 host, one run each. Targets were fixed before the first measurement and have not been changed.

| Target | Threshold | Measured | Result |
|---|---|---|---|
| T-LAT, p99 non-rebuild mutation | ≤ 1 ms | 24.8 µs | pass |
| T-PAUSE, max rebuild-triggering mutation | ≤ 2.0 s | 1,077 ms | pass |
| T-BULK, 4,096-key `bulk_insert` median / max | ≤ 50 ms / ≤ 100 ms | 8.36 ms / 14.28 ms | pass |
| T-SUST, 30 minutes | 0 errors, end live ≤ 1.10 × minute 5, end throughput ≥ 0.80 × minute 5 | 0 errors, 1.000, 0.966 | pass |
| T-MEM, peak live heap | ≤ 2 GiB | 55.7 MiB | pass |

T-BULK failed in FFQ-04, at 66 ms. The bulk path was corrected in `72972a17`, so that the buffer is rewritten once per call. The FFQ-04 record is kept as pre-correction evidence.

## 7. What resource usage was demonstrated?

- Peak live heap during the workloads: 55.7 MiB at the largest point, which was growth to 600,000 logical keys.
- Sustained run: 30 minutes and 48,540,000 operations. Live heap 17.87 MiB, peak 27.86 MiB, flat throughout.
- Not measured: process working set, page-file use, cold start, and behaviour on other hosts. The allocator counts heap only.

## 8. How is the crate installed or consumed?

- Nothing is published. There is no registry release.
- In the repository: a path dependency on `rust/incremental-fst`, with the toolchain pinned by `rust-toolchain.toml`.
- From the package file: unpack `incremental-fst-0.1.0.crate` (a gzip tar) into a directory and depend on that directory by path.
- The usage pattern is in `experiments/chrysalis-first-flight-v01/consumer-smoke` and `CHRYSALIS-PRODUCTION-GUIDE.md`.

## 9. How does the consumer persist and restore state?

The crate writes nothing. The consumer does the saving.

- **Save.** Take `checkpoint.base_bytes()` and `checkpoint.buffer()`. Store the base, a digest of the base, and the serialised buffer together, atomically. The buffer is serialised by the consumer's serde serialiser. The smoke test uses `serde_json`.
- **Digest.** Choose it deliberately. The smoke test uses CRC-32, which detects corruption but does not resist tampering.
- **Restore.** Verify the digest before using any byte. Then call `IncrementalFstSet::from_data(Some(base), Some(FstConfigOptions::new().with_initial_buffer(buffer)))`. Maps use `with_initial_map_buffer`.
- **Durability and interruption** are the consumer's responsibility.

## 10. Which limitations remain outside the qualified scope?

- The advisory check (A-1). This is the blocker.
- Platforms other than Windows x86-64, and compilers other than 1.96.0.
- `mmap` and `pulse`.
- External FST files, and damaged bodies that `from_data` admits (R-F14).
- Durable storage and interruption (R-DUR).
- Concurrent writers, which are serialised (D-2). Full-range search blocking (D-3).
- The 2^32 arena limit at full size. It is tested only at a lowered limit.
- Working set, page-file use, cold start, multi-host behaviour (single host only).
- The FFQ-04 sustained decline of about 11%. It was not reproduced in FFQ-07, and its cause is not established (D-5).
- `cargo fmt --check` shows 23 hunks in baseline lines that FFQ did not add (D-7).

## Owner decisions open

- **D-1** Require the finish call after each bulk batch, or accept the no-finish arm. The finish call's maximum is 1,336 ms.
- **D-2** Accept "one writer" as a recommendation, or require the consumer to enforce it.
- **D-3** Accept full-range search blocking of writers (about 210 ms at 200,000 keys), or forbid it while writers are active.
- **D-4** Accept a rebuild pause of up to about 1.3 s as the operating figure.
- **D-5** Accept the sustained run as passing, or require a repeat run with host-load capture.
- **D-6** Accept the 3/7 tombstone residue bound as the qualified limit.
- **D-7** Accept the 23 baseline formatting hunks, or require a formatting commit.

## Library record

- Candidate registered in Library as `research:run:lexicon-chrysalis-first-flight-v01:chrysalis-ff07-candidate-release-v01:a002`. Status `succeeded`. Read-back matches: receipt SHA-256 `fbb69ce4…`, artifact SHA-256 `d6e0d2b7…`.
- A rejected first attempt, `…:a001`, remains in Library as `planned`. It failed validation (`artifact_class: package` is not allowed). It has no artifact hash, and it is kept rather than overwritten. The CLI cannot close it.
- The FFQ-07 run records use metadata-only retention. No source text, parsed payloads or secrets were uploaded. Review is AI-only, and nothing has been independently verified.

## Not done

- No push to any remote.
- No publication.
- No deployment into a downstream system.
- No adoption decision. The owner retains it.
