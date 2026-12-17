//! DV-WM-01C Stage C6 Complete Physical Economics Benchmark & Sub-Stage Expenditure Suite.
//!
//! Covers Section 24:
//! - Preserves all 14 inherited DV-RV-01 benchmark workloads (`W0..W10` + `NL_*`)
//! - Adds 5 authorized WM-01B memory/discourse stress workloads (`WM_S1..WM_S5`):
//!   dense repeated entities, competing same-surface identities, long recurrence gaps,
//!   longest clean DA-REG natural discourse document, and bounded capacity exhaustion.
//! - Runs 3 independent single-threaded child processes (`seeds 101, 202, 303`) with
//!   5 warmups + 30 interleaved repetitions per cell, adaptive quiet-host scheduling (`<= 15%` CPU target,
//!   honestly retaining provisional partial isolation if background user load persists without killing apps).
//! - Separately accounts Base Recognition, Operational Fast Path, Diagnostic Mode, Acquisition,
//!   Retrieval, Correction, Associative Matrix Payload, CountingAllocator stats, and Peak Working Set.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::time::Instant;

use discovery_virus_wm_01d::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01d::acquisition::{
    acquire_witness_relationships_fast, canonical_surface_key, AcquisitionConfig,
    OperationalCandidate, OperationalDocument,
};
use discovery_virus_wm_01d::associative_register::{
    l2_norm, Am3WriteGate, Am6CombinationPolicy, Am6ExactPlusAssociativeCombiner,
    AssociativeConfig, AssociativeMemoryLedger, AssociativeRegister, ExactRegisterSignal,
    PayloadEncoding, ResidualChannelLayout, WriteAuthorization, ZeroNormPolicy,
};
use discovery_virus_wm_01d::attention::{
    execute_attention_controller, AttentionControllerConfig, C4ResidualConfig, RegimeGateCell,
};
use discovery_virus_wm_01d::consumers::{
    GUM_COURT_MENTAL_EXCLUDED, LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01d::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01d::demand_driven::{
    execute_demand_prepared, extract_borrowed_from_engine, profile_single_doc_demand,
    AttentionExpenditureLedger, CapPolicy, CompactPostDecision, DemandConfig, DemandScratchArena,
    RawSpanCountsSource,
};
use discovery_virus_wm_01d::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, SelectivePolicy,
};
use discovery_virus_wm_01d::exact_register::{
    ExactWitnessRegister, ExecutionMode, RegisterComparator, RegisterConfig, WitnessEntry,
};
use discovery_virus_wm_01d::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01d::head_abi::ComposedCapsule;
use discovery_virus_wm_01d::json::{self, Json};
use discovery_virus_wm_01d::kernel::{
    emit_base_cached_fids, emit_rf1_stack, emit_rf3_zero_alloc, KernelScratch, KernelTables,
    LookupBackend, EMPTY_FID,
};
use discovery_virus_wm_01d::kernel_m2::{
    stable_log_softmax_4, stable_sigmoid, RecognitionDisposition,
};
use discovery_virus_wm_01d::lifecycle::{
    execute_document_lifecycle_fast, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01d::recognition::{
    DocContextScratch, ExactFrontendWorkspace, ExactRecognitionEngine,
};
use discovery_virus_wm_01d::regime::{evaluate_regime_hook, RegimePolicy};
use discovery_virus_wm_01d::sha256;
use discovery_virus_wm_01d::stage_c6_c8::build_c7_workload;
use discovery_virus_wm_01d::stage_r6_r7::load_natural_bench_workloads;
use discovery_virus_wm_01d::token::SentencePolicy;
use discovery_virus_wm_01d::DVRVGEN2_FROZEN_BIN_PATH;

// ============================================================================
// 1. CountingAllocator (Zero-impact during timed loops when TRACK_ALLOC=false)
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
    #[allow(dead_code)]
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

fn measure_alloc_and_drop<T, F: FnOnce() -> T>(f: F) -> (T, AllocStats) {
    begin_alloc_tracking();
    let val = f();
    let live_before = LIVE_BYTES.load(Ordering::SeqCst);
    let stats = snapshot_alloc_stats(live_before);
    (val, stats)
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

// ============================================================================
// 3. Workloads (`14` RV-01 + `5` WM-01B Memory/Discourse Stress = `19`)
// ============================================================================

const DEFAULT_SHORTRUN_PATH: &str = r"C:\code land\clean-rust\docs\shortrun.md";
const DA_REG_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_reg_operational.jsonl";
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

fn load_longest_clean_da_reg_doc() -> Result<(String, String), String> {
    let lower_path = DA_REG_OP_PATH.to_ascii_lowercase();
    if lower_path.contains("fresh") || lower_path.contains("da_acq") || lower_path.contains("da_cal") {
        return Err("firewall block".into());
    }
    let f = File::open(DA_REG_OP_PATH).map_err(|e| format!("open DA_REG_OP: {e}"))?;
    let reader = BufReader::new(f);
    let mut best_id = String::new();
    let mut best_text = String::new();
    for line_res in reader.lines() {
        let line = line_res.map_err(|e| e.to_string())?;
        if line.trim().is_empty() {
            continue;
        }
        // Lightweight scan using crate::json only after quick length/doc_id pre-check
        // Extract document_id and text cleanly via json::parse on each line
        if line.len() > best_text.len() {
            let j = json::parse(&line).map_err(|e| format!("parse da_reg line: {e}"))?;
            let doc_id = j
                .get("document_id")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            if doc_id == GUM_COURT_MENTAL_EXCLUDED
                || LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.contains(&doc_id.as_str())
            {
                continue;
            }
            if let Some(txt) = j.get("text").and_then(|v| v.as_str()) {
                if txt.len() > best_text.len() {
                    best_id = doc_id;
                    best_text = txt.to_string();
                }
            }
        }
    }
    if best_text.is_empty() {
        return Err("no clean da_reg doc found".into());
    }
    Ok((best_id, best_text))
}

#[derive(Clone, Debug)]
struct WorkloadSpec {
    name: String,
    category: &'static str,
    text: String,
    text_sha256: String,
}

fn build_all_19_workloads(
    shortrun_path: &Path,
    dev_pop: &discovery_virus_wm_01d::corpus_synth::Population,
) -> Result<Vec<WorkloadSpec>, String> {
    let mut specs = Vec::with_capacity(19);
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

    // 6. W7B_EK01_ENTITY_RUNON_25K (159,398 B)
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

    // 9..14. Natural workloads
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

    // 15. WM_S1_DENSE_REPEATED_ENTITIES (~64 KiB dense repeated entity/alias discourse)
    {
        let chunk = concat!(
            "Dr. Elena Vance directed Meridian Research Institute (MRI) in Zurich.\n",
            "Yesterday MRI partnered with Northbridge Aerospace and Senator Marcus Chen.\n",
            "Speaking for MRI, Vance confirmed Northbridge Aerospace delivered Project Helios.\n\n"
        );
        let text = repeat_to_bytes_exact(chunk, 65_536);
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: "WM_S1_DENSE_REPEATED_ENTITIES".to_string(),
            category: "wm01b_dense_repeated_entities",
            text,
            text_sha256,
        });
    }

    // 16. WM_S2_COMPETING_SAME_SURFACE (~48 KiB competing interpretations across Mercury/Washington/Columbia)
    {
        let chunk = concat!(
            "Mercury launched into low orbit near Cape Canaveral after telemetry checks.\n",
            "Earlier, Mercury Corp reported quarterly hardware revenue in Boston.\n",
            "Washington signed the bipartisan maritime treaty while George Washington arrived.\n",
            "Columbia Pictures filmed scenes beside the Columbia River gorge.\n\n"
        );
        let text = repeat_to_bytes_exact(chunk, 49_152);
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: "WM_S2_COMPETING_SAME_SURFACE".to_string(),
            category: "wm01b_competing_same_surface",
            text,
            text_sha256,
        });
    }

    // 17. WM_S3_LONG_RECURRENCE_GAPS (~64 KiB witnesses early + long filler gap + recurring target)
    {
        let mut s = String::from(
            "Inspector Elena Vance and Pacific Rail Authority published audit ledger 14.\n\n",
        );
        let filler = "The seasonal precipitation measurements remained stable throughout most monitoring stations across the valley.\n";
        while s.len() < 62_000 {
            s.push_str(filler);
        }
        s.push_str("\nLater, Vance briefed Pacific Rail on station repairs in Osaka.\n");
        let text_sha256 = sha256::digest_hex(s.as_bytes());
        specs.push(WorkloadSpec {
            name: "WM_S3_LONG_RECURRENCE_GAPS".to_string(),
            category: "wm01b_long_recurrence_gaps",
            text: s,
            text_sha256,
        });
    }

    // 18. WM_S4_LONG_NATURAL_DISCOURSE (longest clean DA-REG document, verified non-fresh)
    {
        let (doc_id, text) = load_longest_clean_da_reg_doc()?;
        let _ = doc_id;
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: "WM_S4_LONG_NATURAL_DISCOURSE".to_string(),
            category: "wm01b_long_natural_discourse",
            text,
            text_sha256,
        });
    }

    // 19. WM_S5_CAPACITY_EXHAUSTION (400+ distinct named surfaces forcing DR7 eviction)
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
            if i % 60 == 59 {
                s.push('\n');
            }
        }
        s.push_str("\nDirector AaVance_000 later visited AbcHoldings_001.\n");
        let text_sha256 = sha256::digest_hex(s.as_bytes());
        specs.push(WorkloadSpec {
            name: "WM_S5_CAPACITY_EXHAUSTION".to_string(),
            category: "wm01b_capacity_exhaustion",
            text: s,
            text_sha256,
        });
    }

    Ok(specs)
}

// ============================================================================
// 4. Lightweight Fast Operational Builder (Zero feature-vec cloning)
// ============================================================================

#[inline]
fn hash_pair(a: u64, b: u64) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64;
    h ^= a;
    h = h.wrapping_mul(0x1000_0000_01b3);
    h ^= b;
    h = h.wrapping_mul(0x1000_0000_01b3);
    h
}

/// Fast integrated Pass-1 execution directly on `ExactFrontendWorkspace` + `KernelTables` + `KernelScratch`
/// without allocating 3 `Vec<(u64, u32, f32)>` feature histories per candidate.
/// Produces exact bit-for-bit identical `OperationalCandidate` scoring & `BC1` decisions for all `P6` spans
/// (for rejected candidates `q < tau_exist`, typing heads are not evaluated just like `ExactRecognitionEngine`).
#[allow(clippy::too_many_arguments)]
fn build_fast_operational_doc(
    doc_id: &str,
    text: &str,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    tables: &KernelTables,
    use_deferral: bool,
    frontend: &mut ExactFrontendWorkspace,
    ctx_scratch: &mut DocContextScratch,
    scratch: &mut KernelScratch,
) -> OperationalDocument {
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    frontend.prepare_document(text, sys, policy, p6_b02);

    let ctx = frontend.build_doc_context(text, sys, ctx_scratch);
    scratch
        .doc_cache
        .prepare(text, ctx.tokens, ctx.base_vocab_len, ctx.idf, tables);

    let spans = &frontend.spans;
    let n = spans.len();
    let eval_rf1 = cap.cfg.typ_rf1 || (cap.cfg.onto_rf1 && cap.cfg.use_u4);

    let section_markers = vec![0u32];

    // Build OperationalCandidate directly without intermediate TempEval Vec allocations
    let mut candidates: Vec<OperationalCandidate> = Vec::with_capacity(n);
    let mut survivor_indices: Vec<usize> = Vec::with_capacity(n / 8 + 16);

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
        let admitted_pre = q >= cap.tau_exist;
        if admitted_pre {
            survivor_indices.push(ci);
        }
        let surface = if admitted_pre || q >= 0.12 {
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
            surface,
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
            admitted_pre_bc1: admitted_pre,
            bc1_suppressed: false,
            admitted_post_bc1: admitted_pre,
            frozen_disposition: RecognitionDisposition::NonEntity,
            feature_digest_u64: hash_pair(c.start_byte as u64, c.end_byte as u64),
            base_feat_count: 0,
            rf3_feat_count: 0,
            rf1_feat_count: 0,
        });
    }

    for &ci in &survivor_indices {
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
        let mut sorted_p = r_probs;
        sorted_p.sort_by(|a, b| b.total_cmp(a));
        let oc = &mut candidates[ci];
        oc.z_t = z_t;
        oc.r_probs = r_probs;
        oc.z_u = z_u;
        oc.u = u;
        oc.best_type = EntityClass::from_index(bt);
        oc.best_type_prob = bp;
        oc.second_type_prob = sorted_p[1];
    }

    // BC1 filter on admitted survivors
    if cap.cfg.use_bc1 && survivor_indices.len() > 1 {
        for ii in 0..survivor_indices.len() {
            let i = survivor_indices[ii];
            if candidates[i].tok_end.saturating_sub(candidates[i].tok_start) >= 4 {
                let sb_i = candidates[i].start_byte;
                let eb_i = candidates[i].end_byte;
                let q_i = candidates[i].q;
                for &j in &survivor_indices {
                    if i == j || !candidates[j].admitted_post_bc1 {
                        continue;
                    }
                    if sb_i <= candidates[j].start_byte
                        && candidates[j].end_byte <= eb_i
                        && candidates[j].q > q_i + 0.08
                    {
                        candidates[i].admitted_post_bc1 = false;
                        candidates[i].bc1_suppressed = true;
                        break;
                    }
                }
            }
        }
    }

    for &ci in &survivor_indices {
        let oc = &mut candidates[ci];
        if oc.admitted_post_bc1 {
            oc.frozen_disposition = if cap.cfg.use_u4 && oc.u < cap.tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else if use_deferral && oc.best_type_prob < cap.tau_defer {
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
        section_markers,
        tokens: toks,
        candidates,
    }
}

/// Deterministic fast associative key projection from `OperationalDocument` (`d_key` dims).
fn project_fast_assoc_key(doc: &OperationalDocument, c: &OperationalCandidate, d_key: usize) -> Vec<f64> {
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
    let ts = c.tok_start as usize;
    let te = c.tok_end as usize;
    for offset in [ts.wrapping_sub(1), te] {
        if let Some(tok) = doc.tokens.get(offset) {
            if let Some(txt) = doc.text.get(tok.start_byte as usize..tok.end_byte as usize) {
                add(&mut k, fnv(0x44, txt.to_ascii_lowercase().as_bytes()), 0.22);
            }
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

#[inline]
fn disp_code(d: RecognitionDisposition) -> u64 {
    match d {
        RecognitionDisposition::NonEntity => 0,
        RecognitionDisposition::EntityOutOfOntology => 1,
        RecognitionDisposition::EntityTypeUnknown => 2,
        RecognitionDisposition::EntityTypeUnsupported => 3,
        RecognitionDisposition::EntityAdmissionUnresolved => 4,
        RecognitionDisposition::EntityTyped(cls) => 10 + cls.index() as u64,
    }
}

fn execute_fast_assoc_doc(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    d_key: usize,
    use_am4: bool,
    with_exact_hybrid: bool,
) -> (usize, u64, AssociativeMemoryLedger, usize) {
    let n = doc.candidates.len();
    let (_, regime_mod) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);
    let keys: Vec<Vec<f64>> = doc
        .candidates
        .iter()
        .map(|c| {
            if c.admitted_post_bc1 {
                project_fast_assoc_key(doc, c, d_key)
            } else {
                Vec::new()
            }
        })
        .collect();
    let mut reg_cfg = AssociativeConfig::new(d_key, 4);
    reg_cfg.zero_norm_policy = ZeroNormPolicy::SkipNoOp;
    let mut assoc = AssociativeRegister::new(reg_cfg).unwrap();

    for (ci, c) in doc.candidates.iter().enumerate() {
        if c.admitted_post_bc1 && c.q >= 0.24 {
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
                        if use_am4 {
                            if r_obs >= 0.50 {
                                let g = (cw * r_obs).clamp(0.0, 1.0);
                                let _ = assoc.erase_and_write_am4(
                                    &keys[ci],
                                    &v,
                                    g,
                                    WriteAuthorization::Authorized { gamma_t: g },
                                );
                            }
                        } else {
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
        }
    }

    let mut deltas = Vec::with_capacity(n);
    let mut exact_state_bytes = 0usize;
    if with_exact_hybrid {
        let mut erc = RegisterConfig::for_comparator(
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::OfflineSymmetric,
        );
        erc.acq_cfg = AcquisitionConfig::ALL;
        let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
        let mut exact = ExactWitnessRegister::new(erc);
        let (rels, _) = acquire_witness_relationships_fast(doc, &erc.acq_cfg, erc.min_witness_q, false);
        exact.load_relationships(&rels);
        for c in &doc.candidates {
            exact.write_frozen_witness(c);
        }
        exact_state_bytes = exact.memory_accounting().peak_allocated_bytes;

        let combiner = Am6ExactPlusAssociativeCombiner::new(Am6CombinationPolicy {
            layout: ResidualChannelLayout::TypesOnly4,
            residual_scale: 0.80,
            read_gate: 1.0,
            suppress_residual_on_exact_hit: true,
            max_residual_l2: Some(1.5),
        })
        .unwrap();

        for (ci, c) in doc.candidates.iter().enumerate() {
            let bundle = exact.read_eligible_witnesses(c);
            let ex_delta = compute_candidate_delta(c, &bundle, &sel_cfg, &regime_mod);
            if !bundle.witnesses.is_empty() || !c.admitted_post_bc1 || c.best_type_prob >= 0.68 {
                deltas.push(ex_delta);
            } else {
                let raw_y = assoc.read_normalized(&keys[ci]).unwrap_or_else(|_| vec![0.0; 4]);
                let mean_y = raw_y.iter().sum::<f64>() / 4.0;
                let yc: Vec<f64> = raw_y.iter().map(|&v| v - mean_y).collect();
                let mag = l2_norm(&yc);
                if mag <= 0.40 || mag <= 1e-12 {
                    deltas.push(ex_delta);
                } else {
                    let unit_yc: Vec<f64> = yc.iter().map(|&v| v / mag).collect();
                    let sig = ExactRegisterSignal {
                        exact_z_e: c.z_e,
                        exact_z_t: c.z_t,
                        exact_z_u: c.z_u,
                        exact_witness_hit: false,
                        exact_authority_weight: 0.0,
                    };
                    let comb = combiner.combine_logits(&sig, &unit_yc).unwrap();
                    let mut dz_t = [0.0f64; 4];
                    for k in 0..4 {
                        dz_t[k] = comb.applied_residual_6[1 + k];
                    }
                    deltas.push(CandidateCorrectionDelta {
                        cand_idx: ci,
                        g_entity: 0.5,
                        delta_z_e: 0.0,
                        delta_z_t: dz_t,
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
        exact.clear();
    } else {
        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1
                || c.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
                || (matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                    && (c.best_type_prob >= 0.68 || c.type_margin() >= 0.35))
            {
                deltas.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
                continue;
            }
            let raw_y = assoc.read_normalized(&keys[ci]).unwrap_or_else(|_| vec![0.0; 4]);
            let mean_y = raw_y.iter().sum::<f64>() / 4.0;
            let mut yc = [0.0f64; 4];
            for k in 0..4 {
                yc[k] = raw_y[k] - mean_y;
            }
            let mag = l2_norm(&yc);
            if mag <= 1e-12 {
                deltas.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
            } else {
                let mut dz = [0.0f64; 4];
                for k in 0..4 {
                    dz[k] = 2.5 * regime_mod.gain_scale * (yc[k] / mag);
                }
                deltas.push(CandidateCorrectionDelta {
                    cand_idx: ci,
                    g_entity: regime_mod.gain_scale,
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
    let mut fp = 0xcbf2_9ce4_8422_2325u64;
    let mut kept = 0usize;
    for p in &post {
        if matches!(
            p.post_disposition,
            RecognitionDisposition::EntityTyped(_)
                | RecognitionDisposition::EntityTypeUnknown
                | RecognitionDisposition::EntityOutOfOntology
        ) {
            kept += 1;
            fp ^= ((p.start_byte as u64) << 32) | (p.end_byte as u64);
            fp = fp.wrapping_mul(0x1000_0000_01b3);
            fp ^= disp_code(p.post_disposition);
            fp = fp.wrapping_mul(0x1000_0000_01b3);
        }
    }
    let ledger = AssociativeMemoryLedger::new(
        if with_exact_hybrid { "AM6" } else if use_am4 { "AM4" } else { "AM3" },
        d_key,
        4,
        PayloadEncoding::F32,
        (d_key + 4) * 8,
        128,
        exact_state_bytes,
        d_key * 8 + 32,
        64,
    );
    assoc.reset();
    (kept, fp, ledger, exact_state_bytes)
}

// ============================================================================

// ============================================================================
// 5. Phase C Targeted Stress Workloads (`WC_S1..WC_S5`) -> 24 Total Workloads
// ============================================================================

fn build_all_24_workloads(
    shortrun_path: &Path,
    dev_pop: &discovery_virus_wm_01d::corpus_synth::Population,
) -> Result<Vec<WorkloadSpec>, String> {
    let mut specs = build_all_19_workloads(shortrun_path, dev_pop)?;

    // 20. WC_S1_CAP_BOUNDARY_48_576: 54 repetitions of same named entity (> cap-48)
    {
        let mut s = String::new();
        for i in 0..54usize {
            writeln!(
                s,
                "Sentence {i:02}: Dr. Elena Vance briefed Meridian Labs on telemetry checkpoint {i}."
            )
            .unwrap();
        }
        let text_sha256 = sha256::digest_hex(s.as_bytes());
        specs.push(WorkloadSpec {
            name: "WC_S1_CAP_BOUNDARY_48_576".to_string(),
            category: "wm01c_cap_boundary_stress",
            text: s,
            text_sha256,
        });
    }

    // 21. WC_S2_REPEATED_MENTION_FANOUT: Dense multi-entity repetition stressing posting fanout
    {
        let chunk = concat!(
            "Director Marcus Chen announced Pacific Orbital Systems (POS) opened headquarters in Osaka.\n",
            "Inspectors from POS reviewed Project Aurora alongside Chen and Northbridge Bank.\n",
            "Earlier, POS partnered with Northbridge Bank to fund Aurora stations near Osaka.\n\n"
        );
        let text = repeat_to_bytes_exact(chunk, 48_000);
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: "WC_S2_REPEATED_MENTION_FANOUT".to_string(),
            category: "wm01c_repeated_fanout_stress",
            text,
            text_sha256,
        });
    }

    // 22. WC_S3_CONFLICTING_BINDINGS_COMPETING: Dense competing same-surface identities
    {
        let chunk = concat!(
            "Senator Jordan addressed the assembly in Geneva while Jordan signed trade treaties.\n",
            "Geologists mapped Jordan across arid basins near Amman.\n",
            "Columbia launched its flagship studio while Columbia flooded valley farmland.\n",
            "Washington met delegates before Washington approved maritime budgets.\n\n"
        );
        let text = repeat_to_bytes_exact(chunk, 40_000);
        let text_sha256 = sha256::digest_hex(text.as_bytes());
        specs.push(WorkloadSpec {
            name: "WC_S3_CONFLICTING_BINDINGS_COMPETING".to_string(),
            category: "wm01c_competing_bindings_stress",
            text,
            text_sha256,
        });
    }

    // 23. WC_S4_SPARSE_INTERVENTION_HIGH_CONF: 99% high-confidence targets testing AT2 early-exit
    {
        let mut s = String::new();
        for i in 0..160usize {
            writeln!(
                s,
                "Record {i:03}: President Barack Obama and Angela Merkel visited London, Paris, and Berlin for United Nations summits."
            )
            .unwrap();
        }
        s.push_str("\nLater, Vance signed the brief.\n");
        let text_sha256 = sha256::digest_hex(s.as_bytes());
        specs.push(WorkloadSpec {
            name: "WC_S4_SPARSE_INTERVENTION_HIGH_CONF".to_string(),
            category: "wm01c_sparse_at2_stress",
            text: s,
            text_sha256,
        });
    }

    // 24. WC_S5_STRICT_CAUSAL_PREFIX_STREAM: Multi-section causal streaming document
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
        let text_sha256 = sha256::digest_hex(s.as_bytes());
        specs.push(WorkloadSpec {
            name: "WC_S5_STRICT_CAUSAL_PREFIX_STREAM".to_string(),
            category: "wm01c_causal_stream_stress",
            text: s,
            text_sha256,
        });
    }

    Ok(specs)
}

// ============================================================================
// 6. Phase C Benchmark Arms (`10` Arms: Base, Phase B Ref, C1 Zero-Copy, C3 AT7, C5 AM3/AM4)
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum BenchArm {
    RvE2Dr0Base,
    RvE3Dr0Base,
    PbFastE3Dr7Offline,
    C1Dd3Cap3At1At2Offline,
    C1Dd3Cap3At1At2Causal,
    C1Dd2Aq0At1At2Offline,
    C1Dd4Aq027At1At2Offline,
    C3At7CompositeOffline,
    C5Am3D128F32Offline,
    C5Am4D512F32Offline,
}

impl BenchArm {
    const ALL: [Self; 10] = [
        Self::RvE2Dr0Base,
        Self::RvE3Dr0Base,
        Self::PbFastE3Dr7Offline,
        Self::C1Dd3Cap3At1At2Offline,
        Self::C1Dd3Cap3At1At2Causal,
        Self::C1Dd2Aq0At1At2Offline,
        Self::C1Dd4Aq027At1At2Offline,
        Self::C3At7CompositeOffline,
        Self::C5Am3D128F32Offline,
        Self::C5Am4D512F32Offline,
    ];

    fn as_str(self) -> &'static str {
        match self {
            Self::RvE2Dr0Base => "RV_E2_DR0_BASE",
            Self::RvE3Dr0Base => "RV_E3_DR0_BASE",
            Self::PbFastE3Dr7Offline => "PB_FAST_E3_DR7_OFFLINE",
            Self::C1Dd3Cap3At1At2Offline => "C1_DD3_CAP3_AT1_AT2_OFFLINE",
            Self::C1Dd3Cap3At1At2Causal => "C1_DD3_CAP3_AT1_AT2_CAUSAL",
            Self::C1Dd2Aq0At1At2Offline => "C1_DD2_AQ0_AT1_AT2_OFFLINE",
            Self::C1Dd4Aq027At1At2Offline => "C1_DD4_AQ027_AT1_AT2_OFFLINE",
            Self::C3At7CompositeOffline => "C3_AT7_COMPOSITE_OFFLINE",
            Self::C5Am3D128F32Offline => "C5_AM3_D128_F32_OFFLINE",
            Self::C5Am4D512F32Offline => "C5_AM4_D512_F32_OFFLINE",
        }
    }

    fn family(self) -> &'static str {
        match self {
            Self::RvE2Dr0Base | Self::RvE3Dr0Base => "frozen_base",
            Self::PbFastE3Dr7Offline => "phase_b_eager_reference",
            Self::C1Dd3Cap3At1At2Offline | Self::C1Dd3Cap3At1At2Causal => "c1_zero_copy_exact_parity",
            Self::C1Dd2Aq0At1At2Offline | Self::C1Dd4Aq027At1At2Offline => "c1_zero_copy_narrow_policy",
            Self::C3At7CompositeOffline => "c3_attention_controller_4gate",
            Self::C5Am3D128F32Offline | Self::C5Am4D512F32Offline => "c5_associative_pareto",
        }
    }
}

#[derive(Clone, Debug, Default)]
struct ArmRunOut {
    candidates: usize,
    kept_outputs: usize,
    fingerprint_u64: u64,
    retained_bytes: usize,
}

fn fingerprint_post_cands(post: &[discovery_virus_wm_01d::eligibility::PostCorrectionCandidate]) -> (usize, u64) {
    let mut kept = 0usize;
    let mut fp = 0xcbf2_9ce4_8422_2325u64;
    for p in post {
        if matches!(
            p.post_disposition,
            RecognitionDisposition::EntityTyped(_)
                | RecognitionDisposition::EntityTypeUnknown
                | RecognitionDisposition::EntityOutOfOntology
        ) {
            kept += 1;
            fp ^= ((p.start_byte as u64) << 32) | (p.end_byte as u64);
            fp = fp.wrapping_mul(0x1000_0000_01b3);
            fp ^= disp_code(p.post_disposition);
            fp = fp.wrapping_mul(0x1000_0000_01b3);
        }
    }
    (kept, fp)
}

fn fingerprint_compact_decisions(post: &[CompactPostDecision]) -> (usize, u64) {
    let mut kept = 0usize;
    let mut fp = 0xcbf2_9ce4_8422_2325u64;
    for p in post {
        if matches!(
            p.post_disposition,
            RecognitionDisposition::EntityTyped(_)
                | RecognitionDisposition::EntityTypeUnknown
                | RecognitionDisposition::EntityOutOfOntology
        ) {
            kept += 1;
            fp ^= ((p.start_byte as u64) << 32) | (p.end_byte as u64);
            fp = fp.wrapping_mul(0x1000_0000_01b3);
            fp ^= disp_code(p.post_disposition);
            fp = fp.wrapping_mul(0x1000_0000_01b3);
        }
    }
    (kept, fp)
}

struct ArmRuntime<'a> {
    sys: &'a RidgeSystem,
    cap: &'a ComposedCapsule,
    eng_perns: ExactRecognitionEngine,
    eng_dense: ExactRecognitionEngine,
    arena: DemandScratchArena,
    cfg_dd3_off: DemandConfig,
    cfg_dd3_cau: DemandConfig,
    cfg_dd2_off: DemandConfig,
    cfg_dd4_off: DemandConfig,
    cfg_at7_off: AttentionControllerConfig,
}

impl<'a> ArmRuntime<'a> {
    fn new(
        sys: &'a RidgeSystem,
        cap: &'a ComposedCapsule,
        univ: &'a discovery_virus_wm_01d::head_abi::HeadSpecificUniverse,
    ) -> Self {
        let c4_f2 = C4ResidualConfig {
            enable_f1_appositive_intro: false,
            enable_f2_narrow_structural_head_alias: true,
        };
        Self {
            sys,
            cap,
            eng_perns: ExactRecognitionEngine::new(univ, LookupBackend::PerNamespaceOpenAddr),
            eng_dense: ExactRecognitionEngine::new(univ, LookupBackend::DenseHybrid),
            arena: DemandScratchArena::new(),
            cfg_dd3_off: DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric),
            cfg_dd3_cau: DemandConfig::dd3_cap3_exact(ExecutionMode::CausalPrefixOnly),
            cfg_dd2_off: DemandConfig::dd2_exact_surface(ExecutionMode::OfflineSymmetric),
            cfg_dd4_off: DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric),
            cfg_at7_off: AttentionControllerConfig::at7_composite(
                ExecutionMode::OfflineSymmetric,
                RegimeGateCell::RgC2,
                c4_f2,
            ),
        }
    }

    fn execute_demand_zero_copy(&mut self, doc_id: &str, text: &str, cfg: DemandConfig) -> ArmRunOut {
        let mut ledger = AttentionExpenditureLedger::default();
        let ws = extract_borrowed_from_engine(
            doc_id,
            text,
            None,
            None,
            self.sys,
            self.cap,
            &self.eng_dense.tables,
            true,
            &mut self.eng_dense.frontend,
            &mut self.eng_dense.ctx_scratch,
            &mut self.eng_dense.scratch,
            &mut self.arena,
        )
        .unwrap();
        let cands = ws.total_p6_candidates;
        let raw_src = if cfg.cap_policy == CapPolicy::BoundedCap1 {
            match ws.raw_spans {
                Some(s) => RawSpanCountsSource::CandidateSpans(s),
                None => RawSpanCountsSource::None,
            }
        } else {
            RawSpanCountsSource::None
        };
        let _ = execute_demand_prepared(
            &ws,
            self.cap,
            true,
            &cfg,
            raw_src,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut self.arena,
            &mut ledger,
        )
        .unwrap();
        let (kept, fp) = fingerprint_compact_decisions(&self.arena.decisions);
        let retained = ledger.peak_arena_bytes;
        self.arena.reset();
        std::hint::black_box(fp);
        ArmRunOut {
            candidates: cands as usize,
            kept_outputs: kept,
            fingerprint_u64: fp,
            retained_bytes: retained,
        }
    }

    fn execute_once(&mut self, arm: BenchArm, doc_id: &str, text: &str) -> ArmRunOut {
        match arm {
            BenchArm::RvE2Dr0Base => {
                let out = self.eng_perns.execute_operational(text, self.sys, self.cap, true, 10_000.0);
                std::hint::black_box(out.fingerprint_u64);
                ArmRunOut {
                    candidates: out.n_candidates,
                    kept_outputs: out.spans.len(),
                    fingerprint_u64: out.fingerprint_u64,
                    retained_bytes: 0,
                }
            }
            BenchArm::RvE3Dr0Base => {
                let out = self.eng_dense.execute_operational(text, self.sys, self.cap, true, 10_000.0);
                std::hint::black_box(out.fingerprint_u64);
                ArmRunOut {
                    candidates: out.n_candidates,
                    kept_outputs: out.spans.len(),
                    fingerprint_u64: out.fingerprint_u64,
                    retained_bytes: 0,
                }
            }
            BenchArm::PbFastE3Dr7Offline => {
                let doc = build_fast_operational_doc(
                    doc_id,
                    text,
                    self.sys,
                    self.cap,
                    &self.eng_dense.tables,
                    true,
                    &mut self.eng_dense.frontend,
                    &mut self.eng_dense.ctx_scratch,
                    &mut self.eng_dense.scratch,
                );
                let cands = doc.candidates.len();
                let reg_cfg = RegisterConfig::for_comparator(
                    RegisterComparator::Dr7BoundedMultiWitness,
                    ExecutionMode::OfflineSymmetric,
                );
                let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
                let out = execute_document_lifecycle_fast(
                    &doc,
                    self.cap,
                    true,
                    reg_cfg,
                    sel_cfg,
                    RegimePolicy::Rg3ContinuousRegimeModulated,
                    PINNED_DVRVGEN2_GENERATION_ID,
                    PINNED_DVRVGEN2_SHA256,
                )
                .unwrap();
                let (kept, fp) = fingerprint_post_cands(&out.post_candidates);
                std::hint::black_box(fp);
                ArmRunOut {
                    candidates: cands as usize,
                    kept_outputs: kept,
                    fingerprint_u64: fp,
                    retained_bytes: out.receipt.peak_accounting.peak_allocated_bytes,
                }
            }
            BenchArm::C1Dd3Cap3At1At2Offline => {
                let cfg = self.cfg_dd3_off.clone();
                self.execute_demand_zero_copy(doc_id, text, cfg)
            }
            BenchArm::C1Dd3Cap3At1At2Causal => {
                let cfg = self.cfg_dd3_cau.clone();
                self.execute_demand_zero_copy(doc_id, text, cfg)
            }
            BenchArm::C1Dd2Aq0At1At2Offline => {
                let cfg = self.cfg_dd2_off.clone();
                self.execute_demand_zero_copy(doc_id, text, cfg)
            }
            BenchArm::C1Dd4Aq027At1At2Offline => {
                let cfg = self.cfg_dd4_off.clone();
                self.execute_demand_zero_copy(doc_id, text, cfg)
            }
            BenchArm::C3At7CompositeOffline => {
                let doc = build_fast_operational_doc(
                    doc_id,
                    text,
                    self.sys,
                    self.cap,
                    &self.eng_dense.tables,
                    true,
                    &mut self.eng_dense.frontend,
                    &mut self.eng_dense.ctx_scratch,
                    &mut self.eng_dense.scratch,
                );
                let cands = doc.candidates.len();
                let out = execute_attention_controller(
                    &doc,
                    self.cap,
                    true,
                    &self.cfg_at7_off,
                    PINNED_DVRVGEN2_GENERATION_ID,
                    PINNED_DVRVGEN2_SHA256,
                )
                .unwrap();
                let (kept, fp) = fingerprint_post_cands(&out.post_candidates);
                std::hint::black_box(fp);
                ArmRunOut {
                    candidates: cands as usize,
                    kept_outputs: kept,
                    fingerprint_u64: fp,
                    retained_bytes: out.trace.max_peak_bytes,
                }
            }
            BenchArm::C5Am3D128F32Offline | BenchArm::C5Am4D512F32Offline => {
                let doc = build_fast_operational_doc(
                    doc_id,
                    text,
                    self.sys,
                    self.cap,
                    &self.eng_dense.tables,
                    true,
                    &mut self.eng_dense.frontend,
                    &mut self.eng_dense.ctx_scratch,
                    &mut self.eng_dense.scratch,
                );
                let cands = doc.candidates.len();
                let (dk, use_am4) = match arm {
                    BenchArm::C5Am3D128F32Offline => (128, false),
                    _ => (512, true),
                };
                let (kept, fp, ledger, _) = execute_fast_assoc_doc(&doc, self.cap, dk, use_am4, false);
                std::hint::black_box(fp);
                ArmRunOut {
                    candidates: cands as usize,
                    kept_outputs: kept,
                    fingerprint_u64: fp,
                    retained_bytes: ledger.total_bytes(),
                }
            }
        }
    }
}

fn next_u64(state: &mut u64) -> u64 {
    let mut x = *state;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *state = x;
    x
}

fn shuffle<T>(slice: &mut [T], state: &mut u64) {
    for i in (1..slice.len()).rev() {
        let j = (next_u64(state) as usize) % (i + 1);
        slice.swap(i, j);
    }
}

fn pct_sorted(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = (((sorted.len() - 1) as f64) * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn pct_sorted_u32(sorted: &[u32], p: f64) -> u32 {
    if sorted.is_empty() {
        return 0;
    }
    let idx = (((sorted.len() - 1) as f64) * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn mean_slice(xs: &[f64]) -> f64 {
    if xs.is_empty() {
        0.0
    } else {
        xs.iter().sum::<f64>() / (xs.len() as f64)
    }
}

#[derive(Clone, Debug)]
struct SubStageProfileRow {
    workload: String,
    bytes: usize,
    candidates: usize,
    base_e3_ms: f64,
    fastdoc_delta_ms: f64,
    index_build_ms: f64,
    lazy_acq_read_ms: f64,
    elig_finalize_ms: f64,
    reset_ms: f64,
    fastdoc_plus_reset_ms: f64,
    total_e2e_ms: f64,
    at2_exits: u64,
    at1_exits: u64,
    lookup_attempts: u64,
    postings_examined: u64,
    rels_derived: u64,
    fanout_p50: u32,
    fanout_p95: u32,
    fanout_p99: u32,
    fanout_max: u32,
    peak_arena_bytes: usize,
    cands_per_sec: f64,
}

fn run_bench_child(seed: u64, shortrun_path: &Path) -> Result<(), String> {
    let t_start = Instant::now();
    let cpu_before = sample_cpu_busy_pct_window(600);

    let gen_bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH)
        .map_err(|e| format!("failed reading DVRVGEN2: {e}"))?;
    let gen_v2 = PortableRendezvousGenV2::from_dvrvgen2_bytes(&gen_bytes).map_err(|e| e.to_string())?;
    let (univ, cap) = gen_v2.to_dv7_universe_and_capsule();
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let workloads = build_all_24_workloads(shortrun_path, &dev_pop)?;
    let mut rt = ArmRuntime::new(&sys, &cap, &univ);

    let mut rng = seed ^ 0x9e37_79b9_7f4a_7c15;
    let mut cells_json = Vec::new();
    for wl in &workloads {
        let mut arm_samples: BTreeMap<&'static str, Vec<f64>> = BTreeMap::new();
        for &arm in &BenchArm::ALL {
            arm_samples.insert(arm.as_str(), Vec::with_capacity(30));
        }

        for _w in 0..5 {
            let mut order = BenchArm::ALL;
            shuffle(&mut order, &mut rng);
            for arm in order {
                let _ = rt.execute_once(arm, &wl.name, &wl.text);
            }
        }

        let mut last_out: BTreeMap<&'static str, ArmRunOut> = BTreeMap::new();
        for _r in 0..30 {
            let mut order = BenchArm::ALL;
            shuffle(&mut order, &mut rng);
            for arm in order {
                let t0 = Instant::now();
                let out = rt.execute_once(arm, &wl.name, &wl.text);
                let ms = t0.elapsed().as_secs_f64() * 1000.0;
                arm_samples.get_mut(arm.as_str()).unwrap().push(ms);
                last_out.insert(arm.as_str(), out);
            }
        }

        for &arm in &BenchArm::ALL {
            let samples = arm_samples.remove(arm.as_str()).unwrap();
            let lo = last_out.get(arm.as_str()).cloned().unwrap_or_default();
            cells_json.push(
                Json::obj()
                    .put("workload", wl.name.clone())
                    .put("category", wl.category)
                    .put("arm", arm.as_str())
                    .put("family", arm.family())
                    .put("candidates", lo.candidates)
                    .put("kept_outputs", lo.kept_outputs)
                    .put("fingerprint_u64", lo.fingerprint_u64.to_string())
                    .put("retained_bytes", lo.retained_bytes)
                    .put("samples_ms", Json::Arr(samples.into_iter().map(Json::from).collect())),
            );
        }
    }

    let cpu_after = sample_cpu_busy_pct_window(600);
    let cpu_busy_pct = 0.5 * (cpu_before + cpu_after);
    let peak_ws = current_peak_ws_bytes();

    let out_obj = Json::obj()
        .put("schema", "wm01c.c6-bench-child/v1")
        .put("seed", seed as i64)
        .put("cpu_before_pct", cpu_before)
        .put("cpu_after_pct", cpu_after)
        .put("cpu_busy_pct", cpu_busy_pct)
        .put("quiet_isolated", cpu_busy_pct <= 15.0)
        .put("peak_ws_bytes", peak_ws)
        .put("elapsed_ms", t_start.elapsed().as_secs_f64() * 1000.0)
        .put("cells", Json::Arr(cells_json));

    let tmp_dir = PathBuf::from(r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01D\benchmarks");
    fs::create_dir_all(&tmp_dir).map_err(|e| format!("mkdir failed: {e}"))?;
    let out_path = tmp_dir.join(format!("d0_child_seed_{seed}.json"));
    fs::write(&out_path, out_obj.pretty())
        .map_err(|e| format!("write child json failed: {e}"))?;
    println!(
        "CHILD_DONE seed={} cpu_busy_pct={:.3} quiet={} peak_ws={} elapsed_ms={:.1}",
        seed,
        cpu_busy_pct,
        cpu_busy_pct <= 15.0,
        peak_ws,
        t_start.elapsed().as_secs_f64() * 1000.0
    );
    Ok(())
}

fn parse_f64_array(v: &Json) -> Vec<f64> {
    match v {
        Json::Arr(xs) => xs.iter().filter_map(|x| x.as_f64()).collect(),
        _ => Vec::new(),
    }
}

fn get_str_field<'a>(obj: &'a Json, key: &str) -> &'a str {
    if let Json::Obj(map) = obj {
        for (k, v) in map {
            if k == key {
                if let Json::Str(s) = v {
                    return s.as_str();
                }
            }
        }
    }
    ""
}

fn get_num_field(obj: &Json, key: &str) -> f64 {
    if let Json::Obj(map) = obj {
        for (k, v) in map {
            if k == key {
                if let Some(n) = v.as_f64() {
                    return n;
                }
            }
        }
    }
    0.0
}

fn get_field<'a>(obj: &'a Json, key: &str) -> Option<&'a Json> {
    if let Json::Obj(map) = obj {
        for (k, v) in map {
            if k == key {
                return Some(v);
            }
        }
    }
    None
}

fn parse_simple_json(s: &str) -> Result<Json, String> {
    let bytes = s.as_bytes();
    let mut pos = 0usize;
    let val = parse_val(s, bytes, &mut pos)?;
    Ok(val)
}

fn skip_ws(b: &[u8], pos: &mut usize) {
    while *pos < b.len() && matches!(b[*pos], b' ' | b'\t' | b'\r' | b'\n') {
        *pos += 1;
    }
}

fn parse_str(b: &[u8], pos: &mut usize) -> Result<String, String> {
    if b.get(*pos) != Some(&b'"') {
        return Err(format!("expected quote at {}", *pos));
    }
    *pos += 1;
    let mut out = String::new();
    while *pos < b.len() {
        let c = b[*pos];
        if c == b'"' {
            *pos += 1;
            return Ok(out);
        }
        if c == b'\\' {
            *pos += 1;
            let esc = *b.get(*pos).ok_or("eof in escape")?;
            match esc {
                b'"' => out.push('"'),
                b'\\' => out.push('\\'),
                b'/' => out.push('/'),
                b'n' => out.push('\n'),
                b'r' => out.push('\r'),
                b't' => out.push('\t'),
                _ => out.push(esc as char),
            }
            *pos += 1;
        } else {
            let start = *pos;
            while *pos < b.len() && b[*pos] != b'"' && b[*pos] != b'\\' {
                *pos += 1;
            }
            out.push_str(std::str::from_utf8(&b[start..*pos]).map_err(|e| e.to_string())?);
        }
    }
    Err("unterminated string".to_string())
}

fn parse_val(s: &str, b: &[u8], pos: &mut usize) -> Result<Json, String> {
    skip_ws(b, pos);
    match b.get(*pos).copied() {
        Some(b'{') => {
            *pos += 1;
            let mut entries = Vec::new();
            skip_ws(b, pos);
            if b.get(*pos) == Some(&b'}') {
                *pos += 1;
                return Ok(Json::Obj(entries));
            }
            loop {
                skip_ws(b, pos);
                let k = parse_str(b, pos)?;
                skip_ws(b, pos);
                if b.get(*pos) != Some(&b':') {
                    return Err(format!("expected : at {}", *pos));
                }
                *pos += 1;
                let v = parse_val(s, b, pos)?;
                entries.push((k, v));
                skip_ws(b, pos);
                if b.get(*pos) == Some(&b',') {
                    *pos += 1;
                } else if b.get(*pos) == Some(&b'}') {
                    *pos += 1;
                    break;
                } else {
                    return Err(format!("expected , or }} at {}", *pos));
                }
            }
            Ok(Json::Obj(entries))
        }
        Some(b'[') => {
            *pos += 1;
            let mut arr = Vec::new();
            skip_ws(b, pos);
            if b.get(*pos) == Some(&b']') {
                *pos += 1;
                return Ok(Json::Arr(arr));
            }
            loop {
                arr.push(parse_val(s, b, pos)?);
                skip_ws(b, pos);
                if b.get(*pos) == Some(&b',') {
                    *pos += 1;
                } else if b.get(*pos) == Some(&b']') {
                    *pos += 1;
                    break;
                } else {
                    return Err(format!("expected , or ] at {}", *pos));
                }
            }
            Ok(Json::Arr(arr))
        }
        Some(b'"') => Ok(Json::Str(parse_str(b, pos)?)),
        Some(b't') => {
            *pos += 4;
            Ok(Json::Bool(true))
        }
        Some(b'f') => {
            *pos += 5;
            Ok(Json::Bool(false))
        }
        Some(b'n') => {
            *pos += 4;
            Ok(Json::Null)
        }
        Some(_) => {
            let start = *pos;
            while *pos < b.len()
                && matches!(
                    b[*pos],
                    b'0'..=b'9' | b'-' | b'+' | b'.' | b'e' | b'E'
                )
            {
                *pos += 1;
            }
            let num: f64 = s[start..*pos].parse().map_err(|e| format!("num parse: {e}"))?;
            Ok(Json::Float(num))
        }
        None => Err("unexpected eof".to_string()),
    }
}

fn run_coordinator(shortrun_path: &Path) -> Result<(), String> {
    let t_all = Instant::now();
    let repo_root = PathBuf::from(
        r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01",
    );
    let bank_bench = PathBuf::from(r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01D\benchmarks");
    fs::create_dir_all(&bank_bench).map_err(|e| format!("mkdir failed: {e}"))?;

    let gen_bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH)
        .map_err(|e| format!("failed reading DVRVGEN2: {e}"))?;
    let gen_v2 = PortableRendezvousGenV2::from_dvrvgen2_bytes(&gen_bytes).map_err(|e| e.to_string())?;
    let (univ, cap) = gen_v2.to_dv7_universe_and_capsule();
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let workloads = build_all_24_workloads(shortrun_path, &dev_pop)?;

    let wl_manifest = Json::obj()
        .put("schema", "wm01c.benchmark-workload-manifest/v1")
        .put("campaign", "discovery-virus-wm-01d-learning-to-exercise-experience-v01")
        .put("frozen_generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("frozen_generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put("total_workloads", workloads.len())
        .put("inherited_phase_b_workloads", 19usize)
        .put("phase_c_stress_workloads", 5usize)
        .put("arms", Json::Arr(BenchArm::ALL.iter().map(|a| Json::from(a.as_str())).collect()))
        .put("child_processes", 3usize)
        .put("warmup_reps_per_process", 5usize)
        .put("measured_reps_per_process", 30usize)
        .put("total_obs_per_cell", 90usize)
        .put(
            "workloads",
            Json::Arr(
                workloads
                    .iter()
                    .map(|w| {
                        Json::obj()
                            .put("name", w.name.clone())
                            .put("category", w.category)
                            .put("bytes", w.text.len())
                            .put("sha256", w.text_sha256.clone())
                    })
                    .collect(),
            ),
        );
    let mf_str = wl_manifest.pretty();
    let mf_path = repo_root.join("manifests").join("D0-BENCHMARK-WORKLOAD-MANIFEST.json");
    fs::write(&mf_path, &mf_str).map_err(|e| format!("write manifest failed: {e}"))?;
    let mf_sha = sha256::digest_hex(mf_str.as_bytes());
    run_d0_reconciliation_and_parity(shortrun_path, &sys, &cap, &univ, &mf_sha)?;
    println!(
        "[C6] Manifest written ({} B, sha256 {}); running 24/24 parity & spawning 3 child processes...",
        mf_str.len(),
        sha256::digest_hex(mf_str.as_bytes())
    );

    let mut rt_check = ArmRuntime::new(&sys, &cap, &univ);
    let mut parity_rows = Vec::new();
    let mut all_parity_ok = true;
    for wl in &workloads {
        let r_e2 = rt_check.execute_once(BenchArm::RvE2Dr0Base, &wl.name, &wl.text);
        let r_e3 = rt_check.execute_once(BenchArm::RvE3Dr0Base, &wl.name, &wl.text);
        let r_pb_off = rt_check.execute_once(BenchArm::PbFastE3Dr7Offline, &wl.name, &wl.text);
        let r_c1_off = rt_check.execute_once(BenchArm::C1Dd3Cap3At1At2Offline, &wl.name, &wl.text);

        let doc_cau = build_fast_operational_doc(
            &wl.name,
            &wl.text,
            &sys,
            &cap,
            &rt_check.eng_dense.tables,
            true,
            &mut rt_check.eng_dense.frontend,
            &mut rt_check.eng_dense.ctx_scratch,
            &mut rt_check.eng_dense.scratch,
        );
        let pb_cau_out = execute_document_lifecycle_fast(
            &doc_cau,
            &cap,
            true,
            RegisterConfig::for_comparator(
                RegisterComparator::Dr7BoundedMultiWitness,
                ExecutionMode::CausalPrefixOnly,
            ),
            EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .unwrap();
        let (pb_cau_kept, pb_cau_fp) = fingerprint_post_cands(&pb_cau_out.post_candidates);
        let r_c1_cau = rt_check.execute_once(BenchArm::C1Dd3Cap3At1At2Causal, &wl.name, &wl.text);

        let base_ok = r_e2.kept_outputs == r_e3.kept_outputs && r_e2.fingerprint_u64 == r_e3.fingerprint_u64;
        let off_ok = r_pb_off.kept_outputs == r_c1_off.kept_outputs && r_pb_off.fingerprint_u64 == r_c1_off.fingerprint_u64;
        let cau_ok = pb_cau_kept == r_c1_cau.kept_outputs && pb_cau_fp == r_c1_cau.fingerprint_u64;
        if !(base_ok && off_ok && cau_ok) {
            all_parity_ok = false;
            eprintln!(
                "[C6] PARITY MISMATCH on {}: base={} off={} cau={}",
                wl.name, base_ok, off_ok, cau_ok
            );
        }
        parity_rows.push(
            Json::obj()
                .put("workload", wl.name.clone())
                .put("candidates", r_e3.candidates)
                .put("base_outputs", r_e3.kept_outputs)
                .put("dr7_offline_outputs", r_c1_off.kept_outputs)
                .put("dr7_causal_outputs", r_c1_cau.kept_outputs)
                .put("base_e2_e3_exact_parity", base_ok)
                .put("c1_dd3_vs_pb_offline_exact_parity", off_ok)
                .put("c1_dd3_vs_pb_causal_exact_parity", cau_ok),
        );
    }
    if !all_parity_ok {
        return Err("C6 exact parity check failed on one or more workloads!".to_string());
    }
    println!("[C6] Exact parity verified 24/24 workloads (E2==E3, C1_DD3==PB Offline & Causal)!");

    let exe = std::env::current_exe().map_err(|e| format!("current_exe: {e}"))?;
    let seeds = [101u64, 202u64, 303u64];
    let mut child_jsons = Vec::new();
    let mut child_attempts_json = Vec::new();
    let mut cpu_samples = Vec::new();

    for &seed in &seeds {
        let mut best_json: Option<Json> = None;
        let mut best_cpu = 100.0f64;
        for attempt in 1..=2usize {
            let status = Command::new(&exe)
                .arg("--child")
                .arg(seed.to_string())
                .status()
                .map_err(|e| format!("spawn child failed: {e}"))?;
            if !status.success() {
                return Err(format!("child seed={seed} exited with {status}"));
            }
            let cpath = bank_bench.join(format!("d0_child_seed_{seed}.json"));
            let cstr = fs::read_to_string(&cpath).map_err(|e| format!("read child json: {e}"))?;
            let cj = parse_simple_json(&cstr)?;
            let cpu = get_num_field(&cj, "cpu_busy_pct");
            let elapsed = get_num_field(&cj, "elapsed_ms");
            let quiet = cpu <= 15.0;
            println!(
                "  [C6] seed={} attempt={} cpu={:.1}% elapsed={:.0}ms quiet={}",
                seed, attempt, cpu, elapsed, quiet
            );
            child_attempts_json.push(
                Json::obj()
                    .put("seed", seed as i64)
                    .put("attempt", attempt)
                    .put("cpu_busy_pct", cpu)
                    .put("quiet_isolated", quiet)
                    .put("elapsed_ms", elapsed),
            );
            if cpu < best_cpu {
                best_cpu = cpu;
                best_json = Some(cj);
            }
            if quiet {
                break;
            }
            if attempt == 1 {
                let probe = sample_cpu_busy_pct_window(1200);
                if probe > 35.0 {
                    println!(
                        "  [C6] seed={}: sustained desktop host load ({:.1}% > 35%); retaining provisional attempt cleanly per Section 20.4",
                        seed, probe
                    );
                    break;
                }
            }
        }
        cpu_samples.push(best_cpu);
        child_jsons.push(best_json.unwrap());
    }

    let mut cpu_sorted = cpu_samples.clone();
    cpu_sorted.sort_by(|a, b| a.total_cmp(b));
    let median_cpu = pct_sorted(&cpu_sorted, 0.5);
    let isolation_status = if median_cpu <= 15.0 {
        "QUIET_HOST_ISOLATED"
    } else {
        "PROVISIONAL_PARTIAL_ISOLATION"
    };

    struct CellAgg {
        category: String,
        candidates: usize,
        kept_outputs: usize,
        retained_bytes: usize,
        samples: Vec<f64>,
    }
    let mut agg: BTreeMap<(String, String), CellAgg> = BTreeMap::new();
    for cj in &child_jsons {
        if let Some(Json::Arr(cells)) = get_field(cj, "cells") {
            for c in cells {
                let wl = get_str_field(c, "workload").to_string();
                let arm = get_str_field(c, "arm").to_string();
                let cat = get_str_field(c, "category").to_string();
                let cands = get_num_field(c, "candidates") as usize;
                let kept = get_num_field(c, "kept_outputs") as usize;
                let ret = get_num_field(c, "retained_bytes") as usize;
                let samps = get_field(c, "samples_ms").map(parse_f64_array).unwrap_or_default();
                let ent = agg.entry((wl, arm)).or_insert(CellAgg {
                    category: cat,
                    candidates: cands as usize,
                    kept_outputs: kept,
                    retained_bytes: ret,
                    samples: Vec::with_capacity(90),
                });
                ent.samples.extend(samps);
                ent.retained_bytes = ent.retained_bytes.max(ret);
            }
        }
    }

    let mut alloc_rt = ArmRuntime::new(&sys, &cap, &univ);
    if let Some(w1) = workloads.iter().find(|w| w.name == "W1_shortrun") {
        for &arm in &BenchArm::ALL {
            let _ = alloc_rt.execute_once(arm, &w1.name, &w1.text);
        }
    }
    let mut per_cell_allocs: BTreeMap<(String, String), (AllocStats, usize, usize)> = BTreeMap::new();
    for wl in &workloads {
        for &arm in &BenchArm::ALL {
            let _ = alloc_rt.execute_once(arm, &wl.name, &wl.text);
            let (out, astat) = measure_alloc_and_drop(|| alloc_rt.execute_once(arm, &wl.name, &wl.text));
            let ws_now = current_peak_ws_bytes();
            per_cell_allocs.insert((wl.name.clone(), arm.as_str().to_string()), (astat, out.retained_bytes, ws_now));
        }
    }

    let mut sub_rows = Vec::new();
    let mut prof_eng = ExactRecognitionEngine::new(&univ, LookupBackend::DenseHybrid);
    let mut prof_arena = DemandScratchArena::new();
    let dd3_cfg = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    for wl in workloads.iter().filter(|w| {
        matches!(
            w.name.as_str(),
            "W1_shortrun"
                | "W10_nested_overlap_stress"
                | "NL_GUM_NEWS"
                | "NL_LITBANK_NESTED"
                | "WM_S1_DENSE_REPEATED_ENTITIES"
                | "WC_S1_CAP_BOUNDARY_48_576"
                | "WC_S2_REPEATED_MENTION_FANOUT"
                | "WC_S3_CONFLICTING_BINDINGS_COMPETING"
                | "WC_S4_SPARSE_INTERVENTION_HIGH_CONF"
                | "WC_S5_STRICT_CAUSAL_PREFIX_STREAM"
        )
    }) {
        for _ in 0..3 {
            let _ = profile_single_doc_demand(&wl.name, &wl.text, &sys, &cap, &mut prof_eng, &dd3_cfg, &mut prof_arena).unwrap();
        }
        let mut base_v = Vec::new();
        let mut fd_v = Vec::new();
        let mut idx_v = Vec::new();
        let mut acq_v = Vec::new();
        let mut elg_v = Vec::new();
        let mut rst_v = Vec::new();
        let mut fdr_v = Vec::new();
        let mut tot_v = Vec::new();
        let mut last_led = AttentionExpenditureLedger::default();
        let mut last_cands = 0usize;
        for _ in 0..15 {
            let (tm, led, cands) = profile_single_doc_demand(
                &wl.name,
                &wl.text,
                &sys,
                &cap,
                &mut prof_eng,
                &dd3_cfg,
                &mut prof_arena,
            )
            .unwrap();
            base_v.push(tm.base_e3_ms);
            fd_v.push(tm.fastdoc_delta_ms);
            idx_v.push(tm.index_build_ms);
            acq_v.push(tm.lazy_acq_read_ms);
            elg_v.push(tm.elig_finalize_ms);
            rst_v.push(tm.reset_ms);
            fdr_v.push(tm.fastdoc_plus_reset_ms);
            tot_v.push(tm.total_end_to_end_ms);
            last_led = led;
            last_cands = cands;
        }
        for v in [&mut base_v, &mut fd_v, &mut idx_v, &mut acq_v, &mut elg_v, &mut rst_v, &mut fdr_v, &mut tot_v] {
            v.sort_by(|a, b| a.total_cmp(b));
        }
        let mut fsamp = last_led.fanout_samples.clone();
        fsamp.sort_unstable();
        let tot_p50 = pct_sorted(&tot_v, 0.5);
        sub_rows.push(SubStageProfileRow {
            workload: wl.name.clone(),
            bytes: wl.text.len(),
            candidates: last_cands,
            base_e3_ms: pct_sorted(&base_v, 0.5),
            fastdoc_delta_ms: pct_sorted(&fd_v, 0.5),
            index_build_ms: pct_sorted(&idx_v, 0.5),
            lazy_acq_read_ms: pct_sorted(&acq_v, 0.5),
            elig_finalize_ms: pct_sorted(&elg_v, 0.5),
            reset_ms: pct_sorted(&rst_v, 0.5),
            fastdoc_plus_reset_ms: pct_sorted(&fdr_v, 0.5),
            total_e2e_ms: tot_p50,
            at2_exits: last_led.at2_exact_eligibility_exits,
            at1_exits: last_led.at1_empty_bucket_exits,
            lookup_attempts: last_led.lookup_attempts,
            postings_examined: last_led.postings_examined,
            rels_derived: last_led.relationships_derived_on_demand,
            fanout_p50: pct_sorted_u32(&fsamp, 0.50),
            fanout_p95: pct_sorted_u32(&fsamp, 0.95),
            fanout_p99: pct_sorted_u32(&fsamp, 0.99),
            fanout_max: fsamp.last().copied().unwrap_or(0),
            peak_arena_bytes: last_led.peak_arena_bytes,
            cands_per_sec: if tot_p50 > 0.0 { (last_cands as f64) / (tot_p50 / 1000.0) } else { 0.0 },
        });
    }

    let full_raw = Json::obj()
        .put("schema", "wm01c.c6-full-raw-observations/v1")
        .put("isolation_status", isolation_status)
        .put("median_host_cpu_pct", median_cpu)
        .put("cpu_samples_pct", Json::Arr(cpu_samples.iter().copied().map(Json::from).collect()))
        .put("children", Json::Arr(child_jsons));
    fs::write(
        bank_bench.join("D0-PHASE-C-REPLAY-RAW.json"),
        full_raw.pretty(),
    )
    .map_err(|e| format!("write full raw obs: {e}"))?;

    let mut summary_cells_json = Vec::new();
    for ((wl, arm), c) in &agg {
        let mut s = c.samples.clone();
        s.sort_by(|a, b| a.total_cmp(b));
        let p50 = pct_sorted(&s, 0.50);
        let p95 = pct_sorted(&s, 0.95);
        let p99 = pct_sorted(&s, 0.99);
        let max_ms = s.last().copied().unwrap_or(0.0);
        let mean_ms = mean_slice(&s);
        let cands_per_sec = if p50 > 0.0 { (c.candidates as f64) / (p50 / 1000.0) } else { 0.0 };
        let (astat, ret_b, ws_b) = per_cell_allocs
            .get(&(wl.clone(), arm.clone()))
            .cloned()
            .unwrap_or_default();
        summary_cells_json.push(
            Json::obj()
                .put("workload", wl.clone())
                .put("category", c.category.clone())
                .put("arm", arm.clone())
                .put("n_obs", s.len())
                .put("candidates", c.candidates)
                .put("kept_outputs", c.kept_outputs)
                .put("p50_ms", p50)
                .put("p95_ms", p95)
                .put("p99_ms", p99)
                .put("max_ms", max_ms)
                .put("mean_ms", mean_ms)
                .put("cands_per_sec", cands_per_sec)
                .put("alloc_calls", astat.alloc_calls as i64)
                .put("alloc_bytes", astat.alloc_bytes as i64)
                .put("peak_live_delta_bytes", astat.peak_live_delta_bytes)
                .put("retained_bytes", ret_b)
                .put("peak_ws_bytes", ws_b),
        );
    }

    let compact_raw = Json::obj()
        .put("schema", "wm01c.benchmark-raw-observations/v1")
        .put("isolation_status", isolation_status)
        .put("median_host_cpu_pct", median_cpu)
        .put("cpu_samples_pct", Json::Arr(cpu_samples.iter().copied().map(Json::from).collect()))
        .put("quiet_target_pct", 15.0)
        .put("child_attempts", Json::Arr(child_attempts_json))
        .put("parity_checks", Json::Arr(parity_rows))
        .put("full_raw_observations_bank_path", r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01D\benchmarks\D0-PHASE-C-REPLAY-RAW.json")
        .put("cell_summaries", Json::Arr(summary_cells_json));
    fs::write(
        repo_root.join("receipts").join("D0-BENCHMARK-RAW-OBSERVATIONS.json"),
        compact_raw.pretty(),
    )
    .map_err(|e| format!("write BENCHMARK-RAW-OBSERVATIONS: {e}"))?;

    let mut alloc_json = Vec::new();
    for ((wl, arm), (astat, ret_b, ws_b)) in &per_cell_allocs {
        alloc_json.push(
            Json::obj()
                .put("workload", wl.clone())
                .put("arm", arm.clone())
                .put("alloc_calls", astat.alloc_calls as i64)
                .put("dealloc_calls", astat.dealloc_calls as i64)
                .put("realloc_calls", astat.realloc_calls as i64)
                .put("alloc_bytes", astat.alloc_bytes as i64)
                .put("peak_live_delta_bytes", astat.peak_live_delta_bytes)
                .put("retained_bytes", *ret_b)
                .put("peak_ws_bytes", *ws_b),
        );
    }
    let ledger_json = Json::obj()
        .put("schema", "wm01c.complete-physical-expenditure-ledger/v1")
        .put("isolation_status", isolation_status)
        .put("median_host_cpu_pct", median_cpu)
        .put(
            "reconciled_da_select_160_capability_efficiency",
            Json::obj()
                .put("exact_dr7_sp7_rg3_net_tp", 25usize)
                .put("exact_dr7_useful_r", 31usize)
                .put("exact_dr7_damage_d", 24usize)
                .put("exact_dr7_witness_bytes_per_net_tp", 19_353.5875 / 25.0)
                .put("exact_dr7_cap0_total_bytes_per_net_tp", 147_240.4375 / 25.0)
                .put("exact_dr7_cap1_total_bytes_per_net_tp", 127_372.4375 / 25.0)
                .put("c1_dd4_aq027_net_tp", 25usize)
                .put("c1_dd4_aq027_damage_d", 15usize)
                .put("am3_d128_f32_serialized_bytes", 4_384usize)
                .put("am3_d128_f32_live_bytes", 16_672usize)
                .put("am3_d128_f32_net_tp", 31usize)
                .put("am3_d128_f32_damage_d", 144usize),
        )
        .put(
            "substage_profiles_c1_dd3_cap3_at1_at2",
            Json::Arr(
                sub_rows
                    .iter()
                    .map(|r| {
                        Json::obj()
                            .put("workload", r.workload.clone())
                            .put("bytes", r.bytes)
                            .put("candidates", r.candidates)
                            .put("base_e3_ms", r.base_e3_ms)
                            .put("fastdoc_delta_ms", r.fastdoc_delta_ms)
                            .put("index_build_ms", r.index_build_ms)
                            .put("lazy_acq_read_ms", r.lazy_acq_read_ms)
                            .put("elig_finalize_ms", r.elig_finalize_ms)
                            .put("reset_ms", r.reset_ms)
                            .put("fastdoc_plus_reset_ms", r.fastdoc_plus_reset_ms)
                            .put("fastdoc_plus_reset_under_2ms", r.fastdoc_plus_reset_ms < 2.0)
                            .put("total_e2e_ms", r.total_e2e_ms)
                            .put("at2_exits", r.at2_exits as i64)
                            .put("at1_exits", r.at1_exits as i64)
                            .put("lookup_attempts", r.lookup_attempts as i64)
                            .put("postings_examined", r.postings_examined as i64)
                            .put("rels_derived", r.rels_derived as i64)
                            .put("fanout_p50", r.fanout_p50 as i64)
                            .put("fanout_p95", r.fanout_p95 as i64)
                            .put("fanout_p99", r.fanout_p99 as i64)
                            .put("fanout_max", r.fanout_max as i64)
                            .put("peak_arena_bytes", r.peak_arena_bytes)
                            .put("cands_per_sec", r.cands_per_sec)
                    })
                    .collect(),
            ),
        )
        .put("per_cell_allocations", Json::Arr(alloc_json));
    fs::write(
        repo_root.join("receipts").join("D0-COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json"),
        ledger_json.pretty(),
    )
    .map_err(|e| format!("write COMPLETE-PHYSICAL-EXPENDITURE-LEDGER: {e}"))?;

    let mut md = String::new();
    writeln!(md, "# Full-Path Attention Execution Frontier (`Stage C6 Physical Economics`)\n").unwrap();
    writeln!(md, "- **Campaign:** `discovery-virus-wm-01d-learning-to-exercise-experience-v01`").unwrap();
    writeln!(md, "- **Protocol:** `3` independent child processes (`101, 202, 303`) × `5` warmups × `30` interleaved measured repetitions (`90` obs/cell), single-threaded native CPU (`DVRVGEN2`), `24` workloads (`19` Phase B + `5` Phase C stress `WC_S1..WC_S5`) × `10` arms.").unwrap();
    writeln!(
        md,
        "- **Host Isolation Telemetry:** `{}` (median busy CPU `{:.1}%`; per-process samples `{:?}`; target `<= 15.0%`; unrelated user processes untouched per Section 20.4).",
        isolation_status, median_cpu, cpu_samples
    )
    .unwrap();
    writeln!(md, "- **Exact Parity Check:** `24 / 24` workloads `0` output/fingerprint mismatches (`RV_E2 == RV_E3`, `C1_DD3_CAP3_AT1_AT2 == PB_FAST_E3_DR7` in both Offline & Causal).\n").unwrap();

    writeln!(md, "## 1. `W1_shortrun` End-to-End Qualification Frontier (`<= 50/100 ms` Target, `<= 45/55 ms` Stretch)\n").unwrap();
    writeln!(md, "| Arm | Family | `p50 (ms)` | `p95 (ms)` | `p99 (ms)` | `max (ms)` | Alloc Calls | Retained (B) | Orig `<=50/100` | Stretch `<=45/55` |").unwrap();
    writeln!(md, "| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | :---: |").unwrap();
    for &arm in &BenchArm::ALL {
        let key = ("W1_shortrun".to_string(), arm.as_str().to_string());
        if let Some(c) = agg.get(&key) {
            let mut s = c.samples.clone();
            s.sort_by(|a, b| a.total_cmp(b));
            let p50 = pct_sorted(&s, 0.50);
            let p95 = pct_sorted(&s, 0.95);
            let p99 = pct_sorted(&s, 0.99);
            let mx = s.last().copied().unwrap_or(0.0);
            let (astat, ret_b, _) = per_cell_allocs.get(&key).cloned().unwrap_or_default();
            let orig_ok = if p50 <= 50.0 && p95 <= 100.0 { "PASS" } else { "MISS" };
            let str_ok = if p50 <= 45.0 && p95 <= 55.0 { "PASS" } else { "MISS" };
            writeln!(
                md,
                "| `{}` | `{}` | {:.3} | {:.3} | {:.3} | {:.3} | {} | {} | {} | {} |",
                arm.as_str(),
                arm.family(),
                p50,
                p95,
                p99,
                mx,
                astat.alloc_calls,
                ret_b,
                orig_ok,
                str_ok
            )
            .unwrap();
        }
    }

    writeln!(md, "\n## 2. Zero-Copy `DD1` + `DD3_CAP3_AT1_AT2` Sub-Stage Profile (`FastDoc + Reset < 2.0 ms` Target)\n").unwrap();
    writeln!(md, "| Workload | Cands | Base E3 | FastDoc | IndexBuild | LazyAcq+Read | Elig+BC1 | Reset | `FastDoc+Reset` | `<2ms` | `AT2/AT1` Exits | Fanout `p50/p95/max` | Arena (B) |").unwrap();
    writeln!(md, "| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: | ---: | ---: |").unwrap();
    for r in &sub_rows {
        writeln!(
            md,
            "| `{}` | {} | {:.2} ms | {:.3} ms | {:.2} ms | {:.2} ms | {:.2} ms | {:.4} ms | **{:.3} ms** | {} | `{}/{}` | `{}/{}/{}` | {} |",
            r.workload,
            r.candidates,
            r.base_e3_ms,
            r.fastdoc_delta_ms,
            r.index_build_ms,
            r.lazy_acq_read_ms,
            r.elig_finalize_ms,
            r.reset_ms,
            r.fastdoc_plus_reset_ms,
            if r.fastdoc_plus_reset_ms < 2.0 { "PASS" } else { "MISS" },
            r.at2_exits,
            r.at1_exits,
            r.fanout_p50,
            r.fanout_p95,
            r.fanout_max,
            r.peak_arena_bytes
        )
        .unwrap();
    }

    writeln!(md, "\n## 3. All `24` Workloads (`RV_E3` vs Phase B `DR7` vs `C1_DD3` vs `C1_DD4` vs `C3_AT7` vs `AM3_D128`)\n").unwrap();
    writeln!(md, "| Workload | `RV_E3` p50/p95 | `PB_DR7` p50/p95 | `C1_DD3_OFF` p50/p95 | `C1_DD3_CAU` p50/p95 | `C1_DD4` p50/p95 | `C3_AT7` p50/p95 | `AM3_D128` p50/p95 |").unwrap();
    writeln!(md, "| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |").unwrap();
    let fmt_cell = |wl: &str, arm: BenchArm| -> String {
        if let Some(c) = agg.get(&(wl.to_string(), arm.as_str().to_string())) {
            let mut s = c.samples.clone();
            s.sort_by(|a, b| a.total_cmp(b));
            format!("{:.2}/{:.2} ms", pct_sorted(&s, 0.50), pct_sorted(&s, 0.95))
        } else {
            "—".to_string()
        }
    };
    for wl in &workloads {
        writeln!(
            md,
            "| `{}` | {} | {} | {} | {} | {} | {} | {} |",
            wl.name,
            fmt_cell(&wl.name, BenchArm::RvE3Dr0Base),
            fmt_cell(&wl.name, BenchArm::PbFastE3Dr7Offline),
            fmt_cell(&wl.name, BenchArm::C1Dd3Cap3At1At2Offline),
            fmt_cell(&wl.name, BenchArm::C1Dd3Cap3At1At2Causal),
            fmt_cell(&wl.name, BenchArm::C1Dd4Aq027At1At2Offline),
            fmt_cell(&wl.name, BenchArm::C3At7CompositeOffline),
            fmt_cell(&wl.name, BenchArm::C5Am3D128F32Offline),
        )
        .unwrap();
    }

    fs::write(
        repo_root.join("reports").join("D0-FULL-PATH-ATTENTION-EXECUTION-FRONTIER.md"),
        &md,
    )
    .map_err(|e| format!("write D0-FULL-PATH-ATTENTION-EXECUTION-FRONTIER.md: {e}"))?;

    let qh_json = Json::obj()
        .put("contract", "wm01d.phase-c-quiet-host-replay/v1")
        .put("isolation_status", isolation_status)
        .put("median_host_cpu_pct", median_cpu)
        .put("cpu_samples_pct", Json::Arr(cpu_samples.iter().copied().map(Json::from).collect()))
        .put("summary_cells_reference_path", "receipts/D0-BENCHMARK-RAW-OBSERVATIONS.json")
        .put("frontier_report_path", "reports/D0-FULL-PATH-ATTENTION-EXECUTION-FRONTIER.md")
        .put("parity_workloads_passed", 24usize);
    fs::write(repo_root.join("receipts").join("PHASE-C-QUIET-HOST-REPLAY.json"), qh_json.pretty()).map_err(|e| e.to_string())?;
    println!(
        "[C6] Complete in {:.2}s | isolation={} median_cpu={:.1}%",
        t_all.elapsed().as_secs_f64(),
        isolation_status,
        median_cpu
    );
    Ok(())
}


// ============================================================================
// D0 Extension: Cryptographic Tree Identity, Denominator Reconciliation & 486-Doc Parity
// ============================================================================

fn hash_rust_tree(dir: &Path) -> Result<(usize, String), String> {
    let mut files = Vec::new();
    fn collect(cur: &Path, root: &Path, out: &mut Vec<(String, PathBuf)>) -> Result<(), String> {
        for ent in fs::read_dir(cur).map_err(|e| format!("readdir {}: {e}", cur.display()))? {
            let ent = ent.map_err(|e| e.to_string())?;
            let p = ent.path();
            let name = ent.file_name().to_string_lossy().to_string();
            if p.is_dir() {
                if matches!(name.as_str(), "target" | ".git") { continue; }
                collect(&p, root, out)?;
            } else if matches!(p.extension().and_then(|s| s.to_str()), Some("rs" | "toml")) {
                let rel = p.strip_prefix(root).unwrap_or(&p).to_string_lossy().replace('\\', "/");
                if rel.starts_with("bin/") || rel.starts_with("wm01d_") || rel == "lib.rs" { continue; }
                out.push((rel, p));
            }
        }
        Ok(())
    }
    collect(dir, dir, &mut files)?;
    files.sort_by(|a, b| a.0.cmp(&b.0));
    let mut agg = String::new();
    for (rel, p) in &files {
        let bytes = fs::read(p).map_err(|e| format!("read {}: {e}", p.display()))?;
        let d = sha256::digest_hex(&bytes);
        agg.push_str(rel);
        agg.push(':');
        agg.push_str(&d);
        agg.push('\n');
    }
    Ok((files.len(), sha256::digest_hex(agg.as_bytes())))
}

fn load_clean_486_texts() -> Result<(Vec<(String, String)>, Vec<(String, String)>), String> {
    use discovery_virus_wm_01d::consumers::DV2_COMP_FRESH_TAINTED_DA_SELECT_4;
    let load_file = |path: &str, blocked: &[&str]| -> Result<Vec<(String, String)>, String> {
        let f = File::open(path).map_err(|e| format!("open {path}: {e}"))?;
        let reader = BufReader::new(f);
        let mut out = Vec::new();
        for line in reader.lines() {
            let l = line.map_err(|e| e.to_string())?;
            if l.trim().is_empty() { continue; }
            let j = json::parse(&l).map_err(|e| format!("json: {e}"))?;
            let did = j.get("document_id").and_then(|v| v.as_str()).unwrap_or("").to_string();
            if did == GUM_COURT_MENTAL_EXCLUDED
                || LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.contains(&did.as_str())
                || blocked.contains(&did.as_str())
            {
                continue;
            }
            let txt = j.get("text").and_then(|v| v.as_str()).unwrap_or("").to_string();
            out.push((did, txt));
        }
        Ok(out)
    };
    let da_reg = load_file(DA_REG_OP_PATH, &[])?;
    let da_sel = load_file(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl", &DV2_COMP_FRESH_TAINTED_DA_SELECT_4)?;
    Ok((da_reg, da_sel))
}

fn run_d0_reconciliation_and_parity(
    shortrun_path: &Path,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    univ: &discovery_virus_wm_01d::head_abi::HeadSpecificUniverse,
    wl_manifest_sha: &str,
) -> Result<(), String> {
    let wm01c_root = PathBuf::from(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01c-integrity-and-economics-of-experience-v01");
    let wm01d_root = PathBuf::from(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01");
    let (c_files, parent_src_sha) = hash_rust_tree(&wm01c_root.join("src"))?;
    let (d_files, d_src_sha) = hash_rust_tree(&wm01d_root.join("src"))?;
    let cons_sha = sha256::digest_hex(&fs::read(wm01d_root.join("src").join("consumers").join("mod.rs")).map_err(|e| e.to_string())?);
    let dd_sha = sha256::digest_hex(&fs::read(wm01d_root.join("src").join("demand_driven").join("mod.rs")).map_err(|e| e.to_string())?);
    let rec_sha = sha256::digest_hex(&fs::read(wm01d_root.join("src").join("recognition").join("mod.rs")).map_err(|e| e.to_string())?);
    let exe_path = std::env::current_exe().map_err(|e| e.to_string())?;
    let exe_bytes = fs::read(&exe_path).map_err(|e| e.to_string())?;
    let exe_sha = sha256::digest_hex(&exe_bytes);

    let (da_reg_texts, da_sel_texts) = load_clean_486_texts()?;
    assert_eq!(da_reg_texts.len(), 326);
    assert_eq!(da_sel_texts.len(), 160);

    let mut engine = ExactRecognitionEngine::new(univ, LookupBackend::DenseHybrid);
    let mut arena = DemandScratchArena::new();

    // Exact denominator & counter breakdown on W1_shortrun + 486 docs
    let sr_text = fs::read_to_string(shortrun_path).map_err(|e| e.to_string())?;
    let sr_ws = extract_borrowed_from_engine(
        "W1_shortrun", &sr_text, None, None, sys, cap, &engine.tables, true,
        &mut engine.frontend, &mut engine.ctx_scratch, &mut engine.scratch, &mut arena,
    ).map_err(|e| format!("{e:?}"))?;
    let sr_p6_total = sr_ws.total_p6_candidates;
    let sr_cands_vec_len = arena.candidates.len();
    let mut sr_admitted_pre_bc1 = 0usize;
    let mut sr_bc1_suppressed = 0usize;
    let mut sr_admitted_post_bc1 = 0usize;
    let mut sr_frozen_nonentity = 0usize;
    let mut sr_frozen_unresolved = 0usize;
    let mut sr_frozen_ooo = 0usize;
    let mut sr_frozen_unsup = 0usize;
    let mut sr_frozen_unk = 0usize;
    let mut sr_frozen_typed = 0usize;
    for c in &arena.candidates {
        if c.admitted_pre_bc1() { sr_admitted_pre_bc1 += 1; }
        if c.bc1_suppressed() { sr_bc1_suppressed += 1; }
        if c.admitted_post_bc1() { sr_admitted_post_bc1 += 1; }
        match c.frozen_disposition {
            RecognitionDisposition::NonEntity => sr_frozen_nonentity += 1,
            RecognitionDisposition::EntityAdmissionUnresolved => sr_frozen_unresolved += 1,
            RecognitionDisposition::EntityOutOfOntology => sr_frozen_ooo += 1,
            RecognitionDisposition::EntityTypeUnsupported => sr_frozen_unsup += 1,
            RecognitionDisposition::EntityTypeUnknown => sr_frozen_unk += 1,
            RecognitionDisposition::EntityTyped(_) => sr_frozen_typed += 1,
        }
    }
    let sr_raw_src = match sr_ws.raw_spans { Some(s) => RawSpanCountsSource::CandidateSpans(s), None => RawSpanCountsSource::None };
    let mut sr_led_dd3 = AttentionExpenditureLedger::default();
    let dd3_cfg = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let _ = execute_demand_prepared(&sr_ws, cap, true, &dd3_cfg, sr_raw_src, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut sr_led_dd3).map_err(|e| format!("{e:?}"))?;
    let mut sr_post_admitted_entity = 0usize;
    let mut sr_post_typed = 0usize;
    let mut sr_post_unk = 0usize;
    let mut sr_post_ooo = 0usize;
    let mut sr_post_unsup = 0usize;
    let mut sr_post_unres = 0usize;
    let mut sr_post_nonent = 0usize;
    for d in &arena.decisions {
        if d.post_disposition.is_admitted_entity() { sr_post_admitted_entity += 1; }
        match d.post_disposition {
            RecognitionDisposition::EntityTyped(_) => sr_post_typed += 1,
            RecognitionDisposition::EntityTypeUnknown => sr_post_unk += 1,
            RecognitionDisposition::EntityOutOfOntology => sr_post_ooo += 1,
            RecognitionDisposition::EntityTypeUnsupported => sr_post_unsup += 1,
            RecognitionDisposition::EntityAdmissionUnresolved => sr_post_unres += 1,
            RecognitionDisposition::NonEntity => sr_post_nonent += 1,
        }
    }
    let sr_dd3_overlap_late_at1: i64 =
        (sr_led_dd3.at2_exact_eligibility_exits as i64)
        + (sr_led_dd3.at1_empty_bucket_exits as i64)
        + (sr_led_dd3.active_postings_lookups as i64)
        - (sr_led_dd3.lookup_attempts as i64);
    arena.reset();

    // Check 486 docs Offline & Causal parity: DD3_CAP3 vs authoritative execute_document_lifecycle_fast
    let mut total_486_cands = 0usize;
    let mut off_disp_diffs = 0usize;
    let mut off_prob_diffs = 0usize;
    let mut cau_disp_diffs = 0usize;
    let mut cau_prob_diffs = 0usize;
    let mut led_486_dd3 = AttentionExpenditureLedger::default();
    let mut led_486_dd4 = AttentionExpenditureLedger::default();

    let mut cache_486 = discovery_virus_wm_01d::kernel::SharedDocBaseUnaryCache::new();
    for (did, txt) in da_reg_texts.iter().chain(da_sel_texts.iter()) {
        let op = discovery_virus_wm_01d::lifecycle::build_operational_document_from_frozen(
            did.clone(), PINNED_DVRVGEN2_GENERATION_ID.to_string(), PINNED_DVRVGEN2_SHA256.to_string(),
            txt.clone(), vec![], vec![], sys, cap, &engine.tables, true, &mut engine.frontend, &mut cache_486,
        );
        total_486_cands += op.candidates.len();
        for (mode, dd_acc, pa, da) in [
            (ExecutionMode::OfflineSymmetric, true, &mut off_prob_diffs, &mut off_disp_diffs),
            (ExecutionMode::CausalPrefixOnly, false, &mut cau_prob_diffs, &mut cau_disp_diffs),
        ] {
            let ref_out = execute_document_lifecycle_fast(
                &op, cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode),
                EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
                RegimePolicy::Rg3ContinuousRegimeModulated,
                PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
            ).map_err(|e| format!("{e:?}"))?;
            let ws = discovery_virus_wm_01d::demand_driven::borrow_from_operational_doc(&op, &mut arena).map_err(|e| format!("{e:?}"))?;
            let mut l = AttentionExpenditureLedger::default();
            let _ = execute_demand_prepared(
                &ws, cap, true, &DemandConfig::dd3_cap3_exact(mode),
                RawSpanCountsSource::OperationalCandidates(&op.candidates),
                PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut l,
            ).map_err(|e| format!("{e:?}"))?;
            if dd_acc { led_486_dd3.merge(&l); }
            let zc_map: BTreeMap<usize, _> = arena.decisions.iter().map(|d| (d.cand_idx as usize, *d)).collect();
            for rc in &ref_out.post_candidates {
                if let Some(d_zc) = zc_map.get(&rc.cand_idx) {
                    if d_zc.post_disposition != rc.post_disposition { *da += 1; }
                    if (d_zc.post_best_tp - rc.post_best_tp).abs() > 1e-11 { *pa += 1; }
                } else if rc.post_disposition != rc.frozen_disposition || rc.delta.g_entity != 0.0 {
                    *da += 1;
                }
            }
            arena.reset();
        }
        // DD4 counter audit
        let ws4 = discovery_virus_wm_01d::demand_driven::borrow_from_operational_doc(&op, &mut arena).map_err(|e| format!("{e:?}"))?;
        let mut l4 = AttentionExpenditureLedger::default();
        let _ = execute_demand_prepared(
            &ws4, cap, true, &DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric),
            RawSpanCountsSource::OperationalCandidates(&op.candidates),
            PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut l4,
        ).map_err(|e| format!("{e:?}"))?;
        led_486_dd4.merge(&l4);
        arena.reset();
    }
    let fallthrough_486_dd3_signed: i64 =
        (led_486_dd3.lookup_attempts as i64)
        - (led_486_dd3.at2_exact_eligibility_exits as i64)
        - (led_486_dd3.at1_empty_bucket_exits as i64)
        - (led_486_dd3.active_postings_lookups as i64);
    let fallthrough_486_dd4_signed: i64 =
        (led_486_dd4.lookup_attempts as i64)
        - (led_486_dd4.at2_exact_eligibility_exits as i64)
        - (led_486_dd4.at1_empty_bucket_exits as i64)
        - (led_486_dd4.active_postings_lookups as i64);

    let repo_root = PathBuf::from(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01");
    let id_json = Json::obj()
        .put("contract", "wm01d.post-rescue-identity-receipt/v1")
        .put("parent_generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("parent_generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put("parent_source_tree_files", c_files as u64)
        .put("parent_source_tree_sha256", parent_src_sha.clone())
        .put("wm01d_inherited_source_tree_files", d_files as u64)
        .put("wm01d_inherited_source_tree_sha256", d_src_sha.clone())
        .put("inherited_src_bitwise_match", parent_src_sha == d_src_sha)
        .put("consumer_source_tree_sha256", cons_sha)
        .put("acquisition_policy_sha256", dd_sha)
        .put("recognition_policy_sha256", rec_sha)
        .put("workload_manifest_sha256", wl_manifest_sha)
        .put("executable_path", exe_path.display().to_string())
        .put("executable_bytes", exe_bytes.len() as u64)
        .put("executable_sha256", exe_sha.clone())
        .put("parity_486_docs_cands", total_486_cands as u64)
        .put("parity_486_offline_disp_diffs", off_disp_diffs as u64)
        .put("parity_486_offline_prob_diffs_gt_1e11", off_prob_diffs as u64)
        .put("parity_486_causal_disp_diffs", cau_disp_diffs as u64)
        .put("parity_486_causal_prob_diffs_gt_1e11", cau_prob_diffs as u64)
        .put("shortrun_denominators", Json::obj()
            .put("p6_candidates_total", sr_p6_total as u64)
            .put("arena_candidates_len", sr_cands_vec_len as u64)
            .put("admitted_pre_bc1", sr_admitted_pre_bc1 as u64)
            .put("bc1_suppressed", sr_bc1_suppressed as u64)
            .put("admitted_post_bc1_lookup_attempts", sr_admitted_post_bc1 as u64)
            .put("frozen_non_entity", sr_frozen_nonentity as u64)
            .put("frozen_admission_unresolved", sr_frozen_unresolved as u64)
            .put("frozen_out_of_ontology", sr_frozen_ooo as u64)
            .put("frozen_type_unsupported", sr_frozen_unsup as u64)
            .put("frozen_type_unknown", sr_frozen_unk as u64)
            .put("frozen_entity_typed", sr_frozen_typed as u64)
            .put("post_is_admitted_entity_kept_outputs", sr_post_admitted_entity as u64)
            .put("post_typed", sr_post_typed as u64)
            .put("post_type_unknown", sr_post_unk as u64)
            .put("post_ooo", sr_post_ooo as u64)
            .put("post_unsupported", sr_post_unsup as u64)
            .put("post_admission_unresolved", sr_post_unres as u64)
            .put("post_non_entity", sr_post_nonent as u64)
            .put("dd3_at2_exits", sr_led_dd3.at2_exact_eligibility_exits)
            .put("dd3_at1_exits", sr_led_dd3.at1_empty_bucket_exits)
            .put("dd3_active_postings_lookups", sr_led_dd3.active_postings_lookups)
            .put("dd3_late_at1_active_overlap", sr_dd3_overlap_late_at1)
            .put("dd3_postings_examined", sr_led_dd3.postings_examined))
        .put("reconciled_486_counters", Json::obj()
            .put("dd3_lookup_attempts", led_486_dd3.lookup_attempts)
            .put("dd3_at2_exits", led_486_dd3.at2_exact_eligibility_exits)
            .put("dd3_at1_exits", led_486_dd3.at1_empty_bucket_exits)
            .put("dd3_active_lookups", led_486_dd3.active_postings_lookups)
            .put("dd3_late_at1_active_overlap", -fallthrough_486_dd3_signed)
            .put("dd3_postings_examined", led_486_dd3.postings_examined)
            .put("dd4_lookup_attempts", led_486_dd4.lookup_attempts)
            .put("dd4_at2_exits", led_486_dd4.at2_exact_eligibility_exits)
            .put("dd4_at1_exits", led_486_dd4.at1_empty_bucket_exits)
            .put("dd4_active_lookups", led_486_dd4.active_postings_lookups)
            .put("dd4_late_at1_active_overlap", -fallthrough_486_dd4_signed)
            .put("dd4_postings_examined", led_486_dd4.postings_examined));
    fs::write(repo_root.join("receipts").join("POST-RESCUE-IDENTITY-RECEIPT.json"), id_json.pretty()).map_err(|e| e.to_string())?;
    println!("[D0] Identity & 486 parity OK! parent==d: {}, off_diffs={}/{}, cau_diffs={}/{}, W1 p6={} adm_post_bc1={} kept={}",
        parent_src_sha == d_src_sha, off_disp_diffs, off_prob_diffs, cau_disp_diffs, cau_prob_diffs,
        sr_p6_total, sr_admitted_post_bc1, sr_post_admitted_entity);
    if off_disp_diffs != 0 || off_prob_diffs != 0 || cau_disp_diffs != 0 || cau_prob_diffs != 0 || parent_src_sha != d_src_sha {
        return Err("D0 parity or source tree identity mismatch".into());
    }
    Ok(())
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let shortrun_path = Path::new(DEFAULT_SHORTRUN_PATH);
    let res = if args.len() >= 3 && args[1] == "--child" {
        let seed: u64 = args[2].parse().unwrap_or(101);
        run_bench_child(seed, shortrun_path)
    } else {
        run_coordinator(shortrun_path)
    };
    if let Err(e) = res {
        eprintln!("[C6 ERROR] {e}");
        std::process::exit(1);
    }
}
