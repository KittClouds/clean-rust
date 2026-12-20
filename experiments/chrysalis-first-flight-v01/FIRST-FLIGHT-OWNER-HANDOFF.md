# FIRST FLIGHT · Owner handoff

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Closeout: 2026-12-06
Crate: `incremental-fst` 0.1.0 · Candidate commit: `e19c5d36c0cd7d1008ba5ae73b1671be2640ccd3` · Branch: `lexicon-chrysalis-first-flight-v01`

## Disposition: CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED (owner accepted)

The owner accepted this disposition and resolved D-1 to D-7 on 2026-12-06. The acceptance record is `FIRST-FLIGHT-OWNER-ACCEPTANCE.md`. The release is approved for adoption within the production contract (`CHRYSALIS-PRODUCTION-CONTRACT.md`), subject to the dependency advisory recheck before adoption. The recheck was completed on 2026-12-06 with a clean result.

- Every gate is PASS or PASS_SCOPED. No gate is PARTIAL or FAIL.
- Advisory check: cargo-audit 0.23.0 against `Cargo.lock` at `e19c5d36`, RustSec database `7720381b` (2026-12-05). 0 vulnerabilities, 0 warnings, 0 yanked crates.
- No remote push, public publication or automatic downstream deployment is authorised.

## Release identities

- Final release tag: `chrysalis-first-flight-v01-scoped`, at `013140cc63aacc4624eff862ea3683a1fea31c8a` (local annotated tag, not pushed).
- Earlier BLOCKED record: tag `chrysalis-first-flight-v01`, at `29a141b3fd4149a97fac5d169634ffe0f6eea882`. Kept unchanged.
- The owner-acceptance closeout is a later documentary commit. It is recorded in the chat reply and by `git log`. No new tag was created, so the qualified identities stay as they were.

## 1. Is Chrysalis ready for production?

Yes, within the restricted contract. Use it only within the contract in questions 3 to 5, and do not describe it as unrestricted production-qualified.

## 2. Which exact version is qualified?

- Crate `incremental-fst` 0.1.0, `publish = false`.
- Candidate commit `e19c5d36c0cd7d1008ba5ae73b1671be2640ccd3`. Crate tree `e3b5bd3fecba8e971a09fd8816357b1e911f1ebc`. Source tree `5cd86e4e0f069fc92f02d87c1a47cee86a7695af`.
- Package `experiments/chrysalis-first-flight-v01/release/incremental-fst-0.1.0.crate`. 73,370 bytes, 35 files, SHA-256 `d6e0d2b79e4097737b24ac719ab5e22a682a513207930a2440b22c06464396ea`.
- Toolchain Rust 1.96.0 (`rustc 1.96.0 (ac68faa20 2026-05-25)`), pinned in `rust/incremental-fst/rust-toolchain.toml`.

## 3. What can the owner safely use it for?

An in-process ordered set or map over byte keys, within the envelope in question 4. The crate writes nothing to disk. It fits an index that changes often and serves lookups and searches, with one mutating caller at a time (D-2), and with bulk loads that are finished explicitly (D-1).

Outside that use: untrusted or damaged FST files; durable storage inside the crate; more than 200,000 logical keys; hosts other than Windows x86-64; and any `mmap` or `pulse` configuration.

## 4. What operating limits apply?

From `CHRYSALIS-PRODUCTION-CONTRACT.md`:

- **Size.** Up to 200,000 base and logical keys. Keys up to 256 bytes. The crate was correct to 65,536 bytes. Bulk calls up to 4,096 keys.
- **Bulk (D-1).** Call `finish_bulk_operations_and_rebuild_if_needed` after each completed bulk batch. This is required.
- **Mutation ownership (D-2).** The consumer serialises mutations, so only one mutating caller runs at a time. Up to four readers.
- **Full-range search (D-3).** A full-range search at 200,000 keys holds the shared lock for about 210 ms and blocks writers for that time. Schedule such searches outside mutation-heavy windows. Prefix or bounded searches measured 0.21 to 0.39 ms.
- **Pauses (D-4).** Rebuild-triggering mutations measured up to 1,077 ms. The bulk-finish call measured up to 1,336 ms. These are observations on the qualification host. They are not latency guarantees.
- **Streams.** A retained stream holds about 32 bytes per buffered entry.
- **Residue (D-6).** Tombstones stay below 3/7 of the live count under the 0.3 deletion ratio, about 85,714 at 200,000 keys.
- **Failure.** A mutation that returns an error made no change. A panic is outside that guarantee, and only a damaged base can cause one.
- **Restore.** Only trusted persisted representations, verified by digest before use.

## 5. Which configurations are supported?

- **Supported.** Windows x86-64. Rust 1.96.0. Default features (`serde`).
- **Tested, but outside contract.** `no-default-features` (81 tests pass). `mmap` (adds `unsafe` constructors, 99 tests pass). `pulse` (experiment-only, 98 tests pass). `all-features` (99 tests pass).
- **Not supported.** Other platforms. Other compilers. Lower `rust-version` values, which were never verified.

## 6. What performance was demonstrated?

Measured at `5a24e3df` in release mode, base 200,000, on one Windows x86-64 host, one run each. The targets were fixed before the first measurement and were not changed.

| Target | Threshold | Measured | Result |
|---|---|---|---|
| T-LAT, p99 non-rebuild mutation | ≤ 1 ms | 24.8 µs | pass |
| T-PAUSE, max rebuild-triggering mutation | ≤ 2.0 s | 1,077 ms | pass |
| T-BULK, 4,096-key `bulk_insert` median / max | ≤ 50 ms / ≤ 100 ms | 8.36 ms / 14.28 ms | pass |
| T-SUST, 30 minutes | 0 errors, end live ≤ 1.10 × minute 5, end throughput ≥ 0.80 × minute 5 | 0 errors, 1.000, 0.966 | pass (accepted, D-5) |
| T-MEM, peak live heap | ≤ 2 GiB | 55.7 MiB | pass |

T-BULK failed in FFQ-04, at 66 ms. The bulk path was corrected in `72972a17`, so the buffer is rewritten once per call. The FFQ-04 record is kept as pre-correction evidence.

## 7. What resource usage was demonstrated?

- Peak live heap during the workloads: 55.7 MiB, at growth to 600,000 logical keys.
- Sustained run: 30 minutes, 48,540,000 operations. Live heap 17.87 MiB and peak 27.86 MiB, flat throughout.
- Not measured: process working set, page-file use, cold start, and behaviour on other hosts. The allocator counts heap only.

## 8. How is the crate installed or consumed?

- Nothing is published. There is no registry release.
- In the repository: a path dependency on `rust/incremental-fst`, with the toolchain pinned by `rust-toolchain.toml`.
- From the package file: unpack `incremental-fst-0.1.0.crate` (a gzip tar) into a directory and depend on that directory by path.
- The usage pattern is in `experiments/chrysalis-first-flight-v01/consumer-smoke` and `CHRYSALIS-PRODUCTION-GUIDE.md`.

## 9. How does the consumer persist and restore state?

The crate writes nothing. The consumer does the saving, and the consumer's obligations are owner-accepted.

- **Save.** Take `checkpoint.base_bytes()` and `checkpoint.buffer()`. Store the base, a digest of the base, and the serialised buffer together, atomically. The consumer chooses the serde serialiser. The smoke test uses `serde_json`.
- **Coherent pairing.** The base and buffer must come from the same checkpoint. Store and restore them together.
- **Digest.** Choose it to match the threat. The smoke test uses CRC-32, which detects corruption but does not resist tampering.
- **Restore.** Verify the digest before using any byte. Then call `IncrementalFstSet::from_data(Some(base), Some(FstConfigOptions::new().with_initial_buffer(buffer)))`. Maps use `with_initial_map_buffer`.
- **Durability and interruption** are the consumer's responsibility.

## 10. Which limitations remain outside the qualified scope?

- Platforms other than Windows x86-64, and compilers other than 1.96.0.
- `mmap` and `pulse`.
- External FST files, and damaged bodies that `from_data` admits (R-F14).
- Durable storage and interruption (R-DUR).
- The 2^32 arena limit at full size. It is tested only at a lowered limit.
- Working set, page-file use, cold start, multi-host behaviour (single host only).
- The FFQ-04 sustained decline of about 11%. It was not reproduced in FFQ-07, and its cause is not established (D-5, accepted).
- `cargo fmt --check` reports 23 hunks in inherited baseline lines. They are accepted and unchanged (D-7).
- Advisory results after any later change to `Cargo.lock`, and advisories published after the recheck date. Repeat the audit before adoption made later.

## Owner decisions, resolved

- **D-1** Finish call required after each completed bulk batch.
- **D-2** Serialised mutation ownership required at the consumer boundary.
- **D-3** Full-range search blocking accepted; operational implications documented.
- **D-4** Observed synchronous rebuild and bulk-finish pauses accepted within the contract. Not universal latency guarantees.
- **D-5** Sustained-operation qualification accepted. No repeat run.
- **D-6** Tombstone residue under retained P0 accepted, subject to successful consolidation checks. The checks are read as the FF-G9 retained-policy checks, recorded by the candidate's 98-of-98 test run.
- **D-7** Inherited formatting discrepancies accepted. Qualified source is not modified.

## Library record

- Candidate registered in Library as `research:run:lexicon-chrysalis-first-flight-v01:chrysalis-ff07-candidate-release-v01:a002`. Status `succeeded`. Read-back matches: receipt SHA-256 `fbb69ce4…`, artifact SHA-256 `d6e0d2b7…`.
- A rejected first attempt, `…:a001`, remains in Library as `planned`. It failed validation (`artifact_class: package` is not allowed). It has no artifact hash, and it is kept rather than overwritten. The CLI cannot close it.
- The FFQ-00 to FFQ-06 manifests are retained in git by the closeout, by explicit path. Their runs are registered and read back as `succeeded`.
- Run records use metadata-only retention. No source text, parsed payloads or secrets were uploaded. Review is AI-only, and no independent human technical review has been performed.

## Not done

- No push to any remote.
- No publication.
- No deployment into a downstream system.
