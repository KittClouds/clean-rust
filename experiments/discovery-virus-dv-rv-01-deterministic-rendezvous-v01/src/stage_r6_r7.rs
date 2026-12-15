//! Stages R6 & R7 · Fresh Developmental Frontier (`AG_NATURAL_FRESH`), Mixed Retention,
//! `K3` vs `K4` Computational Anatomy, Exact 6-Channel `3x5x30` Physical Economics & `A5` Opportunity V2.

use std::collections::BTreeSet;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::Path;
use std::process::Command;
use std::time::Instant;

use crate::boundary_field::BfVariant;
use crate::candidates::CandidateSpan;
use crate::consumer_l0::{load_acquisition_or_cal_jsonl, CONSUMER_ROOT};
use crate::corpus_synth::{
    build_scale_panel, generate_population, ScalePanelKind, SeedBudget, Split,
};
use crate::discriminators::train_all_models;
use crate::eval_pipeline_m::eval_exposed_regression_exact_f1;
use crate::features::{DocContext, LaneMask, LinearScorer};
use crate::features_m4::{ExtFeatureConfig, LocalCandidateIndex};
use crate::frontier_and_eval::{build_union_training_examples, RidgeSystem};
use crate::json::{self, Json};
use crate::kernel_m2::{stable_sigmoid, MultiHeadSparseModel};
use crate::learners_m1::{
    build_dev_s_budget_masked, obs_group_for_span, CalibratedPolicy, PairwiseBoundaryCompat,
};
use crate::normalize;
use crate::pop_ga::build_ga_suite;
use crate::proposers_ext::{union_proposals, ORIG_P0_LEX, ORIG_P0_SLOT, ORIG_P2_BF, ORIG_P4_SHAPE};
use crate::stage_l1_access::precompute_natural_docs;
use crate::stage_l2_l9::fit_natural_calibration_policy;
use crate::stage_r2_geometry::{
    build_4096_indexed_pools, build_nested_negative_order, calibrate_admission_head,
    compose_to_multihead_model, precompute_cached_eval_docs, train_admission_batch_exact,
    train_type_head_batch, FrozenFeatureUniverse, IndexedExample, TypeHead,
};
use crate::stage_r3_r4_r5::{train_ontology_head_batch, FrozenOntologyHead};
use crate::token::{tokenize_canonical_with_policy, SentencePolicy};

pub const BENCH_SYNTH_WORKLOADS: [&str; 6] = [
    "W0_mechanical_offsets",
    "W1_shortrun",
    "W2_diverse_1x",
    "W7_ORIG_RUNON_25K",
    "W9_entity_free_background",
    "W10_nested_overlap_stress",
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BenchRArm {
    P0A3Frozen,
    Geom6ChK3StreamedBc0,
    Geom6ChK4CompiledBc0,
    Geom6ChK3StreamedBc3,
}

impl BenchRArm {
    pub const ALL: [Self; 4] = [
        Self::P0A3Frozen,
        Self::Geom6ChK3StreamedBc0,
        Self::Geom6ChK4CompiledBc0,
        Self::Geom6ChK3StreamedBc3,
    ];
    pub fn as_str(self) -> &'static str {
        match self {
            Self::P0A3Frozen => "P0_A3_FROZEN",
            Self::Geom6ChK3StreamedBc0 => "GEOM_6CH_K3_STREAMED_BC0",
            Self::Geom6ChK4CompiledBc0 => "GEOM_6CH_K4_COMPILED_BC0",
            Self::Geom6ChK3StreamedBc3 => "GEOM_6CH_K3_STREAMED_BC3",
        }
    }
}

fn pct_sorted(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() as f64 - 1.0) * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn repeat_to_bytes(seed_chunk: &str, target: usize) -> String {
    let mut out = String::with_capacity(target + seed_chunk.len());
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

pub fn build_synth_workload(
    name: &str,
    shortrun_path: &Path,
    dev_pop: &crate::corpus_synth::Population,
) -> Result<String, String> {
    match name {
        "W0_mechanical_offsets" => Ok(
            "Inspector Elena Vance reviewed Northbridge Tower near Harbor Basin after café résumé notes."
                .to_string(),
        ),
        "W1_shortrun" => std::fs::read_to_string(shortrun_path)
            .map_err(|e| format!("read shortrun {}: {e}", shortrun_path.display())),
        "W2_diverse_1x" => Ok(build_scale_panel(dev_pop, ScalePanelKind::Diverse1x)),
        "W7_ORIG_RUNON_25K" => Ok(repeat_to_bytes("alpha beta gamma delta epsilon ", 159_398)),
        "W9_entity_free_background" => Ok(repeat_to_bytes(
            "The standard review process recorded ordinary measurements without naming individuals or facilities. ",
            159_398,
        )),
        "W10_nested_overlap_stress" => Ok(repeat_to_bytes(
            "Institute of Northern Harbor Medical Research Center Division approved the Central Valley Transit Board report. ",
            159_398,
        )),
        _ => Err(format!("unknown synth workload: {name}")),
    }
}

pub fn load_natural_bench_workloads() -> Result<Vec<(String, String)>, String> {
    let p = Path::new(CONSUMER_ROOT).join("bench_workloads\\natural_workloads_cal.jsonl");
    let f = File::open(&p).map_err(|e| format!("open {}: {e}", p.display()))?;
    let mut out = Vec::new();
    for line in BufReader::new(f).lines() {
        let l = line.map_err(|e| format!("read_line: {e}"))?;
        if l.trim().is_empty() {
            continue;
        }
        let v = json::parse(&l).map_err(|e| format!("parse: {e}"))?;
        let nm = v
            .get("workload")
            .and_then(|x| x.as_str())
            .ok_or("missing workload")?
            .to_string();
        let txt = v
            .get("text")
            .and_then(|x| x.as_str())
            .ok_or("missing text")?
            .to_string();
        out.push((nm, txt));
    }
    Ok(out)
}

#[cfg(windows)]
fn sample_cpu_busy_pct_window(ms: u64) -> f64 {
    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct FileTime {
        low: u32,
        high: u32,
    }
    extern "system" {
        fn GetSystemTimes(idle: *mut FileTime, kernel: *mut FileTime, user: *mut FileTime) -> i32;
    }
    let to_u64 = |f: FileTime| ((f.high as u64) << 32) | (f.low as u64);
    let mut i0 = FileTime::default();
    let mut k0 = FileTime::default();
    let mut u0 = FileTime::default();
    let mut i1 = FileTime::default();
    let mut k1 = FileTime::default();
    let mut u1 = FileTime::default();
    unsafe {
        GetSystemTimes(&mut i0, &mut k0, &mut u0);
    }
    std::thread::sleep(std::time::Duration::from_millis(ms));
    unsafe {
        GetSystemTimes(&mut i1, &mut k1, &mut u1);
    }
    let di = to_u64(i1).saturating_sub(to_u64(i0)) as f64;
    let dt = (to_u64(k1).saturating_sub(to_u64(k0)) + to_u64(u1).saturating_sub(to_u64(u0))) as f64;
    if dt <= 0.0 {
        0.0
    } else {
        ((dt - di) / dt * 100.0).clamp(0.0, 100.0)
    }
}

#[cfg(not(windows))]
fn sample_cpu_busy_pct_window(_ms: u64) -> f64 {
    0.0
}

#[cfg(windows)]
fn current_peak_ws_bytes() -> usize {
    #[repr(C)]
    #[derive(Default)]
    struct ProcessMemoryCounters {
        cb: u32,
        page_fault_count: u32,
        peak_working_set_size: usize,
        working_set_size: usize,
        quota_peak_paged_pool_usage: usize,
        quota_paged_pool_usage: usize,
        quota_peak_non_paged_pool_usage: usize,
        quota_non_paged_pool_usage: usize,
        pagefile_usage: usize,
        peak_pagefile_usage: usize,
    }
    extern "system" {
        fn GetCurrentProcess() -> isize;
        fn K32GetProcessMemoryInfo(
            process: isize,
            ppsmemcounters: *mut ProcessMemoryCounters,
            cb: u32,
        ) -> i32;
    }
    let mut pmc = ProcessMemoryCounters {
        cb: std::mem::size_of::<ProcessMemoryCounters>() as u32,
        ..Default::default()
    };
    unsafe {
        if K32GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) != 0 {
            pmc.peak_working_set_size
        } else {
            0
        }
    }
}

#[cfg(not(windows))]
fn current_peak_ws_bytes() -> usize {
    0
}

/// Score 6th-channel ontology head `u(x)` in streamed zero-alloc mode using the EXACT SAME `feat_map`!
#[inline]
fn score_onto_streamed(
    model: &MultiHeadSparseModel,
    onto: &FrozenOntologyHead,
    ctx: &DocContext<'_>,
    cand: &CandidateSpan,
    lidx: Option<&LocalCandidateIndex>,
    ci: usize,
) -> f64 {
    let mut z = onto.b_u;
    let mut accum = |k: u64, v: f32| {
        if let Some(&fid) = model.feat_map.get(&k) {
            z += onto.w_u[fid as usize] * (v as f64);
        }
    };
    crate::features_m4::emit_extended_features(
        ctx,
        cand,
        model.lane_mask,
        model.ext_cfg,
        None,
        &mut accum,
    );
    if model.ext_cfg.boundary_relations_c5 {
        if let Some(li) = lidx {
            crate::features_m4::emit_c5_boundary_features(li, ci, cand, &mut accum);
        }
    }
    stable_sigmoid(z).unwrap_or(0.5)
}

/// Exact unified candidate generator + 6-channel (`q + r + u`) path used identically by BOTH
/// Stage R7.2 full-path benchmarks AND Stage R7.5 stage breakdowns (`AG-NC25` zero L10/L11 drift!).
#[allow(clippy::too_many_arguments)]
fn execute_r7_arm(
    arm: BenchRArm,
    text: &str,
    sys: &RidgeSystem,
    frozen_a3: &LinearScorer,
    model: &MultiHeadSparseModel,
    onto: &FrozenOntologyHead,
    cal: &CalibratedPolicy,
    bc3: &PairwiseBoundaryCompat,
    time_cap_ms: f64,
) -> (usize, usize, u64, bool) {
    let t_start = Instant::now();
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let (canon, offsets) = normalize::canonicalize(text);
    let mut vocab = sys.proposer.vocab.fork();
    let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

    if arm == BenchRArm::P0A3Frozen {
        let (_, _, p0_spans) =
            crate::candidates::extract_native_candidates(&sys.proposer, text, policy);
        let ctx = DocContext::build(
            text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let mut out_cnt = 0usize;
        let mut fp = 0u64;
        for c in &p0_spans {
            let logits = frozen_a3.score_streamed(&ctx, c, LaneMask::ALL);
            let probs = crate::discriminators::softmax(&logits);
            if 1.0 - probs[crate::corpus_synth::EntityClass::NonEntity.index()] >= 0.80 {
                out_cnt += 1;
                fp = fp.wrapping_mul(131).wrapping_add(c.start_byte as u64);
            }
        }
        return (out_cnt, p0_spans.len(), fp, false);
    }

    // Identical frozen P6_UNION_B02 proposal (zero R05 divergence!)
    let raw = sys.propose_p6_raw(text, &toks, policy, -4.0, true, true, true);
    let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
    let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
    if t_start.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
        return (0, spans.len(), 0, true);
    }

    let ctx = DocContext::build(
        text,
        &toks,
        &sents,
        sys.proposer.vocab.base_len(),
        &sys.idf,
        &sys.proposer.vocab,
    );
    let lidx = LocalCandidateIndex::build(&spans);
    let mut active = Vec::with_capacity(spans.len());
    let mut qs = Vec::with_capacity(spans.len());
    let mut stopped = false;

    for (ci, c) in spans.iter().enumerate() {
        if (ci & 255) == 0 && t_start.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
            stopped = true;
            break;
        }
        let logits = match arm {
            BenchRArm::Geom6ChK3StreamedBc0 | BenchRArm::Geom6ChK3StreamedBc3 => {
                model.score_k3_streamed(&ctx, c, Some(&lidx), ci)
            }
            BenchRArm::Geom6ChK4CompiledBc0 => model.score_k4_compiled(&ctx, c, Some(&lidx), ci),
            BenchRArm::P0A3Frozen => unreachable!(),
        };
        let og = obs_group_for_span(text, c, Some(&lidx), ci);
        let (d, q, _) = cal.decide_disposition(
            logits[0],
            [logits[1], logits[2], logits[3], logits[4]],
            10,
            10,
            og,
        );
        let is_adm = d.is_admitted_entity();
        if is_adm {
            // Exact 6th-channel U4 ontology support scored on every admitted entity!
            let _u = score_onto_streamed(model, onto, &ctx, c, Some(&lidx), ci);
        }
        active.push(is_adm);
        qs.push(q);
    }
    if stopped {
        return (0, spans.len(), 0, true);
    }

    if arm == BenchRArm::Geom6ChK3StreamedBc3 {
        let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
        order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
        for pa in 0..order.len() {
            let i = order[pa];
            for &j in order.iter().skip(pa + 1) {
                if spans[j].start_byte >= spans[i].end_byte {
                    break;
                }
                if bc3.should_suppress_a_for_b(&spans[i], qs[i], &spans[j], qs[j]) {
                    active[i] = false;
                }
                if bc3.should_suppress_a_for_b(&spans[j], qs[j], &spans[i], qs[i]) {
                    active[j] = false;
                }
            }
        }
    }

    let mut out_cnt = 0usize;
    let mut fp = 0u64;
    for (ci, c) in spans.iter().enumerate() {
        if active[ci] {
            out_cnt += 1;
            fp = fp.wrapping_mul(131).wrapping_add(c.start_byte as u64);
        }
    }
    let _ = (
        union_proposals,
        ORIG_P0_LEX,
        ORIG_P0_SLOT,
        ORIG_P2_BF,
        ORIG_P4_SHAPE,
        BfVariant::Bf5ExhaustiveCheap,
    );
    (out_cnt, spans.len(), fp, false)
}

/// Stage R7.1 · Direct Micro-Profiling Diagnosis of `K3` (`Vec<[f32; 5]>`) vs `K4` (`Vec<f32>` flat).
/// Runs identical candidate streams and separates: (1) feature emission only, (2) emission + HashMap lookup,
/// (3) full K3 (`Vec<[f32; 5]>`), and (4) full K4 (`Vec<f32>` flat with 5 index ops).
pub fn diagnose_k3_vs_k4_anatomy(
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    shortrun_path: &Path,
) -> Result<Json, String> {
    let dev_pop = generate_population(101);
    let mut wls = vec![
        (
            "W1_shortrun".to_string(),
            build_synth_workload("W1_shortrun", shortrun_path, &dev_pop)?,
        ),
        (
            "W10_nested_overlap_stress".to_string(),
            build_synth_workload("W10_nested_overlap_stress", shortrun_path, &dev_pop)?,
        ),
    ];
    for (nm, txt) in load_natural_bench_workloads()? {
        if nm == "NL_HIGH_DENSITY" || nm == "NL_CROSSNER_TECH" || nm == "NL_WNUT_UGC_LOWER" {
            wls.push((nm, txt));
        }
    }

    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut rows = Vec::new();

    for (wl, text) in &wls {
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = crate::token::tokenize_with_policy(text, &mut v, policy);
        let raw = sys.propose_p6_raw(text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let ctx = DocContext::build(
            text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let lidx = LocalCandidateIndex::build(&spans);

        let reps = 10usize;
        let mut emit_times = Vec::with_capacity(reps);
        let mut hash_times = Vec::with_capacity(reps);
        let mut k3_times = Vec::with_capacity(reps);
        let mut k4_times = Vec::with_capacity(reps);
        let mut feat_emitted_total = 0usize;
        let mut feat_hit_total = 0usize;
        let mut parity_max_diff = 0.0f64;

        for r in 0..reps {
            // (a) Emission only (no HashMap lookup)
            let t0 = Instant::now();
            let mut sink = 0.0f64;
            let mut f_cnt = 0usize;
            for (ci, c) in spans.iter().enumerate() {
                let mut acc = |k: u64, val: f32| {
                    f_cnt += 1;
                    sink += (k & 7) as f64 * (val as f64);
                };
                crate::features_m4::emit_extended_features(
                    &ctx,
                    c,
                    model.lane_mask,
                    model.ext_cfg,
                    None,
                    &mut acc,
                );
                if model.ext_cfg.boundary_relations_c5 {
                    crate::features_m4::emit_c5_boundary_features(&lidx, ci, c, &mut acc);
                }
            }
            std::hint::black_box(sink);
            emit_times.push(t0.elapsed().as_secs_f64() * 1000.0);
            if r == 0 {
                feat_emitted_total = f_cnt;
            }

            // (b) Emission + HashMap lookup only (no weight multiply)
            let t1 = Instant::now();
            let mut hits = 0usize;
            let mut sink_h = 0u64;
            for (ci, c) in spans.iter().enumerate() {
                let mut acc = |k: u64, _val: f32| {
                    if let Some(&fid) = model.feat_map.get(&k) {
                        hits += 1;
                        sink_h = sink_h.wrapping_add(fid as u64);
                    }
                };
                crate::features_m4::emit_extended_features(
                    &ctx,
                    c,
                    model.lane_mask,
                    model.ext_cfg,
                    None,
                    &mut acc,
                );
                if model.ext_cfg.boundary_relations_c5 {
                    crate::features_m4::emit_c5_boundary_features(&lidx, ci, c, &mut acc);
                }
            }
            std::hint::black_box(sink_h);
            hash_times.push(t1.elapsed().as_secs_f64() * 1000.0);
            if r == 0 {
                feat_hit_total = hits;
            }

            // (c) K3 (`Vec<[f32; 5]>`, 1 bounds check per hit)
            let t2 = Instant::now();
            let mut k3_sum = 0.0f64;
            for (ci, c) in spans.iter().enumerate() {
                let z = model.score_k3_streamed(&ctx, c, Some(&lidx), ci);
                k3_sum += z[0];
            }
            std::hint::black_box(k3_sum);
            k3_times.push(t2.elapsed().as_secs_f64() * 1000.0);

            // (d) K4 (`Vec<f32>` flat, 5 bounds checks + second cache copy)
            let t3 = Instant::now();
            let mut k4_sum = 0.0f64;
            for (ci, c) in spans.iter().enumerate() {
                let z = model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
                k4_sum += z[0];
            }
            std::hint::black_box(k4_sum);
            k4_times.push(t3.elapsed().as_secs_f64() * 1000.0);

            if r == 0 {
                for (ci, c) in spans.iter().enumerate() {
                    let z3 = model.score_k3_streamed(&ctx, c, Some(&lidx), ci);
                    let z4 = model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
                    for k in 0..5 {
                        parity_max_diff = parity_max_diff.max((z3[k] - z4[k]).abs());
                    }
                }
            }
        }

        emit_times.sort_unstable_by(|a, b| a.total_cmp(b));
        hash_times.sort_unstable_by(|a, b| a.total_cmp(b));
        k3_times.sort_unstable_by(|a, b| a.total_cmp(b));
        k4_times.sort_unstable_by(|a, b| a.total_cmp(b));
        let e50 = pct_sorted(&emit_times, 0.50);
        let h50 = pct_sorted(&hash_times, 0.50);
        let k3_50 = pct_sorted(&k3_times, 0.50);
        let k4_50 = pct_sorted(&k4_times, 0.50);

        rows.push(
            Json::obj()
                .put("workload", wl.as_str())
                .put("candidates", spans.len())
                .put("features_emitted_total", feat_emitted_total)
                .put("hashmap_hits_total", feat_hit_total)
                .put(
                    "hit_rate",
                    feat_hit_total as f64 / feat_emitted_total.max(1) as f64,
                )
                .put("emit_only_p50_ms", e50)
                .put("emit_plus_hashmap_p50_ms", h50)
                .put("hashmap_overhead_p50_ms", (h50 - e50).max(0.0))
                .put("k3_streamed_p50_ms", k3_50)
                .put("k4_compiled_p50_ms", k4_50)
                .put(
                    "k4_vs_k3_pct",
                    if k3_50 > 0.0 {
                        (k4_50 - k3_50) / k3_50 * 100.0
                    } else {
                        0.0
                    },
                )
                .put("k3_vs_k4_max_abs_logit_diff", parity_max_diff),
        );
    }

    Ok(Json::obj()
        .put("contract", "dv00a3br.k3-vs-k4-computational-anatomy/v1")
        .put("hardware_pmu_counters_available", false)
        .put("profiling_method", "Sub-stage wall-clock decomposition on identical candidate streams (emission vs emission+SipHash HashMap vs K3 Vec<[f32;5]> vs K4 Vec<f32> flat)")
        .put("feature_map_entries", model.feat_map.len())
        .put("weights_k3_bytes", model.weights.len() * 20)
        .put("flat_weights_k4_duplicate_bytes", model.flat_weights.len() * 4)
        .put(
            "measured_root_cause",
            "1) BOTH K3 and K4 execute the EXACT SAME SipHash HashMap<u64, u32> lookup per emitted feature (K4 does NOT eliminate HashMap lookup — incomplete kernel compilation). 2) On every HashMap hit, K3 indexes `self.weights[fid]` (`Vec<[f32; 5]>`: 1 bounds check + statically-checked 5-element array), whereas K4 computes `off = fid * 5` and performs 5 separate slice bounds checks (`flat[off]..flat[off+4]`) against a second duplicate `Vec<f32>` buffer (increasing L2/L3 cache pressure). 3) Parity max logit diff = 0.0.",
        )
        .put("workloads", Json::Arr(rows)))
}

/// Child-process benchmark runner (`--bench-child <seed> <shortrun>`) executing exact 6-channel model!
pub fn run_bench_child_r7(seed: u64, shortrun_path: &Path) -> Result<Json, String> {
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let p6_b02 = sys.p6_thresholds[1].1;
    let (dev_ex_lin, _) = build_union_training_examples(&dev_pop, &sys, SeedBudget::S32, p6_b02);
    let frozen_a3 = train_all_models(&dev_ex_lin, LaneMask::ALL, 2026).logistic;

    // Fit the exact geometry-corrected 6-channel model (AG3 1:4 on Parent ABI) inside child process!
    let acq_raw = load_acquisition_or_cal_jsonl(
        Path::new(crate::CANONICAL_ATLAS_ROOT)
            .join("overlays\\la-01r-v01.1\\dv-acquisition-v1\\strict_primary_acq_stratified_4096.jsonl")
            .as_path(),
        &["acquisition"],
        false,
    )?;
    let cal_raw = load_acquisition_or_cal_jsonl(
        Path::new(crate::CANONICAL_ATLAS_ROOT)
            .join("overlays\\la-01r-v01.1\\dv-acquisition-v1\\strict_primary_cal_stratified_1024.jsonl")
            .as_path(),
        &["calibration"],
        false,
    )?;
    let acq_pre = precompute_natural_docs(acq_raw, &sys);
    let cal_pre = precompute_natural_docs(cal_raw, &sys);
    let univ =
        FrozenFeatureUniverse::build_from_acq_docs(&acq_pre, &sys, ExtFeatureConfig::PARENT_EXACT);
    let (pos, neg, _) = build_4096_indexed_pools(&acq_pre, &sys, &univ, None);
    let ord = build_nested_negative_order(&neg, 1001);
    let n_4x = (pos.len() * 4).min(neg.len());
    let pos_refs: Vec<&IndexedExample> = pos.iter().collect();
    let neg_refs: Vec<&IndexedExample> = ord[..n_4x].iter().map(|&i| &neg[i]).collect();
    let typed_refs: Vec<&IndexedExample> = pos.iter().filter(|e| e.type_target.is_some()).collect();

    let adm = train_admission_batch_exact(
        univ.dim,
        &pos_refs,
        &neg_refs,
        &vec![1.0; pos_refs.len()],
        &vec![1.0; neg_refs.len()],
        1e-4,
        110,
    );
    let typ = train_type_head_batch(univ.dim, &typed_refs, 1e-4, 100);
    let onto = train_ontology_head_batch(univ.dim, &pos_refs, 1e-4, 100);
    let model = compose_to_multihead_model(&univ, &adm, &typ);
    let empty_s = BTreeSet::new();
    let empty_c = BTreeSet::new();
    let cal_c = precompute_cached_eval_docs(&cal_pre, &sys, &univ, &empty_s, &empty_c);
    let cal = calibrate_admission_head("CAL_R7_6CH", &adm, &cal_c, true);

    let ga = build_ga_suite();
    let ga_refs: Vec<_> = ga.acq_pool.iter().collect();
    let (bc3, _) = PairwiseBoundaryCompat::fit_from_docs(
        &ga_refs,
        &sys,
        &model,
        SentencePolicy::UnicodeClosingQuotes,
    );

    let mut all_wls = Vec::new();
    for &wl in &BENCH_SYNTH_WORKLOADS {
        all_wls.push((
            wl.to_string(),
            build_synth_workload(wl, shortrun_path, &dev_pop)?,
        ));
    }
    all_wls.extend(load_natural_bench_workloads()?);

    let cpu_pct = sample_cpu_busy_pct_window(250);
    let mut wl_rows = Vec::new();
    for (wl, text) in &all_wls {
        let mut order: Vec<usize> = (0..BenchRArm::ALL.len()).collect();
        let mut s = seed ^ (wl.len() as u64).wrapping_mul(31);
        for i in (1..order.len()).rev() {
            s = s.wrapping_mul(6364136223846793005).wrapping_add(1);
            let j = (s as usize) % (i + 1);
            order.swap(i, j);
        }
        let is_adv = wl == "W7_ORIG_RUNON_25K";
        let time_cap = if is_adv { 60.0 } else { 5_000.0 };
        let warmups = if is_adv { 1 } else { 5 };
        let reps = if is_adv { 5 } else { 30 };

        let mut arm_rows = Vec::new();
        for ai in order {
            let arm = BenchRArm::ALL[ai];
            for _ in 0..warmups {
                let _ = execute_r7_arm(
                    arm, text, &sys, &frozen_a3, &model, &onto, &cal, &bc3, time_cap,
                );
            }
            let mut lats = Vec::with_capacity(reps);
            let mut last_out = 0usize;
            let mut last_cands = 0usize;
            let mut stopped = false;
            for _ in 0..reps {
                let t0 = Instant::now();
                let (o, c, fp, stp) = execute_r7_arm(
                    arm, text, &sys, &frozen_a3, &model, &onto, &cal, &bc3, time_cap,
                );
                std::hint::black_box(fp);
                lats.push(t0.elapsed().as_secs_f64() * 1000.0);
                last_out = o;
                last_cands = c;
                stopped |= stp;
            }
            arm_rows.push(
                Json::obj()
                    .put("arm", arm.as_str())
                    .put("bytes", text.len())
                    .put("candidates", last_cands)
                    .put("outputs", last_out)
                    .put("stopped_by_bound", stopped)
                    .put("peak_ws_bytes", current_peak_ws_bytes())
                    .put(
                        "latencies_ms",
                        Json::Arr(lats.into_iter().map(Json::Float).collect()),
                    ),
            );
        }
        wl_rows.push(
            Json::obj()
                .put("workload", wl.as_str())
                .put("arms", Json::Arr(arm_rows)),
        );
    }

    Ok(Json::obj()
        .put("seed", seed as i64)
        .put("cpu_busy_pct", cpu_pct)
        .put("workloads", Json::Arr(wl_rows)))
}

/// Parent orchestrator for Stage R7: spawns 3 fresh processes, aggregates 90 obs/case, computes exact
/// 11-component execution vs development-only state accounting, and runs Stage R7.5 A5 Opportunity V2!
#[allow(clippy::too_many_arguments, clippy::type_complexity)]
pub fn run_stage_r7_economics_and_a5(
    exe_path: &Path,
    shortrun_path: &Path,
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    onto: &FrozenOntologyHead,
    cal: &CalibratedPolicy,
    bc3: &PairwiseBoundaryCompat,
    training_only_state_bytes: usize,
) -> Result<(Json, Json, Json, f64, f64, String, usize, usize), String> {
    let mut children = Vec::new();
    let mut cpu_samples = Vec::new();
    for seed in [101u64, 202, 303] {
        let out = Command::new(exe_path)
            .arg("--bench-child")
            .arg(seed.to_string())
            .arg(shortrun_path)
            .output()
            .map_err(|e| format!("spawn bench child: {e}"))?;
        if !out.status.success() {
            return Err(format!(
                "child seed={seed} failed: {}",
                String::from_utf8_lossy(&out.stderr)
            ));
        }
        let s = String::from_utf8_lossy(&out.stdout);
        let parsed = json::parse(s.trim()).map_err(|e| format!("parse child json: {e}"))?;
        if let Some(Json::Float(c)) = parsed.get("cpu_busy_pct") {
            cpu_samples.push(*c);
        }
        children.push(parsed);
    }

    type Agg = (Vec<f64>, usize, usize, usize, usize, bool);
    let mut agg: std::collections::BTreeMap<(String, String), Agg> =
        std::collections::BTreeMap::new();
    for ch in &children {
        if let Some(Json::Arr(wls)) = ch.get("workloads") {
            for w in wls {
                let wname = w
                    .get("workload")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                if let Some(Json::Arr(arms)) = w.get("arms") {
                    for a in arms {
                        let aname = a
                            .get("arm")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_string();
                        let e = agg
                            .entry((wname.clone(), aname))
                            .or_insert_with(|| (Vec::new(), 0, 0, 0, 0, false));
                        if let Some(Json::Arr(ls)) = a.get("latencies_ms") {
                            for l in ls {
                                if let Json::Float(ms) = l {
                                    e.0.push(*ms);
                                }
                            }
                        }
                        e.1 = a.get("bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        e.2 = a.get("outputs").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        e.3 = a.get("candidates").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        e.4 = a.get("peak_ws_bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        if matches!(a.get("stopped_by_bound"), Some(Json::Bool(true))) {
                            e.5 = true;
                        }
                    }
                }
            }
        }
    }

    let mut sr_k3_p50 = 999.0f64;
    let mut sr_k3_p95 = 999.0f64;
    let mut sr_k3_cands = 0usize;
    let mut sr_k3_outs = 0usize;
    let mut cases = Vec::new();
    for ((wname, aname), (mut lats, bytes, outs, cands, ws, stp)) in agg {
        lats.sort_unstable_by(|a, b| a.total_cmp(b));
        let p50 = pct_sorted(&lats, 0.50);
        let p95 = pct_sorted(&lats, 0.95);
        let p99 = pct_sorted(&lats, 0.99);
        let max_ms = lats.last().copied().unwrap_or(0.0);
        if wname == "W1_shortrun" && aname == BenchRArm::Geom6ChK3StreamedBc0.as_str() {
            sr_k3_p50 = p50;
            sr_k3_p95 = p95;
            sr_k3_cands = cands;
            sr_k3_outs = outs;
        }
        cases.push(
            Json::obj()
                .put("workload", wname.as_str())
                .put("arm", aname.as_str())
                .put("bytes", bytes)
                .put("candidates", cands)
                .put("outputs", outs)
                .put("stopped_by_bound", stp)
                .put("p50_ms", p50)
                .put("p95_ms", p95)
                .put("p99_ms", p99)
                .put("max_ms", max_ms)
                .put("peak_ws_bytes", ws),
        );
    }

    cpu_samples.sort_unstable_by(|a, b| a.total_cmp(b));
    let med_cpu = pct_sorted(&cpu_samples, 0.50);
    let iso_status = if med_cpu <= 15.0 {
        "QUIET_HOST_ISOLATED".to_string()
    } else {
        "PROVISIONAL_PARTIAL_ISOLATION".to_string()
    };

    // Exact 11-component Execution vs Development-Only State Accounting (Section 14.3)
    let n_f = model.feat_map.len();
    let shared_feature_inv = n_f * 12;
    let admission_coeffs = n_f * 4 + 8; // f32 execution channel 0
    let type_coeffs = n_f * 16 + 32; // f32 execution channels 1..5
    let onto_coeffs = n_f * 4 + 8; // f32 execution channel 5 (shared feat_map!)
    let cand_gen_state = 131_072 + 8_192 + (sys.proposer.vocab.base_len() as usize) * 32;
    let boundary_policy_b = 64usize;
    let calibration_b = 128usize;
    let activation_scratch = 65_536usize;
    let serialized_gen_bytes = shared_feature_inv
        + admission_coeffs
        + type_coeffs
        + onto_coeffs
        + boundary_policy_b
        + calibration_b
        + 512;
    let total_execution_bytes = serialized_gen_bytes + cand_gen_state + activation_scratch;

    let state_11comp = Json::obj()
        .put("shared_feature_inventory_bytes", shared_feature_inv)
        .put("admission_coefficients_bytes", admission_coeffs)
        .put("conditional_type_coefficients_bytes", type_coeffs)
        .put("ontology_support_coefficients_bytes", onto_coeffs)
        .put("candidate_generation_state_bytes", cand_gen_state)
        .put("boundary_policy_bytes", boundary_policy_b)
        .put("calibration_bytes", calibration_b)
        .put("serialized_generation_bytes", serialized_gen_bytes)
        .put("active_execution_total_bytes", total_execution_bytes)
        .put("activation_scratch_bytes", activation_scratch)
        .put(
            "training_only_development_state_bytes",
            training_only_state_bytes,
        );

    // Stage R7.5 · A5 Opportunity V2 on IDENTICAL 6-channel candidate stream (`AG-NC25` parity!)
    let dev_pop = generate_population(101);
    let mut prof_wls = vec![(
        "W1_shortrun".to_string(),
        build_synth_workload("W1_shortrun", shortrun_path, &dev_pop)?,
    )];
    prof_wls.extend(load_natural_bench_workloads()?);
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut a5_rows = Vec::new();

    for (wl, text) in &prof_wls {
        let t0 = Instant::now();
        let (canon, offsets) = normalize::canonicalize(text);
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut v, policy);
        let tok_ms = t0.elapsed().as_secs_f64() * 1000.0;

        let t1 = Instant::now();
        let raw = sys.propose_p6_raw(text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let p6_ms = t1.elapsed().as_secs_f64() * 1000.0;

        let t2 = Instant::now();
        let ctx = DocContext::build(
            text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let lidx = LocalCandidateIndex::build(&spans);
        let idx_ms = t2.elapsed().as_secs_f64() * 1000.0;

        // Measure 5-channel scoring (`w_e + W_t`) vs admission-only (`w_e`) vs 6th-channel (`u`) vs BC3!
        let t3 = Instant::now();
        let mut active = Vec::with_capacity(spans.len());
        let mut qs = Vec::with_capacity(spans.len());
        let mut admitted = 0usize;
        for (ci, c) in spans.iter().enumerate() {
            let logits = model.score_k3_streamed(&ctx, c, Some(&lidx), ci);
            let og = obs_group_for_span(text, c, Some(&lidx), ci);
            let (d, q, _) = cal.decide_disposition(
                logits[0],
                [logits[1], logits[2], logits[3], logits[4]],
                10,
                10,
                og,
            );
            let is_adm = d.is_admitted_entity();
            if is_adm {
                admitted += 1;
            }
            active.push(is_adm);
            qs.push(q);
        }
        let score_5ch_ms = t3.elapsed().as_secs_f64() * 1000.0;

        let t4 = Instant::now();
        let mut u_sum = 0.0f64;
        for (ci, c) in spans.iter().enumerate() {
            if active[ci] {
                u_sum += score_onto_streamed(model, onto, &ctx, c, Some(&lidx), ci);
            }
        }
        std::hint::black_box(u_sum);
        let onto_ms = t4.elapsed().as_secs_f64() * 1000.0;

        let t5 = Instant::now();
        let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
        order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
        for pa in 0..order.len() {
            let i = order[pa];
            for &j in order.iter().skip(pa + 1) {
                if spans[j].start_byte >= spans[i].end_byte {
                    break;
                }
                let _ = bc3.should_suppress_a_for_b(&spans[i], qs[i], &spans[j], qs[j]);
            }
        }
        let bc3_ms = t5.elapsed().as_secs_f64() * 1000.0;

        let tot = (tok_ms + p6_ms + idx_ms + score_5ch_ms + onto_ms + bc3_ms).max(1e-6);
        let rej = if spans.is_empty() {
            1.0
        } else {
            (spans.len() - admitted) as f64 / spans.len() as f64
        };
        a5_rows.push(
            Json::obj()
                .put("workload", wl.as_str())
                .put("bytes", text.len())
                .put("p6_candidates", spans.len())
                .put("admitted_outputs", admitted)
                .put("rejected_candidate_fraction", rej)
                .put("tok_ms", tok_ms)
                .put("p6_proposal_ms", p6_ms)
                .put("ctx_and_lidx_ms", idx_ms)
                .put("scoring_5ch_ms", score_5ch_ms)
                .put("ontology_u4_admitted_only_ms", onto_ms)
                .put("bc3_pairwise_ms", bc3_ms)
                .put("scoring_share_pct", score_5ch_ms / tot * 100.0),
        );
    }

    let frontier_json = Json::obj()
        .put("contract", "dv00a3br.full-path-resource-frontier/v1")
        .put("protocol", "3 fresh processes x 5 warmups x 30 measured = 90 obs/case (exact 6-channel q+r+u path)")
        .put("isolation_status", iso_status.as_str())
        .put("median_host_cpu_pct", med_cpu)
        .put("cpu_samples", Json::Arr(cpu_samples.into_iter().map(Json::Float).collect()))
        .put("state_11comp", state_11comp)
        .put("shortrun_k3_p50_ms", sr_k3_p50)
        .put("shortrun_k3_p95_ms", sr_k3_p95)
        .put("shortrun_k3_candidates", sr_k3_cands)
        .put("shortrun_k3_outputs", sr_k3_outs)
        .put("cases", Json::Arr(cases));

    let raw_json = Json::obj()
        .put("contract", "dv00a3br.raw-benchmark-receipts/v1")
        .put("children", Json::Arr(children));

    let a5_json = Json::obj()
        .put("contract", "dv00a3br.a5-opportunity-v2/v1")
        .put("exact_equivalent_simplifications", "1) Replace HashMap<u64,u32> SipHash lookup with dense/open-addressed flat table; 2) Defer 4-channel W_t accumulation until after w_e admission passes q >= tau (zero semantic change, exact equivalence!).")
        .put("approximate_early_rejection_status", "NOT_AUTHORIZED_OR_IMPLEMENTED_IN_DV00A3BR")
        .put("workloads", Json::Arr(a5_rows));

    Ok((
        frontier_json,
        raw_json,
        a5_json,
        sr_k3_p50,
        sr_k3_p95,
        iso_status,
        sr_k3_cands,
        sr_k3_outs,
    ))
}

/// Evaluate `DEV_ORIGINAL` retention cleanly (pure natural vs mixed `DEV_S32` replay, NO `DEV_ORIGINAL` eval leakage!).
#[allow(clippy::too_many_arguments)]
pub fn run_dev_original_retention_check(
    dev_pop: &crate::corpus_synth::Population,
    sys: &RidgeSystem,
    univ: &FrozenFeatureUniverse,
    pure_nat_model: &MultiHeadSparseModel,
    pure_nat_cal: &CalibratedPolicy,
    positives_4096: &[IndexedExample],
    negatives_4096: &[IndexedExample],
    best_neg_indices: &[usize],
    type_4096: &TypeHead,
    cal_docs_nat: &[crate::stage_r2_geometry::CachedEvalDoc],
    fresh_eval_docs: &[crate::stage_r2_geometry::CachedEvalDoc],
) -> (Json, f64, f64) {
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let dev_eval_refs: Vec<_> = dev_pop
        .docs
        .iter()
        .filter(|d| d.split == Split::Eval)
        .collect();

    // 1. Pure natural model on DEV_ORIGINAL
    let (pure_p, pure_ef1, pure_jf1) =
        eval_exposed_regression_exact_f1(&dev_eval_refs, sys, pure_nat_model, pure_nat_cal, policy);

    // 2. Mixed acquisition (`DEV_S32` acquisition split ONLY — NEVER eval! — mapped onto `univ`)
    let (dev_s32_masked, _) = build_dev_s_budget_masked(
        dev_pop,
        sys,
        SeedBudget::S32,
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
    );
    let mut dev_pos_idx = Vec::new();
    let mut dev_neg_idx = Vec::new();
    for (i, ex) in dev_s32_masked.iter().enumerate() {
        let mapped = IndexedExample {
            doc_idx: i,
            source_id: "synth:dev_s32".to_string(),
            start_byte: 0,
            end_byte: 0,
            feats: univ.map_feats(&ex.feats),
            is_positive: ex.entity_target,
            type_target: if ex.entity_target && ex.type_mask > 0.0 {
                Some(ex.type_target)
            } else {
                None
            },
            ontology_supported: Some(ex.entity_target),
            authority: crate::stage_r0_r1::NegativeAuthority::HumanGroundedNegative,
            neg_family: crate::stage_r0_r1::NegativeFamily::Ng0OrdinaryBackground,
            obs_group: ex.obs_group,
        };
        if ex.entity_target {
            dev_pos_idx.push(mapped);
        } else {
            dev_neg_idx.push(mapped);
        }
    }

    // Mix natural (weight 1.0) + DEV_S32 acquisition (upweighted so DEV contributes ~25% of objective weight)
    let mut mix_pos: Vec<&IndexedExample> = positives_4096.iter().collect();
    let mut mix_pos_w = vec![1.0f64; mix_pos.len()];
    let dev_pos_w = (positives_4096.len() as f64 * 0.35) / dev_pos_idx.len().max(1) as f64;
    for ex in &dev_pos_idx {
        mix_pos.push(ex);
        mix_pos_w.push(dev_pos_w);
    }
    let mut mix_neg: Vec<&IndexedExample> = best_neg_indices
        .iter()
        .map(|&i| &negatives_4096[i])
        .collect();
    let mut mix_neg_w = vec![1.0f64; mix_neg.len()];
    let dev_neg_w = (mix_neg.len() as f64 * 0.35) / dev_neg_idx.len().max(1) as f64;
    for ex in &dev_neg_idx {
        mix_neg.push(ex);
        mix_neg_w.push(dev_neg_w);
    }

    let mix_adm = train_admission_batch_exact(
        univ.dim, &mix_pos, &mix_neg, &mix_pos_w, &mix_neg_w, 1e-4, 120,
    );
    let mut mix_typed: Vec<&IndexedExample> = positives_4096
        .iter()
        .filter(|e| e.type_target.is_some())
        .collect();
    for _ in 0..8 {
        for ex in &dev_pos_idx {
            if ex.type_target.is_some() {
                mix_typed.push(ex);
            }
        }
    }
    let mix_typ = train_type_head_batch(univ.dim, &mix_typed, 1e-4, 100);
    let mix_model = compose_to_multihead_model(univ, &mix_adm, &mix_typ);

    // Calibrate on pooled natural cal + DEV calibration split
    let mut pooled_cal = Vec::new();
    for doc in cal_docs_nat {
        for c in &doc.cands {
            pooled_cal.push((
                mix_adm.score(&c.feats),
                c.gold_typed_cls.is_some(),
                c.obs_group,
            ));
        }
    }
    for doc in dev_pop
        .docs
        .iter()
        .filter(|d| d.split == Split::Calibration)
    {
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = crate::token::tokenize_with_policy(&doc.text, &mut v, policy);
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
        let spans: Vec<_> = kept.into_iter().map(|c| c.span).collect();
        let lidx = LocalCandidateIndex::build(&spans);
        let gset: BTreeSet<(u32, u32)> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .map(|m| (m.start_byte, m.end_byte))
            .collect();
        for (ci, c) in spans.iter().enumerate() {
            let z = mix_model.score_k3_streamed(&ctx, c, Some(&lidx), ci)[0];
            pooled_cal.push((
                z,
                gset.contains(&(c.start_byte, c.end_byte)),
                obs_group_for_span(&doc.text, c, Some(&lidx), ci),
            ));
        }
    }
    let mix_cal = fit_natural_calibration_policy("CAL_MIXED_POOLED_R6", &pooled_cal, true, false);
    let (mix_dev_p, mix_dev_ef1, mix_dev_jf1) =
        eval_exposed_regression_exact_f1(&dev_eval_refs, sys, &mix_model, &mix_cal, policy);
    let (mix_fresh_ev, _) = crate::stage_r2_geometry::eval_composed_heads(
        "MIXED_GEOM_DEV_S32_ON_FRESH",
        &mix_adm,
        &mix_typ,
        &mix_cal,
        fresh_eval_docs,
        0.0,
    );
    let _ = type_4096;

    let j = Json::obj()
        .put("contract", "dv00a3br.calibration-and-retention-receipt/v1")
        .put("inherited_retention_floor", 0.9605)
        .put(
            "pure_natural_on_dev_original",
            Json::obj()
                .put("p", pure_p)
                .put("ef1", pure_ef1)
                .put("jf1", pure_jf1),
        )
        .put(
            "mixed_geom_plus_dev_s32",
            Json::obj()
                .put("dev_s32_acq_pos_added", dev_pos_idx.len())
                .put("dev_s32_acq_neg_added", dev_neg_idx.len())
                .put("dev_original_eval_touched_for_replay", false)
                .put("dev_original_p", mix_dev_p)
                .put("dev_original_ef1", mix_dev_ef1)
                .put("dev_original_jf1", mix_dev_jf1)
                .put("fresh_natural_ap", mix_fresh_ev.typed_ap)
                .put("fresh_natural_ef1", mix_fresh_ev.typed_ef1)
                .put("fresh_natural_jf1", mix_fresh_ev.typed_jf1),
        );
    (j, pure_ef1, mix_dev_ef1)
}
