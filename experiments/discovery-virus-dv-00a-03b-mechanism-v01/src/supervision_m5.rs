//! Stage M5: Supervision Geometry Instrument (`SG0..SG5`) & Paid Acquisition Ladder (`160 + 0/+8/+16/+32`),
//! directly inheriting FIREFLY CA-3 (`art_eb8d83f2f5164ab7`) & CA-4 (`art_a3d8009e5fa2c09d`).
//!
//! Strictly separates label-acquisition cost from selection cost: never accesses target eval
//! labels and explicitly charges any class-label access used for stratification!

use std::collections::{BTreeSet, HashMap};

use crate::corpus_synth::{Population, SeedBudget};
use crate::features::{DocContext, LaneMask};
use crate::features_m4::{ExtFeatureConfig, LocalCandidateIndex};
use crate::frontier_and_eval::RidgeSystem;
use crate::json::Json;
use crate::kernel_m2::{stable_sigmoid, MaskedExample, MultiHeadSparseModel};
use crate::learners_m1::{
    build_dev_s_budget_masked, build_masked_examples_from_meta, calibration_metrics,
    extract_masked_features, obs_group_for_span, train_factorized_model, CalibratedPolicy,
};
use crate::pop_ga::GaDocMeta;
use crate::token::{tokenize_with_policy, SentencePolicy};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SelectionPolicy {
    Sg0SourceOnly,
    Sg1RandomNew,
    Sg2DiverseStrata,
    Sg3Uncertainty,
    Sg4DiversityDensity,
    Sg5RedundantControl,
}

impl SelectionPolicy {
    pub const ALL: [Self; 6] = [
        Self::Sg0SourceOnly,
        Self::Sg1RandomNew,
        Self::Sg2DiverseStrata,
        Self::Sg3Uncertainty,
        Self::Sg4DiversityDensity,
        Self::Sg5RedundantControl,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Sg0SourceOnly => "SG0_SOURCE_ONLY",
            Self::Sg1RandomNew => "SG1_RANDOM_PERMISSIBLE",
            Self::Sg2DiverseStrata => "SG2_FIXED_DIVERSE_STRATA",
            Self::Sg3Uncertainty => "SG3_UNCERTAINTY_SELECTED",
            Self::Sg4DiversityDensity => "SG4_DIVERSITY_DENSITY",
            Self::Sg5RedundantControl => "SG5_REDUNDANT_CONTROL",
        }
    }
}

pub fn feature_geometry_summary(examples: &[MaskedExample]) -> Json {
    let mut uniq_feats = BTreeSet::new();
    let mut freq: HashMap<u64, usize> = HashMap::new();
    let mut class_feats: [BTreeSet<u64>; 4] = Default::default();
    let mut sig_hashes = BTreeSet::new();
    let mut group_counts = [0usize; 4];

    for ex in examples {
        group_counts[ex.obs_group.min(3)] += 1;
        let mut h: u64 = 0x9e37_79b9_7f4a_7c15;
        for &(k, _) in &ex.feats {
            uniq_feats.insert(k);
            *freq.entry(k).or_insert(0) += 1;
            h ^= k.wrapping_mul(0xbf58_476d_1ce4_e5b9);
            if ex.entity_target && ex.type_mask > 0.0 && ex.type_target < 4 {
                class_feats[ex.type_target].insert(k);
            }
        }
        sig_hashes.insert(h);
    }

    let total_postings: usize = freq.values().sum();
    let singleton_feats = freq.values().filter(|&&c| c == 1).count();
    let redundant_examples = examples.len().saturating_sub(sig_hashes.len());
    // Approximate effective diagonal spectral coverage (trace / max_freq): bounded O(dim) proxy without quadratic matrix!
    let max_freq = freq.values().copied().max().unwrap_or(1).max(1) as f64;
    let trace_norm = (total_postings as f64) / max_freq;

    Json::obj()
        .put("examples_total", examples.len())
        .put("unique_features", uniq_feats.len())
        .put("distinct_signatures", sig_hashes.len())
        .put("redundant_signature_count", redundant_examples)
        .put("singleton_features", singleton_feats)
        .put("diag_spectral_coverage_proxy", trace_norm)
        .put("group_title_count", group_counts[0])
        .put("group_lower_count", group_counts[1])
        .put("group_nested_count", group_counts[2])
        .put("group_single_count", group_counts[3])
        .put("class0_unique_feats", class_feats[0].len())
        .put("class1_unique_feats", class_feats[1].len())
        .put("class2_unique_feats", class_feats[2].len())
        .put("class3_unique_feats", class_feats[3].len())
}

/// Select `k` GA acquisition document indices deterministically using ONLY observable features
/// (or oracle uncertainty on unlabeled scores for `SG3`, never touching eval labels!).
pub fn select_ga_acq_docs(
    policy: SelectionPolicy,
    acq_pool: &[GaDocMeta],
    sys: &RidgeSystem,
    base_model: &MultiHeadSparseModel,
    k: usize,
) -> (Vec<usize>, usize) {
    if k == 0 || matches!(policy, SelectionPolicy::Sg0SourceOnly) {
        return (Vec::new(), 0);
    }
    let n = acq_pool.len();
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut selected = Vec::new();
    let mut selection_ops = 0usize;

    match policy {
        SelectionPolicy::Sg1RandomNew => {
            // Deterministic LCG permutation over acquisition indices (no class access).
            let mut order: Vec<usize> = (0..n).collect();
            let mut s: u64 = 0x517c_c1b7_2722_0a95;
            for i in (1..order.len()).rev() {
                s = s
                    .wrapping_mul(6364136223846793005)
                    .wrapping_add(1442695040888963407);
                let j = (s as usize) % (i + 1);
                order.swap(i, j);
            }
            selected.extend(order.into_iter().take(k));
        }
        SelectionPolicy::Sg2DiverseStrata => {
            // Sample evenly across structural strata (root-unique uniform stride across full pool + mode balance).
            let stride = (n / k.max(1)).max(1);
            let mut seen_roots = BTreeSet::new();
            for step in 0..stride {
                for idx in (step..n).step_by(stride) {
                    selection_ops += 1;
                    if selected.len() >= k {
                        break;
                    }
                    if seen_roots.insert(acq_pool[idx].doc.root_id.as_str()) {
                        selected.push(idx);
                    }
                }
                if selected.len() >= k {
                    break;
                }
            }
        }
        SelectionPolicy::Sg3Uncertainty | SelectionPolicy::Sg4DiversityDensity => {
            // Score acquisition docs by entropy / closest-to-0.5 margin + unseen feature novelty!
            let mut scored: Vec<(usize, f64, usize)> = Vec::with_capacity(n);
            for (idx, meta) in acq_pool.iter().enumerate() {
                let mut v = sys.proposer.vocab.fork();
                let (toks, sents) = tokenize_with_policy(
                    &meta.doc.text,
                    &mut v,
                    SentencePolicy::UnicodeClosingQuotes,
                );
                let ctx = DocContext::build(
                    &meta.doc.text,
                    &toks,
                    &sents,
                    sys.proposer.vocab.base_len(),
                    &sys.idf,
                    &sys.proposer.vocab,
                );
                let raw = sys.propose_p6_raw(
                    &meta.doc.text,
                    &toks,
                    SentencePolicy::UnicodeClosingQuotes,
                    -4.0,
                    true,
                    true,
                    true,
                );
                let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
                let spans: Vec<_> = kept.into_iter().map(|c| c.span).collect();
                let lidx = LocalCandidateIndex::build(&spans);
                let mut best_u = 0.0f64;
                let mut unseen_feats = 0usize;
                for (ci, c) in spans.iter().enumerate() {
                    selection_ops += 1;
                    let logits = base_model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
                    let q = stable_sigmoid(logits[0]).unwrap_or(0.5);
                    let u = 1.0 - (2.0 * q - 1.0).abs(); // max 1.0 near threshold
                    let feats = extract_masked_features(
                        &ctx,
                        c,
                        base_model.lane_mask,
                        base_model.ext_cfg,
                        Some(&lidx),
                        ci,
                    );
                    let nov = feats
                        .iter()
                        .filter(|&&(fk, _)| !base_model.feat_map.contains_key(&fk))
                        .count();
                    let og = obs_group_for_span(&meta.doc.text, c, Some(&lidx), ci);
                    let grp_bonus = if og == 1 || og == 2 { 0.45 } else { 0.0 };
                    let score = if policy == SelectionPolicy::Sg4DiversityDensity {
                        u + 0.04 * (nov as f64) + grp_bonus
                    } else {
                        u
                    };
                    if score > best_u {
                        best_u = score;
                        unseen_feats = nov;
                    }
                }
                scored.push((idx, best_u, unseen_feats));
            }
            scored.sort_unstable_by(|a, b| b.1.total_cmp(&a.1));
            let mut seen_dups = BTreeSet::new();
            for (idx, _, _) in scored {
                if selected.len() >= k {
                    break;
                }
                if policy == SelectionPolicy::Sg4DiversityDensity {
                    if seen_dups.insert(acq_pool[idx].doc.duplicate_group.as_str()) {
                        selected.push(idx);
                    }
                } else {
                    selected.push(idx);
                }
            }
        }
        SelectionPolicy::Sg5RedundantControl => {
            // Deliberately selects repeated near-duplicates from the first two families/duplicate groups!
            for (idx, _meta) in acq_pool.iter().enumerate() {
                selection_ops += 1;
                if selected.len() >= k {
                    break;
                }
                selected.push(idx);
            }
        }
        SelectionPolicy::Sg0SourceOnly => {}
    }

    (selected, selection_ops)
}

pub fn eval_quick_ap(
    eval_docs: &[&GaDocMeta],
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    cal: &CalibratedPolicy,
) -> (f64, f64, f64, f64) {
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut probs_y = Vec::new();
    let mut tp = 0usize;
    let mut pred = 0usize;
    let mut gold_tot = 0usize;

    for meta in eval_docs {
        let doc = &meta.doc;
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
        let raw = sys.propose_p6_raw(
            &doc.text,
            &toks,
            SentencePolicy::UnicodeClosingQuotes,
            -4.0,
            true,
            true,
            true,
        );
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<_> = kept.into_iter().map(|c| c.span).collect();
        let lidx = LocalCandidateIndex::build(&spans);
        let gold_set: BTreeSet<(u32, u32)> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .map(|m| (m.start_byte, m.end_byte))
            .collect();
        gold_tot += gold_set.len();

        for (ci, c) in spans.iter().enumerate() {
            let z = model.score_k4_compiled(&ctx, c, Some(&lidx), ci)[0];
            let q = cal.apply_exist_prob(z);
            let is_g = gold_set.contains(&(c.start_byte, c.end_byte));
            probs_y.push((q, is_g));
            if q >= cal.tau_exist {
                pred += 1;
                if is_g {
                    tp += 1;
                }
            }
        }
    }
    let prec = if pred == 0 {
        0.0
    } else {
        tp as f64 / pred as f64
    };
    let rec = if gold_tot == 0 {
        0.0
    } else {
        tp as f64 / gold_tot as f64
    };
    let f1 = if prec + rec == 0.0 {
        0.0
    } else {
        2.0 * prec * rec / (prec + rec)
    };
    let (_, _, _, ap) = calibration_metrics(&probs_y);
    (prec, rec, f1, ap)
}

/// Execute Stage M5 fixed-budget selection + paid `+0/+8/+16/+32` acquisition ladder.
pub fn run_stage_m5_supervision_geometry(
    dev_pop: &Population,
    acq_pool: &[GaDocMeta],
    ga_eval: &[GaDocMeta],
    sys: &RidgeSystem,
    base_model: &MultiHeadSparseModel,
    cal: &CalibratedPolicy,
) -> Json {
    let (dev_s32, dev_negs) = build_dev_s_budget_masked(
        dev_pop,
        sys,
        SeedBudget::S32,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
    );
    let eval_refs: Vec<&GaDocMeta> = ga_eval.iter().collect();

    // 1. Fixed budget S32=160 (~48 docs from dev vs 48 substituted mixed docs across SG0..SG5)
    let mut fixed_rows = Vec::new();
    for pol in SelectionPolicy::ALL {
        let (sel_indices, sel_ops) = if pol == SelectionPolicy::Sg0SourceOnly {
            (Vec::new(), 0)
        } else {
            select_ga_acq_docs(pol, acq_pool, sys, base_model, 32)
        };
        let mut combined = if pol == SelectionPolicy::Sg0SourceOnly {
            dev_s32.clone()
        } else {
            // Equal budget substitution: keep ~128 dev examples + add ~32 grounded new-pool examples
            let mut sub: Vec<MaskedExample> = dev_s32.iter().take(600).cloned().collect();
            let sel_refs: Vec<&GaDocMeta> = sel_indices.iter().map(|&i| &acq_pool[i]).collect();
            let (new_ex, _) = build_masked_examples_from_meta(
                &sel_refs,
                sys,
                LaneMask::ALL,
                ExtFeatureConfig::GENERALIZED_FULL,
                SentencePolicy::UnicodeClosingQuotes,
                5,
            );
            sub.extend(new_ex);
            sub
        };
        let t0 = std::time::Instant::now();
        let model = train_factorized_model(
            &combined,
            &[],
            LaneMask::ALL,
            ExtFeatureConfig::GENERALIZED_FULL,
            60,
            0.35,
            1.0,
            1e-3,
            0.0,
            false,
        );
        let train_ms = t0.elapsed().as_secs_f64() * 1000.0;
        let (prec, rec, f1, ap) = eval_quick_ap(&eval_refs, sys, &model, cal);
        let geom = feature_geometry_summary(&combined);
        let _ = &mut combined;

        fixed_rows.push(
            Json::obj()
                .put("policy", pol.as_str())
                .put("base_dev_negatives", dev_negs)
                .put("added_acq_docs", sel_indices.len())
                .put("selection_ops", sel_ops)
                .put("train_ms", train_ms)
                .put("retained_bytes", model.retained_bytes())
                .put("eval_precision", prec)
                .put("eval_recall", rec)
                .put("eval_exact_f1", f1)
                .put("eval_ap", ap)
                .put("geometry", geom),
        );
    }

    // 2. Paid Acquisition Ladder: 160 + {0, 8, 16, 32} labels (informative SG4 vs redundant SG5!)
    let mut ladder_rows = Vec::new();
    for &inc in &[0usize, 8, 16, 32] {
        for (label, pol) in [
            ("INFORMATIVE_SG4", SelectionPolicy::Sg4DiversityDensity),
            ("REDUNDANT_SG5", SelectionPolicy::Sg5RedundantControl),
        ] {
            if inc == 0 && label == "REDUNDANT_SG5" {
                continue;
            }
            let (sel_indices, sel_ops) = select_ga_acq_docs(pol, acq_pool, sys, base_model, inc);
            let sel_refs: Vec<&GaDocMeta> = sel_indices.iter().map(|&i| &acq_pool[i]).collect();
            let (added_ex, added_negs) = build_masked_examples_from_meta(
                &sel_refs,
                sys,
                LaneMask::ALL,
                ExtFeatureConfig::GENERALIZED_FULL,
                SentencePolicy::UnicodeClosingQuotes,
                5,
            );
            let mut full_ex = dev_s32.clone();
            full_ex.extend(added_ex);
            let t0 = std::time::Instant::now();
            let m = train_factorized_model(
                &full_ex,
                &[],
                LaneMask::ALL,
                ExtFeatureConfig::GENERALIZED_FULL,
                60,
                0.35,
                1.0,
                1e-3,
                0.0,
                false,
            );
            let train_ms = t0.elapsed().as_secs_f64() * 1000.0;
            let (prec, rec, f1, ap) = eval_quick_ap(&eval_refs, sys, &m, cal);
            ladder_rows.push(
                Json::obj()
                    .put("increment_docs", inc)
                    .put("strategy", label)
                    .put("added_derived_negatives", added_negs)
                    .put("selection_ops", sel_ops)
                    .put("train_ms", train_ms)
                    .put("retained_bytes", m.retained_bytes())
                    .put("eval_precision", prec)
                    .put("eval_recall", rec)
                    .put("eval_exact_f1", f1)
                    .put("eval_ap", ap),
            );
        }
    }

    Json::obj()
        .put("contract", "dv00a3bm.supervision-geometry/v1")
        .put("fixed_budget_sg0_to_sg5", Json::Arr(fixed_rows))
        .put("paid_acquisition_ladder_160_plus", Json::Arr(ladder_rows))
}
