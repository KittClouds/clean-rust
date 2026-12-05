# GE-03I dependency closure audit v1

Inspection was run against the locked A002 workspace. The Inspector normal closure contains 70 unique package/version pairs (68 package names). Including build dependencies gives 77 pairs (75 names), adding seven build-only package/version entries. The inherited `genesis-compose` closure is 69 normal and 76 normal-plus-build pairs.

Exact package-name checks found no SQLite, ONNX Runtime, or WGPU packages in any of those four closures. This is a package reachability result, not an inference from lockfile size. `ash` was checked as an exact name so it cannot be confused with names such as `foldhash`.

The current A002 lockfile is 51,786 bytes; the parent standalone lockfile is 51,459 bytes (difference +327 bytes). The historical “about 16 KB to 51 KB” comparison is not reproduced by these current files; the actual parent is already about 51 KB.

Direct Inspector dependencies declared in `crates/genesis-inspect/Cargo.toml`: blake3, genesis-compose, genesis-coordinates, genesis-core, genesis-graph, genesis-phoenix-adapter, genesis-types, phoenix-analysis-contract, phoenix-document-producer, phoenix-workspace, serde, serde_json, sha2.

The Inspector adds no model runtime, database runtime, or graphics runtime. It links the existing GENESIS crates and Phoenix analysis/document/workspace libraries. The shared workspace lockfile also contains packages unreachable from this executable; they are not part of the normal Inspector closure.

Commands recorded (all locked/offline):

- `cargo tree --locked --offline -p genesis-inspect -e normal`
- `cargo tree --locked --offline -p genesis-inspect -e normal,build`
- `cargo tree --locked --offline -p genesis-compose -e normal`
- `cargo tree --locked --offline -p genesis-compose -e normal,build`

Counts are distinct package/version pairs parsed from Cargo tree output, not raw tree-line counts. Logs are preserved under `receipts/ge03i-a002/supervised-logs`.
