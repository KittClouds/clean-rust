use std::collections::{BTreeMap, BTreeSet};

use foundry_chrysalis::{ApproximateSearchMeta, DirectoryHit, SymbolDirectory, SymbolPosting};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct SymbolDocKey {
    pub worktree_idx: u16,
    pub file_path: String,
    pub qualified_name: String,
    pub start_byte: u32,
}

impl SymbolDocKey {
    pub fn from_posting(p: &SymbolPosting) -> Self {
        Self {
            worktree_idx: p.worktree_idx,
            file_path: p.file_path.clone(),
            qualified_name: p.qualified_name.clone(),
            start_byte: p.start_byte,
        }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct ChrysalisMaintenanceStats {
    pub generation: u64,
    pub active_postings: usize,
    pub tombstoned_base_postings: usize,
    pub delta_postings: usize,
    pub compactions: u64,
}

/// Incremental Chrysalis maintainer using a base shard directory + tombstoned file slots +
/// rebuilt small delta `SymbolDirectory` overlays (`IncrementalFstMap` + `ApproximateDictionary`),
/// plus periodic compaction when delta grows beyond threshold.
pub struct ChrysalisMaintainer {
    generation: u64,
    compaction_delta_threshold: usize,
    base_dir: Option<SymbolDirectory>,
    base_tombstones: Vec<bool>,
    base_file_indices: HashMap<String, Vec<usize>>,
    delta_by_file: BTreeMap<String, Vec<SymbolPosting>>,
    delta_dir: Option<SymbolDirectory>,
    delta_dirty: bool,
    compactions: u64,
}

impl ChrysalisMaintainer {
    pub fn new(compaction_delta_threshold: usize) -> Self {
        Self {
            generation: 0,
            compaction_delta_threshold: compaction_delta_threshold.max(128),
            base_dir: None,
            base_tombstones: Vec::new(),
            base_file_indices: HashMap::new(),
            delta_by_file: BTreeMap::new(),
            delta_dir: None,
            delta_dirty: false,
            compactions: 0,
        }
    }

    pub fn build_cold(postings: Vec<SymbolPosting>, compaction_delta_threshold: usize) -> Result<Self, String> {
        let mut by_file: HashMap<String, Vec<usize>> = HashMap::new();
        for (i, p) in postings.iter().enumerate() {
            by_file.entry(p.file_path.clone()).or_default().push(i);
        }
        let tombstones = vec![false; postings.len()];
        let base_dir = SymbolDirectory::build(postings)?;
        Ok(Self {
            generation: 1,
            compaction_delta_threshold: compaction_delta_threshold.max(128),
            base_dir: Some(base_dir),
            base_tombstones: tombstones,
            base_file_indices: by_file,
            delta_by_file: BTreeMap::new(),
            delta_dir: None,
            delta_dirty: false,
            compactions: 0,
        })
    }

    /// Replaces or removes all symbol postings for `file_path` without rebuilding unaffected files.
    pub fn upsert_file_postings(&mut self, file_path: &str, mut new_postings: Vec<SymbolPosting>) -> Result<(), String> {
        if let Some(old_idxs) = self.base_file_indices.remove(file_path) {
            for idx in old_idxs {
                if idx < self.base_tombstones.len() {
                    self.base_tombstones[idx] = true;
                }
            }
        }
        if new_postings.is_empty() {
            self.delta_by_file.remove(file_path);
        } else {
            for p in &mut new_postings {
                p.file_path = file_path.to_owned();
            }
            self.delta_by_file.insert(file_path.to_owned(), new_postings);
        }
        self.delta_dirty = true;
        self.generation += 1;

        let delta_len: usize = self.delta_by_file.values().map(Vec::len).sum();
        if delta_len >= self.compaction_delta_threshold {
            self.compact()?;
        }
        Ok(())
    }

    pub fn compact(&mut self) -> Result<(), String> {
        let mut merged = self.live_postings();
        merged.sort_by(|a, b| {
            a.worktree_idx
                .cmp(&b.worktree_idx)
                .then_with(|| a.file_path.cmp(&b.file_path))
                .then_with(|| a.start_byte.cmp(&b.start_byte))
                .then_with(|| a.qualified_name.cmp(&b.qualified_name))
        });
        for (i, p) in merged.iter_mut().enumerate() {
            p.doc_id = i as u32;
        }
        let mut by_file: HashMap<String, Vec<usize>> = HashMap::new();
        for (i, p) in merged.iter().enumerate() {
            by_file.entry(p.file_path.clone()).or_default().push(i);
        }
        let tombstones = vec![false; merged.len()];
        let dir = SymbolDirectory::build(merged)?;
        self.base_dir = Some(dir);
        self.base_tombstones = tombstones;
        self.base_file_indices = by_file;
        self.delta_by_file.clear();
        self.delta_dir = None;
        self.delta_dirty = false;
        self.compactions += 1;
        Ok(())
    }

    fn ensure_delta_built(&mut self) -> Result<(), String> {
        if !self.delta_dirty {
            return Ok(());
        }
        if self.delta_by_file.is_empty() {
            self.delta_dir = None;
        } else {
            let mut flat = Vec::new();
            for list in self.delta_by_file.values() {
                flat.extend(list.iter().cloned());
            }
            self.delta_dir = Some(SymbolDirectory::build(flat)?);
        }
        self.delta_dirty = false;
        Ok(())
    }

    pub fn live_postings(&self) -> Vec<SymbolPosting> {
        let mut out = Vec::new();
        if let Some(base) = &self.base_dir {
            for (i, p) in base.postings().iter().enumerate() {
                if !self.base_tombstones[i] {
                    out.push(p.clone());
                }
            }
        }
        for list in self.delta_by_file.values() {
            out.extend(list.iter().cloned());
        }
        out
    }

    pub fn lookup_exact_or_normalized(&mut self, query: &str, limit: usize) -> Result<Vec<(DirectoryHit, SymbolPosting)>, String> {
        self.ensure_delta_built()?;
        let over_limit = limit.saturating_mul(3).max(32);
        let mut combined: Vec<(DirectoryHit, SymbolPosting)> = Vec::new();
        let mut seen = BTreeSet::new();

        if let Some(base) = &self.base_dir {
            let posts = base.postings();
            for h in base.lookup_exact_or_normalized(query, over_limit) {
                let idx = h.posting_idx as usize;
                if idx < self.base_tombstones.len() && !self.base_tombstones[idx] {
                    let p = posts[idx].clone();
                    if seen.insert(SymbolDocKey::from_posting(&p)) {
                        combined.push((h, p));
                    }
                }
            }
        }
        if let Some(delta) = &self.delta_dir {
            let posts = delta.postings();
            for h in delta.lookup_exact_or_normalized(query, over_limit) {
                let p = posts[h.posting_idx as usize].clone();
                if seen.insert(SymbolDocKey::from_posting(&p)) {
                    combined.push((h, p));
                }
            }
        }

        combined.sort_by(|a, b| {
            a.0.match_kind
                .cmp(&b.0.match_kind)
                .then_with(|| b.0.score.total_cmp(&a.0.score))
                .then_with(|| a.1.doc_id.cmp(&b.1.doc_id))
        });
        combined.truncate(limit.max(1));
        Ok(combined)
    }

    pub fn complete_prefix(&mut self, prefix: &str, limit: usize) -> Result<Vec<(DirectoryHit, SymbolPosting)>, String> {
        self.ensure_delta_built()?;
        let over_limit = limit.saturating_mul(3).max(32);
        let mut combined: Vec<(DirectoryHit, SymbolPosting)> = Vec::new();
        let mut seen = BTreeSet::new();

        if let Some(base) = &self.base_dir {
            let posts = base.postings();
            for h in base.complete_prefix(prefix, over_limit) {
                let idx = h.posting_idx as usize;
                if idx < self.base_tombstones.len() && !self.base_tombstones[idx] {
                    let p = posts[idx].clone();
                    if seen.insert(SymbolDocKey::from_posting(&p)) {
                        combined.push((h, p));
                    }
                }
            }
        }
        if let Some(delta) = &self.delta_dir {
            let posts = delta.postings();
            for h in delta.complete_prefix(prefix, over_limit) {
                let p = posts[h.posting_idx as usize].clone();
                if seen.insert(SymbolDocKey::from_posting(&p)) {
                    combined.push((h, p));
                }
            }
        }

        combined.sort_by(|a, b| {
            b.0.score
                .total_cmp(&a.0.score)
                .then_with(|| a.1.symbol_name.cmp(&b.1.symbol_name))
        });
        combined.truncate(limit.max(1));
        Ok(combined)
    }

    pub fn search_approximate(
        &mut self,
        query: &str,
        max_radius: u8,
        limit: usize,
    ) -> Result<(Vec<(DirectoryHit, SymbolPosting)>, ApproximateSearchMeta), String> {
        self.ensure_delta_built()?;
        let over_limit = limit.saturating_mul(3).max(32);
        let mut combined: Vec<(DirectoryHit, SymbolPosting)> = Vec::new();
        let mut seen = BTreeSet::new();
        let mut meta = ApproximateSearchMeta {
            complete: true,
            truncated_reason: None,
        };

        if let Some(base) = &self.base_dir {
            let posts = base.postings();
            let (hits, m) = base.search_approximate(query, max_radius, over_limit)?;
            if !m.complete {
                meta = m;
            }
            for h in hits {
                let idx = h.posting_idx as usize;
                if idx < self.base_tombstones.len() && !self.base_tombstones[idx] {
                    let p = posts[idx].clone();
                    if seen.insert(SymbolDocKey::from_posting(&p)) {
                        combined.push((h, p));
                    }
                }
            }
        }
        if let Some(delta) = &self.delta_dir {
            let posts = delta.postings();
            let (hits, m) = delta.search_approximate(query, max_radius, over_limit)?;
            if !m.complete {
                meta = m;
            }
            for h in hits {
                let p = posts[h.posting_idx as usize].clone();
                if seen.insert(SymbolDocKey::from_posting(&p)) {
                    combined.push((h, p));
                }
            }
        }

        combined.sort_by(|a, b| {
            a.0.edit_distance
                .cmp(&b.0.edit_distance)
                .then_with(|| b.0.score.total_cmp(&a.0.score))
                .then_with(|| a.1.qualified_name.cmp(&b.1.qualified_name))
        });
        combined.truncate(limit.max(1));
        Ok((combined, meta))
    }

    pub fn generation(&self) -> u64 {
        self.generation
    }

    pub fn stats(&self) -> ChrysalisMaintenanceStats {
        let base_live = self.base_tombstones.iter().filter(|&&t| !t).count();
        let tomb = self.base_tombstones.len().saturating_sub(base_live);
        let delta: usize = self.delta_by_file.values().map(Vec::len).sum();
        ChrysalisMaintenanceStats {
            generation: self.generation,
            active_postings: base_live + delta,
            tombstoned_base_postings: tomb,
            delta_postings: delta,
            compactions: self.compactions,
        }
    }
}
