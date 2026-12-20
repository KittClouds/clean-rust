//! Pluggable semantic/cognitive memory backend trait.
//!
//! SQLite WAL + FTS5 leads the operational spine (threads, messages, MCP receipts,
//! proposals, vault policies). This trait decouples graph/cognitive memory operations
//! so an in-memory CSR engine (e.g., MenteDB or Phoenix's `WorkingSetGraphV1`) can
//! plug in without altering Phoenix UI or thread storage.

use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};
use std::collections::{HashSet, VecDeque};
use std::sync::{Arc, Mutex};

use crate::StoreError;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MemoryEdgeKind {
    Caused,
    Supports,
    Contradicts,
    Supersedes,
    Derived,
    Related,
}

impl MemoryEdgeKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Caused => "caused",
            Self::Supports => "supports",
            Self::Contradicts => "contradicts",
            Self::Supersedes => "supersedes",
            Self::Derived => "derived",
            Self::Related => "related",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "caused" => Some(Self::Caused),
            "supports" => Some(Self::Supports),
            "contradicts" => Some(Self::Contradicts),
            "supersedes" => Some(Self::Supersedes),
            "derived" => Some(Self::Derived),
            "related" => Some(Self::Related),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MemoryFact {
    pub id: String,
    pub scope: String,
    pub content: String,
    pub confidence: f32,
    pub valid_until_ms: Option<i64>,
    pub source_ref: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MemoryEdgeRecord {
    pub src_id: String,
    pub dst_id: String,
    pub kind: MemoryEdgeKind,
    pub weight: f32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BeliefDelta {
    pub fact_id: String,
    pub delta: f32,
    pub depth: usize,
}

pub trait SemanticMemoryBackend: Send + Sync {
    fn ingest_fact(&self, fact: &MemoryFact) -> Result<(), StoreError>;
    fn link_edge(&self, edge: &MemoryEdgeRecord) -> Result<(), StoreError>;
    fn find_superseded(&self, fact_id: &str) -> Result<Vec<String>, StoreError>;
    fn find_contradictions(&self, fact_id: &str) -> Result<Vec<String>, StoreError>;
    fn propagate_delta(
        &self,
        root_id: &str,
        initial_delta: f32,
        max_depth: usize,
    ) -> Result<Vec<BeliefDelta>, StoreError>;
    fn recall_subgraph(&self, center_id: &str, max_depth: usize)
        -> Result<Vec<String>, StoreError>;
}

/// Baseline SQLite-backed implementation of [`SemanticMemoryBackend`].
#[derive(Clone)]
pub struct SqliteMemoryBackend {
    conn: Arc<Mutex<Connection>>,
}

impl SqliteMemoryBackend {
    pub(crate) fn new(conn: Arc<Mutex<Connection>>) -> Self {
        Self { conn }
    }
}

impl SemanticMemoryBackend for SqliteMemoryBackend {
    fn ingest_fact(&self, fact: &MemoryFact) -> Result<(), StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO memory_facts (id, scope, content, confidence, valid_until_ms, source_ref)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(id) DO UPDATE SET
                scope = excluded.scope,
                content = excluded.content,
                confidence = excluded.confidence,
                valid_until_ms = excluded.valid_until_ms,
                source_ref = excluded.source_ref",
            params![
                fact.id,
                fact.scope,
                fact.content,
                fact.confidence as f64,
                fact.valid_until_ms,
                fact.source_ref,
            ],
        )?;
        Ok(())
    }

    fn link_edge(&self, edge: &MemoryEdgeRecord) -> Result<(), StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO memory_edges (src_id, dst_id, kind, weight)
             VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT(src_id, kind, dst_id) DO UPDATE SET weight = excluded.weight",
            params![
                edge.src_id,
                edge.dst_id,
                edge.kind.as_str(),
                edge.weight as f64
            ],
        )?;
        Ok(())
    }

    fn find_superseded(&self, fact_id: &str) -> Result<Vec<String>, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "WITH RECURSIVE sup(nid) AS (
                SELECT ?1
                UNION
                SELECT e.dst_id FROM memory_edges e JOIN sup ON e.src_id = sup.nid
                WHERE e.kind = 'supersedes'
            )
            SELECT nid FROM sup WHERE nid != ?1",
        )?;
        let rows = stmt
            .query_map(params![fact_id], |r| r.get::<_, String>(0))?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    fn find_contradictions(&self, fact_id: &str) -> Result<Vec<String>, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "SELECT dst_id FROM memory_edges WHERE src_id = ?1 AND kind = 'contradicts'
             UNION
             SELECT src_id FROM memory_edges WHERE dst_id = ?1 AND kind = 'contradicts'",
        )?;
        let rows = stmt
            .query_map(params![fact_id], |r| r.get::<_, String>(0))?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    fn propagate_delta(
        &self,
        root_id: &str,
        initial_delta: f32,
        max_depth: usize,
    ) -> Result<Vec<BeliefDelta>, StoreError> {
        if !initial_delta.is_finite() || initial_delta.abs() < 0.01 || max_depth == 0 {
            return Ok(Vec::new());
        }
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let mut stmt =
            conn.prepare("SELECT dst_id, kind, weight FROM memory_edges WHERE src_id = ?1")?;
        let mut visited = HashSet::new();
        visited.insert(root_id.to_string());
        let mut queue = VecDeque::new();
        queue.push_back((root_id.to_string(), initial_delta, 0usize));
        let mut out = Vec::new();

        while let Some((node, delta, depth)) = queue.pop_front() {
            if depth >= max_depth || out.len() >= 64 {
                break;
            }
            let neighbors: Vec<(String, String, f32)> = stmt
                .query_map(params![node], |r| {
                    Ok((r.get(0)?, r.get(1)?, r.get::<_, f64>(2)? as f32))
                })?
                .collect::<Result<Vec<_>, _>>()?;
            for (dst, kind_str, weight) in neighbors {
                let factor = match MemoryEdgeKind::parse(&kind_str) {
                    Some(MemoryEdgeKind::Caused) => 0.9f32,
                    Some(MemoryEdgeKind::Supports) => 0.5f32,
                    _ => continue,
                };
                let next_delta = delta * weight.clamp(0.0, 1.0) * factor;
                if next_delta.abs() >= 0.01 && visited.insert(dst.clone()) {
                    out.push(BeliefDelta {
                        fact_id: dst.clone(),
                        delta: next_delta,
                        depth: depth + 1,
                    });
                    if out.len() >= 64 {
                        break;
                    }
                    queue.push_back((dst, next_delta, depth + 1));
                }
            }
        }
        Ok(out)
    }

    fn recall_subgraph(
        &self,
        center_id: &str,
        max_depth: usize,
    ) -> Result<Vec<String>, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let depth_cap = max_depth.min(4) as i64;
        let mut stmt = conn.prepare(
            "WITH RECURSIVE bfs(nid, depth) AS (
                SELECT ?1, 0
                UNION
                SELECT e.dst_id, bfs.depth + 1
                FROM memory_edges e
                JOIN bfs ON e.src_id = bfs.nid
                WHERE bfs.depth < ?2
            )
            SELECT DISTINCT nid FROM bfs LIMIT 128",
        )?;
        let rows = stmt
            .query_map(params![center_id, depth_cap], |r| r.get::<_, String>(0))?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }
}
