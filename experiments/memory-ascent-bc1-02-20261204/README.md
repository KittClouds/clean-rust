# Memory Ascent · BC1-02 Coordinate Foundry

This isolated Rust successor tests generation-bound computational coordinates over the BC1-01 SQLite substrate. It uses a copied source arrangement with an independently pinned BC1-01 parent; it does not modify or depend on the parent's runtime installation.

## Build and verify

From this workspace, with PowerShell:

```powershell
$env:CARGO_TARGET_DIR = 'G:\memory-ascent-bc1-02-target'
$env:CARGO_BUILD_JOBS = '1'
cargo fmt --all --check
cargo test --locked --features test-fault-injection -- --test-threads=1
cargo clippy --all-targets --locked --features test-fault-injection -- -D warnings
```

Run the bounded descriptive access probe:

```powershell
cargo run --release --locked --bin bc1-02-economics -- results/BC1-02-ECONOMICS.json
```

The probe writes its JSON report and retains its synthetic SQLite databases and backups under `results/synthetic-fixtures/`. It adds a hard 2 GiB Windows Job Object cap when Windows accepts assignment; the report records whether that cap was hard or observational.

## Source map

- `src/generation.rs`: population snapshots, representation passport, packed values, candidate construction and atomic publication.
- `src/store.rs`: BC1-01 persistence implementation plus additive source-head read-set preconditions and verified incremental BLOB range batches.
- `tests/correspondence.rs`: independent synthetic correspondence oracle, reordering, validity, read-set and concurrency controls.
- `tests/interruption_recovery.rs`: inherited interruption cases plus generation publication interruption and backup restoration.
- `results/BC1-02-ECONOMICS.json`: final bounded economics run.
- `results/synthetic-fixtures/`: local-only synthetic databases and supported backups.

All fixtures and outputs are development evidence. No MCP endpoint, real index, legacy content, or production source was integrated.
