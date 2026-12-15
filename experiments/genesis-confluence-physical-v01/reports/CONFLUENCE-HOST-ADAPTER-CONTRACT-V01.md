# CONFLUENCE-HOST-ADAPTER-CONTRACT-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-01 · The Contract`  
**Crate:** `memory-ascent-adapter` (Host-owned native Rust integration crate)  
**Date:** `2026-12-06`

---

## 1. Host Boundary Architecture

- **Same-Process Native Boundary:** Memory Ascent drives `genesis-core` directly in-process over typed Rust structs (`NativeIndex`, `NativeWorkspace`, `SourceRevisionInput`). The bounded `BC1-03` MCP gateway (128 KiB payload cap) is **not** placed in the bulk artifact path.
- **Authoritative Persistence (5 Tables Only):** Uses `memory-ascent-bc1`'s immutable 5-table SQLite schema (`commit_log`, `payload`, `resource`, `revision`, `relation`) with WAL mode, `PRAGMA synchronous = FULL`, `PRAGMA foreign_keys = ON`, `mmap_size = 0`, and zero schema extensions or sidecar authority catalogs.

---

## 2. Persisted Memory Ascent Resource Model

1. **Source Resources:** `source:<namespace>:<resource_id>` (UTF-8 source bytes, `text/plain; charset=utf-8`), carrying `doc_id` correspondence in the generation passport (`SourceMappingEntry`). Notice equal source bytes naturally deduplicate in `payload` while preserving separate `resource` and `revision` rows!
2. **Population Snapshot Resource:** `population:<corpus_id>` (`application/vnd.memory-ascent.population-snapshot.v1+json`), listing exact ordered member `RevisionRef`s.
3. **GENESIS Compiled Representation Resource:** `genesis.repr:<corpus_id>:<profile>` (`application/vnd.genesis.gnrf.v1` or `application/vnd.genesis.gnrf.v2`), storing the compiled GNRF byte artifact in `payload` + `revision` (**no duplicate full source text stored**).
4. **GENESIS Generation Passport Resource:** `genesis.gen:<corpus_id>` (`application/vnd.memory-ascent.genesis-generation-passport.v1+json`), binding:
   - `generation_id`, `configuration_id`, `generation_sha256` (hex), `multi_field`
   - `profile_id`, `format_version`, `representation: RevisionRef`, `representation_payload_sha256`
   - `population: RevisionRef`, `population_payload_sha256`, `source_heads: Vec<RevisionRef>`
   - `source_mappings`: sorted `Vec<GenesisSourceMapping>` (`doc_id`, `namespace`, `resource_id`, `source: RevisionRef`, `content_blake3`, `source_bytes`)
   - Typed `depends_on` edges from generation passport -> population, representation, and every source `RevisionRef`; typed `supersedes` edge to prior generation revision when replacing.
5. **Active Pointer Resource:** `genesis.active:<corpus_id>` (`application/vnd.memory-ascent.active-generation.v1+json`), holding `{ active_generation: Option<RevisionRef>, state: "ACTIVE" | "RETIRED", generation_id, profile_id }` so retirement records an explicit immutable revision without deleting any historical generation!

---

## 3. Preparation, CAS Publication & Lifecycle Operations

1. **Out-of-Transaction Construction (`prepare_generation`):**
   - Reads immutable population & source revisions from Memory Ascent SQLite DB.
   - Builds `NativeIndex` cleanly outside any write transaction; serializes compiled artifact bytes (GNRF v1 or v2) and computes physical `artifact_sha256`.
   - Constructs candidate `GenerationPassportV1`, `ChangeSet`, and exact CAS `read_set` (`ResourceHeadExpectation` for active pointer, generation resource, representation resource, population resource, and every source resource head).
2. **Atomic Linearized Publication (`publish_generation`):**
   - Calls `Database::apply_changeset(&changeset, &read_set)`.
   - Any concurrent source mutation, population update, or competing publication causes immediate CAS failure (`StaleReadSet` / `StaleRevision` / `IdempotencyConflict`) with zero partial publication or replacement of the incumbent active generation.
   - Interruption before SQLite `COMMIT` leaves zero orphan committed state; retry with the same idempotency key succeeds cleanly or returns the recorded receipt.
3. **Inspection & Activation (`activate_generation` / `activate_current`):**
   - Runs `inspect_generation_passport` in one deferred read snapshot -> classifies `CURRENT`, `STALE`, `UNAVAILABLE`, or `INVALID`.
   - Enforces `ReadMode::RequireCurrent` vs `ReadMode::AllowHistorical`.
   - Checks payload byte length **before** reading/allocating compiled bytes against caller `CompiledAdmissionLimits`.
   - Invokes `NativeIndex::open_compiled_bytes` or `NativeIndex::open_compiled_v2_bytes` and pins an ephemeral `ActivatedGeneration` carrying the exact `generation: RevisionRef`, `generation_sha256`, and `active_snapshot` metadata.
4. **Source Resolution & Permission Enforcement (`resolve_hit_slice`, `acquire`):**
   - `HostPermissionPolicy` implements `SourcePermissionGate` (per-resource allow/deny, mutable revocation flag for testing).
   - `DbSourceProvider` implements `SourceRevisionProvider` reading exact pinned `RevisionRef` payload bytes directly from SQLite `payload`/`revision` (NOT mutable current head unless matching!).
   - Confidentiality filter: `acquire_with_permissions` supports strict permission gating so revoked/denied documents neither emit protected source text nor leak unauthorized doc IDs/scores.
5. **Retirement & Rollback (`retire_active`, `rollback_to_generation`):**
   - `retire_active` updates the active pointer resource to `{ state: "RETIRED", active_generation: None }` while retaining all prior revisions untouched. Subsequent `RequireCurrent` activation returns explicit `UNAVAILABLE`/`STALE`, while `AllowHistorical` can explicitly inspect prior revisions.
   - `rollback_to_generation` republishes the active pointer via CAS back to an earlier verified generation only if explicitly authorized and its inputs remain intact (`CURRENT` or caller accepts `AllowHistorical`).
