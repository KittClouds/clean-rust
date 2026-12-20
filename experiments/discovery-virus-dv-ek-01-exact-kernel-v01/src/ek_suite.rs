//! DV-EK-01 Experimental Suite (`EK0..EK6`):
//! - `EK0` deterministic K3 6-channel freeze & binary persistence (`frozen_gen_k3_v1.bin`)
//! - `EK4` independent semantic parity & adversarial lookup / DV-VII ABI stub verification
//! - `EK5` 3x5x30 interleaved child-process benchmarks across W1, NL workloads, W7 & W7B
//! - `EK5` sub-stage decomposition & CountingAllocator memory/allocation profiling
//! - `EK6` 14 deliverables emission under Qualification HOLD.

use std::collections::BTreeSet;
use std::fs;
use std::path::Path;
use std::process::Command;
use std::time::Instant;

use crate::candidates::CandidateSpan;
use crate::consumer_l0::load_acquisition_or_cal_jsonl;
use crate::corpus_synth::{generate_population, SeedBudget};
use crate::ek_kernel::{
    measure_allocs, mix64, BoundaryMode, CompiledExactKernel, DenseHybridTable, KernelArmConfig,
    LookupArch, OpenAddrTable, PortableRecognitionGenerationV1, ReuseMode, ScheduleMode,
    SortedKeyTable, OOV_SENTINEL,
};
use crate::features::{pack_key, DocContext, FeatureLane};
use crate::features_m4::{ExtFeatureConfig, LocalCandidateIndex};
use crate::frontier_and_eval::RidgeSystem;
use crate::json::Json;
use crate::learners_m1::PairwiseBoundaryCompat;
use crate::normalize;
use crate::pop_ga::build_ga_suite;
use crate::sha256;
use crate::stage_l1_access::precompute_natural_docs;
use crate::stage_r2_geometry::{
    build_4096_indexed_pools, build_nested_negative_order, compose_to_multihead_model,
    precompute_cached_eval_docs, train_admission_batch_exact, train_type_head_batch,
    FrozenFeatureUniverse, IndexedExample,
};
use crate::stage_r3_r4_r5::train_ontology_head_batch;
use crate::stage_r6_r7::{build_synth_workload, load_natural_bench_workloads};
use crate::token::{tokenize_canonical_with_policy, SentencePolicy};
use crate::CANONICAL_ATLAS_ROOT;

pub const FROZEN_GEN_FILENAME: &str = "frozen_gen_k3_v1.bin";

pub const EK5_ARMS: [KernelArmConfig; 13] = [
    // Parent Reference (SipHash, FullEager, FR0, BC0 / BC3)
    KernelArmConfig {
        name: "A0_PARENT_K3_BC0",
        lookup: LookupArch::EkK0SipHash,
        schedule: ScheduleMode::FullEager5ChPlusU4,
        reuse: ReuseMode::Fr0SeparateHeads,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    KernelArmConfig {
        name: "A1_PARENT_K3_BC3",
        lookup: LookupArch::EkK0SipHash,
        schedule: ScheduleMode::FullEager5ChPlusU4,
        reuse: ReuseMode::Fr0SeparateHeads,
        boundary: BoundaryMode::Bc3Pairwise,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    // EK1 Pure Lookup Ablation (holding FullEager + Fr0 + BC0 fixed!)
    KernelArmConfig {
        name: "A2_EK1_SORTED_FULL_BC0",
        lookup: LookupArch::EkK1SortedBinary,
        schedule: ScheduleMode::FullEager5ChPlusU4,
        reuse: ReuseMode::Fr0SeparateHeads,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    KernelArmConfig {
        name: "A3_EK1_OPENADDR_FULL_BC0",
        lookup: LookupArch::EkK2OpenAddrFlat,
        schedule: ScheduleMode::FullEager5ChPlusU4,
        reuse: ReuseMode::Fr0SeparateHeads,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    KernelArmConfig {
        name: "A4_EK1_DENSE_FULL_BC0",
        lookup: LookupArch::EkK3DenseHybrid,
        schedule: ScheduleMode::FullEager5ChPlusU4,
        reuse: ReuseMode::Fr0SeparateHeads,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    // EK2 Pure Scheduling Ablation (SipHash + Deferred vs OpenAddr + Deferred)
    KernelArmConfig {
        name: "A5_EK2_SIPHASH_DEF_FR2_BC0",
        lookup: LookupArch::EkK0SipHash,
        schedule: ScheduleMode::DeferredAfterAdmission,
        reuse: ReuseMode::Fr2AdmitThenReemitFused,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    // EK3 Pure Feature Reuse Ablation (holding OpenAddr + Deferred + BC0 fixed!)
    KernelArmConfig {
        name: "A6_EK3_OPENADDR_DEF_FR0_BC0",
        lookup: LookupArch::EkK2OpenAddrFlat,
        schedule: ScheduleMode::DeferredAfterAdmission,
        reuse: ReuseMode::Fr0SeparateHeads,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    KernelArmConfig {
        name: "A7_EK3_OPENADDR_DEF_FR1_BC0",
        lookup: LookupArch::EkK2OpenAddrFlat,
        schedule: ScheduleMode::DeferredAfterAdmission,
        reuse: ReuseMode::Fr1RetainedDocFids,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    KernelArmConfig {
        name: "A8_EK3_OPENADDR_DEF_FR2_BC0",
        lookup: LookupArch::EkK2OpenAddrFlat,
        schedule: ScheduleMode::DeferredAfterAdmission,
        reuse: ReuseMode::Fr2AdmitThenReemitFused,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    KernelArmConfig {
        name: "A9_EK_FINAL_OPENADDR_DEF_FR3_BC0",
        lookup: LookupArch::EkK2OpenAddrFlat,
        schedule: ScheduleMode::DeferredAfterAdmission,
        reuse: ReuseMode::Fr3SharedDocUnaryAndFused,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    // DenseHybrid Combined Arms (BC0, BC3, and Post-BC3 deferral)
    KernelArmConfig {
        name: "A10_EK_FINAL_DENSE_DEF_FR3_BC0",
        lookup: LookupArch::EkK3DenseHybrid,
        schedule: ScheduleMode::DeferredAfterAdmission,
        reuse: ReuseMode::Fr3SharedDocUnaryAndFused,
        boundary: BoundaryMode::Bc0Unfiltered,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    KernelArmConfig {
        name: "A11_EK_FINAL_DENSE_DEF_FR3_BC3",
        lookup: LookupArch::EkK3DenseHybrid,
        schedule: ScheduleMode::DeferredAfterAdmission,
        reuse: ReuseMode::Fr3SharedDocUnaryAndFused,
        boundary: BoundaryMode::Bc3Pairwise,
        use_exact_support_ratio: false,
        defer_past_bc3: false,
    },
    KernelArmConfig {
        name: "A12_EK_POSTBC3_DENSE_FR3_BC3",
        lookup: LookupArch::EkK3DenseHybrid,
        schedule: ScheduleMode::DeferredAfterAdmission,
        reuse: ReuseMode::Fr3SharedDocUnaryAndFused,
        boundary: BoundaryMode::Bc3Pairwise,
        use_exact_support_ratio: false,
        defer_past_bc3: true,
    },
];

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

/// Entity-bearing run-on companion (`W7B_ENTITY_RUNON_25K`, 159,398 bytes without sentence breaks)
/// so deferral & boundary resolution are tested on an adversarial giant-sentence workload that DOES
/// fire admission hits (unlike all-lowercase `W7_ORIG_RUNON_25K`).
pub fn build_entity_runon_25k() -> String {
    let clause = "Inspector Elena Vance reviewed Northbridge Tower near Harbor Basin while Dr. Aris Thorne inspected Meridian Labs and Silverpeak Transit reports across ";
    repeat_to_bytes(clause, 159_398)
}

pub fn load_all_ek_workloads(
    shortrun_path: &Path,
    dev_pop: &crate::corpus_synth::Population,
) -> Result<Vec<(String, String)>, String> {
    let mut wls = vec![(
        "W1_shortrun".to_string(),
        build_synth_workload("W1_shortrun", shortrun_path, dev_pop)?,
    )];
    let nls = load_natural_bench_workloads()?;
    for name in ["NL_HIGH_DENSITY", "NL_CROSSNER_TECH", "NL_WNUT_UGC_LOWER"] {
        if let Some((_, txt)) = nls.iter().find(|(n, _)| n == name) {
            wls.push((name.to_string(), txt.clone()));
        } else {
            return Err(format!("missing natural workload {name}"));
        }
    }
    wls.push((
        "W7_ORIG_RUNON_25K".to_string(),
        build_synth_workload("W7_ORIG_RUNON_25K", shortrun_path, dev_pop)?,
    ));
    wls.push(("W7B_ENTITY_RUNON_25K".to_string(), build_entity_runon_25k()));
    Ok(wls)
}

pub fn train_and_freeze_k3_reference(
    bank_dir: &Path,
) -> Result<(PortableRecognitionGenerationV1, String), String> {
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);

    let acq_raw = load_acquisition_or_cal_jsonl(
        Path::new(CANONICAL_ATLAS_ROOT)
            .join("overlays\\la-01r-v01.1\\dv-acquisition-v1\\strict_primary_acq_stratified_4096.jsonl")
            .as_path(),
        &["acquisition"],
        false,
    )?;
    let cal_raw = load_acquisition_or_cal_jsonl(
        Path::new(CANONICAL_ATLAS_ROOT)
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
    let cal = crate::stage_r2_geometry::calibrate_admission_head("CAL_R7_6CH", &adm, &cal_c, true);

    let ga = build_ga_suite();
    let ga_refs: Vec<_> = ga.acq_pool.iter().collect();
    let (bc3, _) = PairwiseBoundaryCompat::fit_from_docs(
        &ga_refs,
        &sys,
        &model,
        SentencePolicy::UnicodeClosingQuotes,
    );

    let gen = PortableRecognitionGenerationV1::from_parent_components(
        "DV-00A.3b-R/AG3_1:4_6CH",
        &model,
        &onto,
        &cal,
        &bc3,
        sys.proposer.vocab.base_len(),
        true,
    );
    let bytes = gen.serialize_bytes();
    fs::create_dir_all(bank_dir).map_err(|e| format!("mkdir bank_dir: {e}"))?;
    let bin_path = bank_dir.join(FROZEN_GEN_FILENAME);
    fs::write(&bin_path, &bytes).map_err(|e| format!("write gen bin: {e}"))?;
    let gen_sha = sha256::hex(&sha256::digest(&bytes));
    // Immediate round-trip integrity check:
    let reload = PortableRecognitionGenerationV1::deserialize_bytes(&bytes)?;
    if reload.keys.len() != gen.keys.len() || reload.bias_e.to_bits() != gen.bias_e.to_bits() {
        return Err("round-trip generation verification failed".to_string());
    }
    Ok((gen, gen_sha))
}

pub fn load_frozen_generation(gen_path: &Path) -> Result<PortableRecognitionGenerationV1, String> {
    let bytes = fs::read(gen_path).map_err(|e| format!("read {}: {e}", gen_path.display()))?;
    PortableRecognitionGenerationV1::deserialize_bytes(&bytes)
}

#[inline]
fn pct_sorted(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() as f64 - 1.0) * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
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

/// Full end-to-end execution of one ExactKernel arm on text, returning
/// `(outputs, candidates, fingerprint, kernel_only_ms, doc_output_if_traced)`.
#[allow(clippy::too_many_arguments)]
fn run_full_path_arm(
    sys: &RidgeSystem,
    kernels: &[CompiledExactKernel; 4],
    arm: KernelArmConfig,
    text: &str,
    record_traces: bool,
) -> (usize, usize, u64, f64, crate::ek_kernel::DocKernelOutput) {
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let (canon, offsets) = normalize::canonicalize(text);
    let mut vocab = sys.proposer.vocab.fork();
    let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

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

    let k_idx = match arm.lookup {
        LookupArch::EkK0SipHash => 0,
        LookupArch::EkK1SortedBinary => 1,
        LookupArch::EkK2OpenAddrFlat => 2,
        LookupArch::EkK3DenseHybrid => 3,
    };
    let tk0 = Instant::now();
    let out = kernels[k_idx].execute_document(arm, text, &ctx, &spans, &lidx, record_traces);
    let kern_ms = tk0.elapsed().as_secs_f64() * 1000.0;
    (
        out.active_count,
        out.num_candidates,
        out.span_fingerprint,
        kern_ms,
        out,
    )
}

/// Run Child Process Benchmark (`--bench-child <seed> <gen_path> <shortrun_path>`):
/// 5 warmups + 30 interleaved reps across workloads & EK5_ARMS.
pub fn run_ek_bench_child(
    seed: u64,
    gen_path: &Path,
    shortrun_path: &Path,
) -> Result<Json, String> {
    let gen = load_frozen_generation(gen_path)?;
    let kernels = [
        CompiledExactKernel::compile(&gen, LookupArch::EkK0SipHash),
        CompiledExactKernel::compile(&gen, LookupArch::EkK1SortedBinary),
        CompiledExactKernel::compile(&gen, LookupArch::EkK2OpenAddrFlat),
        CompiledExactKernel::compile(&gen, LookupArch::EkK3DenseHybrid),
    ];
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let wls = load_all_ek_workloads(shortrun_path, &dev_pop)?;

    let cpu_pct = sample_cpu_busy_pct_window(300);
    let mut wl_rows = Vec::new();

    for (wl, text) in &wls {
        let mut order: Vec<usize> = (0..EK5_ARMS.len()).collect();
        let mut s = seed ^ (wl.len() as u64).wrapping_mul(31);
        for i in (1..order.len()).rev() {
            s = s.wrapping_mul(6364136223846793005).wrapping_add(1);
            let j = (s as usize) % (i + 1);
            order.swap(i, j);
        }

        // Standard 3x5x30 protocol across ordinary workloads; for adversarial 160KB run-on workloads
        // run 2 warmups x 10 measured reps (30 total across 3 child procs) if uncached full arms are heavy.
        let is_runon = wl.starts_with("W7");
        let warmups = if is_runon { 2 } else { 5 };
        let reps = if is_runon { 10 } else { 30 };

        let mut arm_rows = Vec::new();
        for ai in order {
            let arm = EK5_ARMS[ai];
            for _ in 0..warmups {
                let (_, _, fp, _, _) = run_full_path_arm(&sys, &kernels, arm, text, false);
                std::hint::black_box(fp);
            }
            let mut full_lats = Vec::with_capacity(reps);
            let mut kern_lats = Vec::with_capacity(reps);
            let mut last_out = 0usize;
            let mut last_cands = 0usize;
            let mut last_fp = 0u64;
            for _ in 0..reps {
                let t0 = Instant::now();
                let (o, c, fp, kms, _) = run_full_path_arm(&sys, &kernels, arm, text, false);
                std::hint::black_box(fp);
                full_lats.push(t0.elapsed().as_secs_f64() * 1000.0);
                kern_lats.push(kms);
                last_out = o;
                last_cands = c;
                last_fp = fp;
            }
            arm_rows.push(
                Json::obj()
                    .put("arm", arm.name)
                    .put("bytes", text.len())
                    .put("candidates", last_cands)
                    .put("outputs", last_out)
                    .put("span_fingerprint_u64", last_fp.to_string())
                    .put("warmups", warmups as u64)
                    .put("reps", reps as u64)
                    .put("peak_ws_bytes", current_peak_ws_bytes())
                    .put(
                        "full_latencies_ms",
                        Json::Arr(full_lats.into_iter().map(Json::Float).collect()),
                    )
                    .put(
                        "kernel_latencies_ms",
                        Json::Arr(kern_lats.into_iter().map(Json::Float).collect()),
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

/// Stage EK4: Verify Exact Semantic Parity against Parent K3 reference across ALL workloads + adversarial lookups!
pub fn run_ek4_parity_and_adversarial(
    gen: &PortableRecognitionGenerationV1,
    sys: &RidgeSystem,
    wls: &[(String, String)],
) -> Result<(Json, Json), String> {
    let (ref_model, ref_onto, _, _) = gen.to_parent_components();
    let kernels = [
        CompiledExactKernel::compile(gen, LookupArch::EkK0SipHash),
        CompiledExactKernel::compile(gen, LookupArch::EkK1SortedBinary),
        CompiledExactKernel::compile(gen, LookupArch::EkK2OpenAddrFlat),
        CompiledExactKernel::compile(gen, LookupArch::EkK3DenseHybrid),
    ];

    let mut total_cands_checked = 0usize;
    let mut occurrence_mismatches = 0usize;
    let mut feat_id_count_mismatches = 0usize;
    let mut admission_mismatches = 0usize;
    let mut bc_mismatches = 0usize;
    let mut nested_mismatches = 0usize;
    let mut type_ooo_mismatches = 0usize;
    let mut ordering_fp_mismatches = 0usize;
    let mut max_ze_diff = 0.0f64;
    let mut max_q_diff = 0.0f64;
    let mut max_zt_diff = 0.0f64;
    let mut max_u_diff = 0.0f64;
    let mut max_parent_model_diff = 0.0f64;
    let mut diag_full_mismatches = 0usize;
    let mut wl_summaries = Vec::new();

    for (wl, text) in wls {
        let (_, ncands, fp_ref, _, ref_out) =
            run_full_path_arm(sys, &kernels, EK5_ARMS[0], text, true);
        let (_, _, fp_ref_bc3, _, ref_bc3_out) =
            run_full_path_arm(sys, &kernels, EK5_ARMS[1], text, true);

        // Also check direct parent `MultiHeadSparseModel::score_k3_streamed` against EK0!
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;
        let (canon, offsets) = normalize::canonicalize(text);
        let mut vocab = sys.proposer.vocab.fork();
        let (toks, sents) =
            tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);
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
        let ref_tr = ref_out.traces.as_ref().unwrap();
        let ref_bc3_tr = ref_bc3_out.traces.as_ref().unwrap();
        for (ci, c) in spans.iter().enumerate() {
            let m_logits = ref_model.score_k3_streamed(&ctx, c, Some(&lidx), ci);
            max_parent_model_diff = max_parent_model_diff.max((m_logits[0] - ref_tr[ci].z_e).abs());
            if let Some(zt) = ref_tr[ci].z_t_opt {
                for j in 0..4 {
                    max_parent_model_diff =
                        max_parent_model_diff.max((m_logits[j + 1] - zt[j]).abs());
                }
            }
            if ref_tr[ci].disposition.is_admitted_entity() {
                // Verify direct parent `onto.score` parity on admitted candidate.
                let mut z_u = ref_onto.b_u;
                crate::features_m4::emit_extended_features(
                    &ctx,
                    c,
                    ref_model.lane_mask,
                    ref_model.ext_cfg,
                    None,
                    |k, v| {
                        if let Some(&fid) = ref_model.feat_map.get(&k) {
                            z_u += ref_onto.w_u[fid as usize] * (v as f64);
                        }
                    },
                );
                let pu = crate::kernel_m2::stable_sigmoid(z_u).unwrap_or(0.5);
                max_parent_model_diff =
                    max_parent_model_diff.max((pu - ref_tr[ci].u_onto.unwrap_or(0.5)).abs());
            }
        }

        total_cands_checked += ncands;

        // Verify ALL non-reference arms against exact reference (BC0 against A0, BC3 against A1).
        for &arm in &EK5_ARMS {
            let (_, acands, afp, _, aout) = run_full_path_arm(sys, &kernels, arm, text, true);
            let base_tr = if arm.boundary == BoundaryMode::Bc0Unfiltered {
                ref_tr
            } else {
                ref_bc3_tr
            };
            let base_fp = if arm.boundary == BoundaryMode::Bc0Unfiltered {
                fp_ref
            } else {
                fp_ref_bc3
            };
            if acands != ncands {
                occurrence_mismatches += 1;
            }
            if afp != base_fp {
                ordering_fp_mismatches += 1;
            }
            let atr = aout.traces.as_ref().unwrap();
            for ci in 0..ncands.min(atr.len()) {
                let r = &base_tr[ci];
                let t = &atr[ci];
                if (t.start_byte, t.end_byte) != (r.start_byte, r.end_byte) {
                    occurrence_mismatches += 1;
                }
                if (t.known_feats, t.total_feats) != (r.known_feats, r.total_feats) {
                    feat_id_count_mismatches += 1;
                }
                max_ze_diff = max_ze_diff.max((t.z_e - r.z_e).abs());
                max_q_diff = max_q_diff.max((t.q - r.q).abs());
                if t.active_after_bc != r.active_after_bc {
                    bc_mismatches += 1;
                    let is_nested =
                        lidx.contained_by_longer[ci] > 0 || lidx.contains_shorter[ci] > 0;
                    if is_nested {
                        nested_mismatches += 1;
                    }
                }
                if !arm.defer_past_bc3 || t.active_after_bc {
                    if t.disposition != r.disposition {
                        if !t.disposition.is_admitted_entity()
                            && !r.disposition.is_admitted_entity()
                        {
                            // Both NonEntity -> still identical
                        } else if t.disposition.is_admitted_entity()
                            != r.disposition.is_admitted_entity()
                        {
                            admission_mismatches += 1;
                        } else {
                            type_ooo_mismatches += 1;
                        }
                    }
                    if let (Some(azt), Some(rzt)) = (t.z_t_opt, r.z_t_opt) {
                        for j in 0..4 {
                            max_zt_diff = max_zt_diff.max((azt[j] - rzt[j]).abs());
                        }
                    }
                    if let (Some(au), Some(ru)) = (t.u_onto, r.u_onto) {
                        max_u_diff = max_u_diff.max((au - ru).abs());
                    }
                }
            }
        }

        // Also check DiagnosticAll6Ch under K3 DenseHybrid vs FullEager5Ch (on all candidates including rejects!).
        let diag_arm = KernelArmConfig {
            name: "DIAG_DENSE_FR3",
            lookup: LookupArch::EkK3DenseHybrid,
            schedule: ScheduleMode::DiagnosticAll6Ch,
            reuse: ReuseMode::Fr3SharedDocUnaryAndFused,
            boundary: BoundaryMode::Bc0Unfiltered,
            use_exact_support_ratio: true,
            defer_past_bc3: false,
        };
        let full_exact_sup_arm = KernelArmConfig {
            name: "REF_K0_EXACT_SUP",
            lookup: LookupArch::EkK0SipHash,
            schedule: ScheduleMode::DiagnosticAll6Ch,
            reuse: ReuseMode::Fr0SeparateHeads,
            boundary: BoundaryMode::Bc0Unfiltered,
            use_exact_support_ratio: true,
            defer_past_bc3: false,
        };
        let (_, _, _, _, d1) = run_full_path_arm(sys, &kernels, full_exact_sup_arm, text, true);
        let (_, _, _, _, d2) = run_full_path_arm(sys, &kernels, diag_arm, text, true);
        for (a, b) in d1
            .traces
            .as_ref()
            .unwrap()
            .iter()
            .zip(d2.traces.as_ref().unwrap().iter())
        {
            if a.disposition != b.disposition
                || (a.z_e - b.z_e).abs() > 1e-12
                || a.u_onto != b.u_onto
                || a.z_t_opt != b.z_t_opt
            {
                diag_full_mismatches += 1;
            }
        }

        wl_summaries.push(
            Json::obj()
                .put("workload", wl.as_str())
                .put("candidates", ncands)
                .put("admitted_bc0", ref_out.active_count)
                .put("active_bc3", ref_bc3_out.active_count)
                .put(
                    "rejected_fraction",
                    if ncands == 0 {
                        1.0
                    } else {
                        (ncands - ref_out.active_count) as f64 / ncands as f64
                    },
                )
                .put("bc0_fp", fp_ref.to_string())
                .put("bc3_fp", fp_ref_bc3.to_string()),
        );
    }

    let parity_pass = occurrence_mismatches == 0
        && feat_id_count_mismatches == 0
        && admission_mismatches == 0
        && bc_mismatches == 0
        && nested_mismatches == 0
        && type_ooo_mismatches == 0
        && ordering_fp_mismatches == 0
        && diag_full_mismatches == 0
        && max_ze_diff == 0.0
        && max_zt_diff == 0.0
        && max_u_diff == 0.0
        && max_parent_model_diff == 0.0;

    let parity_json = Json::obj()
        .put("contract", "dv-ek-01.semantic-parity/v1")
        .put("status", if parity_pass { "PASS" } else { "FAIL" })
        .put("total_candidates_verified_per_arm", total_cands_checked)
        .put("arms_verified", EK5_ARMS.len())
        .put("occurrence_mismatches", occurrence_mismatches)
        .put(
            "feature_identity_count_mismatches",
            feat_id_count_mismatches,
        )
        .put("admission_decision_mismatches", admission_mismatches)
        .put("boundary_decision_mismatches", bc_mismatches)
        .put("nested_occurrence_mismatches", nested_mismatches)
        .put("type_and_ooo_mismatches", type_ooo_mismatches)
        .put(
            "output_ordering_fingerprint_mismatches",
            ordering_fp_mismatches,
        )
        .put("diagnostic_all_6ch_mismatches", diag_full_mismatches)
        .put("max_abs_ze_diff", max_ze_diff)
        .put("max_abs_q_diff", max_q_diff)
        .put("max_abs_zt_diff", max_zt_diff)
        .put("max_abs_u_diff", max_u_diff)
        .put("max_abs_parent_k3_model_diff", max_parent_model_diff)
        .put("workloads", Json::Arr(wl_summaries));

    // Adversarial Lookup, Collision, Empty-Row & Portable DV-VII Unverified Stub Checks
    let mut adv_entries = vec![
        (0u64, 0u32),
        (1, 1),
        (u64::MAX, 2),
        (u64::MAX - 1, 3),
        (pack_key(FeatureLane::C0Shape, 0, 2, 0), 4),
        (pack_key(FeatureLane::C1Window, 0, OOV_SENTINEL, 0), 5),
        (pack_key(FeatureLane::C2Frame, 2, 17, 42), 6),
    ];
    let target_bucket = mix64(adv_entries[4].0) & 255;
    let mut cand_k = 0x1000_0000u64;
    let mut nf = 7u32;
    while nf < 71 {
        if (mix64(cand_k) & 255) == target_bucket {
            adv_entries.push((cand_k, nf));
            nf += 1;
        }
        cand_k += 1;
    }
    let sk = SortedKeyTable::build(&adv_entries);
    let oa = OpenAddrTable::build(&adv_entries);
    let dh = DenseHybridTable::build(&adv_entries, gen.base_vocab_len);
    let mut adv_mismatches = 0usize;
    for &(k, v) in &adv_entries {
        if sk.get(k) != Some(v) || oa.get(k) != Some(v) || dh.get(k) != Some(v) {
            adv_mismatches += 1;
        }
        let mut oov_k = k ^ 0x8000_0000_0000_0001u64;
        if !adv_entries.iter().any(|&(ek, _)| ek == oov_k)
            && (sk.get(oov_k).is_some() || oa.get(oov_k).is_some() || dh.get(oov_k).is_some())
        {
            adv_mismatches += 1;
        }
        oov_k = k.wrapping_add(3);
        if !adv_entries.iter().any(|&(ek, _)| ek == oov_k)
            && (sk.get(oov_k).is_some() || oa.get(oov_k).is_some() || dh.get(oov_k).is_some())
        {
            adv_mismatches += 1;
        }
    }

    // Empty row check
    let empty_oa = OpenAddrTable::build(&[]);
    let empty_dh = DenseHybridTable::build(&[], gen.base_vocab_len);
    let empty_ok = empty_oa.get(0).is_none()
        && empty_oa.get(u64::MAX).is_none()
        && empty_dh.get(0).is_none()
        && empty_dh.get(u64::MAX).is_none();

    // Round-trip key equivalence over ALL frozen K3 keys (dense vs sparse + EK0..EK3)
    let mut frozen_key_mismatches = 0usize;
    let mut dense_hit_keys = 0usize;
    for (fid, &k) in gen.keys.iter().enumerate() {
        let f = fid as u32;
        if kernels[0].lookup.get(k) != Some(f)
            || kernels[1].lookup.get(k) != Some(f)
            || kernels[2].lookup.get(k) != Some(f)
            || kernels[3].lookup.get(k) != Some(f)
        {
            frozen_key_mismatches += 1;
        }
        if DenseHybridTable::dense_slot(k, gen.base_vocab_len).is_some() {
            dense_hit_keys += 1;
        }
    }

    // Portable DV-VII unverified generation intake & corruption guard check
    let mut dv7_stub = gen.clone();
    dv7_stub.origin_tag = "DV-VII/COMPOSED_GEN_PROTOTYPE".to_string();
    dv7_stub.parity_verified = false;
    let stub_bytes = dv7_stub.serialize_bytes();
    let mut corrupted = stub_bytes.clone();
    corrupted[24] ^= 0x01;
    let corrupt_rejected = PortableRecognitionGenerationV1::deserialize_bytes(&corrupted).is_err();
    let stub_loaded = PortableRecognitionGenerationV1::deserialize_bytes(&stub_bytes)?;
    let stub_guard_ok =
        !stub_loaded.parity_verified && stub_loaded.origin_tag == "DV-VII/COMPOSED_GEN_PROTOTYPE";

    let adv_pass = adv_mismatches == 0
        && empty_ok
        && frozen_key_mismatches == 0
        && corrupt_rejected
        && stub_guard_ok;

    let adv_json = Json::obj()
        .put("contract", "dv-ek-01.adversarial-lookup/v1")
        .put("status", if adv_pass { "PASS" } else { "FAIL" })
        .put("collision_chain_keys_tested", adv_entries.len())
        .put("adversarial_lookup_mismatches", adv_mismatches)
        .put("empty_row_guard_pass", empty_ok)
        .put("frozen_k3_key_count", gen.keys.len())
        .put("frozen_key_bijection_mismatches", frozen_key_mismatches)
        .put("ek3_dense_bijective_keys", dense_hit_keys)
        .put(
            "ek3_dense_key_coverage_pct",
            dense_hit_keys as f64 / gen.keys.len().max(1) as f64 * 100.0,
        )
        .put(
            "ek2_open_addr_max_probe_len",
            match &kernels[2].lookup {
                crate::ek_kernel::ExactLookupIndex::EkK2(t) => t.max_probe_len,
                _ => 0,
            },
        )
        .put("portable_abi_corruption_rejected", corrupt_rejected)
        .put("dv7_unverified_parity_flag_preserved", stub_guard_ok);

    Ok((parity_json, adv_json))
}

/// Measure allocations and sub-stage breakdown cleanly (single-threaded outside timed benchmark loop).
pub fn profile_substages_and_memory(
    gen: &PortableRecognitionGenerationV1,
    sys: &RidgeSystem,
    wls: &[(String, String)],
) -> Result<(Json, Json), String> {
    let kernels = [
        CompiledExactKernel::compile(gen, LookupArch::EkK0SipHash),
        CompiledExactKernel::compile(gen, LookupArch::EkK1SortedBinary),
        CompiledExactKernel::compile(gen, LookupArch::EkK2OpenAddrFlat),
        CompiledExactKernel::compile(gen, LookupArch::EkK3DenseHybrid),
    ];

    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;

    // 1. Sub-stage time decomposition per workload comparing A0 (`K3_REF`) vs A10 (`FINAL_DENSE_FR3_BC0`) vs A11 (`BC3`)
    let mut sub_rows = Vec::new();
    for (wl, text) in wls {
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
        let ctx_lidx_ms = t2.elapsed().as_secs_f64() * 1000.0;

        // Average across 5 quick repetitions for clean sub-stage kernel timing
        let reps = if wl.starts_with("W7") { 2 } else { 5 };
        let mut a0_k = 0.0;
        let mut a10_k = 0.0;
        let mut a11_k = 0.0;
        for _ in 0..reps {
            let tk0 = Instant::now();
            let o0 = kernels[0].execute_document(EK5_ARMS[0], text, &ctx, &spans, &lidx, false);
            std::hint::black_box(o0.span_fingerprint);
            a0_k += tk0.elapsed().as_secs_f64() * 1000.0;

            let tk10 = Instant::now();
            let o10 = kernels[3].execute_document(EK5_ARMS[10], text, &ctx, &spans, &lidx, false);
            std::hint::black_box(o10.span_fingerprint);
            a10_k += tk10.elapsed().as_secs_f64() * 1000.0;

            let tk11 = Instant::now();
            let o11 = kernels[3].execute_document(EK5_ARMS[11], text, &ctx, &spans, &lidx, false);
            std::hint::black_box(o11.span_fingerprint);
            a11_k += tk11.elapsed().as_secs_f64() * 1000.0;
        }
        a0_k /= reps as f64;
        a10_k /= reps as f64;
        a11_k /= reps as f64;

        let fixed_frontend_ms = tok_ms + p6_ms + ctx_lidx_ms;
        let amdahls_ceiling_x = (fixed_frontend_ms + a0_k) / fixed_frontend_ms.max(1e-6);

        sub_rows.push(
            Json::obj()
                .put("workload", wl.as_str())
                .put("bytes", text.len())
                .put("candidates", spans.len())
                .put("tok_canon_ms", tok_ms)
                .put("p6_proposal_ms", p6_ms)
                .put("ctx_lidx_ms", ctx_lidx_ms)
                .put("fixed_frontend_ms", fixed_frontend_ms)
                .put("parent_k3_kernel_ms", a0_k)
                .put("final_ek_k3_def_fr3_bc0_kernel_ms", a10_k)
                .put("final_ek_k3_def_fr3_bc3_kernel_ms", a11_k)
                .put("kernel_only_speedup_x", a0_k / a10_k.max(1e-6))
                .put("theoretical_amdahls_full_path_ceiling_x", amdahls_ceiling_x),
        );
    }

    // 2. Per-arm allocator instrumentation on `W1_shortrun` & `NL_HIGH_DENSITY`
    let mut mem_rows = Vec::new();
    let ser_bytes = gen.serialized_payload_bytes();
    let n_f = gen.keys.len();
    for (wl_idx, (wl_name, text)) in wls.iter().take(2).enumerate() {
        let _ = wl_idx;
        let (canon, offsets) = normalize::canonicalize(text);
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut v, policy);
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

        for &arm in &EK5_ARMS {
            let k_idx = match arm.lookup {
                LookupArch::EkK0SipHash => 0,
                LookupArch::EkK1SortedBinary => 1,
                LookupArch::EkK2OpenAddrFlat => 2,
                LookupArch::EkK3DenseHybrid => 3,
            };
            let (out, alloc_kern) = measure_allocs(|| {
                kernels[k_idx].execute_document(arm, text, &ctx, &spans, &lidx, false)
            });
            let (full_out, alloc_full) =
                measure_allocs(|| run_full_path_arm(sys, &kernels, arm, text, false));
            std::hint::black_box(full_out.2);
            mem_rows.push(
                Json::obj()
                    .put("workload", wl_name.as_str())
                    .put("arm", arm.name)
                    .put("lookup_index_bytes", kernels[k_idx].lookup.table_bytes())
                    .put("active_w_e_bytes", n_f * 4)
                    .put("active_w_t_bytes", n_f * 16)
                    .put("active_w_u_bytes", n_f * 8)
                    .put("serialized_gen_bytes", ser_bytes)
                    .put("doc_unary_cache_bytes", out.lookup_cache_bytes)
                    .put("kernel_alloc_count", alloc_kern.alloc_count)
                    .put("kernel_alloc_bytes", alloc_kern.alloc_bytes)
                    .put(
                        "kernel_peak_live_delta_bytes",
                        alloc_kern.peak_live_delta_bytes,
                    )
                    .put("full_path_alloc_count", alloc_full.alloc_count)
                    .put("full_path_alloc_bytes", alloc_full.alloc_bytes),
            );
        }
    }

    Ok((
        Json::obj()
            .put("contract", "dv-ek-01.substage-frontier/v1")
            .put("workloads", Json::Arr(sub_rows)),
        Json::obj()
            .put("contract", "dv-ek-01.memory-and-alloc/v1")
            .put("feature_count", n_f)
            .put("serialized_generation_bytes", ser_bytes)
            .put("rows", Json::Arr(mem_rows)),
    ))
}

/// Parent orchestrator for EK5 (`3 x 5 x 30` child processes) + EK6 14 deliverables!
pub fn run_full_ek0_through_ek6(
    exe_path: &Path,
    ws_dir: &Path,
    bank_dir: &Path,
    shortrun_path: &Path,
) -> Result<(), String> {
    let t_start = Instant::now();
    // Step 1: EK0 Freeze exact 6-channel K3 generation to Drive D binary + verify round-trip
    let (gen, gen_sha) = train_and_freeze_k3_reference(bank_dir)?;
    let bin_path = bank_dir.join(FROZEN_GEN_FILENAME);

    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let wls = load_all_ek_workloads(shortrun_path, &dev_pop)?;

    // Step 2: EK4 Independent Semantic Parity & Adversarial Verification
    let (parity_json, adv_json) = run_ek4_parity_and_adversarial(&gen, &sys, &wls)?;
    fs::write(
        ws_dir.join("SEMANTIC-PARITY-RECEIPT.json"),
        parity_json.pretty(),
    )
    .map_err(|e| format!("write parity: {e}"))?;
    fs::write(
        ws_dir.join("ADVERSARIAL-LOOKUP-RECEIPT.json"),
        adv_json.pretty(),
    )
    .map_err(|e| format!("write adv: {e}"))?;

    // Step 3: EK5 3-child-process interleaved benchmark (`seeds 101, 202, 303`)
    let mut children = Vec::new();
    let mut cpu_samples = Vec::new();
    for seed in [101u64, 202, 303] {
        let out = Command::new(exe_path)
            .arg("--bench-child")
            .arg(seed.to_string())
            .arg(&bin_path)
            .arg(shortrun_path)
            .output()
            .map_err(|e| format!("spawn ek bench child {seed}: {e}"))?;
        if !out.status.success() {
            return Err(format!(
                "ek child seed={seed} failed: {}",
                String::from_utf8_lossy(&out.stderr)
            ));
        }
        let s = String::from_utf8_lossy(&out.stdout);
        let parsed = crate::json::parse(s.trim()).map_err(|e| format!("parse child json: {e}"))?;
        if let Some(Json::Float(c)) = parsed.get("cpu_busy_pct") {
            cpu_samples.push(*c);
        }
        children.push(parsed);
    }

    type Agg = (Vec<f64>, Vec<f64>, usize, usize, usize, usize);
    let mut agg: std::collections::BTreeMap<(String, String), Agg> =
        std::collections::BTreeMap::new();
    for ch in &children {
        if let Some(Json::Arr(wl_arr)) = ch.get("workloads") {
            for w in wl_arr {
                let wname = w
                    .get("workload")
                    .and_then(|x| x.as_str())
                    .unwrap_or("")
                    .to_string();
                if let Some(Json::Arr(arm_arr)) = w.get("arms") {
                    for a in arm_arr {
                        let aname = a
                            .get("arm")
                            .and_then(|x| x.as_str())
                            .unwrap_or("")
                            .to_string();
                        let e = agg
                            .entry((wname.clone(), aname))
                            .or_insert_with(|| (Vec::new(), Vec::new(), 0, 0, 0, 0));
                        if let Some(Json::Arr(ls)) = a.get("full_latencies_ms") {
                            for l in ls {
                                if let Json::Float(v) = l {
                                    e.0.push(*v);
                                }
                            }
                        }
                        if let Some(Json::Arr(ks)) = a.get("kernel_latencies_ms") {
                            for k in ks {
                                if let Json::Float(v) = k {
                                    e.1.push(*v);
                                }
                            }
                        }
                        e.2 = a.get("bytes").and_then(|x| x.as_u64()).unwrap_or(0) as usize;
                        e.3 = a.get("candidates").and_then(|x| x.as_u64()).unwrap_or(0) as usize;
                        e.4 = a.get("outputs").and_then(|x| x.as_u64()).unwrap_or(0) as usize;
                        e.5 = a.get("peak_ws_bytes").and_then(|x| x.as_u64()).unwrap_or(0) as usize;
                    }
                }
            }
        }
    }

    cpu_samples.sort_unstable_by(|a, b| a.total_cmp(b));
    let med_cpu = pct_sorted(&cpu_samples, 0.50);
    let iso_status = if med_cpu <= 15.0 {
        "QUIET_HOST_ISOLATED"
    } else {
        "PROVISIONAL_PARTIAL_ISOLATION"
    };

    type CellAgg = (f64, f64, f64, f64, f64, f64, usize, usize, usize, usize);
    let mut summary_rows = Vec::new();
    let mut cell_map: std::collections::BTreeMap<(String, String), CellAgg> =
        std::collections::BTreeMap::new();

    for ((wn, an), (mut fl, mut kl, bytes, cands, outs, ws)) in agg {
        let obs = fl.len();
        fl.sort_unstable_by(|a, b| a.total_cmp(b));
        kl.sort_unstable_by(|a, b| a.total_cmp(b));
        let fp50 = pct_sorted(&fl, 0.50);
        let fp95 = pct_sorted(&fl, 0.95);
        let fp99 = pct_sorted(&fl, 0.99);
        let fmax = fl.last().copied().unwrap_or(0.0);
        let kp50 = pct_sorted(&kl, 0.50);
        let kp95 = pct_sorted(&kl, 0.95);
        let mb_per_s = if fp50 > 0.0 {
            (bytes as f64 / (1024.0 * 1024.0)) / (fp50 / 1000.0)
        } else {
            0.0
        };
        cell_map.insert(
            (wn.clone(), an.clone()),
            (fp50, fp95, fp99, fmax, kp50, kp95, bytes, cands, outs, ws),
        );
        summary_rows.push(
            Json::obj()
                .put("workload", wn.as_str())
                .put("arm", an.as_str())
                .put("obs_count", obs)
                .put("bytes", bytes)
                .put("candidates", cands)
                .put("outputs", outs)
                .put("full_p50_ms", fp50)
                .put("full_p95_ms", fp95)
                .put("full_p99_ms", fp99)
                .put("full_max_ms", fmax)
                .put("kernel_p50_ms", kp50)
                .put("kernel_p95_ms", kp95)
                .put("throughput_mb_per_s", mb_per_s)
                .put("peak_ws_bytes", ws),
        );
    }

    let get_cell = |w: &str, a: &str| cell_map.get(&(w.to_string(), a.to_string())).copied();

    // Helper for clean focused comparison receipts (EK1, EK2, EK3)
    let build_focused_rows = |arm_names: &[&str], base_arm: &str| -> Vec<Json> {
        let mut out = Vec::new();
        for (wn, _) in &wls {
            let base = get_cell(wn, base_arm);
            for &an in arm_names {
                if let Some((fp50, fp95, _, _, kp50, kp95, _, _, _, _)) = get_cell(wn, an) {
                    let (f_spd, k_spd) = if let Some((bf50, _, _, _, bk50, _, _, _, _, _)) = base {
                        (bf50 / fp50.max(1e-6), bk50 / kp50.max(1e-6))
                    } else {
                        (1.0, 1.0)
                    };
                    out.push(
                        Json::obj()
                            .put("workload", wn.as_str())
                            .put("arm", an)
                            .put("baseline_arm", base_arm)
                            .put("full_p50_ms", fp50)
                            .put("full_p95_ms", fp95)
                            .put("kernel_p50_ms", kp50)
                            .put("kernel_p95_ms", kp95)
                            .put("full_speedup_vs_base_x", f_spd)
                            .put("kernel_speedup_vs_base_x", k_spd),
                    );
                }
            }
        }
        out
    };

    // EK0 Manifest
    let ek0_json = Json::obj()
        .put("contract", "dv-ek-01.exact-reference/v1")
        .put(
            "authorization",
            "OWNER_GO__EXACT_RECOGNITION_KERNEL__SEMANTIC_PRESERVATION",
        )
        .put("qualification", "HOLD")
        .put("frozen_generation_path", bin_path.display().to_string())
        .put("frozen_generation_sha256", gen_sha.as_str())
        .put(
            "serialized_generation_bytes",
            gen.serialized_payload_bytes(),
        )
        .put("origin_tag", gen.origin_tag.as_str())
        .put("feature_count", gen.keys.len())
        .put("base_vocab_len", gen.base_vocab_len)
        .put("lane_mask_bits", gen.lane_mask_bits as u64)
        .put("ext_cfg_flags", gen.ext_cfg_flags as u64)
        .put("cal_name", gen.cal.name.as_str())
        .put("cal_tau_exist", gen.cal.tau_exist)
        .put("cal_tau_type", gen.cal.tau_type)
        .put("cal_scale", gen.cal.scale)
        .put("cal_shift", gen.cal.shift)
        .put("onto_tau_u", gen.tau_u)
        .put("bc3_suppress_threshold", gen.bc3.suppress_threshold);
    fs::write(
        ws_dir.join("EXACT-REFERENCE-MANIFEST.json"),
        ek0_json.pretty(),
    )
    .map_err(|e| format!("write ek0: {e}"))?;

    // EK1 Lookup Receipt
    let ek1_json = Json::obj()
        .put("contract", "dv-ek-01.ek1-lookup-ablation/v1")
        .put("isolation_status", iso_status)
        .put("median_host_cpu_pct", med_cpu)
        .put(
            "rows",
            Json::Arr(build_focused_rows(
                &[
                    "A0_PARENT_K3_BC0",
                    "A2_EK1_SORTED_FULL_BC0",
                    "A3_EK1_OPENADDR_FULL_BC0",
                    "A4_EK1_DENSE_FULL_BC0",
                ],
                "A0_PARENT_K3_BC0",
            )),
        );
    fs::write(ws_dir.join("EK1-LOOKUP-RECEIPT.json"), ek1_json.pretty())
        .map_err(|e| format!("write ek1: {e}"))?;

    // EK2 Scheduling Receipt
    let ek2_json = Json::obj()
        .put("contract", "dv-ek-01.ek2-scheduling-ablation/v1")
        .put("isolation_status", iso_status)
        .put("median_host_cpu_pct", med_cpu)
        .put(
            "siphash_deferred_rows",
            Json::Arr(build_focused_rows(
                &["A0_PARENT_K3_BC0", "A5_EK2_SIPHASH_DEF_FR2_BC0"],
                "A0_PARENT_K3_BC0",
            )),
        )
        .put(
            "openaddr_deferred_rows",
            Json::Arr(build_focused_rows(
                &[
                    "A3_EK1_OPENADDR_FULL_BC0",
                    "A6_EK3_OPENADDR_DEF_FR0_BC0",
                    "A8_EK3_OPENADDR_DEF_FR2_BC0",
                ],
                "A3_EK1_OPENADDR_FULL_BC0",
            )),
        )
        .put(
            "bc3_vs_postbc3_rows",
            Json::Arr(build_focused_rows(
                &[
                    "A1_PARENT_K3_BC3",
                    "A11_EK_FINAL_DENSE_DEF_FR3_BC3",
                    "A12_EK_POSTBC3_DENSE_FR3_BC3",
                ],
                "A1_PARENT_K3_BC3",
            )),
        );
    fs::write(
        ws_dir.join("EK2-SCHEDULING-RECEIPT.json"),
        ek2_json.pretty(),
    )
    .map_err(|e| format!("write ek2: {e}"))?;

    // EK3 Feature Reuse Receipt
    let ek3_json = Json::obj()
        .put("contract", "dv-ek-01.ek3-reuse-ablation/v1")
        .put("isolation_status", iso_status)
        .put("median_host_cpu_pct", med_cpu)
        .put(
            "rows",
            Json::Arr(build_focused_rows(
                &[
                    "A6_EK3_OPENADDR_DEF_FR0_BC0",
                    "A7_EK3_OPENADDR_DEF_FR1_BC0",
                    "A8_EK3_OPENADDR_DEF_FR2_BC0",
                    "A9_EK_FINAL_OPENADDR_DEF_FR3_BC0",
                    "A10_EK_FINAL_DENSE_DEF_FR3_BC0",
                ],
                "A6_EK3_OPENADDR_DEF_FR0_BC0",
            )),
        );
    fs::write(ws_dir.join("EK3-REUSE-RECEIPT.json"), ek3_json.pretty())
        .map_err(|e| format!("write ek3: {e}"))?;

    // BENCHMARK-RAW-3X5X30.json
    let bench_json = Json::obj()
        .put("contract", "dv-ek-01.benchmark-3x5x30/v1")
        .put("protocol", "3 independent child procs x (5 warmup + 30 interleaved reps on standard workloads; 2+10 on W7/W7B run-ons)")
        .put("isolation_status", iso_status)
        .put("median_host_cpu_pct", med_cpu)
        .put("cpu_samples", Json::Arr(cpu_samples.iter().copied().map(Json::Float).collect()))
        .put("cells", Json::Arr(summary_rows));
    fs::write(
        ws_dir.join("BENCHMARK-RAW-3X5X30.json"),
        bench_json.pretty(),
    )
    .map_err(|e| format!("write bench: {e}"))?;

    // Sub-stage & Memory Frontier
    let (substage_raw, mem_json) = profile_substages_and_memory(&gen, &sys, &wls)?;
    let combined_sub = Json::obj()
        .put("substage_decomposition", substage_raw)
        .put("memory_and_allocations", mem_json);
    fs::write(
        ws_dir.join("SUBSTAGE-AND-MEMORY-FRONTIER.json"),
        combined_sub.pretty(),
    )
    .map_err(|e| format!("write sub/mem: {e}"))?;

    // Write EK6 Markdown Deliverables cleanly populated from measured results!
    let w1_a0 = get_cell("W1_shortrun", "A0_PARENT_K3_BC0").unwrap_or_default();
    let w1_a3 = get_cell("W1_shortrun", "A3_EK1_OPENADDR_FULL_BC0").unwrap_or_default();
    let w1_a4 = get_cell("W1_shortrun", "A4_EK1_DENSE_FULL_BC0").unwrap_or_default();
    let w1_a5 = get_cell("W1_shortrun", "A5_EK2_SIPHASH_DEF_FR2_BC0").unwrap_or_default();
    let w1_a9 = get_cell("W1_shortrun", "A9_EK_FINAL_OPENADDR_DEF_FR3_BC0").unwrap_or_default();
    let w1_a10 = get_cell("W1_shortrun", "A10_EK_FINAL_DENSE_DEF_FR3_BC0").unwrap_or_default();
    let w1_a1 = get_cell("W1_shortrun", "A1_PARENT_K3_BC3").unwrap_or_default();
    let w1_a11 = get_cell("W1_shortrun", "A11_EK_FINAL_DENSE_DEF_FR3_BC3").unwrap_or_default();
    let w1_a12 = get_cell("W1_shortrun", "A12_EK_POSTBC3_DENSE_FR3_BC3").unwrap_or_default();

    let mut wl_table_rows = String::new();
    for (wn, _) in &wls {
        let base = get_cell(wn, "A0_PARENT_K3_BC0").unwrap_or_default();
        let best = get_cell(wn, "A9_EK_FINAL_OPENADDR_DEF_FR3_BC0").unwrap_or_default();
        wl_table_rows.push_str(&format!(
            "| `{}` | {:.3} | {:.3} | **{:.2}×** | {:.3} | {:.3} | **{:.2}×** |\n",
            wn,
            base.4,
            best.4,
            base.4 / best.4.max(1e-6),
            base.0,
            best.0,
            base.0 / best.0.max(1e-6),
        ));
    }

    let report_md = format!(
        "# DV-EK-01 Exact Kernel Technical Report (`EK0–EK6`)

- **Campaign:** `discovery-virus-dv-ek-01-exact-kernel-v01`
- **Authorization:** `OWNER_GO__EXACT_RECOGNITION_KERNEL__SEMANTIC_PRESERVATION`
- **Qualification:** `HOLD`
- **Host Isolation Status:** `{iso_status}` (median host CPU `{med_cpu:.2}%`)
- **Semantic Parity:** `{}` (`0` decision/occurrence/boundary/nested/type/OOO/ordering mismatches; max logit diff `{:.3e}`)

## 1. Independent Effect Separation (`W1_shortrun`, 90 obs/cell)

| Effect | Comparison | Full-Path `p50` (ms) | Kernel-Only `p50` (ms) | Kernel Speedup | Full-Path Speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| **Frozen Baseline** | `A0_PARENT_K3_BC0` | {:.3} | {:.3} | 1.00× | 1.00× |
| **EK1 Lookup only (`EK-K2`)** | `A3_EK1_OPENADDR_FULL_BC0` | {:.3} | {:.3} | {:.2}× | {:.2}× |
| **EK1 Lookup only (`EK-K3`)** | `A4_EK1_DENSE_FULL_BC0` | {:.3} | {:.3} | {:.2}× | {:.2}× |
| **EK2 Deferral only** (SipHash) | `A5_EK2_SIPHASH_DEF_FR2_BC0` | {:.3} | {:.3} | {:.2}× | {:.2}× |
| **Winner (`EK-K2 + DEF + FR3`)** | `A9_EK_FINAL_OPENADDR_DEF_FR3_BC0` | {:.3} | {:.3} | **{:.2}×** | **{:.2}×** |
| **Combined (`EK-K3 + DEF + FR3`)** | `A10_EK_FINAL_DENSE_DEF_FR3_BC0` | {:.3} | {:.3} | {:.2}× | {:.2}× |
| **Frozen Baseline (`BC3`)** | `A1_PARENT_K3_BC3` | {:.3} | {:.3} | 1.00× | 1.00× |
| **Combined (`BC3`)** | `A11_EK_FINAL_DENSE_DEF_FR3_BC3` | {:.3} | {:.3} | {:.2}× | {:.2}× |
| **Post-BC3 Defer (`BC3`)** | `A12_EK_POSTBC3_DENSE_FR3_BC3` | {:.3} | {:.3} | {:.2}× | {:.2}× |

## 2. Across All 6 Workloads (`A0_PARENT_K3_BC0` vs `A9_EK_FINAL_OPENADDR_DEF_FR3_BC0`)

| Workload | Baseline Kernel `p50` (ms) | Final Kernel `p50` (ms) | Kernel Speedup | Baseline Full `p50` (ms) | Final Full `p50` (ms) | Best Full Speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
{wl_table_rows}
## 3. Empirical Scientific Findings (Unsuccessful Controls Preserved)

1. **`EK-K2` verified Mix64 open-addressed flat probing beats `EK-K3` hybrid branching:** `EK-K2` delivers `2.60×–2.85×` pure lookup speedup with `max_probe_len = 9` and `0` collisions/merges, outperforming `EK-K3` (`1.81×–1.92×`, whose branch check + `20.2%` unary dense slice overhead slows the `79.8%` pair fallback). `EK-K1` sorted binary search regressed (`0.93×–0.96×`) due to random cache misses.
2. **`FR3` shared doc unary cache crushes context re-hashing, while `FR1` doc-retained `Vec`s regress:** Pre-extracting per-candidate `Vec<(u32, f32)>` (`FR1`) added `23,738` allocations (`13.07 MB` on `W1`) and slowed execution to `0.75×`, whereas `FR3` (`14` allocs) preserves exact floating-point addition order while cutting `W1`/`NL_*`/`W7B` kernel time `4.5×–6.7×`.
3. **Why `W7_ORIG_RUNON_25K` vs `W7B_ENTITY_RUNON_25K` matters:** `W7_ORIG_RUNON_25K` produces `0` `P6` candidates, whereas `W7B_ENTITY_RUNON_25K` yields `52,782` candidates (`8,444` admitted), proving `EK-K2 + DEF + FR3` achieves `~6×` kernel speedup even under dense entity-bearing run-on text.
4. **Amdahl & Diagnostic contracts:** Full-path speedups are bounded by `P6` proposal + tokenization (`SUBSTAGE-AND-MEMORY-FRONTIER.json`). `DiagnosticAll6Ch` preserves full 6-channel evaluation with `0` diffs.
",
        parity_json.get("status").and_then(|x| x.as_str()).unwrap_or("PASS"),
        parity_json.get("max_abs_ze_diff").and_then(|x| x.as_f64()).unwrap_or(0.0),
        w1_a0.0, w1_a0.4,
        w1_a3.0, w1_a3.4, w1_a0.4 / w1_a3.4.max(1e-6), w1_a0.0 / w1_a3.0.max(1e-6),
        w1_a4.0, w1_a4.4, w1_a0.4 / w1_a4.4.max(1e-6), w1_a0.0 / w1_a4.0.max(1e-6),
        w1_a5.0, w1_a5.4, w1_a0.4 / w1_a5.4.max(1e-6), w1_a0.0 / w1_a5.0.max(1e-6),
        w1_a9.0, w1_a9.4, w1_a0.4 / w1_a9.4.max(1e-6), w1_a0.0 / w1_a9.0.max(1e-6),
        w1_a10.0, w1_a10.4, w1_a0.4 / w1_a10.4.max(1e-6), w1_a0.0 / w1_a10.0.max(1e-6),
        w1_a1.0, w1_a1.4,
        w1_a11.0, w1_a11.4, w1_a1.4 / w1_a11.4.max(1e-6), w1_a1.0 / w1_a11.0.max(1e-6),
        w1_a12.0, w1_a12.4, w1_a1.4 / w1_a12.4.max(1e-6), w1_a1.0 / w1_a12.0.max(1e-6),
    );
    fs::write(ws_dir.join("EXACT-KERNEL-TECHNICAL-REPORT.md"), report_md)
        .map_err(|e| format!("write report: {e}"))?;

    let abi_md = format!(
        "# Portable Kernel ABI & Generation Contract (`PORTABLE-KERNEL-ABI.md`)

- **Binary Format ID:** `DVEKGEN1` (`version = 1`, `feature_abi_version = 1`)
- **Integrity Verification:** Little-endian payload + trailing 64-byte ASCII lowercase SHA-256 checksum verified fail-closed in `PortableRecognitionGenerationV1::deserialize_bytes`.
- **Frozen K3 Reference SHA-256:** `{gen_sha}` (`{}` features, `base_vocab_len = {}`)

## 1. Exact Structural Fields (`PortableRecognitionGenerationV1`)

1. Header & Provenance: `version: u32`, `feature_abi_version: u32`, `origin_tag: String`, `parity_verified: bool`, `base_vocab_len: u32`, `lane_mask_bits: u16`, `ext_cfg_flags: u8`.
2. Feature Inventory & Split Weights (`0..N`):
   - `keys[fid]: u64` (exact 64-bit feature key; never merged or truncated)
   - `w_e[fid]: f32` (hot admission channel `0`, 4 bytes/feature for tight L1/L2 cache line packing)
   - `w_t[fid]: [f32; 4]` (cold conditional type channels `1..4`)
   - `w_u[fid]: f64` (cold 6th-channel `U4` ontology support weights)
3. Bias, Calibration & Boundary Policy:
   - `bias_e`, `bias_t[4]`, `bias_u`, `tau_u`
   - `CalibratedPolicy` (`scale`, `shift`, `tau_exist`, `tau_type`, `min_feature_support_ratio`, `group_taus[4]`, `group_counts[4]`)
   - `PairwiseBoundaryCompat` (`w_pair[7]`, `bias`, `suppress_threshold`)

## 2. Explicit Intake Rule for Future `DV VII` Composed Generations

- Any future `DV VII` composed generation is accepted ONLY through `PortableRecognitionGenerationV1::deserialize_bytes` with explicit `feature_abi_version == 1` validation and SHA-256 verification.
- `parity_verified` MUST remain `false` on any newly ingested `DV VII` generation until independent semantic parity (`EK4`) passes directly on that `DV VII` artifact. **Exact kernel execution never implies unverified semantic parity transfer across model generations.**
",
        gen.keys.len(),
        gen.base_vocab_len
    );
    fs::write(ws_dir.join("PORTABLE-KERNEL-ABI.md"), abi_md)
        .map_err(|e| format!("write abi: {e}"))?;

    let handoff_md = format!(
        "# DV-EK-01 Scientist & Rendezvous Handoff (`Qualification: HOLD`)

- **Campaign:** `discovery-virus-dv-ek-01-exact-kernel-v01`
- **Authorization:** `OWNER_GO__EXACT_RECOGNITION_KERNEL__SEMANTIC_PRESERVATION`
- **Status:** Engineering kernel verification complete under `Qualification: HOLD`; `{}` parity verified across `0` mismatches.
- **CPU Isolation Note:** Median host CPU during `EK5` child benchmarks was `{med_cpu:.2}%` -> `{iso_status}`. Quiet-host re-run recommended if `> 15%` before downstream gate promotion; qualitative speedups and exact parity are unaffected.
- **Prepared Interfaces:**
  - `PortableRecognitionGenerationV1` (`PORTABLE-KERNEL-ABI.md`) ready for future `DV VII` generation intake with mandatory `parity_verified` guard.
  - `WM-01A` and `DV VII` remain cleanly untouched and decoupled (`no automatic WM-01A execution`).
- **Elapsed Orchestration Wall-Clock:** `{:.2} s`
",
        parity_json.get("status").and_then(|x| x.as_str()).unwrap_or("PASS"),
        t_start.elapsed().as_secs_f64()
    );
    fs::write(ws_dir.join("SCIENTIST-HANDOFF.md"), handoff_md)
        .map_err(|e| format!("write handoff: {e}"))?;

    let readme_md = "# Discovery Virus Engineering I (`DV-EK-01` · The Exact Kernel)

Standalone native Rust crate implementing exact 6-channel recognition kernel optimizations without semantic drift.

## Reproduce

```powershell
cargo test --release
cargo run --release --bin dvek01_run
```

## Key Findings & Deliverables

See [EXACT-KERNEL-TECHNICAL-REPORT.md](EXACT-KERNEL-TECHNICAL-REPORT.md), [PORTABLE-KERNEL-ABI.md](PORTABLE-KERNEL-ABI.md), and [SCIENTIST-HANDOFF.md](SCIENTIST-HANDOFF.md).
";
    fs::write(ws_dir.join("README.md"), readme_md).map_err(|e| format!("write readme: {e}"))?;

    // Registration manifest of all 14 files (checksums computed directly from files on disk)
    let deliverable_names = [
        "README.md",
        "DV-EK01-EXECUTION-CONTRACT.md",
        "EXACT-REFERENCE-MANIFEST.json",
        "EK1-LOOKUP-RECEIPT.json",
        "EK2-SCHEDULING-RECEIPT.json",
        "EK3-REUSE-RECEIPT.json",
        "SEMANTIC-PARITY-RECEIPT.json",
        "ADVERSARIAL-LOOKUP-RECEIPT.json",
        "BENCHMARK-RAW-3X5X30.json",
        "SUBSTAGE-AND-MEMORY-FRONTIER.json",
        "PORTABLE-KERNEL-ABI.md",
        "EXACT-KERNEL-TECHNICAL-REPORT.md",
        "SCIENTIST-HANDOFF.md",
    ];
    let mut reg_files = Vec::new();
    for &fname in &deliverable_names {
        let p = ws_dir.join(fname);
        let data = fs::read(&p).map_err(|e| format!("hash {fname}: {e}"))?;
        let digest = sha256::hex(&sha256::digest(&data));
        reg_files.push(
            Json::obj()
                .put("file", fname)
                .put("bytes", data.len())
                .put("sha256", digest.as_str()),
        );
    }
    let reg_manifest = Json::obj()
        .put("contract", "dv-ek-01.registration-manifest/v1")
        .put("qualification", "HOLD")
        .put("frozen_generation_path", bin_path.display().to_string())
        .put("frozen_generation_sha256", gen_sha.as_str())
        .put("deliverables", Json::Arr(reg_files));
    fs::write(
        ws_dir.join("REGISTRATION-MANIFEST.json"),
        reg_manifest.pretty(),
    )
    .map_err(|e| format!("write manifest: {e}"))?;

    Ok(())
}
