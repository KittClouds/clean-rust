# Hotspot 01 — Long-lived hybrid generation residency

## Evidence

The `LoadedGeneration` type owns a full `AuthorizedCorpusSnapshot`, two span lookup maps, mapped/verified embedding and quantized indexes, a QPS index, and multiple WILD-02 owned structures. `read_versioned_bin` maps a file only while decoding it; `bincode::deserialize` constructs owned values and then the mapping is dropped. `LoadedHybridEngine` additionally retains the generation, a resident `Arc<PhoenixEmbedder>`, `C2MetadataCache`, and two sets that copy all document paths and artifact IDs. The idle release function refuses to unload the embedder while the engine is serving.

Relevant code: `program-infrastructure/kammi-hybrid-runtime/src/generation.rs:139-155`; `binary_persist.rs:73-113`; `service.rs:26-39, 275-289, 461-510`.

## Current shape

```rust
pub struct LoadedGeneration {
    pub snapshot: AuthorizedCorpusSnapshot,
    pub by_numeric_id: HashMap<u64, usize>,
    pub by_span_id: HashMap<String, usize>,
    pub spans_phxe1: VerifiedEmbeddingPagesV1,
    pub tq4_index: VerifiedQuantizedIndex,
    pub tq2_index: VerifiedQuantizedIndex,
    pub qps_index: QpsIndex,
    pub wild02_passages: Vec<Passage>,
    pub wild02_lower_texts: HashMap<u64, String>,
    pub wild02_discourse: HashMap<u64, DiscourseAnalysis>,
    pub wild02_idf: HashMap<String, f64>,
    pub wild02_graph: TypedGraphIndex,
}
```

The design favors rich, fast reads, but may keep several representations of the same document/span text and identity resident together. This is a source-level duplication risk, not a measured byte attribution.

## Lower-memory direction

First remove the additional path/ID copies from `LoadedHybridEngine`; build a compact generation-owned membership index only if profiling shows repeated scans are too slow. Then compare a lazy-channel design against the current eager open. For immutable indexes, investigate borrowing directly from validated mapped pages rather than deserializing a second full object graph; keep access validation and format-version checks intact.

```rust
// Illustrative direction; not applied. Keep one owner for membership data.
struct LoadedHybridEngine {
    generation: Arc<LoadedGeneration>,
    embedder: Arc<PhoenixEmbedder>,
    c2_meta: CompactC2Metadata,
    // Avoid per-document HashSet<String> copies where a generation index can answer this.
}

struct CompactC2Metadata {
    // Prefer document/span integer IDs and packed dates/ordinals over repeated owned strings.
    doc_publication_days: Box<[u32]>,
    span_revision_family: Box<[u32]>,
}
```

Keep the existing path as the correctness and latency baseline. Compare idle and first-query memory, reload peak memory, lookup latency, and freshness before adopting any compact representation.
