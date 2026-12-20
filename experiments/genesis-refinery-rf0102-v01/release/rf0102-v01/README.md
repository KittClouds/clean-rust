# GENESIS REFINERY RF0102 v0.1

This is an isolated native Rust library source release for the W1-H / IDX-P1 compiled snapshot candidate. It is an engineering handoff for independent review, not a production installation or Memory Ascent integration.

## Contents

- `source/` — minimal Cargo workspace containing `genesis-types`, `genesis-core`, the host example and the dependency lockfile.
- `sample-gen.gnr` — one locally retained synthetic W1-H/IDX-P1 compiled representation; SHA-256 and byte length are in `RF0102-RELEASE-MANIFEST-V01.json`.
- The measured release library/example build remains under `D:\phoenix-target-overgraph\genesis-refinery-rf0102-v01\release-target\release` and is identified by hash in the manifest.

No live Library, Phoenix, production or Memory Ascent data is included. The sample `.gnr` stores query state and source identity metadata, not source document bodies. Do not treat its local presence as permission to access the source revisions named by its metadata.

## Build and example

From this directory, using a Rust 1.85-or-newer toolchain with the locked dependencies available locally:

```powershell
$env:CARGO_TARGET_DIR = 'D:\phoenix-target-overgraph\genesis-refinery-rf0102-v01\release-target'
cargo check --locked --offline -p genesis-core --features refinery_diagnostics,w1_active,idx_p1 --example native_host
cargo run --release --locked --offline -p genesis-core --features refinery_diagnostics,w1_active,idx_p1 --example native_host
```

The example builds one tiny synthetic host revision, writes a temporary compiled snapshot, starts a fresh process, verifies that open made zero source-builder calls, performs a query and resolves a permitted UTF-8 byte slice through the host callbacks. It prints metadata only, not the returned source text.

For a caller's own provider, see `RF0102-NATIVE-INTERFACE-V01.md` and the public API in `source/crates/genesis-core/src/native.rs`.

## Important limits

- Format v1 is an owned serialized IDX-P1 snapshot. Open validates a read-only mapping, then decodes the state into owned Rust collections; this is not zero-copy query serving.
- W1-E is tested as an inherited source-rebuild alternative and is not supported by the compiled snapshot.
- A matching generation/configuration pin and valid checksums do not constitute a publisher signature. The artifact integrity and threat-model boundary is documented in `RF0102-PERSISTENT-FORMAT-V01.md`.
- Lifecycle economics are measured only on a small warm-cache synthetic fixture. Snapshot creation cost exceeded source build cost in the reported median.
- Do not use this release as authorization for a production cutover.
