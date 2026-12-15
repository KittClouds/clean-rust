# FIRST FLIGHT · Residual ledger

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-07 · Date: 2026-12-06
Every item below is either carried forward from an earlier FFQ work package or found in FFQ-07. Each has an owner decision, an outside approval, or a stated scope limit. None is hidden.

## A. Needs an owner decision

| ID | Residual | Evidence | Decision asked |
|---|---|---|---|
| D-1 | T-BULK no-finish arm. The contract needs a rule that each bulk call is followed by `finish_bulk_operations_and_rebuild_if_needed`. | `receipts/ff07-performance-v01.json` (bulk arm 8.36 ms p50; finish arm max 1,336 ms) | Adopt the finish rule, or accept the no-finish arm as the qualified mode. |
| D-2 | R-WRITERS. Several writers are safe but serialised. The one-writer recommendation is not enforced. | FFQ-03 receipt; 4 writers lost no updates; writer throughput about 6% of solo under 4 spinning readers | Accept "one writer" as a recommendation, or require the consumer to enforce it. |
| D-3 | R-SEARCH. A full-range search holds the shared lock for about 210 ms at 200,000 keys, and writers wait the same time. | `receipts/ff07-performance-v01.json` supplementary section | Accept it as documented, or require callers to avoid full-range searches while writers are active. |
| D-4 | Rebuild pause. Measured maximum 1,077 ms in FFQ-07 and 1,273 ms in FFQ-04, both within the 2.0 s target. | `FIRST-FLIGHT-PERFORMANCE-ATLAS.md` §4 | Accept a pause of up to about 1.3 s as the operating figure, or set another limit. |
| D-5 | Throughput decline. The FFQ-04 run showed about 11% late decline. FFQ-07 does not reproduce it: late minutes are +3.3% against early minutes. The FFQ-04 cause is unestablished. | `FIRST-FLIGHT-PERFORMANCE-ATLAS.md` §5 | Accept the sustained result as passing, or require a repeat run before adoption. |
| D-6 | W5 residue bound. Pending tombstones are bounded at 3/7 of the live count under deletion ratio 0.3 (about 85,714 at 200,000 keys). W5 reached 80,000. | `FFQ-06-OPERATING-CONTRACT-V01.md` §5; FFQ-07 workload table | Accept the proportional bound as the qualified limit. |
| D-7 | R-FMT. 23 pre-FFQ formatting hunks remain in the protected baseline lines. | `cargo fmt --check` in the final verification | A separate formatting commit, or accept the baseline. |

## A2. Owner resolutions (2026-12-06)

The owner accepted `CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED` and resolved each item in section A. The full record is `FIRST-FLIGHT-OWNER-ACCEPTANCE.md`.

| ID | Resolution |
|---|---|
| D-1 | Finish call required after each completed bulk batch (contract §4). |
| D-2 | Serialised mutation ownership required at the consumer boundary (contract §3). |
| D-3 | Full-range search blocking accepted and documented (contract §3). |
| D-4 | Observed synchronous rebuild and bulk-finish pauses accepted within the contract. Not universal latency guarantees (contract §4). |
| D-5 | Sustained-operation qualification accepted. No repeat run (contract §4). |
| D-6 | Tombstone residue under retained P0 accepted, subject to successful consolidation checks (contract §5). The checks are read as FF-G9; their record is the candidate's 98-of-98 run and the e2e rebuild-threshold tests. |
| D-7 | Inherited formatting discrepancies accepted. Qualified source is not modified (contract §8). |

## B. Needs your approval outside this repository

| ID | Residual | Why it is blocked | What it would close |
|---|---|---|---|
| — | None outstanding. R-ADV was closed by the cargo-audit run (section F). | — | — |

## C. Scope limits stated in the contract (not defects)

| ID | Residual | Scope |
|---|---|---|
| R-F14 | `from_data` checks only the FST header. A damaged body can panic when read. | Outside the contract. Only bytes from this crate, under the consumer digest rule, are qualified. |
| R-PANIC | A panic inside a mutation is outside the no-change guarantee. | Only a damaged base can cause it, and the digest rule excludes that. |
| R-DUR | Durable storage and interruption. | Consumer responsibility. The crate writes nothing. |
| R-STREAM | A retained stream holds about 32 bytes per buffered entry. | Documented. Consumers that keep streams open should count it. |
| R-PLATFORM | Windows x86-64 only. | Only the tested platform is in contract. |
| R-MMAP | `mmap` constructors are `unsafe`. | Outside the qualified configuration. |
| R-PULSE | The `pulse` feature is experiment-only. | Outside the contract. |

## D. Measurement gaps

| ID | Gap | Note |
|---|---|---|
| G-WS | Process working set and page-file use are not measured. | Targets exclude them. The allocator counts heap only. |
| G-COLD | Cold start and first build from an empty cache are not measured. | Not a target. |
| G-SIZE | The production arena limit (2³² bytes) is not reached at full size. | Refusal is tested with a lowered limit (FF-G5). The envelope is about 51 MB of key bytes, far below the limit. |
| G-F32 | The f32 deletes-ratio boundary is not run beyond the envelope. | Exact below 2²⁴ entries, and the envelope is 200,000. |
| G-HOST | One host and one run per measurement. | No repeat runs. Figures may not transfer. |
| G-LOAD | Host-load values cannot be tied to measurement phases. | The CSV has no phase markers. |

## E. Record discrepancies found in FFQ-07

| ID | Discrepancy | Resolution |
|---|---|---|
| X-1 | The FFQ-05 receipt gives per-feature test counts (mmap 78, pulse 77). The FFQ-07 logs for the same features give 99 (mmap) and 98 (pulse). Default rose from 94 to 98 and all-features from 95 to 99, a rise of four: the two bulk tests and the two G4 tests. | The frozen-run logs are the record. The FFQ-05 counts are kept as recorded and not overwritten. The reason for the gap is not established. |
| X-2 | The sampler wrote thousands-separated memory values, which split across columns. | Parsed by joining the two fields. The sampler is corrected for later runs. The raw CSV is kept unchanged. |
| X-3 | The FFQ-04 receipt measured bulk and sustained figures before the bulk correction. | Superseded for T-BULK and sustained figures by `receipts/ff07-performance-v01.json`. Kept as pre-correction evidence. |

## F. Closed in FFQ-07

| ID | Was | Closed by |
|---|---|---|
| FF-G4 (no evidence) | Search and enumeration tested only with a prefix automaton. | `tests/g4_search_enumeration.rs` (commit 6a178115): match-all, match-none and substring automata against the model, with hit and miss requirements per seed. |
| T-BULK fail | Median 66 ms against 50 ms. | Bulk correction in 72972a17, measured at 8.36 ms (`receipts/ff07-performance-v01.json`). |
| T-SUST narrow pass | End-minute ratio 0.809 against 0.80. | End-minute ratio 0.966 (last full minute) and 1.012 (partial). |
| FFQ-04 minute 30 | Not printed. | The harness prints the final partial minute; the FFQ-07 run prints all 30. |
| R-PIN-COMMENT | Toolchain comment stale. | `rust-toolchain.toml` comment rewritten to point at this ledger. |
| README link | "created at release". | Crate README now points to the contract path (commit f3736728). |
| R-MSRV (declared minimum compiler) | `rust-version = "1.85"` was declared but never verified. | `rust-version` set to 1.96.0, the verified compiler (commit e19c5d36). Versions below 1.96.0 are out of contract (contract §1). |
| FF-G16 consumer smoke | Last run at 9be14d2a, before the bulk correction. | Re-run at e19c5d36: 1 unit and 6 integration tests pass, `cargo test --locked --offline`. |
| R-ADV advisory check (approval A-1) | cargo-audit not installed; the advisory check had not run. | Owner approval in chat, then `cargo install cargo-audit --locked` (0.23.0). `cargo audit -f Cargo.lock` against e19c5d36 gave 0 vulnerabilities, 0 warnings and 0 yanked crates for 15 packages, advisory DB 7720381b. Positive control reports RUSTSEC-2020-0071 for time 0.2.22. (`receipts/ff07-advisory-cargo-audit-v01.json`) |
