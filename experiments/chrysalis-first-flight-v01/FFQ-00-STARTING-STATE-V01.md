# FFQ-00 · Starting state

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-00 · Date: 2026-12-06
Branch: `lexicon-chrysalis-first-flight-v01` (local; not pushed)
Status: FFQ-00 record. Engineering evidence, not a release decision.

## 1. Starting candidate (FF-G0)

| Item | Value |
|---|---|
| Starting commit | `08c04d90f04b61955d4e9b97d6d180ef4407b79a` (Chrysalis Pulse V01 terminal candidate) |
| Starting tree | `eb36d37f42c863908898e9b9616adfe4143499db` |
| Predecessor | `f0009cca` (Chrysalis V02 closeout), Pulse candidate on `lexicon-chrysalis-pulse-v01` |
| Crate | `rust/incremental-fst` (`incremental-fst` 0.1.0, `publish = false`) |
| Source manifest | `manifests/crate-source-manifest-v01.json` (20 files: `Cargo.toml`, `Cargo.lock`, `src/**/*.rs`; SHA-256) |
| Pulse instrument | `pulse` feature, off by default; `src/pulse.rs` and the pulse-gated constructors in `types.rs` |
| Unrelated working-tree changes | Present and preserved. Not part of this release. Not staged or committed by FFQ-00 |

The branch was created from the Pulse terminal commit with `git switch -c`, so no file in the working tree changed at branch creation.

## 2. Toolchain and dependency identities

| Item | Identity |
|---|---|
| Rust | `rustc 1.96.0 (ac68faa20 2026-05-25)` |
| Cargo | `cargo 1.96.0 (30a34c682 2026-05-25)` |
| Repository toolchain pin | None yet. FFQ-05 adds `rust-toolchain.toml` |
| Locked `fst` | 0.4.7 |
| Locked `memmap2` | 0.9.12 (optional, `mmap` feature) |
| Locked `serde` / `serde_core` | 1.0.229 (optional, `serde` feature) |
| Locked `serde_json` | 1.0.154 (dev-dependency) |
| Lockfile | `rust/incremental-fst/Cargo.lock`, tracked in git |

## 3. Pulse terminal disposition and retained settings (FF §4)

- **Pulse disposition:** `PULSE_PARTIAL` (`experiments/chrysalis-pulse-v01/PULSE-TERMINAL-DISPOSITION-V01.json`).
- **Selected policy:** P0, the inherited policy. It is the only policy that passed the responsiveness gate in every cell, on screening and confirmation seeds. The directive's instruction to preserve P0 as the initial production policy is therefore followed.
- **Retained consolidation settings,** read from code on this commit:

| Setting | Value | Source |
|---|---|---|
| Rebuild on additions | 10,000 live buffer entries (inclusive: `live >= threshold`) | `DEFAULT_REBUILD_ADDS_COUNT` in `types.rs` |
| Rebuild on deletions | tombstones / persisted length ≥ 0.3 (`f32`) | `DEFAULT_REBUILD_DELS_RATIO` in `types.rs` |
| Minimum rebuild interval | unset (`None`) | `FstConfigOptions::default` |
| Arena compaction | floor 4,096 bytes; dead bytes strictly more than half of the arena (`dead * 2 > len`) | `COMPACT_MIN_BYTES` and `CompactionRule::PRODUCTION` in `core.rs` |
| Arena addressing | `u32` offsets; exhaustion is an error (`try_insert`, `try_remove`) | `ARENA_LIMIT`, `set/arena.rs`, `map/arena.rs` |

## 4. Scientific and engineering residuals inherited from Pulse

The full list is in `PULSE-TERMINAL-DISPOSITION-V01.json`, residuals R-01 to R-14. Those that FF must resolve or scope:

| Residual | FF owner |
|---|---|
| Bulk operations (`bulk_insert`, `finish_bulk_operations_and_rebuild_if_needed`) not exercised by the Pulse harness | FFQ-01 (mutation and bulk) |
| Concurrency and lock behaviour not measured | FFQ-03 |
| Failure and rollback cases beyond injected rebuild failure | FFQ-01 |
| Persistence, checkpoint and restore under the policy | FFQ-02, FFQ-07 |
| Absolute pauses of 0.3–1.1 s for P0 at base 200,000, no absolute limit set | FFQ-04 (absolute targets) |
| W5 pending residue (about 80,000 at base 200,000, not bounded) | FFQ-04 (decision required) |
| W2 base-50,000, ratio-0.15 compaction identity unexplained; byte totals provisional | FFQ-04 (not a selection input) |
| Retained data capacity after rebuild (up to ~16 × live) | FFQ-04 (capacity) |
| No toolchain pin | FFQ-05 |
| F14 (external raw FST validation): `from_data` checks the header only | FFQ-02 |
| `unsafe` mmap constructors (`from_persisted_mmap`) | FFQ-02 |

## 5. FFQ-00 baseline verification (default features)

Command: `cargo test --all-targets` in `rust/incremental-fst`, debug profile, on this commit. Receipt: `receipts/ff-baseline-default-test-v01.json`, which records the full log's SHA-256. The full log is kept outside version control because the repository ignores `*.log`.

| Target | Passed | Failed |
|---|---|---|
| unit tests (`src/lib.rs`) | 29 | 0 |
| `tests/e2e.rs` | 19 | 0 |
| `tests/v02_contracts.rs` | 21 | 0 |
| `tests/v02_differential.rs` | 3 | 0 |
| examples (`bench_trace`, `demo`) | 0 | 0 |
| **Total** | **72** | **0** |

`--all-targets` does not run doc-tests. Doc-tests are recorded as not yet run in this baseline and are covered in FFQ-06.

## 6. What FFQ-00 does not establish

- No gate beyond FF-G0 is passed. Verification of the other gates is in `FF-GATE-MATRIX-V01.json`.
- No production decision is made. The provisional decisions in `FFQ-00-PRODUCTION-CONTRACT-V01.md` are recommendations for FFQ-02 and FFQ-05 to test.
