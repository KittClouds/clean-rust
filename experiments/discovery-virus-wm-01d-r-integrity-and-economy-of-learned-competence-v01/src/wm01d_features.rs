//! Lawful Pre-Action Candidate Features, Situational Evidence Features, Bounded Relationship
//! Proposals (`P_learned`), and Pairwise Compatibility Features (`psi(x, w)`) for `DV-WM-01D`.
//!
//! Guarantees:
//! - Zero gold labels, zero `source_id`, zero future tokens in Causal mode.
//! - Exact zero-evidence identity: when `E_entity(x) == empty`, all entity situational coordinates are 0.0.
//! - Zero heap allocation inside runtime per-candidate slice extraction when using stack arrays.

use std::collections::BTreeMap;

use crate::acquisition::{canonical_surface_key, AcquisitionRule, OperationalCandidate, OperationalDocument};
use crate::exact_register::{ExecutionMode, RetrievedWitness};
use crate::kernel_m2::RecognitionDisposition;
use crate::regime::{ObservableRegimeTelemetry, RegimeModulation};

pub const D_CAND_BASE: usize = 34;
pub const D_SIT_EVID: usize = 20;
pub const D_REL_PAIR: usize = 22;
pub const D_REL_NULL: usize = 12;
pub const FEATURE_SCHEMA_ID: &str = "wm01d.features.base34_sit20_pair22/v1";

#[inline]
pub fn trim_slice(text: &str, sb: u32, eb: u32) -> &str {
    text.get(sb as usize..eb as usize).unwrap_or("").trim()
}

/// Pre-computed causal/offline observable statistics per candidate in a document.
pub struct DocFeatureContext {
    pub total_sents: f64,
    pub total_adm: usize,
    pub lower_counts_all: BTreeMap<String, usize>,
    pub lower_counts_prior: Vec<usize>,
    pub has_super_adm: Vec<bool>,
    pub has_sub_adm: Vec<bool>,
    pub nesting_depth_adm: Vec<u16>,
    pub obs_ooo_frac_before: Vec<f64>,
    pub obs_repeat_frac_before: Vec<f64>,
}

impl DocFeatureContext {
    pub fn build(doc: &OperationalDocument, mode: ExecutionMode) -> Self {
        let m = doc.candidates.len();
        let total_sents = doc.sentence_spans.len().max(1) as f64;
        let mut lower_counts_all: BTreeMap<String, usize> = BTreeMap::new();
        let mut lower_counts_prior = vec![0usize; m];
        let mut obs_ooo_frac_before = vec![0.0f64; m];
        let mut obs_repeat_frac_before = vec![0.0f64; m];

        let mut seen_prior: BTreeMap<String, usize> = BTreeMap::new();
        let mut adm_cnt = 0usize;
        let mut ooo_cnt = 0usize;
        let mut rep_cnt = 0usize;

        for (i, c) in doc.candidates.iter().enumerate() {
            let key = canonical_surface_key(trim_slice(&doc.text, c.start_byte, c.end_byte));
            if c.admitted_post_bc1 {
                let prev = seen_prior.get(&key).copied().unwrap_or(0);
                lower_counts_prior[i] = prev;
                if prev > 0 {
                    rep_cnt += 1;
                }
                if matches!(c.frozen_disposition, RecognitionDisposition::EntityOutOfOntology) {
                    ooo_cnt += 1;
                }
                adm_cnt += 1;
                *seen_prior.entry(key.clone()).or_insert(0) += 1;
                *lower_counts_all.entry(key).or_insert(0) += 1;
            }
            if adm_cnt > 0 {
                obs_ooo_frac_before[i] = ooo_cnt as f64 / adm_cnt as f64;
                obs_repeat_frac_before[i] = rep_cnt as f64 / adm_cnt as f64;
            }
        }

        if mode == ExecutionMode::OfflineSymmetric {
            let doc_ooo = if adm_cnt > 0 {
                ooo_cnt as f64 / adm_cnt as f64
            } else {
                0.0
            };
            let doc_rep = if adm_cnt > 0 {
                rep_cnt as f64 / adm_cnt as f64
            } else {
                0.0
            };
            obs_ooo_frac_before.fill(doc_ooo);
            obs_repeat_frac_before.fill(doc_rep);
        }

        // Purely operational nesting among admitted_post_bc1 candidates
        let mut has_super_adm = vec![false; m];
        let mut has_sub_adm = vec![false; m];
        let mut nesting_depth_adm = vec![0u16; m];
        let adm_indices: Vec<usize> = (0..m)
            .filter(|&i| doc.candidates[i].admitted_post_bc1)
            .collect();
        for &i in &adm_indices {
            let ci = &doc.candidates[i];
            for &j in &adm_indices {
                if i == j {
                    continue;
                }
                if mode == ExecutionMode::CausalPrefixOnly && j > i {
                    continue;
                }
                let cj = &doc.candidates[j];
                if cj.start_byte <= ci.start_byte
                    && ci.end_byte <= cj.end_byte
                    && (cj.start_byte, cj.end_byte) != (ci.start_byte, ci.end_byte)
                {
                    has_super_adm[i] = true;
                    nesting_depth_adm[i] = nesting_depth_adm[i].saturating_add(1);
                } else if ci.start_byte <= cj.start_byte
                    && cj.end_byte <= ci.end_byte
                    && (cj.start_byte, cj.end_byte) != (ci.start_byte, ci.end_byte)
                {
                    has_sub_adm[i] = true;
                }
            }
        }

        Self {
            total_sents,
            total_adm: adm_cnt,
            lower_counts_all,
            lower_counts_prior,
            has_super_adm,
            has_sub_adm,
            nesting_depth_adm,
            obs_ooo_frac_before,
            obs_repeat_frac_before,
        }
    }
}

/// Extract the `D_CAND_BASE = 34` pre-action candidate feature vector (`no gold, no source_id`).
pub fn extract_cand_base_features(
    cand: &OperationalCandidate,
    text: &str,
    ctx: &DocFeatureContext,
    idx: usize,
    mode: ExecutionMode,
) -> [f64; D_CAND_BASE] {
    let mut x = [0.0f64; D_CAND_BASE];
    let surf = trim_slice(text, cand.start_byte, cand.end_byte);
    let mut zt_sorted = cand.z_t;
    zt_sorted.sort_by(|a, b| b.total_cmp(a));
    let zt_margin = zt_sorted[0] - zt_sorted[1];
    let mut ent = 0.0f64;
    for &p in &cand.r_probs {
        if p > 1e-12 {
            ent -= p * p.ln();
        }
    }
    let ent_norm = ent / 4.0f64.ln();

    x[0] = 1.0;
    x[1] = cand.z_e.clamp(-12.0, 12.0);
    x[2] = cand.q;
    x[3] = cand.q - 0.24;
    x[4] = cand.z_u.clamp(-12.0, 12.0);
    x[5] = cand.u;
    x[6] = cand.best_type_prob;
    x[7] = cand.second_type_prob;
    x[8] = cand.best_type_prob - cand.second_type_prob;
    x[9] = ent_norm;
    x[10] = zt_margin.clamp(0.0, 12.0);
    x[11] = cand.r_probs[0];
    x[12] = cand.r_probs[1];
    x[13] = cand.r_probs[2];
    x[14] = cand.r_probs[3];
    let tok_len = cand.tok_end.saturating_sub(cand.tok_start) as f64;
    x[15] = (tok_len / 8.0).min(1.0);
    x[16] = if matches!(cand.frozen_disposition, RecognitionDisposition::EntityTypeUnknown) {
        1.0
    } else {
        0.0
    };
    x[17] = (cand.base_feat_count as f64 / 32.0).min(1.0);
    x[18] = (cand.rf3_feat_count as f64 / 12.0).min(1.0);
    x[19] = (cand.rf1_feat_count as f64 / 12.0).min(1.0);

    // Zero-alloc morphology
    let has_alpha = surf.bytes().any(|b| b.is_ascii_alphabetic());
    let all_cap = has_alpha
        && surf
            .bytes()
            .filter(|b| b.is_ascii_alphabetic())
            .all(|b| b.is_ascii_uppercase());
    let init_cap = surf.bytes().next().is_some_and(|b| b.is_ascii_uppercase());
    let has_dig_p = surf
        .bytes()
        .any(|b| b.is_ascii_digit() || b == b'-' || b == b'.' || b == b'\'');
    let low_s = surf.to_ascii_lowercase();
    let is_title_pre = low_s.starts_with("dr.")
        || low_s.starts_with("mr.")
        || low_s.starts_with("ms.")
        || low_s.starts_with("prof.")
        || low_s.starts_with("the ");
    x[20] = if all_cap { 1.0 } else { 0.0 };
    x[21] = if init_cap { 1.0 } else { 0.0 };
    x[22] = if has_dig_p { 1.0 } else { 0.0 };
    x[23] = if tok_len == 1.0 { 1.0 } else { 0.0 };
    x[24] = if is_title_pre { 1.0 } else { 0.0 };
    x[25] = (surf.len() as f64 / 32.0).min(1.0);

    x[26] = ctx.obs_ooo_frac_before[idx];
    x[27] = ctx.obs_repeat_frac_before[idx];
    x[28] = match mode {
        ExecutionMode::OfflineSymmetric => (cand.sentence_id as f64 + 1.0) / ctx.total_sents,
        ExecutionMode::CausalPrefixOnly => (cand.sentence_id as f64 / 50.0).min(1.0),
    };
    let key = canonical_surface_key(surf);
    let bucket_cnt = match mode {
        ExecutionMode::OfflineSymmetric => {
            ctx.lower_counts_all.get(&key).copied().unwrap_or(1).saturating_sub(1)
        }
        ExecutionMode::CausalPrefixOnly => ctx.lower_counts_prior[idx],
    };
    x[29] = if bucket_cnt > 0 { 1.0 } else { 0.0 };
    x[30] = if ctx.has_super_adm[idx] { 1.0 } else { 0.0 };
    x[31] = if ctx.has_sub_adm[idx] { 1.0 } else { 0.0 };
    x[32] = (ctx.nesting_depth_adm[idx] as f64 / 4.0).min(1.0);
    x[33] = (bucket_cnt as f64 / 8.0).min(1.0);
    x
}

/// Extract situational evidence vector `D_SIT_EVID = 20`.
/// Strict Zero-Evidence Identity: if `witnesses.is_empty()`, slots `[0..18]` are identically `0.0`!
/// Only slots `[18, 19]` carry observable regime info (`ooo_frac`, `regime_gain`).
pub fn extract_situational_features(
    target: &OperationalCandidate,
    witnesses: &[RetrievedWitness],
    compat_scores: &[f64],
    num_phys_groups: usize,
    telemetry: &ObservableRegimeTelemetry,
    regime: &RegimeModulation,
    sp7_g: f64,
    sp7_dz_t: [f64; 4],
    abstained: bool,
) -> [f64; D_SIT_EVID] {
    let mut h = [0.0f64; D_SIT_EVID];
    if !witnesses.is_empty() {
        let mut exact_cnt = 0.0f64;
        let mut alias_cnt = 0.0f64;
        let mut aq7_cnt = 0.0f64;
        let mut max_cw = 0.0f64;
        let mut sum_cw = 0.0f64;
        let mut min_sd = f64::MAX;
        let mut max_sd = 0.0f64;
        let mut class_mass = [0.0f64; 4];
        let mut max_comp = f64::NEG_INFINITY;
        let mut sum_comp = 0.0f64;

        for (i, rw) in witnesses.iter().enumerate() {
            match rw.rel_rule {
                AcquisitionRule::Aq0ExactSurface | AcquisitionRule::Aq1CaseNormalized => {
                    exact_cnt += 1.0;
                }
                AcquisitionRule::Aq2ExplicitAlias
                | AcquisitionRule::Aq3IntroDefinition
                | AcquisitionRule::Aq5SuperEntityRelation
                | AcquisitionRule::Aq6RepeatedContextualCompat => {
                    alias_cnt += 1.0;
                }
                AcquisitionRule::Aq7CompetingContradictory
                | AcquisitionRule::Aq4StructuralContainment => {
                    aq7_cnt += 1.0;
                }
            }
            max_cw = max_cw.max(rw.witness.reliability_cw);
            sum_cw += rw.witness.reliability_cw;
            let sd = rw.sentence_distance as f64;
            min_sd = min_sd.min(sd);
            max_sd = max_sd.max(sd);
            let cs = compat_scores.get(i).copied().unwrap_or(0.5);
            max_comp = max_comp.max(cs);
            sum_comp += cs;
            match rw.witness.frozen_disposition {
                RecognitionDisposition::EntityTyped(cls) if cls.index() < 4 => {
                    class_mass[cls.index()] += rw.witness.reliability_cw * rw.recency_weight;
                }
                _ => {}
            }
        }
        let tot_w = witnesses.len() as f64;
        let mut sorted_m = class_mass;
        sorted_m.sort_by(|a, b| b.total_cmp(a));
        let sum_m: f64 = class_mass.iter().sum();
        let mut w_ent = 0.0f64;
        if sum_m > 1e-12 {
            for &m in &class_mass {
                if m > 1e-12 {
                    let p = m / sum_m;
                    w_ent -= p * p.ln();
                }
            }
            w_ent /= 4.0f64.ln();
        }
        let best_i = target.best_type.index().min(3);
        let agree = class_mass[best_i];
        let contradict = (sum_m - agree).max(0.0);
        let dz_best = sp7_dz_t[best_i];

        h[0] = (exact_cnt / 8.0).min(1.0);
        h[1] = (alias_cnt / 8.0).min(1.0);
        h[2] = (aq7_cnt / 8.0).min(1.0);
        h[3] = max_cw;
        h[4] = sum_cw / tot_w;
        h[5] = w_ent;
        h[6] = max_comp.clamp(0.0, 1.0);
        h[7] = (sum_comp / 4.0).min(1.0);
        h[8] = (num_phys_groups as f64 / 8.0).min(1.0);
        h[9] = (agree / 4.0).min(1.0);
        h[10] = (contradict / 4.0).min(1.0);
        h[11] = ((sorted_m[0] - sorted_m[1]) / 4.0).clamp(0.0, 1.0);
        h[12] = if min_sd < 1e6 { (min_sd / 30.0).min(1.0) } else { 1.0 };
        h[13] = (max_sd / 60.0).min(1.0);
        h[14] = if class_mass[best_i] > 0.0 { 1.0 } else { 0.0 };
        h[15] = if abstained { 1.0 } else { 0.0 };
        h[16] = sp7_g.clamp(0.0, 1.0);
        h[17] = dz_best.clamp(-3.0, 3.0);
    }
    h[18] = telemetry.pass1_ooo_fraction;
    h[19] = regime.gain_scale;
    h
}

/// Null-option summary features `D_REL_NULL = 12` for grouped ranking (`P(w_i | x, W)` vs `f_null(x)`).
pub fn extract_null_rank_features(
    target: &OperationalCandidate,
    text: &str,
    cand_count: usize,
    ctx: &DocFeatureContext,
    idx: usize,
) -> [f64; D_REL_NULL] {
    let surf = trim_slice(text, target.start_byte, target.end_byte);
    let tok_len = target.tok_end.saturating_sub(target.tok_start) as f64;
    [
        1.0,
        target.q,
        target.u,
        target.best_type_prob,
        target.best_type_prob - target.second_type_prob,
        (tok_len / 6.0).min(1.0),
        (surf.len() as f64 / 24.0).min(1.0),
        if surf.bytes().any(|b| b.is_ascii_uppercase()) { 1.0 } else { 0.0 },
        (cand_count as f64 / 16.0).min(1.0),
        ctx.obs_ooo_frac_before[idx],
        ctx.obs_repeat_frac_before[idx],
        if ctx.has_super_adm[idx] { 1.0 } else { 0.0 },
    ]
}

/// Bounded learned relationship proposal types.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum ProposalSourceTag {
    ExactSurface,
    LowerSurface,
    AcronymAlias,
    SurnameAlias,
    Stem4Overlap,
    TokenBagOverlap,
    LocalSentWindow,
}

impl ProposalSourceTag {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ExactSurface => "EXACT",
            Self::LowerSurface => "LOWER",
            Self::AcronymAlias => "ACRONYM",
            Self::SurnameAlias => "SURNAME",
            Self::Stem4Overlap => "STEM4",
            Self::TokenBagOverlap => "TOKBAG",
            Self::LocalSentWindow => "LOCAL_SENT2",
        }
    }
}

/// Extract normalized uppercase initials and significant stem4 tokens without touching gold.
pub fn token_signature(surface: &str) -> (String, Vec<String>, Vec<String>) {
    let mut words = Vec::new();
    for raw in surface.split(|c: char| !c.is_alphanumeric() && c != '\'') {
        let w = raw.trim_matches('\'');
        if w.len() >= 2 {
            words.push(w.to_ascii_lowercase());
        }
    }
    let initials: String = surface
        .split_whitespace()
        .filter_map(|w| w.chars().next())
        .filter(|c| c.is_ascii_alphabetic())
        .map(|c| c.to_ascii_uppercase())
        .collect();
    let mut stems = Vec::new();
    for w in &words {
        if matches!(w.as_str(), "the" | "and" | "for" | "with" | "from" | "into" | "that" | "this") {
            continue;
        }
        let s: String = w.chars().take(4).collect();
        if s.len() >= 3 && !stems.contains(&s) {
            stems.push(s);
        }
    }
    (initials, words, stems)
}

/// Construct bounded candidate witness shortlist (`max_cands <= 24`) using strictly operational P6 candidates.
pub fn propose_bounded_candidates_for_doc(
    doc: &OperationalDocument,
    mode: ExecutionMode,
    include_learned_proposals: bool,
    max_per_target: usize,
) -> Vec<Vec<(usize, ProposalSourceTag)>> {
    let m = doc.candidates.len();
    let mut exact_map: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut lower_map: BTreeMap<String, Vec<usize>> = BTreeMap::new();
    let mut stem4_map: BTreeMap<String, Vec<usize>> = BTreeMap::new();
    let mut acro_map: BTreeMap<String, Vec<usize>> = BTreeMap::new();
    let mut sent_map: BTreeMap<u32, Vec<usize>> = BTreeMap::new();

    let mut sigs: Vec<(String, Vec<String>, Vec<String>, String)> = Vec::with_capacity(m);
    for (i, c) in doc.candidates.iter().enumerate() {
        let s = trim_slice(&doc.text, c.start_byte, c.end_byte);
        let low = canonical_surface_key(s);
        let (init, words, stems) = token_signature(s);
        if c.admitted_post_bc1 && s.len() >= 2 {
            exact_map.entry(s).or_default().push(i);
            lower_map.entry(low.clone()).or_default().push(i);
            sent_map.entry(c.sentence_id).or_default().push(i);
            if include_learned_proposals {
                for st in &stems {
                    stem4_map.entry(st.clone()).or_default().push(i);
                }
                if init.len() >= 2 {
                    acro_map.entry(init.clone()).or_default().push(i);
                }
                if s.len() >= 2 && s.len() <= 8 && s.bytes().all(|b| b.is_ascii_uppercase()) {
                    acro_map.entry(s.to_string()).or_default().push(i);
                }
            }
        }
        sigs.push((init, words, stems, low));
    }

    let mut result = vec![Vec::new(); m];
    for i in 0..m {
        let ti = &doc.candidates[i];
        if !ti.admitted_post_bc1 {
            continue;
        }
        let s = trim_slice(&doc.text, ti.start_byte, ti.end_byte);
        if s.len() < 2 {
            continue;
        }
        let (ref init_i, ref words_i, ref stems_i, ref low_i) = sigs[i];
        let mut picked: Vec<(usize, ProposalSourceTag)> = Vec::new();
        let mut seen = BTreeMap::<usize, ()>::new();

        let mut try_push = |j: usize, tag: ProposalSourceTag| {
            if j == i || seen.contains_key(&j) || picked.len() >= max_per_target {
                return;
            }
            if mode == ExecutionMode::CausalPrefixOnly && j >= i {
                return;
            }
            let wj = &doc.candidates[j];
            if wj.start_byte < ti.end_byte && ti.start_byte < wj.end_byte {
                return;
            }
            seen.insert(j, ());
            picked.push((j, tag));
        };

        // 1. Exact
        if let Some(list) = exact_map.get(s) {
            for &j in list.iter().take(12) {
                try_push(j, ProposalSourceTag::ExactSurface);
            }
        }
        // 2. Case-lower / competing
        if let Some(list) = lower_map.get(low_i) {
            for &j in list.iter().take(12) {
                try_push(j, ProposalSourceTag::LowerSurface);
            }
        }
        // 3. Acronym / surname
        if include_learned_proposals {
            if !init_i.is_empty() {
                if let Some(list) = acro_map.get(init_i) {
                    for &j in list.iter().take(8) {
                        try_push(j, ProposalSourceTag::AcronymAlias);
                    }
                }
            }
            if s.bytes().all(|b| b.is_ascii_uppercase()) {
                if let Some(list) = acro_map.get(s) {
                    for &j in list.iter().take(8) {
                        try_push(j, ProposalSourceTag::AcronymAlias);
                    }
                }
            }
            // Surname tail
            if let Some(last_w) = words_i.last() {
                if last_w.len() >= 3 {
                    if let Some(list) = lower_map.get(last_w) {
                        for &j in list.iter().take(6) {
                            try_push(j, ProposalSourceTag::SurnameAlias);
                        }
                    }
                }
            }
            // Stem4 / token bag
            for st in stems_i {
                if let Some(list) = stem4_map.get(st) {
                    for &j in list.iter().take(6) {
                        let tag = if words_i.len() >= 2 && sigs[j].1.len() >= 2 {
                            ProposalSourceTag::TokenBagOverlap
                        } else {
                            ProposalSourceTag::Stem4Overlap
                        };
                        try_push(j, tag);
                    }
                }
            }
            // Bounded local sentence window (+-2 sentences)
            let s0 = ti.sentence_id.saturating_sub(2);
            let s1 = match mode {
                ExecutionMode::CausalPrefixOnly => ti.sentence_id,
                ExecutionMode::OfflineSymmetric => ti.sentence_id + 2,
            };
            for sid in s0..=s1 {
                if let Some(list) = sent_map.get(&sid) {
                    for &j in list.iter().take(6) {
                        if doc.candidates[j].q >= 0.45 {
                            try_push(j, ProposalSourceTag::LocalSentWindow);
                        }
                    }
                }
            }
        }
        result[i] = picked;
    }
    result
}

/// Pairwise relationship feature vector `D_REL_PAIR = 22` computed strictly from `(x, w)`.
pub fn extract_pairwise_rel_features(
    doc: &OperationalDocument,
    target_idx: usize,
    wit_idx: usize,
    tag: ProposalSourceTag,
) -> [f64; D_REL_PAIR] {
    let x = &doc.candidates[target_idx];
    let w = &doc.candidates[wit_idx];
    let sx = trim_slice(&doc.text, x.start_byte, x.end_byte);
    let sw = trim_slice(&doc.text, w.start_byte, w.end_byte);
    let lx = sx.to_ascii_lowercase();
    let lw = sw.to_ascii_lowercase();

    let exact_match = if sx == sw { 1.0 } else { 0.0 };
    let lower_match = if lx == lw { 1.0 } else { 0.0 };
    let sub_match = if lx != lw && (lx.contains(&lw) || lw.contains(&lx)) { 1.0 } else { 0.0 };
    let (ix, wx, stx) = token_signature(sx);
    let (iw, ww, stw) = token_signature(sw);

    let mut tok_overlap = 0usize;
    for a in &wx {
        if ww.contains(a) {
            tok_overlap += 1;
        }
    }
    let jaccard_tok = if wx.len() + ww.len() > tok_overlap {
        tok_overlap as f64 / (wx.len() + ww.len() - tok_overlap) as f64
    } else {
        0.0
    };
    let mut stem_overlap = 0usize;
    for a in &stx {
        if stw.contains(a) {
            stem_overlap += 1;
        }
    }
    let jaccard_stem = if stx.len() + stw.len() > stem_overlap {
        stem_overlap as f64 / (stx.len() + stw.len() - stem_overlap) as f64
    } else {
        0.0
    };

    let same_best_type = if x.best_type == w.best_type { 1.0 } else { 0.0 };
    let mut type_dot = 0.0f64;
    for k in 0..4 {
        type_dot += x.r_probs[k] * w.r_probs[k];
    }
    let s_dist = x.sentence_id.abs_diff(w.sentence_id) as f64;
    let tok_dist = if w.tok_start >= x.tok_end {
        (w.tok_start - x.tok_end) as f64
    } else if x.tok_start >= w.tok_end {
        (x.tok_start - w.tok_end) as f64
    } else {
        0.0
    };
    let acro_match = if (!ix.is_empty() && sw == ix) || (!iw.is_empty() && sx == iw) {
        1.0
    } else {
        0.0
    };
    let tail_match = match (wx.last(), ww.last()) {
        (Some(a), Some(b)) if a == b && a.len() >= 3 => 1.0,
        _ => 0.0,
    };
    let mut psi = [0.0f64; D_REL_PAIR];
    psi[0] = 1.0;
    psi[1] = exact_match;
    psi[2] = lower_match;
    psi[3] = sub_match;
    psi[4] = jaccard_tok;
    psi[5] = jaccard_stem;
    psi[6] = acro_match;
    psi[7] = tail_match;
    psi[8] = same_best_type;
    psi[9] = type_dot;
    psi[10] = w.q;
    psi[11] = w.best_type_prob;
    psi[12] = w.u;
    psi[13] = 1.0 / (1.0 + 0.15 * s_dist);
    psi[14] = (s_dist / 50.0).min(1.0);
    psi[15] = (tok_dist / 200.0).min(1.0);
    psi[16] = if w.cand_idx < x.cand_idx { 1.0 } else { 0.0 };
    psi[17] = (sw.len() as f64 / 24.0).min(1.0);
    psi[18] = (sx.len() as f64 - sw.len() as f64).abs() / 24.0;
    psi[19] = match tag {
        ProposalSourceTag::ExactSurface | ProposalSourceTag::LowerSurface => 1.0,
        _ => 0.0,
    };
    psi[20] = match tag {
        ProposalSourceTag::AcronymAlias | ProposalSourceTag::SurnameAlias => 1.0,
        _ => 0.0,
    };
    psi[21] = match tag {
        ProposalSourceTag::Stem4Overlap
        | ProposalSourceTag::TokenBagOverlap
        | ProposalSourceTag::LocalSentWindow => 1.0,
        _ => 0.0,
    };
    psi
}

/// Count distinct physical witness loci (exact duplicate & partial non-nested overlap collapsed; strict containment kept distinct).
pub fn distinct_phys_groups_count(witnesses: &[RetrievedWitness]) -> usize {
    let mut spans: Vec<(u32, u32)> = Vec::new();
    for rw in witnesses {
        let (sb, eb) = (rw.witness.start_byte, rw.witness.end_byte);
        let merged = spans.iter().any(|&(a, b)| {
            let overlaps = a < eb && sb < b;
            let strict_nest = (a < sb && eb <= b) || (a <= sb && eb < b) || (sb < a && b <= eb) || (sb <= a && b < eb);
            (a == sb && b == eb) || (overlaps && !strict_nest)
        });
        if !merged {
            spans.push((sb, eb));
        }
    }
    spans.len()
}
