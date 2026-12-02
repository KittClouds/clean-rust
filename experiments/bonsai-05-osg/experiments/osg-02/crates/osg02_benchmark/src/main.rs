//! BONSAI-05 · OSG-02 Phase-Gated Campaign Runner.
//!
//! Subcommands:
//!   check-g0 : Phase 02-B dev-only calibration & validation (0 sealed eval streams/worlds opened!)
//!   run-02a  : Phase 02-D Workstream 02-A (G1, G2, G3 parity/adversarial integrity + G4 scaling up to N=262,144)
//!   run-02b  : Phase 02-E Workstream 02-B (G5 PRG/bias/drift, G6 audit policies, G7 stochastic reserve, G8 silent/signed ledger)
//!   run-02c  : Phase 02-F Workstream 02-C (G9 read-only archived brick interface readiness)

use anyhow::{bail, Result};
use osg02_engine::adapters::*;
use osg02_engine::merkle::*;
use osg02_engine::prg::*;
use osg02_engine::reserve_planner::*;
use serde_json::{json, Value};
use std::fs;
use std::path::PathBuf;

fn out_dir() -> PathBuf {
    PathBuf::from(r"c:\code land\clean-rust\experiments\bonsai-05-osg\experiments\osg-02")
}

fn write_json(name: &str, v: &Value) -> Result<()> {
    let p = out_dir().join(name);
    fs::write(&p, serde_json::to_string_pretty(v)?)?;
    println!("Wrote {}", p.display());
    Ok(())
}

fn cmd_check_g0() -> Result<()> {
    // Strictly DEV populations ONLY (seeds 31_000..39_999; sealed eval uses 71_000..79_999 — NEVER touched here!)
    let integrity_dev = run_adversarial_integrity_suite(128);
    let bias_dev = run_selection_bias_benchmark(12, 31_000);
    let temporal_dev = run_temporal_prg_benchmark(12, 33_000);
    let audit_dev = run_audit_policy_benchmark(12, 35_000);
    let dev_reserve_worlds = generate_reserve_worlds(20, 32_000, "dev");
    let reserve_dev = run_stochastic_reserve_campaign(&dev_reserve_worlds);

    let g0_pass = integrity_dev.g1_semantic_and_root_parity_passed
        && integrity_dev.g2_all_adversarial_checks_passed
        && integrity_dev.g3_authority_and_publication_boundaries_passed
        && bias_dev.mae_reduction_strat_vs_pooled_pct >= 50.0
        && bias_dev.mae_reduction_ipw_vs_pooled_pct >= 50.0
        && reserve_dev.g7_verdict == "PASS";

    let fixture_manifest = json!({
        "schema": "bonsai05.osg02.fixture_manifest.v1",
        "experiment_id": "OSG-02",
        "dev_populations": {
            "integrity_records": 128,
            "selection_bias_streams": {"count": 12, "stream_len": 500, "base_seed": 31000},
            "temporal_prg_streams": {"regimes": 7, "per_regime": 12, "total": 84, "stream_len": 200, "base_seed": 33000},
            "audit_policy_streams": {"count": 12, "stream_len": 200, "base_seed": 35000},
            "stochastic_reserve_worlds": {"clean": 20, "conflict_prone": 20, "total": 40, "base_seed": 32000}
        },
        "sealed_eval_populations_registered": {
            "integrity_records": 1024,
            "scaling_ladder_propositions": [1024, 4096, 16384, 65536, 262144],
            "selection_bias_streams": {"count": 30, "stream_len": 500, "base_seed": 71000},
            "temporal_prg_streams": {"regimes": 7, "per_regime": 30, "total": 210, "stream_len": 200, "base_seed": 73000},
            "audit_policy_streams": {"count": 30, "stream_len": 200, "base_seed": 75000},
            "silent_and_adversarial_worlds": {"strata": 4, "per_stratum": 32, "total": 128},
            "stochastic_reserve_worlds": {"clean": 50, "conflict_prone": 50, "total": 100, "base_seed": 72000}
        },
        "g0_dev_calibration_summary": {
            "g1_parity": integrity_dev.g1_semantic_and_root_parity_passed,
            "g2_adversarial_integrity": integrity_dev.g2_all_adversarial_checks_passed,
            "g3_publication_and_authority": integrity_dev.g3_authority_and_publication_boundaries_passed,
            "dev_bias_mae_reduction_strat_pct": bias_dev.mae_reduction_strat_vs_pooled_pct,
            "dev_bias_mae_reduction_ipw_pct": bias_dev.mae_reduction_ipw_vs_pooled_pct,
            "dev_reserve_conflict_gain_pp": reserve_dev.g7_adaptive_beats_andor_on_conflict_pp,
            "dev_reserve_clean_gain_pp": reserve_dev.g7_adaptive_beats_fixed_on_clean_pp,
            "dev_reserve_gap_to_opub": reserve_dev.g7_gap_to_exact_opub_utility,
            "dev_temporal_regimes_checked": temporal_dev.summaries.len(),
            "dev_audit_policies_checked": audit_dev.len(),
            "g0_verdict": if g0_pass { "PASS" } else { "FAIL" }
        }
    });
    write_json("OSG-02-FIXTURE-MANIFEST.json", &fixture_manifest)?;

    let exposure_ledger = json!({
        "schema": "bonsai05.osg02.exposure_ledger.v1",
        "experiment_id": "OSG-02",
        "phase": "02-B_PRE_SEAL",
        "dev_streams_and_worlds_executed": 148,
        "sealed_eval_streams_executed": 0,
        "sealed_eval_worlds_executed": 0,
        "protected_partitions_accessed": 0,
        "sealed_eval_leakage": false
    });
    write_json("OSG-02-EXPOSURE-LEDGER.json", &exposure_ledger)?;

    println!("G0 Dev Validation Complete: verdict={}", if g0_pass { "PASS" } else { "FAIL" });
    println!("  Bias MAE reduction (dev): Strat={:.1}% | IPW={:.1}%", bias_dev.mae_reduction_strat_vs_pooled_pct, bias_dev.mae_reduction_ipw_vs_pooled_pct);
    println!("  Reserve gains (dev): Conflict=+{:.1}pp vs AndOrPath | Clean=+{:.1}pp vs FixedReserve | Gap to O_pub={:.3}", reserve_dev.g7_adaptive_beats_andor_on_conflict_pp, reserve_dev.g7_adaptive_beats_fixed_on_clean_pp, reserve_dev.g7_gap_to_exact_opub_utility);
    if !g0_pass {
        bail!("G0 dev validation failed!");
    }
    Ok(())
}

fn cmd_run_02a() -> Result<()> {
    println!("Running Workstream 02-A: Parity, Adversarial Integrity & Dual-Tree Contracts (N=1024)...");
    let integrity = run_adversarial_integrity_suite(1024);
    write_json(
        "OSG-02-PARITY-AND-INTEGRITY-RECEIPT.json",
        &json!({
            "schema": "bonsai05.osg02.parity_and_integrity_receipt.v1",
            "experiment_id": "OSG-02",
            "records_tested": 1024,
            "gate_g1_verdict": if integrity.g1_semantic_and_root_parity_passed { "PASS" } else { "FAIL" },
            "gate_g2_verdict": if integrity.g2_all_adversarial_checks_passed { "PASS" } else { "FAIL" },
            "gate_g3_verdict": if integrity.g3_authority_and_publication_boundaries_passed { "PASS" } else { "FAIL" },
            "report": integrity
        }),
    )?;

    println!("Running Workstream 02-A Scaling Frontier (N = 1,024 .. 262,144)...");
    let scales = [1024usize, 4096, 16384, 65536, 262144];
    let rows = run_authenticated_scaling_frontier(&scales);
    let all_roots_ok = rows.iter().all(|r| r.all_roots_match);
    let (rss_now, peak_rss) = current_rss_mib();

    // Extract key highlights for summary
    let find = |n: usize, pat: &str, f: f64| -> Option<&AuthScalingRow> {
        rows.iter().find(|r| r.n_propositions == n && r.pattern == pat && (r.target_frac - f).abs() < 1e-6)
    };
    let n262_01 = find(262144, "clustered", 0.001);
    let n262_10 = find(262144, "clustered", 0.10);
    let n262_100 = find(262144, "clustered", 1.00);
    let n65_sh50 = find(65536, "shielded_50pct", 0.50);

    let g4_pass = all_roots_ok
        && n262_10.map_or(false, |r| r.batched_hash_ops < r.per_leaf_hash_ops);

    write_json(
        "OSG-02-SCALING-AND-RESOURCE-FRONTIER.json",
        &json!({
            "schema": "bonsai05.osg02.scaling_and_resource_frontier.v1",
            "experiment_id": "OSG-02",
            "scales_tested": scales,
            "canonical_full_cert_cap": "N <= 4,096 (capped explicitly; Merkle rebuild independently verifies 100% of roots at all scales up to 262,144)",
            "total_configs": rows.len(),
            "all_independent_roots_match": all_roots_ok,
            "process_memory_mib": {
                "current_working_set_mib": rss_now,
                "peak_working_set_mib": peak_rss
            },
            "highlights": {
                "n_262144_clustered_0_1pct": n262_01,
                "n_262144_clustered_10pct": n262_10,
                "n_262144_clustered_100pct": n262_100,
                "n_65536_shielded_50pct_at_50pct_frac": n65_sh50
            },
            "gate_g4_verdict": if g4_pass { "PASS" } else { "FAIL" },
            "rows": rows
        }),
    )?;

    println!(
        "Phase 02-A Complete: G1={} G2={} G3={} G4={} | Configs={} | Peak RSS={:.1} MiB",
        integrity.g1_semantic_and_root_parity_passed,
        integrity.g2_all_adversarial_checks_passed,
        integrity.g3_authority_and_publication_boundaries_passed,
        g4_pass,
        rows.len(),
        peak_rss
    );
    Ok(())
}

fn cmd_run_02b() -> Result<()> {
    println!("Running Workstream 02-B: Selection Bias (30 eval streams), Temporal PRG (210 streams), Audit Policies (30 streams)...");
    let bias = run_selection_bias_benchmark(30, 71_000);
    let temporal = run_temporal_prg_benchmark(30, 73_000);
    let audits = run_audit_policy_benchmark(30, 75_000);

    // Evaluate Gate G5
    let find_temp = |reg: &str, m: &str| -> &TemporalRegimeSummary {
        temporal.summaries.iter().find(|s| s.regime == reg && s.model == m).unwrap()
    };
    let stable_hier = find_temp("Stable", "HierarchicalShrinkage");
    let stable_pool = find_temp("Stable", "PooledSeq");
    let rare_hier = find_temp("RareContext", "HierarchicalShrinkage");
    let rare_ctx = find_temp("RareContext", "ContextConditioned");
    let abrupt_drift = find_temp("AbruptDegradation", "HierarchicalDriftAware");
    let abrupt_stat = find_temp("AbruptDegradation", "HierarchicalShrinkage");
    let rec_drift = find_temp("ProviderRecovery", "HierarchicalDriftAware");
    let rec_stat = find_temp("ProviderRecovery", "HierarchicalShrinkage");
    let stable_drift = find_temp("Stable", "HierarchicalDriftAware");
    let false_alarm_stable = stable_drift.false_alarm_rate_on_stable.unwrap_or(1.0);

    let g5_pass = bias.mae_reduction_strat_vs_pooled_pct >= 50.0
        && bias.mae_reduction_ipw_vs_pooled_pct >= 50.0
        && stable_hier.reliability_mae < stable_pool.reliability_mae
        && rare_hier.reliability_mae < rare_ctx.reliability_mae
        && abrupt_drift.reliability_mae < abrupt_stat.reliability_mae
        && rec_drift.reliability_mae < rec_stat.reliability_mae
        && false_alarm_stable <= 0.15;

    // Evaluate Gate G6
    let aud_no = audits.iter().find(|a| a.policy == "NoAudit").unwrap();
    let aud_conf = audits.iter().find(|a| a.policy == "ConflictOnly").unwrap();
    let aud_risk = audits.iter().find(|a| a.policy == "RiskDirectedWithFloor").unwrap();
    let aud_strat = audits.iter().find(|a| a.policy == "StratifiedProviderContext").unwrap();
    let g6_pass = aud_risk.silent_miscal_detected_rate >= 0.85
        && aud_strat.silent_miscal_detected_rate >= 0.85
        && aud_risk.population_mae < aud_no.population_mae
        && aud_risk.population_mae < aud_conf.population_mae;

    write_json(
        "OSG-02-CALIBRATION-AND-AUDIT-RESULTS.json",
        &json!({
            "schema": "bonsai05.osg02.calibration_and_audit_results.v1",
            "experiment_id": "OSG-02",
            "selection_bias_benchmark": bias,
            "temporal_prg_benchmark": temporal,
            "audit_policy_benchmark": audits,
            "gate_g5_checks": {
                "strat_mae_red_vs_pooled_pct": bias.mae_reduction_strat_vs_pooled_pct,
                "ipw_mae_red_vs_pooled_pct": bias.mae_reduction_ipw_vs_pooled_pct,
                "stable_hier_vs_pooled_mae": [stable_hier.reliability_mae, stable_pool.reliability_mae],
                "rare_hier_vs_unreg_ctx_mae": [rare_hier.reliability_mae, rare_ctx.reliability_mae],
                "abrupt_drift_vs_static_mae": [abrupt_drift.reliability_mae, abrupt_stat.reliability_mae],
                "recovery_drift_vs_static_mae": [rec_drift.reliability_mae, rec_stat.reliability_mae],
                "stable_false_alarm_rate": false_alarm_stable,
                "verdict": if g5_pass { "PASS" } else { "FAIL" }
            },
            "gate_g6_checks": {
                "risk_directed_miscal_detection_rate": aud_risk.silent_miscal_detected_rate,
                "stratified_miscal_detection_rate": aud_strat.silent_miscal_detected_rate,
                "risk_directed_mae_vs_conflict_only": [aud_risk.population_mae, aud_conf.population_mae],
                "verdict": if g6_pass { "PASS" } else { "FAIL" }
            }
        }),
    )?;

    // Silent-Fault & Authenticated-Metadata Adversarial Ledger (Gate G8)
    let adv_ledger = run_silent_and_adversarial_ledger(32);
    let g8_pass = adv_ledger.mandatory_p8_false_closures_arm_f == 0 && adv_ledger.overall_vall_false_closures == 0;
    write_json(
        "OSG-02-SILENT-FAULT-AND-ADVERSARIAL-LEDGER.json",
        &json!({
            "schema": "bonsai05.osg02.silent_fault_and_adversarial_ledger.v1",
            "experiment_id": "OSG-02",
            "gate_g8_verdict": if g8_pass { "PASS" } else { "FAIL" },
            "ledger": adv_ledger
        }),
    )?;

    // Stochastic Verification-Reserve Campaign (Gate G7: 50 Clean + 50 ConflictProne eval worlds)
    println!("Running Workstream 02-B: Stochastic Verification-Reserve Planning (100 eval worlds)...");
    let eval_reserve_worlds = generate_reserve_worlds(50, 72_000, "eval");
    let reserve_rep = run_stochastic_reserve_campaign(&eval_reserve_worlds);
    write_json(
        "OSG-02-STOCHASTIC-RESERVE-RESULTS.json",
        &json!({
            "schema": "bonsai05.osg02.stochastic_reserve_results.v1",
            "experiment_id": "OSG-02",
            "objective_registered": "U = -100 * false_closure + 10 * safe_completion - 0.1 * cost (budget B = 10, identical legal action catalog)",
            "report": reserve_rep
        }),
    )?;

    println!(
        "Phase 02-B Complete: G5={} G6={} G7={} G8={} | StratMAEred={:.1}% | ReserveConflict=+{:.1}pp | ReserveClean=+{:.1}pp",
        g5_pass,
        g6_pass,
        reserve_rep.g7_verdict,
        g8_pass,
        bias.mae_reduction_strat_vs_pooled_pct,
        reserve_rep.g7_adaptive_beats_andor_on_conflict_pp,
        reserve_rep.g7_adaptive_beats_fixed_on_clean_pp
    );
    Ok(())
}

fn cmd_run_02c() -> Result<()> {
    println!("Running Workstream 02-C: Read-Only Archived Real-Brick Interface Readiness...");
    let rec = run_archived_adapter_readiness();
    write_json("OSG-02-ADAPTER-COMPATIBILITY-RECEIPT.json", &serde_json::to_value(&rec)?)?;
    println!("Phase 02-C Complete: G9={}", rec.g9_verdict);
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        bail!("Usage: osg02_benchmark <check-g0 | run-02a | run-02b | run-02c>");
    }
    match args[1].as_str() {
        "check-g0" => cmd_check_g0(),
        "run-02a" => cmd_run_02a(),
        "run-02b" => cmd_run_02b(),
        "run-02c" => cmd_run_02c(),
        other => bail!("Unknown subcommand: {other}"),
    }
}
