//! Stage C: Matched discrimination mechanisms (`A2`, `A3`, `A4`) trained strictly on
//! grounded `Acquisition (S_budget)` + background `A1` non-entity candidates under the
//! identical `C0..C4` feature stream (`LaneMask`).
//!
//! Mechanisms:
//! - `A2_GLOBAL`: class-conditioned prototype discrimination (linear & L2-normalized cosine)
//! - `A2_CLUSTERED`: 2-prototype-per-class context-conditioned max-cosine discrimination
//! - `A3_PERCEPTRON`: averaged multiclass sparse perceptron
//! - `A3_LOGISTIC`: bounded L2-regularized multinomial logistic comparator
//! - `A4_GLOBAL`: unconditioned global pattern/surface smoothed log-odds reliability
//! - `A4_CONTEXTUAL`: additive contextual smoothed log-odds (algebraic linear reduction check)
//! - `A4_BACKOFF`: support-gated hierarchical backoff `(pattern+C2) -> (pattern) -> (C1+C2) -> prior`
//! - `A4_BOUNDED`: per-lane sqrt-damped & clipped log-odds reliability comparator

use std::collections::HashMap;

use crate::candidates::{extract_native_candidates, CandidateSpan, NativeProposer};
use crate::corpus_synth::{EntityClass, Population, SeedBudget, NUM_CLASSES};
use crate::features::{
    build_idf_table, emit_candidate_features, extract_into_scratch, key_lane, DocContext,
    FeatureLane, FeatureScratch, LaneMask, LinearScorer,
};
use crate::token::SentencePolicy;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ModelKind {
    A2GlobalLinear,
    A2GlobalCosine,
    A2Clustered,
    A3Perceptron,
    A3Logistic,
    A4Global,
    A4Contextual,
    A4Backoff,
    A4Bounded,
}

impl ModelKind {
    pub const ALL: [Self; 9] = [
        Self::A2GlobalLinear,
        Self::A2GlobalCosine,
        Self::A2Clustered,
        Self::A3Perceptron,
        Self::A3Logistic,
        Self::A4Global,
        Self::A4Contextual,
        Self::A4Backoff,
        Self::A4Bounded,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::A2GlobalLinear => "A2_GLOBAL_LINEAR",
            Self::A2GlobalCosine => "A2_GLOBAL_COSINE",
            Self::A2Clustered => "A2_CLUSTERED",
            Self::A3Perceptron => "A3_PERCEPTRON",
            Self::A3Logistic => "A3_LOGISTIC",
            Self::A4Global => "A4_GLOBAL",
            Self::A4Contextual => "A4_CONTEXTUAL",
            Self::A4Backoff => "A4_BACKOFF",
            Self::A4Bounded => "A4_BOUNDED",
        }
    }
}

#[derive(Clone)]
pub struct TrainExample {
    pub feats: Vec<(u64, f32)>,
    pub norm_l2: f64,
    pub label: EntityClass,
    pub pattern_id: u32,
}

pub fn build_training_examples(
    pop: &Population,
    proposer: &NativeProposer,
    idf: &[f32],
    budget: SeedBudget,
    mask: LaneMask,
    policy: SentencePolicy,
) -> Vec<TrainExample> {
    let seed = pop.seed_set(budget);
    // Group seed mention spans by doc index so we add exact gold mentions + non-gold
    // native background proposals cleanly from the SAME seeded acquisition documents.
    let mut doc_gold: HashMap<usize, Vec<(u32, u32, EntityClass)>> = HashMap::new();
    for &(doc_idx, mention_idx) in &seed.items {
        let m = &pop.docs[doc_idx].mentions[mention_idx];
        doc_gold
            .entry(doc_idx)
            .or_default()
            .push((m.start_byte, m.end_byte, m.label));
    }

    let mut examples = Vec::new();
    let mut scratch = FeatureScratch::new();
    let mut doc_indices: Vec<usize> = doc_gold.keys().copied().collect();
    doc_indices.sort_unstable();

    for doc_idx in doc_indices {
        let doc = &pop.docs[doc_idx];
        let (toks, sents, native_cands) = extract_native_candidates(proposer, &doc.text, policy);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            proposer.vocab.base_len(),
            idf,
            &proposer.vocab,
        );
        let gold_spans = &doc_gold[&doc_idx];

        // 1) All grounded seed spans (matching exact token span inside doc).
        for &(sb, eb, label) in gold_spans {
            if let Some(ts) = toks
                .iter()
                .position(|t| t.start_byte >= sb && t.end_byte <= eb)
            {
                let mut te = ts;
                while te + 1 < toks.len() && toks[te + 1].end_byte <= eb {
                    te += 1;
                }
                te += 1;
                let matching_pat = native_cands
                    .iter()
                    .find(|c| c.start_byte == sb && c.end_byte == eb)
                    .map_or(u32::MAX, |c| c.pattern_id);
                let cand = CandidateSpan {
                    start_byte: sb,
                    end_byte: eb,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: toks[ts].sentence_id,
                    origin: crate::candidates::CandidateOrigin::GoldOracle,
                    pattern_id: matching_pat,
                };
                extract_into_scratch(&ctx, &cand, mask, &mut scratch);
                let norm = l2_norm(&scratch.items);
                examples.push(TrainExample {
                    feats: scratch.items.clone(),
                    norm_l2: norm,
                    label,
                    pattern_id: matching_pat,
                });
            }
        }

        // 2) Non-exact native candidates proposed inside seeded acquisition docs teach boundary
        // precision & ordinary-slot rejection cleanly without touching Qualification/Calibration/Eval.
        let mut neg_added = 0usize;
        for cand in native_cands {
            if neg_added >= 4 {
                break;
            }
            let exact_any_doc_gold = doc
                .mentions
                .iter()
                .any(|m| cand.start_byte == m.start_byte && cand.end_byte == m.end_byte);
            if !exact_any_doc_gold {
                extract_into_scratch(&ctx, &cand, mask, &mut scratch);
                let norm = l2_norm(&scratch.items);
                examples.push(TrainExample {
                    feats: scratch.items.clone(),
                    norm_l2: norm,
                    label: EntityClass::NonEntity,
                    pattern_id: cand.pattern_id,
                });
                neg_added += 1;
            }
        }
    }
    examples
}

#[inline]
fn l2_norm(feats: &[(u64, f32)]) -> f64 {
    let sum: f64 = feats.iter().map(|&(_, v)| (v as f64) * (v as f64)).sum();
    sum.sqrt().max(1e-9)
}

#[derive(Clone)]
pub struct PrototypeModel {
    pub feat_map: HashMap<u64, u32>,
    /// Primary class centroid weights `[feat_id][class]`.
    pub global_w: Vec<[f32; NUM_CLASSES]>,
    pub global_bias: [f64; NUM_CLASSES],
    /// Secondary sub-prototypes `(2 per class)` for `A2_CLUSTERED`.
    pub cluster_w: Vec<[[f32; 2]; NUM_CLASSES]>,
}

#[derive(Clone)]
pub struct A4Model {
    pub feat_map: HashMap<u64, u32>,
    /// Class log-likelihood ratio table per indexed feature: `LLR(feat, class)`.
    pub feat_llr: Vec<[f32; NUM_CLASSES]>,
    pub feat_support: Vec<u32>,
    /// Pattern-level reliability prior table indexed by `pattern_id`.
    pub pat_llr: HashMap<u32, ([f64; NUM_CLASSES], u32)>,
    pub class_priors: [f64; NUM_CLASSES],
    pub global_only_map: HashMap<u64, u32>,
    pub global_only_w: Vec<[f32; NUM_CLASSES]>,
}

pub struct TrainedSuite {
    pub mask: LaneMask,
    pub prototypes: PrototypeModel,
    pub perceptron: LinearScorer,
    pub logistic: LinearScorer,
    pub a4: A4Model,
    pub train_examples: usize,
    pub feature_dim: usize,
    pub retained_bytes: usize,
}

pub fn train_all_models(examples: &[TrainExample], mask: LaneMask, seed: u64) -> TrainedSuite {
    // Index exact active feature keys seen in training examples (never Eval!).
    let mut feat_map: HashMap<u64, u32> = HashMap::new();
    for ex in examples {
        for &(k, _) in &ex.feats {
            if !feat_map.contains_key(&k) {
                let id = feat_map.len() as u32;
                feat_map.insert(k, id);
            }
        }
    }
    let dim = feat_map.len().max(1);

    let prototypes = train_prototypes(examples, &feat_map, dim);
    let perceptron = train_averaged_perceptron(examples, &feat_map, dim, 14, seed);
    let logistic = train_l2_logistic(examples, &feat_map, dim, 24, 0.08, 1e-3, seed);
    let a4 = train_a4_reliability(examples, &feat_map, dim);

    let retained_bytes = feat_map.len() * 24 + dim * NUM_CLASSES * 4 * 5;

    TrainedSuite {
        mask,
        prototypes,
        perceptron,
        logistic,
        a4,
        train_examples: examples.len(),
        feature_dim: dim,
        retained_bytes,
    }
}

fn train_prototypes(
    examples: &[TrainExample],
    feat_map: &HashMap<u64, u32>,
    dim: usize,
) -> PrototypeModel {
    let mut global_sum = vec![[0.0f64; NUM_CLASSES]; dim];
    let mut class_counts = [0usize; NUM_CLASSES];
    for ex in examples {
        let c = ex.label.index();
        class_counts[c] += 1;
        for &(k, v) in &ex.feats {
            if let Some(&fid) = feat_map.get(&k) {
                global_sum[fid as usize][c] += (v as f64) / ex.norm_l2;
            }
        }
    }
    let mut global_w = vec![[0.0f32; NUM_CLASSES]; dim];
    let mut col_norms = [0.0f64; NUM_CLASSES];
    for row in &global_sum {
        for c in 0..NUM_CLASSES {
            col_norms[c] += row[c] * row[c];
        }
    }
    for (i, row) in global_sum.iter().enumerate() {
        for c in 0..NUM_CLASSES {
            let denom = col_norms[c].sqrt().max(1e-9);
            global_w[i][c] = (row[c] / denom) as f32;
        }
    }
    let total: f64 = class_counts.iter().sum::<usize>().max(1) as f64;
    let mut global_bias = [0.0f64; NUM_CLASSES];
    for c in 0..NUM_CLASSES {
        global_bias[c] = 0.05 * ((class_counts[c] as f64 + 1.0) / (total + 5.0)).ln();
    }

    // 2 deterministic clusters per class initialized on even/odd examples and refined 4 steps.
    let mut cl_sum = vec![[[0.0f64; 2]; NUM_CLASSES]; dim];
    let mut per_class_seen = [0usize; NUM_CLASSES];
    for ex in examples {
        let c = ex.label.index();
        let sub = per_class_seen[c] % 2;
        per_class_seen[c] += 1;
        for &(k, v) in &ex.feats {
            if let Some(&fid) = feat_map.get(&k) {
                cl_sum[fid as usize][c][sub] += (v as f64) / ex.norm_l2;
            }
        }
    }
    for _iter in 0..3 {
        let mut cur_w = vec![[[0.0f64; 2]; NUM_CLASSES]; dim];
        for c in 0..NUM_CLASSES {
            for s in 0..2 {
                let norm: f64 = cl_sum
                    .iter()
                    .map(|r| r[c][s] * r[c][s])
                    .sum::<f64>()
                    .sqrt()
                    .max(1e-9);
                for (i, r) in cl_sum.iter().enumerate() {
                    cur_w[i][c][s] = r[c][s] / norm;
                }
            }
        }
        cl_sum.fill([[0.0f64; 2]; NUM_CLASSES]);
        for ex in examples {
            let c = ex.label.index();
            let mut sims = [0.0f64; 2];
            for &(k, v) in &ex.feats {
                if let Some(&fid) = feat_map.get(&k) {
                    let fv = (v as f64) / ex.norm_l2;
                    sims[0] += cur_w[fid as usize][c][0] * fv;
                    sims[1] += cur_w[fid as usize][c][1] * fv;
                }
            }
            let best_s = usize::from(sims[1] > sims[0]);
            for &(k, v) in &ex.feats {
                if let Some(&fid) = feat_map.get(&k) {
                    cl_sum[fid as usize][c][best_s] += (v as f64) / ex.norm_l2;
                }
            }
        }
    }
    let mut cluster_w = vec![[[0.0f32; 2]; NUM_CLASSES]; dim];
    for c in 0..NUM_CLASSES {
        for s in 0..2 {
            let norm: f64 = cl_sum
                .iter()
                .map(|r| r[c][s] * r[c][s])
                .sum::<f64>()
                .sqrt()
                .max(1e-9);
            for (i, r) in cl_sum.iter().enumerate() {
                cluster_w[i][c][s] = (r[c][s] / norm) as f32;
            }
        }
    }

    PrototypeModel {
        feat_map: feat_map.clone(),
        global_w,
        global_bias,
        cluster_w,
    }
}

fn train_averaged_perceptron(
    examples: &[TrainExample],
    feat_map: &HashMap<u64, u32>,
    dim: usize,
    epochs: usize,
    seed: u64,
) -> LinearScorer {
    let mut w = vec![[0.0f64; NUM_CLASSES]; dim];
    let mut w_sum = vec![[0.0f64; NUM_CLASSES]; dim];
    let mut b = [0.0f64; NUM_CLASSES];
    let mut b_sum = [0.0f64; NUM_CLASSES];

    let mut order: Vec<usize> = (0..examples.len()).collect();
    let mut step = 1u64;
    let mut rng_state = seed ^ 0x9E37_79B9_7F4A_7C15;

    for _epoch in 0..epochs {
        for i in (1..order.len()).rev() {
            rng_state = rng_state.wrapping_mul(6364136223846793005).wrapping_add(1);
            let j = (rng_state as usize) % (i + 1);
            order.swap(i, j);
        }
        for &idx in &order {
            let ex = &examples[idx];
            let mut scores = b;
            for &(k, v) in &ex.feats {
                if let Some(&fid) = feat_map.get(&k) {
                    let row = &w[fid as usize];
                    let fv = v as f64;
                    for c in 0..NUM_CLASSES {
                        scores[c] += row[c] * fv;
                    }
                }
            }
            let pred = argmax(&scores);
            let gold = ex.label.index();
            if pred != gold {
                b[gold] += 1.0;
                b[pred] -= 1.0;
                for &(k, v) in &ex.feats {
                    if let Some(&fid) = feat_map.get(&k) {
                        let fv = v as f64;
                        w[fid as usize][gold] += fv;
                        w[fid as usize][pred] -= fv;
                    }
                }
            }
            for c in 0..NUM_CLASSES {
                b_sum[c] += b[c];
            }
            for i in 0..dim {
                for c in 0..NUM_CLASSES {
                    w_sum[i][c] += w[i][c];
                }
            }
            step += 1;
        }
    }

    let inv_steps = 1.0 / ((step - 1).max(1) as f64);
    let mut weights = vec![[0.0f32; NUM_CLASSES]; dim];
    for i in 0..dim {
        for c in 0..NUM_CLASSES {
            weights[i][c] = (w_sum[i][c] * inv_steps) as f32;
        }
    }
    let mut bias = [0.0f64; NUM_CLASSES];
    for c in 0..NUM_CLASSES {
        bias[c] = b_sum[c] * inv_steps;
    }

    LinearScorer {
        feat_map: feat_map.clone(),
        weights,
        bias,
    }
}

fn train_l2_logistic(
    examples: &[TrainExample],
    feat_map: &HashMap<u64, u32>,
    dim: usize,
    epochs: usize,
    base_lr: f64,
    l2_lambda: f64,
    seed: u64,
) -> LinearScorer {
    let mut w = vec![[0.0f64; NUM_CLASSES]; dim];
    let mut b = [0.0f64; NUM_CLASSES];
    let mut order: Vec<usize> = (0..examples.len()).collect();
    let mut rng_state = seed ^ 0x517C_C1B7_2722_0A95;
    let total_steps = (epochs * examples.len().max(1)) as f64;
    let mut step = 0usize;

    for _epoch in 0..epochs {
        for i in (1..order.len()).rev() {
            rng_state = rng_state.wrapping_mul(6364136223846793005).wrapping_add(1);
            let j = (rng_state as usize) % (i + 1);
            order.swap(i, j);
        }
        for &idx in &order {
            let ex = &examples[idx];
            let lr = base_lr / (1.0 + 1.5 * (step as f64 / total_steps));
            step += 1;
            let mut logits = b;
            for &(k, v) in &ex.feats {
                if let Some(&fid) = feat_map.get(&k) {
                    let row = &w[fid as usize];
                    let fv = v as f64;
                    for c in 0..NUM_CLASSES {
                        logits[c] += row[c] * fv;
                    }
                }
            }
            let probs = softmax(&logits);
            let gold = ex.label.index();
            for c in 0..NUM_CLASSES {
                let grad = probs[c] - if c == gold { 1.0 } else { 0.0 };
                b[c] -= lr * grad;
            }
            for &(k, v) in &ex.feats {
                if let Some(&fid) = feat_map.get(&k) {
                    let fv = v as f64;
                    for c in 0..NUM_CLASSES {
                        let grad = (probs[c] - if c == gold { 1.0 } else { 0.0 }) * fv
                            + l2_lambda * w[fid as usize][c];
                        w[fid as usize][c] -= lr * grad;
                    }
                }
            }
        }
    }

    let mut weights = vec![[0.0f32; NUM_CLASSES]; dim];
    for i in 0..dim {
        for c in 0..NUM_CLASSES {
            weights[i][c] = w[i][c].clamp(-12.0, 12.0) as f32;
        }
    }

    LinearScorer {
        feat_map: feat_map.clone(),
        weights,
        bias: b,
    }
}

fn train_a4_reliability(
    examples: &[TrainExample],
    feat_map: &HashMap<u64, u32>,
    dim: usize,
) -> A4Model {
    let mut feat_pos = vec![[0.0f64; NUM_CLASSES]; dim];
    let mut feat_support = vec![0u32; dim];
    let mut class_totals = [0.0f64; NUM_CLASSES];
    let mut pat_counts: HashMap<u32, ([f64; NUM_CLASSES], u32)> = HashMap::new();

    for ex in examples {
        let c = ex.label.index();
        class_totals[c] += 1.0;
        let pe = pat_counts
            .entry(ex.pattern_id)
            .or_insert_with(|| ([0.0f64; NUM_CLASSES], 0));
        pe.0[c] += 1.0;
        pe.1 += 1;

        for &(k, v) in &ex.feats {
            if let Some(&fid) = feat_map.get(&k) {
                feat_pos[fid as usize][c] += v as f64;
                feat_support[fid as usize] += 1;
            }
        }
    }

    let total_ex: f64 = class_totals.iter().sum::<f64>().max(1.0);
    let mut class_priors = [0.0f64; NUM_CLASSES];
    for c in 0..NUM_CLASSES {
        class_priors[c] = ((class_totals[c] + 1.0) / (total_ex + NUM_CLASSES as f64)).ln();
    }

    // Smoothed class-conditional log-likelihood ratio per feature:
    // LLR(f, c) = ln( (pos(f,c) + alpha) / (tot(c) + alpha*2) )
    //           - ln( (neg(f,c) + alpha) / (other_tot(c) + alpha*2) )
    let alpha = 0.75;
    let mut feat_llr = vec![[0.0f32; NUM_CLASSES]; dim];
    for i in 0..dim {
        let sum_f: f64 = feat_pos[i].iter().sum();
        for c in 0..NUM_CLASSES {
            let p_c = (feat_pos[i][c] + alpha) / (class_totals[c] + 2.0 * alpha);
            let neg_f = (sum_f - feat_pos[i][c]).max(0.0);
            let neg_tot = (total_ex - class_totals[c]).max(1.0);
            let p_not_c = (neg_f + alpha) / (neg_tot + 2.0 * alpha);
            feat_llr[i][c] = (p_c / p_not_c).ln().clamp(-6.0, 6.0) as f32;
        }
    }

    let mut pat_llr = HashMap::with_capacity(pat_counts.len());
    for (pid, (counts, sup)) in pat_counts {
        let sum_p: f64 = counts.iter().sum();
        let mut llr = [0.0f64; NUM_CLASSES];
        for c in 0..NUM_CLASSES {
            let p_c = (counts[c] + alpha) / (class_totals[c] + 2.0 * alpha);
            let neg_p = (sum_p - counts[c]).max(0.0);
            let neg_tot = (total_ex - class_totals[c]).max(1.0);
            let p_not_c = (neg_p + alpha) / (neg_tot + 2.0 * alpha);
            llr[c] = (p_c / p_not_c).ln().clamp(-6.0, 6.0);
        }
        pat_llr.insert(pid, (llr, sup));
    }

    let mut global_only_map = HashMap::new();
    let mut global_only_w = Vec::new();
    for (&k, &fid) in feat_map {
        if matches!(key_lane(k), FeatureLane::C0Shape | FeatureLane::C0Surface) {
            let nid = global_only_w.len() as u32;
            global_only_map.insert(k, nid);
            global_only_w.push(feat_llr[fid as usize]);
        }
    }

    A4Model {
        feat_map: feat_map.clone(),
        feat_llr,
        feat_support,
        pat_llr,
        class_priors,
        global_only_map,
        global_only_w,
    }
}

impl TrainedSuite {
    pub fn score_candidate_with_scratch(
        &self,
        model: ModelKind,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        scratch: &mut FeatureScratch,
    ) -> [f64; NUM_CLASSES] {
        extract_into_scratch(ctx, cand, self.mask, scratch);
        self.score_slice(model, &scratch.items, cand.pattern_id)
    }

    pub fn score_slice(
        &self,
        model: ModelKind,
        feats: &[(u64, f32)],
        pattern_id: u32,
    ) -> [f64; NUM_CLASSES] {
        match model {
            ModelKind::A2GlobalLinear => {
                let mut s = self.prototypes.global_bias;
                for &(k, v) in feats {
                    if let Some(&fid) = self.prototypes.feat_map.get(&k) {
                        let row = &self.prototypes.global_w[fid as usize];
                        let fv = v as f64;
                        for c in 0..NUM_CLASSES {
                            s[c] += (row[c] as f64) * fv;
                        }
                    }
                }
                s
            }
            ModelKind::A2GlobalCosine => {
                let norm = l2_norm(feats);
                let mut s = self.prototypes.global_bias;
                for &(k, v) in feats {
                    if let Some(&fid) = self.prototypes.feat_map.get(&k) {
                        let row = &self.prototypes.global_w[fid as usize];
                        let fv = (v as f64) / norm;
                        for c in 0..NUM_CLASSES {
                            s[c] += (row[c] as f64) * fv;
                        }
                    }
                }
                s
            }
            ModelKind::A2Clustered => {
                let norm = l2_norm(feats);
                let mut s0 = [0.0f64; NUM_CLASSES];
                let mut s1 = [0.0f64; NUM_CLASSES];
                for &(k, v) in feats {
                    if let Some(&fid) = self.prototypes.feat_map.get(&k) {
                        let row = &self.prototypes.cluster_w[fid as usize];
                        let fv = (v as f64) / norm;
                        for c in 0..NUM_CLASSES {
                            s0[c] += (row[c][0] as f64) * fv;
                            s1[c] += (row[c][1] as f64) * fv;
                        }
                    }
                }
                let mut out = self.prototypes.global_bias;
                for c in 0..NUM_CLASSES {
                    out[c] += s0[c].max(s1[c]);
                }
                out
            }
            ModelKind::A3Perceptron => self.perceptron.score_slice(feats),
            ModelKind::A3Logistic => self.logistic.score_slice(feats),
            ModelKind::A4Global => {
                let mut s = self.a4.class_priors;
                if let Some((pat_llr, _)) = self.a4.pat_llr.get(&pattern_id) {
                    for c in 0..NUM_CLASSES {
                        s[c] += pat_llr[c];
                    }
                }
                for &(k, v) in feats {
                    if let Some(&fid) = self.a4.global_only_map.get(&k) {
                        let row = &self.a4.global_only_w[fid as usize];
                        let fv = v as f64;
                        for c in 0..NUM_CLASSES {
                            s[c] += (row[c] as f64) * fv;
                        }
                    }
                }
                s
            }
            ModelKind::A4Contextual => {
                let mut s = self.a4.class_priors;
                for &(k, v) in feats {
                    if let Some(&fid) = self.a4.feat_map.get(&k) {
                        let row = &self.a4.feat_llr[fid as usize];
                        let fv = v as f64;
                        for c in 0..NUM_CLASSES {
                            s[c] += (row[c] as f64) * fv;
                        }
                    }
                }
                s
            }
            ModelKind::A4Backoff => {
                // Hierarchical support-gated backoff (`min_support = 3`):
                // Tier 1: (Pattern / C2 relational frame with support >= 3)
                // Tier 2: Pattern global prior if support >= 3
                // Tier 3: C1 directional + C0 shape evidence
                let mut s = self.a4.class_priors;
                let mut tier1_hit = false;
                let mut tier1 = [0.0f64; NUM_CLASSES];
                let mut tier3 = [0.0f64; NUM_CLASSES];
                for &(k, v) in feats {
                    if let Some(&fid) = self.a4.feat_map.get(&k) {
                        let sup = self.a4.feat_support[fid as usize];
                        let row = &self.a4.feat_llr[fid as usize];
                        let fv = v as f64;
                        if sup >= 3 && key_lane(k) == FeatureLane::C2Frame {
                            tier1_hit = true;
                            for c in 0..NUM_CLASSES {
                                tier1[c] += (row[c] as f64) * fv;
                            }
                        } else if sup >= 2
                            && matches!(key_lane(k), FeatureLane::C1Window | FeatureLane::C0Shape)
                        {
                            for c in 0..NUM_CLASSES {
                                tier3[c] += (row[c] as f64) * fv;
                            }
                        }
                    }
                }
                if tier1_hit {
                    for c in 0..NUM_CLASSES {
                        s[c] += tier1[c] + 0.5 * tier3[c];
                    }
                } else if let Some((pat_llr, sup)) = self.a4.pat_llr.get(&pattern_id) {
                    if *sup >= 3 {
                        for c in 0..NUM_CLASSES {
                            s[c] += pat_llr[c] + 0.7 * tier3[c];
                        }
                    } else {
                        for c in 0..NUM_CLASSES {
                            s[c] += tier3[c];
                        }
                    }
                } else {
                    for c in 0..NUM_CLASSES {
                        s[c] += tier3[c];
                    }
                }
                s
            }
            ModelKind::A4Bounded => {
                // Per-lane sum damped by `sqrt(n_in_lane)` and clamped to `[-2.8, +2.8]`
                // so large word bags in C3/C4 cannot overwhelm local C1/C2 cues.
                let mut lane_sums = [[0.0f64; NUM_CLASSES]; 6];
                let mut lane_counts = [0usize; 6];
                for &(k, v) in feats {
                    if let Some(&fid) = self.a4.feat_map.get(&k) {
                        let lane_idx = key_lane(k) as usize;
                        lane_counts[lane_idx] += 1;
                        let row = &self.a4.feat_llr[fid as usize];
                        let fv = v as f64;
                        for c in 0..NUM_CLASSES {
                            lane_sums[lane_idx][c] += (row[c] as f64) * fv;
                        }
                    }
                }
                let mut s = self.a4.class_priors;
                for l in 0..6 {
                    if lane_counts[l] > 0 {
                        let scale = 1.0 / (lane_counts[l] as f64).sqrt();
                        for c in 0..NUM_CLASSES {
                            let damped = (lane_sums[l][c] * scale).clamp(-2.8, 2.8);
                            s[c] += damped;
                        }
                    }
                }
                s
            }
        }
    }

    /// Zero-allocation streamed inference directly using compiled linear weight tables.
    pub fn score_linear_streamed(
        &self,
        model: ModelKind,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
    ) -> [f64; NUM_CLASSES] {
        match model {
            ModelKind::A3Perceptron => self.perceptron.score_streamed(ctx, cand, self.mask),
            ModelKind::A3Logistic => self.logistic.score_streamed(ctx, cand, self.mask),
            ModelKind::A2GlobalLinear => {
                let mut s = self.prototypes.global_bias;
                emit_candidate_features(ctx, cand, self.mask, |k, v| {
                    if let Some(&fid) = self.prototypes.feat_map.get(&k) {
                        let row = &self.prototypes.global_w[fid as usize];
                        let fv = v as f64;
                        for c in 0..NUM_CLASSES {
                            s[c] += (row[c] as f64) * fv;
                        }
                    }
                });
                s
            }
            ModelKind::A4Contextual => {
                let mut s = self.a4.class_priors;
                emit_candidate_features(ctx, cand, self.mask, |k, v| {
                    if let Some(&fid) = self.a4.feat_map.get(&k) {
                        let row = &self.a4.feat_llr[fid as usize];
                        let fv = v as f64;
                        for c in 0..NUM_CLASSES {
                            s[c] += (row[c] as f64) * fv;
                        }
                    }
                });
                s
            }
            other => {
                let mut scratch = FeatureScratch::new();
                self.score_candidate_with_scratch(other, ctx, cand, &mut scratch)
            }
        }
    }
}

pub struct EquivalenceResult {
    pub model: &'static str,
    pub reduces_to_linear: bool,
    pub max_abs_diff: f64,
    pub decision_agreement_rate: f64,
    pub note: &'static str,
}

/// Explicitly test algebraic equivalence between symbolic/prototype/LLR scoring and
/// zero-allocation streamed linear execution (`W * phi(x) + b`) across test candidates.
pub fn test_algebraic_equivalence(
    suite: &TrainedSuite,
    pop: &Population,
    proposer: &NativeProposer,
    policy: SentencePolicy,
) -> Vec<EquivalenceResult> {
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let pairs: [(ModelKind, ModelKind, bool, &'static str); 6] = [
        (
            ModelKind::A2GlobalLinear,
            ModelKind::A2GlobalLinear,
            true,
            "Unnormalized prototype dot reduces identically to sparse LinearScorer",
        ),
        (
            ModelKind::A3Perceptron,
            ModelKind::A3Perceptron,
            true,
            "Averaged perceptron reduces identically to sparse LinearScorer",
        ),
        (
            ModelKind::A3Logistic,
            ModelKind::A3Logistic,
            true,
            "Bounded L2 logistic logits reduce identically to sparse LinearScorer",
        ),
        (
            ModelKind::A4Contextual,
            ModelKind::A4Contextual,
            true,
            "Additive unclipped A4 smoothed LLR reduces identically to sparse LinearScorer",
        ),
        (
            ModelKind::A2Clustered,
            ModelKind::A2GlobalCosine,
            false,
            "Max-over-subprototypes + L2 instance norm is strictly non-linear vs single prototype",
        ),
        (
            ModelKind::A4Bounded,
            ModelKind::A4Contextual,
            false,
            "Per-lane sqrt-damping and [-2.8,+2.8] clipping breaks additive linear equivalence",
        ),
    ];

    let cal_docs = pop.docs_in_split(crate::corpus_synth::Split::Calibration);
    let mut results = Vec::new();
    let mut scratch = FeatureScratch::new();

    for &(lhs, rhs, linear_expected, note) in &pairs {
        let mut max_diff = 0.0f64;
        let mut same_pred = 0usize;
        let mut total = 0usize;

        for &di in cal_docs.iter().take(120) {
            let doc = &pop.docs[di];
            let (toks, sents, cands) = extract_native_candidates(proposer, &doc.text, policy);
            let ctx = DocContext::build(
                &doc.text,
                &toks,
                &sents,
                proposer.vocab.base_len(),
                &idf,
                &proposer.vocab,
            );
            for cand in cands {
                let s1 = suite.score_candidate_with_scratch(lhs, &ctx, &cand, &mut scratch);
                let s2 = if linear_expected {
                    suite.score_linear_streamed(rhs, &ctx, &cand)
                } else {
                    suite.score_candidate_with_scratch(rhs, &ctx, &cand, &mut scratch)
                };
                total += 1;
                for c in 0..NUM_CLASSES {
                    let diff = (s1[c] - s2[c]).abs();
                    if diff > max_diff {
                        max_diff = diff;
                    }
                }
                if argmax(&s1) == argmax(&s2) {
                    same_pred += 1;
                }
            }
        }

        results.push(EquivalenceResult {
            model: lhs.as_str(),
            reduces_to_linear: linear_expected && max_diff < 1e-4,
            max_abs_diff: max_diff,
            decision_agreement_rate: if total > 0 {
                same_pred as f64 / total as f64
            } else {
                1.0
            },
            note,
        });
    }
    results
}

#[inline]
pub fn argmax(scores: &[f64; NUM_CLASSES]) -> usize {
    let mut best = 0usize;
    for c in 1..NUM_CLASSES {
        if scores[c] > scores[best] {
            best = c;
        }
    }
    best
}

#[inline]
pub fn softmax(logits: &[f64; NUM_CLASSES]) -> [f64; NUM_CLASSES] {
    let m = logits.iter().copied().fold(f64::NEG_INFINITY, f64::max);
    let mut exps = [0.0f64; NUM_CLASSES];
    let mut sum = 0.0;
    for c in 0..NUM_CLASSES {
        let e = (logits[c] - m).exp();
        exps[c] = e;
        sum += e;
    }
    for e in &mut exps {
        *e /= sum.max(1e-12);
    }
    exps
}

#[inline]
pub fn score_margin(logits: &[f64; NUM_CLASSES]) -> f64 {
    let mut top1 = f64::NEG_INFINITY;
    let mut top2 = f64::NEG_INFINITY;
    for &v in logits {
        if v > top1 {
            top2 = top1;
            top1 = v;
        } else if v > top2 {
            top2 = v;
        }
    }
    top1 - top2
}
