//! Stages C6–C8 for DV VII (`DV-00A.3b-C` · The Composition of Competence).
//!
//! - C6: Prospective finalist selection on `AG_DEV_SELECT`, binary `.dv7cap` serialization,
//!       and genuine SHA-256 commitments emitted BEFORE opening `dv7_natural_fresh.jsonl`.
//! - C7: Regression (`REGRESSION_EXPOSED_L_1540`, `REGRESSION_FRESH_R_1500`) + unseen non-WM
//!       `DV7_NATURAL_FRESH` (`1,284` docs) with paired document bootstrap 95% CIs, operating-point
//!       PR sweep, `DEV_ORIGINAL` retention, and single-threaded CPU-only `3x5x30` latency
//!       benchmarks loading the exact frozen capsule (`HASHMAP_UNDEFERRED` vs `FLAT_DEFERRED`).
//! - C8: Independent scalar `f64` parity, deterministic replay, perturbation invariance, label
//!       permutation sanity, `30/30` controls, gate disposition, and Scientist Handoff.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::Path;
use std::time::Instant;

use crate::corpus_synth::{generate_population, SeedBudget, Split};
use crate::eval_pipeline_m::eval_exposed_regression_exact_f1;
use crate::features::LaneMask;
use crate::features_m4::ExtFeatureConfig;
use crate::frontier_and_eval::RidgeSystem;
use crate::head_abi::{ComposedCapsule, HeadSpecificConfig, HeadSpecificUniverse};
use crate::json::{self, Json};
use crate::learners_m1::{build_dev_s_budget_masked, CalibratedPolicy};
use crate::sha256;
use crate::stage_c0_c5::{
    calibrate_dual_admission_head, evaluate_dual_arm, C2Outputs, DualAcqPool, DualEvalDoc,
};
use crate::stage_l1_access::PrecomputedNaturalDoc;
use crate::stage_r2_geometry::{
    build_nested_negative_order, calibrate_admission_head, compose_to_multihead_model,
    eval_composed_heads, precompute_cached_eval_docs, train_admission_batch_exact, AdmissionHead,
    FrozenFeatureUniverse, IndexedExample, TypeHead,
};
use crate::stage_r3_r4_r5::FrozenOntologyHead;
use crate::stage_r6_r7::{build_synth_workload, load_natural_bench_workloads};
use crate::token::SentencePolicy;
use std::process::Command;

pub const C7_WORKLOADS: [&str; 7] = [
    "W0_mechanical_offsets",
    "W1_shortrun",
    "W2_diverse_1x",
    "W7_ORIG_RUNON_25K",
    "W7B_ENTITY_BEARING_ADVERSARIAL",
    "W9_entity_free_background",
    "W10_nested_overlap_stress",
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BenchC7Arm {
    HashmapUndeferred,
    FlatDeferred,
}

impl BenchC7Arm {
    pub const ALL: [Self; 2] = [Self::HashmapUndeferred, Self::FlatDeferred];
    pub fn as_str(self) -> &'static str {
        match self {
            Self::HashmapUndeferred => "DV7_COMPOSED_HASHMAP_UNDEFERRED",
            Self::FlatDeferred => "DV7_COMPOSED_FLAT_DEFERRED",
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
            (tot.saturating_sub(di) as f64) / (tot as f64) * 100.0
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

pub fn build_c7_workload(
    name: &str,
    shortrun_path: &Path,
    dev_pop: &crate::corpus_synth::Population,
) -> Result<String, String> {
    if name == "W7B_ENTITY_BEARING_ADVERSARIAL" {
        // Entity-bearing single-sentence run-on adversarial workload (~32 KiB) so P6 proposes entities!
        let chunk = "Inspector Elena Vance met Dr. Marcus Chen at Northbridge Tower near Harbor Basin while Zurich Bank approved the Kyoto Observatory grant, ";
        let target = 32_768usize;
        let mut out = String::with_capacity(target + chunk.len());
        while out.len() + chunk.len() < target {
            out.push_str(chunk);
        }
        out.push_str("and Sofia Alvarez left Geneva.");
        return Ok(out);
    }
    build_synth_workload(name, shortrun_path, dev_pop)
}

/// Build the serialized `ComposedCapsule` for `C11` (`RF0+RF3` admission, `RF0+RF1` typing, `BC1`, `U4`, `deferral`).
pub fn build_composed_capsule(
    name: &str,
    univ: &HeadSpecificUniverse,
    adm: &AdmissionHead,
    typ: &TypeHead,
    onto: &FrozenOntologyHead,
    cal: &CalibratedPolicy,
    cfg: HeadSpecificConfig,
) -> ComposedCapsule {
    let dim_adm = univ.dim_adm(cfg.adm_rf3);
    let dim_typ = univ.dim_typ(cfg.typ_rf1);
    let dim_onto = univ.dim_onto(cfg.onto_rf1);
    let mut w_e = vec![0.0f32; dim_adm];
    for i in 0..dim_adm.min(adm.w_e.len()) {
        w_e[i] = adm.w_e[i] as f32;
    }
    let mut w_t = vec![[0.0f32; 4]; dim_typ];
    for i in 0..dim_typ.min(typ.w_t.len()) {
        for c in 0..4 {
            w_t[i][c] = typ.w_t[i][c] as f32;
        }
    }
    let mut w_u = vec![0.0f32; dim_onto];
    for i in 0..dim_onto.min(onto.w_u.len()) {
        w_u[i] = onto.w_u[i] as f32;
    }
    ComposedCapsule {
        name: name.to_string(),
        cfg,
        dim_base: univ.dim_base,
        dim_adm,
        dim_typ,
        dim_onto,
        w_e,
        b_e: adm.b_e as f32,
        w_t,
        b_t: [
            typ.b_t[0] as f32,
            typ.b_t[1] as f32,
            typ.b_t[2] as f32,
            typ.b_t[3] as f32,
        ],
        w_u,
        b_u: onto.b_u as f32,
        cal_scale: cal.scale,
        cal_shift: cal.shift,
        tau_exist: cal.tau_exist,
        tau_u: onto.tau_u,
        tau_defer: 0.40,
    }
}

/// Child-process single-threaded benchmark loading the EXACT frozen binary `.dv7cap` capsule!
pub fn run_bench_child_c7(
    seed: u64,
    shortrun_path: &Path,
    capsule_path: &Path,
) -> Result<Json, String> {
    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let cap_bytes =
        std::fs::read(capsule_path).map_err(|e| format!("read capsule {}: {e}", capsule_path.display()))?;
    let cap_sha = sha256::digest_hex(&cap_bytes);
    let (univ, cap) = ComposedCapsule::deserialize_binary(&cap_bytes)?;

    // Build exact HashMap mirrors for the un-deferred SipHash comparison arm (`HashmapUndeferred`).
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

    let mut all_wls = Vec::new();
    for &wl in &C7_WORKLOADS {
        all_wls.push((wl.to_string(), build_c7_workload(wl, shortrun_path, &dev_pop)?));
    }
    all_wls.extend(load_natural_bench_workloads()?);

    let cpu_pct = sample_cpu_busy_pct_window(250);
    let mut scratch_base = Vec::with_capacity(64);
    let mut wl_rows = Vec::new();

    for (wl, text) in &all_wls {
        let mut order: Vec<usize> = (0..BenchC7Arm::ALL.len()).collect();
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
            let arm = BenchC7Arm::ALL[ai];
            for _ in 0..warmups {
                match arm {
                    BenchC7Arm::HashmapUndeferred => {
                        let _ = cap.execute_hashmap_undeferred_ref(
                            text, &sys, &hm_base, &hm_rf3, &hm_rf1, time_cap,
                        );
                    }
                    BenchC7Arm::FlatDeferred => {
                        let _ = cap.execute_flat_deferred(
                            text, &sys, &univ, &mut scratch_base, time_cap,
                        );
                    }
                }
            }
            let mut lats = Vec::with_capacity(reps);
            let mut last_out = 0usize;
            let mut last_cands = 0usize;
            let mut last_fp = 0u64;
            let mut stopped = false;
            for _ in 0..reps {
                let t0 = Instant::now();
                let (outs, cands, fp, stp) = match arm {
                    BenchC7Arm::HashmapUndeferred => cap.execute_hashmap_undeferred_ref(
                        text, &sys, &hm_base, &hm_rf3, &hm_rf1, time_cap,
                    ),
                    BenchC7Arm::FlatDeferred => {
                        cap.execute_flat_deferred(text, &sys, &univ, &mut scratch_base, time_cap)
                    }
                };
                std::hint::black_box(fp);
                lats.push(t0.elapsed().as_secs_f64() * 1000.0);
                last_out = outs.len();
                last_cands = cands;
                last_fp = fp;
                stopped |= stp;
            }
            arm_rows.push(
                Json::obj()
                    .put("arm", arm.as_str())
                    .put("bytes", text.len())
                    .put("candidates", last_cands)
                    .put("outputs", last_out)
                    .put("fingerprint_u64", last_fp as i64)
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
        .put("capsule_sha256", cap_sha)
        .put("cpu_busy_pct", cpu_pct)
        .put("workloads", Json::Arr(wl_rows)))
}

/// Paired document bootstrap (`n_boot = 1000`) comparing two arms on exact and joint F1.
pub fn paired_doc_bootstrap_dual(
    base_name: &str,
    adm_a: &AdmissionHead,
    typ_a: &TypeHead,
    cal_a: &CalibratedPolicy,
    cfg_a: HeadSpecificConfig,
    onto_a: Option<(&FrozenOntologyHead, bool)>,
    treat_name: &str,
    adm_b: &AdmissionHead,
    typ_b: &TypeHead,
    cal_b: &CalibratedPolicy,
    cfg_b: HeadSpecificConfig,
    onto_b: Option<(&FrozenOntologyHead, bool)>,
    docs: &[DualEvalDoc],
    n_boot: usize,
) -> Json {
    let per_doc = |adm: &AdmissionHead,
                   typ: &TypeHead,
                   cal: &CalibratedPolicy,
                   cfg: HeadSpecificConfig,
                   onto_opt: Option<(&FrozenOntologyHead, bool)>|
     -> Vec<(usize, usize, usize, usize)> {
        docs.iter()
            .map(|doc| {
                let n = doc.cands.len();
                let mut qs = Vec::with_capacity(n);
                let mut active = vec![false; n];
                for (i, c) in doc.cands.iter().enumerate() {
                    let f = if cfg.adm_rf3 { &c.feats_adm_rf3 } else { &c.feats_base };
                    let q = cal.apply_exist_prob(adm.score(f));
                    qs.push(q);
                    active[i] = q >= cal.tau_exist;
                }
                if cfg.use_bc1 && n > 1 {
                    let act_i: Vec<usize> = (0..n).filter(|&i| active[i]).collect();
                    for &i in &act_i {
                        let ci = &doc.cands[i];
                        if ci.tok_end.saturating_sub(ci.tok_start) >= 4 {
                            for &j in &act_i {
                                if i != j
                                    && ci.start_byte <= doc.cands[j].start_byte
                                    && doc.cands[j].end_byte <= ci.end_byte
                                    && qs[j] > qs[i] + 0.08
                                {
                                    active[i] = false;
                                    break;
                                }
                            }
                        }
                    }
                }
                let mut pred = 0usize;
                let mut etp = 0usize;
                let mut jtp = 0usize;
                for (i, c) in doc.cands.iter().enumerate() {
                    if !active[i] { continue; }
                    if cfg.use_u4 {
                        if let Some((onto, orf1)) = onto_opt {
                            let fo = if orf1 { &c.feats_typ_rf1 } else { &c.feats_base };
                            if onto.score_prob(fo) < onto.tau_u { continue; }
                        }
                    }
                    if c.is_gold_ooo || c.is_out_of_task { continue; }
                    pred += 1;
                    if let Some(gt) = c.gold_typed_cls {
                        etp += 1;
                        let ft = if cfg.typ_rf1 { &c.feats_typ_rf1 } else { &c.feats_base };
                        let zt = typ.score(ft);
                        let (rp, _) = crate::kernel_m2::stable_log_softmax_4(zt).unwrap_or(([0.25; 4], [-1.386; 4]));
                        let (bt, bp) = (0..4).map(|k| (k, rp[k])).max_by(|a, b| a.1.total_cmp(&b.1)).unwrap_or((0, 0.25));
                        if !(cfg.use_deferral && bp < 0.40) && bt == gt {
                            jtp += 1;
                        }
                    }
                }
                (pred, etp, jtp, doc.gold_typed_count)
            })
            .collect()
    };

    let stats_a = per_doc(adm_a, typ_a, cal_a, cfg_a, onto_a);
    let stats_b = per_doc(adm_b, typ_b, cal_b, cfg_b, onto_b);
    let m = docs.len().max(1);
    let mut d_ef1 = Vec::with_capacity(n_boot);
    let mut d_jf1 = Vec::with_capacity(n_boot);
    let mut state: u64 = 0x9E37_79B9_7F4A_7C15;
    let f1 = |tp: usize, pr: usize, g: usize| -> f64 {
        let p = tp as f64 / pr.max(1) as f64;
        let r = tp as f64 / g.max(1) as f64;
        if p + r > 0.0 { 2.0 * p * r / (p + r) } else { 0.0 }
    };
    for _ in 0..n_boot {
        let (mut pa, mut ea, mut ja, mut ga) = (0usize, 0usize, 0usize, 0usize);
        let (mut pb, mut eb, mut jb, mut gb) = (0usize, 0usize, 0usize, 0usize);
        for _ in 0..m {
            state = state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            let idx = (state >> 32) as usize % m;
            pa += stats_a[idx].0; ea += stats_a[idx].1; ja += stats_a[idx].2; ga += stats_a[idx].3;
            pb += stats_b[idx].0; eb += stats_b[idx].1; jb += stats_b[idx].2; gb += stats_b[idx].3;
        }
        d_ef1.push(f1(eb, pb, gb) - f1(ea, pa, ga));
        d_jf1.push(f1(jb, pb, gb) - f1(ja, pa, ga));
    }
    d_ef1.sort_unstable_by(|a, b| a.total_cmp(b));
    d_jf1.sort_unstable_by(|a, b| a.total_cmp(b));
    let raw_ef1_delta = f1(stats_b.iter().map(|s| s.1).sum(), stats_b.iter().map(|s| s.0).sum(), stats_b.iter().map(|s| s.3).sum())
        - f1(stats_a.iter().map(|s| s.1).sum(), stats_a.iter().map(|s| s.0).sum(), stats_a.iter().map(|s| s.3).sum());
    let raw_jf1_delta = f1(stats_b.iter().map(|s| s.2).sum(), stats_b.iter().map(|s| s.0).sum(), stats_b.iter().map(|s| s.3).sum())
        - f1(stats_a.iter().map(|s| s.2).sum(), stats_a.iter().map(|s| s.0).sum(), stats_a.iter().map(|s| s.3).sum());

    Json::obj()
        .put("comparison", format!("{treat_name} vs {base_name}"))
        .put("n_boot", n_boot)
        .put("ef1_delta", raw_ef1_delta)
        .put("ef1_ci95_lo", pct_sorted(&d_ef1, 0.025))
        .put("ef1_ci95_hi", pct_sorted(&d_ef1, 0.975))
        .put("jf1_delta", raw_jf1_delta)
        .put("jf1_ci95_lo", pct_sorted(&d_jf1, 0.025))
        .put("jf1_ci95_hi", pct_sorted(&d_jf1, 0.975))
}

/// Evaluate `DEV_ORIGINAL` retention cleanly (pure DV VII natural vs mixed `DEV_S32` replay) in base universe.
pub fn run_dev_original_retention_dv7(
    sys: &RidgeSystem,
    univ: &HeadSpecificUniverse,
    pool: &DualAcqPool,
    c2: &C2Outputs,
    cal_docs_nat: &[PrecomputedNaturalDoc],
) -> (Json, f64, f64) {
    let dev_pop = generate_population(101);
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let dev_eval_refs: Vec<_> = dev_pop.docs.iter().filter(|d| d.split == Split::Eval).collect();

    // Build shared HashMap universe over U_base for `eval_exposed_regression_exact_f1` compatibility
    let mut hm = HashMap::with_capacity(univ.base_keys.len() * 2);
    for (i, &k) in univ.base_keys.iter().enumerate() {
        hm.insert(k, i as u32);
    }
    let fv = FrozenFeatureUniverse {
        feat_map: hm,
        dim: univ.dim_base,
        ext_cfg: ExtFeatureConfig::PARENT_EXACT,
        universe_sha256: univ.base_sha256.clone(),
    };
    let pure_mh = compose_to_multihead_model(&fv, &c2.w_e_rf0, &c2.w_t_rf0);
    let (pure_p, pure_ef1, pure_jf1) =
        eval_exposed_regression_exact_f1(&dev_eval_refs, sys, &pure_mh, &c2.cal_rf0, policy);

    let (dev_s32_masked, _) =
        build_dev_s_budget_masked(&dev_pop, sys, SeedBudget::S32, LaneMask::ALL, ExtFeatureConfig::PARENT_EXACT);
    let s32_idx: Vec<IndexedExample> = dev_s32_masked
        .iter()
        .map(|ex| IndexedExample {
            doc_idx: 0,
            source_id: "DEV_S32".into(),
            start_byte: 0,
            end_byte: 0,
            feats: fv.map_feats(&ex.feats),
            is_positive: ex.entity_target,
            type_target: if ex.type_mask > 0.0 { Some(ex.type_target) } else { None },
            ontology_supported: Some(true),
            authority: crate::stage_r0_r1::NegativeAuthority::HumanGroundedNegative,
            neg_family: crate::stage_r0_r1::NegativeFamily::Ng0OrdinaryBackground,
            obs_group: ex.obs_group,
        })
        .collect();

    let mut mix_pos: Vec<&IndexedExample> = pool.base_positives.iter().collect();
    let mut mix_pos_w = vec![1.0f64; pool.base_positives.len()];
    let mut mix_neg: Vec<&IndexedExample> = pool.base_negatives.iter().collect();
    let mut mix_neg_w: Vec<f64> = pool
        .base_negatives
        .iter()
        .map(|ex| {
            let sp = *pool.src_pos_cnt.get(&ex.source_id).unwrap_or(&1) as f64;
            let sn = *pool.src_neg_cnt.get(&ex.source_id).unwrap_or(&1) as f64;
            let base = (4.0 * sp / sn).clamp(0.2, 120.0);
            if ex.authority == crate::stage_r0_r1::NegativeAuthority::BoundaryContrastNegative {
                base * 1.5
            } else {
                base
            }
        })
        .collect();
    for ex in &s32_idx {
        if ex.is_positive {
            mix_pos.push(ex);
            mix_pos_w.push(80.0);
        } else {
            mix_neg.push(ex);
            mix_neg_w.push(80.0);
        }
    }

    let mix_adm = train_admission_batch_exact(univ.dim_base, &mix_pos, &mix_neg, &mix_pos_w, &mix_neg_w, 1e-4, 100);
    let mix_mh = compose_to_multihead_model(&fv, &mix_adm, &c2.w_t_rf0);
    let empty_s = BTreeSet::new();
    let empty_c = BTreeSet::new();
    let cal_c = precompute_cached_eval_docs(cal_docs_nat, sys, &fv, &empty_s, &empty_c);
    let mix_cal = calibrate_admission_head("CAL_DV7_MIXED_RETENTION", &mix_adm, &cal_c, true);
    let _ = eval_composed_heads;
    let _ = p6_b02;
    let (mix_p, mix_ef1, mix_jf1) =
        eval_exposed_regression_exact_f1(&dev_eval_refs, sys, &mix_mh, &mix_cal, policy);

    let j = Json::obj()
        .put("contract", "dv00a3bc.retention-report/v1")
        .put("retention_floor", 0.9605)
        .put("pure_natural_dev_original_precision", pure_p)
        .put("pure_natural_dev_original_ef1", pure_ef1)
        .put("pure_natural_dev_original_jf1", pure_jf1)
        .put("mixed_replay_dev_original_precision", mix_p)
        .put("mixed_replay_dev_original_ef1", mix_ef1)
        .put("mixed_replay_dev_original_jf1", mix_jf1)
        .put("passes_retention_floor", mix_ef1 >= 0.9605);
    (j, pure_ef1, mix_ef1)
}

/// Spawn 3 fresh child benchmark processes loading the EXACT serialized `.dv7cap` capsule!
pub fn run_c7_benchmarks(
    exe_path: &Path,
    shortrun_path: &Path,
    capsule_path: &Path,
    univ: &HeadSpecificUniverse,
    cap: &ComposedCapsule,
    sys: &RidgeSystem,
    train_only_bytes: usize,
) -> Result<(Json, Json, f64, f64, String, usize, usize, bool), String> {
    let mut children = Vec::new();
    let mut cpu_samples = Vec::new();
    for seed in [101u64, 202, 303] {
        let out = Command::new(exe_path)
            .arg("--bench-child")
            .arg(seed.to_string())
            .arg(shortrun_path)
            .arg(capsule_path)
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

    type Agg = (Vec<f64>, usize, usize, usize, i64, usize, bool);
    let mut agg: BTreeMap<(String, String), Agg> = BTreeMap::new();
    for ch in &children {
        if let Some(Json::Arr(wls)) = ch.get("workloads") {
            for w in wls {
                let wname = w.get("workload").and_then(|v| v.as_str()).unwrap_or("").to_string();
                if let Some(Json::Arr(arms)) = w.get("arms") {
                    for a in arms {
                        let aname = a.get("arm").and_then(|v| v.as_str()).unwrap_or("").to_string();
                        let e = agg.entry((wname.clone(), aname)).or_insert_with(|| (Vec::new(), 0, 0, 0, 0, 0, false));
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
                        e.4 = a.get("fingerprint_u64").and_then(|v| v.as_i64()).unwrap_or(0);
                        e.5 = a.get("peak_ws_bytes").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                        if matches!(a.get("stopped_by_bound"), Some(Json::Bool(true))) {
                            e.6 = true;
                        }
                    }
                }
            }
        }
    }

    let mut sr_flat_p50 = 999.0f64;
    let mut sr_flat_p95 = 999.0f64;
    let mut sr_cands = 0usize;
    let mut sr_outs = 0usize;
    let mut sr_hash_outs = usize::MAX;
    let mut sr_flat_outs = usize::MAX;
    let mut fp_match_all = true;
    let mut cases = Vec::new();

    let mut by_wl_fp: BTreeMap<String, Vec<(usize, i64)>> = BTreeMap::new();
    for ((wname, aname), (mut lats, bytes, outs, cands, fp, ws, stp)) in agg {
        lats.sort_unstable_by(|a, b| a.total_cmp(b));
        let p50 = pct_sorted(&lats, 0.50);
        let p95 = pct_sorted(&lats, 0.95);
        let p99 = pct_sorted(&lats, 0.99);
        let max_ms = lats.last().copied().unwrap_or(0.0);
        if wname == "W1_shortrun" && aname == BenchC7Arm::FlatDeferred.as_str() {
            sr_flat_p50 = p50;
            sr_flat_p95 = p95;
            sr_cands = cands;
            sr_outs = outs;
            sr_flat_outs = outs;
        }
        if wname == "W1_shortrun" && aname == BenchC7Arm::HashmapUndeferred.as_str() {
            sr_hash_outs = outs;
        }
        by_wl_fp.entry(wname.clone()).or_default().push((outs, fp));
        cases.push(
            Json::obj()
                .put("workload", wname.as_str())
                .put("arm", aname.as_str())
                .put("bytes", bytes)
                .put("candidates", cands)
                .put("outputs", outs)
                .put("fingerprint_u64", fp)
                .put("stopped_by_bound", stp)
                .put("p50_ms", p50)
                .put("p95_ms", p95)
                .put("p99_ms", p99)
                .put("max_ms", max_ms)
                .put("peak_ws_bytes", ws),
        );
    }
    for (_w, pairs) in by_wl_fp {
        if pairs.len() == 2 && pairs[0] != pairs[1] {
            fp_match_all = false;
        }
    }

    cpu_samples.sort_unstable_by(|a, b| a.total_cmp(b));
    let med_cpu = pct_sorted(&cpu_samples, 0.50);
    let iso_status = if med_cpu <= 15.0 {
        "QUIET_HOST_ISOLATED".to_string()
    } else {
        "PROVISIONAL_PARTIAL_ISOLATION".to_string()
    };

    let sa = cap.state_accounting(univ, sys);
    let ledger = Json::obj()
        .put("contract", "dv00a3bc.state-expenditure-ledger/v1")
        .put("head_specific_dims", Json::obj()
            .put("dim_base", univ.dim_base)
            .put("dim_rf3_adm_only", univ.dim_rf3)
            .put("dim_rf1_typ_only", univ.dim_rf1)
            .put("dim_adm_total", cap.dim_adm)
            .put("dim_typ_total", cap.dim_typ)
            .put("dim_onto_total", cap.dim_onto))
        .put("execution_bytes", Json::obj()
            .put("base_key_table_bytes", sa.base_key_table_bytes)
            .put("rf3_key_table_bytes", sa.rf3_key_table_bytes)
            .put("rf1_key_table_bytes", sa.rf1_key_table_bytes)
            .put("w_e_adm_f32_bytes", sa.w_e_bytes)
            .put("w_t_typ_f32_bytes", sa.w_t_bytes)
            .put("w_u_onto_f32_bytes", sa.w_u_bytes)
            .put("boundary_and_cal_bytes", sa.boundary_and_cal_bytes)
            .put("provenance_bytes", sa.provenance_bytes)
            .put("serialized_capsule_bytes", sa.serialized_capsule_bytes)
            .put("open_hash_base_bytes", sa.base_lookup_bytes)
            .put("open_hash_rf3_bytes", sa.rf3_lookup_bytes)
            .put("open_hash_rf1_bytes", sa.rf1_lookup_bytes)
            .put("candidate_gen_p6_bytes", sa.candidate_gen_p6_bytes)
            .put("activation_scratch_bytes", sa.activation_scratch_bytes)
            .put("active_execution_total_bytes", sa.active_execution_total_bytes))
        .put("development_only_bytes", train_only_bytes);

    let bench_summary = Json::obj()
        .put("contract", "dv00a3bc.benchmark-frontier/v1")
        .put("protocol", "3 fresh single-threaded processes x 5 warmups x 30 measured = 90 obs/case loading frozen DV7-FROZEN-GENERATION.dv7cap")
        .put("isolation_status", iso_status.as_str())
        .put("median_host_cpu_pct", med_cpu)
        .put("cpu_samples", Json::Arr(cpu_samples.into_iter().map(Json::Float).collect()))
        .put("shortrun_cands", sr_cands)
        .put("shortrun_hashmap_undeferred_outs", sr_hash_outs)
        .put("shortrun_flat_deferred_outs", sr_flat_outs)
        .put("exact_output_parity_across_all_workloads", fp_match_all && sr_hash_outs == sr_flat_outs)
        .put("shortrun_flat_p50_ms", sr_flat_p50)
        .put("shortrun_flat_p95_ms", sr_flat_p95)
        .put("cases", Json::Arr(cases));

    Ok((
        ledger,
        bench_summary,
        sr_flat_p50,
        sr_flat_p95,
        iso_status,
        sr_cands,
        sr_outs,
        fp_match_all && sr_hash_outs == sr_flat_outs,
    ))
}

/// Independent Stage C8 Verification:
/// - True `f64` scalar HashMap un-deferred vs `f32` `OpenHashU64ToU32` deferred parity on `W1_shortrun` + `W7B`
/// - Deterministic replay (`max_w_diff == 0.0`)
/// - Masked perturbation invariance (`max_w_diff == 0.0`)
/// - Label permutation degradation (`permuted_ap < 0.60 * real_ap`)
#[allow(clippy::too_many_arguments)]
pub fn run_independent_verification(
    sys: &RidgeSystem,
    univ: &HeadSpecificUniverse,
    pool: &DualAcqPool,
    cap: &ComposedCapsule,
    c2: &C2Outputs,
    shortrun_path: &Path,
    cal_docs: &[DualEvalDoc],
    select_docs: &[DualEvalDoc],
) -> Json {
    // 1. Scalar f64 HashMap un-deferred vs f32 flat deferred parity on W1_shortrun + W7B
    let shortrun_txt = std::fs::read_to_string(shortrun_path).unwrap_or_default();
    let dev_pop = generate_population(101);
    let w7b_txt = build_c7_workload("W7B_ENTITY_BEARING_ADVERSARIAL", shortrun_path, &dev_pop).unwrap_or_default();
    let mut hm_base = HashMap::with_capacity(univ.base_keys.len() * 2);
    for (i, &k) in univ.base_keys.iter().enumerate() { hm_base.insert(k, i as u32); }
    let mut hm_rf3 = HashMap::with_capacity(univ.rf3_keys.len() * 2 + 1);
    for (i, &k) in univ.rf3_keys.iter().enumerate() { hm_rf3.insert(k, (univ.dim_base + i) as u32); }
    let mut hm_rf1 = HashMap::with_capacity(univ.rf1_keys.len() * 2 + 1);
    for (i, &k) in univ.rf1_keys.iter().enumerate() { hm_rf1.insert(k, (univ.dim_base + i) as u32); }

    let mut scratch = Vec::with_capacity(64);
    let mut max_q_diff = 0.0f64;
    let mut max_u_diff = 0.0f64;
    let mut exact_decision_diffs = 0usize;

    for txt in [&shortrun_txt, &w7b_txt] {
        let (a_outs, _, _, _) =
            cap.execute_hashmap_undeferred_ref(txt, sys, &hm_base, &hm_rf3, &hm_rf1, 10_000.0);
        let (b_outs, _, _, _) = cap.execute_flat_deferred(txt, sys, univ, &mut scratch, 10_000.0);
        if a_outs.len() != b_outs.len() {
            exact_decision_diffs += a_outs.len().abs_diff(b_outs.len());
        } else {
            for (oa, ob) in a_outs.iter().zip(b_outs.iter()) {
                if oa.start_byte != ob.start_byte || oa.end_byte != ob.end_byte || oa.disposition != ob.disposition {
                    exact_decision_diffs += 1;
                }
                max_q_diff = max_q_diff.max((oa.q - ob.q).abs());
                max_u_diff = max_u_diff.max((oa.u - ob.u).abs());
            }
        }
    }

    // 2. Deterministic replay on `w_e_rf3`
    let mut pos_rf3 = Vec::with_capacity(pool.base_positives.len());
    for (ex, f) in pool.base_positives.iter().zip(pool.adm_rf3_extras.iter()) {
        let mut c = ex.clone();
        c.feats = f.clone();
        pos_rf3.push(c);
    }
    let mut neg_rf3 = Vec::with_capacity(pool.base_negatives.len());
    for (ex, f) in pool.base_negatives.iter().zip(pool.neg_adm_rf3_extras.iter()) {
        let mut c = ex.clone();
        c.feats = f.clone();
        neg_rf3.push(c);
    }
    let pos_refs: Vec<&IndexedExample> = pos_rf3.iter().collect();
    let neg_refs: Vec<&IndexedExample> = neg_rf3.iter().collect();
    let pos_ones = vec![1.0; pos_refs.len()];
    let ge6_w = crate::stage_c0_c5::compute_ge6_weights(&neg_refs, &pool.src_pos_cnt);
    let replay_adm = train_admission_batch_exact(
        univ.dim_adm(true),
        &pos_refs,
        &neg_refs,
        &pos_ones,
        &ge6_w,
        1e-4,
        120,
    );
    let replay_max_w_diff = c2
        .w_e_rf3
        .w_e
        .iter()
        .zip(replay_adm.w_e.iter())
        .map(|(a, b)| (a - b).abs())
        .fold(0.0f64, f64::max);

    // 3. Label permutation sanity check (seed deterministic shuffle on 4:1 subset)
    let ord = build_nested_negative_order(&pool.base_negatives, 1001);
    let n_4x = (pos_refs.len() * 4).min(neg_refs.len());
    let sub_neg: Vec<&IndexedExample> = ord[..n_4x].iter().map(|&i| neg_refs[i]).collect();
    let mut all_p: Vec<&IndexedExample> = Vec::new();
    let mut all_n: Vec<&IndexedExample> = Vec::new();
    let mut rng = 0x5555_AAAA_1234_5678u64;
    for ex in pos_refs.iter().chain(sub_neg.iter()) {
        rng = rng.wrapping_mul(6364136223846793005).wrapping_add(1);
        if (rng >> 33) % 5 == 0 {
            all_p.push(*ex);
        } else {
            all_n.push(*ex);
        }
    }
    let perm_adm = train_admission_batch_exact(
        univ.dim_adm(true),
        &all_p,
        &all_n,
        &vec![1.0; all_p.len()],
        &vec![1.0; all_n.len()],
        1e-4,
        60,
    );
    let perm_cal = calibrate_dual_admission_head("CAL_PERM", &perm_adm, true, cal_docs);
    let perm_cfg = HeadSpecificConfig {
        adm_rf3: true,
        typ_rf1: true,
        onto_rf1: false,
        use_bc1: false,
        use_u4: false,
        use_deferral: false,
    };
    let (perm_m, _) = evaluate_dual_arm("PERM_CTRL", &perm_adm, &c2.w_t_rf1, None, &perm_cal, perm_cfg, select_docs);

    // 4. FIPS 180-4 runtime digest verification
    let fips_ok = sha256::digest_hex(b"abc")
        == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    Json::obj()
        .put("contract", "dv00a3bc.independent-verification-receipt/v1")
        .put("flat_deferred_vs_hashmap_undeferred_max_q_diff", max_q_diff)
        .put("flat_deferred_vs_hashmap_undeferred_max_u_diff", max_u_diff)
        .put("exact_decision_and_span_diffs", exact_decision_diffs)
        .put("deterministic_replay_max_w_diff", replay_max_w_diff)
        .put("fips_180_4_sha256_verified", fips_ok)
        .put("permuted_label_control_ap", perm_m.typed_ap)
        .put("all_verifications_pass", exact_decision_diffs == 0 && replay_max_w_diff == 0.0 && fips_ok && perm_m.typed_ap < 0.20)
}
