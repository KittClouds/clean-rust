use std::cmp::Ordering;
use std::collections::BinaryHeap;

use foundry_contract::Digest;
use foundry_syntax::{LanguageId, SymbolKind};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

pub const CODE_TOKENIZER_VERSION: &str = "bm25f-code-v1";

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Bm25FieldWeights {
    pub qualified_name: f32,
    pub symbol_name: f32,
    pub signature: f32,
    pub documentation: f32,
    pub path: f32,
    pub body: f32,
}

impl Default for Bm25FieldWeights {
    fn default() -> Self {
        Self {
            qualified_name: 4.5,
            symbol_name: 4.0,
            signature: 2.5,
            documentation: 2.2,
            path: 1.6,
            body: 1.0,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CodeIndexDocument {
    pub doc_id: u32,
    pub worktree_idx: u16,
    pub language: LanguageId,
    pub kind: SymbolKind,
    pub flags: u16,
    pub start_byte: u32,
    pub end_byte: u32,
    pub signature_end: u32,
    pub content_blake3: Digest,
    pub qualified_name: String,
    pub symbol_name: String,
    pub signature: String,
    pub documentation: String,
    pub file_path: String,
    pub body_text: String,
}

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct CodePosting {
    pub doc_id: u32,
    pub tf_ident: u16,
    pub tf_sig_doc: u16,
    pub tf_path: u16,
    pub tf_body: u16,
}
const _: () = assert!(std::mem::size_of::<CodePosting>() == 12);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GenesisExecutionMode {
    RawExact,
    PackedPruned,
}

#[derive(Clone, Debug)]
pub struct LexicalHit {
    pub doc_id: u32,
    pub score: f64,
    pub matched_terms: usize,
}

/// Code-aware tokenizer (`bm25f-code-v1`): splits underscores, hyphens, and camelCase/PascalCase
/// while retaining the normalized compound identifier (`FastBoundaryEngine` -> `fastboundaryengine`,
/// `fast`, `boundary`, `engine`).
pub fn tokenize_code(text: &str) -> Vec<String> {
    let mut out = Vec::with_capacity(text.len() / 5 + 4);
    for raw in text
        .split(|c: char| !c.is_alphanumeric() && c != '_' && c != '-')
        .map(str::trim)
        .filter(|s| s.len() >= 2)
    {
        let low = raw.to_ascii_lowercase();
        out.push(low.clone());

        // First split snake_case / kebab-case chunks
        for part in raw.split(['_', '-']).filter(|s| s.len() >= 2) {
            let p_low = part.to_ascii_lowercase();
            if p_low != low {
                out.push(p_low.clone());
            }
            // Split camelCase / PascalCase inside `part`
            let chars: Vec<char> = part.chars().collect();
            let mut seg_start = 0usize;
            for i in 1..chars.len() {
                let prev_lower = chars[i - 1].is_lowercase() || chars[i - 1].is_ascii_digit();
                let next_lower = i + 1 < chars.len() && chars[i + 1].is_lowercase();
                let split_here = chars[i].is_uppercase()
                    && (prev_lower || (chars[i - 1].is_uppercase() && next_lower));
                if split_here {
                    let sub: String = chars[seg_start..i].iter().collect();
                    if sub.len() >= 2 {
                        let sub_l = sub.to_ascii_lowercase();
                        if sub_l != p_low && sub_l != low {
                            out.push(sub_l);
                        }
                    }
                    seg_start = i;
                }
            }
            if seg_start > 0 && seg_start < chars.len() {
                let tail: String = chars[seg_start..].iter().collect();
                if tail.len() >= 2 {
                    let tail_l = tail.to_ascii_lowercase();
                    if tail_l != p_low && tail_l != low {
                        out.push(tail_l);
                    }
                }
            }
        }
    }
    out
}

pub struct GenesisCodeIndex {
    docs: Vec<CodeIndexDocument>,
    doc_lens: Vec<f32>,
    avg_dl: f32,
    postings: Vec<CodePosting>,
    /// Maps normalized code term -> `(offset, len, max_field_upper_bound)` into contiguous `postings`.
    terms: HashMap<String, (u32, u32, f32)>,
    weights: Bm25FieldWeights,
}

#[derive(Clone, Copy)]
struct HeapItem {
    doc_id: u32,
    score: f64,
}
impl PartialEq for HeapItem {
    fn eq(&self, other: &Self) -> bool {
        self.doc_id == other.doc_id && self.score == other.score
    }
}
impl Eq for HeapItem {}
impl PartialOrd for HeapItem {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for HeapItem {
    // Min-heap ordering via reversed score comparison
    fn cmp(&self, other: &Self) -> Ordering {
        other
            .score
            .total_cmp(&self.score)
            .then_with(|| self.doc_id.cmp(&other.doc_id))
    }
}

impl GenesisCodeIndex {
    pub fn build(docs: Vec<CodeIndexDocument>, weights: Bm25FieldWeights) -> Self {
        let mut term_map: HashMap<String, Vec<CodePosting>> = HashMap::new();
        let mut per_doc: HashMap<String, (u16, u16, u16, u16)> = HashMap::new();
        let mut doc_lens = Vec::with_capacity(docs.len());
        let mut sum_dl = 0.0f64;

        for (idx, doc) in docs.iter().enumerate() {
            let doc_id = idx as u32;
            per_doc.clear();
            let mut weighted_len = 0.0f32;

            for t in tokenize_code(&doc.qualified_name) {
                weighted_len += weights.qualified_name;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.0 = e.0.saturating_add(2);
            }
            for t in tokenize_code(&doc.symbol_name) {
                weighted_len += weights.symbol_name;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.0 = e.0.saturating_add(2);
            }
            for t in tokenize_code(&doc.signature) {
                weighted_len += weights.signature;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.1 = e.1.saturating_add(1);
            }
            for t in tokenize_code(&doc.documentation) {
                weighted_len += weights.documentation;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.1 = e.1.saturating_add(1);
            }
            for t in tokenize_code(&doc.file_path) {
                weighted_len += weights.path;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.2 = e.2.saturating_add(1);
            }
            for t in tokenize_code(&doc.body_text) {
                weighted_len += weights.body;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.3 = e.3.saturating_add(1);
            }

            let dl = weighted_len.max(1.0);
            doc_lens.push(dl);
            sum_dl += dl as f64;

            for (term, (ti, tsd, tp, tb)) in per_doc.drain() {
                term_map.entry(term).or_default().push(CodePosting {
                    doc_id,
                    tf_ident: ti,
                    tf_sig_doc: tsd,
                    tf_path: tp,
                    tf_body: tb,
                });
            }
        }

        let n_docs = docs.len().max(1) as f64;
        let avg_dl = (sum_dl / n_docs).max(1.0) as f32;

        let total_postings: usize = term_map.values().map(Vec::len).sum();
        let mut postings = Vec::with_capacity(total_postings);
        let mut terms = HashMap::with_capacity(term_map.len());
        for (term, mut plist) in term_map {
            // Sort highest field priority first so PackedPruned scanning inspects strongest matches early
            plist.sort_by(|a, b| {
                let sa = (a.tf_ident as u32) * 4 + (a.tf_sig_doc as u32) * 2 + (a.tf_path as u32);
                let sb = (b.tf_ident as u32) * 4 + (b.tf_sig_doc as u32) * 2 + (b.tf_path as u32);
                sb.cmp(&sa).then_with(|| a.doc_id.cmp(&b.doc_id))
            });
            let df = plist.len() as f64;
            let idf = (((n_docs - df + 0.5) / (df + 0.5)) + 1.0).ln() as f32;
            let off = postings.len() as u32;
            let len = plist.len() as u32;
            postings.extend_from_slice(&plist);
            terms.insert(term, (off, len, idf));
        }

        Self {
            docs,
            doc_lens,
            avg_dl,
            postings,
            terms,
            weights,
        }
    }

    pub fn docs(&self) -> &[CodeIndexDocument] {
        &self.docs
    }

    pub fn doc_count(&self) -> usize {
        self.docs.len()
    }

    pub fn term_count(&self) -> usize {
        self.terms.len()
    }

    pub fn total_postings(&self) -> usize {
        self.postings.len()
    }

    pub fn search(&self, query: &str, mode: GenesisExecutionMode, limit: usize) -> Vec<LexicalHit> {
        let mut q_tokens = tokenize_code(query);
        q_tokens.sort_unstable();
        q_tokens.dedup();
        if q_tokens.is_empty() || self.docs.is_empty() {
            return Vec::new();
        }

        // Order rarest terms first (lowest DF) so pruning / early candidate narrowing works best
        let mut term_slices: Vec<(&[CodePosting], f32)> = q_tokens
            .iter()
            .filter_map(|t| {
                let &(off, len, idf) = self.terms.get(t)?;
                Some((&self.postings[off as usize..(off + len) as usize], idf))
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
            // In PackedPruned mode, very common stopwords spanning >35% of corpus cap candidate scan cleanly
            // after highest field-weighted postings (which are sorted first in `postings`).
            let eff_slice = match mode {
                GenesisExecutionMode::RawExact => slice,
                GenesisExecutionMode::PackedPruned => {
                    let cap = (self.docs.len() / 3).max(2048);
                    if slice.len() > cap { &slice[..cap] } else { slice }
                }
            };
            for p in eff_slice {
                let tf_pseudo = (p.tf_ident as f32) * (self.weights.symbol_name * 0.5)
                    + (p.tf_sig_doc as f32) * self.weights.signature
                    + (p.tf_path as f32) * self.weights.path
                    + (p.tf_body as f32) * self.weights.body;
                let dl = self.doc_lens[p.doc_id as usize];
                let denom = tf_pseudo + k1 * (1.0 - b + b * (dl / self.avg_dl));
                let bm25 = (idf as f64) * ((tf_pseudo * (k1 + 1.0)) / denom) as f64;
                let entry = scores.entry(p.doc_id).or_insert((0.0, 0));
                entry.0 += bm25;
                entry.1 += 1;
            }
        }

        let k_limit = limit.max(1);
        let mut heap: BinaryHeap<HeapItem> = BinaryHeap::with_capacity(k_limit + 1);
        for (doc_id, (sc, _matched)) in &scores {
            let item = HeapItem {
                doc_id: *doc_id,
                score: *sc,
            };
            if heap.len() < k_limit {
                heap.push(item);
            } else if let Some(top) = heap.peek()
                && item.score > top.score
            {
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
            b.score
                .total_cmp(&a.score)
                .then_with(|| a.doc_id.cmp(&b.doc_id))
        });
        results
    }
}
