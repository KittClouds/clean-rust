//! Independent Standard BM25F and Single-Field BM25 reference engine + tokenizer mirror.
//!
//! Computes BM25F and Single-Field Okapi BM25 completely independently from `QpsIndex::lexical_score`,
//! with zero `coverage_floor`, zero `coverage_exponent`, zero `maximum_candidate_pool`, and zero
//! coherence multiplier, while matching frozen `phoenix-lexical-qps/src/tokenize.rs` rules verbatim.

use std::cmp::Ordering;
use std::collections::BTreeMap;

use hashbrown::HashMap;
use neon_lexical_substrate::FieldConfig;

#[derive(Clone, Debug, Eq, Hash, PartialEq)]
pub struct TokenOcc {
    pub token: String,
    pub position: u32,
    pub segment: u32,
}

/// Exact deterministic mirror of `phoenix-lexical-qps/src/tokenize.rs`.
pub fn tokenize_qps_exact(text: &str) -> Vec<TokenOcc> {
    let mut output = Vec::with_capacity(text.len() / 6);
    let mut token = String::with_capacity(24);
    let mut position = 0_u32;
    let mut segment = 0_u32;
    for ch in text.chars() {
        if ch.is_alphanumeric() || ch == '_' {
            token.extend(ch.to_lowercase());
            continue;
        }
        if !token.is_empty() {
            output.push(TokenOcc {
                token: std::mem::take(&mut token),
                position,
                segment,
            });
            position = position.saturating_add(1);
        }
        if matches!(ch, '.' | '!' | '?' | '\n' | '\r') {
            segment = segment.saturating_add(1);
        }
    }
    if !token.is_empty() {
        output.push(TokenOcc {
            token,
            position,
            segment,
        });
    }
    output
}

#[derive(Clone, Debug)]
pub struct Bm25RefHit {
    pub document: u32,
    pub external_id: u64,
    pub score: f32,
}

pub struct Bm25RefIndex {
    external_ids: Vec<u64>,
    #[allow(dead_code)]
    field_configs: Vec<FieldConfig>,
    k1: f32,
    postings: HashMap<String, Vec<(u32, f32)>>,
}

impl Bm25RefIndex {
    pub fn build(docs: &[(u64, Vec<&str>)], field_configs: &[FieldConfig], k1: f32) -> Self {
        let n_docs = docs.len();
        let n_fields = field_configs.len();
        let mut total_field_len = vec![0_u64; n_fields];
        let mut doc_field_tfs: Vec<Vec<HashMap<String, u32>>> = Vec::with_capacity(n_docs);
        let mut doc_field_lens: Vec<Vec<u32>> = Vec::with_capacity(n_docs);
        let mut df_map: HashMap<String, u32> = HashMap::new();
        let mut external_ids = Vec::with_capacity(n_docs);

        for (ext_id, fields) in docs {
            external_ids.push(*ext_id);
            let mut per_field_tf = Vec::with_capacity(n_fields);
            let mut per_field_len = Vec::with_capacity(n_fields);
            let mut doc_terms_seen: HashMap<String, ()> = HashMap::new();
            for (fi, ftext) in fields.iter().enumerate() {
                let toks = tokenize_qps_exact(ftext);
                let flen = toks.len() as u32;
                total_field_len[fi] += flen as u64;
                per_field_len.push(flen);
                let mut tf_map: HashMap<String, u32> = HashMap::new();
                for occ in toks {
                    *tf_map.entry(occ.token.clone()).or_insert(0) += 1;
                    doc_terms_seen.insert(occ.token, ());
                }
                per_field_tf.push(tf_map);
            }
            for term in doc_terms_seen.into_keys() {
                *df_map.entry(term).or_insert(0) += 1;
            }
            doc_field_tfs.push(per_field_tf);
            doc_field_lens.push(per_field_len);
        }

        let denom = n_docs.max(1) as f32;
        let avg_lens: Vec<f32> = total_field_len
            .iter()
            .map(|&l| (l as f32 / denom).max(1.0))
            .collect();

        let mut postings: HashMap<String, Vec<(u32, f32)>> = HashMap::new();
        for (doc_idx, (per_field_tf, per_field_len)) in
            doc_field_tfs.iter().zip(doc_field_lens.iter()).enumerate()
        {
            let mut doc_terms: BTreeMap<&str, f32> = BTreeMap::new();
            for (fi, tf_map) in per_field_tf.iter().enumerate() {
                let fc = field_configs[fi];
                let norm = (1.0 - fc.length_normalization
                    + fc.length_normalization * (per_field_len[fi] as f32) / avg_lens[fi])
                    .max(0.01);
                for (term, &tf) in tf_map {
                    let contrib = fc.weight * (tf as f32) / norm;
                    *doc_terms.entry(term.as_str()).or_insert(0.0) += contrib;
                }
            }
            for (term, weighted_tf) in doc_terms {
                let df = df_map[term] as f32;
                let n_f = n_docs as f32;
                let idf = (1.0 + (n_f - df + 0.5) / (df + 0.5)).ln();
                let impact = idf * (k1 + 1.0) * weighted_tf / (k1 + weighted_tf);
                postings
                    .entry(term.to_string())
                    .or_default()
                    .push((doc_idx as u32, impact));
            }
        }

        Self {
            external_ids,
            field_configs: field_configs.to_vec(),
            k1,
            postings,
        }
    }

    /// Evaluates full-corpus uncapped BM25F / BM25 matching QPS raw-token multiplicity
    /// and deterministic `(score DESC, DocumentId ASC)` tie-breaking.
    pub fn search(&self, query: &str, top_k: usize) -> Vec<Bm25RefHit> {
        let qtoks = tokenize_qps_exact(query);
        if qtoks.is_empty() || qtoks.len() > 32 {
            return Vec::new();
        }
        let mut scores = vec![0.0_f32; self.external_ids.len()];
        let mut touched = Vec::new();
        for occ in &qtoks {
            if let Some(plist) = self.postings.get(&occ.token) {
                for &(doc, impact) in plist {
                    let idx = doc as usize;
                    if scores[idx] == 0.0 {
                        touched.push(doc);
                    }
                    scores[idx] += impact;
                }
            }
        }
        let mut hits: Vec<Bm25RefHit> = touched
            .into_iter()
            .filter_map(|doc| {
                let s = scores[doc as usize];
                if s > 0.0 {
                    Some(Bm25RefHit {
                        document: doc,
                        external_id: self.external_ids[doc as usize],
                        score: s,
                    })
                } else {
                    None
                }
            })
            .collect();

        hits.sort_unstable_by(|a, b| {
            b.score
                .partial_cmp(&a.score)
                .unwrap_or(Ordering::Equal)
                .then_with(|| a.document.cmp(&b.document))
        });
        hits.truncate(top_k);
        hits
    }

    pub fn config_k1(&self) -> f32 {
        self.k1
    }
}
