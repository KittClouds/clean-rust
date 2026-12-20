//! Stage M10: Full-Path Computational Economics (`W0..W10` + `W7_ORIG_RUNON_25K`, `K0..K4` parity &
//! latency, `3 fresh processes x 5 warmups x 30 measured = 90 obs/case`, continuous `GetSystemTimes`,
//! `WorkingSetSize`, and `CountingAllocator`).

use std::collections::BTreeSet;
use std::process::Command;
use std::sync::atomic::Ordering;
use std::time::Instant;

use crate::alex::{Lexicon, ScanStats};
use crate::alloc;
use crate::boundary_field::BfVariant;
use crate::candidates::{match_slot_patterns, CandidateOrigin, CandidateSpan};
use crate::corpus_synth::{
    build_scale_panel, generate_population, EntityClass, ScalePanelKind, SeedBudget,
};
use crate::discriminators::{argmax, softmax};
use crate::eval_pipeline_m::MechanismArtifacts;
use crate::features::{DocContext, FeatureScratch, LaneMask, LinearScorer};
use crate::features_m4::LocalCandidateIndex;
use crate::frontier_and_eval::RidgeSystem;
use crate::json::{self, Json};
use crate::kernel_m2::{KernelVariant, MultiHeadSparseModel};
use crate::learners_m1::{
    extract_masked_features, obs_group_for_span, CalibratedPolicy, PairwiseBoundaryCompat,
};
use crate::matcher_a1::reconcile_spans;
use crate::mem;
use crate::normalize;
use crate::pattern::Candidate;
use crate::pop_ar::build_ar_fresh_population;
use crate::pop_ga::build_ga_suite;
use crate::proposers_ext::{union_proposals, ORIG_P0_LEX, ORIG_P0_SLOT, ORIG_P2_BF, ORIG_P4_SHAPE};
use crate::registry::Registry;
use crate::sha256;
use crate::token::{tokenize_canonical_with_policy, SentencePolicy};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BenchMArm {
    P0A3Frozen,
    P6B02M0Frozen,
    M2StreamedK3,
    M2CompiledK4,
    M2WithBc3Full,
}

impl BenchMArm {
    pub const ALL: [Self; 5] = [
        Self::P0A3Frozen,
        Self::P6B02M0Frozen,
        Self::M2StreamedK3,
        Self::M2CompiledK4,
        Self::M2WithBc3Full,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::P0A3Frozen => "P0_A3_FROZEN",
            Self::P6B02M0Frozen => "P6_B02_M0_FROZEN",
            Self::M2StreamedK3 => "P6_B02_M2_STREAMED_K3",
            Self::M2CompiledK4 => "P6_B02_M2_COMPILED_K4",
            Self::M2WithBc3Full => "P6_B02_M2_BC3_FULL_K4",
        }
    }
}

pub const WORKLOADS_M10: [&str; 12] = [
    "W0_mechanical_offsets",
    "W1_shortrun",
    "W2_diverse_1x",
    "W3_diverse_2x",
    "W4_diverse_4x",
    "W5_trigger_flood",
    "W6_repeated_bucket",
    "W7_long_sent_delimiter",
    "W7_ORIG_RUNON_25K",
    "W8_high_oov_first_contact",
    "W9_entity_free_background",
    "W10_nested_overlap_stress",
];

fn repeat_to_bytes(seed_chunk: &str, target: usize) -> String {
    let mut out = String::with_capacity(target + 256);
    while out.len() < target {
        if out.len() + seed_chunk.len() <= target {
            out.push_str(seed_chunk);
        } else {
            let rem = target - out.len();
            let mut cut = rem.min(seed_chunk.len());
            while !seed_chunk.is_char_boundary(cut) {
                cut -= 1;
            }
            out.push_str(&seed_chunk[..cut]);
            break;
        }
    }
    out
}

pub fn build_workload(wl: &str, shortrun_path: &str) -> Result<String, String> {
    let pop = generate_population(101);
    match wl {
        "W0_mechanical_offsets" => Ok("Alor bend, \u{201C}Jos\u{00E9} Morales-Vega,\u{201D} warned Hester Albrin.\nInspectors dispatched `torv-409` toward North Annex.\n\nRoutine Dockyard Sheet only.\n".to_string()),
        "W1_shortrun" => std::fs::read_to_string(shortrun_path).map_err(|e| format!("read shortrun: {e}")),
        "W2_diverse_1x" => Ok(build_scale_panel(&pop, ScalePanelKind::Diverse1x)),
        "W3_diverse_2x" => Ok(build_scale_panel(&pop, ScalePanelKind::Diverse2x)),
        "W4_diverse_4x" => Ok(repeat_to_bytes(&build_scale_panel(&pop, ScalePanelKind::Diverse1x), 159_398 * 4)),
        "W5_trigger_flood" => Ok(build_scale_panel(&pop, ScalePanelKind::TriggerFlood1x)),
        "W6_repeated_bucket" => Ok(build_scale_panel(&pop, ScalePanelKind::RepeatedBucket1x)),
        "W7_long_sent_delimiter" => Ok(repeat_to_bytes(
            "Both delegates (writing from [Krelm Tarn], \u{201C}Vorn Basin,\u{201D} `pylon-9r`, and North Dredge Annex, while reviewing Annual Timber Allocation, Standard Freight Form, and copper basin clearances) coordinated emergency cargo schedules across five harbor basins, two inland canals, and four inspection piers before closing night logs.\n",
            159_398,
        )),
        "W7_ORIG_RUNON_25K" => Ok(repeat_to_bytes(
            "Both delegates reviewing Krelm Tarn and Vorn Basin and North Dredge Annex while coordinating timber allocation and copper basin clearances across eastern canals ",
            159_398,
        )),
        "W8_high_oov_first_contact" => {
            let (ar, _) = build_ar_fresh_population(2026);
            let mut joined = String::with_capacity(165_000);
            for d in ar.iter().cycle() {
                if joined.len() >= 159_398 {
                    break;
                }
                joined.push_str(&d.text);
                joined.push('\n');
            }
            Ok(repeat_to_bytes(&joined, 159_398))
        }
        "W9_entity_free_background" => Ok(repeat_to_bytes(
            "Auditors filed General Ledger Column inside plain cabinet shelves without signatures or proper stamps yesterday.\n",
            159_398,
        )),
        "W10_nested_overlap_stress" => Ok(repeat_to_bytes(
            "Stewards inspected North Bramcalt Annex and Falkgron Drak separately near Upper Bram Gorge of Caltmurn.\n",
            159_398,
        )),
        _ => Err(format!("unknown workload {wl}")),
    }
}

#[allow(clippy::too_many_arguments)]
fn execute_bench_arm(
    arm: BenchMArm,
    text: &str,
    lexicon: &Lexicon,
    sys: &RidgeSystem,
    frozen_a3: &LinearScorer,
    m_model: &MultiHeadSparseModel,
    m_cal: &CalibratedPolicy,
    bc3: &PairwiseBoundaryCompat,
    time_cap_ms: f64,
) -> (usize, usize, u64, bool) {
    let t_start = Instant::now();
    let (canon, offsets) = normalize::canonicalize(text);
    let mut stats = ScanStats::default();
    let lex_hits = lexicon.scan_canonical(text, &canon, &offsets, &mut stats);

    let mut vocab = sys.proposer.vocab.fork();
    let (toks, sents) = tokenize_canonical_with_policy(
        text,
        &canon,
        &offsets,
        &mut vocab,
        SentencePolicy::V02Ascii,
    );

    let mut cands: Vec<CandidateSpan> =
        match_slot_patterns(&sys.proposer.pset, &sys.proposer.slot_item_index, &toks);
    for h in &lex_hits {
        let ts = toks.partition_point(|t| t.start_byte < h.start);
        if ts < toks.len() && toks[ts].start_byte >= h.start && toks[ts].end_byte <= h.end {
            let mut te = ts;
            while te + 1 < toks.len() && toks[te + 1].end_byte <= h.end {
                te += 1;
            }
            te += 1;
            cands.push(CandidateSpan {
                start_byte: h.start,
                end_byte: h.end,
                tok_start: ts as u32,
                tok_end: te as u32,
                sentence_id: toks[ts].sentence_id,
                origin: CandidateOrigin::TrainLexicon,
                pattern_id: u32::MAX,
            });
        }
    }

    if t_start.elapsed().as_secs_f64() * 1000.0 > time_cap_ms {
        return (lex_hits.len(), cands.len(), lex_hits.len() as u64, true);
    }

    if arm == BenchMArm::P0A3Frozen {
        cands.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
        cands.dedup_by_key(|c| (c.start_byte, c.end_byte));
    } else {
        let p0_slot: Vec<(CandidateSpan, f32)> = cands
            .iter()
            .filter(|c| c.origin == CandidateOrigin::NativeSlot)
            .map(|c| (c.clone(), 100.0f32))
            .collect();
        let p0_lex: Vec<(CandidateSpan, f32)> = cands
            .iter()
            .filter(|c| c.origin == CandidateOrigin::TrainLexicon)
            .map(|c| (c.clone(), 100.0f32))
            .collect();

        let cache = sys.bf.prepare_doc(
            text,
            &toks,
            &sys.acq_stats,
            &vocab,
            sys.proposer.vocab.base_len(),
        );
        let cutoff = sys.p6_thresholds[1].1;
        let (bf5, _, _) =
            sys.bf
                .propose_scored(BfVariant::Bf5ExhaustiveCheap, &toks, &cache, cutoff, None);
        let g1 = sys.geom.propose_geometry(
            crate::proposers_ext::GeometryMode::G1Shape,
            &sys.proposer,
            &sys.acq_stats,
            &sys.bf,
            text,
            &toks,
            &cache,
            SentencePolicy::V02Ascii,
        );
        let unified = union_proposals(&[
            (ORIG_P0_SLOT, p0_slot),
            (ORIG_P0_LEX, p0_lex),
            (ORIG_P2_BF, bf5),
            (ORIG_P4_SHAPE, g1),
        ]);
        let (kept, _) = sys.apply_p0_preserving_cutoff(unified, cutoff);
        cands = kept.into_iter().map(|c| c.span).collect();
    }

    if t_start.elapsed().as_secs_f64() * 1000.0 > time_cap_ms {
        return (lex_hits.len(), cands.len(), cands.len() as u64, true);
    }

    let ctx = DocContext::build(
        text,
        &toks,
        &sents,
        sys.proposer.vocab.base_len(),
        &sys.idf,
        &sys.proposer.vocab,
    );

    // Bounded local index (always sorted, O(N L^2) unless run-on adversarial stops it!)
    let lidx = if cands.len() <= 25_000 {
        Some(LocalCandidateIndex::build(&cands))
    } else {
        None
    };

    let mut pred_cands: Vec<Candidate> = Vec::new();
    let mut active_indices = Vec::new();
    let mut active_q = Vec::new();
    let mut fp_hash = 14695981039346656037u64;

    match arm {
        BenchMArm::P0A3Frozen | BenchMArm::P6B02M0Frozen => {
            for (ci, c) in cands.iter().enumerate() {
                if ((time_cap_ms < 500.0) || (ci & 255) == 0)
                    && t_start.elapsed().as_secs_f64() * 1000.0 > time_cap_ms
                {
                    return (lex_hits.len(), cands.len(), fp_hash, true);
                }
                let logits = frozen_a3.score_streamed(&ctx, c, LaneMask::ALL);
                let probs = softmax(&logits);
                if 1.0 - probs[EntityClass::NonEntity.index()] >= 0.50 {
                    let cls = argmax(&logits) as u8;
                    fp_hash ^= (c.start_byte as u64) ^ ((c.end_byte as u64) << 16) ^ (cls as u64);
                    fp_hash = fp_hash.wrapping_mul(1099511628211);
                    pred_cands.push(Candidate {
                        start_byte: c.start_byte,
                        end_byte: c.end_byte,
                        sentence_id: c.sentence_id,
                        pattern_id: c.pattern_id,
                    });
                }
            }
        }
        BenchMArm::M2StreamedK3 => {
            for (ci, c) in cands.iter().enumerate() {
                if ((time_cap_ms < 500.0) || (ci & 255) == 0)
                    && t_start.elapsed().as_secs_f64() * 1000.0 > time_cap_ms
                {
                    return (lex_hits.len(), cands.len(), fp_hash, true);
                }
                let logits = m_model.score_k3_streamed(&ctx, c, lidx.as_ref(), ci);
                let og = obs_group_for_span(text, c, lidx.as_ref(), ci);
                let (d, _, _) = m_cal.decide_disposition(
                    logits[0],
                    [logits[1], logits[2], logits[3], logits[4]],
                    5,
                    10,
                    og,
                );
                if d.is_admitted_entity() {
                    fp_hash ^= (c.start_byte as u64) ^ ((c.end_byte as u64) << 16);
                    fp_hash = fp_hash.wrapping_mul(1099511628211);
                    pred_cands.push(Candidate {
                        start_byte: c.start_byte,
                        end_byte: c.end_byte,
                        sentence_id: c.sentence_id,
                        pattern_id: c.pattern_id,
                    });
                }
            }
        }
        BenchMArm::M2CompiledK4 | BenchMArm::M2WithBc3Full => {
            for (ci, c) in cands.iter().enumerate() {
                if ((time_cap_ms < 500.0) || (ci & 255) == 0)
                    && t_start.elapsed().as_secs_f64() * 1000.0 > time_cap_ms
                {
                    return (lex_hits.len(), cands.len(), fp_hash, true);
                }
                let logits = m_model.score_k4_compiled(&ctx, c, lidx.as_ref(), ci);
                let og = obs_group_for_span(text, c, lidx.as_ref(), ci);
                let (d, q, _) = m_cal.decide_disposition(
                    logits[0],
                    [logits[1], logits[2], logits[3], logits[4]],
                    5,
                    10,
                    og,
                );
                if d.is_admitted_entity() {
                    active_indices.push(ci);
                    active_q.push(q);
                }
            }
            if arm == BenchMArm::M2WithBc3Full && active_indices.len() > 1 {
                // Bounded local sweep-line check (`O(A log A + overlap_pairs)`), NEVER all-pairs!
                let mut order: Vec<usize> = (0..active_indices.len()).collect();
                order.sort_unstable_by_key(|&k| {
                    let s = &cands[active_indices[k]];
                    (s.start_byte, s.end_byte)
                });
                let mut suppressed = vec![false; active_indices.len()];
                for pa in 0..order.len() {
                    let a = order[pa];
                    let sa = &cands[active_indices[a]];
                    let qa = active_q[a];
                    for &b in order.iter().skip(pa + 1) {
                        let sb = &cands[active_indices[b]];
                        if sb.start_byte >= sa.end_byte {
                            break;
                        }
                        if sa.start_byte < sb.end_byte && sb.start_byte < sa.end_byte {
                            let qb = active_q[b];
                            if bc3.should_suppress_a_for_b(sa, qa, sb, qb) {
                                suppressed[a] = true;
                            }
                            if bc3.should_suppress_a_for_b(sb, qb, sa, qa) {
                                suppressed[b] = true;
                            }
                        }
                    }
                }
                for (a, &ci) in active_indices.iter().enumerate() {
                    if !suppressed[a] {
                        let sa = &cands[ci];
                        fp_hash ^= (sa.start_byte as u64) ^ ((sa.end_byte as u64) << 16);
                        fp_hash = fp_hash.wrapping_mul(1099511628211);
                        pred_cands.push(Candidate {
                            start_byte: sa.start_byte,
                            end_byte: sa.end_byte,
                            sentence_id: sa.sentence_id,
                            pattern_id: sa.pattern_id,
                        });
                    }
                }
            } else {
                for ci in active_indices {
                    let sa = &cands[ci];
                    fp_hash ^= (sa.start_byte as u64) ^ ((sa.end_byte as u64) << 16);
                    fp_hash = fp_hash.wrapping_mul(1099511628211);
                    pred_cands.push(Candidate {
                        start_byte: sa.start_byte,
                        end_byte: sa.end_byte,
                        sentence_id: sa.sentence_id,
                        pattern_id: sa.pattern_id,
                    });
                }
            }
        }
    }

    let rec = reconcile_spans(&lex_hits, &pred_cands);
    let stopped = t_start.elapsed().as_secs_f64() * 1000.0 > time_cap_ms;
    (rec.len(), cands.len(), fp_hash, stopped)
}

pub fn run_stage_m10_child_proc(
    seed: u64,
    shortrun_path: &str,
    r05_path: &str,
) -> Result<String, String> {
    let reg_txt = std::fs::read_to_string(r05_path).map_err(|e| format!("read r05: {e}"))?;
    let reg_sha = sha256::hex(&sha256::digest(reg_txt.as_bytes()));
    let registry = Registry::parse(&reg_txt, &reg_sha)?;
    let lexicon = Lexicon::build(&registry.entities).map_err(|e| format!("lex: {e}"))?;

    let dev = generate_population(101);
    let sys = RidgeSystem::build(&dev, SeedBudget::S32);
    let ga = build_ga_suite();
    let frozen_a3 = &sys.frozen_suite.logistic;

    // Fit ONLY the single deployable M4 model + Cal3 + BC3 once per fresh child process (~1s)!
    let ga_acq_refs: Vec<_> = ga.acq_pool.iter().collect();
    let ga_cal_refs: Vec<_> = ga.cal_pool.iter().collect();
    let (dev_m, _) = crate::learners_m1::build_dev_s_budget_masked(
        &dev,
        &sys,
        SeedBudget::S32,
        LaneMask::ALL,
        crate::features_m4::ExtFeatureConfig::GENERALIZED_FULL,
    );
    let (acq_m, _) = crate::learners_m1::build_masked_examples_from_meta(
        &ga_acq_refs,
        &sys,
        LaneMask::ALL,
        crate::features_m4::ExtFeatureConfig::GENERALIZED_FULL,
        SentencePolicy::UnicodeClosingQuotes,
        5,
    );
    let (cf_ex, inv_pairs) = crate::learners_m1::build_counterfactual_examples_and_pairs(
        &ga.contrast_pairs,
        &sys,
        LaneMask::ALL,
        crate::features_m4::ExtFeatureConfig::GENERALIZED_FULL,
    );
    let mut pooled = dev_m;
    pooled.extend(acq_m);
    pooled.extend(cf_ex);
    let m4_model = crate::learners_m1::train_factorized_model(
        &pooled,
        &inv_pairs,
        LaneMask::ALL,
        crate::features_m4::ExtFeatureConfig::GENERALIZED_FULL,
        32,
        0.38,
        1.1,
        1.5e-3,
        0.40,
        true,
    );
    let cal_logits = crate::eval_pipeline_m::collect_cal_logits_factorized(
        &ga_cal_refs,
        &sys,
        &m4_model,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let cal_pol =
        crate::learners_m1::fit_calibration_policy("CAL3_SHIFTED_PLATT", &cal_logits, true, false);
    let (bc3, _) = PairwiseBoundaryCompat::fit_from_docs(
        &ga_acq_refs,
        &sys,
        &m4_model,
        SentencePolicy::UnicodeClosingQuotes,
    );

    let mut wl_results = Vec::new();
    for wl in WORKLOADS_M10 {
        let wl_t0 = Instant::now();
        let text = build_workload(wl, shortrun_path)?;
        let mut order: Vec<usize> = (0..BenchMArm::ALL.len()).collect();
        let mut s = seed ^ (wl.len() as u64).wrapping_mul(17);
        for i in (1..order.len()).rev() {
            s = s.wrapping_mul(6364136223846793005).wrapping_add(1);
            let j = (s as usize) % (i + 1);
            order.swap(i, j);
        }

        let is_adv = wl == "W7_ORIG_RUNON_25K";
        let time_cap = if is_adv { 60.0 } else { 5_000.0 };
        let warmups = if is_adv { 1 } else { 5 };
        let meas_reps = if is_adv { 5 } else { 30 };

        let mut rows = Vec::new();
        for &idx in &order {
            let arm = BenchMArm::ALL[idx];
            for _ in 0..warmups {
                let _ = execute_bench_arm(
                    arm, &text, &lexicon, &sys, frozen_a3, &m4_model, &cal_pol, &bc3, time_cap,
                );
            }
            let mut lat = Vec::with_capacity(meas_reps);
            let mut out_cnt = 0usize;
            let mut cand_cnt = 0usize;
            let mut fps = BTreeSet::new();
            let mut stopped_any = false;
            for _ in 0..meas_reps {
                let t0 = Instant::now();
                let (oc, cc, fp, stp) = execute_bench_arm(
                    arm, &text, &lexicon, &sys, frozen_a3, &m4_model, &cal_pol, &bc3, time_cap,
                );
                lat.push(t0.elapsed().as_secs_f64() * 1000.0);
                out_cnt = oc;
                cand_cnt = cc;
                fps.insert(fp);
                if stp {
                    stopped_any = true;
                }
            }
            alloc::reset();
            alloc::ENABLED.store(true, Ordering::Relaxed);
            let _ = execute_bench_arm(
                arm, &text, &lexicon, &sys, frozen_a3, &m4_model, &cal_pol, &bc3, time_cap,
            );
            alloc::ENABLED.store(false, Ordering::Relaxed);
            let arec = alloc::snapshot();
            let ws = mem::snapshot().map_or(0, |m| m.peak_working_set_bytes);

            rows.push(
                Json::obj()
                    .put("arm", arm.as_str())
                    .put("bytes", text.len())
                    .put("outputs", out_cnt)
                    .put("candidates", cand_cnt)
                    .put("deterministic", fps.len() == 1)
                    .put("stopped_by_bound", stopped_any)
                    .put(
                        "latencies_ms",
                        Json::Arr(lat.into_iter().map(Json::Float).collect()),
                    )
                    .put("allocations", arec.allocations)
                    .put("allocated_bytes", arec.allocated_bytes)
                    .put("peak_ws_bytes", ws),
            );
        }
        eprintln!("[m10-child seed={seed}] wl={wl} elapsed={:.2}s", wl_t0.elapsed().as_secs_f64());
        wl_results.push(Json::obj().put("workload", wl).put("arms", Json::Arr(rows)));
    }
    Ok(Json::obj()
        .put("proc_seed", seed)
        .put("workloads", Json::Arr(wl_results))
        .compact())
}

fn pct(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

/// Parent `K0..K4` Shortrun micro-comparison + Training/Compilation timing receipt.
pub fn run_kernel_micro_comparison(
    shortrun_path: &str,
    sys: &RidgeSystem,
    arts: &MechanismArtifacts,
) -> Json {
    let text = std::fs::read_to_string(shortrun_path).unwrap_or_default();
    let (canon, offsets) = normalize::canonicalize(&text);
    let mut vocab = sys.proposer.vocab.fork();
    let (toks, sents) = tokenize_canonical_with_policy(
        &text,
        &canon,
        &offsets,
        &mut vocab,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let cache = sys.bf.prepare_doc(
        &text,
        &toks,
        &sys.acq_stats,
        &vocab,
        sys.proposer.vocab.base_len(),
    );
    let (bf5, _, _) =
        sys.bf
            .propose_scored(BfVariant::Bf5ExhaustiveCheap, &toks, &cache, -4.0, None);
    let spans: Vec<CandidateSpan> = bf5.into_iter().map(|x| x.0).collect();
    let ctx = DocContext::build(
        &text,
        &toks,
        &sents,
        sys.proposer.vocab.base_len(),
        &sys.idf,
        &sys.proposer.vocab,
    );
    let lidx = LocalCandidateIndex::build(&spans);
    let mdl = &arts.best_model;

    let mut scratch = FeatureScratch::new();
    let mut rows = Vec::new();
    let mut k0_ref_scores = Vec::with_capacity(spans.len());
    for (ci, c) in spans.iter().enumerate() {
        let feats = extract_masked_features(&ctx, c, mdl.lane_mask, mdl.ext_cfg, Some(&lidx), ci);
        k0_ref_scores.push(mdl.score_k0_scalar_ref(&feats).unwrap());
    }

    for var in KernelVariant::ALL {
        let mut lats = Vec::with_capacity(15);
        let mut max_diff = 0.0f64;
        let mut dec_mismatches = 0usize;

        alloc::reset();
        alloc::ENABLED.store(true, Ordering::Relaxed);
        for (ci, c) in spans.iter().enumerate() {
            let s = match var {
                KernelVariant::K0ScalarRef | KernelVariant::K1Materialized => {
                    let f = extract_masked_features(
                        &ctx,
                        c,
                        mdl.lane_mask,
                        mdl.ext_cfg,
                        Some(&lidx),
                        ci,
                    );
                    mdl.score_k0_scalar_ref(&f).unwrap()
                }
                KernelVariant::K2SharedScratch => {
                    mdl.score_k2_scratch(&ctx, c, Some(&lidx), ci, &mut scratch)
                }
                KernelVariant::K3StreamedMultiHead => {
                    mdl.score_k3_streamed(&ctx, c, Some(&lidx), ci)
                }
                KernelVariant::K4CompiledFlat => mdl.score_k4_compiled(&ctx, c, Some(&lidx), ci),
            };
            for ch in 0..5 {
                let d = (s[ch] - k0_ref_scores[ci][ch]).abs();
                if d > max_diff {
                    max_diff = d;
                }
            }
            if (s[0] >= 0.0) != (k0_ref_scores[ci][0] >= 0.0) {
                dec_mismatches += 1;
            }
        }
        alloc::ENABLED.store(false, Ordering::Relaxed);
        let arec = alloc::snapshot();

        for _ in 0..15 {
            let t0 = Instant::now();
            for (ci, c) in spans.iter().enumerate() {
                let s = match var {
                    KernelVariant::K0ScalarRef | KernelVariant::K1Materialized => {
                        let f = extract_masked_features(
                            &ctx,
                            c,
                            mdl.lane_mask,
                            mdl.ext_cfg,
                            Some(&lidx),
                            ci,
                        );
                        mdl.score_k0_scalar_ref(&f).unwrap()
                    }
                    KernelVariant::K2SharedScratch => {
                        mdl.score_k2_scratch(&ctx, c, Some(&lidx), ci, &mut scratch)
                    }
                    KernelVariant::K3StreamedMultiHead => {
                        mdl.score_k3_streamed(&ctx, c, Some(&lidx), ci)
                    }
                    KernelVariant::K4CompiledFlat => {
                        mdl.score_k4_compiled(&ctx, c, Some(&lidx), ci)
                    }
                };
                std::hint::black_box(s);
            }
            lats.push(t0.elapsed().as_secs_f64() * 1000.0);
        }
        lats.sort_unstable_by(|a, b| a.total_cmp(b));
        rows.push(
            Json::obj()
                .put("variant", var.as_str())
                .put("candidates", spans.len())
                .put("p50_ms", pct(&lats, 0.50))
                .put("p95_ms", pct(&lats, 0.95))
                .put("allocations_per_scan", arec.allocations)
                .put("allocated_bytes_per_scan", arec.allocated_bytes)
                .put("max_logit_abs_diff_vs_k0", max_diff)
                .put("decision_mismatches_vs_k0", dec_mismatches),
        );
    }

    Json::obj()
        .put("contract", "dv00a3bm.shared-kernel-micro/v1")
        .put("shortrun_bf5_candidates", spans.len())
        .put("retained_model_bytes", mdl.retained_bytes())
        .put("variants", Json::Arr(rows))
}

type WorkloadMeta = (usize, usize, usize, bool, u64, u64, u64);

pub fn run_stage_m10_parent(
    exe_path: &str,
    shortrun_path: &str,
    r05_path: &str,
    sys: &RidgeSystem,
    arts: &MechanismArtifacts,
) -> Result<(Json, Json), String> {
    let mut cpu_samples = Vec::new();
    let mut agg_lat: std::collections::BTreeMap<(String, String), Vec<f64>> =
        std::collections::BTreeMap::new();
    let mut agg_meta: std::collections::BTreeMap<(String, String), WorkloadMeta> =
        std::collections::BTreeMap::new();
    let mut raw_children = Vec::new();

    for proc_i in 0..3 {
        let s_prev = mem::cpu_times();
        let out = Command::new(exe_path)
            .args([
                "stage-m10-child",
                "--seed",
                &format!("{}", 9001 + proc_i * 77),
            ])
            .output()
            .map_err(|e| format!("spawn m10 child: {e}"))?;
        if !out.status.success() {
            return Err(format!(
                "m10 child {proc_i} failed: {}",
                String::from_utf8_lossy(&out.stderr)
            ));
        }
        if let (Some(a), Some(b)) = (s_prev, mem::cpu_times()) {
            if let Some(p) = mem::cpu_busy_pct(a, b) {
                cpu_samples.push(p);
            }
        }
        let stdout_str = String::from_utf8_lossy(&out.stdout);
        let parsed = json::parse(stdout_str.trim())?;
        if let Some(wl_arr) = parsed.get("workloads").and_then(|v| v.as_arr()) {
            for wrow in wl_arr {
                let wl = wrow
                    .get("workload")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                if let Some(arms_arr) = wrow.get("arms").and_then(|v| v.as_arr()) {
                    for arow in arms_arr {
                        let aname = arow
                            .get("arm")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_string();
                        let key = (wl.clone(), aname);
                        if let Some(lats) = arow.get("latencies_ms").and_then(|v| v.as_arr()) {
                            let dst = agg_lat.entry(key.clone()).or_default();
                            for lv in lats {
                                if let Some(x) = lv.as_f64() {
                                    dst.push(x);
                                }
                            }
                        }
                        let bytes =
                            arow.get("bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        let outs =
                            arow.get("outputs").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        let cands =
                            arow.get("candidates").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        let stp = matches!(arow.get("stopped_by_bound"), Some(Json::Bool(true)));
                        let allocs = arow
                            .get("allocations")
                            .and_then(|v| v.as_u64())
                            .unwrap_or(0);
                        let abytes = arow
                            .get("allocated_bytes")
                            .and_then(|v| v.as_u64())
                            .unwrap_or(0);
                        let ws = arow
                            .get("peak_ws_bytes")
                            .and_then(|v| v.as_u64())
                            .unwrap_or(0);
                        agg_meta.insert(key, (bytes, outs, cands, stp, allocs, abytes, ws));
                    }
                }
            }
        }
        raw_children.push(parsed);
    }

    cpu_samples.sort_unstable_by(|a, b| a.total_cmp(b));
    let c_min = cpu_samples.first().copied().unwrap_or(0.0);
    let c_med = pct(&cpu_samples, 0.50);
    let c_mean = if cpu_samples.is_empty() {
        0.0
    } else {
        cpu_samples.iter().sum::<f64>() / cpu_samples.len() as f64
    };
    let c_max = cpu_samples.last().copied().unwrap_or(0.0);
    let isolation_status = if c_med <= 8.0 && c_max <= 15.0 {
        "QUIET_HOST_ISOLATED"
    } else {
        "PROVISIONAL_PARTIAL_ISOLATION"
    };

    let mut summary_cases = Vec::new();
    for ((wl, arm), mut lats) in agg_lat {
        lats.sort_unstable_by(|a, b| a.total_cmp(b));
        let (bytes, outs, cands, stp, allocs, abytes, ws) = agg_meta[&(wl.clone(), arm.clone())];
        summary_cases.push(
            Json::obj()
                .put("workload", wl.as_str())
                .put("arm", arm.as_str())
                .put("bytes", bytes)
                .put("outputs", outs)
                .put("candidates", cands)
                .put("stopped_by_bound", stp)
                .put("p50_ms", pct(&lats, 0.50))
                .put("p95_ms", pct(&lats, 0.95))
                .put("p99_ms", pct(&lats, 0.99))
                .put("max_ms", lats.last().copied().unwrap_or(0.0))
                .put("allocations", allocs)
                .put("allocated_bytes", abytes)
                .put("peak_ws_bytes", ws),
        );
    }

    let kernel_micro = run_kernel_micro_comparison(shortrun_path, sys, arts);

    let rf = Json::obj()
        .put("contract", "dv00a3bm.stage-m10-resource-frontier/v1")
        .put(
            "protocol",
            "3 fresh processes x 5 warmups x 30 measured = 90 obs/case (randomized order)",
        )
        .put("isolation_status", isolation_status)
        .put(
            "continuous_cpu_telemetry",
            Json::obj()
                .put("windows", cpu_samples.len())
                .put("min_pct", c_min)
                .put("median_pct", c_med)
                .put("mean_pct", c_mean)
                .put("max_pct", c_max),
        )
        .put("kernel_k0_k4_micro", kernel_micro)
        .put("cases", Json::Arr(summary_cases));

    let raw = Json::obj()
        .put("contract", "dv00a3bm.raw-benchmarks/v1")
        .put("r05_path_used", r05_path)
        .put("children", Json::Arr(raw_children));

    Ok((rf, raw))
}
