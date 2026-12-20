# FFQ-05 · Toolchain, feature matrix and clean-checkout reproduction

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-05 · Date: 2026-12-06
Status: verification record. Not a release decision.
Tested code: commit `9be14d2a`. This record is committed after it.
Receipt: `receipts/ff05-toolchain-and-matrix-v01.json`. Logs stay in the session scratchpad. The receipt records their SHA-256.

## 1. Toolchain

- Pin: `rust/incremental-fst/rust-toolchain.toml`, channel `1.96.0`, components `rustfmt` and `clippy`.
- Installed by name on this machine with owner approval: rustc 1.96.0 (ac68faa20 2026-05-25), cargo 1.96.0 (30a34c682), rustfmt 1.9.0-stable (ac68faa20c), clippy 0.1.96 (ac68faa20c).
- Matrix runs before the install used `cargo +stable`. Stable was the same compiler, with the same version string and hash. The results agree between the two sets of runs.
- The install's rustup self-update step reported a link error on `cargo-miri.exe`. rustup 1.29.3 still works. I did not investigate that error further.
- The comment in `rust-toolchain.toml` still says the 1.96.0 install was not made. It is comment-only and out of date. It will be corrected with the release commit in FFQ-07.

## 2. Feature matrix (pinned, plain `cargo`)

| Configuration | Command | Passed | Failed | Doctests |
|---|---|---:|---:|---:|
| Default (`serde`) | `cargo test` | 94 | 0 | 2 pass |
| No default features | `cargo test --no-default-features` | 77 | 0 | not run |
| `mmap` alone | `cargo test --no-default-features --features mmap` | 78 | 0 | not run |
| `pulse` alone | `cargo test --no-default-features --features pulse` | 77 | 0 | not run |
| All features | `cargo test --all-features` | 95 | 0 | 2 pass |
| Clippy, all targets, all features | `cargo clippy --all-targets --all-features` | — | — | 0 diagnostics |

Each test run covers 8 test binaries. The doctest counts come from `cargo test --doc`.

## 3. Formatting

- `cargo fmt --check` reports 23 hunks in 8 files. All 23 are present in the pre-FFQ baseline `08c04d90`:
  - `src/arena_failure_tests.rs` (3), `src/core.rs` (3), `src/map/arena.rs` (1), `src/predicate_differential_tests.rs` (1), `src/rollback_tests.rs` (3), `src/types.rs` (2), `tests/v02_contracts.rs` (6), `tests/v02_differential.rs` (4).
- They were not reformatted. These files are protected candidate source, and changing them would change the lineage recorded in FFQ-00. Every file this campaign wrote is clean.
- Residual R-FMT. See §9.

## 4. Unsafe review

- Three unsafe sites exist. All are behind the opt-in `mmap` feature:
  - `src/core.rs`: `persisted_from_mmap`, an `unsafe fn`. It maps the file read-only with `memmap2` and carries a `# Safety` comment.
  - `src/map/mod.rs` and `src/set/mod.rs`: `from_persisted_mmap`, each a `pub unsafe fn` with a `# Safety` contract. The caller must not modify, truncate or replace the file while the mapping is alive.
- A guard was added in `src/lib.rs` (commit `9be14d2a`): `#![cfg_attr(not(feature = "mmap"), forbid(unsafe_code))]`. Without `mmap`, any unsafe code in the crate fails to compile. The default, no-default and `pulse` suites all compile and pass under the guard.
- The qualified configuration is default features without `mmap` (D-04), so the qualified build contains no unsafe code in this crate.
- Transitive dependencies were not reviewed line by line. `fst` has no unsafe in its source, per the FFQ-00 reading.

## 5. Dependencies and advisories

From `Cargo.lock`:

| Role | Crates and versions |
|---|---|
| Runtime, always | `fst` 0.4.7, with `memchr` 2.8.3 |
| Runtime, `mmap` only | `memmap2` 0.9.12, with `libc` 0.2.191 |
| Runtime, `serde` (default) | `serde` 1.0.229, `serde_core` 1.0.229, `serde_derive` 1.0.229 |
| Build-time macro chain (`serde_derive`) | `proc-macro2` 1.0.107, `quote` 1.0.47, `syn` 3.0.10, `unicode-ident` 1.0.27 |
| Dev-only | `serde_json` 1.0.154, with `itoa` 1.0.19 and `zmij` 1.0.23 |

- **Advisory check: not run.** `cargo-audit` is not installed, and no advisory database was consulted.
- Residual R-ADV. See §9.

## 6. Clean-checkout reproduction

- Exported from commit `9be14d2a` with `git archive`, so no working-tree state is included. Built and tested with `cargo test --locked` under the pinned toolchain.
- Result: 94 tests passed, 0 failed, in the default configuration. The default-configuration run is recorded in the receipt.
- Earlier, under `cargo +stable`: default 94 with 2 doctests, no-default 77. Both agree with the pinned run.
- Line endings: the repo has `core.autocrlf=true`, and `git archive` writes CRLF line endings. The exported `Cargo.lock` and the committed blob therefore differ in bytes. With CRs removed, both have SHA-256 `ab5377e0…`. The build did not change the exported lockfile: its hash is the same before and after.

## 7. Baseline re-run at `08c04d90` (pre-FFQ)

- Default features (`serde` and `mmap`), `cargo test --locked`: 72 unit and integration tests and 2 doctests, 74 in total, 0 failed.
- The FFQ-00 receipt recorded 72 for this commit. That receipt used `cargo test --all-targets`, which skips doctests. The counts reconcile.
- This baseline re-run used `cargo +stable`, the same compiler. It was not re-run under the pin.

## 8. Gate status

- **FF-G13 (dependency and unsafe integrity): partial.** Unsafe sites reviewed; qualified build guarded; advisory check not run; transitive dependencies not reviewed.
- **FF-G14 (toolchain and clean-checkout reproduction): partial.** Pin installed and used; clean checkout reproduced on Windows x86-64. The declared `rust-version = "1.85"` is not verified, and the pin comment is stale.
- **FF-G15 (feature and build verification): partial.** Default, no-default, `mmap`, `pulse` and all-features suites pass, with doctests and clippy clean. `cargo fmt --check` still fails on the 23 baseline hunks.

## 9. Residuals and owner items

- **R-FMT.** 23 baseline formatting hunks remain. Options: a dedicated formatting-only commit that updates the crate-source manifest, or accept them as a documented residual.
- **R-MSRV.** The declared `rust-version = "1.85"` is not verified. Verifying it needs a 1.85 toolchain, which is a download and needs owner approval.
- **R-ADV.** No advisory audit has been run. It needs `cargo-audit`, which is a download and needs owner approval.
- **R-PIN-COMMENT.** The comment in `rust-toolchain.toml` is stale. Corrected in FFQ-07.

## 10. Not covered

- Platforms other than Windows x86-64.
- Release-profile test runs. Release performance was measured in FFQ-04. Release correctness tests were run in FFQ-03 for the concurrency suite only.
