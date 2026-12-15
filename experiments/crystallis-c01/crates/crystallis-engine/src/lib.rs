use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;

use serde::{Deserialize, Serialize};
use tokenizers::{Tokenizer, TruncationDirection, TruncationParams, TruncationStrategy};

use crystallis_core::CrystallisCoreError;
use phoenix_memory_embeddings::{
    write_embedding_pages_new, EmbeddingPageWriteAuthority, EmbeddingRowV1,
    VerifiedEmbeddingPagesV1, ROW_FLAG_NORMALIZED,
};
use phoenix_turboquant_owned::{
    exact_rerank_candidates_into, exact_search_into, write_quantized_artifact_new,
    ArtifactAuthority, ExactSearchScratch, SearchHit, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};

#[derive(Clone, Debug, Deserialize)]
pub struct CorpusSpan {
    pub numeric_id: u64,
    pub span_id: String,
    pub doc_id: String,
    #[serde(default)]
    pub heading_path: String,
    pub text: String,
}

#[derive(Clone, Debug, Deserialize)]
struct CorpusFile {
    pub spans: Vec<CorpusSpan>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct EvalQuery {
    pub id: String,
    #[serde(default)]
    pub regime: String,
    #[serde(default)]
    pub stratum: String,
    pub text: String,
    #[serde(default)]
    pub relevant_span_ids: Vec<String>,
    #[serde(default)]
    pub superseded_span_ids: Vec<String>,
    #[serde(default)]
    pub superseded_or_wrong_version_span_ids: Vec<String>,
    #[serde(default)]
    pub is_abstention_probe: bool,
}

impl EvalQuery {
    pub fn regime_label(&self) -> &str {
        if !self.regime.is_empty() {
            &self.regime
        } else if !self.stratum.is_empty() {
            &self.stratum
        } else {
            "unspecified"
        }
    }

    pub fn hard_negative_ids(&self) -> Vec<String> {
        let mut out = self.superseded_span_ids.clone();
        out.extend(self.superseded_or_wrong_version_span_ids.iter().cloned());
        out
    }
}

#[derive(Clone, Debug, Deserialize)]
struct QueryFile {
    pub queries: Vec<EvalQuery>,
}

pub fn load_corpus_spans(path: &Path) -> Result<Vec<CorpusSpan>, CrystallisCoreError> {
    let raw = fs::read(path)?;
    let parsed: CorpusFile = serde_json::from_slice(&raw)
        .map_err(|e| CrystallisCoreError::Contract(format!("parse {}: {e}", path.display())))?;
    Ok(parsed.spans)
}

pub fn load_eval_queries(path: &Path) -> Result<Vec<EvalQuery>, CrystallisCoreError> {
    let raw = fs::read(path)?;
    let parsed: QueryFile = serde_json::from_slice(&raw)
        .map_err(|e| CrystallisCoreError::Contract(format!("parse {}: {e}", path.display())))?;
    Ok(parsed.queries)
}

pub fn load_jina_tokenizer(model_root: &Path, max_length: usize) -> Result<Tokenizer, CrystallisCoreError> {
    let tok_path = model_root.join("tokenizer.json");
    let mut tok = Tokenizer::from_file(&tok_path)
        .map_err(|e| CrystallisCoreError::Tokenizer(format!("load tokenizer: {e}")))?;
    tok.with_padding(None);
    tok.with_truncation(Some(TruncationParams {
        max_length,
        strategy: TruncationStrategy::LongestFirst,
        stride: 0,
        direction: TruncationDirection::Right,
    }))
    .map_err(|e| CrystallisCoreError::Tokenizer(format!("truncation config: {e}")))?;
    Ok(tok)
}

pub fn tokenize_with_prefix(
    tok: &Tokenizer,
    prefix: &str,
    texts: &[String],
) -> Result<Vec<Vec<u32>>, CrystallisCoreError> {
    let owned: Vec<String> = texts.iter().map(|t| format!("{prefix}{t}")).collect();
    let refs: Vec<&str> = owned.iter().map(String::as_str).collect();
    let encs = tok
        .encode_batch_fast(refs, true)
        .map_err(|e| CrystallisCoreError::Tokenizer(format!("encode_batch_fast: {e}")))?;
    Ok(encs.into_iter().map(|e| e.get_ids().to_vec()).collect())
}

#[inline]
pub fn dot_slice(a: &[f32], b: &[f32]) -> f32 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

pub fn slice_and_l2_normalize_mrl(full_768: &[f32], dim: usize) -> Vec<f32> {
    let n_rows = full_768.len() / 768;
    let mut out = Vec::with_capacity(n_rows * dim);
    for row in full_768.chunks_exact(768) {
        let prefix = &row[..dim];
        let norm_sq: f64 = prefix.iter().map(|&v| f64::from(v) * f64::from(v)).sum();
        let inv = (1.0 / norm_sq.sqrt().max(1e-12)) as f32;
        for &v in prefix {
            out.push(v * inv);
        }
    }
    out
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct VectorParitySummary {
    pub rows: usize,
    pub dim: usize,
    pub mean_cosine: f64,
    pub p05_cosine: f64,
    pub min_cosine: f64,
    pub mean_l2_err: f64,
    pub max_l2_err: f64,
    pub max_abs_diff: f64,
}

pub fn compare_embeddings(ref_vecs: &[f32], cand_vecs: &[f32], dim: usize) -> VectorParitySummary {
    let rows = ref_vecs.len() / dim;
    let mut cosines = Vec::with_capacity(rows);
    let mut l2s = Vec::with_capacity(rows);
    let mut max_abs = 0.0f64;
    for (r, c) in ref_vecs.chunks_exact(dim).zip(cand_vecs.chunks_exact(dim)) {
        let mut dot = 0.0f64;
        let mut nr = 0.0f64;
        let mut nc = 0.0f64;
        let mut diff_sq = 0.0f64;
        for (&a, &b) in r.iter().zip(c) {
            let af = f64::from(a);
            let bf = f64::from(b);
            dot += af * bf;
            nr += af * af;
            nc += bf * bf;
            let d = af - bf;
            diff_sq += d * d;
            max_abs = max_abs.max(d.abs());
        }
        let cos = (dot / (nr.sqrt() * nc.sqrt()).max(1e-12)).clamp(-1.0, 1.0);
        cosines.push(cos);
        l2s.push(diff_sq.sqrt());
    }
    cosines.sort_by(|a, b| a.total_cmp(b));
    l2s.sort_by(|a, b| a.total_cmp(b));
    let mean_cos = cosines.iter().sum::<f64>() / rows.max(1) as f64;
    let mean_l2 = l2s.iter().sum::<f64>() / rows.max(1) as f64;
    let p05_idx = (rows / 20).min(rows.saturating_sub(1));
    VectorParitySummary {
        rows,
        dim,
        mean_cosine: mean_cos,
        p05_cosine: cosines.get(p05_idx).copied().unwrap_or(1.0),
        min_cosine: cosines.first().copied().unwrap_or(1.0),
        mean_l2_err: mean_l2,
        max_l2_err: l2s.last().copied().unwrap_or(0.0),
        max_abs_diff: max_abs,
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RetrievalEvalReport {
    pub arm_id: String,
    pub dim: usize,
    pub query_count: usize,
    pub doc_count: usize,
    pub recall_at_1: f64,
    pub recall_at_5: f64,
    pub recall_at_10: f64,
    pub ndcg_at_10: f64,
    pub mrr_at_10: f64,
    pub top1_agreement_vs_ref: f64,
    pub top10_jaccard_vs_ref: f64,
    pub max_score_distortion: f64,
    pub mean_abs_score_distortion: f64,
    pub hard_neg_margin_ref_mean: f64,
    pub hard_neg_margin_cand_mean: f64,
    pub hard_neg_flips: usize,
    pub hard_neg_pairs: usize,
    pub severe_failures_r10_zero: usize,
    pub ndcg10_delta_vs_ref: f64,
    pub ndcg10_ci95_low: f64,
    pub ndcg10_ci95_high: f64,
    pub per_stratum: HashMap<String, StratumSummary>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StratumSummary {
    pub count: usize,
    pub recall_at_1: f64,
    pub ndcg_at_10: f64,
    pub mrr_at_10: f64,
    pub severe_failures: usize,
}

pub fn evaluate_retrieval(
    arm_id: &str,
    queries: &[EvalQuery],
    query_vecs: &[f32],
    ref_query_vecs: &[f32],
    span_ids: &[String],
    doc_vecs: &[f32],
    ref_doc_vecs: &[f32],
    dim: usize,
) -> RetrievalEvalReport {
    let q_count = queries.len();
    let d_count = span_ids.len();
    let span_to_idx: HashMap<&str, usize> = span_ids
        .iter()
        .enumerate()
        .map(|(i, s)| (s.as_str(), i))
        .collect();

    let mut r1_sum = 0.0;
    let mut r5_sum = 0.0;
    let mut r10_sum = 0.0;
    let mut ndcg10_list = Vec::with_capacity(q_count);
    let mut ref_ndcg10_list = Vec::with_capacity(q_count);
    let mut mrr10_sum = 0.0;
    let mut top1_agree = 0usize;
    let mut top10_jacc_sum = 0.0;
    let mut max_score_dist = 0.0f64;
    let mut abs_score_dist_sum = 0.0f64;
    let mut score_pairs = 0usize;
    let mut hn_ref_sum = 0.0;
    let mut hn_cand_sum = 0.0;
    let mut hn_pairs = 0usize;
    let mut hn_flips = 0usize;
    let mut severe_failures = 0usize;

    let mut strat_acc: HashMap<String, Vec<(f64, f64, f64)>> = HashMap::new();

    for (qi, q) in queries.iter().enumerate() {
        let qv = &query_vecs[qi * dim..(qi + 1) * dim];
        let rq = &ref_query_vecs[qi * dim..(qi + 1) * dim];

        let mut cand_scores: Vec<(usize, f32)> = Vec::with_capacity(d_count);
        let mut ref_scores: Vec<(usize, f32)> = Vec::with_capacity(d_count);
        for di in 0..d_count {
            let dv = &doc_vecs[di * dim..(di + 1) * dim];
            let rdv = &ref_doc_vecs[di * dim..(di + 1) * dim];
            let sc = dot_slice(qv, dv);
            let rsc = dot_slice(rq, rdv);
            let dist = f64::from((sc - rsc).abs());
            max_score_dist = max_score_dist.max(dist);
            abs_score_dist_sum += dist;
            score_pairs += 1;
            cand_scores.push((di, sc));
            ref_scores.push((di, rsc));
        }

        // Check hard-negative & non-relevant margin behavior
        let rel_set: HashSet<usize> = q
            .relevant_span_ids
            .iter()
            .filter_map(|s| span_to_idx.get(s.as_str()).copied())
            .collect();
        let mut hn_indices: Vec<usize> = q
            .hard_negative_ids()
            .iter()
            .filter_map(|s| span_to_idx.get(s.as_str()).copied())
            .collect();

        cand_scores.sort_by(|a, b| b.1.total_cmp(&a.1));
        ref_scores.sort_by(|a, b| b.1.total_cmp(&a.1));

        // If query has no explicit superseded spans, use top non-relevant ref doc as hard negative!
        if hn_indices.is_empty() && !rel_set.is_empty() {
            if let Some(&(top_nonrel, _)) = ref_scores.iter().find(|&&(di, _)| !rel_set.contains(&di)) {
                hn_indices.push(top_nonrel);
            }
        }

        if let Some(&rel0) = rel_set.iter().next() {
            for &hn in &hn_indices {
                let ref_m = f64::from(dot_slice(rq, &ref_doc_vecs[rel0 * dim..(rel0 + 1) * dim]))
                    - f64::from(dot_slice(rq, &ref_doc_vecs[hn * dim..(hn + 1) * dim]));
                let cand_m = f64::from(dot_slice(qv, &doc_vecs[rel0 * dim..(rel0 + 1) * dim]))
                    - f64::from(dot_slice(qv, &doc_vecs[hn * dim..(hn + 1) * dim]));
                hn_ref_sum += ref_m;
                hn_cand_sum += cand_m;
                hn_pairs += 1;
                if (ref_m > 0.0 && cand_m <= 0.0) || (ref_m <= 0.0 && cand_m > 0.0) {
                    hn_flips += 1;
                }
            }
        }

        if cand_scores.first().map(|x| x.0) == ref_scores.first().map(|x| x.0) {
            top1_agree += 1;
        }
        let c10: HashSet<usize> = cand_scores.iter().take(10).map(|x| x.0).collect();
        let r10: HashSet<usize> = ref_scores.iter().take(10).map(|x| x.0).collect();
        let inter = c10.intersection(&r10).count();
        let uni = c10.union(&r10).count().max(1);
        top10_jacc_sum += inter as f64 / uni as f64;

        let metrics = |ranked: &[(usize, f32)]| -> (f64, f64, f64, f64, f64) {
            if rel_set.is_empty() {
                return (1.0, 1.0, 1.0, 1.0, 1.0);
            }
            let denom = rel_set.len() as f64;
            let h1 = ranked.iter().take(1).filter(|x| rel_set.contains(&x.0)).count() as f64;
            let h5 = ranked.iter().take(5).filter(|x| rel_set.contains(&x.0)).count() as f64;
            let h10 = ranked.iter().take(10).filter(|x| rel_set.contains(&x.0)).count() as f64;
            let mut mrr = 0.0;
            for (rank, &(idx, _)) in ranked.iter().take(10).enumerate() {
                if rel_set.contains(&idx) {
                    mrr = 1.0 / (rank + 1) as f64;
                    break;
                }
            }
            let dcg: f64 = ranked
                .iter()
                .take(10)
                .enumerate()
                .map(|(r, &(idx, _))| {
                    if rel_set.contains(&idx) {
                        1.0 / ((r + 2) as f64).log2()
                    } else {
                        0.0
                    }
                })
                .sum();
            let idcg: f64 = (0..rel_set.len().min(10))
                .map(|r| 1.0 / ((r + 2) as f64).log2())
                .sum();
            (
                h1.min(1.0),
                h5 / denom.min(5.0),
                h10 / denom.min(10.0),
                dcg / idcg.max(1e-12),
                mrr,
            )
        };

        let (r1, r5, r10_rec, ndcg10, mrr) = metrics(&cand_scores);
        let (_, _, _, ref_ndcg10, _) = metrics(&ref_scores);
        r1_sum += r1;
        r5_sum += r5;
        r10_sum += r10_rec;
        ndcg10_list.push(ndcg10);
        ref_ndcg10_list.push(ref_ndcg10);
        mrr10_sum += mrr;
        if !rel_set.is_empty() && r10_rec == 0.0 {
            severe_failures += 1;
        }
        strat_acc
            .entry(q.regime_label().to_owned())
            .or_default()
            .push((r1, ndcg10, mrr));
    }

    // Paired deterministic bootstrap 95% CI on ndcg10 difference (cand - ref)
    let diffs: Vec<f64> = ndcg10_list
        .iter()
        .zip(&ref_ndcg10_list)
        .map(|(c, r)| c - r)
        .collect();
    let mean_diff = diffs.iter().sum::<f64>() / q_count.max(1) as f64;
    let mut boot = Vec::with_capacity(1000);
    let mut rng = crystallis_quant::SplitMix64::new(0xB007_57AA_CAFE_1234);
    for _ in 0..1000 {
        let mut acc = 0.0;
        for _ in 0..q_count.max(1) {
            let idx = (rng.next_u64() as usize) % q_count.max(1);
            acc += diffs[idx];
        }
        boot.push(acc / q_count.max(1) as f64);
    }
    boot.sort_by(|a, b| a.total_cmp(b));

    let per_stratum = strat_acc
        .into_iter()
        .map(|(k, v)| {
            let n = v.len() as f64;
            let sf = v.iter().filter(|x| x.1 == 0.0).count();
            (
                k,
                StratumSummary {
                    count: v.len(),
                    recall_at_1: v.iter().map(|x| x.0).sum::<f64>() / n,
                    ndcg_at_10: v.iter().map(|x| x.1).sum::<f64>() / n,
                    mrr_at_10: v.iter().map(|x| x.2).sum::<f64>() / n,
                    severe_failures: sf,
                },
            )
        })
        .collect();

    RetrievalEvalReport {
        arm_id: arm_id.to_owned(),
        dim,
        query_count: q_count,
        doc_count: d_count,
        recall_at_1: r1_sum / q_count.max(1) as f64,
        recall_at_5: r5_sum / q_count.max(1) as f64,
        recall_at_10: r10_sum / q_count.max(1) as f64,
        ndcg_at_10: ndcg10_list.iter().sum::<f64>() / q_count.max(1) as f64,
        mrr_at_10: mrr10_sum / q_count.max(1) as f64,
        top1_agreement_vs_ref: top1_agree as f64 / q_count.max(1) as f64,
        top10_jaccard_vs_ref: top10_jacc_sum / q_count.max(1) as f64,
        max_score_distortion: max_score_dist,
        mean_abs_score_distortion: abs_score_dist_sum / score_pairs.max(1) as f64,
        hard_neg_margin_ref_mean: hn_ref_sum / hn_pairs.max(1) as f64,
        hard_neg_margin_cand_mean: hn_cand_sum / hn_pairs.max(1) as f64,
        hard_neg_flips: hn_flips,
        hard_neg_pairs: hn_pairs,
        severe_failures_r10_zero: severe_failures,
        ndcg10_delta_vs_ref: mean_diff,
        ndcg10_ci95_low: boot[25],
        ndcg10_ci95_high: boot[975],
        per_stratum,
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct OrraeaSeamArmResult {
    pub arm_name: String,
    pub query_encoder: String,
    pub doc_store: String,
    pub dim: usize,
    pub recall_at_1: f64,
    pub recall_at_5: f64,
    pub ndcg_at_10: f64,
    pub mrr_at_10: f64,
    pub top1_agreement_vs_orig_exact: f64,
    pub max_score_error: f64,
    pub mean_abs_score_error: f64,
}

/// Evaluates the Expedition F compatibility matrix against `.phxe1` & First Breath `.phxq1` stores.
pub fn eval_orraea_seam_arm(
    arm_name: &str,
    query_encoder: &str,
    doc_store: &str,
    queries: &[EvalQuery],
    query_vecs: &[f32],
    ref_query_vecs: &[f32],
    span_ids: &[String],
    phxe1_path: &Path,
    ref_phxe1_path: &Path,
    phxq1_path: Option<&Path>,
    dim: usize,
) -> Result<OrraeaSeamArmResult, String> {
    let pages = VerifiedEmbeddingPagesV1::open_expected(
        phxe1_path,
        phoenix_memory_embeddings::EmbeddingPageExpectation::default(),
    )
    .map_err(|e| format!("open phxe1: {e}"))?;
    let vectors = pages.vectors().map_err(|e| format!("vectors: {e}"))?;
    let rows = pages.rows().map_err(|e| format!("rows: {e}"))?;
    let sids: Vec<u64> = rows.iter().map(|r| r.subject_id).collect();

    let ref_pages = VerifiedEmbeddingPagesV1::open_expected(
        ref_phxe1_path,
        phoenix_memory_embeddings::EmbeddingPageExpectation::default(),
    )
    .map_err(|e| format!("open ref phxe1: {e}"))?;
    let ref_vecs = ref_pages.vectors().map_err(|e| format!("ref vectors: {e}"))?;
    let ref_sids: Vec<u64> = ref_pages.rows().map_err(|e| format!("ref rows: {e}"))?.iter().map(|r| r.subject_id).collect();

    let tq_idx = match phxq1_path {
        Some(p) => Some(
            VerifiedQuantizedIndex::open_expected(p, None)
                .map_err(|e| format!("open phxq1: {e}"))?,
        ),
        None => None,
    };

    let span_to_row: HashMap<&str, usize> = span_ids
        .iter()
        .enumerate()
        .map(|(i, s)| (s.as_str(), i))
        .collect();

    let mut ex_scratch = ExactSearchScratch::new(10);
    let mut ref_scratch = ExactSearchScratch::new(10);
    let mut tq_scratch = SearchScratch::new(dim, 32.min(sids.len()));
    let mut cand_hits: Vec<SearchHit> = Vec::with_capacity(32);
    let mut final_hits: Vec<SearchHit> = Vec::with_capacity(10);
    let mut ref_hits: Vec<SearchHit> = Vec::with_capacity(10);

    let mut r1 = 0.0;
    let mut r5 = 0.0;
    let mut ndcg10 = 0.0;
    let mut mrr = 0.0;
    let mut top1_ag = 0usize;
    let mut max_se = 0.0f64;
    let mut sum_se = 0.0f64;
    let mut n_se = 0usize;

    for (qi, q) in queries.iter().enumerate() {
        let qv = &query_vecs[qi * dim..(qi + 1) * dim];
        let rq = &ref_query_vecs[qi * dim..(qi + 1) * dim];
        exact_search_into(ref_vecs, &ref_sids, dim, rq, 10, &mut ref_scratch, &mut ref_hits)
            .map_err(|e| format!("ref search: {e}"))?;

        if let Some(ref tq) = tq_idx {
            tq.search_into(qv, 32.min(sids.len()), SearchKernel::Auto, &mut tq_scratch, &mut cand_hits)
                .map_err(|e| format!("tq search: {e}"))?;
            // Compare compressed estimator score against exact ref score for top-32 candidates
            for h in &cand_hits {
                let ref_row = h.row;
                let rdv = &ref_vecs[ref_row * dim..(ref_row + 1) * dim];
                let exact_sc = f64::from(dot_slice(rq, rdv));
                let err = (f64::from(h.score) - exact_sc).abs();
                max_se = max_se.max(err);
                sum_se += err;
                n_se += 1;
            }
            exact_rerank_candidates_into(vectors, &sids, dim, qv, &cand_hits, 10, &mut ex_scratch, &mut final_hits)
                .map_err(|e| format!("rerank: {e}"))?;
        } else {
            exact_search_into(vectors, &sids, dim, qv, 10, &mut ex_scratch, &mut final_hits)
                .map_err(|e| format!("exact search: {e}"))?;
            for h in &final_hits {
                let rdv = &ref_vecs[h.row * dim..(h.row + 1) * dim];
                let exact_sc = f64::from(dot_slice(rq, rdv));
                let err = (f64::from(h.score) - exact_sc).abs();
                max_se = max_se.max(err);
                sum_se += err;
                n_se += 1;
            }
        }

        if final_hits.first().map(|h| h.row) == ref_hits.first().map(|h| h.row) {
            top1_ag += 1;
        }
        let rel_set: HashSet<usize> = q
            .relevant_span_ids
            .iter()
            .filter_map(|s| span_to_row.get(s.as_str()).copied())
            .collect();
        if !rel_set.is_empty() {
            let denom = rel_set.len() as f64;
            if final_hits.first().map(|h| rel_set.contains(&h.row)).unwrap_or(false) {
                r1 += 1.0;
            }
            let h5 = final_hits.iter().take(5).filter(|h| rel_set.contains(&h.row)).count() as f64;
            r5 += h5 / denom.min(5.0);
            let mut q_mrr = 0.0;
            for (rk, h) in final_hits.iter().enumerate() {
                if rel_set.contains(&h.row) {
                    q_mrr = 1.0 / (rk + 1) as f64;
                    break;
                }
            }
            mrr += q_mrr;
            let dcg: f64 = final_hits
                .iter()
                .enumerate()
                .map(|(r, h)| if rel_set.contains(&h.row) { 1.0 / ((r + 2) as f64).log2() } else { 0.0 })
                .sum();
            let idcg: f64 = (0..rel_set.len().min(10)).map(|r| 1.0 / ((r + 2) as f64).log2()).sum();
            ndcg10 += dcg / idcg.max(1e-12);
        }
    }

    let qn = queries.len().max(1) as f64;
    Ok(OrraeaSeamArmResult {
        arm_name: arm_name.to_owned(),
        query_encoder: query_encoder.to_owned(),
        doc_store: doc_store.to_owned(),
        dim,
        recall_at_1: r1 / qn,
        recall_at_5: r5 / qn,
        ndcg_at_10: ndcg10 / qn,
        mrr_at_10: mrr / qn,
        top1_agreement_vs_orig_exact: top1_ag as f64 / qn,
        max_score_error: max_se,
        mean_abs_score_error: sum_se / n_se.max(1) as f64,
    })
}

pub fn write_isolated_phxe1_and_tq(
    dir: &Path,
    tag: &str,
    vectors: &[f32],
    dim: usize,
) -> Result<(std::path::PathBuf, std::path::PathBuf, std::path::PathBuf), String> {
    fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    let row_count = vectors.len() / dim;
    let rows: Vec<EmbeddingRowV1> = (0..row_count)
        .map(|i| EmbeddingRowV1 {
            subject_id: (i + 1) as u64,
            source_id: 1,
            content_hash: *blake3::hash(&i.to_le_bytes()).as_bytes(),
            vector_start: (i * dim) as u64,
            source_start: 0,
            source_end: 100,
            ordinal: i as u32,
            dimension: dim as u32,
            source_kind: 1,
            content_kind: 1,
            flags: ROW_FLAG_NORMALIZED,
            reserved: [0; 2],
        })
        .collect();
    let sids: Vec<u64> = rows.iter().map(|r| r.subject_id).collect();
    let auth = EmbeddingPageWriteAuthority {
        generation_hash: *blake3::hash(format!("crys:{tag}:{dim}").as_bytes()).as_bytes(),
        source_set_hash: *blake3::hash(b"authorized_corpus_507").as_bytes(),
        model_identity_hash: *blake3::hash(tag.as_bytes()).as_bytes(),
        model_asset_hash: *blake3::hash(tag.as_bytes()).as_bytes(),
        config_hash: *blake3::hash(format!("dim:{dim}").as_bytes()).as_bytes(),
        dimension: dim as u32,
    };
    let p_exact = dir.join(format!("{tag}_{dim}.phxe1"));
    let p_tq4 = dir.join(format!("{tag}_{dim}_b4.phxq1"));
    let p_tq2 = dir.join(format!("{tag}_{dim}_b2.phxq1"));
    for p in [&p_exact, &p_tq4, &p_tq2] {
        let _ = fs::remove_file(p);
    }
    let pages = write_embedding_pages_new(&p_exact, auth, &rows, vectors).map_err(|e| e.to_string())?;
    let tq_auth = ArtifactAuthority::from_embedding_header(pages.header());
    drop(pages);
    let _q4 = write_quantized_artifact_new(&p_tq4, tq_auth, &sids, vectors, dim, 4).map_err(|e| e.to_string())?;
    let _q2 = write_quantized_artifact_new(&p_tq2, tq_auth, &sids, vectors, dim, 2).map_err(|e| e.to_string())?;
    Ok((p_exact, p_tq4, p_tq2))
}
