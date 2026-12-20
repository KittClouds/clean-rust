# REALITY V-A · STRUCTURAL GEOMETRY PROVIDERS

**Implementation:** [reunion.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/reunion.rs), [phoenix_r05.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/phoenix_r05.rs), [geometry.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/geometry.rs)  
**Verified Against:** `C:/code land/clean-rust/docs/shortrun.md` (`159,398 B`, SHA-256 `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`)

---

## 1. Registered `StructuralGeometryProvider` Implementations

| Provider Struct | `provider_id()` | CLI / MCP Selector | Role |
| :--- | :--- | :--- | :--- |
| `NativeRealityGeometryProvider` | `"native.reality.structural/v1"` | `"native"` (default) | Memory Ascent's chapter-bounded structural parser (`RealityGeometry::parse`) |
| `PhoenixR05GeometryProvider` | `"phoenix.r05.structural/v1"` | `"phoenix_r05"` | Faithful recovery of pinned R05 `phoenix-chunker` (`5d16cb29...`) + `phoenix-attribution::quotes` |
| `DualGeometryProvider` | `"dual.reality+r05.structural/v1"` | `"dual"` | Exploratory Arm E exposing both `native.reality.structural/v1` and `phoenix.r05.structural/v1` region layers to Zipper |

All three providers implement `StructuralGeometryProvider::{provider_id, policy_digest, provide_geometry}` and pass `validate_supplied_geometry(text, &geom)` before downstream planning or alignment. `StructuralRegion.layer_id` records the exact structural layer provenance for each region.

---

## 2. Exact Policy & Algorithmic Comparison (Shortrun `159,398 B`)

| Dimension | `NativeRealityGeometryProvider` (`native`) | `PhoenixR05GeometryProvider` (`phoenix_r05`) | Observed Root Cause of Difference |
| :--- | :--- | :--- | :--- |
| **Normalization vs Original Coordinates** | Scans raw UTF-8 `&str` directly (`[start, end)` original source bytes) | Normalization rules (`r05_normalize_raw`) do **not** alter UTF-8 byte offsets of `shortrun.md`; spans remain original document UTF-8 bytes | Original R05 `phoenix-document-producer` maps spans against source text when normalized length matches or keeps source coordinates |
| **Chapter Detection** | `10` chapters | `10` chapters (`r05_raw_chapter_ranges`) | Both detect the `#` / Markdown `Chapter ...` headings identically on `shortrun.md` |
| **Paragraph Detection** | `1,014` paragraphs | `1,014` paragraphs (`r05_raw_paragraph_ranges`) | Both split paragraphs on blank lines with trimmed UTF-8 spans |
| **Sentence Splitting** | `2,455` sentences | `2,361` sentences (`r05_split_sentence_ranges`) | Native splits on sentence punctuation including dialogue/newline boundaries without R05's exact guard set; R05 applies the 12-token `SENTENCE_GUARDS` list (`mr`, `mrs`, `ms`, `dr`, `prof`, `sr`, `jr`, `st`, `vs`, `etc`, `e.g`, `i.e`), quote-trailing boundary advancing, and minimum-gap punctuation rules (`phoenix-chunker` exact port) |
| **Sliding Region / Chunk Policy** | `StructuralPolicy { region_target_bytes: 512, region_overlap_sentences: 1, chapter_bounded_regions: true }` | `R05StructuralPolicy { chunk_size: 500, overlap: 100, chapter_bounded_regions: false }` | R05 sums *sentence lengths* up to `500 B`, carries `100 B` of trailing sentences as overlap, and packs **across** chapter boundaries (`chapter_bounded_regions: false`); Native targets `512 B` span bytes, overlaps `1` sentence, and never crosses chapters (`Forge FIC-03` invariant) |
| **Structural Regions / Chunks** | `404` regions | `394` regions (`r05_build_chunks`) | Exact byte-for-byte match to pinned R05 `run-002` structural receipt (`394` chunks, `10` ch, `1,014` para, `2,361` sent; chunk byte lengths `min=117, p50=466, p95=502, max=512`, `2,833` memberships, `20,598` overlapped bytes, `112` uncovered bytes; verified by `phoenix_r05_provider_matches_pinned_shortrun_structural_receipt`) |
| **Quote Span Detection** | `917` quotes | `917` quotes (`r05_quote_spans_in_paragraph`) | Both reproduce direction-aware curly (`“`/`”`) & straight quote scanning per paragraph, yielding identical `917` quote intervals on `shortrun.md` |

---

## 3. Dual-Geometry Contract (`DualGeometryProvider` · Exploratory Arm E)

In `DualGeometryProvider::provide_geometry`:
1. The **canonical base grid** (`chapters = 10`, `paragraphs = 1,014`, `sentences = 2,455`, `quotes = 917`) comes from `NativeRealityGeometryProvider` so there is strictly **one** canonical sentence/paragraph/quote population (no duplicated `Quote` or `Occurrence` nodes and no inflated `G²` contextual statistics denominator).
2. `combined_regions` holds `404` Native regions stamped with `layer_id = "native.reality.structural/v1"` plus `394` R05 regions stamped with `layer_id = "phoenix.r05.structural/v1"` (`798` total `StructuralRegion` nodes), with R05 `sent_range`, `para_range`, and `chapter_idx` re-mapped onto the canonical Native sentence/paragraph grid.
3. `ZipperFabric::align_with_neural` attaches observations to overlapping regions across both layers, populating:
   - `zipper_layers.structural_layers = ["native.reality.structural/v1", "phoenix.r05.structural/v1"]`
   - `zipper_layers.layer_region_counts = {"native.reality.structural/v1": 404, "phoenix.r05.structural/v1": 394}`
   - `zipper_layers.cross_layer_observations = 2,352` (or `1,625` under exact-only fixed acquisition).

---

## 4. Separation of `StructuralGeometryProvider` from Execution & Dependency Contracts

- `PartitionPlan` (`65,536 B` Pharos ceiling) partitions the document bytes independently of whether regions came from `native` (`404`), `phoenix_r05` (`394`), or `dual` (`798`). Swapping providers does **not** alter Pharos partition caps or `SourceRevisionPin` bindings.
- `EnvironmentSnapshot` records both `structural_provider_id` and `policy_digest` (calling `provider.policy_digest(&policy)`, which hashes `R05StructuralPolicy` when `phoenix_r05` is active). Swapping `native` <-> `phoenix_r05` <-> `dual` raises `ChangeKind::StructuralProviderChanged` and `ChangeKind::StructuralPolicyChanged`, invalidating all affected domains cleanly (`partition_cache_valid: false`).
- On multi-layer reads (`reality_query` with `"target": "regions"`), every returned `StructuralRegion` carries its `layer_id` and exact `[start, end)` original UTF-8 byte coordinates. `reality_resolve_source` verifies identical UTF-8 source bytes (for example `"Ryan"` at `[58, 62)` on UTF-8 `doc-utf8` under `phoenix_r05`).
