# ORRÆA × CRYSTALLIS Architecture & Seam Map

## Component Responsibilities

1. **`orraea-crystallis`** (`crates/orraea-crystallis`): custody-verified `c6b_frozen_v1.crbin` loader (enforcing full 64-hex `FROZEN_C6B_BLAKE3`), profile registry (`crystal-compact`, `crystal-ingest`, `crystal-device`, `crystal-cpu`, `crystal-cpu-ingest`, diagnostic predecessors, and permanent fail-closed refusal of `crystal-p6`), token micro-batching (`<= 24` seqs / `<= 2048` tokens on GPU), MRL truncation (`768`/`512`/`256`), and `Evict`/`Warm` lifecycle state.
2. **`phoenix-embedd`** (`embedder/crates/phoenix-embedd`): stateless IPC daemon serving both legacy ORT backends (`legacy`, `ort-cpu-fp16`, `ort-cpu-q4f16`) and CRYSTALLIS profiles (`--profile crystal-* --c6b-artifacts <dir>` without requiring ONNX Runtime DLL).
3. **`orraea-recall`** (`crates/orraea-recall/src/backend.rs`, `index.rs`, `organs.rs`): `BackendRegistry`, fail-closed `CompatibilityPolicy`, producer-isolated `vector_cache_key`, `"l2" | "unit_l2"` normalization metadata fix, deterministic sub-document `ChapterRegion` chunking (`chunk_chapter_regions`, `ingest_chapter_manuscript`) reusing persisted SQLite TQ4 vectors across daemon/process restarts, and fail-closed generation rollback.
4. **`orraenix-r01`** (`src/lib.rs`, `src/numerical.rs`): explicit opt-in `compatible_numerical_spaces` and `active_backend_profile` host config fields with full provenance trace reporting.
