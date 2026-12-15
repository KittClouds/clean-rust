use std::{path::{Path, PathBuf}, time::{SystemTime, UNIX_EPOCH}};

use anyhow::{Context, Result};
use mentedb::prelude::{AgentId, EdgeType, MemoryEdge, MemoryId, MemoryNode, MemoryType, MenteError};
use mentedb::{CognitiveConfig, MenteDb};
use uuid::Uuid;

use crate::model::{Edge, Record};

pub struct MenteStore { pub db: MenteDb, pub path: PathBuf }

fn memory_id(id: &str) -> MemoryId {
    MemoryId(Uuid::new_v5(&Uuid::NAMESPACE_URL, id.as_bytes()))
}

fn node(r: &Record) -> MemoryNode {
    let mut n = MemoryNode::new(AgentId::nil(), MemoryType::Semantic, r.payload.clone(), Vec::new());
    n.id = memory_id(&r.id);
    n.with_context(format!("{} family {} revision {}", r.id, r.family, r.revision))
}

fn edge(e: &Edge) -> MemoryEdge {
    let edge_type = match e.kind {
        "SUPERSEDES" => EdgeType::Supersedes,
        _ => EdgeType::Related,
    };
    MemoryEdge {
        source: memory_id(&e.src), target: memory_id(&e.dst), edge_type,
        weight: 1.0, created_at: now_micros(), valid_from: None, valid_until: None,
        label: Some(e.kind.to_owned()),
    }
}

fn now_micros() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_micros() as u64
}

impl MenteStore {
    pub fn open(path: &Path) -> Result<Self> {
        let mut cfg = CognitiveConfig::default();
        cfg.write_inference = false;
        cfg.decay_on_recall = false;
        cfg.pain_tracking = false;
        cfg.interference_detection = false;
        cfg.phantom_tracking = false;
        cfg.speculative_cache = false;
        cfg.archival_evaluation = false;
        cfg.memory_dedup = false;
        cfg.always_dedup = false;
        cfg.calibration_enabled = false;
        cfg.entity_boost_enabled = false;
        let db = MenteDb::open_with_config(path, cfg).context("open MenteDB with cognition disabled")?;
        Ok(Self { db, path: path.to_path_buf() })
    }

    pub fn ingest(&self, rows: &[Record], edges: &[Edge]) -> Result<()> {
        for r in rows { self.db.store(node(r)).with_context(|| format!("store {}", r.id))?; }
        for e in edges { self.db.relate(edge(e)).with_context(|| format!("relate {} {}", e.src, e.dst))?; }
        Ok(())
    }

    pub fn get(&self, id: &str) -> Result<Option<Vec<u8>>> {
        match self.db.get_memory(memory_id(id)) {
            Ok(m) => Ok(Some(m.content.into_bytes())),
            Err(MenteError::MemoryNotFound(_)) => Ok(None),
            Err(e) => Err(e.into()),
        }
    }

    pub fn search(&self, term: &str) -> Result<Vec<String>> {
        let (_, rows) = self.db.list_memories(10000, 0, None, None, Some(term))?;
        Ok(rows.into_iter().map(|n| n.context.unwrap_or_default().split_whitespace().next().unwrap_or_default().to_owned()).collect())
    }

    pub fn search_native(&self, term: &str) -> Result<Vec<String>> {
        let ids = self.db.recall_hybrid_at(&[], Some(term), 1000, now_micros(), None, None, None)?;
        let mut found = Vec::with_capacity(ids.len());
        for (id, _) in ids {
            if let Ok(n) = self.db.get_memory(id) {
                if n.content.to_lowercase().contains(&term.to_lowercase()) {
                    found.push(n.context.unwrap_or_default().split_whitespace().next().unwrap_or_default().to_owned());
                }
            }
        }
        Ok(found)
    }

    pub fn traverse(&self, id: &str) -> Result<Vec<String>> {
        let graph = self.db.graph().graph();
        let mut seen = vec![memory_id(id)];
        let mut frontier = vec![memory_id(id)];
        for _ in 0..3 {
            let mut next = Vec::new();
            for source in &frontier {
                for (target, e) in graph.outgoing(*source) {
                    if e.edge_type == EdgeType::Supersedes && !seen.contains(&target) {
                        seen.push(target); next.push(target);
                    }
                }
            }
            frontier = next;
        }
        Ok(seen.into_iter().map(|m|m.to_string()).collect())
    }

    pub fn reopen(&mut self) -> Result<()> {
        self.db.close()?;
        self.db = MenteDb::open_with_config(&self.path, neutral_config())?;
        Ok(())
    }

    pub fn size_bytes(&self) -> u64 { directory_size(&self.path) }
}

fn neutral_config() -> CognitiveConfig {
    let mut cfg = CognitiveConfig::default();
    cfg.write_inference = false;
    cfg.decay_on_recall = false;
    cfg.pain_tracking = false;
    cfg.interference_detection = false;
    cfg.phantom_tracking = false;
    cfg.speculative_cache = false;
    cfg.archival_evaluation = false;
    cfg.memory_dedup = false;
    cfg.always_dedup = false;
    cfg.calibration_enabled = false;
    cfg.entity_boost_enabled = false;
    cfg
}

fn directory_size(path: &Path) -> u64 {
    std::fs::read_dir(path).into_iter().flatten().flatten().map(|entry| {
        let p = entry.path();
        if p.is_dir() { directory_size(&p) } else { entry.metadata().map(|m|m.len()).unwrap_or(0) }
    }).sum()
}
