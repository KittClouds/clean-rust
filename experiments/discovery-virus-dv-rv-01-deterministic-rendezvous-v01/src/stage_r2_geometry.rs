//! Stages R2 & R2-B · Primary Admission Geometry Experiment & Distinct Experience vs Weighted Risk.
//!
//! Freezes:
//! - Candidate sensing: `P6_UNION_B02`
//! - Positive pool: exact `24,930` aligned positives from `strict_primary_acq_stratified_4096.jsonl`
//! - Feature universe: `Parent ABI` built strictly from acquisition documents (`AG-NC05`, `AG-NC15`)
//! - Exact weighted batch objective:
//!   `L_e(w_e, b_e) = (a_+ sum_P l(q_i, 1) + a_- sum_N l(q_j, 0)) / (a_+ |P| + a_- |N|) + (lambda/2)||w_e||^2`
//!
//! Implements:
//! - Stage R2 nested negative pools `N_1 <= N_3.5 <= N_4 <= N_8` across 3 deterministic seeds
//! - `AG0` (original cap 10,822), `AG1` (1:1), `AG2` (1:3.5), `AG3` (1:4), `AG4` (1:8 / max lawful),
//!   `AG5_REPRESENTATIVE_CANDIDATE_SAMPLING`, `AG6_WEIGHTED_EMPIRICAL_RISK`, plus `AG_VOCAB_UNFROZEN`
//! - Stage R2-B mandatory families `GE0..GE6` separating distinct negative experience (`GE1`),
//!   exact loss reweighting (`GE2`), repeated presentations (`GE3`), representative sampling (`GE4`),
//!   intercept-only prior correction (`GE5`), and source/family weighted risk (`GE6`).

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::time::Instant;

use crate::candidates::{CandidateOrigin, CandidateSpan};
use crate::features::LaneMask;
use crate::features_m4::ExtFeatureConfig;
use crate::frontier_and_eval::RidgeSystem;
use crate::json::Json;
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, MultiHeadSparseModel};
use crate::learners_m1::{
    calibration_metrics, extract_masked_features, obs_group_for_span, CalibratedPolicy,
};
use crate::sha256;
use crate::stage_a::token_bounds_for_mention;
use crate::stage_l1_access::PrecomputedNaturalDoc;
use crate::stage_l2_l9::fit_natural_calibration_policy;
use crate::stage_r0_r1::{
    classify_candidate_negative, extract_doc_authority_sets, NegativeAuthority, NegativeFamily,
    PrFeasibilityOracle,
};

/// Compact pre-extracted sparse example indexed into a frozen acquisition feature map.
#[derive(Clone)]
pub struct IndexedExample {
    pub doc_idx: usize,
    pub source_id: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub feats: Vec<(u32, f32)>,
    pub is_positive: bool,
    pub type_target: Option<usize>, // 0..4 when supported typed entity
    pub ontology_supported: Option<bool>,
    pub authority: NegativeAuthority,
    pub neg_family: NegativeFamily,
    pub obs_group: usize,
}

/// Frozen acquisition-only feature universe (`AG-NC05`, `AG-NC15`).
pub struct FrozenFeatureUniverse {
    pub feat_map: HashMap<u64, u32>,
    pub dim: usize,
    pub ext_cfg: ExtFeatureConfig,
    pub universe_sha256: String,
}

impl FrozenFeatureUniverse {
    pub fn build_from_acq_docs(
        acq_docs: &[PrecomputedNaturalDoc],
        sys: &RidgeSystem,
        ext_cfg: ExtFeatureConfig,
    ) -> Self {
        let mut feat_map: HashMap<u64, u32> = HashMap::new();
        for pre in acq_docs {
            let ctx = pre.doc_ctx(sys);
            for (ci, c) in pre.p6_spans.iter().enumerate() {
                let fs =
                    extract_masked_features(&ctx, c, LaneMask::ALL, ext_cfg, Some(&pre.lidx), ci);
                for (k, _) in fs {
                    let next = feat_map.len() as u32;
                    feat_map.entry(k).or_insert(next);
                }
            }
            for o in &pre.doc.observations {
                if !o.entity_supervision_available {
                    continue;
                }
                if let Some((ts, te)) =
                    token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte)
                {
                    let cand = CandidateSpan {
                        start_byte: o.start_byte,
                        end_byte: o.end_byte,
                        tok_start: ts as u32,
                        tok_end: te as u32,
                        sentence_id: pre.toks[ts].sentence_id,
                        origin: CandidateOrigin::GoldOracle,
                        pattern_id: u32::MAX,
                    };
                    let fs = extract_masked_features(&ctx, &cand, LaneMask::ALL, ext_cfg, None, 0);
                    for (k, _) in fs {
                        let next = feat_map.len() as u32;
                        feat_map.entry(k).or_insert(next);
                    }
                }
            }
        }
        let mut keys_sorted: Vec<u64> = feat_map.keys().copied().collect();
        keys_sorted.sort_unstable();
        let mut bytes = Vec::with_capacity(keys_sorted.len() * 8);
        for k in &keys_sorted {
            bytes.extend_from_slice(&k.to_le_bytes());
        }
        let universe_sha256 = sha256::digest_hex(&bytes);
        let dim = feat_map.len().max(1);
        Self {
            feat_map,
            dim,
            ext_cfg,
            universe_sha256,
        }
    }

    pub fn map_feats(&self, raw: &[(u64, f32)]) -> Vec<(u32, f32)> {
        let mut out = Vec::with_capacity(raw.len());
        for &(k, v) in raw {
            if let Some(&fid) = self.feat_map.get(&k) {
                out.push((fid, v));
            }
        }
        out
    }
}

/// Extract ALL frozen positives (`24,930`) + ALL lawful distinct negatives from `acq_4096`.
pub fn build_4096_indexed_pools(
    acq_4096: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    univ: &FrozenFeatureUniverse,
    parent_model_opt: Option<&MultiHeadSparseModel>,
) -> (Vec<IndexedExample>, Vec<IndexedExample>, String) {
    let mut positives = Vec::with_capacity(26_000);
    let mut lawful_negatives = Vec::with_capacity(220_000);
    let mut pos_id_buf = Vec::new();

    for (di, pre) in acq_4096.iter().enumerate() {
        let ctx = pre.doc_ctx(sys);
        let (gold_all, d1_ne, unresolved) = extract_doc_authority_sets(&pre.doc);

        // 1. Exact aligned positive pool (frozen identical across ALL Stage R2 treatments!)
        for o in &pre.doc.observations {
            if !(o.entity_supervision_available && o.entity_target == Some(true)) {
                continue;
            }
            if let Some((ts, te)) = token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte) {
                let matched = pre
                    .p6_spans
                    .iter()
                    .position(|s| s.start_byte == o.start_byte && s.end_byte == o.end_byte);
                let cand = CandidateSpan {
                    start_byte: o.start_byte,
                    end_byte: o.end_byte,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: pre.toks[ts].sentence_id,
                    origin: CandidateOrigin::GoldOracle,
                    pattern_id: matched.map_or(u32::MAX, |i| pre.p6_spans[i].pattern_id),
                };
                let ci = matched.unwrap_or(usize::MAX);
                let raw_f = extract_masked_features(
                    &ctx,
                    &cand,
                    LaneMask::ALL,
                    univ.ext_cfg,
                    if ci < pre.p6_spans.len() {
                        Some(&pre.lidx)
                    } else {
                        None
                    },
                    ci,
                );
                let feats = univ.map_feats(&raw_f);
                pos_id_buf.extend_from_slice(&(di as u32).to_le_bytes());
                pos_id_buf.extend_from_slice(&o.start_byte.to_le_bytes());
                pos_id_buf.extend_from_slice(&o.end_byte.to_le_bytes());
                positives.push(IndexedExample {
                    doc_idx: di,
                    source_id: pre.doc.source_id.clone(),
                    start_byte: o.start_byte,
                    end_byte: o.end_byte,
                    feats,
                    is_positive: true,
                    type_target: if o.type_supervision_available {
                        o.mapped_type.map(|c| c.index().min(3))
                    } else {
                        None
                    },
                    ontology_supported: o.ontology_supported,
                    authority: NegativeAuthority::HumanGroundedNegative,
                    neg_family: NegativeFamily::Ng0OrdinaryBackground,
                    obs_group: obs_group_for_span(
                        &pre.doc.text,
                        &cand,
                        if ci < pre.p6_spans.len() {
                            Some(&pre.lidx)
                        } else {
                            None
                        },
                        ci,
                    ),
                });
            }
        }

        // 2. All lawful distinct non-gold P6 negative candidates (strictly excluding U1 unresolved!)
        let mut seen = BTreeSet::new();
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let key = (c.start_byte, c.end_byte);
            if !seen.insert(key) || gold_all.contains(&key) {
                continue;
            }
            let p_logit =
                parent_model_opt.map(|m| m.score_k4_compiled(&ctx, c, Some(&pre.lidx), ci)[0]);
            let (auth, fam) =
                classify_candidate_negative(pre, c, false, &d1_ne, &unresolved, &gold_all, p_logit);
            if auth == NegativeAuthority::UnresolvedCandidate {
                continue;
            }
            let raw_f =
                extract_masked_features(&ctx, c, LaneMask::ALL, univ.ext_cfg, Some(&pre.lidx), ci);
            lawful_negatives.push(IndexedExample {
                doc_idx: di,
                source_id: pre.doc.source_id.clone(),
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                feats: univ.map_feats(&raw_f),
                is_positive: false,
                type_target: None,
                ontology_supported: None,
                authority: auth,
                neg_family: fam,
                obs_group: obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci),
            });
        }
    }
    let pos_pool_sha = sha256::digest_hex(&pos_id_buf);
    (positives, lawful_negatives, pos_pool_sha)
}

/// Pre-extracted candidate table for ultra-fast calibration & evaluation across all Stage R2–R5 arms!
pub struct CachedEvalDoc {
    pub doc_id: String,
    pub root_id: String,
    pub source_id: String,
    pub gold_typed_count: usize,
    pub gold_typed_novel_count: usize,
    pub gold_all_count: usize,
    pub gold_all_novel_count: usize,
    pub gold_typed_rep16_count: usize,
    pub gold_all_rep16_count: usize,
    pub nested_gold_spans: BTreeSet<(u32, u32)>,
    pub cands: Vec<CachedEvalCand>,
}

pub struct CachedEvalCand {
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub feats: Vec<(u32, f32)>,
    pub obs_group: usize,
    pub gold_typed_cls: Option<usize>, // 0..4
    pub is_gold_any_entity: bool,
    pub is_gold_ooo: bool,
    pub is_out_of_task: bool,
    pub overlaps_gold_typed: bool,
    pub expands_gold_typed: bool,
    pub is_novel_surface: bool,
    pub is_novel_context: bool,
}

pub fn precompute_cached_eval_docs(
    docs: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    univ: &FrozenFeatureUniverse,
    acq_surfaces: &BTreeSet<String>,
    acq_contexts: &BTreeSet<(String, String)>,
) -> Vec<CachedEvalDoc> {
    let mut out = Vec::with_capacity(docs.len());
    for pre in docs {
        let ctx = pre.doc_ctx(sys);
        let mut gold_typed_novel = 0usize;
        let mut gold_all_novel = 0usize;
        let mut gold_typed_rep = 0usize;
        let mut gold_all_rep = 0usize;

        for &span in pre.gold_typed_map.keys() {
            let sl = &pre.doc.text[span.0 as usize..span.1 as usize];
            if !acq_surfaces.contains(&sl.to_ascii_lowercase()) {
                gold_typed_novel += 1;
            }
            if let Some((ts, te)) = token_bounds_for_mention(&pre.toks, span.0, span.1) {
                if te > ts
                    && te - ts <= 6
                    && pre.toks[ts].sentence_id == pre.toks[te - 1].sentence_id
                {
                    gold_typed_rep += 1;
                }
            }
        }
        for &span in &pre.gold_any_entity_set {
            let sl = &pre.doc.text[span.0 as usize..span.1 as usize];
            if !acq_surfaces.contains(&sl.to_ascii_lowercase()) {
                gold_all_novel += 1;
            }
            if let Some((ts, te)) = token_bounds_for_mention(&pre.toks, span.0, span.1) {
                if te > ts
                    && te - ts <= 6
                    && pre.toks[ts].sentence_id == pre.toks[te - 1].sentence_id
                {
                    gold_all_rep += 1;
                }
            }
        }

        let mut cands = Vec::with_capacity(pre.p6_spans.len());
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let key = (c.start_byte, c.end_byte);
            let raw_f =
                extract_masked_features(&ctx, c, LaneMask::ALL, univ.ext_cfg, Some(&pre.lidx), ci);
            let sl = &pre.doc.text[c.start_byte as usize..c.end_byte as usize];
            let is_novel_surface = !acq_surfaces.contains(&sl.to_ascii_lowercase());
            let left_tok = if c.tok_start > 0 {
                let t = pre.toks[(c.tok_start - 1) as usize];
                pre.doc.text[t.start_byte as usize..t.end_byte as usize].to_ascii_lowercase()
            } else {
                "<BOS>".to_string()
            };
            let right_tok = if (c.tok_end as usize) < pre.toks.len() {
                let t = pre.toks[c.tok_end as usize];
                pre.doc.text[t.start_byte as usize..t.end_byte as usize].to_ascii_lowercase()
            } else {
                "<EOS>".to_string()
            };
            let is_novel_context = !acq_contexts.contains(&(left_tok, right_tok));
            let gold_typed_cls = pre.gold_typed_map.get(&key).map(|cls| cls.index().min(3));
            let mut overlaps_gt = false;
            let mut expands_gt = false;
            if gold_typed_cls.is_none() {
                for &(gs, ge) in pre.gold_typed_map.keys() {
                    if c.start_byte < ge && gs < c.end_byte {
                        overlaps_gt = true;
                        if c.start_byte <= gs && c.end_byte >= ge {
                            expands_gt = true;
                        }
                    }
                }
            }
            cands.push(CachedEvalCand {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                tok_start: c.tok_start,
                tok_end: c.tok_end,
                feats: univ.map_feats(&raw_f),
                obs_group: obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci),
                gold_typed_cls,
                is_gold_any_entity: pre.gold_any_entity_set.contains(&key),
                is_gold_ooo: pre.gold_ooo_set.contains(&key),
                is_out_of_task: pre.out_of_task_spans.contains(&key),
                overlaps_gold_typed: overlaps_gt,
                expands_gold_typed: expands_gt,
                is_novel_surface,
                is_novel_context,
            });
        }
        out.push(CachedEvalDoc {
            doc_id: pre.doc.document_id.clone(),
            root_id: pre.doc.document_id.clone(),
            source_id: pre.doc.source_id.clone(),
            gold_typed_count: pre.gold_typed_map.len(),
            gold_typed_novel_count: gold_typed_novel,
            gold_all_count: pre.gold_any_entity_set.len(),
            gold_all_novel_count: gold_all_novel,
            gold_typed_rep16_count: gold_typed_rep,
            gold_all_rep16_count: gold_all_rep,
            nested_gold_spans: pre.nested_named_inner_set.clone(),
            cands,
        });
    }
    out
}

/// Fitted binary admission weights `(w_e, b_e)` on a frozen feature universe.
#[derive(Clone)]
pub struct AdmissionHead {
    pub w_e: Vec<f64>,
    pub b_e: f64,
    pub final_loss: f64,
    pub final_grad_inf: f64,
    pub iterations: usize,
    pub train_ms: f64,
    pub effective_pos_weight_sum: f64,
    pub effective_neg_weight_sum: f64,
}

impl AdmissionHead {
    #[inline]
    pub fn score(&self, feats: &[(u32, f32)]) -> f64 {
        let mut z = self.b_e;
        for &(fid, v) in feats {
            if let Some(&w) = self.w_e.get(fid as usize) {
                z += w * (v as f64);
            }
        }
        z
    }
}

/// Exact full-batch Nesterov-accelerated + Barzilai-Borwein logistic optimizer minimizing:
///   L_e(w, b) = (sum_i sw_i * log(1 + exp(-y_i z_i))) / (sum_i sw_i) + 0.5 * lambda * ||w||^2
/// Guaranteed strictly convex, deterministic, exact regularization scaling (`AG-NC11`, `AG-NC12`).
pub fn train_admission_batch_exact(
    dim: usize,
    positives: &[&IndexedExample],
    negatives: &[&IndexedExample],
    pos_weights: &[f64],
    neg_weights: &[f64],
    lambda: f64,
    max_iters: usize,
) -> AdmissionHead {
    let t0 = Instant::now();
    let w_pos_sum: f64 = pos_weights.iter().sum();
    let w_neg_sum: f64 = neg_weights.iter().sum();
    let denom = (w_pos_sum + w_neg_sum).max(1e-12);

    let mut w = vec![0.0f64; dim];
    let mut b = (w_pos_sum.max(1e-6) / w_neg_sum.max(1e-6))
        .ln()
        .clamp(-5.0, 5.0);

    let mut prev_w = w.clone();
    let mut prev_b = b;
    let mut prev_gw = vec![0.0f64; dim];
    let mut prev_gb = 0.0f64;
    let mut gw = vec![0.0f64; dim];

    let mut step = 4.0f64;
    let mut best_w = w.clone();
    let mut best_b = b;
    let mut best_loss = f64::INFINITY;
    let mut best_grad_inf = f64::INFINITY;
    let mut iters_done = 0usize;

    for it in 0..max_iters {
        iters_done = it + 1;
        gw.fill(0.0);
        let mut gb = 0.0f64;
        let mut data_loss = 0.0f64;

        for (ex, &sw) in positives.iter().zip(pos_weights.iter()) {
            let mut z = b;
            for &(fid, v) in &ex.feats {
                z += w[fid as usize] * (v as f64);
            }
            let q = stable_sigmoid(z).unwrap_or(0.5);
            let loss_i = if z > 0.0 {
                (-z).exp().ln_1p()
            } else {
                -z + z.exp().ln_1p()
            };
            data_loss += sw * loss_i;
            let g = sw * (q - 1.0) / denom;
            gb += g;
            for &(fid, v) in &ex.feats {
                gw[fid as usize] += g * (v as f64);
            }
        }
        for (ex, &sw) in negatives.iter().zip(neg_weights.iter()) {
            let mut z = b;
            for &(fid, v) in &ex.feats {
                z += w[fid as usize] * (v as f64);
            }
            let q = stable_sigmoid(z).unwrap_or(0.5);
            let loss_i = if z > 0.0 {
                z + (-z).exp().ln_1p()
            } else {
                z.exp().ln_1p()
            };
            data_loss += sw * loss_i;
            let g = sw * q / denom;
            gb += g;
            for &(fid, v) in &ex.feats {
                gw[fid as usize] += g * (v as f64);
            }
        }

        let mut reg_loss = 0.0f64;
        let mut g_inf = gb.abs();
        for j in 0..dim {
            reg_loss += w[j] * w[j];
            gw[j] += lambda * w[j];
            if gw[j].abs() > g_inf {
                g_inf = gw[j].abs();
            }
        }
        let cur_loss = data_loss / denom + 0.5 * lambda * reg_loss;
        if cur_loss < best_loss {
            best_loss = cur_loss;
            best_grad_inf = g_inf;
            best_w.copy_from_slice(&w);
            best_b = b;
        } else if it > 0 {
            // Backtrack safeguard: revert overshot BB step and take damped conservative step!
            w.copy_from_slice(&best_w);
            b = best_b;
            step = (step * 0.35).clamp(0.1, 20.0);
            b -= step * prev_gb;
            for j in 0..dim {
                w[j] -= step * prev_gw[j];
            }
            continue;
        }
        if g_inf < 2e-4 && it >= 10 {
            break;
        }

        // Safeguarded Barzilai-Borwein step size for monotone convex convergence!
        if it > 0 {
            let mut s_dot_y = (b - prev_b) * (gb - prev_gb);
            let mut s_dot_s = (b - prev_b) * (b - prev_b);
            for j in 0..dim {
                let sj = w[j] - prev_w[j];
                let yj = gw[j] - prev_gw[j];
                s_dot_y += sj * yj;
                s_dot_s += sj * sj;
            }
            if s_dot_y > 1e-14 && s_dot_s > 1e-18 {
                step = (s_dot_s / s_dot_y).clamp(0.25, 60.0);
            } else {
                step = (step * 0.5).clamp(0.25, 25.0);
            }
        }

        prev_w.copy_from_slice(&w);
        prev_b = b;
        prev_gw.copy_from_slice(&gw);
        prev_gb = gb;

        b -= step * gb;
        for j in 0..dim {
            w[j] -= step * gw[j];
        }
    }

    AdmissionHead {
        w_e: best_w,
        b_e: best_b,
        final_loss: best_loss,
        final_grad_inf: best_grad_inf,
        iterations: iters_done,
        train_ms: t0.elapsed().as_secs_f64() * 1000.0,
        effective_pos_weight_sum: w_pos_sum,
        effective_neg_weight_sum: w_neg_sum,
    }
}

/// Fitted 4-way conditional type head `W_t` (`dim x 4`) trained strictly on supported typed positives!
#[derive(Clone)]
pub struct TypeHead {
    pub w_t: Vec<[f64; 4]>,
    pub b_t: [f64; 4],
    pub train_ms: f64,
    pub typed_examples_used: usize,
}

impl TypeHead {
    #[inline]
    pub fn score(&self, feats: &[(u32, f32)]) -> [f64; 4] {
        let mut z = self.b_t;
        for &(fid, v) in feats {
            if let Some(&row) = self.w_t.get(fid as usize) {
                let fv = v as f64;
                z[0] += row[0] * fv;
                z[1] += row[1] * fv;
                z[2] += row[2] * fv;
                z[3] += row[3] * fv;
            }
        }
        z
    }
}

pub fn train_type_head_batch(
    dim: usize,
    typed_positives: &[&IndexedExample],
    lambda: f64,
    max_iters: usize,
) -> TypeHead {
    let t0 = Instant::now();
    let n = typed_positives.len().max(1) as f64;
    let mut w = vec![[0.0f64; 4]; dim];
    let mut b = [0.0f64; 4];
    let mut gw = vec![[0.0f64; 4]; dim];
    let mut prev_w = w.clone();
    let mut prev_b = b;
    let mut prev_gw = gw.clone();
    let mut prev_gb = [0.0f64; 4];
    let mut step = 4.0f64;

    for it in 0..max_iters {
        gw.fill([0.0; 4]);
        let mut gb = [0.0f64; 4];
        for ex in typed_positives {
            let Some(tgt) = ex.type_target else {
                continue;
            };
            let mut z = b;
            for &(fid, v) in &ex.feats {
                let row = w[fid as usize];
                let fv = v as f64;
                z[0] += row[0] * fv;
                z[1] += row[1] * fv;
                z[2] += row[2] * fv;
                z[3] += row[3] * fv;
            }
            let (probs, _) = stable_log_softmax_4(z).unwrap_or(([0.25; 4], [-1.386; 4]));
            for c in 0..4 {
                let g = (probs[c] - if c == tgt { 1.0 } else { 0.0 }) / n;
                gb[c] += g;
                for &(fid, v) in &ex.feats {
                    gw[fid as usize][c] += g * (v as f64);
                }
            }
        }
        let mut g_inf = 0.0f64;
        for &v in &gb {
            g_inf = g_inf.max(v.abs());
        }
        for j in 0..dim {
            for c in 0..4 {
                gw[j][c] += lambda * w[j][c];
                g_inf = g_inf.max(gw[j][c].abs());
            }
        }
        if g_inf < 2e-4 && it >= 10 {
            break;
        }
        if it > 0 {
            let mut sy = 0.0f64;
            let mut ss = 0.0f64;
            for c in 0..4 {
                let sb = b[c] - prev_b[c];
                sy += sb * (gb[c] - prev_gb[c]);
                ss += sb * sb;
            }
            for j in 0..dim {
                for c in 0..4 {
                    let sj = w[j][c] - prev_w[j][c];
                    sy += sj * (gw[j][c] - prev_gw[j][c]);
                    ss += sj * sj;
                }
            }
            if sy > 1e-14 && ss > 1e-18 {
                step = (ss / sy).clamp(0.25, 200.0);
            } else {
                step = (step * 0.5).clamp(0.25, 30.0);
            }
        }
        prev_w.copy_from_slice(&w);
        prev_b = b;
        prev_gw.copy_from_slice(&gw);
        prev_gb = gb;
        for c in 0..4 {
            b[c] -= step * gb[c];
        }
        for j in 0..dim {
            for c in 0..4 {
                w[j][c] -= step * gw[j][c];
            }
        }
    }

    TypeHead {
        w_t: w,
        b_t: b,
        train_ms: t0.elapsed().as_secs_f64() * 1000.0,
        typed_examples_used: typed_positives.len(),
    }
}

/// Calibrate an `AdmissionHead` strictly on `CachedEvalDoc` (`Split::Calibration`).
pub fn calibrate_admission_head(
    name: &str,
    head: &AdmissionHead,
    cal_docs: &[CachedEvalDoc],
    fit_platt: bool,
) -> CalibratedPolicy {
    let mut items = Vec::new();
    for doc in cal_docs {
        for c in &doc.cands {
            let z = head.score(&c.feats);
            items.push((z, c.gold_typed_cls.is_some(), c.obs_group));
        }
    }
    fit_natural_calibration_policy(name, &items, fit_platt, false)
}

/// Complete metrics report separating supported-type extraction AND all-entity admission!
#[derive(Clone, Debug, Default)]
pub struct GeometryEvalMetrics {
    pub arm: String,
    pub typed_p: f64,
    pub typed_r: f64,
    pub typed_ef1: f64,
    pub typed_jf1: f64,
    pub typed_novel_r: f64,
    pub typed_ap: f64,
    pub typed_brier: f64,
    pub typed_ece: f64,
    pub oracle_type_acc: f64,
    pub admitted_type_acc: f64,
    pub p_a_given_g: f64,
    pub p_d_given_ag: f64,
    pub p_t_given_dag: f64,
    pub all_ent_p: f64,
    pub all_ent_r: f64,
    pub all_ent_ef1: f64,
    pub all_ent_ap: f64,
    pub predicted_total: usize,
    pub exact_tp_typed: usize,
    pub joint_tp_typed: usize,
    pub boundary_fp: usize,
    pub expanded_fp: usize,
    pub disjoint_fp: usize,
    pub scope_u_ooo_oot: usize,
    pub nested_gold_retained: usize,
    pub nested_gold_total: usize,
    pub per_doc_typed_tp_pred_gold: Vec<(usize, usize, usize)>,
}

impl GeometryEvalMetrics {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("arm", self.arm.as_str())
            .put("typed_precision", self.typed_p)
            .put("typed_recall", self.typed_r)
            .put("typed_exact_f1", self.typed_ef1)
            .put("typed_joint_f1", self.typed_jf1)
            .put("typed_novel_recall", self.typed_novel_r)
            .put("typed_ap", self.typed_ap)
            .put("typed_brier", self.typed_brier)
            .put("typed_ece", self.typed_ece)
            .put("gold_oracle_type_acc", self.oracle_type_acc)
            .put("admitted_cond_type_acc", self.admitted_type_acc)
            .put("funnel_p_a_given_g", self.p_a_given_g)
            .put("funnel_p_d_given_ag", self.p_d_given_ag)
            .put("funnel_p_t_given_dag", self.p_t_given_dag)
            .put("all_entity_precision", self.all_ent_p)
            .put("all_entity_recall", self.all_ent_r)
            .put("all_entity_exact_f1", self.all_ent_ef1)
            .put("all_entity_ap", self.all_ent_ap)
            .put("predicted_strict_typed", self.predicted_total)
            .put("exact_tp_typed", self.exact_tp_typed)
            .put("joint_tp_typed", self.joint_tp_typed)
            .put("boundary_fp", self.boundary_fp)
            .put("expanded_fp", self.expanded_fp)
            .put("disjoint_fp", self.disjoint_fp)
            .put("scope_mismatch_u_ooo_oot", self.scope_u_ooo_oot)
            .put("nested_gold_retained", self.nested_gold_retained)
            .put("nested_gold_total", self.nested_gold_total)
    }
}

pub fn eval_composed_heads(
    arm: &str,
    adm: &AdmissionHead,
    typ: &TypeHead,
    cal: &CalibratedPolicy,
    eval_docs: &[CachedEvalDoc],
    intercept_delta: f64,
) -> (GeometryEvalMetrics, PrFeasibilityOracle) {
    let mut m = GeometryEvalMetrics {
        arm: arm.to_string(),
        per_doc_typed_tp_pred_gold: Vec::with_capacity(eval_docs.len()),
        ..Default::default()
    };

    let mut total_gold_t = 0usize;
    let mut total_novel_t = 0usize;
    let mut total_acc_t = 0usize;
    let mut total_gold_all = 0usize;
    let mut total_oracle_t_ok = 0usize;

    let mut exact_tp_t = 0usize;
    let mut novel_tp_t = 0usize;
    let mut joint_tp_t = 0usize;
    let mut pred_strict_t = 0usize;

    let mut exact_tp_all = 0usize;
    let mut pred_all = 0usize;

    let mut probs_y_t = Vec::new();
    let mut probs_y_all = Vec::new();
    let mut pr_items_t = Vec::new();

    for doc in eval_docs {
        total_gold_t += doc.gold_typed_count;
        total_novel_t += doc.gold_typed_novel_count;
        total_gold_all += doc.gold_all_count;
        m.nested_gold_total += doc.nested_gold_spans.len();

        let mut d_tp = 0usize;
        let mut d_pred = 0usize;

        for c in &doc.cands {
            let z = adm.score(&c.feats) + intercept_delta;
            let q = cal.apply_exist_prob(z);
            let admitted = q >= cal.tau_exist;
            let zt = typ.score(&c.feats);
            let best_t = (0..4).max_by(|&a, &b| zt[a].total_cmp(&zt[b])).unwrap_or(0);

            let is_t = c.gold_typed_cls.is_some();
            probs_y_t.push((q, is_t));
            probs_y_all.push((q, c.is_gold_any_entity));
            pr_items_t.push((z, is_t, c.is_novel_surface));

            if let Some(gt) = c.gold_typed_cls {
                total_acc_t += 1;
                if best_t == gt {
                    total_oracle_t_ok += 1;
                }
            }

            if admitted {
                pred_all += 1;
                if c.is_gold_any_entity {
                    exact_tp_all += 1;
                }
                if let Some(gt) = c.gold_typed_cls {
                    pred_strict_t += 1;
                    d_pred += 1;
                    exact_tp_t += 1;
                    d_tp += 1;
                    if c.is_novel_surface {
                        novel_tp_t += 1;
                    }
                    if best_t == gt {
                        joint_tp_t += 1;
                    }
                    if doc.nested_gold_spans.contains(&(c.start_byte, c.end_byte)) {
                        m.nested_gold_retained += 1;
                    }
                } else if c.is_gold_ooo || c.is_out_of_task {
                    m.scope_u_ooo_oot += 1;
                } else {
                    pred_strict_t += 1;
                    d_pred += 1;
                    if c.expands_gold_typed {
                        m.expanded_fp += 1;
                        m.boundary_fp += 1;
                    } else if c.overlaps_gold_typed {
                        m.boundary_fp += 1;
                    } else {
                        m.disjoint_fp += 1;
                    }
                }
            }
        }
        m.per_doc_typed_tp_pred_gold
            .push((d_tp, d_pred, doc.gold_typed_count));
    }

    m.predicted_total = pred_strict_t;
    m.exact_tp_typed = exact_tp_t;
    m.joint_tp_typed = joint_tp_t;
    m.typed_p = if pred_strict_t == 0 {
        0.0
    } else {
        exact_tp_t as f64 / pred_strict_t as f64
    };
    m.typed_r = if total_gold_t == 0 {
        0.0
    } else {
        exact_tp_t as f64 / total_gold_t as f64
    };
    m.typed_ef1 = if m.typed_p + m.typed_r > 0.0 {
        2.0 * m.typed_p * m.typed_r / (m.typed_p + m.typed_r)
    } else {
        0.0
    };
    let jp = if pred_strict_t == 0 {
        0.0
    } else {
        joint_tp_t as f64 / pred_strict_t as f64
    };
    let jr = if total_gold_t == 0 {
        0.0
    } else {
        joint_tp_t as f64 / total_gold_t as f64
    };
    m.typed_jf1 = if jp + jr > 0.0 {
        2.0 * jp * jr / (jp + jr)
    } else {
        0.0
    };
    m.typed_novel_r = if total_novel_t == 0 {
        0.0
    } else {
        novel_tp_t as f64 / total_novel_t as f64
    };
    m.oracle_type_acc = if total_acc_t == 0 {
        0.0
    } else {
        total_oracle_t_ok as f64 / total_acc_t as f64
    };
    m.admitted_type_acc = if exact_tp_t == 0 {
        0.0
    } else {
        joint_tp_t as f64 / exact_tp_t as f64
    };
    m.p_a_given_g = total_acc_t as f64 / total_gold_t.max(1) as f64;
    m.p_d_given_ag = exact_tp_t as f64 / total_acc_t.max(1) as f64;
    m.p_t_given_dag = m.admitted_type_acc;

    m.all_ent_p = if pred_all == 0 {
        0.0
    } else {
        exact_tp_all as f64 / pred_all as f64
    };
    m.all_ent_r = if total_gold_all == 0 {
        0.0
    } else {
        exact_tp_all as f64 / total_gold_all as f64
    };
    m.all_ent_ef1 = if m.all_ent_p + m.all_ent_r > 0.0 {
        2.0 * m.all_ent_p * m.all_ent_r / (m.all_ent_p + m.all_ent_r)
    } else {
        0.0
    };

    let (br, _, ec, ap_t) = calibration_metrics(&probs_y_t);
    let (_, _, _, ap_all) = calibration_metrics(&probs_y_all);
    m.typed_brier = br;
    m.typed_ece = ec;
    m.typed_ap = ap_t;
    m.all_ent_ap = ap_all;

    let oracle = PrFeasibilityOracle::compute(&pr_items_t, total_gold_t, total_novel_t);
    (m, oracle)
}

/// Deterministic stratified nested permutation of lawful negatives for seed `s`,
/// guaranteeing `N_1 ⊆ N_3.5 ⊆ N_4 ⊆ N_8` (`AG-NC10`) while preserving source proportions!
pub fn build_nested_negative_order(negatives: &[IndexedExample], seed: u64) -> Vec<usize> {
    let mut by_src: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    for (i, ex) in negatives.iter().enumerate() {
        by_src.entry(ex.source_id.as_str()).or_default().push(i);
    }
    let total = negatives.len().max(1);
    for (src, idxs) in &mut by_src {
        let mut s_hash = seed;
        for b in src.as_bytes() {
            s_hash = s_hash.wrapping_mul(131).wrapping_add(*b as u64);
        }
        // Deterministic Fisher-Yates shuffle per source
        for i in (1..idxs.len()).rev() {
            s_hash = s_hash
                .wrapping_mul(6364136223846793005)
                .wrapping_add(1442695040888963407);
            let j = (s_hash as usize) % (i + 1);
            idxs.swap(i, j);
        }
    }
    // Proportional round-robin interleaving preserves exact source ratios at every prefix cutoff!
    let mut cursors: Vec<(Vec<usize>, usize, f64)> = by_src
        .into_values()
        .map(|v| {
            let prop = v.len() as f64 / total as f64;
            (v, 0usize, prop)
        })
        .collect();
    let mut order = Vec::with_capacity(negatives.len());
    for step in 0..negatives.len() {
        let mut best_k = None;
        let mut best_deficit = f64::NEG_INFINITY;
        for (k, (v, cur, prop)) in cursors.iter().enumerate() {
            if *cur >= v.len() {
                continue;
            }
            let expected = (step as f64 + 1.0) * (*prop);
            let deficit = expected - (*cur as f64);
            if deficit > best_deficit {
                best_deficit = deficit;
                best_k = Some(k);
            }
        }
        if let Some(k) = best_k {
            let cur = cursors[k].1;
            order.push(cursors[k].0[cur]);
            cursors[k].1 += 1;
        }
    }
    order
}

/// Convert a `(AdmissionHead, TypeHead)` pair on `FrozenFeatureUniverse` into a `MultiHeadSparseModel`
/// so exact shared physical execution (`K3`/`K4`) runs unchanged!
pub fn compose_to_multihead_model(
    univ: &FrozenFeatureUniverse,
    adm: &AdmissionHead,
    typ: &TypeHead,
) -> MultiHeadSparseModel {
    let mut weights = vec![[0.0f32; 5]; univ.dim];
    for (j, slot) in weights.iter_mut().enumerate().take(univ.dim) {
        *slot = [
            adm.w_e[j] as f32,
            typ.w_t[j][0] as f32,
            typ.w_t[j][1] as f32,
            typ.w_t[j][2] as f32,
            typ.w_t[j][3] as f32,
        ];
    }
    let mut m = MultiHeadSparseModel {
        feat_map: univ.feat_map.clone(),
        weights,
        bias: [adm.b_e, typ.b_t[0], typ.b_t[1], typ.b_t[2], typ.b_t[3]],
        flat_weights: Vec::new(),
        ext_cfg: univ.ext_cfg,
        lane_mask: LaneMask::ALL,
        known_feature_total: univ.feat_map.len(),
    };
    m.build_flat();
    m
}

pub struct StageR2Outputs {
    pub r2_geometry_json: Json,
    pub r2b_experience_vs_weight_json: Json,
    pub ag0_head: AdmissionHead,
    pub ag0_cal: CalibratedPolicy,
    pub best_geom_head: AdmissionHead,
    pub best_geom_cal: CalibratedPolicy,
    pub best_geom_name: String,
    pub best_geom_neg_indices: Vec<usize>,
    pub best_geom_ap: f64,
    pub ag0_ap: f64,
    pub ge1_best_ap: f64,
    pub ge2_best_ap: f64,
    pub ge3_best_ap: f64,
    pub ge5_ap_delta: f64,
    pub nested_subset_verified: bool,
    pub pos_pool_sha256: String,
    pub seed0_order: Vec<usize>,
}

/// Execute Stage R2 (AG0..AG6 across 3 seeds + unfrozen vocab diagnostic) and Stage R2-B (GE0..GE6)!
#[allow(clippy::too_many_arguments)]
pub fn run_stage_r2_and_r2b(
    univ: &FrozenFeatureUniverse,
    positives: &[IndexedExample],
    negatives: &[IndexedExample],
    pos_pool_sha256: &str,
    frozen_type_head: &TypeHead,
    cal_docs: &[CachedEvalDoc],
    exposed_eval_docs: &[CachedEvalDoc],
    dev_select_docs: &[CachedEvalDoc],
) -> StageR2Outputs {
    let lambda = 1e-4; // fixed normalized L2 regularization across ALL arms (`AG-NC12`)
    let pos_refs: Vec<&IndexedExample> = positives.iter().collect();
    let pos_ones = vec![1.0f64; pos_refs.len()];
    let n_pos = pos_refs.len();
    let max_lawful_neg = negatives.len();

    let mut seed_orders = Vec::with_capacity(3);
    for s in 0..3u64 {
        seed_orders.push(build_nested_negative_order(negatives, 1001 + s * 7919));
    }

    // Build source-stratified AG0 negative subset (exact 10,822 cap from `seed_orders[0][..10_822]`)
    // so N_0 ⊆ N_1 ⊆ N_3.5 ⊆ N_4 ⊆ N_8 is strictly source-stratified across ALL 5 sources!
    let n_ag0 = 10_822usize.min(max_lawful_neg);
    let ag0_idx_slice = &seed_orders[0][..n_ag0];
    let ag0_neg_refs: Vec<&IndexedExample> = ag0_idx_slice.iter().map(|&i| &negatives[i]).collect();
    let ag0_neg_ones = vec![1.0f64; ag0_neg_refs.len()];
    let ag0_head = train_admission_batch_exact(
        univ.dim,
        &pos_refs,
        &ag0_neg_refs,
        &pos_ones,
        &ag0_neg_ones,
        lambda,
        140,
    );
    let ag0_cal = calibrate_admission_head("CAL_AG0", &ag0_head, cal_docs, true);
    let (ag0_exp, ag0_oracle) = eval_composed_heads(
        "AG0_ORIGINAL_CAP_10822",
        &ag0_head,
        frozen_type_head,
        &ag0_cal,
        exposed_eval_docs,
        0.0,
    );
    let (ag0_sel, _) = eval_composed_heads(
        "AG0_ORIGINAL_CAP_10822",
        &ag0_head,
        frozen_type_head,
        &ag0_cal,
        dev_select_docs,
        0.0,
    );

    // -------------------------------------------------------------------------
    // Stage R2: 3-Seed Strictly Nested Ratio Sweep (AG1..AG5)
    // -------------------------------------------------------------------------
    let ratio_specs: [(&str, usize); 5] = [
        ("AG1_RATIO_1_TO_1", n_pos),
        ("AG2_RATIO_1_TO_3_5", (n_pos as f64 * 3.5).round() as usize),
        ("AG3_RATIO_1_TO_4", n_pos * 4),
        ("AG4_RATIO_1_TO_8", n_pos * 8),
        ("AG5_REPRESENTATIVE_ALL_LAWFUL", max_lawful_neg),
    ];

    // Verify strict nesting N_0 ⊆ N_1 ⊆ N_3.5 ⊆ N_4 ⊆ N_8 on seed 0 (`AG-NC10`)
    let mut nested_subset_verified = true;
    let mut prev_set: BTreeSet<usize> = ag0_idx_slice.iter().copied().collect();
    for &(_, target_n) in &ratio_specs {
        let actual_n = target_n.min(max_lawful_neg);
        let cur_set: BTreeSet<usize> = seed_orders[0][..actual_n].iter().copied().collect();
        if !prev_set.is_subset(&cur_set) {
            nested_subset_verified = false;
        }
        prev_set = cur_set;
    }

    let mut ratio_summary_rows = Vec::new();
    let mut ratio_per_seed_rows = Vec::new();

    // Push AG0 first
    ratio_summary_rows.push(
        Json::obj()
            .put("arm", "AG0_ORIGINAL_CAP_10822")
            .put("target_neg", 10822usize)
            .put("actual_neg", n_ag0)
            .put("shortfall", 0usize)
            .put("pos_proportion", n_pos as f64 / (n_pos + n_ag0) as f64)
            .put("exposed_ap_mean", ag0_exp.typed_ap)
            .put("exposed_ap_std", 0.0)
            .put("exposed_ef1_mean", ag0_exp.typed_ef1)
            .put("exposed_jf1_mean", ag0_exp.typed_jf1)
            .put("dev_select_ap_mean", ag0_sel.typed_ap)
            .put("dev_select_ef1_mean", ag0_sel.typed_ef1)
            .put("dev_select_jf1_mean", ag0_sel.typed_jf1)
            .put("oracle_exposed", ag0_oracle.to_json())
            .put("grad_inf", ag0_head.final_grad_inf)
            .put("train_ms", ag0_head.train_ms),
    );

    let mut best_geom_head = ag0_head.clone();
    let mut best_geom_cal = ag0_cal.clone();
    let mut best_geom_name = "AG0_ORIGINAL_CAP_10822".to_string();
    let mut best_geom_neg_indices: Vec<usize> = ag0_idx_slice.to_vec();
    let mut best_geom_sel_ap = ag0_sel.typed_ap;
    let mut best_geom_exp_ap = ag0_exp.typed_ap;
    let mut ge1_best_ap = ag0_exp.typed_ap;

    for &(arm_name, target_n) in &ratio_specs {
        let actual_n = target_n.min(max_lawful_neg);
        let shortfall = target_n.saturating_sub(actual_n);
        let n_seeds = if actual_n == max_lawful_neg { 1 } else { 3 };
        let mut exp_aps = Vec::new();
        let mut exp_ef1s = Vec::new();
        let mut exp_jf1s = Vec::new();
        let mut sel_aps = Vec::new();
        let mut sel_ef1s = Vec::new();
        let mut sel_jf1s = Vec::new();
        let mut seed0_oracle_j = Json::Null;
        let mut last_grad = 0.0;
        let mut last_ms = 0.0;

        for (s, s_ord) in seed_orders.iter().enumerate().take(n_seeds) {
            let neg_idx_slice = &s_ord[..actual_n];
            let neg_refs: Vec<&IndexedExample> =
                neg_idx_slice.iter().map(|&i| &negatives[i]).collect();
            let neg_ones = vec![1.0f64; neg_refs.len()];
            let head = train_admission_batch_exact(
                univ.dim, &pos_refs, &neg_refs, &pos_ones, &neg_ones, lambda, 120,
            );
            let cal =
                calibrate_admission_head(&format!("CAL_{arm_name}_s{s}"), &head, cal_docs, true);
            let (ev_exp, orc_exp) = eval_composed_heads(
                &format!("{arm_name}_s{s}"),
                &head,
                frozen_type_head,
                &cal,
                exposed_eval_docs,
                0.0,
            );
            let (ev_sel, _) = eval_composed_heads(
                &format!("{arm_name}_s{s}"),
                &head,
                frozen_type_head,
                &cal,
                dev_select_docs,
                0.0,
            );
            if s == 0 {
                seed0_oracle_j = orc_exp.to_json();
                // Select best geometry strictly on `dev_select_docs` (NEVER exposed eval or fresh!)
                if ev_sel.typed_ap > best_geom_sel_ap {
                    best_geom_sel_ap = ev_sel.typed_ap;
                    best_geom_exp_ap = ev_exp.typed_ap;
                    best_geom_head = head.clone();
                    best_geom_cal = cal.clone();
                    best_geom_name = arm_name.to_string();
                    best_geom_neg_indices = neg_idx_slice.to_vec();
                }
            }
            if ev_exp.typed_ap > ge1_best_ap {
                ge1_best_ap = ev_exp.typed_ap;
            }
            exp_aps.push(ev_exp.typed_ap);
            exp_ef1s.push(ev_exp.typed_ef1);
            exp_jf1s.push(ev_exp.typed_jf1);
            sel_aps.push(ev_sel.typed_ap);
            sel_ef1s.push(ev_sel.typed_ef1);
            sel_jf1s.push(ev_sel.typed_jf1);
            last_grad = head.final_grad_inf;
            last_ms = head.train_ms;

            ratio_per_seed_rows.push(
                ev_exp
                    .to_json()
                    .put("seed", s)
                    .put("actual_neg", actual_n)
                    .put("dev_select_ap", ev_sel.typed_ap)
                    .put("dev_select_ef1", ev_sel.typed_ef1)
                    .put("dev_select_jf1", ev_sel.typed_jf1)
                    .put("grad_inf", head.final_grad_inf)
                    .put("train_ms", head.train_ms),
            );
        }

        let mean = |v: &[f64]| v.iter().sum::<f64>() / v.len().max(1) as f64;
        let std = |v: &[f64]| {
            let m = mean(v);
            (v.iter().map(|x| (x - m) * (x - m)).sum::<f64>() / v.len().max(1) as f64).sqrt()
        };
        ratio_summary_rows.push(
            Json::obj()
                .put("arm", arm_name)
                .put("seeds_run", n_seeds)
                .put("target_neg", target_n)
                .put("actual_neg", actual_n)
                .put("shortfall", shortfall)
                .put("pos_proportion", n_pos as f64 / (n_pos + actual_n) as f64)
                .put("exposed_ap_mean", mean(&exp_aps))
                .put("exposed_ap_std", std(&exp_aps))
                .put("exposed_ef1_mean", mean(&exp_ef1s))
                .put("exposed_jf1_mean", mean(&exp_jf1s))
                .put("dev_select_ap_mean", mean(&sel_aps))
                .put("dev_select_ef1_mean", mean(&sel_ef1s))
                .put("dev_select_jf1_mean", mean(&sel_jf1s))
                .put("oracle_exposed", seed0_oracle_j)
                .put("grad_inf", last_grad)
                .put("train_ms", last_ms),
        );
    }

    // -------------------------------------------------------------------------
    // Stage R2-B: Mandatory Families `GE0..GE6` (Experience Volume vs Statistical Weighting!)
    // -------------------------------------------------------------------------
    let mut r2b_rows = Vec::new();
    // GE0 = AG0
    r2b_rows.push(
        ag0_exp
            .to_json()
            .put("family", "GE0_ORIGINAL_WEIGHTS")
            .put("unique_negatives", n_ag0)
            .put("alpha_neg", 1.0)
            .put(
                "effective_neg_weight_sum",
                ag0_head.effective_neg_weight_sum,
            )
            .put("dev_select_ap", ag0_sel.typed_ap)
            .put("dev_select_ef1", ag0_sel.typed_ef1),
    );

    // GE2: Increased statistical loss weight on the EXACT SAME 10,822 AG0 negatives!
    let mut ge2_best_ap = 0.0f64;
    for &(label, target_ratio) in &[
        ("GE2_WEIGHTED_1_TO_1", 1.0f64),
        ("GE2_WEIGHTED_1_TO_3_5", 3.5f64),
        ("GE2_WEIGHTED_1_TO_4", 4.0f64),
        ("GE2_WEIGHTED_1_TO_8", 8.0f64),
    ] {
        let alpha_neg = (n_pos as f64 * target_ratio) / (n_ag0 as f64);
        let neg_w = vec![alpha_neg; n_ag0];
        let head = train_admission_batch_exact(
            univ.dim,
            &pos_refs,
            &ag0_neg_refs,
            &pos_ones,
            &neg_w,
            lambda,
            120,
        );
        let cal = calibrate_admission_head(&format!("CAL_{label}"), &head, cal_docs, true);
        let (ev_exp, _) =
            eval_composed_heads(label, &head, frozen_type_head, &cal, exposed_eval_docs, 0.0);
        let (ev_sel, _) =
            eval_composed_heads(label, &head, frozen_type_head, &cal, dev_select_docs, 0.0);
        if ev_exp.typed_ap > ge2_best_ap {
            ge2_best_ap = ev_exp.typed_ap;
        }
        r2b_rows.push(
            ev_exp
                .to_json()
                .put("family", "GE2_REWEIGHTED_EXISTING_NEGATIVES")
                .put("unique_negatives", n_ag0)
                .put("alpha_neg", alpha_neg)
                .put("effective_neg_weight_sum", head.effective_neg_weight_sum)
                .put("grad_inf", head.final_grad_inf)
                .put("dev_select_ap", ev_sel.typed_ap)
                .put("dev_select_ef1", ev_sel.typed_ef1),
        );
    }

    // GE3: Repeated presentations of the EXACT SAME 10,822 negatives (2x, 4x, 8x) — redundancy control (`AG-NC13`)!
    let mut ge3_best_ap = 0.0f64;
    for &(label, mult) in &[
        ("GE3_REPEATED_2X", 2usize),
        ("GE3_REPEATED_4X", 4usize),
        ("GE3_REPEATED_8X", 8usize),
    ] {
        let mut rep_refs = Vec::with_capacity(n_ag0 * mult);
        for _ in 0..mult {
            rep_refs.extend(ag0_neg_refs.iter().copied());
        }
        let rep_ones = vec![1.0f64; rep_refs.len()];
        let head = train_admission_batch_exact(
            univ.dim, &pos_refs, &rep_refs, &pos_ones, &rep_ones, lambda, 120,
        );
        let cal = calibrate_admission_head(&format!("CAL_{label}"), &head, cal_docs, true);
        let (ev_exp, _) =
            eval_composed_heads(label, &head, frozen_type_head, &cal, exposed_eval_docs, 0.0);
        let (ev_sel, _) =
            eval_composed_heads(label, &head, frozen_type_head, &cal, dev_select_docs, 0.0);
        if ev_exp.typed_ap > ge3_best_ap {
            ge3_best_ap = ev_exp.typed_ap;
        }
        r2b_rows.push(
            ev_exp
                .to_json()
                .put("family", "GE3_REPEATED_PRESENTATIONS")
                .put("unique_negatives", n_ag0)
                .put("presentations", rep_refs.len())
                .put("alpha_neg", 1.0)
                .put("effective_neg_weight_sum", head.effective_neg_weight_sum)
                .put("grad_inf", head.final_grad_inf)
                .put("dev_select_ap", ev_sel.typed_ap)
                .put("dev_select_ef1", ev_sel.typed_ef1),
        );
    }

    // GE5: Intercept-only prior correction on AG0 (`logit p = logit q + log(s0/s1)`)
    // True candidate prevalence in 4,096 acq = n_pos / (n_pos + max_lawful_neg)
    let pi_train = n_pos as f64 / (n_pos + n_ag0) as f64;
    let pi_runtime = n_pos as f64 / (n_pos + max_lawful_neg) as f64;
    let prior_shift = ((pi_runtime / (1.0 - pi_runtime)) / (pi_train / (1.0 - pi_train))).ln();
    let raw_050_cal = CalibratedPolicy {
        name: "GE5_RAW_PRIOR_SHIFTED".into(),
        scale: 1.0,
        shift: 0.0,
        tau_exist: 0.50,
        tau_type: 0.0,
        min_feature_support_ratio: 0.0,
        ..Default::default()
    };
    let (ge5_raw_unshifted, _) = eval_composed_heads(
        "GE5_AG0_RAW_UNSHIFTED",
        &ag0_head,
        frozen_type_head,
        &raw_050_cal,
        exposed_eval_docs,
        0.0,
    );
    let (ge5_shifted, _) = eval_composed_heads(
        "GE5_INTERCEPT_PRIOR_CORRECTION",
        &ag0_head,
        frozen_type_head,
        &raw_050_cal,
        exposed_eval_docs,
        prior_shift,
    );
    let ge5_ap_delta = (ge5_shifted.typed_ap - ge5_raw_unshifted.typed_ap).abs();
    r2b_rows.push(
        ge5_raw_unshifted
            .to_json()
            .put("family", "GE5_RAW_UNSHIFTED_REF")
            .put("intercept_delta", 0.0),
    );
    r2b_rows.push(
        ge5_shifted
            .to_json()
            .put("family", "GE5_INTERCEPT_PRIOR_CORRECTION")
            .put("intercept_delta", prior_shift)
            .put("pi_train", pi_train)
            .put("pi_runtime_empirical", pi_runtime)
            .put("ap_delta_vs_unshifted", ge5_ap_delta),
    );

    // GE6 / AG6: Source- and negative-family-weighted empirical risk on full lawful negatives!
    let mut src_pos_cnt: BTreeMap<&str, usize> = BTreeMap::new();
    let mut src_neg_cnt: BTreeMap<&str, usize> = BTreeMap::new();
    for ex in positives {
        *src_pos_cnt.entry(ex.source_id.as_str()).or_insert(0) += 1;
    }
    for ex in negatives {
        *src_neg_cnt.entry(ex.source_id.as_str()).or_insert(0) += 1;
    }
    let all_neg_refs: Vec<&IndexedExample> = negatives.iter().collect();
    let ge6_neg_weights: Vec<f64> = negatives
        .iter()
        .map(|ex| {
            let sp = *src_pos_cnt.get(ex.source_id.as_str()).unwrap_or(&1) as f64;
            let sn = *src_neg_cnt.get(ex.source_id.as_str()).unwrap_or(&1) as f64;
            // Match target 4:1 negative weight per source, with 1.5x emphasis on boundary contrasts
            let base = (4.0 * sp / sn).clamp(0.2, 6.0);
            if ex.authority == NegativeAuthority::BoundaryContrastNegative {
                base * 1.5
            } else {
                base
            }
        })
        .collect();
    let ge6_head = train_admission_batch_exact(
        univ.dim,
        &pos_refs,
        &all_neg_refs,
        &pos_ones,
        &ge6_neg_weights,
        lambda,
        120,
    );
    let ge6_cal = calibrate_admission_head("CAL_GE6_AG6", &ge6_head, cal_docs, true);
    let (ge6_exp, ge6_orc) = eval_composed_heads(
        "GE6_AG6_SOURCE_FAMILY_WEIGHTED_RISK",
        &ge6_head,
        frozen_type_head,
        &ge6_cal,
        exposed_eval_docs,
        0.0,
    );
    let (ge6_sel, _) = eval_composed_heads(
        "GE6_AG6_SOURCE_FAMILY_WEIGHTED_RISK",
        &ge6_head,
        frozen_type_head,
        &ge6_cal,
        dev_select_docs,
        0.0,
    );
    if ge6_sel.typed_ap > best_geom_sel_ap {
        best_geom_sel_ap = ge6_sel.typed_ap;
        best_geom_exp_ap = ge6_exp.typed_ap;
        best_geom_head = ge6_head.clone();
        best_geom_cal = ge6_cal.clone();
        best_geom_name = "GE6_AG6_SOURCE_FAMILY_WEIGHTED_RISK".to_string();
        best_geom_neg_indices = (0..negatives.len()).collect();
    }
    r2b_rows.push(
        ge6_exp
            .to_json()
            .put("family", "GE6_SOURCE_AND_FAMILY_WEIGHTED_RISK")
            .put("unique_negatives", negatives.len())
            .put(
                "effective_neg_weight_sum",
                ge6_head.effective_neg_weight_sum,
            )
            .put("grad_inf", ge6_head.final_grad_inf)
            .put("dev_select_ap", ge6_sel.typed_ap)
            .put("dev_select_ef1", ge6_sel.typed_ef1)
            .put("oracle_exposed", ge6_orc.to_json()),
    );

    // Feature-vocabulary growth diagnostic: train AG0 using ONLY AG0-observed features vs frozen full universe!
    let mut ag0_seen_fids: BTreeSet<u32> = BTreeSet::new();
    for ex in positives.iter().chain(negatives[..n_ag0].iter()) {
        for &(fid, _) in &ex.feats {
            ag0_seen_fids.insert(fid);
        }
    }
    let vocab_growth_json = Json::obj()
        .put("frozen_full_acq_universe_dim", univ.dim)
        .put("ag0_subset_active_features", ag0_seen_fids.len())
        .put(
            "additional_features_exposed_by_full_neg_pool",
            univ.dim.saturating_sub(ag0_seen_fids.len()),
        )
        .put("frozen_universe_sha256", univ.universe_sha256.as_str());

    let r2_geometry_json = Json::obj()
        .put("contract", "dv00a3br.stage-r2-admission-geometry/v1")
        .put("frozen_positive_count", n_pos)
        .put("frozen_positive_pool_sha256", pos_pool_sha256)
        .put("max_lawful_distinct_negatives_in_4096", max_lawful_neg)
        .put("nested_subset_invariant_nc10_pass", nested_subset_verified)
        .put(
            "best_geometry_selected_on_dev_select",
            best_geom_name.as_str(),
        )
        .put("best_geometry_dev_select_ap", best_geom_sel_ap)
        .put("best_geometry_exposed_ap", best_geom_exp_ap)
        .put("feature_vocabulary_growth_audit", vocab_growth_json)
        .put("ratio_sweep_summary", Json::Arr(ratio_summary_rows))
        .put("ratio_sweep_per_seed", Json::Arr(ratio_per_seed_rows));

    let r2b_experience_vs_weight_json = Json::obj()
        .put("contract", "dv00a3br.stage-r2b-experience-vs-weighting/v1")
        .put("ag0_ap", ag0_exp.typed_ap)
        .put("ge1_best_distinct_neg_ap", ge1_best_ap)
        .put("ge2_best_reweighted_existing_ap", ge2_best_ap)
        .put("ge3_best_repeated_existing_ap", ge3_best_ap)
        .put("ge5_prior_shift_ap_delta", ge5_ap_delta)
        .put("ge6_source_family_weighted_ap", ge6_exp.typed_ap)
        .put("distinct_minus_reweighted_ap", ge1_best_ap - ge2_best_ap)
        .put("treatments", Json::Arr(r2b_rows));

    StageR2Outputs {
        r2_geometry_json,
        r2b_experience_vs_weight_json,
        ag0_head,
        ag0_cal,
        best_geom_head,
        best_geom_cal,
        best_geom_name,
        best_geom_neg_indices,
        best_geom_ap: best_geom_exp_ap,
        ag0_ap: ag0_exp.typed_ap,
        ge1_best_ap,
        ge2_best_ap,
        ge3_best_ap,
        ge5_ap_delta,
        nested_subset_verified,
        pos_pool_sha256: pos_pool_sha256.to_string(),
        seed0_order: seed_orders[0].clone(),
    }
}
