# Memory Ascent II-02B · Persistent Geometry Contract

**Directive:** `MEMORY-ASCENT-II-02B-V01`  
**Measured candidate:** `II-02B-DEV-V05`  
**Disposition:** `II_02B_PERSISTENT_GEOMETRY_COMPLETE__READY_FOR_SCIENTIFIC_REVIEW`  
**Scope:** Synthetic, model-free native Rust development

## Parent pins

- II-02A evidence manifest: `1844488578205bdccbac2281fe5f67c7d44c441cd76278dfdaf1b007feef8aa3` (matched).
- BC1-03 package manifest: `3c5abc6f6ae43bcf188ccf339dca6acdf88fb186eba19efe70b75a7bddb065fa` (matched).
- BC1-01 parent manifest: `9d2c803c456ee1aff24590ea4659fb117444440f9d1947f12ad9eac45598b0a4` (matched; 28 files, 0 mismatches).
- Parent implementation is consumed through the BC1-02 Rust crate; no parent source or production tree was modified.

## Persistent contract

One SQLite database remains authoritative. The inherited five-table schema stores source resources and revisions, a population membership snapshot, exact and quantized representation resources, immutable generation passports, typed version-bound relations, the active-generation resource, and commit receipts. No schema extension, second catalog, vector database, FTS index, gateway, or inference runtime was introduced.

The generation passport binds the population revision, producer/configuration identity, dimensionality, metric, normalization, role contract, exact and quantized payload revisions and SHA-256 digests, quantizer width, and ordered occurrence entries. Each entry carries its generation-local ordinal, source revision, typed occurrence identity, half-open source byte interval, and source payload digest. The two synthetic occurrences with identical byte intervals remain distinct through their occurrence kinds and identities.

The executable validity states are `CURRENT`, `STALE`, `UNAVAILABLE`, and `INVALID`. Ordinals resolve only in a supplied generation. A stale generation can be read only through the explicit historical-read option. A source-head change, replacement active generation, or retirement removes current eligibility without deleting or reviving historical generations.

## Physical arrangements

- **P0:** Existing file-backed PHXEM001/PHXTQ001 verified mapped path.
- **P1:** Both representations stored as SQLite payloads; verified exact payload is decoded to the existing dense f32 reranker, and quantized bytes are copied into aligned owned storage for the existing scoring kernel.
- **P2:** Same compact quantized search; PHXEM001 header/rows are loaded and exact shortlist rows are fetched through BC1 verified BLOB ranges, gathered into a bounded candidate-local slab, and passed to the unchanged exact reranker.

The original TurboQuant source remains unchanged. An isolated adapter copy changes only `index.rs` to accept a byte slice via aligned owned backing; the other 11 Rust source files are byte-identical to the upstream crate. The scoring and reranking implementations are preserved.

## Scientific boundary

The fixture contains 4,096 rows × 768 dimensions, 64 distinct source resource identities with equal source bytes, and 16 deterministic queries per width. No embedding model is used. Numerical parity demonstrates physical-access equivalence for this fixture, not semantic retrieval quality, production reliability, cross-endian portability, or real-corpus performance. The supported representation record is little-endian x86-64.

## Operating commands

From this workspace, use `cargo test --workspace --jobs 1 --target-dir G:\memory-ascent-ii-02b-target` and `cargo clippy --workspace --all-targets --jobs 1 --target-dir G:\memory-ascent-ii-02b-target -- -D warnings`. The immutable terminal executable is `runs/ii-02b-dev-v05/bin/ii-02b-dev-v05.exe`; its SHA-256 is recorded in the run receipt and evidence manifest.

BC1-02 inherited controls were run separately with `--features test-fault-injection`, which is required for Cargo to build the interruption child executable used by that parent's test harness.
