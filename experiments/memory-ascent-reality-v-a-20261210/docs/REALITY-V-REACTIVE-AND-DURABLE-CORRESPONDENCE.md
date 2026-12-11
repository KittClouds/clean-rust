# REALITY V-A · REACTIVE & DURABLE CORRESPONDENCE

**Verified Modules:** [reactive.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/reactive.rs), [durable.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/durable.rs), [graph.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/graph.rs)  
**Tour & Test Proof:** [REALITY-V-TOUR-RECEIPT-V01.json](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/receipts/REALITY-V-TOUR-RECEIPT-V01.json), [reality_v.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/tests/reality_v.rs)

---

## 1. Cache, Dependency & Seal Binding Across Providers (`REALITY V-A` §6)

1. **`EnvironmentSnapshot` (`reactive.rs`):**
   - Binds `structural_provider_id` and `neural_status` alongside `structural_policy_digest` inside `partition_env_cache_key()`.
   - When swapping providers (`native.reality.structural/v1` <-> `phoenix.r05.structural/v1` <-> `dual.reality+r05.structural/v1`), `EnvironmentDelta::compute` emits `ChangeKind::StructuralProviderChanged` and `ChangeKind::StructuralPolicyChanged`, sets `partition_cache_valid = false`, and invalidates all dependent domains (`StructuralGeometry`, `ExecutionPartitions`, `PartitionRecognition`, `GlobalSelection`, `ZipperObservations`, `CaptureLinks`, `SemanticAttributions`, `SemanticEventsAndRoles`, `SemanticEpisodes`, `ContextualPopulation`, `ExplicitRelationships`, `ImplicitTopology`).
   - Verified in `reunion.provider_swap_invalidates_cache`: swapping `native` Composed -> `phoenix_r05` Exact triggers `negative_invalidation_triggered: true`, `partitions_invalidated: 4`, `partitions_reused_rebound: 0`, and full clean rebuild (`fallback_full_rebuild_reason` records exact provider change).

2. **Generation Manifest & Canonical Logical Seal (`graph.rs`):**
   - `GenerationManifest` records `structural_provider_id` and `neural_status`.
   - `compute_canonical_logical_digest` and `compute_generation_seal` hash both `StructuralRegion.layer_id`, `manifest.structural_provider_id`, and `manifest.neural_status`. Thus identically recognized graphs built under `native` vs `phoenix_r05` vs `dual` produce distinct, non-interchangeable digests and generation IDs.

3. **Durable Envelope & Restore Verification (`durable.rs`):**
   - `DurableGenerationHeader` and `DurableRestoreReport` persist `structural_provider_id` and `neural_status`, enforcing `authority_status: "derived_proposed"` and BLAKE3 integrity verification on restore (`ARTIFACT_INTEGRITY_FAILED` if tampered or promoted).

---

## 2. Reactive Correspondence Results (`sr-r1 -> sr-r2` Mid-Chapter-1 Edit)

Shortrun revision `sr-r2` inserts one new sentence (`"A courier drone hummed above the harbor while Len checked the encrypted relay.\n\n"`) ahead of `"Driving his highly customized red Plymouth Fury, Ryan"` in Chapter 1, leaving trailing chapters byte-shifted only. Both providers pass **`reactive == force_clean_rebuild` canonical logical parity** (`compare_canonical_generations` identical, exact match verified by `reactive.native_sr2_clean_parity` and `reactive.phoenix_r05_sr2_clean_parity_and_reuse`):

| Reactive Metric (`sr-r1 -> sr-r2`) | Native Reality (`native.reality.structural/v1`) | Phoenix R05 (`phoenix.r05.structural/v1`) |
| :--- | ---: | ---: |
| **Disposition** | `Reconstructed` | `Reconstructed` |
| **Clean Rebuild Parity** | Exact (`true`) | Exact (`true`) |
| **Partitions Total / Reused / Reconstructed** | `5` / `3` (`60%`) / `2` | `5` / `3` (`60%`) / `2` |
| **Regions `exact_preserved` / `edited_preserved` / `split` / `new_born`** | `402` / `1` / `1` / `1` | **`393`** / `1` / `0` / `0` |
| **Exact Candidates Rebound / Reconstructed** | `2,444` / `1,002` | `2,444` / `1,002` |
| **Nodes Rebound / Reconstructed / Preserved Logical** | `1,354` / `2,877` / `85` | `1,852` / `2,369` / `85` |
| **Edges Rebound / Reconstructed** | `2,109` / `3,734` | `2,346` / `3,471` |
| **Structural Witnesses Rebound / Reconstructed** | `158` / `73` | `158` / `73` |

*Observation:* Because R05 packs `100 B` overlap across un-bounded chunk boundaries, no chunk split was triggered at the Chapter 1 insertion site (`393` of `394` regions exact-preserved, `1` edited_preserved), whereas Native's sentence-count region boundary shifted one split point (`402` exact + `1` edited + `1` split_inherited + `1` new_born). In both cases downstream partition recognition reuse (`3/5` partitions) and `sr-r2` clean-rebuild parity hold identically.

---

## 3. Durable Publication & Fresh-Process Reactivation Correspondence

Verified in `reality_v_tour` across fresh gateway restarts (`--policy read-only` after closing writer session):

| Check / Artifact | `phoenix.r05.structural/v1` (`reality.graph/shortrun-r05`) | `dual.reality+r05.structural/v1` (`reality.graph/shortrun-dual`) |
| :--- | :--- | :--- |
| **Durable Schema** | `memory-ascent.reality.durable-generation/v1` | `memory-ascent.reality.durable-generation/v1` |
| **Chunked Publication (`256 KiB` BC1-03 limit)** | `51` chunks, `10,078,071 B` (`artifact_bytes`) | `54` chunks, `10,711,062 B` (`artifact_bytes`) |
| **Active Pointer** | `reality.graph/active-shortrun-r05@ptr-r05-1` | `None` (manifest-only target `sr-dual-g1`) |
| **Fresh Restart Reactivation (`allow_historical`)** | `ReactivatedFromDurable`, exact `canonical_logical_digest` (`9e79e87f...`), `4,305` nodes, `5,848` edges | `ReactivatedFromDurable`, exact `canonical_logical_digest` (`2f21afa4...`), `2,352` cross-layer obs across `["native.reality.structural/v1", "phoenix.r05.structural/v1"]` |
| **Stale Check under `require_current` after `sr-r2`** | Fails cleanly with `NOT_CURRENT` (`source_current=false`) | *(same `doc-shortrun` revision pin)* |
| **Source Binding & Custody** | `reality_resolve_source` returns `"Ryan"` at `[58, 62)` on UTF-8 `doc-utf8`; `secret-lore` denied (`ACCESS_DENIED`) | Preserved under host/identity policies |
