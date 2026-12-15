# REFINERY RF0102 · Dependency closure audit

**Command scope:** locked, offline `genesis-core`; features `refinery_diagnostics,w1_active,idx_p1`.

## Results

- Normal runtime closure: 31 unique package/version entries including the two GENESIS packages.
- Normal plus build closure: 36 entries.
- Direct normal dependencies: `blake3`, `genesis-types`, `hashbrown`, `memmap2`, `serde`, `serde_json`, `sha2`, `anyhow`.
- Development-only direct dependency: `tempfile`.
- SQLite (`rusqlite`, `sqlx`, `libsqlite3-sys`), ONNX (`ort`, `onnxruntime`) and WGPU packages were absent from the audited runtime/build closure.
- The A002 workspace lockfile remained unchanged: SHA-256 `6a243fd544e4fb2b49ee956a7bec4cdf0e27d5781fc1fb9db4e6d45cde07677c`.

The lockfile's total byte size is not used as a proxy for runtime weight. The actual package tree is captured in `receipts/RF0102-DEPENDENCY-TREE-NORMAL.txt` and `receipts/RF0102-DEPENDENCY-TREE-NORMAL-BUILD.txt`; machine-readable counts and package lists are in `receipts/RF0102-DEPENDENCY-CLOSURE-V01.json`.

The final release package contains only `genesis-types`, `genesis-core`, their examples, and the lockfile needed to build that package. It does not include Inspector, Phoenix adapters, graph crates, SQLite, neural runtimes, or WGPU. Its isolated package build is recorded separately from the full experiment workspace.
