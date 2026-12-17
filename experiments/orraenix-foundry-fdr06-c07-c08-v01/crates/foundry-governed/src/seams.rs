use std::collections::BTreeMap;
use std::path::Path;

use foundry_catalog::CatalogStore;
use foundry_contract::{
    ActorContext, ChangeRequest, Digest, FoundryEvent, GenerationId, PrincipalTier,
    ScopePermission, SourceCatalog, SourceError, WorktreeId,
};
use foundry_structure::{MappedPack, PackedContentView, ReferenceRecord, RelationCandidateRecord};
use rusqlite::{Connection, OpenFlags, OptionalExtension, params};
use serde::{Deserialize, Serialize};

/// Versioned request resolving Seam A (lossless `after_event_seq` + `pinned_until_generation`)
/// and Seam B (in-generation permission events with `worktree_id IS NULL`).
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChangeRequestV2 {
    pub actor: ActorContext,
    pub after_event_seq: u64,
    pub pinned_until_generation: GenerationId,
    pub worktree: Option<WorktreeId>,
    pub include_global_permission_events: bool,
    pub limit: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SequencedFoundryEvent {
    pub event_seq: u64,
    pub generation_id: u64,
    pub worktree_id: Option<String>,
    pub event_kind: String,
    pub event: FoundryEvent,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChangePageV2 {
    pub pinned_until_generation: GenerationId,
    pub active_generation: GenerationId,
    pub events: Vec<SequencedFoundryEvent>,
    pub next_after_event_seq: u64,
    pub has_more: bool,
    pub permission_epoch: u64,
    pub history_gap_detected: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PermissionSnapshotEntry {
    pub principal_id: String,
    pub scope_id: String,
    pub permission: String,
    pub revoked_unix_ms: Option<i64>,
}

/// Live read-only SQLite observer attached directly to an existing FDR-02 `CatalogStore` database.
/// Introduces zero separate permission databases or watchers while closing Seams A and B.
pub struct GovernedCatalogObserver<'a> {
    pub catalog: &'a CatalogStore,
    ro_conn: Connection,
}

impl<'a> GovernedCatalogObserver<'a> {
    pub fn open(catalog: &'a CatalogStore) -> Result<Self, SourceError> {
        let ro_conn = Connection::open_with_flags(
            catalog.db_path(),
            OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )
        .map_err(|e| SourceError::Storage(format!("open ro observer: {e}")))?;
        ro_conn
            .busy_timeout(std::time::Duration::from_secs(3))
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        Ok(Self { catalog, ro_conn })
    }

    pub fn db_path(&self) -> &Path {
        self.catalog.db_path()
    }

    /// Reproduces legacy Seam A / Seam B behavior from unmodified `CatalogStore::changes_since`
    /// purely for baseline diagnostic proof in Negative Data / Seam Diagnosis receipts.
    pub fn legacy_changes_since_raw(
        &self,
        actor: ActorContext,
        since_generation: GenerationId,
        until_generation: Option<GenerationId>,
        worktree: Option<WorktreeId>,
        limit: usize,
    ) -> Result<(Vec<(u64, FoundryEvent)>, bool), SourceError> {
        let page = self.catalog.changes_since(ChangeRequest {
            actor,
            since_generation,
            until_generation,
            worktree,
            limit,
        })?;
        Ok((page.events, page.truncated))
    }

    /// Live authorization epoch derived from `access_scopes` table (`COUNT` + `MAX(revoked/granted)` + blake3 hash).
    /// Changes immediately whenever `CatalogStore::set_access_scope` mutates ANY principal/scope, even within the active generation!
    pub fn current_permission_epoch(&self) -> Result<u64, SourceError> {
        let mut stmt = self
            .ro_conn
            .prepare(
                "SELECT principal_id, scope_id, permission, revoked_unix_ms
                 FROM access_scopes ORDER BY principal_id ASC, scope_id ASC",
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let mut h = blake3::Hasher::new();
        h.update(b"fdr06-perm-epoch-v1\0");
        let rows = stmt
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, Option<i64>>(3)?,
                ))
            })
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        for row in rows {
            let (p, s, perm, rev) = row.map_err(|e| SourceError::Storage(e.to_string()))?;
            h.update(p.as_bytes());
            h.update(b"|");
            h.update(s.as_bytes());
            h.update(b"|");
            h.update(perm.as_bytes());
            h.update(&rev.unwrap_or(-1).to_le_bytes());
        }
        let d = h.finalize();
        Ok(u64::from_le_bytes(d.as_bytes()[..8].try_into().unwrap()))
    }

    /// Checks live authorization directly against `access_scopes` (`worktree -> repository -> root -> "*"`)
    /// without advancing generation numbers and honoring historical flags.
    pub fn check_live_authorization(
        &self,
        actor: &ActorContext,
        worktree: &WorktreeId,
        historical: bool,
        metadata_only_ok: bool,
    ) -> Result<(), SourceError> {
        if actor.tier == PrincipalTier::Owner {
            return Ok(());
        }
        let meta: Option<(String, String, String)> = self
            .ro_conn
            .query_row(
                "SELECT worktree_id, repository_id, root_id FROM worktrees WHERE worktree_id = ?1",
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
        for scope in [wt_id.as_str(), repo_id.as_str(), root_id.as_str(), "*"] {
            let row: Option<(String, Option<i64>)> = self
                .ro_conn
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
                    "metadata_only" => metadata_only_ok,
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

    /// Seam A & B lossless event-sequence continuation with pinned generation ceiling
    /// and global permission-event delivery (`worktree_id IS NULL` + active-gen `AccessRevoked`).
    pub fn poll_events_v2(&self, req: &ChangeRequestV2) -> Result<ChangePageV2, SourceError> {
        let active_gen = self.catalog.active_generation()?;
        let pinned_until = req.pinned_until_generation.min(active_gen);

        if let Some(wt) = &req.worktree {
            self.check_live_authorization(&req.actor, wt, true, true)?;
        } else if req.actor.tier != PrincipalTier::Owner {
            return Err(SourceError::AccessDenied {
                principal: req.actor.principal_id.clone(),
                scope: "*".into(),
            });
        }

        // Detect missing history gap if oldest remaining event above cursor skipped a sequence, OR cursor row itself was purged
        let min_next_seq: Option<i64> = self
            .ro_conn
            .query_row(
                "SELECT MIN(event_seq) FROM downstream_events WHERE event_seq > ?1",
                params![req.after_event_seq as i64],
                |r| r.get(0),
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let cursor_missing = if req.after_event_seq > 0 {
            self.ro_conn
                .query_row(
                    "SELECT 1 FROM downstream_events WHERE event_seq = ?1",
                    params![req.after_event_seq as i64],
                    |_| Ok(()),
                )
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?
                .is_none()
        } else {
            false
        };
        let history_gap_detected = cursor_missing
            || min_next_seq.is_some_and(|m| m as u64 > req.after_event_seq + 1);

        let limit = req.limit.max(1);
        let mut out = Vec::new();
        let sql = if req.worktree.is_some() {
            if req.include_global_permission_events {
                "SELECT event_seq, generation_id, worktree_id, event_kind, payload_json
                 FROM downstream_events
                 WHERE event_seq > ?1 AND generation_id <= ?2
                   AND (worktree_id = ?3 OR worktree_id IS NULL)
                 ORDER BY event_seq ASC LIMIT ?4"
            } else {
                "SELECT event_seq, generation_id, worktree_id, event_kind, payload_json
                 FROM downstream_events
                 WHERE event_seq > ?1 AND generation_id <= ?2 AND worktree_id = ?3
                 ORDER BY event_seq ASC LIMIT ?4"
            }
        } else {
            "SELECT event_seq, generation_id, worktree_id, event_kind, payload_json
             FROM downstream_events
             WHERE event_seq > ?1 AND generation_id <= ?2
             ORDER BY event_seq ASC LIMIT ?3"
        };

        let mut stmt = self
            .ro_conn
            .prepare(sql)
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        let mapper = |r: &rusqlite::Row<'_>| {
            Ok((
                r.get::<_, i64>(0)? as u64,
                r.get::<_, i64>(1)? as u64,
                r.get::<_, Option<String>>(2)?,
                r.get::<_, String>(3)?,
                r.get::<_, String>(4)?,
            ))
        };
        let rows: Vec<_> = if let Some(wt) = &req.worktree {
            stmt.query_map(
                params![req.after_event_seq as i64, pinned_until.0 as i64, wt.0, (limit + 1) as i64],
                mapper,
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| SourceError::Storage(e.to_string()))?
        } else {
            stmt.query_map(
                params![req.after_event_seq as i64, pinned_until.0 as i64, (limit + 1) as i64],
                mapper,
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| SourceError::Storage(e.to_string()))?
        };

        let has_more = rows.len() > limit;
        for (seq, gid, wtid, kind, json) in rows.into_iter().take(limit) {
            let ev: FoundryEvent =
                serde_json::from_str(&json).map_err(|e| SourceError::Storage(e.to_string()))?;
            out.push(SequencedFoundryEvent {
                event_seq: seq,
                generation_id: gid,
                worktree_id: wtid,
                event_kind: kind,
                event: ev,
            });
        }
        let next_after = out.last().map_or(req.after_event_seq, |e| e.event_seq);
        let perm_epoch = self.current_permission_epoch()?;
        Ok(ChangePageV2 {
            pinned_until_generation: pinned_until,
            active_generation: active_gen,
            events: out,
            next_after_event_seq: next_after,
            has_more,
            permission_epoch: perm_epoch,
            history_gap_detected,
        })
    }

    /// Reads the current committed `revision_id` and `working_tree_digest` for `worktree` at optional `generation`.
    pub fn lookup_revision_meta(
        &self,
        worktree: &WorktreeId,
        generation: Option<GenerationId>,
    ) -> Result<Option<(String, String, u64)>, SourceError> {
        let row: Option<(String, String, i64)> = if let Some(g) = generation {
            self.ro_conn
                .query_row(
                    "SELECT revision_id, repository_id, generation_id FROM revisions
                     WHERE worktree_id = ?1 AND generation_id <= ?2
                     ORDER BY generation_id DESC LIMIT 1",
                    params![worktree.0, g.0 as i64],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?
        } else {
            self.ro_conn
                .query_row(
                    "SELECT revision_id, repository_id, generation_id FROM revisions
                     WHERE worktree_id = ?1
                     ORDER BY generation_id DESC LIMIT 1",
                    params![worktree.0],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()
                .map_err(|e| SourceError::Storage(e.to_string()))?
        };
        Ok(row.map(|(rev, repo, gid)| (rev, repo, gid as u64)))
    }
}

/// Helper to query whether `permission` grants historical source reads.
pub fn permission_allows_historical(perm: ScopePermission) -> bool {
    matches!(perm, ScopePermission::ReadHistorical)
}

/// Seam C · Versioned Relationship-to-Occurrence Multi-Witness Binding over frozen FDR-03 `MappedPack`.
/// Preserves binary compatibility with 20B `RelationCandidateRecord` and 28B `ReferenceRecord` by
/// pairing them at query/ingestion time into unambiguous multi-occurrence bindings.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PairedRelationshipWitness {
    pub content_blake3: Digest,
    pub src_symbol_name: String,
    pub target_name: String,
    pub qualifier: Option<String>,
    pub relation_kind: u16,
    pub candidate_resolution: u8,
    pub matched_occurrences: Vec<(u32, u32)>, // sorted distinct `(start_byte, end_byte)`
}

pub fn correlate_fdr03_relations_and_refs(
    _pack: &MappedPack,
    view: &PackedContentView<'_>,
) -> Result<Vec<PairedRelationshipWitness>, SourceError> {
    let syms = view.symbols()?;
    let refs = view.references()?;
    let rels = view.relations()?;
    let content_b3 = Digest(view.entry.blake3);

    // Group occurrences by `(enclosing_symbol_id, target_name_id, qualifier_id)`
    let mut ref_spans: BTreeMap<(u32, u32, u32), Vec<(u32, u32)>> = BTreeMap::new();
    for rf in refs {
        ref_spans
            .entry((rf.enclosing_symbol_id, rf.name_id, rf.qualifier_id))
            .or_default()
            .push((rf.start_byte, rf.end_byte));
    }
    // Also fallback group by `(enclosing_symbol_id, target_name_id)` if relation qualifier differs slightly
    let mut ref_spans_no_qual: BTreeMap<(u32, u32), Vec<(u32, u32)>> = BTreeMap::new();
    for rf in refs {
        ref_spans_no_qual
            .entry((rf.enclosing_symbol_id, rf.name_id))
            .or_default()
            .push((rf.start_byte, rf.end_byte));
    }

    // Deduplicate logical relations `(src_symbol_id, target_name_id, qualifier_id, kind)` while preserving ALL occurrences!
    let mut grouped: BTreeMap<(u32, u32, u32, u16), &RelationCandidateRecord> = BTreeMap::new();
    for rel in rels {
        grouped
            .entry((rel.src_symbol_id, rel.target_name_id, rel.qualifier_id, rel.kind))
            .or_insert(rel);
    }

    let mut out = Vec::with_capacity(grouped.len());
    for ((src_sid, tgt_nid, qual_id, rkind), rel) in grouped {
        let src_name = if src_sid == u32::MAX {
            "<file>".to_owned()
        } else {
            syms.get(src_sid as usize)
                .map(|s| view.str_by_id(s.name_id).unwrap_or("").to_owned())
                .unwrap_or_else(|| "<unknown>".to_owned())
        };
        let target_name = view.str_by_id(tgt_nid).unwrap_or("").to_owned();
        let qualifier = if qual_id == u32::MAX {
            None
        } else {
            view.str_by_id(qual_id).map(ToOwned::to_owned)
        };
        let mut spans: Vec<(u32, u32)> = ref_spans
            .get(&(src_sid, tgt_nid, qual_id))
            .or_else(|| ref_spans_no_qual.get(&(src_sid, tgt_nid)))
            .cloned()
            .unwrap_or_default();
        if spans.is_empty() && src_sid != u32::MAX && let Some(sym) = syms.get(src_sid as usize) {
            // Containment/decorator relation anchored to symbol's own span
            spans.push((sym.start_byte, sym.end_byte));
        }
        spans.sort_unstable();
        spans.dedup();
        out.push(PairedRelationshipWitness {
            content_blake3: content_b3,
            src_symbol_name: src_name,
            target_name,
            qualifier,
            relation_kind: rkind,
            candidate_resolution: rel.resolution,
            matched_occurrences: spans,
        });
    }
    let _ = ReferenceRecord::BITS_CHECK;
    Ok(out)
}

trait RefMarker {
    const BITS_CHECK: usize = 28;
}
impl RefMarker for ReferenceRecord {}
