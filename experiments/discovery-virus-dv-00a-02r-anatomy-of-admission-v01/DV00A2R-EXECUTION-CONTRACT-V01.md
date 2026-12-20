# DV-00A.2R Execution Contract V01 (`DV00A2R-EXECUTION-CONTRACT-V01`)

**Campaign:** `discovery-virus-dv-00a-02r-anatomy-of-admission-v01`  
**Contract role:** Prospective execution freeze pinning source hashes, compiler configuration, binary SHA-256, pinned inputs, benchmark protocol, and containment boundaries prior to running `dv00a2r.exe all`.

## 1. Frozen Source, Compiler, Lockfile & Binary Identity

From [`SOURCE-FREEZE.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02r-anatomy-of-admission-v01/SOURCE-FREEZE.json):

- **Compiler:** `rustc 1.96.0 (ac68faa20 2026-05-25)`
- **Cargo profile:** `release: opt-level=3, lto=thin, codegen-units=1, panic=abort`
- **External dependencies:** `[dependencies]` empty (`0` crates)
- **`Cargo.toml` SHA-256:** `903cd577fab2b3ce1b59d3e3e1fee8410292d2decd6713bd482056ca9746264f`
- **`Cargo.lock` SHA-256:** `33eadfabefbfb83eda254b01518ff4e986d6cfdcce01b783368461e5a868ee07`
- **Rust `src/` tree (`26` files) SHA-256:** `363b9cd06eb39c634b90de17e6dd1044634da203709c9076b5ceeb4283be5a69`
- **Frozen `target/release/dv00a2r.exe` SHA-256:** `f5a415654e5e9d8010eb860ab0984fc3591c02dbd536c2590a9c0e68b29b3e90`
- **Tests & Hygiene:** `cargo fmt --all -- --check` clean, `cargo clippy --all-targets --release -- -D warnings` clean, `cargo test --release` **28/28 passed**.

## 2. Pinned Inputs & Terminal Stop Boundary

- **`docs/shortrun.md`:** `159,398` bytes, SHA-256 `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3` (performance-only)
- **R05 Entity Registry:** `C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\entity-registry-v1.json` (`14,704` B, SHA-256 `d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7`)
- **DV-00A.2 V01 Parent (`discovery-virus-dv-00a-02-contextual-field-v01`):** Preserved unmodified on disk; `POPULATION-MANIFEST.json` SHA-256 `b718de066aa674cea2874d9e2a37305e64d370ea7eceb7b6cd51cd9b1a561e56`.
- **Fresh Panel (`R5`):** `FRESH-EVAL-R5`, `seed = 777`, `480` docs, `panel_sha256 = 7d8f1ceec24af501e0cc205ff21588e78683eb1a57cfc1510227ed89b6826c1b` (`0` surface overlap with V01 dev pop).
- **Hard Stop:** Stop cleanly after `R0–R5` reconciliation and residual analysis (no `A5`, `A6`, or generational promotion).
