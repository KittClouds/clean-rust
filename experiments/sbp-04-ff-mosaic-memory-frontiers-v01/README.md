# FIREFLY VI · SBP-04 · FF-Mosaic: The Architecture of Remembering

- **Program:** FIREFLY (`Camp II · FF-Mosaic Territory`)
- **Campaign:** `sbp-04-ff-mosaic-memory-frontiers-v01`
- **Science Lead:** Scientist 1 | **Operator:** Hildi
- **Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH` | **Qualification:** `HOLD`
- **Execution:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`, `<= 2` CPU threads, Windows `BELOW_NORMAL_PRIORITY_CLASS` `0x4000`)

## Parent Reference
- `SBP-03`: `research:run:sbp-03:firefly5:20261202T0045Z` (`proposed`, preserved read-only)

## Logical Responsibilities Investigated (Not Compulsory Four Modules)
1. **Content Memory:** All-in persistent frontiers (`1,024..16,384 B`) across dense delta, dense dual, quantized/low-rank dense, sparse LRU/LFU/static, fixed hybrids, and public-key diagnostic (`Stage A`).
2. **Authority Memory:** Exhaustive `N=8` and scaled `N in {32, 128, 512}` conservative compression (`exact bitmap`, `fixed slots`, `sparse list`, `grouped OR`, `monotone Bloom`, `version-aware write-through`, `explicit unknown`) under clean and noisy identities (`Stage B`).
3. **Representational Migration & Identity Continuity:** Sparse-to-dense promotion, dense-to-sparse extraction, eviction, delayed packets, retraction, reissue, alias/reassignment, lossy flush, failed precondition rollback (`Stage C`).
4. **Conditional Bounded Anchor Pilot:** Matched total-byte compressed/projected public anchors vs unanchored/EMA/periodic/`A4`, charging displaced content/authority space (`Stage D`).
