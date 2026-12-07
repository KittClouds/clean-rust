//! Stages M1, M3, M4, M6, M7:
//! - Independent admission vs joint softmax (`M1_JOINT`, `M2_FACTORIZED`, `M3_INVARIANT`,
//!   `M4_BALANCED`, `M5_SHARED_LOCAL`)
//! - Bounded local boundary compatibility (`BC0..BC4`, distinguishing valid nesting from
//!   trailing partials via genuine pair-dependent features)
//! - Calibration transport (`CAL0..CAL4`, `CAL-O`), subgroup ECE/Brier/NLL/AP, and
//!   out-of-ontology (`ENTITY_OUT_OF_ONTOLOGY` / `ENTITY_TYPE_UNKNOWN`) routing.

use std::collections::{BTreeMap, BTreeSet, HashMap};

use crate::candidates::{CandidateOrigin, CandidateSpan};
use crate::corpus_synth::{EntityClass, Population, SeedBudget, NUM_CLASSES};
use crate::discriminators::{train_all_models, TrainExample};
use crate::features::{DocContext, LaneMask, LinearScorer};
use crate::features_m4::{
    emit_c5_boundary_features, emit_extended_features, ExtFeatureConfig, LocalCandidateIndex,
};
use crate::frontier_and_eval::RidgeSystem;
use crate::json::Json;
use crate::kernel_m2::{
    binary_log_loss_and_grad, factorized_loss_and_grad, safe_type_argmax, stable_log_softmax_4,
    stable_sigmoid, MaskedExample, MultiHeadSparseModel, RecognitionDisposition,
};
use crate::pop_ga::{ContrastPair, GaDocMeta, GaLabelStatus};
use crate::stage_a::token_bounds_for_mention;
use crate::token::{tokenize_with_policy, SentencePolicy};

pub fn extract_masked_features(
    ctx: &DocContext<'_>,
    cand: &CandidateSpan,
    lane_mask: LaneMask,
    ext_cfg: ExtFeatureConfig,
    local_idx: Option<&LocalCandidateIndex>,
    cand_idx: usize,
) -> Vec<(u64, f32)> {
    let mut feats = Vec::with_capacity(96);
    emit_extended_features(ctx, cand, lane_mask, ext_cfg, None, |k, v| {
        feats.push((k, v))
    });
    if ext_cfg.boundary_relations_c5 {
        if let Some(lidx) = local_idx {
            emit_c5_boundary_features(lidx, cand_idx, cand, |k, v| feats.push((k, v)));
        }
    }
    feats.sort_unstable_by_key(|&(k, _)| k);
    if feats.len() > 1 {
        let mut w = 0usize;
        for r in 1..feats.len() {
            if feats[r].0 == feats[w].0 {
                feats[w].1 += feats[r].1;
            } else {
                w += 1;
                feats[w] = feats[r];
            }
        }
        feats.truncate(w + 1);
    }
    feats
}

#[inline]
pub fn obs_group_for_span(
    doc_text: &str,
    cand: &CandidateSpan,
    lidx: Option<&LocalCandidateIndex>,
    cand_idx: usize,
) -> usize {
    let slice = &doc_text[cand.start_byte as usize..cand.end_byte as usize];
    if lidx.is_some_and(|l| l.contained_by_longer[cand_idx] > 0 || l.contains_shorter[cand_idx] > 0)
    {
        return 2; // nested/overlapping local neighborhood
    }
    if slice.chars().next().is_some_and(|c| c.is_lowercase()) {
        return 1; // lowercase span
    }
    if cand.tok_end - cand.tok_start == 1 {
        return 3; // single-token
    }
    0 // standard titlecase multi-token
}

pub fn build_masked_examples_from_meta(
    docs: &[&GaDocMeta],
    sys: &RidgeSystem,
    lane_mask: LaneMask,
    ext_cfg: ExtFeatureConfig,
    policy: SentencePolicy,
    neg_cap_per_doc: usize,
) -> (Vec<MaskedExample>, usize) {
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut out = Vec::new();
    let mut derived_neg = 0usize;

    for meta in docs {
        let doc = &meta.doc;
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, policy);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let lidx = LocalCandidateIndex::build(&spans);

        for (mi, m) in doc.mentions.iter().enumerate() {
            let status = meta
                .mention_status
                .get(mi)
                .copied()
                .unwrap_or(GaLabelStatus::SupportedTyped);
            let is_explicit_ne = !m.label.is_entity() || status == GaLabelStatus::ExplicitNonEntity;
            if let Some((ts, te)) = token_bounds_for_mention(&toks, m.start_byte, m.end_byte) {
                let matched_idx = spans
                    .iter()
                    .position(|s| s.start_byte == m.start_byte && s.end_byte == m.end_byte);
                let cand = CandidateSpan {
                    start_byte: m.start_byte,
                    end_byte: m.end_byte,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: toks[ts].sentence_id,
                    origin: CandidateOrigin::GoldOracle,
                    pattern_id: matched_idx.map_or(u32::MAX, |i| spans[i].pattern_id),
                };
                let c_idx = matched_idx.unwrap_or(usize::MAX);
                let feats = extract_masked_features(
                    &ctx,
                    &cand,
                    lane_mask,
                    ext_cfg,
                    if c_idx < spans.len() {
                        Some(&lidx)
                    } else {
                        None
                    },
                    c_idx,
                );
                let (e_target, e_mask, t_target, t_mask) = if is_explicit_ne {
                    (false, 1.0, 0usize, 0.0)
                } else {
                    match status {
                        GaLabelStatus::SupportedTyped | GaLabelStatus::AmbiguousTwin => {
                            (true, 1.0, m.label.index().min(3), 1.0)
                        }
                        GaLabelStatus::EntityTypeUnknown | GaLabelStatus::OutOfOntology => {
                            (true, 1.0, 0usize, 0.0)
                        }
                        GaLabelStatus::ExplicitNonEntity => (false, 1.0, 0usize, 0.0),
                    }
                };
                out.push(MaskedExample {
                    feats,
                    entity_target: e_target,
                    entity_mask: e_mask,
                    type_target: t_target,
                    type_mask: t_mask,
                    obs_group: obs_group_for_span(
                        &doc.text,
                        &cand,
                        if c_idx < spans.len() {
                            Some(&lidx)
                        } else {
                            None
                        },
                        c_idx,
                    ),
                    obs_mode: meta.obs_mode,
                    sample_weight: 1.0,
                });
            }
        }

        let mut neg_here = 0usize;
        for (ci, c) in spans.iter().enumerate() {
            if neg_here >= neg_cap_per_doc {
                break;
            }
            let exact_any = doc
                .mentions
                .iter()
                .any(|m| m.start_byte == c.start_byte && m.end_byte == c.end_byte);
            if !exact_any {
                let feats = extract_masked_features(&ctx, c, lane_mask, ext_cfg, Some(&lidx), ci);
                out.push(MaskedExample {
                    feats,
                    entity_target: false,
                    entity_mask: 1.0,
                    type_target: 0,
                    type_mask: 0.0,
                    obs_group: obs_group_for_span(&doc.text, c, Some(&lidx), ci),
                    obs_mode: meta.obs_mode,
                    sample_weight: 1.0,
                });
                derived_neg += 1;
                neg_here += 1;
            }
        }
    }
    (out, derived_neg)
}

pub fn build_dev_s_budget_masked(
    pop: &Population,
    sys: &RidgeSystem,
    budget: SeedBudget,
    lane_mask: LaneMask,
    ext_cfg: ExtFeatureConfig,
) -> (Vec<MaskedExample>, usize) {
    let seed = pop.seed_set(budget);
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut doc_gold: BTreeMap<usize, Vec<(u32, u32, EntityClass)>> = BTreeMap::new();
    for &(di, mi) in &seed.items {
        let m = &pop.docs[di].mentions[mi];
        doc_gold
            .entry(di)
            .or_default()
            .push((m.start_byte, m.end_byte, m.label));
    }
    let mut out = Vec::new();
    let mut derived_neg = 0usize;
    for (di, golds) in doc_gold {
        let doc = &pop.docs[di];
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, SentencePolicy::V02Ascii);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(
            &doc.text,
            &toks,
            SentencePolicy::V02Ascii,
            -4.0,
            true,
            true,
            true,
        );
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let lidx = LocalCandidateIndex::build(&spans);

        for &(sb, eb, lbl) in &golds {
            if let Some((ts, te)) = token_bounds_for_mention(&toks, sb, eb) {
                let matched_idx = spans
                    .iter()
                    .position(|s| s.start_byte == sb && s.end_byte == eb);
                let cand = CandidateSpan {
                    start_byte: sb,
                    end_byte: eb,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: toks[ts].sentence_id,
                    origin: CandidateOrigin::GoldOracle,
                    pattern_id: matched_idx.map_or(u32::MAX, |i| spans[i].pattern_id),
                };
                let c_idx = matched_idx.unwrap_or(usize::MAX);
                let feats = extract_masked_features(
                    &ctx,
                    &cand,
                    lane_mask,
                    ext_cfg,
                    if c_idx < spans.len() {
                        Some(&lidx)
                    } else {
                        None
                    },
                    c_idx,
                );
                let is_e = lbl.is_entity();
                out.push(MaskedExample {
                    feats,
                    entity_target: is_e,
                    entity_mask: 1.0,
                    type_target: if is_e { lbl.index().min(3) } else { 0 },
                    type_mask: if is_e { 1.0 } else { 0.0 },
                    obs_group: obs_group_for_span(
                        &doc.text,
                        &cand,
                        if c_idx < spans.len() {
                            Some(&lidx)
                        } else {
                            None
                        },
                        c_idx,
                    ),
                    obs_mode: 0,
                    sample_weight: 1.0,
                });
            }
        }
        let mut neg_here = 0usize;
        for (ci, c) in spans.iter().enumerate() {
            if neg_here >= 5 {
                break;
            }
            if !doc
                .mentions
                .iter()
                .any(|m| m.start_byte == c.start_byte && m.end_byte == c.end_byte)
            {
                let feats = extract_masked_features(&ctx, c, lane_mask, ext_cfg, Some(&lidx), ci);
                out.push(MaskedExample {
                    feats,
                    entity_target: false,
                    entity_mask: 1.0,
                    type_target: 0,
                    type_mask: 0.0,
                    obs_group: obs_group_for_span(&doc.text, c, Some(&lidx), ci),
                    obs_mode: 0,
                    sample_weight: 1.0,
                });
                derived_neg += 1;
                neg_here += 1;
            }
        }
    }
    (out, derived_neg)
}

pub fn build_index_map(examples: &[MaskedExample]) -> (HashMap<u64, u32>, usize) {
    let mut feat_map = HashMap::new();
    for ex in examples {
        for &(k, _) in &ex.feats {
            if !feat_map.contains_key(&k) {
                let id = feat_map.len() as u32;
                feat_map.insert(k, id);
            }
        }
    }
    let dim = feat_map.len().max(1);
    (feat_map, dim)
}

/// Matched 5-class joint multiclass logistic (`M1_JOINT`) trained strictly on identical examples
/// (`entity_mask > 0 && (type_mask > 0 || !entity_target)`).
pub fn train_m1_joint(
    examples: &[MaskedExample],
    lane_mask: LaneMask,
    ext_cfg: ExtFeatureConfig,
    seed: u64,
) -> (LinearScorer, HashMap<u64, u32>) {
    let (feat_map, _dim) = build_index_map(examples);
    let mut train_ex = Vec::new();
    for ex in examples {
        if ex.entity_mask <= 0.0 {
            continue;
        }
        let lbl = if !ex.entity_target {
            EntityClass::NonEntity
        } else if ex.type_mask > 0.0 {
            EntityClass::from_index(ex.type_target)
        } else {
            continue;
        };
        let norm_l2 = ex
            .feats
            .iter()
            .map(|&(_, v)| (v as f64) * (v as f64))
            .sum::<f64>()
            .sqrt()
            .max(1e-9);
        train_ex.push(TrainExample {
            feats: ex.feats.clone(),
            norm_l2,
            label: lbl,
            pattern_id: u32::MAX,
        });
    }
    let _ = ext_cfg;
    let scorer = train_all_models(&train_ex, lane_mask, seed).logistic;
    (scorer, feat_map)
}

pub type SparseVec = Vec<(u64, f32)>;
pub type InvariancePair = (SparseVec, SparseVec);

/// Independent binary exact-mention admission + 4-way conditional type logistic (`M2`/`M3`/`M4`)
/// with optional counterfactual pairwise invariance term `(q(x_a) - q(x_b))^2`.
#[allow(clippy::too_many_arguments)]
pub fn train_factorized_model(
    examples: &[MaskedExample],
    invariance_pairs: &[InvariancePair],
    lane_mask: LaneMask,
    ext_cfg: ExtFeatureConfig,
    epochs: usize,
    lr: f64,
    lambda_t: f64,
    lambda_r: f64,
    lambda_inv: f64,
    group_balanced: bool,
) -> MultiHeadSparseModel {
    let mut all_examples = examples.to_vec();
    if group_balanced {
        let mut counts = [0usize; 4];
        for ex in &all_examples {
            counts[ex.obs_group.min(3)] += 1;
        }
        let total = all_examples.len().max(1) as f64;
        for ex in &mut all_examples {
            let gc = counts[ex.obs_group.min(3)].max(1) as f64;
            let mult = (total / (4.0 * gc)).sqrt().clamp(0.6, 3.0);
            ex.sample_weight *= mult;
        }
    }

    let mut feat_map = HashMap::new();
    for ex in &all_examples {
        for &(k, _) in &ex.feats {
            if !feat_map.contains_key(&k) {
                let id = feat_map.len() as u32;
                feat_map.insert(k, id);
            }
        }
    }
    for (fa, fb) in invariance_pairs {
        for &(k, _) in fa.iter().chain(fb.iter()) {
            if !feat_map.contains_key(&k) {
                let id = feat_map.len() as u32;
                feat_map.insert(k, id);
            }
        }
    }
    let dim = feat_map.len().max(1);

    let mut w_e = vec![0.0f64; dim];
    let mut b_e = 0.0f64;
    let mut w_t = vec![[0.0f64; 4]; dim];
    let mut b_t = [0.0f64; 4];

    // Shuffled deterministic per-example SGD with L2 regularization (matching optimizer scale of A3_LOGISTIC)
    // plus optional pairwise invariance gradient updates.
    let n_ex = all_examples.len().max(1);
    let eff_epochs = epochs.clamp(18, 32);
    for ep in 0..eff_epochs {
        let step = (lr * 0.25) / (1.0 + 0.08 * ep as f64);
        let decay = 1.0 - step * lambda_r;
        if decay > 0.0 {
            for (we_ref, wt_row) in w_e.iter_mut().zip(w_t.iter_mut()) {
                *we_ref *= decay;
                for w_c in wt_row.iter_mut() {
                    *w_c *= decay;
                }
            }
        }
        for i_step in 0..n_ex {
            let idx = (i_step.wrapping_mul(2654435761) ^ ep.wrapping_mul(40503)) % n_ex;
            let ex = &all_examples[idx];
            let mut ze = b_e;
            let mut zt = b_t;
            for &(k, v) in &ex.feats {
                if let Some(&fid) = feat_map.get(&k) {
                    let fv = v as f64;
                    let fi = fid as usize;
                    ze += w_e[fi] * fv;
                    for c in 0..4 {
                        zt[c] += w_t[fi][c] * fv;
                    }
                }
            }
            let sw = ex.sample_weight;
            if ex.entity_mask > 0.0 {
                let ye = if ex.entity_target { 1.0 } else { 0.0 };
                let (_, ge, _) = binary_log_loss_and_grad(ze, ye).unwrap_or((0.0, 0.0, 0.5));
                let g = step * sw * ex.entity_mask * ge;
                b_e -= g;
                for &(k, v) in &ex.feats {
                    if let Some(&fid) = feat_map.get(&k) {
                        w_e[fid as usize] -= g * (v as f64);
                    }
                }
            }
            if ex.type_mask > 0.0 && ex.type_target < 4 {
                let (probs, _) = stable_log_softmax_4(zt).unwrap_or(([0.25; 4], [0.0; 4]));
                let scale = step * sw * lambda_t * ex.type_mask;
                for c in 0..4 {
                    let tgt = if c == ex.type_target { 1.0 } else { 0.0 };
                    let gt = scale * (probs[c] - tgt);
                    b_t[c] -= gt;
                    for &(k, v) in &ex.feats {
                        if let Some(&fid) = feat_map.get(&k) {
                            w_t[fid as usize][c] -= gt * (v as f64);
                        }
                    }
                }
            }
        }

        if lambda_inv > 0.0 && !invariance_pairs.is_empty() {
            let inv_scale = step * 2.0 * lambda_inv;
            for (fa, fb) in invariance_pairs {
                let mut za = b_e;
                for &(k, v) in fa {
                    if let Some(&fid) = feat_map.get(&k) {
                        za += w_e[fid as usize] * (v as f64);
                    }
                }
                let mut zb = b_e;
                for &(k, v) in fb {
                    if let Some(&fid) = feat_map.get(&k) {
                        zb += w_e[fid as usize] * (v as f64);
                    }
                }
                let qa = stable_sigmoid(za).unwrap_or(0.5);
                let qb = stable_sigmoid(zb).unwrap_or(0.5);
                let diff = qa - qb;
                let ga = inv_scale * diff * qa * (1.0 - qa);
                let gb = -inv_scale * diff * qb * (1.0 - qb);
                b_e -= ga + gb;
                for &(k, v) in fa {
                    if let Some(&fid) = feat_map.get(&k) {
                        w_e[fid as usize] -= ga * (v as f64);
                    }
                }
                for &(k, v) in fb {
                    if let Some(&fid) = feat_map.get(&k) {
                        w_e[fid as usize] -= gb * (v as f64);
                    }
                }
            }
        }
    }
    let _ = factorized_loss_and_grad;

    let mut weights = vec![[0.0f32; NUM_CLASSES]; dim];
    for i in 0..dim {
        weights[i][0] = w_e[i] as f32;
        weights[i][1] = w_t[i][0] as f32;
        weights[i][2] = w_t[i][1] as f32;
        weights[i][3] = w_t[i][2] as f32;
        weights[i][4] = w_t[i][3] as f32;
    }
    let mut model = MultiHeadSparseModel {
        feat_map,
        weights,
        bias: [b_e, b_t[0], b_t[1], b_t[2], b_t[3]],
        flat_weights: Vec::new(),
        ext_cfg,
        lane_mask,
        known_feature_total: dim,
    };
    model.build_flat();
    model
}

/// Extract counterfactual training augmentation examples + invariance pairs cleanly.
pub fn build_counterfactual_examples_and_pairs(
    pairs: &[ContrastPair],
    sys: &RidgeSystem,
    lane_mask: LaneMask,
    ext_cfg: ExtFeatureConfig,
) -> (Vec<MaskedExample>, Vec<InvariancePair>) {
    let mut out = Vec::new();
    let mut inv_pairs = Vec::new();
    let masked_ortho_cfg = ExtFeatureConfig {
        mask_orthography: true,
        ..ext_cfg
    };

    for pair in pairs {
        let mut docs_feats = Vec::new();
        for (doc, exp_ent) in [
            (&pair.doc_a, true),
            (&pair.doc_b, pair.expected_b_is_entity),
        ] {
            let mut v = sys.proposer.vocab.fork();
            let (toks, sents) =
                tokenize_with_policy(&doc.text, &mut v, SentencePolicy::UnicodeClosingQuotes);
            let ctx = DocContext::build(
                &doc.text,
                &toks,
                &sents,
                sys.proposer.vocab.base_len(),
                &sys.idf,
                &sys.proposer.vocab,
            );
            let m = &doc.mentions[0];
            if let Some((ts, te)) = token_bounds_for_mention(&toks, m.start_byte, m.end_byte) {
                let cand = CandidateSpan {
                    start_byte: m.start_byte,
                    end_byte: m.end_byte,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: toks[ts].sentence_id,
                    origin: CandidateOrigin::GoldOracle,
                    pattern_id: u32::MAX,
                };
                let f_full =
                    extract_masked_features(&ctx, &cand, lane_mask, ext_cfg, None, usize::MAX);
                let f_mo = extract_masked_features(
                    &ctx,
                    &cand,
                    lane_mask,
                    masked_ortho_cfg,
                    None,
                    usize::MAX,
                );
                out.push(MaskedExample {
                    feats: f_full.clone(),
                    entity_target: exp_ent,
                    entity_mask: 1.0,
                    type_target: if exp_ent { m.label.index().min(3) } else { 0 },
                    type_mask: if exp_ent { 1.0 } else { 0.0 },
                    obs_group: obs_group_for_span(&doc.text, &cand, None, usize::MAX),
                    obs_mode: 0,
                    sample_weight: 1.0,
                });
                // Orthography-masked augmentation copy teaches invariance to lowercasing without leaking eval!
                out.push(MaskedExample {
                    feats: f_mo,
                    entity_target: exp_ent,
                    entity_mask: 1.0,
                    type_target: if exp_ent { m.label.index().min(3) } else { 0 },
                    type_mask: if exp_ent { 1.0 } else { 0.0 },
                    obs_group: 1,
                    obs_mode: 0,
                    sample_weight: 0.65,
                });
                docs_feats.push(f_full);
            }
        }
        if pair.expected_same_entity_decision && docs_feats.len() == 2 {
            inv_pairs.push((docs_feats[0].clone(), docs_feats[1].clone()));
        }
    }
    (out, inv_pairs)
}

/// Stage M3 Boundary Compatibility State & Local Pairwise Learner (`BC0..BC4`).
#[derive(Clone)]
pub struct PairwiseBoundaryCompat {
    /// Pairwise weights over 7 local relationship features:
    /// `[margin_a - margin_b, a_contains_b, b_contains_a, shares_start, shares_end, len_diff, mutual_support_q]`
    pub w_pair: [f64; 7],
    pub bias: f64,
    pub suppress_threshold: f64,
}

impl Default for PairwiseBoundaryCompat {
    fn default() -> Self {
        Self {
            w_pair: [1.5, -0.8, 0.8, 0.5, 0.5, 0.4, -1.2],
            bias: 0.0,
            suppress_threshold: 0.65,
        }
    }
}

impl PairwiseBoundaryCompat {
    pub fn pair_features(a: &CandidateSpan, qa: f64, b: &CandidateSpan, qb: f64) -> [f64; 7] {
        let a_in_b = (b.start_byte <= a.start_byte
            && a.end_byte <= b.end_byte
            && (a.start_byte, a.end_byte) != (b.start_byte, b.end_byte)) as u8
            as f64;
        let b_in_a = (a.start_byte <= b.start_byte
            && b.end_byte <= a.end_byte
            && (a.start_byte, a.end_byte) != (b.start_byte, b.end_byte)) as u8
            as f64;
        let sh_s = (a.start_byte == b.start_byte) as u8 as f64;
        let sh_e = (a.end_byte == b.end_byte) as u8 as f64;
        let la = (a.tok_end.saturating_sub(a.tok_start)) as f64;
        let lb = (b.tok_end.saturating_sub(b.tok_start)) as f64;
        [
            qa - qb,
            a_in_b,
            b_in_a,
            sh_s,
            sh_e,
            (lb - la) / 6.0,
            qa * qb,
        ]
    }

    pub fn fit_from_docs(
        docs: &[&GaDocMeta],
        sys: &RidgeSystem,
        model: &MultiHeadSparseModel,
        policy: SentencePolicy,
    ) -> (Self, usize) {
        let mut pairs_data: Vec<([f64; 7], bool)> = Vec::new();
        let p6_b02 = sys.p6_thresholds[1].1;
        for meta in docs {
            let doc = &meta.doc;
            let mut v = sys.proposer.vocab.fork();
            let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, policy);
            let ctx = DocContext::build(
                &doc.text,
                &toks,
                &sents,
                sys.proposer.vocab.base_len(),
                &sys.idf,
                &sys.proposer.vocab,
            );
            let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
            let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
            let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
            let lidx = LocalCandidateIndex::build(&spans);
            let q_scores: Vec<f64> = spans
                .iter()
                .enumerate()
                .map(|(i, c)| {
                    stable_sigmoid(model.score_k4_compiled(&ctx, c, Some(&lidx), i)[0])
                        .unwrap_or(0.5)
                })
                .collect();

            let gold_set: BTreeSet<(u32, u32)> = doc
                .mentions
                .iter()
                .filter(|m| m.label.is_entity())
                .map(|m| (m.start_byte, m.end_byte))
                .collect();

            let mut order: Vec<usize> = (0..spans.len()).collect();
            order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
            for pa in 0..order.len() {
                let ia = order[pa];
                for &ib in order.iter().skip(pa + 1) {
                    if spans[ib].start_byte >= spans[ia].end_byte {
                        break;
                    }
                    let a_gold = gold_set.contains(&(spans[ia].start_byte, spans[ia].end_byte));
                    let b_gold = gold_set.contains(&(spans[ib].start_byte, spans[ib].end_byte));
                    // Only label incompatible pairs (`gold` vs `partial/non-gold`); NEVER pit valid nested `gold` vs `gold` as competitors!
                    if a_gold && !b_gold {
                        pairs_data.push((
                            Self::pair_features(&spans[ib], q_scores[ib], &spans[ia], q_scores[ia]),
                            true, // suppress invalid ib in favor of ia!
                        ));
                    } else if b_gold && !a_gold {
                        pairs_data.push((
                            Self::pair_features(&spans[ia], q_scores[ia], &spans[ib], q_scores[ib]),
                            true, // suppress invalid ia in favor of ib!
                        ));
                    } else if a_gold && b_gold {
                        // Valid nested/overlapping pair: NEVER suppress!
                        pairs_data.push((
                            Self::pair_features(&spans[ia], q_scores[ia], &spans[ib], q_scores[ib]),
                            false,
                        ));
                    }
                }
            }
        }

        let mut w = [0.0f64; 7];
        let mut bias = -0.3f64;
        if !pairs_data.is_empty() {
            let pos_cnt = pairs_data.iter().filter(|x| x.1).count().max(1) as f64;
            let neg_cnt = pairs_data.iter().filter(|x| !x.1).count().max(1) as f64;
            for ep in 0..140 {
                let lr = 0.8 / (1.0 + 0.02 * ep as f64);
                let mut gw = [0.0f64; 7];
                let mut gb = 0.0f64;
                for &(ref x, y) in &pairs_data {
                    let mut z = bias;
                    for (j, &xv) in x.iter().enumerate() {
                        z += w[j] * xv;
                    }
                    // Inverse-frequency balance between compatible nested pairs (`false`) & invalid partials (`true`)
                    let wt = if y { 0.5 / pos_cnt } else { 0.5 / neg_cnt };
                    let (_, g, _) = binary_log_loss_and_grad(z, if y { 1.0 } else { 0.0 })
                        .unwrap_or((0.0, 0.0, 0.5));
                    gb += wt * g;
                    for (j, &xv) in x.iter().enumerate() {
                        gw[j] += wt * g * xv;
                    }
                }
                bias -= lr * gb;
                for j in 0..7 {
                    w[j] -= lr * (gw[j] + 0.01 * w[j]);
                }
            }
        }
        (
            Self {
                w_pair: w,
                bias,
                suppress_threshold: 0.65,
            },
            pairs_data.len(),
        )
    }

    pub fn should_suppress_a_for_b(
        &self,
        a: &CandidateSpan,
        qa: f64,
        b: &CandidateSpan,
        qb: f64,
    ) -> bool {
        let x = Self::pair_features(a, qa, b, qb);
        let mut z = self.bias;
        for (j, &xv) in x.iter().enumerate() {
            z += self.w_pair[j] * xv;
        }
        // Only suppress span `a` when pairwise model prefers `b` over `a` AND `b` is strictly stronger (`qb > qa + 0.02`).
        stable_sigmoid(z).unwrap_or(0.0) >= self.suppress_threshold && qb > qa + 0.02
    }
}

/// Calibration Parameters (`CAL1..CAL4`) fit strictly on calibration logits (`Split::Calibration`).
#[derive(Clone, Debug)]
pub struct CalibratedPolicy {
    pub name: String,
    pub scale: f64,
    pub shift: f64,
    pub tau_exist: f64,
    pub tau_type: f64,
    pub min_feature_support_ratio: f64,
    pub group_taus: [f64; 4],
    pub group_counts: [usize; 4],
}

impl Default for CalibratedPolicy {
    fn default() -> Self {
        Self {
            name: "CAL2_PLATT".to_string(),
            scale: 1.0,
            shift: 0.0,
            tau_exist: 0.50,
            tau_type: 0.45,
            min_feature_support_ratio: 0.35,
            group_taus: [0.50; 4],
            group_counts: [0; 4],
        }
    }
}

impl CalibratedPolicy {
    pub fn apply_exist_prob(&self, z_e: f64) -> f64 {
        stable_sigmoid(self.scale * z_e + self.shift).unwrap_or(0.5)
    }

    pub fn decide_disposition(
        &self,
        z_e: f64,
        z_t: [f64; 4],
        known_feats: usize,
        total_feats: usize,
        obs_group: usize,
    ) -> (RecognitionDisposition, f64, f64) {
        let q = self.apply_exist_prob(z_e);
        let tau = if self.group_counts[obs_group.min(3)] >= 20 {
            self.group_taus[obs_group.min(3)]
        } else {
            self.tau_exist
        };
        if q < tau {
            return (RecognitionDisposition::NonEntity, q, 0.0);
        }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let supp_ratio = if total_feats == 0 {
            0.0
        } else {
            known_feats as f64 / total_feats as f64
        };

        // Honest out-of-ontology vs type-unknown separation (never softmax threshold alone!):
        if let Some((best_cls, best_p)) = safe_type_argmax(probs, 1e-6) {
            if supp_ratio < self.min_feature_support_ratio && best_p < 0.72 {
                (RecognitionDisposition::EntityOutOfOntology, q, best_p)
            } else if best_p < self.tau_type {
                (RecognitionDisposition::EntityTypeUnknown, q, best_p)
            } else {
                (RecognitionDisposition::EntityTyped(best_cls), q, best_p)
            }
        } else {
            (RecognitionDisposition::EntityTypeUnknown, q, 0.25)
        }
    }
}

/// Fit Platt calibration (`scale`, `shift`) + optimal `tau_exist` subject to high calibration precision.
pub fn fit_calibration_policy(
    name: &str,
    cal_logits_y_group: &[(f64, bool, usize)],
    fit_platt: bool,
    group_conditioned: bool,
) -> CalibratedPolicy {
    let mut scale = 1.0f64;
    let mut shift = 0.0f64;
    if fit_platt && !cal_logits_y_group.is_empty() {
        let n = cal_logits_y_group.len() as f64;
        for ep in 0..80 {
            let lr = 0.5 / (1.0 + 0.02 * ep as f64);
            let mut gs = 0.0;
            let mut gb = 0.0;
            for &(z, y, _) in cal_logits_y_group {
                let p = stable_sigmoid(scale * z + shift).unwrap_or(0.5);
                let g = p - if y { 1.0 } else { 0.0 };
                gs += (g * z) / n;
                gb += g / n;
            }
            scale = (scale - lr * (gs + 0.01 * (scale - 1.0))).clamp(0.1, 5.0);
            shift = (shift - lr * (gb + 0.01 * shift)).clamp(-6.0, 6.0);
        }
    }

    let select_best_tau = |items: &[(f64, bool)]| -> f64 {
        let mut best_f1 = -1.0f64;
        let mut best_tau = 0.50f64;
        let total_pos = items.iter().filter(|x| x.1).count().max(1) as f64;
        for step in 25..=90 {
            let tau = (step as f64) * 0.01;
            let mut pred = 0usize;
            let mut tp = 0usize;
            for &(z, y) in items {
                let q = stable_sigmoid(scale * z + shift).unwrap_or(0.5);
                if q >= tau {
                    pred += 1;
                    if y {
                        tp += 1;
                    }
                }
            }
            let prec = if pred == 0 {
                0.0
            } else {
                tp as f64 / pred as f64
            };
            let rec = tp as f64 / total_pos;
            // Enforce calibration precision floor >= 0.80 when achievable so we don't pick loose cutoff
            if prec >= 0.80 {
                let f1 = if prec + rec == 0.0 {
                    0.0
                } else {
                    2.0 * prec * rec / (prec + rec)
                };
                if f1 > best_f1 {
                    best_f1 = f1;
                    best_tau = tau;
                }
            }
        }
        best_tau
    };

    let all_pairs: Vec<(f64, bool)> = cal_logits_y_group.iter().map(|&(z, y, _)| (z, y)).collect();
    let global_tau = select_best_tau(&all_pairs);
    let mut group_taus = [global_tau; 4];
    let mut group_counts = [0usize; 4];
    for g in 0..4 {
        let sub: Vec<(f64, bool)> = cal_logits_y_group
            .iter()
            .filter(|&&(_, _, og)| og == g)
            .map(|&(z, y, _)| (z, y))
            .collect();
        group_counts[g] = sub.len();
        if group_conditioned && sub.len() >= 20 {
            group_taus[g] = select_best_tau(&sub);
        }
    }

    CalibratedPolicy {
        name: name.to_string(),
        scale,
        shift,
        tau_exist: global_tau,
        tau_type: 0.45,
        min_feature_support_ratio: 0.35,
        group_taus,
        group_counts,
    }
}

pub fn calibration_metrics(probs_y: &[(f64, bool)]) -> (f64, f64, f64, f64) {
    if probs_y.is_empty() {
        return (0.0, 0.0, 0.0, 0.0);
    }
    let n = probs_y.len() as f64;
    let mut brier = 0.0;
    let mut nll = 0.0;
    let mut bin_sum_p = [0.0f64; 10];
    let mut bin_sum_y = [0.0f64; 10];
    let mut bin_cnt = [0usize; 10];

    for &(p, y) in probs_y {
        let pc = p.clamp(1e-7, 1.0 - 1e-7);
        let yf = if y { 1.0 } else { 0.0 };
        brier += (pc - yf) * (pc - yf);
        nll += -(yf * pc.ln() + (1.0 - yf) * (1.0 - pc).ln());
        let b = ((pc * 10.0).floor() as usize).min(9);
        bin_sum_p[b] += pc;
        bin_sum_y[b] += yf;
        bin_cnt[b] += 1;
    }

    let mut ece = 0.0;
    for b in 0..10 {
        if bin_cnt[b] > 0 {
            let c = bin_cnt[b] as f64;
            ece += (c / n) * ((bin_sum_p[b] / c) - (bin_sum_y[b] / c)).abs();
        }
    }

    // Average Precision (AP)
    let mut sorted = probs_y.to_vec();
    sorted.sort_unstable_by(|a, b| b.0.total_cmp(&a.0));
    let total_pos = sorted.iter().filter(|x| x.1).count().max(1) as f64;
    let mut tp = 0usize;
    let mut ap = 0.0;
    for (idx, &(_, y)) in sorted.iter().enumerate() {
        if y {
            tp += 1;
            ap += (tp as f64 / (idx + 1) as f64) / total_pos;
        }
    }

    (brier / n, nll / n, ece, ap)
}

#[derive(Clone, Debug, Default)]
pub struct EvalStats {
    pub arm: String,
    pub p6_cands_total: usize,
    pub gold_entities: usize,
    pub accessible_entities: usize,
    pub exact_tp: usize,
    pub predicted_entities: usize,
    pub joint_tp: usize,
    pub identifiable_gold: usize,
    pub identifiable_admitted: usize,
    pub identifiable_joint_tp: usize,
    pub lowercase_accessible: usize,
    pub lowercase_admitted: usize,
    pub nested_accessible: usize,
    pub nested_admitted: usize,
    pub novel_gold: usize,
    pub novel_exact_tp: usize,
    pub ooo_gold: usize,
    pub ooo_flagged: usize,
    pub unk_gold: usize,
    pub unk_flagged_unknown: usize,
    pub ne_gold_rejected: usize,
    pub ne_false_admissions: usize,
    pub brier: f64,
    pub nll: f64,
    pub ece: f64,
    pub avg_precision: f64,
}

impl EvalStats {
    pub fn to_json(&self) -> Json {
        let p = if self.predicted_entities == 0 {
            0.0
        } else {
            self.exact_tp as f64 / self.predicted_entities as f64
        };
        let r = if self.gold_entities == 0 {
            0.0
        } else {
            self.exact_tp as f64 / self.gold_entities as f64
        };
        let ef1 = if p + r == 0.0 {
            0.0
        } else {
            2.0 * p * r / (p + r)
        };
        let jp = if self.predicted_entities == 0 {
            0.0
        } else {
            self.joint_tp as f64 / self.predicted_entities as f64
        };
        let jr = if self.gold_entities == 0 {
            0.0
        } else {
            self.joint_tp as f64 / self.gold_entities as f64
        };
        let jf1 = if jp + jr == 0.0 {
            0.0
        } else {
            2.0 * jp * jr / (jp + jr)
        };
        let cond_type_all = if self.exact_tp == 0 {
            0.0
        } else {
            self.joint_tp as f64 / self.exact_tp as f64
        };
        let cond_type_ident = if self.identifiable_admitted == 0 {
            0.0
        } else {
            self.identifiable_joint_tp as f64 / self.identifiable_admitted as f64
        };
        let low_acc_adm = if self.lowercase_accessible == 0 {
            0.0
        } else {
            self.lowercase_admitted as f64 / self.lowercase_accessible as f64
        };
        let nes_acc_adm = if self.nested_accessible == 0 {
            0.0
        } else {
            self.nested_admitted as f64 / self.nested_accessible as f64
        };
        let nov_r = if self.novel_gold == 0 {
            0.0
        } else {
            self.novel_exact_tp as f64 / self.novel_gold as f64
        };

        Json::obj()
            .put("arm", self.arm.as_str())
            .put("p6_candidates", self.p6_cands_total)
            .put("gold_entities", self.gold_entities)
            .put("accessible_entities", self.accessible_entities)
            .put("predicted_entities", self.predicted_entities)
            .put("exact_tp", self.exact_tp)
            .put("joint_tp", self.joint_tp)
            .put("precision_exact", p)
            .put("recall_exact", r)
            .put("exact_span_F1", ef1)
            .put("joint_typed_F1", jf1)
            .put("novel_entity_recall", nov_r)
            .put("cond_typing_all_admitted", cond_type_all)
            .put("cond_typing_identifiable_admitted", cond_type_ident)
            .put("lowercase_accessible", self.lowercase_accessible)
            .put("lowercase_admitted", self.lowercase_admitted)
            .put("lowercase_accessible_admission_rate", low_acc_adm)
            .put("nested_accessible", self.nested_accessible)
            .put("nested_admitted", self.nested_admitted)
            .put("nested_accessible_admission_rate", nes_acc_adm)
            .put("out_of_ontology_flagged", self.ooo_flagged)
            .put("out_of_ontology_total", self.ooo_gold)
            .put("type_unknown_flagged", self.unk_flagged_unknown)
            .put("type_unknown_total", self.unk_gold)
            .put("ne_false_admissions", self.ne_false_admissions)
            .put("brier", self.brier)
            .put("nll", self.nll)
            .put("ece", self.ece)
            .put("avg_precision", self.avg_precision)
    }
}
