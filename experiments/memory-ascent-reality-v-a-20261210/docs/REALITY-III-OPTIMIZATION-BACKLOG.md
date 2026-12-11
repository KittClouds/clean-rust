# REALITY III · DEFERRED OPTIMIZATION BACKLOG

**Context:** Per `REALITY III` §12 & §14, detailed computational economics competitions, allocation profiling, throughput benchmarking, and storage representation redesigns were explicitly deferred during Reality III functional construction. This backlog records observed structural costs, scaling hotspots, and safe optimization opportunities for the dedicated third optimization pass.

---

## 1. Observed Functional Architecture & Current Cost Distribution

Even with **75% (`3/4` partitions)** recognition cache reuse on `shortrun_v2`, downstream stages remain full-document recomputations on every edit:

1. **Global S-14 + Zipper + Semantics + Graph Compile Still Rebuild Whole Graph (`global_semantics_rebuilt: true`, `graph_rebuilt: true`):**
   - Look at `REALITY-III-TOUR-RECEIPT-V01.json`: initial cold Shortrun build (`sr1`, `62,310`–`76,266 us`) vs mid-Chapter-1 edit (`sr2`, `112,971 us`) vs clean cold rebuild (`sr2_clean`, `181,853 us`).
   - Computing `GraphDelta` (`compute_graph_delta`) and indexing string keys across ~2,836 nodes and ~2,300 edges currently runs inline on the organ path for diagnostics.
   - **Opportunity (Opt-1):** Optimize `compute_graph_delta` (replace heap-allocated `String` `format!("reg:{}")` / binding-signature allocations per node/edge with compact hashed `[u8; 32]` match keys, computing `GraphDelta` lazily or with zero intermediate `String` formatting).

2. **Chapter-Bounded Geometry & Local Semantic Slice Reuse (`structural_parse_us`, `semantics_us`):**
   - `RealityGeometry::parse` currently re-scans and re-splits sentences/paragraphs across all chapters even when `chapter_bounded_regions == true` and trailing chapters are byte-identical (`exact_preserved: 401/404` on `shortrun_v2`).
   - `analyze_sentence_cues` + event/attribution extraction is strictly chapter/paragraph-local (except `CarryForward` 1-paragraph window and document-wide `compute_contextual_links` `G²` denominator).
   - **Opportunity (Opt-2):** Separate **local chapter extraction** (`quotes`, `events`, `local relationships`) cached per chapter `ComputationKey` + offset-rebound on edit, from the **cheap document-global statistics combine** (`compute_contextual_links`, `Episode` assembly).

3. **Zero-Clone Graph Compile & Packed String Table (`graph_compile_us`):**
   - `LivingGraphGeneration::compile` allocates `Vec<SerializableBinding>` (`store_instance`, `store_namespace`, `resource_id`, `revision_id`, `content_digest_sha256` Strings!) on **every** node and edge (~2,830 nodes + ~2,300 edges = ~5,000+ replicated 5-String structs pointing to the SAME `SourceRevisionPin`).
   - **Opportunity (Opt-3):** Intern a shared `SourceRevisionPin` table (`pin_idx: u16` instead of 5 heap `String`s per node/edge), materializing full `SerializableBinding` only at `reality_resolve_source` / JSON serialization boundaries. Expected impact: large reduction in BOTH `graph_compile_us` AND `estimated_resident_bytes` inside the `48 MiB` Pharos ceiling.

4. **Partition Scan Cache Deduplication & Memory Ceiling:**
   - Currently `Organ.reality_history` retains `Vec<CachedPartitionResult>` per `resource_id` without an explicit global byte cap across many distinct resource IDs.
   - **Opportunity (Opt-4):** Account `CachedPartitionResult` bytes explicitly inside an LRU-bounded cache budget and avoid storing redundant copies on both `LivingGraphGeneration` and `RealityHistoryEntry` (`Arc<[CachedPartitionResult]>` sharing instead of `.clone()`).

5. **Delta-Only `reality_publish` & Binary Framing Option:**
   - `reality_publish` currently serializes `reality_describe` JSON summary; incremental generation deltas could optionally reference predecessor manifests in BC1-03.

6. **Cross-Document Streaming Federation:**
   - `cross_document_identity` is currently bounded to resident graphs (`organ.reality` + up to 8 `organ.reality_retained` graphs). Loading compact summary indexes from published `reality.graph/*` BC1-03 revisions would decouple corpus scale from the `48 MiB` active heap budget.

---

## 2. Invariants Any Optimization Pass Must Preserve

1. **Zero relaxation of `clean == reactive` canonical digest parity** (`compare_canonical_generations` equivalent across all 13 mutation classes).
2. **Zero bypass of negative dependencies** (alias addition on empty regions, authority fold/withdrawal, structural ruleset/policy change, access boundary change).
3. **Live permission checks (`BeforeEnumeration`, `BeforeRead`, `DuringAcquisition`, `BeforeReturn`)** kept active on cached paths.
4. **Zero stale `SourceRevisionPin` or unshifted byte offsets** after upstream insertion/deletion.
5. **Preserve `#![forbid(unsafe_code)]`, `65,536 B` Pharos preparation cap, `48 MiB` Pharos residency cap, and `256 MiB` Windows Job limit.**

---

## 3. Reality IV Additions (`REALITY IV` §15 · Deferred Full-System Pass)

1. **Compact Binary / Compressed Durable Payload Encoding (`Opt-5`):**
   - `CompactDurablePayload` currently serializes via `serde_json`. For `doc-shortrun` (`2,640` nodes, `2,275` edges), JSON encoding is `5,834,837 B`, requiring **30** sequential `changeset_apply` chunk transactions (`1,504,305 us` in `reality_iv_tour`) compared to `75,279 us` to reassemble + reactivate. Compact framing or zstd compression before chunking could collapse both BC1 storage and publication latency by ~5–10× while retaining exact BLAKE3 verification over canonical bytes.
2. **Pipelined Multi-Resource Batch Publication (`Opt-6`):**
   - `publish_durable_chunks` submits one synchronous MCP/changeset frame per `200,000 B` chunk. Batching multiple independent chunk entries per transaction up to BC1's `256 KiB` ceiling or streaming inside an authorized gateway write transaction would cut round-trip SQLite fsync overhead once Reality V adds full-corpus publication.
3. **Incremental Cross-Document Disk Summary Index (`Opt-7`):**
   - `cross_document_graph` and `graph_guided_acquire` inspect resident graphs (`organ.reality` + up to `8` `organ.reality_retained` slots). Indexing lightweight persisted identity-posting summaries from published `reality.graph/*` heads would scale cross-document queries across hundreds of sources without hitting the `48 MiB` heap ceiling.
4. **Transient GENESIS `LexicalLayer` Reuse Across Cooperation Calls (`Opt-8`):**
   - `genesis_to_reality` and `reality_to_genesis` rebuild `Universe::build` + `LexicalLayer::build` per call (~`1.9–2.2 ms` on the tour fixture). Caching the last verified `(universe_head_digest, LexicalLayer)` inside `Organ` alongside `reality_retained` would avoid repeated FST/postings rebuilds when source revisions and access exclusions have not changed.

---

## 4. Reality V-A Additions (`REALITY V-A` §8–9 · Reunion Observations Ahead of VI)

1. **Compressed Durable Payload Density Under Full 86-Entity Registry (`Opt-9`):**
   - With the full `86`-entity R05 registry on `doc-shortrun` (`4,305`–`4,692` nodes, `5,799`–`5,848` edges), uncompressed JSON `DurableGenerationEnvelope` scales from `5,834,837 B` (`30` chunks in Reality IV's small fixture) to **`10,078,071 B`** (`51` chunks for R05 Composed) and **`10,711,062 B`** (`54` chunks for Dual Composed). Combining `Opt-5` (zstd/binary framing) before chunking is high-leverage ahead of larger multi-chapter books and corpus-scale durable publication.
2. **Reactive Region Reuse Under Cross-Chapter R05 Packing (`Opt-10`):**
   - Under `phoenix.r05.structural/v1`, `100 B` overlap cross-chapter packing still preserved `393/394` regions identically and reused `3/5` partitions on `sr-r1 -> sr-r2`, while rebuilding `2,369` nodes / `3,471` edges via whole-document semantics projection (`project_semantics`). Pairing `Opt-2` (incremental sentence/chapter semantic slicing) with provider-aware local region caching works uniformly across both `native` and `phoenix_r05` geometry providers.
3. **Gateway Cold-Process Rebuild Wall Clock Across Providers (`Opt-11`):**
   - Measured release roundtrip wall clocks on Shortrun (`159,398 B`, `86` identities, `2,117` exact + `231` NFA + `4` LEV) were `151.5 ms` (Native Exact), `363.9 ms` (Native Composed), `318.0 ms` (R05 Exact), `372.5 ms` (R05 Composed), and `259.8 ms` (Dual Composed, warmed Pharos lexicon). Isolating structural parse cost vs. `ZipperFabric::align_with_neural` vs. `project_semantics` and graph delta serialization inside **Reality VI** will identify where the `~150–372 ms` deterministic budget is spent.
4. **Dual-Layer Region Membership Compact Representation (`Opt-12`):**
   - In Arm E (`dual.reality+r05.structural/v1`), storing two independent `StructuralRegion` layers (`798` regions) caused `2,352` cross-layer interval checks and `10,711,062 B` durable payload. If Arm E is ever retained after V-B, a sorted dual-interval index over region IDs would reduce `cross_layer` alignment from linear/window scans to `O(log R)` binary search while keeping `layer_id` fidelity.
