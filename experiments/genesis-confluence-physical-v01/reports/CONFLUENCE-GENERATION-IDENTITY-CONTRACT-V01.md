# CONFLUENCE-GENERATION-IDENTITY-CONTRACT-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-01 · The Contract`  
**Date:** `2026-12-06`

---

## 1. Three-Tier Identity Separation

Confluence Physical Edition enforces strict non-aliasing across three identity tiers:

| Tier | Name | Fields | Mutability & Scope | Authority Rule |
|---|---|---|---|---|
| **Tier 1** | **Logical Generation Identity** | `generation_id`, `configuration_id`, `configuration_sha256`, `multi_field`, sorted `Vec<SourceIdentity>` -> **`generation_sha256`** | Immutable logical binding; independent of `PhysicalProfileId`, `compact_exact_capacities`, or `GNRF v1/v2` encoding | Equal logical inputs across `P0_VELOCITY` / `P1_SLIPSTREAM` / `GNRF v1` / `GNRF v2` share one `generation_sha256`. |
| **Tier 2** | **Physical Representation Identity** | `profile_id`, `format_version` (`1` or `2`), `artifact_sha256`, `artifact_bytes`, host `representation: RevisionRef` | Immutable persisted payload revision in Memory Ascent `payload`/`revision` tables | Distinct formats or profiles produce distinct physical bytes and distinct `artifact_sha256`; never conflated with `generation_sha256`. |
| **Tier 3** | **Active Runtime Handle Identity** | In-process `activation_id`, pinned `generation: RevisionRef`, observed `GenerationState` (`CURRENT`, `STALE`, `UNAVAILABLE`, `INVALID`), `active_head_snapshot` | Ephemeral in-memory handle (`Arc<ActivatedGeneration>`) | Never persisted as authoritative catalog state; stale cached handle must never claim `CURRENT` after DB publication/retirement/source mutation. |

---

## 2. Hard Source & Coordinate Invariants

1. **No Ordinal Crossing Generations:** `doc_id` and internal dense ordinals (`0..N`) are valid only when paired with exact `generation_sha256` and `generation: RevisionRef`. Cross-generation resolution returns `UnknownDocument` / `GenerationMismatch` / `BindingMismatch`.
2. **Equal Content Does Not Merge Resource Identities:** Two distinct sources (`resource_id = "doc-a"`, `doc_id = 1` vs `resource_id = "doc-b"`, `doc_id = 2`) with byte-for-byte identical UTF-8 text (`content_blake3` equal) retain independent `SourceIdentity` records, independent Memory Ascent `resource` rows, independent `SourcePermissionGate` outcomes, and distinct search hits.
3. **One Revision Per Document Per Generation:** Duplicate `doc_id` entries in a generation are rejected at build and admission time.
4. **Canonical Coordinate Shape:** Every search hit resolves to:
   - `generation_id` + `generation_sha256` (and Memory Ascent `generation: RevisionRef`)
   - `SourceIdentity` (`namespace`, `resource_id`, `doc_id`, `revision_id`, `content_blake3`, `source_bytes`)
   - Half-open byte span `[0, source_bytes)` (with UTF-8 boundary check on slice resolve)
   - Exact IEEE-754 `score_bits: u64`

---

## 3. Validity & Read-Mode Contract

Evaluated atomically inside one deferred SQLite read snapshot:

- **`CURRENT`:** Active pointer references this `generation`, passport schema & SHA-256 verify, representation & population & source revisions exist, integrity digests match, and every declared `source_heads` and `population` head still matches SQLite `resource.current_revision_id`.
- **`STALE`:** Structurally valid stored generation whose tracked head(s) moved (a source resource advanced, population changed, active pointer moved to a successor generation, or generation was retired). Readable **only** under `ReadMode::AllowHistorical`; `ReadMode::RequireCurrent` fails closed with `GenerationNotCurrent`.
- **`UNAVAILABLE`:** Missing generation resource/revision, missing population/representation payload, or cleared active pointer. Never coerced to empty `Ok`.
- **`INVALID`:** Corrupt JSON/GNRF bytes, SHA-256 or BLAKE3 mismatch, unsupported version/configuration/profile, missing typed `depends_on` lineage relations, or mismatch between passport and representation metadata. Refused fail-closed regardless of `ReadMode`.
