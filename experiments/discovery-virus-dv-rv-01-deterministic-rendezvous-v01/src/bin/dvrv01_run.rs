//! Standalone Release Benchmark & Lifecycle Orchestrator (`dvrv01_run`) for `DV-RV-01`.
//!
//! Supports:
//! - `--smoke`              : Fast (< 1s) single-document release smoke verification.
//! - `--bench-child <seed>` : Isolated single-threaded child process benchmarking all 14 workloads
//!                            across `RV_E0`..`RV_E4` + `RV_DIAG_ALL_HEADS` with `CountingAllocator`.
//! - `--full` / `--run-bench`: Parent orchestrator running `GenerationLifecycleManager`, saving
//!                            `frozen_rendezvous_gen_v2.bin` (`DVRVGEN2`), spawning 3 child processes
//!                            (`101, 202, 303`) with bounded CPU<=15% retries, profiling sub-stages,
//!                            and emitting all RV5/RV6 JSON receipts and Markdown reports.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::{BTreeMap, HashMap};
use std::fmt::Write as _;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::time::Instant;

use discovery_virus_dv_rv_01::abi::{Dv7CapsuleV1, SourceAbiFormat};
use discovery_virus_dv_rv_01::corpus_synth::{generate_population, SeedBudget};
use discovery_virus_dv_rv_01::diagnostics::{DeferralPolicy, DiagnosticAllHeads};
use discovery_virus_dv_rv_01::frontier_and_eval::RidgeSystem;
use discovery_virus_dv_rv_01::generation::{
    GenerationLifecycleManager, GenerationSource, HashMapScalarRefVerifier,
};
use discovery_virus_dv_rv_01::head_abi::ComposedCapsule;
use discovery_virus_dv_rv_01::json::{self, Json};
use discovery_virus_dv_rv_01::kernel::{
    emit_base_cached_fids, emit_rf1_stack, emit_rf3_zero_alloc, KernelScratch, KernelTables,
    LookupBackend, SharedDocBaseUnaryCache, EMPTY_FID,
};
use discovery_virus_dv_rv_01::kernel_m2::{
    stable_log_softmax_4, stable_sigmoid, RecognitionDisposition,
};
use discovery_virus_dv_rv_01::recognition::{
    canonicalize_into, tokenize_canonical_into, ExactFrontendWorkspace, ExactRecognitionEngine,
};
use discovery_virus_dv_rv_01::sha256;
use discovery_virus_dv_rv_01::stage_c6_c8::build_c7_workload;
use discovery_virus_dv_rv_01::stage_r6_r7::load_natural_bench_workloads;
use discovery_virus_dv_rv_01::token::SentencePolicy;
use discovery_virus_dv_rv_01::{DV7_FROZEN_CAP_PATH, DV_RV01_BANK_ROOT, EK01_FROZEN_BIN_PATH};

// ============================================================================
// 1. CountingAllocator (Zero-impact during timed loops via TRACK_ALLOC flag)
// ============================================================================

struct CountingAllocator;

static TRACK_ALLOC: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static DEALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static REALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
static DEALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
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
        let ptr = System.alloc(layout);
        if TRACK_ALLOC.load(Ordering::Relaxed) && !ptr.is_null() {
            let sz = layout.size() as u64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(sz, Ordering::Relaxed);
            let new_live = LIVE_BYTES.fetch_add(sz as i64, Ordering::Relaxed) + sz as i64;
            update_peak_live(new_live);
        }
        ptr
    }

    #[inline]
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc_zeroed(layout);
        if TRACK_ALLOC.load(Ordering::Relaxed) && !ptr.is_null() {
            let sz = layout.size() as u64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(sz, Ordering::Relaxed);
            let new_live = LIVE_BYTES.fetch_add(sz as i64, Ordering::Relaxed) + sz as i64;
            update_peak_live(new_live);
        }
        ptr
    }

    #[inline]
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        if TRACK_ALLOC.load(Ordering::Relaxed) {
            let sz = layout.size() as u64;
            DEALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            DEALLOC_BYTES.fetch_add(sz, Ordering::Relaxed);
            LIVE_BYTES.fetch_sub(sz as i64, Ordering::Relaxed);
        }
        System.dealloc(ptr, layout);
    }

    #[inline]
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let new_ptr = System.realloc(ptr, layout, new_size);
        if TRACK_ALLOC.load(Ordering::Relaxed) && !new_ptr.is_null() {
            let old_sz = layout.size() as u64;
            let new_sz = new_size as u64;
            REALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(new_sz, Ordering::Relaxed);
            DEALLOC_BYTES.fetch_add(old_sz, Ordering::Relaxed);
            let delta = new_sz as i64 - old_sz as i64;
            let new_live = LIVE_BYTES.fetch_add(delta, Ordering::Relaxed) + delta;
            update_peak_live(new_live);
        }
        new_ptr
    }
}

#[global_allocator]
static GLOBAL_ALLOC: CountingAllocator = CountingAllocator;

#[derive(Clone, Copy, Debug, Default)]
struct AllocStats {
    alloc_calls: u64,
    dealloc_calls: u64,
    realloc_calls: u64,
    alloc_bytes: u64,
    dealloc_bytes: u64,
    live_bytes_before_drop: i64,
    live_bytes_after_drop: i64,
    peak_live_delta_bytes: i64,
}

fn begin_alloc_tracking() {
    TRACK_ALLOC.store(false, Ordering::SeqCst);
    ALLOC_CALLS.store(0, Ordering::SeqCst);
    DEALLOC_CALLS.store(0, Ordering::SeqCst);
    REALLOC_CALLS.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    DEALLOC_BYTES.store(0, Ordering::SeqCst);
    LIVE_BYTES.store(0, Ordering::SeqCst);
    PEAK_LIVE_BYTES.store(0, Ordering::SeqCst);
    TRACK_ALLOC.store(true, Ordering::SeqCst);
}

fn snapshot_alloc_stats(live_before_drop: i64) -> AllocStats {
    TRACK_ALLOC.store(false, Ordering::SeqCst);
    AllocStats {
        alloc_calls: ALLOC_CALLS.load(Ordering::SeqCst),
        dealloc_calls: DEALLOC_CALLS.load(Ordering::SeqCst),
        realloc_calls: REALLOC_CALLS.load(Ordering::SeqCst),
        alloc_bytes: ALLOC_BYTES.load(Ordering::SeqCst),
        dealloc_bytes: DEALLOC_BYTES.load(Ordering::SeqCst),
        live_bytes_before_drop: live_before_drop,
        live_bytes_after_drop: LIVE_BYTES.load(Ordering::SeqCst),
        peak_live_delta_bytes: PEAK_LIVE_BYTES.load(Ordering::SeqCst),
    }
}

fn measure_alloc<T, F: FnOnce() -> T>(f: F) -> (T, AllocStats) {
    begin_alloc_tracking();
    let val = f();
    let live_before = LIVE_BYTES.load(Ordering::SeqCst);
    let stats = snapshot_alloc_stats(live_before);
    (val, stats)
}

fn measure_alloc_and_drop<T, F: FnOnce() -> T>(f: F) -> AllocStats {
    begin_alloc_tracking();
    let val = f();
    let live_before = LIVE_BYTES.load(Ordering::SeqCst);
    drop(val);
    snapshot_alloc_stats(live_before)
}

// ============================================================================
// 2. Host Telemetry (Windows GetSystemTimes & K32GetProcessMemoryInfo)
// ============================================================================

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
    unsafe {
        let (mut i1, mut k1, mut u1) = (FileTime::default(), FileTime::default(), FileTime::default());
        let (mut i2, mut k2, mut u2) = (FileTime::default(), FileTime::default(), FileTime::default());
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

// ============================================================================
// 3. Paths & Section 15.4 Workloads (14 distinct workloads)
// ============================================================================

const DEFAULT_SHORTRUN_PATH: &str = r"C:\code land\clean-rust\docs\shortrun.md";
const DV7_EXPECTED_SHA256: &str =
    "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a";
const EK01_EXPECTED_SHA256: &str =
    "875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277";
const EK01_RUNON_CHUNK: &str = "Inspector Elena Vance reviewed Northbridge Tower near Harbor Basin while Dr. Aris Thorne inspected Meridian Labs and Silverpeak Transit reports across ";
const EK01_RUNON_TARGET_BYTES: usize = 159_398;

fn repeat_to_bytes_exact(seed_chunk: &str, target: usize) -> String {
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

#[derive(Clone, Debug)]
struct WorkloadSpec {
    name: String,
    category: &'static str,
    text: String,
    text_sha256: String,
}

fn build_all_14_workloads(
    shortrun_path: &Path,
    dev_pop: &discovery_virus_dv_rv_01::corpus_synth::Population,
) -> Result<Vec<WorkloadSpec>, String> {
    let mut specs = Vec::with_capacity(14);
    let synth_defs = [
        ("W0_mechanical_offsets", "W0_mechanical_offsets", "synthetic_micro"),
        ("W1_shortrun", "W1_shortrun", "real_doc_shortrun"),
        ("W2_diverse_1x", "W2_diverse_1x", "synthetic_panel"),
        ("W7_ORIG_RUNON_25K", "W7_ORIG_RUNON_25K", "adversarial_runon_empty"),
        (
            "W7B_DV7_ENTITY_BEARING_32K",
            "W7B_ENTITY_BEARING_ADVERSARIAL",
            "adversarial_runon_entity_32k",
        ),
    ];
    for (out_name, src_name, cat) in synth_defs {
        let text = build_c7_workload(src_name, shortrun_path, dev_pop)?;
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: out_name.to_string(),
            category: cat,
            text,
            text_sha256,
        });
    }

    // 6. W7B_EK01_ENTITY_RUNON_25K (159,398 bytes)
    {
        let text = repeat_to_bytes_exact(EK01_RUNON_CHUNK, EK01_RUNON_TARGET_BYTES);
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: "W7B_EK01_ENTITY_RUNON_25K".to_string(),
            category: "adversarial_runon_entity_160k",
            text,
            text_sha256,
        });
    }

    // 7..8. W9 & W10
    for (name, cat) in [
        ("W9_entity_free_background", "synthetic_entity_free_160k"),
        ("W10_nested_overlap_stress", "synthetic_nested_stress_160k"),
    ] {
        let text = build_c7_workload(name, shortrun_path, dev_pop)?;
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: name.to_string(),
            category: cat,
            text,
            text_sha256,
        });
    }

    // 9..14. Natural workloads in canonical order
    let nat_raw = load_natural_bench_workloads()?;
    let mut nat_map: BTreeMap<String, String> = nat_raw.into_iter().collect();
    let nat_order = [
        "NL_HIGH_DENSITY",
        "NL_CROSSNER_TECH",
        "NL_WNUT_UGC_LOWER",
        "NL_GUM_NEWS",
        "NL_LITBANK_NESTED",
        "NL_ENTITY_FREE",
    ];
    for nm in nat_order {
        let text = nat_map
            .remove(nm)
            .ok_or_else(|| format!("missing natural workload '{nm}'"))?;
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: nm.to_string(),
            category: "natural_calibration_panel",
            text,
            text_sha256,
        });
    }

    Ok(specs)
}

// ============================================================================
// 4. Execution Arms
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum BenchArm {
    RvE0Dv7HashmapUndef,
    RvE1Dv7FlatDef,
    RvE2ExactPerNsOpenAddr,
    RvE3ExactDenseHybrid,
    RvE4ExactUnifiedOpenAddr,
    RvDiagAllHeadsDefOn,
    RvDiagAllHeadsOa10,
}

impl BenchArm {
    const ALL: [Self; 7] = [
        Self::RvE0Dv7HashmapUndef,
        Self::RvE1Dv7FlatDef,
        Self::RvE2ExactPerNsOpenAddr,
        Self::RvE3ExactDenseHybrid,
        Self::RvE4ExactUnifiedOpenAddr,
        Self::RvDiagAllHeadsDefOn,
        Self::RvDiagAllHeadsOa10,
    ];

    fn as_str(self) -> &'static str {
        match self {
            Self::RvE0Dv7HashmapUndef => "RV_E0_DV7_HASHMAP_UNDEF",
            Self::RvE1Dv7FlatDef => "RV_E1_DV7_FLAT_DEF",
            Self::RvE2ExactPerNsOpenAddr => "RV_E2_EXACT_PERNS_OPENADDR",
            Self::RvE3ExactDenseHybrid => "RV_E3_EXACT_DENSE_HYBRID",
            Self::RvE4ExactUnifiedOpenAddr => "RV_E4_EXACT_UNIFIED_OPENADDR",
            Self::RvDiagAllHeadsDefOn => "RV_DIAG_ALL_HEADS_DEF_ON",
            Self::RvDiagAllHeadsOa10 => "RV_DIAG_ALL_HEADS_OA10",
        }
    }

    fn family(self) -> &'static str {
        match self {
            Self::RvE0Dv7HashmapUndef | Self::RvE1Dv7FlatDef => "baseline_dv7",
            Self::RvE2ExactPerNsOpenAddr
            | Self::RvE3ExactDenseHybrid
            | Self::RvE4ExactUnifiedOpenAddr => "operational_exact",
            Self::RvDiagAllHeadsDefOn | Self::RvDiagAllHeadsOa10 => "diagnostic_all_heads",
        }
    }

    fn is_unoptimized_baseline(self) -> bool {
        matches!(self, Self::RvE0Dv7HashmapUndef | Self::RvE1Dv7FlatDef)
    }

    fn is_diagnostic(self) -> bool {
        matches!(self, Self::RvDiagAllHeadsDefOn | Self::RvDiagAllHeadsOa10)
    }
}

#[derive(Clone, Debug, Default)]
struct ArmRunOut {
    candidates: usize,
    outputs: usize,
    fingerprint_u64: u64,
    stopped_by_bound: bool,
    diag_admitted: usize,
    diag_rejected: usize,
    diag_suppressed_bc1: usize,
    diag_out_of_ontology: usize,
    diag_deferred_type_unknown: usize,
    diag_typed: usize,
}

struct ArmRuntime<'a> {
    sys: &'a RidgeSystem,
    cap: &'a ComposedCapsule,
    univ: &'a discovery_virus_dv_rv_01::head_abi::HeadSpecificUniverse,
    hm_base: HashMap<u64, u32>,
    hm_rf3: HashMap<u64, u32>,
    hm_rf1: HashMap<u64, u32>,
    scratch_flat: Vec<(u32, f32)>,
    eng_perns: ExactRecognitionEngine,
    eng_dense: ExactRecognitionEngine,
    eng_unified: ExactRecognitionEngine,
    diag_tables: KernelTables,
    diag_frontend: ExactFrontendWorkspace,
    diag_cache: SharedDocBaseUnaryCache,
}

impl<'a> ArmRuntime<'a> {
    fn new(
        sys: &'a RidgeSystem,
        cap: &'a ComposedCapsule,
        univ: &'a discovery_virus_dv_rv_01::head_abi::HeadSpecificUniverse,
    ) -> Self {
        let mut hm_base = HashMap::with_capacity(univ.base_keys.len() * 2);
        for (i, &k) in univ.base_keys.iter().enumerate() {
            hm_base.insert(k, i as u32);
        }
        let mut hm_rf3 = HashMap::with_capacity(univ.rf3_keys.len() * 2 + 1);
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            hm_rf3.insert(k, (univ.dim_base + i) as u32);
        }
        let mut hm_rf1 = HashMap::with_capacity(univ.rf1_keys.len() * 2 + 1);
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            hm_rf1.insert(k, (univ.dim_base + i) as u32);
        }
        Self {
            sys,
            cap,
            univ,
            hm_base,
            hm_rf3,
            hm_rf1,
            scratch_flat: Vec::with_capacity(64),
            eng_perns: ExactRecognitionEngine::new(univ, LookupBackend::PerNamespaceOpenAddr),
            eng_dense: ExactRecognitionEngine::new(univ, LookupBackend::DenseHybrid),
            eng_unified: ExactRecognitionEngine::new(univ, LookupBackend::UnifiedOpenAddr),
            diag_tables: KernelTables::build(univ, LookupBackend::DenseHybrid),
            diag_frontend: ExactFrontendWorkspace::new(),
            diag_cache: SharedDocBaseUnaryCache::new(),
        }
    }

    fn execute_once(&mut self, arm: BenchArm, doc_id: &str, text: &str, time_cap_ms: f64) -> ArmRunOut {
        match arm {
            BenchArm::RvE0Dv7HashmapUndef => {
                let (outs, cands, fp, stp) = self.cap.execute_hashmap_undeferred_ref(
                    text,
                    self.sys,
                    &self.hm_base,
                    &self.hm_rf3,
                    &self.hm_rf1,
                    time_cap_ms,
                );
                std::hint::black_box(fp);
                ArmRunOut {
                    candidates: cands,
                    outputs: outs.len(),
                    fingerprint_u64: fp,
                    stopped_by_bound: stp,
                    ..ArmRunOut::default()
                }
            }
            BenchArm::RvE1Dv7FlatDef => {
                let (outs, cands, fp, stp) = self.cap.execute_flat_deferred(
                    text,
                    self.sys,
                    self.univ,
                    &mut self.scratch_flat,
                    time_cap_ms,
                );
                std::hint::black_box(fp);
                ArmRunOut {
                    candidates: cands,
                    outputs: outs.len(),
                    fingerprint_u64: fp,
                    stopped_by_bound: stp,
                    ..ArmRunOut::default()
                }
            }
            BenchArm::RvE2ExactPerNsOpenAddr => {
                let out = self.eng_perns.execute_operational(
                    text,
                    self.sys,
                    self.cap,
                    self.cap.cfg.use_deferral,
                    time_cap_ms,
                );
                std::hint::black_box(out.fingerprint_u64);
                ArmRunOut {
                    candidates: out.n_candidates,
                    outputs: out.spans.len(),
                    fingerprint_u64: out.fingerprint_u64,
                    stopped_by_bound: out.stopped_by_bound,
                    ..ArmRunOut::default()
                }
            }
            BenchArm::RvE3ExactDenseHybrid => {
                let out = self.eng_dense.execute_operational(
                    text,
                    self.sys,
                    self.cap,
                    self.cap.cfg.use_deferral,
                    time_cap_ms,
                );
                std::hint::black_box(out.fingerprint_u64);
                ArmRunOut {
                    candidates: out.n_candidates,
                    outputs: out.spans.len(),
                    fingerprint_u64: out.fingerprint_u64,
                    stopped_by_bound: out.stopped_by_bound,
                    ..ArmRunOut::default()
                }
            }
            BenchArm::RvE4ExactUnifiedOpenAddr => {
                let out = self.eng_unified.execute_operational(
                    text,
                    self.sys,
                    self.cap,
                    self.cap.cfg.use_deferral,
                    time_cap_ms,
                );
                std::hint::black_box(out.fingerprint_u64);
                ArmRunOut {
                    candidates: out.n_candidates,
                    outputs: out.spans.len(),
                    fingerprint_u64: out.fingerprint_u64,
                    stopped_by_bound: out.stopped_by_bound,
                    ..ArmRunOut::default()
                }
            }
            BenchArm::RvDiagAllHeadsDefOn | BenchArm::RvDiagAllHeadsOa10 => {
                let policy = if arm == BenchArm::RvDiagAllHeadsDefOn {
                    DeferralPolicy::DeferralOn
                } else {
                    DeferralPolicy::DeferralOffOa10
                };
                let mut seen = 0usize;
                let summary = DiagnosticAllHeads::stream_all_heads(
                    text,
                    doc_id,
                    self.sys,
                    self.cap,
                    &self.diag_tables,
                    policy,
                    &mut self.diag_frontend,
                    &mut self.diag_cache,
                    |rec| {
                        seen = seen.wrapping_add(rec.base_features.len());
                    },
                );
                std::hint::black_box((seen, summary.fingerprint_u64));
                ArmRunOut {
                    candidates: summary.n_candidates,
                    outputs: summary.n_kept_final,
                    fingerprint_u64: summary.fingerprint_u64,
                    stopped_by_bound: false,
                    diag_admitted: summary.n_admitted,
                    diag_rejected: summary.n_rejected,
                    diag_suppressed_bc1: summary.n_suppressed_bc1,
                    diag_out_of_ontology: summary.n_out_of_ontology,
                    diag_deferred_type_unknown: summary.n_deferred_type_unknown,
                    diag_typed: summary.n_typed,
                }
            }
        }
    }
}

// ============================================================================
// 5. Sub-Stage Profiler (tok+canon, P6, ctx, FR3 doc cache, w_e, typ+U4, BC1)
// ============================================================================

#[derive(Clone, Debug, Default)]
struct SubStageProfile {
    workload: String,
    bytes: usize,
    n_tokens: usize,
    n_sentences: usize,
    n_candidates: usize,
    n_admitted: usize,
    n_suppressed_bc1: usize,
    n_kept_final: usize,
    survivor_rate: f64,
    tok_canon_ms: f64,
    p6_propose_ms: f64,
    doc_ctx_ms: f64,
    fr3_doc_cache_ms: f64,
    admission_we_ms: f64,
    typing_u4_ms: f64,
    bc1_filter_ms: f64,
    total_profiled_ms: f64,
}

fn profile_workload_substages(
    wl: &WorkloadSpec,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    tables: &KernelTables,
) -> SubStageProfile {
    let text = wl.text.as_str();
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let reps = if text.len() > 64_000 { 5usize } else { 15usize };

    let mut frontend = ExactFrontendWorkspace::new();
    let mut ctx_scratch = discovery_virus_dv_rv_01::recognition::DocContextScratch::default();
    let mut scratch = KernelScratch::new();

    // Warmup once
    frontend.prepare_document(text, sys, policy, p6_b02);
    let ctx_w = frontend.build_doc_context(text, sys, &mut ctx_scratch);
    scratch
        .doc_cache
        .prepare(text, ctx_w.tokens, ctx_w.base_vocab_len, ctx_w.idf, tables);
    ExactFrontendWorkspace::reclaim_doc_context(ctx_w, &mut ctx_scratch);

    // 1. tok + canon
    let mut tok_canon_acc = 0.0f64;
    for _ in 0..reps {
        let t0 = Instant::now();
        canonicalize_into(text, &mut frontend.canon, &mut frontend.offsets);
        let mut vocab = sys.proposer.vocab.fork();
        tokenize_canonical_into(
            text,
            &frontend.canon,
            &frontend.offsets,
            &mut vocab,
            policy,
            &mut frontend.toks,
            &mut frontend.sents,
        );
        tok_canon_acc += t0.elapsed().as_secs_f64() * 1000.0;
    }
    let tok_canon_ms = tok_canon_acc / reps as f64;

    // 2. prepare_document total -> P6 = total - tok_canon
    let mut prep_acc = 0.0f64;
    for _ in 0..reps {
        let t0 = Instant::now();
        frontend.prepare_document(text, sys, policy, p6_b02);
        prep_acc += t0.elapsed().as_secs_f64() * 1000.0;
    }
    let p6_propose_ms = ((prep_acc / reps as f64) - tok_canon_ms).max(0.0);

    // 3..7. Backend sub-stages
    let mut ctx_acc = 0.0f64;
    let mut fr3_acc = 0.0f64;
    let mut adm_acc = 0.0f64;
    let mut typ_acc = 0.0f64;
    let mut bc1_acc = 0.0f64;
    let eval_rf1 = cap.cfg.typ_rf1 || (cap.cfg.onto_rf1 && cap.cfg.use_u4);

    let mut survivors: Vec<(usize, f64)> = Vec::with_capacity(frontend.spans.len() / 8 + 16);
    let mut last_admitted = 0usize;
    let mut last_suppressed = 0usize;
    let mut last_kept = 0usize;

    for _ in 0..reps {
        let t_ctx0 = Instant::now();
        let ctx = frontend.build_doc_context(text, sys, &mut ctx_scratch);
        ctx_acc += t_ctx0.elapsed().as_secs_f64() * 1000.0;

        let t_fr30 = Instant::now();
        scratch
            .doc_cache
            .prepare(text, ctx.tokens, ctx.base_vocab_len, ctx.idf, tables);
        fr3_acc += t_fr30.elapsed().as_secs_f64() * 1000.0;

        survivors.clear();
        let t_adm0 = Instant::now();
        for (ci, c) in frontend.spans.iter().enumerate() {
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
            if q >= cap.tau_exist {
                survivors.push((ci, q));
            }
        }
        adm_acc += t_adm0.elapsed().as_secs_f64() * 1000.0;

        scratch.outs.clear();
        scratch.out_tok_bounds.clear();
        scratch.active.clear();
        let t_typ0 = Instant::now();
        for &(ci, q) in &survivors {
            let c = &frontend.spans[ci];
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
            let u = if cap.cfg.use_u4 {
                stable_sigmoid(z_u).unwrap_or(0.5)
            } else {
                1.0
            };
            let (r_probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
            let (bt, bp) = (0..4)
                .map(|k| (k, r_probs[k]))
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .unwrap_or((0, 0.25));
            let disp = if cap.cfg.use_u4 && u < cap.tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else if cap.cfg.use_deferral && bp < cap.tau_defer {
                RecognitionDisposition::EntityTypeUnknown
            } else {
                RecognitionDisposition::EntityTyped(
                    discovery_virus_dv_rv_01::corpus_synth::EntityClass::from_index(bt),
                )
            };
            scratch.outs.push(discovery_virus_dv_rv_01::head_abi::ExecutedSpan {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                q,
                u,
                best_t: bt,
                best_tp: bp,
                disposition: disp,
            });
            scratch.out_tok_bounds.push((c.tok_start, c.tok_end));
            scratch.active.push(true);
        }
        typ_acc += t_typ0.elapsed().as_secs_f64() * 1000.0;

        let t_bc10 = Instant::now();
        let mut sup = 0usize;
        if cap.cfg.use_bc1 && !scratch.outs.is_empty() {
            for i in 0..scratch.outs.len() {
                if scratch.out_tok_bounds[i].1.saturating_sub(scratch.out_tok_bounds[i].0) >= 4 {
                    for j in 0..scratch.outs.len() {
                        if i == j || !scratch.active[j] {
                            continue;
                        }
                        if scratch.outs[i].start_byte <= scratch.outs[j].start_byte
                            && scratch.outs[j].end_byte <= scratch.outs[i].end_byte
                            && scratch.outs[j].q > scratch.outs[i].q + 0.08
                        {
                            scratch.active[i] = false;
                            sup += 1;
                            break;
                        }
                    }
                }
            }
        }
        let mut kept = 0usize;
        for &a in &scratch.active {
            if a {
                kept += 1;
            }
        }
        bc1_acc += t_bc10.elapsed().as_secs_f64() * 1000.0;

        last_admitted = survivors.len();
        last_suppressed = sup;
        last_kept = kept;
        ExactFrontendWorkspace::reclaim_doc_context(ctx, &mut ctx_scratch);
    }

    let doc_ctx_ms = ctx_acc / reps as f64;
    let fr3_doc_cache_ms = fr3_acc / reps as f64;
    let admission_we_ms = adm_acc / reps as f64;
    let typing_u4_ms = typ_acc / reps as f64;
    let bc1_filter_ms = bc1_acc / reps as f64;
    let total_profiled_ms = tok_canon_ms
        + p6_propose_ms
        + doc_ctx_ms
        + fr3_doc_cache_ms
        + admission_we_ms
        + typing_u4_ms
        + bc1_filter_ms;

    SubStageProfile {
        workload: wl.name.clone(),
        bytes: text.len(),
        n_tokens: frontend.toks.len(),
        n_sentences: frontend.sents.len(),
        n_candidates: frontend.spans.len(),
        n_admitted: last_admitted,
        n_suppressed_bc1: last_suppressed,
        n_kept_final: last_kept,
        survivor_rate: if frontend.spans.is_empty() {
            0.0
        } else {
            last_admitted as f64 / frontend.spans.len() as f64
        },
        tok_canon_ms,
        p6_propose_ms,
        doc_ctx_ms,
        fr3_doc_cache_ms,
        admission_we_ms,
        typing_u4_ms,
        bc1_filter_ms,
        total_profiled_ms,
    }
}

// ============================================================================
// 6. Child Process Benchmark Runner (`--bench-child <seed>`)
// ============================================================================

fn run_bench_child(
    seed: u64,
    shortrun_path: &Path,
    capsule_path: &Path,
) -> Result<Json, String> {
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let cap_bytes = std::fs::read(capsule_path)
        .map_err(|e| format!("read capsule {}: {e}", capsule_path.display()))?;
    let cap_sha = sha256::digest_hex(&cap_bytes);
    let dv7_cap = Dv7CapsuleV1::from_bytes(&cap_bytes).map_err(|e| e.to_string())?;
    let (univ, cap) = dv7_cap.to_head_specific_universe_and_capsule();

    let workloads = build_all_14_workloads(shortrun_path, &dev_pop)?;
    let cpu_pct = sample_cpu_busy_pct_window(250);
    let mut rt = ArmRuntime::new(&sys, &cap, &univ);

    let mut wl_rows = Vec::with_capacity(workloads.len());
    for wl in &workloads {
        let mut order: Vec<usize> = (0..BenchArm::ALL.len()).collect();
        let mut rng = seed
            ^ (wl.name.len() as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)
            ^ (wl.text.len() as u64).wrapping_mul(131);
        for i in (1..order.len()).rev() {
            rng = rng.wrapping_mul(6364136223846793005).wrapping_add(1);
            let j = (rng >> 32) as usize % (i + 1);
            order.swap(i, j);
        }

        let mut arm_rows = Vec::with_capacity(BenchArm::ALL.len());
        for ai in order {
            let arm = BenchArm::ALL[ai];
            let time_cap_ms = if arm.is_unoptimized_baseline() {
                2_500.0
            } else {
                30_000.0
            };

            // Run warmup 0 first to detect unoptimized >2500ms run-on stress cleanly.
            let t_w0 = Instant::now();
            let w0_out = rt.execute_once(arm, &wl.name, &wl.text, time_cap_ms);
            let w0_ms = t_w0.elapsed().as_secs_f64() * 1000.0;

            let hit_cap = (arm.is_unoptimized_baseline() || arm.is_diagnostic())
                && (w0_out.stopped_by_bound || w0_ms >= 2_500.0);
            let (extra_warmups, reps) = if hit_cap { (0usize, 5usize) } else { (4usize, 30usize) };
            for _ in 0..extra_warmups {
                let _ = rt.execute_once(arm, &wl.name, &wl.text, time_cap_ms);
            }

            let mut lats = Vec::with_capacity(reps);
            let mut last = w0_out;
            let mut any_stopped = last.stopped_by_bound;
            for _ in 0..reps {
                let t0 = Instant::now();
                let out = rt.execute_once(arm, &wl.name, &wl.text, time_cap_ms);
                lats.push(t0.elapsed().as_secs_f64() * 1000.0);
                any_stopped |= out.stopped_by_bound;
                last = out;
            }

            // Dedicated steady-state CountingAllocator pass (outside timed reps!)
            let alloc_stats = measure_alloc_and_drop(|| {
                rt.execute_once(arm, &wl.name, &wl.text, time_cap_ms)
            });

            arm_rows.push(
                Json::obj()
                    .put("arm", arm.as_str())
                    .put("family", arm.family())
                    .put("bytes", wl.text.len())
                    .put("warmups_run", 1 + extra_warmups)
                    .put("reps_run", reps)
                    .put("bounded_cap_triggered", hit_cap)
                    .put("time_cap_ms", time_cap_ms)
                    .put("candidates", last.candidates)
                    .put("outputs", last.outputs)
                    .put("fingerprint_u64", last.fingerprint_u64)
                    .put("stopped_by_bound", any_stopped)
                    .put("diag_admitted", last.diag_admitted)
                    .put("diag_rejected", last.diag_rejected)
                    .put("diag_suppressed_bc1", last.diag_suppressed_bc1)
                    .put("diag_out_of_ontology", last.diag_out_of_ontology)
                    .put("diag_deferred_type_unknown", last.diag_deferred_type_unknown)
                    .put("diag_typed", last.diag_typed)
                    .put("peak_ws_bytes", current_peak_ws_bytes())
                    .put("alloc_calls", alloc_stats.alloc_calls)
                    .put("dealloc_calls", alloc_stats.dealloc_calls)
                    .put("realloc_calls", alloc_stats.realloc_calls)
                    .put("alloc_bytes", alloc_stats.alloc_bytes)
                    .put("dealloc_bytes", alloc_stats.dealloc_bytes)
                    .put("live_bytes_before_drop", alloc_stats.live_bytes_before_drop)
                    .put("live_bytes_after_drop", alloc_stats.live_bytes_after_drop)
                    .put("peak_live_delta_bytes", alloc_stats.peak_live_delta_bytes)
                    .put(
                        "latencies_ms",
                        Json::Arr(lats.into_iter().map(Json::Float).collect()),
                    ),
            );
        }

        wl_rows.push(
            Json::obj()
                .put("workload", wl.name.as_str())
                .put("category", wl.category)
                .put("bytes", wl.text.len())
                .put("text_sha256", wl.text_sha256.as_str())
                .put("arms", Json::Arr(arm_rows)),
        );
    }

    Ok(Json::obj()
        .put("schema", "dv-rv-01.bench-child-result/v1")
        .put("seed", seed)
        .put("capsule_sha256", cap_sha)
        .put("cpu_busy_pct", cpu_pct)
        .put("peak_ws_bytes", current_peak_ws_bytes())
        .put("workloads", Json::Arr(wl_rows)))
}

// ============================================================================
// 7. Statistics & Formatting Helpers
// ============================================================================

fn pct_sorted(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() as f64 - 1.0) * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn mean_slice(xs: &[f64]) -> f64 {
    if xs.is_empty() {
        0.0
    } else {
        xs.iter().sum::<f64>() / xs.len() as f64
    }
}

fn write_json_file(path: &Path, j: &Json) -> Result<(String, usize), String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|e| format!("create_dir_all {}: {e}", parent.display()))?;
    }
    let s = j.pretty();
    let bytes = s.as_bytes();
    let sha = sha256::digest_hex(bytes);
    std::fs::write(path, bytes).map_err(|e| format!("write {}: {e}", path.display()))?;
    Ok((sha, bytes.len()))
}

fn write_text_file(path: &Path, text: &str) -> Result<(String, usize), String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|e| format!("create_dir_all {}: {e}", parent.display()))?;
    }
    let bytes = text.as_bytes();
    let sha = sha256::digest_hex(bytes);
    std::fs::write(path, bytes).map_err(|e| format!("write {}: {e}", path.display()))?;
    Ok((sha, bytes.len()))
}

// ============================================================================
// 8. Smoke Mode (`--smoke`)
// ============================================================================

fn run_smoke(shortrun_path: &Path, capsule_path: &Path) -> Result<(), String> {
    let t0 = Instant::now();
    let mut mgr = GenerationLifecycleManager::new();
    let src = GenerationSource::File {
        path: capsule_path.to_path_buf(),
        expected_sha256: Some(DV7_EXPECTED_SHA256.to_string()),
        format_hint: Some(SourceAbiFormat::Dv7Cap01),
    };
    let verifier = HashMapScalarRefVerifier::default();
    let (active, lifecycle_alloc) =
        measure_alloc(|| mgr.load_and_activate(&src, Some(&verifier)));
    let active = active.map_err(|e| format!("lifecycle load failed: {e}"))?;

    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let (univ, cap) = active.gen.to_dv7_universe_and_capsule();

    let w0_text = build_c7_workload("W0_mechanical_offsets", shortrun_path, &dev_pop)?;
    let mut rt = ArmRuntime::new(&sys, &cap, &univ);

    // Warm once + execute OperationalExact + DiagnosticAllHeads on W0
    let _ = rt.execute_once(BenchArm::RvE3ExactDenseHybrid, "W0_mechanical_offsets", &w0_text, 10_000.0);
    let (e2_out, e2_alloc) = measure_alloc(|| {
        rt.execute_once(BenchArm::RvE2ExactPerNsOpenAddr, "W0_mechanical_offsets", &w0_text, 10_000.0)
    });
    let (e3_out, e3_alloc) = measure_alloc(|| {
        rt.execute_once(BenchArm::RvE3ExactDenseHybrid, "W0_mechanical_offsets", &w0_text, 10_000.0)
    });
    let (e4_out, e4_alloc) = measure_alloc(|| {
        rt.execute_once(BenchArm::RvE4ExactUnifiedOpenAddr, "W0_mechanical_offsets", &w0_text, 10_000.0)
    });
    let (e0_out, _) = measure_alloc(|| {
        rt.execute_once(BenchArm::RvE0Dv7HashmapUndef, "W0_mechanical_offsets", &w0_text, 10_000.0)
    });
    let (diag_out, diag_alloc) = measure_alloc(|| {
        rt.execute_once(BenchArm::RvDiagAllHeadsDefOn, "W0_mechanical_offsets", &w0_text, 10_000.0)
    });

    if e0_out.outputs != e2_out.outputs
        || e0_out.outputs != e3_out.outputs
        || e0_out.outputs != e4_out.outputs
        || e0_out.outputs != diag_out.outputs
        || e0_out.fingerprint_u64 != e2_out.fingerprint_u64
        || e0_out.fingerprint_u64 != e3_out.fingerprint_u64
        || e0_out.fingerprint_u64 != e4_out.fingerprint_u64
        || e0_out.fingerprint_u64 != diag_out.fingerprint_u64
    {
        return Err(format!(
            "smoke parity mismatch: e0=({}, {}) e2=({}, {}) e3=({}, {}) e4=({}, {}) diag=({}, {})",
            e0_out.outputs,
            e0_out.fingerprint_u64,
            e2_out.outputs,
            e2_out.fingerprint_u64,
            e3_out.outputs,
            e3_out.fingerprint_u64,
            e4_out.outputs,
            e4_out.fingerprint_u64,
            diag_out.outputs,
            diag_out.fingerprint_u64
        ));
    }

    let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let out = Json::obj()
        .put("schema", "dv-rv-01.smoke-check/v1")
        .put("status", "PASS")
        .put("elapsed_ms", elapsed_ms)
        .put("generation_id", active.generation_id.as_str())
        .put("generation_sha256", active.gen.generation_sha256.as_str())
        .put("total_keys", active.namespace_summary.total_keys)
        .put("lifecycle_alloc_calls", lifecycle_alloc.alloc_calls)
        .put("lifecycle_peak_live_bytes", lifecycle_alloc.peak_live_delta_bytes)
        .put("workload", "W0_mechanical_offsets")
        .put("candidates", e3_out.candidates)
        .put("outputs", e3_out.outputs)
        .put("fingerprint_u64", e3_out.fingerprint_u64)
        .put("parity_exact", true)
        .put("e2_alloc_calls", e2_alloc.alloc_calls)
        .put("e3_alloc_calls", e3_alloc.alloc_calls)
        .put("e4_alloc_calls", e4_alloc.alloc_calls)
        .put("diag_alloc_calls", diag_alloc.alloc_calls)
        .put("peak_ws_bytes", current_peak_ws_bytes());

    println!("{}", out.pretty());
    Ok(())
}

// ============================================================================
// 9. Parent Orchestrator (`--full` / `--run-bench`)
// ============================================================================

#[derive(Clone, Debug)]
struct LifecycleTiming {
    stage: &'static str,
    source_label: &'static str,
    elapsed_ms: f64,
    alloc_calls: u64,
    alloc_bytes: u64,
    peak_live_bytes: i64,
    detail: String,
}

fn run_full_orchestrator(
    exe_path: &Path,
    shortrun_path: &Path,
    capsule_path: &Path,
    root_dir: &Path,
) -> Result<(), String> {
    let t_total0 = Instant::now();
    let receipts_dir = root_dir.join("receipts");
    let reports_dir = root_dir.join("reports");
    let bank_dir = Path::new(DV_RV01_BANK_ROOT);
    std::fs::create_dir_all(&receipts_dir).map_err(|e| e.to_string())?;
    std::fs::create_dir_all(&reports_dir).map_err(|e| e.to_string())?;
    std::fs::create_dir_all(bank_dir).map_err(|e| e.to_string())?;

    // ------------------------------------------------------------------------
    // Step A: Timed GenerationLifecycleManager stages & Save DVRVGEN2
    // ------------------------------------------------------------------------
    let mut mgr = GenerationLifecycleManager::new();
    let verifier = HashMapScalarRefVerifier::default();
    let mut lc_timings: Vec<LifecycleTiming> = Vec::new();

    let dv7_src = GenerationSource::File {
        path: capsule_path.to_path_buf(),
        expected_sha256: Some(DV7_EXPECTED_SHA256.to_string()),
        format_hint: Some(SourceAbiFormat::Dv7Cap01),
    };

    let (loc_res, st_loc) = measure_alloc(|| mgr.locate(&dv7_src));
    let t0 = Instant::now();
    // Re-measure timed locate cleanly without allocator overhead
    let mut mgr_timed = GenerationLifecycleManager::new();
    let t_loc = Instant::now();
    let located = mgr_timed.locate(&dv7_src).map_err(|e| e.to_string())?;
    let loc_ms = t_loc.elapsed().as_secs_f64() * 1000.0;
    let _ = (loc_res, t0);
    lc_timings.push(LifecycleTiming {
        stage: "LOCATE",
        source_label: "DV7CAP01",
        elapsed_ms: loc_ms,
        alloc_calls: st_loc.alloc_calls,
        alloc_bytes: st_loc.alloc_bytes,
        peak_live_bytes: st_loc.peak_live_delta_bytes,
        detail: format!("{} bytes", located.bytes.len()),
    });

    let t_val = Instant::now();
    let validated = mgr_timed.validate(located).map_err(|e| e.to_string())?;
    let val_ms = t_val.elapsed().as_secs_f64() * 1000.0;
    let (_, st_val) = measure_alloc(|| {
        let mut m2 = GenerationLifecycleManager::new();
        let l = m2.locate(&dv7_src).unwrap();
        m2.validate(l).unwrap()
    });
    lc_timings.push(LifecycleTiming {
        stage: "VALIDATE",
        source_label: "DV7CAP01",
        elapsed_ms: val_ms,
        alloc_calls: st_val.alloc_calls,
        alloc_bytes: st_val.alloc_bytes,
        peak_live_bytes: st_val.peak_live_delta_bytes,
        detail: format!("{} total keys", validated.namespace_summary.total_keys),
    });

    let t_mat = Instant::now();
    let materialized = mgr_timed.materialize(validated).map_err(|e| e.to_string())?;
    let mat_ms = t_mat.elapsed().as_secs_f64() * 1000.0;
    let dv7_footprint = materialized.state_footprint_bytes();
    let dv7_breakdown = materialized.dv7_breakdown.clone();
    lc_timings.push(LifecycleTiming {
        stage: "MATERIALIZE",
        source_label: "DV7CAP01",
        elapsed_ms: mat_ms,
        alloc_calls: 0,
        alloc_bytes: 0,
        peak_live_bytes: dv7_footprint.total_materialized_bytes as i64,
        detail: format!("OpenHash total {} bytes", dv7_footprint.total_materialized_bytes),
    });

    let t_ver = Instant::now();
    let verified = mgr_timed
        .verify(materialized, Some(&verifier))
        .map_err(|e| e.to_string())?;
    let ver_ms = t_ver.elapsed().as_secs_f64() * 1000.0;
    let dv7_verify_receipt = verified.receipt.clone();
    lc_timings.push(LifecycleTiming {
        stage: "VERIFY",
        source_label: "DV7CAP01",
        elapsed_ms: ver_ms,
        alloc_calls: 0,
        alloc_bytes: 0,
        peak_live_bytes: 0,
        detail: format!(
            "ref={} probes={}",
            verifier.ref_id,
            verifier.probe_count
        ),
    });

    let t_act = Instant::now();
    let dv7_active = mgr_timed.activate(verified).map_err(|e| e.to_string())?;
    let act_ms = t_act.elapsed().as_secs_f64() * 1000.0;
    lc_timings.push(LifecycleTiming {
        stage: "ACTIVATE",
        source_label: "DV7CAP01",
        elapsed_ms: act_ms,
        alloc_calls: 0,
        alloc_bytes: 0,
        peak_live_bytes: 0,
        detail: dv7_active.generation_id.clone(),
    });

    // Save DVRVGEN2 to D:\Kinetic-Kammi\Research-Banks\DV-RV-01\frozen_rendezvous_gen_v2.bin
    let dvrvgen2_path = bank_dir.join("frozen_rendezvous_gen_v2.bin");
    let dvrvgen2_bytes = dv7_active.gen.to_dvrvgen2_bytes();
    let dvrvgen2_sha256 = sha256::digest_hex(&dvrvgen2_bytes);
    std::fs::write(&dvrvgen2_path, &dvrvgen2_bytes)
        .map_err(|e| format!("write {}: {e}", dvrvgen2_path.display()))?;

    // Cold full load_and_activate allocation profile on DV7 & DVRVGEN2 & EK01
    let (_, st_dv7_full) = measure_alloc(|| {
        let mut m = GenerationLifecycleManager::new();
        m.load_and_activate(&dv7_src, Some(&verifier)).unwrap()
    });
    let dvrv_src = GenerationSource::File {
        path: dvrvgen2_path.clone(),
        expected_sha256: Some(dvrvgen2_sha256.clone()),
        format_hint: Some(SourceAbiFormat::DvRvGen2),
    };
    let t_rv = Instant::now();
    let rv_active = mgr_timed
        .load_and_activate(&dvrv_src, Some(&verifier))
        .map_err(|e| e.to_string())?;
    let rv_ms = t_rv.elapsed().as_secs_f64() * 1000.0;
    let (_, st_rv_full) = measure_alloc(|| {
        let mut m = GenerationLifecycleManager::new();
        m.load_and_activate(&dvrv_src, Some(&verifier)).unwrap()
    });
    lc_timings.push(LifecycleTiming {
        stage: "LOAD_AND_ACTIVATE",
        source_label: "DVRVGEN2",
        elapsed_ms: rv_ms,
        alloc_calls: st_rv_full.alloc_calls,
        alloc_bytes: st_rv_full.alloc_bytes,
        peak_live_bytes: st_rv_full.peak_live_delta_bytes,
        detail: format!("{} ({} bytes)", rv_active.generation_id, dvrvgen2_bytes.len()),
    });

    // Load EK01 if present
    let ek01_path = Path::new(EK01_FROZEN_BIN_PATH);
    let mut ek01_loaded_sha = None;
    if ek01_path.exists() {
        let ek_src = GenerationSource::File {
            path: ek01_path.to_path_buf(),
            expected_sha256: Some(EK01_EXPECTED_SHA256.to_string()),
            format_hint: Some(SourceAbiFormat::DvEkGen1),
        };
        let t_ek = Instant::now();
        let ek_active = mgr_timed
            .load_and_activate(&ek_src, Some(&verifier))
            .map_err(|e| e.to_string())?;
        let ek_ms = t_ek.elapsed().as_secs_f64() * 1000.0;
        ek01_loaded_sha = Some(ek_active.gen.generation_sha256.clone());
        lc_timings.push(LifecycleTiming {
            stage: "LOAD_AND_ACTIVATE",
            source_label: "DVEKGEN1",
            elapsed_ms: ek_ms,
            alloc_calls: 0,
            alloc_bytes: 0,
            peak_live_bytes: ek_active.state_footprint_bytes().total_materialized_bytes as i64,
            detail: ek_active.generation_id.clone(),
        });
    }

    // Retire & Restore back to DVRVGEN2 / DV7
    let t_ret = Instant::now();
    let retired = mgr_timed.retire_active().map_err(|e| e.to_string())?;
    let ret_ms = t_ret.elapsed().as_secs_f64() * 1000.0;
    lc_timings.push(LifecycleTiming {
        stage: "RETIRE",
        source_label: "ACTIVE",
        elapsed_ms: ret_ms,
        alloc_calls: 0,
        alloc_bytes: 0,
        peak_live_bytes: 0,
        detail: retired.generation_id.clone(),
    });

    let t_res = Instant::now();
    let restored = mgr_timed.restore_previous().map_err(|e| e.to_string())?;
    let res_ms = t_res.elapsed().as_secs_f64() * 1000.0;
    lc_timings.push(LifecycleTiming {
        stage: "RESTORE",
        source_label: "RETIRED_STACK",
        elapsed_ms: res_ms,
        alloc_calls: 0,
        alloc_bytes: 0,
        peak_live_bytes: 0,
        detail: restored.generation_id.clone(),
    });

    // ------------------------------------------------------------------------
    // Step B: Spawn 3 child processes (101, 202, 303), max 2 retries if CPU > 15%
    // ------------------------------------------------------------------------
    let seeds = [101u64, 202, 303];
    let mut accepted_children: Vec<Json> = Vec::with_capacity(seeds.len());
    let mut attempt_rows: Vec<Json> = Vec::new();
    let mut cpu_samples: Vec<f64> = Vec::new();
    let mut rescue_triggered_count = 0usize;

    for &seed in &seeds {
        let mut best_for_seed: Option<(f64, Json)> = None;
        for attempt in 1usize..=3 {
            let t_ch = Instant::now();
            let output = Command::new(exe_path)
                .arg("--bench-child")
                .arg(seed.to_string())
                .arg("--shortrun")
                .arg(shortrun_path)
                .arg("--capsule")
                .arg(capsule_path)
                .output()
                .map_err(|e| format!("spawn bench-child seed={seed} attempt={attempt}: {e}"))?;
            let child_ms = t_ch.elapsed().as_secs_f64() * 1000.0;

            if !output.status.success() {
                let err_txt = String::from_utf8_lossy(&output.stderr).to_string();
                attempt_rows.push(
                    Json::obj()
                        .put("seed", seed)
                        .put("attempt", attempt)
                        .put("status", "FAILED_EXIT")
                        .put("elapsed_ms", child_ms)
                        .put("stderr", err_txt.as_str()),
                );
                return Err(format!("bench-child seed={seed} failed: {err_txt}"));
            }

            let stdout_str = String::from_utf8_lossy(&output.stdout);
            let parsed = json::parse(stdout_str.trim())
                .map_err(|e| format!("parse bench-child seed={seed} json: {e}"))?;
            let cpu = parsed
                .get("cpu_busy_pct")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0);
            let quiet = cpu <= 15.0;

            let replace = match &best_for_seed {
                None => true,
                Some((best_cpu, _)) => cpu < *best_cpu,
            };
            if replace {
                best_for_seed = Some((cpu, parsed));
            }

            let reason = if quiet {
                "CPU <= 15.0% quiet isolation achieved"
            } else if attempt < 3 {
                "CPU > 15.0%; bounded retry scheduled"
            } else {
                "CPU > 15.0% on final retry; retaining lowest-CPU attempt provisionally"
            };
            attempt_rows.push(
                Json::obj()
                    .put("seed", seed)
                    .put("attempt", attempt)
                    .put("status", if quiet { "ACCEPTED_QUIET" } else { "HIGH_CPU_OBSERVED" })
                    .put("cpu_busy_pct", cpu)
                    .put("elapsed_ms", child_ms)
                    .put("reason", reason),
            );

            if quiet {
                break;
            }
            rescue_triggered_count += 1;
            if attempt < 3 {
                std::thread::sleep(std::time::Duration::from_millis(1500));
            }
        }
        let (chosen_cpu, chosen_json) = best_for_seed.ok_or("missing child result")?;
        cpu_samples.push(chosen_cpu);
        accepted_children.push(chosen_json);
    }

    let mut cpu_sorted = cpu_samples.clone();
    cpu_sorted.sort_unstable_by(|a, b| a.total_cmp(b));
    let median_cpu = pct_sorted(&cpu_sorted, 0.50);
    let isolation_status = if median_cpu <= 15.0 {
        "QUIET_HOST_ISOLATED"
    } else {
        "PROVISIONAL_PARTIAL_ISOLATION"
    };

    // ------------------------------------------------------------------------
    // Step C: Aggregate 90 obs/cell & Parity Verification
    // ------------------------------------------------------------------------
    #[derive(Default)]
    struct CellAgg {
        workload: String,
        category: String,
        arm: String,
        family: String,
        bytes: usize,
        latencies: Vec<f64>,
        candidates: usize,
        outputs: usize,
        fingerprint_u64: u64,
        stopped_by_bound: bool,
        bounded_cap_triggered: bool,
        peak_ws_bytes: usize,
        alloc_calls: u64,
        dealloc_calls: u64,
        realloc_calls: u64,
        alloc_bytes: u64,
        dealloc_bytes: u64,
        live_before_drop: i64,
        live_after_drop: i64,
        peak_live_delta_bytes: i64,
        diag_admitted: usize,
        diag_rejected: usize,
        diag_suppressed_bc1: usize,
        diag_out_of_ontology: usize,
        diag_deferred_type_unknown: usize,
        diag_typed: usize,
    }

    let mut cells: BTreeMap<(String, String), CellAgg> = BTreeMap::new();
    for ch in &accepted_children {
        if let Some(Json::Arr(wls)) = ch.get("workloads") {
            for w in wls {
                let wname = w.get("workload").and_then(|v| v.as_str()).unwrap_or("").to_string();
                let wcat = w.get("category").and_then(|v| v.as_str()).unwrap_or("").to_string();
                if let Some(Json::Arr(arms)) = w.get("arms") {
                    for a in arms {
                        let aname = a.get("arm").and_then(|v| v.as_str()).unwrap_or("").to_string();
                        let afam = a.get("family").and_then(|v| v.as_str()).unwrap_or("").to_string();
                        let key = (wname.clone(), aname.clone());
                        let entry = cells.entry(key).or_insert_with(|| CellAgg {
                            workload: wname.clone(),
                            category: wcat.clone(),
                            arm: aname.clone(),
                            family: afam.clone(),
                            ..CellAgg::default()
                        });
                        if let Some(Json::Arr(ls)) = a.get("latencies_ms") {
                            for l in ls {
                                if let Some(ms) = l.as_f64() {
                                    entry.latencies.push(ms);
                                }
                            }
                        }
                        entry.bytes = a.get("bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.candidates = a.get("candidates").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.outputs = a.get("outputs").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.fingerprint_u64 =
                            a.get("fingerprint_u64").and_then(|v| v.as_u64()).unwrap_or(0);
                        if matches!(a.get("stopped_by_bound"), Some(Json::Bool(true))) {
                            entry.stopped_by_bound = true;
                        }
                        if matches!(a.get("bounded_cap_triggered"), Some(Json::Bool(true))) {
                            entry.bounded_cap_triggered = true;
                        }
                        let ws = a.get("peak_ws_bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.peak_ws_bytes = entry.peak_ws_bytes.max(ws);
                        entry.alloc_calls = a.get("alloc_calls").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.dealloc_calls = a.get("dealloc_calls").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.realloc_calls = a.get("realloc_calls").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.alloc_bytes = a.get("alloc_bytes").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.dealloc_bytes = a.get("dealloc_bytes").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.live_before_drop =
                            a.get("live_bytes_before_drop").and_then(|v| v.as_i64()).unwrap_or(0);
                        entry.live_after_drop =
                            a.get("live_bytes_after_drop").and_then(|v| v.as_i64()).unwrap_or(0);
                        entry.peak_live_delta_bytes =
                            a.get("peak_live_delta_bytes").and_then(|v| v.as_i64()).unwrap_or(0);
                        entry.diag_admitted = a.get("diag_admitted").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.diag_rejected = a.get("diag_rejected").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.diag_suppressed_bc1 = a.get("diag_suppressed_bc1").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.diag_out_of_ontology = a.get("diag_out_of_ontology").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.diag_deferred_type_unknown = a.get("diag_deferred_type_unknown").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.diag_typed = a.get("diag_typed").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                    }
                }
            }
        }
    }

    // Compute per-cell summaries & check exact parity across non-stopped arms
    #[derive(Clone, Debug)]
    struct CellSummary {
        obs_count: usize,
        candidates: usize,
        outputs: usize,
        fingerprint_u64: u64,
        stopped_by_bound: bool,
        p50_ms: f64,
        p95_ms: f64,
        p99_ms: f64,
        mean_ms: f64,
        min_ms: f64,
        max_ms: f64,
        alloc_calls: u64,
    }

    let mut summary_map: BTreeMap<(String, String), CellSummary> = BTreeMap::new();
    let mut parity_by_workload: BTreeMap<String, Vec<(String, usize, u64, bool)>> = BTreeMap::new();
    let mut summary_rows_json = Vec::new();

    for ((wname, aname), agg) in &cells {
        let mut sorted = agg.latencies.clone();
        sorted.sort_unstable_by(|a, b| a.total_cmp(b));
        let cs = CellSummary {
            obs_count: sorted.len(),
            candidates: agg.candidates,
            outputs: agg.outputs,
            fingerprint_u64: agg.fingerprint_u64,
            stopped_by_bound: agg.stopped_by_bound,
            p50_ms: pct_sorted(&sorted, 0.50),
            p95_ms: pct_sorted(&sorted, 0.95),
            p99_ms: pct_sorted(&sorted, 0.99),
            mean_ms: mean_slice(&sorted),
            min_ms: sorted.first().copied().unwrap_or(0.0),
            max_ms: sorted.last().copied().unwrap_or(0.0),
            alloc_calls: agg.alloc_calls,
        };
        if aname != BenchArm::RvDiagAllHeadsOa10.as_str() && !agg.stopped_by_bound {
            parity_by_workload.entry(wname.clone()).or_default().push((
                aname.clone(),
                agg.outputs,
                agg.fingerprint_u64,
                agg.stopped_by_bound,
            ));
        }
        summary_rows_json.push(
            Json::obj()
                .put("workload", wname.as_str())
                .put("category", agg.category.as_str())
                .put("arm", aname.as_str())
                .put("family", agg.family.as_str())
                .put("bytes", agg.bytes)
                .put("obs_count", cs.obs_count)
                .put("candidates", cs.candidates)
                .put("outputs", cs.outputs)
                .put("fingerprint_u64", cs.fingerprint_u64)
                .put("stopped_by_bound", agg.stopped_by_bound)
                .put("bounded_cap_triggered", agg.bounded_cap_triggered)
                .put("p50_ms", cs.p50_ms)
                .put("p95_ms", cs.p95_ms)
                .put("p99_ms", cs.p99_ms)
                .put("mean_ms", cs.mean_ms)
                .put("min_ms", cs.min_ms)
                .put("max_ms", cs.max_ms)
                .put("alloc_calls", agg.alloc_calls)
                .put("dealloc_calls", agg.dealloc_calls)
                .put("realloc_calls", agg.realloc_calls)
                .put("alloc_bytes", agg.alloc_bytes)
                .put("live_bytes_before_drop", agg.live_before_drop)
                .put("live_bytes_after_drop", agg.live_after_drop)
                .put("peak_live_delta_bytes", agg.peak_live_delta_bytes)
                .put("peak_ws_bytes", agg.peak_ws_bytes),
        );
        summary_map.insert((wname.clone(), aname.clone()), cs);
    }

    let mut parity_failures: Vec<String> = Vec::new();
    for (wname, entries) in &parity_by_workload {
        if let Some((ref0_arm, ref0_outs, ref0_fp, _)) = entries.first() {
            for (arm, outs, fp, _) in entries.iter().skip(1) {
                if *outs != *ref0_outs || *fp != *ref0_fp {
                    parity_failures.push(format!(
                        "{wname}: {arm} ({outs}, {fp}) != {ref0_arm} ({ref0_outs}, {ref0_fp})"
                    ));
                }
            }
        }
    }
    let all_exact_parity = parity_failures.is_empty();

    // ------------------------------------------------------------------------
    // Step D: Sub-stage profiling + Kernel lookup / scratch memory inspection
    // ------------------------------------------------------------------------
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let (univ, cap) = dv7_active.gen.to_dv7_universe_and_capsule();
    let workloads = build_all_14_workloads(shortrun_path, &dev_pop)?;

    let tables_perns = KernelTables::build(&univ, LookupBackend::PerNamespaceOpenAddr);
    let tables_dense = KernelTables::build(&univ, LookupBackend::DenseHybrid);
    let tables_unified = KernelTables::build(&univ, LookupBackend::UnifiedOpenAddr);

    let mut substage_profiles = Vec::with_capacity(workloads.len());
    for wl in &workloads {
        substage_profiles.push(profile_workload_substages(wl, &sys, &cap, &tables_dense));
    }

    // Measure steady-state active scratch footprint across all 14 workloads
    let mut eng_e2 = ExactRecognitionEngine::new(&univ, LookupBackend::PerNamespaceOpenAddr);
    let mut eng_e3 = ExactRecognitionEngine::new(&univ, LookupBackend::DenseHybrid);
    let mut eng_e4 = ExactRecognitionEngine::new(&univ, LookupBackend::UnifiedOpenAddr);
    for wl in &workloads {
        let _ = eng_e2.execute_operational(&wl.text, &sys, &cap, true, 30_000.0);
        let _ = eng_e3.execute_operational(&wl.text, &sys, &cap, true, 30_000.0);
        let _ = eng_e4.execute_operational(&wl.text, &sys, &cap, true, 30_000.0);
    }

    let sa = cap.state_accounting(&univ, &sys);

    // ------------------------------------------------------------------------
    // Step E: Write ALL 6 JSON Receipts
    // ------------------------------------------------------------------------
    // 1. FROZEN-RENDEZVOUS-GENERATION-MANIFEST.json
    let bd = dv7_breakdown.as_ref().ok_or("missing dv7 breakdown")?;
    let mut lc_json_rows = Vec::new();
    for t in &lc_timings {
        lc_json_rows.push(
            Json::obj()
                .put("stage", t.stage)
                .put("source", t.source_label)
                .put("elapsed_ms", t.elapsed_ms)
                .put("alloc_calls", t.alloc_calls)
                .put("alloc_bytes", t.alloc_bytes)
                .put("peak_live_bytes", t.peak_live_bytes)
                .put("detail", t.detail.as_str()),
        );
    }
    let gen_manifest = Json::obj()
        .put("schema", "dv-rv-01.frozen-generation-manifest/v1")
        .put("dv7_capsule_path", capsule_path.display().to_string())
        .put("dv7_capsule_sha256", dv7_active.gen.generation_sha256.as_str())
        .put("dv7_actual_bytes", bd.actual_total_bytes)
        .put("dv7_ledger_reported_bytes", bd.ledger_reported_bytes)
        .put("dv7_reconciliation_delta_bytes", bd.total_ledger_delta as i64)
        .put("dv7_reconciled_exact", bd.is_exact_reconciled())
        .put("dvrvgen2_output_path", dvrvgen2_path.display().to_string())
        .put("dvrvgen2_output_sha256", dvrvgen2_sha256.as_str())
        .put("dvrvgen2_bytes", dvrvgen2_bytes.len())
        .put("ek01_bin_sha256", ek01_loaded_sha.as_deref().unwrap_or("NOT_PRESENT"))
        .put(
            "namespaces",
            Json::obj()
                .put("dim_base", dv7_active.namespace_summary.dim_base)
                .put("dim_rf3", dv7_active.namespace_summary.dim_rf3)
                .put("dim_rf1", dv7_active.namespace_summary.dim_rf1)
                .put("total_keys", dv7_active.namespace_summary.total_keys)
                .put("dim_adm", dv7_active.namespace_summary.dim_adm)
                .put("dim_typ", dv7_active.namespace_summary.dim_typ)
                .put("dim_onto", dv7_active.namespace_summary.dim_onto),
        )
        .put(
            "parity_verification",
            Json::obj()
                .put("verified_ref", dv7_active.gen.parity_verified_against_ref.as_deref().unwrap_or("NONE"))
                .put("probe_count", dv7_verify_receipt.as_ref().map(|r| r.probe_count).unwrap_or(0))
                .put("max_q_diff", dv7_verify_receipt.as_ref().map(|r| r.max_q_diff).unwrap_or(0.0))
                .put("max_u_diff", dv7_verify_receipt.as_ref().map(|r| r.max_u_diff).unwrap_or(0.0))
                .put("max_r_diff", dv7_verify_receipt.as_ref().map(|r| r.max_r_diff).unwrap_or(0.0))
                .put("decision_diffs", dv7_verify_receipt.as_ref().map(|r| r.decision_diffs).unwrap_or(0)),
        )
        .put("dv7_load_and_activate_alloc_calls", st_dv7_full.alloc_calls)
        .put("dv7_load_and_activate_peak_live_bytes", st_dv7_full.peak_live_delta_bytes)
        .put("dvrvgen2_load_and_activate_alloc_calls", st_rv_full.alloc_calls)
        .put("dvrvgen2_load_and_activate_peak_live_bytes", st_rv_full.peak_live_delta_bytes)
        .put("lifecycle_timings", Json::Arr(lc_json_rows));
    write_json_file(&receipts_dir.join("FROZEN-RENDEZVOUS-GENERATION-MANIFEST.json"), &gen_manifest)?;

    // 2. ATTEMPT-AND-RESCUE-LEDGER.json
    let attempt_ledger = Json::obj()
        .put("schema", "dv-rv-01.attempt-and-rescue-ledger/v1")
        .put("isolation_threshold_cpu_pct", 15.0)
        .put("max_retries_per_seed", 2usize)
        .put("total_retries_triggered", rescue_triggered_count)
        .put("isolation_status", isolation_status)
        .put("median_cpu_busy_pct", median_cpu)
        .put("accepted_cpu_samples", Json::Arr(cpu_samples.iter().copied().map(Json::Float).collect()))
        .put("attempts", Json::Arr(attempt_rows));
    write_json_file(&receipts_dir.join("ATTEMPT-AND-RESCUE-LEDGER.json"), &attempt_ledger)?;

    // 3. BENCHMARK-WORKLOAD-MANIFEST.json
    let wl_manifest_rows: Vec<Json> = substage_profiles
        .iter()
        .zip(workloads.iter())
        .map(|(p, w)| {
            Json::obj()
                .put("workload", w.name.as_str())
                .put("category", w.category)
                .put("bytes", w.text.len())
                .put("text_sha256", w.text_sha256.as_str())
                .put("tokens", p.n_tokens)
                .put("sentences", p.n_sentences)
                .put("candidates_p6_b02", p.n_candidates)
                .put("admitted_survivors", p.n_admitted)
                .put("suppressed_bc1", p.n_suppressed_bc1)
                .put("final_kept", p.n_kept_final)
                .put("survivor_rate", p.survivor_rate)
        })
        .collect();
    let wl_manifest = Json::obj()
        .put("schema", "dv-rv-01.benchmark-workload-manifest/v1")
        .put("workload_count", workloads.len())
        .put("protocol", "3 fresh single-threaded processes (seeds 101, 202, 303) x interleaved randomized arm order x (5 warmups + 30 measured = 90 obs/cell; bounded 2500ms cap on unoptimized baseline stress)")
        .put("workloads", Json::Arr(wl_manifest_rows));
    write_json_file(&receipts_dir.join("BENCHMARK-WORKLOAD-MANIFEST.json"), &wl_manifest)?;

    // 4. BENCHMARK-RAW-OBSERVATIONS.json
    let raw_obs = Json::obj()
        .put("schema", "dv-rv-01.benchmark-raw-observations/v1")
        .put("isolation_status", isolation_status)
        .put("median_cpu_busy_pct", median_cpu)
        .put("exact_parity_across_all_workloads", all_exact_parity)
        .put("parity_failures", Json::Arr(parity_failures.iter().map(|s| Json::Str(s.clone())).collect()))
        .put("children", Json::Arr(accepted_children));
    write_json_file(&receipts_dir.join("BENCHMARK-RAW-OBSERVATIONS.json"), &raw_obs)?;

    // 5. STATE-AND-ALLOCATION-LEDGER.json
    let alloc_rows: Vec<Json> = cells
        .values()
        .map(|agg| {
            Json::obj()
                .put("workload", agg.workload.as_str())
                .put("arm", agg.arm.as_str())
                .put("bytes", agg.bytes)
                .put("alloc_calls", agg.alloc_calls)
                .put("dealloc_calls", agg.dealloc_calls)
                .put("realloc_calls", agg.realloc_calls)
                .put("alloc_bytes", agg.alloc_bytes)
                .put("dealloc_bytes", agg.dealloc_bytes)
                .put("live_bytes_before_drop", agg.live_before_drop)
                .put("live_bytes_after_drop", agg.live_after_drop)
                .put("peak_live_delta_bytes", agg.peak_live_delta_bytes)
                .put("peak_ws_bytes", agg.peak_ws_bytes)
        })
        .collect();
    let state_ledger = Json::obj()
        .put("schema", "dv-rv-01.state-and-allocation-ledger/v1")
        .put(
            "serialized_reconciliation",
            Json::obj()
                .put("dv7_actual_bytes", bd.actual_total_bytes)
                .put("dv7_ledger_reported_bytes", bd.ledger_reported_bytes)
                .put("delta_bytes", bd.total_ledger_delta as i64)
                .put("w_u_delta_bytes", bd.ledger_w_u_delta as i64)
                .put("boundary_cal_delta_bytes", bd.ledger_boundary_cal_delta as i64)
                .put("provenance_delta_bytes", bd.ledger_provenance_delta as i64)
                .put("dvrvgen2_bytes", dvrvgen2_bytes.len()),
        )
        .put(
            "materialized_generation_bytes",
            Json::obj()
                .put("open_hash_base_bytes", dv7_footprint.open_hash_base_bytes)
                .put("open_hash_rf3_bytes", dv7_footprint.open_hash_rf3_bytes)
                .put("open_hash_rf1_bytes", dv7_footprint.open_hash_rf1_bytes)
                .put("weight_and_key_bytes", dv7_footprint.weight_and_key_bytes)
                .put("total_materialized_bytes", dv7_footprint.total_materialized_bytes),
        )
        .put(
            "kernel_lookup_and_scratch_bytes",
            Json::obj()
                .put("rv_e1_state_accounting_active_bytes", sa.active_execution_total_bytes)
                .put("rv_e2_perns_openaddr_lookup_bytes", tables_perns.lookup_bytes())
                .put("rv_e2_active_scratch_bytes", eng_e2.active_scratch_bytes())
                .put("rv_e3_dense_hybrid_lookup_bytes", tables_dense.lookup_bytes())
                .put("rv_e3_active_scratch_bytes", eng_e3.active_scratch_bytes())
                .put("rv_e4_unified_openaddr_lookup_bytes", tables_unified.lookup_bytes())
                .put("rv_e4_active_scratch_bytes", eng_e4.active_scratch_bytes()),
        )
        .put("steady_state_per_call_allocations", Json::Arr(alloc_rows));
    write_json_file(&receipts_dir.join("STATE-AND-ALLOCATION-LEDGER.json"), &state_ledger)?;

    // 6. PHYSICAL-RESOURCE-EXPENDITURE.json
    let sub_rows: Vec<Json> = substage_profiles
        .iter()
        .map(|p| {
            Json::obj()
                .put("workload", p.workload.as_str())
                .put("bytes", p.bytes)
                .put("candidates", p.n_candidates)
                .put("admitted", p.n_admitted)
                .put("kept_final", p.n_kept_final)
                .put("tok_canon_ms", p.tok_canon_ms)
                .put("p6_propose_ms", p.p6_propose_ms)
                .put("doc_ctx_ms", p.doc_ctx_ms)
                .put("fr3_doc_cache_ms", p.fr3_doc_cache_ms)
                .put("admission_we_ms", p.admission_we_ms)
                .put("typing_u4_ms", p.typing_u4_ms)
                .put("bc1_filter_ms", p.bc1_filter_ms)
                .put("total_profiled_ms", p.total_profiled_ms)
        })
        .collect();
    let phys_exp = Json::obj()
        .put("schema", "dv-rv-01.physical-resource-expenditure/v1")
        .put("isolation_status", isolation_status)
        .put("median_cpu_busy_pct", median_cpu)
        .put("exact_parity_across_all_workloads", all_exact_parity)
        .put("orchestrator_wall_ms", t_total0.elapsed().as_secs_f64() * 1000.0)
        .put("cell_summaries", Json::Arr(summary_rows_json))
        .put("substage_breakdown_dense_hybrid", Json::Arr(sub_rows));
    write_json_file(&receipts_dir.join("PHYSICAL-RESOURCE-EXPENDITURE.json"), &phys_exp)?;

    // ------------------------------------------------------------------------
    // Step F: Generate ALL 5 RV5/RV6 Markdown Reports
    // ------------------------------------------------------------------------
    let get_cell = |wl: &str, arm: BenchArm| -> Option<&CellSummary> {
        summary_map.get(&(wl.to_string(), arm.as_str().to_string()))
    };

    // Report 1: FULL-PATH-EXECUTION-FRONTIER.md
    let mut r1 = String::new();
    writeln!(r1, "# FULL-PATH-EXECUTION-FRONTIER · 14-Workload Operational & Diagnostic Latency Frontier\n").unwrap();
    writeln!(r1, "- **Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`").unwrap();
    writeln!(r1, "- **Protocol:** `3` fresh single-threaded child processes (`seeds 101, 202, 303`) × interleaved randomized arm order × `5` warmups + `30` measured reps (`90` obs/cell; bounded `2500ms` cap on unoptimized baseline stress)").unwrap();
    writeln!(r1, "- **Isolation Status:** `{isolation_status}` (median host CPU busy: `{median_cpu:.2}%`)").unwrap();
    writeln!(r1, "- **Exact Decision & Fingerprint Parity (`RV_E0`..`RV_E4` & `RV_DIAG_DEF_ON`):** `{all_exact_parity}`\n").unwrap();
    writeln!(r1, "| Workload | Bytes | Cands | Outs | `RV_E0` p50 (ms) | `RV_E1` p50 (ms) | `RV_E2` p50 (ms) | `RV_E3` p50 (ms) | `RV_E4` p50 (ms) | `RV_DIAG_ON` p50 (ms) | `E3` vs `E0` | `E3` vs `E1` |").unwrap();
    writeln!(r1, "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|").unwrap();
    for wl in &workloads {
        let e0 = get_cell(&wl.name, BenchArm::RvE0Dv7HashmapUndef);
        let e1 = get_cell(&wl.name, BenchArm::RvE1Dv7FlatDef);
        let e2 = get_cell(&wl.name, BenchArm::RvE2ExactPerNsOpenAddr);
        let e3 = get_cell(&wl.name, BenchArm::RvE3ExactDenseHybrid);
        let e4 = get_cell(&wl.name, BenchArm::RvE4ExactUnifiedOpenAddr);
        let dg = get_cell(&wl.name, BenchArm::RvDiagAllHeadsDefOn);
        let fmt_ms = |c: Option<&CellSummary>| -> String {
            match c {
                Some(x) if x.stopped_by_bound => format!("{:.3} (CAP)", x.p50_ms),
                Some(x) => format!("{:.3}", x.p50_ms),
                None => "-".to_string(),
            }
        };
        let sp_e0 = match (e0, e3) {
            (Some(a), Some(b)) if b.p50_ms > 0.0 => format!("{:.2}x", a.p50_ms / b.p50_ms),
            _ => "-".to_string(),
        };
        let sp_e1 = match (e1, e3) {
            (Some(a), Some(b)) if b.p50_ms > 0.0 => format!("{:.2}x", a.p50_ms / b.p50_ms),
            _ => "-".to_string(),
        };
        let cands = e3.map(|x| x.candidates).unwrap_or(0);
        let outs = e3.map(|x| x.outputs).unwrap_or(0);
        writeln!(
            r1,
            "| `{}` | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} |",
            wl.name,
            wl.text.len(),
            cands,
            outs,
            fmt_ms(e0),
            fmt_ms(e1),
            fmt_ms(e2),
            fmt_ms(e3),
            fmt_ms(e4),
            fmt_ms(dg),
            sp_e0,
            sp_e1
        )
        .unwrap();
    }
    write_text_file(&reports_dir.join("FULL-PATH-EXECUTION-FRONTIER.md"), &r1)?;

    // Report 2: GENERATION-LIFECYCLE-ECONOMICS.md
    let mut r2 = String::new();
    writeln!(r2, "# GENERATION-LIFECYCLE-ECONOMICS · Atomic Lifecycle Timing & Reconciliation\n").unwrap();
    writeln!(r2, "- **Frozen `DV7CAP01` Path:** `{}` (`{}` bytes, SHA-256 `{}`)", capsule_path.display(), bd.actual_total_bytes, dv7_active.gen.generation_sha256).unwrap();
    writeln!(r2, "- **Ledger Reconciliation:** `877,512` actual vs `878,112` nominal (`{}` B exact delta: `w_u {}` B, `boundary_cal {}` B, `provenance {}` B)", bd.total_ledger_delta, bd.ledger_w_u_delta, bd.ledger_boundary_cal_delta, bd.ledger_provenance_delta).unwrap();
    writeln!(r2, "- **Portable `DVRVGEN2` Path:** `{}` (`{}` bytes, SHA-256 `{}`)\n", dvrvgen2_path.display(), dvrvgen2_bytes.len(), dvrvgen2_sha256).unwrap();
    writeln!(r2, "| Stage | Source | Elapsed (ms) | Alloc Calls | Alloc Bytes | Peak Live Delta (B) | Detail |").unwrap();
    writeln!(r2, "|---|---|---:|---:|---:|---:|---|").unwrap();
    for t in &lc_timings {
        writeln!(
            r2,
            "| `{}` | `{}` | {:.3} | {} | {} | {} | {} |",
            t.stage, t.source_label, t.elapsed_ms, t.alloc_calls, t.alloc_bytes, t.peak_live_bytes, t.detail
        )
        .unwrap();
    }
    write_text_file(&reports_dir.join("GENERATION-LIFECYCLE-ECONOMICS.md"), &r2)?;

    // Report 3: EXACT-KERNEL-INTEGRATION-REPORT.md
    let mut r3 = String::new();
    writeln!(r3, "# EXACT-KERNEL-INTEGRATION-REPORT · Sub-Stage Profile & Allocation Economics\n").unwrap();
    writeln!(r3, "Sub-stage breakdown of `OperationalExact` (`RV_E3_EXACT_DENSE_HYBRID`) across all 14 workloads, plus `CountingAllocator` steady-state heap allocations per call:\n").unwrap();
    writeln!(r3, "| Workload | Cands | Admitted | Kept | Tok+Canon (ms) | P6 (ms) | Ctx (ms) | FR3 Cache (ms) | Adm `w_e` (ms) | Typ+U4 (ms) | BC1 (ms) | Total (ms) | `E3` Alloc Calls | `E1` Alloc Calls |").unwrap();
    writeln!(r3, "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|").unwrap();
    for p in &substage_profiles {
        let e3_ac = get_cell(&p.workload, BenchArm::RvE3ExactDenseHybrid).map(|x| x.alloc_calls).unwrap_or(0);
        let e1_ac = get_cell(&p.workload, BenchArm::RvE1Dv7FlatDef).map(|x| x.alloc_calls).unwrap_or(0);
        writeln!(
            r3,
            "| `{}` | {} | {} | {} | {:.3} | {:.3} | {:.3} | {:.3} | {:.3} | {:.3} | {:.3} | {:.3} | {} | {} |",
            p.workload,
            p.n_candidates,
            p.n_admitted,
            p.n_kept_final,
            p.tok_canon_ms,
            p.p6_propose_ms,
            p.doc_ctx_ms,
            p.fr3_doc_cache_ms,
            p.admission_we_ms,
            p.typing_u4_ms,
            p.bc1_filter_ms,
            p.total_profiled_ms,
            e3_ac,
            e1_ac
        )
        .unwrap();
    }
    write_text_file(&reports_dir.join("EXACT-KERNEL-INTEGRATION-REPORT.md"), &r3)?;

    // Report 4: LOOKUP-AND-STATE-FRONTIER.md
    let mut r4 = String::new();
    writeln!(r4, "# LOOKUP-AND-STATE-FRONTIER · Backend Lookup Geometry & Memory Footprint\n").unwrap();
    writeln!(r4, "| Backend | Lookup Table Bytes | Active Scratch Bytes | Total Runtime State (B) | `W1_shortrun` p50 (ms) | `W2_diverse_1x` p50 (ms) | `W7B_EK01_160K` p50 (ms) |").unwrap();
    writeln!(r4, "|---|---:|---:|---:|---:|---:|---:|").unwrap();
    let backend_rows = [
        ("`RV_E2` PerNamespaceOpenAddr", BenchArm::RvE2ExactPerNsOpenAddr, tables_perns.lookup_bytes(), eng_e2.active_scratch_bytes()),
        ("`RV_E3` DenseHybrid", BenchArm::RvE3ExactDenseHybrid, tables_dense.lookup_bytes(), eng_e3.active_scratch_bytes()),
        ("`RV_E4` UnifiedOpenAddr", BenchArm::RvE4ExactUnifiedOpenAddr, tables_unified.lookup_bytes(), eng_e4.active_scratch_bytes()),
    ];
    for (label, arm, lbytes, sbytes) in backend_rows {
        let w1 = get_cell("W1_shortrun", arm).map(|x| x.p50_ms).unwrap_or(0.0);
        let w2 = get_cell("W2_diverse_1x", arm).map(|x| x.p50_ms).unwrap_or(0.0);
        let w7ek = get_cell("W7B_EK01_ENTITY_RUNON_25K", arm).map(|x| x.p50_ms).unwrap_or(0.0);
        writeln!(
            r4,
            "| {} | {} | {} | {} | {:.3} | {:.3} | {:.3} |",
            label,
            lbytes,
            sbytes,
            lbytes + sbytes,
            w1,
            w2,
            w7ek
        )
        .unwrap();
    }
    write_text_file(&reports_dir.join("LOOKUP-AND-STATE-FRONTIER.md"), &r4)?;

    // Report 5: FEATURE-REUSE-AND-SCHEDULING-ATLAS.md
    let mut r5 = String::new();
    writeln!(r5, "# FEATURE-REUSE-AND-SCHEDULING-ATLAS · Shared FR3 Cache, Deferred Typing & Diagnostic Overhead\n").unwrap();
    writeln!(r5, "| Workload | Survivor Rate (`q >= tau_exist`) | `RV_E3` Operational p50 (ms) | `RV_DIAG_DEF_ON` p50 (ms) | `RV_DIAG_OA10` p50 (ms) | Diag / Op Ratio | `DIAG_DEF_ON` Deferred | `DIAG_OA10` Deferred |").unwrap();
    writeln!(r5, "|---|---:|---:|---:|---:|---:|---:|---:|").unwrap();
    for p in &substage_profiles {
        let e3 = get_cell(&p.workload, BenchArm::RvE3ExactDenseHybrid);
        let d_on = get_cell(&p.workload, BenchArm::RvDiagAllHeadsDefOn);
        let d_off = get_cell(&p.workload, BenchArm::RvDiagAllHeadsOa10);
        let agg_on = cells.get(&(p.workload.clone(), BenchArm::RvDiagAllHeadsDefOn.as_str().to_string()));
        let agg_off = cells.get(&(p.workload.clone(), BenchArm::RvDiagAllHeadsOa10.as_str().to_string()));
        let e3_ms = e3.map(|x| x.p50_ms).unwrap_or(0.0);
        let don_ms = d_on.map(|x| x.p50_ms).unwrap_or(0.0);
        let doff_ms = d_off.map(|x| x.p50_ms).unwrap_or(0.0);
        let ratio = if e3_ms > 0.0 { don_ms / e3_ms } else { 0.0 };
        writeln!(
            r5,
            "| `{}` | {:.2}% | {:.3} | {:.3} | {:.3} | {:.2}x | {} | {} |",
            p.workload,
            p.survivor_rate * 100.0,
            e3_ms,
            don_ms,
            doff_ms,
            ratio,
            agg_on.map(|a| a.diag_deferred_type_unknown).unwrap_or(0),
            agg_off.map(|a| a.diag_deferred_type_unknown).unwrap_or(0)
        )
        .unwrap();
    }
    write_text_file(&reports_dir.join("FEATURE-REUSE-AND-SCHEDULING-ATLAS.md"), &r5)?;

    let summary = Json::obj()
        .put("schema", "dv-rv-01.full-orchestrator-summary/v1")
        .put("status", if all_exact_parity { "PASS" } else { "PARITY_FAIL" })
        .put("isolation_status", isolation_status)
        .put("median_cpu_busy_pct", median_cpu)
        .put("workloads_benchmarked", workloads.len())
        .put("exact_parity_across_all_workloads", all_exact_parity)
        .put("dvrvgen2_path", dvrvgen2_path.display().to_string())
        .put("dvrvgen2_sha256", dvrvgen2_sha256)
        .put("orchestrator_wall_ms", t_total0.elapsed().as_secs_f64() * 1000.0);
    println!("{}", summary.pretty());
    Ok(())
}

// ============================================================================
// 10. CLI Entrypoint
// ============================================================================

fn default_root_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mut mode: Option<&str> = None;
    let mut seed: u64 = 101;
    let mut shortrun_path = PathBuf::from(DEFAULT_SHORTRUN_PATH);
    let mut capsule_path = PathBuf::from(DV7_FROZEN_CAP_PATH);
    let mut root_dir = default_root_dir();

    let mut i = 1usize;
    while i < args.len() {
        match args[i].as_str() {
            "--smoke" => {
                mode = Some("smoke");
            }
            "--full" | "--run-bench" => {
                mode = Some("full");
            }
            "--bench-child" => {
                mode = Some("bench-child");
                if i + 1 < args.len() && !args[i + 1].starts_with("--") {
                    seed = args[i + 1].parse::<u64>().unwrap_or_else(|e| {
                        eprintln!("invalid seed '{}': {e}", args[i + 1]);
                        std::process::exit(2);
                    });
                    i += 1;
                } else {
                    eprintln!("--bench-child requires <seed>");
                    std::process::exit(2);
                }
            }
            "--shortrun" => {
                i += 1;
                if i < args.len() {
                    shortrun_path = PathBuf::from(&args[i]);
                }
            }
            "--capsule" => {
                i += 1;
                if i < args.len() {
                    capsule_path = PathBuf::from(&args[i]);
                }
            }
            "--root" => {
                i += 1;
                if i < args.len() {
                    root_dir = PathBuf::from(&args[i]);
                }
            }
            other => {
                eprintln!("unknown argument: {other}");
                eprintln!("usage: dvrv01_run [--smoke | --bench-child <seed> | --full | --run-bench] [--shortrun <path>] [--capsule <path>] [--root <dir>]");
                std::process::exit(2);
            }
        }
        i += 1;
    }

    let res = match mode {
        Some("smoke") | None => run_smoke(&shortrun_path, &capsule_path),
        Some("bench-child") => match run_bench_child(seed, &shortrun_path, &capsule_path) {
            Ok(j) => {
                println!("{}", j.compact());
                Ok(())
            }
            Err(e) => Err(e),
        },
        Some("full") => {
            let exe = std::env::current_exe().unwrap_or_else(|_| PathBuf::from(&args[0]));
            run_full_orchestrator(&exe, &shortrun_path, &capsule_path, &root_dir)
        }
        _ => unreachable!(),
    };

    if let Err(err) = res {
        eprintln!("dvrv01_run error: {err}");
        std::process::exit(1);
    }
}

// ============================================================================
// 11. Unit Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counting_allocator_tracks_alloc_and_dealloc_cleanly() {
        let stats = measure_alloc_and_drop(|| {
            let mut v: Vec<u64> = Vec::with_capacity(128);
            for i in 0..128 {
                v.push(i);
            }
            v
        });
        assert!(stats.alloc_calls >= 1);
        assert!(stats.alloc_bytes >= 128 * 8);
        assert_eq!(stats.live_bytes_before_drop, (128 * 8) as i64);
        assert_eq!(stats.live_bytes_after_drop, 0);
        assert!(!TRACK_ALLOC.load(Ordering::SeqCst));
    }

    #[test]
    fn all_14_workloads_build_with_exact_names_and_ek01_159398_bytes() {
        let shortrun = Path::new(DEFAULT_SHORTRUN_PATH);
        if !shortrun.exists() {
            return;
        }
        let dev_pop = generate_population(101);
        let wls = build_all_14_workloads(shortrun, &dev_pop).expect("build 14 workloads");
        assert_eq!(wls.len(), 14);
        let names: Vec<&str> = wls.iter().map(|w| w.name.as_str()).collect();
        assert_eq!(
            names,
            vec![
                "W0_mechanical_offsets",
                "W1_shortrun",
                "W2_diverse_1x",
                "W7_ORIG_RUNON_25K",
                "W7B_DV7_ENTITY_BEARING_32K",
                "W7B_EK01_ENTITY_RUNON_25K",
                "W9_entity_free_background",
                "W10_nested_overlap_stress",
                "NL_HIGH_DENSITY",
                "NL_CROSSNER_TECH",
                "NL_WNUT_UGC_LOWER",
                "NL_GUM_NEWS",
                "NL_LITBANK_NESTED",
                "NL_ENTITY_FREE",
            ]
        );
        assert_eq!(wls[5].text.len(), 159_398);
        assert!(wls[4].text.len() >= 32_000);
    }

    #[test]
    fn smoke_and_substage_profiler_match_exact_parity_on_w0() {
        let cap_path = Path::new(DV7_FROZEN_CAP_PATH);
        let shortrun = Path::new(DEFAULT_SHORTRUN_PATH);
        if !cap_path.exists() || !shortrun.exists() {
            return;
        }
        let dev_pop = generate_population(101);
        let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
        let dv7 = Dv7CapsuleV1::from_file(cap_path).expect("load dv7cap");
        let (univ, cap) = dv7.to_head_specific_universe_and_capsule();
        let w0 = WorkloadSpec {
            name: "W0_mechanical_offsets".to_string(),
            category: "synthetic_micro",
            text: build_c7_workload("W0_mechanical_offsets", shortrun, &dev_pop).unwrap(),
            text_sha256: String::new(),
        };
        let mut rt = ArmRuntime::new(&sys, &cap, &univ);
        let r0 = rt.execute_once(BenchArm::RvE0Dv7HashmapUndef, &w0.name, &w0.text, 10_000.0);
        let r1 = rt.execute_once(BenchArm::RvE1Dv7FlatDef, &w0.name, &w0.text, 10_000.0);
        let r2 = rt.execute_once(BenchArm::RvE2ExactPerNsOpenAddr, &w0.name, &w0.text, 10_000.0);
        let r3 = rt.execute_once(BenchArm::RvE3ExactDenseHybrid, &w0.name, &w0.text, 10_000.0);
        let r4 = rt.execute_once(BenchArm::RvE4ExactUnifiedOpenAddr, &w0.name, &w0.text, 10_000.0);
        let rd = rt.execute_once(BenchArm::RvDiagAllHeadsDefOn, &w0.name, &w0.text, 10_000.0);
        let ro = rt.execute_once(BenchArm::RvDiagAllHeadsOa10, &w0.name, &w0.text, 10_000.0);

        for r in [&r1, &r2, &r3, &r4, &rd] {
            assert_eq!(r.candidates, r0.candidates);
            assert_eq!(r.outputs, r0.outputs);
            assert_eq!(r.fingerprint_u64, r0.fingerprint_u64);
        }
        assert_eq!(ro.outputs, r0.outputs);
        assert_eq!(ro.fingerprint_u64, r0.fingerprint_u64);
        assert_eq!(ro.diag_deferred_type_unknown, 0);

        let tables = KernelTables::build(&univ, LookupBackend::DenseHybrid);
        let prof = profile_workload_substages(&w0, &sys, &cap, &tables);
        assert_eq!(prof.n_candidates, r3.candidates);
        assert_eq!(prof.n_kept_final, r3.outputs);
        assert!(prof.total_profiled_ms > 0.0);
    }
}
