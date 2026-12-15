# DRAGONFLY-II DN-02 · Qualification report · `dragonfly-nfa` v0.1.0

**Directive:** DRAGONFLY-II-DN-01-V01 · **Campaign:** dragonfly-nfa-v01 · **Date:** 2026-12-06
**Proposed terminal disposition:** `DRAGONFLY_II_PRODUCTION_QUALIFIED_SCOPED` (pending owner acceptance; see the owner handoff)
**Review label:** exploratory, AI-only. No human reviewer, no human adjudication and no independent verification is claimed.

## 1. Identity

| Item | Value |
|---|---|
| Release commit | `9139f07e7082830b24757995ac8dc0bf0237a4d5` |
| Tag | `dragonfly-ii-v0.1.0` (annotated, local only), tag object `9f98b4e17e8f1764d8fff1ec8877c23031a839d9` |
| Frozen contract | `bb9021c9`, committed before any implementation or timed measurement |
| Source manifest (`release/DRAGONFLY-II-SOURCE-MANIFEST.sha256`, 19 files) | `b01658df4bc841bd89706fc922f4651dc8db93bec96031ffd8568dbd6539cb4f` |
| Crate package (`release/packages/dragonfly-nfa-0.1.0.crate`, 15 files, 23,108 bytes) | `3e27c7a06e436a921c09b321c6f13301342130eb5abc74703f34c0ec232a7fdf` |
| Source archive of record (`release/packages/dragonfly-ii-v0.1.0-source.tar`, 788,480 bytes) | `b471dec663659d1b6a0a289efbd15cf34bd853e95b4d88132145eb5eda0401bb` |
| `rust/dragonfly/Cargo.lock` | `0e93973509245a4bec131533a0344b5aaa66fc3f644d0d4e5b3489522aa04583` |

The source archive includes `rust/incremental-fst` as well as `rust/dragonfly`, because `dragonfly-chrysalis` depends on it by a path outside the Dragonfly tree. The package is not published (`publish = false`).

## 2. Gate matrix (DN-00 section 10)

| Gate | Status | Basis |
|---|---|---|
| DN-G00 Protected inheritance | PASS | Release commit adds 19 files, all owned by Dragonfly II, plus two additive lines (a workspace member and a lock entry). No Dragonfly I, Chrysalis, Alex, Discovery Virus, `rust/incremental-fst` or Dragonfly I source file changed. |
| DN-G01 Frozen structural contract | PASS_SCOPED | Contract committed (`bb9021c9`) before implementation and timing. Two wording deviations, listed in section 5, await owner decision. No semantic change. |
| DN-G02 Packed compiler integrity | PASS | Every emission is checked by `verify()`. Refusal tests pass, including an 18-rule `ProgramTooLarge` case. The PF-2 load compiles to 14,848 instructions. |
| DN-G03 Independent oracle parity | PASS | Hand fixtures, then 3,000 randomised cases (seed `0x9E37_79B9_7F4A_7C15`) compared with the test-only oracle on complete tuples, captures and byte intervals. |
| DN-G04 Capture correctness | PASS | Fixtures for nested captures, repeated captures (last completed occurrence), ambiguous captures, empty captures as zero-width points and unmatched optionals. |
| DN-G05 Source intervals and boundaries | PASS | UTF-8 byte-interval fixture, region boundaries, `RegionStart` and `RegionEnd` assertions, matches never crossing regions. |
| DN-G06 Determinism and ordering | PASS | `assert_ordered` on every engine output. Scratch reuse equals fresh scratch on random cases. Output sort follows the contract. |
| DN-G07 Resource refusal and explicit completion | PASS | Scan refusals for `TooManyTokens`, `InvalidToken`, `TokensOutOfOrder` and `RegionsNotPartition`. `exhausted_limits_are_reported_explicitly` passes. The standalone example reports `Incomplete(Matches)` under a cap. |
| DN-G08 Operational performance | PASS_SCOPED | PF-1 to PF-4 pass in screen A2 on one host. PF-5 was not exercised and is disclosed as not comparable and not claimed. The common-anchor diagnostic W2 is about 0.47 M tokens/s. |
| DN-G09 Immutable concurrent execution | PASS | `immutable_program_serves_concurrent_scans` passes. |
| DN-G10 Consumer readiness | PASS_SCOPED | Standalone and Pharos examples pass. The Pharos example reports structural candidates only. No live integration, as the contract requires. |
| DN-G11 Reproduction, packaging and identity | PASS_SCOPED | A clean export of the tag reproduces fmt, clippy, crate tests, workspace tests, both examples and `cargo package`. Reproduction needs the tracked sibling `rust/incremental-fst` and an LF checkout (`core.autocrlf=false`). One Chrysalis test marked `#[ignore]` (a 60-second concurrency run from Dragonfly I) was not run. |

Counts over the 12 gates: PASS 8, PASS_SCOPED 4, PARTIAL 0, FAIL 0, NOT_APPLICABLE 0.

## 3. Performance (DN-00 section 6)

Workload W1: 64 rules, 200,000 prepared tokens, one region, release build, single thread, one Windows x86-64 MSVC host.

| ID | Threshold | Screen A1 (pre-correction, failed) | Screen A2 (corrected, authoritative) | Result |
|---|---|---|---|---|
| PF-1 | 0 steady-state allocations | 0 | 0 | PASS |
| PF-2 | ≤ 100 ms, 256 rules, median of 7 | 0.535 ms | 0.922 ms | PASS |
| PF-3 | ≥ 2.0 M tokens/s, median of 7 after 3 warm-ups | 0.667 M (median 299.9 ms) | 6.20 M (median 32.3 ms) | PASS |
| PF-4 | ≥ 2.0 M tokens/s over 10 s; scratch capacity unchanged | 0.535 M, 27 scans | 5.47 M, 274 scans over 10.01 s, 0 allocations during the run | PASS |
| PF-5 | Equivalent subset or disclosed | not exercised | not exercised | Not claimed |

- W1 produced 3,093 matches per scan with status Complete in both screens. The count is consistent, but it is not a parity proof; parity rests on the oracle suite.
- W2 (diagnostic, no frozen threshold): every rule begins with the common anchor 0, which occurs in 30% of tokens. A2 median 423.6 ms, 472,127 tokens/s, 63,803 matches, status Complete.
- Timed experimental budget: A1 15.35 s plus A2 12.37 s, 27.72 s in total, against the 15-minute (900 s) allowance. No re-measurement was made outside the two screens.

**Correction between A1 and A2.** A1 seeded every rule at every position. The correction is exact first-token dispatch. A rule whose first consumers are all literals is seeded only at positions whose token identifier matches one of those literals. Other rules are still seeded everywhere. The change touches only `program.rs` and `exec.rs`. The unit tests, the oracle suite and the fault suite pass after it. A1 is kept as a failed attempt and is not overwritten.

## 4. Verification record

- Unit tests: 27 pass, plus one documentation test. Fixtures, refusals, explicit incompletion, scratch determinism and concurrent immutable use are included.
- Randomised oracle parity: 3,000 deterministic cases pass.
- Fault sensitivity: the suite detects all eight targeted faults (`targeted_faults_are_detected_by_the_suite`). The control run shows no disagreement.
- `cargo clippy -p dragonfly-nfa --all-targets -- -D warnings`: clean. `cargo fmt -p dragonfly-nfa -- --check`: clean.
- Examples: `standalone_consumer` and `pharos_consumer` pass.
- Clean export of `dragonfly-ii-v0.1.0` (attempt 02, `DN-CLEAN-EXPORT-ATTEMPT-02-V01.log.txt`): fmt, clippy with warnings denied, `cargo test -p dragonfly-nfa --locked` (27 + 1), `cargo test --workspace --locked` (every crate passes; one ignored test, the Dragonfly I Chrysalis 60-second concurrency run, not executed), both examples, and `cargo package --locked -p dragonfly-nfa` (15 files, 95.1 KiB uncompressed).

## 5. Deviations and disclosed scope

1. **Oracle location.** The contract says the independent oracle is "an AST interpreter in `tests/`". It is in `src/oracle.rs` under `cfg(test)`. It shares no compiler, executor, closure, merge or dispatch code and is not shipped. This is a wording deviation with no effect on the semantics, and it needs an owner decision.
2. **Match tags.** The contract says every match records its normalization and generation. These tags sit on the result buffer (`Matches::normalization()` and `Matches::generation()`), because one scan has one input. This is a wording deviation and needs an owner decision.
3. **PF-5 not exercised.** No comparison with the Discovery Virus matcher was made. Relative speed is not claimed, as the contract allows.
4. **Common-anchor throughput.** Workloads in which many rules share a frequent first token cannot be pruned by dispatch. W2 runs at about 0.47 M tokens/s. Consumers should expect this.
5. **Reproduction scope.** The clean export needs the tracked sibling `rust/incremental-fst`, and it needs `core.autocrlf=false`. On a machine with `core.autocrlf=true`, a default checkout writes CRLF into the crate files. The blobs are LF, and the export with `autocrlf=false` is byte-identical to them. The source manifest uses blob hashes.
6. **Ignored workspace test.** `dragonfly-chrysalis/tests/concurrency.rs` contains a 60-second run marked `#[ignore]`. It belongs to Dragonfly I, was accepted there, and was not run in this qualification.
7. **Per-match tags and oracle location** are the only contract text departures. No gate threshold was changed.

## 6. Attempts and retained failures

| Attempt | Result | Retained as |
|---|---|---|
| Screen A1 on the pre-correction tree (no commit for that state) | Failed PF-3 and PF-4 | Library run `dn02-screen-a1-v01` (failed) and `receipts/DN-PERF-SCREEN-A1-V01.log.txt` |
| Screen A2 on `9139f07e` | Passed every PF criterion it exercised | Library run `dn02-screen-a2-v01` (succeeded) |
| Clean export attempt 01 (export omitted `rust/incremental-fst`) | Failed at manifest load; no tests ran. Export error, not a product failure | Library run `dn02-clean-export-attempt-01-v01` (failed) and `receipts/DN-CLEAN-EXPORT-ATTEMPT-01-V01.log.txt` |
| Clean export attempt 02 (full sibling included) | Passed every stage | Library run `dn02-clean-export-attempt-02-v01` (succeeded) |

## 7. Not done

No remote push, no public publication, no downstream deployment. Double Wing remains deferred until all three eyes are complete. No change to Dragonfly I, Chrysalis, Alex, Discovery Virus or `rust/incremental-fst`.
