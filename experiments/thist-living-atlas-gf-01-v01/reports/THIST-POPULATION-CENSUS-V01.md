# THIST-POPULATION-CENSUS-V01 (T00-A)

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Review: single AI engineer (Claude), not independently verified.

Machine-readable source: `results/T00-CENSUS-RAW-V01.json`, produced by `scripts/t00_extract.py`.

## 1. Where the vectors actually are

The ORRÆNIX Workbench R02 database (`D:\orraenix-workbench-r02\orraenix.sqlite`) holds **no numerical vectors**: `numerical_vector_entry` has 0 rows. Its six representation generations are all lexical BM25F. The numerical populations Thist saw belong to the live R03 tunnel host, whose configuration (`D:\orraenix-workbench-r03-live-20261211-a003\serve-live.json` and `D:\orraenix-hall-v01\instrument-admissions.json`) pins First Breath stores outside the Workbench database:

| Population | Stores | Generations | Rows | Distinct sources |
|---|---|---:|---:|---:|
| Foxglove (Hall of Chronicles) | `D:\orraenix-hall-v01\book-{A..H}\first-breath-foxglove.sqlite` | 8 | 15,932 | 576 (572 manuscript versions + 4 prior texts) |
| Library | `D:\orraenix-workbench-r03-live-20261211-a002\stores-a002\first-breath-library.sqlite` | 1 | 512 | 512 |
| Notebook | `…\stores-a002\first-breath-notebook.sqlite` | 1 | 512 | 512 |
| Foxglove R03 (superseded by Hall) | `…\stores-a002\first-breath-foxglove.sqlite` | 1 | 4 | 4 |

Per-book Foxglove rows: A 1,007 · B 1,044 · C 1,404 · D 2,059 · E 2,916 · F 3,365 · G 3,386 · H 751.

**The 512-row generations are a build cap, not a corpus census.** The admission text reads "up to 512 current shared UTF-8 revisions of 1–4096 bytes", and the organ's hard cap is 4,096 occurrences per generation. The Workbench lexical indexes cover far more: Library 23,760 sources, Notebook 1,017 sources (3,850 entries), Foxglove 600 sources (1,933 entries). **About 97.8% of Library sources and about 50% of Notebook sources have no admitted vector.** Embedding them would need a new producer run and is outside this GO.

## 2. Embedding contract (verified, identical across all 11 generations)

| Field | Value | Evidence |
|---|---|---|
| Producer | `phoenix-embed/jina-embeddings-v5-text-nano-retrieval` | Passport `space.producer_id`; live encoder handshake |
| Model root | `D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval` | `Start-LiveEncoder.ps1` |
| Encoder binary | `C:\ma-reality-vi-20261210\release\phoenix-embedd.exe` (pinned SHA-256 `F71AE3A1…0A0B`), CUDA EP `sovereign-cuda-graph`, pipe `orraenix-r03-first-breath-v01` | Launcher and handshake |
| Configuration digest | `61d7b3f6f0caed246b213f2e2e15782ed9222ca5c4f79a9c9f34479743d70910` | Passport and live handshake agree |
| Numerical space | `dfc27a77c95d1d329cb432fe04f8de45e261506969755900a581cd66d43f598a` | Recomputed from the live passport (BLAKE3, domain `memory-ascent-vector/numerical-space/v1`) |
| Width / precision | 768 × f32, little-endian | PHXEM001 header |
| Normalization | `unit_l2`. Max \|‖x‖²−1\| over all rows is 2.9×10⁻⁷; every row carries the normalized flag | Measured |
| Metric | `inner_product_f32` | Passport |
| Space role | `symmetric`. Queries go through `EmbedQuery` and documents through `EmbedBatch role=Document`; both map into the same space id | Wire protocol |
| Model identity hash (page) | `2b693c43…` (all generations) | PHXEM001 header |

The space contract declares `role: symmetric`, yet the encoder offers separate query and document roles. Their effect on geometry is measured, not assumed (`TQ` vs `TD` in the query anatomy).

## 3. Chunking and lineage

- Foxglove: contiguous UTF-8 passages of at most 1,536 bytes per Hall segment (measured 7–1,536 bytes). Identity is source `resource_id` + `revision_id` + byte interval, with `occurrence_id` `occ-N` local to the generation.
- Library / Notebook: one occurrence per record. The whole revision is embedded, 4–4,094 bytes.
- Identities: `NumericalSpaceId`, `GenerationId`, `RepresentationId` (durable) and the generation-local ordinal (not durable). Cross-generation joins use source revision + interval, never the ordinal.

## 4. Physical storage (per generation)

| Representation | Format | Bytes per row (measured) |
|---|---|---|
| Exact page | `PHXEM001/v1/f32`, 368-byte header + 96-byte row record + 3,072-byte vector | ≈3,168 |
| Compressed | `PHXTQ001/v1/4-bit`, 384-byte codes + 4-byte scale + 8-byte id + header/padding | ≈397 |
| Retention | `exact_backed` in every generation | — |

## 5. Custody checks (all 11 generations pass)

PHXEM001 vector bytes match the passport's `vector_values_sha256`. The population payload matches `population_payload_sha256`. Rows, dimensions and space ids agree, and every value is finite. Every store was opened `mode=ro`. Extracted arrays live **outside the repository** at `D:\thist-living-atlas-gf-01-v01-data\`, with SHA-256 digests in `manifests/THIST-GF01-DATA-MANIFEST-V01.json`. No vector or source text is committed or registered (retention: metadata-only).

## 6. Query vectors

No stored query-vector population exists. The admitted query population was produced **once** through the existing live encoder, by the same `EmbedQuery` path the Workbench numerical lane uses. That was 1,149 record titles × 2 roles (2,298 sequential requests in 7.1 s; `embed-receipt.json`). No new model or producer was introduced.

## 7. Host resources (at census)

AMD Ryzen 7 5800X3D (8 cores / 16 threads), 31.9 GB RAM (9.6 GB free), C: 74.5 GB free, D: 220 GB free (D: is a slow USB HDD). Live services seen running: `phoenix-embedd` (PID 28040), two `orraenix-workspace`, `phoenix-library-shell`, `phoenix-shell`. None was stopped or modified.
