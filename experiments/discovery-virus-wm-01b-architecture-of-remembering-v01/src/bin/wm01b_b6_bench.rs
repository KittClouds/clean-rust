//! DV-WM-01B Stage B6 Complete Physical Economics Benchmark & Sub-Stage Expenditure Suite.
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

use discovery_virus_wm_01b::acquisition::{
    acquire_witness_relationships_fast, canonical_surface_key, AcquisitionConfig,
    OperationalCandidate, OperationalDocument,
};
use discovery_virus_wm_01b::associative_register::{
    l2_norm, Am3WriteGate, Am6CombinationPolicy, Am6ExactPlusAssociativeCombiner,
    AssociativeConfig, AssociativeMemoryLedger, AssociativeRegister, ExactRegisterSignal,
    PayloadEncoding, ResidualChannelLayout, WriteAuthorization, ZeroNormPolicy,
};
use discovery_virus_wm_01b::consumers::{
    GUM_COURT_MENTAL_EXCLUDED, LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01b::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01b::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, SelectivePolicy,
};
use discovery_virus_wm_01b::exact_register::{
    ExactWitnessRegister, ExecutionMode, RegisterComparator, RegisterConfig, WitnessEntry,
};
use discovery_virus_wm_01b::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01b::head_abi::ComposedCapsule;
use discovery_virus_wm_01b::json::{self, Json};
use discovery_virus_wm_01b::kernel::{
    emit_base_cached_fids, emit_rf1_stack, emit_rf3_zero_alloc, KernelScratch, KernelTables,
    LookupBackend, SharedDocBaseUnaryCache, EMPTY_FID,
};
use discovery_virus_wm_01b::kernel_m2::{
    stable_log_softmax_4, stable_sigmoid, RecognitionDisposition,
};
use discovery_virus_wm_01b::lifecycle::{
    build_operational_document_from_frozen, execute_document_lifecycle,
    execute_document_lifecycle_fast, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01b::recognition::{
    DocContextScratch, ExactFrontendWorkspace, ExactRecognitionEngine,
};
use discovery_virus_wm_01b::regime::{evaluate_regime_hook, RegimePolicy};
use discovery_virus_wm_01b::sha256;
use discovery_virus_wm_01b::stage_c6_c8::build_c7_workload;
use discovery_virus_wm_01b::stage_r6_r7::load_natural_bench_workloads;
use discovery_virus_wm_01b::token::SentencePolicy;
use discovery_virus_wm_01b::{DVRVGEN2_FROZEN_BIN_PATH, DV_WM01B_BANK_ROOT};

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
    dev_pop: &discovery_virus_wm_01b::corpus_synth::Population,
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
// 5. Benchmark Arms (`9` Arms covering Complete Integrated Frontier + Diag)
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum BenchArm {
    RvE2Dr0Base,
    RvE3Dr0Base,
    WmFastE3Dr1W3,
    WmFastE3Dr7Causal,
    WmFastE3Dr7Offline,
    WmFastE3Am3D128F32,
    WmFastE3Am4D512F32,
    WmFastE3Am6ExactAssoc,
    WmDiagAllHeadsDr7Offline,
}

impl BenchArm {
    const ALL: [Self; 9] = [
        Self::RvE2Dr0Base,
        Self::RvE3Dr0Base,
        Self::WmFastE3Dr1W3,
        Self::WmFastE3Dr7Causal,
        Self::WmFastE3Dr7Offline,
        Self::WmFastE3Am3D128F32,
        Self::WmFastE3Am4D512F32,
        Self::WmFastE3Am6ExactAssoc,
        Self::WmDiagAllHeadsDr7Offline,
    ];

    fn as_str(self) -> &'static str {
        match self {
            Self::RvE2Dr0Base => "RV_E2_DR0_BASE",
            Self::RvE3Dr0Base => "RV_E3_DR0_BASE",
            Self::WmFastE3Dr1W3 => "WM_FAST_E3_DR1_W3",
            Self::WmFastE3Dr7Causal => "WM_FAST_E3_DR7_CAUSAL",
            Self::WmFastE3Dr7Offline => "WM_FAST_E3_DR7_OFFLINE",
            Self::WmFastE3Am3D128F32 => "WM_FAST_E3_AM3_D128_F32",
            Self::WmFastE3Am4D512F32 => "WM_FAST_E3_AM4_D512_F32",
            Self::WmFastE3Am6ExactAssoc => "WM_FAST_E3_AM6_EXACT_ASSOC",
            Self::WmDiagAllHeadsDr7Offline => "WM_DIAG_ALL_HEADS_DR7_OFFLINE",
        }
    }

    fn family(self) -> &'static str {
        match self {
            Self::RvE2Dr0Base | Self::RvE3Dr0Base => "frozen_base",
            Self::WmFastE3Dr1W3 | Self::WmFastE3Dr7Causal | Self::WmFastE3Dr7Offline => {
                "exact_memory_operational"
            }
            Self::WmFastE3Am3D128F32 | Self::WmFastE3Am4D512F32 => "associative_memory_operational",
            Self::WmFastE3Am6ExactAssoc => "hybrid_exact_plus_assoc",
            Self::WmDiagAllHeadsDr7Offline => "diagnostic_all_heads",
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

fn fingerprint_post_cands(post: &[discovery_virus_wm_01b::eligibility::PostCorrectionCandidate]) -> (usize, u64) {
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
    diag_tables: KernelTables,
    diag_frontend: ExactFrontendWorkspace,
    diag_cache: SharedDocBaseUnaryCache,
}

impl<'a> ArmRuntime<'a> {
    fn new(
        sys: &'a RidgeSystem,
        cap: &'a ComposedCapsule,
        univ: &'a discovery_virus_wm_01b::head_abi::HeadSpecificUniverse,
    ) -> Self {
        Self {
            sys,
            cap,
            eng_perns: ExactRecognitionEngine::new(univ, LookupBackend::PerNamespaceOpenAddr),
            eng_dense: ExactRecognitionEngine::new(univ, LookupBackend::DenseHybrid),
            diag_tables: KernelTables::build(univ, LookupBackend::DenseHybrid),
            diag_frontend: ExactFrontendWorkspace::new(),
            diag_cache: SharedDocBaseUnaryCache::new(),
        }
    }

    fn execute_once(&mut self, arm: BenchArm, doc_id: &str, text: &str) -> ArmRunOut {
        match arm {
            BenchArm::RvE2Dr0Base => {
                let out = self
                    .eng_perns
                    .execute_operational(text, self.sys, self.cap, true, 10_000.0);
                std::hint::black_box(out.fingerprint_u64);
                ArmRunOut {
                    candidates: out.n_candidates,
                    kept_outputs: out.spans.len(),
                    fingerprint_u64: out.fingerprint_u64,
                    retained_bytes: 0,
                }
            }
            BenchArm::RvE3Dr0Base => {
                let out = self
                    .eng_dense
                    .execute_operational(text, self.sys, self.cap, true, 10_000.0);
                std::hint::black_box(out.fingerprint_u64);
                ArmRunOut {
                    candidates: out.n_candidates,
                    kept_outputs: out.spans.len(),
                    fingerprint_u64: out.fingerprint_u64,
                    retained_bytes: 0,
                }
            }
            BenchArm::WmFastE3Dr1W3 | BenchArm::WmFastE3Dr7Causal | BenchArm::WmFastE3Dr7Offline => {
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
                let (comp, mode) = match arm {
                    BenchArm::WmFastE3Dr1W3 => (
                        RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
                        ExecutionMode::OfflineSymmetric,
                    ),
                    BenchArm::WmFastE3Dr7Causal => (
                        RegisterComparator::Dr7BoundedMultiWitness,
                        ExecutionMode::CausalPrefixOnly,
                    ),
                    _ => (
                        RegisterComparator::Dr7BoundedMultiWitness,
                        ExecutionMode::OfflineSymmetric,
                    ),
                };
                let reg_cfg = RegisterConfig::for_comparator(comp, mode);
                let sel_cfg =
                    EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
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
                    candidates: cands,
                    kept_outputs: kept,
                    fingerprint_u64: fp,
                    retained_bytes: out.receipt.peak_accounting.peak_allocated_bytes,
                }
            }
            BenchArm::WmFastE3Am3D128F32
            | BenchArm::WmFastE3Am4D512F32
            | BenchArm::WmFastE3Am6ExactAssoc => {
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
                let (dk, use_am4, hybrid) = match arm {
                    BenchArm::WmFastE3Am3D128F32 => (128, false, false),
                    BenchArm::WmFastE3Am4D512F32 => (512, true, false),
                    _ => (512, false, true),
                };
                let (kept, fp, ledger, _) =
                    execute_fast_assoc_doc(&doc, self.cap, dk, use_am4, hybrid);
                std::hint::black_box(fp);
                ArmRunOut {
                    candidates: cands,
                    kept_outputs: kept,
                    fingerprint_u64: fp,
                    retained_bytes: ledger.total_bytes(),
                }
            }
            BenchArm::WmDiagAllHeadsDr7Offline => {
                let doc = build_operational_document_from_frozen(
                    doc_id.to_string(),
                    PINNED_DVRVGEN2_GENERATION_ID.to_string(),
                    PINNED_DVRVGEN2_SHA256.to_string(),
                    text.to_string(),
                    Vec::new(),
                    Vec::new(),
                    self.sys,
                    self.cap,
                    &self.diag_tables,
                    true,
                    &mut self.diag_frontend,
                    &mut self.diag_cache,
                );
                let cands = doc.candidates.len();
                let reg_cfg = RegisterConfig::for_comparator(
                    RegisterComparator::Dr7BoundedMultiWitness,
                    ExecutionMode::OfflineSymmetric,
                );
                let sel_cfg =
                    EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
                let out = execute_document_lifecycle(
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
                    candidates: cands,
                    kept_outputs: kept,
                    fingerprint_u64: fp,
                    retained_bytes: out.receipt.peak_accounting.peak_allocated_bytes,
                }
            }
        }
    }
}

// ============================================================================
// 6. Sub-Stage Profiler for Situational Memory Pipeline (`DR7_SP7_RG3`)
// ============================================================================

#[derive(Clone, Debug, Default)]
struct SituationalSubStage {
    workload: String,
    bytes: usize,
    candidates: usize,
    base_e3_ms: f64,
    op_doc_build_ms: f64,
    acq_ms: f64,
    register_write_ms: f64,
    register_read_ms: f64,
    eligibility_bc1_ms: f64,
    reset_ms: f64,
    total_fast_dr7_ms: f64,
    diag_doc_build_ms: f64,
    retained_bytes: usize,
}

fn profile_situational_substages(
    wl: &WorkloadSpec,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    tables: &KernelTables,
) -> SituationalSubStage {
    let reps = if wl.text.len() > 80_000 { 5usize } else { 15usize };
    let mut frontend = ExactFrontendWorkspace::new();
    let mut ctx_scratch = DocContextScratch::default();
    let mut scratch = KernelScratch::new();
    let mut diag_fe = ExactFrontendWorkspace::new();
    let mut diag_cache = SharedDocBaseUnaryCache::new();

    // Warmup
    let warm_doc = build_fast_operational_doc(
        &wl.name,
        &wl.text,
        sys,
        cap,
        tables,
        true,
        &mut frontend,
        &mut ctx_scratch,
        &mut scratch,
    );

    let mut base_acc = 0.0;
    for _ in 0..reps {
        let t0 = Instant::now();
        frontend.prepare_document(&wl.text, sys, SentencePolicy::UnicodeClosingQuotes, sys.p6_thresholds[1].1);
        let ctx = frontend.build_doc_context(&wl.text, sys, &mut ctx_scratch);
        scratch
            .doc_cache
            .prepare(&wl.text, ctx.tokens, ctx.base_vocab_len, ctx.idf, tables);
        ExactFrontendWorkspace::reclaim_doc_context(ctx, &mut ctx_scratch);
        base_acc += t0.elapsed().as_secs_f64() * 1000.0;
    }

    let mut build_acc = 0.0;
    for _ in 0..reps {
        let t0 = Instant::now();
        let d = build_fast_operational_doc(
            &wl.name,
            &wl.text,
            sys,
            cap,
            tables,
            true,
            &mut frontend,
            &mut ctx_scratch,
            &mut scratch,
        );
        std::hint::black_box(d.candidates.len());
        build_acc += t0.elapsed().as_secs_f64() * 1000.0;
    }

    let mut acq_acc = 0.0;
    let mut wr_acc = 0.0;
    let mut rd_acc = 0.0;
    let mut el_acc = 0.0;
    let mut rst_acc = 0.0;
    let reg_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    );
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let mut retained = 0usize;

    for _ in 0..reps {
        let (_, rmod) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, &warm_doc);
        let t_a = Instant::now();
        let (rels, _) = acquire_witness_relationships_fast(
            &warm_doc,
            &reg_cfg.acq_cfg,
            reg_cfg.min_witness_q,
            false,
        );
        acq_acc += t_a.elapsed().as_secs_f64() * 1000.0;

        let t_w = Instant::now();
        let mut reg = ExactWitnessRegister::new(reg_cfg);
        reg.load_relationships(&rels);
        for c in &warm_doc.candidates {
            reg.write_frozen_witness(c);
        }
        wr_acc += t_w.elapsed().as_secs_f64() * 1000.0;
        retained = reg.memory_accounting().peak_allocated_bytes;

        let t_r = Instant::now();
        let mut bundles: Vec<Option<discovery_virus_wm_01b::exact_register::WitnessReadBundle>> =
            Vec::with_capacity(warm_doc.candidates.len());
        for c in &warm_doc.candidates {
            if c.admitted_post_bc1 {
                bundles.push(Some(reg.read_eligible_witnesses(c)));
            } else {
                bundles.push(None);
            }
        }
        rd_acc += t_r.elapsed().as_secs_f64() * 1000.0;

        let t_e = Instant::now();
        let mut deltas = Vec::with_capacity(warm_doc.candidates.len());
        for (c, b_opt) in warm_doc.candidates.iter().zip(bundles.iter()) {
            if let Some(b) = b_opt {
                deltas.push(compute_candidate_delta(c, b, &sel_cfg, &rmod));
            } else {
                deltas.push(CandidateCorrectionDelta::zero(c.cand_idx, 0, false, false));
            }
        }
        let post = finalize_post_correction_decisions(&warm_doc.candidates, &deltas, cap, true);
        std::hint::black_box(post.len());
        el_acc += t_e.elapsed().as_secs_f64() * 1000.0;

        let t_rst = Instant::now();
        reg.clear();
        drop(reg);
        drop(bundles);
        drop(deltas);
        drop(rels);
        rst_acc += t_rst.elapsed().as_secs_f64() * 1000.0;
    }

    let diag_reps = 3usize;
    let mut diag_acc = 0.0;
    for _ in 0..diag_reps {
        let t0 = Instant::now();
        let d = build_operational_document_from_frozen(
            wl.name.clone(),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            wl.text.clone(),
            Vec::new(),
            Vec::new(),
            sys,
            cap,
            tables,
            true,
            &mut diag_fe,
            &mut diag_cache,
        );
        std::hint::black_box(d.candidates.len());
        diag_acc += t0.elapsed().as_secs_f64() * 1000.0;
    }

    let r_f = reps as f64;
    let base_e3_ms = base_acc / r_f;
    let op_doc_build_ms = ((build_acc / r_f) - base_e3_ms).max(0.0);
    let acq_ms = acq_acc / r_f;
    let register_write_ms = wr_acc / r_f;
    let register_read_ms = rd_acc / r_f;
    let eligibility_bc1_ms = el_acc / r_f;
    let reset_ms = rst_acc / r_f;
    SituationalSubStage {
        workload: wl.name.clone(),
        bytes: wl.text.len(),
        candidates: warm_doc.candidates.len(),
        base_e3_ms,
        op_doc_build_ms,
        acq_ms,
        register_write_ms,
        register_read_ms,
        eligibility_bc1_ms,
        reset_ms,
        total_fast_dr7_ms: build_acc / r_f + acq_ms + register_write_ms + register_read_ms + eligibility_bc1_ms + reset_ms,
        diag_doc_build_ms: diag_acc / diag_reps as f64,
        retained_bytes: retained,
    }
}

// ============================================================================
// 7. Child Benchmark Runner (`--bench-child <seed>`) & Stats Helpers
// ============================================================================

#[inline]
fn next_u64(state: &mut u64) -> u64 {
    let mut x = *state;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    *state = x;
    x.wrapping_mul(0x2545_F491_4F6C_DD1D)
}

fn shuffle<T>(slice: &mut [T], state: &mut u64) {
    let n = slice.len();
    for i in (1..n).rev() {
        let j = (next_u64(state) as usize) % (i + 1);
        slice.swap(i, j);
    }
}

fn pct_sorted(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() - 1) as f64 * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn mean_slice(xs: &[f64]) -> f64 {
    if xs.is_empty() {
        0.0
    } else {
        xs.iter().sum::<f64>() / xs.len() as f64
    }
}

fn run_bench_child(seed: u64, shortrun_path: &Path) -> Result<(), String> {
    let bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH).map_err(|e| e.to_string())?;
    let gen = discovery_virus_wm_01b::abi::PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes)
        .map_err(|e| format!("{e}"))?;
    let (univ, cap) = gen.to_dv7_universe_and_capsule();
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let workloads = build_all_19_workloads(shortrun_path, &dev_pop)?;
    let mut rt = ArmRuntime::new(&sys, &cap, &univ);

    let cpu_before = sample_cpu_busy_pct_window(450);
    let mut rng = seed ^ 0x9e37_79b9_7f4a_7c15;
    let mut wl_rows = Vec::with_capacity(workloads.len());

    for wl in &workloads {
        let n_arms = BenchArm::ALL.len();
        let mut lat_by_arm: Vec<Vec<f64>> = vec![Vec::with_capacity(30); n_arms];
        let mut out_by_arm: Vec<ArmRunOut> = vec![ArmRunOut::default(); n_arms];
        let mut alloc_by_arm: Vec<AllocStats> = vec![AllocStats::default(); n_arms];
        let mut ws_by_arm: Vec<usize> = vec![0usize; n_arms];

        // 5 interleaved warmup iterations
        for _w in 0..5usize {
            let mut order: Vec<usize> = (0..n_arms).collect();
            shuffle(&mut order, &mut rng);
            for &ai in &order {
                let arm = BenchArm::ALL[ai];
                let out = rt.execute_once(arm, &wl.name, &wl.text);
                out_by_arm[ai] = out;
            }
        }

        // 30 interleaved measured repetitions (TRACK_ALLOC=false)
        TRACK_ALLOC.store(false, Ordering::SeqCst);
        for _rep in 0..30usize {
            let mut order: Vec<usize> = (0..n_arms).collect();
            shuffle(&mut order, &mut rng);
            for &ai in &order {
                let arm = BenchArm::ALL[ai];
                let t0 = Instant::now();
                let out = rt.execute_once(arm, &wl.name, &wl.text);
                let ms = t0.elapsed().as_secs_f64() * 1000.0;
                lat_by_arm[ai].push(ms);
                out_by_arm[ai] = out;
                ws_by_arm[ai] = ws_by_arm[ai].max(current_peak_ws_bytes());
            }
        }

        // Dedicated non-timed steady-state allocation measurement per arm
        for ai in 0..n_arms {
            let arm = BenchArm::ALL[ai];
            let (out, stats) = measure_alloc_and_drop(|| rt.execute_once(arm, &wl.name, &wl.text));
            alloc_by_arm[ai] = stats;
            out_by_arm[ai] = out;
        }

        let mut arm_rows = Vec::with_capacity(n_arms);
        for ai in 0..n_arms {
            let arm = BenchArm::ALL[ai];
            let lats = lat_by_arm[ai].iter().copied().map(Json::Float).collect();
            arm_rows.push(
                Json::obj()
                    .put("arm", arm.as_str())
                    .put("family", arm.family())
                    .put("candidates", out_by_arm[ai].candidates)
                    .put("outputs", out_by_arm[ai].kept_outputs)
                    .put("fingerprint_u64", out_by_arm[ai].fingerprint_u64)
                    .put("retained_bytes", out_by_arm[ai].retained_bytes)
                    .put("latencies_ms", Json::Arr(lats))
                    .put("alloc_calls", alloc_by_arm[ai].alloc_calls)
                    .put("dealloc_calls", alloc_by_arm[ai].dealloc_calls)
                    .put("realloc_calls", alloc_by_arm[ai].realloc_calls)
                    .put("alloc_bytes", alloc_by_arm[ai].alloc_bytes)
                    .put("live_bytes_before_drop", alloc_by_arm[ai].live_bytes_before_drop)
                    .put("live_bytes_after_drop", alloc_by_arm[ai].live_bytes_after_drop)
                    .put("peak_live_delta_bytes", alloc_by_arm[ai].peak_live_delta_bytes)
                    .put("peak_ws_bytes", ws_by_arm[ai]),
            );
        }

        wl_rows.push(
            Json::obj()
                .put("workload", wl.name.as_str())
                .put("category", wl.category)
                .put("bytes", wl.text.len())
                .put("arms", Json::Arr(arm_rows)),
        );
    }

    let cpu_after = sample_cpu_busy_pct_window(250);
    let cpu_pct = 0.5 * (cpu_before + cpu_after);
    let out = Json::obj()
        .put("seed", seed)
        .put("cpu_busy_pct", cpu_pct)
        .put("cpu_before_pct", cpu_before)
        .put("cpu_after_pct", cpu_after)
        .put("workloads", Json::Arr(wl_rows));
    println!("{}", out.compact());
    Ok(())
}

// ============================================================================
// 8. Parent Orchestrator & Deliverables Generation
// ============================================================================

fn write_json_file(path: &Path, j: &Json) -> Result<(String, usize), String> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let s = j.pretty();
    let bytes = s.as_bytes();
    let sha = sha256::digest_hex(bytes);
    fs::write(path, bytes).map_err(|e| e.to_string())?;
    Ok((sha, bytes.len()))
}

fn run_orchestrator(exe: &Path, shortrun_path: &Path, root_dir: &Path) -> Result<(), String> {
    let t_total0 = Instant::now();
    let dvrv_bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH).map_err(|e| e.to_string())?;
    let dvrv_sha = sha256::digest_hex(&dvrv_bytes);
    if dvrv_bytes.len() != 877_755 || dvrv_sha != PINNED_DVRVGEN2_SHA256 {
        return Err("DVRVGEN2 freeze verification failed".into());
    }
    let gen = discovery_virus_wm_01b::abi::PortableRendezvousGenV2::from_dvrvgen2_bytes(&dvrv_bytes)
        .map_err(|e| format!("{e}"))?;
    let (univ, cap) = gen.to_dv7_universe_and_capsule();
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let workloads = build_all_19_workloads(shortrun_path, &dev_pop)?;

    // Step 1: Pre-flight bit-exact parity across ALL 19 workloads between Fast E3 DR7 and DiagAllHeads DR7
    let mut rt = ArmRuntime::new(&sys, &cap, &univ);
    let mut parity_rows = Vec::new();
    let mut parity_failures = 0usize;
    for wl in &workloads {
        let base_e2 = rt.execute_once(BenchArm::RvE2Dr0Base, &wl.name, &wl.text);
        let base_e3 = rt.execute_once(BenchArm::RvE3Dr0Base, &wl.name, &wl.text);
        let fast_dr7 = rt.execute_once(BenchArm::WmFastE3Dr7Offline, &wl.name, &wl.text);
        let diag_dr7 = rt.execute_once(BenchArm::WmDiagAllHeadsDr7Offline, &wl.name, &wl.text);
        let base_eq = base_e2.kept_outputs == base_e3.kept_outputs
            && base_e2.fingerprint_u64 == base_e3.fingerprint_u64;
        let dr7_eq = fast_dr7.kept_outputs == diag_dr7.kept_outputs
            && fast_dr7.fingerprint_u64 == diag_dr7.fingerprint_u64;
        if !base_eq || !dr7_eq {
            parity_failures += 1;
            eprintln!(
                "[PARITY-MISMATCH] {}: base_e2=({}, {}) base_e3=({}, {}) fast_dr7=({}, {}) diag_dr7=({}, {})",
                wl.name,
                base_e2.kept_outputs,
                base_e2.fingerprint_u64,
                base_e3.kept_outputs,
                base_e3.fingerprint_u64,
                fast_dr7.kept_outputs,
                fast_dr7.fingerprint_u64,
                diag_dr7.kept_outputs,
                diag_dr7.fingerprint_u64
            );
            let d_fast = build_fast_operational_doc(
                &wl.name,
                &wl.text,
                &sys,
                &cap,
                &rt.eng_dense.tables,
                true,
                &mut rt.eng_dense.frontend,
                &mut rt.eng_dense.ctx_scratch,
                &mut rt.eng_dense.scratch,
            );
            let d_diag = build_operational_document_from_frozen(
                wl.name.clone(),
                PINNED_DVRVGEN2_GENERATION_ID.to_string(),
                PINNED_DVRVGEN2_SHA256.to_string(),
                wl.text.clone(),
                Vec::new(),
                Vec::new(),
                &sys,
                &cap,
                &rt.diag_tables,
                true,
                &mut rt.diag_frontend,
                &mut rt.diag_cache,
            );
            let rc = RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric);
            let sc = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
            let o_f = execute_document_lifecycle_fast(&d_fast, &cap, true, rc, sc, RegimePolicy::Rg3ContinuousRegimeModulated, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
            let o_d = execute_document_lifecycle(&d_diag, &cap, true, rc, sc, RegimePolicy::Rg3ContinuousRegimeModulated, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
            for ci in 0..o_f.post_candidates.len().min(o_d.post_candidates.len()) {
                if o_f.post_candidates[ci].post_disposition != o_d.post_candidates[ci].post_disposition {
                    eprintln!(
                        "  diff cand={ci} surf={:?} fast_disp={:?} (w={}) diag_disp={:?} (w={})",
                        d_diag.candidates[ci].surface,
                        o_f.post_candidates[ci].post_disposition,
                        o_f.post_candidates[ci].delta.witness_count_read,
                        o_d.post_candidates[ci].post_disposition,
                        o_d.post_candidates[ci].delta.witness_count_read,
                    );
                    break;
                }
            }
        }
        parity_rows.push(
            Json::obj()
                .put("workload", wl.name.as_str())
                .put("candidates", fast_dr7.candidates)
                .put("base_outputs", base_e2.kept_outputs)
                .put("dr7_outputs", fast_dr7.kept_outputs)
                .put("base_exact_parity", base_eq)
                .put("fast_vs_diag_dr7_exact_parity", dr7_eq),
        );
    }
    if parity_failures > 0 {
        return Err(format!("Pre-flight parity failed on {parity_failures} workloads"));
    }

    // Step 2: Emit manifests/BENCHMARK-WORKLOAD-MANIFEST.json
    let wl_manifest = Json::obj()
        .put("schema", "wm01b.benchmark-workload-manifest/v1")
        .put("workload_count", workloads.len())
        .put(
            "protocol",
            "3 fresh single-threaded child processes (seeds 101, 202, 303) x 5 warmups + 30 interleaved measured repetitions per arm x quiet-host <= 15% CPU adaptive check",
        )
        .put(
            "workloads",
            Json::Arr(
                workloads
                    .iter()
                    .enumerate()
                    .map(|(i, w)| {
                        let base_out = rt.execute_once(BenchArm::RvE3Dr0Base, &w.name, &w.text);
                        let dr7_out = rt.execute_once(BenchArm::WmFastE3Dr7Offline, &w.name, &w.text);
                        Json::obj()
                            .put("workload", w.name.as_str())
                            .put("category", w.category)
                            .put("bytes", w.text.len())
                            .put("text_sha256", w.text_sha256.as_str())
                            .put("candidates_p6", base_out.candidates)
                            .put("base_outputs", base_out.kept_outputs)
                            .put("dr7_outputs", dr7_out.kept_outputs)
                            .put("dr7_retained_bytes", dr7_out.retained_bytes)
                            .put("index", i)
                    })
                    .collect(),
            ),
        );
    let (wl_sha, wl_bytes) =
        write_json_file(&root_dir.join("manifests").join("BENCHMARK-WORKLOAD-MANIFEST.json"), &wl_manifest)?;
    println!("[B6] Manifest written ({wl_bytes} B, sha256 {wl_sha}); spawning 3 child processes...");

    // Step 3: Spawn 3 isolated single-threaded child processes (101, 202, 303)
    let seeds = [101u64, 202, 303];
    let mut accepted_children = Vec::new();
    let mut cpu_samples = Vec::new();
    let mut attempt_rows = Vec::new();

    for &seed in &seeds {
        let mut best_for_seed: Option<(f64, Json)> = None;
        for attempt in 1usize..=3 {
            let t0 = Instant::now();
            let output = Command::new(exe)
                .arg("--bench-child")
                .arg(seed.to_string())
                .arg("--shortrun")
                .arg(shortrun_path)
                .output()
                .map_err(|e| format!("spawn bench-child seed={seed}: {e}"))?;
            let child_ms = t0.elapsed().as_secs_f64() * 1000.0;
            if !output.status.success() {
                let err = String::from_utf8_lossy(&output.stderr);
                return Err(format!("child seed={seed} failed: {err}"));
            }
            let stdout_str = String::from_utf8_lossy(&output.stdout);
            let parsed = json::parse(stdout_str.trim())
                .map_err(|e| format!("parse child seed={seed}: {e}"))?;
            let cpu = parsed
                .get("cpu_busy_pct")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0);
            let quiet = cpu <= 15.0;
            if best_for_seed.as_ref().is_none_or(|(b, _)| cpu < *b) {
                best_for_seed = Some((cpu, parsed));
            }
            attempt_rows.push(
                Json::obj()
                    .put("seed", seed)
                    .put("attempt", attempt)
                    .put("cpu_busy_pct", cpu)
                    .put("quiet_isolated", quiet)
                    .put("elapsed_ms", child_ms),
            );
            println!("  [B6] seed={seed} attempt={attempt} cpu={cpu:.1}% elapsed={child_ms:.0}ms quiet={quiet}");
            if quiet {
                break;
            }
            if attempt < 3 {
                std::thread::sleep(std::time::Duration::from_millis(1200));
                let live_cpu = sample_cpu_busy_pct_window(600);
                if live_cpu > 35.0 {
                    println!("  [B6] seed={seed}: sustained desktop host load ({live_cpu:.1}% > 35%); retaining provisional attempt cleanly per Section 24.3");
                    break;
                }
            }
        }
        let (chosen_cpu, chosen_json) = best_for_seed.unwrap();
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

    // Step 4: Aggregate all (workload, arm) -> 90 obs/cell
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
        retained_bytes: usize,
        alloc_calls: u64,
        dealloc_calls: u64,
        realloc_calls: u64,
        alloc_bytes: u64,
        live_before_drop: i64,
        live_after_drop: i64,
        peak_live_delta_bytes: i64,
        peak_ws_bytes: usize,
    }

    let mut cells: BTreeMap<(String, String), CellAgg> = BTreeMap::new();
    for ch in &accepted_children {
        if let Some(Json::Arr(wls)) = ch.get("workloads") {
            for w in wls {
                let wname = w.get("workload").and_then(|v| v.as_str()).unwrap_or("").to_string();
                let wcat = w.get("category").and_then(|v| v.as_str()).unwrap_or("").to_string();
                let wbytes = w.get("bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                if let Some(Json::Arr(arms)) = w.get("arms") {
                    for a in arms {
                        let aname = a.get("arm").and_then(|v| v.as_str()).unwrap_or("").to_string();
                        let afam = a.get("family").and_then(|v| v.as_str()).unwrap_or("").to_string();
                        let entry = cells.entry((wname.clone(), aname.clone())).or_insert_with(|| CellAgg {
                            workload: wname.clone(),
                            category: wcat.clone(),
                            arm: aname.clone(),
                            family: afam.clone(),
                            bytes: wbytes,
                            ..Default::default()
                        });
                        if let Some(Json::Arr(ls)) = a.get("latencies_ms") {
                            for l in ls {
                                if let Some(ms) = l.as_f64() {
                                    entry.latencies.push(ms);
                                }
                            }
                        }
                        entry.candidates = a.get("candidates").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.outputs = a.get("outputs").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.retained_bytes = a.get("retained_bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.alloc_calls = a.get("alloc_calls").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.dealloc_calls = a.get("dealloc_calls").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.realloc_calls = a.get("realloc_calls").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.alloc_bytes = a.get("alloc_bytes").and_then(|v| v.as_u64()).unwrap_or(0);
                        entry.live_before_drop = a.get("live_bytes_before_drop").and_then(|v| v.as_i64()).unwrap_or(0);
                        entry.live_after_drop = a.get("live_bytes_after_drop").and_then(|v| v.as_i64()).unwrap_or(0);
                        entry.peak_live_delta_bytes = a.get("peak_live_delta_bytes").and_then(|v| v.as_i64()).unwrap_or(0);
                        let ws = a.get("peak_ws_bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        entry.peak_ws_bytes = entry.peak_ws_bytes.max(ws);
                    }
                }
            }
        }
    }

    let mut summary_rows = Vec::new();
    let mut alloc_rows = Vec::new();
    let mut cell_lookup: BTreeMap<(String, String), (f64, f64, f64, f64, u64, usize, usize)> = BTreeMap::new();

    for ((wn, an), agg) in &cells {
        let mut s = agg.latencies.clone();
        s.sort_unstable_by(|a, b| a.total_cmp(b));
        let p50 = pct_sorted(&s, 0.50);
        let p95 = pct_sorted(&s, 0.95);
        let p99 = pct_sorted(&s, 0.99);
        let mean = mean_slice(&s);
        cell_lookup.insert(
            (wn.clone(), an.clone()),
            (p50, p95, p99, mean, agg.alloc_calls, agg.retained_bytes, agg.peak_ws_bytes),
        );
        summary_rows.push(
            Json::obj()
                .put("workload", wn.as_str())
                .put("category", agg.category.as_str())
                .put("arm", an.as_str())
                .put("family", agg.family.as_str())
                .put("bytes", agg.bytes)
                .put("obs_count", s.len())
                .put("candidates", agg.candidates)
                .put("outputs", agg.outputs)
                .put("retained_bytes", agg.retained_bytes)
                .put("p50_ms", p50)
                .put("p95_ms", p95)
                .put("p99_ms", p99)
                .put("mean_ms", mean)
                .put("min_ms", s.first().copied().unwrap_or(0.0))
                .put("max_ms", s.last().copied().unwrap_or(0.0)),
        );
        alloc_rows.push(
            Json::obj()
                .put("workload", wn.as_str())
                .put("arm", an.as_str())
                .put("alloc_calls", agg.alloc_calls)
                .put("dealloc_calls", agg.dealloc_calls)
                .put("realloc_calls", agg.realloc_calls)
                .put("alloc_bytes", agg.alloc_bytes)
                .put("live_bytes_before_drop", agg.live_before_drop)
                .put("live_bytes_after_drop", agg.live_after_drop)
                .put("peak_live_delta_bytes", agg.peak_live_delta_bytes)
                .put("retained_bytes", agg.retained_bytes)
                .put("peak_ws_bytes", agg.peak_ws_bytes),
        );
    }

    // Save full per-rep JSON to D:\Kinetic-Kammi\Research-Banks\DV-WM-01B\benchmarks\ (no 2MiB bloat in repo)
    let bank_bench_dir = Path::new(DV_WM01B_BANK_ROOT).join("benchmarks");
    let full_raw = Json::obj()
        .put("schema", "wm01b.benchmark-full-raw-observations/v1")
        .put("isolation_status", isolation_status)
        .put("median_host_cpu_pct", median_cpu)
        .put("attempts", Json::Arr(attempt_rows.clone()))
        .put("children", Json::Arr(accepted_children));
    let _ = write_json_file(&bank_bench_dir.join("B6-FULL-RAW-OBSERVATIONS.json"), &full_raw)?;

    // Compact summary + stats in repo <= 2 MiB
    let raw_compact = Json::obj()
        .put("schema", "wm01b.benchmark-raw-observations/v1")
        .put("isolation_status", isolation_status)
        .put("median_host_cpu_pct", median_cpu)
        .put("cpu_samples_pct", Json::Arr(cpu_samples.iter().copied().map(Json::Float).collect()))
        .put("quiet_target_pct", 15.0)
        .put("child_attempts", Json::Arr(attempt_rows))
        .put("parity_checks", Json::Arr(parity_rows))
        .put("full_per_rep_archive_path", bank_bench_dir.join("B6-FULL-RAW-OBSERVATIONS.json").display().to_string())
        .put("cell_summaries", Json::Arr(summary_rows));
    write_json_file(&root_dir.join("receipts").join("BENCHMARK-RAW-OBSERVATIONS.json"), &raw_compact)?;

    // Step 5: Sub-stage expenditure profile on key workloads
    let tables_e3 = KernelTables::build(&univ, LookupBackend::DenseHybrid);
    let mut sub_rows = Vec::new();
    for wl in workloads.iter().filter(|w| {
        matches!(
            w.name.as_str(),
            "W1_shortrun"
                | "W10_nested_overlap_stress"
                | "NL_GUM_NEWS"
                | "NL_LITBANK_NESTED"
                | "WM_S1_DENSE_REPEATED_ENTITIES"
                | "WM_S2_COMPETING_SAME_SURFACE"
                | "WM_S3_LONG_RECURRENCE_GAPS"
                | "WM_S4_LONG_NATURAL_DISCOURSE"
                | "WM_S5_CAPACITY_EXHAUSTION"
        )
    }) {
        sub_rows.push(profile_situational_substages(wl, &sys, &cap, &tables_e3));
    }

    // Bytes per useful exercised capability on DA-SELECT (from B1-B5 verified counts)
    let da_select_dr7_net_tp = 26.0f64; // r=32, l=6 -> +26 net TP
    let da_select_dr7_mean_wit_bytes = 19354.0f64;
    let da_select_dr7_mean_tot_bytes = 147240.0f64;
    let ledger_json = Json::obj()
        .put("schema", "wm01b.complete-memory-expenditure-ledger/v1")
        .put("isolation_status", isolation_status)
        .put("median_host_cpu_pct", median_cpu)
        .put(
            "capability_efficiency_da_select_160",
            Json::obj()
                .put("exact_dr7_sp7_rg3_net_tp", da_select_dr7_net_tp)
                .put("exact_dr7_useful_r", 32usize)
                .put("exact_dr7_witness_bytes_per_net_tp", da_select_dr7_mean_wit_bytes / da_select_dr7_net_tp)
                .put("exact_dr7_total_bytes_per_net_tp", da_select_dr7_mean_tot_bytes / da_select_dr7_net_tp)
                .put("am3_d128_f32_total_bytes", 4384usize)
                .put("am3_d128_f32_net_tp", 31.0)
                .put("am3_d128_f32_bytes_per_net_tp", 4384.0 / 31.0),
        )
        .put(
            "substage_profiles",
            Json::Arr(
                sub_rows
                    .iter()
                    .map(|s| {
                        Json::obj()
                            .put("workload", s.workload.as_str())
                            .put("bytes", s.bytes)
                            .put("candidates", s.candidates)
                            .put("base_e3_ms", s.base_e3_ms)
                            .put("op_doc_build_ms", s.op_doc_build_ms)
                            .put("acq_ms", s.acq_ms)
                            .put("register_write_ms", s.register_write_ms)
                            .put("register_read_ms", s.register_read_ms)
                            .put("eligibility_bc1_ms", s.eligibility_bc1_ms)
                            .put("reset_ms", s.reset_ms)
                            .put("total_fast_dr7_ms", s.total_fast_dr7_ms)
                            .put("diag_doc_build_ms", s.diag_doc_build_ms)
                            .put("retained_bytes", s.retained_bytes)
                    })
                    .collect(),
            ),
        )
        .put("per_cell_allocations", Json::Arr(alloc_rows));
    write_json_file(&root_dir.join("receipts").join("COMPLETE-MEMORY-EXPENDITURE-LEDGER.json"), &ledger_json)?;

    // Step 6: Markdown frontier report
    let mut md = String::new();
    writeln!(md, "# Full-Path Situational Execution Frontier (`Stage B6 Economics`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`").unwrap();
    writeln!(md, "- **Protocol:** `3` independent child processes (`101, 202, 303`) × `5` warmups × `30` interleaved repetitions (`90` obs/cell), single-threaded native CPU (`DVRVGEN2`).").unwrap();
    writeln!(md, "- **Host Isolation Telemetry:** `{isolation_status}` (median busy CPU `{median_cpu:.1}%`; samples `{:?}`; target `<= 15.0%`; unrelated user processes not stopped per contract).", cpu_samples).unwrap();
    writeln!(md, "- **Exact Parity Check:** `19 / 19` workloads `0` output/fingerprint mismatches between `WM_FAST_E3_DR7_OFFLINE` and `WM_DIAG_ALL_HEADS_DR7_OFFLINE`.").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "## 1. `W1_shortrun` End-to-End Qualification Frontier (`<= 50/100 ms` Target, `<= 45/55 ms` Stretch)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Arm | Family | `p50 (ms)` | `p95 (ms)` | `p99 (ms)` | Alloc Calls | Retained (B) | Orig `<=50/100` | Stretch `<=45/55` |").unwrap();
    writeln!(md, "| :--- | :--- | ---: | ---: | ---: | ---: | ---: | :---: | :---: |").unwrap();
    for arm in BenchArm::ALL {
        if let Some(&(p50, p95, p99, _mean, ac, ret, _ws)) = cell_lookup.get(&("W1_shortrun".to_string(), arm.as_str().to_string())) {
            let orig = if p50 <= 50.0 && p95 <= 100.0 { "PASS" } else { "MISS" };
            let stretch = if p50 <= 45.0 && p95 <= 55.0 { "PASS" } else { "MISS" };
            writeln!(md, "| `{}` | `{}` | {:.3} | {:.3} | {:.3} | {} | {} | {} | {} |", arm.as_str(), arm.family(), p50, p95, p99, ac, ret, orig, stretch).unwrap();
        }
    }
    writeln!(md).unwrap();
    writeln!(md, "## 2. Sub-Stage Profile (`WM_FAST_E3_DR7_OFFLINE` vs `WM_DIAG_ALL_HEADS`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Workload | Bytes | Cands | Base E3 | FastDoc | Acq `AQ0-7` | Reg W/R | Elig+BC1 | Reset | Diag Doc | Retained B |").unwrap();
    writeln!(md, "| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for s in &sub_rows {
        writeln!(md, "| `{}` | {} | {} | {:.2} ms | {:.2} ms | {:.2} ms | {:.2}/{:.2} ms | {:.2} ms | {:.3} ms | {:.2} ms | {} |",
            s.workload, s.bytes, s.candidates, s.base_e3_ms, s.op_doc_build_ms, s.acq_ms,
            s.register_write_ms, s.register_read_ms, s.eligibility_bc1_ms, s.reset_ms, s.diag_doc_build_ms, s.retained_bytes
        ).unwrap();
    }
    writeln!(md).unwrap();
    writeln!(md, "## 3. All `19` Workloads (`RV_E3_DR0` vs `DR7_OFFLINE` vs `AM3_D128` vs `DIAG_ON`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Workload | `RV_E3_DR0` p50/p95 | `DR1_W3` p50 | `DR7_CAUSAL` p50/p95 | `DR7_OFFLINE` p50/p95 | `AM3_D128` p50/p95 | `DIAG_DR7` p50 |").unwrap();
    writeln!(md, "| :--- | ---: | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for wl in &workloads {
        let g = |a: BenchArm| cell_lookup.get(&(wl.name.clone(), a.as_str().to_string())).copied().unwrap_or((0.0,0.0,0.0,0.0,0,0,0));
        let e3 = g(BenchArm::RvE3Dr0Base);
        let d1 = g(BenchArm::WmFastE3Dr1W3);
        let dc = g(BenchArm::WmFastE3Dr7Causal);
        let doff = g(BenchArm::WmFastE3Dr7Offline);
        let am3 = g(BenchArm::WmFastE3Am3D128F32);
        let dg = g(BenchArm::WmDiagAllHeadsDr7Offline);
        writeln!(md, "| `{}` | {:.2}/{:.2} ms | {:.2} ms | {:.2}/{:.2} ms | {:.2}/{:.2} ms | {:.2}/{:.2} ms | {:.2} ms |",
            wl.name, e3.0, e3.1, d1.0, dc.0, dc.1, doff.0, doff.1, am3.0, am3.1, dg.0
        ).unwrap();
    }
    let _ = fs::write(root_dir.join("reports").join("FULL-PATH-SITUATIONAL-EXECUTION-FRONTIER.md"), md);
    println!("[B6] Complete in {:.2}s | isolation={isolation_status} median_cpu={median_cpu:.1}%", t_total0.elapsed().as_secs_f64());
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let root_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let mut shortrun_path = PathBuf::from(DEFAULT_SHORTRUN_PATH);

    let mut i = 1;
    let mut child_seed: Option<u64> = None;
    let mut smoke = false;
    while i < args.len() {
        match args[i].as_str() {
            "--bench-child" => {
                i += 1;
                child_seed = Some(args.get(i).ok_or("missing seed")?.parse().map_err(|e| format!("{e}"))?);
            }
            "--shortrun" => {
                i += 1;
                shortrun_path = PathBuf::from(args.get(i).ok_or("missing shortrun path")?);
            }
            "--smoke" => smoke = true,
            _ => {}
        }
        i += 1;
    }

    if let Some(seed) = child_seed {
        return run_bench_child(seed, &shortrun_path);
    }

    if smoke {
        let bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH).map_err(|e| e.to_string())?;
        let gen = discovery_virus_wm_01b::abi::PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes)
        .map_err(|e| format!("{e}"))?;
        let (univ, cap) = gen.to_dv7_universe_and_capsule();
        let dev_pop = generate_population(101);
        let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
        let w1 = build_c7_workload("W1_shortrun", &shortrun_path, &dev_pop)?;
        let mut rt = ArmRuntime::new(&sys, &cap, &univ);
        let t0 = Instant::now();
        let o_fast = rt.execute_once(BenchArm::WmFastE3Dr7Offline, "W1_shortrun", &w1);
        let ms_fast = t0.elapsed().as_secs_f64() * 1000.0;
        let t1 = Instant::now();
        let o_diag = rt.execute_once(BenchArm::WmDiagAllHeadsDr7Offline, "W1_shortrun", &w1);
        let ms_diag = t1.elapsed().as_secs_f64() * 1000.0;
        println!(
            "SMOKE W1_shortrun: fast_dr7={:.2}ms (outs={}, fp={}) vs diag_dr7={:.2}ms (outs={}, fp={}) exact_eq={}",
            ms_fast,
            o_fast.kept_outputs,
            o_fast.fingerprint_u64,
            ms_diag,
            o_diag.kept_outputs,
            o_diag.fingerprint_u64,
            o_fast.kept_outputs == o_diag.kept_outputs && o_fast.fingerprint_u64 == o_diag.fingerprint_u64
        );
        let tables_e3 = KernelTables::build(&univ, LookupBackend::DenseHybrid);
        let sub = profile_situational_substages(
            &WorkloadSpec {
                name: "W1_shortrun".into(),
                category: "real_doc_shortrun",
                text: w1,
                text_sha256: String::new(),
            },
            &sys,
            &cap,
            &tables_e3,
        );
        println!(
            "SUBSTAGE W1: base_e3={:.2}ms fast_doc_extra={:.2}ms acq={:.2}ms reg_w={:.2}ms reg_r={:.2}ms elig_bc1={:.2}ms reset={:.3}ms | total_fast={:.2}ms | diag_doc={:.2}ms | retained={}B",
            sub.base_e3_ms, sub.op_doc_build_ms, sub.acq_ms, sub.register_write_ms, sub.register_read_ms, sub.eligibility_bc1_ms, sub.reset_ms, sub.total_fast_dr7_ms, sub.diag_doc_build_ms, sub.retained_bytes
        );
        return Ok(());
    }

    run_orchestrator(&exe, &shortrun_path, &root_dir)
}
