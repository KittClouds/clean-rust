# CONFLUENCE-EARLY-INTERFACE-HANDOFF-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Milestone:** End of `CF-01 · The Contract` -> Entering `CF-02 · The First Organ`  
**Date:** `2026-12-06`

---

## Handoff Summary for Memory Ascent Integration

1. **Frozen Core API Seam (`genesis-core`):**
   - `Build`: `NativeIndex::build_with_options`, `encode_compiled_v1_bytes`, `encode_compiled_v2_bytes` (plus preserved `NativeIndex::build`, `write_compiled`, `write_compiled_v2`).
   - `Activate`: `NativeIndex::open_compiled_with_options`, `open_compiled_bytes`, `open_compiled_v2_bytes` (length-before-alloc + whole-artifact SHA-256 + `generation_sha256` + `DecodeBudget`).
   - `Acquire`: `NativeIndex::workspace_for`, `NativeIndex::search`, `NativeIndex::search_authorized`.
   - `Resolve`: `NativeIndex::resolve_source_slice`.
   - `Describe`: `NativeIndex::describe`, `NativeIndex::capabilities`.

2. **Isolated Memory Ascent Substrate Crate (`memory-ascent-adapter`):**
   - Depends on `memory-ascent-bc1` (`../memory-ascent-bc1-02-20261204`, read-only protected parent), `genesis-core`, and `genesis-types`.
   - Zero edits to `genesis-foundry-i-b-assayer-return-20261205-v01` or `memory-ascent-bc1-02-20261204`.
   - Target vertical slice in CF-02: `P0_VELOCITY` + `GNRF v1` against an isolated SQLite DB executing all 12 end-to-end steps of §11.1 to achieve `GENESIS-PHYSICAL-PREVIEW-V01`.
