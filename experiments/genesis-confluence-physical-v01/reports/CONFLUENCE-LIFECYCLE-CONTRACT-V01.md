# CONFLUENCE-LIFECYCLE-CONTRACT-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-05 · The Circulation`  
**Crate:** `memory-ascent-adapter`  
**Date:** `2026-12-06`

---

## 1. Authoritative Memory Ascent 5-Table Integration

- Stores all sources, populations, compiled GENESIS GNRF v1/v2 artifacts, Generation Passports, active pointers, typed lineage (`DependsOn`, `Supersedes`), and idempotency commits strictly inside Memory Ascent's 5-table schema (`commit_log`, `payload`, `resource`, `revision`, `relation`).
- `wal_mode = WAL`, `synchronous = FULL`, `foreign_keys = ON`, zero added tables, views, indexes, or parallel catalogs.

## 2. Verified 13 Lifecycle Controls (§14.6) & §15 Permissions

Executed via `cargo test -p memory-ascent-adapter --features test-fault-injection` (`4 passed; 0 failed` across `preview_vertical_slice` + `lifecycle_controls`):

1. **Out-of-transaction candidate build:** `prepare_generation` completes construction and GNRF serialization cleanly outside write TX; concurrent head updates fail CAS on `publish_generation`.
2. **Atomic publication & activation:** Single immediate TX publishes representation, passport, lineage edges, and active pointer together; `activate_generation(Current)` verifies `source_index_build_count == 0`.
3. **Interrupted publication before commit:** `ma-crash-helper` aborts inside `BEGIN IMMEDIATE` right before SQLite `COMMIT`; reopen passes `db.integrity_check().is_ok()`, zero orphan generation/representation/active state committed.
4. **Competing publication CAS refusal:** Two candidates (`gen2a`, `gen2b`) prepared concurrently against `gen1` heads; winner `gen2a` commits, loser `gen2b` fails with `StaleReadSet`/`StaleRevision` without mutating incumbent.
5. **Idempotent retry & conflicting reuse:** Exact retry returns `CommitReceipt { replayed: true }` with unchanged counts; same key with modified request fails with `IdempotencyConflict`.
6. **Source revision head update:** Advancing any member source resource classifies prior generation `STALE`.
7. **Membership change:** Publishing new population snapshot (`pop-r2`) makes prior `pop-r1` generation `STALE` even when overlapping sources are unchanged.
8. **Generation replacement:** Successor links typed `Supersedes` edge to prior generation; prior preserved in DB.
9. **Historical vs Current read modes:** `RequireCurrent` refuses `STALE` with `AdapterError::GenerationStale`; `AllowHistorical` explicitly activates and resolves against pinned revisions.
10. **Held historical reader across replacement & DB close/reopen:** `Arc<NativeIndex>` held across replacement answers historical queries unaffected while new readers serve successor generation.
11. **Corrupt / incomplete generation classification (`INVALID` / `UNAVAILABLE`):** Missing generation -> `Unavailable`; corrupt JSON passport or missing `depends_on` relation -> `Invalid` (refused even under `AllowHistorical`).
12. **Length-before-alloc admission:** `max_artifact_bytes = representation_bytes - 1` rejects with `AdapterError::AdmissionLimitExceeded` prior to GNRF decode.
13. **Retirement & explicit rollback:** `retire_active_generation` transitions pointer to `Retired` (`active_generation_ref == None`, prior inspection `Stale`) without deleting history; `rollback_active_generation` restores target when heads are current or refuses stale targets unless `allow_historical_target == true`.
14. **§15 Permission & Source Resolution:** Pre-exposure `acquire_authorized` excludes unauthorized `doc_id`s and `score_bits` cleanly while setting `completeness_affected_by_permission = true`; `resolve_slice` verifies exact UTF-8 boundaries (`InvalidUtf8Boundary`), bounds (`InvalidRange`), binding (`BindingMismatch`), denied permission (`PermissionDenied`), and mid-flight revocation (`PermissionRevoked`).
