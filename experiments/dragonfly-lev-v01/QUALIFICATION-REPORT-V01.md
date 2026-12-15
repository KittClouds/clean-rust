# Dragonfly III · Qualification report · `dragonfly-lev` v0.1.0 (DL-01)

**Directive:** DRAGONFLY-III-DL-01-V01 · **Campaign:** dragonfly-lev-v01 · **Date:** 2026-12-06

## 1. Terminal disposition

**Proposed: `DRAGONFLY_III_PRODUCTION_QUALIFIED_SCOPED`.** Owner acceptance is pending.

Basis:

- No gate failed. Every mandatory gate is PASS, and three are PASS_SCOPED (DL-G08, DL-G11, DL-G12).
- The correctness battery shows zero mismatches across the kernel, the byte adapter, the logical
  dictionary model and the Alex admission profile.
- The Chrysalis adapter meets its required responsibilities. Its limitations are inherent to the
  Chrysalis read path (DL-00 §10) or are documented envelopes. They are listed in §8 and bound the
  release to the stated scope.
- The release is not `PRODUCTION_QUALIFIED` without the scope qualifier, because the limitations in §8
  apply to production use.

## 2. Identity

| Item | Value |
|---|---|
| Release commit | `aa25cbf0` (subject: `DRAGONFLY-III DL-01: dragonfly-lev v0.1.0 kernel, Chrysalis adapter, A1 screen`) |
| Tag | `dragonfly-iii-v0.1.0`, annotated, local only, on `aa25cbf0` |
| Contract commit | `90b84ef2` (DL-00 frozen implementation contract) |
| Baseline | `77d07d79` (DRAGONFLY II closeout) |
| Predecessor tags | `dragonfly-i-v0.1.0`, `dragonfly-ii-v0.1.0`, unchanged |
| Source manifest | `receipts/DL-RELEASE-MANIFEST-V01.sha256`, 111 files from the release commit |
| Calibration source SHA-256 | `82748649BAE39C5DE8BBB7A3658E5CF9E32FD3856633BAAD42B2F83375DCEC3B` |
| Frozen screen source SHA-256 | `D17A74AAF8DFC4113BBEFCE1A9433F2F7E316199BAC0DB83EC220CEBF815BCA8` |
| Toolchain | rustc 1.96.0 (ac68faa20 2026-05-25), Windows 11 Pro |

Note: the release commit was amended once, before the tag was created, to remove a byte-order mark
from the subject line. The tree was not changed by the amendment.

## 3. Gates (DL-00 section 16)

| Gate | Status | Evidence |
|---|---|---|
| DL-G00 protected inheritance | PASS | No diff since `77d07d79` under `rust/incremental-fst`, `phoenix-alex`, `dragonfly-aho` (Dragonfly I), `dragonfly-nfa` (Dragonfly II) or `experiments/discovery-virus-dv-00a-v01`. Workspace changes are additive: `Cargo.toml` +2, `Cargo.lock` +12, no removals. |
| DL-G01 frozen contract | PASS | DL-00 is unchanged since `90b84ef2`. Thresholds are set by A1 (section 13 only). Clarifications are in a separate record. |
| DL-G02 banded state integrity | PASS | 15 kernel unit tests pass, including the nine injected faults, each detected. The band and clipping are checked by the oracle. |
| DL-G03 Levenshtein parity | PASS | Oracle agreement on exhaustive `{a,b}` ≤5, `{a,b,c}` ≤4 and composed/decomposed ≤3, every radius; seeded mixed pairs; seeded long pairs up to 32 scalars; fixtures. |
| DL-G04 OSA parity | PASS | The same batteries under OSA. Restricted OSA is tested to differ from unrestricted Damerau–Levenshtein (`ca`/`ac`/`abc`). |
| DL-G05 conservative pruning | PASS | Exhaustive prefix-viability battery: no nonviable prefix has an admitted continuation. PF-B1 measured the pruning benefit (section 4). |
| DL-G06 UTF-8 correctness | PASS | Every byte sequence ≤2; every sequence of length 1–4 over 21 probe bytes; every 3-byte lead against `"€"`; seeded 4-byte cases; checked against `str::from_utf8` and the oracle. |
| DL-G07 refusal and completion | PASS | Typed refusals tested (key limit inclusive, batch limit, whole-batch refusal, query length, radius). Status tested: a work budget returns a genuine subset, and a result cap is exact. The buffer-scan bound is a disclosed limitation (§8). |
| DL-G08 operational performance and allocation | PASS_SCOPED | Screen: ALL GATES PASS. Allocation counts are zero. Thresholds are regression bounds calibrated to this machine, not absolute targets (§4, §10). |
| DL-G09 Chrysalis logical search integration | PASS | Logical model over 40 rounds of inserts, removals, overrides, bulk loads and rebuilds, across buffered and persisted entries. Compared with the oracle over complete logical keys. 8 + 3 integration tests pass. |
| DL-G10 snapshot consistency and immutable execution | PASS | A snapshot keeps its revision's answers after later writes and rebuilds. Its identity is carried in each answer. Checkpoint and restore round-trip the logical state. |
| DL-G11 consumer readiness | PASS_SCOPED | Standalone, Chrysalis and Pharos-oriented examples run. The Pharos selection matches a transcription of the legacy selection on 1,500 seeded cases. Scope eligibility is a simple example rule. These are demonstrations, not a production consumer. |
| DL-G12 reproduction, packaging and identity | PASS_SCOPED | Clean export passes all tests and clippy. Harness builds from the export. Manifest matches 111/111. Kernel `cargo package` with verification passes. Chrysalis packaging was listed only, not verified (§6). |

## 4. Authoritative screen

Receipt: `receipts/DL-SCREEN-01.json`. Disposition: **ALL GATES PASS**. The run included the W4
confirmation at 200,000 keys.

| Gate | Measured | Frozen threshold (A1) | Result |
|---|---:|---:|---|
| PF-A1 kernel / byte allocations | 0 / 0 | 0 / 0 | PASS |
| PF-A2 throughput (median of 7) | 18.09 M transitions/s | ≥ 11.6 M/s | PASS |
| PF-B1 pruned / unpruned scan | 0.224 | ≤ 0.50 | PASS |
| PF-B2 W0 latency (25k, radius 1) | 1,609.6 µs/query | ≤ 2,500 µs | PASS |
| PF-B2 W1 latency (25k, radius 2) | 4,724.8 µs/query | ≤ 7,100 µs | PASS |
| PF-B3 dirty / base (reported) | 1.43 | none | reported |
| PF-B3-correct (W3 model checks) | 0 mismatches | 0 | PASS |
| PF-B4 W4 latency (200k, median of 5) | 3,795.5 µs/query | ≤ 5,800 µs | PASS |
| CORRECTNESS (scan checks, W0–W2) | 0 mismatches, 0 incomplete | 0 | PASS |

W2 (dense population, 60 stems) is reported without a threshold: 1,701.4 µs/query, 25,000 matches per
pass, 0 mismatches. The release does not gate W2.

## 5. Measurement budget

Budget: 900 s aggregate wall-clock (DL-00 section 13). Ledger: `receipts/DL-BUDGET-LEDGER-V01.json`.

| Run | Seconds | Status |
|---|---:|---|
| Calibration 01 | 55.021 | superseded (pre-cache code), counted |
| Calibration 02 | 46.272 | basis for A1, counted |
| Screen (includes W4 confirmation) | 46.419 | ALL GATES PASS, counted |
| **Total** | **147.712** | remaining 752.288 s |

Correction cycles used: 0. Separate confirmation runs: 0. Builds, tests, clippy, packaging and audit
are not measured runs and are not in the ledger.

## 6. Verification performed

- **Tests** (`cargo test -p dragonfly-lev -p dragonfly-lev-chrysalis`): 15 kernel unit tests, 7 oracle
  integration tests, 8 dictionary tests, 3 logical-model tests. All pass. The Pharos example test
  passes (1, run with `--example`).
- **Lint and format:** `cargo clippy --all-targets -- -D warnings` passes for both crates.
  `cargo fmt --check` passes.
- **Clean export** from `git -c core.autocrlf=false archive aa25cbf0`: all tests, clippy and the
  harness release build pass from the export.
- **Manifest:** `sha256sum -c` against the export: 111 OK, 0 failures.
- **Kernel package:** `cargo package -p dragonfly-lev` passes, including the verification build.
- **Chrysalis package:** only the file list was produced (`--no-verify --list`). Verification was not
  run, because `dragonfly-lev-chrysalis` depends on the unpublished `incremental-fst` by path. The
  verification build would resolve that name against the registry.
- **Dependencies:** `dragonfly-lev` has no dependencies. `dragonfly-lev-chrysalis` depends on
  `dragonfly-lev`, `incremental-fst` (path), `fst` 0.4.7 and the serde proc-macro tree.
- **Advisories:** `cargo audit` 0.23.0 against the RustSec database (1,617 advisories, fetched during
  this session), 26 locked crates: no findings, exit 0.

## 7. Changes after the screen

- The verification batteries were extended after the screen: `{a,b}` to length 5, composed and
  decomposed forms, seeded long cases up to 32 scalars, exhaustive byte probes to length 4, the §2
  discriminating fixtures, and bulk loads in the logical model. These change tests only.
- Three examples, a production guide and a clarification record were added.
- No file under `src/` changed after `DL-SCREEN-01.json` was written. This was checked by
  modification time, and the source in the release commit is the source that was measured.
- Correction cycles: none.

## 8. Residual limitations

| ID | Limitation | Source |
|---|---|---|
| R1 | The work budget bounds traversal `accept` calls only. The buffer scan runs to completion and is not bounded in time. The read lock is held for the whole search. | DL-00 §10 |
| R2 | `viable` is conservative. Pruning keeps some non-accepting paths. The cost is measured by PF-B1, not zero. | DL-00 §5 |
| R3 | The 200,000-key envelope is documented and not enforced by the adapter. Keys above 256 bytes are refused. | DL-00 §11 |
| R4 | Alex parity is claimed only for §8.1–8.6 and the three selection priorities. The legacy silent refusal above 32 scalars is replaced by an explicit `Unsupported`. | DL-00 §8.4 |
| R5 | The legacy first-character comparator was not exercised. It is optional under §16. | DL-00 §13, §16 |
| R6 | Calibration and the screen are one run each, on one machine. Variance across sessions and hardware is not measured. | this report |
| R7 | Thread safety of the dictionary was not qualified. The budget uses `Rc`, so the automaton is single-threaded. | this report |
| R8 | Normalization is not performed by the kernel. Composed and decomposed forms stay distinct. | DL-00 §3 |
| R9 | "Older readers" in §14 are covered by snapshot-immutability and checkpoint tests. No on-disk format is tested. | DL-00 §14 |
| R10 | The adapter package was not verified (§6). | this report |
| R11 | Verification batteries were extended after the screen (§7). | this report |
| R12 | The Pharos example's scope rule and anchor construction are illustrative consumer code. | DL-00 §8 |
| R13 | Grapheme-cluster distance, Unicode normalization and fuzzy substring scanning are outside V01. | DL-00 §17 |

## 9. Negative and development evidence

These are defects found and fixed before the authoritative screen. None is a measured run.

| ID | Finding | Resolution |
|---|---|---|
| N1 | The planned `BandBoundary` fault was an equivalent mutant: negative columns are never read. | Moved to the zero-column boundary `i_new - 1`. Detected by the batteries. |
| N2 | A test asserted radius 3, which the envelope refuses. | Removed the assertion. |
| N3 | Verdicts were recomputed on every step. Calibration 01 W0 was 2,423 µs/query. | Verdict cached at state construction. Calibration 02 W0 was 1,620 µs/query (same machine; PF-A2 went from 17.72 to 17.49 M/s, essentially unchanged). |
| N4 | `force_rebuild` can defer by a minimum interval, so tests could not assume a rebuild. | Returns `FstChangeType`. Tests assert `FstRebuilt` only when forced. |
| N5 | The dirty-buffer workload could not observe rebuilds. | Mutations return change types. The W3 workload counts them. |
| N6 | Clippy `if_same_then_else` on identical `j < 0` and `j > n` branches. | Merged. |
| N7 | An invalid `0x200K` literal in the harness. | Corrected to `0x0020_0000`. |
| N8 | Harness tally closures did not type-check because insert and remove returned `()`. | Return `FstChangeType`. |
| N9 | Examples and tests were not rustfmt-clean. | Formatted. Formatting-only change. |

## 10. Decisions for the owner

1. **Accept or amend the disposition** `DRAGONFLY_III_PRODUCTION_QUALIFIED_SCOPED`.
2. **Thresholds.** The A1 thresholds are regression bounds calibrated to this machine (1.5× latency,
   two thirds of throughput). DL-00 names no absolute targets. If absolute targets are wanted, they
   need a new amendment and a new campaign. They cannot be applied to this screen.
3. **Work budget and result cap.** `Limits::ENVELOPE` (20,000,000 accept calls; 10,000 results) are
   proposals, not measured guarantees.
4. **200,000-key envelope.** It is documented, not enforced. Decide whether the adapter should refuse
   inserts above it.
5. **Thread safety.** Qualify it before any multi-threaded consumer uses the dictionary.
6. **Packaging of the adapter.** Either publish `incremental-fst` so the adapter can be verified, or
   accept the file-list-only packaging for this release.
7. **Double Wing** remains deferred. It begins only on its own commission after this eye reaches its
   terminal disposition.

## 11. Library registration

Pending. Registration is performed after this report is committed. Its keys and readback will be
recorded in `receipts/DL-LIBRARY-REGISTRATION-V01.json`, including preserved superseded and failed
attempts.

## 12. Left untouched

Pre-existing uncommitted changes in unrelated paths were not staged or committed. These include
`experiments/Claudia/README.md` and the `experiments/discovery-virus-dv-00a-v01/artifacts/receipts`
files.
