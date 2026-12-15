//! Multi-field BM25F + exact-identifier + structural-opposition + alias retrieval core.
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Posting {
    pub doc_id: u32,
    pub term_freq_body: u16,
    pub term_freq_heading: u16,
    pub exact_id_hit: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct MultiChannelQpsIndex {
    pub num_docs: usize,
    pub avg_doc_len: f32,
    pub doc_lens: Vec<u32>,
    pub inverted: HashMap<String, Vec<Posting>>,
    pub opposition_docs: Vec<u32>,
    pub alias_index: HashMap<String, Vec<u32>>,
}

pub fn tokenize_terms(text: &str) -> Vec<String> {
    text.split(|c: char| !c.is_alphanumeric() && c != '_')
        .filter(|w| !w.is_empty())
        .map(|w| w.to_ascii_lowercase())
        .collect()
}

impl MultiChannelQpsIndex {
    pub fn build(sections: &[(u32, String, String, Vec<String>, bool)]) -> Self {
        let mut inverted: HashMap<String, Vec<Posting>> = HashMap::new();
        let mut opposition_docs: Vec<u32> = Vec::new();
        let mut alias_index: HashMap<String, Vec<u32>> = HashMap::new();
        let mut doc_lens: Vec<u32> = Vec::with_capacity(sections.len());
        let mut total_len: usize = 0;

        for (doc_id, heading_str, body_str, exact_ids, is_opp) in sections {
            if *is_opp {
                opposition_docs.push(*doc_id);
            }
            let h_terms = tokenize_terms(heading_str);
            let b_terms = tokenize_terms(body_str);
            let exact_set: HashSet<String> = exact_ids.iter().map(|s| s.to_ascii_lowercase()).collect();
            for eid in &exact_set {
                alias_index.entry(eid.clone()).or_default().push(*doc_id);
            }

            let dlen = b_terms.len() as u32;
            doc_lens.push(dlen);
            total_len += b_terms.len();

            let mut counts: HashMap<String, (u16, u16, bool)> = HashMap::new();
            for t in h_terms {
                let e = counts.entry(t).or_insert((0, 0, false));
                e.1 = e.1.saturating_add(1);
            }
            for t in b_terms {
                let is_ex = exact_set.contains(&t);
                let e = counts.entry(t).or_insert((0, 0, false));
                e.0 = e.0.saturating_add(1);
                if is_ex {
                    e.2 = true;
                }
            }
            for eid in exact_set {
                let e = counts.entry(eid).or_insert((0, 0, true));
                e.2 = true;
            }
            for (term, (tf_b, tf_h, ex)) in counts {
                inverted.entry(term).or_default().push(Posting {
                    doc_id: *doc_id,
                    term_freq_body: tf_b,
                    term_freq_heading: tf_h,
                    exact_id_hit: ex,
                });
            }
        }

        let avg = if sections.is_empty() {
            1.0
        } else {
            (total_len as f32 / sections.len() as f32).max(1.0)
        };
        Self {
            num_docs: sections.len(),
            avg_doc_len: avg,
            doc_lens,
            inverted,
            opposition_docs,
            alias_index,
        }
    }

    pub fn search_positive(&self, query: &str, top_k: usize) -> (Vec<(u32, f32)>, usize) {
        let q_terms = tokenize_terms(query);
        let mut scores: HashMap<u32, f32> = HashMap::new();
        let k1 = 1.2_f32;
        let b = 0.75_f32;
        let n_docs = self.num_docs.max(1) as f32;

        for t in q_terms {
            if let Some(postings) = self.inverted.get(&t) {
                let df = postings.len() as f32;
                let idf = ((n_docs - df + 0.5) / (df + 0.5) + 1.0).ln();
                for p in postings {
                    let dl = *self.doc_lens.get(p.doc_id as usize).unwrap_or(&1) as f32;
                    let norm = k1 * (1.0 - b + b * (dl / self.avg_doc_len));
                    let tf_eff = p.term_freq_body as f32 + 1.8 * (p.term_freq_heading as f32) + if p.exact_id_hit { 2.5 } else { 0.0 };
                    let bm = idf * ((tf_eff * (k1 + 1.0)) / (tf_eff + norm));
                    *scores.entry(p.doc_id).or_insert(0.0) += bm;
                }
            }
        }
        let touched = scores.len();
        let mut ranked: Vec<(u32, f32)> = scores.into_iter().collect();
        ranked.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal).then_with(|| a.0.cmp(&b.0)));
        ranked.truncate(top_k);
        (ranked, touched)
    }
}
