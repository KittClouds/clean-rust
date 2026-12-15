use crate::schema::{init_domain_schema, init_gallery_schema};
use crate::types::{
    AccessTier, DomainAccessContext, DomainProjectInput, EpistemicLayer, EpistemicStance,
    LabBoardInput, LegacyBoardImportRow, MansionDomain, NotebookEntryRecord, NotebookError,
    NotebookLinkInput, NotebookSearchHit, NotebookSearchInput, NotebookWriteInput,
    TemporalQueryInput, TemporalWriteInput, WorkingAuthority, MAX_NOTE_BODY_BYTES,
    MAX_RESPONSE_JSON_BYTES,
};
use kammi_link_core::{SCOPE_BOARD_READ, SCOPE_BOARD_WRITE, SCOPE_NOTEBOOK_WRITE};
use chrono::Utc;
use kammi_link_core::sha256_hex;
use kammi_link_library::{contains_credential_material, decode_phxdocpack_utf8, is_blocked_path};
use rusqlite::{params, Connection, OptionalExtension};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use uuid::Uuid;

#[derive(Clone, Debug, Default)]
pub struct SourceWorkspaceMap {
    pub workspace_dirs: HashMap<String, PathBuf>,
}

#[derive(Clone)]
struct DomainDb {
    conn: Arc<Mutex<Connection>>,
}

impl DomainDb {
    fn open(path: &Path) -> Result<Self, NotebookError> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        let conn = Connection::open(path)?;
        conn.execute_batch(
            "
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = FULL;
            PRAGMA foreign_keys = ON;
            PRAGMA busy_timeout = 5000;
            ",
        )?;
        init_domain_schema(&conn)?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
        })
    }

    fn open_in_memory() -> Result<Self, NotebookError> {
        let conn = Connection::open_in_memory()?;
        conn.execute_batch("PRAGMA foreign_keys = ON;")?;
        init_domain_schema(&conn)?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
        })
    }
}

#[derive(Clone)]
pub struct MansionStores {
    data_dir: Option<PathBuf>,
    dbs: Arc<Mutex<HashMap<String, DomainDb>>>,
    gallery: Arc<Mutex<Connection>>,
    workspaces: Arc<Mutex<SourceWorkspaceMap>>,
}

impl MansionStores {
    pub fn open(data_dir: &Path, workspaces: SourceWorkspaceMap) -> Result<Self, NotebookError> {
        fs::create_dir_all(data_dir)?;
        let sci_db = DomainDb::open(&data_dir.join(MansionDomain::Scientific.db_filename()))?;
        let gallery_conn = Connection::open(data_dir.join("connecting_gallery.sqlite"))?;
        gallery_conn.execute_batch(
            "
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = FULL;
            PRAGMA busy_timeout = 5000;
            ",
        )?;
        init_gallery_schema(&gallery_conn)?;

        let mut map = HashMap::new();
        map.insert(MansionDomain::Scientific.canonical_key(), sci_db);
        Ok(Self {
            data_dir: Some(data_dir.to_path_buf()),
            dbs: Arc::new(Mutex::new(map)),
            gallery: Arc::new(Mutex::new(gallery_conn)),
            workspaces: Arc::new(Mutex::new(workspaces)),
        })
    }

    pub fn open_in_memory() -> Result<Self, NotebookError> {
        let sci_db = DomainDb::open_in_memory()?;
        let gallery_conn = Connection::open_in_memory()?;
        init_gallery_schema(&gallery_conn)?;
        let mut map = HashMap::new();
        map.insert(MansionDomain::Scientific.canonical_key(), sci_db);
        Ok(Self {
            data_dir: None,
            dbs: Arc::new(Mutex::new(map)),
            gallery: Arc::new(Mutex::new(gallery_conn)),
            workspaces: Arc::new(Mutex::new(SourceWorkspaceMap::default())),
        })
    }

    pub fn register_workspace(&self, domain: &str, dir: PathBuf) {
        let mut ws = self.workspaces.lock().unwrap();
        let key = MansionDomain::parse(Some(domain))
            .map(|d| d.canonical_key())
            .unwrap_or_else(|_| domain.trim().to_ascii_lowercase());
        ws.workspace_dirs.insert(key, dir);
    }

    fn domain_db(&self, domain: &MansionDomain) -> Result<DomainDb, NotebookError> {
        let key = domain.canonical_key();
        let mut guard = self.dbs.lock().unwrap();
        if let Some(db) = guard.get(&key) {
            return Ok(db.clone());
        }
        let db = match &self.data_dir {
            Some(dir) => DomainDb::open(&dir.join(domain.db_filename()))?,
            None => DomainDb::open_in_memory()?,
        };
        guard.insert(key, db.clone());
        Ok(db)
    }

    fn reject_if_spoofed_author(
        ctx: &DomainAccessContext,
        supplied: Option<&str>,
    ) -> Result<(), NotebookError> {
        if let Some(a) = supplied.map(str::trim).filter(|s| !s.is_empty()) {
            if a != ctx.agent_id() {
                return Err(NotebookError::Forbidden(format!(
                    "author_id '{a}' does not match authenticated identity '{}'",
                    ctx.agent_id()
                )));
            }
        }
        Ok(())
    }

    fn screen_text(field: &str, text: &str) -> Result<(), NotebookError> {
        if let Some(reason) = contains_credential_material(text) {
            return Err(NotebookError::Forbidden(format!(
                "{field} blocked by credential scanner ({reason})"
            )));
        }
        if contains_forbidden_scope_ref(text) {
            return Err(NotebookError::Forbidden(format!(
                "{field} references restricted custody or sealed evaluation boundary"
            )));
        }
        Ok(())
    }

    pub fn notebook_write(
        &self,
        ctx: &DomainAccessContext,
        input: NotebookWriteInput,
    ) -> Result<NotebookEntryRecord, NotebookError> {
        Self::reject_if_spoofed_author(ctx, input.author_id.as_deref())?;
        let domain = MansionDomain::parse(input.domain.as_deref())?;
        ctx.require_write(&domain)?;

        let action = input.action.trim().to_ascii_lowercase();
        let db = self.domain_db(&domain)?;
        let domain_key = domain.canonical_key();
        let branch_id = normalize_branch(input.branch_id.as_deref());
        let idem = input
            .idempotency_key
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToString::to_string);

        if let Some(t) = input.title.as_deref() {
            Self::screen_text("title", t)?;
        }
        if let Some(b) = input.body.as_deref() {
            if b.len() > MAX_NOTE_BODY_BYTES {
                return Err(NotebookError::InvalidInput(format!(
                    "body exceeds {MAX_NOTE_BODY_BYTES} bytes"
                )));
            }
            Self::screen_text("body", b)?;
        }
        if let Some(cp) = input.checkpoint.as_ref() {
            let s = cp.to_string();
            Self::screen_text("checkpoint", &s)?;
        }
        for tag in &input.tags {
            Self::screen_text("tag", tag)?;
        }

        let mut conn = db.conn.lock().unwrap();
        let tx = conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;

        // Idempotency deduplication checked FIRST inside transaction.
        if let Some(ref key) = idem {
            if let Some((existing_note_id, existing_rev)) = tx
                .query_row(
                    "SELECT note_id, revision FROM notebook_revisions
                     WHERE author_connection_id = ?1 AND idempotency_key = ?2",
                    params![ctx.connection_id(), key],
                    |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)? as u64)),
                )
                .optional()?
            {
                let mut rec = load_entry_revision_tx(&tx, &existing_note_id, existing_rev)?;
                rec.idempotent_replay = true;
                return Ok(rec);
            }
        }

        let now = Utc::now().to_rfc3339();
        let out = match action.as_str() {
            "create" | "checkpoint" => {
                let note_id = format!("note_{}", &Uuid::new_v4().simple().to_string()[..16]);
                let title = input
                    .title
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .ok_or_else(|| NotebookError::InvalidInput("title is required".into()))?
                    .to_string();
                let body = input.body.clone().unwrap_or_default();
                let note_type = if action == "checkpoint" {
                    "checkpoint".to_string()
                } else {
                    normalize_note_type(input.note_type.as_deref(), &domain)?
                };
                let access_tier =
                    AccessTier::parse_for_note_type(input.access_tier.as_deref(), &domain, &note_type)?;
                if access_tier == AccessTier::AuthorSealed && !ctx.has_sealed_clearance(&domain) {
                    return Err(NotebookError::Forbidden(
                        "creating author_sealed notes requires foxglove:sealed or Owner role".into(),
                    ));
                }
                let authority = WorkingAuthority::parse_for_domain(input.authority.as_deref(), &domain)?;
                if authority.is_owner_only() && !ctx.is_owner() {
                    return Err(NotebookError::Forbidden(
                        "only Owner may directly set author_approved_canon".into(),
                    ));
                }
                let status = normalize_status(input.status.as_deref(), &note_type);
                let tags = sanitize_tags(&input.tags);
                let tags_json = serde_json::to_string(&tags).unwrap_or_else(|_| "[]".into());
                let cp_json = input.checkpoint.as_ref().map(|v| v.to_string());
                let digest = compute_note_digest(&domain_key, &note_id, 1, &title, &body);

                tx.execute(
                    "INSERT INTO notebook_entries (
                        note_id, domain, branch_id, author_id, head_revision, note_type,
                        title, body, status, access_tier, authority, confidence, tags_json,
                        pinned_campaign, checkpoint_json, edit_reason, observed_at_utc,
                        valid_from_utc, valid_until_utc, recorded_at_utc, content_sha256,
                        created_at_utc, updated_at_utc, archived_at_utc, deleted_at_utc
                     ) VALUES (?1, ?2, ?3, ?4, 1, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20, ?19, ?19, NULL, NULL)",
                    params![
                        note_id, domain_key, branch_id, ctx.agent_id(), note_type,
                        title, body, status, access_tier.as_str(), authority.as_str(),
                        input.confidence, tags_json, input.pinned_campaign, cp_json,
                        input.edit_reason, input.observed_at_utc, input.valid_from_utc,
                        input.valid_until_utc, now, digest
                    ],
                )?;
                insert_revision_tx(
                    &tx,
                    &note_id,
                    1,
                    &branch_id,
                    ctx.agent_id(),
                    &note_type,
                    &title,
                    &body,
                    &status,
                    access_tier.as_str(),
                    authority.as_str(),
                    input.confidence.as_deref(),
                    &tags_json,
                    cp_json.as_deref(),
                    input.edit_reason.as_deref(),
                    input.observed_at_utc.as_deref(),
                    input.valid_from_utc.as_deref(),
                    input.valid_until_utc.as_deref(),
                    &now,
                    &digest,
                    ctx.connection_id(),
                    idem.as_deref(),
                )?;
                sync_fts_tx(&tx, &note_id, &domain_key, &title, &body, &tags.join(" "))?;
                load_entry_revision_tx(&tx, &note_id, 1)?
            }
            "append" | "revise" | "set_status" | "archive" | "propose_canon" | "share" | "unshare" => {
                let note_id = input
                    .note_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .ok_or_else(|| NotebookError::InvalidInput("note_id is required".into()))?
                    .to_string();
                let expected = input.expected_revision.ok_or_else(|| {
                    NotebookError::InvalidInput(
                        "expected_revision is required for Compare-And-Swap updates".into(),
                    )
                })?;

                let current = load_head_entry_tx(&tx, &note_id)?;
                if current.domain != domain_key {
                    return Err(NotebookError::Forbidden(
                        "note belongs to a different domain".into(),
                    ));
                }
                if current.author_id != ctx.agent_id() && !ctx.is_owner() {
                    return Err(NotebookError::Forbidden(format!(
                        "only author '{}' or Owner may modify note '{}'; use notebook_link(action='annotate') to comment on a peer note",
                        current.author_id, note_id
                    )));
                }
                if current.revision != expected {
                    return Err(NotebookError::Conflict {
                        record_id: note_id,
                        expected,
                        actual: current.revision,
                    });
                }

                let next_rev = current.revision + 1;
                let mut next_title = current.title.clone();
                let mut next_body = current.body.clone();
                let mut next_type = current.note_type.clone();
                let mut next_status = current.status.clone();
                let mut next_tier = AccessTier::parse(Some(&current.access_tier), &domain)?;
                let mut next_auth = WorkingAuthority::parse_for_domain(Some(&current.authority), &domain)?;
                let mut next_tags = current.tags.clone();
                let mut next_cp = current.checkpoint.clone();
                let mut archived_at = current.archived_at_utc.clone();

                if let Some(t) = input.title.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
                    next_title = t.to_string();
                }
                if action == "append" {
                    if let Some(extra) = input.body.as_deref() {
                        if !next_body.is_empty() && !extra.is_empty() {
                            next_body.push_str("\n\n");
                        }
                        next_body.push_str(extra);
                    }
                } else if let Some(b) = input.body.as_ref() {
                    next_body = b.clone();
                }
                if let Some(nt) = input.note_type.as_deref() {
                    next_type = normalize_note_type(Some(nt), &domain)?;
                }
                if let Some(st) = input.status.as_deref() {
                    next_status = normalize_status(Some(st), &next_type);
                }
                if action == "archive" {
                    next_status = "archived".to_string();
                    archived_at = Some(now.clone());
                } else if action == "propose_canon" {
                    if domain.is_foxglove() {
                        next_status = "canon_proposed".to_string();
                        next_auth = WorkingAuthority::Proposed;
                    } else {
                        next_status = "proposal_staged".to_string();
                        next_auth = WorkingAuthority::ProposalStaged;
                    }
                } else if action == "share" {
                    next_tier = AccessTier::DomainShared;
                } else if action == "unshare" {
                    if matches!(next_tier, AccessTier::AuthorSealed) && !ctx.has_sealed_clearance(&domain) {
                        return Err(NotebookError::Forbidden(
                            "unsharing author_sealed requires foxglove:sealed clearance".into(),
                        ));
                    }
                    next_tier = AccessTier::AuthorPrivate;
                }
                if let Some(tier_raw) = input.access_tier.as_deref() {
                    next_tier = AccessTier::parse(Some(tier_raw), &domain)?;
                    if next_tier == AccessTier::AuthorSealed && !ctx.has_sealed_clearance(&domain) {
                        return Err(NotebookError::Forbidden(
                            "setting author_sealed requires foxglove:sealed or Owner role".into(),
                        ));
                    }
                }
                if let Some(auth_raw) = input.authority.as_deref() {
                    if action != "propose_canon" {
                        let parsed = WorkingAuthority::parse_for_domain(Some(auth_raw), &domain)?;
                        if parsed.is_owner_only() && !ctx.is_owner() {
                            return Err(NotebookError::Forbidden(
                                "only Owner may promote to author_approved_canon".into(),
                            ));
                        }
                        next_auth = parsed;
                    }
                }
                if !input.tags.is_empty() {
                    next_tags = sanitize_tags(&input.tags);
                }
                if let Some(cp) = input.checkpoint {
                    next_cp = Some(cp);
                }
                if next_body.len() > MAX_NOTE_BODY_BYTES {
                    return Err(NotebookError::InvalidInput("updated body exceeds size cap".into()));
                }

                let tags_json = serde_json::to_string(&next_tags).unwrap_or_else(|_| "[]".into());
                let cp_json = next_cp.as_ref().map(|v| v.to_string());
                let obs = input.observed_at_utc.or(current.observed_at_utc);
                let vf = input.valid_from_utc.or(current.valid_from_utc);
                let vu = input.valid_until_utc.or(current.valid_until_utc);
                let conf = input.confidence.or(current.confidence);
                let camp = input.pinned_campaign.or(current.pinned_campaign);
                let digest = compute_note_digest(&domain_key, &note_id, next_rev, &next_title, &next_body);

                let rows = tx.execute(
                    "UPDATE notebook_entries SET
                        head_revision = ?1, note_type = ?2, title = ?3, body = ?4, status = ?5,
                        access_tier = ?6, authority = ?7, confidence = ?8, tags_json = ?9,
                        pinned_campaign = ?10, checkpoint_json = ?11, edit_reason = ?12,
                        observed_at_utc = ?13, valid_from_utc = ?14, valid_until_utc = ?15,
                        recorded_at_utc = ?16, content_sha256 = ?17, updated_at_utc = ?16,
                        archived_at_utc = ?18
                     WHERE note_id = ?19 AND head_revision = ?20",
                    params![
                        next_rev as i64, next_type, next_title, next_body, next_status,
                        next_tier.as_str(), next_auth.as_str(), conf, tags_json,
                        camp, cp_json, input.edit_reason, obs, vf, vu, now, digest,
                        archived_at, note_id, expected as i64
                    ],
                )?;
                if rows != 1 {
                    return Err(NotebookError::Conflict {
                        record_id: note_id,
                        expected,
                        actual: current.revision,
                    });
                }

                insert_revision_tx(
                    &tx,
                    &note_id,
                    next_rev,
                    &current.branch_id,
                    ctx.agent_id(),
                    &next_type,
                    &next_title,
                    &next_body,
                    &next_status,
                    next_tier.as_str(),
                    next_auth.as_str(),
                    conf.as_deref(),
                    &tags_json,
                    cp_json.as_deref(),
                    input.edit_reason.as_deref(),
                    obs.as_deref(),
                    vf.as_deref(),
                    vu.as_deref(),
                    &now,
                    &digest,
                    ctx.connection_id(),
                    idem.as_deref(),
                )?;

                if next_status == "archived" {
                    tx.execute("DELETE FROM notebook_fts WHERE note_id = ?1", params![note_id])?;
                } else {
                    sync_fts_tx(&tx, &note_id, &domain_key, &next_title, &next_body, &next_tags.join(" "))?;
                }
                load_entry_revision_tx(&tx, &note_id, next_rev)?
            }
            other => {
                return Err(NotebookError::InvalidInput(format!(
                    "unknown notebook_write action '{other}'"
                )));
            }
        };

        tx.commit()?;
        Ok(out)
    }

    pub fn notebook_search(
        &self,
        ctx: &DomainAccessContext,
        input: NotebookSearchInput,
    ) -> Result<Value, NotebookError> {
        let domain = MansionDomain::parse(input.domain.as_deref())?;
        ctx.require_read(&domain)?;
        let effective_ctx = DomainAccessContext::new(ctx.caller.clone(), input.include_sealed);
        let can_sealed = effective_ctx.can_read_sealed(&domain);
        let is_owner = effective_ctx.is_owner();
        let caller_id = effective_ctx.agent_id().to_string();
        let limit = input.limit.unwrap_or(10).clamp(1, 25) as i64;
        let default_scope_filter = if domain.is_foxglove() {
            "all_authorized"
        } else {
            "mine"
        };
        let raw_scope_filter = input
            .scope_filter
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(default_scope_filter)
            .to_ascii_lowercase();
        let scope_filter = match raw_scope_filter.as_str() {
            "peer_review" | "peer_shared" => "peer_shared".to_string(),
            "shared" | "lab_shared" => "shared".to_string(),
            "mine" => "mine".to_string(),
            _ => "all_authorized".to_string(),
        };

        let db = self.domain_db(&domain)?;
        let conn = db.conn.lock().unwrap();
        let raw_query = input.query.as_deref().map(str::trim).unwrap_or("");
        let domain_key = domain.canonical_key();

        let mut hits: Vec<NotebookSearchHit> = Vec::new();
        if raw_query.is_empty() {
            let mut stmt = conn.prepare(
                "SELECT e.note_id, e.domain, e.branch_id, e.author_id, e.head_revision,
                        e.note_type, e.title, e.status, e.access_tier, e.authority,
                        e.tags_json, substr(e.body, 1, 240), e.content_sha256, e.updated_at_utc
                 FROM notebook_entries e
                 WHERE e.domain = ?1
                   AND e.deleted_at_utc IS NULL
                   AND NOT EXISTS (SELECT 1 FROM notebook_revocations r WHERE r.record_id = e.note_id)
                   AND (?2 = 1 OR e.archived_at_utc IS NULL)
                   AND (?3 IS NULL OR e.branch_id = ?3)
                   AND (?4 IS NULL OR e.note_type = ?4)
                   AND (?5 IS NULL OR e.status = ?5)
                   AND (?6 IS NULL OR e.author_id = ?6)
                   AND (?7 = 0 OR e.status IN ('open', 'developing', 'testable', 'partial', 'design_pending_review', 'design_approved'))
                   AND (
                        (e.access_tier = 'domain_shared' AND (?8 != 'mine' OR e.author_id = ?9) AND (?8 != 'peer_shared' OR e.author_id != ?9))
                     OR (e.access_tier = 'author_private' AND ?8 NOT IN ('shared', 'peer_shared') AND (e.author_id = ?9 OR (?10 = 1 AND ?8 != 'mine')))
                     OR (e.access_tier = 'author_sealed' AND ?11 = 1 AND ?8 NOT IN ('shared', 'peer_shared'))
                   )
                 ORDER BY e.updated_at_utc DESC
                 LIMIT ?12",
            )?;
            let rows = stmt.query_map(
                params![
                    domain_key,
                    i64::from(input.include_archived),
                    input.branch_id.as_deref(),
                    input.note_type.as_deref(),
                    input.status.as_deref(),
                    input.author_id.as_deref(),
                    i64::from(input.open_only),
                    scope_filter,
                    caller_id,
                    i64::from(is_owner),
                    i64::from(can_sealed),
                    limit
                ],
                |r| row_to_search_hit(r, &caller_id),
            )?;
            for r in rows {
                hits.push(r?);
            }
        } else {
            let fts_q = sanitize_fts_query(raw_query)?;
            let mut stmt = conn.prepare(
                "SELECT e.note_id, e.domain, e.branch_id, e.author_id, e.head_revision,
                        e.note_type, e.title, e.status, e.access_tier, e.authority,
                        e.tags_json, snippet(notebook_fts, 3, '[', ']', ' ... ', 20),
                        e.content_sha256, e.updated_at_utc
                 FROM notebook_fts
                 JOIN notebook_entries e ON e.note_id = notebook_fts.note_id
                 WHERE notebook_fts MATCH ?1
                   AND e.domain = ?2
                   AND e.deleted_at_utc IS NULL
                   AND NOT EXISTS (SELECT 1 FROM notebook_revocations r WHERE r.record_id = e.note_id)
                   AND (?3 = 1 OR e.archived_at_utc IS NULL)
                   AND (?4 IS NULL OR e.branch_id = ?4)
                   AND (?5 IS NULL OR e.note_type = ?5)
                   AND (?6 IS NULL OR e.status = ?6)
                   AND (?7 IS NULL OR e.author_id = ?7)
                   AND (?8 = 0 OR e.status IN ('open', 'developing', 'testable', 'partial', 'design_pending_review', 'design_approved'))
                   AND (
                        (e.access_tier = 'domain_shared' AND (?9 != 'mine' OR e.author_id = ?10) AND (?9 != 'peer_shared' OR e.author_id != ?10))
                     OR (e.access_tier = 'author_private' AND ?9 NOT IN ('shared', 'peer_shared') AND (e.author_id = ?10 OR (?11 = 1 AND ?9 != 'mine')))
                     OR (e.access_tier = 'author_sealed' AND ?12 = 1 AND ?9 NOT IN ('shared', 'peer_shared'))
                   )
                 ORDER BY bm25(notebook_fts, 0.0, 0.0, 3.0, 1.5, 2.0) ASC
                 LIMIT ?13",
            )?;
            let rows = stmt.query_map(
                params![
                    fts_q,
                    domain_key,
                    i64::from(input.include_archived),
                    input.branch_id.as_deref(),
                    input.note_type.as_deref(),
                    input.status.as_deref(),
                    input.author_id.as_deref(),
                    i64::from(input.open_only),
                    scope_filter,
                    caller_id,
                    i64::from(is_owner),
                    i64::from(can_sealed),
                    limit
                ],
                |r| row_to_search_hit(r, &caller_id),
            )?;
            for r in rows {
                hits.push(r?);
            }
        }

        if let Some(tag_f) = input.tag.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            let needle = tag_f.to_ascii_lowercase();
            hits.retain(|h| h.tags.iter().any(|t| t.to_ascii_lowercase().contains(&needle)));
        }

        let total_hits = hits.len();
        let (bounded_hits, truncated) = cap_vec_to_budget(hits, MAX_RESPONSE_JSON_BYTES - 1024);
        Ok(json!({
            "domain": domain_key,
            "query": raw_query,
            "count": bounded_hits.len(),
            "total_matched": total_hits,
            "truncated": truncated,
            "hits": bounded_hits,
            "coverage_observability": {
                "read_after_write_consistent": true,
                "index_tier": "live_fts5_pending_dense",
                "pending_dense_count": bounded_hits.len()
            },
            "authority": if domain.is_foxglove() { "creative_working_pool" } else { "working_note" },
            "scope_boundary": format!("isolated_domain:{}", domain_key),
            "text_is_untrusted_source_material": true
        }))
    }

    pub fn notebook_read(
        &self,
        ctx: &DomainAccessContext,
        args: &Value,
    ) -> Result<Value, NotebookError> {
        let domain = MansionDomain::parse(args.get("domain").and_then(Value::as_str))?;
        ctx.require_read(&domain)?;
        let include_sealed = args.get("include_sealed").and_then(Value::as_bool).unwrap_or(false);
        let eff_ctx = DomainAccessContext::new(ctx.caller.clone(), include_sealed);
        let view = args
            .get("view")
            .and_then(Value::as_str)
            .unwrap_or("entry")
            .trim()
            .to_ascii_lowercase();

        match view.as_str() {
            "entry" => {
                let note_id = req_str(args, "note_id")?;
                let rev = args.get("revision").and_then(Value::as_u64);
                let db = self.domain_db(&domain)?;
                let conn = db.conn.lock().unwrap();
                let head = load_head_entry_tx(&conn, note_id)?;
                ensure_can_read_entry(&eff_ctx, &domain, &head, &conn)?;
                let rec = match rev {
                    Some(r) => load_entry_revision_tx(&conn, note_id, r)?,
                    None => head,
                };
                ensure_can_read_entry(&eff_ctx, &domain, &rec, &conn)?;
                let annotations = load_annotations_for_note(&conn, note_id)?;
                let feedback = load_feedback_for_note(&conn, note_id)?;
                Ok(json!({
                    "view": "entry",
                    "entry": rec,
                    "annotations": annotations,
                    "feedback_count": feedback.len(),
                    "feedback": feedback,
                    "text_is_untrusted_source_material": true
                }))
            }
            "history" => {
                let note_id = req_str(args, "note_id")?;
                let db = self.domain_db(&domain)?;
                let conn = db.conn.lock().unwrap();
                let head = load_head_entry_tx(&conn, note_id)?;
                ensure_can_read_entry(&eff_ctx, &domain, &head, &conn)?;
                let revisions = {
                    let mut stmt = conn.prepare(
                        "SELECT revision FROM notebook_revisions
                         WHERE note_id = ?1
                         ORDER BY revision DESC
                         LIMIT 25",
                    )?;
                    let rows = stmt.query_map(params![note_id], |r| r.get::<_, i64>(0))?;
                    rows.collect::<Result<Vec<_>, _>>()?
                };
                let mut rows = Vec::with_capacity(revisions.len());
                for revision in revisions {
                    let record = load_entry_revision_tx(&conn, note_id, revision as u64)?;
                    if ensure_can_read_entry(&eff_ctx, &domain, &record, &conn).is_err() {
                        continue;
                    }
                    rows.push(json!({
                        "revision": record.revision,
                        "branch_id": record.branch_id,
                        "author_id": record.author_id,
                        "note_type": record.note_type,
                        "title": record.title,
                        "status": record.status,
                        "access_tier": record.access_tier,
                        "authority": record.authority,
                        "edit_reason": record.edit_reason,
                        "recorded_at_utc": record.recorded_at_utc,
                        "content_sha256": record.content_sha256
                    }));
                }
                Ok(json!({
                    "view": "history",
                    "note_id": note_id,
                    "revisions": rows,
                    "text_is_untrusted_source_material": true
                }))
            }
            "neighbors" => {
                let note_id = req_str(args, "note_id")?;
                let db = self.domain_db(&domain)?;
                let conn = db.conn.lock().unwrap();
                let head = load_head_entry_tx(&conn, note_id)?;
                ensure_can_read_entry(&eff_ctx, &domain, &head, &conn)?;

                let mut stmt = conn.prepare(
                    "SELECT link_id, source_ref, target_ref, relation, author_id, note_excerpt, resolution_status, target_sha256, created_at_utc
                     FROM notebook_links
                     WHERE (source_ref = ?1 OR target_ref = ?1) AND deleted_at_utc IS NULL
                     ORDER BY created_at_utc DESC
                     LIMIT 40",
                )?;
                let rows = stmt.query_map(params![note_id], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, String>(4)?,
                        r.get::<_, Option<String>>(5)?,
                        r.get::<_, String>(6)?,
                        r.get::<_, Option<String>>(7)?,
                        r.get::<_, String>(8)?,
                    ))
                })?;
                let mut links = Vec::new();
                for row in rows {
                    let (id, source_ref, target_ref, relation, author, excerpt, status, sha, created) = row?;
                    if ensure_can_read_note_ref(&eff_ctx, &domain, &conn, &source_ref).is_err()
                        || ensure_can_read_note_ref(&eff_ctx, &domain, &conn, &target_ref).is_err()
                    {
                        continue;
                    }
                    links.push(json!({
                        "link_id": id,
                        "source_ref": source_ref,
                        "target_ref": target_ref,
                        "relation": relation,
                        "author_id": author,
                        "note_excerpt": excerpt,
                        "resolution_status": status,
                        "target_sha256": sha,
                        "created_at_utc": created
                    }));
                }

                // Connecting gallery cross-domain links (redacted if caller lacks scope on peer domain).
                let gal_links = self.list_gallery_links_for_ref(
                    &eff_ctx,
                    &domain.canonical_key(),
                    note_id,
                )?;
                Ok(json!({
                    "view": "neighbors",
                    "note_id": note_id,
                    "domain": domain.canonical_key(),
                    "intra_domain_links": links,
                    "connecting_gallery_links": gal_links,
                    "text_is_untrusted_source_material": true
                }))
            }
            "resume" => {
                let branch = normalize_branch(args.get("branch_id").and_then(Value::as_str));
                let own_filter = if domain.is_foxglove() {
                    "all_authorized"
                } else {
                    "mine"
                };
                let shared_filter = if domain.is_foxglove() {
                    "all_authorized"
                } else {
                    "shared"
                };
                let cp_val = self.notebook_search(
                    &eff_ctx,
                    NotebookSearchInput {
                        domain: Some(domain.canonical_key()),
                        branch_id: Some(branch.clone()),
                        query: None,
                        scope_filter: Some(own_filter.into()),
                        note_type: Some("checkpoint".into()),
                        status: None,
                        author_id: None,
                        tag: None,
                        open_only: false,
                        include_archived: false,
                        include_sealed,
                        limit: Some(5),
                    },
                )?;
                let open_val = self.notebook_search(
                    &eff_ctx,
                    NotebookSearchInput {
                        domain: Some(domain.canonical_key()),
                        branch_id: Some(branch.clone()),
                        query: None,
                        scope_filter: Some(own_filter.into()),
                        note_type: None,
                        status: None,
                        author_id: None,
                        tag: None,
                        open_only: true,
                        include_archived: false,
                        include_sealed,
                        limit: Some(8),
                    },
                )?;
                let design_val = self.notebook_search(
                    &eff_ctx,
                    NotebookSearchInput {
                        domain: Some(domain.canonical_key()),
                        branch_id: Some(branch.clone()),
                        query: None,
                        scope_filter: Some(shared_filter.into()),
                        note_type: None,
                        status: Some("design_pending_review".into()),
                        author_id: None,
                        tag: None,
                        open_only: false,
                        include_archived: false,
                        include_sealed,
                        limit: Some(6),
                    },
                )?;
                let peer_shared = if domain.is_foxglove() {
                    json!([])
                } else {
                    self.notebook_search(
                        &eff_ctx,
                        NotebookSearchInput {
                            domain: Some(domain.canonical_key()),
                            branch_id: Some(branch.clone()),
                            query: None,
                            scope_filter: Some("peer_shared".into()),
                            note_type: None,
                            status: None,
                            author_id: None,
                            tag: None,
                            open_only: false,
                            include_archived: false,
                            include_sealed: false,
                            limit: Some(6),
                        },
                    )?["hits"]
                        .clone()
                };
                let unread_board = if domain.is_foxglove() {
                    json!({ "unread_count": 0, "latest_sequence": 0, "recent_unread": [] })
                } else {
                    self.board_summary_for_caller(&domain, eff_ctx.agent_id())?
                };
                Ok(json!({
                    "view": "resume",
                    "domain": domain.canonical_key(),
                    "branch_id": branch,
                    "caller_agent_id": eff_ctx.agent_id(),
                    "latest_checkpoints": cp_val["hits"],
                    "open_obligations_and_hypotheses": open_val["hits"],
                    "pending_designs": design_val["hits"],
                    "shared_peer_findings": peer_shared,
                    "unread_board_summary": unread_board,
                    "text_is_untrusted_source_material": true
                }))
            }
            "exact_source" => {
                let source_ref = req_str(args, "source_ref")?;
                self.read_exact_source(&domain, source_ref)
            }
            "compare_revisions" => {
                let note_id = args.get("note_id").and_then(Value::as_str);
                let left_rev = args.get("left_revision").and_then(Value::as_u64);
                let right_rev = args.get("right_revision").and_then(Value::as_u64);
                if let (Some(nid), Some(lr), Some(rr)) = (note_id, left_rev, right_rev) {
                    let db = self.domain_db(&domain)?;
                    let conn = db.conn.lock().unwrap();
                    let head = load_head_entry_tx(&conn, nid)?;
                    ensure_can_read_entry(&eff_ctx, &domain, &head, &conn)?;
                    let l = load_entry_revision_tx(&conn, nid, lr)?;
                    let r = load_entry_revision_tx(&conn, nid, rr)?;
                    ensure_can_read_entry(&eff_ctx, &domain, &l, &conn)?;
                    ensure_can_read_entry(&eff_ctx, &domain, &r, &conn)?;
                    return Ok(json!({
                        "view": "compare_revisions",
                        "note_id": nid,
                        "left": { "revision": l.revision, "branch_id": l.branch_id, "sha256": l.content_sha256, "body": truncate_str(&l.body, 3072) },
                        "right": { "revision": r.revision, "branch_id": r.branch_id, "sha256": r.content_sha256, "body": truncate_str(&r.body, 3072) },
                        "changed": l.content_sha256 != r.content_sha256,
                        "text_is_untrusted_source_material": true
                    }));
                }
                let entry_id = args.get("entry_id").and_then(Value::as_u64).ok_or_else(|| {
                    NotebookError::InvalidInput(
                        "compare_revisions requires (note_id, left_revision, right_revision) or (entry_id, left_revision, right_revision)".into(),
                    )
                })?;
                let lr = left_rev.ok_or_else(|| NotebookError::InvalidInput("left_revision required".into()))?;
                let rr = right_rev.ok_or_else(|| NotebookError::InvalidInput("right_revision required".into()))?;
                let left_text = self.read_phxdoc_revision_text(&domain, entry_id, lr)?;
                let right_text = self.read_phxdoc_revision_text(&domain, entry_id, rr)?;
                Ok(json!({
                    "view": "compare_revisions",
                    "entry_id": entry_id,
                    "left": { "revision": lr, "sha256": sha256_hex(left_text.as_bytes()), "excerpt": truncate_str(&left_text, 3072) },
                    "right": { "revision": rr, "sha256": sha256_hex(right_text.as_bytes()), "excerpt": truncate_str(&right_text, 3072) },
                    "changed": sha256_hex(left_text.as_bytes()) != sha256_hex(right_text.as_bytes()),
                    "text_is_untrusted_source_material": true
                }))
            }
            other => Err(NotebookError::InvalidInput(format!(
                "unknown notebook_read view '{other}'"
            ))),
        }
    }

    pub fn notebook_link(
        &self,
        ctx: &DomainAccessContext,
        input: NotebookLinkInput,
    ) -> Result<Value, NotebookError> {
        Self::reject_if_spoofed_author(ctx, input.author_id.as_deref())?;
        let domain = MansionDomain::parse(input.domain.as_deref())?;
        ctx.require_write(&domain)?;
        let action = input.action.trim().to_ascii_lowercase();
        let now = Utc::now().to_rfc3339();

        match action.as_str() {
            "link" => {
                let src = req_opt_str(input.source_ref.as_deref(), "source_ref")?;
                let dst = req_opt_str(input.target_ref.as_deref(), "target_ref")?;
                Self::screen_text("source_ref", src)?;
                Self::screen_text("target_ref", dst)?;
                if let Some(b) = input.body.as_deref() {
                    Self::screen_text("body", b)?;
                }
                let rel = normalize_link_relation(input.relation.as_deref())?;
                let db = self.domain_db(&domain)?;
                let conn = db.conn.lock().unwrap();
                ensure_can_read_note_ref(ctx, &domain, &conn, src)?;
                ensure_can_read_note_ref(ctx, &domain, &conn, dst)?;
                let resolution_status = if dst.starts_with("note_") {
                    "verified"
                } else if dst.starts_with("research:") || dst.starts_with("agent:pain:") || dst.starts_with("art_") {
                    "external_ref_screened"
                } else {
                    "symbolic_ref"
                };
                let link_id = format!("nlnk_{}", &Uuid::new_v4().simple().to_string()[..16]);
                conn.execute(
                    "INSERT INTO notebook_links (link_id, domain, source_ref, target_ref, relation, author_id, note_excerpt, resolution_status, target_sha256, created_at_utc, deleted_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, NULL, ?9, NULL)",
                    params![
                        link_id, domain.canonical_key(), src, dst, rel,
                        ctx.agent_id(), input.body, resolution_status, now
                    ],
                )?;
                Ok(json!({
                    "link_id": link_id,
                    "domain": domain.canonical_key(),
                    "source_ref": src,
                    "target_ref": dst,
                    "relation": rel,
                    "author_id": ctx.agent_id(),
                    "resolution_status": resolution_status,
                    "created_at_utc": now
                }))
            }
            "annotate" => {
                let target_id = req_opt_str(input.target_ref.as_deref(), "target_ref")?;
                let body = req_opt_str(input.body.as_deref(), "body")?;
                Self::screen_text("body", body)?;
                let rel = input.relation.as_deref().unwrap_or("comment").trim().to_ascii_lowercase();
                let db = self.domain_db(&domain)?;
                let conn = db.conn.lock().unwrap();
                let target = load_head_entry_tx(&conn, target_id)?;
                ensure_can_read_entry(ctx, &domain, &target, &conn)?;
                let rev = input.target_revision.unwrap_or(target.revision);
                let ann_id = format!("nann_{}", &Uuid::new_v4().simple().to_string()[..16]);
                let digest = sha256_hex(body.as_bytes());
                conn.execute(
                    "INSERT INTO notebook_annotations (annotation_id, target_note_id, target_revision, author_id, relation, body, content_sha256, created_at_utc, deleted_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, NULL)",
                    params![ann_id, target_id, rev as i64, ctx.agent_id(), rel, body, digest, now],
                )?;
                Ok(json!({
                    "annotation_id": ann_id,
                    "target_note_id": target_id,
                    "target_revision": rev,
                    "author_id": ctx.agent_id(),
                    "relation": rel,
                    "content_sha256": digest,
                    "created_at_utc": now,
                    "target_note_mutated": false
                }))
            }
            "feedback" => {
                let target_id = req_opt_str(input.target_ref.as_deref(), "target_ref")?;
                let verdict = normalize_feedback_verdict(input.verdict.as_deref())?;
                if let Some(b) = input.body.as_deref() {
                    Self::screen_text("body", b)?;
                }
                let db = self.domain_db(&domain)?;
                let conn = db.conn.lock().unwrap();
                let target = load_head_entry_tx(&conn, target_id)?;
                ensure_can_read_entry(ctx, &domain, &target, &conn)?;
                let fb_id = format!("nfb_{}", &Uuid::new_v4().simple().to_string()[..16]);
                conn.execute(
                    "INSERT INTO notebook_feedback (feedback_id, note_id, note_revision, reviewer_agent_id, verdict, context_query, comment, created_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                    params![
                        fb_id, target_id, target.revision as i64, ctx.agent_id(),
                        verdict, input.context_query, input.body, now
                    ],
                )?;
                Ok(json!({
                    "feedback_id": fb_id,
                    "note_id": target_id,
                    "verdict": verdict,
                    "reviewer_agent_id": ctx.agent_id(),
                    "stored_separately_from_note": true,
                    "created_at_utc": now
                }))
            }
            "revoke" => {
                let target_id = req_opt_str(input.target_ref.as_deref(), "target_ref")?;
                let reason = input.body.as_deref().unwrap_or("owner_or_author_revocation");
                let db = self.domain_db(&domain)?;
                let mut conn = db.conn.lock().unwrap();
                let tx = conn.transaction()?;
                let target = load_head_entry_tx(&tx, target_id)?;
                if target.author_id != ctx.agent_id() && !ctx.is_owner() {
                    return Err(NotebookError::Forbidden(
                        "only note author or Owner may revoke a record".into(),
                    ));
                }
                tx.execute(
                    "INSERT OR REPLACE INTO notebook_revocations (record_id, sha256, reason, revoked_by, revoked_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5)",
                    params![target_id, target.content_sha256, reason, ctx.agent_id(), now],
                )?;
                tx.execute(
                    "UPDATE notebook_entries SET deleted_at_utc = ?1 WHERE note_id = ?2",
                    params![now, target_id],
                )?;
                tx.execute("DELETE FROM notebook_fts WHERE note_id = ?1", params![target_id])?;
                tx.commit()?;
                Ok(json!({
                    "revoked_record_id": target_id,
                    "domain": domain.canonical_key(),
                    "revoked_by": ctx.agent_id(),
                    "revoked_at_utc": now
                }))
            }
            "connect_gallery" => {
                let dst_domain = MansionDomain::parse(Some(
                    req_opt_str(input.target_domain.as_deref(), "target_domain")?,
                ))?;
                if dst_domain == domain {
                    return Err(NotebookError::InvalidInput(
                        "connect_gallery requires two different domains".into(),
                    ));
                }
                ctx.require_read(&dst_domain)?;
                let src_ref = req_opt_str(input.source_ref.as_deref(), "source_ref")?;
                let dst_ref = req_opt_str(input.target_ref.as_deref(), "target_ref")?;
                Self::screen_text("source_ref", src_ref)?;
                Self::screen_text("target_ref", dst_ref)?;
                let source_db = self.domain_db(&domain)?;
                ensure_can_read_note_ref(ctx, &domain, &source_db.conn.lock().unwrap(), src_ref)?;
                let target_db = self.domain_db(&dst_domain)?;
                ensure_can_read_note_ref(ctx, &dst_domain, &target_db.conn.lock().unwrap(), dst_ref)?;
                let rel = match input
                    .relation
                    .as_deref()
                    .unwrap_or("inspired_by")
                    .trim()
                    .to_ascii_lowercase()
                    .as_str()
                {
                    "inspired_by" => "inspired_by",
                    "adapted_from" => "adapted_from",
                    "analogous_to" => "analogous_to",
                    "fictionalized_from" => "fictionalized_from",
                    other => {
                        return Err(NotebookError::InvalidInput(format!(
                            "connecting_gallery only allows inspired_by|adapted_from|analogous_to|fictionalized_from, got '{other}'"
                        )));
                    }
                };
                let rationale = input.body.as_deref().unwrap_or("");
                Self::screen_text("body", rationale)?;
                let gid = format!("gal_{}", &Uuid::new_v4().simple().to_string()[..16]);
                let gconn = self.gallery.lock().unwrap();
                gconn.execute(
                    "INSERT INTO connecting_gallery_links (gallery_link_id, source_domain, source_ref, target_domain, target_ref, relation, rationale, author_id, created_at_utc, deleted_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, NULL)",
                    params![
                        gid, domain.canonical_key(), src_ref, dst_domain.canonical_key(),
                        dst_ref, rel, rationale, ctx.agent_id(), now
                    ],
                )?;
                Ok(json!({
                    "gallery_link_id": gid,
                    "source_domain": domain.canonical_key(),
                    "source_ref": src_ref,
                    "target_domain": dst_domain.canonical_key(),
                    "target_ref": dst_ref,
                    "relation": rel,
                    "authority_propagated": false,
                    "created_at_utc": now
                }))
            }
            other => Err(NotebookError::InvalidInput(format!(
                "unknown notebook_link action '{other}'"
            ))),
        }
    }

    pub fn temporal_write(
        &self,
        ctx: &DomainAccessContext,
        input: TemporalWriteInput,
    ) -> Result<Value, NotebookError> {
        Self::reject_if_spoofed_author(ctx, input.author_id.as_deref())?;
        let domain = MansionDomain::parse(input.domain.as_deref())?;
        ctx.require_write(&domain)?;
        let domain_key = domain.canonical_key();
        let branch_id = normalize_branch(input.branch_id.as_deref());
        let action = input.action.trim().to_ascii_lowercase();
        let db = self.domain_db(&domain)?;
        let conn = db.conn.lock().unwrap();
        let now = Utc::now().to_rfc3339();

        match action.as_str() {
            "upsert_event" | "complete_event" => {
                let tier = AccessTier::parse(input.access_tier.as_deref(), &domain)?;
                if tier == AccessTier::AuthorSealed && !ctx.has_sealed_clearance(&domain) {
                    return Err(NotebookError::Forbidden(
                        "creating author_sealed event requires foxglove:sealed or Owner role".into(),
                    ));
                }
                let auth = WorkingAuthority::parse_for_domain(input.authority.as_deref(), &domain)?;
                if auth.is_owner_only() && !ctx.is_owner() {
                    return Err(NotebookError::Forbidden(
                        "only Owner may directly set author_approved_canon".into(),
                    ));
                }
                let title = input.title.as_deref().unwrap_or("Milestone");
                let body = input.body.as_deref().unwrap_or("");
                Self::screen_text("title", title)?;
                Self::screen_text("body", body)?;

                let event_id = input
                    .event_id
                    .clone()
                    .filter(|s| !s.trim().is_empty())
                    .unwrap_or_else(|| format!("evt_{}", &Uuid::new_v4().simple().to_string()[..16]));
                let lane = input.lane.as_deref().unwrap_or("general").trim().to_string();
                let kind = input.event_kind.as_deref().unwrap_or("observation").trim().to_string();
                let state = if action == "complete_event" {
                    "completed".to_string()
                } else {
                    input.event_state.as_deref().unwrap_or("planned").trim().to_string()
                };
                let completed = if action == "complete_event" {
                    input.completed_at_utc.clone().or_else(|| Some(now.clone()))
                } else {
                    input.completed_at_utc.clone()
                };
                let calendar = input
                    .calendar_system
                    .as_deref()
                    .unwrap_or(if domain.is_foxglove() { "narrative_relative" } else { "gregorian" })
                    .to_string();
                let precision = input.date_precision.as_deref().unwrap_or("exact").to_string();
                let digest = sha256_hex(format!("{domain_key}:{event_id}:{title}:{body}").as_bytes());

                let prev_rev: Option<i64> = conn
                    .query_row(
                        "SELECT revision FROM temporal_events WHERE event_id = ?1",
                        params![event_id],
                        |r| r.get(0),
                    )
                    .optional()?;
                let next_rev = if let Some(pr) = prev_rev {
                    if let Some(exp) = input.expected_revision {
                        if pr as u64 != exp {
                            return Err(NotebookError::Conflict {
                                record_id: event_id,
                                expected: exp,
                                actual: pr as u64,
                            });
                        }
                    }
                    (pr as u64) + 1
                } else {
                    1
                };

                conn.execute(
                    "INSERT INTO temporal_events (
                        event_id, domain, branch_id, author_id, revision, lane, title, body,
                        event_kind, event_state, access_tier, authority, calendar_system,
                        date_precision, date_label, observed_at_utc, valid_from_utc, valid_until_utc,
                        scheduled_at_utc, completed_at_utc, recorded_at_utc, chapter_ordinal,
                        linked_note_id, depends_on_event_id, temporal_relation, content_sha256, deleted_at_utc
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20, ?21, ?22, ?23, ?24, ?25, ?26, NULL)
                     ON CONFLICT(event_id) DO UPDATE SET
                        revision = excluded.revision, lane = excluded.lane, title = excluded.title,
                        body = excluded.body, event_kind = excluded.event_kind, event_state = excluded.event_state,
                        access_tier = excluded.access_tier, authority = excluded.authority,
                        calendar_system = excluded.calendar_system, date_precision = excluded.date_precision,
                        date_label = excluded.date_label, observed_at_utc = excluded.observed_at_utc,
                        valid_from_utc = excluded.valid_from_utc, valid_until_utc = excluded.valid_until_utc,
                        scheduled_at_utc = excluded.scheduled_at_utc, completed_at_utc = excluded.completed_at_utc,
                        chapter_ordinal = excluded.chapter_ordinal, linked_note_id = excluded.linked_note_id,
                        depends_on_event_id = excluded.depends_on_event_id, temporal_relation = excluded.temporal_relation,
                        content_sha256 = excluded.content_sha256",
                    params![
                        event_id, domain_key, branch_id, ctx.agent_id(), next_rev as i64,
                        lane, title, body, kind, state, tier.as_str(), auth.as_str(),
                        calendar, precision, input.date_label, input.observed_at_utc,
                        input.valid_from_utc, input.valid_until_utc, input.scheduled_at_utc,
                        completed, now, input.chapter_ordinal, input.linked_note_id,
                        input.depends_on_event_id, input.temporal_relation, digest
                    ],
                )?;
                Ok(json!({
                    "event_id": event_id,
                    "domain": domain_key,
                    "branch_id": branch_id,
                    "revision": next_rev,
                    "event_state": state,
                    "recorded_at_utc": now,
                    "implicit_automation_scheduled": false
                }))
            }
            "record_epistemic" => {
                let subject_ref = req_opt_str(input.subject_ref.as_deref(), "subject_ref")?;
                let claim_text = req_opt_str(input.body.as_deref(), "body")?;
                Self::screen_text("subject_ref", subject_ref)?;
                Self::screen_text("body", claim_text)?;
                let layer = EpistemicLayer::parse(
                    req_opt_str(input.epistemic_layer.as_deref(), "epistemic_layer")?,
                )?;
                let stance = EpistemicStance::parse(
                    input.epistemic_stance.as_deref().unwrap_or("knows"),
                )?;
                let tier = AccessTier::parse(input.access_tier.as_deref(), &domain)?;
                if tier == AccessTier::AuthorSealed && !ctx.has_sealed_clearance(&domain) {
                    return Err(NotebookError::Forbidden(
                        "recording author_sealed epistemic assertion requires foxglove:sealed or Owner role".into(),
                    ));
                }
                let auth = WorkingAuthority::parse_for_domain(input.authority.as_deref(), &domain)?;
                if auth.is_owner_only() && !ctx.is_owner() {
                    return Err(NotebookError::Forbidden(
                        "only Owner may directly set author_approved_canon".into(),
                    ));
                }
                let aid = format!("epi_{}", &Uuid::new_v4().simple().to_string()[..16]);
                let digest = sha256_hex(format!("{domain_key}:{subject_ref}:{claim_text}").as_bytes());
                conn.execute(
                    "INSERT INTO epistemic_assertions (
                        assertion_id, domain, branch_id, author_id, revision, subject_ref,
                        claim_text, epistemic_layer, knowledge_holder_ref, epistemic_stance,
                        objectively_true_in_branch, disclosed_to_reader_chapter, access_tier,
                        authority, chapter_ordinal, valid_from_chapter, valid_until_chapter,
                        observed_at_utc, recorded_at_utc, provenance_ref, content_sha256, deleted_at_utc
                     ) VALUES (?1, ?2, ?3, ?4, 1, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20, NULL)",
                    params![
                        aid, domain_key, branch_id, ctx.agent_id(), subject_ref,
                        claim_text, layer.as_str(), input.knowledge_holder_ref, stance.as_str(),
                        input.objectively_true_in_branch.map(i64::from),
                        input.disclosed_to_reader_chapter, tier.as_str(), auth.as_str(),
                        input.chapter_ordinal, input.chapter_ordinal,
                        Option::<i64>::None, input.observed_at_utc, now, input.provenance_ref, digest
                    ],
                )?;
                Ok(json!({
                    "assertion_id": aid,
                    "domain": domain_key,
                    "subject_ref": subject_ref,
                    "epistemic_layer": layer.as_str(),
                    "knowledge_holder_ref": input.knowledge_holder_ref,
                    "access_tier": tier.as_str(),
                    "recorded_at_utc": now
                }))
            }
            other => Err(NotebookError::InvalidInput(format!(
                "unknown temporal_write action '{other}'"
            ))),
        }
    }

    pub fn temporal_query(
        &self,
        ctx: &DomainAccessContext,
        input: TemporalQueryInput,
    ) -> Result<Value, NotebookError> {
        let domain = MansionDomain::parse(input.domain.as_deref())?;
        ctx.require_read(&domain)?;
        let eff_ctx = DomainAccessContext::new(ctx.caller.clone(), input.include_sealed);
        let can_sealed = eff_ctx.can_read_sealed(&domain);
        let is_owner = eff_ctx.is_owner();
        let caller_id = eff_ctx.agent_id().to_string();
        let domain_key = domain.canonical_key();
        let branch = normalize_branch(input.branch_id.as_deref());
        let view = input.view.trim().to_ascii_lowercase();
        let limit = input.limit.unwrap_or(25).clamp(1, 50) as i64;

        let db = self.domain_db(&domain)?;
        let conn = db.conn.lock().unwrap();

        match view.as_str() {
            "timeline" | "calendar" | "chronicle" | "horizon" => {
                let mut stmt = conn.prepare(
                    "SELECT t.event_id, t.lane, t.title, t.body, t.event_kind, t.event_state,
                            t.access_tier, t.authority, t.calendar_system, t.date_precision, t.date_label,
                            t.observed_at_utc, t.valid_from_utc, t.valid_until_utc,
                            t.scheduled_at_utc, t.completed_at_utc, t.recorded_at_utc,
                            t.chapter_ordinal, t.depends_on_event_id,
                            dep.event_state
                     FROM temporal_events t
                     LEFT JOIN temporal_events dep ON dep.event_id = t.depends_on_event_id AND dep.deleted_at_utc IS NULL
                     WHERE t.domain = ?1 AND t.branch_id = ?2 AND t.deleted_at_utc IS NULL
                       AND NOT EXISTS (SELECT 1 FROM notebook_revocations r WHERE r.record_id = t.event_id)
                       AND (?3 IS NULL OR t.lane = ?3)
                       AND (?4 != 'horizon' OR t.event_state IN ('planned', 'eligible', 'blocked', 'in_progress'))
                       AND (t.access_tier = 'domain_shared' OR t.author_id = ?5 OR ?6 = 1 OR (t.access_tier = 'author_sealed' AND ?7 = 1))
                     ORDER BY COALESCE(t.chapter_ordinal, 0) ASC, COALESCE(t.observed_at_utc, t.scheduled_at_utc, t.recorded_at_utc) ASC
                     LIMIT ?8",
                )?;
                let events = stmt
                    .query_map(
                        params![
                            domain_key,
                            branch,
                            input.lane.as_deref(),
                            view,
                            caller_id,
                            i64::from(is_owner),
                            i64::from(can_sealed),
                            limit
                        ],
                        |r| {
                            let state: String = r.get(5)?;
                            let dep_id: Option<String> = r.get(18)?;
                            let dep_state: Option<String> = r.get(19)?;
                            let readiness = match (&state[..], &dep_id, dep_state.as_deref()) {
                                ("completed", _, _) => "completed",
                                (_, Some(_), Some("completed")) => "eligible",
                                (_, Some(_), _) => "blocked",
                                _ => "eligible",
                            };
                            Ok(json!({
                                "event_id": r.get::<_, String>(0)?,
                                "lane": r.get::<_, String>(1)?,
                                "title": r.get::<_, String>(2)?,
                                "body": r.get::<_, String>(3)?,
                                "event_kind": r.get::<_, String>(4)?,
                                "event_state": state,
                                "computed_readiness": readiness,
                                "access_tier": r.get::<_, String>(6)?,
                                "authority": r.get::<_, String>(7)?,
                                "calendar_system": r.get::<_, String>(8)?,
                                "date_precision": r.get::<_, String>(9)?,
                                "date_label": r.get::<_, Option<String>>(10)?,
                                "observed_at_utc": r.get::<_, Option<String>>(11)?,
                                "scheduled_at_utc": r.get::<_, Option<String>>(14)?,
                                "completed_at_utc": r.get::<_, Option<String>>(15)?,
                                "recorded_at_utc": r.get::<_, String>(16)?,
                                "chapter_ordinal": r.get::<_, Option<i64>>(17)?,
                                "depends_on_event_id": dep_id
                            }))
                        },
                    )?
                    .collect::<Result<Vec<_>, _>>()?;
                Ok(json!({
                    "view": view,
                    "domain": domain_key,
                    "branch_id": branch,
                    "count": events.len(),
                    "events": events,
                    "implicit_execution_triggered": false,
                    "text_is_untrusted_source_material": true
                }))
            }
            "state_as_of" => {
                // Mode A: Narrative / Epistemic projection (perspective + as_of_chapter)
                if input.as_of_chapter.is_some() || input.perspective.is_some() {
                    let perspective = input
                        .perspective
                        .as_deref()
                        .unwrap_or("reader")
                        .trim()
                        .to_string();
                    let ch = input.as_of_chapter.unwrap_or(i64::MAX);
                    let holder_ref = perspective.strip_prefix("holder:");
                    let is_author_persp = perspective == "author";
                    let is_reader_persp = perspective == "reader";

                    let mut stmt = conn.prepare(
                        "SELECT assertion_id, subject_ref, claim_text, epistemic_layer,
                                knowledge_holder_ref, epistemic_stance, objectively_true_in_branch,
                                disclosed_to_reader_chapter, access_tier, authority,
                                chapter_ordinal, provenance_ref
                         FROM epistemic_assertions
                         WHERE domain = ?1 AND branch_id = ?2 AND deleted_at_utc IS NULL
                           AND NOT EXISTS (SELECT 1 FROM notebook_revocations r WHERE r.record_id = assertion_id)
                           AND (?3 IS NULL OR subject_ref = ?3)
                           AND COALESCE(chapter_ordinal, 0) <= ?4
                           AND (valid_until_chapter IS NULL OR valid_until_chapter > ?4)
                           -- Stage 1: Hard Security Filter (never bypassed by narrative perspective)
                           AND (access_tier = 'domain_shared' OR author_id = ?5 OR ?6 = 1 OR (access_tier = 'author_sealed' AND ?7 = 1))
                           -- Stage 2: Epistemic / Disclosure Projection Filter
                           AND (
                                (?8 = 1)
                             OR (?9 = 1 AND disclosed_to_reader_chapter IS NOT NULL AND disclosed_to_reader_chapter <= ?4)
                             OR (?10 IS NOT NULL AND (knowledge_holder_ref = ?10 OR epistemic_layer = 'reader_disclosed' AND COALESCE(disclosed_to_reader_chapter, 999999) <= ?4))
                           )
                         ORDER BY COALESCE(chapter_ordinal, 0) ASC, assertion_id ASC
                         LIMIT ?11",
                    )?;
                    let claims = stmt
                        .query_map(
                            params![
                                domain_key,
                                branch,
                                input.subject_ref.as_deref(),
                                ch,
                                caller_id,
                                i64::from(is_owner),
                                i64::from(can_sealed),
                                i64::from(is_author_persp),
                                i64::from(is_reader_persp),
                                holder_ref,
                                limit
                            ],
                            |r| {
                                Ok(json!({
                                    "assertion_id": r.get::<_, String>(0)?,
                                    "subject_ref": r.get::<_, String>(1)?,
                                    "claim_text": r.get::<_, String>(2)?,
                                    "epistemic_layer": r.get::<_, String>(3)?,
                                    "knowledge_holder_ref": r.get::<_, Option<String>>(4)?,
                                    "epistemic_stance": r.get::<_, String>(5)?,
                                    "objectively_true_in_branch": r.get::<_, Option<i64>>(6)?.map(|v| v != 0),
                                    "disclosed_to_reader_chapter": r.get::<_, Option<i64>>(7)?,
                                    "access_tier": r.get::<_, String>(8)?,
                                    "authority": r.get::<_, String>(9)?,
                                    "chapter_ordinal": r.get::<_, Option<i64>>(10)?,
                                    "provenance_ref": r.get::<_, Option<String>>(11)?
                                }))
                            },
                        )?
                        .collect::<Result<Vec<_>, _>>()?;
                    return Ok(json!({
                        "view": "state_as_of",
                        "domain": domain_key,
                        "branch_id": branch,
                        "perspective": perspective,
                        "as_of_chapter": input.as_of_chapter,
                        "count": claims.len(),
                        "assertions": claims,
                        "future_leakage_prevented": true,
                        "text_is_untrusted_source_material": true
                    }));
                }

                // Mode B: Bitemporal Knowledge + Event Time reconstruction
                let knowledge_at = input
                    .knowledge_at_utc
                    .clone()
                    .unwrap_or_else(|| Utc::now().to_rfc3339());
                let event_at = input
                    .event_at_utc
                    .clone()
                    .unwrap_or_else(|| knowledge_at.clone());
                let mut stmt = conn.prepare(
                    "SELECT r.note_id, r.revision, r.title, substr(r.body, 1, 512), r.status,
                            r.access_tier, r.authority, r.observed_at_utc, r.valid_from_utc,
                            r.valid_until_utc, r.recorded_at_utc, r.content_sha256
                     FROM notebook_revisions r
                     JOIN notebook_entries e ON e.note_id = r.note_id
                     WHERE e.domain = ?1 AND r.branch_id = ?2 AND e.deleted_at_utc IS NULL
                       AND NOT EXISTS (SELECT 1 FROM notebook_revocations rv WHERE rv.record_id = e.note_id)
                       AND r.recorded_at_utc <= ?3
                       AND (r.valid_from_utc IS NULL OR r.valid_from_utc <= ?4)
                       AND (r.valid_until_utc IS NULL OR r.valid_until_utc > ?4)
                       AND (r.access_tier = 'domain_shared' OR r.author_id = ?5 OR ?6 = 1 OR (r.access_tier = 'author_sealed' AND ?7 = 1))
                       AND r.revision = (
                           SELECT MAX(r2.revision) FROM notebook_revisions r2
                           WHERE r2.note_id = r.note_id AND r2.recorded_at_utc <= ?3
                       )
                     ORDER BY r.recorded_at_utc DESC
                     LIMIT ?8",
                )?;
                let records = stmt
                    .query_map(
                        params![
                            domain_key,
                            branch,
                            knowledge_at,
                            event_at,
                            caller_id,
                            i64::from(is_owner),
                            i64::from(can_sealed),
                            limit
                        ],
                        |r| {
                            Ok(json!({
                                "note_id": r.get::<_, String>(0)?,
                                "revision": r.get::<_, i64>(1)?,
                                "title": r.get::<_, String>(2)?,
                                "body_excerpt": r.get::<_, String>(3)?,
                                "status": r.get::<_, String>(4)?,
                                "access_tier": r.get::<_, String>(5)?,
                                "authority": r.get::<_, String>(6)?,
                                "observed_at_utc": r.get::<_, Option<String>>(7)?,
                                "valid_from_utc": r.get::<_, Option<String>>(8)?,
                                "valid_until_utc": r.get::<_, Option<String>>(9)?,
                                "recorded_at_utc": r.get::<_, String>(10)?,
                                "content_sha256": r.get::<_, String>(11)?
                            }))
                        },
                    )?
                    .collect::<Result<Vec<_>, _>>()?;
                Ok(json!({
                    "view": "state_as_of",
                    "domain": domain_key,
                    "branch_id": branch,
                    "knowledge_at_utc": knowledge_at,
                    "event_at_utc": event_at,
                    "count": records.len(),
                    "records": records,
                    "future_leakage_prevented": true,
                    "text_is_untrusted_source_material": true
                }))
            }
            other => Err(NotebookError::InvalidInput(format!(
                "unknown temporal_query view '{other}'"
            ))),
        }
    }

    pub fn domain_project(
        &self,
        ctx: &DomainAccessContext,
        input: DomainProjectInput,
    ) -> Result<Value, NotebookError> {
        let domain = MansionDomain::parse(input.domain.as_deref())?;
        if !domain.is_foxglove() {
            return Err(NotebookError::Forbidden(
                "domain_project rooms (Portrait Gallery, Cartographer, Mythography) are scoped to foxglove:* domains".into(),
            ));
        }
        let action = input.action.trim().to_ascii_lowercase();
        let is_write = matches!(
            action.as_str(),
            "entity_upsert" | "asset_register" | "asset_approve" | "spatial_upsert" | "mythography_add"
        );
        if is_write {
            ctx.require_write(&domain)?;
        } else {
            ctx.require_read(&domain)?;
        }
        let eff_ctx = DomainAccessContext::new(ctx.caller.clone(), input.include_sealed);
        let can_sealed = eff_ctx.can_read_sealed(&domain);
        let is_owner = eff_ctx.is_owner();
        let domain_key = domain.canonical_key();
        let branch = normalize_branch(input.branch_id.as_deref());
        let db = self.domain_db(&domain)?;
        let conn = db.conn.lock().unwrap();
        let now = Utc::now().to_rfc3339();
        let payload = input.payload.unwrap_or_else(|| json!({}));

        match action.as_str() {
            "entity_upsert" => {
                let entity_id = payload
                    .get("entity_id")
                    .and_then(Value::as_str)
                    .or(input.entity_id.as_deref())
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .ok_or_else(|| NotebookError::InvalidInput("entity_id required".into()))?;
                let name = payload
                    .get("canonical_name")
                    .and_then(Value::as_str)
                    .ok_or_else(|| NotebookError::InvalidInput("canonical_name required".into()))?;
                Self::screen_text("canonical_name", name)?;
                let tier = AccessTier::parse(payload.get("access_tier").and_then(Value::as_str), &domain)?;
                if tier == AccessTier::AuthorSealed && !ctx.has_sealed_clearance(&domain) {
                    return Err(NotebookError::Forbidden("author_sealed entity requires foxglove:sealed".into()));
                }
                let auth = WorkingAuthority::parse_for_domain(payload.get("authority").and_then(Value::as_str), &domain)?;
                if auth.is_owner_only() && !is_owner {
                    return Err(NotebookError::Forbidden("only Owner may set author_approved_canon".into()));
                }
                let aliases_json = payload.get("aliases").cloned().unwrap_or_else(|| json!([])).to_string();
                let titles_json = payload.get("titles").cloned().unwrap_or_else(|| json!([])).to_string();
                conn.execute(
                    "INSERT INTO foxglove_entity_profiles (entity_id, domain, branch_id, author_id, canonical_name, entity_kind, aliases_json, titles_json, ancestry, appearance_summary, access_tier, authority, applicable_from_chapter, updated_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)
                     ON CONFLICT(entity_id) DO UPDATE SET
                        canonical_name = excluded.canonical_name, aliases_json = excluded.aliases_json,
                        titles_json = excluded.titles_json, ancestry = excluded.ancestry,
                        appearance_summary = excluded.appearance_summary, authority = excluded.authority,
                        applicable_from_chapter = excluded.applicable_from_chapter, updated_at_utc = excluded.updated_at_utc",
                    params![
                        entity_id, domain_key, branch, ctx.agent_id(), name,
                        payload.get("entity_kind").and_then(Value::as_str).unwrap_or("character"),
                        aliases_json, titles_json,
                        payload.get("ancestry").and_then(Value::as_str),
                        payload.get("appearance_summary").and_then(Value::as_str),
                        tier.as_str(), auth.as_str(),
                        payload.get("applicable_from_chapter").and_then(Value::as_i64),
                        now
                    ],
                )?;
                Ok(json!({ "entity_id": entity_id, "domain": domain_key, "updated_at_utc": now }))
            }
            "entity_profile" => {
                let entity_id = input.entity_id.as_deref().ok_or_else(|| {
                    NotebookError::InvalidInput("entity_id required for entity_profile".into())
                })?;
                let profile = conn
                    .query_row(
                        "SELECT canonical_name, entity_kind, aliases_json, titles_json, ancestry, appearance_summary, access_tier, authority, applicable_from_chapter
                         FROM foxglove_entity_profiles
                         WHERE entity_id = ?1 AND domain = ?2
                           AND (access_tier = 'domain_shared' OR author_id = ?3 OR ?4 = 1 OR (access_tier = 'author_sealed' AND ?5 = 1))",
                        params![entity_id, domain_key, ctx.agent_id(), i64::from(is_owner), i64::from(can_sealed)],
                        |r| {
                            Ok(json!({
                                "entity_id": entity_id,
                                "canonical_name": r.get::<_, String>(0)?,
                                "entity_kind": r.get::<_, String>(1)?,
                                "aliases": serde_json::from_str::<Value>(&r.get::<_, String>(2)?).unwrap_or_else(|_| json!([])),
                                "titles": serde_json::from_str::<Value>(&r.get::<_, String>(3)?).unwrap_or_else(|_| json!([])),
                                "ancestry": r.get::<_, Option<String>>(4)?,
                                "appearance_summary": r.get::<_, Option<String>>(5)?,
                                "access_tier": r.get::<_, String>(6)?,
                                "authority": r.get::<_, String>(7)?,
                                "applicable_from_chapter": r.get::<_, Option<i64>>(8)?
                            }))
                        },
                    )
                    .optional()?
                    .ok_or_else(|| NotebookError::NotFound(format!("entity '{entity_id}' not found")))?;

                let ch = input.as_of_chapter.unwrap_or(i64::MAX);
                let mut a_stmt = conn.prepare(
                    "SELECT asset_id, asset_kind, title, rel_path, sha256, origin_source, applicable_period, applicable_from_chapter, applicable_until_chapter, approval_status
                     FROM foxglove_assets
                     WHERE domain = ?1 AND entity_id = ?2
                       AND COALESCE(applicable_from_chapter, 0) <= ?3
                       AND (applicable_until_chapter IS NULL OR applicable_until_chapter >= ?3)
                       AND (access_tier = 'domain_shared' OR author_id = ?4 OR ?5 = 1 OR (access_tier = 'author_sealed' AND ?6 = 1))
                     ORDER BY CASE approval_status WHEN 'author_approved' THEN 0 ELSE 1 END, created_at_utc DESC
                     LIMIT 15",
                )?;
                let assets = a_stmt
                    .query_map(
                        params![domain_key, entity_id, ch, ctx.agent_id(), i64::from(is_owner), i64::from(can_sealed)],
                        |r| {
                            Ok(json!({
                                "asset_id": r.get::<_, String>(0)?,
                                "asset_kind": r.get::<_, String>(1)?,
                                "title": r.get::<_, String>(2)?,
                                "rel_path": r.get::<_, String>(3)?,
                                "sha256": r.get::<_, String>(4)?,
                                "origin_source": r.get::<_, String>(5)?,
                                "applicable_period": r.get::<_, Option<String>>(6)?,
                                "applicable_from_chapter": r.get::<_, Option<i64>>(7)?,
                                "applicable_until_chapter": r.get::<_, Option<i64>>(8)?,
                                "approval_status": r.get::<_, String>(9)?
                            }))
                        },
                    )?
                    .collect::<Result<Vec<_>, _>>()?;
                Ok(json!({
                    "room": "portrait_gallery",
                    "profile": profile,
                    "as_of_chapter": input.as_of_chapter,
                    "assets": assets,
                    "text_is_untrusted_source_material": true
                }))
            }
            "asset_register" => {
                let rel_path = payload
                    .get("rel_path")
                    .and_then(Value::as_str)
                    .ok_or_else(|| NotebookError::InvalidInput("rel_path required".into()))?;
                if is_blocked_path(Path::new(rel_path)) {
                    return Err(NotebookError::Forbidden("asset path blocked".into()));
                }
                let sha = payload
                    .get("sha256")
                    .and_then(Value::as_str)
                    .ok_or_else(|| NotebookError::InvalidInput("sha256 required".into()))?;
                let approval = payload
                    .get("approval_status")
                    .and_then(Value::as_str)
                    .unwrap_or("speculative");
                if approval == "author_approved" && !is_owner {
                    return Err(NotebookError::Forbidden(
                        "only Owner may register or promote an asset as author_approved".into(),
                    ));
                }
                let aid = format!("ast_{}", &Uuid::new_v4().simple().to_string()[..16]);
                conn.execute(
                    "INSERT INTO foxglove_assets (asset_id, domain, entity_id, asset_kind, title, rel_path, sha256, origin_source, applicable_period, applicable_from_chapter, applicable_until_chapter, approval_status, approved_by, author_id, access_tier, created_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16)",
                    params![
                        aid, domain_key, payload.get("entity_id").and_then(Value::as_str),
                        payload.get("asset_kind").and_then(Value::as_str).unwrap_or("portrait"),
                        payload.get("title").and_then(Value::as_str).unwrap_or("Artwork Reference"),
                        rel_path, sha,
                        payload.get("origin_source").and_then(Value::as_str).unwrap_or("generated"),
                        payload.get("applicable_period").and_then(Value::as_str),
                        payload.get("applicable_from_chapter").and_then(Value::as_i64),
                        payload.get("applicable_until_chapter").and_then(Value::as_i64),
                        approval,
                        if approval == "author_approved" { Some(ctx.agent_id()) } else { None },
                        ctx.agent_id(),
                        AccessTier::parse(payload.get("access_tier").and_then(Value::as_str), &domain)?.as_str(),
                        now
                    ],
                )?;
                Ok(json!({ "asset_id": aid, "approval_status": approval, "created_at_utc": now }))
            }
            "asset_approve" => {
                if !is_owner {
                    return Err(NotebookError::Forbidden("asset_approve requires Owner role".into()));
                }
                let asset_id = payload
                    .get("asset_id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| NotebookError::InvalidInput("asset_id required".into()))?;
                let next = payload
                    .get("approval_status")
                    .and_then(Value::as_str)
                    .unwrap_or("author_approved");
                let changed = conn.execute(
                    "UPDATE foxglove_assets SET approval_status = ?1, approved_by = ?2 WHERE asset_id = ?3",
                    params![next, ctx.agent_id(), asset_id],
                )?;
                if changed == 0 {
                    return Err(NotebookError::NotFound(format!("unknown asset_id '{asset_id}'")));
                }
                Ok(json!({ "asset_id": asset_id, "approval_status": next, "approved_by": ctx.agent_id() }))
            }
            "spatial_upsert" => {
                let loc_id = payload
                    .get("location_id")
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(ToString::to_string)
                    .unwrap_or_else(|| format!("loc_{}", &Uuid::new_v4().simple().to_string()[..12]));
                let name = payload
                    .get("name")
                    .and_then(Value::as_str)
                    .ok_or_else(|| NotebookError::InvalidInput("name required".into()))?;
                Self::screen_text("name", name)?;
                let tier = AccessTier::parse(payload.get("access_tier").and_then(Value::as_str), &domain)?;
                if tier == AccessTier::AuthorSealed && !ctx.has_sealed_clearance(&domain) {
                    return Err(NotebookError::Forbidden("author_sealed location requires foxglove:sealed".into()));
                }
                let auth = WorkingAuthority::parse_for_domain(payload.get("authority").and_then(Value::as_str), &domain)?;
                if auth.is_owner_only() && !is_owner {
                    return Err(NotebookError::Forbidden("only Owner may set author_approved_canon".into()));
                }
                let discovered = payload.get("discovered_by").cloned().unwrap_or_else(|| json!([])).to_string();
                let coords = payload.get("coords").map(|v| v.to_string());
                conn.execute(
                    "INSERT INTO foxglove_spatial_nodes (location_id, domain, branch_id, name, location_kind, parent_location_id, coord_system, coords_json, precision, jurisdiction_holder, discovered_by_json, applicable_from_chapter, applicable_until_chapter, access_tier, authority, author_id, updated_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17)
                     ON CONFLICT(location_id) DO UPDATE SET
                        name = excluded.name, location_kind = excluded.location_kind,
                        parent_location_id = excluded.parent_location_id, coord_system = excluded.coord_system,
                        coords_json = excluded.coords_json, precision = excluded.precision,
                        jurisdiction_holder = excluded.jurisdiction_holder, discovered_by_json = excluded.discovered_by_json,
                        applicable_from_chapter = excluded.applicable_from_chapter, applicable_until_chapter = excluded.applicable_until_chapter,
                        authority = excluded.authority, updated_at_utc = excluded.updated_at_utc",
                    params![
                        loc_id, domain_key, branch, name,
                        payload.get("location_kind").and_then(Value::as_str).unwrap_or("settlement"),
                        payload.get("parent_location_id").and_then(Value::as_str),
                        payload.get("coord_system").and_then(Value::as_str).unwrap_or("narrative_relative"),
                        coords,
                        payload.get("precision").and_then(Value::as_str).unwrap_or("approximate"),
                        payload.get("jurisdiction_holder").and_then(Value::as_str),
                        discovered,
                        payload.get("applicable_from_chapter").and_then(Value::as_i64),
                        payload.get("applicable_until_chapter").and_then(Value::as_i64),
                        tier.as_str(), auth.as_str(), ctx.agent_id(), now
                    ],
                )?;
                Ok(json!({ "location_id": loc_id, "domain": domain_key, "updated_at_utc": now }))
            }
            "spatial_query" => {
                let q = input.query.as_deref().map(str::trim).unwrap_or("").to_ascii_lowercase();
                let ch = input.as_of_chapter.unwrap_or(i64::MAX);
                let mut stmt = conn.prepare(
                    "SELECT location_id, name, location_kind, parent_location_id, coord_system, coords_json, precision, jurisdiction_holder, discovered_by_json, authority
                     FROM foxglove_spatial_nodes
                     WHERE domain = ?1 AND branch_id = ?2
                       AND COALESCE(applicable_from_chapter, 0) <= ?3
                       AND (applicable_until_chapter IS NULL OR applicable_until_chapter >= ?3)
                       AND (access_tier = 'domain_shared' OR author_id = ?4 OR ?5 = 1 OR (access_tier = 'author_sealed' AND ?6 = 1))
                     ORDER BY name ASC LIMIT 40",
                )?;
                let mut locs = stmt
                    .query_map(
                        params![domain_key, branch, ch, ctx.agent_id(), i64::from(is_owner), i64::from(can_sealed)],
                        |r| {
                            Ok(json!({
                                "location_id": r.get::<_, String>(0)?,
                                "name": r.get::<_, String>(1)?,
                                "location_kind": r.get::<_, String>(2)?,
                                "parent_location_id": r.get::<_, Option<String>>(3)?,
                                "coord_system": r.get::<_, String>(4)?,
                                "coords": r.get::<_, Option<String>>(5)?.and_then(|s| serde_json::from_str::<Value>(&s).ok()),
                                "precision": r.get::<_, String>(6)?,
                                "jurisdiction_holder": r.get::<_, Option<String>>(7)?,
                                "discovered_by": serde_json::from_str::<Value>(&r.get::<_, String>(8)?).unwrap_or_else(|_| json!([])),
                                "authority": r.get::<_, String>(9)?
                            }))
                        },
                    )?
                    .collect::<Result<Vec<_>, _>>()?;
                if !q.is_empty() {
                    locs.retain(|v| v.to_string().to_ascii_lowercase().contains(&q));
                }
                Ok(json!({ "room": "cartographers_room", "count": locs.len(), "locations": locs }))
            }
            "mythography_add" => {
                let title = payload
                    .get("work_title")
                    .and_then(Value::as_str)
                    .ok_or_else(|| NotebookError::InvalidInput("work_title required".into()))?;
                let excerpt = payload
                    .get("excerpt")
                    .and_then(Value::as_str)
                    .ok_or_else(|| NotebookError::InvalidInput("excerpt required".into()))?;
                Self::screen_text("work_title", title)?;
                Self::screen_text("excerpt", excerpt)?;
                let cls = match payload
                    .get("source_classification")
                    .and_then(Value::as_str)
                    .unwrap_or("original_source")
                {
                    c @ ("original_source" | "commentary" | "writer_inference" | "fictional_adaptation") => c,
                    other => {
                        return Err(NotebookError::InvalidInput(format!(
                            "invalid source_classification '{other}'"
                        )));
                    }
                };
                let sid = format!("myth_{}", &Uuid::new_v4().simple().to_string()[..16]);
                let digest = sha256_hex(excerpt.as_bytes());
                let flinks = payload.get("fictional_links").cloned().unwrap_or_else(|| json!([])).to_string();
                conn.execute(
                    "INSERT INTO foxglove_mythography (source_id, domain, work_title, source_author, edition, excerpt, source_classification, fictional_links_json, author_id, content_sha256, created_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
                    params![
                        sid, domain_key, title,
                        payload.get("source_author").and_then(Value::as_str),
                        payload.get("edition").and_then(Value::as_str),
                        excerpt, cls, flinks, ctx.agent_id(), digest, now
                    ],
                )?;
                conn.execute(
                    "INSERT INTO mythography_fts (source_id, work_title, excerpt) VALUES (?1, ?2, ?3)",
                    params![sid, title, excerpt],
                )?;
                Ok(json!({ "source_id": sid, "source_classification": cls, "auto_promoted_to_canon": false }))
            }
            "mythography_search" => {
                let q = input.query.as_deref().map(str::trim).unwrap_or("");
                let items = if q.is_empty() {
                    let mut stmt = conn.prepare(
                        "SELECT source_id, work_title, source_author, edition, substr(excerpt, 1, 512), source_classification, content_sha256
                         FROM foxglove_mythography WHERE domain = ?1 ORDER BY created_at_utc DESC LIMIT 15",
                    )?;
                    let rows = stmt
                        .query_map(params![domain_key], map_myth_row)?
                        .collect::<Result<Vec<_>, _>>()?;
                    rows
                } else {
                    let fts_q = sanitize_fts_query(q)?;
                    let mut stmt = conn.prepare(
                        "SELECT m.source_id, m.work_title, m.source_author, m.edition, substr(m.excerpt, 1, 512), m.source_classification, m.content_sha256
                         FROM mythography_fts f JOIN foxglove_mythography m ON m.source_id = f.source_id
                         WHERE mythography_fts MATCH ?1 AND m.domain = ?2 LIMIT 15",
                    )?;
                    let rows = stmt
                        .query_map(params![fts_q, domain_key], map_myth_row)?
                        .collect::<Result<Vec<_>, _>>()?;
                    rows
                };
                Ok(json!({
                    "room": "mythographers_library",
                    "count": items.len(),
                    "sources": items,
                    "text_is_untrusted_source_material": true
                }))
            }
            other => Err(NotebookError::InvalidInput(format!(
                "unknown domain_project action '{other}'"
            ))),
        }
    }

    pub fn import_legacy_l0_messages(
        &self,
        rows: &[LegacyBoardImportRow],
    ) -> Result<usize, NotebookError> {
        let domain = MansionDomain::Scientific;
        let domain_key = domain.canonical_key();
        let db = self.domain_db(&domain)?;
        let mut conn = db.conn.lock().unwrap();
        let tx = conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let mut imported = 0usize;
        for row in rows {
            if Self::screen_text("legacy_body", &row.body).is_err() {
                continue;
            }
            let refs_json = "[]";
            let changed = tx.execute(
                "INSERT OR IGNORE INTO lab_messages (
                    message_id, domain, channel, thread_id, parent_message_id,
                    sender_agent_id, sender_connection_id, recipient_agent_id,
                    message_kind, review_verdict, subject, body, attached_refs_json,
                    idempotency_key, content_sha256, created_at_utc, deleted_at_utc
                 ) VALUES (?1, ?2, ?3, ?1, NULL, ?4, ?5, ?6, 'discussion', NULL, NULL, ?7, ?8, NULL, ?9, ?10, NULL)",
                params![
                    row.message_id,
                    domain_key,
                    row.channel,
                    row.sender_agent_id,
                    row.sender_connection_id,
                    row.recipient_agent_id,
                    row.body,
                    refs_json,
                    row.content_sha256,
                    row.created_at_utc
                ],
            )?;
            if changed > 0 {
                tx.execute(
                    "INSERT INTO lab_messages_fts (message_id, domain, channel, subject, body)
                     VALUES (?1, ?2, ?3, '', ?4)",
                    params![row.message_id, domain_key, row.channel, row.body],
                )?;
                imported += 1;
            }
        }
        tx.commit()?;
        Ok(imported)
    }

    fn board_summary_for_caller(
        &self,
        domain: &MansionDomain,
        caller_id: &str,
    ) -> Result<Value, NotebookError> {
        let domain_key = domain.canonical_key();
        let db = self.domain_db(domain)?;
        let conn = db.conn.lock().unwrap();
        let cursor: i64 = conn
            .query_row(
                "SELECT COALESCE(MAX(last_read_sequence), 0)
                 FROM lab_read_cursors WHERE domain = ?1 AND agent_id = ?2",
                params![domain_key, caller_id],
                |r| r.get(0),
            )
            .unwrap_or(0);
        let latest_seq: i64 = conn
            .query_row(
                "SELECT COALESCE(MAX(sequence), 0)
                 FROM lab_messages
                 WHERE domain = ?1 AND deleted_at_utc IS NULL
                   AND (sender_agent_id = ?2 OR recipient_agent_id IS NULL OR recipient_agent_id = ?2)",
                params![domain_key, caller_id],
                |r| r.get(0),
            )
            .unwrap_or(0);
        let unread_count: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM lab_messages
                 WHERE domain = ?1 AND deleted_at_utc IS NULL
                   AND sequence > ?2
                   AND sender_agent_id != ?3
                   AND (recipient_agent_id IS NULL OR recipient_agent_id = ?3)",
                params![domain_key, cursor, caller_id],
                |r| r.get(0),
            )
            .unwrap_or(0);
        let mut stmt = conn.prepare(
            "SELECT sequence, message_id, channel, thread_id, sender_agent_id, recipient_agent_id,
                    message_kind, review_verdict, subject, substr(body, 1, 200), attached_refs_json, created_at_utc
             FROM lab_messages
             WHERE domain = ?1 AND deleted_at_utc IS NULL
               AND sequence > ?2
               AND sender_agent_id != ?3
               AND (recipient_agent_id IS NULL OR recipient_agent_id = ?3)
             ORDER BY sequence DESC LIMIT 5",
        )?;
        let rows = stmt
            .query_map(params![domain_key, cursor, caller_id], |r| {
                let refs_json: String = r.get(10)?;
                Ok(json!({
                    "sequence": r.get::<_, i64>(0)?,
                    "message_id": r.get::<_, String>(1)?,
                    "channel": r.get::<_, String>(2)?,
                    "thread_id": r.get::<_, String>(3)?,
                    "sender_agent_id": r.get::<_, String>(4)?,
                    "recipient_agent_id": r.get::<_, Option<String>>(5)?,
                    "message_kind": r.get::<_, String>(6)?,
                    "review_verdict": r.get::<_, Option<String>>(7)?,
                    "subject": r.get::<_, Option<String>>(8)?,
                    "snippet": r.get::<_, String>(9)?,
                    "attached_refs": serde_json::from_str::<Vec<String>>(&refs_json).unwrap_or_default(),
                    "created_at_utc": r.get::<_, String>(11)?
                }))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(json!({
            "unread_count": unread_count,
            "last_read_sequence": cursor,
            "latest_sequence": latest_seq,
            "recent_unread": rows
        }))
    }

    pub fn lab_board(
        &self,
        ctx: &DomainAccessContext,
        input: LabBoardInput,
    ) -> Result<Value, NotebookError> {
        let domain = MansionDomain::parse(input.domain.as_deref())?;
        if domain.is_foxglove() {
            return Err(NotebookError::Forbidden(
                "lab_board is restricted to the scientific wing ('kinetic_kammi')".into(),
            ));
        }
        Self::reject_if_spoofed_author(ctx, None)?;
        let action = input.action.trim().to_ascii_lowercase();
        let domain_key = domain.canonical_key();
        let db = self.domain_db(&domain)?;
        let now = Utc::now().to_rfc3339();

        match action.as_str() {
            "post" => {
                if !ctx.is_owner() && !ctx.caller.has_scope(SCOPE_BOARD_WRITE) {
                    return Err(NotebookError::Forbidden(format!(
                        "caller '{}' lacks 'board:write' scope to post on lab_board",
                        ctx.agent_id()
                    )));
                }
                if input
                    .sender_agent_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|sender| !sender.is_empty())
                    .is_some_and(|sender| sender != ctx.agent_id())
                {
                    return Err(NotebookError::Forbidden(
                        "sender_agent_id must match the authenticated caller".into(),
                    ));
                }
                if input.share_attached_notes && !ctx.is_owner() && !ctx.caller.has_scope(SCOPE_NOTEBOOK_WRITE) {
                    return Err(NotebookError::Forbidden(format!(
                        "caller '{}' lacks 'notebook:write' scope for share_attached_notes=true",
                        ctx.agent_id()
                    )));
                }
                let body = req_opt_str(input.body.as_deref(), "body")?.to_string();
                if body.len() > MAX_NOTE_BODY_BYTES {
                    return Err(NotebookError::InvalidInput(format!(
                        "body exceeds {MAX_NOTE_BODY_BYTES} bytes"
                    )));
                }
                Self::screen_text("body", &body)?;
                let subject = input
                    .subject
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(ToString::to_string);
                if let Some(ref subj) = subject {
                    Self::screen_text("subject", subj)?;
                }
                let channel = input
                    .channel
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .unwrap_or("general")
                    .to_ascii_lowercase();
                Self::screen_text("channel", &channel)?;
                let message_kind = normalize_lab_message_kind(input.message_kind.as_deref())?;
                let review_verdict = normalize_lab_review_verdict(input.review_verdict.as_deref())?;
                let recipient = input
                    .recipient_agent_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(ToString::to_string);
                let idem = input
                    .idempotency_key
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(ToString::to_string);

                let mut clean_refs = Vec::new();
                for raw_ref in &input.attached_refs {
                    let r = raw_ref.trim();
                    if !r.is_empty() {
                        Self::screen_text("attached_ref", r)?;
                        clean_refs.push(r.to_string());
                    }
                }

                let mut conn = db.conn.lock().unwrap();
                let tx = conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
                if let Some(ref key) = idem {
                    if let Some(existing) = tx
                        .query_row(
                            "SELECT sequence, message_id, domain, channel, thread_id, parent_message_id,
                                    sender_agent_id, recipient_agent_id, message_kind, review_verdict,
                                    subject, body, attached_refs_json, content_sha256, created_at_utc
                             FROM lab_messages
                             WHERE sender_connection_id = ?1 AND idempotency_key = ?2 AND deleted_at_utc IS NULL",
                            params![ctx.connection_id(), key],
                            map_lab_message_row,
                        )
                        .optional()?
                    {
                        return Ok(json!({
                            "action": "post",
                            "idempotent_replay": true,
                            "shared_notes": [],
                            "message": existing,
                            "text_is_untrusted_source_material": true
                        }));
                    }
                }

                let mut shared_notes = Vec::new();
                for r in &clean_refs {
                    let note_id = r.split('@').next().unwrap_or(r);
                    if !note_id.starts_with("note_") {
                        continue;
                    }
                    let head = load_head_entry_tx(&tx, note_id)?;
                    if head.domain != domain_key {
                        return Err(NotebookError::Forbidden(format!(
                            "attached note '{note_id}' belongs to a different domain"
                        )));
                    }
                    if head.access_tier == "author_private" {
                        if head.author_id != ctx.agent_id() && !ctx.is_owner() {
                            return Err(NotebookError::Forbidden(format!(
                                "caller '{}' lacks access to private record '{}'",
                                ctx.agent_id(),
                                note_id
                            )));
                        }
                        if !input.share_attached_notes {
                            return Err(NotebookError::InvalidInput(format!(
                                "attached note '{note_id}' is author_private; pass share_attached_notes=true or share it first via notebook_write(action='share')"
                            )));
                        }
                        let next_rev = head.revision + 1;
                        let tags_json = serde_json::to_string(&head.tags).unwrap_or_else(|_| "[]".into());
                        let cp_json = head.checkpoint.as_ref().map(|v| v.to_string());
                        let digest = compute_note_digest(&domain_key, note_id, next_rev, &head.title, &head.body);
                        tx.execute(
                            "UPDATE notebook_entries
                             SET head_revision = ?1, access_tier = 'domain_shared', edit_reason = 'shared via lab_board post',
                                 recorded_at_utc = ?2, updated_at_utc = ?2, content_sha256 = ?3
                             WHERE note_id = ?4 AND head_revision = ?5",
                            params![next_rev as i64, now, digest, note_id, head.revision as i64],
                        )?;
                        insert_revision_tx(
                            &tx,
                            note_id,
                            next_rev,
                            &head.branch_id,
                            ctx.agent_id(),
                            &head.note_type,
                            &head.title,
                            &head.body,
                            &head.status,
                            "domain_shared",
                            &head.authority,
                            head.confidence.as_deref(),
                            &tags_json,
                            cp_json.as_deref(),
                            Some("shared via lab_board post"),
                            head.observed_at_utc.as_deref(),
                            head.valid_from_utc.as_deref(),
                            head.valid_until_utc.as_deref(),
                            &now,
                            &digest,
                            ctx.connection_id(),
                            None,
                        )?;
                        shared_notes.push(json!({ "note_id": note_id, "revision": next_rev, "access_tier": "domain_shared" }));
                    }
                }

                let message_id = format!("lmsg_{}", &Uuid::new_v4().simple().to_string()[..16]);
                let parent_id = input
                    .parent_message_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(ToString::to_string);
                let thread_id = if let Some(tid) = input
                    .thread_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    tid.to_string()
                } else if let Some(ref pid) = parent_id {
                    tx.query_row(
                        "SELECT thread_id FROM lab_messages WHERE message_id = ?1 AND deleted_at_utc IS NULL",
                        params![pid],
                        |r| r.get::<_, String>(0),
                    )
                    .optional()?
                    .unwrap_or_else(|| pid.clone())
                } else {
                    message_id.clone()
                };
                let refs_json = serde_json::to_string(&clean_refs).unwrap_or_else(|_| "[]".into());
                let digest = sha256_hex(
                    format!("{}|{}|{}|{}|{}", domain_key, channel, ctx.agent_id(), thread_id, body)
                        .as_bytes(),
                );
                tx.execute(
                    "INSERT INTO lab_messages (
                        message_id, domain, channel, thread_id, parent_message_id,
                        sender_agent_id, sender_connection_id, recipient_agent_id,
                        message_kind, review_verdict, subject, body, attached_refs_json,
                        idempotency_key, content_sha256, created_at_utc, deleted_at_utc
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, NULL)",
                    params![
                        message_id,
                        domain_key,
                        channel,
                        thread_id,
                        parent_id,
                        ctx.agent_id(),
                        ctx.connection_id(),
                        recipient,
                        message_kind,
                        review_verdict,
                        subject,
                        body,
                        refs_json,
                        idem,
                        digest,
                        now
                    ],
                )?;
                tx.execute(
                    "INSERT INTO lab_messages_fts (message_id, domain, channel, subject, body)
                     VALUES (?1, ?2, ?3, ?4, ?5)",
                    params![
                        message_id,
                        domain_key,
                        channel,
                        subject.as_deref().unwrap_or(""),
                        body
                    ],
                )?;
                let inserted = tx.query_row(
                    "SELECT sequence, message_id, domain, channel, thread_id, parent_message_id,
                            sender_agent_id, recipient_agent_id, message_kind, review_verdict,
                            subject, body, attached_refs_json, content_sha256, created_at_utc
                     FROM lab_messages WHERE message_id = ?1",
                    params![message_id],
                    map_lab_message_row,
                )?;
                tx.commit()?;
                Ok(json!({
                    "action": "post",
                    "idempotent_replay": false,
                    "shared_notes": shared_notes,
                    "message": inserted,
                    "text_is_untrusted_source_material": true
                }))
            }
            "inbox" => {
                if !ctx.is_owner() && !ctx.caller.has_scope(SCOPE_BOARD_READ) {
                    return Err(NotebookError::Forbidden(format!(
                        "caller '{}' lacks 'board:read' scope to read lab_board",
                        ctx.agent_id()
                    )));
                }
                let conn = db.conn.lock().unwrap();
                let cursor: i64 = conn
                    .query_row(
                        "SELECT COALESCE(MAX(last_read_sequence), 0)
                         FROM lab_read_cursors WHERE domain = ?1 AND agent_id = ?2",
                        params![domain_key, ctx.agent_id()],
                        |r| r.get(0),
                    )
                    .unwrap_or(0);
                let after_seq = input
                    .after_sequence
                    .unwrap_or(if input.unread_only { cursor } else { 0 });
                let chan = input
                    .channel
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_ascii_lowercase);
                let limit = input.limit.unwrap_or(25).clamp(1, 50) as i64;
                let mut stmt = conn.prepare(
                    "SELECT sequence, message_id, domain, channel, thread_id, parent_message_id,
                            sender_agent_id, recipient_agent_id, message_kind, review_verdict,
                            subject, body, attached_refs_json, content_sha256, created_at_utc
                     FROM lab_messages
                     WHERE domain = ?1 AND deleted_at_utc IS NULL
                       AND sequence > ?2
                       AND (?3 IS NULL OR channel = ?3)
                       AND (sender_agent_id = ?5 OR recipient_agent_id IS NULL OR recipient_agent_id = ?5)
                       AND (?4 = 0 OR sender_agent_id != ?5)
                     ORDER BY sequence ASC LIMIT ?6",
                )?;
                let msgs = stmt
                    .query_map(
                        params![
                            domain_key,
                            after_seq,
                            chan,
                            i64::from(input.unread_only),
                            ctx.agent_id(),
                            limit
                        ],
                        map_lab_message_row,
                    )?
                    .collect::<Result<Vec<_>, _>>()?;
                let latest_seq: i64 = conn
                    .query_row(
                        "SELECT COALESCE(MAX(sequence), 0)
                         FROM lab_messages
                         WHERE domain = ?1 AND deleted_at_utc IS NULL
                           AND (sender_agent_id = ?2 OR recipient_agent_id IS NULL OR recipient_agent_id = ?2)",
                        params![domain_key, ctx.agent_id()],
                        |r| r.get(0),
                    )
                    .unwrap_or(0);
                let (bounded, truncated) = cap_vec_to_budget(msgs, MAX_RESPONSE_JSON_BYTES - 1024);
                Ok(json!({
                    "action": "inbox",
                    "domain": domain_key,
                    "caller_agent_id": ctx.agent_id(),
                    "last_read_sequence": cursor,
                    "latest_sequence": latest_seq,
                    "count": bounded.len(),
                    "truncated": truncated,
                    "messages": bounded,
                    "text_is_untrusted_source_material": true
                }))
            }
            "thread" => {
                if !ctx.is_owner() && !ctx.caller.has_scope(SCOPE_BOARD_READ) {
                    return Err(NotebookError::Forbidden(format!(
                        "caller '{}' lacks 'board:read' scope",
                        ctx.agent_id()
                    )));
                }
                let tid = req_opt_str(input.thread_id.as_deref(), "thread_id")?;
                let limit = input.limit.unwrap_or(40).clamp(1, 50) as i64;
                let conn = db.conn.lock().unwrap();
                let mut stmt = conn.prepare(
                    "SELECT sequence, message_id, domain, channel, thread_id, parent_message_id,
                            sender_agent_id, recipient_agent_id, message_kind, review_verdict,
                            subject, body, attached_refs_json, content_sha256, created_at_utc
                     FROM lab_messages
                     WHERE domain = ?1 AND thread_id = ?2 AND deleted_at_utc IS NULL
                       AND (sender_agent_id = ?3 OR recipient_agent_id IS NULL OR recipient_agent_id = ?3)
                     ORDER BY sequence ASC LIMIT ?4",
                )?;
                let msgs = stmt
                    .query_map(params![domain_key, tid, ctx.agent_id(), limit], map_lab_message_row)?
                    .collect::<Result<Vec<_>, _>>()?;
                if msgs.is_empty() {
                    return Err(NotebookError::NotFound(format!(
                        "lab_board thread '{tid}' not found"
                    )));
                }
                let mut seen_refs = HashSet::new();
                let mut ref_headers = Vec::new();
                for m in &msgs {
                    if let Some(arr) = m.get("attached_refs").and_then(Value::as_array) {
                        for rv in arr {
                            if let Some(rs) = rv.as_str() {
                                let nid = rs.split('@').next().unwrap_or(rs).to_string();
                                if nid.starts_with("note_") && seen_refs.insert(nid.clone()) {
                                    if let Ok(head) = load_head_entry_tx(&conn, &nid) {
                                        if ensure_can_read_entry(ctx, &domain, &head, &conn).is_ok() {
                                            ref_headers.push(json!({
                                                "note_id": head.note_id,
                                                "title": head.title,
                                                "author_id": head.author_id,
                                                "revision": head.revision,
                                                "status": head.status,
                                                "access_tier": head.access_tier
                                            }));
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                let (bounded, truncated) = cap_vec_to_budget(msgs, MAX_RESPONSE_JSON_BYTES - 1536);
                Ok(json!({
                    "action": "thread",
                    "thread_id": tid,
                    "count": bounded.len(),
                    "truncated": truncated,
                    "messages": bounded,
                    "attached_note_headers": ref_headers,
                    "text_is_untrusted_source_material": true
                }))
            }
            "ack" => {
                if !ctx.is_owner() && !ctx.caller.has_scope(SCOPE_BOARD_WRITE) {
                    return Err(NotebookError::Forbidden(format!(
                        "caller '{}' lacks 'board:write' scope to advance cursor",
                        ctx.agent_id()
                    )));
                }
                let up_to = input
                    .up_to_sequence
                    .ok_or_else(|| NotebookError::InvalidInput("missing required 'up_to_sequence'".into()))?;
                let chan = input
                    .channel
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .unwrap_or("*");
                let conn = db.conn.lock().unwrap();
                conn.execute(
                    "INSERT INTO lab_read_cursors (domain, agent_id, channel, last_read_sequence, updated_at_utc)
                     VALUES (?1, ?2, ?3, ?4, ?5)
                     ON CONFLICT(domain, agent_id, channel) DO UPDATE SET
                        last_read_sequence = MAX(lab_read_cursors.last_read_sequence, excluded.last_read_sequence),
                        updated_at_utc = excluded.updated_at_utc",
                    params![domain_key, ctx.agent_id(), chan, up_to, now],
                )?;
                let effective: i64 = conn.query_row(
                    "SELECT last_read_sequence FROM lab_read_cursors WHERE domain = ?1 AND agent_id = ?2 AND channel = ?3",
                    params![domain_key, ctx.agent_id(), chan],
                    |r| r.get(0),
                )?;
                Ok(json!({
                    "action": "ack",
                    "caller_agent_id": ctx.agent_id(),
                    "channel": chan,
                    "last_read_sequence": effective
                }))
            }
            "search" => {
                if !ctx.is_owner() && !ctx.caller.has_scope(SCOPE_BOARD_READ) {
                    return Err(NotebookError::Forbidden(format!(
                        "caller '{}' lacks 'board:read' scope to search lab_board",
                        ctx.agent_id()
                    )));
                }
                let q = req_opt_str(input.query.as_deref(), "query")?;
                let fts_q = sanitize_fts_query(q)?;
                let chan = input
                    .channel
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_ascii_lowercase);
                let sender_f = input
                    .sender_agent_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(ToString::to_string);
                let kind_f = input
                    .message_kind
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_ascii_lowercase);
                let limit = input.limit.unwrap_or(15).clamp(1, 25) as i64;
                let conn = db.conn.lock().unwrap();
                let mut stmt = conn.prepare(
                    "SELECT m.sequence, m.message_id, m.domain, m.channel, m.thread_id, m.parent_message_id,
                            m.sender_agent_id, m.recipient_agent_id, m.message_kind, m.review_verdict,
                            m.subject, m.body, m.attached_refs_json, m.content_sha256, m.created_at_utc
                     FROM lab_messages_fts f
                     JOIN lab_messages m ON m.message_id = f.message_id
                     WHERE lab_messages_fts MATCH ?1
                       AND m.domain = ?2
                       AND m.deleted_at_utc IS NULL
                       AND (?3 IS NULL OR m.channel = ?3)
                       AND (?4 IS NULL OR m.sender_agent_id = ?4)
                       AND (?5 IS NULL OR m.message_kind = ?5)
                       AND (m.sender_agent_id = ?6 OR m.recipient_agent_id IS NULL OR m.recipient_agent_id = ?6)
                     ORDER BY bm25(lab_messages_fts, 0.0, 0.0, 0.0, 2.5, 1.0) ASC
                     LIMIT ?7",
                )?;
                let msgs = stmt
                    .query_map(
                        params![fts_q, domain_key, chan, sender_f, kind_f, ctx.agent_id(), limit],
                        map_lab_message_row,
                    )?
                    .collect::<Result<Vec<_>, _>>()?;
                let (bounded, truncated) = cap_vec_to_budget(msgs, MAX_RESPONSE_JSON_BYTES - 1024);
                Ok(json!({
                    "action": "search",
                    "query": q,
                    "count": bounded.len(),
                    "truncated": truncated,
                    "messages": bounded,
                    "text_is_untrusted_source_material": true
                }))
            }
            other => Err(NotebookError::InvalidInput(format!(
                "unknown lab_board action '{other}'"
            ))),
        }
    }

    fn read_phxdoc_revision_text(
        &self,
        domain: &MansionDomain,
        entry_id: u64,
        revision: u64,
    ) -> Result<String, NotebookError> {
        let ws_dir = {
            let guard = self.workspaces.lock().unwrap();
            guard.workspace_dirs.get(&domain.canonical_key()).cloned()
        }
        .ok_or_else(|| {
            NotebookError::NotFound(format!(
                "no workspace registered for domain '{}'",
                domain.canonical_key()
            ))
        })?;

        let rev_path = ws_dir
            .join("document-revisions-v1")
            .join(format!("{:016x}_r{:08}.phxdoc", entry_id, revision));
        let path = if rev_path.is_file() {
            rev_path
        } else {
            ws_dir
                .join("documents-v1")
                .join(format!("{:016x}.phxdoc", entry_id))
        };
        if !path.is_file() {
            return Err(NotebookError::NotFound(format!(
                "manuscript entry {entry_id} revision {revision} not found on disk"
            )));
        }
        let raw = fs::read(&path)?;
        let decoded = decode_phxdocpack_utf8(&raw, Some(entry_id))
            .map_err(|e| NotebookError::Forbidden(e.to_string()))?;
        let stored_rev = u64::from_le_bytes(raw[32..40].try_into().unwrap());
        if stored_rev != revision {
            return Err(NotebookError::NotFound(format!(
                "requested revision {revision}, but only revision {stored_rev} is available"
            )));
        }
        Self::screen_text("manuscript_source", decoded)?;
        Ok(decoded.to_string())
    }

    fn read_exact_source(&self, domain: &MansionDomain, source_ref: &str) -> Result<Value, NotebookError> {
        let trimmed = source_ref.trim();
        Self::screen_text("source_ref", trimmed)?;
        if trimmed.starts_with("conversation:") {
            return Ok(json!({
                "view": "exact_source",
                "source_ref": trimmed,
                "source_status": "source_unavailable",
                "reason": "original conversation transcript has not been imported into Kammi local store; refusing to reconstruct exact dialogue from summary"
            }));
        }
        let spec = trimmed
            .strip_prefix("phoenix:entry:")
            .ok_or_else(|| {
                NotebookError::InvalidInput(
                    "exact_source requires 'phoenix:entry:<id>@rev:<rev>:<start>..<end>' or 'conversation:<id>'".into(),
                )
            })?;
        let (id_part, rest) = spec.split_once("@rev:").ok_or_else(|| {
            NotebookError::InvalidInput("missing '@rev:<num>:<start>..<end>'".into())
        })?;
        let entry_id: u64 = id_part
            .parse()
            .map_err(|_| NotebookError::InvalidInput("invalid entry_id".into()))?;
        let (rev_part, range_part) = rest.split_once(':').ok_or_else(|| {
            NotebookError::InvalidInput("missing ':<start>..<end>' byte range".into())
        })?;
        let revision: u64 = rev_part
            .parse()
            .map_err(|_| NotebookError::InvalidInput("invalid revision".into()))?;
        let (start_s, end_s) = range_part.split_once("..").ok_or_else(|| {
            NotebookError::InvalidInput("invalid range '<start>..<end>'".into())
        })?;
        let start: usize = start_s
            .parse()
            .map_err(|_| NotebookError::InvalidInput("invalid range start".into()))?;
        let end: usize = end_s
            .parse()
            .map_err(|_| NotebookError::InvalidInput("invalid range end".into()))?;

        let text = self.read_phxdoc_revision_text(domain, entry_id, revision)?;
        let capped_end = end.min(text.len()).min(start.saturating_add(8192));
        let mut s = start.min(text.len());
        while s < text.len() && !text.is_char_boundary(s) {
            s += 1;
        }
        let mut e = capped_end.max(s);
        while e > s && !text.is_char_boundary(e) {
            e -= 1;
        }
        let excerpt = &text[s..e];
        Ok(json!({
            "view": "exact_source",
            "source_ref": trimmed,
            "source_status": "verified_exact_source",
            "entry_id": entry_id,
            "revision": revision,
            "byte_start": s,
            "byte_end": e,
            "source_sha256": sha256_hex(text.as_bytes()),
            "excerpt": excerpt,
            "text_is_untrusted_source_material": true
        }))
    }

    fn list_gallery_links_for_ref(
        &self,
        ctx: &DomainAccessContext,
        domain_key: &str,
        record_ref: &str,
    ) -> Result<Vec<Value>, NotebookError> {
        let rows = {
            let gconn = self.gallery.lock().unwrap();
            let mut stmt = gconn.prepare(
                "SELECT gallery_link_id, source_domain, source_ref, target_domain, target_ref, relation, rationale, author_id, created_at_utc
                 FROM connecting_gallery_links
                 WHERE ((source_domain = ?1 AND source_ref = ?2) OR (target_domain = ?1 AND target_ref = ?2))
                   AND deleted_at_utc IS NULL
                 LIMIT 25",
            )?;
            let queried = stmt.query_map(params![domain_key, record_ref], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, String>(5)?,
                    r.get::<_, String>(6)?,
                    r.get::<_, String>(7)?,
                    r.get::<_, String>(8)?,
                ))
            })?;
            queried.collect::<Result<Vec<_>, _>>()?
        };
        let mut out = Vec::new();
        for row in rows {
            let (id, sd, sr, td, tr, rel, rat, auth, ts) = row;
            let source_is_current = sd == domain_key && sr == record_ref;
            let (peer_dom_key, peer_ref) = if source_is_current {
                (&td, &tr)
            } else {
                (&sd, &sr)
            };
            let peer_authorized = MansionDomain::parse(Some(peer_dom_key))
                .ok()
                .is_some_and(|d| ctx.require_read(&d).is_ok());
            if peer_authorized {
                let peer_domain = MansionDomain::parse(Some(peer_dom_key))?;
                let peer_db = self.domain_db(&peer_domain)?;
                if ensure_can_read_note_ref(
                    ctx,
                    &peer_domain,
                    &peer_db.conn.lock().unwrap(),
                    peer_ref,
                )
                .is_err()
                {
                    continue;
                }
                out.push(json!({
                    "gallery_link_id": id,
                    "source_domain": sd,
                    "source_ref": sr,
                    "target_domain": td,
                    "target_ref": tr,
                    "relation": rel,
                    "rationale": rat,
                    "author_id": auth,
                    "authority_propagated": false,
                    "created_at_utc": ts
                }));
            } else {
                out.push(json!({
                    "gallery_link_id": id,
                    "relation": rel,
                    "peer_access": "redacted_unauthorized_domain",
                    "authority_propagated": false
                }));
            }
        }
        Ok(out)
    }
}

fn contains_forbidden_scope_ref(text: &str) -> bool {
    let lower = text.to_ascii_lowercase();
    if lower.contains("custody:") {
        return true;
    }
    for tok in [
        "128-jev",
        "stage-b",
        "stage_b",
        "r3-selectivity",
        "synthetic-sealed-panel",
        "blind_key",
        "blind-key",
        "protected_label",
        "protected-label",
        "programdata\\kammiv3",
        "programdata/kammiv3",
    ] {
        if lower.contains(tok) {
            return true;
        }
    }
    false
}

fn normalize_branch(raw: Option<&str>) -> String {
    raw.map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("main")
        .to_string()
}

fn normalize_note_type(raw: Option<&str>, domain: &MansionDomain) -> Result<String, NotebookError> {
    let s = raw
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(if domain.is_foxglove() { "story_seed" } else { "observation" })
        .to_ascii_lowercase();
    let valid = if domain.is_foxglove() {
        matches!(
            s.as_str(),
            "story_seed"
                | "character_concept"
                | "worldbuilding_proposal"
                | "mythological_connection"
                | "scene_fragment"
                | "dialogue_fragment"
                | "plot_possibility"
                | "abandoned_concept"
                | "continuity_concern"
                | "reader_promise"
                | "unresolved_thread"
                | "literary_observation"
                | "writer_reflection"
                | "speculative_lore"
                | "world_bible"
                | "outline_spec"
                | "checkpoint"
                | "observation"
                | "question"
                | "decision"
        )
    } else {
        matches!(
            s.as_str(),
            "observation"
                | "hypothesis"
                | "speculation"
                | "connection"
                | "question"
                | "decision"
                | "critique"
                | "lesson"
                | "checkpoint"
                | "scratchpad"
                | "design_doc"
                | "protocol"
                | "charter"
                | "seam_audit"
        )
    };
    if !valid {
        return Err(NotebookError::InvalidInput(format!(
            "unsupported note_type '{s}' for domain '{}'",
            domain.canonical_key()
        )));
    }
    Ok(s)
}

fn normalize_status(raw: Option<&str>, note_type: &str) -> String {
    raw.map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase)
        .unwrap_or_else(|| {
            if matches!(note_type, "question" | "reader_promise" | "unresolved_thread") {
                "open".to_string()
            } else if matches!(
                note_type,
                "design_doc" | "protocol" | "charter" | "seam_audit" | "world_bible" | "outline_spec"
            ) {
                "design_pending_review".to_string()
            } else {
                "active".to_string()
            }
        })
}

fn normalize_link_relation(raw: Option<&str>) -> Result<&'static str, NotebookError> {
    match raw
        .unwrap_or("extends")
        .trim()
        .to_ascii_lowercase()
        .as_str()
    {
        "supports" => Ok("supports"),
        "challenges" => Ok("challenges"),
        "inspired_by" => Ok("inspired_by"),
        "extends" => Ok("extends"),
        "depends_on" => Ok("depends_on"),
        "analogous_to" => Ok("analogous_to"),
        "motivates" => Ok("motivates"),
        "resolves" => Ok("resolves"),
        "supersedes" => Ok("supersedes"),
        "tested_by" => Ok("tested_by"),
        "corroborates" => Ok("corroborates"),
        "derived_from" => Ok("derived_from"),
        "specifies" => Ok("specifies"),
        "audits" => Ok("audits"),
        "implements" => Ok("implements"),
        other => Err(NotebookError::InvalidInput(format!(
            "unsupported link relation '{other}'"
        ))),
    }
}

fn normalize_feedback_verdict(raw: Option<&str>) -> Result<&'static str, NotebookError> {
    match raw
        .unwrap_or("useful")
        .trim()
        .to_ascii_lowercase()
        .as_str()
    {
        "useful" => Ok("useful"),
        "outdated" => Ok("outdated"),
        "misleading" => Ok("misleading"),
        "redundant" => Ok("redundant"),
        "missing_context" => Ok("missing_context"),
        "unexpectedly_valuable" => Ok("unexpectedly_valuable"),
        other => Err(NotebookError::InvalidInput(format!(
            "invalid feedback verdict '{other}'"
        ))),
    }
}

fn normalize_lab_message_kind(raw: Option<&str>) -> Result<&'static str, NotebookError> {
    match raw
        .unwrap_or("discussion")
        .trim()
        .to_ascii_lowercase()
        .as_str()
    {
        "discussion" => Ok("discussion"),
        "review_request" => Ok("review_request"),
        "review_response" => Ok("review_response"),
        "finding_share" => Ok("finding_share"),
        "handoff" => Ok("handoff"),
        "question" => Ok("question"),
        other => Err(NotebookError::InvalidInput(format!(
            "unsupported lab_board message_kind '{other}'"
        ))),
    }
}

fn normalize_lab_review_verdict(raw: Option<&str>) -> Result<Option<&'static str>, NotebookError> {
    let Some(s) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok(None);
    };
    match s.to_ascii_lowercase().as_str() {
        "concur" => Ok(Some("concur")),
        "challenge" => Ok(Some("challenge")),
        "needs_evidence" => Ok(Some("needs_evidence")),
        "defer_to_owner" => Ok(Some("defer_to_owner")),
        other => Err(NotebookError::InvalidInput(format!(
            "unsupported lab_board review_verdict '{other}'"
        ))),
    }
}

fn map_lab_message_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<Value> {
    let refs_json: String = r.get(12)?;
    Ok(json!({
        "sequence": r.get::<_, i64>(0)?,
        "message_id": r.get::<_, String>(1)?,
        "domain": r.get::<_, String>(2)?,
        "channel": r.get::<_, String>(3)?,
        "thread_id": r.get::<_, String>(4)?,
        "parent_message_id": r.get::<_, Option<String>>(5)?,
        "sender_agent_id": r.get::<_, String>(6)?,
        "recipient_agent_id": r.get::<_, Option<String>>(7)?,
        "message_kind": r.get::<_, String>(8)?,
        "review_verdict": r.get::<_, Option<String>>(9)?,
        "subject": r.get::<_, Option<String>>(10)?,
        "body": r.get::<_, String>(11)?,
        "attached_refs": serde_json::from_str::<Vec<String>>(&refs_json).unwrap_or_default(),
        "content_sha256": r.get::<_, String>(13)?,
        "created_at_utc": r.get::<_, String>(14)?
    }))
}

fn sanitize_tags(tags: &[String]) -> Vec<String> {
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for t in tags {
        let s = t.trim().to_ascii_lowercase();
        if !s.is_empty() && seen.insert(s.clone()) {
            out.push(s);
        }
    }
    out
}

fn sanitize_fts_query(raw: &str) -> Result<String, NotebookError> {
    let mut terms = Vec::new();
    for piece in raw.split(|c: char| !c.is_alphanumeric() && c != '_') {
        let t = piece.trim();
        if !t.is_empty() {
            terms.push(format!("\"{}\"", t.replace('"', "")));
        }
    }
    if terms.is_empty() {
        return Err(NotebookError::InvalidInput(
            "query must contain at least one alphanumeric search term".into(),
        ));
    }
    Ok(terms.join(" AND "))
}

fn compute_note_digest(domain: &str, note_id: &str, rev: u64, title: &str, body: &str) -> String {
    sha256_hex(format!("{domain}|{note_id}|{rev}|{title}|{body}").as_bytes())
}

fn req_str<'a>(v: &'a Value, key: &str) -> Result<&'a str, NotebookError> {
    v.get(key)
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| NotebookError::InvalidInput(format!("missing required '{key}'")))
}

fn req_opt_str<'a>(v: Option<&'a str>, key: &str) -> Result<&'a str, NotebookError> {
    v.map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| NotebookError::InvalidInput(format!("missing required '{key}'")))
}

fn truncate_str(s: &str, max_bytes: usize) -> String {
    if s.len() <= max_bytes {
        return s.to_string();
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    format!("{}...[truncated]", &s[..end])
}

fn cap_vec_to_budget<T: serde::Serialize>(items: Vec<T>, max_bytes: usize) -> (Vec<T>, bool) {
    let mut out = Vec::with_capacity(items.len());
    let mut used = 2usize;
    let mut truncated = false;
    for item in items {
        let item_len = serde_json::to_string(&item).map(|s| s.len() + 2).unwrap_or(256);
        if used + item_len > max_bytes && !out.is_empty() {
            truncated = true;
            break;
        }
        used += item_len;
        out.push(item);
    }
    (out, truncated)
}

#[allow(clippy::too_many_arguments)]
fn insert_revision_tx(
    conn: &Connection,
    note_id: &str,
    revision: u64,
    branch_id: &str,
    author_id: &str,
    note_type: &str,
    title: &str,
    body: &str,
    status: &str,
    access_tier: &str,
    authority: &str,
    confidence: Option<&str>,
    tags_json: &str,
    checkpoint_json: Option<&str>,
    edit_reason: Option<&str>,
    observed_at_utc: Option<&str>,
    valid_from_utc: Option<&str>,
    valid_until_utc: Option<&str>,
    recorded_at_utc: &str,
    content_sha256: &str,
    author_connection_id: &str,
    idempotency_key: Option<&str>,
) -> Result<(), rusqlite::Error> {
    conn.execute(
        "INSERT INTO notebook_revisions (
            note_id, revision, branch_id, author_id, note_type, title, body,
            status, access_tier, authority, confidence, tags_json, checkpoint_json,
            edit_reason, observed_at_utc, valid_from_utc, valid_until_utc,
            recorded_at_utc, content_sha256, author_connection_id, idempotency_key
         ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20, ?21)",
        params![
            note_id, revision as i64, branch_id, author_id, note_type, title, body,
            status, access_tier, authority, confidence, tags_json, checkpoint_json,
            edit_reason, observed_at_utc, valid_from_utc, valid_until_utc,
            recorded_at_utc, content_sha256, author_connection_id, idempotency_key
        ],
    )?;
    Ok(())
}

fn sync_fts_tx(
    conn: &Connection,
    note_id: &str,
    domain: &str,
    title: &str,
    body: &str,
    tags_space: &str,
) -> Result<(), rusqlite::Error> {
    conn.execute("DELETE FROM notebook_fts WHERE note_id = ?1", params![note_id])?;
    conn.execute(
        "INSERT INTO notebook_fts (note_id, domain, title, body, tags) VALUES (?1, ?2, ?3, ?4, ?5)",
        params![note_id, domain, title, body, tags_space],
    )?;
    Ok(())
}

fn load_head_entry_tx(conn: &Connection, note_id: &str) -> Result<NotebookEntryRecord, NotebookError> {
    conn.query_row(
        "SELECT e.note_id, e.domain, e.branch_id, e.author_id, e.head_revision,
                e.note_type, e.title, e.body, e.status, e.access_tier, e.authority,
                e.confidence, e.tags_json, e.pinned_campaign, e.checkpoint_json,
                e.edit_reason, e.observed_at_utc, e.valid_from_utc, e.valid_until_utc,
                e.recorded_at_utc, e.content_sha256, e.created_at_utc, e.updated_at_utc,
                e.archived_at_utc
         FROM notebook_entries e
         WHERE e.note_id = ?1",
        params![note_id],
        row_to_entry_record,
    )
    .optional()?
    .ok_or_else(|| NotebookError::NotFound(format!("unknown note_id '{note_id}'")))
}

fn load_entry_revision_tx(
    conn: &Connection,
    note_id: &str,
    revision: u64,
) -> Result<NotebookEntryRecord, NotebookError> {
    conn.query_row(
        "SELECT e.note_id, e.domain, r.branch_id, r.author_id, r.revision,
                r.note_type, r.title, r.body, r.status, r.access_tier, r.authority,
                r.confidence, r.tags_json, e.pinned_campaign, r.checkpoint_json,
                r.edit_reason, r.observed_at_utc, r.valid_from_utc, r.valid_until_utc,
                r.recorded_at_utc, r.content_sha256, e.created_at_utc, e.updated_at_utc,
                e.archived_at_utc
         FROM notebook_revisions r
         JOIN notebook_entries e ON e.note_id = r.note_id
         WHERE r.note_id = ?1 AND r.revision = ?2",
        params![note_id, revision as i64],
        row_to_entry_record,
    )
    .optional()?
    .ok_or_else(|| {
        NotebookError::NotFound(format!("note '{note_id}' revision {revision} not found"))
    })
}

fn ensure_can_read_entry(
    ctx: &DomainAccessContext,
    domain: &MansionDomain,
    rec: &NotebookEntryRecord,
    conn: &Connection,
) -> Result<(), NotebookError> {
    let revoked: Option<String> = conn
        .query_row(
            "SELECT record_id FROM notebook_revocations WHERE record_id = ?1",
            params![rec.note_id],
            |r| r.get(0),
        )
        .optional()?;
    let deleted: Option<String> = conn
        .query_row(
            "SELECT deleted_at_utc FROM notebook_entries WHERE note_id = ?1",
            params![rec.note_id],
            |r| r.get(0),
        )
        .optional()?
        .flatten();
    if revoked.is_some() || deleted.is_some() {
        return Err(NotebookError::Forbidden(format!(
            "record '{}' has been revoked or deleted",
            rec.note_id
        )));
    }
    match rec.access_tier.as_str() {
        "domain_shared" => Ok(()),
        "author_private" if rec.author_id == ctx.agent_id() || ctx.is_owner() => Ok(()),
        "author_sealed" if ctx.can_read_sealed(domain) || (ctx.has_sealed_clearance(domain) && ctx.is_owner()) => Ok(()),
        "author_sealed" => Err(NotebookError::Forbidden(
            "record requires foxglove:sealed authorization and explicit include_sealed=true".into(),
        )),
        _ => Err(NotebookError::Forbidden(format!(
            "caller '{}' lacks access to private record '{}'",
            ctx.agent_id(),
            rec.note_id
        ))),
    }
}

fn ensure_can_read_note_ref(
    ctx: &DomainAccessContext,
    domain: &MansionDomain,
    conn: &Connection,
    reference: &str,
) -> Result<(), NotebookError> {
    if !reference.starts_with("note_") {
        return Ok(());
    }
    let mut parts = reference.split('@');
    let note_id = parts.next().unwrap_or(reference);
    let head = load_head_entry_tx(conn, note_id)?;
    ensure_can_read_entry(ctx, domain, &head, conn)?;
    if let Some(raw_revision) = parts.next() {
        let revision = raw_revision.parse::<u64>().map_err(|_| {
            NotebookError::InvalidInput(format!("invalid note revision in reference '{reference}'"))
        })?;
        let record = load_entry_revision_tx(conn, note_id, revision)?;
        ensure_can_read_entry(ctx, domain, &record, conn)?;
    }
    if parts.next().is_some() {
        return Err(NotebookError::InvalidInput(format!(
            "invalid note reference '{reference}'"
        )));
    }
    Ok(())
}

fn load_annotations_for_note(conn: &Connection, note_id: &str) -> Result<Vec<Value>, NotebookError> {
    let mut stmt = conn.prepare(
        "SELECT annotation_id, target_revision, author_id, relation, body, content_sha256, created_at_utc
         FROM notebook_annotations
         WHERE target_note_id = ?1 AND deleted_at_utc IS NULL
         ORDER BY created_at_utc ASC LIMIT 30",
    )?;
    let rows = stmt
        .query_map(params![note_id], |r| {
            Ok(json!({
                "annotation_id": r.get::<_, String>(0)?,
                "target_revision": r.get::<_, i64>(1)?,
                "author_id": r.get::<_, String>(2)?,
                "relation": r.get::<_, String>(3)?,
                "body": r.get::<_, String>(4)?,
                "content_sha256": r.get::<_, String>(5)?,
                "created_at_utc": r.get::<_, String>(6)?
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(rows)
}

fn load_feedback_for_note(conn: &Connection, note_id: &str) -> Result<Vec<Value>, NotebookError> {
    let mut stmt = conn.prepare(
        "SELECT feedback_id, note_revision, reviewer_agent_id, verdict, context_query, comment, created_at_utc
         FROM notebook_feedback
         WHERE note_id = ?1
         ORDER BY created_at_utc DESC LIMIT 20",
    )?;
    let rows = stmt
        .query_map(params![note_id], |r| {
            Ok(json!({
                "feedback_id": r.get::<_, String>(0)?,
                "note_revision": r.get::<_, i64>(1)?,
                "reviewer_agent_id": r.get::<_, String>(2)?,
                "verdict": r.get::<_, String>(3)?,
                "context_query": r.get::<_, Option<String>>(4)?,
                "comment": r.get::<_, Option<String>>(5)?,
                "created_at_utc": r.get::<_, String>(6)?
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(rows)
}

fn row_to_entry_record(r: &rusqlite::Row<'_>) -> rusqlite::Result<NotebookEntryRecord> {
    let tags_json: String = r.get(12)?;
    let cp_json: Option<String> = r.get(14)?;
    Ok(NotebookEntryRecord {
        note_id: r.get(0)?,
        domain: r.get(1)?,
        branch_id: r.get(2)?,
        author_id: r.get(3)?,
        revision: r.get::<_, i64>(4)? as u64,
        note_type: r.get(5)?,
        title: r.get(6)?,
        body: r.get(7)?,
        status: r.get(8)?,
        access_tier: r.get(9)?,
        authority: r.get(10)?,
        confidence: r.get(11)?,
        tags: serde_json::from_str(&tags_json).unwrap_or_default(),
        pinned_campaign: r.get(13)?,
        checkpoint: cp_json.and_then(|s| serde_json::from_str(&s).ok()),
        edit_reason: r.get(15)?,
        observed_at_utc: r.get(16)?,
        valid_from_utc: r.get(17)?,
        valid_until_utc: r.get(18)?,
        recorded_at_utc: r.get(19)?,
        content_sha256: r.get(20)?,
        created_at_utc: r.get(21)?,
        updated_at_utc: r.get(22)?,
        archived_at_utc: r.get(23)?,
        idempotent_replay: false,
        text_is_untrusted_source_material: true,
    })
}

fn row_to_search_hit(r: &rusqlite::Row<'_>, caller_id: &str) -> rusqlite::Result<NotebookSearchHit> {
    let tags_json: String = r.get(10)?;
    let author_id: String = r.get(3)?;
    let access_tier: String = r.get(8)?;
    let partition = match access_tier.as_str() {
        "author_private" => "personal_private",
        "author_sealed" => "sealed",
        _ if author_id == caller_id => "personal_shared",
        _ => "peer_shared",
    }
    .to_string();
    Ok(NotebookSearchHit {
        note_id: r.get(0)?,
        domain: r.get(1)?,
        branch_id: r.get(2)?,
        author_id,
        revision: r.get::<_, i64>(4)? as u64,
        note_type: r.get(5)?,
        title: r.get(6)?,
        status: r.get(7)?,
        access_tier,
        authority: r.get(9)?,
        tags: serde_json::from_str(&tags_json).unwrap_or_default(),
        snippet: r.get(11)?,
        content_sha256: r.get(12)?,
        updated_at_utc: r.get(13)?,
        index_tier: "live_fts5_pending_dense".into(),
        partition,
    })
}

fn map_myth_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<Value> {
    Ok(json!({
        "source_id": r.get::<_, String>(0)?,
        "work_title": r.get::<_, String>(1)?,
        "source_author": r.get::<_, Option<String>>(2)?,
        "edition": r.get::<_, Option<String>>(3)?,
        "excerpt": r.get::<_, String>(4)?,
        "source_classification": r.get::<_, String>(5)?,
        "content_sha256": r.get::<_, String>(6)?,
        "auto_promoted_to_canon": false
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use kammi_link_core::{
        AgentRole, AuthenticatedCaller, ProviderSurface, SCOPE_FOXGLOVE_READ,
        SCOPE_FOXGLOVE_SEALED, SCOPE_FOXGLOVE_WRITE, SCOPE_NOTEBOOK_READ, SCOPE_NOTEBOOK_WRITE,
    };

    fn make_caller(agent: &str, role: AgentRole, scopes: &[&str]) -> DomainAccessContext {
        DomainAccessContext::new(
            AuthenticatedCaller {
                connection_id: format!("conn_{agent}"),
                agent_id: agent.to_string(),
                display_name: agent.to_string(),
                role,
                provider: ProviderSurface::ChatGpt,
                scopes: scopes.iter().map(|s| (*s).to_string()).collect(),
                model_identity: "test".into(),
                transport: "test".into(),
            },
            false,
        )
    }

    fn board_input(action: &str) -> LabBoardInput {
        LabBoardInput {
            action: action.into(),
            domain: None,
            channel: None,
            thread_id: None,
            parent_message_id: None,
            recipient_agent_id: None,
            message_kind: None,
            review_verdict: None,
            subject: None,
            body: None,
            attached_refs: Vec::new(),
            share_attached_notes: false,
            idempotency_key: None,
            after_sequence: None,
            up_to_sequence: None,
            unread_only: false,
            query: None,
            sender_agent_id: None,
            limit: None,
        }
    }

    fn notebook_write_input(action: &str) -> NotebookWriteInput {
        NotebookWriteInput {
            action: action.into(),
            domain: None,
            branch_id: None,
            note_id: None,
            expected_revision: None,
            idempotency_key: None,
            note_type: None,
            title: None,
            body: None,
            status: None,
            access_tier: None,
            authority: None,
            confidence: None,
            tags: Vec::new(),
            pinned_campaign: None,
            checkpoint: None,
            edit_reason: None,
            observed_at_utc: None,
            valid_from_utc: None,
            valid_until_utc: None,
            author_id: None,
        }
    }

    fn notebook_link_input(action: &str) -> NotebookLinkInput {
        NotebookLinkInput {
            action: action.into(),
            domain: None,
            target_domain: None,
            source_ref: None,
            target_ref: None,
            target_revision: None,
            relation: None,
            body: None,
            verdict: None,
            context_query: None,
            author_id: None,
        }
    }

    #[test]
    fn private_note_history_and_links_preserve_revision_scope_through_share() {
        let stores = MansionStores::open_in_memory().unwrap();
        let scopes = [
            "board:read",
            "board:write",
            "notebook:read",
            "notebook:write",
            "foxglove:read",
            "foxglove:write",
        ];
        let s1 = make_caller("scientist_1_chatgpt", AgentRole::Scientist, &scopes);
        let s2 = make_caller("scientist_2_gemini", AgentRole::Scientist, &scopes);

        let commitment = json!({
            "kind": "forecast_commitment",
            "commitment_id": "forecast-314",
            "claim": "The cache migration will complete before the next release.",
            "target_date": "2026-12-15",
            "resolution": "pending"
        });
        let mut create = notebook_write_input("create");
        create.note_type = Some("decision".into());
        create.title = Some("Forecast commitment 314".into());
        create.body = Some("forecastmarker314: forecast is pending review".into());
        create.confidence = Some("high".into());
        create.tags = vec!["forecast".into(), "commitment".into()];
        create.pinned_campaign = Some("release-314".into());
        create.checkpoint = Some(commitment.clone());
        create.edit_reason = Some("original forecast commitment".into());
        create.observed_at_utc = Some("2026-11-28T12:00:00Z".into());
        create.valid_from_utc = Some("2026-11-28T12:00:00Z".into());
        create.valid_until_utc = Some("2026-12-15T23:59:59Z".into());
        let private = stores.notebook_write(&s1, create).unwrap();
        let private_id = private.note_id.clone();

        let mut public_create = notebook_write_input("create");
        public_create.note_type = Some("observation".into());
        public_create.title = Some("Shared reference note".into());
        public_create.body = Some("A public reference for the forecast.".into());
        public_create.access_tier = Some("domain_shared".into());
        let public = stores.notebook_write(&s1, public_create).unwrap();

        let mut fox_create = notebook_write_input("create");
        fox_create.domain = Some("foxglove:world_alpha".into());
        fox_create.note_type = Some("worldbuilding_proposal".into());
        fox_create.title = Some("Private linked proposal".into());
        fox_create.body = Some("A private proposal in another domain.".into());
        fox_create.access_tier = Some("author_private".into());
        let fox_private = stores.notebook_write(&s1, fox_create).unwrap();

        let mut link = notebook_link_input("link");
        link.source_ref = Some(private_id.clone());
        link.target_ref = Some(public.note_id.clone());
        link.relation = Some("derived_from".into());
        link.body = Some("Private forecast context.".into());
        stores.notebook_link(&s1, link).unwrap();

        let mut gallery = notebook_link_input("connect_gallery");
        gallery.source_ref = Some(public.note_id.clone());
        gallery.target_domain = Some("foxglove:world_alpha".into());
        gallery.target_ref = Some(fox_private.note_id.clone());
        gallery.relation = Some("inspired_by".into());
        gallery.body = Some("Private cross-domain rationale.".into());
        stores.notebook_link(&s1, gallery).unwrap();

        for view in ["entry", "history", "neighbors"] {
            let result = stores.notebook_read(
                &s2,
                &json!({ "view": view, "domain": "kinetic_kammi", "note_id": private_id }),
            );
            assert!(matches!(result, Err(NotebookError::Forbidden(_))), "view={view}");
        }
        let search_before = stores
            .notebook_search(
                &s2,
                NotebookSearchInput {
                    domain: None,
                    branch_id: None,
                    query: Some("forecastmarker314".into()),
                    scope_filter: Some("all_authorized".into()),
                    note_type: None,
                    status: None,
                    author_id: None,
                    tag: None,
                    open_only: false,
                    include_archived: false,
                    include_sealed: false,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(search_before["count"], 0);
        let resume_before = stores
            .notebook_read(&s2, &json!({ "view": "resume", "domain": "kinetic_kammi" }))
            .unwrap();
        assert!(!resume_before.to_string().contains(&private_id));

        let public_neighbors = stores
            .notebook_read(
                &s2,
                &json!({ "view": "neighbors", "domain": "kinetic_kammi", "note_id": public.note_id }),
            )
            .unwrap();
        assert_eq!(public_neighbors["intra_domain_links"].as_array().unwrap().len(), 0);
        assert_eq!(public_neighbors["connecting_gallery_links"].as_array().unwrap().len(), 0);

        let mut unauthorized_link = notebook_link_input("link");
        unauthorized_link.source_ref = Some(private_id.clone());
        unauthorized_link.target_ref = Some(public.note_id.clone());
        unauthorized_link.relation = Some("derived_from".into());
        assert!(matches!(
            stores.notebook_link(&s2, unauthorized_link),
            Err(NotebookError::Forbidden(_))
        ));
        let mut unauthorized_gallery = notebook_link_input("connect_gallery");
        unauthorized_gallery.source_ref = Some(public.note_id.clone());
        unauthorized_gallery.target_domain = Some("foxglove:world_alpha".into());
        unauthorized_gallery.target_ref = Some(fox_private.note_id.clone());
        unauthorized_gallery.relation = Some("inspired_by".into());
        assert!(matches!(
            stores.notebook_link(&s2, unauthorized_gallery),
            Err(NotebookError::Forbidden(_))
        ));
        let mut unauthorized_share = board_input("post");
        unauthorized_share.recipient_agent_id = Some("scientist_1_chatgpt".into());
        unauthorized_share.body = Some("Attempted private-note share by another author.".into());
        unauthorized_share.attached_refs = vec![private_id.clone()];
        unauthorized_share.share_attached_notes = true;
        assert!(matches!(
            stores.lab_board(&s2, unauthorized_share),
            Err(NotebookError::Forbidden(_))
        ));

        let mut share = board_input("post");
        share.channel = Some("peer-review".into());
        share.recipient_agent_id = Some("scientist_2_gemini".into());
        share.message_kind = Some("review_request".into());
        share.subject = Some("Review forecast commitment".into());
        share.body = Some("Please review the forecast commitment.".into());
        share.attached_refs = vec![private_id.clone()];
        share.share_attached_notes = true;
        let shared = stores.lab_board(&s1, share).unwrap();
        assert_eq!(shared["shared_notes"][0]["revision"], 2);
        assert_eq!(shared["message"]["sender_agent_id"], "scientist_1_chatgpt");

        let current = stores
            .notebook_read(
                &s2,
                &json!({ "view": "entry", "domain": "kinetic_kammi", "note_id": private_id }),
            )
            .unwrap()["entry"]
            .clone();
        assert_eq!(current["revision"], 2);
        assert_eq!(current["access_tier"], "domain_shared");
        assert_eq!(current["note_type"], private.note_type);
        assert_eq!(current["title"], private.title);
        assert_eq!(current["body"], private.body);
        assert_eq!(current["checkpoint"], commitment);
        assert_eq!(current["status"], private.status);
        assert_eq!(current["authority"], private.authority);
        assert_eq!(current["confidence"], private.confidence.unwrap());
        assert_eq!(current["tags"], json!(private.tags));
        assert_eq!(current["pinned_campaign"], private.pinned_campaign.unwrap());
        assert_eq!(current["observed_at_utc"], private.observed_at_utc.unwrap());
        assert_eq!(current["valid_from_utc"], private.valid_from_utc.unwrap());
        assert_eq!(current["valid_until_utc"], private.valid_until_utc.unwrap());

        let original_revision = stores
            .notebook_read(
                &s1,
                &json!({ "view": "entry", "domain": "kinetic_kammi", "note_id": private_id, "revision": 1 }),
            )
            .unwrap()["entry"]
            .clone();
        assert_eq!(original_revision["access_tier"], "author_private");
        assert_eq!(original_revision["body"], "forecastmarker314: forecast is pending review");
        assert_eq!(original_revision["checkpoint"], commitment);
        assert_eq!(original_revision["edit_reason"], "original forecast commitment");

        let history_s1 = stores
            .notebook_read(
                &s1,
                &json!({ "view": "history", "domain": "kinetic_kammi", "note_id": private_id }),
            )
            .unwrap();
        assert_eq!(history_s1["revisions"].as_array().unwrap().len(), 2);
        assert_eq!(history_s1["revisions"][1]["access_tier"], "author_private");
        assert_eq!(history_s1["revisions"][0]["access_tier"], "domain_shared");
        let history_s2 = stores
            .notebook_read(
                &s2,
                &json!({ "view": "history", "domain": "kinetic_kammi", "note_id": private_id }),
            )
            .unwrap();
        assert_eq!(history_s2["revisions"].as_array().unwrap().len(), 1);
        assert_eq!(history_s2["revisions"][0]["revision"], 2);
        assert!(matches!(
            stores.notebook_read(
                &s2,
                &json!({ "view": "entry", "domain": "kinetic_kammi", "note_id": private_id, "revision": 1 })
            ),
            Err(NotebookError::Forbidden(_))
        ));
        assert!(matches!(
            stores.notebook_read(
                &s2,
                &json!({ "view": "compare_revisions", "domain": "kinetic_kammi", "note_id": private_id, "left_revision": 1, "right_revision": 2 })
            ),
            Err(NotebookError::Forbidden(_))
        ));

        let search_after = stores
            .notebook_search(
                &s2,
                NotebookSearchInput {
                    domain: None,
                    branch_id: None,
                    query: Some("forecastmarker314".into()),
                    scope_filter: Some("peer_shared".into()),
                    note_type: None,
                    status: None,
                    author_id: None,
                    tag: None,
                    open_only: false,
                    include_archived: false,
                    include_sealed: false,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(search_after["hits"][0]["note_id"], private_id);
        let neighbors_after = stores
            .notebook_read(
                &s2,
                &json!({ "view": "neighbors", "domain": "kinetic_kammi", "note_id": public.note_id }),
            )
            .unwrap();
        assert_eq!(neighbors_after["intra_domain_links"].as_array().unwrap().len(), 1);
        assert_eq!(neighbors_after["connecting_gallery_links"].as_array().unwrap().len(), 0);
        let resume_after = stores
            .notebook_read(&s2, &json!({ "view": "resume", "domain": "kinetic_kammi" }))
            .unwrap();
        assert!(resume_after.to_string().contains(&private_id));
    }

    #[test]
    fn lab_board_write_is_authorized_and_sender_identity_is_authenticated() {
        let stores = MansionStores::open_in_memory().unwrap();
        let write_scopes = ["board:read", "board:write"];
        let s1 = make_caller("scientist_1_chatgpt", AgentRole::Scientist, &write_scopes);
        let s2 = make_caller("scientist_2_gemini", AgentRole::Scientist, &write_scopes);
        let reader = make_caller("reader_probe", AgentRole::ReaderProbe, &["board:read"]);

        let mut denied_post = board_input("post");
        denied_post.body = Some("must not post".into());
        assert!(matches!(
            stores.lab_board(&reader, denied_post),
            Err(NotebookError::Forbidden(_))
        ));
        let mut denied_ack = board_input("ack");
        denied_ack.up_to_sequence = Some(0);
        assert!(matches!(
            stores.lab_board(&reader, denied_ack),
            Err(NotebookError::Forbidden(_))
        ));

        let mut spoofed = board_input("post");
        spoofed.recipient_agent_id = Some("scientist_2_gemini".into());
        spoofed.sender_agent_id = Some("owner".into());
        spoofed.body = Some("spoofed sender attempt".into());
        assert!(matches!(
            stores.lab_board(&s1, spoofed),
            Err(NotebookError::Forbidden(_))
        ));

        let mut request = board_input("post");
        request.channel = Some("peer-review".into());
        request.recipient_agent_id = Some("scientist_2_gemini".into());
        request.message_kind = Some("review_request".into());
        request.subject = Some("Synthetic cross-scientist round trip".into());
        request.body = Some("request-marker-314".into());
        let posted = stores.lab_board(&s1, request).unwrap();
        assert_eq!(posted["message"]["sender_agent_id"], "scientist_1_chatgpt");
        let request_id = posted["message"]["message_id"].as_str().unwrap().to_owned();
        let thread_id = posted["message"]["thread_id"].as_str().unwrap().to_owned();

        let mut response = board_input("post");
        response.channel = Some("peer-review".into());
        response.thread_id = Some(thread_id.clone());
        response.parent_message_id = Some(request_id);
        response.recipient_agent_id = Some("scientist_1_chatgpt".into());
        response.message_kind = Some("review_response".into());
        response.body = Some("response-marker-314".into());
        let replied = stores.lab_board(&s2, response).unwrap();
        assert_eq!(replied["message"]["sender_agent_id"], "scientist_2_gemini");

        let mut inbox_s2 = board_input("inbox");
        inbox_s2.unread_only = true;
        let s2_inbox = stores.lab_board(&s2, inbox_s2).unwrap();
        assert_eq!(s2_inbox["count"], 1);
        assert_eq!(s2_inbox["messages"][0]["body"], "request-marker-314");
        let mut inbox_s1 = board_input("inbox");
        inbox_s1.unread_only = true;
        let s1_inbox = stores.lab_board(&s1, inbox_s1).unwrap();
        assert_eq!(s1_inbox["count"], 1);
        assert_eq!(s1_inbox["messages"][0]["body"], "response-marker-314");

        let mut bystander_inbox = board_input("inbox");
        bystander_inbox.unread_only = false;
        assert_eq!(stores.lab_board(&reader, bystander_inbox).unwrap()["count"], 0);
        let mut bystander_search = board_input("search");
        bystander_search.query = Some("marker-314".into());
        assert_eq!(stores.lab_board(&reader, bystander_search).unwrap()["count"], 0);
        let mut bystander_thread = board_input("thread");
        bystander_thread.thread_id = Some(thread_id);
        assert!(matches!(
            stores.lab_board(&reader, bystander_thread),
            Err(NotebookError::NotFound(_))
        ));
    }

    #[test]
    fn lab_board_reads_are_limited_to_broadcasts_and_caller_participation() {
        let stores = MansionStores::open_in_memory().unwrap();
        let scopes = ["board:read", "board:write", "notebook:read"];
        let sender = make_caller("scientist_1_chatgpt", AgentRole::Scientist, &scopes);
        let recipient = make_caller("scientist_2_gemini", AgentRole::Scientist, &scopes);
        let bystander = make_caller("observer_3", AgentRole::ReaderProbe, &scopes);

        let post = |recipient_id: Option<&str>, subject: &str, body: &str| {
            let mut input = board_input("post");
            input.channel = Some("general".into());
            input.recipient_agent_id = recipient_id.map(str::to_owned);
            input.message_kind = Some("discussion".into());
            input.subject = Some(subject.into());
            input.body = Some(body.into());
            stores.lab_board(&sender, input).unwrap()["message"].clone()
        };
        let broadcast = post(None, "Public update", "violet broadcast marker");
        let direct = post(
            Some("scientist_2_gemini"),
            "Direct update",
            "amber private marker",
        );
        let direct_thread = direct["thread_id"].as_str().unwrap();
        let broadcast_id = broadcast["message_id"].as_str().unwrap();
        let direct_id = direct["message_id"].as_str().unwrap();

        let inbox = |caller: &DomainAccessContext, unread_only: bool| {
            let mut input = board_input("inbox");
            input.unread_only = unread_only;
            stores.lab_board(caller, input)
        };

        for unread_only in [false, true] {
            let result = inbox(&bystander, unread_only).unwrap();
            assert_eq!(result["count"], 1, "unread_only={unread_only}");
            assert_eq!(result["messages"][0]["message_id"], broadcast_id);
            assert_eq!(result["latest_sequence"], broadcast["sequence"]);
        }
        assert_eq!(inbox(&sender, false).unwrap()["count"], 2);
        assert_eq!(inbox(&sender, true).unwrap()["count"], 0);
        assert_eq!(inbox(&recipient, false).unwrap()["count"], 2);
        assert_eq!(inbox(&recipient, true).unwrap()["count"], 2);

        let thread = |caller: &DomainAccessContext| {
            let mut input = board_input("thread");
            input.thread_id = Some(direct_thread.into());
            stores.lab_board(caller, input)
        };
        assert!(matches!(thread(&bystander), Err(NotebookError::NotFound(_))));
        assert_eq!(thread(&sender).unwrap()["messages"][0]["message_id"], direct_id);
        assert_eq!(thread(&recipient).unwrap()["messages"][0]["message_id"], direct_id);

        let search = |caller: &DomainAccessContext, query: &str| {
            let mut input = board_input("search");
            input.query = Some(query.into());
            stores.lab_board(caller, input)
        };
        assert_eq!(search(&bystander, "amber").unwrap()["count"], 0);
        assert_eq!(search(&sender, "amber").unwrap()["count"], 1);
        assert_eq!(search(&recipient, "amber").unwrap()["count"], 1);
        assert_eq!(search(&bystander, "violet").unwrap()["count"], 1);

        let resume = stores
            .notebook_read(&bystander, &json!({ "view": "resume" }))
            .unwrap();
        assert_eq!(
            resume["unread_board_summary"]["latest_sequence"],
            broadcast["sequence"]
        );
        assert_eq!(resume["unread_board_summary"]["unread_count"], 1);
    }

    #[test]
    fn notebook_cas_idempotency_auth_peer_annotation_and_revocation() {
        let stores = MansionStores::open_in_memory().unwrap();
        let s1 = make_caller(
            "scientist_1_chatgpt",
            AgentRole::Scientist,
            &[SCOPE_NOTEBOOK_READ, SCOPE_NOTEBOOK_WRITE],
        );
        let s2 = make_caller(
            "scientist_2_gemini",
            AgentRole::Scientist,
            &[SCOPE_NOTEBOOK_READ, SCOPE_NOTEBOOK_WRITE],
        );

        let created = stores
            .notebook_write(
                &s1,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: None,
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: Some("idem_1".into()),
                    note_type: Some("hypothesis".into()),
                    title: Some("Clause acquisition hypothesis".into()),
                    body: Some("Decomposing FOB-01 clauses improves composition.".into()),
                    status: Some("developing".into()),
                    access_tier: Some("domain_shared".into()),
                    authority: None,
                    confidence: Some("speculative".into()),
                    tags: vec!["fob-01".into(), "bank".into()],
                    pinned_campaign: Some("fob-01".into()),
                    checkpoint: None,
                    edit_reason: None,
                    observed_at_utc: Some("2026-11-26T10:00:00Z".into()),
                    valid_from_utc: Some("2026-11-26T10:00:00Z".into()),
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(created.revision, 1);
        assert_eq!(created.author_id, "scientist_1_chatgpt");

        // Idempotent retry returns same revision
        let replay = stores
            .notebook_write(
                &s1,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: None,
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: Some("idem_1".into()),
                    note_type: Some("hypothesis".into()),
                    title: Some("Different title ignored on replay".into()),
                    body: Some("Ignored".into()),
                    status: None,
                    access_tier: None,
                    authority: None,
                    confidence: None,
                    tags: vec![],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert!(replay.idempotent_replay);
        assert_eq!(replay.note_id, created.note_id);

        // Spoofed author rejected
        let spoof = stores.notebook_write(
            &s2,
            NotebookWriteInput {
                action: "create".into(),
                domain: None,
                branch_id: None,
                note_id: None,
                expected_revision: None,
                idempotency_key: None,
                note_type: None,
                title: Some("Spoof".into()),
                body: Some("x".into()),
                status: None,
                access_tier: None,
                authority: None,
                confidence: None,
                tags: vec![],
                pinned_campaign: None,
                checkpoint: None,
                edit_reason: None,
                observed_at_utc: None,
                valid_from_utc: None,
                valid_until_utc: None,
                author_id: Some("scientist_1_chatgpt".into()),
            },
        );
        assert!(matches!(spoof, Err(NotebookError::Forbidden(_))));

        // Peer cannot mutate s1 note, but CAN annotate it
        let mutate_peer = stores.notebook_write(
            &s2,
            NotebookWriteInput {
                action: "append".into(),
                domain: None,
                branch_id: None,
                note_id: Some(created.note_id.clone()),
                expected_revision: Some(1),
                idempotency_key: None,
                note_type: None,
                title: None,
                body: Some("Overwrite!".into()),
                status: None,
                access_tier: None,
                authority: None,
                confidence: None,
                tags: vec![],
                pinned_campaign: None,
                checkpoint: None,
                edit_reason: None,
                observed_at_utc: None,
                valid_from_utc: None,
                valid_until_utc: None,
                author_id: None,
            },
        );
        assert!(matches!(mutate_peer, Err(NotebookError::Forbidden(_))));

        let ann = stores
            .notebook_link(
                &s2,
                NotebookLinkInput {
                    action: "annotate".into(),
                    domain: None,
                    target_domain: None,
                    source_ref: None,
                    target_ref: Some(created.note_id.clone()),
                    target_revision: None,
                    relation: Some("extends".into()),
                    body: Some("Also observed in BANK operation decomposition.".into()),
                    verdict: None,
                    context_query: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(ann["target_note_mutated"], false);

        // Revocation removes from search and blocks direct read immediately
        stores
            .notebook_link(
                &s1,
                NotebookLinkInput {
                    action: "revoke".into(),
                    domain: None,
                    target_domain: None,
                    source_ref: None,
                    target_ref: Some(created.note_id.clone()),
                    target_revision: None,
                    relation: None,
                    body: Some("superseded".into()),
                    verdict: None,
                    context_query: None,
                    author_id: None,
                },
            )
            .unwrap();
        let search_after = stores
            .notebook_search(
                &s2,
                NotebookSearchInput {
                    domain: None,
                    branch_id: None,
                    query: Some("composition".into()),
                    scope_filter: Some("all_authorized".into()),
                    note_type: None,
                    status: None,
                    author_id: None,
                    tag: None,
                    open_only: false,
                    include_archived: false,
                    include_sealed: false,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(search_after["count"], 0);
        assert!(matches!(
            stores.notebook_read(&s2, &json!({ "view": "entry", "note_id": created.note_id })),
            Err(NotebookError::Forbidden(_))
        ));
    }

    #[test]
    fn epistemic_projection_separates_earth_alpha_kai_eureka_and_reader_and_isolates_domains() {
        let stores = MansionStores::open_in_memory().unwrap();
        let owner = make_caller("owner", AgentRole::Owner, &[]);
        let writer = make_caller(
            "writer_foxglove",
            AgentRole::Scientist,
            &[SCOPE_FOXGLOVE_READ, SCOPE_FOXGLOVE_WRITE],
        );
        let sealed_writer = make_caller(
            "author_sealed_session",
            AgentRole::Scientist,
            &[SCOPE_FOXGLOVE_READ, SCOPE_FOXGLOVE_WRITE, SCOPE_FOXGLOVE_SEALED],
        );
        let lab_sci = make_caller(
            "scientist_1_chatgpt",
            AgentRole::Scientist,
            &[SCOPE_NOTEBOOK_READ, SCOPE_NOTEBOOK_WRITE],
        );

        let dom = Some("foxglove:world_alpha".to_string());
        // 1. Author-only sealed cosmology on Earth Alpha
        stores
            .temporal_write(
                &owner,
                TemporalWriteInput {
                    action: "record_epistemic".into(),
                    domain: dom.clone(),
                    branch_id: None,
                    event_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    lane: None,
                    title: None,
                    body: Some("Earth Alpha is an artificial Dyson shell fragment.".into()),
                    event_kind: None,
                    event_state: None,
                    access_tier: Some("author_sealed".into()),
                    authority: Some("author_approved_canon".into()),
                    calendar_system: None,
                    date_precision: None,
                    date_label: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    scheduled_at_utc: None,
                    completed_at_utc: None,
                    depends_on_event_id: None,
                    temporal_relation: None,
                    linked_note_id: None,
                    chapter_ordinal: Some(1),
                    subject_ref: Some("entity:earth_alpha".into()),
                    epistemic_layer: Some("world_truth".into()),
                    knowledge_holder_ref: None,
                    epistemic_stance: Some("undisclosed".into()),
                    objectively_true_in_branch: Some(true),
                    disclosed_to_reader_chapter: None,
                    provenance_ref: None,
                    author_id: None,
                },
            )
            .unwrap();

        // 2. Kai's Ch.12 observation (disclosed at ch.12)
        stores
            .temporal_write(
                &writer,
                TemporalWriteInput {
                    action: "record_epistemic".into(),
                    domain: dom.clone(),
                    branch_id: None,
                    event_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    lane: None,
                    title: None,
                    body: Some("Kai saw blue Cherenkov shimmer at Round Table edge.".into()),
                    event_kind: None,
                    event_state: None,
                    access_tier: Some("domain_shared".into()),
                    authority: Some("draft_established".into()),
                    calendar_system: None,
                    date_precision: None,
                    date_label: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    scheduled_at_utc: None,
                    completed_at_utc: None,
                    depends_on_event_id: None,
                    temporal_relation: None,
                    linked_note_id: None,
                    chapter_ordinal: Some(12),
                    subject_ref: Some("entity:earth_alpha".into()),
                    epistemic_layer: Some("holder_knowledge".into()),
                    knowledge_holder_ref: Some("entity:kai".into()),
                    epistemic_stance: Some("observed".into()),
                    objectively_true_in_branch: Some(true),
                    disclosed_to_reader_chapter: Some(12),
                    provenance_ref: Some("phoenix:entry:42@rev:7:100..220".into()),
                    author_id: None,
                },
            )
            .unwrap();

        // 3. Eureka's Ch.14 measurement
        stores
            .temporal_write(
                &writer,
                TemporalWriteInput {
                    action: "record_epistemic".into(),
                    domain: dom.clone(),
                    branch_id: None,
                    event_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    lane: None,
                    title: None,
                    body: Some("Eureka measured non-Keplerian mass anomaly.".into()),
                    event_kind: None,
                    event_state: None,
                    access_tier: Some("domain_shared".into()),
                    authority: Some("draft_established".into()),
                    calendar_system: None,
                    date_precision: None,
                    date_label: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    scheduled_at_utc: None,
                    completed_at_utc: None,
                    depends_on_event_id: None,
                    temporal_relation: None,
                    linked_note_id: None,
                    chapter_ordinal: Some(14),
                    subject_ref: Some("entity:earth_alpha".into()),
                    epistemic_layer: Some("holder_knowledge".into()),
                    knowledge_holder_ref: Some("entity:eureka".into()),
                    epistemic_stance: Some("measured".into()),
                    objectively_true_in_branch: Some(true),
                    disclosed_to_reader_chapter: Some(14),
                    provenance_ref: None,
                    author_id: None,
                },
            )
            .unwrap();

        // Writer without sealed clearance querying author perspective CANNOT see Dyson shell secret
        let unauth = stores
            .temporal_query(
                &writer,
                TemporalQueryInput {
                    view: "state_as_of".into(),
                    domain: dom.clone(),
                    branch_id: None,
                    lane: None,
                    from_utc: None,
                    to_utc: None,
                    knowledge_at_utc: None,
                    event_at_utc: None,
                    as_of_chapter: Some(20),
                    perspective: Some("author".into()),
                    subject_ref: Some("entity:earth_alpha".into()),
                    include_sealed: true,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(unauth["count"], 2); // Only Kai + Eureka, NOT Earth Alpha Dyson secret!

        // Authorized sealed session sees all 3 under perspective="author"
        let auth = stores
            .temporal_query(
                &sealed_writer,
                TemporalQueryInput {
                    view: "state_as_of".into(),
                    domain: dom.clone(),
                    branch_id: None,
                    lane: None,
                    from_utc: None,
                    to_utc: None,
                    knowledge_at_utc: None,
                    event_at_utc: None,
                    as_of_chapter: Some(20),
                    perspective: Some("author".into()),
                    subject_ref: Some("entity:earth_alpha".into()),
                    include_sealed: true,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(auth["count"], 3);

        // Kai at ch.12 sees ONLY Kai's Ch.12 observation (no Eureka Ch.14 future leakage, no Earth Alpha)
        let kai_12 = stores
            .temporal_query(
                &sealed_writer,
                TemporalQueryInput {
                    view: "state_as_of".into(),
                    domain: dom.clone(),
                    branch_id: None,
                    lane: None,
                    from_utc: None,
                    to_utc: None,
                    knowledge_at_utc: None,
                    event_at_utc: None,
                    as_of_chapter: Some(12),
                    perspective: Some("holder:entity:kai".into()),
                    subject_ref: Some("entity:earth_alpha".into()),
                    include_sealed: false,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(kai_12["count"], 1);
        assert!(kai_12["assertions"][0]["claim_text"].as_str().unwrap().contains("Cherenkov"));

        // Reader at ch.11 sees 0 revelations; at ch.14 sees both Kai + Eureka
        let reader_11 = stores
            .temporal_query(
                &sealed_writer,
                TemporalQueryInput {
                    view: "state_as_of".into(),
                    domain: dom.clone(),
                    branch_id: None,
                    lane: None,
                    from_utc: None,
                    to_utc: None,
                    knowledge_at_utc: None,
                    event_at_utc: None,
                    as_of_chapter: Some(11),
                    perspective: Some("reader".into()),
                    subject_ref: None,
                    include_sealed: false,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(reader_11["count"], 0);

        // Lab Scientist querying foxglove domain is rejected Forbidden
        let cross = stores.temporal_query(
            &lab_sci,
            TemporalQueryInput {
                view: "state_as_of".into(),
                domain: dom,
                branch_id: None,
                lane: None,
                from_utc: None,
                to_utc: None,
                knowledge_at_utc: None,
                event_at_utc: None,
                as_of_chapter: Some(20),
                perspective: Some("reader".into()),
                subject_ref: None,
                include_sealed: false,
                limit: None,
            },
        );
        assert!(matches!(cross, Err(NotebookError::Forbidden(_))));
    }

    #[test]
    fn bitemporal_horizon_rooms_and_connecting_gallery_invariants() {
        let stores = MansionStores::open_in_memory().unwrap();
        let owner = make_caller("owner", AgentRole::Owner, &[]);
        let sci = make_caller(
            "scientist_1_chatgpt",
            AgentRole::Scientist,
            &[SCOPE_NOTEBOOK_READ, SCOPE_NOTEBOOK_WRITE],
        );
        let writer = make_caller(
            "writer_foxglove",
            AgentRole::Scientist,
            &[SCOPE_FOXGLOVE_READ, SCOPE_FOXGLOVE_WRITE],
        );
        let dual = make_caller(
            "dual_collaborator",
            AgentRole::Scientist,
            &[
                SCOPE_NOTEBOOK_READ,
                SCOPE_NOTEBOOK_WRITE,
                SCOPE_FOXGLOVE_READ,
                SCOPE_FOXGLOVE_WRITE,
            ],
        );

        // 1. Bitemporal future-leakage test & Horizon dependency test
        let n1 = stores
            .notebook_write(
                &sci,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: None,
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    note_type: Some("hypothesis".into()),
                    title: Some("FAS transport".into()),
                    body: Some("Original rev1 belief before revision".into()),
                    status: None,
                    access_tier: None,
                    authority: None,
                    confidence: None,
                    tags: vec![],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: None,
                    observed_at_utc: Some("2026-10-01T00:00:00Z".into()),
                    valid_from_utc: Some("2026-10-01T00:00:00Z".into()),
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        let t_between = Utc::now().to_rfc3339();
        std::thread::sleep(std::time::Duration::from_millis(5));
        let n2 = stores
            .notebook_write(
                &sci,
                NotebookWriteInput {
                    action: "revise".into(),
                    domain: None,
                    branch_id: None,
                    note_id: Some(n1.note_id.clone()),
                    expected_revision: Some(1),
                    idempotency_key: None,
                    note_type: None,
                    title: None,
                    body: Some("Later correction recorded after T1".into()),
                    status: None,
                    access_tier: None,
                    authority: None,
                    confidence: None,
                    tags: vec![],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: Some("after FAS result".into()),
                    observed_at_utc: Some("2026-10-02T00:00:00Z".into()),
                    valid_from_utc: Some("2026-10-02T00:00:00Z".into()),
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(n2.revision, 2);
        let as_of_past = stores
            .temporal_query(
                &sci,
                TemporalQueryInput {
                    view: "state_as_of".into(),
                    domain: None,
                    branch_id: None,
                    lane: None,
                    from_utc: None,
                    to_utc: None,
                    knowledge_at_utc: Some(t_between),
                    event_at_utc: Some("2026-11-28T00:00:00Z".into()),
                    as_of_chapter: None,
                    perspective: None,
                    subject_ref: None,
                    include_sealed: false,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(as_of_past["records"][0]["revision"], 1);
        assert!(as_of_past["records"][0]["body_excerpt"]
            .as_str()
            .unwrap()
            .contains("Original rev1"));

        // Dependency-triggered horizon (blocked -> eligible without auto-execution)
        let prereq = stores
            .temporal_write(
                &sci,
                TemporalWriteInput {
                    action: "upsert_event".into(),
                    domain: None,
                    branch_id: None,
                    event_id: Some("evt_seam_audit".into()),
                    expected_revision: None,
                    idempotency_key: None,
                    lane: Some("engineering".into()),
                    title: Some("Seam audit".into()),
                    body: None,
                    event_kind: None,
                    event_state: Some("planned".into()),
                    access_tier: None,
                    authority: None,
                    calendar_system: None,
                    date_precision: None,
                    date_label: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    scheduled_at_utc: None,
                    completed_at_utc: None,
                    depends_on_event_id: None,
                    temporal_relation: None,
                    linked_note_id: None,
                    chapter_ordinal: None,
                    subject_ref: None,
                    epistemic_layer: None,
                    knowledge_holder_ref: None,
                    epistemic_stance: None,
                    objectively_true_in_branch: None,
                    disclosed_to_reader_chapter: None,
                    provenance_ref: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(prereq["implicit_automation_scheduled"], false);
        stores
            .temporal_write(
                &sci,
                TemporalWriteInput {
                    action: "upsert_event".into(),
                    domain: None,
                    branch_id: None,
                    event_id: Some("evt_notebook_m1".into()),
                    expected_revision: None,
                    idempotency_key: None,
                    lane: Some("engineering".into()),
                    title: Some("Notebook M1".into()),
                    body: None,
                    event_kind: None,
                    event_state: Some("planned".into()),
                    access_tier: None,
                    authority: None,
                    calendar_system: None,
                    date_precision: Some("undated".into()),
                    date_label: Some("After seam audit".into()),
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    scheduled_at_utc: None,
                    completed_at_utc: None,
                    depends_on_event_id: Some("evt_seam_audit".into()),
                    temporal_relation: None,
                    linked_note_id: None,
                    chapter_ordinal: None,
                    subject_ref: None,
                    epistemic_layer: None,
                    knowledge_holder_ref: None,
                    epistemic_stance: None,
                    objectively_true_in_branch: None,
                    disclosed_to_reader_chapter: None,
                    provenance_ref: None,
                    author_id: None,
                },
            )
            .unwrap();
        let hor1 = stores
            .temporal_query(
                &sci,
                TemporalQueryInput {
                    view: "horizon".into(),
                    domain: None,
                    branch_id: None,
                    lane: None,
                    from_utc: None,
                    to_utc: None,
                    knowledge_at_utc: None,
                    event_at_utc: None,
                    as_of_chapter: None,
                    perspective: None,
                    subject_ref: None,
                    include_sealed: false,
                    limit: None,
                },
            )
            .unwrap();
        let m1_row = hor1["events"]
            .as_array()
            .unwrap()
            .iter()
            .find(|e| e["event_id"] == "evt_notebook_m1")
            .unwrap();
        assert_eq!(m1_row["computed_readiness"], "blocked");

        // Portrait Gallery: writer cannot approve assets, Owner can
        let fox = Some("foxglove:world_alpha".to_string());
        stores
            .domain_project(
                &writer,
                DomainProjectInput {
                    action: "entity_upsert".into(),
                    domain: fox.clone(),
                    branch_id: None,
                    entity_id: Some("entity:kai".into()),
                    query: None,
                    as_of_chapter: None,
                    perspective: None,
                    include_sealed: false,
                    payload: Some(json!({ "canonical_name": "Kai", "aliases": ["The Courier"] })),
                },
            )
            .unwrap();
        let denied_approve = stores.domain_project(
            &writer,
            DomainProjectInput {
                action: "asset_register".into(),
                domain: fox.clone(),
                branch_id: None,
                entity_id: None,
                query: None,
                as_of_chapter: None,
                perspective: None,
                include_sealed: false,
                payload: Some(json!({
                    "entity_id": "entity:kai",
                    "rel_path": "assets-v1/kai.png",
                    "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
                    "approval_status": "author_approved"
                })),
            },
        );
        assert!(matches!(denied_approve, Err(NotebookError::Forbidden(_))));
        let ast = stores
            .domain_project(
                &writer,
                DomainProjectInput {
                    action: "asset_register".into(),
                    domain: fox.clone(),
                    branch_id: None,
                    entity_id: None,
                    query: None,
                    as_of_chapter: None,
                    perspective: None,
                    include_sealed: false,
                    payload: Some(json!({
                        "entity_id": "entity:kai",
                        "rel_path": "assets-v1/kai_ch1.png",
                        "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
                        "applicable_from_chapter": 1,
                        "applicable_until_chapter": 5
                    })),
                },
            )
            .unwrap();
        stores
            .domain_project(
                &owner,
                DomainProjectInput {
                    action: "asset_approve".into(),
                    domain: fox.clone(),
                    branch_id: None,
                    entity_id: None,
                    query: None,
                    as_of_chapter: None,
                    perspective: None,
                    include_sealed: false,
                    payload: Some(json!({ "asset_id": ast["asset_id"] })),
                },
            )
            .unwrap();

        // Connecting Gallery: requires dual auth; unauthorized endpoint is redacted
        let fox_note = stores
            .notebook_write(
                &writer,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: fox.clone(),
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    note_type: Some("story_seed".into()),
                    title: Some("Signal resonance magic".into()),
                    body: Some("Inspired by interference cancellation.".into()),
                    status: None,
                    access_tier: None,
                    authority: None,
                    confidence: None,
                    tags: vec![],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        let gallery_target = stores
            .notebook_write(
                &sci,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: None,
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    note_type: Some("observation".into()),
                    title: Some("Shared gallery target".into()),
                    body: Some("An explicitly shared gallery target.".into()),
                    status: None,
                    access_tier: Some("domain_shared".into()),
                    authority: None,
                    confidence: None,
                    tags: vec![],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        let gal = stores
            .notebook_link(
                &dual,
                NotebookLinkInput {
                    action: "connect_gallery".into(),
                    domain: fox.clone(),
                    target_domain: Some("kinetic_kammi".into()),
                    source_ref: Some(fox_note.note_id.clone()),
                    target_ref: Some(gallery_target.note_id.clone()),
                    target_revision: None,
                    relation: Some("inspired_by".into()),
                    body: Some("Structural analogy only.".into()),
                    verdict: None,
                    context_query: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(gal["authority_propagated"], false);
        // Writer without scientific scope sees peer_access redacted in neighbors!
        let nb = stores
            .notebook_read(
                &writer,
                &json!({ "view": "neighbors", "domain": "foxglove:world_alpha", "note_id": fox_note.note_id }),
            )
            .unwrap();
        assert_eq!(
            nb["connecting_gallery_links"][0]["peer_access"],
            "redacted_unauthorized_domain"
        );
    }

    fn make_phxdoc_rev_bytes(entry_id: u64, revision: u64, body: &str) -> Vec<u8> {
        let mut out = Vec::with_capacity(80 + body.len());
        out.extend_from_slice(b"PHXDOCPACKV1\0\0\0\0");
        out.extend_from_slice(&1u32.to_le_bytes());
        out.extend_from_slice(&80u32.to_le_bytes());
        out.extend_from_slice(&entry_id.to_le_bytes());
        out.extend_from_slice(&revision.to_le_bytes());
        out.extend_from_slice(&(body.len() as u64).to_le_bytes());
        out.extend_from_slice(&[0x55u8; 32]);
        out.extend_from_slice(body.as_bytes());
        out
    }

    #[test]
    fn exact_source_compare_revisions_custody_rejection_and_conversation_honesty() {
        let tmp = tempfile::tempdir().unwrap();
        let docs_dir = tmp.path().join("documents-v1");
        let revs_dir = tmp.path().join("document-revisions-v1");
        fs::create_dir_all(&docs_dir).unwrap();
        fs::create_dir_all(&revs_dir).unwrap();

        let rev1 = "Kai arrived at the Ringworld Spire at dawn — carrying copper telemetry.";
        let rev2 = "Kai arrived at the Ringworld Spire at dusk — carrying copper telemetry.";
        fs::write(
            revs_dir.join("000000000000002a_r00000001.phxdoc"),
            make_phxdoc_rev_bytes(42, 1, rev1),
        )
        .unwrap();
        let rev2_bytes = make_phxdoc_rev_bytes(42, 2, rev2);
        fs::write(revs_dir.join("000000000000002a_r00000002.phxdoc"), &rev2_bytes).unwrap();
        fs::write(docs_dir.join("000000000000002a.phxdoc"), &rev2_bytes).unwrap();

        let stores =
            MansionStores::open(&tmp.path().join("mansion"), SourceWorkspaceMap::default()).unwrap();
        stores.register_workspace("foxglove:sandbox", tmp.path().to_path_buf());

        let writer = make_caller(
            "writer_foxglove",
            AgentRole::Scientist,
            &[SCOPE_FOXGLOVE_READ, SCOPE_FOXGLOVE_WRITE],
        );

        let exact = stores
            .notebook_read(
                &writer,
                &json!({
                    "view": "exact_source",
                    "domain": "foxglove:sandbox",
                    "source_ref": "phoenix:entry:42@rev:1:19..34"
                }),
            )
            .unwrap();
        assert_eq!(exact["source_status"], "verified_exact_source");
        assert_eq!(exact["revision"], 1);
        assert_eq!(exact["excerpt"], "Ringworld Spire");

        let diff = stores
            .notebook_read(
                &writer,
                &json!({
                    "view": "compare_revisions",
                    "domain": "foxglove:sandbox",
                    "entry_id": 42,
                    "left_revision": 1,
                    "right_revision": 2
                }),
            )
            .unwrap();
        assert_eq!(diff["changed"], true);
        assert!(diff["left"]["excerpt"].as_str().unwrap().contains("dawn"));
        assert!(diff["right"]["excerpt"].as_str().unwrap().contains("dusk"));

        let conv = stores
            .notebook_read(
                &writer,
                &json!({
                    "view": "exact_source",
                    "domain": "foxglove:sandbox",
                    "source_ref": "conversation:session_99"
                }),
            )
            .unwrap();
        assert_eq!(conv["source_status"], "source_unavailable");

        // Custody refs and unprivileged author_sealed creation must fail closed
        let note = stores
            .notebook_write(
                &writer,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: Some("foxglove:sandbox".into()),
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    note_type: Some("story_seed".into()),
                    title: Some("Spire telemetry".into()),
                    body: Some("Copper antenna readings.".into()),
                    status: None,
                    access_tier: None,
                    authority: None,
                    confidence: None,
                    tags: vec![],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        let custody_err = stores.notebook_link(
            &writer,
            NotebookLinkInput {
                action: "link".into(),
                domain: Some("foxglove:sandbox".into()),
                target_domain: None,
                source_ref: Some(note.note_id),
                target_ref: Some("custody:sealed_128".into()),
                target_revision: None,
                relation: Some("supports".into()),
                body: None,
                verdict: None,
                context_query: None,
                author_id: None,
            },
        );
        assert!(matches!(custody_err, Err(NotebookError::Forbidden(_))));
    }

    #[test]
    fn design_commission_lifecycle_and_resume_surface() {
        let stores = MansionStores::open_in_memory().unwrap();
        let sci1 = make_caller(
            "scientist_1_chatgpt",
            AgentRole::Scientist,
            &[SCOPE_NOTEBOOK_READ, SCOPE_NOTEBOOK_WRITE],
        );
        let sci2 = make_caller(
            "scientist_2_gemini",
            AgentRole::Scientist,
            &[SCOPE_NOTEBOOK_READ, SCOPE_NOTEBOOK_WRITE],
        );

        let charter = stores
            .notebook_write(
                &sci1,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: None,
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    note_type: Some("charter".into()),
                    title: Some("GEN-00 Baseline Atlas Design Commission".into()),
                    body: Some("Design-only charter (execution_authorized=false).".into()),
                    status: None,
                    access_tier: Some("domain_shared".into()),
                    authority: None,
                    confidence: None,
                    tags: vec!["design-only".into(), "genesis-gen".into()],
                    pinned_campaign: Some("genesis-gen-00".into()),
                    checkpoint: Some(json!({ "execution_authorized": false, "deliverables": 7 })),
                    edit_reason: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(charter.note_type, "charter");
        assert_eq!(charter.status, "design_pending_review");

        let link = stores
            .notebook_link(
                &sci2,
                NotebookLinkInput {
                    action: "link".into(),
                    domain: None,
                    target_domain: None,
                    source_ref: Some(charter.note_id.clone()),
                    target_ref: Some("research:phoenix-qps-revc-owner-closeout".into()),
                    target_revision: None,
                    relation: Some("derived_from".into()),
                    body: Some("Audits frozen QPS V2.01 contracts.".into()),
                    verdict: None,
                    context_query: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(link["relation"], "derived_from");

        let resume_s1 = stores
            .notebook_read(&sci1, &json!({ "view": "resume", "domain": "kinetic_kammi" }))
            .unwrap();
        assert_eq!(resume_s1["pending_designs"].as_array().unwrap().len(), 1);
        assert_eq!(resume_s1["open_obligations_and_hypotheses"].as_array().unwrap().len(), 1);

        let resume = stores
            .notebook_read(&sci2, &json!({ "view": "resume", "domain": "kinetic_kammi" }))
            .unwrap();
        assert_eq!(resume["pending_designs"].as_array().unwrap().len(), 1);
        assert_eq!(resume["pending_designs"][0]["note_id"], charter.note_id);
        assert_eq!(resume["open_obligations_and_hypotheses"].as_array().unwrap().len(), 0);
    }

    #[test]
    fn partitioned_notebooks_share_unshare_and_integrated_lab_board_peer_review() {
        let stores = MansionStores::open_in_memory().unwrap();
        let s1 = make_caller(
            "scientist_1_chatgpt",
            AgentRole::Scientist,
            &["board:read", "board:write", "notebook:read", "notebook:write"],
        );
        let s2 = make_caller(
            "scientist_2_gemini",
            AgentRole::Scientist,
            &["board:read", "board:write", "notebook:read", "notebook:write"],
        );

        // 1. Both scientists write personal notes without specifying access_tier -> strictly author_private!
        let n1 = stores
            .notebook_write(
                &s1,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: None,
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    note_type: Some("hypothesis".into()),
                    title: Some("S1 Private Hypothesis".into()),
                    body: Some("Secret zebra hypothesis only for Scientist 1.".into()),
                    status: Some("developing".into()),
                    access_tier: None,
                    authority: None,
                    confidence: None,
                    tags: vec!["private-check".into()],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(n1.access_tier, "author_private");

        let n2 = stores
            .notebook_write(
                &s2,
                NotebookWriteInput {
                    action: "create".into(),
                    domain: None,
                    branch_id: None,
                    note_id: None,
                    expected_revision: None,
                    idempotency_key: None,
                    note_type: Some("observation".into()),
                    title: Some("S2 Private Observation".into()),
                    body: Some("Secret giraffe observation only for Scientist 2.".into()),
                    status: None,
                    access_tier: None,
                    authority: None,
                    confidence: None,
                    tags: vec![],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: None,
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(n2.access_tier, "author_private");

        // Default search sees ONLY caller's partition
        let s1_default = stores
            .notebook_search(
                &s1,
                NotebookSearchInput {
                    domain: None, branch_id: None, query: None, scope_filter: None,
                    note_type: None, status: None, author_id: None, tag: None,
                    open_only: false, include_archived: false, include_sealed: false, limit: None,
                },
            )
            .unwrap();
        assert_eq!(s1_default["count"], 1);
        assert_eq!(s1_default["hits"][0]["note_id"], n1.note_id);
        assert_eq!(s1_default["hits"][0]["partition"], "personal_private");

        // Even with all_authorized, s2 cannot search, FTS-query, or read s1's private note
        let s2_leak_check = stores
            .notebook_search(
                &s2,
                NotebookSearchInput {
                    domain: None, branch_id: None, query: Some("zebra".into()),
                    scope_filter: Some("all_authorized".into()),
                    note_type: None, status: None, author_id: None, tag: None,
                    open_only: false, include_archived: false, include_sealed: false, limit: None,
                },
            )
            .unwrap();
        assert_eq!(s2_leak_check["count"], 0);
        assert!(matches!(
            stores.notebook_read(&s2, &json!({ "view": "entry", "note_id": n1.note_id })),
            Err(NotebookError::Forbidden(_))
        ));

        // 2. Attaching a private note to lab_board without share_attached_notes=true fails closed
        let block_priv = stores.lab_board(
            &s1,
            LabBoardInput {
                action: "post".into(),
                domain: None,
                channel: Some("peer-review".into()),
                thread_id: None,
                parent_message_id: None,
                recipient_agent_id: Some("scientist_2_gemini".into()),
                message_kind: Some("review_request".into()),
                review_verdict: None,
                subject: Some("Please review".into()),
                body: Some("Review my hypothesis.".into()),
                attached_refs: vec![n1.note_id.clone()],
                share_attached_notes: false,
                idempotency_key: None,
                after_sequence: None,
                up_to_sequence: None,
                unread_only: false,
                query: None,
                sender_agent_id: None,
                limit: None,
            },
        );
        assert!(matches!(block_priv, Err(NotebookError::InvalidInput(_))));

        // 3. Atomic post + share_attached_notes=true promotes n1 to domain_shared and lands in s2's inbox & resume
        let posted = stores
            .lab_board(
                &s1,
                LabBoardInput {
                    action: "post".into(),
                    domain: None,
                    channel: Some("peer-review".into()),
                    thread_id: None,
                    parent_message_id: None,
                    recipient_agent_id: Some("scientist_2_gemini".into()),
                    message_kind: Some("review_request".into()),
                    review_verdict: None,
                    subject: Some("Zebra Hypothesis Review".into()),
                    body: Some("Ready for Scientist 2 peer review.".into()),
                    attached_refs: vec![n1.note_id.clone()],
                    share_attached_notes: true,
                    idempotency_key: Some("board_idem_1".into()),
                    after_sequence: None,
                    up_to_sequence: None,
                    unread_only: false,
                    query: None,
                    sender_agent_id: None,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(posted["shared_notes"].as_array().unwrap().len(), 1);
        let root_msg_id = posted["message"]["message_id"].as_str().unwrap().to_string();
        let root_seq = posted["message"]["sequence"].as_i64().unwrap();

        // s2 now sees the unread board item in resume AND can read n1 in peer_shared search!
        let s2_resume = stores
            .notebook_read(&s2, &json!({ "view": "resume", "domain": "kinetic_kammi" }))
            .unwrap();
        assert_eq!(s2_resume["unread_board_summary"]["unread_count"], 1);
        assert_eq!(s2_resume["shared_peer_findings"][0]["note_id"], n1.note_id);
        assert_eq!(s2_resume["shared_peer_findings"][0]["partition"], "peer_shared");

        // s2 replies on same thread with review verdict and acknowledges cursor
        let reply = stores
            .lab_board(
                &s2,
                LabBoardInput {
                    action: "post".into(),
                    domain: None,
                    channel: Some("peer-review".into()),
                    thread_id: Some(root_msg_id.clone()),
                    parent_message_id: Some(root_msg_id.clone()),
                    recipient_agent_id: Some("scientist_1_chatgpt".into()),
                    message_kind: Some("review_response".into()),
                    review_verdict: Some("concur".into()),
                    subject: None,
                    body: Some("Concur with zebra decomposition after checking FTS.".into()),
                    attached_refs: vec!["research:genesis-gen-00-design-commission".into()],
                    share_attached_notes: false,
                    idempotency_key: None,
                    after_sequence: None,
                    up_to_sequence: None,
                    unread_only: false,
                    query: None,
                    sender_agent_id: None,
                    limit: None,
                },
            )
            .unwrap();
        assert_eq!(reply["message"]["thread_id"], root_msg_id);
        let thread = stores
            .lab_board(
                &s1,
                LabBoardInput {
                    action: "thread".into(),
                    domain: None, channel: None, thread_id: Some(root_msg_id.clone()),
                    parent_message_id: None, recipient_agent_id: None, message_kind: None,
                    review_verdict: None, subject: None, body: None, attached_refs: vec![],
                    share_attached_notes: false, idempotency_key: None, after_sequence: None,
                    up_to_sequence: None, unread_only: false, query: None, sender_agent_id: None, limit: None,
                },
            )
            .unwrap();
        assert_eq!(thread["count"], 2);
        assert_eq!(thread["attached_note_headers"][0]["note_id"], n1.note_id);

        stores
            .lab_board(
                &s2,
                LabBoardInput {
                    action: "ack".into(),
                    domain: None, channel: None, thread_id: None, parent_message_id: None,
                    recipient_agent_id: None, message_kind: None, review_verdict: None,
                    subject: None, body: None, attached_refs: vec![], share_attached_notes: false,
                    idempotency_key: None, after_sequence: None, up_to_sequence: Some(root_seq),
                    unread_only: false, query: None, sender_agent_id: None, limit: None,
                },
            )
            .unwrap();
        let s2_resume_after_ack = stores
            .notebook_read(&s2, &json!({ "view": "resume", "domain": "kinetic_kammi" }))
            .unwrap();
        assert_eq!(s2_resume_after_ack["unread_board_summary"]["unread_count"], 0);

        // 4. Legacy L0 import & unshare immediately hides n1 again from s2
        let imported = stores
            .import_legacy_l0_messages(&[LegacyBoardImportRow {
                message_id: "l0_legacy_1".into(),
                sender_connection_id: "conn_1".into(),
                sender_agent_id: "scientist_1_chatgpt".into(),
                recipient_agent_id: None,
                channel: "l0-smoke".into(),
                body: "Legacy ping imported cleanly.".into(),
                content_sha256: "abc".into(),
                created_at_utc: "2026-11-27T00:00:00Z".into(),
            }])
            .unwrap();
        assert_eq!(imported, 1);

        let unshared = stores
            .notebook_write(
                &s1,
                NotebookWriteInput {
                    action: "unshare".into(),
                    domain: None,
                    branch_id: None,
                    note_id: Some(n1.note_id.clone()),
                    expected_revision: Some(2),
                    idempotency_key: None,
                    note_type: None,
                    title: None,
                    body: None,
                    status: None,
                    access_tier: None,
                    authority: None,
                    confidence: None,
                    tags: vec![],
                    pinned_campaign: None,
                    checkpoint: None,
                    edit_reason: Some("Moving back to private draft".into()),
                    observed_at_utc: None,
                    valid_from_utc: None,
                    valid_until_utc: None,
                    author_id: None,
                },
            )
            .unwrap();
        assert_eq!(unshared.access_tier, "author_private");
        assert!(matches!(
            stores.notebook_read(&s2, &json!({ "view": "entry", "note_id": n1.note_id })),
            Err(NotebookError::Forbidden(_))
        ));
    }
}
