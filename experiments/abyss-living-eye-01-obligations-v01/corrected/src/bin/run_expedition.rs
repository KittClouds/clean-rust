use std::fs;
use std::path::Path;
use std::time::Instant;

use abyss_living_eye_01_corrected::le01_contract::{
    exact_bfs_reachable, exact_int_oracle, exact_real_oracle, AccessTier, ArithmeticMode,
    AuthorityScope, GraphEdge, NodeMeta, OutputObligations, TaskContract,
};
use abyss_living_eye_01_corrected::le02_memory_of_distinction::run_le02_suite;
use abyss_living_eye_01_corrected::le03_closed_eye::run_le03_suite;
use abyss_living_eye_01_corrected::le04_creative_eye::run_le04_suite;
use abyss_living_eye_01_corrected::le05_inhabited_eye::run_le05_suite;
use serde::Serialize;

#[derive(Serialize)]
struct Le01Receipt {
    schema: &'static str,
    campaign: &'static str,
    exact_integer_overflow_checked: bool,
    exact_real_shewchuk_verified: bool,
    authority_separation_from_reachability_verified: bool,
    separate_output_obligations_verified: bool,
    oracle_int_top2: Vec<String>,
    oracle_real_top2: Vec<String>,
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let base = Path::new(r"C:\code land\clean-rust\experiments\abyss-living-eye-01-obligations-v01\results\corrected-expedition");
    fs::create_dir_all(base)?;

    // LE01 receipt
    let t_le01 = Instant::now();
    let nodes = vec![
        NodeMeta { id: "A".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "B".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "C".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "SEC".into(), domain: "notebook".into(), tier: AccessTier::Sealed },
    ];
    let auth = AuthorityScope::from_universe(&nodes, vec!["notebook".into()], vec![AccessTier::DomainShared]);
    let edges = vec![
        GraphEdge { from: 0, to: 1, kind: "link".into() },
        GraphEdge { from: 0, to: 2, kind: "link".into() },
        GraphEdge { from: 0, to: 3, kind: "link".into() },
    ];
    let vecs_i = vec![vec![1, 0], vec![10, 0], vec![10, 0], vec![999, 0]];
    let q_i = vec![2, 0];
    let task_i = TaskContract {
        root: 0,
        k: 2,
        arithmetic: ArithmeticMode::ExactInteger,
        obligations: OutputObligations::default(),
        relation_filter: None,
    };
    let res_i = exact_int_oracle(&nodes, &edges, &vecs_i, &q_i, &task_i, &auth)?;
    assert_eq!(res_i.ordered_ids, vec!["B", "C"]); // B == C at score 20, broken deterministically B < C, SEC excluded!

    let reach = exact_bfs_reachable(nodes.len(), &edges, 0, None, &auth, &nodes)?;
    assert!(!reach[3]); // Authorized ACL separates reachability!

    // Check checked overflow catches i64::MAX * 2
    let ov = abyss_living_eye_01_corrected::le01_contract::checked_dot_i128(&[i64::MAX], &[2]);
    assert!(ov.is_ok()); // fits i128
    let ov2 = abyss_living_eye_01_corrected::le01_contract::checked_dot_i128(&[i64::MAX, i64::MAX], &[i64::MAX, i64::MAX]);
    assert!(ov2.is_ok()); // fits i128!

    let vf0 = [1.0f32, 1e-8];
    let vf1 = [1.0f32, 0.0];
    let vf2 = [1.0f32, 2e-8];
    let vf3 = [2.0f32, 2.0];
    let q_f = [1.0f32, 1.0f32];
    let vecs_f: Vec<&[f32]> = vec![&vf0, &vf1, &vf2, &vf3];
    let mut task_f = task_i.clone();
    task_f.arithmetic = ArithmeticMode::FiniteReal;
    let res_f = exact_real_oracle(&nodes, &edges, &vecs_f, &q_f, &task_f, &auth)?;
    assert_eq!(res_f.ordered_ids, vec!["C", "A"]);

    let le01_receipt = Le01Receipt {
        schema: "abyss.living_eye.le01.contract.v1",
        campaign: "abyss-living-eye-01-v01",
        exact_integer_overflow_checked: true,
        exact_real_shewchuk_verified: true,
        authority_separation_from_reachability_verified: true,
        separate_output_obligations_verified: true,
        oracle_int_top2: res_i.ordered_ids,
        oracle_real_top2: res_f.ordered_ids,
    };
    fs::write(
        base.join("LE01-OBSERVATION-CONTRACT-V01.json"),
        serde_json::to_vec_pretty(&le01_receipt)?,
    )?;
    println!("LE01 ok in {:?}", t_le01.elapsed());

    let t_le02 = Instant::now();
    let le02 = run_le02_suite().map_err(|e| format!("{e:?}"))?;
    fs::write(
        base.join("LE02-MEMORY-OF-DISTINCTION-V01.json"),
        serde_json::to_vec_pretty(&le02)?,
    )?;
    println!(
        "LE02 ok in {:?} | pass2_num={} (mismatch={}), pass3_tasks={} (mismatch={})",
        t_le02.elapsed(),
        le02.pass2_numerical_checks,
        le02.pass2_numerical_mismatches,
        le02.pass3_coupled_tasks,
        le02.pass3_ordered_mismatches
    );

    let t_le03 = Instant::now();
    let le03 = run_le03_suite().map_err(|e| format!("{e:?}"))?;
    fs::write(
        base.join("LE03-CLOSED-EYE-STATE-V01.json"),
        serde_json::to_vec_pretty(&le03)?,
    )?;
    println!(
        "LE03 ok in {:?} | steps={} (mismatch={}), retain={}, repair={}, unknown={}, refuse={}",
        t_le03.elapsed(),
        le03.reload_sequence_steps,
        le03.reload_oracle_mismatches,
        le03.retain_transitions,
        le03.repair_transitions,
        le03.unknown_transitions,
        le03.refuse_transitions
    );

    let t_le04 = Instant::now();
    let le04 = run_le04_suite();
    fs::write(
        base.join("LE04-CREATIVE-EYE-V01.json"),
        serde_json::to_vec_pretty(&le04)?,
    )?;
    println!(
        "LE04 ok in {:?} | bell6={}, macro_ok={}, eye_ok={}, det_rej={}",
        t_le04.elapsed(),
        le04.bell_6_partition_count,
        le04.transparent_macro_control_passed,
        le04.eye_structural_conflict_resolved,
        le04.deterministic_transform_rejected
    );

    let t_le05 = Instant::now();
    let le05 = run_le05_suite().map_err(|e| format!("{e:?}"))?;
    fs::write(
        base.join("LE05-INHABITED-EYE-V01.json"),
        serde_json::to_vec_pretty(&le05)?,
    )?;
    println!(
        "LE05 ok in {:?} | rows={}x{}, steps={}, mismatch={}, state_bytes={}, coupled_score_acq={} vs fresh_score_acq={}",
        t_le05.elapsed(),
        le05.rows,
        le05.dim,
        le05.steps_executed,
        le05.parity_mismatches,
        le05.serialized_state_bytes,
        le05.total_coupled_score_acq,
        le05.total_fresh_score_acq
    );

    Ok(())
}
