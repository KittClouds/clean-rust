# ORRÆA · Engineering Block I · The Grand Foundation

**Worktree / Branch:** `C:/code land/orraea-grand-foundation-v01` (`codex/orraea-grand-foundation-v01`)  
**Frozen ORRÆA I Predecessor:** `70a79eba2af1be6a61fcb431b16e8eb31382087f` (`Freeze Reality VI optimized machine for lab handoff`)  
**Scope:** Engineering Block I (The Grand Foundation) + Addendum 01 (The Lifeboat)

---

## 1. Architectural Role

ORRÆA Engineering Block I establishes the canonical SQLite persistence substrate and typed logical memory engine (`orraea-foundation`, schema `user_version = 3`, `18` logical memory families) designed to support:

1. **Kammi Library V2** (scientific campaigns, experiments, runs, non-collapsed attempts, artifacts, receipts, pain signals, negative results, custody transitions)
2. **Scientist Notebook V2** (author-owned working notes, CAS revisions, sharing/unsharing/revocation, peer annotations, sealed custodian notes, checkpoints, obligations)
3. **Foxglove V2** (isolated worlds, narrative branches, chapter-bounded `reader_disclosed`, `holder_knowledge`, `holder_belief`, `world_truth`, `author_working`, `external_source`, dedicated-DB enforcement)
4. **Agent & Personal Memory** (sessions, raw source retention independent of extraction, preference history, tool invocations, maintained views, Chat Capsules / Lifeboats)
5. **Generic Domain-Qualified Memory** and **Admitted Functional Memory Descriptors**

Memory Ascent remains the independent scientific research program and frozen ORRÆA I computational substrate (`GENESIS`, `First Breath`, `Pharos`, `Reality`, `Zipper`, `The Joining` at `70a79eba`). `orraea-foundation` preserves those computational organs without duplicating them and binds derived representations (`Family::Computational`, `Family::Observation`, `source_binding`) back to canonical resource revisions.

---

## 2. Canonical Physical & Logical Layers

### Bedrock Persistence Substrate (`bedrock_schema.rs`, `store.rs`)
Inherited directly from `memory-ascent-bc1-01` / `bc1-03`:
- **WAL + `PRAGMA foreign_keys = ON` + `PRAGMA synchronous = FULL` + `busy_timeout = 2000 ms`**
- **`commit_log`**: atomic idempotency ledger storing `request_digest` (SHA-256 over base `ChangeSet` + typed extension metadata)
- **`payload`**: content-addressed SHA-256 immutable byte store (`payload_id`, `digest`, `byte_length`, `bytes`), checked on read and before deduplication
- **`resource` & `revision`**: distinct resource identity vs immutable content revision; compare-and-swap via `expected_current_revision_id`; arbitrary byte and UTF-8 range reads (`read_payload_range`, `read_text_range`)
- **`relation`**: immutable base resource-revision topology (`supersedes`, `depends_on`, `supports`, `contradicts`)
- **Immutability triggers**: `BEFORE UPDATE` and `BEFORE DELETE` abort triggers on every immutable table
- **Online backup & full integrity verification**: `create_backup` (SQLite Online Backup API) and `integrity_check` (`PRAGMA integrity_check`, `PRAGMA foreign_key_check`, SHA-256 re-verification of all payloads, resource-head check, `user_version` check)

### Additive v2/v3 Memory Schema (`extension_schema.sql`, `schema.rs`)
Upgrades schema cleanly from BC1 `v1 -> v3` and ORRÆA `v2 -> v3`:
- **`domain`** and **`principal`** and append-only **`membership_event`**
- **`typed_record`**: versioned family metadata envelope (`family` across all 18 families, `lifecycle`, `access_tier`, `owner_principal_id`, `branch_id`, `title`, `family_data_json`)
- **`memory_relation`**: typed cross-record / cross-domain relations with rationale (`checked` against active `cross_domain_grant_event`)
- **`temporal_coordinate`**: four independent axes (`event_valid`, `observation`, `recorded`, `disclosure`), explicit `Unknown` precision with `unknown_reason`, branch & calendar scoping
- **`source_binding`**: exact half-open byte/UTF-8 offsets into immutable source revisions
- **`cross_domain_grant_event`** & append-only **`external_reference`**: scoped ACL grants and revocable isolated-database pointers bound to custodian authorization receipts
- **`authority_history`**: append-only lifecycle transition log with actor and evidence reference
- **`legacy_identity`**: immutable non-destructive mapping from `kammi_v3`, `notebook`, `foxglove`, and `bc1` legacy keys
- **`capsule_index` & `capsule_session_binding`**: Addendum 01 Chat Capsule project index and session bindings

---

## 3. Native Crates & Interfaces

- Workspace root: `experiments/orraea-grand-foundation-v01/Cargo.toml`
- Library crate: `crates/orraea-foundation`
  - `Database` (`store.rs`): open/migrate, ACID transactions, backup, `integrity_check`, range reads
  - `DatabaseMemoryExt` (`memory/mod.rs`): `create_domain`, `change_membership`, `publish`, `read_record`, `read_current`, `list_records`, `read_source_span`, `narrative_as_of`, `foxglove_perspective`, `inspect_record`, `relations_from_record`, `relations_to_record`, `authority_history`, `legacy_target`, `external_references`
  - `DatabaseContinuityExt` (`memory/capsule.rs`): all 10 Lifeboat operations (`capsule_create`, `capsule_list`, `capsule_read`, `capsule_read_current`, `capsule_update`, `capsule_checkpoint`, `capsule_prune`, `capsule_resume`, `capsule_fork`, `capsule_merge`, `capsule_archive`)
- Executable Tour: `crates/orraea-foundation/src/bin/orraea_foundation_tour.rs`

---

## 4. Accompanying Contract Documents

- [`ORRAEA-LOGICAL-MEMORY-SCHEMA.md`](./ORRAEA-LOGICAL-MEMORY-SCHEMA.md)
- [`ORRAEA-GOVERNANCE-AND-ISOLATION.md`](./ORRAEA-GOVERNANCE-AND-ISOLATION.md)
- [`ORRAEA-TEMPORAL-CONTRACT.md`](./ORRAEA-TEMPORAL-CONTRACT.md)
- [`ORRAEA-LIBRARY-V2-INHERITANCE.md`](./ORRAEA-LIBRARY-V2-INHERITANCE.md)
- [`ORRAEA-NOTEBOOK-V2-INHERITANCE.md`](./ORRAEA-NOTEBOOK-V2-INHERITANCE.md)
- [`ORRAEA-FOXGLOVE-V2-INHERITANCE.md`](./ORRAEA-FOXGLOVE-V2-INHERITANCE.md)
- [`ORRAEA-AGENT-MEMORY-CONTRACT.md`](./ORRAEA-AGENT-MEMORY-CONTRACT.md)
- [`ORRAEA-FUNCTIONAL-MEMORY-FOUNDATION.md`](./ORRAEA-FUNCTIONAL-MEMORY-FOUNDATION.md)
- [`ORRAEA-LEGACY-MIGRATION-MAP.md`](./ORRAEA-LEGACY-MIGRATION-MAP.md)
- [`ORRAEA-CHAT-CAPSULE-CONTRACT.md`](./ORRAEA-CHAT-CAPSULE-CONTRACT.md)
- [`ORRAEA-CAPSULE-LIFECYCLE.md`](./ORRAEA-CAPSULE-LIFECYCLE.md)
- [`ORRAEA-CAPSULE-RESUME-GUIDE.md`](./ORRAEA-CAPSULE-RESUME-GUIDE.md)
- [`ORRAEA-ENGINEERING-BACKLOG.md`](./ORRAEA-ENGINEERING-BACKLOG.md)
- [`ORRAEA-FOUNDATION-RECEIPTS.json`](./ORRAEA-FOUNDATION-RECEIPTS.json) & [`ORRAEA-FOUNDATION-RECEIPTS.md`](./ORRAEA-FOUNDATION-RECEIPTS.md)
- [`ORRAEA-SOURCE-AND-DEPENDENCY-MANIFEST.json`](./ORRAEA-SOURCE-AND-DEPENDENCY-MANIFEST.json)
