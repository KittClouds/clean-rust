//! Relational grounding, negation/modality compilation, role/voice discrimination,
//! and Fabrique Runtime 00 direct-transfer comparison.

use std::path::Path;

use anyhow::Result;
use fabrique_runtime_00::compiler::{compile_negation_and_modality, split_sentences};
use fabrique_runtime_00::model::WeightBundle;
use serde::{Deserialize, Serialize};

use crate::schema::{Passage, Query};

#[derive(Clone, Debug)]
pub struct CompiledQueryInfo {
    pub raw_question: String,
    pub normalized_question: String,
    pub is_negated: bool,
    pub is_passive_query: bool,
    pub query_entities: Vec<String>,
    pub target_subj: Option<String>,
    pub target_obj: Option<String>,
    pub query_relation_stems: Vec<String>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RoleFeatures {
    pub same_order_active: f32,
    pub passive_voice_aligned: f32,
    pub reversed_role_penalty: f32,
    pub bystander_intervening_penalty: f32,
    pub relation_lexical_overlap: f32,
    pub negation_cue_present: f32,
    pub negative_ruling_present: f32,
    pub draft_speculation_penalty: f32,
    pub entity_exact_subj: f32,
    pub entity_exact_obj: f32,
}

impl RoleFeatures {
    pub fn to_vec(self) -> [f32; 10] {
        [
            self.same_order_active,
            self.passive_voice_aligned,
            self.reversed_role_penalty,
            self.bystander_intervening_penalty,
            self.relation_lexical_overlap,
            self.negation_cue_present,
            self.negative_ruling_present,
            self.draft_speculation_penalty,
            self.entity_exact_subj,
            self.entity_exact_obj,
        ]
    }
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct LearnedRoleHead {
    pub weights: [f32; 10],
    pub bias: f32,
    pub train_steps: usize,
    pub train_pair_accuracy: f64,
}

impl Default for LearnedRoleHead {
    fn default() -> Self {
        Self {
            weights: [0.0; 10],
            bias: 0.0,
            train_steps: 0,
            train_pair_accuracy: 0.0,
        }
    }
}

impl LearnedRoleHead {
    pub fn score(&self, f: RoleFeatures) -> f64 {
        let v = f.to_vec();
        let mut s = self.bias as f64;
        for (w, x) in self.weights.iter().zip(v.iter()) {
            s += (*w as f64) * (*x as f64);
        }
        s
    }
}

#[derive(Clone, Debug)]
pub struct RoleAssessment {
    pub score: f64,
    pub symbolic_margin: f64,
    pub reversed_role_flag: bool,
    pub bystander_flag: bool,
    pub wrong_relation_flag: bool,
    pub negative_ruling_flag: bool,
    pub draft_flag: bool,
}

/// Extracts capitalized/hyphenated/coded entity identifiers (e.g. `Drift-Prime-1`, `POL-111`, `Cohort-Drift-11`).
pub fn extract_entity_candidates(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    for raw_tok in text.split(|c: char| {
        c.is_whitespace() || matches!(c, ',' | ';' | '(' | ')' | '[' | ']' | '?' | '!' | '"' | '\'')
    }) {
        let tok = raw_tok.trim_matches(|c: char| matches!(c, '.' | ':' | '/'));
        if tok.len() < 4 {
            continue;
        }
        let has_hyphen_or_digit = tok.contains('-') || tok.chars().any(|c| c.is_ascii_digit());
        let starts_upper = tok.chars().next().is_some_and(|c| c.is_ascii_uppercase());
        if starts_upper && has_hyphen_or_digit && !out.iter().any(|x| x == tok) {
            out.push(tok.to_string());
        }
    }
    out
}

fn contains_word_ci(haystack_lower: &str, word: &str) -> bool {
    let bytes = haystack_lower.as_bytes();
    let w = word.as_bytes();
    if w.is_empty() || bytes.len() < w.len() {
        return false;
    }
    let mut i = 0;
    while i + w.len() <= bytes.len() {
        if &bytes[i..i + w.len()] == w {
            let left_ok = i == 0 || !bytes[i - 1].is_ascii_alphanumeric();
            let right_ok =
                i + w.len() == bytes.len() || !bytes[i + w.len()].is_ascii_alphanumeric();
            if left_ok && right_ok {
                return true;
            }
        }
        i += 1;
    }
    false
}

/// Extends `fabrique_runtime_00::compiler::compile_negation_and_modality` with
/// general epistemic negation & rejection cues so unseen wording still triggers `NOT`.
pub fn compile_query_extended(q: &Query) -> CompiledQueryInfo {
    let ff = compile_negation_and_modality(&q.text);
    let lower = q.text.to_lowercase();
    let mut is_neg = ff.operator_id == "NOT";
    for cue in [
        "falsified",
        "repudiate",
        "refrain from",
        "reject",
        "denied",
        "prohibit",
        "forbid",
        "barred",
        "disproven",
        "false that",
        " not ",
    ] {
        if lower.contains(cue) {
            is_neg = true;
            break;
        }
    }
    let is_passive_query = lower.contains(" is ") && lower.contains(" by ");
    let mut entities = extract_entity_candidates(&q.text);
    if let Some(hint_ent) = &q.hints.entity {
        if !entities.contains(hint_ent) {
            entities.insert(0, hint_ent.clone());
        }
    }

    // Determine ordered (subject, object) from query syntax, inverting on passive "is X <pp> by Y".
    let (target_subj, target_obj) = if entities.len() >= 2 {
        if is_passive_query {
            (Some(entities[1].clone()), Some(entities[0].clone()))
        } else {
            (Some(entities[0].clone()), Some(entities[1].clone()))
        }
    } else if let Some(first) = entities.first() {
        (Some(first.clone()), None)
    } else {
        (q.hints.entity.clone(), None)
    };

    let stop = [
        "what", "which", "does", "currently", "under", "from", "with", "that", "whether",
        "when", "how", "did", "the", "for", "and", "are", "was", "were", "hold", "holds",
        "holding", "applies", "apply", "rule", "rules", "policy", "directive", "ruling",
        "decision", "authoritative", "binding", "enacted", "governs", "govern", "official",
        "officially", "falsified", "disproven", "false", "true", "deny", "repudiate",
        "refrain", "not", "into", "across", "combining",
    ];
    let mut stems = Vec::new();
    for tok in ff
        .normalized_question
        .split(|c: char| !c.is_alphanumeric())
        .filter(|s| s.len() >= 4)
    {
        let lt = tok.to_lowercase();
        if stop.contains(&lt.as_str()) {
            continue;
        }
        if entities.iter().any(|e| e.to_lowercase().contains(&lt)) {
            continue;
        }
        let stem = lt
            .trim_end_matches("ing")
            .trim_end_matches("ed")
            .trim_end_matches('s')
            .to_string();
        if stem.len() >= 3 && !stems.contains(&stem) {
            stems.push(stem);
        }
    }

    CompiledQueryInfo {
        raw_question: q.text.clone(),
        normalized_question: ff.normalized_question,
        is_negated: is_neg,
        is_passive_query,
        query_entities: entities,
        target_subj,
        target_obj,
        query_relation_stems: stems,
    }
}

pub fn extract_role_features(cq: &CompiledQueryInfo, p: &Passage) -> RoleFeatures {
    let lower_full = p.text.to_lowercase();
    let mut sents = Vec::new();
    for line in p.text.lines() {
        let lt = line.trim();
        if lt.is_empty() || lt.starts_with('[') {
            continue;
        }
        sents.extend(split_sentences(lt));
    }

    let draft_markers = [
        "draft",
        "unratified",
        "speculation",
        "chat thread",
        "informal",
        "maybe",
        "could permit",
        "candidate idea",
        "observation log only",
        "not an enacted policy",
        "awaiting verification",
        "pending formal vote",
        "summary only",
    ];
    let draft_hits = draft_markers
        .iter()
        .filter(|m| lower_full.contains(**m))
        .count();
    let draft_speculation_penalty = (draft_hits as f32 / 2.0).min(1.0);

    let neg_ruling_markers = [
        "denies",
        "prohibits",
        "explicitly denies",
        "rejected",
        "rejection",
        "forbids",
        "revokes",
        "barred",
        "explicit negative",
    ];
    let negative_ruling_present = if neg_ruling_markers.iter().any(|m| contains_word_ci(&lower_full, m) || lower_full.contains(m)) {
        1.0
    } else {
        0.0
    };
    let negation_cue_present = if cq.is_negated { 1.0 } else { 0.0 };

    let subj = cq.target_subj.as_deref();
    let obj = cq.target_obj.as_deref();

    let entity_exact_subj = subj
        .map(|s| if contains_word_ci(&lower_full, &s.to_lowercase()) { 1.0 } else { 0.0 })
        .unwrap_or(0.0);
    let entity_exact_obj = obj
        .map(|o| if contains_word_ci(&lower_full, &o.to_lowercase()) { 1.0 } else { 0.0 })
        .unwrap_or(0.0);

    let mut same_order_active = 0.0f32;
    let mut passive_voice_aligned = 0.0f32;
    let mut reversed_role_penalty = 0.0f32;
    let mut bystander_intervening_penalty = 0.0f32;
    let mut best_rel_overlap = 0.0f32;

    for sent in &sents {
        let sl = sent.to_lowercase();
        let rel_hits = cq
            .query_relation_stems
            .iter()
            .filter(|st| sl.contains(st.as_str()))
            .count();
        let rel_frac = if cq.query_relation_stems.is_empty() {
            1.0
        } else {
            rel_hits as f32 / cq.query_relation_stems.len() as f32
        };
        if rel_frac > best_rel_overlap {
            best_rel_overlap = rel_frac;
        }

        if let (Some(s), Some(o)) = (subj, obj) {
            let s_exact = contains_word_ci(&sl, &s.to_lowercase());
            let o_exact = contains_word_ci(&sl, &o.to_lowercase());
            if s_exact && o_exact {
                if let (Some(ps), Some(po)) = (sent.find(s), sent.find(o)) {
                    let (lo, hi) = if ps < po {
                        (ps + s.len(), po)
                    } else {
                        (po + o.len(), ps)
                    };
                    let mid = &sent[lo..hi];
                    let mid_low = mid.to_lowercase();
                    let is_passive_clause = mid_low.contains(" by ")
                        && (mid_low.contains(" is ")
                            || mid_low.contains(" was ")
                            || mid_low.contains(" are "));
                    let mid_entities = extract_entity_candidates(mid);
                    let has_bystander = !mid_entities.is_empty()
                        || sl.contains("without direct intervention")
                        || sl.contains("bystander");

                    if has_bystander {
                        bystander_intervening_penalty = 1.0;
                    } else if ps < po {
                        if is_passive_clause {
                            reversed_role_penalty = 1.0;
                        } else {
                            same_order_active = 1.0;
                        }
                    } else if is_passive_clause {
                        passive_voice_aligned = 1.0;
                    } else {
                        reversed_role_penalty = 1.0;
                    }
                }
            }
        }
    }

    // Monitoring / passive-observation wrong-relation penalty when query asks an active governance/binding relation
    if lower_full.contains("passively observes") || lower_full.contains("monitoring relation only") {
        best_rel_overlap *= 0.25;
    }

    RoleFeatures {
        same_order_active,
        passive_voice_aligned,
        reversed_role_penalty,
        bystander_intervening_penalty,
        relation_lexical_overlap: best_rel_overlap,
        negation_cue_present,
        negative_ruling_present,
        draft_speculation_penalty,
        entity_exact_subj,
        entity_exact_obj,
    }
}

pub fn assess_symbolic_role(cq: &CompiledQueryInfo, p: &Passage) -> RoleAssessment {
    let f = extract_role_features(cq, p);
    let aligned = f.same_order_active > 0.5 || f.passive_voice_aligned > 0.5;
    let reversed = f.reversed_role_penalty > 0.5;
    let bystander = f.bystander_intervening_penalty > 0.5 && !aligned;
    let wrong_rel = cq.target_obj.is_some()
        && f.entity_exact_subj > 0.5
        && f.entity_exact_obj > 0.5
        && f.relation_lexical_overlap < 0.35;
    let neg_match = if cq.is_negated {
        if f.negative_ruling_present > 0.5 {
            1.2
        } else {
            -0.8
        }
    } else if f.negative_ruling_present > 0.5 {
        -0.4
    } else {
        0.2
    };
    let symbolic_margin = (if aligned { 2.0 } else { 0.0 })
        - 2.8 * f.reversed_role_penalty
        - 2.6 * f.bystander_intervening_penalty
        + 1.2 * f.relation_lexical_overlap
        + neg_match
        - 2.2 * f.draft_speculation_penalty
        + 0.8 * f.entity_exact_subj
        + 0.4 * f.entity_exact_obj;

    RoleAssessment {
        score: symbolic_margin as f64,
        symbolic_margin: symbolic_margin as f64,
        reversed_role_flag: reversed,
        bystander_flag: bystander,
        wrong_relation_flag: wrong_rel,
        negative_ruling_flag: f.negative_ruling_present > 0.5,
        draft_flag: f.draft_speculation_penalty >= 0.45,
    }
}

/// Trains a compact deterministic 10-weight + bias pairwise logistic role/authority head
/// exclusively on `TRAIN_WILD` passages/judgments.
pub fn train_role_head_on_train(
    train_queries: &[Query],
    train_corpus: &hashbrown::HashMap<u64, &Passage>,
    train_judgments: &hashbrown::HashMap<&str, &crate::schema::Judgment>,
) -> LearnedRoleHead {
    let mut pairs: Vec<(RoleFeatures, RoleFeatures)> = Vec::new();
    for q in train_queries {
        let j = train_judgments[q.id.as_str()];
        if j.alternatives.is_empty() {
            continue;
        }
        let cq = compile_query_extended(q);
        let gold_ids: Vec<u64> = j.alternatives[0].iter().map(|w| w.passage_id).collect();
        let foil_ids: Vec<u64> = j.semantic_foils.iter().map(|f| f.passage_id).collect();
        for &gid in &gold_ids {
            let gf = extract_role_features(&cq, train_corpus[&gid]);
            for &fid in &foil_ids {
                let ff = extract_role_features(&cq, train_corpus[&fid]);
                pairs.push((gf, ff));
            }
        }
    }

    let mut head = LearnedRoleHead::default();
    let lr = 0.08f32;
    let l2 = 1e-3f32;
    let epochs = 250usize;
    for _ in 0..epochs {
        for (pos, neg) in &pairs {
            let sp = head.score(*pos);
            let sn = head.score(*neg);
            let diff = (sp - sn).clamp(-20.0, 20.0);
            let prob = 1.0 / (1.0 + (-diff).exp());
            let grad = (prob - 1.0) as f32; // derivative of -log(sigmoid(sp - sn))
            let pv = pos.to_vec();
            let nv = neg.to_vec();
            for k in 0..10 {
                let d = pv[k] - nv[k];
                head.weights[k] -= lr * (grad * d + l2 * head.weights[k]);
            }
        }
    }
    let mut correct = 0usize;
    for (pos, neg) in &pairs {
        if head.score(*pos) > head.score(*neg) {
            correct += 1;
        }
    }
    head.train_steps = epochs * pairs.len().max(1);
    head.train_pair_accuracy = correct as f64 / pairs.len().max(1) as f64;
    head
}

/// Evaluates frozen `FF-LFM3-09` (`runtime00_weights.bin`) structural compatibility and
/// naive feature projection without the 1.7B `LFM3` backbone.
///
/// This directly tests whether FF09's closed-world `OrderedPredVoice` / `Antisym` weights
/// transfer out-of-the-box to open-world temporal documents via cheap lexical hashing.
pub struct FF09DirectProbe {
    pub bundle_loaded: bool,
    pub bundle_bytes: usize,
    pub voice_bias_norm: f64,
}

impl FF09DirectProbe {
    pub fn try_load(weights_path: &Path) -> Result<Self> {
        let meta = std::fs::metadata(weights_path)?;
        let bundle = WeightBundle::load(weights_path)?;
        let voice_bias_norm: f64 = bundle
            .voice
            .voice_mlp_0
            .bias
            .iter()
            .map(|&v| (v as f64) * (v as f64))
            .sum::<f64>()
            .sqrt();
        Ok(Self {
            bundle_loaded: true,
            bundle_bytes: meta.len() as usize,
            voice_bias_norm,
        })
    }

    /// Naive deterministic hash projection into FF09's `proj_v` hidden dim (no 1.7B LFM3 backbone).
    /// Measures directly whether frozen FF09 head weights carry transferable signal without LFM3 representations.
    pub fn score_candidate_without_lfm3(
        &self,
        bundle: &WeightBundle,
        cq: &CompiledQueryInfo,
        p: &Passage,
    ) -> f64 {
        let d2 = bundle.dual_dim;
        let rank = bundle.rank;
        let mut feat = vec![0.0f32; d2];
        // Deterministic hashed token embedding normalized to match FF09 dual unit-sphere scaling
        for (idx, tok) in p.text.split_whitespace().take(128).enumerate() {
            let mut h = 0x811c_9dc5_u32;
            for b in tok.as_bytes() {
                h ^= *b as u32;
                h = h.wrapping_mul(0x0100_0193);
            }
            let slot = (h as usize) % d2;
            let sign = if (idx & 1) == 0 { 1.0 } else { -1.0 };
            feat[slot] += sign;
        }
        let norm = feat.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-6);
        for v in &mut feat {
            *v /= norm;
        }
        let proj = &bundle.voice.proj_v;
        let mut z = vec![0.0f32; rank];
        for (r, z_slot) in z.iter_mut().enumerate().take(rank) {
            let row = &proj.weight[r * proj.in_dim..(r + 1) * proj.in_dim];
            let mut s = proj.bias[r];
            for k in 0..d2.min(proj.in_dim) {
                s += row[k] * feat[k];
            }
            *z_slot = s;
        }
        let mut cat = vec![0.0f32; 3 * rank];
        cat[0..rank].copy_from_slice(&z);
        cat[rank..2 * rank].copy_from_slice(&z);
        let l0 = &bundle.voice.voice_mlp_0;
        let mut h32 = vec![0.0f32; l0.out_dim];
        for (r, h_slot) in h32.iter_mut().enumerate().take(l0.out_dim) {
            let row = &l0.weight[r * l0.in_dim..(r + 1) * l0.in_dim];
            let mut s = l0.bias[r];
            for k in 0..(3 * rank).min(l0.in_dim) {
                s += row[k] * cat[k];
            }
            *h_slot = s.max(0.0);
        }
        let l2 = &bundle.voice.voice_mlp_2;
        let mut logit = l2.bias[0];
        for (k, &h_val) in h32.iter().enumerate().take(l2.in_dim) {
            logit += l2.weight[k] * h_val;
        }
        let base = 1.0 / (1.0 + (-logit as f64).exp());
        if cq.is_negated {
            1.0 - base
        } else {
            base
        }
    }
}
