use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap};
use std::path::Path;

use foundry_chrysalis::{ChrysalisMatchKind, SymbolDirectory, SymbolPosting};
use foundry_contract::Digest;
use foundry_first_breath::{
    DEFAULT_PLUG_PIPE, EmbeddingArm, EmbeddingUnitInput, FirstBreathError, PREPROC_VERSION,
    PlugClient, VectorCache, build_representation, score_tq4_dot, vector_cache_key,
};
use foundry_genesis::{Bm25FieldWeights, CodeIndexDocument, CodePosting, GenesisExecutionMode, tokenize_code};
use foundry_maintenance::{DeterministicEmbedBackend, EmbedBackend, extract_doc_slice};
use foundry_syntax::{ExtractedFile, LanguageId, SymbolKind};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

/// Canonical revision-bound symbol identifier shared identically across Chrysalis, GENESIS,
/// First Breath, and Pharos (eliminating Stage 11-02 lane-ID desync permanently!).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct CanonicalSymbolId(pub u64);

impl CanonicalSymbolId {
    pub fn derive(
        repo: &str,
        worktree: &str,
        rel_path: &str,
        qualified_name: &str,
        start_byte: u32,
        end_byte: u32,
        content_blake3: &Digest,
    ) -> Self {
        let mut h = blake3::Hasher::new();
        h.update(b"fdr11-sym-v1\0");
        h.update(repo.as_bytes());
        h.update(b"|");
        h.update(worktree.as_bytes());
        h.update(b"|");
        h.update(rel_path.as_bytes());
        h.update(b"|");
        h.update(qualified_name.as_bytes());
        h.update(&start_byte.to_le_bytes());
        h.update(&end_byte.to_le_bytes());
        h.update(&content_blake3.0);
        let out = h.finalize();
        let bytes = out.as_bytes();
        Self(u64::from_le_bytes([
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
        ]))
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CanonicalSymbolRecord {
    pub sym_id: CanonicalSymbolId,
    pub repo: String,
    pub worktree: String,
    pub revision: String,
    pub rel_path: String,
    pub virtual_path: String,
    pub language: LanguageId,
    pub kind: SymbolKind,
    pub symbol_name: String,
    pub qualified_name: String,
    pub signature: String,
    pub documentation: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub signature_end: u32,
    pub content_blake3: Digest,
    pub e1_cache_key: Digest,
}

/// Stage 11-03 Syntax-Aware Diff Report (replaces whitespace-only shortcut!).
/// Detects Python indentation, string-literal whitespace, byte offset shifts, imports, and declarations.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SyntaxAwareDiff {
    pub identical_bytes: bool,
    pub ast_equivalent: bool,
    pub witness_offsets_shifted: bool,
    pub python_indent_or_literal_changed: bool,
    pub chrysalis_dirty: bool,
    pub genesis_dirty: bool,
    pub e1_dirty: bool,
    pub pharos_dirty: bool,
    pub changed_e1_keys: usize,
    pub unchanged_e1_keys: usize,
}

pub fn compute_syntax_aware_diff(
    lang: LanguageId,
    prev_bytes: Option<&[u8]>,
    prev_ext: Option<&ExtractedFile>,
    next_bytes: &[u8],
    next_ext: &ExtractedFile,
    prev_e1_keys: &BTreeSet<Digest>,
    next_e1_keys: &BTreeSet<Digest>,
) -> SyntaxAwareDiff {
    let (Some(pb), Some(pe)) = (prev_bytes, prev_ext) else {
        return SyntaxAwareDiff {
            identical_bytes: false,
            ast_equivalent: false,
            witness_offsets_shifted: true,
            python_indent_or_literal_changed: false,
            chrysalis_dirty: true,
            genesis_dirty: true,
            e1_dirty: !next_e1_keys.is_empty(),
            pharos_dirty: true,
            changed_e1_keys: next_e1_keys.len(),
            unchanged_e1_keys: 0,
        };
    };

    if pb == next_bytes {
        return SyntaxAwareDiff {
            identical_bytes: true,
            ast_equivalent: true,
            witness_offsets_shifted: false,
            python_indent_or_literal_changed: false,
            chrysalis_dirty: false,
            genesis_dirty: false,
            e1_dirty: false,
            pharos_dirty: false,
            changed_e1_keys: 0,
            unchanged_e1_keys: next_e1_keys.len(),
        };
    }

    // Compare AST symbol tuples (kind, name, qualified_name, signature, doc) + byte offsets + refs
    let sym_struct = |ext: &ExtractedFile, raw: &[u8]| -> Vec<(SymbolKind, String, String, String, String)> {
        ext.symbols
            .iter()
            .map(|s| {
                let sig = slice_lossy(raw, s.start_byte, s.signature_end);
                let doc = extract_doc_slice(raw, s);
                (s.kind, s.name.clone(), s.qualified_name.clone(), sig, doc)
            })
            .collect()
    };
    let sym_offsets = |ext: &ExtractedFile| -> Vec<(u32, u32)> {
        ext.symbols.iter().map(|s| (s.start_byte, s.end_byte)).collect()
    };
    let ref_tuples = |ext: &ExtractedFile| -> Vec<(String, Option<String>, u16)> {
        ext.references
            .iter()
            .map(|r| (r.name.clone(), r.qualifier.clone(), r.kind as u16))
            .collect()
    };

    let ps = sym_struct(pe, pb);
    let ns = sym_struct(next_ext, next_bytes);
    let po = sym_offsets(pe);
    let no = sym_offsets(next_ext);
    let pr = ref_tuples(pe);
    let nr = ref_tuples(next_ext);

    let offsets_shifted = po != no;
    let decls_changed = ps != ns;
    let refs_changed = pr != nr;

    // Python indentation & string literals are semantically significant!
    let py_indent_or_lit = lang == LanguageId::Python
        && (pb.lines_indent_signature() != next_bytes.lines_indent_signature()
            || extract_quoted_literals(pb) != extract_quoted_literals(next_bytes));
    let rust_lit_changed = lang == LanguageId::Rust
        && extract_quoted_literals(pb) != extract_quoted_literals(next_bytes);

    let ast_equiv = !decls_changed && !refs_changed && !py_indent_or_lit && !rust_lit_changed;
    let changed_e1 = next_e1_keys.difference(prev_e1_keys).count();
    let unchanged_e1 = next_e1_keys.intersection(prev_e1_keys).count();
    let e1_dirty = prev_e1_keys != next_e1_keys;

    // Witness offsets shifted => Chrysalis & Pharos must rebind exact source byte ranges even if E1 stays cached!
    SyntaxAwareDiff {
        identical_bytes: false,
        ast_equivalent: ast_equiv,
        witness_offsets_shifted: offsets_shifted,
        python_indent_or_literal_changed: py_indent_or_lit || rust_lit_changed,
        chrysalis_dirty: decls_changed || offsets_shifted,
        genesis_dirty: !ast_equiv || offsets_shifted || pb != next_bytes,
        e1_dirty,
        pharos_dirty: decls_changed || refs_changed || offsets_shifted || py_indent_or_lit,
        changed_e1_keys: changed_e1,
        unchanged_e1_keys: unchanged_e1,
    }
}

trait IndentSig {
    fn lines_indent_signature(&self) -> Vec<usize>;
}
impl IndentSig for [u8] {
    fn lines_indent_signature(&self) -> Vec<usize> {
        String::from_utf8_lossy(self)
            .lines()
            .filter(|l| !l.trim().is_empty() && !l.trim_start().starts_with('#'))
            .map(|l| l.len() - l.trim_start_matches([' ', '\t']).len())
            .collect()
    }
}

fn extract_quoted_literals(bytes: &[u8]) -> Vec<String> {
    let s = String::from_utf8_lossy(bytes);
    let mut out = Vec::new();
    let mut in_q: Option<char> = None;
    let mut cur = String::new();
    let mut esc = false;
    for ch in s.chars() {
        if let Some(q) = in_q {
            if esc {
                cur.push(ch);
                esc = false;
            } else if ch == '\\' {
                cur.push(ch);
                esc = true;
            } else if ch == q {
                out.push(std::mem::take(&mut cur));
                in_q = None;
            } else {
                cur.push(ch);
            }
        } else if ch == '"' || ch == '\'' {
            in_q = Some(ch);
        }
    }
    out
}

pub fn slice_lossy(bytes: &[u8], start: u32, end: u32) -> String {
    let e = (end as usize).min(bytes.len());
    let s = (start as usize).min(e);
    String::from_utf8_lossy(&bytes[s..e]).into_owned()
}

/// Treatment 3: GENESIS BM25F engine with retired-payload slot reclamation (`free_slots`),
/// pre-scoring authorization filter, exact BM25F scoring, and deterministic top-K heap.
#[derive(Clone, Debug)]
struct ReclaimableDocSlot {
    live: bool,
    sym_id: CanonicalSymbolId,
    virtual_path: String,
    qualified_name: String,
    start_byte: u32,
    weighted_dl: f32,
    terms: Vec<String>,
}

#[derive(Clone, Debug)]
struct TermList {
    postings: Vec<CodePosting>,
    dirty_sort: bool,
}

#[derive(Clone, Debug)]
struct TopKItem<'a> {
    slot_id: u32,
    sym_id: CanonicalSymbolId,
    score: f64,
    virtual_path: &'a str,
    start_byte: u32,
    qualified_name: &'a str,
}

impl PartialEq for TopKItem<'_> {
    fn eq(&self, other: &Self) -> bool {
        self.slot_id == other.slot_id && self.score.to_bits() == other.score.to_bits()
    }
}
impl Eq for TopKItem<'_> {}
impl PartialOrd for TopKItem<'_> {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for TopKItem<'_> {
    fn cmp(&self, other: &Self) -> Ordering {
        other
            .score
            .total_cmp(&self.score)
            .then_with(|| self.virtual_path.cmp(other.virtual_path))
            .then_with(|| self.start_byte.cmp(&other.start_byte))
            .then_with(|| self.qualified_name.cmp(other.qualified_name))
            .then_with(|| self.sym_id.cmp(&other.sym_id))
    }
}

#[derive(Clone, Debug)]
pub struct GenesisHitV11 {
    pub sym_id: CanonicalSymbolId,
    pub score: f64,
    pub matched_terms: usize,
}

#[derive(Clone)]
pub struct GenesisV11 {
    weights: Bm25FieldWeights,
    slots: Vec<ReclaimableDocSlot>,
    free_slots: Vec<u32>,
    live_count: usize,
    sum_dl: f64,
    file_to_slots: HashMap<String, Vec<u32>>,
    terms: HashMap<String, TermList>,
    dirty_terms: HashSet<String>,
    pub reclaimed_slot_count: u64,
}

impl GenesisV11 {
    pub fn new(weights: Bm25FieldWeights) -> Self {
        Self {
            weights,
            slots: Vec::new(),
            free_slots: Vec::new(),
            live_count: 0,
            sum_dl: 0.0,
            file_to_slots: HashMap::new(),
            terms: HashMap::new(),
            dirty_terms: HashSet::new(),
            reclaimed_slot_count: 0,
        }
    }

    pub fn upsert_file_docs(&mut self, vpath: &str, docs: &[(CanonicalSymbolId, CodeIndexDocument)]) {
        // Reclaim retired slots immediately: clear heap Strings/Vecs & push slot index to free_slots!
        if let Some(old_slots) = self.file_to_slots.remove(vpath) {
            let mut removed_set = HashSet::with_capacity(old_slots.len());
            let mut affected_terms = HashSet::new();
            for sid in old_slots {
                if let Some(slot) = self.slots.get_mut(sid as usize)
                    && slot.live
                {
                    slot.live = false;
                    self.live_count = self.live_count.saturating_sub(1);
                    self.sum_dl = (self.sum_dl - slot.weighted_dl as f64).max(0.0);
                    for t in slot.terms.drain(..) {
                        affected_terms.insert(t);
                    }
                    slot.terms.shrink_to_fit();
                    slot.virtual_path = String::new();
                    slot.qualified_name = String::new();
                    removed_set.insert(sid);
                    self.free_slots.push(sid);
                    self.reclaimed_slot_count += 1;
                }
            }
            for term in affected_terms {
                if let Some(tl) = self.terms.get_mut(&term) {
                    tl.postings.retain(|p| !removed_set.contains(&p.doc_id));
                    if tl.postings.is_empty() {
                        self.terms.remove(&term);
                    } else {
                        tl.dirty_sort = true;
                        self.dirty_terms.insert(term);
                    }
                }
            }
        }

        if docs.is_empty() {
            return;
        }

        let mut per_doc: HashMap<String, (u16, u16, u16, u16)> = HashMap::new();
        let mut new_slot_ids = Vec::with_capacity(docs.len());

        for (sym_id, doc) in docs {
            per_doc.clear();
            let mut wlen = 0.0f32;
            for t in tokenize_code(&doc.qualified_name) {
                wlen += self.weights.qualified_name;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.0 = e.0.saturating_add(2);
            }
            for t in tokenize_code(&doc.symbol_name) {
                wlen += self.weights.symbol_name;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.0 = e.0.saturating_add(2);
            }
            for t in tokenize_code(&doc.signature) {
                wlen += self.weights.signature;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.1 = e.1.saturating_add(1);
            }
            for t in tokenize_code(&doc.documentation) {
                wlen += self.weights.documentation;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.1 = e.1.saturating_add(1);
            }
            for t in tokenize_code(&doc.file_path) {
                wlen += self.weights.path;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.2 = e.2.saturating_add(1);
            }
            for t in tokenize_code(&doc.body_text) {
                wlen += self.weights.body;
                let e = per_doc.entry(t).or_insert((0, 0, 0, 0));
                e.3 = e.3.saturating_add(1);
            }
            let dl = wlen.max(1.0);
            self.sum_dl += dl as f64;
            self.live_count += 1;

            let slot_id = if let Some(reused) = self.free_slots.pop() {
                reused
            } else {
                let id = self.slots.len() as u32;
                self.slots.push(ReclaimableDocSlot {
                    live: false,
                    sym_id: *sym_id,
                    virtual_path: String::new(),
                    qualified_name: String::new(),
                    start_byte: 0,
                    weighted_dl: 1.0,
                    terms: Vec::new(),
                });
                id
            };

            let mut doc_terms = Vec::with_capacity(per_doc.len());
            for (term, (ti, tsd, tp, tb)) in per_doc.drain() {
                doc_terms.push(term.clone());
                self.dirty_terms.insert(term.clone());
                let tl = self.terms.entry(term).or_insert_with(|| TermList {
                    postings: Vec::new(),
                    dirty_sort: true,
                });
                tl.dirty_sort = true;
                tl.postings.push(CodePosting {
                    doc_id: slot_id,
                    tf_ident: ti,
                    tf_sig_doc: tsd,
                    tf_path: tp,
                    tf_body: tb,
                });
            }

            self.slots[slot_id as usize] = ReclaimableDocSlot {
                live: true,
                sym_id: *sym_id,
                virtual_path: doc.file_path.clone(),
                qualified_name: doc.qualified_name.clone(),
                start_byte: doc.start_byte,
                weighted_dl: dl,
                terms: doc_terms,
            };
            new_slot_ids.push(slot_id);
        }
        self.file_to_slots.insert(vpath.to_owned(), new_slot_ids);
    }

    pub fn finalize_dirty_terms(&mut self) {
        for term in self.dirty_terms.drain() {
            if let Some(tl) = self.terms.get_mut(&term) {
                if tl.postings.is_empty() {
                    self.terms.remove(&term);
                    continue;
                }
                if tl.dirty_sort {
                    tl.postings.sort_by(|a, b| {
                        let sa = (a.tf_ident as u32) * 4 + (a.tf_sig_doc as u32) * 2 + (a.tf_path as u32);
                        let sb = (b.tf_ident as u32) * 4 + (b.tf_sig_doc as u32) * 2 + (b.tf_path as u32);
                        sb.cmp(&sa).then_with(|| a.doc_id.cmp(&b.doc_id))
                    });
                    tl.dirty_sort = false;
                }
            }
        }
    }

    /// Read-only search safe for lock-free concurrent snapshot readers!
    /// Enforces `is_authorized_vpath` BEFORE accumulating BM25F scores (Stage 11-01 pre-retrieval ACL!).
    pub fn search_authorized(
        &self,
        query: &str,
        mode: GenesisExecutionMode,
        limit: usize,
        is_authorized_vpath: impl Fn(&str) -> bool,
    ) -> Vec<GenesisHitV11> {
        let mut q_tokens = tokenize_code(query);
        q_tokens.sort_unstable();
        q_tokens.dedup();
        if q_tokens.is_empty() || self.live_count == 0 {
            return Vec::new();
        }
        let n_docs = self.live_count.max(1) as f64;
        let avg_dl = (self.sum_dl / n_docs).max(1.0) as f32;

        let mut slices: Vec<(&[CodePosting], f32)> = q_tokens
            .iter()
            .filter_map(|t| {
                let tl = self.terms.get(t)?;
                if tl.postings.is_empty() {
                    return None;
                }
                let df = tl.postings.len() as f64;
                let idf = (((n_docs - df + 0.5) / (df + 0.5)) + 1.0).ln() as f32;
                Some((tl.postings.as_slice(), idf))
            })
            .collect();
        slices.sort_by_key(|(s, _)| s.len());
        if slices.is_empty() {
            return Vec::new();
        }

        let k1 = 1.2f32;
        let b = 0.75f32;
        let mut scores: HashMap<u32, (f64, usize)> = HashMap::new();

        for (slice, idf) in slices {
            let eff = match mode {
                GenesisExecutionMode::RawExact => slice,
                GenesisExecutionMode::PackedPruned => {
                    let cap = (self.live_count / 3).max(2048);
                    if slice.len() > cap { &slice[..cap] } else { slice }
                }
            };
            for p in eff {
                let slot = &self.slots[p.doc_id as usize];
                if !slot.live || !is_authorized_vpath(&slot.virtual_path) {
                    continue;
                }
                let tf_pseudo = (p.tf_ident as f32) * (self.weights.symbol_name * 0.5)
                    + (p.tf_sig_doc as f32) * self.weights.signature
                    + (p.tf_path as f32) * self.weights.path
                    + (p.tf_body as f32) * self.weights.body;
                let denom = tf_pseudo + k1 * (1.0 - b + b * (slot.weighted_dl / avg_dl));
                let bm25 = (idf as f64) * ((tf_pseudo * (k1 + 1.0)) / denom) as f64;
                let e = scores.entry(p.doc_id).or_insert((0.0, 0));
                e.0 += bm25;
                e.1 += 1;
            }
        }

        let k = limit.max(1);
        let mut heap: BinaryHeap<TopKItem<'_>> = BinaryHeap::with_capacity(k + 1);
        for (&sid, &(sc, _)) in &scores {
            let slot = &self.slots[sid as usize];
            let item = TopKItem {
                slot_id: sid,
                sym_id: slot.sym_id,
                score: sc,
                virtual_path: &slot.virtual_path,
                start_byte: slot.start_byte,
                qualified_name: &slot.qualified_name,
            };
            if heap.len() < k {
                heap.push(item);
            } else if let Some(top) = heap.peek()
                && item < *top
            {
                heap.pop();
                heap.push(item);
            }
        }

        let mut out: Vec<TopKItem<'_>> = heap.into_vec();
        out.sort();
        out.into_iter()
            .map(|h| GenesisHitV11 {
                sym_id: h.sym_id,
                score: h.score,
                matched_terms: scores[&h.slot_id].1,
            })
            .collect()
    }

    pub fn live_count(&self) -> usize {
        self.live_count
    }

    pub fn total_slots_allocated(&self) -> usize {
        self.slots.len()
    }

    pub fn free_slots_count(&self) -> usize {
        self.free_slots.len()
    }
}

/// Chrysalis V11 exact + prefix + Dragonfly approximate directory returning `CanonicalSymbolId`s
/// with pre-retrieval authorization filtering.
pub struct ChrysalisV11 {
    dir: Option<SymbolDirectory>,
    slot_to_sym: Vec<(CanonicalSymbolId, String)>,
}

impl ChrysalisV11 {
    pub fn build(items: &[(CanonicalSymbolId, SymbolPosting)]) -> Result<Self, String> {
        let mut postings = Vec::with_capacity(items.len());
        let mut slot_to_sym = Vec::with_capacity(items.len());
        for (i, (sym_id, p)) in items.iter().enumerate() {
            let mut pc = p.clone();
            pc.doc_id = i as u32;
            postings.push(pc);
            slot_to_sym.push((*sym_id, p.file_path.clone()));
        }
        let dir = if postings.is_empty() {
            None
        } else {
            Some(SymbolDirectory::build(postings)?)
        };
        Ok(Self { dir, slot_to_sym })
    }

    pub fn lookup_exact_authorized(
        &self,
        query: &str,
        limit: usize,
        is_authorized: impl Fn(&str) -> bool,
    ) -> Vec<(CanonicalSymbolId, ChrysalisMatchKind, f64)> {
        let Some(dir) = &self.dir else {
            return Vec::new();
        };
        let mut out = Vec::new();
        for h in dir.lookup_exact_or_normalized(query, limit.saturating_mul(6).max(32)) {
            if let Some((sid, vp)) = self.slot_to_sym.get(h.posting_idx as usize)
                && is_authorized(vp)
            {
                out.push((*sid, h.match_kind, h.score));
                if out.len() >= limit {
                    break;
                }
            }
        }
        out
    }

    pub fn complete_prefix_authorized(
        &self,
        prefix: &str,
        limit: usize,
        is_authorized: impl Fn(&str) -> bool,
    ) -> Vec<(CanonicalSymbolId, f64)> {
        let Some(dir) = &self.dir else {
            return Vec::new();
        };
        let mut out = Vec::new();
        for h in dir.complete_prefix(prefix, limit.saturating_mul(6).max(32)) {
            if let Some((sid, vp)) = self.slot_to_sym.get(h.posting_idx as usize)
                && is_authorized(vp)
            {
                out.push((*sid, h.score));
                if out.len() >= limit {
                    break;
                }
            }
        }
        out
    }

    pub fn search_fuzzy_authorized(
        &self,
        query: &str,
        max_radius: u8,
        limit: usize,
        is_authorized: impl Fn(&str) -> bool,
    ) -> Result<Vec<(CanonicalSymbolId, u8, f64)>, String> {
        let Some(dir) = &self.dir else {
            return Ok(Vec::new());
        };
        let (hits, _) = dir.search_approximate(query, max_radius, limit.saturating_mul(6).max(32))?;
        let mut out = Vec::new();
        for h in hits {
            if let Some((sid, vp)) = self.slot_to_sym.get(h.posting_idx as usize)
                && is_authorized(vp)
            {
                out.push((*sid, h.edit_distance, h.score));
                if out.len() >= limit {
                    break;
                }
            }
        }
        Ok(out)
    }
}

/// Live 768-dim Jina PlugClient backend negotiating the approved local GPU passport!
pub struct LiveJina768Backend {
    pub client: PlugClient,
    pub online: bool,
    pub batch_calls: u64,
    pub query_calls: u64,
    pub encoded_units: u64,
}

impl LiveJina768Backend {
    pub fn connect_768() -> Result<Self, FirstBreathError> {
        let client = PlugClient::connect(DEFAULT_PLUG_PIPE, 768, 3_000)?;
        Ok(Self {
            client,
            online: true,
            batch_calls: 0,
            query_calls: 0,
            encoded_units: 0,
        })
    }

    pub fn passport_summary(&self) -> serde_json::Value {
        serde_json::json!({
            "pipe": DEFAULT_PLUG_PIPE,
            "producer_id": self.client.passport.producer_id,
            "dimension": self.client.passport.dimension,
            "configuration_sha256": self.client.passport.configuration_sha256,
            "space_id_hex": self.client.space_id_hex,
            "metric": self.client.passport.metric,
            "normalization": self.client.passport.normalization,
            "online": self.online,
            "batch_calls": self.batch_calls,
            "query_calls": self.query_calls,
            "encoded_units": self.encoded_units,
        })
    }
}

impl EmbedBackend for LiveJina768Backend {
    fn backend_name(&self) -> &'static str {
        if self.online { "live_jina_768_gpu" } else { "live_jina_768_offline" }
    }
    fn dimension(&self) -> u32 {
        self.client.passport.dimension
    }
    fn config_sha256(&self) -> &str {
        &self.client.passport.configuration_sha256
    }
    fn space_id_hex(&self) -> &str {
        &self.client.space_id_hex
    }
    fn is_online(&self) -> bool {
        self.online
    }
    fn embed_batch(&mut self, texts: &[&str]) -> Result<Vec<Vec<f32>>, FirstBreathError> {
        if !self.online {
            return Err(FirstBreathError::Plug("jina 768 backend offline".into()));
        }
        match self.client.embed_documents(texts) {
            Ok(v) => {
                self.batch_calls += 1;
                self.encoded_units += v.len() as u64;
                Ok(v)
            }
            Err(e) => {
                self.online = false;
                Err(e)
            }
        }
    }
    fn embed_query(&mut self, query: &str) -> Result<Vec<f32>, FirstBreathError> {
        if !self.online {
            return Err(FirstBreathError::Plug("jina 768 backend offline".into()));
        }
        match self.client.embed_query(query) {
            Ok(v) => {
                self.query_calls += 1;
                Ok(v)
            }
            Err(e) => {
                self.online = false;
                Err(e)
            }
        }
    }
}

pub enum ActiveEmbedBackend {
    LiveJina768(LiveJina768Backend),
    FixtureDeterministic(DeterministicEmbedBackend),
    Unavailable { dim: u32, reason: String },
}

impl ActiveEmbedBackend {
    pub fn connect_production_or_degraded() -> Self {
        match LiveJina768Backend::connect_768() {
            Ok(b) => Self::LiveJina768(b),
            Err(e) => Self::Unavailable {
                dim: 768,
                reason: format!("live 768-dim Jina daemon unavailable: {e}"),
            },
        }
    }

    pub fn backend_label(&self) -> &'static str {
        match self {
            Self::LiveJina768(b) => b.backend_name(),
            Self::FixtureDeterministic(b) => b.backend_name(),
            Self::Unavailable { .. } => "unavailable_explicit_degraded",
        }
    }

    pub fn is_live_jina(&self) -> bool {
        matches!(self, Self::LiveJina768(b) if b.online)
    }

    pub fn dimension(&self) -> u32 {
        match self {
            Self::LiveJina768(b) => b.dimension(),
            Self::FixtureDeterministic(b) => b.dimension(),
            Self::Unavailable { dim, .. } => *dim,
        }
    }

    pub fn config_sha256(&self) -> &str {
        match self {
            Self::LiveJina768(b) => b.config_sha256(),
            Self::FixtureDeterministic(b) => b.config_sha256(),
            Self::Unavailable { .. } => "unavailable",
        }
    }

    pub fn space_id_hex(&self) -> &str {
        match self {
            Self::LiveJina768(b) => b.space_id_hex(),
            Self::FixtureDeterministic(b) => b.space_id_hex(),
            Self::Unavailable { .. } => "unavailable",
        }
    }

    pub fn embed_batch(&mut self, texts: &[&str]) -> Result<Vec<Vec<f32>>, FirstBreathError> {
        match self {
            Self::LiveJina768(b) => b.embed_batch(texts),
            Self::FixtureDeterministic(b) => b.embed_batch(texts),
            Self::Unavailable { reason, .. } => Err(FirstBreathError::Plug(reason.clone())),
        }
    }

    pub fn embed_query(&mut self, query: &str) -> Result<Vec<f32>, FirstBreathError> {
        match self {
            Self::LiveJina768(b) => b.embed_query(query),
            Self::FixtureDeterministic(b) => b.embed_query(query),
            Self::Unavailable { reason, .. } => Err(FirstBreathError::Plug(reason.clone())),
        }
    }
}

/// Bounded packed TQ4 semantic store keyed by `CanonicalSymbolId` + `Digest` cache key!
#[derive(Clone, Debug)]
pub struct PackedE1Row {
    pub sym_id: CanonicalSymbolId,
    pub virtual_path: String,
    pub cache_key: Digest,
    pub tq4: Vec<u8>,
    pub scale: f32,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct SemanticTelemetryV11 {
    pub backend_label: String,
    pub dimension: u32,
    pub active_entries: usize,
    pub cache_hits: u64,
    pub newly_encoded: u64,
    pub redundant_e1_calls: u64,
    pub pending_queue_len: usize,
    pub degraded_semantic_coverage: bool,
    pub preproc_version: String,
}

pub struct FirstBreathV11 {
    cache: VectorCache,
    max_in_mem_keys: usize,
    mem_cache: HashMap<Digest, (Vec<u8>, f32)>,
    pub rows_by_file: BTreeMap<String, Vec<PackedE1Row>>,
    pub pending_queue: Vec<(String, CanonicalSymbolId, Digest, String)>,
    pub cache_hits: u64,
    pub newly_encoded: u64,
    pub redundant_e1_calls: u64,
    pub degraded: bool,
}

impl FirstBreathV11 {
    pub fn open(db_path: &Path, max_in_mem_keys: usize) -> Result<Self, FirstBreathError> {
        Ok(Self {
            cache: VectorCache::open(db_path)?,
            max_in_mem_keys: max_in_mem_keys.max(256),
            mem_cache: HashMap::new(),
            rows_by_file: BTreeMap::new(),
            pending_queue: Vec::new(),
            cache_hits: 0,
            newly_encoded: 0,
            redundant_e1_calls: 0,
            degraded: false,
        })
    }

    pub fn e1_key_for_unit(unit: &EmbeddingUnitInput, cfg_sha: &str, space_hex: &str, dim: u32) -> (Digest, String) {
        let (txt, _) = build_representation(EmbeddingArm::E1SigAndDoc, unit);
        let key = vector_cache_key(&txt, cfg_sha, space_hex, dim, EmbeddingArm::E1SigAndDoc, "document");
        (key, txt)
    }

    pub fn upsert_file(
        &mut self,
        vpath: &str,
        units: &[(CanonicalSymbolId, EmbeddingUnitInput)],
        backend: &mut ActiveEmbedBackend,
    ) -> Result<usize, FirstBreathError> {
        // Evict superseded pending items for this file so deleted/superseded bindings never reappear!
        self.pending_queue.retain(|(fp, _, _, _)| fp != vpath);

        if units.is_empty() {
            self.rows_by_file.remove(vpath);
            return Ok(0);
        }
        let dim = backend.dimension();
        let cfg = backend.config_sha256().to_owned();
        let space = backend.space_id_hex().to_owned();

        let mut misses: Vec<(Digest, String)> = Vec::new();
        let mut seen_miss: HashSet<Digest> = HashSet::new();
        let mut prepared = Vec::with_capacity(units.len());

        for (sid, u) in units {
            let (key, txt) = Self::e1_key_for_unit(u, &cfg, &space, dim);
            prepared.push((*sid, key, txt.clone()));
            if self.mem_cache.contains_key(&key) {
                self.cache_hits += 1;
            } else if let Some((tq4, sc, _)) = self.cache.get(&key)? {
                self.cache_hits += 1;
                self.insert_mem_bounded(key, tq4, sc);
            } else if seen_miss.insert(key) {
                misses.push((key, txt));
            }
        }

        let mut encoded_now = 0usize;
        if !misses.is_empty() {
            let refs: Vec<&str> = misses.iter().map(|(_, t)| t.as_str()).collect();
            match backend.embed_batch(&refs) {
                Ok(vecs) => {
                    self.degraded = !self.pending_queue.is_empty();
                    encoded_now = vecs.len();
                    self.newly_encoded += vecs.len() as u64;
                    for ((key, _), vec) in misses.into_iter().zip(vecs.into_iter()) {
                        let (tq4, sc) = self.cache.put(&key, dim, &vec)?;
                        self.insert_mem_bounded(key, tq4, sc);
                    }
                }
                Err(_) => {
                    self.degraded = true;
                    for (sid, key, txt) in &prepared {
                        if !self.mem_cache.contains_key(key) {
                            self.pending_queue.push((vpath.to_owned(), *sid, *key, txt.clone()));
                        }
                    }
                }
            }
        }

        let mut rows = Vec::with_capacity(prepared.len());
        for (sid, key, _) in prepared {
            if let Some((tq4, sc)) = self.mem_cache.get(&key) {
                rows.push(PackedE1Row {
                    sym_id: sid,
                    virtual_path: vpath.to_owned(),
                    cache_key: key,
                    tq4: tq4.clone(),
                    scale: *sc,
                });
            }
        }
        self.rows_by_file.insert(vpath.to_owned(), rows);
        Ok(encoded_now)
    }

    pub fn flush_pending(&mut self, backend: &mut ActiveEmbedBackend, batch_limit: usize) -> Result<usize, FirstBreathError> {
        if self.pending_queue.is_empty() {
            self.degraded = false;
            return Ok(0);
        }
        let dim = backend.dimension();
        let take_n = batch_limit.min(self.pending_queue.len());
        let batch: Vec<_> = self.pending_queue.drain(..take_n).collect();
        let mut unique: Vec<(Digest, String)> = Vec::new();
        let mut seen = HashSet::new();
        for (_, _, k, t) in &batch {
            if !self.mem_cache.contains_key(k) && seen.insert(*k) {
                unique.push((*k, t.clone()));
            }
        }
        if !unique.is_empty() {
            let refs: Vec<&str> = unique.iter().map(|(_, t)| t.as_str()).collect();
            match backend.embed_batch(&refs) {
                Ok(vecs) => {
                    self.newly_encoded += vecs.len() as u64;
                    for ((k, _), vec) in unique.into_iter().zip(vecs.into_iter()) {
                        let (tq4, sc) = self.cache.put(&k, dim, &vec)?;
                        self.insert_mem_bounded(k, tq4, sc);
                    }
                }
                Err(e) => {
                    self.degraded = true;
                    // Put back in queue cleanly
                    for item in batch.into_iter().rev() {
                        self.pending_queue.insert(0, item);
                    }
                    return Err(e);
                }
            }
        }
        let recovered = batch.len();
        for (fp, sid, k, _) in batch {
            if let Some((tq4, sc)) = self.mem_cache.get(&k) {
                self.rows_by_file.entry(fp.clone()).or_default().push(PackedE1Row {
                    sym_id: sid,
                    virtual_path: fp,
                    cache_key: k,
                    tq4: tq4.clone(),
                    scale: *sc,
                });
            }
        }
        self.degraded = !self.pending_queue.is_empty();
        Ok(recovered)
    }

    fn insert_mem_bounded(&mut self, key: Digest, tq4: Vec<u8>, sc: f32) {
        if self.mem_cache.len() >= self.max_in_mem_keys && !self.mem_cache.contains_key(&key) {
            if let Some(evict_k) = self.mem_cache.keys().next().copied() {
                self.mem_cache.remove(&evict_k);
            }
        }
        self.mem_cache.insert(key, (tq4, sc));
    }

    /// Snapshot flat vector slice for lock-free concurrent readers.
    pub fn snapshot_rows(&self) -> Vec<PackedE1Row> {
        self.rows_by_file.values().flat_map(|v| v.iter().cloned()).collect()
    }

    pub fn telemetry(&self, backend: &ActiveEmbedBackend) -> SemanticTelemetryV11 {
        let active_entries: usize = self.rows_by_file.values().map(Vec::len).sum();
        SemanticTelemetryV11 {
            backend_label: backend.backend_label().to_owned(),
            dimension: backend.dimension(),
            active_entries,
            cache_hits: self.cache_hits,
            newly_encoded: self.newly_encoded,
            redundant_e1_calls: self.redundant_e1_calls,
            pending_queue_len: self.pending_queue.len(),
            degraded_semantic_coverage: self.degraded || matches!(backend, ActiveEmbedBackend::Unavailable { .. }),
            preproc_version: PREPROC_VERSION.to_owned(),
        }
    }
}

/// Top-K semantic scan over immutable packed TQ4 rows enforcing pre-scoring authorization!
pub fn search_packed_e1_authorized(
    rows: &[PackedE1Row],
    q_vec: &[f32],
    limit: usize,
    is_authorized: impl Fn(&str) -> bool,
) -> Vec<(CanonicalSymbolId, f64)> {
    #[derive(Clone, Copy)]
    struct Item(f64, CanonicalSymbolId);
    impl PartialEq for Item {
        fn eq(&self, o: &Self) -> bool {
            self.0.to_bits() == o.0.to_bits() && self.1 == o.1
        }
    }
    impl Eq for Item {}
    impl PartialOrd for Item {
        fn partial_cmp(&self, o: &Self) -> Option<Ordering> {
            Some(self.cmp(o))
        }
    }
    impl Ord for Item {
        fn cmp(&self, o: &Self) -> Ordering {
            o.0.total_cmp(&self.0).then_with(|| self.1.cmp(&o.1))
        }
    }

    let k = limit.max(1);
    let mut heap: BinaryHeap<Item> = BinaryHeap::with_capacity(k + 1);
    for r in rows {
        if !is_authorized(&r.virtual_path) {
            continue;
        }
        let sc = score_tq4_dot(q_vec, &r.tq4, r.scale) as f64;
        let item = Item(sc, r.sym_id);
        if heap.len() < k {
            heap.push(item);
        } else if let Some(top) = heap.peek()
            && item < *top
        {
            heap.pop();
            heap.push(item);
        }
    }
    let mut out = heap.into_vec();
    out.sort();
    out.into_iter().map(|Item(s, id)| (id, s)).collect()
}
