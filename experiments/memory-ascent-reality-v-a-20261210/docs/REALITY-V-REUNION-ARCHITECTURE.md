# REALITY V-A · THE REUNION ARCHITECTURE

**Commission:** `MEMORY ASCENT · REALITY V-A · THE REUNION · DETERMINISTIC CORRESPONDENCE`  
**Predecessor:** Reality IV local commit `370716b4` on branch `memory-ascent-ii-07-the-plug-v01`  
**Pinned R05 Reference Commit:** `5d16cb29b64428ed6534463deeace2426c3bb335` (`C:/code land/phoenix-library-shell-integrated-20261203`)  
**Scope:** Deterministic structural reunion, comparative correspondence (Arms A–E), reactive & durable parity, and model-agnostic V-B neural convergence interface. Zero full-system optimization pass (`REALITY VI`), zero NER experimental-path edits, zero production promotion or remote push.

---

## 1. Architectural Separation of Concerns (`REALITY V-A` §2)

Inspection of pinned R05 (`5d16cb29b64428ed6534463deeace2426c3bb335`) and `phoenix-chunker` (`C:/code land/clean-rust/rust-native/phoenix/crates/phoenix-chunker`) establishes four distinct responsibilities that were historically conflated under "chunking" and are now strictly separated in Memory Ascent Reality:

| Responsibility | Historical Phoenix Location | Reality V Architecture | Governing Identity / Contract |
| :--- | :--- | :--- | :--- |
| **1. Structural Document Chunking** | `phoenix-chunker/src/structural.rs` (`chunk_document`, `normalize`, `split_sentences`, `detect_paragraphs`, `detect_chapters`, `build_chunks`) + `phoenix-attribution/src/quotes.rs` | `StructuralGeometryProvider` (`NativeRealityGeometryProvider`, `PhoenixR05GeometryProvider`, exploratory `DualGeometryProvider`) | Original UTF-8 document byte intervals (`chapters`, `paragraphs`, `sentences`, `regions`, `quotes`), `provider_id`, `policy_digest` |
| **2. Execution Partitioning** | Implicit per-chunk / batch iteration inside `phoenix-document-producer` | `PartitionPlan` & `PartitionAnchor` ([reunion.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/reunion.rs), `partitioned.rs`) | Strictly capped at `DEFAULT_MAX_PARTITION_BYTES = 65_536 B` (`64 KiB`) with halo overlap (`DEFAULT_HALO_BYTES`) for Pharos exact/structural/approx admission |
| **3. Neural Inference-Window Planning** | `phoenix-analysis-bridge/src/{ner.rs,analysis.rs}` GLiNER token/sentence windows (`<= 384` tokens, sentence-packed) | `NeuralCandidateOrigin::inference_window_plan_id` inside [neural_seam.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/neural_seam.rs) | Owned solely by the future Dynamic NER service; never dictates `StructuralGeometryProvider` regions or Pharos `PartitionPlan` |
| **4. Dynamic Contextual / Lens Chunking** | `phoenix-chunker/src/{lens.rs,profile.rs}` (Forge adaptive retrieval / query-lens projection) | Downstream query / consumer concern (`graph_guided_acquire`, `reality_query`) | Consumes immutable graphs; does not redefine base structural spans or source-backed evidence |

---

## 2. Reconnected End-to-End Pipeline

```
Verified Source Revision (BC1-03 + SourceAccessContext)
  ├──► StructuralGeometryProvider [native | phoenix_r05 | dual]
  │      └── NativeRealityGeometryProvider  ("native.reality.structural/v1")
  │      └── PhoenixR05GeometryProvider     ("phoenix.r05.structural/v1")
  │      └── DualGeometryProvider           ("dual.reality+r05.structural/v1")
  │            │
  │            ▼ validate_supplied_geometry()
  ├──► PartitionPlan (<= 65,536 B Pharos scan ceiling; independent of chunk_size=500)
  │      └──► Three-Eyes Acquisition: Exact (ALEX) · Structural (NFA) · Approx (LEV)
  │
  ├──► NeuralObservationProvider (optional V-B seam; default DeterministicOnlyNeuralProvider)
  │      └──► NeuralAcquisitionStatus::{DeterministicOnly | Supplied | Unavailable}
  │
  ├──► ZipperFabric::align_with_neural()
  │      ├── Conserves every source-bound observation on its canonical UTF-8 interval
  │      ├── Tracks independent structural `layer_id` memberships without duplicating observations
  │      └── Stamps `neural_candidate_unpromoted` on `NeuralCandidate` captures (no Identity promotion)
  │
  ├──► Deterministic Story Projection (project_semantics)
  │      └── Quotes, Attributions, Events & Roles, Episodes, Contextual Links, Relationships
  │
  ├──► LivingGraphGeneration (BC1 durable envelope memory-ascent.reality.durable-generation/v1)
  │      └── Canonical digest & generation seal bind `structural_provider_id`, `layer_id`, `neural_status`
```

---

## 3. Preserved Boundaries & Non-Goals (`REALITY V-A` §8)

- **Zero modification to NER or R05 source paths:** Pinned R05 (`C:/code land/phoenix-library-shell-integrated-20261203`), `phoenix-chunker` (`C:/code land/clean-rust`), and experimental NER paths were left untouched; the recovered chunker and quote detector live cleanly inside pure-Rust (`#![forbid(unsafe_code)]`) [phoenix_r05.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/phoenix_r05.rs).
- **Backward Compatibility:** Gateway continues to expose **26** tools by default and **32** tools under `--reality`. `structural_provider` is an optional enum parameter (`"native" | "phoenix_r05" | "dual"`, defaulting to `"native"`) across `reality_build` and `reality_describe` ([reality.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/workspace/crates/the-joining/src/reality.rs), [reality_ops.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/the-joining-pharos-organ/src/reality_ops.rs)).
- **No silent NLI dependency:** ModernBERT NLI is not introduced; R05's NLI responsibility is explicitly documented as unmatched in V-A ([REALITY-V-NEURAL-INTEGRATION-INTERFACE.md](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/docs/REALITY-V-NEURAL-INTEGRATION-INTERFACE.md)).
- **No full-system optimization pass:** Execution remains within frozen `65,536 B` partition, `48 MiB` Pharos residency, and `256 MiB` Win32 Job ceilings without starting `REALITY VI`.
