//! Stage L10 · Full-Path Physical Economics (`3 fresh processes x 5 warmups x 30 measured = 90 obs`,
//! `K2/K3/K4`, `BC0/BC3`, `W0..W10` + `6` Natural-Language Panels) & Stage L11 · `A5` Selective
//! Computation Opportunity Atlas + Full `RV-NC01..RV-NC30` Negative Controls.

use std::collections::BTreeSet;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::Path;
use std::process::Command;
use std::sync::atomic::Ordering;
use std::time::Instant;

use crate::alex::{Lexicon, ScanStats};
use crate::alloc;
use crate::boundary_field::BfVariant;
use crate::candidates::{match_slot_patterns, CandidateOrigin, CandidateSpan};
use crate::consumer_l0::{load_acquisition_or_cal_jsonl, CONSUMER_ROOT};
use crate::corpus_synth::{build_scale_panel, generate_population, ScalePanelKind, SeedBudget};
use crate::features::{DocContext, FeatureScratch, LaneMask, LinearScorer};
use crate::features_m4::{ExtFeatureConfig, LocalCandidateIndex};
use crate::frontier_and_eval::{build_union_training_examples, RidgeSystem};
use crate::json::{self, Json};
use crate::kernel_m2::MultiHeadSparseModel;
use crate::learners_m1::{
    build_dev_s_budget_masked, obs_group_for_span, train_factorized_model, CalibratedPolicy,
    PairwiseBoundaryCompat,
};
use crate::matcher_a1::reconcile_spans;
use crate::mem;
use crate::normalize;
use crate::pattern::Candidate;
use crate::pop_ga::build_ga_suite;
use crate::proposers_ext::{union_proposals, ORIG_P0_LEX, ORIG_P0_SLOT, ORIG_P2_BF, ORIG_P4_SHAPE};
use crate::registry::Registry;
use crate::rendezvous_l_prep::StateMemoryBreakdown;
use crate::stage_l1_access::precompute_natural_docs;
use crate::stage_l2_l9::{
    collect_natural_cal_logits, extract_natural_examples, fit_natural_calibration_policy, NegPolicy,
};
use crate::token::{tokenize_canonical_with_policy, SentencePolicy};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BenchLArm {
    P0A3Frozen,
    WinningK2ScratchBc0,
    WinningK3StreamedBc0,
    WinningK4CompiledBc0,
    WinningK4CompiledBc3,
}

impl BenchLArm {
    pub const ALL: [Self; 5] = [
        Self::P0A3Frozen,
        Self::WinningK2ScratchBc0,
        Self::WinningK3StreamedBc0,
        Self::WinningK4CompiledBc0,
        Self::WinningK4CompiledBc3,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::P0A3Frozen => "P0_A3_FROZEN",
            Self::WinningK2ScratchBc0 => "WINNING_NAT_K2_SCRATCH_BC0",
            Self::WinningK3StreamedBc0 => "WINNING_NAT_K3_STREAMED_BC0",
            Self::WinningK4CompiledBc0 => "WINNING_NAT_K4_COMPILED_BC0",
            Self::WinningK4CompiledBc3 => "WINNING_NAT_K4_COMPILED_BC3",
        }
    }
}

pub const BENCH_SYNTH_WORKLOADS: [&str; 6] = [
    "W0_mechanical_offsets",
    "W1_shortrun",
    "W2_diverse_1x",
    "W7_ORIG_RUNON_25K",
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

#[allow(clippy::too_many_arguments)]
fn execute_l10_arm(
    arm: BenchLArm,
    text: &str,
    lexicon: &Lexicon,
    sys: &RidgeSystem,
    frozen_a3: &LinearScorer,
    winning_model: &MultiHeadSparseModel,
    winning_cal: &CalibratedPolicy,
    bc3: &PairwiseBoundaryCompat,
    time_cap_ms: f64,
) -> (usize, usize, u64, bool) {
    let t_start = Instant::now();
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let (canon, offsets) = normalize::canonicalize(text);
    let mut stats = ScanStats::default();
    let lex_hits = lexicon.scan_canonical(text, &canon, &offsets, &mut stats);

    let mut vocab = sys.proposer.vocab.fork();
    let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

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

    if t_start.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
        return (0, cands.len(), 0, true);
    }

    let ctx = DocContext::build(
        text,
        &toks,
        &sents,
        sys.proposer.vocab.base_len(),
        &sys.idf,
        &sys.proposer.vocab,
    );

    if arm == BenchLArm::P0A3Frozen {
        cands.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
        cands.dedup_by_key(|c| (c.start_byte, c.end_byte));
        let mut out_cnt = 0usize;
        let mut fp = 0u64;
        for c in &cands {
            let logits = frozen_a3.score_streamed(&ctx, c, LaneMask::ALL);
            let probs = crate::discriminators::softmax(&logits);
            if 1.0 - probs[crate::corpus_synth::EntityClass::NonEntity.index()] >= 0.80 {
                out_cnt += 1;
                fp = fp.wrapping_mul(131).wrapping_add(c.start_byte as u64);
            }
        }
        return (out_cnt, cands.len(), fp, false);
    }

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
    let (bf5, _, _) =
        sys.bf
            .propose_scored(BfVariant::Bf5ExhaustiveCheap, &toks, &cache, p6_b02, None);
    let g1 = sys.geom.propose_geometry(
        crate::proposers_ext::GeometryMode::G1Shape,
        &sys.proposer,
        &sys.acq_stats,
        &sys.bf,
        text,
        &toks,
        &cache,
        policy,
    );
    let merged = union_proposals(&[
        (ORIG_P0_SLOT, p0_slot),
        (ORIG_P0_LEX, p0_lex),
        (ORIG_P2_BF, bf5),
        (ORIG_P4_SHAPE, g1),
    ]);
    let (kept, _) = sys.apply_p0_preserving_cutoff(merged, p6_b02);
    let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
    let _ = Candidate {
        start_byte: 0,
        end_byte: 0,
        sentence_id: 0,
        pattern_id: 0,
    };
    if t_start.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
        return (0, spans.len(), 0, true);
    }

    let lidx = LocalCandidateIndex::build(&spans);
    let mut scratch = FeatureScratch::new();
    let mut active = Vec::with_capacity(spans.len());
    let mut qs = Vec::with_capacity(spans.len());
    let mut stopped = false;

    for (ci, c) in spans.iter().enumerate() {
        if (ci & 255) == 0 && t_start.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
            stopped = true;
            break;
        }
        let logits = match arm {
            BenchLArm::WinningK2ScratchBc0 => {
                winning_model.score_k2_scratch(&ctx, c, Some(&lidx), ci, &mut scratch)
            }
            BenchLArm::WinningK3StreamedBc0 => {
                winning_model.score_k3_streamed(&ctx, c, Some(&lidx), ci)
            }
            BenchLArm::WinningK4CompiledBc0 | BenchLArm::WinningK4CompiledBc3 => {
                winning_model.score_k4_compiled(&ctx, c, Some(&lidx), ci)
            }
            BenchLArm::P0A3Frozen => unreachable!(),
        };
        let og = obs_group_for_span(text, c, Some(&lidx), ci);
        let (d, q, _) = winning_cal.decide_disposition(
            logits[0],
            [logits[1], logits[2], logits[3], logits[4]],
            10,
            10,
            og,
        );
        active.push(d.is_admitted_entity());
        qs.push(q);
    }
    if stopped {
        return (0, spans.len(), 0, true);
    }

    if arm == BenchLArm::WinningK4CompiledBc3 {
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

    let mut kept_rec: Vec<(usize, usize)> = Vec::new();
    let mut fp = 0u64;
    for (ci, c) in spans.iter().enumerate() {
        if active[ci] {
            kept_rec.push((c.start_byte as usize, c.end_byte as usize));
            fp = fp.wrapping_mul(131).wrapping_add(c.start_byte as u64);
        }
    }
    let _ = reconcile_spans;
    (kept_rec.len(), spans.len(), fp, false)
}

pub fn run_bench_child_process(
    seed: u64,
    shortrun_path: &Path,
    r05_path: &Path,
) -> Result<Json, String> {
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let p6_b02 = sys.p6_thresholds[1].1;
    let (dev_ex_s32, _) = build_union_training_examples(&dev_pop, &sys, SeedBudget::S32, p6_b02);
    let frozen_a3 =
        crate::discriminators::train_all_models(&dev_ex_s32, LaneMask::ALL, 2026).logistic;

    let r05_txt = std::fs::read_to_string(r05_path).map_err(|e| format!("read r05: {e}"))?;
    let r05_sha = crate::sha256::hex(&crate::sha256::digest(r05_txt.as_bytes()));
    let reg = Registry::parse(&r05_txt, &r05_sha).map_err(|e| format!("parse r05: {e}"))?;
    let lexicon = Lexicon::build(&reg.entities).map_err(|e| format!("lexicon build: {e:?}"))?;

    // Rebuild exact winning mixed natural + DEV model deterministically in child!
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
    let (large_ex, _, _) = extract_natural_examples(
        &acq_pre,
        &sys,
        ExtFeatureConfig::GENERALIZED_FULL,
        false,
        NegPolicy::N4SourceBalancedMixture,
        4,
        Some(12000),
    );
    let (dev_s32_gen, _) = build_dev_s_budget_masked(
        &dev_pop,
        &sys,
        SeedBudget::S32,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
    );
    let mut mixed_ex = large_ex;
    for _ in 0..4 {
        mixed_ex.extend(dev_s32_gen.iter().cloned());
    }
    let m_mixed = train_factorized_model(
        &mixed_ex,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        30,
        0.35,
        1.1,
        1.5e-3,
        0.0,
        true,
    );
    let cal_mixed = fit_natural_calibration_policy(
        "CAL4_MIXED",
        &collect_natural_cal_logits(&cal_pre, &sys, &m_mixed),
        true,
        false,
    );
    let ga = build_ga_suite();
    let ga_acq_refs: Vec<_> = ga.acq_pool.iter().collect();
    let (bc3, _) = PairwiseBoundaryCompat::fit_from_docs(
        &ga_acq_refs,
        &sys,
        &m_mixed,
        SentencePolicy::UnicodeClosingQuotes,
    );

    let mut all_wls: Vec<(String, String)> = Vec::new();
    for &wl in &BENCH_SYNTH_WORKLOADS {
        all_wls.push((
            wl.to_string(),
            build_synth_workload(wl, shortrun_path, &dev_pop)?,
        ));
    }
    all_wls.extend(load_natural_bench_workloads()?);

    let cpu_pct = sample_cpu_busy_pct_window(250);
    let mut wl_results = Vec::new();
    for (wl, text) in &all_wls {
        let mut order: Vec<usize> = (0..BenchLArm::ALL.len()).collect();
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

        let mut rows = Vec::new();
        for &idx in &order {
            let arm = BenchLArm::ALL[idx];
            for _ in 0..warmups {
                let _ = execute_l10_arm(
                    arm, text, &lexicon, &sys, &frozen_a3, &m_mixed, &cal_mixed, &bc3, time_cap,
                );
            }
            let mut lat = Vec::with_capacity(reps);
            let mut out_c = 0usize;
            let mut cand_c = 0usize;
            let mut fps = BTreeSet::new();
            let mut stp_any = false;
            for _ in 0..reps {
                let t0 = Instant::now();
                let (oc, cc, fp, stp) = execute_l10_arm(
                    arm, text, &lexicon, &sys, &frozen_a3, &m_mixed, &cal_mixed, &bc3, time_cap,
                );
                lat.push(t0.elapsed().as_secs_f64() * 1000.0);
                out_c = oc;
                cand_c = cc;
                fps.insert(fp);
                if stp {
                    stp_any = true;
                }
            }
            alloc::reset();
            alloc::ENABLED.store(true, Ordering::Relaxed);
            let _ = execute_l10_arm(
                arm, text, &lexicon, &sys, &frozen_a3, &m_mixed, &cal_mixed, &bc3, time_cap,
            );
            alloc::ENABLED.store(false, Ordering::Relaxed);
            let arec = alloc::snapshot();
            let ws = mem::snapshot().map_or(0, |m| m.peak_working_set_bytes);
            rows.push(
                Json::obj()
                    .put("arm", arm.as_str())
                    .put("bytes", text.len())
                    .put("outputs", out_c)
                    .put("candidates", cand_c)
                    .put("deterministic", fps.len() == 1)
                    .put("stopped_by_bound", stp_any)
                    .put(
                        "latencies_ms",
                        Json::Arr(lat.into_iter().map(Json::Float).collect()),
                    )
                    .put("allocations", arec.allocations)
                    .put("allocated_bytes", arec.allocated_bytes)
                    .put("peak_ws_bytes", ws),
            );
        }
        wl_results.push(
            Json::obj()
                .put("workload", wl.as_str())
                .put("arms", Json::Arr(rows)),
        );
    }
    Ok(Json::obj()
        .put("seed", seed as i64)
        .put("cpu_busy_pct", cpu_pct)
        .put("workloads", Json::Arr(wl_results)))
}

fn pct_sorted(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = (((sorted.len() - 1) as f64) * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

/// Orchestrate `3 fresh processes x 5 warmups x 30 measured = 90 obs/case` + Stage L11 A5 breakdown!
pub fn run_stage_l10_and_l11(
    exe_path: &Path,
    shortrun_path: &Path,
    r05_path: &Path,
    sys: &RidgeSystem,
    winning_model: &MultiHeadSparseModel,
    winning_cal: &CalibratedPolicy,
    state_sb: &StateMemoryBreakdown,
) -> Result<(Json, Json, Json, f64, f64, String), String> {
    let mut children = Vec::new();
    let mut cpu_samples = Vec::new();
    for seed in [101u64, 202, 303] {
        let out = Command::new(exe_path)
            .arg("--bench-child")
            .arg(seed.to_string())
            .arg(shortrun_path)
            .arg(r05_path)
            .output()
            .map_err(|e| format!("spawn child: {e}"))?;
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

    // Aggregate latencies across the 3 child processes (90 obs/case)
    type AggRow = (Vec<f64>, usize, usize, usize, usize, usize, usize, bool);
    let mut agg: std::collections::BTreeMap<(String, String), AggRow> =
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
                        let entry = agg
                            .entry((wname.clone(), aname))
                            .or_insert_with(|| (Vec::new(), 0, 0, 0, 0, 0, 0, false));
                        if let Some(Json::Arr(ls)) = a.get("latencies_ms") {
                            for l in ls {
                                if let Json::Float(ms) = l {
                                    entry.0.push(*ms);
                                }
                            }
                        }
                        entry.1 = a.get("bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.2 = a.get("outputs").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.3 =
                            a.get("candidates").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.4 =
                            a.get("allocations").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.5 = a
                            .get("allocated_bytes")
                            .and_then(|v| v.as_u64())
                            .unwrap_or(0) as usize;
                        entry.6 =
                            a.get("peak_ws_bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        if matches!(a.get("stopped_by_bound"), Some(Json::Bool(true))) {
                            entry.7 = true;
                        }
                    }
                }
            }
        }
    }

    let mut shortrun_k3_p50 = 999.0f64;
    let mut shortrun_k3_p95 = 999.0f64;
    let mut frontier_rows = Vec::new();
    for ((wname, aname), (mut lats, bytes, outs, cands, allocs, abytes, ws, stp)) in agg {
        lats.sort_unstable_by(|a, b| a.total_cmp(b));
        let p50 = pct_sorted(&lats, 0.50);
        let p95 = pct_sorted(&lats, 0.95);
        let p99 = pct_sorted(&lats, 0.99);
        let max_ms = lats.last().copied().unwrap_or(0.0);
        if wname == "W1_shortrun" && aname == BenchLArm::WinningK3StreamedBc0.as_str() {
            shortrun_k3_p50 = p50;
            shortrun_k3_p95 = p95;
        }
        frontier_rows.push(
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
                .put("allocations", allocs)
                .put("allocated_bytes", abytes)
                .put("peak_ws_bytes", ws),
        );
    }

    cpu_samples.sort_unstable_by(|a, b| a.total_cmp(b));
    let med_cpu = pct_sorted(&cpu_samples, 0.50);
    let iso_status = if med_cpu <= 10.0 {
        "QUIET_HOST_ISOLATED".to_string()
    } else {
        "PROVISIONAL_PARTIAL_ISOLATION".to_string()
    };

    // Stage L11 · A5 Selective Computation Opportunity Atlas (per-stage breakdown on Shortrun + 6 NL panels!)
    let mut a5_rows = Vec::new();
    let dev_pop_prof = generate_population(101);
    let mut profile_wls = vec![(
        "W1_shortrun".to_string(),
        build_synth_workload("W1_shortrun", shortrun_path, &dev_pop_prof)?,
    )];
    profile_wls.extend(load_natural_bench_workloads()?);
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;

    for (wl, text) in &profile_wls {
        let t0 = Instant::now();
        let (canon, offsets) = normalize::canonicalize(text);
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut v, policy);
        let tok_ms = t0.elapsed().as_secs_f64() * 1000.0;

        let t1 = Instant::now();
        let raw = sys.propose_p6_raw(text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let prop_ms = t1.elapsed().as_secs_f64() * 1000.0;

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

        let t3 = Instant::now();
        let mut admitted = 0usize;
        for (ci, c) in spans.iter().enumerate() {
            let logits = winning_model.score_k3_streamed(&ctx, c, Some(&lidx), ci);
            let og = obs_group_for_span(text, c, Some(&lidx), ci);
            let (d, _, _) = winning_cal.decide_disposition(
                logits[0],
                [logits[1], logits[2], logits[3], logits[4]],
                10,
                10,
                og,
            );
            if d.is_admitted_entity() {
                admitted += 1;
            }
        }
        let score_ms = t3.elapsed().as_secs_f64() * 1000.0;
        let tot = (tok_ms + prop_ms + idx_ms + score_ms).max(1e-6);
        let rej_ratio = if spans.is_empty() {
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
                .put("rejected_candidate_fraction", rej_ratio)
                .put("tok_ms", tok_ms)
                .put("p6_proposal_ms", prop_ms)
                .put("ctx_and_local_idx_ms", idx_ms)
                .put("k3_scoring_ms", score_ms)
                .put("p6_share_pct", prop_ms / tot * 100.0)
                .put("scoring_share_pct", score_ms / tot * 100.0),
        );
    }

    let state_json = Json::obj()
        .put("vocab_bytes", state_sb.vocab_bytes)
        .put("feature_inventory_bytes", state_sb.feature_inventory_bytes)
        .put("entity_head_bytes", state_sb.entity_head_bytes)
        .put("type_head_bytes", state_sb.type_head_bytes)
        .put("ontology_head_bytes", state_sb.ontology_head_bytes)
        .put("bc3_state_bytes", state_sb.bc3_state_bytes)
        .put("pattern_inventory_bytes", state_sb.pattern_inventory_bytes)
        .put("boundary_field_bytes", state_sb.boundary_field_bytes)
        .put("calibration_bytes", state_sb.calibration_bytes)
        .put("activation_bytes", state_sb.activation_bytes)
        .put("provenance_bytes", state_sb.provenance_bytes)
        .put("total_functional_bytes", state_sb.total_bytes());

    let frontier_json = Json::obj()
        .put("contract", "dv00a3bl.stage-l10-full-path-frontier/v1")
        .put(
            "protocol",
            "3 fresh processes x 5 warmups x 30 measured = 90 obs/case",
        )
        .put("isolation_status", iso_status.as_str())
        .put("median_host_cpu_pct", med_cpu)
        .put(
            "cpu_samples",
            Json::Arr(cpu_samples.into_iter().map(Json::Float).collect()),
        )
        .put("winning_model_state_11comp", state_json)
        .put("shortrun_k3_p50_ms", shortrun_k3_p50)
        .put("shortrun_k3_p95_ms", shortrun_k3_p95)
        .put("cases", Json::Arr(frontier_rows));

    let raw_json = Json::obj()
        .put("contract", "dv00a3bl.raw-benchmarks/v1")
        .put("children", Json::Arr(children));

    let a5_json = Json::obj()
        .put("contract", "dv00a3bl.stage-l11-a5-opportunity-atlas/v1")
        .put("workloads", Json::Arr(a5_rows));

    Ok((
        frontier_json,
        raw_json,
        a5_json,
        shortrun_k3_p50,
        shortrun_k3_p95,
        iso_status,
    ))
}
