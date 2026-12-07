# DV-00A.2 Execution Contract V01 (`DV00A2-EXECUTION-CONTRACT-V01`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Authorized by:** `OWNER:GO · DISCOVERY VIRUS II` (`DV-00A.2 · The Contextual Field`, 2026-12-05)  
**Contract role:** Prospective execution freeze pinning the Rust source tree, compiler/profile, compiled `dv00a2.exe`, synthetic populations (`101`/`202`/`303`), R05 reference inputs, Stage A–C protocols, G2 proposed developmental targets, and continuous host CPU telemetry policy prior to running the `3×5×30` timed benchmark & replay suite.

---

## 1. Frozen Source, Compiler, Lockfile & Executable Identity

From [`artifacts/receipts/SOURCE-FREEZE.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/SOURCE-FREEZE.json):

- **Compiler:** `rustc 1.96.0 (ac68faa20 2026-05-25)`
- **Cargo profile:** `release: opt-level=3, lto=thin, codegen-units=1, panic=abort`
- **External dependencies (`Cargo.toml` `[dependencies]`):** empty (`0` dependencies)
- **`Cargo.toml` SHA-256:** `190d8d41bd04ab4cfce8181aa5da32116f6bd74de106276320bf6e1de2209e09`
- **`Cargo.lock` SHA-256:** `9ded499a86b82a05414c61c931aa5909c52d5cea1f11ca0122399856bf43233e`
- **Rust `src/` tree (`24` files) SHA-256:** `807b26699390cc5004b89df894a456c63d654466b67fec5c6cbe8da75f8e0675`
- **Frozen `target/release/dv00a2.exe` SHA-256:** `bb667b54cb6a712815608fc33472837d39c04a60d831695f1a1ba91bbaf025ff`
- **Unit suite (`cargo test --release`):** `28/28` passed, `0` warnings under `cargo clippy --all-targets --release -- -D warnings`.

---

## 2. Frozen Populations & Reference Inputs

- **Shortrun (performance-only, zero learning/accuracy use):** [`docs/shortrun.md`](file:///C:/code%20land/clean-rust/docs/shortrun.md) — `159,398` bytes, SHA-256 `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`.
- **R05 Entity Registry (performance-only `A0`/`A1_COMBINED` input, zero learning supervision):** `C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\entity-registry-v1.json` — `14,704` bytes, SHA-256 `d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7`.
- **Synthetic 3,840-Doc Population (`POPULATION-MANIFEST.json`):** `12` families × `80` roots/family × `4` variants = `3,840` docs; partitioned per family as `40` acquisition / `10` qualification / `10` calibration / `20` locked eval roots (`1,920 / 480 / 480 / 960` docs), nested `S8 / S32 / S128` grounded seed budgets (`40 / 160 / 640` mentions across 5 classes), primary seed `101`, secondary seeds `202` and `303`.
- **Synthetic Scale Panels (`159,398 B` `1x`, `318,796 B` `2x`):** `panel_diverse_1x`, `panel_trigger_flood_1x`, `panel_repeated_bucket_1x`, `panel_diverse_2x`.

---

## 3. Benchmark Protocol & G2 Proposed Developmental Targets

- **Subprocess protocol:** `3` fresh processes × `5` warmups × `30` measured repetitions = `90` retained observations per `(arm, workload)`.
- **Measured arms:** `A0`, `A1`, `A1_COMBINED`, `A2_GLOBAL`, `A3_PERCEPTRON`, `A3_LOGISTIC`, `A4_BOUNDED` — timed end-to-end from raw UTF-8 bytes in memory through preprocessing, candidate proposal, `C0..C4` feature extraction, scoring, and materialized provisional recognition output (`0` document-derived cached state across calls).
- **Proposed G2 developmental targets (inherited from `note_c398bac394784934`, never tuned on eval):**
  - Quality: `>= +0.05` absolute exact-span F1 over `A1` baseline, novel-surface recall `>= 0.60`, precision `>= 0.80` on locked synthetic eval (`S32` primary), paired 5,000-resample root bootstrap CIs reported.
  - Latency design target: full-path `p50 <= 50 ms` (`p95 <= 100 ms`) across `159,398 B` workloads and `shortrun.md`.
- **Isolation policy:** Sample `GetSystemTimes` across every child benchmark window; classify host contention honestly as `PROVISIONAL_PARTIAL_ISOLATION` if median CPU > 15% or max > 25%.
- **Hard terminal boundary:** Stop after DV-00A.2; no `A5`, `A6`, generational promotion, or production changes.
