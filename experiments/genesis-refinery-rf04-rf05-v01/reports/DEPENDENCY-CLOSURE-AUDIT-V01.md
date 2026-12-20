# REFINERY III · Dependency closure audit

The locked normal dependency closure for genesis-core contains 31 package/version entries, including the two local GENESIS packages. Direct normal dependencies are anyhow, blake3, genesis-types, hashbrown, memmap2, serde, serde_json and sha2. tempfile is development-only. The normal and normal-plus-build dependency trees were inspected separately; procedural macro and build-time support packages do not imply additional serving runtimes.

No SQLite, ONNX Runtime or WGPU package is reachable in the audited normal or build closure. No model or graphics runtime was introduced. The successor workspace lockfile is deliberately pruned to its package closure: 10,466 bytes versus the protected parent lockfile's 51,786 bytes. Its SHA-256 differs, but the audited normal and normal-plus-build package/version trees match the protected reference. The protected parent lockfile itself was not changed. Lockfile size is not used as a proxy for runtime size.

Evidence logs are receipts/resource/logs/*deps-normal-r01.stdout.log and *deps-normal-build-r01.stdout.log. This audit covers the genesis-core package in the candidate workspace, not unrelated tools or the entire monorepo.
