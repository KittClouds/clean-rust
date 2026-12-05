# GENESIS Refinery RF03/RF04 — dependency closure audit

The audit was run against the isolated release-source workspace with the locked dependency graph. The normal runtime tree is captured in `RF03-RF04-DEPENDENCY-TREE-NORMAL.txt`; the normal plus build-time tree is captured in `RF03-RF04-DEPENDENCY-TREE-NORMAL-BUILD.txt`.

`genesis-core` normal dependencies are `anyhow`, `blake3`, `genesis-types`, `hashbrown`, `memmap2`, `serde`, `serde_json` and `sha2`. The lockfile is byte-identical to the protected RF0102 release-source lock. No package was added for RF03/RF04.

The build tree adds the existing `blake3` build chain (`cc`, `find-msvc-tools`, `shlex`, `rustversion`) and existing proc-macro dependencies. `tempfile` is development-only. The normal and build-time closures contain no SQLite, ONNX Runtime or WGPU package.

The 51,786-byte full GE-03I workspace lock is preserved separately and is not the lockfile used to build the two-crate release package. The locked, offline release package build and all-target test completed. A broader copied workspace regression could not resolve an external Phoenix path dependency because its manifest is absent; that did not alter the package's dependency closure.

Conclusion: no substantial database, model-runtime or GPU dependency entered the normal native retrieval path. This audit establishes the dependency graph only; it is not a runtime footprint measurement.
