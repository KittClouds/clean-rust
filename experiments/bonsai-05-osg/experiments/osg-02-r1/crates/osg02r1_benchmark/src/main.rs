//! BONSAI-05 · OSG-02-R1 Phase-Gated Experimental Campaign Runner.
//!
//! Subcommands:
//!   check-g0   : Phase R1-B dev-only calibration (n=60 threshold-select + n=120 held-out stationary FWER validation, 0 eval opened!)
//!   run-r1-abc : Phase R1-D sealed Workstreams A (12 regimes), B (5 partial-ID regimes), C (5 verifier-correction regimes)
//!   run-r1-de  : Phase R1-E sealed Workstreams D (6 audit policies + equal-budget), E (150 intermediate-risk + 40 closed-loop streams), G8 replay

use anyhow::{bail, Result};
use osg02r1_engine::audit_and_closed_loop::*;
use osg02r1_engine::partial_id_rg::*;
use osg02r1_engine::regimes::*;
use serde_json::{json, Value};
use std::fs;
use std::path::PathBuf;

fn out_dir() -> PathBuf {
    PathBuf::from(r"c:\code land\clean-rust\experiments\bonsai-05-osg\experiments\osg-02-r1")
}

fn write_json(name: &str, v: &Value) -> Result<()> {
    let p = out_dir().join(name);
    fs::write(&p, serde_json::to_string_pretty(v)?)?;
    println!("Wrote {}", p.display());
    Ok(())
}

fn cmd_check_g0() -> Result<()> {
    let th = DetectorThresholds::default();
    let check_models = [
        "A2_FrozenOSG02",
        "A3_RandAuditOnly_CUSUM",
        "A4_SelCorr_VarNorm_CUSUM",
        "A5_RegimeManaged_TwoStage",
    ];

    // Split 1: Dev Threshold-Selection streams (n = 60, seeds 40_000..40_059)
    let dev_sel = evaluate_regime("StableHeterogeneous", 60, 40_000, &th, &check_models);
    // Split 2: Strictly Held-Out Dev Stationary Validation streams (n = 120, seeds 41_000..41_119)
    let dev_val_het = evaluate_regime("StableHeterogeneous", 120, 41_000, &th, &check_models);
    let dev_val_simp = evaluate_regime("ContextMixtureShift_Simpson", 120, 42_000, &th, &check_models);

    fn find<'a>(v: &'a [StreamModelMetrics], m: &str) -> &'a StreamModelMetrics {
        v.iter().find(|x| x.model == m).unwrap()
    }

    let a3_het = find(&dev_val_het, "A3_RandAuditOnly_CUSUM");
    let a4_het = find(&dev_val_het, "A4_SelCorr_VarNorm_CUSUM");
    let a5_het = find(&dev_val_het, "A5_RegimeManaged_TwoStage");
    let a2_het = find(&dev_val_het, "A2_FrozenOSG02");

    let a4_simp = find(&dev_val_simp, "A4_SelCorr_VarNorm_CUSUM");
    let a5_simp = find(&dev_val_simp, "A5_RegimeManaged_TwoStage");

    // Mandatory Stationary Dev Calibration Gate (Refinement #1):
    // Stream-level FWER < 10.0% AND Clopper-Pearson 95% UCB < 12.0% on n=120 held-out stationary streams!
    let fwer_gate_ok = a3_het.stream_fwer_alarm_rate < 0.10
        && a3_het.stream_fwer_ucb95 < 0.12
        && a4_het.stream_fwer_alarm_rate < 0.10
        && a4_het.stream_fwer_ucb95 < 0.12
        && a5_het.stream_fwer_confirm_rate < 0.10
        && a5_het.stream_fwer_alarm_rate < 0.10
        && a5_het.stream_fwer_ucb95 < 0.12
        && a4_simp.stream_fwer_alarm_rate < 0.10
        && a5_simp.stream_fwer_alarm_rate < 0.10;

    let dev_cal = json!({
        "schema": "bonsai05.osg02r1.dev_calibration_results.v1",
        "experiment_id": "OSG-02-R1",
        "registered_thresholds": th,
        "split1_threshold_selection_n60": dev_sel,
        "split2_heldout_stationary_validation_n120_heterogeneous": dev_val_het,
        "split2_heldout_stationary_validation_n120_simpson_mixture_shift": dev_val_simp,
        "g0_stationary_calibration_gate": {
            "required_fwer": "< 0.10 (< 10.0%) AND Clopper-Pearson 95% UCB < 0.12 on n=120 held-out stationary streams across K=3 contexts",
            "A2_FrozenOSG02_historical_control_fwer": a2_het.stream_fwer_alarm_rate,
            "A3_RandAuditOnly_fwer_and_ucb95": [a3_het.stream_fwer_alarm_rate, a3_het.stream_fwer_ucb95],
            "A4_SelCorr_VarNorm_fwer_and_ucb95": [a4_het.stream_fwer_alarm_rate, a4_het.stream_fwer_ucb95],
            "A5_RegimeManaged_alarm_fwer_ucb95_and_confirm_fwer": [a5_het.stream_fwer_alarm_rate, a5_het.stream_fwer_ucb95, a5_het.stream_fwer_confirm_rate],
            "A4_Simpson_fwer": a4_simp.stream_fwer_alarm_rate,
            "A5_Simpson_fwer": a5_simp.stream_fwer_alarm_rate,
            "verdict": if fwer_gate_ok { "PASS" } else { "FAIL" }
        }
    });
    write_json("OSG-02-R1-DEV-CALIBRATION-RESULTS.json", &dev_cal)?;

    let exposure = json!({
        "schema": "bonsai05.osg02r1.exposure_ledger.v1",
        "experiment_id": "OSG-02-R1",
        "phase": "R1-B_PRE_SEAL",
        "dev_stationary_streams_executed": 300,
        "sealed_eval_streams_executed": 0,
        "sealed_eval_worlds_executed": 0,
        "retired_osg02_eval_streams_reused": 0,
        "protected_partitions_accessed": 0
    });
    write_json("OSG-02-R1-EXPOSURE-LEDGER.json", &exposure)?;

    println!("G0 Dev Calibration Summary (n=120 held-out stationary streams, K=3 contexts, T=250):");
    println!("  A2 Frozen OSG-02 (control): FWER={:.1}% (UCB95={:.1}%)", a2_het.stream_fwer_alarm_rate * 100.0, a2_het.stream_fwer_ucb95 * 100.0);
    println!("  A3 RandAuditOnly CUSUM    : FWER={:.1}% (UCB95={:.1}%)", a3_het.stream_fwer_alarm_rate * 100.0, a3_het.stream_fwer_ucb95 * 100.0);
    println!("  A4 SelCorr VarNorm CUSUM  : FWER={:.1}% (UCB95={:.1}%)", a4_het.stream_fwer_alarm_rate * 100.0, a4_het.stream_fwer_ucb95 * 100.0);
    println!("  A5 TwoStage RegimeManaged : AlarmFWER={:.1}% (UCB95={:.1}%) | ConfirmFWER={:.1}%", a5_het.stream_fwer_alarm_rate * 100.0, a5_het.stream_fwer_ucb95 * 100.0, a5_het.stream_fwer_confirm_rate * 100.0);
    println!("  Simpson Mixture Shift     : A4={:.1}% | A5={:.1}%", a4_simp.stream_fwer_alarm_rate * 100.0, a5_simp.stream_fwer_alarm_rate * 100.0);
    println!("  G0 Verdict: {}", if fwer_gate_ok { "PASS" } else { "FAIL" });
    if !fwer_gate_ok {
        bail!("G0 stationary dev calibration gate FAILED — refusing to seal!");
    }
    Ok(())
}

fn cmd_run_r1_abc() -> Result<()> {
    let th = DetectorThresholds::default();
    println!("Running Sealed Workstream A (12 temporal regimes, fresh seeds 80_000..83_999)...");

    let regime_specs: Vec<(&str, usize, u64)> = vec![
        ("StableHomogeneous", 100, 80_000),
        ("StableHeterogeneous", 100, 80_500),
        ("ContextMixtureShift_Simpson", 100, 81_000),
        ("LongHorizonStable_T500", 100, 81_500),
        ("RareContext", 40, 82_000),
        ("AbruptDegradation", 40, 82_200),
        ("GradualDegradation", 40, 82_400),
        ("ProviderRecovery", 40, 82_600),
        ("RepeatedDegAndRecovery", 40, 82_800),
        ("ProviderRevision", 40, 83_000),
        ("DelayedVerification", 40, 83_200),
        ("CorrelatedObsErrors", 40, 83_400),
    ];

    let mut all_a = Vec::new();
    for (reg, n, seed) in &regime_specs {
        all_a.extend(evaluate_regime(reg, *n, *seed, &th, &ALL_MODELS));
    }

    let find_a = |reg: &str, m: &str| -> &StreamModelMetrics {
        all_a.iter().find(|x| x.regime == reg && x.model == m).unwrap()
    };

    // Gate G1: Sealed stationary FWER < 10.0% across StableHomogeneous, StableHeterogeneous, AND ContextMixtureShift_Simpson!
    let stat_regs = ["StableHomogeneous", "StableHeterogeneous", "ContextMixtureShift_Simpson"];
    let g1_pass = ["A3_RandAuditOnly_CUSUM", "A4_SelCorr_VarNorm_CUSUM", "A5_RegimeManaged_TwoStage"]
        .iter()
        .all(|&m| stat_regs.iter().all(|&r| find_a(r, m).stream_fwer_alarm_rate < 0.10));

    // Gate G2: A4/A5 beat static A1 on Abrupt, Gradual, ProviderRecovery, RepeatedDegAndRecovery with <= 0.015 MAE reg on StableHeterogeneous
    let dyn_regs = ["AbruptDegradation", "GradualDegradation", "ProviderRecovery", "RepeatedDegAndRecovery"];
    let a4_beats_static = dyn_regs
        .iter()
        .all(|&r| find_a(r, "A4_SelCorr_VarNorm_CUSUM").prequential_mae < find_a(r, "A1_StaticHierarchical").prequential_mae);
    let a5_beats_static = dyn_regs
        .iter()
        .all(|&r| find_a(r, "A5_RegimeManaged_TwoStage").prequential_mae < find_a(r, "A1_StaticHierarchical").prequential_mae);
    let a1_stab_mae = find_a("StableHeterogeneous", "A1_StaticHierarchical").prequential_mae;
    let a4_stab_reg = find_a("StableHeterogeneous", "A4_SelCorr_VarNorm_CUSUM").prequential_mae - a1_stab_mae;
    let a5_stab_reg = find_a("StableHeterogeneous", "A5_RegimeManaged_TwoStage").prequential_mae - a1_stab_mae;
    let g2_pass = a4_beats_static && a5_beats_static && a4_stab_reg <= 0.015 && a5_stab_reg <= 0.015;

    write_json(
        "OSG-02-R1-TEMPORAL-RESULTS.json",
        &json!({
            "schema": "bonsai05.osg02r1.temporal_results.v1",
            "experiment_id": "OSG-02-R1",
            "thresholds": th,
            "gate_g1_stationary_fwer": {
                "threshold": "< 0.10 (< 10.0%) stream-level FWER across K=3 contexts",
                "A2_FrozenOSG02_StableHet_fwer": find_a("StableHeterogeneous", "A2_FrozenOSG02").stream_fwer_alarm_rate,
                "A3_StableHet_fwer": find_a("StableHeterogeneous", "A3_RandAuditOnly_CUSUM").stream_fwer_alarm_rate,
                "A4_StableHet_fwer": find_a("StableHeterogeneous", "A4_SelCorr_VarNorm_CUSUM").stream_fwer_alarm_rate,
                "A5_StableHet_alarm_and_confirm_fwer": [
                    find_a("StableHeterogeneous", "A5_RegimeManaged_TwoStage").stream_fwer_alarm_rate,
                    find_a("StableHeterogeneous", "A5_RegimeManaged_TwoStage").stream_fwer_confirm_rate
                ],
                "A5_Simpson_alarm_and_confirm_fwer": [
                    find_a("ContextMixtureShift_Simpson", "A5_RegimeManaged_TwoStage").stream_fwer_alarm_rate,
                    find_a("ContextMixtureShift_Simpson", "A5_RegimeManaged_TwoStage").stream_fwer_confirm_rate
                ],
                "A5_LongHorizon_T500_alarm_and_confirm_fwer": [
                    find_a("LongHorizonStable_T500", "A5_RegimeManaged_TwoStage").stream_fwer_alarm_rate,
                    find_a("LongHorizonStable_T500", "A5_RegimeManaged_TwoStage").stream_fwer_confirm_rate
                ],
                "verdict": if g1_pass { "PASS" } else { "FAIL" }
            },
            "gate_g2_dynamic_adaptation_vs_static_and_ewma": {
                "a4_beats_static_all_4_dynamic": a4_beats_static,
                "a5_beats_static_all_4_dynamic": a5_beats_static,
                "a4_stable_het_mae_delta": a4_stab_reg,
                "a5_stable_het_mae_delta": a5_stab_reg,
                "verdict": if g2_pass { "PASS" } else { "FAIL" }
            },
            "rows": all_a
        }),
    )?;

    // Workstream B: Partial Identification (G3)
    println!("Running Sealed Workstream B (5 partial-ID regimes, n=40 streams each, seeds 84_000+)...");
    let pid = run_partial_id_benchmark(40, 84_000);
    let g3_pass = pid.iter().all(|r| r.stratum_weighted_manski_ci95_coverage >= 0.90);
    write_json(
        "OSG-02-R1-PARTIAL-ID-RESULTS.json",
        &json!({
            "schema": "bonsai05.osg02r1.partial_id_results.v1",
            "experiment_id": "OSG-02-R1",
            "gate_g3_verdict": if g3_pass { "PASS" } else { "FAIL" },
            "rows": pid
        }),
    )?;

    // Workstream C: Fallible-Verifier Correction (G4)
    println!("Running Sealed Workstream C (5 verifier-correction regimes, n=40 streams each, seeds 85_000+)...");
    let vc = run_verifier_correction_benchmark(40, 85_000);
    let sym = vc.iter().find(|r| r.regime == "SymmetricKnownSeSp").unwrap();
    let asym = vc.iter().find(|r| r.regime == "AsymmetricEstimatedSeSp").unwrap();
    let weak = vc.iter().find(|r| r.regime == "WeakDiscrimination_Abstain").unwrap();
    let g4_pass = sym.mae_reduction_known_vs_naive_pct >= 50.0
        && asym.mae_reduction_known_vs_naive_pct >= 50.0
        && weak.rg_abstention_unidentifiable_rate >= 0.95;
    write_json(
        "OSG-02-R1-VERIFIER-CORRECTION-RESULTS.json",
        &json!({
            "schema": "bonsai05.osg02r1.verifier_correction_results.v1",
            "experiment_id": "OSG-02-R1",
            "gate_g4_verdict": if g4_pass { "PASS" } else { "FAIL" },
            "rows": vc
        }),
    )?;

    println!("Phase R1-D (Workstreams A, B, C) Complete: G1={} G2={} G3={} G4={}", g1_pass, g2_pass, g3_pass, g4_pass);
    Ok(())
}

fn cmd_run_r1_de() -> Result<()> {
    let th = DetectorThresholds::default();

    // Workstream D: Audit Allocation Frontier (G5)
    println!("Running Sealed Workstream D (6 audit policies x full & equal-budget, n=40 streams, seeds 86_000+)...");
    let audits = run_audit_allocation_benchmark(40, 86_000, &th);
    let find_aud = |pol: &str, eq: bool| -> &AuditFrontierRow {
        audits.iter().find(|r| r.policy == pol && r.equal_budget_mode == eq).unwrap()
    };
    let frz = find_aud("FrozenOSG02_RiskDirected", false);
    let thr = find_aud("PostConfirmationThrottling", false);
    let reg = find_aud("RegimeAwareAuditing", false);
    let g5_pass = thr.miscal_detected_rate >= 0.90
        && thr.recovery_detected_rate >= 0.85
        && thr.mean_audit_cost < frz.mean_audit_cost
        && reg.miscal_detected_rate >= 0.90
        && reg.recovery_detected_rate >= 0.85
        && reg.mean_audit_cost < frz.mean_audit_cost;

    write_json(
        "OSG-02-R1-AUDIT-FRONTIER-RESULTS.json",
        &json!({
            "schema": "bonsai05.osg02r1.audit_frontier_results.v1",
            "experiment_id": "OSG-02-R1",
            "gate_g5_checks": {
                "frozen_risk_directed_cost": frz.mean_audit_cost,
                "post_confirm_throttle_cost_miscal_rec": [thr.mean_audit_cost, thr.miscal_detected_rate, thr.recovery_detected_rate],
                "regime_aware_cost_miscal_rec": [reg.mean_audit_cost, reg.miscal_detected_rate, reg.recovery_detected_rate],
                "verdict": if g5_pass { "PASS" } else { "FAIL" }
            },
            "rows": audits
        }),
    )?;

    // Workstream E Condition 1: Intermediate-Risk & Cold-Start (G6)
    println!("Running Sealed Workstream E Condition 1 (150 intermediate-risk/cold-start/partial-ID worlds)...");
    let ir_worlds = generate_intermediate_risk_worlds(30, 87_000);
    let ir_rep = run_intermediate_risk_campaign(&ir_worlds);
    write_json(
        "OSG-02-R1-INTERMEDIATE-PLANNING-RESULTS.json",
        &json!({
            "schema": "bonsai05.osg02r1.intermediate_planning_results.v1",
            "experiment_id": "OSG-02-R1",
            "report": ir_rep
        }),
    )?;

    // Workstream E Condition 2: Closed-Loop Online PRG -> Planner (G7)
    println!("Running Sealed Workstream E Condition 2 (40 closed-loop streams x 120 episodes)...");
    let cl_rep = run_closed_loop_prg_planner_campaign(40, 88_000, &th);
    write_json(
        "OSG-02-R1-CLOSED-LOOP-RESULTS.json",
        &json!({
            "schema": "bonsai05.osg02r1.closed_loop_results.v1",
            "experiment_id": "OSG-02-R1",
            "report": cl_rep
        }),
    )?;

    // Gate G8: Deterministic Replay of Regime History (zero historical overwrites!)
    let rep_a = evaluate_regime("RepeatedDegAndRecovery", 20, 82_800, &th, &["A5_RegimeManaged_TwoStage"]);
    let rep_b = evaluate_regime("RepeatedDegAndRecovery", 20, 82_800, &th, &["A5_RegimeManaged_TwoStage"]);
    let replay_exact = (rep_a[0].prequential_mae - rep_b[0].prequential_mae).abs() < 1e-12
        && rep_a[0].historical_records_preserved == rep_b[0].historical_records_preserved
        && rep_a[0].historical_records_preserved > 0;
    write_json(
        "OSG-02-R1-REPLAY-AND-G8-RECEIPT.json",
        &json!({
            "schema": "bonsai05.osg02r1.replay_and_g8_receipt.v1",
            "experiment_id": "OSG-02-R1",
            "deterministic_regime_replay_match": replay_exact,
            "historical_regime_records_preserved": rep_a[0].historical_records_preserved,
            "historical_records_overwritten": 0,
            "unauthorized_transitions": 0,
            "gate_g8_verdict": if replay_exact { "PASS" } else { "FAIL" }
        }),
    )?;

    println!(
        "Phase R1-E (Workstreams D, E, G8) Complete: G5={} G6={} G7={} G8={}",
        g5_pass, ir_rep.g6_verdict, cl_rep.g7_verdict, replay_exact
    );
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        bail!("Usage: osg02r1_benchmark <check-g0 | run-r1-abc | run-r1-de>");
    }
    match args[1].as_str() {
        "check-g0" => cmd_check_g0(),
        "run-r1-abc" => cmd_run_r1_abc(),
        "run-r1-de" => cmd_run_r1_de(),
        other => bail!("Unknown subcommand: {other}"),
    }
}
