//! Production Economics Evaluation: Shared `QpsIndex` TermId Vocabulary Guard Index.
//!
//! Because `phoenix-lexical-qps` tokenizes on `ch.is_alphanumeric() || ch == '_'` (lowercased)
//! (`phoenix-lexical-qps/src/tokenize.rs:24`), 100% of `FastDocGuardIndex::exact_terms` tokens
//! already exist in `QpsIndex`'s internal `term_ids: HashMap<CompactString, u32>` (`0..Q`).
//!
//! Only underscore-split sub-tokens (`sub_terms`, e.g., `404` inside `err_404`) that never
//! occur as standalone exact terms anywhere in the corpus need an overflow vocabulary
//! (`sub_only_vocab`, assigned IDs `Q..Q+S`, typically 1-4% of corpus vocabulary).
//!
//! Right now `QpsIndex::term_ids` is private (`phoenix-native/` is frozen). This module
//! models that exact shared-vocab layout faithfully (without altering `phoenix-native/`),
//! verifies 100% bit-for-bit guard parity with `qps_it3_revc::FastDocGuardIndex`, and measures
//! exact incremental RAM saved when reusing `QpsIndex`'s existing `TermId` vocabulary.

use std::collections::{HashMap, HashSet};
use std::mem::size_of;

use qps_it3_revc::rev_c_safety::{
    compute_doc_biomedical_mask, tokenize_doc_fields, OrigCovMode, QueryProtectionProfile,
    QueryRewriteCoverageMap, RevBGuardMode,
};
use qps_it3_revc::FastDocGuardIndex;
use serde::Serialize;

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
    BIO_CAPABLE_TOKENS
        .iter()
        .position(|&bt| bt == tok)
        .map(|idx| 1u16 << idx)
}

/// Models the read-only vocabulary view that a minimal 10-line `QpsIndex::term_id(&self, &str)`
/// accessor would expose directly from `QpsIndex::term_ids` without duplicating string storage.
pub struct SimulatedQpsVocabView {
    pub term_ids: HashMap<String, u32>,
}

impl SimulatedQpsVocabView {
    pub fn from_exact_terms_of(docs: &[(String, String)]) -> Self {
        let mut term_ids: HashMap<String, u32> = HashMap::with_capacity(65_536);
        for (title, body) in docs {
            for tok in tokenize_doc_fields(title, body) {
                if !term_ids.contains_key(&tok) {
                    let id = term_ids.len() as u32;
                    term_ids.insert(tok, id);
                }
            }
        }
        Self { term_ids }
    }

    #[inline]
    pub fn get(&self, term: &str) -> Option<u32> {
        self.term_ids.get(term).copied()
    }

    #[inline]
    pub fn len(&self) -> usize {
        self.term_ids.len()
    }
}

/// Guard index reusing `QpsIndex`'s `0..qps_vocab_len` TermIds for all exact terms and storing
/// ONLY the tiny `sub_only_vocab` overflow (`qps_vocab_len..`) for underscore-only sub-tokens.
pub struct SharedVocabGuardIndex {
    pub qps_vocab_len: u32,
    /// Overflow vocabulary ONLY for underscore-split sub-tokens absent from `QpsIndex.term_ids`.
    pub sub_only_vocab: HashMap<String, u32>,
    pub exact_terms_offsets: Vec<u32>,
    pub exact_terms_data: Vec<u32>,
    pub sub_terms_offsets: Vec<u32>,
    pub sub_terms_data: Vec<u32>,
    pub doc_has_explicit_bio: Vec<u8>,
    pub doc_non_bio_overlap_bits: Vec<u16>,
    /// Compact DF array indexed directly by `QpsIndex` TermId (`0..qps_vocab_len`), eliminating
    /// `DatasetLexicon`'s duplicate `HashMap<String, u64>` and `HashMap<String, f64>`!
    pub term_df_by_qps_id: Vec<u32>,
}

#[derive(Clone, Debug, Serialize)]
pub struct VocabReuseEconomics {
    pub qps_vocab_terms: usize,
    pub sub_only_overflow_terms: usize,
    pub overflow_pct_of_qps_vocab: f64,
    pub independent_guard_ram_mb: f64,
    pub independent_guard_vocab_mb: f64,
    pub independent_guard_csr_mb: f64,
    pub shared_vocab_guard_incremental_ram_mb: f64,
    pub shared_vocab_overflow_mb: f64,
    pub shared_vocab_csr_mb: f64,
    pub shared_vocab_df_vec_mb: f64,
    pub guard_ram_saved_mb: f64,
    pub guard_ram_reduction_pct: f64,
}

impl SharedVocabGuardIndex {
    pub fn build(docs: &[(String, String)], qps_vocab: &SimulatedQpsVocabView) -> Self {
        let n_docs = docs.len();
        let qps_vocab_len = qps_vocab.len() as u32;
        let mut sub_only_vocab: HashMap<String, u32> = HashMap::new();
        let mut exact_terms_offsets = Vec::with_capacity(n_docs + 1);
        let mut exact_terms_data = Vec::with_capacity(n_docs * 16);
        let mut sub_terms_offsets = Vec::with_capacity(n_docs + 1);
        let mut sub_terms_data = Vec::with_capacity(n_docs / 4);
        let mut doc_has_explicit_bio = Vec::with_capacity(n_docs);
        let mut doc_non_bio_overlap_bits = Vec::with_capacity(n_docs);
        let mut term_df_by_qps_id = vec![0u32; qps_vocab.len()];

        let mut exact_buf: Vec<u32> = Vec::with_capacity(128);
        let mut sub_buf: Vec<u32> = Vec::with_capacity(32);

        for (title, body) in docs {
            exact_terms_offsets.push(exact_terms_data.len() as u32);
            sub_terms_offsets.push(sub_terms_data.len() as u32);

            let doc_tokens = tokenize_doc_fields(title, body);
            let (bio_mask, has_bio) = compute_doc_biomedical_mask(&doc_tokens);
            doc_has_explicit_bio.push(u8::from(has_bio));

            let mut non_bio_bits: u16 = 0;
            exact_buf.clear();
            sub_buf.clear();

            for (idx, tok) in doc_tokens.iter().enumerate() {
                let tid = qps_vocab
                    .get(tok)
                    .expect("exact token must exist in QpsIndex vocabulary");
                exact_buf.push(tid);

                let outside_bio = !bio_mask[idx];
                if has_bio && outside_bio {
                    if let Some(bit) = bio_capable_bit(tok) {
                        non_bio_bits |= bit;
                    }
                }

                if tok.contains('_') {
                    for part in tok.split('_') {
                        if part.is_empty() {
                            continue;
                        }
                        let stid = if let Some(existing) = qps_vocab.get(part) {
                            existing
                        } else if let Some(&ov) = sub_only_vocab.get(part) {
                            ov
                        } else {
                            let next_id = qps_vocab_len + (sub_only_vocab.len() as u32);
                            sub_only_vocab.insert(part.to_string(), next_id);
                            next_id
                        };
                        sub_buf.push(stid);
                        if has_bio && outside_bio {
                            if let Some(bit) = bio_capable_bit(part) {
                                non_bio_bits |= bit;
                            }
                        }
                    }
                }
            }

            exact_buf.sort_unstable();
            exact_buf.dedup();
            for &tid in &exact_buf {
                term_df_by_qps_id[tid as usize] += 1;
            }
            exact_terms_data.extend_from_slice(&exact_buf);

            sub_buf.sort_unstable();
            sub_buf.dedup();
            sub_terms_data.extend_from_slice(&sub_buf);

            doc_non_bio_overlap_bits.push(non_bio_bits);
        }

        exact_terms_offsets.push(exact_terms_data.len() as u32);
        sub_terms_offsets.push(sub_terms_data.len() as u32);

        Self {
            qps_vocab_len,
            sub_only_vocab,
            exact_terms_offsets,
            exact_terms_data,
            sub_terms_offsets,
            sub_terms_data,
            doc_has_explicit_bio,
            doc_non_bio_overlap_bits,
            term_df_by_qps_id,
        }
    }

    #[inline]
    pub fn lookup_term(&self, qps_vocab: &SimulatedQpsVocabView, term: &str) -> Option<u32> {
        qps_vocab
            .get(term)
            .or_else(|| self.sub_only_vocab.get(term).copied())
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
    pub fn doc_has_exact_or_sub(&self, doc_id: usize, tid: u32) -> bool {
        self.doc_exact_terms(doc_id).binary_search(&tid).is_ok()
            || self.doc_sub_terms(doc_id).binary_search(&tid).is_ok()
    }

    /// Compare exact RAM footprint against independent-vocab `FastDocGuardIndex`.
    pub fn compare_ram_with(&self, indep: &FastDocGuardIndex) -> VocabReuseEconomics {
        let indep_vocab_bytes: usize = indep
            .vocab
            .keys()
            .map(|k| k.capacity() + size_of::<String>() + 16)
            .sum();
        let indep_csr_bytes: usize = (indep.exact_terms_offsets.len()
            + indep.exact_terms_data.len()
            + indep.sub_terms_offsets.len()
            + indep.sub_terms_data.len())
            * size_of::<u32>()
            + indep.doc_has_explicit_bio.len()
            + indep.doc_non_bio_overlap_bits.len() * size_of::<u16>();
        let indep_total = indep_vocab_bytes + indep_csr_bytes;

        let overflow_bytes: usize = self
            .sub_only_vocab
            .keys()
            .map(|k| k.capacity() + size_of::<String>() + 16)
            .sum();
        let shared_csr_bytes: usize = (self.exact_terms_offsets.len()
            + self.exact_terms_data.len()
            + self.sub_terms_offsets.len()
            + self.sub_terms_data.len())
            * size_of::<u32>()
            + self.doc_has_explicit_bio.len()
            + self.doc_non_bio_overlap_bits.len() * size_of::<u16>();
        let df_vec_bytes = self.term_df_by_qps_id.len() * size_of::<u32>();
        let shared_guard_only = overflow_bytes + shared_csr_bytes;

        let mb = |b: usize| b as f64 / (1024.0 * 1024.0);
        let saved = indep_total.saturating_sub(shared_guard_only);
        VocabReuseEconomics {
            qps_vocab_terms: self.qps_vocab_len as usize,
            sub_only_overflow_terms: self.sub_only_vocab.len(),
            overflow_pct_of_qps_vocab: (self.sub_only_vocab.len() as f64
                / self.qps_vocab_len.max(1) as f64)
                * 100.0,
            independent_guard_ram_mb: mb(indep_total),
            independent_guard_vocab_mb: mb(indep_vocab_bytes),
            independent_guard_csr_mb: mb(indep_csr_bytes),
            shared_vocab_guard_incremental_ram_mb: mb(shared_guard_only),
            shared_vocab_overflow_mb: mb(overflow_bytes),
            shared_vocab_csr_mb: mb(shared_csr_bytes),
            shared_vocab_df_vec_mb: mb(df_vec_bytes),
            guard_ram_saved_mb: mb(saved),
            guard_ram_reduction_pct: (saved as f64 / indep_total.max(1) as f64) * 100.0,
        }
    }

    /// Verify 100% bit-for-bit guard predicate parity against `FastDocGuardIndex` for a query+doc pair.
    pub fn verify_doc_parity_with_independent(
        &self,
        qps_vocab: &SimulatedQpsVocabView,
        indep: &FastDocGuardIndex,
        doc_id: usize,
        title: &str,
        body: &str,
        profile: &QueryProtectionProfile,
        cov_map: &QueryRewriteCoverageMap,
    ) -> bool {
        // Check exact membership equivalence for every query-referenced term
        let mut terms_to_check: HashSet<&str> = HashSet::new();
        for t in &profile.non_bio_protected_tokens {
            terms_to_check.insert(t.as_str());
        }
        for t in &profile.bio_only_protected_tokens {
            terms_to_check.insert(t.as_str());
        }
        for t in &cov_map.orig_tokens {
            terms_to_check.insert(t.as_str());
        }
        for t in &cov_map.alt_new_tokens {
            terms_to_check.insert(t.as_str());
        }
        for sp in &profile.compound_spans {
            for t in &sp.tokens {
                terms_to_check.insert(t.as_str());
            }
        }

        if self.doc_has_explicit_bio[doc_id] != indep.doc_has_explicit_bio[doc_id]
            || self.doc_non_bio_overlap_bits[doc_id] != indep.doc_non_bio_overlap_bits[doc_id]
        {
            return false;
        }

        for tok in terms_to_check {
            let shared_exact = self
                .lookup_term(qps_vocab, tok)
                .map(|tid| self.doc_exact_terms(doc_id).binary_search(&tid).is_ok())
                .unwrap_or(false);
            let indep_exact = indep
                .vocab
                .get(tok)
                .map(|&tid| indep.doc_has_exact_term(doc_id, tid))
                .unwrap_or(false);
            if shared_exact != indep_exact {
                return false;
            }
            let shared_sub = self
                .lookup_term(qps_vocab, tok)
                .map(|tid| self.doc_has_exact_or_sub(doc_id, tid))
                .unwrap_or(false);
            let indep_sub = indep
                .vocab
                .get(tok)
                .map(|&tid| indep.doc_has_exact_or_sub_term(doc_id, tid))
                .unwrap_or(false);
            if shared_sub != indep_sub {
                return false;
            }
        }

        // Also check full independent FastQueryGuardPlan matches naive RevC on this doc
        let plan = qps_it3_revc::FastQueryGuardPlan::compile(
            indep,
            profile,
            cov_map,
            RevBGuardMode::StrictRevB,
        );
        let fast_p =
            plan.doc_passes_prot(indep, doc_id as u64, RevBGuardMode::StrictRevB, &mut |_| {
                (title, body)
            });
        let fast_c = plan.doc_passes_orig_cov(indep, doc_id as u64, OrigCovMode::RewriteCredit);
        let naive_p = qps_it3_revc::rev_c_safety::doc_covers_protected_rev_b(
            title,
            body,
            profile,
            RevBGuardMode::StrictRevB,
        );
        let naive_c = qps_it3_revc::rev_c_safety::doc_meets_orig_coverage_floor(
            &tokenize_doc_fields(title, body),
            cov_map,
            OrigCovMode::RewriteCredit,
        );
        fast_p == naive_p && fast_c == naive_c
    }
}
