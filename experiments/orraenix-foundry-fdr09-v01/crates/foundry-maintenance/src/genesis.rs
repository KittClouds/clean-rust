use std::cmp::Ordering;
use std::collections::BinaryHeap;

use foundry_genesis::{Bm25FieldWeights, CodeIndexDocument, CodePosting, GenesisExecutionMode, LexicalHit, tokenize_code};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct GenesisMaintenanceStats {
    pub generation: u64,
    pub live_docs: usize,
    pub total_postings: usize,
    pub term_count: usize,
    pub dirty_terms_resorted: u64,
}

#[derive(Clone, Debug)]
struct DocSlot {
    live: bool,
    doc: CodeIndexDocument,
    weighted_dl: f32,
    terms: Vec<String>,
}

#[derive(Clone, Debug)]
struct TermPostingList {
    postings: Vec<CodePosting>,
    dirty_sort: bool,
}

#[derive(Clone, Debug)]
struct HeapItem<'a> {
    doc_id: u32,
    score: f64,
    file_path: &'a str,
    start_byte: u32,
    qualified_name: &'a str,
}

impl PartialEq for HeapItem<'_> {
    fn eq(&self, other: &Self) -> bool {
        self.doc_id == other.doc_id && self.score.to_bits() == other.score.to_bits()
    }
}
impl Eq for HeapItem<'_> {}
impl PartialOrd for HeapItem<'_> {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for HeapItem<'_> {
    fn cmp(&self, other: &Self) -> Ordering {
        other
            .score
            .total_cmp(&self.score)
            .then_with(|| self.file_path.cmp(other.file_path))
            .then_with(|| self.start_byte.cmp(&other.start_byte))
            .then_with(|| self.qualified_name.cmp(other.qualified_name))
            .then_with(|| self.doc_id.cmp(&other.doc_id))
    }
}

/// Incremental mutable-posting BM25F engine matching `GenesisCodeIndex::build` arithmetic identically
/// without rebuilding unaffected documents on edits, deletes, or additions.
pub struct GenesisMaintainer {
    generation: u64,
    weights: Bm25FieldWeights,
    slots: Vec<DocSlot>,
    live_count: usize,
    sum_dl: f64,
    file_to_doc_ids: HashMap<String, Vec<u32>>,
    terms: HashMap<String, TermPostingList>,
    dirty_terms: HashSet<String>,
    dirty_terms_resorted: u64,
}

impl GenesisMaintainer {
    pub fn new(weights: Bm25FieldWeights) -> Self {
        Self {
            generation: 0,
            weights,
            slots: Vec::new(),
            live_count: 0,
            sum_dl: 0.0,
            file_to_doc_ids: HashMap::new(),
            terms: HashMap::new(),
            dirty_terms: HashSet::new(),
            dirty_terms_resorted: 0,
        }
    }

    pub fn build_cold(docs: Vec<CodeIndexDocument>, weights: Bm25FieldWeights) -> Self {
        let mut m = Self::new(weights);
        m.ingest_docs_internal(docs);
        m.sort_dirty_terms();
        m.generation = 1;
        m
    }

    fn ingest_docs_internal(&mut self, docs: Vec<CodeIndexDocument>) {
        let mut per_doc: HashMap<String, (u16, u16, u16, u16)> = HashMap::new();
        for mut doc in docs {
            let doc_id = self.slots.len() as u32;
            doc.doc_id = doc_id;
            per_doc.clear();
            let mut weighted_len = 0.0f32;

            for t in tokenize_code(&doc.qualified_name) {
                weighted_len += self.weights.qualified_name;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.0 = e.0.saturating_add(2);
            }
            for t in tokenize_code(&doc.symbol_name) {
                weighted_len += self.weights.symbol_name;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.0 = e.0.saturating_add(2);
            }
            for t in tokenize_code(&doc.signature) {
                weighted_len += self.weights.signature;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.1 = e.1.saturating_add(1);
            }
            for t in tokenize_code(&doc.documentation) {
                weighted_len += self.weights.documentation;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.1 = e.1.saturating_add(1);
            }
            for t in tokenize_code(&doc.file_path) {
                weighted_len += self.weights.path;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.2 = e.2.saturating_add(1);
            }
            for t in tokenize_code(&doc.body_text) {
                weighted_len += self.weights.body;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.3 = e.3.saturating_add(1);
            }

            let dl = weighted_len.max(1.0);
            self.sum_dl += dl as f64;
            self.live_count += 1;

            let mut doc_terms = Vec::with_capacity(per_doc.len());
            for (term, (ti, tsd, tp, tb)) in per_doc.drain() {
                doc_terms.push(term.clone());
                self.dirty_terms.insert(term.clone());
                let entry = self.terms.entry(term).or_insert_with(|| TermPostingList {
                    postings: Vec::new(),
                    dirty_sort: true,
                });
                entry.dirty_sort = true;
                entry.postings.push(CodePosting {
                    doc_id,
                    tf_ident: ti,
                    tf_sig_doc: tsd,
                    tf_path: tp,
                    tf_body: tb,
                });
            }

            self.file_to_doc_ids
                .entry(doc.file_path.clone())
                .or_default()
                .push(doc_id);
            self.slots.push(DocSlot {
                live: true,
                doc,
                weighted_dl: dl,
                terms: doc_terms,
            });
        }
    }

    /// Incrementally updates only the documents belonging to `file_path`.
    pub fn upsert_file_docs(&mut self, file_path: &str, new_docs: Vec<CodeIndexDocument>) {
        if let Some(old_ids) = self.file_to_doc_ids.remove(file_path) {
            for doc_id in old_ids {
                if let Some(slot) = self.slots.get_mut(doc_id as usize)
                    && slot.live
                {
                    slot.live = false;
                    self.live_count = self.live_count.saturating_sub(1);
                    self.sum_dl = (self.sum_dl - slot.weighted_dl as f64).max(0.0);
                    for term in slot.terms.drain(..) {
                        if let Some(tpl) = self.terms.get_mut(&term) {
                            tpl.postings.retain(|p| p.doc_id != doc_id);
                            tpl.dirty_sort = true;
                            self.dirty_terms.insert(term);
                        }
                    }
                }
            }
        }
        if !new_docs.is_empty() {
            self.ingest_docs_internal(new_docs);
        }
        self.generation += 1;
    }

    fn sort_dirty_terms(&mut self) {
        for term in self.dirty_terms.drain() {
            if let Some(tpl) = self.terms.get_mut(&term) {
                if tpl.postings.is_empty() {
                    self.terms.remove(&term);
                    continue;
                }
                if tpl.dirty_sort {
                    tpl.postings.sort_by(|a, b| {
                        let sa = (a.tf_ident as u32) * 4 + (a.tf_sig_doc as u32) * 2 + (a.tf_path as u32);
                        let sb = (b.tf_ident as u32) * 4 + (b.tf_sig_doc as u32) * 2 + (b.tf_path as u32);
                        sb.cmp(&sa).then_with(|| a.doc_id.cmp(&b.doc_id))
                    });
                    tpl.dirty_sort = false;
                    self.dirty_terms_resorted += 1;
                }
            }
        }
    }

    pub fn avg_dl(&self) -> f32 {
        let n = self.live_count.max(1) as f64;
        (self.sum_dl / n).max(1.0) as f32
    }

    pub fn search(&mut self, query: &str, mode: GenesisExecutionMode, limit: usize) -> Vec<LexicalHit> {
        if !self.dirty_terms.is_empty() {
            self.sort_dirty_terms();
        }
        let mut q_tokens = tokenize_code(query);
        q_tokens.sort_unstable();
        q_tokens.dedup();
        if q_tokens.is_empty() || self.live_count == 0 {
            return Vec::new();
        }

        let n_docs = self.live_count.max(1) as f64;
        let avg_dl = self.avg_dl();
        let mut term_slices: Vec<(&[CodePosting], f32)> = q_tokens
            .iter()
            .filter_map(|t| {
                let tpl = self.terms.get(t)?;
                if tpl.postings.is_empty() {
                    return None;
                }
                let df = tpl.postings.len() as f64;
                let idf = (((n_docs - df + 0.5) / (df + 0.5)) + 1.0).ln() as f32;
                Some((tpl.postings.as_slice(), idf))
            })
            .collect();
        term_slices.sort_by_key(|(s, _)| s.len());
        if term_slices.is_empty() {
            return Vec::new();
        }

        let k1 = 1.2f32;
        let b = 0.75f32;
        let mut scores: HashMap<u32, (f64, usize)> = HashMap::new();

        for (slice, idf) in term_slices {
            let eff_slice = match mode {
                GenesisExecutionMode::RawExact => slice,
                GenesisExecutionMode::PackedPruned => {
                    let cap = (self.live_count / 3).max(2048);
                    if slice.len() > cap { &slice[..cap] } else { slice }
                }
            };
            for p in eff_slice {
                let slot = &self.slots[p.doc_id as usize];
                if !slot.live {
                    continue;
                }
                let tf_pseudo = (p.tf_ident as f32) * (self.weights.symbol_name * 0.5)
                    + (p.tf_sig_doc as f32) * self.weights.signature
                    + (p.tf_path as f32) * self.weights.path
                    + (p.tf_body as f32) * self.weights.body;
                let dl = slot.weighted_dl;
                let denom = tf_pseudo + k1 * (1.0 - b + b * (dl / avg_dl));
                let bm25 = (idf as f64) * ((tf_pseudo * (k1 + 1.0)) / denom) as f64;
                let entry = scores.entry(p.doc_id).or_insert((0.0, 0));
                entry.0 += bm25;
                entry.1 += 1;
            }
        }

        let k_limit = limit.max(1);
        let mut heap: BinaryHeap<HeapItem<'_>> = BinaryHeap::with_capacity(k_limit + 1);
        for (doc_id, (sc, _)) in &scores {
            let slot = &self.slots[*doc_id as usize];
            let item = HeapItem {
                doc_id: *doc_id,
                score: *sc,
                file_path: &slot.doc.file_path,
                start_byte: slot.doc.start_byte,
                qualified_name: &slot.doc.qualified_name,
            };
            if heap.len() < k_limit {
                heap.push(item);
            } else if let Some(top) = heap.peek()
                && item < *top
            {
                // Min-heap top is the worst (largest in min-heap Ord) element
                heap.pop();
                heap.push(item);
            }
        }

        let mut results: Vec<LexicalHit> = heap
            .into_iter()
            .map(|h| LexicalHit {
                doc_id: h.doc_id,
                score: h.score,
                matched_terms: scores[&h.doc_id].1,
            })
            .collect();
        results.sort_by(|a, b| {
            let sa = &self.slots[a.doc_id as usize].doc;
            let sb = &self.slots[b.doc_id as usize].doc;
            b.score
                .total_cmp(&a.score)
                .then_with(|| sa.file_path.cmp(&sb.file_path))
                .then_with(|| sa.start_byte.cmp(&sb.start_byte))
                .then_with(|| sa.qualified_name.cmp(&sb.qualified_name))
                .then_with(|| a.doc_id.cmp(&b.doc_id))
        });
        results
    }

    pub fn doc(&self, doc_id: u32) -> Option<&CodeIndexDocument> {
        self.slots.get(doc_id as usize).filter(|s| s.live).map(|s| &s.doc)
    }

    pub fn live_docs(&self) -> Vec<CodeIndexDocument> {
        self.slots
            .iter()
            .filter(|s| s.live)
            .map(|s| s.doc.clone())
            .collect()
    }

    pub fn generation(&self) -> u64 {
        self.generation
    }

    pub fn stats(&self) -> GenesisMaintenanceStats {
        let total_postings: usize = self.terms.values().map(|t| t.postings.len()).sum();
        GenesisMaintenanceStats {
            generation: self.generation,
            live_docs: self.live_count,
            total_postings,
            term_count: self.terms.len(),
            dirty_terms_resorted: self.dirty_terms_resorted,
        }
    }
}
