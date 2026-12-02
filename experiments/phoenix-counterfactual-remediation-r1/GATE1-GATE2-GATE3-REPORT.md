# Phoenix Counterfactual Remediation R1 — Pre-Merge Gates 1, 2, and 3 Report

- **Disposition:** `REMEDIATION_QUALIFIED_WITH_LIMITS` (unchanged)
- **Isolated R1 Worktree:** `C:\code land\clean-rust-remediation-r1` (branch `phoenix-cf-remediation-r1`, base `5954cb86`)
- **Primary Repo & Running Releases Modified:** **None**
- **Machine-Readable Receipts:**
  - [GATE1-CALLPATH-AUDIT-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/GATE1-CALLPATH-AUDIT-RECEIPT.json)
  - [GATE2-GOLDEN-DISPOSITION-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/GATE2-GOLDEN-DISPOSITION-RECEIPT.json)
  - [GATE3-INTEGRATION-TARGET-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/GATE3-INTEGRATION-TARGET-RECEIPT.json)

---

## Gate 1 — Production Source-Binding Enforcement

### Production Call-Path Coverage Matrix

| Entrypoint | Classification | Authority Origin & Enforcement |
| --- | --- | --- |
| `src-tauri/src/phoenix_rpc.rs::graphRebuild:compileDualWrite` + `src/app/graph-rebuild/graph-rebuild.service.ts::attachNativeGraphCompilerSidecar` | **Authoritative production path** | `noteTexts` + `replayManifest` document versions sent as `sourceDocuments[]` with canonical `phoenix-source-binding/v1` `sourceBinding` (also supports resident `textHash` lookup via `self.graph_runs`). Replaced permissive `compile_legacy_snapshot(&snapshot)` with fail-closed `compile_dual_write_with_source_authority` -> `compile_legacy_snapshot_against_sources`. |
| `rust-native/phoenix/crates/phoenix-analysis-bridge/src/main.rs` -> `analysis.rs::analyze_loaded` -> `ner.rs::LoadedNer::run` -> `run_loaded` | **Authoritative production path** | `PhoenixAnalysisRequestV1.binding.content_hash` verified against `blake3(text)` in `validate()` **and** defensively re-verified at entry of `ner.rs::run_loaded`; passes `surface_hits: &[]`. |
| `rust/phoenix/crates/phoenix-runtime/src/lib.rs:4950` (`phase1_scan` -> `PhoenixNerEngine::extract_mentions`) | **Authoritative production path** | Mirrored `source_binding.rs` (via `#[path]`) and `SurfaceHit.source_binding` + `scan_bound_surface_hits` into desktop bridge crates `rust/phoenix/crates/{phoenix-types, phoenix-alex}`; wired freshly scanned `bound_surface_hits` into `SurfaceNerInput` instead of `&[]`. |
| `src-tauri/src/phoenix_rpc.rs::{open_graph_run, documentSemantic:build/materialize, documentProfile:classify, documentChunk:build}` | **Authoritative (already content-addressed)** | Content-addressed `blake3` text+entity identities; `build_document_semantic_document` enforces CF-04 deferral and CF-02 polarity/passive guards automatically. |
| `rust-native/phoenix/crates/phoenix-chunker/src/api.rs` (`lens_chunks_against_source`, `default_lens_chunks_against_source` vs legacy `lens_chunks*`) | **Unused in current product (public API hardened)** | 0 current production callers (`documentChunk:build` calls `build_chunks` only). Added `require_binding=true` source-bound APIs; documented legacy wrappers as non-authoritative compatibility only. |
| `rust-native/phoenix/crates/phoenix-graph-rebuild/src/compiler/{mod.rs, dual_write.rs}` (`compile_legacy_snapshot*`, `compile_dual_write_snapshot`) | **Diagnostic / legacy compatibility (non-authoritative)** | Removed from `src-tauri` authoritative path; added multi-document `compile_legacy_snapshot[_strict]_against_sources`; documented legacy wrappers as non-authoritative only. |
| `rust-native/phoenix/crates/phoenix-graph-rebuild/src/builder.rs::build_graph_rebuild_snapshot` | **Diagnostic / legacy with explicit limits** | Stamps `SourceRevisionBinding::from_text` and enforces CF-04 + CF-02; remains explicitly disconnected from Stage 2 `SurfaceNerOutput` (`CF-03` limit). |
| `rust/phoenix/crates/phoenix-invarant/src/semantic.rs:1217` | **Diagnostic / legacy separate trait** | Legacy `phoenix-invarant` provider trait; does not consume `SurfaceHit` sidecars or compile `GraphRebuildSnapshot`. |
| `rust-native/phoenix/crates/phoenix-api/src/bin/*` | **Diagnostic / benchmark (non-authoritative)** | Offline benchmark/smoke inputs only. |
| `phoenix-native` (`D:\phoenix-story-gate0-20261114`) `crates/{phoenix-alex, phoenix-graph-generation-v2, phoenix-semantic-lens, phoenix-entity-producer}` | **Unresolved (separate repository)** | Separate Git repo (`KittClouds/phoenix-native.git`); untouched by `clean-rust` R1 and tracked in Gate 3. |

### Exact Gate 1 Patched Files (Isolated R1 Worktree Only — 14 Files)
1. [source_binding.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-types/src/source_binding.rs)
2. [compiler/mod.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-graph-rebuild/src/compiler/mod.rs)
3. [phoenix-graph-rebuild/src/lib.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-graph-rebuild/src/lib.rs)
4. [phoenix-graph-rebuild/src/tests.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-graph-rebuild/src/tests.rs)
5. [phoenix-chunker/src/api.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-chunker/src/api.rs)
6. [phoenix-analysis-bridge/src/ner.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-analysis-bridge/src/ner.rs)
7. [rust/phoenix/crates/phoenix-types/src/lib.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust/phoenix/crates/phoenix-types/src/lib.rs)
8. [rust/phoenix/crates/phoenix-alex/src/surface.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust/phoenix/crates/phoenix-alex/src/surface.rs)
9. [rust/phoenix/crates/phoenix-alex/src/lib.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust/phoenix/crates/phoenix-alex/src/lib.rs)
10. [rust/phoenix/crates/phoenix-rel-post/src/lib.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust/phoenix/crates/phoenix-rel-post/src/lib.rs)
11. [rust/phoenix/crates/phoenix-runtime/src/lib.rs](file:///C:/code%20land/clean-rust-remediation-r1/rust/phoenix/crates/phoenix-runtime/src/lib.rs)
12. [src-tauri/src/phoenix_rpc.rs](file:///C:/code%20land/clean-rust-remediation-r1/src-tauri/src/phoenix_rpc.rs)
13. [src/app/graph-rebuild/graph-rebuild-snapshot.ts](file:///C:/code%20land/clean-rust-remediation-r1/src/app/graph-rebuild/graph-rebuild-snapshot.ts)
14. [src/app/graph-rebuild/graph-rebuild.service.ts](file:///C:/code%20land/clean-rust-remediation-r1/src/app/graph-rebuild/graph-rebuild.service.ts)

### Executable Regression Receipts
- **`rust-native/phoenix` (`--locked --no-fail-fast`):**
  - `phoenix-types`: **32 passed, 0 failed**
  - `phoenix-chunker`: **40 passed, 0 failed** (incl. `lens_chunks_against_source_rejects_stale_and_unbound_sidecars_at_api_boundary`)
  - `phoenix-analysis-bridge`: **3 passed, 0 failed** (incl. `run_loaded_rejects_mismatched_document_hash_before_execution`)
  - `phoenix-graph-rebuild`: **86 passed, 1 failed** (incl. `gate1_compile_legacy_snapshot_against_sources_enforces_authority_and_multi_doc_bounds`; sole failure is `BASE-02` `shortrun_golden_fixture_matches_rust_governance`)
- **`src-tauri` + desktop `rust/phoenix/crates/*` (`--locked --lib`):**
  - `phoenix-tauri`: **62 passed, 0 failed, 3 ignored** (incl. `compile_dual_write_rejects_missing_source_documents_authority` and `compile_dual_write_rejects_stale_and_unbound_snapshots_and_admits_fresh_revision`)
- **Immutability:** `17/17` Phase 0 SHA-256 hashes verified; `0` changes on `Cargo.lock`, `docs/shortrun.md`, or `memory-governance-shortrun-golden.json`.

---

## Gate 2 — Golden Governance Disposition (`BASE-02`)

- **Baseline source:** Identical CRLF `docs/shortrun.md` (`161,490` bytes, `2,092` CRLF, SHA-256 `21470d2874e061b29baeb1cd2f41a989c598170e025ee063362d8b815a3ea977`). Sealed golden untouched.
- **Exact single action change (`shortrun:chunk:129`, ordinal `129`, bytes `52384..52767`):**
  - **Source text:**
    > “You grew back your teeth?” Ryan noticed. “You must have drunk a lot of milk.”
    >
    > Ghoul responded by leaping on the beach, unleashing a dozen ice daggers at Ryan at the same time. Apparently, he no longer played baseball but throwing knives. The courier accepted the challenge.
    >
    > Ryan stopped time, brought out the knives hidden under his trench coat, aimed, and threw them.
  - **Baseline (`5954cb86`):** `attenuate` (`confidence: 0.5450`, `reason: target_superseded_by_later_memory_evidence`, `audit:relationship_supersession`, `audit:supersession_risk:0.70`, `evidenceCount: 11`). Fabricated bogus relationship `typed:shortrun:129:entity-ryan:approves_or_accepts:entity-len` (and reversed edge `entity-len:approves_or_accepts:entity-ryan`) by bridging `"Ryan"` (`52549`) -> `"no longer"` -> `"The courier accepted the challenge."` -> pre-existing Alex exact substring hit `"len"` (`entity-len`) inside `"chal[len]ge"` (`52663..52666`), which collided with `entity-ryan:opposes:entity-len` in `shortrun:chunk:184`.
  - **R1 (`phoenix-cf-remediation-r1`):** **`retain`** (`confidence: 0.5440`, `reason: chunk_has_causal_or_memory_state_signal`, `audit:memory_state_count:3`, `evidenceCount: 3`, `relationships: 1 -> 0`, `edges: 2 -> 1`). Phase 3 (`CF-02C`) clause-local negation/sentence boundary guard in `facts.rs` refused to fabricate that cross-sentence relationship, removing the false supersession.
  - **Assessment:** **100% semantically justified (`retain`).** (Note: Alex matching `"len"` inside `"challenge"` is a pre-existing out-of-scope issue present in both baseline and R1.)
- **Other affected candidates & golden samples (disclosure):**
  - Phase 3 (`CF-02D`) eliminated all **29** loose cross-chunk `causal_edges` (`29 -> 0`; `relationships: 134 -> 115`, `edges: 125 -> 115`, `memory_state: 23 -> 22`) that baseline had fabricated across 1-to-13-chunk gaps whenever unrelated prose contained `"so"`/`"since"`/`"because"`.
  - Zero other action changes, but **61 same-action candidates** (`11` episodes + `50` chunks) shifted `causalImportance` (`1.0`/`0.67` -> `0.0`), confidence, and rationale — including all **3 mismatched golden sample rows**:
    - `episode:shortrun:8` (`compress`: `0.8372 -> 0.8247`, `causal_degree:4` removed)
    - `shortrun:chunk:113` (`retain`: `0.8267 -> 0.6320`, `chunk_has_causal_or_memory_state_signal` -> `chunk_has_retrieval_or_story_signal`)
    - `shortrun:chunk:210` (`retain`: `0.8267 -> 0.6540`, `chunk_has_causal_or_memory_state_signal` -> `chunk_has_retrieval_or_story_signal`)
- **Recommendation:** Ratify `retain` on `shortrun:chunk:129`, explicitly review the `29 -> 0` causal recall trade-off on `docs/shortrun.md`, and separately fix CRLF->LF byte-chunking reproducibility before cutting a versioned `v2` golden.

---

## Gate 3 — Integration Target Discovery (Read-Only)

- **Critical structural finding:** The live Gate 5 desktop app (`phoenix-shell.exe`) and the R1 remediation live in **two separate Git repositories**:
  1. **Repo A (`clean-rust` — `c:\code land\clean-rust` + `D:\clean-rust-phoenix-bridge-20260923`):**
     - Builds the live `--producer` subprocess binary `C:\phoenix-bin\gliner25-bridge-nvme-20260930\phoenix-analysis-bridge.exe` from `codex/phoenix-product-gliner25-bridge-20260923` (`b50d3c78`).
     - `git diff b50d3c78..5954cb86 -- rust-native/phoenix rust/phoenix src-tauri src/app/graph-rebuild` = **0 files changed** (100% bitwise identical Phoenix source). `main` (`e5a84994`) is 77 files / 22,140 lines older and is **not** a valid target.
  2. **Repo B (`phoenix-native` — `KittClouds/phoenix-native.git`, worktree `D:\phoenix-story-gate0-20261114`):**
     - **Running Gate 5 release:** `C:\phoenix-bin\phoenix-story-gate5-20261118\phoenix-shell.exe` (SHA-256 `3EB218BA...`), clean (`source_dirty: false`) from `codex/phoenix-story-gate5-20261118` (`07cc883c`).
     - **Staged Workspace Search release:** `C:\phoenix-bin\phoenix-workspace-search-20261118\phoenix-shell.exe` (SHA-256 `9AC256AD...`), staged from **`07cc883c` with `source_dirty: true`** (`codex/phoenix-workspace-search-20261118` still points to `07cc883c` — uncommitted Search edits!).
     - **Active Workspace Ownership / Portable Recovery worktree:** `D:\phoenix-story-gate0-20261114` on `codex/phoenix-workspace-recovery-20261118` at `07cc883c`, currently **dirty** with both uncommitted Search and Recovery edits.
- **File intersection with R1:** **Zero overlapping files** (distinct repos separated by the unchanged `PhoenixAnalysisRequestV1` / `PhoenixDocumentAnalysisV1` producer boundary). However, `phoenix-native` maintains its own `crates/{phoenix-alex, phoenix-graph-generation-v2, phoenix-semantic-lens, phoenix-entity-producer}`, which will **not** receive R1 fixes by merging into `clean-rust`.
- **Recommendation (Stopped at Integration Gate):**
  1. Leave `D:\phoenix-story-gate0-20261114` untouched so the workspace agent can cleanly commit Workspace Search and `codex/phoenix-workspace-recovery-20261118`.
  2. In `clean-rust`, confirm whether R1 lands on `codex/phoenix-product-gliner25-bridge-20260923` (`b50d3c78`, directly producing `phoenix-analysis-bridge.exe`) or `loopus-qwen35-08b-2026-10-02` (`5954cb86`) / `blackrootWorks-2026-10-03` (`8d0c063f`), then stage a versioned `phoenix-analysis-bridge.exe` once Gate 2 closes.
  3. Separately scope an R2 port if `phoenix-native`'s own in-repo `phoenix-alex` / `phoenix-graph-generation-v2` / `phoenix-semantic-lens` crates should enforce the same CF-01/CF-02/CF-04 invariants.
