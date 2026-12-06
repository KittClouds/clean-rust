# FIRST FLIGHT · Qualification report

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-07 · Date: 2026-12-06
Branch: `lexicon-chrysalis-first-flight-v01` · Candidate: `e19c5d36c0cd7d1008ba5ae73b1671be2640ccd3` (`incremental-fst` 0.1.0)
Terminal disposition: **CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED**, within the restricted contract. The earlier BLOCKED record (commit `29a141b3`, tag `chrysalis-first-flight-v01`) is superseded by section 10.

This report is the narrative record. The machine-readable record is in `FIRST-FLIGHT-GATE-MATRIX.json`, `FIRST-FLIGHT-VERIFICATION-RECEIPTS.json`, `FIRST-FLIGHT-RELEASE-MANIFEST.json` and `FIRST-FLIGHT-TERMINAL-DISPOSITION.json`. The owner handoff is `FIRST-FLIGHT-OWNER-HANDOFF.md`.

## 1. Result

- The crate is qualified for a **restricted contract**: Windows x86-64, Rust 1.96.0, default features (`serde`), the 200,000-key envelope, and the exclusions in `CHRYSALIS-PRODUCTION-CONTRACT.md` section 8.
- All 19 gates are PASS or PASS_SCOPED: 8 PASS and 11 PASS_SCOPED. No gate is PARTIAL or FAIL. FF-G13 (dependency and unsafe-code integrity) was PARTIAL until the RustSec advisory check ran under the owner's approval A-1 (section 10).
- The disposition is QUALIFIED_SCOPED, not unrestricted. The contract restricts the platform, compiler, features and envelope (contract sections 1 and 8).
- Nothing has been published, pushed or deployed downstream. Adoption is the owner's decision.

## 2. Commission and work packages

| Package | Purpose | Outcome |
|---|---|---|
| FFQ-00 | Starting state and production contract draft | Baseline 08c04d90 recorded. Contract draft with items marked "to verify". |
| FFQ-01 | Independent set and map oracle | 4 of 4 pass (BTreeSet and BTreeMap models). |
| FFQ-02 | Persistence, admission, config validation, mmap opt-in | Default features changed to `serde`. `mmap` made opt-in. Config validation returns `InvalidConfig`. Malformed-input findings recorded (R-F14). |
| FFQ-03 | Concurrency and snapshot behaviour | 8 of 8 in debug and release. Several writers are safe but serialised (D-2). |
| FFQ-04 | Absolute targets, performance, sustained run | Targets fixed before the first measurement (`FFQ-04-TARGETS-V01.md`). T-BULK failed (66 ms median against 50 ms). Sustained run showed an 11% late decline. Both were investigated in FFQ-07. |
| FFQ-05 | Toolchain pin, unsafe review, feature matrix | Rust 1.96.0 installed by name with owner approval and pinned. Unsafe confined to `mmap`. Feature matrix run. |
| FFQ-06 | Consumer smoke, production guide, operating contract, changelog | One consumer crate on the public API (7 tests). Guide, operating contract and changelog written. |
| FFQ-07 | Matrix, timing, FF-G4, candidate freeze, packaging, release documents, Library, disposition | This report. See sections 3 to 7. |

## 3. Corrections made in this work

These were corrections to the crate or to the record, made inside the commission. Each is traceable to a commit or a receipt.

1. **Bulk insert rewrite** (`72972a17`). `bulk_insert` rewrites the mutation buffer once per call, instead of merging repeatedly. The FFQ-04 T-BULK median fell from 66.01 ms to 8.36 ms (max 14.28 ms). The FFQ-04 receipt is kept as pre-correction evidence.
2. **FF-G4 search and enumeration oracle** (`6a178115`, test only). The FFQ-01 search coverage used a byte-prefix automaton only. The new `tests/g4_search_enumeration.rs` checks match-all, match-none and unanchored substring automata against the set and map models. It checks cardinality each step and by stream count. Each seed must produce both hits and misses. The hit and miss counters were added after the first draft, because the first draft could pass without testing a miss.
3. **README** (`5a24e3df`, `f3736728`). The crate README points to the release contract by path, and no longer says "created at release".
4. **Declared rust-version** (`e19c5d36`). `rust-version` was declared `1.85` and never verified. It is now `1.96.0`, the compiler used for every verified run. A lower minimum is not claimed. I chose this correction rather than downloading a rustc 1.85 toolchain. The owner's approval is still needed before any 1.85 verification.
5. **Sampler defect** (`ffq07-host-load.ps1`, not committed). The memory column was written with thousands separators, so each CSV row split into five fields. The rows were parsed by joining the split fields. The sampler was fixed for later runs. The raw CSV is kept unchanged.
6. **Consumer smoke re-run.** The FFQ-06 smoke test ran at `9be14d2a`, before the bulk correction. It was re-run at `e19c5d36` for FF-G16: 1 unit and 6 integration tests pass, `cargo test --locked --offline`. The re-run is the one that counts.
7. **Record corrections.** The residual ledger gave the FFQ-07 mmap and pulse counts as 97 and 96. The logs give 99 and 98, which is what the final-matrix receipt says. The residual ledger is corrected. The old gate matrix gave the full-range search block as about 250 ms. The receipt measures 210 to 218 ms, and the new gate matrix uses the receipt value.
8. **Contract wording.** Section 6 of the contract said the buffer is serialised with `serde_json`. That crate is a dev-dependency only. The text now says the consumer chooses the serialiser, and the smoke test uses `serde_json`.

## 4. Decisions made in this engineering work

These are engineering decisions within the commission. Each is recorded so it can be questioned.

- **Default features** changed from `serde`+`mmap` to `serde` (FFQ-02). `mmap` is `unsafe`. Making it opt-in keeps the qualified build free of unsafe code.
- **Rebuild policy** kept as shipped (P0: 10,000 additions, 0.3 deletion ratio, 4,096-byte compaction floor). It is not changed, because the targets were fixed before measurement.
- **Full-range search blocking** is reported as a measured property (D-3), not fixed. Changing it means a different lock design, which is outside this commission.
- **Candidate** is `e19c5d36`, not `6a178115`. The only differences are the README line and `rust-version`, and the candidate was re-verified on its own export. The `Cargo.lock` and every file under `src/`, `tests/` and `examples/` are identical at both commits.
- **Advisory lookup** (`receipts/ff07-advisory-github-db-v01.json`). A GitHub Advisory Database query for the 14 locked crates returned 0 advisories. It was run because it needs no download. It is not cargo-audit, and it does not close FF-G13.

## 5. Gate results

Counts: 8 PASS, 11 PASS_SCOPED, 0 PARTIAL, 0 FAIL, 0 NOT_APPLICABLE.

| Gate | Status | Basis |
|---|---|---|
| FF-G0 Protected source and lineage | PASS | Lineage in section 3. Source manifest for `e19c5d36`. |
| FF-G1 Public API and contract | PASS | Release contract and guide. Every FFQ-00 "to verify" item is tested or recorded. |
| FF-G2 Set and map correctness | PASS | Oracle 4 of 4, G4 2 of 2, differential 3 of 3, default 98 of 98. |
| FF-G3 Mutation, bulk, rollback | PASS | Oracle, 7 rollback tests, 18 arena-refusal tests, bulk equivalence 2 of 2. |
| FF-G4 Search, enumeration, cardinality | PASS | G4 oracle, default and release runs. |
| FF-G5 Limits and arithmetic | PASS_SCOPED | Refusal tested at a lowered limit. Production 2^32 limit not reached (outside envelope). |
| FF-G6 Admission and malformed input | PASS_SCOPED | Validator 0 panics on 2,478 candidates. `from_data` admits some damaged bodies (R-F14). Qualified only under the consumer digest rule. |
| FF-G7 Persistence and recovery | PASS_SCOPED | Round trips and checkpoint restore. Durable storage is the consumer's (R-DUR). |
| FF-G8 Concurrency | PASS_SCOPED | FFQ-03 8 of 8. Search holds the lock 210 to 218 ms (D-3). One writer recommended (D-2). |
| FF-G9 Consolidation policy | PASS_SCOPED | Explicit threshold tests (`e2e.rs`) and workload rebuild counts. No separate policy oracle. |
| FF-G10 Resource and capacity | PASS_SCOPED | Peak live heap 55.7 MiB against 2 GiB. Working set not measured (G-WS). |
| FF-G11 Absolute performance | PASS_SCOPED | Every pre-registered target passes (section 6). One host, one run each (G-HOST). |
| FF-G12 Sustained stability | PASS_SCOPED | 30 minutes, 0 errors, live ratio 1.000, late throughput +3.3%. FFQ-04 decline not reproduced (D-5). |
| FF-G13 Dependency and unsafe code | PASS_SCOPED | Unsafe confined to `mmap`. cargo-audit 0.23.0: 0 vulnerabilities, 0 warnings, 0 yanked crates (section 10). |
| FF-G14 Toolchain and clean checkout | PASS_SCOPED | Pin 1.96.0. Clean export test 98 of 98, clippy 0. Windows x86-64 only. |
| FF-G15 Feature and build | PASS_SCOPED | Six configurations and clippy pass. `cargo fmt --check` shows 23 baseline hunks (D-7). |
| FF-G16 Consumer smoke | PASS | Re-run at `e19c5d36`: 7 of 7. |
| FF-G17 Documentation and packaging | PASS | Contract, guide, changelog, README. Package reproducible across two passes. |
| FF-G18 Release identity | PASS | Candidate commit, tree hashes, package hash, Library read-back. Tag at release commit. |

## 6. Performance

Frozen at `5a24e3df`, src tree `5cd86e4e`, release profile, base 200,000, Windows x86-64. Detail in `FIRST-FLIGHT-PERFORMANCE-ATLAS.md`.

| Target | Threshold | Measured | Result |
|---|---|---|---|
| T-MEM | peak live heap at most 2 GiB | 55.7 MiB (W0) | pass |
| T-LAT | p99 non-rebuild mutation at most 1 ms | 24.8 µs | pass |
| T-PAUSE | max rebuild-triggering mutation at most 2.0 s | 1,077 ms | pass |
| T-BULK | 4,096-key `bulk_insert`: median at most 50 ms, max at most 100 ms | 8.36 ms, 14.28 ms | pass |
| T-SUST | 30 min, 0 errors, end live at most 1.10 × minute 5, end throughput at least 0.80 × minute 5 | 0 errors, 1.000, 0.966 (last full minute) | pass |

The bulk-then-finish arm (the contract's recommended pattern) has a maximum of 1,336 ms on the finish call. That is inside the 2.0 s target but is a whole-batch rebuild (D-1).

## 7. Discrepancies and record notes

- **X-1.** The FFQ-05 receipt gives mmap 78 and pulse 77. The FFQ-07 logs give 99 and 98. Default and all-features rose by four with the new tests. The FFQ-05 figures are kept as recorded. The reason is not established.
- **X-2.** The sampler's thousands separators, as in section 3, item 5.
- **X-3.** The FFQ-04 receipt is pre-correction. It is superseded for T-BULK and the sustained figures only.
- **Library attempt a001.** The first registration of the candidate was rejected during validation, because `artifact_class: package` is not allowed. Its run record was created and never completed. It is `planned`, with no artifact hash. The CLI has no status command, so it cannot be closed from here. A second registration, `a002`, was refused with CONFLICT, because the request sidecar still held the rejected request. The sidecar was deleted and the server assigned `a002`. `a002` is complete and reads back with matching hashes.
- **Superseded matrix.** `receipts/ff07-superseded-matrix-v01.json` ran on the working tree before the formatting fixes. Its commit identity is not exact. It is kept, and the final matrix supersedes it.
- **Earlier files kept unchanged:** `FF-GATE-MATRIX-V01.json` (lowercase vocabulary, pre-FFQ-07) and the FFQ-04 receipt.
- **Host-load values** cannot be tied to measurement phases, because the CSV has no phase markers (G-LOAD).

## 8. Evidence location and what is not committed

- Committed: contract, guide, changelog, ledger, atlas, source manifest, gate matrix, verification index, release manifest, disposition, this report, the owner handoff, FFQ-07 receipts, the two advisory receipts (cargo-audit and the GitHub lookup), FFQ-07 Library manifests, and the release package.
- Not committed by policy: logs, CSV files, the scratchpad, Library request sidecars (`*.kammi-request.json`), Library read-back output, the output of `kammi library doctor` (which carries connection identifiers), and the unrelated working-tree changes elsewhere in the repository.
- Not committed in this release, by scope: the FFQ-00 to FFQ-06 Library manifests (`library/chrysalis-ff00-*` to `chrysalis-ff06-*.manifest.json`). Their runs are registered and read back as `succeeded`. They were left out so that this commit covers FFQ-07 only. They can be committed in a follow-up.
- Logs are referenced by SHA-256 in the receipts that cite them.

## 9. Open items

- **A-1.** Closed (section 10).
- **D-1 to D-7.** Resolved by owner acceptance on 2026-12-06. See `FIRST-FLIGHT-OWNER-ACCEPTANCE.md`, and section 11 below.
- **R-MSRV.** Closed as declared. Versions below 1.96.0 are not verified and are out of contract.
- **Successor research** in directive section 49 is not part of this release.

## 10. Advisory check (A-1), completed

Approval: given in chat on 2026-12-06 ("Yes, install it").

- Installed `cargo-audit` 0.23.0 with `cargo install cargo-audit --locked`, under rustc 1.96.0.
- Ran `cargo audit -f Cargo.lock` against `rust/incremental-fst/Cargo.lock`. The file's blob hash is `ab5377e0`, the candidate lockfile. Advisory database: RustSec at commit `7720381b` (2026-12-05), 1,617 advisories. Scanned 15 packages, 14 of them external.
- Results: exit 0 for the plain run, for `--deny warnings` and for `--deny yanked`. 0 vulnerabilities, 0 warnings, 0 yanked crates.
- Positive control: a scratch crate locked to `time` 0.2.22 is reported for RUSTSEC-2020-0071 with exit 1. The tool and database work on this machine, so the empty result is a real result.
- Receipt: `receipts/ff07-advisory-cargo-audit-v01.json`.
- Effect: FF-G13 moves to PASS_SCOPED. The disposition moves from BLOCKED to QUALIFIED_SCOPED. The crate source, the package hash and the candidate commit are unchanged.
- Limits: the result holds for that database snapshot and that lockfile. Re-run it after any lockfile change, and before adoption.

## 11. Owner acceptance and closeout (2026-12-06)

The owner accepted `CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED`, resolved D-1 to D-7, and approved adoption within the production contract, subject to the advisory recheck before adoption. The full text is in `FIRST-FLIGHT-OWNER-ACCEPTANCE.md`.

- **Decisions.** D-1 finish call required; D-2 serialised mutation ownership required at the consumer boundary; D-3 search blocking accepted and documented; D-4 pauses accepted within the contract, not as guarantees; D-5 sustained run accepted, no repeat; D-6 residue accepted subject to consolidation checks (read as FF-G9, see the acceptance record, section 3); D-7 formatting accepted, source not modified.
- **Recheck.** The advisory recheck before adoption was run on 2026-12-06 against `Cargo.lock` at `e19c5d36`, with RustSec commit `7720381b`. The result was clean: 0 vulnerabilities, 0 warnings, 0 yanked crates. The recheck must be repeated before any later adoption, and after any lockfile change.
- **Closeout.** One documentary commit records the decisions. It also retains the FFQ-00 to FFQ-06 Library manifests (`library/chrysalis-ff00-*` to `chrysalis-ff06-*.manifest.json`) by explicit path. Request sidecars, logs and the scratchpad are not committed.
- **Preserved.** The crate source, the package (`d6e0d2b7…`), the tag `chrysalis-first-flight-v01-scoped` and the BLOCKED record (tag `chrysalis-first-flight-v01`) are unchanged. The FFQ-00 to FFQ-06 documents and receipts are unchanged.
- **Not done.** No remote push, no publication, no downstream deployment. No further qualification experiments were run.
