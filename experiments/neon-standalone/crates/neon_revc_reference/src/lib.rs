//! Iteration 3 RevC (`It3_RevC` — separately versioned DEVELOPMENT candidate):
//! 1. Preserves the proven `FastDocGuardIndex`, `FastQueryGuardPlan`,
//!    `merge_m1_indexed_bounded_lazy`, `A123_Combined_CPU`, and `M1_LockTopP(k_lock=8, scale=0.50)`.
//! 2. Primary trigger (`T4`): `l0_len < 10 || top1_idf_cov < 0.85` — invariant to positive
//!    multiplicative BM25F score rescaling (`s -> c * s`), NOT claimed to be corpus-independent.
//! 3. Repairs the digit-bearing 3-segment technical kebab compound-identifier edge case
//!    (`checkpoint-seal-v3`, `shard-worker-01`, etc.) in `rev_c_safety` without broadly
//!    classifying ordinary hyphenated prose (`6-year-old`, `phase-2-trial`, etc.) as protected.

pub mod alt_eval;
pub mod rev_c_safety;
pub use neon_lexical_substrate;

use std::collections::{HashMap, HashSet};

use crate::alt_eval::{conservative_stem, qps_tokenize_plain, DatasetLexicon, TOP_K};
use rev_c_safety::{
    compute_doc_biomedical_mask, OrigCovMode, QueryProtectionProfile, QueryRewriteCoverageMap,
    RevBGuardMode, RevBGuardTelemetry,
};
use serde::{Deserialize, Serialize};

/// Proposed RevC primary trigger policy (`T4`): `l0_len < 10 || top1_idf_cov < 0.85`.
/// Invariant to positive multiplicative BM25F score rescaling; not claimed corpus-independent.
pub const REVC_PRIMARY_TRIGGER: TriggerPolicy = TriggerPolicy::Top1IdfCovLt(0.85);

/// The 9 tokens that can occur inside an explicit biomedical span (`covid-19`, `sars-cov-2`,
/// `sars-cov2`, `2019-ncov`, `coronavirus`). Stored as a compact 9-bit mask per document for
/// documents that contain an explicit biomedical span, allowing O(1) `!doc_bio_mask[idx]`
/// verification without re-scanning the document text.
const BIO_CAPABLE_TOKENS: [&str; 9] = [
    "covid",
    "19",
    "sars",
    "cov",
    "2",
    "cov2",
    "2019",
    "ncov",
    "coronavirus",
];

#[inline]
fn bio_capable_bit(tok: &str) -> Option<u16> {
    for (idx, &bt) in BIO_CAPABLE_TOKENS.iter().enumerate() {
        if tok == bt {
            return Some(1u16 << idx);
        }
    }
    None
}

/// Compact per-corpus index built once alongside `QpsBuilder` to eliminate full-string
/// document tokenization during Stage 3 guard checks and trigger feature extraction.
#[derive(Clone, Debug)]
pub struct FastDocGuardIndex {
    /// Shared lowercase token -> `TermId` vocabulary.
    pub vocab: HashMap<String, u32>,
    /// CSR offsets into `exact_terms_data` (length `n_docs + 1`).
    pub exact_terms_offsets: Vec<u32>,
    /// Sorted, deduplicated exact `TermId`s appearing in each document's title or body.
    pub exact_terms_data: Vec<u32>,
    /// CSR offsets into `sub_terms_data` (length `n_docs + 1`).
    pub sub_terms_offsets: Vec<u32>,
    /// Sorted, deduplicated underscore-split sub-token `TermId`s (only for tokens containing `_`).
    pub sub_terms_data: Vec<u32>,
    /// 1 if document contains an explicit biomedical mention, 0 otherwise.
    pub doc_has_explicit_bio: Vec<u8>,
    /// For documents with `doc_has_explicit_bio[d] == 1`, bit `k` is 1 iff `BIO_CAPABLE_TOKENS[k]`
    /// ALSO appears outside any biomedical span (`!doc_bio_mask[idx]`) in document `d`
    /// (either verbatim or as an underscore-split sub-token).
    pub doc_non_bio_overlap_bits: Vec<u16>,
}

impl FastDocGuardIndex {
    pub fn build(docs: &[(String, String)]) -> Self {
        let n_docs = docs.len();
        let mut vocab: HashMap<String, u32> = HashMap::with_capacity(65_536);
        let mut exact_terms_offsets = Vec::with_capacity(n_docs + 1);
        let mut exact_terms_data = Vec::with_capacity(n_docs * 16);
        let mut sub_terms_offsets = Vec::with_capacity(n_docs + 1);
        let mut sub_terms_data = Vec::with_capacity(n_docs / 4);
        let mut doc_has_explicit_bio = Vec::with_capacity(n_docs);
        let mut doc_non_bio_overlap_bits = Vec::with_capacity(n_docs);

        let mut intern = |tok: &str| -> u32 {
            if let Some(&id) = vocab.get(tok) {
                id
            } else {
                let id = vocab.len() as u32;
                vocab.insert(tok.to_string(), id);
                id
            }
        };

        let mut exact_buf: Vec<u32> = Vec::with_capacity(128);
        let mut sub_buf: Vec<u32> = Vec::with_capacity(32);

        for (title, body) in docs {
            exact_terms_offsets.push(exact_terms_data.len() as u32);
            sub_terms_offsets.push(sub_terms_data.len() as u32);

            let doc_tokens = rev_c_safety::tokenize_doc_fields(title, body);
            let (bio_mask, has_bio) = compute_doc_biomedical_mask(&doc_tokens);

            doc_has_explicit_bio.push(if has_bio { 1 } else { 0 });
            let mut non_bio_bits = 0u16;

            exact_buf.clear();
            sub_buf.clear();

            for (idx, tok) in doc_tokens.iter().enumerate() {
                if tok.is_empty() {
                    continue;
                }
                let tid = intern(tok);
                exact_buf.push(tid);

                if has_bio && !bio_mask[idx] {
                    if let Some(bit) = bio_capable_bit(tok) {
                        non_bio_bits |= bit;
                    }
                }

                if tok.contains('_') {
                    for sub in tok.split('_') {
                        if !sub.is_empty() {
                            let sid = intern(sub);
                            sub_buf.push(sid);
                            if has_bio && !bio_mask[idx] {
                                if let Some(bit) = bio_capable_bit(sub) {
                                    non_bio_bits |= bit;
                                }
                            }
                        }
                    }
                }
            }

            exact_buf.sort_unstable();
            exact_buf.dedup();
            exact_terms_data.extend_from_slice(&exact_buf);

            sub_buf.sort_unstable();
            sub_buf.dedup();
            sub_terms_data.extend_from_slice(&sub_buf);

            doc_non_bio_overlap_bits.push(non_bio_bits);
        }

        exact_terms_offsets.push(exact_terms_data.len() as u32);
        sub_terms_offsets.push(sub_terms_data.len() as u32);

        Self {
            vocab,
            exact_terms_offsets,
            exact_terms_data,
            sub_terms_offsets,
            sub_terms_data,
            doc_has_explicit_bio,
            doc_non_bio_overlap_bits,
        }
    }

    pub fn estimated_memory_bytes(&self) -> usize {
        let vocab_bytes: usize = self
            .vocab
            .keys()
            .map(|k| k.capacity() + std::mem::size_of::<(String, u32)>())
            .sum();
        vocab_bytes
            + self.exact_terms_offsets.len() * 4
            + self.exact_terms_data.len() * 4
            + self.sub_terms_offsets.len() * 4
            + self.sub_terms_data.len() * 4
            + self.doc_has_explicit_bio.len()
            + self.doc_non_bio_overlap_bits.len() * 2
    }

    #[inline]
    pub fn doc_exact_terms(&self, doc_id: usize) -> &[u32] {
        let s = self.exact_terms_offsets[doc_id] as usize;
        let e = self.exact_terms_offsets[doc_id + 1] as usize;
        &self.exact_terms_data[s..e]
    }

    #[inline]
    pub fn doc_sub_terms(&self, doc_id: usize) -> &[u32] {
        let s = self.sub_terms_offsets[doc_id] as usize;
        let e = self.sub_terms_offsets[doc_id + 1] as usize;
        &self.sub_terms_data[s..e]
    }

    #[inline]
    pub fn doc_has_exact_term(&self, doc_id: usize, tid: u32) -> bool {
        self.doc_exact_terms(doc_id).binary_search(&tid).is_ok()
    }

    #[inline]
    pub fn doc_has_exact_or_sub_term(&self, doc_id: usize, tid: u32) -> bool {
        self.doc_exact_terms(doc_id).binary_search(&tid).is_ok()
            || self.doc_sub_terms(doc_id).binary_search(&tid).is_ok()
    }
}

/// Zero-allocation streaming check whether `field` contains the contiguous lowercase token
/// sequence `span_tokens` (`m >= 2`). Never allocates a `String` or `Vec`.
fn streaming_field_has_contiguous_span(field: &str, span_tokens: &[String]) -> bool {
    let m = span_tokens.len();
    if m == 0 || field.is_empty() {
        return false;
    }

    // Maintain a small ring/shift window of the last `m` raw token slices (stack-only for m <= 16).
    let mut ring: [&str; 16] = [""; 16];
    let mut heap_ring: Vec<&str> = Vec::new();
    let use_stack = m <= 16;
    if !use_stack {
        heap_ring.resize(m, "");
    }
    let mut seen_count = 0usize;

    let mut rest = field;
    while !rest.is_empty() {
        let mut start_off = None;
        for (idx, ch) in rest.char_indices() {
            if ch.is_alphanumeric() || ch == '_' {
                start_off = Some(idx);
                break;
            }
        }
        let Some(s_idx) = start_off else { break };
        let after = &rest[s_idx..];
        let mut end_off = after.len();
        for (idx, ch) in after.char_indices() {
            if !(ch.is_alphanumeric() || ch == '_') {
                end_off = idx;
                break;
            }
        }
        let raw_tok = &after[..end_off];
        rest = &after[end_off..];

        let slot = seen_count % m;
        if use_stack {
            ring[slot] = raw_tok;
        } else {
            heap_ring[slot] = raw_tok;
        }
        seen_count += 1;

        if seen_count >= m {
            let start_slot = seen_count % m;
            let mut all_match = true;
            for k in 0..m {
                let raw = if use_stack {
                    ring[(start_slot + k) % m]
                } else {
                    heap_ring[(start_slot + k) % m]
                };
                let target = &span_tokens[k];
                let eq = if raw.is_ascii() {
                    raw.eq_ignore_ascii_case(target)
                } else {
                    raw.chars()
                        .flat_map(|c| c.to_lowercase())
                        .eq(target.chars())
                };
                if !eq {
                    all_match = false;
                    break;
                }
            }
            if all_match {
                return true;
            }
        }
    }
    false
}

#[derive(Clone, Debug)]
struct CompiledNonBioReq {
    tid: Option<u32>,
    bio_overlap_bit: Option<u16>,
}

#[derive(Clone, Debug)]
struct CompiledCompoundReq {
    tokens: Vec<String>,
    is_bio_span: bool,
    sub_tids: Option<Vec<u32>>,
    underscore_tid: Option<u32>,
    concat_tid: Option<u32>,
}

#[derive(Clone, Debug)]
struct CompiledAltNewToken {
    tid: Option<u32>,
    stem: String,
    is_triple_phrase_token: bool,
}

/// Query-level compiled guard plan built ONCE per triggered query in ~1-2 us,
/// resolving all vocabulary lookups before checking any candidate documents.
#[derive(Clone, Debug)]
pub struct FastQueryGuardPlan {
    pub has_prot: bool,
    pub impossible_prot_oov: bool,
    non_bio_reqs: Vec<CompiledNonBioReq>,
    bio_only_tids: Vec<Option<u32>>,
    has_bio_only_reqs: bool,
    compound_reqs: Vec<CompiledCompoundReq>,

    pub orig_group_len: usize,
    pub min_required_orig_groups: usize,
    orig_tids: Vec<Option<u32>>,
    orig_stems: Vec<String>,
    alt_new_compiled: Vec<CompiledAltNewToken>,
    has_bio_rewrite: bool,
}

impl FastQueryGuardPlan {
    pub fn compile(
        index: &FastDocGuardIndex,
        profile: &QueryProtectionProfile,
        cov_map: &QueryRewriteCoverageMap,
        guard_mode: RevBGuardMode,
    ) -> Self {
        let has_prot = guard_mode != RevBGuardMode::None
            && (!profile.non_bio_protected_tokens.is_empty()
                || !profile.bio_only_protected_tokens.is_empty()
                || !profile.compound_spans.is_empty());

        let mut impossible_prot_oov = false;

        let mut non_bio_reqs = Vec::with_capacity(profile.non_bio_protected_tokens.len());
        for tok in &profile.non_bio_protected_tokens {
            let tid = index.vocab.get(tok).copied();
            if tid.is_none() && has_prot {
                impossible_prot_oov = true;
            }
            non_bio_reqs.push(CompiledNonBioReq {
                tid,
                bio_overlap_bit: bio_capable_bit(tok),
            });
        }

        let mut bio_only_tids = Vec::with_capacity(profile.bio_only_protected_tokens.len());
        for tok in &profile.bio_only_protected_tokens {
            let tid = index.vocab.get(tok).copied();
            if tid.is_none() && guard_mode == RevBGuardMode::StrictRevB {
                impossible_prot_oov = true;
            }
            bio_only_tids.push(tid);
        }
        let has_bio_only_reqs = !profile.bio_only_protected_tokens.is_empty();

        let mut compound_reqs = Vec::with_capacity(profile.compound_spans.len());
        for sp in &profile.compound_spans {
            let sub_tids: Option<Vec<u32>> = sp
                .tokens
                .iter()
                .map(|t| index.vocab.get(t).copied())
                .collect();
            let underscore_tid = if sp.tokens.len() >= 2 {
                index.vocab.get(&sp.tokens.join("_")).copied()
            } else {
                None
            };
            let concat_tid = if sp.tokens.len() >= 2 {
                index.vocab.get(&sp.tokens.join("")).copied()
            } else {
                None
            };
            if has_prot
                && !(sp.is_bio_span && guard_mode == RevBGuardMode::BioConsistentScoped)
                && sub_tids.is_none()
                && underscore_tid.is_none()
                && concat_tid.is_none()
            {
                impossible_prot_oov = true;
            }
            compound_reqs.push(CompiledCompoundReq {
                tokens: sp.tokens.clone(),
                is_bio_span: sp.is_bio_span,
                sub_tids,
                underscore_tid,
                concat_tid,
            });
        }

        let orig_tids: Vec<Option<u32>> = cov_map
            .orig_tokens
            .iter()
            .map(|t| index.vocab.get(t).copied())
            .collect();

        let alt_new_compiled: Vec<CompiledAltNewToken> = cov_map
            .alt_new_tokens
            .iter()
            .map(|nt| CompiledAltNewToken {
                tid: index.vocab.get(nt).copied(),
                stem: conservative_stem(nt),
                is_triple_phrase_token: matches!(nt.as_str(), "oom" | "nlp" | "none"),
            })
            .collect();

        Self {
            has_prot,
            impossible_prot_oov,
            non_bio_reqs,
            bio_only_tids,
            has_bio_only_reqs,
            compound_reqs,
            orig_group_len: cov_map.orig_tokens.len(),
            min_required_orig_groups: cov_map.min_required_orig_groups,
            orig_tids,
            orig_stems: cov_map.orig_stems.clone(),
            alt_new_compiled,
            has_bio_rewrite: cov_map.has_bio_rewrite,
        }
    }

    /// Exact semantic equivalent of `rev_b_safety::doc_covers_protected_from_tokens`,
    /// operating on `FastDocGuardIndex` with zero heap allocations.
    #[inline]
    pub fn doc_passes_prot<'a, F>(
        &self,
        index: &FastDocGuardIndex,
        doc_id: u64,
        guard_mode: RevBGuardMode,
        doc_text_fn: &mut F,
    ) -> bool
    where
        F: FnMut(u64) -> (&'a str, &'a str),
    {
        if !self.has_prot || guard_mode == RevBGuardMode::None {
            return true;
        }
        if self.impossible_prot_oov {
            return false;
        }

        let d = doc_id as usize;
        let doc_has_bio = index.doc_has_explicit_bio[d] != 0;

        // 1. Non-biomedical protected tokens (outside biomedical spans)
        for req in &self.non_bio_reqs {
            let Some(tid) = req.tid else {
                return false;
            };
            if !index.doc_has_exact_or_sub_term(d, tid) {
                return false;
            }
            if doc_has_bio {
                if let Some(bit) = req.bio_overlap_bit {
                    if (index.doc_non_bio_overlap_bits[d] & bit) == 0 {
                        return false;
                    }
                }
            }
        }

        // 2. Biomedical-only protected tokens
        if self.has_bio_only_reqs {
            match guard_mode {
                RevBGuardMode::StrictRevB => {
                    for &opt_tid in &self.bio_only_tids {
                        let Some(tid) = opt_tid else {
                            return false;
                        };
                        if !index.doc_has_exact_term(d, tid) {
                            return false;
                        }
                    }
                }
                RevBGuardMode::BioConsistentScoped => {
                    if !doc_has_bio {
                        return false;
                    }
                }
                RevBGuardMode::None => {}
            }
        }

        // 3. Compound spans: O(log L) TermId pre-filter, falling back to zero-alloc streaming
        //    contiguous-window scan ONLY when all sub-tokens are present and neither underscore
        //    nor concatenated single-token form matched.
        for sp in &self.compound_reqs {
            if sp.is_bio_span && guard_mode == RevBGuardMode::BioConsistentScoped {
                if !doc_has_bio {
                    return false;
                }
                continue;
            }
            if sp.tokens.len() == 1 {
                if let Some(ref tids) = sp.sub_tids {
                    if !index.doc_has_exact_term(d, tids[0]) {
                        return false;
                    }
                } else {
                    return false;
                }
                continue;
            }
            if let Some(utid) = sp.underscore_tid {
                if index.doc_has_exact_term(d, utid) {
                    continue;
                }
            }
            if let Some(ctid) = sp.concat_tid {
                if index.doc_has_exact_term(d, ctid) {
                    continue;
                }
            }
            let Some(ref tids) = sp.sub_tids else {
                return false;
            };
            if !tids.iter().all(|&tid| index.doc_has_exact_term(d, tid)) {
                return false;
            }
            let (title, body) = doc_text_fn(doc_id);
            if !streaming_field_has_contiguous_span(title, &sp.tokens)
                && !streaming_field_has_contiguous_span(body, &sp.tokens)
            {
                return false;
            }
        }

        true
    }

    /// Exact semantic equivalent of `rev_b_safety::doc_meets_orig_coverage_floor`,
    /// using stack-only bitset tracking and O(log L) binary searches on `exact_terms_data`.
    #[inline]
    pub fn doc_passes_orig_cov(
        &self,
        index: &FastDocGuardIndex,
        doc_id: u64,
        orig_cov_mode: OrigCovMode,
    ) -> bool {
        if orig_cov_mode == OrigCovMode::None || self.orig_group_len == 0 {
            return true;
        }
        let d = doc_id as usize;
        let exact = index.doc_exact_terms(d);
        let g_orig = self.orig_group_len;

        // `MAXIMUM_QUERY_GROUPS == 128`, so a single `u128` tracks all group positions on the stack!
        let mut covered_mask: u128 = 0;
        let mut matched_groups = 0usize;

        for (g, &opt_tid) in self.orig_tids.iter().enumerate() {
            if let Some(tid) = opt_tid {
                if exact.binary_search(&tid).is_ok() {
                    covered_mask |= 1u128 << g;
                    matched_groups += 1;
                }
            }
        }

        if matched_groups >= self.min_required_orig_groups {
            return true;
        }

        if orig_cov_mode == OrigCovMode::BlanketVerbatim || self.alt_new_compiled.is_empty() {
            return false;
        }

        let mut matched_new_any = false;
        let mut uncredited_new_tokens = 0usize;
        let mut phrase_credit_if_uncredited = 0usize;

        for nt in &self.alt_new_compiled {
            let Some(tid) = nt.tid else {
                continue;
            };
            if exact.binary_search(&tid).is_err() {
                continue;
            }
            matched_new_any = true;
            phrase_credit_if_uncredited += if nt.is_triple_phrase_token { 3 } else { 2 };

            let mut credited_morph = false;
            if nt.stem.len() >= 3 {
                for g in 0..g_orig {
                    if (covered_mask & (1u128 << g)) == 0 && self.orig_stems[g] == nt.stem {
                        covered_mask |= 1u128 << g;
                        matched_groups += 1;
                        credited_morph = true;
                        break;
                    }
                }
            }
            if !credited_morph {
                uncredited_new_tokens += 1;
            }
        }

        if !matched_new_any {
            return false;
        }

        if matched_groups >= self.min_required_orig_groups {
            return true;
        }

        if self.has_bio_rewrite && index.doc_has_explicit_bio[d] != 0 {
            let bio_credit = 2usize.min(g_orig.saturating_sub(matched_groups));
            matched_groups += bio_credit;
            if matched_groups >= self.min_required_orig_groups {
                return true;
            }
        }

        if uncredited_new_tokens > 0 {
            matched_groups = (matched_groups + phrase_credit_if_uncredited).min(g_orig);
        }

        matched_groups >= self.min_required_orig_groups
    }
}

/// Stage 3 Variant A: Indexed Eager `M1_LockTopP` (replaces full-string tokenization with
/// `FastDocGuardIndex` while still evaluating all non-locked `alt` hits — for clean ablation).
pub fn merge_m1_indexed_eager<'a, F>(
    index: &FastDocGuardIndex,
    l0: &[(u64, f32)],
    alt: &[(u64, f32)],
    k_lock: usize,
    scale: f32,
    plan: &FastQueryGuardPlan,
    guard_mode: RevBGuardMode,
    orig_cov_mode: OrigCovMode,
    mut doc_text_fn: F,
    telemetry: &mut RevBGuardTelemetry,
) -> Vec<u64>
where
    F: FnMut(u64) -> (&'a str, &'a str),
{
    let mut out: Vec<u64> = Vec::with_capacity(TOP_K);
    let mut locked: HashSet<u64> = HashSet::with_capacity(k_lock);
    for &(d, _) in l0.iter().take(k_lock) {
        if locked.insert(d) {
            out.push(d);
        }
    }

    let mut cands: HashMap<u64, (f32, bool)> = HashMap::with_capacity(l0.len() + alt.len());
    for &(d, s) in l0.iter().skip(k_lock) {
        if !locked.contains(&d) {
            cands.insert(d, (s, true));
        }
    }

    let has_prot = plan.has_prot;
    let check_cov = orig_cov_mode != OrigCovMode::None && plan.min_required_orig_groups > 1;

    if !alt.is_empty() {
        telemetry.queries_triggered += 1;
        if has_prot {
            telemetry.queries_triggered_with_prot += 1;
        }
    }

    let mut rejected_this_q = 0usize;
    for &(d, s) in alt {
        if locked.contains(&d) {
            continue;
        }
        if has_prot || check_cov {
            telemetry.alt_candidates_checked += 1;
            if has_prot && !plan.doc_passes_prot(index, d, guard_mode, &mut doc_text_fn) {
                telemetry.alt_candidates_rejected_total += 1;
                telemetry.alt_candidates_rejected_by_prot_id += 1;
                rejected_this_q += 1;
                continue;
            }
            if check_cov && !plan.doc_passes_orig_cov(index, d, orig_cov_mode) {
                telemetry.alt_candidates_rejected_total += 1;
                telemetry.alt_candidates_rejected_by_orig_cov += 1;
                rejected_this_q += 1;
                continue;
            }
        }
        let sc = s * scale;
        cands
            .entry(d)
            .and_modify(|(cur, _)| {
                if sc > *cur {
                    *cur = sc;
                }
            })
            .or_insert((sc, false));
    }

    if rejected_this_q > 0 {
        telemetry.queries_with_guard_rejection += 1;
    }

    let mut rem: Vec<(u64, f32, bool)> = cands
        .into_iter()
        .map(|(d, (s, in_l0))| (d, s, in_l0))
        .collect();
    rem.sort_by(|a, b| {
        b.1.total_cmp(&a.1)
            .then_with(|| b.2.cmp(&a.2))
            .then_with(|| a.0.cmp(&b.0))
    });
    for (d, _, _) in rem {
        if out.len() >= TOP_K {
            break;
        }
        out.push(d);
    }
    out
}

/// Stage 3 Variant B: Indexed + Bounded-Lazy Two-Pointer `M1_LockTopP` merge.
/// - Skips all `alt` candidates already emitted from `L0` at a higher or equal score (`s_l0 >= s_alt * scale`).
/// - Stops immediately once `out.len() == output_k` (`TOP_K = 100` for exact full-list parity, or `10` for top-10 serving).
/// - Skips redundant `OrigCov` checks for candidates already returned by `L0_literal` (`in_l0_tail`),
///   since `QpsIndex` already proved `M_verbatim / G_orig >= 0.20` for every `L0` hit.
/// - Preserves exact score + `(in_l0 DESC, doc_id ASC)` tie-breaking parity with `RevB-Strict`.
pub fn merge_m1_indexed_bounded_lazy<'a, F>(
    index: &FastDocGuardIndex,
    l0: &[(u64, f32)],
    alt: &[(u64, f32)],
    k_lock: usize,
    scale: f32,
    output_k: usize,
    plan: &FastQueryGuardPlan,
    guard_mode: RevBGuardMode,
    orig_cov_mode: OrigCovMode,
    mut doc_text_fn: F,
    telemetry: &mut RevBGuardTelemetry,
) -> Vec<u64>
where
    F: FnMut(u64) -> (&'a str, &'a str),
{
    let mut out: Vec<u64> = Vec::with_capacity(output_k);
    let mut emitted: HashSet<u64> = HashSet::with_capacity(output_k + k_lock);

    for &(d, _) in l0.iter().take(k_lock) {
        if out.len() >= output_k {
            return out;
        }
        if emitted.insert(d) {
            out.push(d);
        }
    }

    let l0_tail = if l0.len() > k_lock {
        &l0[k_lock..]
    } else {
        &[]
    };
    let mut l0_tail_set: HashSet<u64> = HashSet::with_capacity(l0_tail.len());
    for &(d, _) in l0_tail {
        if !emitted.contains(&d) {
            l0_tail_set.insert(d);
        }
    }

    let has_prot = plan.has_prot;
    let check_cov = orig_cov_mode != OrigCovMode::None && plan.min_required_orig_groups > 1;

    if !alt.is_empty() {
        telemetry.queries_triggered += 1;
        if has_prot {
            telemetry.queries_triggered_with_prot += 1;
        }
    }

    // If `impossible_prot_oov` is true, NO alternate hit can pass `ProtGuard`, so skip all `alt` in O(1)!
    if has_prot && plan.impossible_prot_oov {
        for &(d, _) in l0_tail {
            if out.len() >= output_k {
                break;
            }
            if emitted.insert(d) {
                out.push(d);
            }
        }
        return out;
    }

    let mut i = 0usize;
    let mut j = 0usize;
    let mut rejected_this_q = 0usize;
    // Scratch buffer allocated ONLY when `alt` contains an equal-score tie group (`len > 1`),
    // ensuring `(in_l0 DESC, doc_id ASC)` order matches `merge_m1_lock_top_p_rev_b` bit-for-bit.
    let mut alt_tie_buf: Vec<(u64, f32, bool)> = Vec::new();
    let mut alt_tie_pos = 0usize;

    while out.len() < output_k {
        // Advance `i` past already-emitted L0 tail docs
        while i < l0_tail.len() && emitted.contains(&l0_tail[i].0) {
            i += 1;
        }
        // Advance `alt_tie_pos` past already-emitted docs in the active tie group
        while alt_tie_pos < alt_tie_buf.len() && emitted.contains(&alt_tie_buf[alt_tie_pos].0) {
            alt_tie_pos += 1;
        }
        if alt_tie_pos >= alt_tie_buf.len() {
            alt_tie_buf.clear();
            alt_tie_pos = 0;
            // Advance `j` past already-emitted alt docs
            while j < alt.len() && emitted.contains(&alt[j].0) {
                j += 1;
            }
            if j < alt.len() {
                let asc0 = alt[j].1 * scale;
                if j + 1 < alt.len()
                    && (alt[j + 1].1 * scale).total_cmp(&asc0) == std::cmp::Ordering::Equal
                {
                    let mut k = j;
                    while k < alt.len()
                        && (alt[k].1 * scale).total_cmp(&asc0) == std::cmp::Ordering::Equal
                    {
                        let d = alt[k].0;
                        if !emitted.contains(&d) {
                            alt_tie_buf.push((d, asc0, l0_tail_set.contains(&d)));
                        }
                        k += 1;
                    }
                    j = k;
                    alt_tie_buf.sort_by(|a, b| b.2.cmp(&a.2).then_with(|| a.0.cmp(&b.0)));
                }
            }
        }

        let next_alt = if alt_tie_pos < alt_tie_buf.len() {
            Some((alt_tie_buf[alt_tie_pos], true))
        } else if j < alt.len() {
            let (ad, as_raw) = alt[j];
            Some(((ad, as_raw * scale, l0_tail_set.contains(&ad)), false))
        } else {
            None
        };

        match (l0_tail.get(i), next_alt) {
            (None, None) => break,
            (Some(&(ld, _)), None) => {
                emitted.insert(ld);
                out.push(ld);
                i += 1;
            }
            (None, Some(((ad, _, _), from_tie_buf))) => {
                if from_tie_buf {
                    alt_tie_pos += 1;
                } else {
                    j += 1;
                }
                if has_prot || check_cov {
                    telemetry.alt_candidates_checked += 1;
                    if has_prot && !plan.doc_passes_prot(index, ad, guard_mode, &mut doc_text_fn) {
                        telemetry.alt_candidates_rejected_total += 1;
                        telemetry.alt_candidates_rejected_by_prot_id += 1;
                        rejected_this_q += 1;
                        continue;
                    }
                    if check_cov && !plan.doc_passes_orig_cov(index, ad, orig_cov_mode) {
                        telemetry.alt_candidates_rejected_total += 1;
                        telemetry.alt_candidates_rejected_by_orig_cov += 1;
                        rejected_this_q += 1;
                        continue;
                    }
                }
                emitted.insert(ad);
                out.push(ad);
            }
            (Some(&(ld, ls)), Some(((ad, asc, ad_in_l0), from_tie_buf))) => {
                // Compare `(ls, true, ld)` vs `(asc, ad_in_l0, ad)` matching exact `rem.sort_by` order:
                // score DESC, in_l0 DESC, doc_id ASC.
                let take_l0 = match ls.total_cmp(&asc) {
                    std::cmp::Ordering::Greater => true,
                    std::cmp::Ordering::Less => false,
                    std::cmp::Ordering::Equal => {
                        if !ad_in_l0 {
                            true
                        } else {
                            ld <= ad
                        }
                    }
                };

                if take_l0 {
                    emitted.insert(ld);
                    out.push(ld);
                    i += 1;
                } else {
                    if from_tie_buf {
                        alt_tie_pos += 1;
                    } else {
                        j += 1;
                    }
                    if has_prot || check_cov {
                        telemetry.alt_candidates_checked += 1;
                        if has_prot
                            && !plan.doc_passes_prot(index, ad, guard_mode, &mut doc_text_fn)
                        {
                            telemetry.alt_candidates_rejected_total += 1;
                            telemetry.alt_candidates_rejected_by_prot_id += 1;
                            rejected_this_q += 1;
                            continue;
                        }
                        if check_cov && !plan.doc_passes_orig_cov(index, ad, orig_cov_mode) {
                            telemetry.alt_candidates_rejected_total += 1;
                            telemetry.alt_candidates_rejected_by_orig_cov += 1;
                            rejected_this_q += 1;
                            continue;
                        }
                    }
                    emitted.insert(ad);
                    out.push(ad);
                }
            }
        }
    }

    if rejected_this_q > 0 {
        telemetry.queries_with_guard_rejection += 1;
    }

    out
}

/// Dimensionless, corpus-independent trigger features computed strictly from `L0_literal`
/// output, the unlabeled corpus lexicon (`ds_lex.idf`), and `FastDocGuardIndex` (`~100 ns`).
#[derive(Clone, Copy, Debug, Default, Serialize)]
pub struct TriggerFeatures {
    pub l0_len: usize,
    pub orig_group_len: usize,
    pub l0_top1: f32,
    /// `l0_top1 / sum_{t in orig_tokens} idf(t)` (cancels query length & log(N) corpus scale).
    pub norm_idf_top1: f32,
    /// `l0_top1 / l0_top10` (strictly dimensionless score dominance margin; `f32::INFINITY` if `< 10` hits).
    pub top1_to_top10_ratio: f32,
    /// Fraction of distinct query content (non-stopword) tokens present in `l0[0]` in `[0.0, 1.0]`.
    pub top1_content_cov: f32,
    /// IDF-weighted fraction of distinct query content tokens present in `l0[0]` in `[0.0, 1.0]`.
    pub top1_idf_cov: f32,
    /// Mean IDF-weighted content coverage across `l0[..3]` in `[0.0, 1.0]`.
    pub top3_mean_idf_cov: f32,
}

pub fn compute_trigger_features(
    orig_tokens: &[String],
    l0_hits: &[(u64, f32)],
    ds_lex: &DatasetLexicon,
    guard_idx: &FastDocGuardIndex,
) -> TriggerFeatures {
    let l0_len = l0_hits.len();
    let orig_group_len = orig_tokens.len();
    let l0_top1 = l0_hits.first().map(|x| x.1).unwrap_or(0.0);

    let default_idf = ((ds_lex.n_docs.max(1) as f64) + 1.0).ln() + 1.0;
    let mut sum_all_idf = 0.0f64;
    for t in orig_tokens {
        sum_all_idf += ds_lex.idf.get(t).copied().unwrap_or(default_idf);
    }
    let norm_idf_top1 = if sum_all_idf > 0.0 {
        (l0_top1 as f64 / sum_all_idf) as f32
    } else {
        0.0
    };

    let top1_to_top10_ratio = if l0_len >= 10 && l0_hits[9].1 > 0.0 {
        l0_top1 / l0_hits[9].1
    } else if l0_len == 0 {
        0.0
    } else {
        1.0
    };

    // Extract unique content tokens (non-stopword, len > 1 or digit/underscore)
    let mut content_tids: Vec<(Option<u32>, f64)> = Vec::with_capacity(orig_group_len);
    let mut seen: HashSet<&str> = HashSet::with_capacity(orig_group_len);
    for t in orig_tokens {
        if (!crate::alt_eval::is_stopword(t) && t.chars().count() > 1)
            || crate::alt_eval::has_digit_or_underscore(t)
        {
            if seen.insert(t.as_str()) {
                let tid = guard_idx.vocab.get(t).copied();
                let idf = ds_lex.idf.get(t).copied().unwrap_or(default_idf);
                content_tids.push((tid, idf));
            }
        }
    }
    if content_tids.is_empty() {
        for t in orig_tokens {
            if seen.insert(t.as_str()) {
                let tid = guard_idx.vocab.get(t).copied();
                let idf = ds_lex.idf.get(t).copied().unwrap_or(default_idf);
                content_tids.push((tid, idf));
            }
        }
    }

    let total_content = content_tids.len().max(1) as f64;
    let total_content_idf: f64 = content_tids.iter().map(|x| x.1).sum::<f64>().max(1e-9);

    let cov_for_doc = |doc_id: u64| -> (f32, f32) {
        let exact = guard_idx.doc_exact_terms(doc_id as usize);
        let mut matched_cnt = 0usize;
        let mut matched_idf = 0.0f64;
        for &(opt_tid, idf) in &content_tids {
            if let Some(tid) = opt_tid {
                if exact.binary_search(&tid).is_ok() {
                    matched_cnt += 1;
                    matched_idf += idf;
                }
            }
        }
        (
            (matched_cnt as f64 / total_content) as f32,
            (matched_idf / total_content_idf) as f32,
        )
    };

    let (top1_content_cov, top1_idf_cov) = if let Some(&(d0, _)) = l0_hits.first() {
        cov_for_doc(d0)
    } else {
        (0.0, 0.0)
    };

    let top3_mean_idf_cov = if l0_hits.is_empty() {
        0.0
    } else {
        let k = l0_hits.len().min(3);
        let sum: f32 = l0_hits[..k].iter().map(|&(d, _)| cov_for_doc(d).1).sum();
        sum / (k as f32)
    };

    TriggerFeatures {
        l0_len,
        orig_group_len,
        l0_top1,
        norm_idf_top1,
        top1_to_top10_ratio,
        top1_content_cov,
        top1_idf_cov,
        top3_mean_idf_cov,
    }
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub enum TriggerPolicy {
    /// Reference Iteration 2 pooled raw-score trigger (`l0_len < 10 || l0_top1 < 30.522`).
    RawScoreLt(f32),
    /// Trigger on every query (upper-bound reference).
    Always,
    /// `l0_len < 10 || norm_idf_top1 < tau`.
    NormIdfTop1Lt(f32),
    /// `l0_len < 10 || top1_to_top10_ratio < tau`.
    Top1ToTop10RatioLt(f32),
    /// `l0_len < 10 || top1_content_cov < tau`.
    Top1ContentCovLt(f32),
    /// `l0_len < 10 || top1_idf_cov < tau`.
    Top1IdfCovLt(f32),
    /// `l0_len < 10 || top3_mean_idf_cov < tau`.
    Top3MeanIdfCovLt(f32),
    /// Composite scale-invariant trigger: `l0_len < 10 || (top1_idf_cov < tau_cov && top1_to_top10_ratio < tau_margin)`.
    CompositeIdfCovAndMargin { tau_cov: f32, tau_margin: f32 },
    /// Composite scale-invariant trigger: `l0_len < 10 || (norm_idf_top1 < tau_idf && top1_idf_cov < tau_cov)`.
    CompositeNormIdfAndCov { tau_idf: f32, tau_cov: f32 },
    /// Composite scale-invariant trigger: `l0_len < 10 || (top1_idf_cov < tau_cov || top1_to_top10_ratio < tau_margin)`.
    CompositeIdfCovOrMargin { tau_cov: f32, tau_margin: f32 },
}

impl TriggerPolicy {
    #[inline]
    pub fn should_trigger(self, f: &TriggerFeatures) -> bool {
        if f.l0_len < 10 {
            return true;
        }
        match self {
            TriggerPolicy::RawScoreLt(tau) => f.l0_top1 < tau,
            TriggerPolicy::Always => true,
            TriggerPolicy::NormIdfTop1Lt(tau) => f.norm_idf_top1 < tau,
            TriggerPolicy::Top1ToTop10RatioLt(tau) => f.top1_to_top10_ratio < tau,
            TriggerPolicy::Top1ContentCovLt(tau) => f.top1_content_cov < tau,
            TriggerPolicy::Top1IdfCovLt(tau) => f.top1_idf_cov < tau,
            TriggerPolicy::Top3MeanIdfCovLt(tau) => f.top3_mean_idf_cov < tau,
            TriggerPolicy::CompositeIdfCovAndMargin {
                tau_cov,
                tau_margin,
            } => f.top1_idf_cov < tau_cov && f.top1_to_top10_ratio < tau_margin,
            TriggerPolicy::CompositeNormIdfAndCov { tau_idf, tau_cov } => {
                f.norm_idf_top1 < tau_idf && f.top1_idf_cov < tau_cov
            }
            TriggerPolicy::CompositeIdfCovOrMargin {
                tau_cov,
                tau_margin,
            } => f.top1_idf_cov < tau_cov || f.top1_to_top10_ratio < tau_margin,
        }
    }
}

/// Helper to tokenize raw query text for `compute_trigger_features` matching QPS tokenization.
pub fn literal_query_tokens_for_trigger(orig_text: &str) -> Vec<String> {
    let mut toks = qps_tokenize_plain(orig_text);
    toks.truncate(neon_lexical_substrate::MAXIMUM_QUERY_GROUPS);
    toks
}

#[cfg(test)]
mod tests {
    use super::*;
    use rev_c_safety::{analyze_query_protection, merge_m1_lock_top_p_rev_b};

    #[test]
    fn fast_indexed_guard_matches_rev_b_strict_and_bio_on_edge_cases() {
        let docs = vec![
            (
                String::new(),
                "Kernel ABI compatibility for release v1.4 in router updated in 2019.".to_string(),
            ),
            (
                String::new(),
                "Kernel ABI compatibility for release v1.2 in router.".to_string(),
            ),
            (
                String::new(),
                "SARS-CoV-2 vaccine efficacy in phase 3 clinical trial.".to_string(),
            ),
            (
                String::new(),
                "SARS-CoV-2 vaccine efficacy in phase 2 clinical trial.".to_string(),
            ),
            (
                String::new(),
                "phoenix-memory-coordinator supports UI rendering.".to_string(),
            ),
            (
                String::new(),
                "phoenix_lexical_qps handles bounded candidate selection.".to_string(),
            ),
            (
                String::new(),
                "Router table UB-12 was benchmarked across 44 worker threads.".to_string(),
            ),
            (
                String::new(),
                "Head parameters for UB-44 confirmed in router.".to_string(),
            ),
            (
                String::new(),
                "Two inference workers exited with OOM on the 36-premise batch.".to_string(),
            ),
            (
                String::new(),
                "Shared memory buffer pools improve rendering throughput.".to_string(),
            ),
        ];

        let guard_idx = FastDocGuardIndex::build(&docs);
        let queries = vec![
            (
                "Verify kernel ABI compatibility for release v1.2 in router",
                vec!["kernel abi compatibility release v1 2 router".to_string()],
            ),
            (
                "COVID-19 vaccine efficacy in phase 2 trial",
                vec!["sars cov 2 coronavirus vaccine efficacy phase 2 trial".to_string()],
            ),
            (
                "Which module depends on phoenix-lexical-qps?",
                vec!["module depends phoenix lexical qps".to_string()],
            ),
            (
                "Verify head parameters for UB-44 in router.",
                vec!["verify head parameters ub 44 router".to_string()],
            ),
            (
                "Which workers failed out of memory?",
                vec!["workers failed oom".to_string()],
            ),
            (
                "Which service depends on memory allocation?",
                vec!["service depends memory allocation".to_string()],
            ),
        ];

        let l0: Vec<(u64, f32)> = vec![(9, 10.0), (4, 8.0)];
        let alt: Vec<(u64, f32)> = (0..docs.len() as u64)
            .map(|d| (d, 40.0 - (d as f32) * 1.5))
            .collect();

        for (q, alts) in &queries {
            let prof = analyze_query_protection(q);
            let cmap = QueryRewriteCoverageMap::build(&prof, alts);
            for gmode in [
                RevBGuardMode::StrictRevB,
                RevBGuardMode::BioConsistentScoped,
            ] {
                let mut ref_tel = RevBGuardTelemetry::default();
                let ref_out = merge_m1_lock_top_p_rev_b(
                    &l0,
                    &alt,
                    1,
                    0.50,
                    &prof,
                    &cmap,
                    gmode,
                    OrigCovMode::RewriteCredit,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut ref_tel,
                );

                let plan = FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, gmode);
                let mut eager_tel = RevBGuardTelemetry::default();
                let eager_out = merge_m1_indexed_eager(
                    &guard_idx,
                    &l0,
                    &alt,
                    1,
                    0.50,
                    &plan,
                    gmode,
                    OrigCovMode::RewriteCredit,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut eager_tel,
                );
                assert_eq!(
                    ref_out, eager_out,
                    "eager parity failed for q={q}, mode={gmode:?}"
                );

                let mut lazy_tel = RevBGuardTelemetry::default();
                let lazy_out = merge_m1_indexed_bounded_lazy(
                    &guard_idx,
                    &l0,
                    &alt,
                    1,
                    0.50,
                    TOP_K,
                    &plan,
                    gmode,
                    OrigCovMode::RewriteCredit,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut lazy_tel,
                );
                assert_eq!(
                    ref_out, lazy_out,
                    "lazy parity failed for q={q}, mode={gmode:?}"
                );
            }
        }
    }

    #[test]
    fn bounded_lazy_merge_skips_candidates_below_topk_cutoff_and_matches_reference() {
        let mut docs = Vec::new();
        for i in 0..200 {
            docs.push((
                format!("Doc {i}"),
                format!("phoenix shard compaction worker metric alpha beta gamma {i}"),
            ));
        }
        let guard_idx = FastDocGuardIndex::build(&docs);
        let q = "Which workers failed out of memory during shard compaction?";
        let alts = vec!["workers failed oom shard compaction".to_string()];
        let prof = analyze_query_protection(q);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);

        // L0 has 100 docs with scores 100..1; alt has 100 docs where only top 5 beat L0's bottom
        let l0: Vec<(u64, f32)> = (0..100u64).map(|d| (d, 100.0 - d as f32)).collect();
        let alt: Vec<(u64, f32)> = (100..200u64)
            .map(|d| {
                let s = if d < 105 {
                    180.0 - (d - 100) as f32
                } else {
                    0.5
                };
                (d, s)
            })
            .collect();

        let mut ref_tel = RevBGuardTelemetry::default();
        let ref_out = merge_m1_lock_top_p_rev_b(
            &l0,
            &alt,
            8,
            0.50,
            &prof,
            &cmap,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut ref_tel,
        );

        let plan = FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);
        let mut lazy_tel = RevBGuardTelemetry::default();
        let lazy_out = merge_m1_indexed_bounded_lazy(
            &guard_idx,
            &l0,
            &alt,
            8,
            0.50,
            TOP_K,
            &plan,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut lazy_tel,
        );

        assert_eq!(ref_out, lazy_out);
        assert!(
            lazy_tel.alt_candidates_checked < 10,
            "expected bounded-lazy to skip ~95 low-score alt hits, checked={}",
            lazy_tel.alt_candidates_checked
        );
    }

    #[test]
    fn bounded_lazy_merge_preserves_exact_equal_score_in_l0_tie_breaking() {
        let docs: Vec<(String, String)> = (0..60)
            .map(|i| {
                (
                    format!("Doc {i}"),
                    format!("how to learn rust programming language basics {i}"),
                )
            })
            .collect();
        let guard_idx = FastDocGuardIndex::build(&docs);
        let q = "how do i learn rust programming language";
        let alts = vec!["learn rust programming".to_string()];
        let prof = analyze_query_protection(q);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);

        // L0 has locked doc 0, tail doc 50 at score 10.0, and tail doc 20 at score 5.0
        let l0 = vec![(0u64, 30.0f32), (50u64, 10.0f32), (20u64, 5.0f32)];
        // alt has exact-score tie group at 20.0 (scaled 10.0):
        // doc 10 (not in L0, smaller doc_id) and doc 20 (in L0, larger doc_id, smaller than 50)
        // Expected order after lock 0: doc 20 (10.0, in_l0=true, id=20), doc 50 (10.0, in_l0=true, id=50), doc 10 (10.0, in_l0=false, id=10)
        let alt = vec![(10u64, 20.0f32), (20u64, 20.0f32)];

        let mut ref_tel = RevBGuardTelemetry::default();
        let ref_out = merge_m1_lock_top_p_rev_b(
            &l0,
            &alt,
            1,
            0.50,
            &prof,
            &cmap,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut ref_tel,
        );
        assert_eq!(ref_out, vec![0, 20, 50, 10]);

        let plan = FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);
        let mut lazy_tel = RevBGuardTelemetry::default();
        let lazy_out = merge_m1_indexed_bounded_lazy(
            &guard_idx,
            &l0,
            &alt,
            1,
            0.50,
            TOP_K,
            &plan,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut lazy_tel,
        );
        assert_eq!(ref_out, lazy_out);
    }

    #[test]
    fn fast_indexed_revc_matches_naive_on_digit_bearing_three_segment_kebab_cases() {
        let docs = vec![
            (
                String::new(),
                "Module checkpoint-init-v3 verified seal integrity later.".to_string(),
            ),
            (
                String::new(),
                "Background compaction runs on other-module-v3.".to_string(),
            ),
            (
                String::new(),
                "Compaction invoked checkpoint_seal_v3 and hit OOM during flush.".to_string(),
            ),
            (
                String::new(),
                "Compaction invoked checkpoint-seal-v3 during flush.".to_string(),
            ),
            (
                String::new(),
                "Node shard-backup-01 restarted worker threads during replay.".to_string(),
            ),
            (
                String::new(),
                "Daemon shard_worker_01 terminated cleanly after drain.".to_string(),
            ),
            (
                String::new(),
                "Help a 6-year-old learn piano scales every evening.".to_string(),
            ),
        ];
        let guard_idx = FastDocGuardIndex::build(&docs);
        let cases = [
            (
                "Why did checkpoint-seal-v3 run out of memory during compaction?",
                vec!["checkpoint seal v3 oom compaction".to_string()],
                vec![(0u64, false), (1u64, false), (2u64, true), (3u64, true)],
            ),
            (
                "Did shard-worker-01 shut down cleanly during replay?",
                vec!["shard worker 01 terminated replay".to_string()],
                vec![(4u64, false), (5u64, true)],
            ),
            (
                "How can I motivate my 6-year-old child to practice piano?",
                vec!["motivate 6 year old child piano".to_string()],
                vec![(6u64, true)],
            ),
        ];

        for (q, alts, checks) in cases {
            let prof = analyze_query_protection(q);
            let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
            let plan =
                FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);
            for (d, expected) in checks {
                let naive_ok = rev_c_safety::doc_covers_protected_rev_b(
                    &docs[d as usize].0,
                    &docs[d as usize].1,
                    &prof,
                    RevBGuardMode::StrictRevB,
                ) && rev_c_safety::doc_meets_orig_coverage_floor(
                    &rev_c_safety::tokenize_doc_fields(&docs[d as usize].0, &docs[d as usize].1),
                    &cmap,
                    OrigCovMode::RewriteCredit,
                );
                let fast_ok =
                    plan.doc_passes_prot(&guard_idx, d, RevBGuardMode::StrictRevB, &mut |id| {
                        (docs[id as usize].0.as_str(), docs[id as usize].1.as_str())
                    }) && plan.doc_passes_orig_cov(&guard_idx, d, OrigCovMode::RewriteCredit);
                assert_eq!(
                    naive_ok, fast_ok,
                    "fast vs naive parity failed on q={q}, doc={d}"
                );
                assert_eq!(
                    fast_ok, expected,
                    "expected={expected} failed on q={q}, doc={d}"
                );
            }
        }
    }
}
