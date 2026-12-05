# Memory Ascent II-02A · Execution Receipt

## Authorized scope

Owner-directed `MEMORY-ASCENT-II-02A-V01`; source anatomy, bounded numerical evaluation, physical-format/access investigation, process-memory observations, and integration design findings only. No model inference, GENESIS changes, production data, SQLite generation publication, production wiring, or II-02B execution.

## Final executable and commands

- Candidate: `II-02A-DEV-V03`.
- SHA-256: recorded in `runs/ii-02a-dev-v03/MEASURED-EXECUTABLE.json` and `II-02A-EVIDENCE-MANIFEST.json`.
- Toolchain: rustc/cargo versions recorded in `II-02A-EXECUTION-ENVIRONMENT.json`.
- Cargo target: `G:\memory-ascent-ii-02a-target`, linked through this workspace's `target` junction.
- Build profile: release, opt-level 3, fat LTO, one codegen unit, panic abort, incremental off.
- Validation: `cargo fmt --check`; `cargo test --release --offline` (4/4); `cargo clippy --release --all-targets --offline -- -D warnings` (clean).
- Parent regression: TurboQuant crate `cargo test --release --offline`, 20 substantive tests passed, zero failed; archived test binaries and output are under `runs/ii-02a-dev-v01/bin/parent-tests/` and `runs/ii-02a-dev-v01/parent-cargo-test.log`.

## Measurement contract

Two row counts (256 and 4,096), one 768-dimensional space, four deterministic geometries (isotropic, clustered, anisotropic, near-tied), 2-bit and 4-bit quantization, 32 precomputed queries per case, top-64 candidate search, and three timing repetitions per query. The exact ranking reference is an independent `f64` dot-product implementation with ascending row index for exact ties. Top-1 agreement excludes reference margins `<= 1e-6`; those queries are counted separately. Candidate reranking is compared both with the independent f64 reference and the crate's f32 full-scan kernel.

The corrected V03 replay opened 8 `.phxe1` files and 16 `.phxq1` artifacts in a separate process and matched all 16 output digests. Fresh open timings include full section hashing and validation.

## Deviations and preserved attempts

V01 replay timings used microseconds in fields labeled milliseconds and lacked the near-tie/f32-kernel controls. V02 used a stale standalone executable and repeated the old schema. Both are preserved unchanged with errata. Only V03 supplies final reported measurements. See `II-02A-FAILURE-AND-ERRATA-LEDGER.md`.
