//! Stage R4: Pre-SELECT Freeze Barrier Check, Single-Pass Frozen `DA-SELECT (160)` Evaluation,
//! `DA-REG (326)` Diagnostic, `RI01..RI15` 4-World Corruption Frontier on `DA-SELECT`,
//! Full-Path 28-Workload SOLO Physical Benchmark (`3 x (5 + 30)`), and Active vs Retained Parameter Ledger.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::time::Instant;

use discovery_virus_wm_01d_r::acquisition::{
    acquire_witness_relationships_fast, canonical_surface_key, OperationalCandidate,
    OperationalDocument,
};
use discovery_virus_wm_01d_r::associative_register::{
    l2_norm, Am3WriteGate, AssociativeConfig, AssociativeRegister, ZeroNormPolicy,
};
use discovery_virus_wm_01d_r::consumers::{
    GUM_COURT_MENTAL_EXCLUDED, LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01d_r::corpus_synth::{generate_population, EntityClass};
use discovery_virus_wm_01d_r::demand_driven::{
    execute_demand_prepared, extract_borrowed_from_engine, AttentionExpenditureLedger,
    DemandConfig, DemandScratchArena, RawSpanCountsSource,
};
use discovery_virus_wm_01d_r::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, SelectivePolicy,
};
use discovery_virus_wm_01d_r::exact_register::{
    ExactWitnessRegister, ExecutionMode, WitnessEntry,
};
use discovery_virus_wm_01d_r::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01d_r::head_abi::ComposedCapsule;
use discovery_virus_wm_01d_r::json::{self, Json};
use discovery_virus_wm_01d_r::kernel::{
    emit_base_cached_fids, emit_rf1_stack, emit_rf3_zero_alloc, KernelScratch, KernelTables,
    LookupBackend, EMPTY_FID,
};
use discovery_virus_wm_01d_r::kernel_m2::{stable_log_softmax_4, RecognitionDisposition};
use discovery_virus_wm_01d_r::lifecycle::{
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01d_r::recognition::{
    DocContextScratch, ExactFrontendWorkspace, ExactRecognitionEngine,
};
use discovery_virus_wm_01d_r::regime::{evaluate_regime_hook, RegimePolicy};
use discovery_virus_wm_01d_r::sha256;
use discovery_virus_wm_01d_r::stage_c6_c8::build_c7_workload;
use discovery_virus_wm_01d_r::stage_r6_r7::load_natural_bench_workloads;
use discovery_virus_wm_01d_r::token::SentencePolicy;
use discovery_virus_wm_01d_r::wm01d_d4_d5::{
    evaluate_doc_closed_loop, ClosedLoopConfig, L4Mode,
};
use discovery_virus_wm_01d_r::wm01d_eval::{
    aggregate_counts, grouped_component_bootstrap, load_frozen_runtime, load_partition,
    score_dispositions_on_doc, AggregateMetrics, DocTransitionCounts, LoadedPartition,
    DA_REG_EV_PATH, DA_REG_OP_PATH, DA_SEL_EV_PATH, DA_SEL_OP_PATH, WM01DR_ROOT,
};
use discovery_virus_wm_01d_r::wm01d_generation::{
    Wm01dGenerationManager, Wm01dLearnedGeneration,
};
use discovery_virus_wm_01d_r::wm01dr_generation::{
    evaluate_wm01dr_on_op_doc, execute_wm01dr_native_prepared, Wm01drGenerationManager,
    Wm01drLearnedGeneration, Wm01drNativeLedger,
};
use discovery_virus_wm_01d_r::wm01dr_r1_native::{
    execute_native_arena_prepared, try_run_native_on_op_doc, NativeArenaLedger, NativeArm,
    NativeConfig,
};
use discovery_virus_wm_01d_r::wm01dr_r2_integrity::{
    evaluate_ri_corruption_suite, AuthorityArm, AuthorityConfig, CorruptionScenario,
    RI_DEFAULT_RATES,
};
use discovery_virus_wm_01d_r::DV_WM01DR_BANK_ROOT;

// Zero-overhead CountingAllocator
struct CountingAllocator;
static TRACK_ALLOC: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
static LIVE_BYTES: AtomicI64 = AtomicI64::new(0);
static PEAK_LIVE_BYTES: AtomicI64 = AtomicI64::new(0);

#[inline(always)]
fn update_peak_live(new_live: i64) {
    let mut cur = PEAK_LIVE_BYTES.load(Ordering::Relaxed);
    while new_live > cur {
        match PEAK_LIVE_BYTES.compare_exchange_weak(
            cur,
            new_live,
            Ordering::Relaxed,
            Ordering::Relaxed,
        ) {
            Ok(_) => break,
            Err(actual) => cur = actual,
        }
    }
}

unsafe impl GlobalAlloc for CountingAllocator {
    #[inline]
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = unsafe { System.alloc(layout) };
        if TRACK_ALLOC.load(Ordering::Relaxed) && !ptr.is_null() {
            let sz = layout.size() as u64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(sz, Ordering::Relaxed);
            let nl = LIVE_BYTES.fetch_add(sz as i64, Ordering::Relaxed) + sz as i64;
            update_peak_live(nl);
        }
        ptr
    }
    #[inline]
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let ptr = unsafe { System.alloc_zeroed(layout) };
        if TRACK_ALLOC.load(Ordering::Relaxed) && !ptr.is_null() {
            let sz = layout.size() as u64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(sz, Ordering::Relaxed);
            let nl = LIVE_BYTES.fetch_add(sz as i64, Ordering::Relaxed) + sz as i64;
            update_peak_live(nl);
        }
        ptr
    }
    #[inline]
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        if TRACK_ALLOC.load(Ordering::Relaxed) {
            let sz = layout.size() as u64;
            LIVE_BYTES.fetch_sub(sz as i64, Ordering::Relaxed);
        }
        unsafe { System.dealloc(ptr, layout) }
    }
    #[inline]
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let new_ptr = unsafe { System.realloc(ptr, layout, new_size) };
        if TRACK_ALLOC.load(Ordering::Relaxed) && !new_ptr.is_null() {
            let old_sz = layout.size() as u64;
            let new_sz = new_size as u64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(new_sz, Ordering::Relaxed);
            let delta = new_sz as i64 - old_sz as i64;
            let nl = LIVE_BYTES.fetch_add(delta, Ordering::Relaxed) + delta;
            update_peak_live(nl);
        }
        new_ptr
    }
}

#[global_allocator]
static GLOBAL_ALLOC: CountingAllocator = CountingAllocator;

fn measure_alloc<T, F: FnOnce() -> T>(f: F) -> (T, u64, u64, i64) {
    TRACK_ALLOC.store(false, Ordering::SeqCst);
    ALLOC_CALLS.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    LIVE_BYTES.store(0, Ordering::SeqCst);
    PEAK_LIVE_BYTES.store(0, Ordering::SeqCst);
    TRACK_ALLOC.store(true, Ordering::SeqCst);
    let val = f();
    TRACK_ALLOC.store(false, Ordering::SeqCst);
    (
        val,
        ALLOC_CALLS.load(Ordering::SeqCst),
        ALLOC_BYTES.load(Ordering::SeqCst),
        PEAK_LIVE_BYTES.load(Ordering::SeqCst),
    )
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
        fn GetSystemTimes(
            idle: *mut FileTime,
            kernel: *mut FileTime,
            user: *mut FileTime,
        ) -> i32;
    }
    let to_u64 = |f: FileTime| ((f.high as u64) << 32) | (f.low as u64);
    unsafe {
        let (mut i1, mut k1, mut u1) =
            (FileTime::default(), FileTime::default(), FileTime::default());
        let (mut i2, mut k2, mut u2) =
            (FileTime::default(), FileTime::default(), FileTime::default());
        if GetSystemTimes(&mut i1, &mut k1, &mut u1) == 0 {
            return 0.0;
        }
        std::thread::sleep(std::time::Duration::from_millis(ms));
        if GetSystemTimes(&mut i2, &mut k2, &mut u2) == 0 {
            return 0.0;
        }
        let di = to_u64(i2).saturating_sub(to_u64(i1));
        let dk = to_u64(k2).saturating_sub(to_u64(k1));
        let du = to_u64(u2).saturating_sub(to_u64(u1));
        let tot = dk.saturating_add(du);
        if tot == 0 {
            0.0
        } else {
            ((tot.saturating_sub(di) as f64) / (tot as f64) * 100.0).clamp(0.0, 100.0)
        }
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
    struct Pmc {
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
        fn K32GetProcessMemoryInfo(process: isize, pps: *mut Pmc, cb: u32) -> i32;
    }
    unsafe {
        let mut pmc = Pmc {
            cb: std::mem::size_of::<Pmc>() as u32,
            ..Default::default()
        };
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

fn write_text(rel: &str, body: &str) -> Result<(), String> {
    let p = Path::new(WM01DR_ROOT).join(rel);
    if let Some(parent) = p.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }
    fs::write(&p, body).map_err(|e| format!("write {}: {e}", p.display()))
}

struct ArmEvalOut {
    metrics: AggregateMetrics,
    doc_counts: Vec<DocTransitionCounts>,
    postings: u64,
    cert_stops: u64,
    policy_stops: u64,
    auth_stops: u64,
}

impl ArmEvalOut {
    fn u_event(&self) -> i64 {
        (self.metrics.joint_r as i64 + self.metrics.joint_f as i64)
            - 2 * (self.metrics.joint_l as i64 + self.metrics.joint_a as i64)
    }
    fn u_legacy(&self) -> i64 {
        self.metrics.joint_r as i64
            - self.metrics.joint_l as i64
            - 2 * self.metrics.joint_a as i64
    }
    fn to_json(&self) -> Json {
        self.metrics
            .to_json()
            .put("postings_retained", self.postings)
            .put("u_event_lambda2", self.u_event())
            .put("legacy_utility_lambda2", self.u_legacy())
            .put("d_event", (self.metrics.joint_l + self.metrics.joint_a) as u64)
            .put("stop_certified", self.cert_stops)
            .put("stop_policy", self.policy_stops)
            .put("stop_authority", self.auth_stops)
    }
}

fn project_fast_assoc_key(
    _doc: &OperationalDocument,
    c: &OperationalCandidate,
    d_key: usize,
) -> Vec<f64> {
    let mut k = vec![0.0f64; d_key];
    let norm = canonical_surface_key(&c.surface);
    let words: Vec<&str> = norm.split_whitespace().collect();
    let add = |k: &mut [f64], h: u64, w: f64| {
        let idx = (h as usize) % d_key;
        let sign = if ((h >> 63) & 1) == 0 { 1.0 } else { -1.0 };
        k[idx] += sign * w;
    };
    let fnv = |tag: u64, b: &[u8]| -> u64 {
        let mut h = 0xcbf2_9ce4_8422_2325u64 ^ tag;
        for &x in b {
            h ^= x as u64;
            h = h.wrapping_mul(0x1000_0000_01b3);
        }
        h
    };
    add(&mut k, fnv(0x11, norm.as_bytes()), 1.0);
    if let Some(last) = words.last() {
        add(&mut k, fnv(0x22, last.as_bytes()), 0.70);
    }
    let bytes = norm.as_bytes();
    if bytes.len() >= 3 {
        for win in bytes.windows(3).take(8) {
            add(&mut k, fnv(0x33, win), 0.25);
        }
    }
    let n = l2_norm(&k);
    if n > 1e-12 {
        for x in &mut k {
            *x /= n;
        }
    }
    k
}

fn eval_am3_partition(
    part: &LoadedPartition,
    cap: &ComposedCapsule,
    label: &str,
) -> ArmEvalOut {
    let mut doc_counts = Vec::with_capacity(part.op_docs.len());
    for (doc, truth) in part.op_docs.iter().zip(part.truths.iter()) {
        let (_, regime) =
            evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);
        let mut keys = Vec::with_capacity(doc.candidates.len());
        let mut acfg = AssociativeConfig::new(128, 4);
        acfg.zero_norm_policy = ZeroNormPolicy::SkipNoOp;
        let mut assoc = AssociativeRegister::new(acfg).unwrap();
        for c in &doc.candidates {
            keys.push(if c.admitted_post_bc1 {
                project_fast_assoc_key(doc, c, 128)
            } else {
                Vec::new()
            });
        }
        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1 || c.q < 0.24 {
                continue;
            }
            let cw = WitnessEntry::compute_reliability_cw(c);
            if cw > 0.0 {
                if let RecognitionDisposition::EntityTyped(cls) = c.frozen_disposition {
                    if cls.index() < 4 {
                        let mut v = [-0.25f64; 4];
                        v[cls.index()] = 0.75;
                        let r_obs = if c.best_type_prob >= 0.68 || c.type_margin() >= 0.35 {
                            1.0
                        } else if c.best_type_prob >= 0.55 {
                            0.55
                        } else {
                            0.15
                        };
                        let _ = assoc.write_am3(
                            &keys[ci],
                            &v,
                            Am3WriteGate {
                                beta_t: 1.0,
                                confidence: cw,
                                reliability: r_obs,
                            },
                        );
                    }
                }
            }
        }
        let mut deltas = Vec::with_capacity(doc.candidates.len());
        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1
                || c.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
                || (matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                    && (c.best_type_prob >= 0.68 || c.type_margin() >= 0.35))
            {
                deltas.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
            } else {
                let raw_y = assoc
                    .read_normalized(&keys[ci])
                    .unwrap_or_else(|_| vec![0.0; 4]);
                let mean_y = raw_y.iter().sum::<f64>() / 4.0;
                let yc: Vec<f64> = raw_y.iter().map(|&v| v - mean_y).collect();
                let mag = l2_norm(&yc);
                if mag <= 0.40 || mag <= 1e-12 {
                    deltas.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
                } else {
                    let mut dz = [0.0f64; 4];
                    let sc = 1.65 / mag;
                    for k in 0..4 {
                        dz[k] = yc[k] * sc;
                    }
                    deltas.push(CandidateCorrectionDelta {
                        cand_idx: ci,
                        g_entity: regime.gain_scale,
                        delta_z_e: 0.0,
                        delta_z_t: dz,
                        delta_z_u: 0.0,
                        witness_count_read: 1,
                        witness_count_used: 1,
                        abstained_conflict: false,
                        preserved_frozen: false,
                        factor_summary: None,
                        dominant_witness_class: None,
                    });
                }
            }
        }
        let post = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, true);
        let disps: Vec<_> = post
            .iter()
            .enumerate()
            .map(|(ci, p)| (p.post_disposition, deltas[ci].g_entity > 0.0))
            .collect();
        doc_counts.push(score_dispositions_on_doc(truth, &doc.candidates, &disps));
    }
    let metrics = aggregate_counts(label, &doc_counts);
    ArmEvalOut {
        metrics,
        doc_counts,
        postings: 0,
        cert_stops: 0,
        policy_stops: 0,
        auth_stops: 0,
    }
}

fn eval_dd3_exact_partition(part: &LoadedPartition, cap: &ComposedCapsule, label: &str) -> ArmEvalOut {
    let reg_cfg = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric).reg_cfg;
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let mut doc_counts = Vec::with_capacity(part.op_docs.len());
    let mut postings = 0u64;
    for (doc, truth) in part.op_docs.iter().zip(part.truths.iter()) {
        let (_, regime) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);
        let (rels, _) = acquire_witness_relationships_fast(doc, &reg_cfg.acq_cfg, reg_cfg.min_witness_q, true);
        let mut reg = ExactWitnessRegister::new(reg_cfg);
        reg.load_relationships(&rels);
        for c in &doc.candidates {
            if c.admitted_post_bc1 {
                reg.write_frozen_witness(c);
            }
        }
        let mut deltas = Vec::with_capacity(doc.candidates.len());
        for c in &doc.candidates {
            let b = reg.read_eligible_witnesses(c);
            postings += b.witnesses.len() as u64;
            deltas.push(compute_candidate_delta(c, &b, &sel_cfg, &regime));
        }
        let post = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, true);
        let disps: Vec<_> = post
            .iter()
            .enumerate()
            .map(|(ci, p)| (p.post_disposition, deltas[ci].g_entity > 0.0))
            .collect();
        doc_counts.push(score_dispositions_on_doc(truth, &doc.candidates, &disps));
    }
    let metrics = aggregate_counts(label, &doc_counts);
    ArmEvalOut {
        metrics,
        doc_counts,
        postings,
        cert_stops: 0,
        policy_stops: 0,
        auth_stops: 0,
    }
}

fn eval_native_arm_partition(
    part: &LoadedPartition,
    cap: &ComposedCapsule,
    pgen: &Wm01dLearnedGeneration,
    arm: NativeArm,
    mode: ExecutionMode,
    label: &str,
) -> Result<ArmEvalOut, String> {
    let cfg = NativeConfig::for_arm(arm, mode);
    let mut arena = DemandScratchArena::new();
    let mut ledger = NativeArenaLedger::new();
    let mut doc_counts = Vec::with_capacity(part.op_docs.len());
    let mut postings = 0u64;
    for (doc, truth) in part.op_docs.iter().zip(part.truths.iter()) {
        let p0 = ledger.postings_retained;
        let disps = try_run_native_on_op_doc(doc, cap, pgen, cfg, &mut arena, &mut ledger)
            .map_err(|e| e.to_string())?;
        postings += ledger.postings_retained - p0;
        doc_counts.push(score_dispositions_on_doc(truth, &doc.candidates, &disps));
    }
    let metrics = aggregate_counts(label, &doc_counts);
    Ok(ArmEvalOut {
        metrics,
        doc_counts,
        postings,
        cert_stops: ledger.at2_exits,
        policy_stops: ledger.l3_skipped,
        auth_stops: 0,
    })
}

fn eval_wdr_cand_partition(
    part: &LoadedPartition,
    cap: &ComposedCapsule,
    gen: &Wm01drLearnedGeneration,
    mode: ExecutionMode,
    mask_zero: bool,
    disabled: bool,
    label: &str,
) -> Result<ArmEvalOut, String> {
    let mut arena = DemandScratchArena::new();
    let mut ledger = Wm01drNativeLedger::default();
    let mut doc_counts = Vec::with_capacity(part.op_docs.len());
    let mut postings = 0u64;
    let mut c_stop = 0u64;
    let mut p_stop = 0u64;
    let mut a_stop = 0u64;
    for (doc, truth) in part.op_docs.iter().zip(part.truths.iter()) {
        ledger.reset();
        let disps = evaluate_wm01dr_on_op_doc(
            doc, cap, gen, mode, mask_zero, disabled, &mut arena, &mut ledger,
        )
        .map_err(|e| e.to_string())?;
        postings += ledger.postings_retained;
        c_stop += ledger.stop_counts[0];
        p_stop += ledger.stop_counts[1];
        a_stop += ledger.stop_counts[4];
        doc_counts.push(score_dispositions_on_doc(truth, &doc.candidates, &disps));
    }
    let metrics = aggregate_counts(label, &doc_counts);
    Ok(ArmEvalOut {
        metrics,
        doc_counts,
        postings,
        cert_stops: c_stop,
        policy_stops: p_stop,
        auth_stops: a_stop,
    })
}

// ============================================================================
// 28 Workloads (`24` Inherited WM-01C + `4` Phase D / D-R Stress)
// ============================================================================

#[derive(Clone, Debug)]
struct WorkloadSpec {
    name: String,
    category: &'static str,
    text: String,
    text_sha256: String,
}

fn repeat_to_bytes_exact(seed_chunk: &str, target: usize) -> String {
    let mut out = String::with_capacity(target + seed_chunk.len());
    while out.len() < target {
        if out.len() + seed_chunk.len() <= target {
            out.push_str(seed_chunk);
        } else {
            let mut cut = (target - out.len()).min(seed_chunk.len());
            while !seed_chunk.is_char_boundary(cut) {
                cut -= 1;
            }
            out.push_str(&seed_chunk[..cut]);
        }
    }
    out
}

fn load_longest_clean_da_reg_doc() -> Result<(String, String), String> {
    let f = File::open(DA_REG_OP_PATH).map_err(|e| format!("open da_reg_op: {e}"))?;
    let reader = BufReader::new(f);
    let mut best_id = String::new();
    let mut best_text = String::new();
    for line_res in reader.lines() {
        let line = line_res.map_err(|e| e.to_string())?;
        if line.len() > best_text.len() {
            let j = json::parse(&line).map_err(|e| e.to_string())?;
            let did = j
                .get("document_id")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            if did == GUM_COURT_MENTAL_EXCLUDED
                || LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.contains(&did.as_str())
            {
                continue;
            }
            if let Some(t) = j.get("text").and_then(|v| v.as_str()) {
                if t.len() > best_text.len() {
                    best_id = did;
                    best_text = t.to_string();
                }
            }
        }
    }
    Ok((best_id, best_text))
}

fn build_all_28_workloads(shortrun_path: &Path) -> Result<Vec<WorkloadSpec>, String> {
    let dev_pop = generate_population(101);
    let mut specs = Vec::with_capacity(28);
    for (out_name, src_name, cat) in [
        ("W0_mechanical_offsets", "W0_mechanical_offsets", "synthetic_micro"),
        ("W1_shortrun", "W1_shortrun", "real_doc_shortrun"),
        ("W2_diverse_1x", "W2_diverse_1x", "synthetic_panel"),
        ("W7_ORIG_RUNON_25K", "W7_ORIG_RUNON_25K", "adversarial_runon_empty"),
        (
            "W7B_DV7_ENTITY_BEARING_32K",
            "W7B_ENTITY_BEARING_ADVERSARIAL",
            "adversarial_runon_entity_32k",
        ),
    ] {
        let text = build_c7_workload(src_name, shortrun_path, &dev_pop)?;
        let h = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: out_name.to_string(),
            category: cat,
            text,
            text_sha256: h,
        });
    }
    {
        let text = repeat_to_bytes_exact(
            "Inspector Elena Vance reviewed Northbridge Tower near Harbor Basin while Dr. Aris Thorne inspected Meridian Labs and Silverpeak Transit reports across ",
            159_398,
        );
        let h = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: "W7B_EK01_ENTITY_RUNON_25K".to_string(),
            category: "adversarial_runon_entity_160k",
            text,
            text_sha256: h,
        });
    }
    for (name, cat) in [
        ("W9_entity_free_background", "synthetic_entity_free_160k"),
        ("W10_nested_overlap_stress", "synthetic_nested_stress_160k"),
    ] {
        let text = build_c7_workload(name, shortrun_path, &dev_pop)?;
        let h = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: name.to_string(),
            category: cat,
            text,
            text_sha256: h,
        });
    }
    let nat_raw = load_natural_bench_workloads()?;
    let mut nat_map: BTreeMap<String, String> = nat_raw.into_iter().collect();
    for nm in [
        "NL_HIGH_DENSITY",
        "NL_CROSSNER_TECH",
        "NL_WNUT_UGC_LOWER",
        "NL_GUM_NEWS",
        "NL_LITBANK_NESTED",
        "NL_ENTITY_FREE",
    ] {
        let text = nat_map.remove(nm).ok_or_else(|| format!("missing {nm}"))?;
        let h = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: nm.to_string(),
            category: "natural_calibration_panel",
            text,
            text_sha256: h,
        });
    }
    let push_synth = |specs: &mut Vec<WorkloadSpec>, nm: &str, cat: &'static str, text: String| {
        let h = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: nm.to_string(),
            category: cat,
            text,
            text_sha256: h,
        });
    };
    push_synth(
        &mut specs,
        "WM_S1_DENSE_REPEATED_ENTITIES",
        "wm01b_dense_repeated_entities",
        repeat_to_bytes_exact(
            "Dr. Elena Vance directed Meridian Research Institute (MRI) in Zurich.\nYesterday MRI partnered with Northbridge Aerospace and Senator Marcus Chen.\nSpeaking for MRI, Vance confirmed Northbridge Aerospace delivered Project Helios.\n\n",
            65_536,
        ),
    );
    push_synth(
        &mut specs,
        "WM_S2_COMPETING_SAME_SURFACE",
        "wm01b_competing_same_surface",
        repeat_to_bytes_exact(
            "Mercury launched into low orbit near Cape Canaveral after telemetry checks.\nEarlier, Mercury Corp reported quarterly hardware revenue in Boston.\nWashington signed the bipartisan maritime treaty while George Washington arrived.\nColumbia Pictures filmed scenes beside the Columbia River gorge.\n\n",
            49_152,
        ),
    );
    {
        let mut s = String::from(
            "Inspector Elena Vance and Pacific Rail Authority published audit ledger 14.\n\n",
        );
        let filler = "The seasonal precipitation measurements remained stable throughout most monitoring stations across the valley.\n";
        while s.len() < 62_000 {
            s.push_str(filler);
        }
        s.push_str("\nLater, Vance briefed Pacific Rail on station repairs in Osaka.\n");
        push_synth(&mut specs, "WM_S3_LONG_RECURRENCE_GAPS", "wm01b_long_recurrence_gaps", s);
    }
    {
        let (_, text) = load_longest_clean_da_reg_doc()?;
        push_synth(&mut specs, "WM_S4_LONG_NATURAL_DISCOURSE", "wm01b_long_natural_discourse", text);
    }
    {
        let mut s = String::new();
        for i in 0..420usize {
            let a = (b'A' + (i % 26) as u8) as char;
            let b = (b'a' + ((i / 26) % 26) as u8) as char;
            let c = (b'a' + ((i / 676) % 26) as u8) as char;
            writeln!(
                s,
                "Director {a}{b}{c}Vance_{i:03} met {a}{b}{c}Holdings_{i:03} in New {a}{b}burg_{i:03}."
            )
            .unwrap();
        }
        push_synth(&mut specs, "WM_S5_CAPACITY_EXHAUSTION", "wm01b_capacity_exhaustion", s);
    }
    {
        let mut s = String::new();
        for i in 0..54 {
            writeln!(
                s,
                "Sentence {i:02}: Dr. Elena Vance briefed Meridian Labs on checkpoint {i}."
            )
            .unwrap();
        }
        push_synth(&mut specs, "WC_S1_CAP_BOUNDARY_48_576", "wm01c_cap_boundary_stress", s);
    }
    push_synth(
        &mut specs,
        "WC_S2_REPEATED_MENTION_FANOUT",
        "wm01c_repeated_fanout_stress",
        repeat_to_bytes_exact(
            "Director Marcus Chen announced Pacific Orbital Systems (POS) opened headquarters in Osaka.\nInspectors from POS reviewed Project Aurora alongside Chen and Northbridge Bank.\n\n",
            48_000,
        ),
    );
    push_synth(
        &mut specs,
        "WC_S3_CONFLICTING_BINDINGS_COMPETING",
        "wm01c_competing_bindings_stress",
        repeat_to_bytes_exact(
            "Senator Jordan addressed the assembly in Geneva while Jordan signed trade treaties.\nColumbia launched its flagship studio while Columbia flooded valley farmland.\n\n",
            40_000,
        ),
    );
    {
        let mut s = String::new();
        for i in 0..160 {
            writeln!(
                s,
                "Record {i:03}: President Barack Obama and Angela Merkel visited London and Berlin for United Nations summits."
            )
            .unwrap();
        }
        push_synth(
            &mut specs,
            "WC_S4_SPARSE_INTERVENTION_HIGH_CONF",
            "wm01c_sparse_at2_stress",
            s,
        );
    }
    // 24. Restored WM-01C WC_S5_STRICT_CAUSAL_PREFIX_STREAM!
    {
        let mut s = String::new();
        for sec in 0..12usize {
            writeln!(s, "Section {sec}:").unwrap();
            writeln!(
                s,
                "Dr. Elena Vance directed Meridian Research Institute (MRI) during phase {sec} trials in Zurich."
            )
            .unwrap();
            for j in 0..8usize {
                writeln!(
                    s,
                    "Line {j}: The ambient sensor logs remained nominal across corridor {sec}-{j}."
                )
                .unwrap();
            }
            writeln!(
                s,
                "Afterward, Vance confirmed MRI completed phase {sec} review.\n"
            )
            .unwrap();
        }
        push_synth(
            &mut specs,
            "WC_S5_STRICT_CAUSAL_PREFIX_STREAM",
            "wm01c_causal_stream_stress",
            s,
        );
    }
    // 25..28 Phase D / D-R Stress Workloads
    push_synth(
        &mut specs,
        "WD_S5_LEARNED_ALIAS_OOO_MIX",
        "wm01d_alias_ooo_stress",
        repeat_to_bytes_exact(
            "Acronym NARA partnered with United Nations (UN) and Enzyme_X12 gene locus near Berlin.\nDr. A. Vance reviewed UN reports beside Enzyme_X12 findings in Geneva.\n\n",
            44_000,
        ),
    );
    push_synth(
        &mut specs,
        "WDR_S6_ADVERSARIAL_DUP_CORRUPTION_STORM",
        "wm01dr_dup_storm_stress",
        repeat_to_bytes_exact(
            "Vance visited Zurich. Vance met Vance near Vance Tower while Vance signed the Vance Charter in Zurich.\nMRI aligned MRI protocols with MRI divisions across Zurich.\n\n",
            48_000,
        ),
    );
    {
        let mut s = String::new();
        for i in 0..180 {
            writeln!(
                s,
                "Dispatch {i:03}: Microsoft Corporation and Stanford University signed joint accord in Tokyo with Secretary Blinken."
            )
            .unwrap();
        }
        push_synth(
            &mut specs,
            "WDR_S7_LOW_BUDGET_CERTIFIED_STOP_STREAM",
            "wm01dr_certified_stop_stress",
            s,
        );
    }
    push_synth(
        &mut specs,
        "WDR_S8_DISAGREEMENT_HIGH_CONFLICT_DISCOURSE",
        "wm01dr_high_conflict_stress",
        repeat_to_bytes_exact(
            "Paris hosted peace talks while Paris filed trademark suits against Paris Logistics in Georgia.\nGeorgia certified alpine sensors as Georgia launched orbital satellites from Mercury.\n\n",
            44_000,
        ),
    );

    assert_eq!(specs.len(), 28);
    Ok(specs)
}

#[allow(clippy::too_many_arguments)]
fn build_fast_operational_doc(
    doc_id: &str,
    text: &str,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    tables: &KernelTables,
    frontend: &mut ExactFrontendWorkspace,
    ctx_scratch: &mut DocContextScratch,
    scratch: &mut KernelScratch,
) -> OperationalDocument {
    let p6_b02 = sys.p6_thresholds[1].1;
    frontend.prepare_document(text, sys, SentencePolicy::UnicodeClosingQuotes, p6_b02);
    let ctx = frontend.build_doc_context(text, sys, ctx_scratch);
    scratch.doc_cache.prepare(text, ctx.tokens, ctx.base_vocab_len, ctx.idf, tables);
    let spans = &frontend.spans;
    let n = spans.len();
    let eval_rf1 = cap.cfg.typ_rf1 || (cap.cfg.onto_rf1 && cap.cfg.use_u4);
    let mut candidates = Vec::with_capacity(n);
    let mut survivors = Vec::with_capacity(n / 8 + 16);
    for (ci, c) in spans.iter().enumerate() {
        let mut z_e = cap.b_e as f64;
        emit_base_cached_fids(&ctx, &scratch.doc_cache, tables, c, |fid, v| {
            z_e += cap.w_e[fid as usize] as f64 * (v as f64);
        });
        if cap.cfg.adm_rf3 {
            emit_rf3_zero_alloc(&scratch.doc_cache, tables, c, |fid, v| {
                z_e += cap.w_e[fid as usize] as f64 * (v as f64);
            });
        }
        let q = cap.apply_exist_prob(z_e);
        let adm = q >= cap.tau_exist;
        if adm {
            survivors.push(ci);
        }
        let surf = if adm {
            text.get(c.start_byte as usize..c.end_byte as usize)
                .unwrap_or("")
                .to_string()
        } else {
            String::new()
        };
        candidates.push(OperationalCandidate {
            cand_idx: ci,
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            tok_start: c.tok_start,
            tok_end: c.tok_end,
            sentence_id: c.sentence_id,
            paragraph_id: 0,
            section_id: 0,
            surface: surf,
            p6_origin_mask: c.origin as u16,
            p6_pattern_id: c.pattern_id,
            z_e,
            q,
            z_t: [0.0; 4],
            r_probs: [0.25; 4],
            z_u: cap.b_u as f64,
            u: 1.0,
            best_type: EntityClass::Person,
            best_type_prob: 0.25,
            second_type_prob: 0.25,
            admitted_pre_bc1: adm,
            bc1_suppressed: false,
            admitted_post_bc1: adm,
            frozen_disposition: RecognitionDisposition::NonEntity,
            feature_digest_u64: ((c.start_byte as u64) << 32) | (c.end_byte as u64),
            base_feat_count: 0,
            rf3_feat_count: 0,
            rf1_feat_count: 0,
        });
    }
    for &ci in &survivors {
        let c = &spans[ci];
        let mut z_t = [
            cap.b_t[0] as f64,
            cap.b_t[1] as f64,
            cap.b_t[2] as f64,
            cap.b_t[3] as f64,
        ];
        let mut z_u = cap.b_u as f64;
        emit_base_cached_fids(&ctx, &scratch.doc_cache, tables, c, |fid, v| {
            let fv = v as f64;
            let row = cap.w_t[fid as usize];
            z_t[0] += row[0] as f64 * fv;
            z_t[1] += row[1] as f64 * fv;
            z_t[2] += row[2] as f64 * fv;
            z_t[3] += row[3] as f64 * fv;
            z_u += cap.w_u[fid as usize] as f64 * fv;
        });
        if eval_rf1 {
            emit_rf1_stack(text, c, |k, v| {
                let fid = tables.get_rf1_fid(k);
                if fid != EMPTY_FID {
                    let fv = v as f64;
                    if cap.cfg.typ_rf1 {
                        let row = cap.w_t[fid as usize];
                        z_t[0] += row[0] as f64 * fv;
                        z_t[1] += row[1] as f64 * fv;
                        z_t[2] += row[2] as f64 * fv;
                        z_t[3] += row[3] as f64 * fv;
                    }
                    if cap.cfg.onto_rf1 && cap.cfg.use_u4 {
                        z_u += cap.w_u[fid as usize] as f64 * fv;
                    }
                }
            });
        }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let bk = (0..4)
            .max_by(|&a, &b| probs[a].total_cmp(&probs[b]))
            .unwrap();
        let mut sorted_p = probs;
        sorted_p.sort_by(|a, b| b.total_cmp(a));
        let oc = &mut candidates[ci];
        oc.z_t = z_t;
        oc.r_probs = probs;
        oc.best_type = EntityClass::from_index(bk);
        oc.best_type_prob = probs[bk];
        oc.second_type_prob = sorted_p[1];
        oc.z_u = z_u;
        oc.u = if cap.cfg.use_u4 {
            discovery_virus_wm_01d_r::kernel_m2::stable_sigmoid(z_u).unwrap_or(0.5)
        } else {
            1.0
        };
    }
    let mut order = survivors.clone();
    order.sort_by(|&a, &b| candidates[b].q.total_cmp(&candidates[a].q).then_with(|| a.cmp(&b)));
    let mut kept_spans: Vec<(u32, u32, usize)> = Vec::new();
    for ci in order {
        let (sb, eb) = (candidates[ci].start_byte, candidates[ci].end_byte);
        if kept_spans.iter().any(|&(ks, ke, _)| sb < ke && ks < eb) {
            candidates[ci].admitted_post_bc1 = false;
            candidates[ci].bc1_suppressed = true;
        } else {
            kept_spans.push((sb, eb, ci));
            let oc = &mut candidates[ci];
            oc.frozen_disposition = if cap.cfg.use_u4 && oc.u < cap.tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else if oc.best_type_prob < cap.tau_defer {
                RecognitionDisposition::EntityTypeUnknown
            } else {
                RecognitionDisposition::EntityTyped(oc.best_type)
            };
        }
    }
    let toks = frontend.toks.clone();
    let sents = frontend.sents.clone();
    ExactFrontendWorkspace::reclaim_doc_context(ctx, ctx_scratch);
    OperationalDocument {
        doc_id: doc_id.to_string(),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        text: text.to_string(),
        sentence_spans: sents,
        paragraph_spans: vec![(0, text.len() as u32)],
        section_markers: vec![0u32],
        tokens: toks,
        candidates,
    }
}

fn summarize_ns(samples: &[u64]) -> Json {
    let mut s = samples.to_vec();
    s.sort_unstable();
    let mean = s.iter().map(|&x| x as f64).sum::<f64>() / s.len().max(1) as f64;
    let p = |q: f64| -> f64 {
        let idx = ((s.len() as f64 - 1.0) * q).round() as usize;
        s[idx.min(s.len() - 1)] as f64 / 1_000_000.0
    };
    Json::obj()
        .put("n", s.len() as u64)
        .put("mean_ms", mean / 1_000_000.0)
        .put("p50_ms", p(0.50))
        .put("p95_ms", p(0.95))
        .put("min_ms", p(0.0))
}

fn main() -> Result<(), String> {
    let t_start = Instant::now();
    // 1. Verify Freeze Manifest + Generation SHA-256 BEFORE opening DA-SELECT!
    let freeze_raw = fs::read_to_string(
        Path::new(WM01DR_ROOT).join("manifests").join("FINAL-POLICY-FREEZE.json"),
    )
    .map_err(|e| format!("read FINAL-POLICY-FREEZE: {e}"))?;
    let freeze_j = json::parse(&freeze_raw)?;
    assert_eq!(
        freeze_j.get("status").and_then(|v| v.as_str()),
        Some("FROZEN_BEFORE_DA_SELECT"),
        "Freeze barrier violated!"
    );
    let frozen_sha = freeze_j
        .get("generation_file_sha256")
        .and_then(|v| v.as_str())
        .ok_or("missing generation_file_sha256")?
        .to_string();

    let gen_path = Path::new(DV_WM01DR_BANK_ROOT)
        .join("generations")
        .join("wm01dr_cand.wm01drgen");
    let gen_bytes = fs::read(&gen_path).map_err(|e| format!("read wm01drgen: {e}"))?;
    let actual_sha = sha256::digest_hex(&gen_bytes);
    assert_eq!(actual_sha, frozen_sha, "Frozen .wm01drgen SHA mismatch");

    let mut gmgr = Wm01drGenerationManager::new();
    let cand_gen = gmgr.load_and_verify(&gen_path)?;
    gmgr.bind_active(cand_gen.clone(), false)?;

    let parent_path = Path::new(DV_WM01DR_BANK_ROOT)
        .join("generations")
        .join("wm01d_parent_frozen.wm01dgen");
    let mut pmgr = Wm01dGenerationManager::new();
    let _ = pmgr.locate_file(&parent_path)?;
    let parent_gen = pmgr.validate_and_decode()?;
    pmgr.bind_and_activate_research(parent_gen.clone(), false)?;

    let rt = load_frozen_runtime()?;
    // 2. Single-pass read-only load of DA-SELECT (160) + DA-REG (326)
    let sel = load_partition("DA-SELECT", DA_SEL_OP_PATH, DA_SEL_EV_PATH, &rt)?;
    let reg = load_partition("DA-REG", DA_REG_OP_PATH, DA_REG_EV_PATH, &rt)?;
    println!(
        "[R4] Freeze verified (sha={}..). Opened single-pass DA-SELECT={} & DA-REG={}",
        &actual_sha[..12],
        sel.op_docs.len(),
        reg.op_docs.len()
    );

    // ========================================================================
    // STAGE R4.1: Single-Pass Frozen Evaluation on DA-SELECT (160) & DA-REG (326)
    // ========================================================================
    let eval_suite = |part: &LoadedPartition, tag: &str| -> Result<Vec<ArmEvalOut>, String> {
        Ok(vec![
            eval_native_arm_partition(part, &rt.cap, &parent_gen, NativeArm::Nr0FrozenBase, ExecutionMode::OfflineSymmetric, &format!("{tag}_FROZEN_BASE_E3"))?,
            eval_native_arm_partition(part, &rt.cap, &parent_gen, NativeArm::Nr2Dd4At2ExactExit, ExecutionMode::OfflineSymmetric, &format!("{tag}_DD4_SP7_OFF"))?,
            eval_native_arm_partition(part, &rt.cap, &parent_gen, NativeArm::Nr3CausalPrefixDd4, ExecutionMode::CausalPrefixOnly, &format!("{tag}_DD4_SP7_CAU"))?,
            eval_dd3_exact_partition(part, &rt.cap, &format!("{tag}_DD3_CAP3_EXACT")),
            eval_am3_partition(part, &rt.cap, &format!("{tag}_AM3_D128_F32")),
            eval_native_arm_partition(part, &rt.cap, &parent_gen, NativeArm::Nr4PortWm01dFrozen, ExecutionMode::OfflineSymmetric, &format!("{tag}_WM01D_PARENT_OFF"))?,
            eval_native_arm_partition(part, &rt.cap, &parent_gen, NativeArm::Nr4PortWm01dFrozen, ExecutionMode::CausalPrefixOnly, &format!("{tag}_WM01D_PARENT_CAU"))?,
            eval_native_arm_partition(part, &rt.cap, &parent_gen, NativeArm::Nr5L3Only, ExecutionMode::OfflineSymmetric, &format!("{tag}_NR5_L3_ONLY"))?,
            eval_native_arm_partition(part, &rt.cap, &parent_gen, NativeArm::Nr6ScalarL4Only, ExecutionMode::OfflineSymmetric, &format!("{tag}_NR6_SCALAR_L4_ONLY"))?,
            eval_wdr_cand_partition(part, &rt.cap, &cand_gen, ExecutionMode::OfflineSymmetric, false, false, &format!("{tag}_WDR_CAND_OFF"))?,
            eval_wdr_cand_partition(part, &rt.cap, &cand_gen, ExecutionMode::CausalPrefixOnly, false, false, &format!("{tag}_WDR_CAND_CAU"))?,
            eval_wdr_cand_partition(part, &rt.cap, &cand_gen, ExecutionMode::OfflineSymmetric, true, false, &format!("{tag}_WDR_ZERO_EVID"))?,
            eval_wdr_cand_partition(part, &rt.cap, &cand_gen, ExecutionMode::OfflineSymmetric, false, true, &format!("{tag}_WDR_DISABLED"))?,
        ])
    };

    let sel_runs = eval_suite(&sel, "DA_SELECT")?;
    let reg_runs = eval_suite(&reg, "DA_REG")?;

    // Check zero-diff invariant on Zero-Evidence & Disabled
    assert_eq!(sel_runs[11].metrics.disp_changed, 0);
    assert_eq!(sel_runs[12].metrics.disp_changed, 0);

    // B = 2000 grouped bootstrap on DA-SELECT (seed = 20261207 per precommitment)
    let boots = vec![
        grouped_component_bootstrap("WDR_CAND_OFF_vs_FROZEN", &sel_runs[0].doc_counts, &sel_runs[9].doc_counts, 2000, 20261207).to_json(),
        grouped_component_bootstrap("WDR_CAND_OFF_vs_DD4_OFF", &sel_runs[1].doc_counts, &sel_runs[9].doc_counts, 2000, 20261207).to_json(),
        grouped_component_bootstrap("WDR_CAND_OFF_vs_AM3_D128", &sel_runs[4].doc_counts, &sel_runs[9].doc_counts, 2000, 20261207).to_json(),
        grouped_component_bootstrap("WDR_CAND_OFF_vs_WM01D_PARENT", &sel_runs[5].doc_counts, &sel_runs[9].doc_counts, 2000, 20261207).to_json(),
        grouped_component_bootstrap("WDR_CAND_CAU_vs_FROZEN", &sel_runs[0].doc_counts, &sel_runs[10].doc_counts, 2000, 20261207).to_json(),
        grouped_component_bootstrap("WDR_CAND_CAU_vs_DD4_CAU", &sel_runs[2].doc_counts, &sel_runs[10].doc_counts, 2000, 20261207).to_json(),
        grouped_component_bootstrap("WDR_CAND_CAU_vs_WM01D_PARENT_CAU", &sel_runs[6].doc_counts, &sel_runs[10].doc_counts, 2000, 20261207).to_json(),
    ];

    let sum_stratum = |docs: &[DocTransitionCounts], stratum: &str, nm: &str| {
        let sub: Vec<_> = docs.iter().filter(|d| d.source_stratum == stratum).cloned().collect();
        aggregate_counts(nm, &sub).to_json()
    };
    let sel_strata = Json::obj()
        .put("dd4_redocred", sum_stratum(&sel_runs[1].doc_counts, "ReDocRED", "SEL_DD4_ReDocRED"))
        .put("dd4_craft", sum_stratum(&sel_runs[1].doc_counts, "CRAFT", "SEL_DD4_CRAFT"))
        .put("wdr_cand_off_redocred", sum_stratum(&sel_runs[9].doc_counts, "ReDocRED", "SEL_WDR_OFF_ReDocRED"))
        .put("wdr_cand_off_craft", sum_stratum(&sel_runs[9].doc_counts, "CRAFT", "SEL_WDR_OFF_CRAFT"))
        .put("wdr_cand_cau_redocred", sum_stratum(&sel_runs[10].doc_counts, "ReDocRED", "SEL_WDR_CAU_ReDocRED"))
        .put("wdr_cand_cau_craft", sum_stratum(&sel_runs[10].doc_counts, "CRAFT", "SEL_WDR_CAU_CRAFT"));

    let sel_jsons: Vec<Json> = sel_runs.iter().map(|r| r.to_json()).collect();
    let reg_jsons: Vec<Json> = reg_runs.iter().map(|r| r.to_json()).collect();
    write_text(
        "receipts/COMPLETE-OCCURRENCE-TRANSITION-LEDGER.json",
        &Json::obj()
            .put("exposure_classification_da_select", "EXPOSED_DEVELOPMENTAL_SELECT")
            .put("exposure_classification_da_reg", "BASE_EXPOSED_DIAGNOSTIC")
            .put("generation_file_sha256", actual_sha.as_str())
            .put("da_select_160", Json::Arr(sel_jsons.clone()))
            .put("da_reg_326_diagnostic", Json::Arr(reg_jsons.clone()))
            .put("da_select_strata", sel_strata.clone())
            .put("grouped_bootstrap_b2000", Json::Arr(boots.clone()))
            .pretty(),
    )?;

    let mut d7_md = String::new();
    d7_md.push_str("# Stage R4 · Single-Pass Frozen Developmental Evaluation (`DA-SELECT 160`)\n\n");
    d7_md.push_str(&format!("- **Frozen Generation:** `{}` (`sha256={}`)\n", gen_path.display(), actual_sha));
    d7_md.push_str("| Arm | Exact F1% | Joint F1% | `r/l/a/f` | Net TP | `D_ev` | `D_uniq` | `U_event` `(lam=2)` | `CRAFT +JFP` | Postings | `STOP_CERT` |\n|---|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|\n");
    for r in &sel_runs {
        let m = &r.metrics;
        d7_md.push_str(&format!("| `{}` | {:.3} | {:.3} | `{}/{}/{}/{}` | {:+} | {} | {} | {:+} | {} | {} | {} |\n",
            m.label, m.exact_f1_1 * 100.0, m.joint_f1_1 * 100.0,
            m.joint_r, m.joint_l, m.joint_a, m.joint_f,
            m.net_tp, m.damage_d, m.damage_d_unique, r.u_event(),
            m.craft_added_joint_fp, r.postings, r.cert_stops));
    }
    d7_md.push_str("\n## `B = 2,000` Grouped Component Bootstrap (`DA-SELECT 160`)\n\n```json\n");
    d7_md.push_str(&Json::Arr(boots).pretty());
    d7_md.push_str("\n```\n\n## `DA-REG (326)` Base-Exposed Diagnostic Summary\n\n");
    d7_md.push_str("| Arm | Joint F1% | `r/l/a/f` | `D_ev` | `U_event` | Postings |\n|---|---:|---|---:|---:|---:|\n");
    for r in &reg_runs {
        let m = &r.metrics;
        d7_md.push_str(&format!("| `{}` | {:.3} | `{}/{}/{}/{}` | {} | {:+} | {} |\n",
            m.label, m.joint_f1_1 * 100.0, m.joint_r, m.joint_l, m.joint_a, m.joint_f, m.damage_d, r.u_event(), r.postings));
    }
    write_text("reports/FROZEN-DEVELOPMENTAL-EVALUATION.md", &d7_md)?;

    println!("[R4-SELECT] DD4={:.3}% (U={:+}, post={}) | WM01D_PARENT={:.3}% (U={:+}, post={}) | WDR_CAND_OFF={:.3}% (U={:+}, post={}, CRAFT_FP={}) | WDR_CAND_CAU={:.3}% (U={:+}, post={})",
        sel_runs[1].metrics.joint_f1_1 * 100.0, sel_runs[1].u_event(), sel_runs[1].postings,
        sel_runs[5].metrics.joint_f1_1 * 100.0, sel_runs[5].u_event(), sel_runs[5].postings,
        sel_runs[9].metrics.joint_f1_1 * 100.0, sel_runs[9].u_event(), sel_runs[9].postings, sel_runs[9].metrics.craft_added_joint_fp,
        sel_runs[10].metrics.joint_f1_1 * 100.0, sel_runs[10].u_event(), sel_runs[10].postings);

    // ========================================================================
    // STAGE R4.2: Single-Pass 4-World RI01..RI15 Corruption Frontier on DA-SELECT
    // ========================================================================
    let cal_auth = cand_gen.cfg.to_authority_config(ExecutionMode::OfflineSymmetric);
    let ei0_cfg = AuthorityConfig::default_for(AuthorityArm::Ei0Unconstrained, ExecutionMode::OfflineSymmetric);
    let ri_sel_ei0 = evaluate_ri_corruption_suite(
        &sel, &parent_gen, &rt.cap, ei0_cfg, None, &CorruptionScenario::ALL, &[0.0, 0.25, 0.35], 20261207,
    );
    let ri_sel_ei5 = evaluate_ri_corruption_suite(
        &sel, &parent_gen, &rt.cap, cal_auth, None, &CorruptionScenario::ALL, &[0.0, 0.25, 0.35], 20261207,
    );
    let summarize_sel_ri = |rows: &[discovery_virus_wm_01d_r::wm01dr_r2_integrity::WorldEvalSummary]| {
        let w1: Vec<_> = rows.iter().filter(|r| r.rate > 0.0 && matches!(r.world_mode, discovery_virus_wm_01d_r::wm01dr_r2_integrity::WorldMode::W1CleanTargetCorruptWitness)).collect();
        let w2: Vec<_> = rows.iter().filter(|r| r.rate > 0.0 && matches!(r.world_mode, discovery_virus_wm_01d_r::wm01dr_r2_integrity::WorldMode::W2CorruptTargetCleanWitness)).collect();
        let w1_mean_e = w1.iter().map(|r| r.e_prop_d_event as f64).sum::<f64>() / w1.len().max(1) as f64;
        let w1_max_e = w1.iter().map(|r| r.e_prop_d_event).max().unwrap_or(0);
        let w2_rec = w2.iter().map(|r| r.recovery_pp_in_w2).sum::<f64>() / w2.len().max(1) as f64;
        (w1_mean_e, w1_max_e, w2_rec)
    };
    let (e0_m, e0_mx, e0_w2) = summarize_sel_ri(&ri_sel_ei0);
    let (e5_m, e5_mx, e5_w2) = summarize_sel_ri(&ri_sel_ei5);
    let _ = RI_DEFAULT_RATES;
    let mut front_md = String::new();
    front_md.push_str("# Stage R4 · Clean Competence & 4-World Corruption Frontier (`DA-SELECT 160`)\n\n");
    front_md.push_str(&format!("- **`EI0_UNCONSTRAINED` (`0%/25%/35%`):** `W1 Mean E_prop = {:+.2}`, `W1 Max E_prop = {:+}`, `W2 Mean Recovery = {:+.3} pp`\n", e0_m, e0_mx, e0_w2));
    front_md.push_str(&format!("- **`EI5_FULL_AUTHORITY` (`0%/25%/35%`):** `W1 Mean E_prop = {:+.2}`, `W1 Max E_prop = {:+}`, `W2 Mean Recovery = {:+.3} pp`\n\n", e5_m, e5_mx, e5_w2));
    front_md.push_str("| Scenario | Rate | `EI0` `E_prop` | `EI5` `E_prop` | `EI0` `W2 Rec pp` | `EI5` `W2 Rec pp` | `EI5` Auth Stops |\n|---|---:|---:|---:|---:|---:|---:|\n");
    for (r0, r5) in ri_sel_ei0.iter().zip(ri_sel_ei5.iter()) {
        if r0.rate <= 0.0 { continue; }
        let sc = r0.scenario.map_or("CLEAN", |s| s.code());
        front_md.push_str(&format!("| `{sc}` | {:.0}% | {:+} | {:+} | {:+.3} | {:+.3} | {} |\n",
            r0.rate * 100.0, r0.e_prop_d_event, r5.e_prop_d_event, r0.recovery_pp_in_w2, r5.recovery_pp_in_w2, r5.authority_stops));
    }
    write_text("reports/CLEAN-COMPETENCE-AND-CORRUPTION-FRONTIER.md", &front_md)?;

    // ========================================================================
    // STAGE R4.3: SOLO Full-Path Physical Benchmark (`28` Workloads x `3 x (5 + 30)`)
    // ========================================================================
    let t_bench = Instant::now();
    let specs = build_all_28_workloads(Path::new(r"C:\code land\clean-rust\docs\shortrun.md"))?;
    let manifest_rows: Vec<Json> = specs
        .iter()
        .enumerate()
        .map(|(i, s)| {
            Json::obj()
                .put("idx", (i + 1) as u64)
                .put("workload", s.name.as_str())
                .put("category", s.category)
                .put("bytes", s.text.len() as u64)
                .put("text_sha256", s.text_sha256.as_str())
        })
        .collect();
    write_text(
        "manifests/BENCHMARK-WORKLOAD-MANIFEST.json",
        &Json::obj()
            .put("total_workloads", specs.len() as u64)
            .put("inherited_wm01c_count", 24u64)
            .put("phase_d_dr_added_count", 4u64)
            .put("protocol", "SOLO single-threaded 3 rounds x (5 warmup + 30 timed)")
            .put("workloads", Json::Arr(manifest_rows))
            .pretty(),
    )?;

    let mut eng = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let mut fe = ExactFrontendWorkspace::new();
    let mut ctx_scratch = DocContextScratch::default();
    let mut k_scratch = KernelScratch::default();
    let mut arena = DemandScratchArena::new();
    let mut r1_ledger = NativeArenaLedger::new();
    let mut wdr_ledger = Wm01drNativeLedger::default();
    let cfg_dd4 = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric);
    let cfg_dd3 = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let cfg_nr4 = NativeConfig::for_arm(NativeArm::Nr4PortWm01dFrozen, ExecutionMode::OfflineSymmetric);
    let cfg_d8_copy = ClosedLoopConfig {
        use_l1_rel: false,
        use_l2_compat: false,
        use_l3_recruit: true,
        l4_mode: L4Mode::ScalarGateInt1,
        exec_mode: ExecutionMode::OfflineSymmetric,
    };

    // Warmup once on W1 before measurements
    {
        let w1 = &specs[1];
        let ws = extract_borrowed_from_engine(
            &w1.name, &w1.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
            &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena,
        ).unwrap();
        let _ = execute_wm01dr_native_prepared(
            &ws, None, &rt.cap, &cand_gen, ExecutionMode::OfflineSymmetric, false, false, &mut arena, &mut wdr_ledger,
        );
        arena.reset();
        wdr_ledger.reset();
    }

    let mut cpu_samples = Vec::new();
    let mut bench_rows = Vec::new();
    let mut arm_totals_ms: BTreeMap<&'static str, f64> = BTreeMap::new();
    let mut total_allocs: BTreeMap<&'static str, u64> = BTreeMap::new();

    for spec in &specs {
        let mut s_rve3 = Vec::with_capacity(90);
        let mut s_dd4 = Vec::with_capacity(90);
        let mut s_dd3 = Vec::with_capacity(90);
        let mut s_am3 = Vec::with_capacity(90);
        let mut s_d8copy = Vec::with_capacity(90);
        let mut s_nr4 = Vec::with_capacity(90);
        let mut s_wdr_off = Vec::with_capacity(90);
        let mut s_wdr_cau = Vec::with_capacity(90);
        let mut chk_sum = 0u64;

        for _round in 0..3usize {
            cpu_samples.push(sample_cpu_busy_pct_window(60));
            for rep in 0..35usize {
                let measured = rep >= 5;
                // 1. RV_E3
                let t0 = Instant::now();
                let e3_out = eng.execute_operational(&spec.text, &rt.sys, &rt.cap, true, 10_000.0);
                chk_sum = chk_sum.wrapping_add(e3_out.n_candidates as u64);
                let dt = t0.elapsed().as_nanos() as u64;
                if measured { s_rve3.push(dt); }

                // 2. DD4_OFF
                let t0 = Instant::now();
                let mut l4 = AttentionExpenditureLedger::default();
                let ws4 = extract_borrowed_from_engine(
                    &spec.name, &spec.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
                    &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena,
                ).unwrap();
                let _ = execute_demand_prepared(&ws4, &rt.cap, true, &cfg_dd4, RawSpanCountsSource::None, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut l4);
                chk_sum = chk_sum.wrapping_add(arena.decisions.len() as u64);
                arena.reset();
                let dt = t0.elapsed().as_nanos() as u64;
                if measured { s_dd4.push(dt); }

                // 3. DD3_CAP3
                let t0 = Instant::now();
                let mut l3 = AttentionExpenditureLedger::default();
                let ws3 = extract_borrowed_from_engine(
                    &spec.name, &spec.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
                    &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena,
                ).unwrap();
                let _ = execute_demand_prepared(&ws3, &rt.cap, true, &cfg_dd3, RawSpanCountsSource::None, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut l3);
                arena.reset();
                let dt = t0.elapsed().as_nanos() as u64;
                if measured { s_dd3.push(dt); }

                // 4. AM3_D128
                let t0 = Instant::now();
                let doc_am = build_fast_operational_doc(&spec.name, &spec.text, &rt.sys, &rt.cap, &rt.tables_e3, &mut fe, &mut ctx_scratch, &mut k_scratch);
                let mut acfg = AssociativeConfig::new(128, 4);
                acfg.zero_norm_policy = ZeroNormPolicy::SkipNoOp;
                let mut assoc = AssociativeRegister::new(acfg).unwrap();
                for c in &doc_am.candidates {
                    if c.admitted_post_bc1 {
                        if let RecognitionDisposition::EntityTyped(cls) = c.frozen_disposition {
                            if cls.index() < 4 {
                                let k = project_fast_assoc_key(&doc_am, c, 128);
                                let mut v = [-0.25f64; 4]; v[cls.index()] = 0.75;
                                let _ = assoc.write_am3(&k, &v, Am3WriteGate { beta_t: 1.0, confidence: 0.8, reliability: 0.8 });
                            }
                        }
                    }
                }
                for c in &doc_am.candidates {
                    if c.admitted_post_bc1 && c.best_type_prob < 0.68 {
                        let k = project_fast_assoc_key(&doc_am, c, 128);
                        let _ = assoc.read_normalized(&k);
                    }
                }
                let dt = t0.elapsed().as_nanos() as u64;
                if measured { s_am3.push(dt); }

                // 5. Phase D Copied-Doc Reference (`WM01D_D8_COPY`)
                let t0 = Instant::now();
                let doc_d8 = build_fast_operational_doc(&spec.name, &spec.text, &rt.sys, &rt.cap, &rt.tables_e3, &mut fe, &mut ctx_scratch, &mut k_scratch);
                let (d_d8, _, _, _) = evaluate_doc_closed_loop(&doc_d8, &parent_gen, &rt.cap, cfg_d8_copy, false, None);
                chk_sum = chk_sum.wrapping_add(d_d8.len() as u64);
                let dt = t0.elapsed().as_nanos() as u64;
                if measured { s_d8copy.push(dt); }

                // 6. NR4_ZERO_COPY_PORT
                let t0 = Instant::now();
                r1_ledger.reset();
                let ws_r1 = extract_borrowed_from_engine(
                    &spec.name, &spec.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
                    &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena,
                ).unwrap();
                let _ = execute_native_arena_prepared(&ws_r1, &rt.cap, &parent_gen, cfg_nr4, &mut arena, &mut r1_ledger);
                arena.reset();
                let dt = t0.elapsed().as_nanos() as u64;
                if measured { s_nr4.push(dt); }

                // 7. WDR_CAND_NATIVE_OFF
                let t0 = Instant::now();
                wdr_ledger.reset();
                let ws_w0 = extract_borrowed_from_engine(
                    &spec.name, &spec.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
                    &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena,
                ).unwrap();
                let _ = execute_wm01dr_native_prepared(&ws_w0, None, &rt.cap, &cand_gen, ExecutionMode::OfflineSymmetric, false, false, &mut arena, &mut wdr_ledger);
                chk_sum = chk_sum.wrapping_add(arena.decisions.len() as u64);
                arena.reset();
                let dt = t0.elapsed().as_nanos() as u64;
                if measured { s_wdr_off.push(dt); }

                // 8. WDR_CAND_NATIVE_CAU
                let t0 = Instant::now();
                wdr_ledger.reset();
                let ws_wc = extract_borrowed_from_engine(
                    &spec.name, &spec.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
                    &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena,
                ).unwrap();
                let _ = execute_wm01dr_native_prepared(&ws_wc, None, &rt.cap, &cand_gen, ExecutionMode::CausalPrefixOnly, false, false, &mut arena, &mut wdr_ledger);
                arena.reset();
                let dt = t0.elapsed().as_nanos() as u64;
                if measured { s_wdr_cau.push(dt); }
            }
        }

        // Single-shot alloc audit on workload
        let (_, a_rve3, b_rve3, _) = measure_alloc(|| eng.execute_operational(&spec.text, &rt.sys, &rt.cap, true, 10_000.0));
        let (_, a_dd4, b_dd4, _) = measure_alloc(|| {
            let mut l = AttentionExpenditureLedger::default();
            let ws = extract_borrowed_from_engine(&spec.name, &spec.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true, &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena).unwrap();
            let _ = execute_demand_prepared(&ws, &rt.cap, true, &cfg_dd4, RawSpanCountsSource::None, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut l);
            arena.reset();
        });
        let (_, a_d8c, b_d8c, _) = measure_alloc(|| {
            let d = build_fast_operational_doc(&spec.name, &spec.text, &rt.sys, &rt.cap, &rt.tables_e3, &mut fe, &mut ctx_scratch, &mut k_scratch);
            evaluate_doc_closed_loop(&d, &parent_gen, &rt.cap, cfg_d8_copy, false, None)
        });
        let (_, a_nr4, b_nr4, _) = measure_alloc(|| {
            r1_ledger.reset();
            let ws = extract_borrowed_from_engine(&spec.name, &spec.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true, &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena).unwrap();
            let _ = execute_native_arena_prepared(&ws, &rt.cap, &parent_gen, cfg_nr4, &mut arena, &mut r1_ledger);
            arena.reset();
        });
        let (_, a_wdr, b_wdr, _) = measure_alloc(|| {
            wdr_ledger.reset();
            let ws = extract_borrowed_from_engine(&spec.name, &spec.text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true, &mut fe, &mut ctx_scratch, &mut k_scratch, &mut arena).unwrap();
            let _ = execute_wm01dr_native_prepared(&ws, None, &rt.cap, &cand_gen, ExecutionMode::OfflineSymmetric, false, false, &mut arena, &mut wdr_ledger);
            arena.reset();
        });

        *total_allocs.entry("RV_E3").or_default() += a_rve3;
        *total_allocs.entry("DD4_OFF").or_default() += a_dd4;
        *total_allocs.entry("WM01D_D8_COPY").or_default() += a_d8c;
        *total_allocs.entry("NR4_ZERO_COPY").or_default() += a_nr4;
        *total_allocs.entry("WDR_CAND_OFF").or_default() += a_wdr;

        let j_rve3 = summarize_ns(&s_rve3);
        let j_dd4 = summarize_ns(&s_dd4);
        let j_dd3 = summarize_ns(&s_dd3);
        let j_am3 = summarize_ns(&s_am3);
        let j_d8c = summarize_ns(&s_d8copy);
        let j_nr4 = summarize_ns(&s_nr4);
        let j_wdro = summarize_ns(&s_wdr_off);
        let j_wdrc = summarize_ns(&s_wdr_cau);

        for (nm, jv) in [
            ("RV_E3", &j_rve3), ("DD4_OFF", &j_dd4), ("DD3_CAP3", &j_dd3), ("AM3_D128", &j_am3),
            ("WM01D_D8_COPY", &j_d8c), ("NR4_ZERO_COPY", &j_nr4), ("WDR_CAND_OFF", &j_wdro), ("WDR_CAND_CAU", &j_wdrc),
        ] {
            *arm_totals_ms.entry(nm).or_default() += jv.get("mean_ms").and_then(|v| v.as_f64()).unwrap_or(0.0);
        }

        bench_rows.push(
            Json::obj()
                .put("workload", spec.name.as_str())
                .put("category", spec.category)
                .put("bytes", spec.text.len() as u64)
                .put("text_sha256", spec.text_sha256.as_str())
                .put("checksum", chk_sum)
                .put("RV_E3", j_rve3)
                .put("DD4_OFF", j_dd4)
                .put("DD3_CAP3", j_dd3)
                .put("AM3_D128", j_am3)
                .put("WM01D_D8_COPY", j_d8c)
                .put("NR4_ZERO_COPY", j_nr4)
                .put("WDR_CAND_OFF", j_wdro)
                .put("WDR_CAND_CAU", j_wdrc)
                .put("allocs", Json::obj()
                    .put("RV_E3_calls", a_rve3).put("RV_E3_bytes", b_rve3)
                    .put("DD4_OFF_calls", a_dd4).put("DD4_OFF_bytes", b_dd4)
                    .put("WM01D_D8_COPY_calls", a_d8c).put("WM01D_D8_COPY_bytes", b_d8c)
                    .put("NR4_ZERO_COPY_calls", a_nr4).put("NR4_ZERO_COPY_bytes", b_nr4)
                    .put("WDR_CAND_OFF_calls", a_wdr).put("WDR_CAND_OFF_bytes", b_wdr)),
        );
    }

    cpu_samples.sort_by(|a, b| a.total_cmp(b));
    let med_cpu = cpu_samples[cpu_samples.len() / 2];
    let isolation_status = if med_cpu <= 15.0 { "CLEAN_ISOLATED" } else { "PROVISIONAL_PARTIAL_ISOLATION" };
    let peak_ws_mb = current_peak_ws_bytes() as f64 / (1024.0 * 1024.0);

    let bench_dir = Path::new(DV_WM01DR_BANK_ROOT).join("benchmarks");
    fs::create_dir_all(&bench_dir).map_err(|e| format!("mkdir bench: {e}"))?;
    let raw_bench_path = bench_dir.join("R4-PHYSICAL-FRONTIER-RAW.json");
    let sum_means = Json::obj()
        .put("RV_E3", arm_totals_ms["RV_E3"])
        .put("DD4_OFF", arm_totals_ms["DD4_OFF"])
        .put("DD3_CAP3", arm_totals_ms["DD3_CAP3"])
        .put("AM3_D128", arm_totals_ms["AM3_D128"])
        .put("WM01D_D8_COPY", arm_totals_ms["WM01D_D8_COPY"])
        .put("NR4_ZERO_COPY", arm_totals_ms["NR4_ZERO_COPY"])
        .put("WDR_CAND_OFF", arm_totals_ms["WDR_CAND_OFF"])
        .put("WDR_CAND_CAU", arm_totals_ms["WDR_CAND_CAU"]);
    let raw_bench_json = Json::obj()
        .put("host_isolation_status", isolation_status)
        .put("median_host_cpu_busy_pct", med_cpu)
        .put("peak_working_set_mib", peak_ws_mb)
        .put("bench_wall_seconds", t_bench.elapsed().as_secs_f64())
        .put("workloads_count", bench_rows.len() as u64)
        .put("sum_mean_ms_28_workloads", sum_means.clone())
        .put("total_alloc_calls_28_workloads", Json::obj()
            .put("RV_E3", total_allocs["RV_E3"])
            .put("DD4_OFF", total_allocs["DD4_OFF"])
            .put("WM01D_D8_COPY", total_allocs["WM01D_D8_COPY"])
            .put("NR4_ZERO_COPY", total_allocs["NR4_ZERO_COPY"])
            .put("WDR_CAND_OFF", total_allocs["WDR_CAND_OFF"]))
        .put("rows", Json::Arr(bench_rows.clone()))
        .pretty();
    fs::write(&raw_bench_path, &raw_bench_json).map_err(|e| format!("write raw bench: {e}"))?;

    write_text(
        "receipts/COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json",
        &Json::obj()
            .put("host_isolation_status", isolation_status)
            .put("median_host_cpu_busy_pct", med_cpu)
            .put("peak_working_set_mib", peak_ws_mb)
            .put("sum_mean_ms_28_workloads", sum_means.clone())
            .put("total_alloc_calls_28_workloads", Json::obj()
                .put("RV_E3", total_allocs["RV_E3"])
                .put("DD4_OFF", total_allocs["DD4_OFF"])
                .put("WM01D_D8_COPY", total_allocs["WM01D_D8_COPY"])
                .put("NR4_ZERO_COPY", total_allocs["NR4_ZERO_COPY"])
                .put("WDR_CAND_OFF", total_allocs["WDR_CAND_OFF"]))
            .put("raw_bulk_path", raw_bench_path.to_string_lossy().as_ref())
            .pretty(),
    )?;
    write_text(
        "receipts/BENCHMARK-RAW-OBSERVATIONS.json",
        &Json::obj()
            .put("host_isolation_status", isolation_status)
            .put("median_host_cpu_busy_pct", med_cpu)
            .put("cpu_samples_count", cpu_samples.len() as u64)
            .put("raw_bulk_path", raw_bench_path.to_string_lossy().as_ref())
            .put("raw_bulk_sha256", sha256::digest_hex(raw_bench_json.as_bytes()))
            .pretty(),
    )?;

    let mut fmd = String::new();
    fmd.push_str("# Stage R4 · Full-Path Learned Execution Frontier (`28` Workloads x `3 x (5 + 30)` SOLO)\n\n");
    fmd.push_str(&format!("- **Host Isolation:** `{isolation_status}` (`median_host_cpu_pct = {med_cpu:.2}%`, `peak_ws = {peak_ws_mb:.2} MiB`)\n"));
    fmd.push_str(&format!("- **28-Workload Sum of Mean Latency (ms):** `RV_E3={:.2}` | `DD4={:.2}` | `DD3={:.2}` | `AM3={:.2}` | `WM01D_D8_COPY={:.2}` | `NR4_ZERO_COPY={:.2}` | `WDR_CAND_OFF={:.2}` | `WDR_CAND_CAU={:.2}`\n",
        arm_totals_ms["RV_E3"], arm_totals_ms["DD4_OFF"], arm_totals_ms["DD3_CAP3"], arm_totals_ms["AM3_D128"],
        arm_totals_ms["WM01D_D8_COPY"], arm_totals_ms["NR4_ZERO_COPY"], arm_totals_ms["WDR_CAND_OFF"], arm_totals_ms["WDR_CAND_CAU"]));
    fmd.push_str(&format!("- **28-Workload Heap Alloc Calls (`CountingAllocator`):** `RV_E3={}` | `DD4={}` | `WM01D_D8_COPY={}` | `NR4={}` | `WDR_CAND_OFF={}`\n\n",
        total_allocs["RV_E3"], total_allocs["DD4_OFF"], total_allocs["WM01D_D8_COPY"], total_allocs["NR4_ZERO_COPY"], total_allocs["WDR_CAND_OFF"]));
    fmd.push_str("| Workload | Bytes | `RV_E3` ms | `DD4` ms | `WM01D_D8_COPY` ms | `NR4_ARENA` ms | `WDR_CAND_OFF` ms | `WDR_CAND_CAU` ms |\n|---|---:|---:|---:|---:|---:|---:|---:|\n");
    for r in &bench_rows {
        let nm = r.get("workload").and_then(|v| v.as_str()).unwrap_or("");
        let nb = r.get("bytes").and_then(|v| v.as_u64()).unwrap_or(0);
        let g = |k: &str| r.get(k).and_then(|x| x.get("mean_ms")).and_then(|v| v.as_f64()).unwrap_or(0.0);
        fmd.push_str(&format!("| `{nm}` | {nb} | {:.3} | {:.3} | {:.3} | {:.3} | {:.3} | {:.3} |\n",
            g("RV_E3"), g("DD4_OFF"), g("WM01D_D8_COPY"), g("NR4_ZERO_COPY"), g("WDR_CAND_OFF"), g("WDR_CAND_CAU")));
    }
    write_text("reports/FULL-PATH-LEARNED-EXECUTION-FRONTIER.md", &fmd)?;

    // Active vs Retained Parameter Ledger
    write_text(
        "receipts/ACTIVE-AND-RETAINED-PARAMETER-LEDGER.json",
        &Json::obj()
            .put("generation_file", gen_path.to_string_lossy().as_ref())
            .put("generation_file_sha256", actual_sha.as_str())
            .put("serialized_bytes_total", gen_bytes.len() as u64)
            .put("active_runtime_weights_bytes", cand_gen.active_weights_bytes() as u64)
            .put("diagnostic_non_active_weights_bytes", cand_gen.diagnostic_weights_bytes() as u64)
            .put("wm01d_parent_bytes", fs::metadata(&parent_path).map(|m| m.len()).unwrap_or(0))
            .put("active_surfaces", Json::Arr(vec![
                Json::Str("conseq_a3_dd4 (40x6 + Platt)".into()),
                Json::Str("conseq_a6_scout (40x6 + Platt)".into()),
                Json::Str("direct_l3 (40+1)".into()),
                Json::Str("gate_e_scalar (20+1)".into()),
                Json::Str("authority_ei5 + cert_stop_scalars".into()),
            ]))
            .put("retired_diagnostic_only", Json::Arr(vec![
                Json::Str("l1_reliability (rel_e, rel_t, rel_u)".into()),
                Json::Str("l2_compatibility (compat_pair, compat_null)".into()),
                Json::Str("l4_additive_class_heads + interp_dz_adm + UV^T".into()),
            ]))
            .pretty(),
    )?;

    println!("[R4] Complete in {:.2}s!", t_start.elapsed().as_secs_f64());
    Ok(())
}
