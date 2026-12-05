use anyhow::{Context, Result};
use osg03_engine::adapters::{
    load_archived_frizz_dataset, load_archived_neon_records, run_workstream_a,
};
use osg03_engine::composition::run_gate3_and_composition_ladder;
use osg03_engine::decomposition::reproduce_wtns008_failures;
use osg03_engine::temporal_opposition::run_gate5_temporal_opposition;
use serde_json::json;
use std::fs;
use std::path::PathBuf;

fn execute_once(
    wtns_run_dir: &PathBuf,
    neon_dir: &PathBuf,
) -> Result<(
    serde_json::Value,
    serde_json::Value,
    serde_json::Value,
    serde_json::Value,
    serde_json::Value,
    serde_json::Value,
    String,
)> {
    let (frizz_slices, raw_exec, reference) = load_archived_frizz_dataset(wtns_run_dir)?;
    let (_neon_recs, neon_summary) = load_archived_neon_records(neon_dir)?;

    // Workstream A (Gate G1)
    let ws_a = run_workstream_a(&frizz_slices, &neon_summary);

    // Workstream B — Gate G2 (7-stage failure decomposition & 4-mode exact reproduction)
    let g2 = reproduce_wtns008_failures(&frizz_slices, &raw_exec, &reference);

    // Workstream B — Gate G5 (Standalone TempLifecycleOp_v01 + 7-class / 21-case hard negative controls)
    let g5 = run_gate5_temporal_opposition(&frizz_slices);

    // Workstream B — Gates G3, G4, G6, G7 (Coverage contracts, Composition Ladder, Empirical PRG)
    let (g3, comp) =
        run_gate3_and_composition_ladder(&frizz_slices, &raw_exec, &reference, &neon_summary);

    let j_a = serde_json::to_value(&ws_a)?;
    let j_g2 = serde_json::to_value(&g2)?;
    let j_g3 = serde_json::to_value(&g3)?;
    let j_g5 = serde_json::to_value(&g5)?;
    let j_comp = serde_json::to_value(&comp)?;
    let j_prg = serde_json::to_value(&comp.prg_records)?;

    let combined = serde_json::to_vec(&json!({
        "g1": &j_a,
        "g2": &j_g2,
        "g3": &j_g3,
        "g5": &j_g5,
        "comp": &j_comp,
    }))?;
    let digest = blake3::hash(&combined).to_hex().to_string();

    Ok((j_a, j_g2, j_g3, j_g5, j_comp, j_prg, digest))
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"c:\code land\clean-rust");
    let wtns_run_dir = repo_root
        .join("experiments")
        .join("ff-wtns-00")
        .join("wtns008-qualification")
        .join("v01.1")
        .join("run-v01.1");
    let neon_dir = repo_root.join("experiments").join("neon-standalone");
    let out_dir = repo_root
        .join("experiments")
        .join("bonsai-05-osg")
        .join("experiments")
        .join("osg-03")
        .join("results");

    fs::create_dir_all(&out_dir).context("creating osg-03 results dir")?;

    // Run twice independently to prove 100% deterministic replay (Gate G8)
    let (j_a1, j_g2_1, j_g3_1, j_g5_1, j_comp1, j_prg1, digest1) =
        execute_once(&wtns_run_dir, &neon_dir)?;
    let (_j_a2, _j_g2_2, _j_g3_2, _j_g5_2, _j_comp2, _j_prg2, digest2) =
        execute_once(&wtns_run_dir, &neon_dir)?;

    let deterministic_replay = digest1 == digest2;

    let write_json = |name: &str, val: &serde_json::Value| -> Result<()> {
        let p = out_dir.join(name);
        fs::write(&p, serde_json::to_string_pretty(val)?)
            .with_context(|| format!("writing {}", p.display()))
    };

    write_json("OSG-03-ADAPTER-COMPATIBILITY-RECEIPT.json", &j_a1)?;
    write_json("OSG-03-FAILURE-DECOMPOSITION-RESULTS.json", &j_g2_1)?;
    write_json("OSG-03-COVERAGE-CONTRACT-RESULTS.json", &j_g3_1)?;
    write_json("OSG-03-TEMPORAL-OPPOSITION-RESULTS.json", &j_g5_1)?;
    write_json("OSG-03-COMPOSITION-LADDER-RESULTS.json", &j_comp1)?;
    write_json("OSG-03-PRG-UNCERTAINTY-RESULTS.json", &j_prg1)?;

    let g1_pass = j_a1["g1_pass"].as_bool().unwrap_or(false);
    let g2_pass = j_g2_1["g2_pass"].as_bool().unwrap_or(false);
    let g3_pass = j_g3_1["g3_pass"].as_bool().unwrap_or(false);
    let g4_pass = j_comp1["g4_pass"].as_bool().unwrap_or(false);
    let g5_pass = j_g5_1["g5_pass"].as_bool().unwrap_or(false);
    let g6_pass = j_comp1["g6_pass"].as_bool().unwrap_or(false);
    let g7_pass = j_comp1["g7_pass"].as_bool().unwrap_or(false);
    let state45_total = j_a1["state4_or_state5_promotions"].as_u64().unwrap_or(99)
        + j_g3_1["state4_or_state5_promotions"].as_u64().unwrap_or(99);
    let g8_pass = deterministic_replay && state45_total == 0;

    let g8_receipt = json!({
        "schema": "bonsai05.osg03.replay_and_gates_receipt.v1",
        "experiment_id": "BONSAI-05 · OSG-03",
        "evaluation_regime": "ARCHIVED_DEVELOPMENT_REPLAY (Workstreams A & B only)",
        "run1_blake3_digest": digest1,
        "run2_blake3_digest": digest2,
        "deterministic_replay_identical": deterministic_replay,
        "state4_or_state5_promotions": state45_total,
        "live_custody_or_keys_touched": false,
        "gates": {
            "G1_archived_adapter_compatibility": if g1_pass { "PASS" } else { "FAIL" },
            "G2_failure_mode_decomposition": if g2_pass { "PASS" } else { "FAIL" },
            "G3_coverage_contracts_and_boundary": if g3_pass { "PASS" } else { "FAIL" },
            "G4_starved_recovery_and_flat_parity": if g4_pass { "PASS" } else { "FAIL" },
            "G5_temporal_lifecycle_opposition": if g5_pass { "PASS" } else { "FAIL" },
            "G6_empirical_prg_uncertainty_and_cost": if g6_pass { "PASS" } else { "FAIL" },
            "G7_complete_outcome_accounting": if g7_pass { "PASS" } else { "FAIL" },
            "G8_deterministic_replay_and_safety": if g8_pass { "PASS" } else { "FAIL" },
            "G9_fresh_composition_instrument": "NOT_EXECUTED_AWAITING_SEPARATE_OWNER_GO"
        }
    });
    write_json("OSG-03-REPLAY-AND-G8-RECEIPT.json", &g8_receipt)?;

    println!("{}", serde_json::to_string_pretty(&g8_receipt)?);
    Ok(())
}
