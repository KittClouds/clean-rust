//! Stages R1, R2, R3 Integrated Study, `.wm01drgen` Packaging, and Pre-SELECT Policy Freeze.
//!
//! STRICT FIREWALL:
//! - Opens ONLY `DA-ACQ (475)` and `DA-CAL (163)` (`CAL_TUNE = 69`, `CAL_FREEZE = 94`).
//! - ZERO access to `DA-SELECT (160)`, `DA-FRESH`, `Atlas-Q`, `SciER`, `GUM_court_mental`, or `.parquet`.
//! - Writes & SHA-stamps `STATISTICAL-PRECOMMITMENT.json`, `FINAL-POLICY-FREEZE.json`,
//!   `COMPUTATIONAL-CAPABILITY-DESCRIPTOR.json`, and `wm01dr_cand.wm01drgen` BEFORE R4 opens `DA-SELECT`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use discovery_virus_wm_01d_r::demand_driven::{
    execute_demand_prepared, extract_borrowed_from_engine, AttentionExpenditureLedger,
    DemandConfig, DemandScratchArena, RawSpanCountsSource,
};
use discovery_virus_wm_01d_r::exact_register::ExecutionMode;
use discovery_virus_wm_01d_r::json::Json;
use discovery_virus_wm_01d_r::kernel::{KernelScratch, LookupBackend};
use discovery_virus_wm_01d_r::lifecycle::{
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01d_r::recognition::{
    DocContextScratch, ExactFrontendWorkspace, ExactRecognitionEngine,
};
use discovery_virus_wm_01d_r::sha256;
use discovery_virus_wm_01d_r::wm01d_d4_d5::{
    evaluate_doc_closed_loop, ClosedLoopConfig, L4Mode,
};
use discovery_virus_wm_01d_r::wm01d_eval::{
    aggregate_counts, load_frozen_runtime, load_partition, score_dispositions_on_doc,
    AggregateMetrics, DA_ACQ_OP_PATH, DA_ACQ_SUP_PATH, DA_CAL_OP_PATH, DA_CAL_SUP_PATH,
    WM01DR_ROOT,
};
use discovery_virus_wm_01d_r::wm01d_generation::Wm01dGenerationManager;
use discovery_virus_wm_01d_r::wm01dr_generation::{
    evaluate_wm01dr_on_op_doc, Wm01drActiveConfig, Wm01drGenerationManager,
    Wm01drLearnedGeneration, Wm01drNativeLedger,
};
use discovery_virus_wm_01d_r::wm01dr_r1_native::{
    execute_native_arena_prepared, try_run_native_on_op_doc, verify_op_doc_parity_against_d8,
    NativeArenaLedger, NativeArm, NativeConfig,
};
use discovery_virus_wm_01d_r::wm01dr_r2_integrity::{
    run_r2_calibration_and_audit, split_cal_partition,
};
use discovery_virus_wm_01d_r::wm01dr_r3_counterfactual::{
    evaluate_matched_budget_frontier, extract_r3_traces_for_partition,
    run_certified_stopping_audit, run_minimal_composition_factorial, summarize_action_forks,
    DEFAULT_COST_MU,
};
use discovery_virus_wm_01d_r::DV_WM01DR_BANK_ROOT;

// Zero-overhead CountingAllocator (active only inside explicit `measure_alloc` closure)
struct CountingAllocator;
static TRACK_ALLOC: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);

#[global_allocator]
static GLOBAL: CountingAllocator = CountingAllocator;

unsafe impl GlobalAlloc for CountingAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        if TRACK_ALLOC.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        }
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}

fn measure_alloc<T, F: FnOnce() -> T>(f: F) -> (T, u64, u64) {
    ALLOC_CALLS.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    TRACK_ALLOC.store(true, Ordering::SeqCst);
    let r = f();
    TRACK_ALLOC.store(false, Ordering::SeqCst);
    (
        r,
        ALLOC_CALLS.load(Ordering::SeqCst),
        ALLOC_BYTES.load(Ordering::SeqCst),
    )
}

fn write_text(rel: &str, body: &str) -> Result<(), String> {
    let p = Path::new(WM01DR_ROOT).join(rel);
    if let Some(parent) = p.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }
    fs::write(&p, body).map_err(|e| format!("write {}: {e}", p.display()))
}

fn write_bank_text(sub: &str, name: &str, body: &str) -> Result<String, String> {
    let p = Path::new(DV_WM01DR_BANK_ROOT).join(sub).join(name);
    if let Some(parent) = p.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }
    fs::write(&p, body).map_err(|e| format!("write {}: {e}", p.display()))?;
    Ok(p.to_string_lossy().into_owned())
}

fn metrics_row(
    m: &AggregateMetrics,
    postings: u64,
    extra_key: &str,
    extra_val: &str,
) -> Json {
    let u_ev = (m.joint_r as i64 + m.joint_f as i64) - 2 * (m.joint_l as i64 + m.joint_a as i64);
    m.to_json()
        .put(extra_key, extra_val)
        .put("postings_retained", postings)
        .put("u_event_lambda2", u_ev)
        .put("d_event", m.damage_d as u64)
}

fn main() -> Result<(), String> {
    let t_total = Instant::now();
    println!("[R1-R3] Loading FrozenRuntime & Parent Generation wm01d_parent_frozen.wm01dgen...");
    let rt = load_frozen_runtime()?;
    let parent_path = Path::new(DV_WM01DR_BANK_ROOT)
        .join("generations")
        .join("wm01d_parent_frozen.wm01dgen");
    let parent_file_sha = sha256::digest_hex(&fs::read(&parent_path).map_err(|e| e.to_string())?);
    let mut pmgr = Wm01dGenerationManager::new();
    let _ = pmgr.locate_file(&parent_path)?;
    let parent_gen = pmgr.validate_and_decode()?;
    pmgr.bind_and_activate_research(parent_gen.clone(), false)?;

    // Strictly DA-ACQ (475) + DA-CAL (163); ZERO DA-SELECT access!
    let acq = load_partition("DA-ACQ", DA_ACQ_OP_PATH, DA_ACQ_SUP_PATH, &rt)?;
    let cal = load_partition("DA-CAL", DA_CAL_OP_PATH, DA_CAL_SUP_PATH, &rt)?;
    let (cal_tune, cal_freeze) = split_cal_partition(&cal);
    println!(
        "[R1-R3] Loaded DA-ACQ={}, DA-CAL={} (CAL_TUNE={}, CAL_FREEZE={}) [ZERO DA-SELECT]",
        acq.op_docs.len(),
        cal.op_docs.len(),
        cal_tune.op_docs.len(),
        cal_freeze.op_docs.len()
    );

    // ========================================================================
    // STAGE R1: Native Zero-Copy Arena Port Parity & W1_shortrun Micro-Profile
    // ========================================================================
    let t_r1 = Instant::now();
    let parity_off = verify_op_doc_parity_against_d8(
        &cal.op_docs,
        &rt.cap,
        &parent_gen,
        ExecutionMode::OfflineSymmetric,
    )?;
    let parity_cau = verify_op_doc_parity_against_d8(
        &cal.op_docs,
        &rt.cap,
        &parent_gen,
        ExecutionMode::CausalPrefixOnly,
    )?;
    assert_eq!(parity_off.nr4_disposition_diffs, 0, "R1 Offline NR4 parity failed");
    assert_eq!(parity_off.nr4_postings_diffs, 0, "R1 Offline NR4 postings parity failed");
    assert_eq!(parity_cau.nr4_disposition_diffs, 0, "R1 Causal NR4 parity failed");
    assert_eq!(parity_cau.nr4_postings_diffs, 0, "R1 Causal NR4 postings parity failed");
    assert_eq!(parity_off.nr8_zero_evid_diffs, 0);
    assert_eq!(parity_off.nr9_disabled_diffs, 0);

    // Evaluate NR0..NR9 on DA-CAL
    let mut nr_rows = Vec::new();
    let mut nr_arena = DemandScratchArena::new();
    let mut nr_ledger = NativeArenaLedger::new();
    for &arm in &NativeArm::ALL {
        let mode = if matches!(arm, NativeArm::Nr3CausalPrefixDd4) {
            ExecutionMode::CausalPrefixOnly
        } else {
            ExecutionMode::OfflineSymmetric
        };
        let cfg = NativeConfig::for_arm(arm, mode);
        nr_ledger.reset();
        let mut counts = Vec::with_capacity(cal.op_docs.len());
        let mut post = 0u64;
        for (doc, truth) in cal.op_docs.iter().zip(cal.truths.iter()) {
            let p0 = nr_ledger.postings_retained;
            let disps = try_run_native_on_op_doc(
                doc,
                &rt.cap,
                &parent_gen,
                cfg,
                &mut nr_arena,
                &mut nr_ledger,
            )
            .map_err(|e| e.to_string())?;
            post += nr_ledger.postings_retained - p0;
            counts.push(score_dispositions_on_doc(truth, &doc.candidates, &disps));
        }
        let m = aggregate_counts(arm.as_str(), &counts);
        nr_rows.push(metrics_row(&m, post, "mode", mode.as_str()));
    }

    // W1_shortrun fast latency + alloc comparison
    let w1_text = fs::read_to_string(r"C:\code land\clean-rust\docs\shortrun.md")
        .map_err(|e| format!("read shortrun.md: {e}"))?;
    let mut eng = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let mut fe = ExactFrontendWorkspace::new();
    let mut ctx_scratch = DocContextScratch::default();
    let mut k_scratch = KernelScratch::default();
    let mut bench_arena = DemandScratchArena::new();
    let mut n_ledger = NativeArenaLedger::new();
    let dd4_cfg = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric);
    let nr4_cfg = NativeConfig::for_arm(NativeArm::Nr4PortWm01dFrozen, ExecutionMode::OfflineSymmetric);
    let nr7_cfg = NativeConfig::for_arm(NativeArm::Nr7L3PlusScalarL4, ExecutionMode::OfflineSymmetric);

    fn time_op<F: FnMut()>(reps: usize, mut f: F) -> (f64, f64) {
        for _ in 0..5 {
            f();
        }
        let mut samples = Vec::with_capacity(reps);
        for _ in 0..reps {
            let ts = Instant::now();
            f();
            samples.push(ts.elapsed().as_nanos() as f64 / 1_000_000.0);
        }
        samples.sort_by(|a, b| a.total_cmp(b));
        let p50 = samples[samples.len() / 2];
        let p95 = samples[((samples.len() - 1) * 95) / 100];
        (p50, p95)
    }

    // Warm up once
    {
        let mut l = AttentionExpenditureLedger::default();
        let ws = extract_borrowed_from_engine(
            "W1_shortrun", &w1_text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
            &mut fe, &mut ctx_scratch, &mut k_scratch, &mut bench_arena,
        ).unwrap();
        let _ = execute_demand_prepared(&ws, &rt.cap, true, &dd4_cfg, RawSpanCountsSource::None, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut bench_arena, &mut l);
        bench_arena.reset();
        let ws2 = extract_borrowed_from_engine(
            "W1_shortrun", &w1_text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
            &mut fe, &mut ctx_scratch, &mut k_scratch, &mut bench_arena,
        ).unwrap();
        let _ = execute_native_arena_prepared(&ws2, &rt.cap, &parent_gen, nr4_cfg, &mut bench_arena, &mut n_ledger);
        bench_arena.reset();
    }

    let (_, alloc_dd4, bytes_dd4) = measure_alloc(|| {
        let mut l = AttentionExpenditureLedger::default();
        let ws = extract_borrowed_from_engine(
            "W1_shortrun", &w1_text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
            &mut fe, &mut ctx_scratch, &mut k_scratch, &mut bench_arena,
        ).unwrap();
        let _ = execute_demand_prepared(&ws, &rt.cap, true, &dd4_cfg, RawSpanCountsSource::None, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut bench_arena, &mut l);
        bench_arena.reset();
    });
    let (_, alloc_nr4, bytes_nr4) = measure_alloc(|| {
        n_ledger.reset();
        let ws = extract_borrowed_from_engine(
            "W1_shortrun", &w1_text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
            &mut fe, &mut ctx_scratch, &mut k_scratch, &mut bench_arena,
        ).unwrap();
        let _ = execute_native_arena_prepared(&ws, &rt.cap, &parent_gen, nr4_cfg, &mut bench_arena, &mut n_ledger);
        bench_arena.reset();
    });
    let (rve3_p50, rve3_p95) = time_op(20, || {
        let _ = eng.execute_operational(&w1_text, &rt.sys, &rt.cap, true, 10_000.0);
    });
    let (dd4_p50, dd4_p95) = time_op(20, || {
        let mut l = AttentionExpenditureLedger::default();
        let ws = extract_borrowed_from_engine(
            "W1_shortrun", &w1_text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
            &mut fe, &mut ctx_scratch, &mut k_scratch, &mut bench_arena,
        ).unwrap();
        let _ = execute_demand_prepared(&ws, &rt.cap, true, &dd4_cfg, RawSpanCountsSource::None, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut bench_arena, &mut l);
        bench_arena.reset();
    });
    let (nr4_p50, nr4_p95) = time_op(20, || {
        n_ledger.reset();
        let ws = extract_borrowed_from_engine(
            "W1_shortrun", &w1_text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
            &mut fe, &mut ctx_scratch, &mut k_scratch, &mut bench_arena,
        ).unwrap();
        let _ = execute_native_arena_prepared(&ws, &rt.cap, &parent_gen, nr4_cfg, &mut bench_arena, &mut n_ledger);
        bench_arena.reset();
    });
    let (nr7_p50, nr7_p95) = time_op(20, || {
        n_ledger.reset();
        let ws = extract_borrowed_from_engine(
            "W1_shortrun", &w1_text, None, None, &rt.sys, &rt.cap, &rt.tables_e3, true,
            &mut fe, &mut ctx_scratch, &mut k_scratch, &mut bench_arena,
        ).unwrap();
        let _ = execute_native_arena_prepared(&ws, &rt.cap, &parent_gen, nr7_cfg, &mut bench_arena, &mut n_ledger);
        bench_arena.reset();
    });
    let (d8_copy_p50, d8_copy_p95) = time_op(10, || {
        let doc = discovery_virus_wm_01d_r::lifecycle::build_operational_document_from_frozen(
            "W1_shortrun".to_string(),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            w1_text.clone(),
            Vec::new(),
            Vec::new(),
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            &mut fe,
            &mut k_scratch.doc_cache,
        );
        let _ = evaluate_doc_closed_loop(
            &doc, &parent_gen, &rt.cap,
            ClosedLoopConfig { use_l1_rel: false, use_l2_compat: false, use_l3_recruit: true, l4_mode: L4Mode::ScalarGateInt1, exec_mode: ExecutionMode::OfflineSymmetric },
            false, None,
        );
    });
    let r1_secs = t_r1.elapsed().as_secs_f64();
    println!(
        "[R1] Parity 0-diffs (OFF & CAU) verified in {:.2}s | W1_shortrun p50: RV_E3={:.2}ms, DD4={:.2}ms, D8_COPY={:.2}ms, NR4_ARENA={:.2}ms (allocs={}, DD4 allocs={})",
        r1_secs, rve3_p50, dd4_p50, d8_copy_p50, nr4_p50, alloc_nr4, alloc_dd4
    );

    write_text(
        "receipts/NR0-TO-NR9-PARITY-LEDGER.json",
        &Json::obj()
            .put("parity_offline", Json::obj()
                .put("docs_checked", parity_off.docs_checked as u64)
                .put("nr4_disposition_diffs", parity_off.nr4_disposition_diffs as u64)
                .put("nr4_intervened_diffs", parity_off.nr4_intervened_diffs as u64)
                .put("nr4_postings_diffs", parity_off.nr4_postings_diffs as u64)
                .put("nr8_zero_evid_diffs", parity_off.nr8_zero_evid_diffs as u64)
                .put("nr9_disabled_diffs", parity_off.nr9_disabled_diffs as u64))
            .put("parity_causal", Json::obj()
                .put("docs_checked", parity_cau.docs_checked as u64)
                .put("nr4_disposition_diffs", parity_cau.nr4_disposition_diffs as u64)
                .put("nr4_postings_diffs", parity_cau.nr4_postings_diffs as u64))
            .put("w1_shortrun_profile", Json::obj()
                .put("RV_E3_p50_ms", rve3_p50).put("RV_E3_p95_ms", rve3_p95)
                .put("DD4_p50_ms", dd4_p50).put("DD4_p95_ms", dd4_p95)
                .put("D8_COPY_p50_ms", d8_copy_p50).put("D8_COPY_p95_ms", d8_copy_p95)
                .put("NR4_ARENA_p50_ms", nr4_p50).put("NR4_ARENA_p95_ms", nr4_p95)
                .put("NR7_ARENA_p50_ms", nr7_p50).put("NR7_ARENA_p95_ms", nr7_p95)
                .put("DD4_alloc_calls", alloc_dd4).put("DD4_alloc_bytes", bytes_dd4)
                .put("NR4_alloc_calls", alloc_nr4).put("NR4_alloc_bytes", bytes_nr4))
            .put("da_cal_nr0_to_nr9", Json::Arr(nr_rows.clone()))
            .pretty(),
    )?;

    let mut r1_md = String::new();
    r1_md.push_str("# Stage R1 · Native Zero-Copy Arena Port (`NR0..NR9`)\n\n");
    r1_md.push_str(&format!("- **D8 Parity (`DA-CAL = {}`):** Offline diffs = `{}` (postings `{}`), Causal diffs = `{}` (postings `{}`), `NR8` Zero-Evidence diffs = `{}`, `NR9` Disabled-Base diffs = `{}`.\n", parity_off.docs_checked, parity_off.nr4_disposition_diffs, parity_off.nr4_postings_diffs, parity_cau.nr4_disposition_diffs, parity_cau.nr4_postings_diffs, parity_off.nr8_zero_evid_diffs, parity_off.nr9_disabled_diffs));
    r1_md.push_str(&format!("- **`W1_shortrun` Profile (ms):** `RV_E3 p50={:.2}/p95={:.2}` | `DD4 p50={:.2}/p95={:.2}` | `D8 Copied-Doc p50={:.2}/p95={:.2}` | `NR4 Zero-Copy Arena p50={:.2}/p95={:.2}` | `NR7 p50={:.2}/p95={:.2}`\n", rve3_p50, rve3_p95, dd4_p50, dd4_p95, d8_copy_p50, d8_copy_p95, nr4_p50, nr4_p95, nr7_p50, nr7_p95));
    r1_md.push_str(&format!("- **Heap Allocs After Warmup (`W1_shortrun`):** `DD4_alloc_calls = {}` (`{} B`) vs `NR4_ARENA_alloc_calls = {}` (`{} B`)\n\n", alloc_dd4, bytes_dd4, alloc_nr4, bytes_nr4));
    r1_md.push_str("| Arm | `DA-CAL` Joint F1% | `r` | `l` | `a` | `f` | `U_event` `(lam=2)` | Postings |\n|---|---:|---:|---:|---:|---:|---:|---:|\n");
    for j in &nr_rows {
        let lbl = j.get("label").and_then(|v| v.as_str()).unwrap_or("");
        let jf = j.get("joint_f1_1_pct").and_then(|v| v.as_f64()).unwrap_or(0.0);
        let u = j.get("u_event_lambda2").and_then(|v| v.as_i64()).unwrap_or(0);
        let p = j.get("postings_retained").and_then(|v| v.as_u64()).unwrap_or(0);
        let g = |k: &str| j.get(k).and_then(|v| v.as_u64()).unwrap_or(0);
        r1_md.push_str(&format!("| `{lbl}` | {jf:.3} | {} | {} | {} | {} | {u:+} | {p} |\n", g("r"), g("l"), g("a"), g("f")));
    }
    write_text("reports/NATIVE-ARENA-PORT-PARITY-AND-PROFILE.md", &r1_md)?;

    // ========================================================================
    // STAGE R2: 4-World Corruption Attribution & Bounded Intervention Authority
    // ========================================================================
    let t_r2 = Instant::now();
    let r2_report = run_r2_calibration_and_audit(&acq, &cal_tune, &cal_freeze, &parent_gen, &rt.cap);
    assert!(r2_report.invariants.all_passed, "R2 Integrity Invariants must pass");
    let r2_bulk_path = write_bank_text(
        "traces",
        "R2-RI-SUITE-ROWS.json",
        &Json::Arr(r2_report.ri_suite_rows.iter().map(|r| r.to_json()).collect()).pretty(),
    )?;
    write_text(
        "receipts/INTEGRITY-INVARIANCE-MATRIX.json",
        &r2_report
            .to_json()
            .put("ri_suite_bulk_path", r2_bulk_path.as_str())
            .pretty(),
    )?;
    let mut r2_md = String::new();
    r2_md.push_str("# Stage R2 · 4-World Corruption Attribution (`W0..W3 + NM`) & Bounded Intervention Authority (`EI0..EI6`)\n\n");
    r2_md.push_str(&format!("- **Calibrated `EI5` Authority (`CAL_TUNE = 69`, `{}` grid configs):** `b_g = {:.2}`, `clip_b = {:.2}`, `tau_disagree_stop = {:.2}`, `tau_ig_ceil = {:.2}`, `single_group_damp = {:.2}`\n", r2_report.calibration_candidates_evaluated, r2_report.calibrated_config.b_g, r2_report.calibrated_config.clip_b, r2_report.calibrated_config.tau_disagree_stop, r2_report.calibrated_config.tau_ig_ceil, r2_report.calibrated_config.single_group_damp));
    r2_md.push_str(&format!("- **Mathematical Invariants Passed (`all_passed={}`):** 10x Dup Diff = `{:.6}` (`0` flips vs `EI0` `{:.5}` / `{}` flips), NaN Rejected = `{}`, `2kb` Violations = `{}`, `b_g` Monotonicity Max Violation = `{:.6}`, Operational Twins Iso Max Diff = `{:.6}`\n\n", r2_report.invariants.all_passed, r2_report.invariants.dup_10x_max_dz_diff, r2_report.invariants.ei0_dup_10x_max_dz_diff, r2_report.invariants.ei0_dup_10x_disp_flips, r2_report.invariants.nan_rejected_count, r2_report.invariants.bound_2kb_violations, r2_report.invariants.monotone_bg_max_violation, r2_report.invariants.operational_twin_iso_max_diff));
    r2_md.push_str("## Clean-vs-Corrupt Authority Pareto (`CAL_TUNE = 69`, `RI01..RI15` x `[0%, 10%, 25%, 35%]`)\n\n");
    r2_md.push_str("| Authority Arm | Clean F1% | Clean `D_ev` | Clean `U_ev` | `W1` Mean `E_prop` | `W1` Max `E_prop` | `W2` Rec pp | `W3` vs NM pp | Stop Corrupt % |\n|---|---:|---:|---:|---:|---:|---:|---:|---:|\n");
    for row in &r2_report.pareto_frontier {
        r2_md.push_str(&format!("| `{}` | {:.3} | {} | {:+} | {:+.2} | {:+} | {:+.3} | {:+.3} | {:.2} |\n",
            row.arm.as_str(), row.clean_joint_f1_pct, row.clean_d_event, row.clean_u_event_lam2,
            row.w1_mean_e_prop_d_event, row.w1_max_e_prop_d_event, row.w2_mean_recovery_pp,
            row.w3_mean_f1_pp_vs_nomem, row.authority_stop_rate_corrupt_pct));
    }
    write_text("reports/EXPERIENCE-CORRUPTION-AND-AUTHORITY-AUDIT.md", &r2_md)?;
    println!("[R2] Calibration + 4-world RI01..RI15 complete in {:.2}s!", t_r2.elapsed().as_secs_f64());

    // ========================================================================
    // STAGE R3: Counterfactual Action Forks, Consequence Vectors, Certified Stop & MIN Factorial
    // ========================================================================
    let t_r3 = Instant::now();
    let acq_traces = extract_r3_traces_for_partition(&acq, &rt.cap, ExecutionMode::OfflineSymmetric);
    let cal_traces = extract_r3_traces_for_partition(&cal, &rt.cap, ExecutionMode::OfflineSymmetric);

    let forks_acq = summarize_action_forks(&acq_traces, DEFAULT_COST_MU, "DA-ACQ");
    let forks_cal = summarize_action_forks(&cal_traces, DEFAULT_COST_MU, "DA-CAL");
    let (conseq_suite, conseq_report) = discovery_virus_wm_01d_r::wm01dr_r3_counterfactual::fit_and_eval_consequence_models(&acq_traces, &cal_traces, &rt.cap, DEFAULT_COST_MU)?;
    let frontier_report = evaluate_matched_budget_frontier(&acq_traces, &cal_traces, &conseq_suite, &rt.cap, DEFAULT_COST_MU)?;
    let stop_report = run_certified_stopping_audit(&cal, &rt.cap);
    assert!(stop_report.all_sound_zero_false_certs, "Certified stopping must have 0 false certificates");
    let (r3_bundle, min_steps) = run_minimal_composition_factorial(&acq, &cal, &acq_traces, &cal_traces, &rt.cap, DEFAULT_COST_MU)?;

    let r3_bulk_path = write_bank_text(
        "traces",
        "R3-ACTION-TRACE-SUMMARY.json",
        &Json::obj()
            .put("acq_traces_count", acq_traces.len() as u64)
            .put("cal_traces_count", cal_traces.len() as u64)
            .put("forks_da_acq", Json::Arr(forks_acq.clone()))
            .put("forks_da_cal", Json::Arr(forks_cal.clone()))
            .put("ce_cal_freeze_rows", Json::Arr(conseq_report.ce_cal_freeze_rows.clone()))
            .put("rc_matched_budget_summary", Json::Arr(frontier_report.rc_summary_rows.clone()))
            .put("cs_stopping_rows", Json::Arr(stop_report.cs_rows.clone()))
            .pretty(),
    )?;

    let mut r3_md = String::new();
    r3_md.push_str("# Stage R3 · Canonical Action Forks (`DR-A0..DR-A6`), Consequence Vectors (`CE0..CE6`) & Matched-Budget Frontier (`RC0..RC11`)\n\n");
    r3_md.push_str(&format!("- **Strictly Pre-Action Features (`D_PRE_ACTION = 40`)**, `mu = {:.4}`, Max Empirical Budget Deviation = `{:.5} pp` (target `<= 0.50 pp`).\n\n```json\n{}\n```\n\n## `CAL_FREEZE (94)` Consequence Predictor Evaluation\n\n```json\n{}\n```\n\n## Matched-Budget Summary (`10%..100%`)\n\n```json\n{}\n```\n",
        DEFAULT_COST_MU, frontier_report.max_budget_deviation_pp,
        Json::Arr(forks_cal).pretty(), Json::Arr(conseq_report.ce_cal_freeze_rows.clone()).pretty(),
        Json::Arr(frontier_report.rc_summary_rows.clone()).pretty()));
    write_text("reports/COUNTERFACTUAL-CONSEQUENCE-AND-BUDGET-FRONTIER.md", &r3_md)?;

    let mut cs_md = String::new();
    cs_md.push_str("# Stage R3 · Sound Certified Computational Stopping (`CS0..CS7`)\n\n");
    cs_md.push_str(&format!("- **Zero False Certificates Verified (`all_sound_zero_false_certs = {}`)**\n", stop_report.all_sound_zero_false_certs));
    cs_md.push_str(&format!("- **Causal Continuation Check:** Broken write-skip diffs = `{}` vs Fixed keep-Pass-1-write diffs = `{}`\n\n```json\n{}\n```\n",
        stop_report.causal_broken_write_skip_diffs, stop_report.causal_fixed_write_keep_diffs,
        Json::Arr(stop_report.cs_rows.clone()).pretty()));
    write_text("reports/CERTIFIED-STOPPING-AUDIT.md", &cs_md)?;

    let mut min_md = String::new();
    min_md.push_str("# Stage R3 · Minimal Composition Factorial (`MIN0..MIN8` on `DA-CAL 163`)\n\n");
    min_md.push_str("| Step / Arm | `DA-CAL` Joint F1% | `dF1` vs Frozen | `dF1` vs `DD4` (`95% CI`) | `r/l/a/f` | `D_ev` | `U_ev` | `CRAFT +JFP` | Postings | `STOP_CERT %` |\n|---|---:|---:|---|---:|---:|---:|---:|---:|---:|\n");
    for s in &min_steps {
        let m = &s.cal_full_metrics;
        let u = (m.joint_r as i64 + m.joint_f as i64) - 2 * (m.joint_l as i64 + m.joint_a as i64);
        min_md.push_str(&format!("| `{}` | {:.3} | {:+.3} | {:+.3} `[{:+.3}, {:+.3}]` | `{}/{}/{}/{}` | {} | {:+} | {} | {} | {:.2} |\n",
            s.arm_id, m.joint_f1_1 * 100.0, s.bootstrap_vs_frozen_full.delta_joint_f1_pp_mean,
            s.bootstrap_vs_dd4_full.delta_joint_f1_pp_mean, s.bootstrap_vs_dd4_full.ci95_low_pp,
            s.bootstrap_vs_dd4_full.ci95_high_pp, m.joint_r, m.joint_l, m.joint_a, m.joint_f,
            m.damage_d, u, m.craft_added_joint_fp, s.cal_full_postings, s.certified_stop_pct));
    }
    write_text("reports/MINIMAL-COMPOSITION-FACTORIAL.md", &min_md)?;
    println!("[R3] Forks + Consequence + Stopping + MIN0..MIN8 complete in {:.2}s!", t_r3.elapsed().as_secs_f64());

    // ========================================================================
    // FREEZE `.wm01drgen` & WRITE PRE-SELECT FREEZE MANIFESTS (ZERO DA-SELECT!)
    // ========================================================================
    let active_cfg = Wm01drActiveConfig::from_calibrated(&r2_report.calibrated_config, DEFAULT_COST_MU, 0.35);
    let cand_gen = Wm01drLearnedGeneration::build(
        "wm01dr_cand_conseq_ei5_cert_scalarl4_v1",
        &parent_file_sha,
        &r3_bundle.consequence_suite,
        &r3_bundle.direct_l3_model,
        &r3_bundle.gate_e_model,
        &r3_bundle.l4_class_heads,
        active_cfg,
    )?;
    let encoded = cand_gen.encode_bytes()?;
    let gen_bank_path = Path::new(DV_WM01DR_BANK_ROOT).join("generations").join("wm01dr_cand.wm01drgen");
    fs::write(&gen_bank_path, &encoded).map_err(|e| format!("write wm01drgen: {e}"))?;
    let gen_file_sha = sha256::digest_hex(&encoded);

    // Lifecycle check: load & verify roundtrip, reject tampered checksum, bind & rollback!
    let mut gmgr = Wm01drGenerationManager::new();
    let decoded = gmgr.load_and_verify(&gen_bank_path)?;
    assert_eq!(decoded.payload_sha256, cand_gen.payload_sha256);
    let mut tampered = encoded.clone();
    tampered[20] ^= 0x5A;
    assert!(Wm01drLearnedGeneration::decode_bytes(&tampered).is_err(), "tampered wm01drgen must fail checksum");
    gmgr.bind_active(decoded.clone(), false)?;
    gmgr.rollback()?;
    assert!(gmgr.rolled_back_to_parent);
    gmgr.bind_active(decoded.clone(), false)?;

    // Evaluate frozen integrated `wm01dr_cand` via zero-copy `evaluate_wm01dr_on_op_doc` on DA-CAL
    let mut eval_arena = DemandScratchArena::new();
    let mut eval_ledger = Wm01drNativeLedger::default();
    let mut cal_off_cnts = Vec::new();
    let mut cal_cau_cnts = Vec::new();
    let mut post_off = 0u64;
    let mut post_cau = 0u64;
    for (doc, truth) in cal.op_docs.iter().zip(cal.truths.iter()) {
        eval_ledger.reset();
        let d_off = evaluate_wm01dr_on_op_doc(doc, &rt.cap, &decoded, ExecutionMode::OfflineSymmetric, false, false, &mut eval_arena, &mut eval_ledger).map_err(|e| e.to_string())?;
        post_off += eval_ledger.postings_retained;
        cal_off_cnts.push(score_dispositions_on_doc(truth, &doc.candidates, &d_off));

        eval_ledger.reset();
        let d_cau = evaluate_wm01dr_on_op_doc(doc, &rt.cap, &decoded, ExecutionMode::CausalPrefixOnly, false, false, &mut eval_arena, &mut eval_ledger).map_err(|e| e.to_string())?;
        post_cau += eval_ledger.postings_retained;
        cal_cau_cnts.push(score_dispositions_on_doc(truth, &doc.candidates, &d_cau));

        let d_zero = evaluate_wm01dr_on_op_doc(doc, &rt.cap, &decoded, ExecutionMode::OfflineSymmetric, true, false, &mut eval_arena, &mut eval_ledger).map_err(|e| e.to_string())?;
        assert!(d_zero.iter().zip(doc.candidates.iter()).all(|(&(dp, g), c)| dp == c.frozen_disposition && !g));
    }
    let cal_off_agg = aggregate_counts("WDR_CAND_NATIVE_OFFLINE_DA_CAL", &cal_off_cnts);
    let cal_cau_agg = aggregate_counts("WDR_CAND_NATIVE_CAUSAL_DA_CAL", &cal_cau_cnts);
    println!(
        "[FROZEN CAND ON DA-CAL] OFF JointF1={:.3}% (r={},l={},a={},f={}, post={}) | CAU JointF1={:.3}% (r={},l={},a={},f={}, post={})",
        cal_off_agg.joint_f1_1 * 100.0, cal_off_agg.joint_r, cal_off_agg.joint_l, cal_off_agg.joint_a, cal_off_agg.joint_f, post_off,
        cal_cau_agg.joint_f1_1 * 100.0, cal_cau_agg.joint_r, cal_cau_agg.joint_l, cal_cau_agg.joint_a, cal_cau_agg.joint_f, post_cau,
    );

    let cap_desc = decoded.capability_descriptor_json(&gen_file_sha, encoded.len());
    write_text("artifacts/COMPUTATIONAL-CAPABILITY-DESCRIPTOR.json", &cap_desc.pretty())?;
    write_text(
        "receipts/TRAINING-EXPENDITURE-LEDGER.json",
        &Json::obj()
            .put("r1_wall_seconds", r1_secs)
            .put("r2_wall_seconds", t_r2.elapsed().as_secs_f64())
            .put("r3_wall_seconds", t_r3.elapsed().as_secs_f64())
            .put("total_r1_r3_wall_seconds", t_total.elapsed().as_secs_f64())
            .put("training_partition_docs", acq.op_docs.len() as u64)
            .put("calibration_partition_docs", cal.op_docs.len() as u64)
            .put("cal_tune_docs", cal_tune.op_docs.len() as u64)
            .put("cal_freeze_docs", cal_freeze.op_docs.len() as u64)
            .put("da_select_opened", false)
            .put("hardware", "Single-threaded Windows CPU release binary (zero GPU)")
            .put("r3_trace_bulk_path", r3_bulk_path.as_str())
            .pretty(),
    )?;

    write_text(
        "manifests/STATISTICAL-PRECOMMITMENT.json",
        &Json::obj()
            .put("status", "LOCKED_BEFORE_DA_SELECT")
            .put("primary_endpoint", "U_event = (r + f) - lambda_d * (l + a), lambda_d = 2.0")
            .put("secondary_endpoints", Json::Arr(vec![
                Json::Str("Joint micro-F1 delta (pp) with 0.20 pp noninferiority margin vs DD4".into()),
                Json::Str("Damage D_event = l + a and D_unique".into()),
                Json::Str("CRAFT added exact & joint FP guardrail == 0".into()),
                Json::Str("Retained read postings & solo physical latency / heap allocs".into()),
                Json::Str("W1 Propagation Excess E_prop = D_W1 - D_W0 under RI01..RI15".into()),
            ]))
            .put("bootstrap_iters", 2000u64)
            .put("bootstrap_seed", 20261207u64)
            .put("noninferiority_margin_pp", 0.20)
            .pretty(),
    )?;

    write_text(
        "manifests/FINAL-POLICY-FREEZE.json",
        &Json::obj()
            .put("status", "FROZEN_BEFORE_DA_SELECT")
            .put("policy_id", decoded.policy_id.as_str())
            .put("generation_file", gen_bank_path.to_string_lossy().as_ref())
            .put("generation_file_sha256", gen_file_sha.as_str())
            .put("generation_payload_sha256", decoded.payload_sha256.as_str())
            .put("active_weights_bytes", decoded.active_weights_bytes() as u64)
            .put("diagnostic_weights_bytes", decoded.diagnostic_weights_bytes() as u64)
            .put("authority_config", r2_report.calibrated_config.to_json())
            .put("da_cal_frozen_verification_off", metrics_row(&cal_off_agg, post_off, "arm", "WDR_CAND_NATIVE_OFFLINE"))
            .put("da_cal_frozen_verification_cau", metrics_row(&cal_cau_agg, post_cau, "arm", "WDR_CAND_NATIVE_CAUSAL"))
            .put("min_factorial_da_cal", Json::Arr(min_steps.iter().map(|s| s.to_json()).collect()))
            .pretty(),
    )?;

    println!("[R1-R3] All R1-R3 artifacts + wm01dr_cand.wm01drgen + FINAL-POLICY-FREEZE written cleanly in {:.2}s!", t_total.elapsed().as_secs_f64());
    Ok(())
}
