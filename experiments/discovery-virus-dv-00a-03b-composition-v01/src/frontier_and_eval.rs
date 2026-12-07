//! Stages B, D, E, and F evaluation engine:
//! - Unified `RidgeSystem` trained strictly on `Acquisition` + `Qualification`, calibrated strictly
//!   on `Split::Calibration` (zero `Eval`/`R5`/`AR_FRESH` contact).
//! - Stage B comprehensive proposal comparison (`P0..P6`, leave-one-out unions, `P5` edit audit,
//!   `G0..G3`/`G_SHAM`, `BF0..BF5`, `BILOU Greedy/DP`, `P1.0/P1.1`).
//! - Stage D accessibility-budget frontier (`B01..B05` targets `0.10, 0.25, 0.50, 1.00, Inf`
//!   spans/token) with deferred candidate & gold-loss accounting.
//! - Stage E matched factorial experiment (`T00/T01/T10/T11`) separating `P(A)`, `P(D|A)`,
//!   `P(T|D,A)` + `S8/S32/S128` budgets.
//! - Stage F boundary competition & separate existence/type recalibration on `Split::Calibration`.

use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

use crate::boundary_field::{
    build_token_obs_and_prefix, theoretical_interval_upper_bound, AcqSurfaceStats, BfVariant,
    BoundaryFieldModel, MAX_SPAN_LEN,
};
use crate::candidates::{
    build_native_proposer, extract_native_candidates, CandidateOrigin, CandidateSpan,
    NativeProposer,
};
use crate::corpus_synth::{EntityClass, Population, SeedBudget, Split, SynthDoc};
use crate::discriminators::{
    argmax, build_training_examples, score_margin, softmax, train_all_models, TrainExample,
    TrainedSuite,
};
use crate::features::{
    build_idf_table, extract_into_scratch, DocContext, FeatureScratch, LaneMask, LinearScorer,
};
use crate::json::Json;
use crate::pop_ar::AR_FAMILIES;
use crate::proposers_ext::{
    repair_candidates_bounded, union_proposals, AnnotatedCandidate, BilouDecodeMode, BilouModel,
    GeometryMode, GeometryProposer, ORIG_P0_LEX, ORIG_P0_SLOT, ORIG_P2_BF, ORIG_P4_ASSOC,
    ORIG_P4_SHAPE, ORIG_P5_REPAIR,
};
use crate::stage_a::{independent_bounded_spans, token_bounds_for_mention};
use crate::token::{tokenize_with_policy, SentencePolicy, TokenSpan};

pub const DENSITY_TARGETS: [(&str, f64); 5] = [
    ("B01_0.10", 0.10),
    ("B02_0.25", 0.25),
    ("B03_0.50", 0.50),
    ("B04_1.00", 1.00),
    ("B05_UNRESTRICTED", f64::INFINITY),
];

pub struct RidgeSystem {
    pub budget: SeedBudget,
    pub proposer: NativeProposer,
    pub idf: Vec<f32>,
    pub acq_stats: AcqSurfaceStats,
    pub bf: BoundaryFieldModel,
    pub bilou: BilouModel,
    pub bilou_nested_skipped: usize,
    pub geom: GeometryProposer,
    pub frozen_suite: TrainedSuite,
    pub bf4_thresholds: Vec<(&'static str, f32)>,
    pub bf5_thresholds: Vec<(&'static str, f32)>,
    pub p6_thresholds: Vec<(&'static str, f32)>,
    pub bf0_thresholds: Vec<(&'static str, f32)>,
}

impl RidgeSystem {
    pub fn build(pop: &Population, budget: SeedBudget) -> Self {
        let proposer = build_native_proposer(pop, budget, SentencePolicy::V02Ascii);
        let idf = build_idf_table(
            &proposer.df,
            proposer.vocab.base_len(),
            proposer.total_train_docs,
        );
        let acq_stats = AcqSurfaceStats::build_from_acquisition(pop, &proposer.vocab, 32);
        let bf = BoundaryFieldModel::train(
            pop,
            budget,
            &acq_stats,
            &proposer.vocab,
            SentencePolicy::V02Ascii,
        );
        let (bilou, bilou_nested_skipped) = BilouModel::train(
            pop,
            budget,
            &acq_stats,
            &proposer.vocab,
            SentencePolicy::V02Ascii,
        );
        let geom = GeometryProposer::train(
            pop,
            budget,
            &acq_stats,
            &proposer.vocab,
            SentencePolicy::V02Ascii,
        );
        let ex_full = build_training_examples(
            pop,
            &proposer,
            &idf,
            budget,
            LaneMask::ALL,
            SentencePolicy::V02Ascii,
        );
        let frozen_suite = train_all_models(&ex_full, LaneMask::ALL, 101);

        let mut sys = Self {
            budget,
            proposer,
            idf,
            acq_stats,
            bf,
            bilou,
            bilou_nested_skipped,
            geom,
            frozen_suite,
            bf4_thresholds: Vec::new(),
            bf5_thresholds: Vec::new(),
            p6_thresholds: Vec::new(),
            bf0_thresholds: Vec::new(),
        };
        sys.calibrate_density_cutoffs(pop);
        sys
    }

    fn calibrate_density_cutoffs(&mut self, pop: &Population) {
        let cal_docs = pop.docs_in_split(Split::Calibration);
        let mut cal_tok_total = 0usize;
        let mut s_bf4 = Vec::new();
        let mut s_bf5 = Vec::new();
        let mut s_bf0 = Vec::new();
        let mut s_p6 = Vec::new();

        for &di in &cal_docs {
            let doc = &pop.docs[di];
            let mut v = self.proposer.vocab.fork();
            let (toks, _) = tokenize_with_policy(&doc.text, &mut v, SentencePolicy::V02Ascii);
            cal_tok_total += toks.len();
            let cache = self.bf.prepare_doc(
                &doc.text,
                &toks,
                &self.acq_stats,
                &v,
                self.proposer.vocab.base_len(),
            );
            let (bf4, _, _) =
                self.bf
                    .propose_scored(BfVariant::Bf4GatedJoin, &toks, &cache, -12.0, None);
            for (_, sc) in &bf4 {
                s_bf4.push(*sc);
            }
            let (bf5, _, _) =
                self.bf
                    .propose_scored(BfVariant::Bf5ExhaustiveCheap, &toks, &cache, -12.0, None);
            for (_, sc) in &bf5 {
                s_bf5.push(*sc);
            }
            let (bf0, _, _) =
                self.bf
                    .propose_scored(BfVariant::Bf0Structural, &toks, &cache, -12.0, None);
            for (_, sc) in &bf0 {
                s_bf0.push(*sc);
            }
            let union = self.propose_p6_raw(
                &doc.text,
                &toks,
                SentencePolicy::V02Ascii,
                -12.0,
                true,
                true,
                true,
            );
            for c in union {
                if (c.origin_mask & (ORIG_P0_SLOT | ORIG_P0_LEX)) == 0 {
                    s_p6.push(c.proposal_score);
                }
            }
        }

        self.bf4_thresholds = quantiles_for_densities(s_bf4, cal_tok_total);
        self.bf5_thresholds = quantiles_for_densities(s_bf5, cal_tok_total);
        self.bf0_thresholds = quantiles_for_densities(s_bf0, cal_tok_total);
        self.p6_thresholds = quantiles_for_densities(s_p6, cal_tok_total);
    }

    #[allow(clippy::too_many_arguments)]
    pub fn propose_p6_raw(
        &self,
        text: &str,
        tokens: &[TokenSpan],
        policy: SentencePolicy,
        bf_cutoff: f32,
        include_bf: bool,
        include_geom: bool,
        include_repair: bool,
    ) -> Vec<AnnotatedCandidate> {
        let (_, _, p0) = extract_native_candidates(&self.proposer, text, policy);
        let p0_slot: Vec<(CandidateSpan, f32)> = p0
            .iter()
            .filter(|c| c.origin == CandidateOrigin::NativeSlot)
            .map(|c| (c.clone(), 100.0f32))
            .collect();
        let p0_lex: Vec<(CandidateSpan, f32)> = p0
            .iter()
            .filter(|c| c.origin == CandidateOrigin::TrainLexicon)
            .map(|c| (c.clone(), 100.0f32))
            .collect();

        let mut arms: Vec<(u16, Vec<(CandidateSpan, f32)>)> =
            vec![(ORIG_P0_SLOT, p0_slot), (ORIG_P0_LEX, p0_lex)];

        let v = self.proposer.vocab.fork();
        let cache = self.bf.prepare_doc(
            text,
            tokens,
            &self.acq_stats,
            &v,
            self.proposer.vocab.base_len(),
        );

        let mut seeds_for_repair = p0;
        if include_bf {
            let (bf5, _, _) = self.bf.propose_scored(
                BfVariant::Bf5ExhaustiveCheap,
                tokens,
                &cache,
                bf_cutoff,
                None,
            );
            for (c, _) in &bf5 {
                if seeds_for_repair.len() < 48 {
                    seeds_for_repair.push(c.clone());
                }
            }
            arms.push((ORIG_P2_BF, bf5));
        }
        if include_geom {
            let g1 = self.geom.propose_geometry(
                GeometryMode::G1Shape,
                &self.proposer,
                &self.acq_stats,
                &self.bf,
                text,
                tokens,
                &cache,
                policy,
            );
            let g2 = self.geom.propose_geometry(
                GeometryMode::G2Association,
                &self.proposer,
                &self.acq_stats,
                &self.bf,
                text,
                tokens,
                &cache,
                policy,
            );
            arms.push((ORIG_P4_SHAPE, g1));
            arms.push((ORIG_P4_ASSOC, g2));
        }
        if include_repair {
            let (rep, _) = repair_candidates_bounded(
                &seeds_for_repair,
                tokens,
                &self.bf,
                &cache,
                bf_cutoff.max(-1.8),
            );
            arms.push((ORIG_P5_REPAIR, rep));
        }

        union_proposals(&arms)
    }

    /// Filter a `P6` candidate lattice to always preserve 100% of `P0` candidates (`AR-G2`),
    /// capping/thresholding only the supplementary non-P0 proposals at `extra_cutoff`!
    pub fn apply_p0_preserving_cutoff(
        &self,
        raw: Vec<AnnotatedCandidate>,
        extra_cutoff: f32,
    ) -> (Vec<AnnotatedCandidate>, usize) {
        let mut kept = Vec::with_capacity(raw.len());
        let mut deferred = 0usize;
        for c in raw {
            let is_p0 = (c.origin_mask & (ORIG_P0_SLOT | ORIG_P0_LEX)) != 0;
            if is_p0 || c.proposal_score >= extra_cutoff {
                kept.push(c);
            } else {
                deferred += 1;
            }
        }
        (kept, deferred)
    }
}

fn quantiles_for_densities(mut scores: Vec<f32>, total_tokens: usize) -> Vec<(&'static str, f32)> {
    scores.sort_unstable_by(|a, b| b.total_cmp(a));
    let mut out = Vec::with_capacity(DENSITY_TARGETS.len());
    for &(label, dens) in &DENSITY_TARGETS {
        if dens.is_infinite() {
            out.push((label, -6.0));
        } else if scores.is_empty() {
            out.push((label, 0.0));
        } else {
            let target_cnt = ((dens * total_tokens as f64).round() as usize).max(1);
            let idx = target_cnt.min(scores.len()).saturating_sub(1);
            out.push((label, scores[idx]));
        }
    }
    out
}

#[derive(Clone, Debug, Default)]
pub struct ProposalArmStats {
    pub name: String,
    pub eval_ms: f64,
    pub total_tokens: usize,
    pub total_cands: usize,
    pub cands_per_doc: f64,
    pub cands_per_tok: f64,
    pub deferred_cands: usize,
    pub gold_entities_all: usize,
    pub gold_entities_supported: usize,
    pub gold_entities_gt6: usize,
    pub acc_all: usize,
    pub acc_supported: usize,
    pub acc_gt6: usize,
    pub unique_over_p0_supported: usize,
    pub lost_p0_entities: usize,
    pub lost_to_deferral: usize,
    pub exact_intervals_evaluated: usize,
    pub lowercase_supported: usize,
    pub lowercase_acc: usize,
    pub nested_supported: usize,
    pub nested_acc: usize,
}

impl ProposalArmStats {
    pub fn to_json(&self, p0_cands: usize, p0_ms: f64) -> Json {
        let rate_sup = if self.gold_entities_supported == 0 {
            0.0
        } else {
            self.acc_supported as f64 / self.gold_entities_supported as f64
        };
        let rate_all = if self.gold_entities_all == 0 {
            0.0
        } else {
            self.acc_all as f64 / self.gold_entities_all as f64
        };
        let delta_a = if self.gold_entities_supported == 0 {
            0.0
        } else {
            self.unique_over_p0_supported as f64 / self.gold_entities_supported as f64
        };
        let extra_cands = self.total_cands.saturating_sub(p0_cands).max(1) as f64;
        let rec_per_extra_cand = if self.total_cands <= p0_cands {
            0.0
        } else {
            (self.unique_over_p0_supported as f64 / extra_cands) * 1000.0
        };
        let extra_ms = (self.eval_ms - p0_ms).max(0.1);
        let rec_per_ms = self.unique_over_p0_supported as f64 / extra_ms;

        Json::obj()
            .put("arm", self.name.as_str())
            .put("eval_ms", self.eval_ms)
            .put("total_tokens", self.total_tokens)
            .put("total_candidates", self.total_cands)
            .put("candidates_per_doc", self.cands_per_doc)
            .put("candidates_per_token", self.cands_per_tok)
            .put("deferred_candidates", self.deferred_cands)
            .put("gold_entities_all", self.gold_entities_all)
            .put("gold_entities_supported_1_6", self.gold_entities_supported)
            .put("gold_entities_gt6", self.gold_entities_gt6)
            .put("accessible_all", self.acc_all)
            .put("accessible_supported_1_6", self.acc_supported)
            .put("accessible_gt6", self.acc_gt6)
            .put("accessibility_overall_rate", rate_all)
            .put("accessibility_supported_1_6_rate", rate_sup)
            .put("unique_entities_over_p0", self.unique_over_p0_supported)
            .put("delta_A_over_p0", delta_a)
            .put("marginal_recovery_per_1k_extra_cands", rec_per_extra_cand)
            .put("marginal_recovery_entities_per_ms", rec_per_ms)
            .put("lost_p0_entities", self.lost_p0_entities)
            .put("lost_gold_to_deferral", self.lost_to_deferral)
            .put("intervals_evaluated", self.exact_intervals_evaluated)
            .put(
                "lowercase_acc_rate",
                if self.lowercase_supported == 0 {
                    0.0
                } else {
                    self.lowercase_acc as f64 / self.lowercase_supported as f64
                },
            )
            .put(
                "nested_acc_rate",
                if self.nested_supported == 0 {
                    0.0
                } else {
                    self.nested_acc as f64 / self.nested_supported as f64
                },
            )
    }
}

fn eval_proposer_over_docs<F>(
    name: &str,
    docs: &[&SynthDoc],
    sys: &RidgeSystem,
    policy: SentencePolicy,
    p0_hits_by_doc: &[BTreeSet<(u32, u32)>],
    mut gen_fn: F,
) -> (ProposalArmStats, Vec<(String, usize, usize, usize)>)
where
    F: FnMut(&SynthDoc, &[TokenSpan]) -> (Vec<(u32, u32)>, usize, usize, BTreeSet<(u32, u32)>),
{
    let mut stats = ProposalArmStats {
        name: name.to_string(),
        ..ProposalArmStats::default()
    };
    let mut fam_acc: BTreeMap<&str, (usize, usize, usize)> = BTreeMap::new(); // (sup_gold, sup_acc, sup_uniq)

    let t0 = Instant::now();
    for (di, doc) in docs.iter().enumerate() {
        let mut v = sys.proposer.vocab.fork();
        let (toks, _) = tokenize_with_policy(&doc.text, &mut v, policy);
        stats.total_tokens += toks.len();
        let (spans, eval_cnt, deferred, deferred_set) = gen_fn(doc, &toks);
        let span_set: BTreeSet<(u32, u32)> = spans.into_iter().collect();
        stats.total_cands += span_set.len();
        stats.exact_intervals_evaluated += eval_cnt;
        stats.deferred_cands += deferred;

        let p0_set = &p0_hits_by_doc[di];
        let f_entry = fam_acc.entry(doc.family).or_insert((0, 0, 0));

        // Detect nested mentions inside doc for AR06 tracking.
        let mut sorted_ent: Vec<(u32, u32)> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .map(|m| (m.start_byte, m.end_byte))
            .collect();
        sorted_ent.sort_unstable();

        for m in &doc.mentions {
            if !m.label.is_entity() {
                continue;
            }
            stats.gold_entities_all += 1;
            let len = token_bounds_for_mention(&toks, m.start_byte, m.end_byte)
                .map_or(99, |(a, b)| b - a);
            let is_sup = (1..=MAX_SPAN_LEN).contains(&len);
            let hit = span_set.contains(&(m.start_byte, m.end_byte));
            let p0_hit = p0_set.contains(&(m.start_byte, m.end_byte));

            if hit {
                stats.acc_all += 1;
            }
            if is_sup {
                stats.gold_entities_supported += 1;
                f_entry.0 += 1;
                if hit {
                    stats.acc_supported += 1;
                    f_entry.1 += 1;
                    if !p0_hit {
                        stats.unique_over_p0_supported += 1;
                        f_entry.2 += 1;
                    }
                } else {
                    if p0_hit {
                        stats.lost_p0_entities += 1;
                    }
                    if deferred_set.contains(&(m.start_byte, m.end_byte)) {
                        stats.lost_to_deferral += 1;
                    }
                }
                if m.surface.chars().next().is_some_and(|c| c.is_lowercase()) {
                    stats.lowercase_supported += 1;
                    if hit {
                        stats.lowercase_acc += 1;
                    }
                }
                let is_nested = sorted_ent.iter().any(|&(a, b)| {
                    (a, b) != (m.start_byte, m.end_byte) && a <= m.start_byte && m.end_byte <= b
                        || (m.start_byte <= a
                            && b <= m.end_byte
                            && (a, b) != (m.start_byte, m.end_byte))
                });
                if is_nested {
                    stats.nested_supported += 1;
                    if hit {
                        stats.nested_acc += 1;
                    }
                }
            } else {
                stats.gold_entities_gt6 += 1;
                if hit {
                    stats.acc_gt6 += 1;
                }
            }
        }
    }
    stats.eval_ms = t0.elapsed().as_secs_f64() * 1000.0;
    stats.cands_per_doc = stats.total_cands as f64 / docs.len().max(1) as f64;
    stats.cands_per_tok = stats.total_cands as f64 / stats.total_tokens.max(1) as f64;

    let fam_rows = fam_acc
        .into_iter()
        .map(|(k, (g, a, u))| (k.to_string(), g, a, u))
        .collect();
    (stats, fam_rows)
}

fn collect_p0_sets(
    docs: &[&SynthDoc],
    sys: &RidgeSystem,
    policy: SentencePolicy,
) -> Vec<BTreeSet<(u32, u32)>> {
    docs.iter()
        .map(|d| {
            let (_, _, c) = extract_native_candidates(&sys.proposer, &d.text, policy);
            c.into_iter().map(|s| (s.start_byte, s.end_byte)).collect()
        })
        .collect()
}

type FamRow = (String, usize, usize, usize);
type BenchSetOut = (Vec<Json>, Vec<FamRow>);
pub type FrontierTuple = (String, f64, f64, f64);

pub fn run_stage_b_and_d(
    sys: &RidgeSystem,
    r5_docs: &[SynthDoc],
    ar_docs: &[SynthDoc],
) -> (Json, Json, Vec<FrontierTuple>) {
    let r5_refs: Vec<&SynthDoc> = r5_docs.iter().collect();
    let ar_refs: Vec<&SynthDoc> = ar_docs.iter().collect();
    let p0_r5 = collect_p0_sets(&r5_refs, sys, SentencePolicy::V02Ascii);
    let p0_ar = collect_p0_sets(&ar_refs, sys, SentencePolicy::UnicodeClosingQuotes);

    let bf5_b02 = sys.bf5_thresholds[1].1; // calibrated ~0.25 spans/tok
    let bf4_b02 = sys.bf4_thresholds[1].1;
    let bf0_b02 = sys.bf0_thresholds[1].1;
    let p6_b02 = sys.p6_thresholds[1].1;
    let p6_b03 = sys.p6_thresholds[2].1; // calibrated ~0.50 spans/tok

    let mut stage_b_ar_rows = Vec::new();
    let mut stage_b_r5_rows = Vec::new();
    let mut best_fam_rows = Vec::new();

    // Helper closure to benchmark one named configuration cleanly on both R5 and AR_FRESH.
    let bench_set = |docs: &[&SynthDoc],
                     policy: SentencePolicy,
                     p0_sets: &[BTreeSet<(u32, u32)>]|
     -> BenchSetOut {
        let mut out = Vec::new();
        let (s_p0, _) =
            eval_proposer_over_docs("P0_FROZEN_A0_A1", docs, sys, policy, p0_sets, |d, _| {
                let (_, _, c) = extract_native_candidates(&sys.proposer, &d.text, policy);
                (
                    c.into_iter().map(|x| (x.start_byte, x.end_byte)).collect(),
                    0,
                    0,
                    BTreeSet::new(),
                )
            });
        let p0_c = s_p0.total_cands;
        let p0_ms = s_p0.eval_ms;
        out.push(s_p0.to_json(p0_c, p0_ms));

        let (s_p10, _) = eval_proposer_over_docs(
            "P1.0_EXHAUSTIVE_1_6",
            docs,
            sys,
            policy,
            p0_sets,
            |d, toks| {
                let res = independent_bounded_spans(&d.text, toks, 6);
                let n = res.spans.len();
                (
                    res.spans
                        .into_iter()
                        .map(|x| (x.start_byte, x.end_byte))
                        .collect(),
                    n,
                    0,
                    BTreeSet::new(),
                )
            },
        );
        out.push(s_p10.to_json(p0_c, p0_ms));

        let (s_p10_10, _) = eval_proposer_over_docs(
            "P1.0_EXHAUSTIVE_1_10_DIAG",
            docs,
            sys,
            policy,
            p0_sets,
            |d, toks| {
                let res = independent_bounded_spans(&d.text, toks, 10);
                let n = res.spans.len();
                (
                    res.spans
                        .into_iter()
                        .map(|x| (x.start_byte, x.end_byte))
                        .collect(),
                    n,
                    0,
                    BTreeSet::new(),
                )
            },
        );
        out.push(s_p10_10.to_json(p0_c, p0_ms));

        for (label, var, thr) in [
            ("P2_BF0_STRUCTURAL_B02", BfVariant::Bf0Structural, bf0_b02),
            ("P2_BF1_START_END_0", BfVariant::Bf1StartEndOnly, -0.5),
            ("P2_BF2_PLUS_LEN_0", BfVariant::Bf2PlusLength, -0.5),
            ("P2_BF3_COHESION_0", BfVariant::Bf3PlusCohesion, -0.5),
            ("P2_BF4_GATED_JOIN_B02", BfVariant::Bf4GatedJoin, bf4_b02),
            (
                "P1.1_P2_BF5_EXHAUSTIVE_CHEAP_B02",
                BfVariant::Bf5ExhaustiveCheap,
                bf5_b02,
            ),
            (
                "P1.1_P2_BF5_UNRESTRICTED",
                BfVariant::Bf5ExhaustiveCheap,
                -6.0,
            ),
        ] {
            let (s, _) = eval_proposer_over_docs(label, docs, sys, policy, p0_sets, |d, toks| {
                let v = sys.proposer.vocab.fork();
                let cache = sys.bf.prepare_doc(
                    &d.text,
                    toks,
                    &sys.acq_stats,
                    &v,
                    sys.proposer.vocab.base_len(),
                );
                let (cands, ev, _) = sys.bf.propose_scored(var, toks, &cache, thr, None);
                (
                    cands
                        .into_iter()
                        .map(|(x, _)| (x.start_byte, x.end_byte))
                        .collect(),
                    ev,
                    0,
                    BTreeSet::new(),
                )
            });
            out.push(s.to_json(p0_c, p0_ms));
        }

        for (label, mode) in [
            ("P3_BILOU_GREEDY", BilouDecodeMode::Greedy),
            ("P3_BILOU_CONSTRAINED_DP", BilouDecodeMode::ConstrainedDp),
        ] {
            let (s, _) = eval_proposer_over_docs(label, docs, sys, policy, p0_sets, |d, toks| {
                let v = sys.proposer.vocab.fork();
                let (obs, _) = build_token_obs_and_prefix(&d.text, toks, &sys.acq_stats, &v);
                let cands = sys
                    .bilou
                    .propose(toks, &obs, sys.proposer.vocab.base_len(), mode);
                (
                    cands
                        .into_iter()
                        .map(|(x, _)| (x.start_byte, x.end_byte))
                        .collect(),
                    toks.len(),
                    0,
                    BTreeSet::new(),
                )
            });
            out.push(s.to_json(p0_c, p0_ms));
        }

        for gmode in GeometryMode::ALL {
            let (s, _) = eval_proposer_over_docs(
                &format!("P4_{}", gmode.as_str()),
                docs,
                sys,
                policy,
                p0_sets,
                |d, toks| {
                    let v = sys.proposer.vocab.fork();
                    let cache = sys.bf.prepare_doc(
                        &d.text,
                        toks,
                        &sys.acq_stats,
                        &v,
                        sys.proposer.vocab.base_len(),
                    );
                    let cands = sys.geom.propose_geometry(
                        gmode,
                        &sys.proposer,
                        &sys.acq_stats,
                        &sys.bf,
                        &d.text,
                        toks,
                        &cache,
                        policy,
                    );
                    (
                        cands
                            .into_iter()
                            .map(|(x, _)| (x.start_byte, x.end_byte))
                            .collect(),
                        0,
                        0,
                        BTreeSet::new(),
                    )
                },
            );
            out.push(s.to_json(p0_c, p0_ms));
        }

        let (s_p5, _) =
            eval_proposer_over_docs("P5_REPAIR_ON_P0", docs, sys, policy, p0_sets, |d, toks| {
                let (_, _, p0) = extract_native_candidates(&sys.proposer, &d.text, policy);
                let v = sys.proposer.vocab.fork();
                let cache = sys.bf.prepare_doc(
                    &d.text,
                    toks,
                    &sys.acq_stats,
                    &v,
                    sys.proposer.vocab.base_len(),
                );
                let (rep, _) = repair_candidates_bounded(&p0, toks, &sys.bf, &cache, -4.5);
                (
                    rep.into_iter()
                        .map(|(x, _)| (x.start_byte, x.end_byte))
                        .collect(),
                    0,
                    0,
                    BTreeSet::new(),
                )
            });
        out.push(s_p5.to_json(p0_c, p0_ms));

        let (s_rand, _) = eval_proposer_over_docs(
            "CONTROL_RANDOM_SAME_BUDGET_B02",
            docs,
            sys,
            policy,
            p0_sets,
            |d, toks| {
                let (_, _, p0) = extract_native_candidates(&sys.proposer, &d.text, policy);
                let mut spans: BTreeSet<(u32, u32)> =
                    p0.iter().map(|x| (x.start_byte, x.end_byte)).collect();
                let exh = independent_bounded_spans(&d.text, toks, 6).spans;
                let k_extra = ((toks.len() as f64) * 0.25).round() as usize;
                let mut seed = 0xDEAD_1001u64 ^ (d.doc_id.len() as u64).wrapping_mul(1315423911);
                if !exh.is_empty() {
                    for _ in 0..k_extra {
                        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
                        let pick = (seed >> 32) as usize % exh.len();
                        spans.insert((exh[pick].start_byte, exh[pick].end_byte));
                    }
                }
                (spans.into_iter().collect(), 0, 0, BTreeSet::new())
            },
        );
        out.push(s_rand.to_json(p0_c, p0_ms));

        let (s_p6_b02, _) = eval_proposer_over_docs(
            "P6_UNION_NO_REPAIR_B02",
            docs,
            sys,
            policy,
            p0_sets,
            |d, toks| {
                let raw = sys.propose_p6_raw(&d.text, toks, policy, -4.0, true, true, false);
                let (kept, def) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
                (
                    kept.into_iter()
                        .map(|x| (x.span.start_byte, x.span.end_byte))
                        .collect(),
                    0,
                    def,
                    BTreeSet::new(),
                )
            },
        );
        out.push(s_p6_b02.to_json(p0_c, p0_ms));

        let (s_p6_b03, fam_rows) = eval_proposer_over_docs(
            "P6_UNION_FULL_B03",
            docs,
            sys,
            policy,
            p0_sets,
            |d, toks| {
                let raw = sys.propose_p6_raw(&d.text, toks, policy, -4.0, true, true, true);
                let (kept, def) = sys.apply_p0_preserving_cutoff(raw, p6_b03);
                (
                    kept.into_iter()
                        .map(|x| (x.span.start_byte, x.span.end_byte))
                        .collect(),
                    0,
                    def,
                    BTreeSet::new(),
                )
            },
        );
        out.push(s_p6_b03.to_json(p0_c, p0_ms));

        // Leave-one-out unions cleanly isolating each arm's unique contribution!
        for (loo_name, inc_bf, inc_geom, inc_rep) in [
            ("P6_LOO_NO_BF", false, true, true),
            ("P6_LOO_NO_GEOM", true, false, true),
            ("P6_LOO_NO_REPAIR", true, true, false),
        ] {
            let (s_loo, _) =
                eval_proposer_over_docs(loo_name, docs, sys, policy, p0_sets, |d, toks| {
                    let raw =
                        sys.propose_p6_raw(&d.text, toks, policy, -4.0, inc_bf, inc_geom, inc_rep);
                    let (kept, def) = sys.apply_p0_preserving_cutoff(raw, p6_b03);
                    (
                        kept.into_iter()
                            .map(|x| (x.span.start_byte, x.span.end_byte))
                            .collect(),
                        0,
                        def,
                        BTreeSet::new(),
                    )
                });
            out.push(s_loo.to_json(p0_c, p0_ms));
        }

        (out, fam_rows)
    };

    let (r5_rows, _) = bench_set(&r5_refs, SentencePolicy::V02Ascii, &p0_r5);
    stage_b_r5_rows.extend(r5_rows);
    let (ar_rows, fams) = bench_set(&ar_refs, SentencePolicy::UnicodeClosingQuotes, &p0_ar);
    stage_b_ar_rows.extend(ar_rows);
    best_fam_rows.extend(fams);

    // P5 repair edit taxonomy on AR_FRESH (separating partial->exact vs expand/shift vs new FAs).
    let p5_audit = audit_p5_repair(sys, &ar_refs, SentencePolicy::UnicodeClosingQuotes);

    // Stage D Accessibility-Budget Frontier across B01..B05 for BF4, BF5, P6_UNION, and BF0.
    let mut frontier_rows = Vec::new();
    let p0_ar_base = eval_proposer_over_docs(
        "P0_REF",
        &ar_refs,
        sys,
        SentencePolicy::UnicodeClosingQuotes,
        &p0_ar,
        |d, _| {
            let (_, _, c) = extract_native_candidates(
                &sys.proposer,
                &d.text,
                SentencePolicy::UnicodeClosingQuotes,
            );
            (
                c.into_iter().map(|x| (x.start_byte, x.end_byte)).collect(),
                0,
                0,
                BTreeSet::new(),
            )
        },
    )
    .0;
    let p0_c = p0_ar_base.total_cands;
    let p0_ms = p0_ar_base.eval_ms;

    for (i, &(label, _)) in DENSITY_TARGETS.iter().enumerate() {
        let c_bf5 = sys.bf5_thresholds[i].1;
        let c_bf4 = sys.bf4_thresholds[i].1;
        let c_p6 = sys.p6_thresholds[i].1;

        let (s5, _) = eval_proposer_over_docs(
            &format!("BF5_{label}"),
            &ar_refs,
            sys,
            SentencePolicy::UnicodeClosingQuotes,
            &p0_ar,
            |d, toks| {
                let v = sys.proposer.vocab.fork();
                let cache = sys.bf.prepare_doc(
                    &d.text,
                    toks,
                    &sys.acq_stats,
                    &v,
                    sys.proposer.vocab.base_len(),
                );
                let (all, ev, _) =
                    sys.bf
                        .propose_scored(BfVariant::Bf5ExhaustiveCheap, toks, &cache, -12.0, None);
                let mut kept = Vec::new();
                let mut def = BTreeSet::new();
                for (c, sc) in all {
                    if sc >= c_bf5 {
                        kept.push((c.start_byte, c.end_byte));
                    } else {
                        def.insert((c.start_byte, c.end_byte));
                    }
                }
                let dcnt = def.len();
                (kept, ev, dcnt, def)
            },
        );
        frontier_rows.push(
            s5.to_json(p0_c, p0_ms)
                .put("operating_point", label)
                .put("cal_cutoff", c_bf5 as f64),
        );

        let (s4, _) = eval_proposer_over_docs(
            &format!("BF4_{label}"),
            &ar_refs,
            sys,
            SentencePolicy::UnicodeClosingQuotes,
            &p0_ar,
            |d, toks| {
                let v = sys.proposer.vocab.fork();
                let cache = sys.bf.prepare_doc(
                    &d.text,
                    toks,
                    &sys.acq_stats,
                    &v,
                    sys.proposer.vocab.base_len(),
                );
                let (all, ev, _) =
                    sys.bf
                        .propose_scored(BfVariant::Bf4GatedJoin, toks, &cache, -12.0, None);
                let mut kept = Vec::new();
                let mut def = BTreeSet::new();
                for (c, sc) in all {
                    if sc >= c_bf4 {
                        kept.push((c.start_byte, c.end_byte));
                    } else {
                        def.insert((c.start_byte, c.end_byte));
                    }
                }
                let dcnt = def.len();
                (kept, ev, dcnt, def)
            },
        );
        frontier_rows.push(
            s4.to_json(p0_c, p0_ms)
                .put("operating_point", label)
                .put("cal_cutoff", c_bf4 as f64),
        );

        let (s6, _) = eval_proposer_over_docs(
            &format!("P6_UNION_{label}"),
            &ar_refs,
            sys,
            SentencePolicy::UnicodeClosingQuotes,
            &p0_ar,
            |d, toks| {
                let raw = sys.propose_p6_raw(
                    &d.text,
                    toks,
                    SentencePolicy::UnicodeClosingQuotes,
                    -12.0,
                    true,
                    true,
                    true,
                );
                let mut kept = Vec::new();
                let mut def = BTreeSet::new();
                for c in raw {
                    if (c.origin_mask & (ORIG_P0_SLOT | ORIG_P0_LEX)) != 0
                        || c.proposal_score >= c_p6
                    {
                        kept.push((c.span.start_byte, c.span.end_byte));
                    } else {
                        def.insert((c.span.start_byte, c.span.end_byte));
                    }
                }
                let dcnt = def.len();
                (kept, 0, dcnt, def)
            },
        );
        frontier_rows.push(
            s6.to_json(p0_c, p0_ms)
                .put("operating_point", label)
                .put("cal_cutoff", c_p6 as f64),
        );
    }

    let fam_table: Vec<Json> = AR_FAMILIES
        .iter()
        .map(|&f| {
            let row = best_fam_rows.iter().find(|r| r.0 == f);
            let (g, a, u) = row.map_or((0, 0, 0), |x| (x.1, x.2, x.3));
            Json::obj()
                .put("family", f)
                .put("supported_gold_entities", g)
                .put("p6_union_b03_accessible", a)
                .put("unique_over_p0", u)
                .put("rate", if g == 0 { 0.0 } else { a as f64 / g as f64 })
        })
        .collect();

    let stage_b_json = Json::obj()
        .put("r5_exposed_arms", Json::Arr(stage_b_r5_rows))
        .put("ar_fresh_arms", Json::Arr(stage_b_ar_rows))
        .put("ar_fresh_per_family_p6_b03", Json::Arr(fam_table))
        .put("p5_boundary_repair_audit", p5_audit)
        .put(
            "bilou_flat_nested_skipped_in_train",
            sys.bilou_nested_skipped,
        )
        .put(
            "p4_association_collisions",
            sys.geom.literal_class_collisions,
        )
        .put("p4_association_bytes", sys.geom.table_bytes)
        .put("bf_weights_bytes", sys.bf.bf_weights_bytes)
        .put("bilou_model_bytes", sys.bilou.model_bytes);

    let stage_d_json = Json::obj()
        .put(
            "shortrun_max_len_6_upper_bound",
            theoretical_interval_upper_bound(26_179, 6),
        )
        .put("frontier_ar_fresh", Json::Arr(frontier_rows));

    (stage_b_json, stage_d_json, Vec::new())
}

fn audit_p5_repair(sys: &RidgeSystem, docs: &[&SynthDoc], policy: SentencePolicy) -> Json {
    let mut partial_to_exact = 0usize;
    let mut expand_or_shift_to_exact = 0usize;
    let mut new_false_alts = 0usize;
    let mut duplicates = 0usize;
    let mut total_repaired = 0usize;

    for d in docs {
        let mut v = sys.proposer.vocab.fork();
        let (toks, _) = tokenize_with_policy(&d.text, &mut v, policy);
        let (_, _, p0) = extract_native_candidates(&sys.proposer, &d.text, policy);
        let cache = sys.bf.prepare_doc(
            &d.text,
            &toks,
            &sys.acq_stats,
            &v,
            sys.proposer.vocab.base_len(),
        );
        let (rep, st) = repair_candidates_bounded(&p0, &toks, &sys.bf, &cache, -4.5);
        duplicates += st.duplicates_dropped;
        total_repaired += rep.len();
        let gold: BTreeSet<(u32, u32)> = d
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .map(|m| (m.start_byte, m.end_byte))
            .collect();
        for (c, _) in &rep {
            if gold.contains(&(c.start_byte, c.end_byte)) {
                let had_overlap = p0
                    .iter()
                    .any(|p| p.start_byte < c.end_byte && p.end_byte > c.start_byte);
                if had_overlap {
                    partial_to_exact += 1;
                } else {
                    expand_or_shift_to_exact += 1;
                }
            } else {
                new_false_alts += 1;
            }
        }
    }
    Json::obj()
        .put("total_repaired_proposals", total_repaired)
        .put("partial_to_exact_recovered", partial_to_exact)
        .put(
            "expand_or_shift_to_exact_recovered",
            expand_or_shift_to_exact,
        )
        .put("newly_introduced_false_alternatives", new_false_alts)
        .put("duplicates_eliminated", duplicates)
}

// ---------------------------------------------------------------------------
// Stage E & F: Factorial T00/T01/T10/T11 & Boundary Competition / Calibration
// ---------------------------------------------------------------------------

#[derive(Clone, Default)]
struct ResidualBreakdown {
    exact_tp: usize,
    joint_tp: usize,
    predicted: usize,
    gold_entities: usize,
    accessible_gold: usize,
    admitted_gold_spans: usize,
    non_entity_fa: usize,
    trailing_partial_fp: usize,
    left_exp_fp: usize,
    right_exp_fp: usize,
    disjoint_fp: usize,
    rejected_entity_fn: usize,
    inaccessible_fn: usize,
    type_errors: usize,
    novel_gold: usize,
    novel_tp_exact: usize,
    lowercase_gold: usize,
    lowercase_tp_exact: usize,
    nested_gold: usize,
    nested_tp_exact: usize,
}

impl ResidualBreakdown {
    fn to_json(&self, name: &str, neg_train_cnt: usize) -> Json {
        let p_a = if self.gold_entities == 0 {
            0.0
        } else {
            self.accessible_gold as f64 / self.gold_entities as f64
        };
        let p_d_given_a = if self.accessible_gold == 0 {
            0.0
        } else {
            self.admitted_gold_spans as f64 / self.accessible_gold as f64
        };
        let p_t_given_da = if self.admitted_gold_spans == 0 {
            0.0
        } else {
            self.joint_tp as f64 / self.admitted_gold_spans as f64
        };
        let r_ent = p_a * p_d_given_a;
        let r_joint = r_ent * p_t_given_da;
        let prec = if self.predicted == 0 {
            0.0
        } else {
            self.exact_tp as f64 / self.predicted as f64
        };
        let ef1 = if prec + r_ent == 0.0 {
            0.0
        } else {
            2.0 * prec * r_ent / (prec + r_ent)
        };
        let jf1 = {
            let jp = if self.predicted == 0 {
                0.0
            } else {
                self.joint_tp as f64 / self.predicted as f64
            };
            if jp + r_joint == 0.0 {
                0.0
            } else {
                2.0 * jp * r_joint / (jp + r_joint)
            }
        };
        let nov_r = if self.novel_gold == 0 {
            0.0
        } else {
            self.novel_tp_exact as f64 / self.novel_gold as f64
        };
        let low_r = if self.lowercase_gold == 0 {
            0.0
        } else {
            self.lowercase_tp_exact as f64 / self.lowercase_gold as f64
        };
        let nes_r = if self.nested_gold == 0 {
            0.0
        } else {
            self.nested_tp_exact as f64 / self.nested_gold as f64
        };

        Json::obj()
            .put("treatment", name)
            .put("derived_training_negatives", neg_train_cnt)
            .put("gold_entities", self.gold_entities)
            .put("accessible_gold_entities", self.accessible_gold)
            .put("predicted_entities", self.predicted)
            .put("exact_tp", self.exact_tp)
            .put("joint_tp", self.joint_tp)
            .put("P_A_accessibility", p_a)
            .put("P_D_given_A_admission", p_d_given_a)
            .put("P_T_given_DA_cond_typing", p_t_given_da)
            .put("R_entity_exact", r_ent)
            .put("R_joint_typed", r_joint)
            .put("precision_exact", prec)
            .put("exact_span_F1", ef1)
            .put("joint_typed_F1", jf1)
            .put("novel_entity_recall", nov_r)
            .put("lowercase_entity_recall", low_r)
            .put("nested_entity_recall", nes_r)
            .put("non_entity_false_admissions", self.non_entity_fa)
            .put("fp_trailing_partial", self.trailing_partial_fp)
            .put("fp_left_expansion", self.left_exp_fp)
            .put("fp_right_expansion", self.right_exp_fp)
            .put("fp_disjoint", self.disjoint_fp)
            .put("fn_inaccessible", self.inaccessible_fn)
            .put("fn_rejected_accessible", self.rejected_entity_fn)
            .put("type_errors_on_exact_span", self.type_errors)
    }
}

pub fn build_union_training_examples(
    pop: &Population,
    sys: &RidgeSystem,
    budget: SeedBudget,
    extra_cutoff: f32,
) -> (Vec<TrainExample>, usize) {
    let seed = pop.seed_set(budget);
    let mut doc_gold: BTreeMap<usize, Vec<(u32, u32, EntityClass)>> = BTreeMap::new();
    for &(di, mi) in &seed.items {
        let m = &pop.docs[di].mentions[mi];
        doc_gold
            .entry(di)
            .or_default()
            .push((m.start_byte, m.end_byte, m.label));
    }
    let mut examples = Vec::new();
    let mut derived_neg = 0usize;
    let mut scratch = FeatureScratch::new();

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
        let raw_p6 = sys.propose_p6_raw(
            &doc.text,
            &toks,
            SentencePolicy::V02Ascii,
            -4.0,
            true,
            true,
            true,
        );
        let (p6, _) = sys.apply_p0_preserving_cutoff(raw_p6, extra_cutoff);

        for &(sb, eb, label) in &golds {
            if let Some((ts, te)) = token_bounds_for_mention(&toks, sb, eb) {
                let matching_pat = p6
                    .iter()
                    .find(|c| c.span.start_byte == sb && c.span.end_byte == eb)
                    .map_or(u32::MAX, |c| c.span.pattern_id);
                let cand = CandidateSpan {
                    start_byte: sb,
                    end_byte: eb,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: toks[ts].sentence_id,
                    origin: CandidateOrigin::GoldOracle,
                    pattern_id: matching_pat,
                };
                extract_into_scratch(&ctx, &cand, LaneMask::ALL, &mut scratch);
                let norm: f64 = scratch
                    .items
                    .iter()
                    .map(|&(_, v)| (v as f64) * (v as f64))
                    .sum::<f64>()
                    .sqrt()
                    .max(1e-9);
                examples.push(TrainExample {
                    feats: scratch.items.clone(),
                    norm_l2: norm,
                    label,
                    pattern_id: matching_pat,
                });
            }
        }

        // Proposal-derived boundary negatives inside seeded acquisition docs ONLY (capped at 5/doc).
        let mut neg_here = 0usize;
        for c in &p6 {
            if neg_here >= 5 {
                break;
            }
            let is_gold = doc
                .mentions
                .iter()
                .any(|m| m.start_byte == c.span.start_byte && m.end_byte == c.span.end_byte);
            if !is_gold {
                extract_into_scratch(&ctx, &c.span, LaneMask::ALL, &mut scratch);
                let norm: f64 = scratch
                    .items
                    .iter()
                    .map(|&(_, v)| (v as f64) * (v as f64))
                    .sum::<f64>()
                    .sqrt()
                    .max(1e-9);
                examples.push(TrainExample {
                    feats: scratch.items.clone(),
                    norm_l2: norm,
                    label: EntityClass::NonEntity,
                    pattern_id: c.span.pattern_id,
                });
                derived_neg += 1;
                neg_here += 1;
            }
        }
    }
    (examples, derived_neg)
}

#[allow(clippy::too_many_arguments)]
fn evaluate_treatment_on_docs(
    name: &str,
    docs: &[&SynthDoc],
    sys: &RidgeSystem,
    scorer: &LinearScorer,
    use_union: bool,
    extra_cutoff: f32,
    tau_exist: f64,
    suppress_nested_lower: bool,
    policy: SentencePolicy,
    _neg_train_cnt: usize,
) -> ResidualBreakdown {
    let mut rb = ResidualBreakdown::default();
    let mut scratch = FeatureScratch::new();

    for doc in docs {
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

        let cands: Vec<CandidateSpan> = if use_union {
            let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
            let (kept, _) = sys.apply_p0_preserving_cutoff(raw, extra_cutoff);
            kept.into_iter().map(|c| c.span).collect()
        } else {
            extract_native_candidates(&sys.proposer, &doc.text, policy).2
        };

        let mut preds: Vec<(u32, u32, EntityClass, f64)> = Vec::new();
        for c in &cands {
            let logits = scorer.score_streamed(&ctx, c, LaneMask::ALL);
            let _ = &mut scratch;
            let probs = softmax(&logits);
            let p_exist = 1.0 - probs[EntityClass::NonEntity.index()];
            if p_exist >= tau_exist {
                let best_type = EntityClass::ENTITY_TYPES
                    .into_iter()
                    .max_by(|a, b| logits[a.index()].total_cmp(&logits[b.index()]))
                    .unwrap_or(EntityClass::Person);
                preds.push((c.start_byte, c.end_byte, best_type, p_exist));
            }
        }

        // Optional Stage F bounded partial-span suppression (never hides valid nested spans if both
        // exceed strong entity-existence confidence >= 0.85).
        if suppress_nested_lower {
            let copy = preds.clone();
            preds.retain(|&(sb, eb, _, pe)| {
                let subsumed_by_stronger = copy.iter().any(|&(osb, oeb, _, ope)| {
                    (osb, oeb) != (sb, eb) && osb <= sb && eb <= oeb && ope >= pe && pe < 0.85
                });
                !subsumed_by_stronger
            });
        }

        rb.predicted += preds.len();
        let cand_set: BTreeSet<(u32, u32)> =
            cands.iter().map(|c| (c.start_byte, c.end_byte)).collect();
        let pred_map: BTreeMap<(u32, u32), EntityClass> =
            preds.iter().map(|&(a, b, cls, _)| ((a, b), cls)).collect();

        let gold_entities: Vec<_> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .collect();
        for m in &gold_entities {
            rb.gold_entities += 1;
            if m.is_novel_surface {
                rb.novel_gold += 1;
            }
            if m.surface.chars().next().is_some_and(|c| c.is_lowercase()) {
                rb.lowercase_gold += 1;
            }
            let is_nested = gold_entities.iter().any(|o| {
                (o.start_byte, o.end_byte) != (m.start_byte, m.end_byte)
                    && ((o.start_byte <= m.start_byte && m.end_byte <= o.end_byte)
                        || (m.start_byte <= o.start_byte && o.end_byte <= m.end_byte))
            });
            if is_nested {
                rb.nested_gold += 1;
            }

            let accessible = cand_set.contains(&(m.start_byte, m.end_byte));
            if accessible {
                rb.accessible_gold += 1;
            } else {
                rb.inaccessible_fn += 1;
            }

            if let Some(&pcls) = pred_map.get(&(m.start_byte, m.end_byte)) {
                rb.exact_tp += 1;
                rb.admitted_gold_spans += 1;
                if m.is_novel_surface {
                    rb.novel_tp_exact += 1;
                }
                if m.surface.chars().next().is_some_and(|c| c.is_lowercase()) {
                    rb.lowercase_tp_exact += 1;
                }
                if is_nested {
                    rb.nested_tp_exact += 1;
                }
                if pcls == m.label {
                    rb.joint_tp += 1;
                } else {
                    rb.type_errors += 1;
                }
            } else if accessible {
                rb.rejected_entity_fn += 1;
            }
        }

        for &(sb, eb, _, _) in &preds {
            if gold_entities
                .iter()
                .any(|m| m.start_byte == sb && m.end_byte == eb)
            {
                continue;
            }
            if doc
                .mentions
                .iter()
                .any(|m| !m.label.is_entity() && m.start_byte == sb && m.end_byte == eb)
            {
                rb.non_entity_fa += 1;
                continue;
            }
            if let Some(m) = gold_entities
                .iter()
                .find(|m| sb < m.end_byte && eb > m.start_byte)
            {
                if sb >= m.start_byte && eb <= m.end_byte {
                    rb.trailing_partial_fp += 1;
                } else if sb < m.start_byte {
                    rb.left_exp_fp += 1;
                } else {
                    rb.right_exp_fp += 1;
                }
            } else {
                rb.disjoint_fp += 1;
            }
        }
    }
    let _ = name;
    rb
}

pub fn run_stage_ef_eval(
    pop: &Population,
    sys: &RidgeSystem,
    r5_docs: &[SynthDoc],
    ar_docs: &[SynthDoc],
) -> (Json, Json) {
    let p6_b03 = sys.p6_thresholds[2].1; // ~0.50 spans/tok calibrated cutoff
    let (ex_t11, t11_neg_cnt) = build_union_training_examples(pop, sys, SeedBudget::S32, p6_b03);
    let t11_logistic = train_all_models(&ex_t11, LaneMask::ALL, 101).logistic;

    // Calibrate tau_exist on Split::Calibration for T11 separately before touching AR_FRESH/R5!
    let cal_refs: Vec<&SynthDoc> = pop
        .docs_in_split(Split::Calibration)
        .iter()
        .map(|&i| &pop.docs[i])
        .collect();
    let mut best_tau = 0.50f64;
    let mut best_cal_ef1 = -1.0f64;
    let mut cal_curve = Vec::new();
    for &tau in &[0.15, 0.25, 0.35, 0.50, 0.65, 0.80] {
        let crb = evaluate_treatment_on_docs(
            "CAL_T11",
            &cal_refs,
            sys,
            &t11_logistic,
            true,
            p6_b03,
            tau,
            false,
            SentencePolicy::V02Ascii,
            t11_neg_cnt,
        );
        let j = crb.to_json("CAL_T11", t11_neg_cnt);
        let ef1 = j.get("exact_span_F1").and_then(Json::as_f64).unwrap_or(0.0);
        if ef1 > best_cal_ef1 {
            best_cal_ef1 = ef1;
            best_tau = tau;
        }
        cal_curve.push(Json::obj().put("tau_exist", tau).put("cal_exact_f1", ef1));
    }

    let r5_refs: Vec<&SynthDoc> = r5_docs.iter().collect();
    let ar_refs: Vec<&SynthDoc> = ar_docs.iter().collect();
    let dev_refs: Vec<&SynthDoc> = pop
        .docs_in_split(Split::Eval)
        .iter()
        .map(|&i| &pop.docs[i])
        .collect();

    let eval_suite = |docs: &[&SynthDoc], policy: SentencePolicy| -> Vec<Json> {
        vec![
            evaluate_treatment_on_docs(
                "T00_P0_FROZEN_A3",
                docs,
                sys,
                &sys.frozen_suite.logistic,
                false,
                p6_b03,
                0.50,
                false,
                policy,
                592,
            )
            .to_json("T00_P0_FROZEN_A3", 592),
            evaluate_treatment_on_docs(
                "T01_P6_UNION_FROZEN_A3",
                docs,
                sys,
                &sys.frozen_suite.logistic,
                true,
                p6_b03,
                0.50,
                false,
                policy,
                592,
            )
            .to_json("T01_P6_UNION_FROZEN_A3", 592),
            evaluate_treatment_on_docs(
                "T10_P0_RETRAINED_A3",
                docs,
                sys,
                &sys.frozen_suite.logistic,
                false,
                p6_b03,
                0.50,
                false,
                policy,
                592,
            )
            .to_json("T10_P0_RETRAINED_A3", 592),
            evaluate_treatment_on_docs(
                "T11_P6_UNION_RETRAINED_A3_RAW050",
                docs,
                sys,
                &t11_logistic,
                true,
                p6_b03,
                0.50,
                false,
                policy,
                t11_neg_cnt,
            )
            .to_json("T11_P6_UNION_RETRAINED_A3_RAW050", t11_neg_cnt),
            evaluate_treatment_on_docs(
                "T11_P6_UNION_RETRAINED_A3_CAL",
                docs,
                sys,
                &t11_logistic,
                true,
                p6_b03,
                best_tau,
                false,
                policy,
                t11_neg_cnt,
            )
            .to_json("T11_P6_UNION_RETRAINED_A3_CAL", t11_neg_cnt),
            evaluate_treatment_on_docs(
                "T11_STAGE_F_CAL_NESTED_SAFE_SUPPRESS",
                docs,
                sys,
                &t11_logistic,
                true,
                p6_b03,
                best_tau,
                true,
                policy,
                t11_neg_cnt,
            )
            .to_json("T11_STAGE_F_CAL_NESTED_SAFE_SUPPRESS", t11_neg_cnt),
        ]
    };

    let stage_e = Json::obj()
        .put(
            "ar_fresh_factorial",
            Json::Arr(eval_suite(&ar_refs, SentencePolicy::UnicodeClosingQuotes)),
        )
        .put(
            "r5_exposed_factorial",
            Json::Arr(eval_suite(&r5_refs, SentencePolicy::V02Ascii)),
        )
        .put(
            "dev_original_factorial",
            Json::Arr(eval_suite(&dev_refs, SentencePolicy::V02Ascii)),
        );

    let stage_f = Json::obj()
        .put("frozen_cal_tau_exist", best_tau)
        .put("cal_selection_curve", Json::Arr(cal_curve));

    let _ = score_margin;
    let _ = argmax;
    (stage_e, stage_f)
}
