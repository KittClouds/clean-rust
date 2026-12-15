pub mod schema;

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use foundry_content::{ContentLocation, ContentStore, StorageKind};
use foundry_contract::{
    ActorContext, ChangePage, ChangeRequest, ConsumerWatermark, ContentId, Digest, FileBindingSummary,
    FileId, FilePage, FileQuery, FoundryEvent, GenerationId, GitOid, PrincipalTier,
    ReceiptCompleteness, RepositoryId, RevisionHandle, RevisionId, RevisionRequest,
    ScopePermission, SourceCatalog, SourceError, SourceReceipt, SourceRevision, SpanRequest,
    WorkingState, WorktreeId, count_lines_in_span,
};
use hashbrown::HashMap;
use rusqlite::{Connection, OptionalExtension, Transaction, params};
use serde::{Deserialize, Serialize};

pub const DEFAULT_CHECKPOINT_INTERVAL: u64 = 64;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FileBindingWrite {
    pub relative_path: String,
    pub content: Option<ContentLocation>,
    pub working_state: WorkingState,
    pub renamed_from: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorktreeRegistration {
    pub root_id: String,
    pub root_path: String,
    pub root_volume_identity: String,
    pub estate: String,
    pub repository_id: RepositoryId,
    pub repository_kind: String,
    pub repository_anchor: String,
    pub repository_name: String,
    pub worktree_id: WorktreeId,
    pub worktree_path: String,
    pub worktree_volume_identity: String,
    pub is_linked_worktree: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CommitGenerationStats {
    pub generation: GenerationId,
    pub revision: RevisionId,
    pub is_checkpoint: bool,
    pub upserts: usize,
    pub deletes: usize,
    pub total_live_files: usize,
}

pub struct CatalogStore {
    conn: Mutex<Connection>,
    content: Arc<ContentStore>,
    db_path: PathBuf,
}

impl CatalogStore {
    pub fn open(root: impl AsRef<Path>, content: Arc<ContentStore>) -> Result<Self, SourceError> {
        let root = root.as_ref();
        let catalog_dir = root.join("catalog");
        fs::create_dir_all(&catalog_dir)?;
        fs::write(
            catalog_dir.join("schema-version"),
            format!("{}\n", schema::SCHEMA_VERSION),
        )?;
        let db_path = catalog_dir.join("catalog.sqlite");
        let conn = Connection::open(&db_path).map_err(|e| SourceError::Storage(e.to_string()))?;
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             PRAGMA synchronous = NORMAL;
             PRAGMA foreign_keys = ON;
             PRAGMA busy_timeout = 5000;",
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        conn.execute_batch(schema::CREATE_SCHEMA_SQL)
            .map_err(|e| SourceError::Storage(e.to_string()))?;

        // Recover any interrupted staging generation on startup and verify active pointer.
        {
            let tx = conn
                .unchecked_transaction()
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            let existing_version: Option<String> = tx
                .query_row(
                    "SELECT value FROM catalog_meta WHERE key = 'schema_version'",
                    [],
                    |r| r.get(0),
                )
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            if existing_version.is_none() {
                tx.execute(
                    "INSERT INTO catalog_meta(key, value) VALUES ('schema_version', ?1)",
                    params![schema::SCHEMA_VERSION.to_string()],
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
                tx.execute(
                    "INSERT INTO catalog_meta(key, value) VALUES ('active_generation', '0')",
                    [],
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            }
            // Mark leftover staging generations as aborted so readers never see partial generations.
            tx.execute(
                "UPDATE generations SET state = 'aborted' WHERE state = 'staging'",
                [],
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
            tx.commit().map_err(|e| SourceError::Storage(e.to_string()))?;
        }

        // Seed ContentStore index + truncate uncommitted trailing pack bytes.
        let mut known_locations = Vec::new();
        {
            let mut stmt = conn
                .prepare(
                    "SELECT blake3, sha256, byte_len, storage_kind, pack_id, offset, stored_len, compressed, relative_path FROM contents",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            let rows = stmt
                .query_map([], |r| {
                    let b3_vec: Vec<u8> = r.get(0)?;
                    let sha_vec: Vec<u8> = r.get(1)?;
                    let byte_len: i64 = r.get(2)?;
                    let kind_str: String = r.get(3)?;
                    let pack_id: u32 = r.get(4)?;
                    let offset: i64 = r.get(5)?;
                    let stored_len: i64 = r.get(6)?;
                    let compressed: i64 = r.get(7)?;
                    let rel: String = r.get(8)?;
                    Ok((
                        b3_vec,
                        sha_vec,
                        byte_len,
                        kind_str,
                        pack_id,
                        offset,
                        stored_len,
                        compressed,
                        rel,
                    ))
                })
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            for row in rows {
                let (b3v, shav, bl, ks, pid, off, sl, comp, rel) =
                    row.map_err(|e| SourceError::Storage(e.to_string()))?;
                let b3: [u8; 32] = b3v
                    .try_into()
                    .map_err(|_| SourceError::IntegrityFailure("corrupt blake3 len".into()))?;
                let sha: [u8; 32] = shav
                    .try_into()
                    .map_err(|_| SourceError::IntegrityFailure("corrupt sha256 len".into()))?;
                known_locations.push(ContentLocation {
                    content_id: ContentId {
                        blake3: Digest(b3),
                        sha256: Digest(sha),
                        byte_len: bl as u64,
                    },
                    kind: if ks == "block" {
                        StorageKind::Block
                    } else {
                        StorageKind::Pack
                    },
                    pack_id: pid,
                    offset: off as u64,
                    stored_len: sl as u64,
                    compressed: comp != 0,
                    relative_path: rel,
                });
            }
        }
        content.seed_known_locations(&known_locations)?;

        Ok(Self {
            conn: Mutex::new(conn),
            content,
            db_path,
        })
    }

    pub fn db_path(&self) -> &Path {
        &self.db_path
    }

    pub fn active_generation(&self) -> Result<GenerationId, SourceError> {
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        active_gen_conn(&conn)
    }

    pub fn set_access_scope(
        &self,
        principal_id: &str,
        tier: PrincipalTier,
        scope_id: &str,
        permission: ScopePermission,
    ) -> Result<(), SourceError> {
        let now = unix_ms();
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let tier_str = serde_json::to_value(tier)
            .map_err(|e| SourceError::Storage(e.to_string()))?
            .as_str()
            .unwrap_or("local_engineering_agent")
            .to_owned();
        let perm_str = serde_json::to_value(permission)
            .map_err(|e| SourceError::Storage(e.to_string()))?
            .as_str()
            .unwrap_or("denied")
            .to_owned();
        let revoked: Option<i64> = if permission == ScopePermission::Denied {
            Some(now as i64)
        } else {
            None
        };
        conn.execute(
            "INSERT INTO access_scopes(principal_id, scope_id, tier, permission, granted_unix_ms, revoked_unix_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(principal_id, scope_id) DO UPDATE SET
               tier = excluded.tier,
               permission = excluded.permission,
               revoked_unix_ms = excluded.revoked_unix_ms",
            params![principal_id, scope_id, tier_str, perm_str, now as i64, revoked],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;

        if permission == ScopePermission::Denied {
            let gen_id = active_gen_conn(&conn)?;
            let ev = FoundryEvent::AccessRevoked {
                generation: gen_id,
                principal_id: principal_id.to_owned(),
                scope_id: scope_id.to_owned(),
            };
            let payload = serde_json::to_string(&ev).map_err(|e| SourceError::Storage(e.to_string()))?;
            conn.execute(
                "INSERT INTO downstream_events(generation_id, worktree_id, event_kind, payload_json, created_unix_ms)
                 VALUES (?1, NULL, 'access_revoked', ?2, ?3)",
                params![gen_id.0 as i64, payload, now as i64],
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        }
        Ok(())
    }

    pub fn register_worktree(&self, reg: &WorktreeRegistration) -> Result<(), SourceError> {
        let now = unix_ms() as i64;
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let tx = conn
            .unchecked_transaction()
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        tx.execute(
            "INSERT INTO source_roots(root_id, root_path, volume_identity, estate, admitted, created_unix_ms)
             VALUES (?1, ?2, ?3, ?4, 1, ?5)
             ON CONFLICT(root_id) DO UPDATE SET
               root_path = excluded.root_path,
               volume_identity = excluded.volume_identity",
            params![reg.root_id, reg.root_path, reg.root_volume_identity, reg.estate, now],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        tx.execute(
            "INSERT INTO repositories(repository_id, kind, canonical_anchor, display_name, created_unix_ms)
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(repository_id) DO UPDATE SET
               display_name = excluded.display_name",
            params![
                reg.repository_id.0,
                reg.repository_kind,
                reg.repository_anchor,
                reg.repository_name,
                now
            ],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        tx.execute(
            "INSERT INTO worktrees(worktree_id, repository_id, root_id, worktree_path, volume_identity, is_linked_worktree, offline, last_seen_unix_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, 0, ?7)
             ON CONFLICT(worktree_id) DO UPDATE SET
               worktree_path = excluded.worktree_path,
               volume_identity = excluded.volume_identity,
               offline = 0,
               last_seen_unix_ms = excluded.last_seen_unix_ms",
            params![
                reg.worktree_id.0,
                reg.repository_id.0,
                reg.root_id,
                reg.worktree_path,
                reg.worktree_volume_identity,
                i64::from(reg.is_linked_worktree),
                now
            ],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        tx.commit().map_err(|e| SourceError::Storage(e.to_string()))?;
        Ok(())
    }

    pub fn live_content_for_paths(
        &self,
        worktree: &WorktreeId,
        paths: &[String],
    ) -> Result<HashMap<String, ContentId>, SourceError> {
        let mut out = HashMap::with_capacity(paths.len());
        if paths.is_empty() {
            return Ok(out);
        }
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let mut stmt = conn
            .prepare_cached(
                "SELECT content_blake3, sha256, byte_len FROM live_files WHERE worktree_id = ?1 AND relative_path = ?2",
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        for p in paths {
            if let Some(cid) = stmt
                .query_row(params![worktree.0, p], |r| {
                    let b3v: Vec<u8> = r.get(0)?;
                    let shav: Vec<u8> = r.get(1)?;
                    Ok(ContentId {
                        blake3: Digest(b3v.try_into().unwrap_or([0u8; 32])),
                        sha256: Digest(shav.try_into().unwrap_or([0u8; 32])),
                        byte_len: r.get::<_, i64>(2)? as u64,
                    })
                })
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?
            {
                out.insert(p.clone(), cid);
            }
        }
        Ok(out)
    }

    pub fn live_paths_map(&self, worktree: &WorktreeId) -> Result<HashMap<String, ContentId>, SourceError> {
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let mut out = HashMap::new();
        let mut stmt = conn
            .prepare_cached(
                "SELECT relative_path, content_blake3, sha256, byte_len FROM live_files WHERE worktree_id = ?1",
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let rows = stmt
            .query_map(params![worktree.0], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, Vec<u8>>(1)?,
                    r.get::<_, Vec<u8>>(2)?,
                    r.get::<_, i64>(3)? as u64,
                ))
            })
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        for r in rows {
            let (p, b3v, shav, bl) = r.map_err(|e| SourceError::Storage(e.to_string()))?;
            out.insert(
                p,
                ContentId {
                    blake3: Digest(b3v.try_into().unwrap_or([0u8; 32])),
                    sha256: Digest(shav.try_into().unwrap_or([0u8; 32])),
                    byte_len: bl,
                },
            );
        }
        Ok(out)
    }

    pub fn mark_worktree_offline(&self, worktree: &WorktreeId, offline: bool) -> Result<(), SourceError> {
        let now = unix_ms() as i64;
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        conn.execute(
            "UPDATE worktrees SET offline = ?1, last_seen_unix_ms = ?2 WHERE worktree_id = ?3",
            params![i64::from(offline), now, worktree.0],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        Ok(())
    }

    /// Commits a delta batch (or checkpoint) cleanly for one worktree after durable pack sync.
    /// When `fail_after_staging_for_test` is true, writes staging generation row and aborts before updating `active_generation`.
    #[allow(clippy::too_many_arguments)]
    pub fn publish_worktree_generation(
        &self,
        reg: &WorktreeRegistration,
        branch: Option<&str>,
        detached_head: bool,
        head_commit: Option<&GitOid>,
        index_digest: Option<Digest>,
        writes: &[FileBindingWrite],
        full_snapshot_mode: bool,
        mechanism: &str,
        files_scanned: usize,
        files_deduplicated: usize,
        files_excluded: usize,
        duration_micros: u64,
        fail_after_staging_for_test: bool,
    ) -> Result<CommitGenerationStats, SourceError> {
        // Ensure immutable content store is synced BEFORE SQLite references any objects.
        self.content.sync_packs()?;

        let now = unix_ms();
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let tx = conn
            .unchecked_transaction()
            .map_err(|e| SourceError::Storage(e.to_string()))?;

        // Ensure registration metadata present inside same tx
        tx.execute(
            "INSERT INTO source_roots(root_id, root_path, volume_identity, estate, admitted, created_unix_ms)
             VALUES (?1, ?2, ?3, ?4, 1, ?5)
             ON CONFLICT(root_id) DO UPDATE SET root_path = excluded.root_path, volume_identity = excluded.volume_identity",
            params![reg.root_id, reg.root_path, reg.root_volume_identity, reg.estate, now as i64],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        tx.execute(
            "INSERT INTO repositories(repository_id, kind, canonical_anchor, display_name, created_unix_ms)
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(repository_id) DO NOTHING",
            params![reg.repository_id.0, reg.repository_kind, reg.repository_anchor, reg.repository_name, now as i64],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        tx.execute(
            "INSERT INTO worktrees(worktree_id, repository_id, root_id, worktree_path, volume_identity, is_linked_worktree, offline, last_seen_unix_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, 0, ?7)
             ON CONFLICT(worktree_id) DO UPDATE SET offline = 0, worktree_path = excluded.worktree_path, volume_identity = excluded.volume_identity, last_seen_unix_ms = excluded.last_seen_unix_ms",
            params![reg.worktree_id.0, reg.repository_id.0, reg.root_id, reg.worktree_path, reg.worktree_volume_identity, i64::from(reg.is_linked_worktree), now as i64],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;

        let prev_gen = active_gen_tx(&tx)?;
        let max_allocated: i64 = tx
            .query_row("SELECT COALESCE(MAX(generation_id), 0) FROM generations", [], |r| {
                r.get(0)
            })
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let next_gen = GenerationId((max_allocated as u64).max(prev_gen.0) + 1);
        let is_checkpoint = full_snapshot_mode
            || prev_gen.0 == 0
            || next_gen.0.is_multiple_of(DEFAULT_CHECKPOINT_INTERVAL);

        tx.execute(
            "INSERT INTO generations(generation_id, state, parent_generation_id, is_checkpoint, created_unix_ms, published_unix_ms)
             VALUES (?1, 'staging', ?2, ?3, ?4, NULL)",
            params![
                next_gen.0 as i64,
                if prev_gen.0 == 0 { None::<i64> } else { Some(prev_gen.0 as i64) },
                i64::from(is_checkpoint),
                now as i64,
            ],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;

        if fail_after_staging_for_test {
            tx.commit().map_err(|e| SourceError::Storage(e.to_string()))?;
            return Err(SourceError::Storage(
                "injected failure during generation staging before active pointer commit".into(),
            ));
        }

        let prev_rev_row: Option<(String, Vec<u8>, i64)> = tx
            .query_row(
                "SELECT revision_id, working_tree_digest, live_count FROM revisions WHERE worktree_id = ?1 ORDER BY generation_id DESC LIMIT 1",
                params![reg.worktree_id.0],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let parent_rev = prev_rev_row.as_ref().map(|(id, _, _)| id.clone());
        let mut wt_digest_bytes: [u8; 32] = prev_rev_row
            .as_ref()
            .and_then(|(_, blob, _)| blob.as_slice().try_into().ok())
            .unwrap_or([0u8; 32]);
        let mut total_live: usize = prev_rev_row.as_ref().map_or(0usize, |(_, _, c)| (*c).max(0) as usize);

        // Upsert new contents into `contents` table.
        {
            let mut c_stmt = tx
                .prepare_cached(
                    "INSERT OR IGNORE INTO contents(blake3, sha256, byte_len, storage_kind, pack_id, offset, stored_len, compressed, relative_path, created_unix_ms)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            for w in writes {
                if let Some(loc) = &w.content {
                    c_stmt
                        .execute(params![
                            loc.content_id.blake3.0.as_slice(),
                            loc.content_id.sha256.0.as_slice(),
                            loc.content_id.byte_len as i64,
                            if loc.kind == StorageKind::Block { "block" } else { "pack" },
                            loc.pack_id,
                            loc.offset as i64,
                            loc.stored_len as i64,
                            i64::from(loc.compressed),
                            loc.relative_path,
                            now as i64,
                        ])
                        .map_err(|e| SourceError::Storage(e.to_string()))?;
                }
            }
        }

        let mut upserts = 0usize;
        let mut deletes = 0usize;
        let mut pending_events: Vec<FoundryEvent> = Vec::new();
        let mut path_to_id: HashMap<String, i64> = HashMap::new();

        if full_snapshot_mode {
            let mut live_prev = load_live_files_tx(&tx, &reg.worktree_id)?;
            let bulk_seed = live_prev.is_empty();
            for w in writes {
                let path_id = get_or_create_path_id(&tx, &reg.worktree_id, &w.relative_path, &mut path_to_id)?;
                match (&w.content, w.working_state) {
                    (None, WorkingState::Deleted) => {
                        if let Some(prev) = live_prev.remove(&w.relative_path) {
                            deletes += 1;
                            let mut del_rf = tx
                                .prepare_cached(
                                    "INSERT INTO revision_files(generation_id, worktree_id, path_id, file_id, content_blake3, working_state, op)
                                     VALUES (?1, ?2, ?3, ?4, NULL, 'deleted', 'delete')",
                                )
                                .map_err(|e| SourceError::Storage(e.to_string()))?;
                            del_rf
                                .execute(params![next_gen.0 as i64, reg.worktree_id.0, path_id, prev.file_id.0 as i64])
                                .map_err(|e| SourceError::Storage(e.to_string()))?;
                            pending_events.push(FoundryEvent::SourceDeleted {
                                generation: next_gen,
                                worktree: reg.worktree_id.clone(),
                                file_id: prev.file_id,
                                path: w.relative_path.clone(),
                            });
                        }
                    }
                    (Some(loc), state) => {
                        let prev = live_prev.get(&w.relative_path).cloned();
                        let unchanged = prev.as_ref().is_some_and(|p| {
                            p.content_id.blake3 == loc.content_id.blake3 && p.working_state == state
                        });
                        if !unchanged || full_snapshot_mode {
                            let file_id = if let Some(old_path) = &w.renamed_from {
                                if let Some(old_entry) = live_prev.remove(old_path) {
                                    let old_path_id = get_or_create_path_id(&tx, &reg.worktree_id, old_path, &mut path_to_id)?;
                                    let mut del_rf = tx
                                        .prepare_cached(
                                            "INSERT OR REPLACE INTO revision_files(generation_id, worktree_id, path_id, file_id, content_blake3, working_state, op)
                                             VALUES (?1, ?2, ?3, ?4, NULL, 'deleted', 'delete')",
                                        )
                                        .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    del_rf
                                        .execute(params![next_gen.0 as i64, reg.worktree_id.0, old_path_id, old_entry.file_id.0 as i64])
                                        .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    deletes += 1;
                                    tx.execute(
                                        "INSERT INTO file_lineage(generation_id, worktree_id, file_id, kind, from_path, to_path, content_blake3)
                                         VALUES (?1, ?2, ?3, 'rename', ?4, ?5, ?6)",
                                        params![
                                            next_gen.0 as i64,
                                            reg.worktree_id.0,
                                            old_entry.file_id.0 as i64,
                                            old_path,
                                            w.relative_path,
                                            loc.content_id.blake3.0.as_slice()
                                        ],
                                    )
                                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    tx.execute(
                                        "UPDATE files SET current_path = ?1 WHERE file_id = ?2",
                                        params![w.relative_path, old_entry.file_id.0 as i64],
                                    )
                                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    pending_events.push(FoundryEvent::SourceMoved {
                                        generation: next_gen,
                                        worktree: reg.worktree_id.clone(),
                                        file_id: old_entry.file_id,
                                        from_path: old_path.clone(),
                                        to_path: w.relative_path.clone(),
                                        content_id: loc.content_id,
                                    });
                                    old_entry.file_id
                                } else {
                                    alloc_file_id(&tx, &reg.worktree_id, next_gen, &w.relative_path)?
                                }
                            } else if let Some(p) = &prev {
                                p.file_id
                            } else {
                                alloc_file_id(&tx, &reg.worktree_id, next_gen, &w.relative_path)?
                            };

                            if !unchanged {
                                upserts += 1;
                                if !bulk_seed {
                                    let mut rf_stmt = tx
                                        .prepare_cached(
                                            "INSERT OR REPLACE INTO revision_files(generation_id, worktree_id, path_id, file_id, content_blake3, working_state, op)
                                             VALUES (?1, ?2, ?3, ?4, ?5, ?6, 'upsert')",
                                        )
                                        .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    rf_stmt
                                        .execute(params![
                                            next_gen.0 as i64,
                                            reg.worktree_id.0,
                                            path_id,
                                            file_id.0 as i64,
                                            loc.content_id.blake3.0.as_slice(),
                                            state.as_str(),
                                        ])
                                        .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    match &prev {
                                        None if w.renamed_from.is_none() => {
                                            pending_events.push(FoundryEvent::SourceAdded {
                                                generation: next_gen,
                                                worktree: reg.worktree_id.clone(),
                                                file_id,
                                                path: w.relative_path.clone(),
                                                content_id: loc.content_id,
                                            });
                                        }
                                        Some(old) => {
                                            pending_events.push(FoundryEvent::ContentChanged {
                                                generation: next_gen,
                                                worktree: reg.worktree_id.clone(),
                                                file_id,
                                                path: w.relative_path.clone(),
                                                previous_content: Some(old.content_id.blake3),
                                                new_content: loc.content_id,
                                            });
                                        }
                                        _ => {}
                                    }
                                }
                            }

                            live_prev.insert(
                                w.relative_path.clone(),
                                LiveFileEntry {
                                    path_id,
                                    file_id,
                                    content_id: loc.content_id,
                                    working_state: state,
                                },
                            );
                        }
                    }
                    _ => {}
                }
            }

            tx.execute(
                "DELETE FROM live_files WHERE worktree_id = ?1",
                params![reg.worktree_id.0],
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
            let mut lf_stmt = tx
                .prepare_cached(
                    "INSERT INTO live_files(worktree_id, path_id, file_id, relative_path, content_blake3, sha256, byte_len, working_state)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            wt_digest_bytes = [0u8; 32];
            for (p, e) in &live_prev {
                let d = entry_digest(p, &e.content_id.blake3, e.working_state);
                xor_digest(&mut wt_digest_bytes, &d);
                lf_stmt
                    .execute(params![
                        reg.worktree_id.0,
                        e.path_id,
                        e.file_id.0 as i64,
                        p,
                        e.content_id.blake3.0.as_slice(),
                        e.content_id.sha256.0.as_slice(),
                        e.content_id.byte_len as i64,
                        e.working_state.as_str(),
                    ])
                    .map_err(|e| SourceError::Storage(e.to_string()))?;
            }
            total_live = live_prev.len();
        } else {
            // Incremental delta path: touches strictly O(writes.len()) rows via live_files!
            let mut touched: HashMap<String, Option<LiveFileEntry>> = HashMap::with_capacity(writes.len() * 2);
            {
                let mut lf_sel = tx
                    .prepare_cached(
                        "SELECT path_id, file_id, content_blake3, sha256, byte_len, working_state
                         FROM live_files WHERE worktree_id = ?1 AND relative_path = ?2",
                    )
                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                for w in writes {
                    if !touched.contains_key(&w.relative_path) {
                        let found = query_live_file_entry(&mut lf_sel, &reg.worktree_id.0, &w.relative_path)?;
                        touched.insert(w.relative_path.clone(), found);
                    }
                    if let Some(old_path) = &w.renamed_from
                        && !touched.contains_key(old_path)
                    {
                        let found = query_live_file_entry(&mut lf_sel, &reg.worktree_id.0, old_path)?;
                        touched.insert(old_path.clone(), found);
                    }
                }
            }

            let mut rf_upsert = tx
                .prepare_cached(
                    "INSERT OR REPLACE INTO revision_files(generation_id, worktree_id, path_id, file_id, content_blake3, working_state, op)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, 'upsert')",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            let mut rf_del = tx
                .prepare_cached(
                    "INSERT OR REPLACE INTO revision_files(generation_id, worktree_id, path_id, file_id, content_blake3, working_state, op)
                     VALUES (?1, ?2, ?3, ?4, NULL, 'deleted', 'delete')",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            let mut lf_ins = tx
                .prepare_cached(
                    "INSERT OR REPLACE INTO live_files(worktree_id, path_id, file_id, relative_path, content_blake3, sha256, byte_len, working_state)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            let mut lf_del = tx
                .prepare_cached("DELETE FROM live_files WHERE worktree_id = ?1 AND path_id = ?2")
                .map_err(|e| SourceError::Storage(e.to_string()))?;

            for w in writes {
                let path_id = get_or_create_path_id(&tx, &reg.worktree_id, &w.relative_path, &mut path_to_id)?;
                match (&w.content, w.working_state) {
                    (None, WorkingState::Deleted) => {
                        if let Some(prev) = touched.get_mut(&w.relative_path).and_then(|o| o.take()) {
                            deletes += 1;
                            total_live = total_live.saturating_sub(1);
                            let d = entry_digest(&w.relative_path, &prev.content_id.blake3, prev.working_state);
                            xor_digest(&mut wt_digest_bytes, &d);
                            rf_del
                                .execute(params![next_gen.0 as i64, reg.worktree_id.0, path_id, prev.file_id.0 as i64])
                                .map_err(|e| SourceError::Storage(e.to_string()))?;
                            lf_del
                                .execute(params![reg.worktree_id.0, prev.path_id])
                                .map_err(|e| SourceError::Storage(e.to_string()))?;
                            pending_events.push(FoundryEvent::SourceDeleted {
                                generation: next_gen,
                                worktree: reg.worktree_id.clone(),
                                file_id: prev.file_id,
                                path: w.relative_path.clone(),
                            });
                        }
                    }
                    (Some(loc), state) => {
                        let prev = touched.get(&w.relative_path).and_then(|o| o.clone());
                        let unchanged = prev.as_ref().is_some_and(|p| {
                            p.content_id.blake3 == loc.content_id.blake3 && p.working_state == state
                        });
                        if !unchanged {
                            let file_id = if let Some(old_path) = &w.renamed_from {
                                if let Some(old_entry) = touched.get_mut(old_path).and_then(|o| o.take()) {
                                    let old_path_id = get_or_create_path_id(&tx, &reg.worktree_id, old_path, &mut path_to_id)?;
                                    rf_del
                                        .execute(params![next_gen.0 as i64, reg.worktree_id.0, old_path_id, old_entry.file_id.0 as i64])
                                        .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    lf_del
                                        .execute(params![reg.worktree_id.0, old_entry.path_id])
                                        .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    let old_d = entry_digest(old_path, &old_entry.content_id.blake3, old_entry.working_state);
                                    xor_digest(&mut wt_digest_bytes, &old_d);
                                    total_live = total_live.saturating_sub(1);
                                    deletes += 1;
                                    tx.execute(
                                        "INSERT INTO file_lineage(generation_id, worktree_id, file_id, kind, from_path, to_path, content_blake3)
                                         VALUES (?1, ?2, ?3, 'rename', ?4, ?5, ?6)",
                                        params![
                                            next_gen.0 as i64,
                                            reg.worktree_id.0,
                                            old_entry.file_id.0 as i64,
                                            old_path,
                                            w.relative_path,
                                            loc.content_id.blake3.0.as_slice()
                                        ],
                                    )
                                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    tx.execute(
                                        "UPDATE files SET current_path = ?1 WHERE file_id = ?2",
                                        params![w.relative_path, old_entry.file_id.0 as i64],
                                    )
                                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                                    pending_events.push(FoundryEvent::SourceMoved {
                                        generation: next_gen,
                                        worktree: reg.worktree_id.clone(),
                                        file_id: old_entry.file_id,
                                        from_path: old_path.clone(),
                                        to_path: w.relative_path.clone(),
                                        content_id: loc.content_id,
                                    });
                                    old_entry.file_id
                                } else {
                                    alloc_file_id(&tx, &reg.worktree_id, next_gen, &w.relative_path)?
                                }
                            } else if let Some(p) = &prev {
                                p.file_id
                            } else {
                                alloc_file_id(&tx, &reg.worktree_id, next_gen, &w.relative_path)?
                            };

                            if let Some(old) = &prev {
                                let old_d = entry_digest(&w.relative_path, &old.content_id.blake3, old.working_state);
                                xor_digest(&mut wt_digest_bytes, &old_d);
                            } else {
                                total_live += 1;
                            }
                            let new_d = entry_digest(&w.relative_path, &loc.content_id.blake3, state);
                            xor_digest(&mut wt_digest_bytes, &new_d);

                            upserts += 1;
                            rf_upsert
                                .execute(params![
                                    next_gen.0 as i64,
                                    reg.worktree_id.0,
                                    path_id,
                                    file_id.0 as i64,
                                    loc.content_id.blake3.0.as_slice(),
                                    state.as_str(),
                                ])
                                .map_err(|e| SourceError::Storage(e.to_string()))?;
                            lf_ins
                                .execute(params![
                                    reg.worktree_id.0,
                                    path_id,
                                    file_id.0 as i64,
                                    w.relative_path,
                                    loc.content_id.blake3.0.as_slice(),
                                    loc.content_id.sha256.0.as_slice(),
                                    loc.content_id.byte_len as i64,
                                    state.as_str(),
                                ])
                                .map_err(|e| SourceError::Storage(e.to_string()))?;

                            match &prev {
                                None if w.renamed_from.is_none() => {
                                    pending_events.push(FoundryEvent::SourceAdded {
                                        generation: next_gen,
                                        worktree: reg.worktree_id.clone(),
                                        file_id,
                                        path: w.relative_path.clone(),
                                        content_id: loc.content_id,
                                    });
                                }
                                Some(old) => {
                                    pending_events.push(FoundryEvent::ContentChanged {
                                        generation: next_gen,
                                        worktree: reg.worktree_id.clone(),
                                        file_id,
                                        path: w.relative_path.clone(),
                                        previous_content: Some(old.content_id.blake3),
                                        new_content: loc.content_id,
                                    });
                                }
                                _ => {}
                            }

                            touched.insert(
                                w.relative_path.clone(),
                                Some(LiveFileEntry {
                                    path_id,
                                    file_id,
                                    content_id: loc.content_id,
                                    working_state: state,
                                }),
                            );
                        }
                    }
                    _ => {}
                }
            }
        }

        // Write checkpoint slice inside SQLite C directly from live_files so point lookups stay O(log N).
        if is_checkpoint {
            tx.execute(
                "INSERT INTO checkpoint_files(checkpoint_gen, worktree_id, path_id, file_id, content_blake3, working_state)
                 SELECT ?1, worktree_id, path_id, file_id, content_blake3, working_state
                 FROM live_files WHERE worktree_id = ?2",
                params![next_gen.0 as i64, reg.worktree_id.0],
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        }

        let working_tree_digest = Digest(wt_digest_bytes);

        let revision_id = foundry_contract::derive_revision_id(
            &reg.worktree_id,
            head_commit,
            index_digest,
            working_tree_digest,
            next_gen,
        );
        let changed_bindings = upserts + deletes;

        tx.execute(
            "INSERT INTO revisions(revision_id, repository_id, worktree_id, generation_id, branch, detached_head, head_commit, index_digest, working_tree_digest, parent_revision_id, observed_unix_ms, offline, changed_bindings, live_count)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, 0, ?12, ?13)",
            params![
                revision_id.0,
                reg.repository_id.0,
                reg.worktree_id.0,
                next_gen.0 as i64,
                branch,
                i64::from(detached_head),
                head_commit.map(|o| o.0.as_str()),
                index_digest.map(|d| d.0.to_vec()),
                working_tree_digest.0.as_slice(),
                parent_rev,
                now as i64,
                changed_bindings as i64,
                total_live as i64,
            ],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;

        if let Some(oid) = head_commit {
            let ref_name = branch.map_or_else(|| "HEAD".to_owned(), |b| format!("refs/heads/{b}"));
            let ref_id = format!("{}@g{}:{}", reg.worktree_id.0, next_gen.0, ref_name);
            tx.execute(
                "INSERT INTO git_refs(ref_id, worktree_id, generation_id, ref_name, target_oid, is_head, detached)
                 VALUES (?1, ?2, ?3, ?4, ?5, 1, ?6)",
                params![
                    ref_id,
                    reg.worktree_id.0,
                    next_gen.0 as i64,
                    ref_name,
                    oid.0,
                    i64::from(detached_head),
                ],
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        }

        pending_events.push(FoundryEvent::RevisionPublished {
            generation: next_gen,
            repository: reg.repository_id.clone(),
            worktree: reg.worktree_id.clone(),
            revision: revision_id.clone(),
            changed_bindings,
        });

        {
            let mut ev_stmt = tx
                .prepare_cached(
                    "INSERT INTO downstream_events(generation_id, worktree_id, event_kind, payload_json, created_unix_ms)
                     VALUES (?1, ?2, ?3, ?4, ?5)",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            for ev in &pending_events {
                let json = serde_json::to_string(ev).map_err(|e| SourceError::Storage(e.to_string()))?;
                let kind = serde_json::to_value(ev)
                    .map_err(|e| SourceError::Storage(e.to_string()))?
                    .get("kind")
                    .and_then(|v| v.as_str())
                    .unwrap_or("event")
                    .to_owned();
                ev_stmt
                    .execute(params![
                        next_gen.0 as i64,
                        reg.worktree_id.0,
                        kind,
                        json,
                        now as i64,
                    ])
                    .map_err(|e| SourceError::Storage(e.to_string()))?;
            }
        }

        let receipt_id = format!("rcpt-g{}-{}", next_gen.0, reg.worktree_id.0);
        tx.execute(
            "INSERT INTO acquisition_receipts(receipt_id, generation_id, worktree_id, mechanism, completeness, files_scanned, files_changed, files_deduplicated, files_excluded, duration_micros, detail_json, created_unix_ms)
             VALUES (?1, ?2, ?3, ?4, 'exact', ?5, ?6, ?7, ?8, ?9, '{}', ?10)",
            params![
                receipt_id,
                next_gen.0 as i64,
                reg.worktree_id.0,
                mechanism,
                files_scanned as i64,
                changed_bindings as i64,
                files_deduplicated as i64,
                files_excluded as i64,
                duration_micros as i64,
                now as i64,
            ],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;

        // Promote generation atomically!
        tx.execute(
            "UPDATE generations SET state = 'published', published_unix_ms = ?1 WHERE generation_id = ?2",
            params![now as i64, next_gen.0 as i64],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        tx.execute(
            "INSERT OR REPLACE INTO catalog_meta(key, value) VALUES ('active_generation', ?1)",
            params![next_gen.0.to_string()],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;

        tx.commit().map_err(|e| SourceError::Storage(e.to_string()))?;

        Ok(CommitGenerationStats {
            generation: next_gen,
            revision: revision_id,
            is_checkpoint,
            upserts,
            deletes,
            total_live_files: total_live,
        })
    }

    pub fn update_consumer_watermark(
        &self,
        consumer_id: &str,
        generation: GenerationId,
        last_event_seq: u64,
    ) -> Result<(), SourceError> {
        let now = unix_ms() as i64;
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        conn.execute(
            "INSERT INTO consumer_watermarks(consumer_id, last_generation, last_event_seq, updated_unix_ms)
             VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT(consumer_id) DO UPDATE SET
               last_generation = excluded.last_generation,
               last_event_seq = excluded.last_event_seq,
               updated_unix_ms = excluded.updated_unix_ms",
            params![consumer_id, generation.0 as i64, last_event_seq as i64, now],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        Ok(())
    }

    pub fn get_consumer_watermark(&self, consumer_id: &str) -> Result<Option<ConsumerWatermark>, SourceError> {
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        conn.query_row(
            "SELECT last_generation, last_event_seq, updated_unix_ms FROM consumer_watermarks WHERE consumer_id = ?1",
            params![consumer_id],
            |r| {
                Ok(ConsumerWatermark {
                    consumer_id: consumer_id.to_owned(),
                    last_generation: GenerationId(r.get::<_, i64>(0)? as u64),
                    last_event_seq: r.get::<_, i64>(1)? as u64,
                    updated_at_unix_ms: r.get::<_, i64>(2)? as u64,
                })
            },
        )
        .optional()
        .map_err(|e| SourceError::Storage(e.to_string()))
    }

    pub fn get_revisions(&self, worktree: &WorktreeId) -> Result<Vec<SourceRevision>, SourceError> {
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let mut stmt = conn
            .prepare(
                "SELECT revision_id, repository_id, worktree_id, generation_id, branch, detached_head, head_commit, index_digest, working_tree_digest, parent_revision_id, observed_unix_ms
                 FROM revisions WHERE worktree_id = ?1 ORDER BY generation_id ASC",
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let rows = stmt
            .query_map(params![worktree.0], |r| {
                let idx_blob: Option<Vec<u8>> = r.get(7)?;
                let wt_blob: Vec<u8> = r.get(8)?;
                Ok(SourceRevision {
                    revision_id: RevisionId(r.get(0)?),
                    repository: RepositoryId(r.get(1)?),
                    worktree: WorktreeId(r.get(2)?),
                    generation: GenerationId(r.get::<_, i64>(3)? as u64),
                    branch: r.get(4)?,
                    detached_head: r.get::<_, i64>(5)? != 0,
                    head_commit: r.get::<_, Option<String>>(6)?.map(GitOid),
                    index_digest: idx_blob.and_then(|v| v.try_into().ok()).map(Digest),
                    working_tree_digest: Digest(wt_blob.try_into().unwrap_or([0u8; 32])),
                    parent: r.get::<_, Option<String>>(9)?.map(RevisionId),
                    observed_at: r.get::<_, i64>(10)? as u64,
                })
            })
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(|e| SourceError::Storage(e.to_string()))?);
        }
        Ok(out)
    }

    pub fn generation_state(&self, generation: GenerationId) -> Result<Option<String>, SourceError> {
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        conn.query_row(
            "SELECT state FROM generations WHERE generation_id = ?1",
            params![generation.0 as i64],
            |r| r.get(0),
        )
        .optional()
        .map_err(|e| SourceError::Storage(e.to_string()))
    }
}

impl SourceCatalog for CatalogStore {
    fn resolve_revision(&self, request: RevisionRequest) -> Result<RevisionHandle, SourceError> {
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let active_gen = active_gen_conn(&conn)?;
        let target_gen = request.generation.unwrap_or(active_gen);
        authorize_worktree(&conn, &request.actor, &request.worktree, target_gen != active_gen, false)?;

        let row = if let Some(commit) = &request.git_commit {
            conn.query_row(
                "SELECT r.repository_id, r.revision_id, r.generation_id, r.branch, r.head_commit, w.offline
                 FROM revisions r
                 JOIN worktrees w ON w.worktree_id = r.worktree_id
                 WHERE r.worktree_id = ?1 AND r.head_commit = ?2 AND r.generation_id <= ?3
                 ORDER BY r.generation_id DESC LIMIT 1",
                params![request.worktree.0, commit.0, active_gen.0 as i64],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, i64>(2)? as u64,
                        r.get::<_, Option<String>>(3)?,
                        r.get::<_, Option<String>>(4)?,
                        r.get::<_, i64>(5)? != 0,
                    ))
                },
            )
            .optional()
            .map_err(|e| SourceError::Storage(e.to_string()))?
        } else {
            conn.query_row(
                "SELECT r.repository_id, r.revision_id, r.generation_id, r.branch, r.head_commit, w.offline
                 FROM revisions r
                 JOIN worktrees w ON w.worktree_id = r.worktree_id
                 WHERE r.worktree_id = ?1 AND r.generation_id <= ?2
                 ORDER BY r.generation_id DESC LIMIT 1",
                params![request.worktree.0, target_gen.0 as i64],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, i64>(2)? as u64,
                        r.get::<_, Option<String>>(3)?,
                        r.get::<_, Option<String>>(4)?,
                        r.get::<_, i64>(5)? != 0,
                    ))
                },
            )
            .optional()
            .map_err(|e| SourceError::Storage(e.to_string()))?
        };

        let Some((repo_id, rev_id, gen_num, branch, head_commit, offline)) = row else {
            return Err(SourceError::NotFound(format!(
                "no revision found for worktree {} at {:?}",
                request.worktree.0, request.generation
            )));
        };

        Ok(RevisionHandle {
            repository: RepositoryId(repo_id),
            worktree: request.worktree,
            revision: RevisionId(rev_id),
            generation: GenerationId(gen_num),
            branch,
            head_commit: head_commit.map(GitOid),
            offline,
            completeness: if offline {
                ReceiptCompleteness::UnavailableOffline
            } else {
                ReceiptCompleteness::Exact
            },
        })
    }

    fn list_files(&self, request: FileQuery) -> Result<FilePage, SourceError> {
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let active_gen = active_gen_conn(&conn)?;
        let target_gen = request.generation.unwrap_or(active_gen);
        authorize_worktree(&conn, &request.actor, &request.worktree, target_gen != active_gen, true)?;

        let rev_id: String = conn
            .query_row(
                "SELECT revision_id FROM revisions WHERE worktree_id = ?1 AND generation_id <= ?2 ORDER BY generation_id DESC LIMIT 1",
                params![request.worktree.0, target_gen.0 as i64],
                |r| r.get(0),
            )
            .optional()
            .map_err(|e| SourceError::Storage(e.to_string()))?
            .ok_or_else(|| SourceError::NotFound(format!("worktree {} not found at gen {}", request.worktree.0, target_gen.0)))?;

        let limit = request.limit.max(1);
        if target_gen == active_gen {
            let fetch_limit = (limit + 1) as i64;
            let mut files: Vec<FileBindingSummary> = Vec::with_capacity(limit + 1);
            if let Some(pref) = &request.path_prefix {
                let mut stmt = conn
                    .prepare_cached(
                        "SELECT file_id, relative_path, content_blake3, sha256, byte_len, working_state
                         FROM live_files
                         WHERE worktree_id = ?1 AND substr(relative_path, 1, ?2) = ?3
                         ORDER BY relative_path ASC LIMIT ?4 OFFSET ?5",
                    )
                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                let rows = stmt
                    .query_map(
                        params![
                            request.worktree.0,
                            pref.chars().count() as i64,
                            pref.as_str(),
                            fetch_limit,
                            request.offset as i64
                        ],
                        map_live_file_summary,
                    )
                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                for r in rows {
                    files.push(r.map_err(|e| SourceError::Storage(e.to_string()))?);
                }
            } else {
                let mut stmt = conn
                    .prepare_cached(
                        "SELECT file_id, relative_path, content_blake3, sha256, byte_len, working_state
                         FROM live_files
                         WHERE worktree_id = ?1
                         ORDER BY relative_path ASC LIMIT ?2 OFFSET ?3",
                    )
                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                let rows = stmt
                    .query_map(
                        params![request.worktree.0, fetch_limit, request.offset as i64],
                        map_live_file_summary,
                    )
                    .map_err(|e| SourceError::Storage(e.to_string()))?;
                for r in rows {
                    files.push(r.map_err(|e| SourceError::Storage(e.to_string()))?);
                }
            }
            let next_offset = if files.len() > limit {
                files.truncate(limit);
                Some(request.offset + limit)
            } else {
                None
            };
            return Ok(FilePage {
                generation: target_gen,
                revision: RevisionId(rev_id),
                files,
                next_offset,
            });
        }

        let tx = conn
            .unchecked_transaction()
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let state_map = reconstruct_worktree_state_tx(&tx, &request.worktree, target_gen)?;
        tx.commit().map_err(|e| SourceError::Storage(e.to_string()))?;

        let mut items: Vec<(String, LiveFileEntry)> = state_map
            .into_iter()
            .filter(|(p, _)| {
                request
                    .path_prefix
                    .as_ref()
                    .is_none_or(|pref| p.starts_with(pref.as_str()))
            })
            .collect();
        items.sort_unstable_by(|a, b| a.0.cmp(&b.0));

        let total = items.len();
        let offset = request.offset.min(total);
        let end = (offset + limit).min(total);
        let files = items[offset..end]
            .iter()
            .map(|(path, e)| FileBindingSummary {
                file_id: e.file_id,
                path: path.clone(),
                content_id: e.content_id,
                working_state: e.working_state,
            })
            .collect();
        let next_offset = if end < total { Some(end) } else { None };
        Ok(FilePage {
            generation: target_gen,
            revision: RevisionId(rev_id),
            files,
            next_offset,
        })
    }

    fn read_span(&self, request: SpanRequest) -> Result<SourceReceipt, SourceError> {
        let (repo_id, rev_id, target_gen, state, loc) = {
            let conn = self.conn.lock().expect("poisoned catalog mutex");
            let active_gen = active_gen_conn(&conn)?;
            let target_gen = request.generation.unwrap_or(active_gen);
            if target_gen > active_gen {
                return Err(SourceError::NotFound(format!(
                    "generation {} is not published (active={})",
                    target_gen.0, active_gen.0
                )));
            }
            authorize_worktree(&conn, &request.actor, &request.worktree, target_gen != active_gen, false)?;

            let meta: Option<(String, String, bool)> = conn
                .query_row(
                    "SELECT r.repository_id, r.revision_id, w.offline
                     FROM revisions r JOIN worktrees w ON w.worktree_id = r.worktree_id
                     WHERE r.worktree_id = ?1 AND r.generation_id <= ?2
                     ORDER BY r.generation_id DESC LIMIT 1",
                    params![request.worktree.0, target_gen.0 as i64],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get::<_, i64>(2)? != 0)),
                )
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?;

            let Some((repo_id, rev_id, _offline)) = meta else {
                return Err(SourceError::NotFound(format!(
                    "revision unavailable for worktree {} at generation {}",
                    request.worktree.0, target_gen.0
                )));
            };

            let path_id: Option<i64> = conn
                .query_row(
                    "SELECT path_id FROM paths WHERE worktree_id = ?1 AND relative_path = ?2",
                    params![request.worktree.0, request.path],
                    |r| r.get(0),
                )
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?;

            let Some(path_id) = path_id else {
                return Err(SourceError::Unavailable(format!(
                    "path '{}' never observed in {}",
                    request.path, request.worktree.0
                )));
            };

            // O(log N) lookup comparing newest delta <= target_gen vs newest checkpoint <= target_gen!
            let delta_row: Option<(i64, Option<Vec<u8>>, String, String)> = conn
                .query_row(
                    "SELECT generation_id, content_blake3, working_state, op
                     FROM revision_files
                     WHERE worktree_id = ?1 AND path_id = ?2 AND generation_id <= ?3
                     ORDER BY generation_id DESC LIMIT 1",
                    params![request.worktree.0, path_id, target_gen.0 as i64],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                )
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?;

            let ckpt_row: Option<(i64, Vec<u8>, String)> = conn
                .query_row(
                    "SELECT checkpoint_gen, content_blake3, working_state
                     FROM checkpoint_files
                     WHERE worktree_id = ?1 AND path_id = ?2 AND checkpoint_gen <= ?3
                     ORDER BY checkpoint_gen DESC LIMIT 1",
                    params![request.worktree.0, path_id, target_gen.0 as i64],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?;

            let chosen: Option<(Vec<u8>, String)> = match (delta_row, ckpt_row) {
                (Some((dg, d_b3, d_st, d_op)), Some((cg, c_b3, c_st))) => {
                    if dg >= cg {
                        if d_op == "delete" {
                            None
                        } else {
                            Some((d_b3.unwrap_or_default(), d_st))
                        }
                    } else {
                        Some((c_b3, c_st))
                    }
                }
                (Some((_, d_b3, d_st, d_op)), None) => {
                    if d_op == "delete" {
                        None
                    } else {
                        Some((d_b3.unwrap_or_default(), d_st))
                    }
                }
                (None, Some((_, c_b3, c_st))) => Some((c_b3, c_st)),
                (None, None) => None,
            };

            let Some((b3_bytes, st_str)) = chosen else {
                return Err(SourceError::Unavailable(format!(
                    "path '{}' does not exist at generation {}",
                    request.path, target_gen.0
                )));
            };

            let loc = fetch_content_location(&conn, &b3_bytes)?;
            let state = WorkingState::from_str(&st_str).unwrap_or(WorkingState::Committed);
            (repo_id, rev_id, target_gen, state, loc)
        };

        let full = self.content.read_bytes(&loc, request.verify_content_integrity)?;
        let b_start = request.byte_start.unwrap_or(0).min(full.len() as u64);
        let b_end = request
            .byte_end
            .unwrap_or(full.len() as u64)
            .clamp(b_start, full.len() as u64);
        let slice = &full[b_start as usize..b_end as usize];
        let text = String::from_utf8(slice.to_vec()).map_err(|_| {
            SourceError::InvalidRequest("requested byte range splits or contains invalid UTF-8".into())
        })?;
        let (line_start, line_end) = count_lines_in_span(&full, b_start, b_end);

        Ok(SourceReceipt {
            repository: repo_id,
            worktree: request.worktree.0,
            revision: rev_id,
            generation: target_gen.0,
            path: request.path,
            content_id: format!("blake3:{}", loc.content_id.blake3.to_hex()),
            sha256: loc.content_id.sha256.to_hex(),
            byte_start: b_start,
            byte_end: b_end,
            line_start,
            line_end,
            working_state: state,
            completeness: ReceiptCompleteness::Exact,
            text,
        })
    }

    fn changes_since(&self, request: ChangeRequest) -> Result<ChangePage, SourceError> {
        let conn = self.conn.lock().expect("poisoned catalog mutex");
        let active_gen = active_gen_conn(&conn)?;
        let until_gen = request.until_generation.unwrap_or(active_gen).min(active_gen);
        if let Some(wt) = &request.worktree {
            authorize_worktree(&conn, &request.actor, wt, true, true)?;
        } else if request.actor.tier != PrincipalTier::Owner {
            return Err(SourceError::AccessDenied {
                principal: request.actor.principal_id,
                scope: "*".into(),
            });
        }

        let limit = request.limit.max(1);
        let mut events = Vec::new();
        let mut stmt = if let Some(wt) = &request.worktree {
            let mut s = conn
                .prepare(
                    "SELECT event_seq, payload_json FROM downstream_events
                     WHERE generation_id > ?1 AND generation_id <= ?2 AND worktree_id = ?3
                     ORDER BY event_seq ASC LIMIT ?4",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            let rows = s
                .query_map(
                    params![request.since_generation.0 as i64, until_gen.0 as i64, wt.0, (limit + 1) as i64],
                    |r| Ok((r.get::<_, i64>(0)? as u64, r.get::<_, String>(1)?)),
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            for row in rows {
                let (seq, json) = row.map_err(|e| SourceError::Storage(e.to_string()))?;
                let ev: FoundryEvent =
                    serde_json::from_str(&json).map_err(|e| SourceError::Storage(e.to_string()))?;
                events.push((seq, ev));
            }
            None
        } else {
            Some(
                conn.prepare(
                    "SELECT event_seq, payload_json FROM downstream_events
                     WHERE generation_id > ?1 AND generation_id <= ?2
                     ORDER BY event_seq ASC LIMIT ?3",
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?,
            )
        };
        if let Some(mut s) = stmt.take() {
            let rows = s
                .query_map(
                    params![request.since_generation.0 as i64, until_gen.0 as i64, (limit + 1) as i64],
                    |r| Ok((r.get::<_, i64>(0)? as u64, r.get::<_, String>(1)?)),
                )
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            for row in rows {
                let (seq, json) = row.map_err(|e| SourceError::Storage(e.to_string()))?;
                let ev: FoundryEvent =
                    serde_json::from_str(&json).map_err(|e| SourceError::Storage(e.to_string()))?;
                events.push((seq, ev));
            }
        }
        let truncated = events.len() > limit;
        if truncated {
            events.truncate(limit);
        }
        Ok(ChangePage {
            current_generation: active_gen,
            events,
            truncated,
        })
    }
}

#[derive(Clone, Debug)]
struct LiveFileEntry {
    path_id: i64,
    file_id: FileId,
    content_id: ContentId,
    working_state: WorkingState,
}

fn active_gen_conn(conn: &Connection) -> Result<GenerationId, SourceError> {
    let raw: String = conn
        .query_row(
            "SELECT value FROM catalog_meta WHERE key = 'active_generation'",
            [],
            |r| r.get(0),
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let val: u64 = raw.parse().map_err(|_| SourceError::Storage("bad active_generation".into()))?;
    Ok(GenerationId(val))
}

fn active_gen_tx(tx: &Transaction<'_>) -> Result<GenerationId, SourceError> {
    let raw: String = tx
        .query_row(
            "SELECT value FROM catalog_meta WHERE key = 'active_generation'",
            [],
            |r| r.get(0),
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let val: u64 = raw.parse().map_err(|_| SourceError::Storage("bad active_generation".into()))?;
    Ok(GenerationId(val))
}

fn authorize_worktree(
    conn: &Connection,
    actor: &ActorContext,
    worktree: &WorktreeId,
    historical: bool,
    metadata_ok: bool,
) -> Result<(), SourceError> {
    if actor.tier == PrincipalTier::Owner {
        return Ok(());
    }
    let meta: Option<(String, String, String)> = conn
        .query_row(
            "SELECT w.worktree_id, w.repository_id, w.root_id FROM worktrees w WHERE w.worktree_id = ?1",
            params![worktree.0],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let Some((wt_id, repo_id, root_id)) = meta else {
        return Err(SourceError::AccessDenied {
            principal: actor.principal_id.clone(),
            scope: worktree.0.clone(),
        });
    };

    // Check most specific scope first: worktree -> repository -> source_root -> "*"
    for scope in [wt_id.as_str(), repo_id.as_str(), root_id.as_str(), "*"] {
        let row: Option<(String, Option<i64>)> = conn
            .query_row(
                "SELECT permission, revoked_unix_ms FROM access_scopes WHERE principal_id = ?1 AND scope_id = ?2",
                params![actor.principal_id, scope],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        if let Some((perm, revoked)) = row {
            if revoked.is_some() || perm == "denied" {
                return Err(SourceError::AccessRevoked {
                    principal: actor.principal_id.clone(),
                    scope: scope.to_owned(),
                });
            }
            let allowed = match perm.as_str() {
                "read_historical" => true,
                "read_source" => !historical,
                "metadata_only" => metadata_ok,
                _ => false,
            };
            if allowed {
                return Ok(());
            }
            return Err(SourceError::AccessDenied {
                principal: actor.principal_id.clone(),
                scope: scope.to_owned(),
            });
        }
    }
    Err(SourceError::AccessDenied {
        principal: actor.principal_id.clone(),
        scope: worktree.0.clone(),
    })
}

fn fetch_content_location(conn: &Connection, b3: &[u8]) -> Result<ContentLocation, SourceError> {
    conn.query_row(
        "SELECT blake3, sha256, byte_len, storage_kind, pack_id, offset, stored_len, compressed, relative_path
         FROM contents WHERE blake3 = ?1",
        params![b3],
        |r| {
            let b3v: Vec<u8> = r.get(0)?;
            let shav: Vec<u8> = r.get(1)?;
            let ks: String = r.get(3)?;
            Ok(ContentLocation {
                content_id: ContentId {
                    blake3: Digest(b3v.try_into().unwrap_or([0u8; 32])),
                    sha256: Digest(shav.try_into().unwrap_or([0u8; 32])),
                    byte_len: r.get::<_, i64>(2)? as u64,
                },
                kind: if ks == "block" {
                    StorageKind::Block
                } else {
                    StorageKind::Pack
                },
                pack_id: r.get::<_, u32>(4)?,
                offset: r.get::<_, i64>(5)? as u64,
                stored_len: r.get::<_, i64>(6)? as u64,
                compressed: r.get::<_, i64>(7)? != 0,
                relative_path: r.get(8)?,
            })
        },
    )
    .map_err(|e| SourceError::IntegrityFailure(format!("missing content catalog row: {e}")))
}

fn entry_digest(path: &str, blake3: &Digest, ws: WorkingState) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(path.as_bytes());
    h.update(b"\0");
    h.update(&blake3.0);
    h.update(ws.as_str().as_bytes());
    h.update(b"\0");
    *h.finalize().as_bytes()
}

fn xor_digest(acc: &mut [u8; 32], item: &[u8; 32]) {
    for (a, b) in acc.iter_mut().zip(item.iter()) {
        *a ^= *b;
    }
}

fn map_live_file_summary(r: &rusqlite::Row<'_>) -> rusqlite::Result<FileBindingSummary> {
    let b3v: Vec<u8> = r.get(2)?;
    let shav: Vec<u8> = r.get(3)?;
    let ws: String = r.get(5)?;
    Ok(FileBindingSummary {
        file_id: FileId(r.get::<_, i64>(0)? as u64),
        path: r.get(1)?,
        content_id: ContentId {
            blake3: Digest(b3v.try_into().unwrap_or([0u8; 32])),
            sha256: Digest(shav.try_into().unwrap_or([0u8; 32])),
            byte_len: r.get::<_, i64>(4)? as u64,
        },
        working_state: WorkingState::from_str(&ws).unwrap_or(WorkingState::Committed),
    })
}

fn query_live_file_entry(
    stmt: &mut rusqlite::CachedStatement<'_>,
    worktree_id: &str,
    path: &str,
) -> Result<Option<LiveFileEntry>, SourceError> {
    stmt.query_row(params![worktree_id, path], |r| {
        let b3v: Vec<u8> = r.get(2)?;
        let shav: Vec<u8> = r.get(3)?;
        let ws: String = r.get(5)?;
        Ok(LiveFileEntry {
            path_id: r.get(0)?,
            file_id: FileId(r.get::<_, i64>(1)? as u64),
            content_id: ContentId {
                blake3: Digest(b3v.try_into().unwrap_or([0u8; 32])),
                sha256: Digest(shav.try_into().unwrap_or([0u8; 32])),
                byte_len: r.get::<_, i64>(4)? as u64,
            },
            working_state: WorkingState::from_str(&ws).unwrap_or(WorkingState::Committed),
        })
    })
    .optional()
    .map_err(|e| SourceError::Storage(e.to_string()))
}

fn load_live_files_tx(
    tx: &Transaction<'_>,
    worktree: &WorktreeId,
) -> Result<HashMap<String, LiveFileEntry>, SourceError> {
    let mut map = HashMap::new();
    let mut stmt = tx
        .prepare_cached(
            "SELECT relative_path, path_id, file_id, content_blake3, sha256, byte_len, working_state
             FROM live_files WHERE worktree_id = ?1",
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let rows = stmt
        .query_map(params![worktree.0], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, i64>(1)?,
                r.get::<_, i64>(2)? as u64,
                r.get::<_, Vec<u8>>(3)?,
                r.get::<_, Vec<u8>>(4)?,
                r.get::<_, i64>(5)? as u64,
                r.get::<_, String>(6)?,
            ))
        })
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    for row in rows {
        let (path, path_id, fid, b3v, shav, bl, ws) =
            row.map_err(|e| SourceError::Storage(e.to_string()))?;
        map.insert(
            path,
            LiveFileEntry {
                path_id,
                file_id: FileId(fid),
                content_id: ContentId {
                    blake3: Digest(b3v.try_into().unwrap_or([0u8; 32])),
                    sha256: Digest(shav.try_into().unwrap_or([0u8; 32])),
                    byte_len: bl,
                },
                working_state: WorkingState::from_str(&ws).unwrap_or(WorkingState::Committed),
            },
        );
    }
    Ok(map)
}

fn reconstruct_worktree_state_tx(
    tx: &Transaction<'_>,
    worktree: &WorktreeId,
    target_gen: GenerationId,
) -> Result<HashMap<String, LiveFileEntry>, SourceError> {
    let mut map: HashMap<String, LiveFileEntry> = HashMap::new();
    if target_gen.0 == 0 {
        return Ok(map);
    }

    let ckpt_gen: Option<i64> = tx
        .query_row(
            "SELECT MAX(checkpoint_gen) FROM checkpoint_files WHERE worktree_id = ?1 AND checkpoint_gen <= ?2",
            params![worktree.0, target_gen.0 as i64],
            |r| r.get(0),
        )
        .optional()
        .map_err(|e| SourceError::Storage(e.to_string()))?
        .flatten();

    let start_after = ckpt_gen.unwrap_or(0);
    if let Some(cg) = ckpt_gen {
        let mut s = tx
            .prepare_cached(
                "SELECT p.relative_path, c.path_id, c.file_id, c.content_blake3, cnt.sha256, cnt.byte_len, c.working_state
                 FROM checkpoint_files c
                 JOIN paths p ON p.path_id = c.path_id
                 JOIN contents cnt ON cnt.blake3 = c.content_blake3
                 WHERE c.worktree_id = ?1 AND c.checkpoint_gen = ?2",
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let rows = s
            .query_map(params![worktree.0, cg], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, i64>(2)? as u64,
                    r.get::<_, Vec<u8>>(3)?,
                    r.get::<_, Vec<u8>>(4)?,
                    r.get::<_, i64>(5)? as u64,
                    r.get::<_, String>(6)?,
                ))
            })
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        for row in rows {
            let (path, path_id, fid, b3v, shav, bl, ws) =
                row.map_err(|e| SourceError::Storage(e.to_string()))?;
            map.insert(
                path,
                LiveFileEntry {
                    path_id,
                    file_id: FileId(fid),
                    content_id: ContentId {
                        blake3: Digest(b3v.try_into().unwrap_or([0u8; 32])),
                        sha256: Digest(shav.try_into().unwrap_or([0u8; 32])),
                        byte_len: bl,
                    },
                    working_state: WorkingState::from_str(&ws).unwrap_or(WorkingState::Committed),
                },
            );
        }
    }

    // Apply deltas strictly in (start_after, target_gen] in generation order.
    let mut ds = tx
        .prepare_cached(
            "SELECT rf.generation_id, p.relative_path, rf.path_id, rf.file_id, rf.content_blake3, cnt.sha256, cnt.byte_len, rf.working_state, rf.op
             FROM revision_files rf
             JOIN paths p ON p.path_id = rf.path_id
             LEFT JOIN contents cnt ON cnt.blake3 = rf.content_blake3
             WHERE rf.worktree_id = ?1 AND rf.generation_id > ?2 AND rf.generation_id <= ?3
             ORDER BY rf.generation_id ASC",
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let rows = ds
        .query_map(params![worktree.0, start_after, target_gen.0 as i64], |r| {
            Ok((
                r.get::<_, String>(1)?,
                r.get::<_, i64>(2)?,
                r.get::<_, i64>(3)? as u64,
                r.get::<_, Option<Vec<u8>>>(4)?,
                r.get::<_, Option<Vec<u8>>>(5)?,
                r.get::<_, Option<i64>>(6)?,
                r.get::<_, String>(7)?,
                r.get::<_, String>(8)?,
            ))
        })
        .map_err(|e| SourceError::Storage(e.to_string()))?;

    for row in rows {
        let (path, path_id, fid, b3o, shao, blo, ws, op) =
            row.map_err(|e| SourceError::Storage(e.to_string()))?;
        if op == "delete" {
            map.remove(&path);
        } else if let (Some(b3v), Some(shav), Some(bl)) = (b3o, shao, blo) {
            map.insert(
                path,
                LiveFileEntry {
                    path_id,
                    file_id: FileId(fid),
                    content_id: ContentId {
                        blake3: Digest(b3v.try_into().unwrap_or([0u8; 32])),
                        sha256: Digest(shav.try_into().unwrap_or([0u8; 32])),
                        byte_len: bl as u64,
                    },
                    working_state: WorkingState::from_str(&ws).unwrap_or(WorkingState::Committed),
                },
            );
        }
    }

    Ok(map)
}

fn get_or_create_path_id(
    tx: &Transaction<'_>,
    worktree: &WorktreeId,
    path: &str,
    cache: &mut HashMap<String, i64>,
) -> Result<i64, SourceError> {
    if let Some(&id) = cache.get(path) {
        return Ok(id);
    }
    let inserted = {
        let mut ins = tx
            .prepare_cached("INSERT OR IGNORE INTO paths(worktree_id, relative_path) VALUES (?1, ?2)")
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        ins.execute(params![worktree.0, path])
            .map_err(|e| SourceError::Storage(e.to_string()))?
    };
    let id: i64 = if inserted == 1 {
        tx.last_insert_rowid()
    } else {
        let mut sel = tx
            .prepare_cached("SELECT path_id FROM paths WHERE worktree_id = ?1 AND relative_path = ?2")
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        sel.query_row(params![worktree.0, path], |r| r.get(0))
            .map_err(|e| SourceError::Storage(e.to_string()))?
    };
    cache.insert(path.to_owned(), id);
    Ok(id)
}

fn alloc_file_id(
    tx: &Transaction<'_>,
    worktree: &WorktreeId,
    generation: GenerationId,
    path: &str,
) -> Result<FileId, SourceError> {
    let mut stmt = tx
        .prepare_cached("INSERT INTO files(worktree_id, first_seen_generation, current_path) VALUES (?1, ?2, ?3)")
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    stmt.execute(params![worktree.0, generation.0 as i64, path])
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    Ok(FileId(tx.last_insert_rowid() as u64))
}

fn unix_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use foundry_content::ContentStoreConfig;

    fn sample_reg() -> WorktreeRegistration {
        let repo = foundry_contract::derive_repository_id("standalone", "test-repo");
        let wt = foundry_contract::derive_worktree_id(&repo, "vol-1", "C:/tmp/wt");
        WorktreeRegistration {
            root_id: "root-1".into(),
            root_path: "C:/tmp/wt".into(),
            root_volume_identity: "vol-1".into(),
            estate: "first_party".into(),
            repository_id: repo,
            repository_kind: "git".into(),
            repository_anchor: "test-repo".into(),
            repository_name: "test-repo".into(),
            worktree_id: wt,
            worktree_path: "C:/tmp/wt".into(),
            worktree_volume_identity: "vol-1".into(),
            is_linked_worktree: false,
        }
    }

    #[test]
    fn delta_generations_atomic_recovery_and_revocation_override_history() {
        let tmp = tempfile::tempdir().unwrap();
        let content = Arc::new(ContentStore::open(tmp.path(), ContentStoreConfig::default()).unwrap());
        let catalog = CatalogStore::open(tmp.path(), Arc::clone(&content)).unwrap();
        let reg = sample_reg();

        let (loc_a, _) = content.put_bytes(b"line1\nline2\n").unwrap();
        let (loc_b, _) = content.put_bytes(b"pub fn x() {}\n").unwrap();

        let g1 = catalog
            .publish_worktree_generation(
                &reg,
                Some("main"),
                false,
                None,
                None,
                &[
                    FileBindingWrite {
                        relative_path: "src/a.rs".into(),
                        content: Some(loc_a.clone()),
                        working_state: WorkingState::Committed,
                        renamed_from: None,
                    },
                    FileBindingWrite {
                        relative_path: "src/b.rs".into(),
                        content: Some(loc_b.clone()),
                        working_state: WorkingState::Committed,
                        renamed_from: None,
                    },
                ],
                true,
                "initial_census",
                2,
                0,
                0,
                100,
                false,
            )
            .unwrap();
        assert_eq!(g1.generation, GenerationId(1));

        // Grant read_historical to a remote scientist, then verify read works on G1.
        let scientist = ActorContext {
            principal_id: "sci-1".into(),
            tier: PrincipalTier::RemoteScientist,
        };
        catalog
            .set_access_scope(
                "sci-1",
                PrincipalTier::RemoteScientist,
                &reg.repository_id.0,
                ScopePermission::ReadHistorical,
            )
            .unwrap();
        let receipt = catalog
            .read_span(SpanRequest {
                actor: scientist.clone(),
                worktree: reg.worktree_id.clone(),
                generation: Some(GenerationId(1)),
                path: "src/a.rs".into(),
                byte_start: Some(6),
                byte_end: Some(11),
                verify_content_integrity: true,
            })
            .unwrap();
        assert_eq!(receipt.text, "line2");
        assert_eq!((receipt.line_start, receipt.line_end), (2, 2));

        // Inject crash during G2 staging: active generation must remain G1!
        let (loc_a2, _) = content.put_bytes(b"line1\nupdated\n").unwrap();
        assert!(
            catalog
                .publish_worktree_generation(
                    &reg,
                    Some("main"),
                    false,
                    None,
                    None,
                    &[FileBindingWrite {
                        relative_path: "src/a.rs".into(),
                        content: Some(loc_a2),
                        working_state: WorkingState::Modified,
                        renamed_from: None,
                    }],
                    false,
                    "incremental",
                    1,
                    0,
                    0,
                    50,
                    true,
                )
                .is_err()
        );
        assert_eq!(catalog.active_generation().unwrap(), GenerationId(1));
        assert_eq!(
            catalog.generation_state(GenerationId(2)).unwrap().as_deref(),
            Some("staging")
        );

        // Reopen catalog (simulating crash recovery): G2 marked aborted, G1 still intact.
        drop(catalog);
        drop(content);
        let content2 = Arc::new(ContentStore::open(tmp.path(), ContentStoreConfig::default()).unwrap());
        let catalog2 = CatalogStore::open(tmp.path(), content2).unwrap();
        assert_eq!(catalog2.active_generation().unwrap(), GenerationId(1));
        assert_eq!(
            catalog2.generation_state(GenerationId(2)).unwrap().as_deref(),
            Some("aborted")
        );

        // Revoke scientist access: even historical G1 read must now fail!
        catalog2
            .set_access_scope(
                "sci-1",
                PrincipalTier::RemoteScientist,
                &reg.repository_id.0,
                ScopePermission::Denied,
            )
            .unwrap();
        let err = catalog2
            .read_span(SpanRequest {
                actor: scientist,
                worktree: reg.worktree_id,
                generation: Some(GenerationId(1)),
                path: "src/a.rs".into(),
                byte_start: None,
                byte_end: None,
                verify_content_integrity: true,
            })
            .unwrap_err();
        assert!(matches!(err, SourceError::AccessRevoked { .. }));
    }
}
