# The Memory Ascent · BC1-01

Native Rust persistence foundation for exact payload bytes, stable resource identity, immutable revisions, version-bound typed relations, and atomic idempotent publication.

## Status and boundary

BC1-01 has completed its bounded engineering gates and is ready for Coordinate Foundry review. The only authoritative runtime store is one SQLite database. The workspace is standalone and does not require a Phoenix or Library installation. No old corpus was imported. No retrieval index, semantic machinery, external service, MCP transport, or production integration is included. BC1-02 has not started.

## Build and verification

From this directory in PowerShell:

```powershell
$env:CARGO_TARGET_DIR = 'G:\memory-ascent-bc1-01-target'
$env:CARGO_BUILD_JOBS = '1'
cargo fmt --all --check
cargo test --features test-fault-injection -- --test-threads=1
cargo clippy --all-targets --features test-fault-injection -- -D warnings
```

The release economics fixture is a descriptive, single-run synthetic workload:

```powershell
cargo run --release --bin bc1-economics -- .\results\my-run
```

It refuses to overwrite an existing database in the destination. It writes a synthetic SQLite fixture, supported backup, JSON measurements, and report digest into that run directory. The fault-injection feature is for disposable test processes only.

## API outline

`Database` exposes resource and revision lookup, exact payload retrieval, bounded binary and UTF-8 range reads, deterministic forward/reverse relation lookup, atomic `ChangeSet` publication with expected-head conditions and idempotent replay, integrity inspection, checkpointing, and SQLite online backup. Application code receives typed Rust methods; arbitrary SQL is not the intended interface.

## Persistence model

Five application tables (`payload`, `resource`, `revision`, `relation`, `commit_log`) and three explicit lookup indexes. Payloads deduplicate by SHA-256 only within this database; digest matches are verified against length and bytes. Resource and revision identities remain independent of payload identity. Immutable history is guarded by database triggers and checked foreign keys.

See [BC1-01-FOUNDATION-CONTRACT.md](BC1-01-FOUNDATION-CONTRACT.md), [BC1-01-VERIFICATION-RECEIPT.json](BC1-01-VERIFICATION-RECEIPT.json), [BC1-01-ECONOMICS.json](BC1-01-ECONOMICS.json), and [BC1-01-SCIENTIFIC-CLOSEOUT.md](BC1-01-SCIENTIFIC-CLOSEOUT.md).
