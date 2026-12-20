# KAMMI FRONTIER · FOB-01 Implementation Proposal (`kammi-hybrid-runtime`)

**Status:** `IMPLEMENTATION_PROPOSAL__AWAITING_OWNER_GO`  
**Track:** Track B (Engineering Forward Operating Base) — independent of Track A [`H1_QUAL_PROTOCOL_V03.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03.md)  
**Substrate:** Kammi Lab Library (`kammi-link-v01`) + read-only Kammi V3 `research:*` / `agent:pain:*`  
**Provisionally Named Crate:** `kammi-hybrid-runtime` (`program-infrastructure/kammi-hybrid-runtime/`, `0.1.0-dev`)

> **Production & Custody Safety Contract:** No production defaults in `kammi-link-v01` or `phoenix-native` change without explicit Owner authorization. Existing `library_search` SQLite FTS5 remains operational as the default path. Kammi V3 Custody V02 remains frozen (`custody:*` and `phoenix:*` untouched), H0/RevC remain frozen, and operational FOB telemetry never becomes confirmatory H1 scientific evidence or alters locked `H1-C1 / H1-C2 / H1-C3` identities.

---

## 1. Architectural Posture & Zero-Duplication Component Reuse

Rather than copying retrieval implementations out of `phoenix-native`, `phoenix-wild-02`, `kammi-ledger-rs`, or `experiments/phoenix-hybrid-01`, `kammi-hybrid-runtime` acts as an isolated orchestration and index-lifecycle crate linking directly to existing workspace crates:

| Capability Role | Reused Canonical Crate / Module | Exact Responsibility & Anti-Duplication Boundary |
|---|---|---|
| Corpus eligibility, secret & custody firewall | `kammi-link-library` ([`lib.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-link-v01/crates/kammi-link-library/src/lib.rs)) | Reuses `BLOCKED_PATH_TOKENS`, `BLOCKED_FILENAMES`, content secret regex quarantine, read-only SQLite `library_artifacts` handle, opaque `artifact_id` resolution, and read-only `research:*` V3 bridge. |
| Embedding runtime & `.phxe1` exact pages | `kammi-core`, `kammi-embed` (`program-infrastructure/kammi-ledger-rs/crates/`), `phoenix-memory-embeddings` | Preserves `PadFree` (`gemma300_q4`), `Padded` (`jina_v5_nano_q4f16`), `Single` contracts, exact query/doc prefixes, and `VerifiedEmbeddingPagesV1` / `EmbeddingPageExpectation`. |
| Compressed semantic index (`.phxq1`) | `phoenix-turboquant` (`rust-native/phoenix-spikes/phoenix-turboquant`) | Reuses `VerifiedQuantizedIndex`, `SearchKernel`, and `tq4_rerank64` (paired against exact `.phxe1` rescoring, enforcing `100%` admitted-candidate exact parity). |
| Lexical incumbent channel (`QPS L0`) | `phoenix-lexical-qps` (`phoenix-native/crates/phoenix-lexical-qps`) | Executes incumbent QPS L0 scoring without reopening RevC or inheriting `k_lock = 8`. |
| Discourse / proof graph channel (`WILD-02`) | `phoenix-wild-02` (`experiments/phoenix-wild-02`) | Linked **in-process** via library crate (via a thin build-isolation adapter if Cargo patch constraints require one), eliminating `wild-bridge`'s `6,229 ms` subprocess JSON IPC overhead while typing inferred vs authoritative edges cleanly. |
| Bounded post-pack NLI adjudicator *(opt-in)* | `phoenix-rel-post` (`rust-native/phoenix/crates/phoenix-rel-post`) | Reuses `NliModel::load_with_ort_info` strictly over packed context spans (`<= 10` spans) only when enabled by calibrated policy (`Hill-Climb #3`). |

---

## 2. Initial Product Baseline (Strict Opt-In & Telemetry-Complete)

### 2.1 Gateway Integration Boundary (`kammi-link-v01`)

The permanent MCP endpoint (`/mcp/library/v1` on `kammi-link-mcp` / `kammi-link-gateway.exe`), OAuth 2.1 PKCE, bearer token auth (`antigravity.token` / scoped client credentials), loopback Host-header validation, and `-32003` custody rejection remain untouched.

- **Default Behavior Preserved:** `library_search` continues serving SQLite FTS5 + read-only V3 `research:*` hits identically.
- **Opt-In Hybrid Exposure:** Introduce a build/runtime feature flag (`--enable-hybrid-runtime-exp`, default `false`) plus an explicit experimental mode parameter (`mode: "hybrid_rrf_3way_exp"` or gated opt-in tool `library_search_hybrid_exp`) so hybrid execution only runs on explicit caller opt-in after an immutable generation is built and verified.
- **Pre-Index & Pre-Retrieval Access Enforcement:** Every indexing pass and every retrieval query filters strictly through `kammi-link-library` exclusion rules (`BLOCKED_PATH_TOKENS`, `BLOCKED_FILENAMES`, live secret content scan, `research`/`agent` namespace enforcement) **before** spans enter `.phxe1` / `.phxq1` / QPS / WILD-02 and **before** any hit leaves the runtime. Never emit unscreened host filesystem paths across MCP; emit opaque `artifact_id` handles plus verified `source_uri` metadata only within authorized Library scope.

### 2.2 Immutable Generation & Identity Binding (`HybridGenerationManifest`)

Every offline or incremental build emits an immutable versioned directory (`<data_dir>/hybrid_generations/<generation_id>/`) swapped atomically via `CURRENT` pointer after `blake3` self-verification:

- `generation_id` (monotonic UTC + `blake3` short digest), `runtime_version`, `schema_version`
- `corpus_snapshot_sha256` & `exclusion_audit_sha256` (exact counts of indexed docs/sections/AST spans and excluded files)
- `ast_chunker_id` (ATX heading ancestor stack contract, enforcing `heading_level(parent) < heading_level(child)` and `0` synthetic hierarchy cycles)
- `embedder_binding`: `model_id`, `model_sha256`, `tokenizer_sha256`, `ort_version`, `ort_ep`, `contract_mode` (`PadFree`), `dims`, `query_prefix`, `doc_prefix`, `batch_single_parity_min_cosine`
- Artifact store digests: `exact_phxe1_blake3`, `tq4_phxq1_blake3`, `qps_index_blake3`, `wild02_graph_blake3`, plus optional `nli_model_sha256` (bound only when post-pack adjudication is active).
- Simultaneous maintenance of both **`exact_phxe1`** and **`tq4_rerank64`** backends under matching `numeric_id` / `span_id` keys so live exactness audits can compare quantized shortlists against exact vectors on the identical generation.

### 2.3 Structured Output & Operational Telemetry Contract

Each opt-in `kammi-hybrid-runtime` query response returns:
1. **`evidence_spans[]`** (packed within declared token budget, default `1,500` tokens): `rank`, `artifact_id` (`art_...`), `span_id`, `doc_id`, `heading_path`, `byte_offset_start..end`, `revision_group_id`, `temporal_status` (`active` / `superseded` / `historical`), `provenance_class` (`authoritative_corpus_or_v3_graph` vs `experimental_inferred_only`), `final_score`, `text_slice`, and per-channel **`channel_traces[]`** (`channel_id`, `channel_rank`, `raw_score`, `rrf_contribution`).
2. **Generation & Backend Identifiers:** `generation_id`, `index_backend` (`exact_phxe1` vs `tq4_rerank64`), `model_id`, `adjudication_status` (`none` vs calibrated sufficiency/abstention verdict).
3. **Operational Latency & Acquisition Telemetry:** `t_decompose_ms`, `t_embed_ms`, `t_lexical_ms`, `t_ann_ms`, `t_graph_ms`, `t_fuse_ms`, `t_nli_ms`, `t_pack_ms`, `t_e2e_wall_ms`, `execution_mode` (`sequential` vs `concurrent`), `candidate_pool_size`, and `budget_tokens_used`.

---

## 3. Five Ordered Hill-Climbing Priorities (And Scientific Firewall)

1. **Priority 1 — Persistent, Incremental Hybrid Indexing:**
   - Diff incoming Library SQLite rows (`sha256`, `mtime_secs`, `bytes`) against the active `HybridGenerationManifest` so routine Library updates only re-embed changed/new documents (`gemma300_q4` throughput was `4.06 spans/s` = `1,241 s` full rebuild for `5,040` spans in H0-SCALE), then publish a new `.phxe1` / `.phxq1` / QPS / WILD-02 generation atomically with `prev` rollback support.
2. **Priority 2 — Revision-Aware & Temporal Retrieval:**
   - Make `revision_group_id`, V3 `superseded_by` links, and `temporal_mode` (`explicit_version`, `historical_as_of`, `implicit_current_state`) first-class signals in scoring and packing, directly addressing H0-SCALE's `-0.235 nDCG@10` lag on `revision_supersession` where dense embeddings penalized stale drafts insufficiently relative to `qps_l0` / `wild01`.
3. **Priority 3 — Witness-Aware Evidence Packing & Bounded Sufficiency Adjudication:**
   - Replace naive greedy score truncation with clause/sub-obligation coverage + defeater-preserving `1,500`-token packing (raising complete-witness rates from `33.3%–41.7%` toward complete clause coverage), paired with calibrated post-packing `modernbert_nli_q4f16` adjudication once DEV calibration completes under Track A.
4. **Priority 4 — Real-Workload Retrieval Observability:**
   - Emit structured JSONL telemetry (cold/warm `p50 / p95 / p99`, concurrent contention factor, `tq4` vs `exact` periodic shadow parity sampling modeled on [`SemanticShadowConfig`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-memory-coordinator/src/semantic_shadow.rs#L68-L81), zero-hit/stale-revision warnings, and draft `agent:pain:*` diagnostics requiring explicit operator review before V3 registration).
5. **Priority 5 — Selective Acquisition & Adaptive Retrieval Policies:**
   - Route high-confidence exact identifier/symbol lookups (`QPS L0` margin gate) past `53 ms` Gemma query embedding when safe, and invoke `~1.5 s` bounded post-pack NLI only when top-packet margin, contradiction cues, or abstention risk triggers escalation.

> **Engineering-to-Science Firewall:** Production telemetry, shadow parity samples, and user pain signals discovered on FOB-01 may motivate new DEV experiments or engineering tickets, **never** serve as confirmatory H1 evidence and **never** alter frozen `H1-C1`, `H1-C2`, or `H1-C3` specifications under active protocol evaluation.

---

## 4. Integration Boundaries: Phoenix Native & Kammi V3 Custody V02

### 4.1 Stable `PhoenixHybridAdapter` Boundary

`phoenix-native` (`DualFaceIngestionCoordinator` in [`phoenix-memory-coordinator`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-memory-coordinator/src/lib.rs)) retains **sole authority** over local workspaces, documents, conversations, and immutable V3 generation commits ([`phoenix-memory-contract`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-memory-contract/src/lib.rs)). Integration uses a narrow, trait-driven adapter (`PhoenixHybridProvider` / `PhoenixHybridAdapter`):

- **Inbound (`RecallTurn` / `MemoryScope` -> `HybridRetrievalRequest`):** Maps conversation/document scope fingerprints, explicit temporal bounds (`TemporalEnvelopeRecordV1`), and exclusion flags into `kammi-hybrid-runtime` without handing mutable store ownership to the retrieval service.
- **Outbound (`HybridRetrievalResponse` -> `ContextCandidateItem` / `ContextEvidenceExcerpt`):** Translates `evidence_spans[]`, `DocumentRevisionRecord` / `SupersessionRecord` / `ValidityIntervalRecord` metadata, and optional `NliAdjudicationRecord` annotations into Phoenix's read-only recall structures, preserving provenance separation between authoritative Phoenix generations and external Library/inferred hits.
- **Failure Isolation:** If `kammi-hybrid-runtime` is absent, building, stale (`SemanticSidecarStatus::Stale`), or times out, Phoenix Native falls back deterministically to its local `LEXICAL_RECALL_PATH` (`phoenix-lexical-qps`) without blocking local turn commit or recall.

### 4.2 Kammi V3 Custody V02 & MCP Security Boundary

- **Kammi V3 (`127.0.0.1:4193`):** Custody V02 schemas, tokens, WebAuthn/Ed25519 grant checks, and `custody:*` / `phoenix:*` partitions remain completely frozen. `kammi-hybrid-runtime` uses read-only access strictly to `research:*` and `agent:pain:*`.
- **MCP Gateway (`127.0.0.1:4196`):** Permanent `/mcp/library/v1` contract stays additive and backwards-compatible; no scope escalation, no unscreened raw paths, and `100%` retention of `BLOCKED_PATH_TOKENS` and secret quarantine.

---

## 5. Staged Implementation Plan (Awaiting Owner GO)

1. **Stage B1 — Isolated Crate Scaffold & Exact Parity Harness *(Next upon Owner GO)*:** Create `program-infrastructure/kammi-hybrid-runtime/` linking `kammi-link-library`, `kammi-embed`, `phoenix-turboquant`, `phoenix-lexical-qps`, and `phoenix-wild-02`; implement `HybridGenerationManifest` builder over read-only Library SQLite snapshots with strict exclusion tests, `.phxe1`/`.phxq1` parity tests, and sequential + concurrent wall-clock benchmarks (`0` edits to `library_search` defaults).
2. **Stage B2 — Opt-In Gateway Mode & Incremental Delta Indexer:** Wire `--enable-hybrid-runtime-exp` into `kammi-link-gateway` behind explicit opt-in MCP mode plus SHA-256 delta indexing, atomic `CURRENT` swap, and JSONL observability.
3. **Stage B3 — Temporal Revision Graph & Phoenix Adapter:** Add first-class `revision_group_id` / `superseded_by` resolution and `PhoenixHybridAdapter` behind a disabled-by-default feature flag in `phoenix-memory-coordinator`, verified with offline parity/fallback tests.
