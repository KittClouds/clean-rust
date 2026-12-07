//! Stage B + C Computational Economics:
//! - Full-path 3x5x30 child-process latency protocol with continuous `GetSystemTimes` host CPU telemetry
//! - Allocation & peak-memory frontier (`CountingAllocator` + `K32GetProcessMemoryInfo`)
//! - Stage decomposition (canonicalize/tokenize, candidate proposal, C0-C4 extraction, scoring, materialization)
//! - Materialized Arena vs Reusable Scratch vs Streamed Accumulation comparison
//! - Familiar vs First-Contact vocabulary economics & S8/S32/S128 cold train/compile cost
//! - Independent process replay verification (`INDEPENDENT-REPLAY-RECEIPT.json`)

use std::process::Command;
use std::time::Instant;

use crate::alex::{Lexicon, ScanStats};
use crate::alloc;
use crate::candidates::{build_native_proposer, extract_native_candidates, NativeProposer};
use crate::corpus_synth::{
    build_scale_panel, generate_population, Population, ScalePanelKind, SeedBudget,
};
use crate::discriminators::{
    argmax, build_training_examples, train_all_models, ModelKind, TrainedSuite,
};
use crate::features::{
    build_idf_table, extract_into_scratch, extract_materialized, DocContext, FeatureScratch,
    LaneMask,
};
use crate::json::Json;
use crate::matcher_a1::reconcile_spans;
use crate::mem;
use crate::normalize;
use crate::registry::Registry;
use crate::sha256;
use crate::token::{tokenize_canonical_with_policy, SentencePolicy};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BenchArm {
    A0,
    A1Slot,
    A1Combined,
    A2Global,
    A3Perceptron,
    A3Logistic,
    A4Bounded,
}

impl BenchArm {
    pub const ALL: [Self; 7] = [
        Self::A0,
        Self::A1Slot,
        Self::A1Combined,
        Self::A2Global,
        Self::A3Perceptron,
        Self::A3Logistic,
        Self::A4Bounded,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::A0 => "A0",
            Self::A1Slot => "A1",
            Self::A1Combined => "A1_COMBINED",
            Self::A2Global => "A2_GLOBAL",
            Self::A3Perceptron => "A3_PERCEPTRON",
            Self::A3Logistic => "A3_LOGISTIC",
            Self::A4Bounded => "A4_BOUNDED",
        }
    }

    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "A0" => Some(Self::A0),
            "A1" => Some(Self::A1Slot),
            "A1_COMBINED" => Some(Self::A1Combined),
            "A2_GLOBAL" => Some(Self::A2Global),
            "A3_PERCEPTRON" => Some(Self::A3Perceptron),
            "A3_LOGISTIC" => Some(Self::A3Logistic),
            "A4_BOUNDED" => Some(Self::A4Bounded),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BenchWorkload {
    Shortrun,
    PanelDiverse1x,
    PanelTriggerFlood1x,
    PanelRepeatedBucket1x,
    PanelDiverse2x,
}

impl BenchWorkload {
    pub const ALL: [Self; 5] = [
        Self::Shortrun,
        Self::PanelDiverse1x,
        Self::PanelTriggerFlood1x,
        Self::PanelRepeatedBucket1x,
        Self::PanelDiverse2x,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Shortrun => "shortrun",
            Self::PanelDiverse1x => "panel_diverse_1x",
            Self::PanelTriggerFlood1x => "panel_trigger_flood_1x",
            Self::PanelRepeatedBucket1x => "panel_repeated_bucket_1x",
            Self::PanelDiverse2x => "panel_diverse_2x",
        }
    }

    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "shortrun" => Some(Self::Shortrun),
            "panel_diverse_1x" => Some(Self::PanelDiverse1x),
            "panel_trigger_flood_1x" => Some(Self::PanelTriggerFlood1x),
            "panel_repeated_bucket_1x" => Some(Self::PanelRepeatedBucket1x),
            "panel_diverse_2x" => Some(Self::PanelDiverse2x),
            _ => None,
        }
    }
}

pub struct MaterializedProvisional {
    pub start_byte: u32,
    pub end_byte: u32,
    pub class_id: u8,
    pub margin: f32,
}

pub struct ScanOutputSummary {
    pub output_hash: String,
    pub outputs: usize,
    pub candidates: usize,
    pub tokens: usize,
    pub sentences: usize,
}

pub fn load_workload_text(
    pop: &Population,
    wl: BenchWorkload,
    shortrun_path: &str,
) -> Result<String, String> {
    match wl {
        BenchWorkload::Shortrun => std::fs::read_to_string(shortrun_path)
            .map_err(|e| format!("failed reading {shortrun_path}: {e}")),
        BenchWorkload::PanelDiverse1x => Ok(build_scale_panel(pop, ScalePanelKind::Diverse1x)),
        BenchWorkload::PanelTriggerFlood1x => {
            Ok(build_scale_panel(pop, ScalePanelKind::TriggerFlood1x))
        }
        BenchWorkload::PanelRepeatedBucket1x => {
            Ok(build_scale_panel(pop, ScalePanelKind::RepeatedBucket1x))
        }
        BenchWorkload::PanelDiverse2x => Ok(build_scale_panel(pop, ScalePanelKind::Diverse2x)),
    }
}

/// Executes one full uncached scan from raw UTF-8 `&str` through fully materialized provisional output.
/// Zero document-derived state is cached across calls.
pub fn run_arm_once(
    arm: BenchArm,
    text: &str,
    r05_lexicon: &Lexicon,
    proposer: &NativeProposer,
    idf: &[f32],
    suite: &TrainedSuite,
    policy: SentencePolicy,
) -> ScanOutputSummary {
    assert!(std::str::from_utf8(text.as_bytes()).is_ok());

    match arm {
        BenchArm::A0 => {
            let mut stats = ScanStats::default();
            let hits = r05_lexicon.scan_with_stats(text, &mut stats);
            let mut buf = Vec::with_capacity(hits.len() * 12);
            for h in &hits {
                buf.extend_from_slice(&h.start.to_le_bytes());
                buf.extend_from_slice(&h.end.to_le_bytes());
                buf.push(h.source as u8);
            }
            ScanOutputSummary {
                output_hash: sha256::hex(&sha256::digest(&buf)),
                outputs: hits.len(),
                candidates: hits.len(),
                tokens: 0,
                sentences: 0,
            }
        }
        BenchArm::A1Slot => {
            let (canon, offsets) = normalize::canonicalize(text);
            let mut vocab = proposer.vocab.fork();
            let (tokens, sentences) =
                tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);
            let cands = crate::candidates::match_slot_patterns(
                &proposer.pset,
                &proposer.slot_item_index,
                &tokens,
            );
            let mut buf = Vec::with_capacity(cands.len() * 12);
            for c in &cands {
                buf.extend_from_slice(&c.start_byte.to_le_bytes());
                buf.extend_from_slice(&c.end_byte.to_le_bytes());
                buf.extend_from_slice(&c.pattern_id.to_le_bytes());
            }
            ScanOutputSummary {
                output_hash: sha256::hex(&sha256::digest(&buf)),
                outputs: cands.len(),
                candidates: cands.len(),
                tokens: tokens.len(),
                sentences: sentences.len(),
            }
        }
        BenchArm::A1Combined => {
            let (canon, offsets) = normalize::canonicalize(text);
            let mut a0_stats = ScanStats::default();
            let hits = r05_lexicon.scan_canonical(text, &canon, &offsets, &mut a0_stats);
            let mut vocab = proposer.vocab.fork();
            let (tokens, sentences) =
                tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);
            let cands = crate::candidates::match_slot_patterns(
                &proposer.pset,
                &proposer.slot_item_index,
                &tokens,
            );
            let dummy: Vec<crate::pattern::Candidate> = cands
                .iter()
                .map(|c| crate::pattern::Candidate {
                    start_byte: c.start_byte,
                    end_byte: c.end_byte,
                    sentence_id: c.sentence_id,
                    pattern_id: c.pattern_id,
                })
                .collect();
            let reconciled = reconcile_spans(&hits, &dummy);
            let mut buf = Vec::with_capacity(reconciled.len() * 16);
            for r in &reconciled {
                buf.extend_from_slice(&r.start_byte.to_le_bytes());
                buf.extend_from_slice(&r.end_byte.to_le_bytes());
                buf.extend_from_slice(&r.lexical_hits.to_le_bytes());
                buf.extend_from_slice(&r.slot_candidates.to_le_bytes());
            }
            ScanOutputSummary {
                output_hash: sha256::hex(&sha256::digest(&buf)),
                outputs: reconciled.len(),
                candidates: cands.len(),
                tokens: tokens.len(),
                sentences: sentences.len(),
            }
        }
        BenchArm::A2Global
        | BenchArm::A3Perceptron
        | BenchArm::A3Logistic
        | BenchArm::A4Bounded => {
            let (tokens, sentences, cands) = extract_native_candidates(proposer, text, policy);
            let ctx = DocContext::build(
                text,
                &tokens,
                &sentences,
                proposer.vocab.base_len(),
                idf,
                &proposer.vocab,
            );
            let mut out: Vec<MaterializedProvisional> = Vec::with_capacity(cands.len());
            let mut scratch = FeatureScratch::new();
            let model_kind = match arm {
                BenchArm::A2Global => ModelKind::A2GlobalLinear,
                BenchArm::A3Perceptron => ModelKind::A3Perceptron,
                BenchArm::A3Logistic => ModelKind::A3Logistic,
                BenchArm::A4Bounded => ModelKind::A4Bounded,
                _ => unreachable!(),
            };
            for cand in &cands {
                let logits = match arm {
                    BenchArm::A2Global | BenchArm::A3Perceptron | BenchArm::A3Logistic => {
                        suite.score_linear_streamed(model_kind, &ctx, cand)
                    }
                    BenchArm::A4Bounded => {
                        suite.score_candidate_with_scratch(model_kind, &ctx, cand, &mut scratch)
                    }
                    _ => unreachable!(),
                };
                let pred = argmax(&logits) as u8;
                let margin = crate::discriminators::score_margin(&logits) as f32;
                out.push(MaterializedProvisional {
                    start_byte: cand.start_byte,
                    end_byte: cand.end_byte,
                    class_id: pred,
                    margin,
                });
            }
            let mut buf = Vec::with_capacity(out.len() * 12);
            for item in &out {
                buf.extend_from_slice(&item.start_byte.to_le_bytes());
                buf.extend_from_slice(&item.end_byte.to_le_bytes());
                buf.push(item.class_id);
            }
            ScanOutputSummary {
                output_hash: sha256::hex(&sha256::digest(&buf)),
                outputs: out.len(),
                candidates: cands.len(),
                tokens: tokens.len(),
                sentences: sentences.len(),
            }
        }
    }
}

pub fn percentile_ns(sorted: &[u64], pct: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() as f64 - 1.0) * pct).round() as usize;
    sorted[idx.min(sorted.len() - 1)] as f64
}

pub fn run_bench_child(
    arm_str: &str,
    wl_str: &str,
    warmups: usize,
    reps: usize,
    registry_path: &str,
    shortrun_path: &str,
) -> Result<(), String> {
    let arm = BenchArm::parse(arm_str).ok_or_else(|| format!("unknown arm: {arm_str}"))?;
    let wl = BenchWorkload::parse(wl_str).ok_or_else(|| format!("unknown workload: {wl_str}"))?;
    let reg_text =
        std::fs::read_to_string(registry_path).map_err(|e| format!("read registry: {e}"))?;
    let reg_sha = sha256::hex(&sha256::digest(reg_text.as_bytes()));
    let registry = Registry::parse(&reg_text, &reg_sha)?;
    let r05_lexicon = Lexicon::build(&registry.entities).map_err(|e| format!("{e}"))?;

    let pop = generate_population(101);
    let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let examples = build_training_examples(
        &pop,
        &proposer,
        &idf,
        SeedBudget::S32,
        LaneMask::ALL,
        SentencePolicy::V02Ascii,
    );
    let suite = train_all_models(&examples, LaneMask::ALL, 101);
    let text = load_workload_text(&pop, wl, shortrun_path)?;

    // Measure Stage 0: warmups.
    for _ in 0..warmups {
        let sum = run_arm_once(
            arm,
            &text,
            &r05_lexicon,
            &proposer,
            &idf,
            &suite,
            SentencePolicy::V02Ascii,
        );
        std::hint::black_box(sum.outputs);
    }

    let cpu_before = mem::cpu_times();
    let mut times_ns = Vec::with_capacity(reps);
    let mut hashes = Vec::with_capacity(reps);
    let mut outputs = 0usize;
    let mut candidates = 0usize;
    let mut tokens = 0usize;
    for _ in 0..reps {
        let t0 = Instant::now();
        let sum = run_arm_once(
            arm,
            &text,
            &r05_lexicon,
            &proposer,
            &idf,
            &suite,
            SentencePolicy::V02Ascii,
        );
        let dt = t0.elapsed().as_nanos() as u64;
        times_ns.push(dt);
        hashes.push(sum.output_hash);
        outputs = sum.outputs;
        candidates = sum.candidates;
        tokens = sum.tokens;
    }
    let cpu_after = mem::cpu_times();
    let cpu_pct = cpu_before
        .zip(cpu_after)
        .and_then(|(b, a)| mem::cpu_busy_pct(b, a));
    let mem_snap = mem::snapshot();

    let out = Json::obj()
        .put("arm", arm.as_str())
        .put("workload", wl.as_str())
        .put("bytes", text.len())
        .put("outputs", outputs)
        .put("candidates", candidates)
        .put("tokens", tokens)
        .put("cpu_busy_pct", cpu_pct.map_or(Json::Null, Json::Float))
        .put(
            "peak_ws_bytes",
            mem_snap.map_or(Json::Null, |m| Json::UInt(m.peak_working_set_bytes)),
        )
        .put(
            "ns",
            Json::Arr(times_ns.into_iter().map(Json::UInt).collect()),
        )
        .put(
            "hashes",
            Json::Arr(hashes.into_iter().map(Json::Str).collect()),
        );
    println!("{}", out.compact());
    Ok(())
}

pub fn run_full_bench_suite(
    registry_path: &str,
    shortrun_path: &str,
) -> Result<(Json, Json), String> {
    let exe = std::env::current_exe().map_err(|e| format!("current_exe: {e}"))?;
    let cases = [
        (BenchArm::A0, BenchWorkload::Shortrun),
        (BenchArm::A1Slot, BenchWorkload::Shortrun),
        (BenchArm::A1Combined, BenchWorkload::Shortrun),
        (BenchArm::A2Global, BenchWorkload::Shortrun),
        (BenchArm::A3Perceptron, BenchWorkload::Shortrun),
        (BenchArm::A3Logistic, BenchWorkload::Shortrun),
        (BenchArm::A4Bounded, BenchWorkload::Shortrun),
        (BenchArm::A1Combined, BenchWorkload::PanelDiverse1x),
        (BenchArm::A2Global, BenchWorkload::PanelDiverse1x),
        (BenchArm::A3Perceptron, BenchWorkload::PanelDiverse1x),
        (BenchArm::A3Logistic, BenchWorkload::PanelDiverse1x),
        (BenchArm::A4Bounded, BenchWorkload::PanelDiverse1x),
        (BenchArm::A3Logistic, BenchWorkload::PanelTriggerFlood1x),
        (BenchArm::A3Logistic, BenchWorkload::PanelRepeatedBucket1x),
        (BenchArm::A3Logistic, BenchWorkload::PanelDiverse2x),
    ];

    let mut summary_rows = Vec::new();
    let mut raw_rows = Vec::new();
    let mut all_cpu_windows = Vec::new();

    for &(arm, wl) in &cases {
        let mut pooled_ns = Vec::with_capacity(90);
        let mut distinct_hashes = std::collections::BTreeSet::new();
        let mut case_cpus = Vec::new();
        let mut bytes = 0u64;
        let mut outputs = 0u64;
        let mut candidates = 0u64;
        let mut peak_ws = 0u64;

        for proc_idx in 0..3usize {
            let out = Command::new(&exe)
                .args([
                    "bench-child",
                    arm.as_str(),
                    wl.as_str(),
                    "5",
                    "30",
                    registry_path,
                    shortrun_path,
                ])
                .output()
                .map_err(|e| format!("spawn bench-child: {e}"))?;
            if !out.status.success() {
                return Err(format!(
                    "bench-child failed for {}/{}: {}",
                    arm.as_str(),
                    wl.as_str(),
                    String::from_utf8_lossy(&out.stderr)
                ));
            }
            let txt = String::from_utf8_lossy(&out.stdout);
            let parsed = crate::json::parse(txt.trim())?;
            bytes = parsed.get("bytes").and_then(Json::as_u64).unwrap_or(0);
            outputs = parsed.get("outputs").and_then(Json::as_u64).unwrap_or(0);
            candidates = parsed.get("candidates").and_then(Json::as_u64).unwrap_or(0);
            if let Some(ws) = parsed.get("peak_ws_bytes").and_then(Json::as_u64) {
                peak_ws = peak_ws.max(ws);
            }
            if let Some(c) = parsed.get("cpu_busy_pct").and_then(Json::as_f64) {
                case_cpus.push(c);
                all_cpu_windows.push(c);
            }
            if let Some(ns_arr) = parsed.get("ns").and_then(Json::as_arr) {
                for v in ns_arr {
                    if let Some(ns) = v.as_u64() {
                        pooled_ns.push(ns);
                    }
                }
            }
            if let Some(h_arr) = parsed.get("hashes").and_then(Json::as_arr) {
                for v in h_arr {
                    if let Some(s) = v.as_str() {
                        distinct_hashes.insert(s.to_string());
                    }
                }
            }
            raw_rows.push(Json::obj().put("proc_idx", proc_idx).put("payload", parsed));
        }

        pooled_ns.sort_unstable();
        let p50_ms = percentile_ns(&pooled_ns, 0.50) / 1_000_000.0;
        let p95_ms = percentile_ns(&pooled_ns, 0.95) / 1_000_000.0;
        let p99_ms = percentile_ns(&pooled_ns, 0.99) / 1_000_000.0;
        let max_ms = (*pooled_ns.last().unwrap_or(&0) as f64) / 1_000_000.0;
        let mut sorted_cpu = case_cpus.clone();
        sorted_cpu.sort_by(|a, b| a.total_cmp(b));
        let cpu_med = sorted_cpu.get(sorted_cpu.len() / 2).copied().unwrap_or(0.0);
        let cpu_max = sorted_cpu.last().copied().unwrap_or(0.0);

        summary_rows.push(
            Json::obj()
                .put("arm", arm.as_str())
                .put("workload", wl.as_str())
                .put("bytes", bytes)
                .put("outputs", outputs)
                .put("candidates", candidates)
                .put("observations", pooled_ns.len())
                .put("distinct_output_hashes", distinct_hashes.len())
                .put("deterministic", distinct_hashes.len() == 1)
                .put(
                    "output_hash",
                    distinct_hashes.into_iter().next().unwrap_or_default(),
                )
                .put("p50_ms", p50_ms)
                .put("p95_ms", p95_ms)
                .put("p99_ms", p99_ms)
                .put("max_ms", max_ms)
                .put("peak_ws_bytes", peak_ws)
                .put("cpu_med_pct", cpu_med)
                .put("cpu_max_pct", cpu_max),
        );
    }

    all_cpu_windows.sort_by(|a, b| a.total_cmp(b));
    let cpu_min = all_cpu_windows.first().copied().unwrap_or(0.0);
    let cpu_med = all_cpu_windows
        .get(all_cpu_windows.len() / 2)
        .copied()
        .unwrap_or(0.0);
    let cpu_mean = if all_cpu_windows.is_empty() {
        0.0
    } else {
        all_cpu_windows.iter().sum::<f64>() / all_cpu_windows.len() as f64
    };
    let cpu_max = all_cpu_windows.last().copied().unwrap_or(0.0);
    let isolation_status = if cpu_med > 15.0 || cpu_max > 25.0 {
        "PROVISIONAL_PARTIAL_ISOLATION"
    } else {
        "ISOLATED_QUIET_HOST"
    };

    let summary_json = Json::obj()
        .put("contract", "dv00a2.bench-summary/v1")
        .put(
            "protocol",
            "3 fresh processes x 5 warmups x 30 measured = 90 obs/case",
        )
        .put("isolation_status", isolation_status)
        .put(
            "continuous_cpu_telemetry",
            Json::obj()
                .put("windows", all_cpu_windows.len())
                .put("min_pct", cpu_min)
                .put("median_pct", cpu_med)
                .put("mean_pct", cpu_mean)
                .put("max_pct", cpu_max),
        )
        .put("cases", Json::Arr(summary_rows));

    let raw_json = Json::obj()
        .put("contract", "dv00a2.bench-raw/v1")
        .put("child_runs", Json::Arr(raw_rows));

    Ok((summary_json, raw_json))
}

/// Measures allocation/memory frontier, extraction layout economics (Arena vs Scratch vs Streamed),
/// stage decomposition, familiar vs first-contact vocab economics, and cold S8/S32/S128 training cost.
pub fn run_resource_and_economics(
    registry_path: &str,
    shortrun_path: &str,
) -> Result<Json, String> {
    let reg_text =
        std::fs::read_to_string(registry_path).map_err(|e| format!("read registry: {e}"))?;
    let reg_sha = sha256::hex(&sha256::digest(reg_text.as_bytes()));
    let registry = Registry::parse(&reg_text, &reg_sha)?;
    let r05_lexicon = Lexicon::build(&registry.entities).map_err(|e| format!("{e}"))?;
    let shortrun_text =
        std::fs::read_to_string(shortrun_path).map_err(|e| format!("read shortrun: {e}"))?;

    let pop = generate_population(101);
    let mut cold_rows = Vec::new();
    for budget in SeedBudget::ALL {
        let t0 = Instant::now();
        let prop = build_native_proposer(&pop, budget, SentencePolicy::V02Ascii);
        let t_prop = t0.elapsed().as_secs_f64() * 1000.0;

        let t1 = Instant::now();
        let idf = build_idf_table(&prop.df, prop.vocab.base_len(), prop.total_train_docs);
        let ex = build_training_examples(
            &pop,
            &prop,
            &idf,
            budget,
            LaneMask::ALL,
            SentencePolicy::V02Ascii,
        );
        let t_ex = t1.elapsed().as_secs_f64() * 1000.0;

        let t2 = Instant::now();
        let suite = train_all_models(&ex, LaneMask::ALL, 101);
        let t_train = t2.elapsed().as_secs_f64() * 1000.0;

        let t3 = Instant::now();
        let _cal = crate::calibration::calibrate_model(
            &suite,
            ModelKind::A3Logistic,
            &pop,
            &prop,
            SentencePolicy::V02Ascii,
        );
        let t_cal = t3.elapsed().as_secs_f64() * 1000.0;

        cold_rows.push(
            Json::obj()
                .put("budget", budget.as_str())
                .put("proposer_ms", t_prop)
                .put("examples_ms", t_ex)
                .put("train_all_models_ms", t_train)
                .put("calibration_a3_ms", t_cal)
                .put("total_cold_ms", t_prop + t_ex + t_train + t_cal)
                .put("patterns", prop.pset.len())
                .put("compiled_pattern_bytes", prop.pset.compiled_bytes())
                .put("feature_dim", suite.feature_dim)
                .put("retained_state_bytes", suite.retained_bytes)
                .put("train_examples", suite.train_examples),
        );
    }

    let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let examples = build_training_examples(
        &pop,
        &proposer,
        &idf,
        SeedBudget::S32,
        LaneMask::ALL,
        SentencePolicy::V02Ascii,
    );
    let suite = train_all_models(&examples, LaneMask::ALL, 101);
    let panel_1x = build_scale_panel(&pop, ScalePanelKind::Diverse1x);

    // 1. Per-arm allocation frontier on `panel_diverse_1x`.
    let mut alloc_rows = Vec::new();
    for arm in BenchArm::ALL {
        alloc::reset();
        alloc::ENABLED.store(true, std::sync::atomic::Ordering::SeqCst);
        let sum = run_arm_once(
            arm,
            &panel_1x,
            &r05_lexicon,
            &proposer,
            &idf,
            &suite,
            SentencePolicy::V02Ascii,
        );
        alloc::ENABLED.store(false, std::sync::atomic::Ordering::SeqCst);
        let snap = alloc::snapshot();
        let mem_snap = mem::snapshot();
        alloc_rows.push(
            Json::obj()
                .put("arm", arm.as_str())
                .put("workload", "panel_diverse_1x")
                .put("outputs", sum.outputs)
                .put("candidates", sum.candidates)
                .put("allocations", snap.allocations)
                .put("allocated_bytes", snap.allocated_bytes)
                .put(
                    "retained_delta_bytes",
                    snap.allocated_bytes.saturating_sub(snap.deallocated_bytes),
                )
                .put(
                    "peak_ws_bytes",
                    mem_snap.map_or(0, |m| m.peak_working_set_bytes),
                ),
        );
    }

    // 2. Arena vs Scratch vs Streamed C0-C4 extraction + scoring on `panel_diverse_1x`.
    let (toks, sents, cands) =
        extract_native_candidates(&proposer, &panel_1x, SentencePolicy::V02Ascii);
    let ctx = DocContext::build(
        &panel_1x,
        &toks,
        &sents,
        proposer.vocab.base_len(),
        &idf,
        &proposer.vocab,
    );
    let avg_nnz: f64 = if cands.is_empty() {
        0.0
    } else {
        let mut sc = FeatureScratch::new();
        let sum_nnz: usize = cands
            .iter()
            .map(|c| {
                extract_into_scratch(&ctx, c, LaneMask::ALL, &mut sc);
                sc.items.len()
            })
            .sum();
        sum_nnz as f64 / cands.len() as f64
    };

    let layout_cmp = compare_feature_layouts(&ctx, &cands, &suite);

    // 3. Familiar vs First-Contact vocabulary economics (`panel_diverse_1x` vs `shortrun.md` OOV text).
    let vocab_econ = vec![
        measure_vocab_economics("familiar_panel_1x", &panel_1x, &proposer),
        measure_vocab_economics("first_contact_shortrun", &shortrun_text, &proposer),
    ];

    // 4. Stage timing decomposition on `panel_diverse_1x` and `shortrun`.
    let stage_panel =
        measure_stage_decomposition("panel_diverse_1x", &panel_1x, &proposer, &idf, &suite);
    let stage_shortrun =
        measure_stage_decomposition("shortrun", &shortrun_text, &proposer, &idf, &suite);

    Ok(Json::obj()
        .put("contract", "dv00a2.resource-frontier/v1")
        .put("cold_build_and_train", Json::Arr(cold_rows))
        .put("per_arm_allocations_panel_1x", Json::Arr(alloc_rows))
        .put("candidate_count_panel_1x", cands.len())
        .put("mean_features_per_candidate", avg_nnz)
        .put("feature_layout_comparison", layout_cmp)
        .put("vocab_economics", Json::Arr(vocab_rows_to_json(vocab_econ)))
        .put(
            "stage_decomposition",
            Json::Arr(vec![stage_panel, stage_shortrun]),
        ))
}

fn compare_feature_layouts(
    ctx: &DocContext<'_>,
    cands: &[crate::candidates::CandidateSpan],
    suite: &TrainedSuite,
) -> Json {
    // Materialized arena
    alloc::reset();
    alloc::ENABLED.store(true, std::sync::atomic::Ordering::SeqCst);
    let t0 = Instant::now();
    let mut checksum = 0usize;
    for c in cands {
        let feats = extract_materialized(ctx, c, LaneMask::ALL);
        let logits = suite.score_slice(ModelKind::A3Logistic, &feats, c.pattern_id);
        checksum += argmax(&logits);
    }
    let dt_arena = t0.elapsed().as_secs_f64() * 1000.0;
    alloc::ENABLED.store(false, std::sync::atomic::Ordering::SeqCst);
    let al_arena = alloc::snapshot();
    std::hint::black_box(checksum);

    // Reusable scratch buffer
    alloc::reset();
    alloc::ENABLED.store(true, std::sync::atomic::Ordering::SeqCst);
    let t1 = Instant::now();
    let mut scratch = FeatureScratch::new();
    let mut checksum2 = 0usize;
    for c in cands {
        let logits =
            suite.score_candidate_with_scratch(ModelKind::A3Logistic, ctx, c, &mut scratch);
        checksum2 += argmax(&logits);
    }
    let dt_scratch = t1.elapsed().as_secs_f64() * 1000.0;
    alloc::ENABLED.store(false, std::sync::atomic::Ordering::SeqCst);
    let al_scratch = alloc::snapshot();
    std::hint::black_box(checksum2);

    // Zero-allocation streamed scoring
    alloc::reset();
    alloc::ENABLED.store(true, std::sync::atomic::Ordering::SeqCst);
    let t2 = Instant::now();
    let mut checksum3 = 0usize;
    for c in cands {
        let logits = suite.score_linear_streamed(ModelKind::A3Logistic, ctx, c);
        checksum3 += argmax(&logits);
    }
    let dt_stream = t2.elapsed().as_secs_f64() * 1000.0;
    alloc::ENABLED.store(false, std::sync::atomic::Ordering::SeqCst);
    let al_stream = alloc::snapshot();
    std::hint::black_box(checksum3);

    Json::obj()
        .put(
            "materialized_arena",
            Json::obj()
                .put("ms", dt_arena)
                .put("allocations", al_arena.allocations)
                .put("allocated_bytes", al_arena.allocated_bytes),
        )
        .put(
            "reusable_scratch",
            Json::obj()
                .put("ms", dt_scratch)
                .put("allocations", al_scratch.allocations)
                .put("allocated_bytes", al_scratch.allocated_bytes),
        )
        .put(
            "streamed_linear",
            Json::obj()
                .put("ms", dt_stream)
                .put("allocations", al_stream.allocations)
                .put("allocated_bytes", al_stream.allocated_bytes),
        )
}

struct VocabEcon {
    label: &'static str,
    bytes: usize,
    tokens: usize,
    base_hits: usize,
    first_contact_oov_tokens: usize,
    distinct_oov_interned: usize,
    allocations: u64,
    allocated_bytes: u64,
    tokenize_ms: f64,
}

fn measure_vocab_economics(
    label: &'static str,
    text: &str,
    proposer: &NativeProposer,
) -> VocabEcon {
    let base_len = proposer.vocab.base_len();
    alloc::reset();
    alloc::ENABLED.store(true, std::sync::atomic::Ordering::SeqCst);
    let t0 = Instant::now();
    let mut vocab = proposer.vocab.fork();
    let (toks, _) = crate::token::tokenize(text, &mut vocab);
    let dt = t0.elapsed().as_secs_f64() * 1000.0;
    alloc::ENABLED.store(false, std::sync::atomic::Ordering::SeqCst);
    let snap = alloc::snapshot();

    let oov_occ = toks.iter().filter(|t| t.norm_id >= base_len).count();
    let base_hits = toks.len().saturating_sub(oov_occ);
    let distinct_oov = (vocab.len() as u32).saturating_sub(base_len) as usize;

    VocabEcon {
        label,
        bytes: text.len(),
        tokens: toks.len(),
        base_hits,
        first_contact_oov_tokens: oov_occ,
        distinct_oov_interned: distinct_oov,
        allocations: snap.allocations,
        allocated_bytes: snap.allocated_bytes,
        tokenize_ms: dt,
    }
}

fn vocab_rows_to_json(rows: Vec<VocabEcon>) -> Vec<Json> {
    rows.into_iter()
        .map(|r| {
            Json::obj()
                .put("label", r.label)
                .put("bytes", r.bytes)
                .put("tokens", r.tokens)
                .put("base_vocab_hits", r.base_hits)
                .put("first_contact_oov_occurrences", r.first_contact_oov_tokens)
                .put("distinct_oov_interned", r.distinct_oov_interned)
                .put("tokenize_allocations", r.allocations)
                .put("tokenize_allocated_bytes", r.allocated_bytes)
                .put("tokenize_ms", r.tokenize_ms)
        })
        .collect()
}

fn measure_stage_decomposition(
    workload: &'static str,
    text: &str,
    proposer: &NativeProposer,
    idf: &[f32],
    suite: &TrainedSuite,
) -> Json {
    let rounds = 10usize;
    let mut ns_tok = Vec::with_capacity(rounds);
    let mut ns_cand = Vec::with_capacity(rounds);
    let mut ns_ctx_and_score = Vec::with_capacity(rounds);
    let mut cand_count = 0usize;

    for _ in 0..rounds {
        let t0 = Instant::now();
        let (canon, offsets) = normalize::canonicalize(text);
        let mut vocab = proposer.vocab.fork();
        let (tokens, sentences) = tokenize_canonical_with_policy(
            text,
            &canon,
            &offsets,
            &mut vocab,
            SentencePolicy::V02Ascii,
        );
        ns_tok.push(t0.elapsed().as_nanos() as u64);

        let t1 = Instant::now();
        let cands = crate::candidates::match_slot_patterns(
            &proposer.pset,
            &proposer.slot_item_index,
            &tokens,
        );
        ns_cand.push(t1.elapsed().as_nanos() as u64);
        cand_count = cands.len();

        let t2 = Instant::now();
        let ctx = DocContext::build(
            text,
            &tokens,
            &sentences,
            proposer.vocab.base_len(),
            idf,
            &proposer.vocab,
        );
        let mut out = Vec::with_capacity(cands.len());
        for c in &cands {
            let logits = suite.score_linear_streamed(ModelKind::A3Logistic, &ctx, c);
            out.push((c.start_byte, c.end_byte, argmax(&logits) as u8));
        }
        std::hint::black_box(out);
        ns_ctx_and_score.push(t2.elapsed().as_nanos() as u64);
    }

    ns_tok.sort_unstable();
    ns_cand.sort_unstable();
    ns_ctx_and_score.sort_unstable();
    let tok_ms = percentile_ns(&ns_tok, 0.50) / 1_000_000.0;
    let cand_ms = percentile_ns(&ns_cand, 0.50) / 1_000_000.0;
    let score_ms = percentile_ns(&ns_ctx_and_score, 0.50) / 1_000_000.0;

    Json::obj()
        .put("workload", workload)
        .put("candidates", cand_count)
        .put("p50_canonicalize_tokenize_ms", tok_ms)
        .put("p50_candidate_propose_ms", cand_ms)
        .put("p50_context_score_materialize_ms", score_ms)
        .put("p50_stage_sum_ms", tok_ms + cand_ms + score_ms)
}

pub fn run_independent_replay(
    bench_summary: &Json,
    registry_path: &str,
    shortrun_path: &str,
) -> Result<Json, String> {
    let exe = std::env::current_exe().map_err(|e| format!("current_exe: {e}"))?;
    let mut checks = Vec::new();
    let mut all_match = true;

    let targets = [
        ("A1_COMBINED", "panel_diverse_1x"),
        ("A2_GLOBAL", "panel_diverse_1x"),
        ("A3_PERCEPTRON", "panel_diverse_1x"),
        ("A3_LOGISTIC", "panel_diverse_1x"),
        ("A4_BOUNDED", "panel_diverse_1x"),
        ("A3_LOGISTIC", "shortrun"),
    ];

    for &(arm, wl) in &targets {
        let expected_hash = bench_summary
            .get("cases")
            .and_then(Json::as_arr)
            .and_then(|arr| {
                arr.iter().find(|row| {
                    row.get("arm").and_then(Json::as_str) == Some(arm)
                        && row.get("workload").and_then(Json::as_str) == Some(wl)
                })
            })
            .and_then(|row| row.get("output_hash").and_then(Json::as_str))
            .unwrap_or("")
            .to_string();

        let out = Command::new(&exe)
            .args([
                "bench-child",
                arm,
                wl,
                "0",
                "1",
                registry_path,
                shortrun_path,
            ])
            .output()
            .map_err(|e| format!("spawn replay child: {e}"))?;
        if !out.status.success() {
            return Err(format!("replay child failed on {arm}/{wl}"));
        }
        let parsed = crate::json::parse(String::from_utf8_lossy(&out.stdout).trim())?;
        let replayed_hash = parsed
            .get("hashes")
            .and_then(Json::as_arr)
            .and_then(|a| a.first())
            .and_then(Json::as_str)
            .unwrap_or("")
            .to_string();
        let matched = !expected_hash.is_empty() && expected_hash == replayed_hash;
        if !matched {
            all_match = false;
        }
        checks.push(
            Json::obj()
                .put("arm", arm)
                .put("workload", wl)
                .put("expected_hash", expected_hash)
                .put("replayed_hash", replayed_hash)
                .put("matched", matched),
        );
    }

    Ok(Json::obj()
        .put("contract", "dv00a2.independent-replay/v1")
        .put("all_match", all_match)
        .put("checks", Json::Arr(checks)))
}
