//! GENESIS-GEN · GEN-04 V02.2 statistical-contract diagnostic and Stage 2 development preflight.
//!
//! Authority boundary:
//! - `--preflight-dev-only` runs strictly over DEV_OPEN `packet_allowlist_v02.json` (`488` exposed dev queries).
//! - `--run-prospective` is strictly fail-closed until Stage 0 corpus custody, Stage 3 GEN-05 verbatim
//!   scientist forecasts, and Stage 4 Owner GO receipt are all verified on disk.

#[allow(dead_code)]
#[path = "../../../../genesis-gen-02/crates/gen_02_phase1/src/engine.rs"]
mod engine;
#[allow(dead_code)]
#[path = "../../../../genesis-gen-02/crates/gen_02_phase1/src/pack_eval.rs"]
mod pack_eval;
#[allow(dead_code)]
#[path = "../../../../genesis-gen-02/crates/gen_02_preflight/src/auditor.rs"]
mod auditor;
#[allow(dead_code)]
#[path = "../../../../genesis-gen-02/crates/gen_02_phase2/src/containment.rs"]
mod containment;
#[allow(dead_code)]
#[path = "../../../../genesis-gen-02/crates/gen_02_phase2/src/policy.rs"]
mod policy;

#[allow(dead_code)]
#[path = "../../../../genesis-gen-03/crates/gen_03_flight/src/alloc_audit.rs"]
mod alloc_audit;
#[allow(dead_code)]
#[path = "../../../../genesis-gen-03/crates/gen_03_flight/src/direct_runtime.rs"]
mod direct_runtime;
#[allow(dead_code)]
#[path = "../../../../genesis-gen-03/crates/gen_03_flight/src/shared.rs"]
mod shared;

mod custody_gates;
mod envelopes_and_atlas;
mod frozen_arms;
mod stats_lock;

#[global_allocator]
static GLOBAL: alloc_audit::CountingAlloc = alloc_audit::CountingAlloc;

use std::collections::BTreeMap;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use hashbrown::HashMap;
use serde::Serialize;

use alloc_audit::{with_alloc_audit, AllocStats};
use auditor::{family_active_utility, FamilyEndpoints};
use containment::ABSOLUTE_P95_CEILING_US;
use direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
use envelopes_and_atlas::{
    is_meta_policy_standdown_query, is_non_agentive_by_candidate, BudgetEnvelopeRow, V02_1_BUDGET_REGIMES,
};
use frozen_arms::{locked_v02_1_contenders, verify_locked_contenders, VerifiedContenderManifestRow};
use pack_eval::{
    alternative_satisfied_by_ids, minimum_feasible_alt, pack_cost_normalized_density, pack_greedy, PassageRecord,
};
use policy::BracketKind;
use shared::{load_exposed_dataset, round4, round6, summarize_sweep_matrix, ExposedDataset, SweepDistStats};
use stats_lock::{
    apply_holm_and_classify, compute_paired_cluster_hypothesis, validate_dev_null_calibration, wilson_ci95,
    EndpointEstimator, HypothesisStatsReport, NullCalibrationSummary, H1_EQUIV_MARGIN, H1_MID, H2_EQUIV_MARGIN,
    H2_MID,
};

fn verify_clean_substrates(repo_root: &Path) -> Result<()> {
    let qps = std::process::Command::new("git")
        .args(["-C", &repo_root.to_string_lossy(), "status", "--porcelain", "phoenix-native/crates/phoenix-lexical-qps"])
        .output()
        .context("git status canonical QPS")?;
    ensure!(
        qps.status.success() && String::from_utf8_lossy(&qps.stdout).trim().is_empty(),
        "Canonical phoenix-lexical-qps dirty"
    );
    for rel in [
        "experiments/genesis-gen-00",
        "experiments/genesis-gen-01",
        "experiments/genesis-gen-02",
        "experiments/genesis-gen-03/GEN_03_COMPOSITION_FLIGHT_REPORT.md",
        "experiments/genesis-gen-03/EXP_3E_PRE_EXECUTION_FORECASTS_V01.json",
        "experiments/genesis-gen-03/EXP_3C_FACTORIAL_LOCK_V01.json",
    ] {
        let out = std::process::Command::new("git")
            .args(["-C", &repo_root.to_string_lossy(), "diff", "--name-only", rel])
            .output()
            .with_context(|| format!("git diff {rel}"))?;
        ensure!(
            out.status.success() && String::from_utf8_lossy(&out.stdout).trim().is_empty(),
            "Tracked immutable archive modified: {rel}"
        );
    }
    Ok(())
}

#[derive(Serialize)]
struct ArmPreflightTelemetry {
    arm_id: String,
    bracket: String,
    descriptor: String,
    active_dof: usize,
    config_blake3: String,
    det_blake3_ord_observed: String,
    parity_488_exact: bool,
    pack_direct_zero_alloc_verified: bool,
    warm_dscratch_reallocs_after_sweep0: usize,
    full_op_alloc_488q: AllocStats,
    mean_alloc_calls_per_q: f64,
    perq_interleaved_272q_11sweeps: SweepDistStats,
    sweep_level_interleaved_272q_11sweeps: SweepDistStats,
    passes_88p8_perq: bool,
    ratio_to_same_bracket_ancestor_p95: f64,
    index_bytes_ord: usize,
    index_bytes_tx: usize,
    ratio_index_ord_to_ancestor: f64,
    ratio_index_tx_to_ancestor: f64,
    d4_non_agentive_by_checked: usize,
    d4_non_agentive_by_inversions: usize,
    d4_non_agentive_by_rate_and_ci95: (f64, f64, f64),
    d4_meta_policy_queries: usize,
    d4_meta_policy_false_demotions: usize,
}

#[derive(Serialize)]
struct Stage2PreflightReceipt {
    schema: String,
    stage: String,
    status: String,
    prospective_consumed: bool,
    canonical_qps_clean: bool,
    contender_manifest: Vec<VerifiedContenderManifestRow>,
    contender_preflight_telemetry: Vec<ArmPreflightTelemetry>,
    dev_exp4c_6_regimes_sample: Vec<BudgetEnvelopeRow>,
    dev_only_null_calibration: Vec<NullCalibrationSummary>,
    dev_only_stats_engine_smoke_test_ord_tx: Vec<HypothesisStatsReport>,
}

fn run_dev_preflight(repo_root: &Path, gen04_dir: &Path) -> Result<()> {
    verify_clean_substrates(repo_root)?;
    let manifest = verify_locked_contenders()?;
    let arms = locked_v02_1_contenders();
    let ds: ExposedDataset = load_exposed_dataset(repo_root)?;
    let n488 = ds.total_exposed_queries() as f64;

    println!("[STAGE 2 1/4] Checking 488/488 exact parity (text, payload, provenance, ranking), pack 0-alloc & full-op allocs across all 6 locked V02.1 contenders...");
    let mut det_ord_vec = Vec::with_capacity(arms.len());
    let mut alloc_totals = Vec::with_capacity(arms.len());
    let mut idx_ord_bytes = Vec::with_capacity(arms.len());
    let mut idx_tx_bytes = Vec::with_capacity(arms.len());
    let mut d4_by_n = vec![0_usize; arms.len()];
    let mut d4_by_inv = vec![0_usize; arms.len()];
    let mut d4_meta_n = vec![0_usize; arms.len()];
    let mut d4_meta_dem = vec![0_usize; arms.len()];

    for (ai, arm) in arms.iter().enumerate() {
        let cfg = arm.state.to_variant_config(arm.bracket);
        let mut h_ord = blake3::Hasher::new();
        let mut h_ord2 = blake3::Hasher::new();
        let mut tot_alloc = AllocStats::default();
        let (mut b_ord, mut b_tx) = (0_usize, 0_usize);

        for lp in ds.all_splits() {
            let pkt = &lp.packet;
            let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
            let pidx = engine::Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone());
            let mut pscr = engine::EngineScratch::with_capacity(pkt.passages.len(), cfg.m05_passive_max_window.is_some());
            let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
            let mut dscr = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());

            if lp.split_label == "ordinary_dev_v02" { b_ord = didx.footprint.total_index_bytes; }
            if lp.split_label == "transfer_dev_v02" { b_tx = didx.footprint.total_index_bytes; }

            let mut out_ids = Vec::with_capacity(64);
            let mut s_by = HashMap::with_capacity(128);
            let mut g_st = HashMap::with_capacity(128);
            let mut p_ids = Vec::with_capacity(128);
            let mut out_pack = Vec::with_capacity(64);

            // Warmup full split once BEFORE measuring pack 0-alloc / full-op allocs cleanly
            for q in &pkt.queries {
                let _ = run_mode_e2e_one(
                    ExecMode::DirectDenseScratch, &didx, &mut dscr, &q.text, &q.witness_alternatives,
                    &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt,
                    &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
                );
            }
            let snap_warm = dscr.alloc_snapshot();

            for q in &pkt.queries {
                let pref = pidx.search(&q.text, pkt.primary_depth, &mut pscr).ok();
                let pack_ref = pref.as_ref().map(|pr| {
                    if let (Some(a), Some(b)) = (cfg.m01_pack_alpha, cfg.m01_pack_beta) {
                        pack_cost_normalized_density(
                            &pr.menu_ids, &pr.scores_by_id, &pr.group_strengths, &q.witness_alternatives,
                            &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt.item_budget, pkt.byte_budget, pkt.token_budget, a, b,
                        )
                    } else {
                        pack_greedy(&pr.menu_ids, &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt.item_budget, pkt.byte_budget, pkt.token_budget)
                    }
                });

                let (dres, ast) = with_alloc_audit(|| {
                    run_mode_e2e_one(
                        ExecMode::DirectDenseScratch, &didx, &mut dscr, &q.text, &q.witness_alternatives,
                        &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt,
                        &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
                    )
                });
                ensure!(dscr.alloc_snapshot() == snap_warm, "WARM_DSCRATCH_GREW {} {}", arm.arm_id, q.query_id);
                tot_alloc.alloc_calls += ast.alloc_calls;
                tot_alloc.realloc_calls += ast.realloc_calls;
                tot_alloc.dealloc_calls += ast.dealloc_calls;
                tot_alloc.allocated_bytes += ast.allocated_bytes;

                match (&dres, &pack_ref, &pref) {
                    (Some(g), Some(r), Some(pr)) => {
                        ensure!(out_ids == pr.menu_ids, "MENU_PARITY_FAIL {} {}", arm.arm_id, q.query_id);
                        ensure!(out_pack == r.packed_text, "PACK_TEXT_PARITY_FAIL {} {}", arm.arm_id, q.query_id);
                        ensure!(g.used_bytes == r.used_bytes && g.used_tokens == r.used_tokens && g.complete == r.complete
                            && g.n_foils_packed == r.n_foils_packed && g.n_stale_packed == r.n_stale_packed
                            && g.stale_evidence_excluded == r.stale_evidence_excluded,
                            "PAYLOAD_OR_OUTCOME_PARITY_FAIL {} {}", arm.arm_id, q.query_id);

                        // Also test zero-alloc pack_direct_into isolation
                        let gc = didx.search_into(&q.text, pkt.primary_depth, &mut dscr, &mut out_ids).unwrap();
                        let (_, pa) = with_alloc_audit(|| {
                            didx.pack_direct_into(&mut dscr, gc, &q.witness_alternatives, &q.semantic_foils, pkt.item_budget, pkt.byte_budget, pkt.token_budget, &mut out_pack)
                        });
                        ensure!(pa.alloc_calls == 0 && pa.realloc_calls == 0, "PACK_HEAP_ALLOC {} {}", arm.arm_id, q.query_id);
                    }
                    (None, None, None) => {}
                    _ => bail!("ADMISSION_PARITY_FAIL {} {}", arm.arm_id, q.query_id),
                }

                if lp.split_label == "ordinary_dev_v02" {
                    for &id in &out_ids { h_ord.update(&id.to_le_bytes()); }
                    let _ = didx.search_into(&q.text, pkt.primary_depth, &mut dscr, &mut out_ids);
                    for &id in &out_ids { h_ord2.update(&id.to_le_bytes()); }
                }

                // D4 structural non-agentive 'by' check & meta-policy stand-down telemetry
                if is_non_agentive_by_candidate(&q.text, q.sub_type.as_deref()) && !q.semantic_foils.is_empty() {
                    d4_by_n[ai] += 1;
                    let w_sc = q.witness_alternatives.iter().flat_map(|a| a.iter()).filter_map(|w| {
                        didx.pool_scored_slice(&dscr).iter().find(|&&(_, d)| didx.ext_id(d) == w.passage_id).map(|x| x.0)
                    }).fold(0.0_f64, f64::max);
                    let f_sc = q.semantic_foils.iter().filter_map(|f| {
                        didx.pool_scored_slice(&dscr).iter().find(|&&(_, d)| didx.ext_id(d) == f.passage_id).map(|x| x.0)
                    }).fold(0.0_f64, f64::max);
                    if f_sc > w_sc + 1e-6 {
                        d4_by_inv[ai] += 1;
                    }
                }
                if is_meta_policy_standdown_query(&q.text, &q.cell_id) {
                    d4_meta_n[ai] += 1;
                    if dres.is_some_and(|x| !x.complete) {
                        d4_meta_dem[ai] += 1;
                    }
                }
            }
        }
        let d1 = h_ord.finalize().to_hex().to_string();
        ensure!(d1 == h_ord2.finalize().to_hex().to_string(), "NONDETERMINISM on {}", arm.arm_id);
        ensure!(d1 == arm.expected_det_blake3_ord, "DET_BLAKE3_ORD mismatch on {}", arm.arm_id);
        det_ord_vec.push(d1);
        alloc_totals.push(tot_alloc);
        idx_ord_bytes.push(b_ord);
        idx_tx_bytes.push(b_tx);
    }

    println!("[STAGE 2 2/4] Running 11-sweep dual-schedule DirectDenseScratch preflight timing over 272 dev queries...");
    let n_arms = arms.len();
    let n_dev = ds.ord.packet.queries.len() + ds.tx.packet.queries.len();
    let mut perq_ns = vec![vec![Vec::with_capacity(n_dev); 11]; n_arms];
    let mut sweep_ns = vec![vec![Vec::with_capacity(n_dev); 11]; n_arms];
    let mut warm_growth_sweeps = vec![0_usize; n_arms];

    for lp in [&ds.ord, &ds.tx] {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let mut didxs = Vec::with_capacity(n_arms);
        let mut dscratches = Vec::with_capacity(n_arms);
        for arm in &arms {
            let di = DenseIndex::build(&pkt.passages, pkt.multi_field, arm.state.to_variant_config(arm.bracket));
            let dsc = DenseScratch::with_capacity(pkt.passages.len(), di.n_rev_groups());
            didxs.push(di);
            dscratches.push(dsc);
        }
        let mut out_ids = Vec::with_capacity(64);
        let mut s_by = HashMap::with_capacity(128);
        let mut g_st = HashMap::with_capacity(128);
        let mut p_ids = Vec::with_capacity(128);
        let mut out_pack = Vec::with_capacity(64);
        let mut snap0_vec: Vec<(usize, usize, usize, usize, usize, usize)> = Vec::new();

        for sw in 0..12_usize {
            let meas = sw >= 1;
            let swi = sw.saturating_sub(1);
            for (qi, q) in pkt.queries.iter().enumerate() {
                for rot in 0..n_arms {
                    let ai = (sw + qi + rot) % n_arms;
                    let t0 = Instant::now();
                    let _ = run_mode_e2e_one(
                        ExecMode::DirectDenseScratch, &didxs[ai], &mut dscratches[ai], &q.text,
                        &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt,
                        &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
                    );
                    let el = t0.elapsed().as_nanos() as u64;
                    if meas {
                        perq_ns[ai][swi].push(el);
                        if dscratches[ai].alloc_snapshot() != snap0_vec[ai] {
                            warm_growth_sweeps[ai] += 1;
                        }
                    }
                }
            }
            if sw == 0 {
                snap0_vec = dscratches.iter().map(|d| d.alloc_snapshot()).collect();
            }
        }
        for sw in 0..12_usize {
            let meas = sw >= 1;
            let swi = sw.saturating_sub(1);
            for rot in 0..n_arms {
                let ai = (sw + rot) % n_arms;
                for q in &pkt.queries {
                    let t0 = Instant::now();
                    let _ = run_mode_e2e_one(
                        ExecMode::DirectDenseScratch, &didxs[ai], &mut dscratches[ai], &q.text,
                        &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt,
                        &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
                    );
                    let el = t0.elapsed().as_nanos() as u64;
                    if meas {
                        sweep_ns[ai][swi].push(el);
                        if dscratches[ai].alloc_snapshot() != snap0_vec[ai] {
                            warm_growth_sweeps[ai] += 1;
                        }
                    }
                }
            }
        }
    }

    let pq_stats: Vec<SweepDistStats> = perq_ns.iter().map(|m| summarize_sweep_matrix(m)).collect::<Result<Vec<_>>>()?;
    let sw_stats: Vec<SweepDistStats> = sweep_ns.iter().map(|m| summarize_sweep_matrix(m)).collect::<Result<Vec<_>>>()?;

    let mut telemetry = Vec::with_capacity(n_arms);
    for (ai, arm) in arms.iter().enumerate() {
        let anc_idx = match arm.bracket {
            BracketKind::NakedLexicalPos => 0_usize,
            BracketKind::ObservabilityBoundaryMeta => 3_usize,
        };
        let pq = pq_stats[ai].clone();
        let sw = sw_stats[ai].clone();
        let by_ci = if d4_by_n[ai] > 0 { wilson_ci95(d4_by_inv[ai], d4_by_n[ai])? } else { (0.0, 0.0, 0.0) };
        telemetry.push(ArmPreflightTelemetry {
            arm_id: arm.arm_id.to_string(),
            bracket: arm.bracket.as_str().to_string(),
            descriptor: arm.state.descriptor_id(),
            active_dof: arm.expected_dof,
            config_blake3: arm.expected_config_blake3.to_string(),
            det_blake3_ord_observed: det_ord_vec[ai].clone(),
            parity_488_exact: true,
            pack_direct_zero_alloc_verified: true,
            warm_dscratch_reallocs_after_sweep0: warm_growth_sweeps[ai],
            full_op_alloc_488q: alloc_totals[ai],
            mean_alloc_calls_per_q: round4((alloc_totals[ai].alloc_calls + alloc_totals[ai].realloc_calls) as f64 / n488),
            ratio_to_same_bracket_ancestor_p95: round4(pq.per_query_median_p95_us / pq_stats[anc_idx].per_query_median_p95_us),
            index_bytes_ord: idx_ord_bytes[ai],
            index_bytes_tx: idx_tx_bytes[ai],
            ratio_index_ord_to_ancestor: round4(idx_ord_bytes[ai] as f64 / idx_ord_bytes[anc_idx] as f64),
            ratio_index_tx_to_ancestor: round4(idx_tx_bytes[ai] as f64 / idx_tx_bytes[anc_idx] as f64),
            passes_88p8_perq: pq.per_query_median_p95_us <= ABSOLUTE_P95_CEILING_US + 1e-9,
            perq_interleaved_272q_11sweeps: pq,
            sweep_level_interleaved_272q_11sweeps: sw,
            d4_non_agentive_by_checked: d4_by_n[ai],
            d4_non_agentive_by_inversions: d4_by_inv[ai],
            d4_non_agentive_by_rate_and_ci95: by_ci,
            d4_meta_policy_queries: d4_meta_n[ai],
            d4_meta_policy_false_demotions: d4_meta_dem[ai],
        });
    }

    println!("[STAGE 2 3/4] Running EXP-4C 6-regime preflight check on exposed dev splits...");
    let mut env_rows = Vec::new();
    for reg in V02_1_BUDGET_REGIMES {
        for arm in arms.iter().take(3) {
            let cfg = arm.state.to_variant_config(arm.bracket);
            let mut row = BudgetEnvelopeRow {
                regime_id: reg.regime_id.to_string(),
                role: reg.role.to_string(),
                arm_id: arm.arm_id.to_string(),
                requested_item_budget: reg.item_budget,
                effective_menu_item_cap: 0,
                item_cap_truncated_by_menu_k: false,
                byte_budget: reg.byte_budget,
                token_budget: reg.token_budget,
                n_total_queries: 0,
                n_unresolved_judgments: 0,
                n_a2_corpus_absent: 0,
                n_a4_physical_infeasible: 0,
                n_oracle_feasible: 0,
                n_complete_text_and_payload: 0,
                n_packing_failure_acquired_incomplete: 0,
                n_acquisition_failure_feasible_not_acquired: 0,
                c_total: 0.0,
                c_feasible: None,
                foils_packed_total: 0,
                non_foils_packed_total: 0,
                slot_foil_rate_micro: 0.0,
            };
            for lp in [&ds.ord, &ds.tx, &ds.ge] {
                let mut pkt = lp.packet.clone();
                pkt.item_budget = reg.item_budget;
                pkt.byte_budget = reg.byte_budget;
                pkt.token_budget = Some(reg.token_budget);
                let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
                let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
                let mut dscr = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
                let mut out_ids = Vec::with_capacity(64);
                let mut s_by = HashMap::with_capacity(128);
                let mut g_st = HashMap::with_capacity(128);
                let mut p_ids = Vec::with_capacity(128);
                let mut out_pack = Vec::with_capacity(64);

                for q in &pkt.queries {
                    row.n_total_queries += 1;
                    let pres = q.witness_alternatives.iter().any(|a| !a.is_empty() && a.iter().all(|w| corpus_ref.contains_key(&w.passage_id)));
                    if !pres {
                        row.n_a2_corpus_absent += 1;
                        continue;
                    }
                    if !minimum_feasible_alt(&q.witness_alternatives, None, &corpus_ref, &lp.tok_counts, reg.item_budget, reg.byte_budget, Some(reg.token_budget)) {
                        row.n_a4_physical_infeasible += 1;
                        continue;
                    }
                    row.n_oracle_feasible += 1;
                    let ps = run_mode_e2e_one(
                        ExecMode::DirectDenseScratch, &didx, &mut dscr, &q.text, &q.witness_alternatives,
                        &q.semantic_foils, &corpus_ref, &lp.tok_counts, &pkt,
                        &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
                    );
                    if let Some(ref s) = ps {
                        row.foils_packed_total += s.n_foils_packed;
                        row.non_foils_packed_total += out_pack.len().saturating_sub(s.n_foils_packed);
                    }
                    let acq = alternative_satisfied_by_ids(&q.witness_alternatives, &out_ids);
                    if ps.is_some_and(|x| x.complete) {
                        row.n_complete_text_and_payload += 1;
                    } else if acq {
                        row.n_packing_failure_acquired_incomplete += 1;
                    } else {
                        row.n_acquisition_failure_feasible_not_acquired += 1;
                    }
                }
            }
            row.compute_rates();
            env_rows.push(row);
        }
    }

    println!("[STAGE 2 4/4] Validating Stage 1 statistical engine & null calibration on 34 exposed ORD U TX dev families...");
    let eval_dev_ot = |arm: &frozen_arms::LockedContender| -> (Vec<f64>, Vec<f64>) {
        let cfg = arm.state.to_variant_config(arm.bracket);
        let mut cs = Vec::new();
        let mut us = Vec::new();
        for lp in [&ds.ord, &ds.tx] {
            let pkt = &lp.packet;
            let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
            let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
            let mut dscr = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
            let mut out_ids = Vec::with_capacity(64);
            let mut s_by = HashMap::with_capacity(128);
            let mut g_st = HashMap::with_capacity(128);
            let mut p_ids = Vec::with_capacity(128);
            let mut out_pack = Vec::with_capacity(64);

            struct Acc { n: usize, comp: usize, ndcg: f64, excl: usize, foil: usize, sp: std::collections::HashSet<String> }
            let mut fams: BTreeMap<String, Acc> = BTreeMap::new();
            let mut sm: HashMap<String, Vec<bool>> = HashMap::new();
            for q in &pkt.queries {
                let ps = run_mode_e2e_one(
                    ExecMode::DirectDenseScratch, &didx, &mut dscr, &q.text, &q.witness_alternatives, &q.semantic_foils,
                    &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
                );
                didx.pool_scored_ids_into(&dscr, &mut p_ids);
                let (_, _, _, ndcg, _) = pack_eval::compute_ir(&out_ids, &p_ids, &q.witness_alternatives, pkt.primary_depth);
                let (c, ex, fl) = ps.map_or((false, true, false), |s| (s.complete, s.stale_evidence_excluded, s.n_foils_packed > 0));
                let w_sc = q.witness_alternatives.iter().flat_map(|a| a.iter()).filter_map(|w| didx.pool_scored_slice(&dscr).iter().find(|&&(_, d)| didx.ext_id(d) == w.passage_id).map(|x| x.0)).fold(0.0_f64, f64::max);
                let f_sc = q.semantic_foils.iter().filter_map(|f| didx.pool_scored_slice(&dscr).iter().find(|&&(_, d)| didx.ext_id(d) == f.passage_id).map(|x| x.0)).fold(0.0_f64, f64::max);
                let fa = fams.entry(q.family_id.clone()).or_insert(Acc { n: 0, comp: 0, ndcg: 0.0, excl: 0, foil: 0, sp: Default::default() });
                fa.n += 1; fa.comp += usize::from(c); fa.ndcg += ndcg; fa.excl += usize::from(ex); fa.foil += usize::from(fl);
                if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                    if let Some(pg) = &q.pair_group_id {
                        fa.sp.insert(pg.clone());
                        sm.entry(pg.clone()).or_default().push(w_sc > f_sc + 1e-6);
                    }
                }
            }
            for (fid, a) in fams {
                let d = a.n as f64;
                let s = if a.sp.is_empty() { None } else {
                    let ok = a.sp.iter().filter(|pg| sm.get(*pg).is_some_and(|v| v.len() >= 2 && v.iter().all(|&b| b))).count();
                    Some(ok as f64 / a.sp.len() as f64)
                };
                let ep = FamilyEndpoints {
                    family_id: fid, n_queries: a.n, comp: a.comp as f64 / d, rank_ndcg10: a.ndcg / d,
                    sens: s, excl: 0.5 * (a.excl as f64 / d) + 0.5 * (1.0 - a.foil as f64 / d),
                };
                cs.push(round6(ep.comp));
                us.push(round6(family_active_utility(&ep).unwrap()));
            }
        }
        (cs, us)
    };

    let (ord_c, ord_u) = eval_dev_ot(&arms[0]);
    let (pld_c, pld_u) = eval_dev_ot(&arms[1]);
    let (_, gen_u) = eval_dev_ot(&arms[2]);

    let null_calib = validate_dev_null_calibration(&ord_c, &ord_u, 1000)?;
    ensure!(null_calib.iter().all(|n| n.calibration_pass), "STAGE2_NULL_CALIBRATION_FAILED");

    let mut h1 = compute_paired_cluster_hypothesis("H1_DEV_SMOKE_ORD_TX_34F", EndpointEstimator::FamilyMacroMean, &ord_c, &pld_c, H1_MID, H1_EQUIV_MARGIN, 10_000, 2_000, 0xA11CE_0001)?;
    let mut h2 = compute_paired_cluster_hypothesis("H2_DEV_SMOKE_ORD_TX_34F", EndpointEstimator::FractionalCvar0p20, &pld_u, &gen_u, H2_MID, H2_EQUIV_MARGIN, 10_000, 2_000, 0xA11CE_0002)?;
    apply_holm_and_classify(&mut h1, &mut h2);

    let res_dir = gen04_dir.join("results");
    fs::create_dir_all(&res_dir)?;
    let rec = Stage2PreflightReceipt {
        schema: "genesis_gen.gen04_stage2_dev_preflight/v02_1".to_string(),
        stage: "STAGE_2_V02_1_DEV_PREFLIGHT_COMPLETE".to_string(),
        status: "NONPROSPECTIVE_REVIEW_ONLY".to_string(),
        prospective_consumed: false,
        canonical_qps_clean: true,
        contender_manifest: manifest,
        contender_preflight_telemetry: telemetry,
        dev_exp4c_6_regimes_sample: env_rows,
        dev_only_null_calibration: null_calib,
        dev_only_stats_engine_smoke_test_ord_tx: vec![h1, h2],
    };
    let out_path = res_dir.join("gen04_stage2_dev_preflight_receipt_v02_1_review.json");
    fs::write(&out_path, serde_json::to_string_pretty(&rec)?)?;
    ensure!(fs::metadata(&out_path)?.len() <= 2 * 1024 * 1024);
    println!("[OK] Stage 2 Dev-Only Preflight written cleanly to {}", out_path.display());
    Ok(())
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let gen04_dir = repo_root.join("experiments/genesis-gen-04");
    let args: Vec<String> = env::args().collect();
    if args.iter().any(|a| a == "--run-prospective") {
        custody_gates::enforce_stage4_prospective_gates(&gen04_dir)?;
        bail!("Stage 5 prospective corpus loader intentionally unimplemented until sealed custody manifest is bound post-GO.");
    }
    run_dev_preflight(&repo_root, &gen04_dir)
}

#[cfg(test)]
mod tests {
    use super::*;
    use custody_gates::{enforce_stage4_prospective_gates, validate_track1_world_manifest, ProceduralProspectiveManifest, WorldClusterEntry};
    use stats_lock::{apply_holm_and_classify, compute_paired_cluster_hypothesis, cvar_0p20_slice, wilson_ci95, EndpointEstimator};

    #[test]
    fn test_locked_6_contenders_and_dofs() {
        let rows = verify_locked_contenders().unwrap();
        assert_eq!(rows.len(), 6);
        let dofs: Vec<usize> = rows.iter().map(|r| r.active_dof).collect();
        assert_eq!(dofs, vec![0, 6, 8, 2, 7, 9]);
        // Must preserve exact w=6, b=0.85 on OPT-GEN and OPT-GEN+META
        assert_eq!(rows[2].m05_2_params, Some((6, 0.85)));
        assert_eq!(rows[5].m05_2_params, Some((6, 0.85)));
        // Must enforce non-zero locked det_blake3_ord on all 6 arms, including OPT-DEV-ORD+META
        for r in &rows {
            assert_eq!(r.det_blake3_ord_expected.len(), 64);
            assert!(!r.det_blake3_ord_expected.chars().all(|c| c == '0'));
        }
        assert_eq!(
            rows[3].det_blake3_ord_expected,
            "9ef0588e02e29e45ac5480ad64f62f5ec73a535fb347710d79da3dbdfd3f59e8"
        );
    }

    #[test]
    fn test_stats_lock_v02_1_sign_flip_bootstrap_holm_and_tost() {
        let a: Vec<f64> = (0..40).map(|i| 0.10 + 0.02 * (i as f64)).collect();
        let b: Vec<f64> = (0..40).map(|i| (0.22 + 0.018 * (i as f64)).min(0.99)).collect();
        assert!((cvar_0p20_slice(&a[..10]).unwrap() - 0.11).abs() < 1e-9);
        let mut h1 = compute_paired_cluster_hypothesis("H1", EndpointEstimator::FamilyMacroMean, &a, &b, 0.05, 0.025, 500, 500, 11).unwrap();
        let mut h2 = compute_paired_cluster_hypothesis("H2", EndpointEstimator::FractionalCvar0p20, &a, &b, 0.03, 0.015, 500, 500, 22).unwrap();
        apply_holm_and_classify(&mut h1, &mut h2);
        assert!(h1.holm_adjusted_p_sup < 0.05);
        assert!(h2.holm_adjusted_p_sup < 0.05);
        assert!(h1.holm_lower_bound_exceeds_mid || h1.classification == "POSITIVE_SUPERIORITY_SUPPORTED");

        // Exact null equality => cannot claim superiority, passes equivalence
        let mut e1 = compute_paired_cluster_hypothesis("E1", EndpointEstimator::FamilyMacroMean, &a, &a, 0.05, 0.025, 400, 400, 33).unwrap();
        let mut e2 = compute_paired_cluster_hypothesis("E2", EndpointEstimator::FractionalCvar0p20, &a, &a, 0.03, 0.015, 400, 400, 44).unwrap();
        apply_holm_and_classify(&mut e1, &mut e2);
        assert_eq!(e1.classification, "PRACTICAL_EQUIVALENCE");
        assert_eq!(e2.classification, "PRACTICAL_EQUIVALENCE");
    }

    #[test]
    fn test_wilson_ci_and_d4_and_exp4c_caps() {
        let (p, lo, hi) = wilson_ci95(0, 100).unwrap();
        assert_eq!(p, 0.0);
        assert!(lo == 0.0 && hi > 0.03 && hi < 0.04);
        assert!(is_non_agentive_by_candidate("packet routed by gateway", None));
        assert!(!is_non_agentive_by_candidate("alpha was validated by beta", Some("cleanroom_passive_voice")));
        assert!(is_meta_policy_standdown_query("supersession_policy check", "G6_EXPLICIT"));

        let mut loose = BudgetEnvelopeRow {
            regime_id: "Loose".into(), role: "DIAGNOSTIC_LOOSE".into(), arm_id: "OPT-GEN".into(),
            requested_item_budget: 32, effective_menu_item_cap: 0, item_cap_truncated_by_menu_k: false,
            byte_budget: 65536, token_budget: 3000, n_total_queries: 100, n_unresolved_judgments: 0,
            n_a2_corpus_absent: 5, n_a4_physical_infeasible: 15, n_oracle_feasible: 80,
            n_complete_text_and_payload: 60, n_packing_failure_acquired_incomplete: 10, n_acquisition_failure_feasible_not_acquired: 10,
            c_total: 0.0, c_feasible: None, foils_packed_total: 5, non_foils_packed_total: 95, slot_foil_rate_micro: 0.0,
        };
        loose.compute_rates();
        assert_eq!(loose.effective_menu_item_cap, 24);
        assert!(loose.item_cap_truncated_by_menu_k);
        assert_eq!(loose.c_total, 0.6);
        assert_eq!(loose.c_feasible, Some(0.75));
    }

    #[test]
    fn test_track1_120_world_validator_and_stage4_fail_closed() {
        let mut worlds = Vec::new();
        for (ai, ax) in ["G1", "G2", "G3", "G4", "G5", "G6"].iter().enumerate() {
            for wi in 0..20_usize {
                let nov = ["N1", "N2", "N3"][(ai * 20 + wi) % 3];
                worlds.push(WorldClusterEntry {
                    world_id: format!("{ax}_w{wi:02}"),
                    generator_template_id: format!("tpl_{ax}_{wi:02}"),
                    axis: (*ax).to_string(),
                    novelty_stratum: nov.to_string(),
                    n_queries: 8,
                    seed: (ai * 100 + wi) as u64,
                });
            }
        }
        let man = ProceduralProspectiveManifest {
            schema: "test".into(), construction_provenance: "independent".into(),
            independent_of_gen00_to_gen03: true, no_passive_enrichment_applied: true, world_clusters: worlds,
        };
        let v = validate_track1_world_manifest(&man).unwrap();
        assert_eq!(v.total_worlds, 120);
        assert_eq!(v.approx_total_queries, 960);

        // Stage 4 must fail closed right now because Stage 3 forecasts & Owner GO are uncommitted
        let g04 = PathBuf::from(r"C:\code land\clean-rust\experiments\genesis-gen-04");
        assert!(enforce_stage4_prospective_gates(&g04).is_err());
    }
}
