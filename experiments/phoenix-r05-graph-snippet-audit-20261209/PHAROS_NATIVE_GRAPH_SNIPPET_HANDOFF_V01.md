# R05 Graph & Snippet Pipeline Audit — Handoff for Pharos-Native Graph Architecture

**Date:** 2026-12-09  
**Audit role:** Read-only architecture audit & Pharos-native design handoff (`DESIGN_ONLY`, `execution_authorized: false`)  
**Audited R05 Checkout:** `C:\code land\phoenix-library-shell-integrated-20261203` (commit `5d16cb29b64428ed6534463deeace2426c3bb335`, release `phoenix-library-shell-integrated-20261203-r05`)  
**Related Library Records:**
- R05 Shortrun Probe: `research:run:phoenix-shortrun-components-r05:shortrun-components-r05-20261205-v01:a001`
- PH-03 Three Eyes: `research:run:pharos-ph03-three-eyes-v01:ph03-three-eyes-qual-20261207:a001`
- PH-04 Conservation of Identity: `research:run:pharos-ph04-conservation-of-identity-v01:ph04-conservation-qual-20261207:a001`
- II-06 The Joining Perf Floor: `research:run:memory-ascent-ii-06-the-joining-v01:ii06-whole-system-perf-floor-20261207:a001`
- Jina v5 Appendage 256 MiB Job Probe: `research:run:jina-v5-appendage-optimisation-v01:tier1-3-sovereign-cuda-graphs-e2e-20261207t1600z:a001`

---

## 1. Executive Finding

**R05 does not store text snippets inside its compiled graph artifacts.** Every persisted graph/scene binary (`.phxgg2`/`.pgg2`, `.phxs1` archive, `.phxi1` product index) stores **byte offsets `(start, end)`** plus **short labels**, never raw source prose excerpts:

1. **Structural, entity, and semantic generations (`.pgg2`)** store `(start: u32, end: u32)` byte coordinates against a single pinned document hash plus short labels (`Entity.label`, `Chapter.title`, `Event.label`, `Episode.label`, `MemoryStateCandidate.key`/`value`).
2. **Compiled scene products (`phoenix-scene-compiler/src/compile_v2.rs`, wrapped by `compile_v3.rs`)** leave `inspector_ref = 0` and `provenance_ref = 0` on every node and edge, write `ProductReferenceRecord` (`source_offset`, `source_len`) **only** for `Document` (`kind = 1`) and `Evidence` (`kind = 2`), and never read `ProductIndex::references()` in any UI view (`release_lock.rs:544` is its only caller).
3. **Snippets and excerpts are resolved out-of-band at display or candidate-creation time** across four disconnected mechanisms—most of which assume the document is currently open in the editor's single `DocumentLease`.

Making the graph system **Pharos-native** means replacing `phoenix-alex` + single-lease slicing + dead `inspector_ref` fields with **Pharos-conserved `SourceBinding` + bidirectional occurrence resolution + multi-span `ProductReferenceRecord` bindings**, while keeping compiled scene archives snippet-free on disk (well inside Memory Ascent's **256 MiB aggregate Windows Job** budget).

---

## 2. End-to-End Audit: How R05 Builds Graphs & Resolves Snippets

### 2.1 Generation Layer (`.phxgg2` / `-entity-v2.pgg2` / `-semantic-v3.pgg2`)

| Crate / File | What enters `.pgg2` `Strings` slab | What is stored as coordinates only | Observed Shortrun (`docs/shortrun.md`) |
| --- | --- | --- | --- |
| `phoenix-document-producer/src/build.rs` | `Document.source_id`, `Chapter.title`, chapter `SpanRecord.label` (`paragraph-span` uses default empty `StringRef`) | `Chapter`, `Paragraph`, `Sentence`, `Chunk` `(start, end)` byte intervals + hashes | 1 doc, 10 ch, 1,014 para, 2,361 sent, 394 chunks (117–512 B, p50 466 B; 94.2 ms median) |
| `phoenix-entity-producer/src/build.rs` | `EntityRecord.label`, `EntityRecord.custom_kind` | `MentionRecord` & `EvidenceRecord` `(id, entity_id, mention_id, chunk_id, start, end, role, flags)` bounded inside one chunk + one sentence (`resolve_structure`) | 86 entities, 1,115 mentions / evidence (NER 2,738.4 ms across 20 windows, `known_count = 0`; Alex separate 1.64 ms) |
| `phoenix-story-producer/src/build.rs` | `Event.label`, `Episode.label`, `MemoryStateCandidate.key`/`value`, receipts | `TypedRelationshipCandidateRecord` sets `premise_start = 0, premise_end = 0`; links candidates via `CandidateEvidenceBindingRecord -> EvidenceId` (`EvidenceRole`) | 603 semantic candidates (232 events, 41 episodes, 87 memberships, 73 relationships, 1 identity, 76 temporal, 7 causal, 41 memory, 45 contextual), 1,006 bindings |

**Key structural observation (`scene_authority_v2.rs`):**  
`phoenix_alex::Lexicon` is invoked in `scene_authority_v2.rs` for both `registry_name_mentions` (exact `Label | Alias` only, capitalized initial char, unique resolution -> `MENTION_FLAG_REGISTRY_NAME`) and `speaker_evidence` (`phoenix_attribution::attribute`). Meanwhile, `phoenix-analysis-bridge.exe` ran `Dynamic NER` with `known_count = 0` (`2.74 s`, 20 inference windows distinct from the 394 structural chunks). Thus R05 runs two uncoordinated lexical pipelines on every document.

### 2.2 Scene Compiler & WGPU Product Index (`compile_v2.rs`, `compile_v3.rs`, `labels.rs`)

- `compile_graph_generation_v3` (`crates/phoenix-scene-compiler/src/compile_v3.rs`) wraps `compile_graph_generation_v2` plus `VisualContractDraftV3` validation without altering archive or product-index records.
- `NodeProductRecord.label_offset..label_len` (`label_slab()`) stores short labels only:
  - Document `source_id`, Chapter `title` (or `"Chapter {n}"`), `"Paragraph {n}"`, `"Sentence {n}"`, `"Chunk {id}"`, Entity `label`, `"Speech"` or `"Evidence"`, Event/Episode `label`, or fixed strings `"Relationship"`, `"Identity"`, `"Temporal"`, `"Causal"`, `"Memory"`, `"Contextual"`.
- Every `NodeDraft` and `EdgeDraft` in `compile_v2.rs` sets **`inspector_ref: 0`** and **`provenance_ref: 0`**.
- `ProductReferenceRecord { stable_ref, source_offset, source_len, kind, flags }` (`24 B`) is pushed **only** for `Document` (`kind = 1`, `0..source_len`, `compile_v2.rs:412`) and `Evidence` (`kind = 2`, `record.start..record.end`, `compile_v2.rs:565`).
- `graph-render-wgpu/src/labels.rs` renders at most `MAX_VISIBLE_LABELS = 96` (`MAX_RESIDENT_LABELS = 256`) node labels via `LabelPriorityRecord` + focus (`hover`, `selected`, `source_members`, `walk_current`). **Zero snippet text is rendered on the GPU canvas.**

### 2.3 Where R05 Snippets Actually Originate (Four Fragmented Consumer Paths)

| Path | Code Location | Mechanism & Source Dependency | Limitation / Seam |
| --- | --- | --- | --- |
| **1. Source-local graph scope** | `crates/phoenix-app-core/src/source_scope.rs` -> `apps/phoenix-shell-proof/src/shell/source_local.rs` | `SourceScopeIndex::build` indexes only `Document`, `Chunks`, `Evidence`. `resolve(node)` returns `SourceBinding` spans (`start..end`). Clicking `Open source 1/N` runs `focus_saved_evidence` against active `editor_lease.content`. | Returns `SourceUnavailable::Unbound` for `Chapter`, `Paragraph`, `Sentence`, `Event`, `Episode`, and all 243 semantic midpoint nodes. Displays counts only (no inline snippet preview), and fails unless the target note is the currently active editor buffer. |
| **2. Atlas NLI candidate inspector** | `crates/phoenix-analysis-contract/src/types.rs`, `atlas_control.rs`, `atlas_review.rs`, `context_inspector.rs`, `graph_selection.rs` | `PhoenixAnalysisArtifactV1` persists full `premise: String` + `hypothesis: String` per NLI candidate (`premise_start..premise_end`). `context_inspector.rs` displays `candidate.premise`; `"FOCUS EXACT EVIDENCE"` jumps via `current_candidate_binding` (`first CandidateEvidenceBindingRecord -> EvidenceRecord.start..end`) and selects `(left, right)` graph entities. | Splits snippet source (`analysis.nli_candidates[i].premise`) from jump range (`EvidenceRecord.start..end`). Does not apply to deterministic relationships/events/causals. |
| **3. Character appearances sidebar** | `crates/phoenix-app-core/src/appearances.rs` -> `apps/phoenix-shell-proof/src/shell/appearances.rs` | Merges `MentionRecord` + `SpeakerEvidence` offsets in source order. On UI render, slices `lease.content` around `row.start` (`line_start..limit`) through `excerpt(line)` + `'…'` truncation (`10` cards/page). | Bound to single active `DocumentLease` (`AppearanceKey`); cannot pull snippets across closed notes/revisions or non-evidence semantic nodes. |
| **4. Story Bible, Plot Threads & Memory Excerpts** | `bible.rs`, `plot_threads.rs`, `phoenix-memory-coordinator/src/retrieval.rs`, `entity_highlights.rs`, `workspace_search.rs`, `phoenix-kammi-store` | `bible.rs:179` / `plot_threads.rs:374` slice `lease.content.get(start..end)`. `memory-coordinator/retrieval.rs:581` materializes `ContextEvidenceExcerpt` under `max_bytes` from pinned memory source. `workspace_search.rs` uses `Snippet::new` and `phoenix-kammi-store` uses SQLite FTS `snippet(...)`. | Each subsystem reimplements text slicing, overlap guards, and identity filtering independently. |

---

## 3. Architectural Seams Exposing How to Make the Graph System Pharos-Native

1. **Duplicate / Uncoordinated Lexical Recognition (`Alex` vs `Dynamic NER` vs `Pharos`):**  
   R05's `phoenix-alex` (`MAX_SURFACE_TOKENS = 6`, separator splitting on non-ASCII in legacy config, single-doc `&lease.content` scan) sits parallel to GLiNER (`known_count = 0`). Replacing `phoenix-alex` with **Pharos (`LexicalProfile::v3()`)** unifies literal (`>4` tokens, Unicode-preserving), structural (Dragonfly II Thompson witnesses), and approximate (Dragonfly III Levenshtein/OSA) recognition behind one Chrysalis authority snapshot—and lets known Pharos-resolved spans feed downstream NER/NLI budgets cleanly instead of leaving `known_count = 0`.
2. **Unbound Semantic Nodes & Unused `ProductReferenceRecord` / `inspector_ref`:**  
   All 243 semantic midpoint nodes, 232 events, 41 episodes, and 3,385 structural Chapter/Paragraph/Sentence/Chunk nodes have `inspector_ref = 0` and no `ProductReferenceRecord` in `.phxi1`, even though `CandidateEvidenceBindingRecord` already links 1,006 evidence bindings in `.pgg2`. Binding these into a generalized `ProductReferenceRecord` / multi-span inspector index fixes `SourceUnavailable::Unbound` for the whole graph without storing prose in `.phxs1`/`.phxi1`.
3. **Single-Editor `DocumentLease` Coupling vs Multi-Source Bidirectional Access:**  
   `focus_saved_evidence` and `appearances.rs` assume the inspected note is currently open in the editor. **PH-04 / II-06 Pharos** already provides `ReadPolicy::{RequireCurrent, AllowHistorical}`, 5-dimensional currentness checks (`source`, `identity`, `recognition`, `policy`, `permission`), verified original byte resolution (`(resource_id, revision_id, start..end, digest, alg)`), and batched reverse `occurrences_for_identities` (`ObservedIdentity` vs `CanonicalIdentity`) over BC1-03 without needing the UI editor buffer open.
4. **The `65,536 B` Pharos Per-Source Cap vs `159,398 B` Full Documents:**  
   `docs/shortrun.md` is `159,398 B` (`394` sentence-aligned chunks, max `512 B` each). Because Pharos enforces `PREPARED_SOURCE <= 65,536 B` cleanly (returning `OversizedSource` rather than silently truncating), R05 should pass Pharos either `ChunkRecord`-grouped chapter/segment slices (`<= 64 KiB`, preserving document-global byte offsets) or per-chunk spans, preserving `S-14` longest-span overlap rules on reassembly.
5. **Preserving the 256 MiB Job Ceiling (`II-06` + `Jina v5` Appendage Finding):**  
   Keeping compiled graph `.phxs1` / `.phxi1` artifacts snippet-free and embedding sidecars in `.phxe1` / `.phxq1` (rather than bloating graphs with strings or loading heavy ONNX weights in-process) kept Memory Ascent under `2.3 MiB` peak Job memory in our 256 MiB Job check while resolving snippets lazily by verified byte interval.

---

## 4. Recommended Pharos-Native Migration Path (Handoff Next Steps)

1. **P1 — Bind Pharos `SourceBinding` into `ProductReferenceRecord` & `SourceScopeIndex`:**
   - Emit `ProductReferenceRecord` entries in `compile_v2.rs` for `Chapter`, `Paragraph`, `Sentence`, `Chunk` (`kind` Structural), and link `Event`, `Episode`, and all 6 semantic midpoint kinds (`Relationship`, `Identity`, `Temporal`, `Causal`, `Memory`, `Contextual`) to their `CandidateEvidenceBindingRecord -> EvidenceRecord` spans using `inspector_ref` ranges.
   - Extend `SourceScopeIndex` (or replace it with a Pharos-backed resolver) so selecting *any* graph node or semantic edge resolves `(resource_id, revision_id, start..end, content_digest, digest_alg)` cleanly.
2. **P2 — Replace `phoenix-alex` in `scene_authority_v2.rs` with Pharos (`PH-03`/`PH-04`):**
   - Map R05 `EntityRegistry` (entities, aliases, folds, withdrawals) into a Pharos-compatible read-only `IdentityAuthority` snapshot (`Live | Folded | Withdrawn | Conflicted | Dangling`).
   - Run Pharos `LexicalProfile::v3()` over BC1-pinned `<= 64 KiB` chapter/chunk segments to supply `registry_name_mentions`, speaker cue anchoring for `phoenix-attribution`, and optional `known_spans` hints to `phoenix-analysis-bridge.exe` (`known_count > 0` skip/budgeting).
3. **P3 — Lazy Verified Snippet Resolver for Graph Inspector & Appearances:**
   - Replace direct `lease.content[start..end]` slicing in `appearances.rs`, `plot_threads.rs`, `bible.rs`, and graph hover/selection cards with a shared **Pharos Verified Snippet Service** supporting `ReadPolicy::{RequireCurrent, AllowHistorical}`, explicit byte-boundary validation (never clamping corrupt offsets), and UI staleness badges when the editor buffer diverges from the graph revision.
4. **P4 — Reverse Identity-to-Snippet Queries & Optional Semantic Retrieval:**
   - Power "Show snippets for Entity / Merged Alias across workspace" using Pharos batched `occurrences_for_identities` (`CanonicalIdentity` + `ObservedIdentity`), and optionally join with Sovereign CUDA `.phxe1`/`.phxq1` (`jina-v5-nano`) for semantic snippet recruitment when exact/structural hits are absent.

---

## 5. Limits & Provenance

- Audit findings rest directly on static inspection of `C:\code land\phoenix-library-shell-integrated-20261203` (`5d16cb29b64428ed6534463deeace2426c3bb335`) and the previously registered R05 Shortrun component probe receipts (`phoenix-shortrun-component-probe-20261205`).
- No source code in `phoenix-library-shell-integrated-20261203` or `rust/` was modified, and no new runtime benchmark of `PhoenixShell` GUI rendering was executed during this audit.
