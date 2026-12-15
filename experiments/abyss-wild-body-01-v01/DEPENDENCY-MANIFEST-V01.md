# Wild Body dependency admission

All versions are exact pins in `Cargo.toml`; `Cargo.lock` is the resolved build record.

| Crate | Use in this bounded instrument |
|---|---|
| `memmap2` | Read-only, zero-copy mapping of the frozen local packed image. |
| `memchr` | SIMD-backed scan of compact record headers in the direct sequential path. |
| `hashbrown` | Dense ID-to-offset side index for the indexed path. |
| `serde`, `serde_json` | Parse frozen manifests and encode bounded pack headers and receipts. |
| `sha2` | Experimental SHA-256 source digests, image digest, and selected-record Merkle instrument. |

No allocator override, unsafe SIMD, async runtime, numerical vector crate, third-party benchmark harness, or parallel runtime is admitted: the current source contains no numerical vectors or parallel workload, and adding those would not improve the defined exact identity task. The native binary performs a counterbalanced 31-sample timing screen for the exact two-arm lookup comparison. `memmap2` is only a mapping mechanism; the operating system's physical read traffic and cold-cache state are not measured here.
