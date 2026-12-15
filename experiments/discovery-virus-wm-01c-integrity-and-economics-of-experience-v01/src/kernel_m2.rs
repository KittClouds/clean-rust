//! Stage M2: Unified 5-Channel Sparse Multi-Head Execution Kernel (`K0..K4`) & Math Verification.
//!
//! Channel layout `[5]`:
//! - channel `[0]`: binary exact-mention admission logit `z_e = w_e^T x + b_e` -> `q(x) = sigma(z_e)`
//! - channels `[1..5]`: 4 conditional type logits `z_t = W_t x + b_t` -> `r_k(x) = softmax_4(z_t)`
//!
//! Physical execution matches the 5-channel accumulator width of the parent multiclass `LinearScorer`
//! (`1 + 4 = 5`), allowing zero-allocation single-traversal streamed inference (`K3`) and flat
//! compiled coefficients (`K4`), verified for numerical & decision parity against the independent
//! scalar `f64` reference (`K0`).

use std::collections::HashMap;

use crate::candidates::CandidateSpan;
use crate::corpus_synth::{EntityClass, NUM_CLASSES};
use crate::features::{DocContext, FeatureScratch, LaneMask};
use crate::features_m4::{
    emit_c5_boundary_features, emit_extended_features, ExtFeatureConfig, LocalCandidateIndex,
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RecognitionDisposition {
    EntityTyped(EntityClass),
    EntityTypeUnknown,
    EntityOutOfOntology,
    EntityTypeUnsupported,
    EntityAdmissionUnresolved,
    NonEntity,
}

impl RecognitionDisposition {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::EntityTyped(EntityClass::Person) => "ENTITY_TYPED:PERSON",
            Self::EntityTyped(EntityClass::Org) => "ENTITY_TYPED:ORG",
            Self::EntityTyped(EntityClass::Place) => "ENTITY_TYPED:PLACE",
            Self::EntityTyped(EntityClass::NamedArtifact) => "ENTITY_TYPED:NAMED_ARTIFACT",
            Self::EntityTyped(EntityClass::NonEntity) => "ENTITY_TYPE_UNSUPPORTED",
            Self::EntityTypeUnknown => "ENTITY_TYPE_UNKNOWN",
            Self::EntityOutOfOntology => "ENTITY_OUT_OF_ONTOLOGY",
            Self::EntityTypeUnsupported => "ENTITY_TYPE_UNSUPPORTED",
            Self::EntityAdmissionUnresolved => "ENTITY_ADMISSION_UNRESOLVED",
            Self::NonEntity => "NON_ENTITY",
        }
    }

    pub fn is_admitted_entity(self) -> bool {
        !matches!(self, Self::NonEntity | Self::EntityAdmissionUnresolved)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum KernelVariant {
    K0ScalarRef,
    K1Materialized,
    K2SharedScratch,
    K3StreamedMultiHead,
    K4CompiledFlat,
}

impl KernelVariant {
    pub const ALL: [Self; 5] = [
        Self::K0ScalarRef,
        Self::K1Materialized,
        Self::K2SharedScratch,
        Self::K3StreamedMultiHead,
        Self::K4CompiledFlat,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::K0ScalarRef => "K0_SCALAR_REF",
            Self::K1Materialized => "K1_MATERIALIZED",
            Self::K2SharedScratch => "K2_SHARED_SCRATCH",
            Self::K3StreamedMultiHead => "K3_STREAMED_MULTI_HEAD",
            Self::K4CompiledFlat => "K4_COMPILED_FLAT",
        }
    }
}

#[inline]
pub fn stable_sigmoid(z: f64) -> Result<f64, &'static str> {
    if !z.is_finite() {
        return Err("non-finite logit in stable_sigmoid");
    }
    if z >= 0.0 {
        let ez = (-z).exp();
        Ok(1.0 / (1.0 + ez))
    } else {
        let ez = z.exp();
        Ok(ez / (1.0 + ez))
    }
}

#[inline]
pub fn binary_log_loss_and_grad(z: f64, y_e: f64) -> Result<(f64, f64, f64), &'static str> {
    if !z.is_finite() || !y_e.is_finite() {
        return Err("non-finite input in binary_log_loss");
    }
    let p = stable_sigmoid(z)?;
    // Numerically stable softplus(z) - y*z: max(z, 0) + ln(1 + exp(-|z|)) - y*z
    let loss = z.max(0.0) + (-z.abs()).exp().ln_1p() - y_e * z;
    let grad = p - y_e;
    Ok((loss, grad, p))
}

#[inline]
pub fn stable_log_softmax_4(logits: [f64; 4]) -> Result<([f64; 4], [f64; 4]), &'static str> {
    let mut max_l = f64::NEG_INFINITY;
    for &v in &logits {
        if !v.is_finite() {
            return Err("non-finite logit in stable_log_softmax_4");
        }
        if v > max_l {
            max_l = v;
        }
    }
    let mut sum_exp = 0.0f64;
    let mut exps = [0.0f64; 4];
    for (i, &v) in logits.iter().enumerate() {
        let e = (v - max_l).exp();
        exps[i] = e;
        sum_exp += e;
    }
    let log_z = max_l + sum_exp.ln();
    let mut log_p = [0.0f64; 4];
    let mut probs = [0.0f64; 4];
    for i in 0..4 {
        log_p[i] = logits[i] - log_z;
        probs[i] = exps[i] / sum_exp;
    }
    Ok((probs, log_p))
}

/// Safe type argmax that explicitly returns `None` when the top two logits are tied within `eps`,
/// preventing silent arbitrary class assignment (`NC12` hardened).
pub fn safe_type_argmax(type_probs: [f64; 4], tie_eps: f64) -> Option<(EntityClass, f64)> {
    let mut best_idx = 0usize;
    let mut second_idx = 1usize;
    if type_probs[1] > type_probs[0] {
        best_idx = 1;
        second_idx = 0;
    }
    for i in 2..4 {
        if type_probs[i] > type_probs[best_idx] {
            second_idx = best_idx;
            best_idx = i;
        } else if type_probs[i] > type_probs[second_idx] {
            second_idx = i;
        }
    }
    if (type_probs[best_idx] - type_probs[second_idx]).abs() <= tie_eps {
        return None;
    }
    Some((EntityClass::from_index(best_idx), type_probs[best_idx]))
}

#[derive(Clone, Debug)]
pub struct MaskedExample {
    pub feats: Vec<(u64, f32)>,
    /// True binary entity admission supervision target (`true` => valid exact mention, `false` => negative).
    pub entity_target: bool,
    /// `1.0` when admission supervision is valid; `0.0` masks out existence gradient strictly.
    pub entity_mask: f64,
    /// Supported ontology target class (`0..4`). Ignored when `type_mask == 0.0`.
    pub type_target: usize,
    /// `1.0` when conditional supported-type supervision is valid; `0.0` masks out typing gradient.
    pub type_mask: f64,
    /// Optional observable structural group id (e.g. lowercase vs title vs nested) for `M4`.
    pub obs_group: usize,
    /// Optional observable structural mode id for `M5_SHARED_LOCAL`.
    pub obs_mode: usize,
    /// Sample weight (e.g. group balancing or counterfactual scaling).
    pub sample_weight: f64,
}

#[derive(Clone)]
pub struct MultiHeadSparseModel {
    pub feat_map: HashMap<u64, u32>,
    /// `[feat_id][channel]`: channel `0` = binary admission `w_e`, channels `1..5` = 4-way type `W_t`.
    pub weights: Vec<[f32; NUM_CLASSES]>,
    pub bias: [f64; NUM_CLASSES],
    /// Contiguous flat representation for `K4CompiledFlat` (`weights.len() * 5`).
    pub flat_weights: Vec<f32>,
    pub ext_cfg: ExtFeatureConfig,
    pub lane_mask: LaneMask,
    /// Feature IDF/training coverage statistics for out-of-ontology support estimation.
    pub known_feature_total: usize,
}

impl MultiHeadSparseModel {
    pub fn build_flat(&mut self) {
        self.flat_weights.clear();
        self.flat_weights.reserve(self.weights.len() * NUM_CLASSES);
        for row in &self.weights {
            self.flat_weights.extend_from_slice(row);
        }
        self.known_feature_total = self.feat_map.len();
    }

    pub fn retained_bytes(&self) -> usize {
        self.feat_map.len() * 24 + self.weights.len() * NUM_CLASSES * 4 + 40
    }

    /// Independent exact scalar `f64` reference (`K0`) over an explicit slice.
    pub fn score_k0_scalar_ref(
        &self,
        feats: &[(u64, f32)],
    ) -> Result<[f64; NUM_CLASSES], &'static str> {
        let mut s = self.bias;
        for &(k, v) in feats {
            let fv = v as f64;
            if !fv.is_finite() {
                return Err("non-finite feature value");
            }
            if let Some(&fid) = self.feat_map.get(&k) {
                let row = &self.weights[fid as usize];
                for c in 0..NUM_CLASSES {
                    let w = row[c] as f64;
                    if !w.is_finite() {
                        return Err("non-finite weight");
                    }
                    s[c] += w * fv;
                }
            }
        }
        Ok(s)
    }

    /// Zero-allocation streamed single-traversal multi-head scoring (`K3`) matching `K0`.
    pub fn score_k3_streamed(
        &self,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        local_idx: Option<&LocalCandidateIndex>,
        cand_idx: usize,
    ) -> [f64; NUM_CLASSES] {
        let mut s = self.bias;
        let mut accum = |k: u64, v: f32| {
            if let Some(&fid) = self.feat_map.get(&k) {
                let row = &self.weights[fid as usize];
                let fv = v as f64;
                s[0] += (row[0] as f64) * fv;
                s[1] += (row[1] as f64) * fv;
                s[2] += (row[2] as f64) * fv;
                s[3] += (row[3] as f64) * fv;
                s[4] += (row[4] as f64) * fv;
            }
        };
        emit_extended_features(ctx, cand, self.lane_mask, self.ext_cfg, None, &mut accum);
        if self.ext_cfg.boundary_relations_c5 {
            if let Some(lidx) = local_idx {
                emit_c5_boundary_features(lidx, cand_idx, cand, &mut accum);
            }
        }
        s
    }

    /// Flat compiled sparse kernel (`K4`) — also supports zero-alloc streamed traversal
    /// over a single contiguous `Vec<f32>` table `(w_e || W_t)`.
    pub fn score_k4_compiled(
        &self,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        local_idx: Option<&LocalCandidateIndex>,
        cand_idx: usize,
    ) -> [f64; NUM_CLASSES] {
        let mut s = self.bias;
        let flat = &self.flat_weights;
        let mut accum = |k: u64, v: f32| {
            if let Some(&fid) = self.feat_map.get(&k) {
                let off = (fid as usize) * NUM_CLASSES;
                let fv = v as f64;
                s[0] += (flat[off] as f64) * fv;
                s[1] += (flat[off + 1] as f64) * fv;
                s[2] += (flat[off + 2] as f64) * fv;
                s[3] += (flat[off + 3] as f64) * fv;
                s[4] += (flat[off + 4] as f64) * fv;
            }
        };
        emit_extended_features(ctx, cand, self.lane_mask, self.ext_cfg, None, &mut accum);
        if self.ext_cfg.boundary_relations_c5 {
            if let Some(lidx) = local_idx {
                emit_c5_boundary_features(lidx, cand_idx, cand, &mut accum);
            }
        }
        s
    }

    pub fn score_k2_scratch(
        &self,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        local_idx: Option<&LocalCandidateIndex>,
        cand_idx: usize,
        scratch: &mut FeatureScratch,
    ) -> [f64; NUM_CLASSES] {
        scratch.items.clear();
        emit_extended_features(ctx, cand, self.lane_mask, self.ext_cfg, None, |k, v| {
            scratch.items.push((k, v));
        });
        if self.ext_cfg.boundary_relations_c5 {
            if let Some(lidx) = local_idx {
                emit_c5_boundary_features(lidx, cand_idx, cand, |k, v| scratch.items.push((k, v)));
            }
        }
        let mut s = self.bias;
        for &(k, v) in &scratch.items {
            if let Some(&fid) = self.feat_map.get(&k) {
                let row = &self.weights[fid as usize];
                let fv = v as f64;
                for c in 0..NUM_CLASSES {
                    s[c] += (row[c] as f64) * fv;
                }
            }
        }
        s
    }

    pub fn matched_feature_fraction(
        &self,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        local_idx: Option<&LocalCandidateIndex>,
        cand_idx: usize,
    ) -> (usize, usize) {
        let mut total = 0usize;
        let mut known = 0usize;
        let mut chk = |k: u64, _v: f32| {
            total += 1;
            if self.feat_map.contains_key(&k) {
                known += 1;
            }
        };
        emit_extended_features(ctx, cand, self.lane_mask, self.ext_cfg, None, &mut chk);
        if self.ext_cfg.boundary_relations_c5 {
            if let Some(lidx) = local_idx {
                emit_c5_boundary_features(lidx, cand_idx, cand, &mut chk);
            }
        }
        (known, total)
    }

    pub fn fold_domain_residual(&self, residual: &MultiHeadSparseModel) -> MultiHeadSparseModel {
        let mut out_map = self.feat_map.clone();
        let mut out_w = self.weights.clone();
        for (&k, &rfid) in &residual.feat_map {
            let rrow = residual.weights[rfid as usize];
            if let Some(&fid) = out_map.get(&k) {
                let target = &mut out_w[fid as usize];
                for c in 0..NUM_CLASSES {
                    target[c] += rrow[c];
                }
            } else {
                let nid = out_map.len() as u32;
                out_map.insert(k, nid);
                out_w.push(rrow);
            }
        }
        let mut bias = self.bias;
        for (b, &rb) in bias.iter_mut().zip(residual.bias.iter()) {
            *b += rb;
        }
        let mut folded = MultiHeadSparseModel {
            feat_map: out_map,
            weights: out_w,
            bias,
            flat_weights: Vec::new(),
            ext_cfg: self.ext_cfg,
            lane_mask: self.lane_mask,
            known_feature_total: 0,
        };
        folded.build_flat();
        folded
    }
}

pub type FactorizedGradOut = Result<(f64, Vec<f64>, f64, Vec<[f64; 4]>, [f64; 4]), &'static str>;

/// Exact masked factorized training objective & gradient in f64 (used for training + finite-diff verification):
/// `L = sum_i w_i [ m_e * L_e(q_i, y_e) + lambda_t * m_t * L_t(r_i, y_t) ] + (lambda_r / 2) * ||W||^2`
#[allow(clippy::too_many_arguments)]
pub fn factorized_loss_and_grad(
    w_e: &[f64],
    b_e: f64,
    w_t: &[[f64; 4]],
    b_t: [f64; 4],
    examples: &[MaskedExample],
    feat_map: &HashMap<u64, u32>,
    lambda_t: f64,
    lambda_r: f64,
) -> FactorizedGradOut {
    let dim = w_e.len();
    let mut grad_we = vec![0.0f64; dim];
    let mut grad_be = 0.0f64;
    let mut grad_wt = vec![[0.0f64; 4]; dim];
    let mut grad_bt = [0.0f64; 4];
    let mut loss = 0.0f64;
    let n = examples.len().max(1) as f64;

    for ex in examples {
        let mut ze = b_e;
        let mut zt = b_t;
        for &(k, v) in &ex.feats {
            let fv = v as f64;
            if let Some(&fid) = feat_map.get(&k) {
                let idx = fid as usize;
                ze += w_e[idx] * fv;
                for c in 0..4 {
                    zt[c] += w_t[idx][c] * fv;
                }
            }
        }
        let sw = ex.sample_weight / n;
        if ex.entity_mask > 0.0 {
            let ye = if ex.entity_target { 1.0 } else { 0.0 };
            let (le, ge, _) = binary_log_loss_and_grad(ze, ye)?;
            let scale = sw * ex.entity_mask;
            loss += scale * le;
            grad_be += scale * ge;
            for &(k, v) in &ex.feats {
                if let Some(&fid) = feat_map.get(&k) {
                    grad_we[fid as usize] += scale * ge * (v as f64);
                }
            }
        }
        if ex.type_mask > 0.0 && ex.type_target < 4 {
            let (probs, log_p) = stable_log_softmax_4(zt)?;
            let scale = sw * lambda_t * ex.type_mask;
            loss += scale * (-log_p[ex.type_target]);
            for c in 0..4 {
                let target_ind = if c == ex.type_target { 1.0 } else { 0.0 };
                let gt = scale * (probs[c] - target_ind);
                grad_bt[c] += gt;
                for &(k, v) in &ex.feats {
                    if let Some(&fid) = feat_map.get(&k) {
                        grad_wt[fid as usize][c] += gt * (v as f64);
                    }
                }
            }
        }
    }

    for i in 0..dim {
        loss += 0.5 * lambda_r * w_e[i] * w_e[i];
        grad_we[i] += lambda_r * w_e[i];
        for c in 0..4 {
            loss += 0.5 * lambda_r * w_t[i][c] * w_t[i][c];
            grad_wt[i][c] += lambda_r * w_t[i][c];
        }
    }

    Ok((loss, grad_we, grad_be, grad_wt, grad_bt))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finite_difference_and_masked_gradient_verification() {
        let mut fmap = HashMap::new();
        fmap.insert(101u64, 0);
        fmap.insert(202u64, 1);
        fmap.insert(303u64, 2);

        let examples = vec![
            MaskedExample {
                feats: vec![(101, 1.2), (202, -0.7)],
                entity_target: true,
                entity_mask: 1.0,
                type_target: 2,
                type_mask: 1.0,
                obs_group: 0,
                obs_mode: 0,
                sample_weight: 1.0,
            },
            // Entity-only example: type_mask = 0.0 MUST emit strictly zero type gradient!
            MaskedExample {
                feats: vec![(303, 0.9)],
                entity_target: true,
                entity_mask: 1.0,
                type_target: 0,
                type_mask: 0.0,
                obs_group: 0,
                obs_mode: 0,
                sample_weight: 1.0,
            },
            // Unsupervised placeholder: entity_mask = 0.0, type_mask = 0.0!
            MaskedExample {
                feats: vec![(101, 2.0), (303, 1.5)],
                entity_target: false,
                entity_mask: 0.0,
                type_target: 1,
                type_mask: 0.0,
                obs_group: 0,
                obs_mode: 0,
                sample_weight: 1.0,
            },
        ];

        let mut w_e = vec![0.15, -0.25, 0.35];
        let b_e = -0.1;
        let mut w_t = vec![
            [0.1, -0.1, 0.2, 0.0],
            [0.0, 0.3, -0.2, 0.1],
            [0.05, 0.0, 0.0, -0.05],
        ];
        let b_t = [0.02, -0.03, 0.05, -0.04];

        let (_, g_we, g_be, g_wt, g_bt) =
            factorized_loss_and_grad(&w_e, b_e, &w_t, b_t, &examples, &fmap, 1.0, 0.01).unwrap();

        let eps = 1e-6;
        // Finite-diff check on w_e[0] & b_e & w_t[0][2]
        w_e[0] += eps;
        let l_p = factorized_loss_and_grad(&w_e, b_e, &w_t, b_t, &examples, &fmap, 1.0, 0.01)
            .unwrap()
            .0;
        w_e[0] -= 2.0 * eps;
        let l_m = factorized_loss_and_grad(&w_e, b_e, &w_t, b_t, &examples, &fmap, 1.0, 0.01)
            .unwrap()
            .0;
        w_e[0] += eps;
        let fd_we0 = (l_p - l_m) / (2.0 * eps);
        assert!((fd_we0 - g_we[0]).abs() < 1e-7);

        let l_bp =
            factorized_loss_and_grad(&w_e, b_e + eps, &w_t, b_t, &examples, &fmap, 1.0, 0.01)
                .unwrap()
                .0;
        let l_bm =
            factorized_loss_and_grad(&w_e, b_e - eps, &w_t, b_t, &examples, &fmap, 1.0, 0.01)
                .unwrap()
                .0;
        assert!(((l_bp - l_bm) / (2.0 * eps) - g_be).abs() < 1e-7);

        w_t[0][2] += eps;
        let l_tp = factorized_loss_and_grad(&w_e, b_e, &w_t, b_t, &examples, &fmap, 1.0, 0.01)
            .unwrap()
            .0;
        w_t[0][2] -= 2.0 * eps;
        let l_tm = factorized_loss_and_grad(&w_e, b_e, &w_t, b_t, &examples, &fmap, 1.0, 0.01)
            .unwrap()
            .0;
        w_t[0][2] += eps;
        assert!(((l_tp - l_tm) / (2.0 * eps) - g_wt[0][2]).abs() < 1e-7);

        // Strict mask-zeroing test: with type_mask = 0 everywhere and lambda_r = 0, type grad is 0!
        let mut masked_only = examples.clone();
        for ex in &mut masked_only {
            ex.type_mask = 0.0;
        }
        let (_, _, _, z_wt, z_bt) =
            factorized_loss_and_grad(&w_e, b_e, &w_t, b_t, &masked_only, &fmap, 1.0, 0.0).unwrap();
        assert!(z_wt.iter().flatten().all(|&x| x == 0.0));
        assert!(z_bt.iter().all(|&x| x == 0.0));

        // Numerical extremes & ties check
        assert!((stable_sigmoid(1000.0).unwrap() - 1.0).abs() < 1e-12);
        assert!(stable_sigmoid(-1000.0).unwrap() < 1e-12);
        assert!(stable_sigmoid(f64::NAN).is_err());
        assert!(safe_type_argmax([0.25, 0.25, 0.25, 0.25], 1e-9).is_none());
        let _ = g_bt;
    }
}
