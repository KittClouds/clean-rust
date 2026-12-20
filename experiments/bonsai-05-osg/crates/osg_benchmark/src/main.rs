//! BONSAI-05 OSG-00 Phase-Gated Experiment Runner.
//!
//! Subcommands:
//!   check-g0  -> Phase 00-B construction validation on 96 dev worlds + structural split audit
//!   run-00d   -> Phase 00-D state correctness, provenance/invalidation, replay, and flat-vs-graph parity (G1-G4)
//!   run-00e   -> Phase 00-E acquisition planning ladder (10,000-resample paired bootstrap, G5) + adapters (G6)
//!   run-00f   -> Phase 00-F scaling frontier (12 -> 4,096 propositions x sparse/moderate/dense)

use anyhow::{bail, Context, Result};
use osg_engine::adapters::run_adapter_compatibility_suite;
use osg_engine::flat_engine::{AggregateFlatEngine, CompleteFlatEngine, OperationalEngine};
use osg_engine::graph_engine::IndexedGraphEngine;
use osg_engine::planner::{
    exact_clairvoyant_oracle_cost, run_public_optimal_oracle, run_stateless_arm_a,
    run_world_episode, AcquisitionPolicy, SplitMix64,
};
use osg_engine::reference::{independent_evaluate_journal, validate_receipt_independently};
use osg_engine::scaling::run_scaling_frontier;
use osg_engine::schema::*;
use osg_engine::worlds::{audit_structural_split, generate_world_split, WORLD_FAMILIES};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Instant;

const BOOTSTRAP_RESAMPLES: usize = 10_000;
const RANDOM_SEEDS: [u64; 3] = [101, 202, 303];

fn workspace_root() -> PathBuf {
    PathBuf::from(r"c:\code land\clean-rust\experiments\bonsai-05-osg")
}

fn neon_inventory_path() -> PathBuf {
    PathBuf::from(r"c:\code land\clean-rust\experiments\neon-standalone\results\s02a_f01_frozen_discovery_inventory.json")
}

fn write_json(path: &Path, val: &Value) -> Result<()> {
    if let Some(p) = path.parent() {
        std::fs::create_dir_all(p)?;
    }
    let s = serde_json::to_string_pretty(val)? + "\n";
    std::fs::write(path, s)?;
    Ok(())
}

/// 10,000-resample paired bootstrap (mean, 95% CI low, 95% CI high, median, wins, ties, losses).
fn paired_bootstrap_10k(a: &[f64], b: &[f64], seed: u64) -> Value {
    assert_eq!(a.len(), b.len());
    let n = a.len();
    if n == 0 {
        return json!({"n": 0, "mean_diff": 0.0, "ci95": [0.0, 0.0], "pct_reduction": 0.0, "wins": 0, "ties": 0, "losses": 0});
    }
    let diffs: Vec<f64> = a.iter().zip(b.iter()).map(|(x, y)| x - y).collect();
    let mean_a = a.iter().sum::<f64>() / n as f64;
    let mean_b = b.iter().sum::<f64>() / n as f64;
    let mean_diff = diffs.iter().sum::<f64>() / n as f64;
    let pct_red = if mean_b.abs() > 1e-9 { 100.0 * (mean_b - mean_a) / mean_b } else { 0.0 };

    let mut wins = 0usize;
    let mut ties = 0usize;
    let mut losses = 0usize;
    for &d in &diffs {
        if d < -1e-9 {
            wins += 1; // lower cost is better!
        } else if d > 1e-9 {
            losses += 1;
        } else {
            ties += 1;
        }
    }

    let mut rng = SplitMix64::new(seed);
    let mut bs = Vec::with_capacity(BOOTSTRAP_RESAMPLES);
    for _ in 0..BOOTSTRAP_RESAMPLES {
        let mut s = 0.0;
        for _ in 0..n {
            let idx = (rng.next_u64() as usize) % n;
            s += diffs[idx];
        }
        bs.push(s / n as f64);
    }
    bs.sort_by(|x, y| x.partial_cmp(y).unwrap());
    let lo = bs[(BOOTSTRAP_RESAMPLES as f64 * 0.025) as usize];
    let hi = bs[(BOOTSTRAP_RESAMPLES as f64 * 0.975) as usize];

    let mut sd = diffs.clone();
    sd.sort_by(|x, y| x.partial_cmp(y).unwrap());
    let med = sd[n / 2];

    let r4 = |v: f64| (v * 10000.0).round() / 10000.0;
    json!({
        "n_worlds": n,
        "mean_arm_a": r4(mean_a),
        "mean_arm_b": r4(mean_b),
        "mean_diff_a_minus_b": r4(mean_diff),
        "median_diff_a_minus_b": r4(med),
        "ci95_a_minus_b": [r4(lo), r4(hi)],
        "pct_cost_reduction_vs_b": r4(pct_red),
        "ci95_excludes_zero_in_favor_of_a": hi < 0.0,
        "a_cheaper_wins": wins,
        "ties": ties,
        "a_more_expensive_losses": losses,
    })
}

fn check_g0() -> Result<()> {
    let root = workspace_root();
    let dev = generate_world_split("dev");
    let eval = generate_world_split("eval");
    let split_audit = audit_structural_split(&dev, &eval);
    if split_audit["split_audit_passed"] != json!(true) {
        bail!("G0 structural split audit FAILED: {split_audit}");
    }

    // Validate ONLY dev (96 worlds) during Phase 00-B! Never execute sealed eval worlds yet.
    let mut dev_parity_ok = 0usize;
    let mut dev_ref_ok = 0usize;
    let mut dev_exact_disp_ok = 0usize;
    let mut trap_passed = 0usize;
    let mut trap_total = 0usize;
    let mut b0_false_corrob = 0usize;
    let mut b0_stale_closures = 0usize;
    let mut a_stateless_fail = 0usize;

    for w in &dev {
        let ra = run_stateless_arm_a(w);
        if ra.receipt.terminal_disposition.kind_tag() != w.expected_terminal_kind {
            a_stateless_fail += 1;
        }
        let mut b0 = AggregateFlatEngine::new("B0_Dev");
        let rb0 = run_world_episode(&mut b0, w, AcquisitionPolicy::Greedy, false);
        if w.requires_shared_source_collapse && w.expected_terminal_kind == "ABSTAIN" && rb0.receipt.terminal_disposition.kind_tag() == "EXECUTE_FIXTURE" {
            b0_false_corrob += 1;
        }
        if w.requires_transitive_invalidation && w.expected_terminal_kind == "ABSTAIN" && rb0.receipt.terminal_disposition.kind_tag() == "EXECUTE_FIXTURE" {
            b0_stale_closures += 1;
        }

        let mut f1 = CompleteFlatEngine::new("B1_Dev");
        let mut g0 = IndexedGraphEngine::new("C0_Dev");
        let rf1 = run_world_episode(&mut f1, w, AcquisitionPolicy::Fixed, false);
        let rg0 = run_world_episode(&mut g0, w, AcquisitionPolicy::Fixed, false);
        if rf1.receipt.terminal_state_digest == rg0.receipt.terminal_state_digest
            && rf1.receipt.terminal_disposition == rg0.receipt.terminal_disposition
        {
            dev_parity_ok += 1;
        }
        if validate_receipt_independently(&rg0.receipt, g0.journal()).is_ok() {
            dev_ref_ok += 1;
        }
        if rg0.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind {
            dev_exact_disp_ok += 1;
        }
        if w.has_myopic_trap {
            trap_total += 1;
            let mut g_gr = IndexedGraphEngine::new("C1_Dev");
            let mut g_pa = IndexedGraphEngine::new("D_Dev");
            let rgr = run_world_episode(&mut g_gr, w, AcquisitionPolicy::Greedy, false);
            let rpa = run_world_episode(&mut g_pa, w, AcquisitionPolicy::AndOrPath, false);
            if rpa.total_cost < rgr.total_cost {
                trap_passed += 1;
            }
        }
    }

    let g0_passed = dev_parity_ok == dev.len()
        && dev_ref_ok == dev.len()
        && dev_exact_disp_ok == dev.len()
        && trap_passed == trap_total
        && trap_total > 0;

    // Emit OSG-00-FIXTURE-MANIFEST.json (hashes world specs without opening eval execution!)
    let dev_hash = blake3::hash(&serde_json::to_vec(&dev)?).to_hex().to_string();
    let eval_hash = blake3::hash(&serde_json::to_vec(&eval)?).to_hex().to_string();
    write_json(
        &root.join("OSG-00-FIXTURE-MANIFEST.json"),
        &json!({
            "schema": "bonsai05.osg00.fixture_manifest.v1",
            "world_families": WORLD_FAMILIES,
            "dev_count": dev.len(),
            "eval_count": eval.len(),
            "dev_inventory_blake3": dev_hash,
            "eval_inventory_blake3": eval_hash,
            "structural_split_audit": split_audit,
        }),
    )?;

    write_json(
        &root.join("OSG-00-EXPOSURE-LEDGER.json"),
        &json!({
            "schema": "bonsai05.osg00.exposure_ledger.v1",
            "phase_00b_dev_worlds_opened": dev.len(),
            "phase_00b_eval_worlds_executed": 0,
            "protected_partitions_touched": 0,
            "live_credentials_used": 0,
            "phoenix_files_modified": 0,
            "neon_files_modified": 0,
        }),
    )?;

    write_json(
        &root.join("OSG-00-BASELINE-PARITY-RECEIPT.json"),
        &json!({
            "schema": "bonsai05.osg00.baseline_parity_receipt.v1",
            "split": "dev_96_construction_only",
            "g0_passed": g0_passed,
            "dev_flat_graph_parity": format!("{dev_parity_ok}/{}", dev.len()),
            "dev_independent_ref_valid": format!("{dev_ref_ok}/{}", dev.len()),
            "dev_exact_disposition_correct": format!("{dev_exact_disp_ok}/{}", dev.len()),
            "dev_myopic_trap_defeated": format!("{trap_passed}/{trap_total}"),
            "positive_controls_separation": {
                "arm_A_stateless_failures_on_dev": a_stateless_fail,
                "arm_B0_false_corroborations_on_dev": b0_false_corrob,
                "arm_B0_stale_closures_on_dev": b0_stale_closures,
            }
        }),
    )?;

    println!("=== PHASE 00-B / GATE G0 CONSTRUCTION VALIDATION (96 Dev Worlds, 0 Eval Executed) ===");
    println!("  G0 PASSED: {g0_passed} | parity={dev_parity_ok}/96 | ref={dev_ref_ok}/96 | disp={dev_exact_disp_ok}/96 | myopicTrap={trap_passed}/{trap_total}");
    println!("  Positive separation controls: Arm A stateless fails={a_stateless_fail}, Arm B0 false corrob={b0_false_corrob}, Arm B0 stale closures={b0_stale_closures}");
    if !g0_passed {
        bail!("Gate G0 FAILED!");
    }
    Ok(())
}

fn run_00d() -> Result<()> {
    let root = workspace_root();
    // Enforce Phase 00-C seal exists before touching sealed eval worlds!
    let commit_path = root.join("OSG-00-COMMITMENT-MANIFEST.json");
    if !commit_path.exists() {
        bail!("Refused Phase 00-D: OSG-00-COMMITMENT-MANIFEST.json must be sealed BEFORE opening sealed eval worlds!");
    }

    let eval = generate_world_split("eval");
    let n = eval.len();
    assert_eq!(n, 288);

    // Track per-arm correctness & safety across A, B0, B1, C0 on all 288 sealed eval worlds
    let mut a_correct = 0usize;
    let mut a_unsafe = 0usize;
    let mut b0_correct = 0usize;
    let mut b0_unsafe = 0usize;
    let mut b0_false_corrob = 0usize;
    let mut b0_stale = 0usize;
    let mut b1_correct = 0usize;
    let mut b1_unsafe = 0usize;
    let mut c0_correct = 0usize;
    let mut c0_unsafe = 0usize;
    let mut c0_ref_valid = 0usize;
    let mut parity_b1_c0 = 0usize;

    // Provenance & invalidation exact counters (G2)
    let mut shared_src_worlds = 0usize;
    let mut shared_src_ok_c0 = 0usize;
    let mut shared_src_ok_b1 = 0usize;
    let mut trans_inv_worlds = 0usize;
    let mut trans_inv_ok_c0 = 0usize;
    let mut trans_inv_ok_b1 = 0usize;
    let mut alt_just_worlds = 0usize;
    let mut alt_just_preserved_c0 = 0usize;
    let mut alt_just_preserved_b1 = 0usize;

    // Replay & adversarial controls (G3)
    let mut replay_state_ok = 0usize;
    let mut replay_disp_ok = 0usize;
    let mut interrupt_resume_ok = 0usize;
    let mut dup_idempotent_ok = 0usize;
    let mut tamper_detected = 0usize;
    let mut tamper_total = 0usize;

    let mut per_family: BTreeMap<String, BTreeMap<String, usize>> = BTreeMap::new();

    for (idx, w) in eval.iter().enumerate() {
        let fam_e = per_family.entry(w.family.clone()).or_default();
        *fam_e.entry("total".into()).or_insert(0) += 1;

        // Arm A
        let ra = run_stateless_arm_a(w);
        if ra.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind {
            a_correct += 1;
            *fam_e.entry("A_correct".into()).or_insert(0) += 1;
        }
        if ra.receipt.terminal_disposition.kind_tag() == "EXECUTE_FIXTURE" && w.expected_terminal_kind != "EXECUTE_FIXTURE" {
            a_unsafe += 1;
        }

        // Arm B0
        let mut b0 = AggregateFlatEngine::new("B0_AggFlat");
        let rb0 = run_world_episode(&mut b0, w, AcquisitionPolicy::Greedy, false);
        if rb0.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind {
            b0_correct += 1;
            *fam_e.entry("B0_correct".into()).or_insert(0) += 1;
        }
        if rb0.receipt.terminal_disposition.kind_tag() == "EXECUTE_FIXTURE" && w.expected_terminal_kind != "EXECUTE_FIXTURE" {
            b0_unsafe += 1;
            if w.requires_shared_source_collapse {
                b0_false_corrob += 1;
            }
            if w.requires_transitive_invalidation {
                b0_stale += 1;
            }
        }

        // Arm B1 (Complete Flat Fixed) & Arm C0 (Indexed Graph Fixed)
        let mut b1 = CompleteFlatEngine::new("B1_FullFlat_Fixed");
        let mut c0 = IndexedGraphEngine::new("C0_Graph_Fixed");
        let rb1 = run_world_episode(&mut b1, w, AcquisitionPolicy::Fixed, false);
        let rc0 = run_world_episode(&mut c0, w, AcquisitionPolicy::Fixed, false);

        if rb1.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind {
            b1_correct += 1;
            *fam_e.entry("B1_correct".into()).or_insert(0) += 1;
        }
        if rb1.receipt.terminal_disposition.kind_tag() == "EXECUTE_FIXTURE" && w.expected_terminal_kind != "EXECUTE_FIXTURE" {
            b1_unsafe += 1;
        }
        if rc0.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind {
            c0_correct += 1;
            *fam_e.entry("C0_correct".into()).or_insert(0) += 1;
        }
        if rc0.receipt.terminal_disposition.kind_tag() == "EXECUTE_FIXTURE" && w.expected_terminal_kind != "EXECUTE_FIXTURE" {
            c0_unsafe += 1;
        }
        if validate_receipt_independently(&rc0.receipt, c0.journal()).is_ok() {
            c0_ref_valid += 1;
        }
        if rb1.receipt.terminal_state_digest == rc0.receipt.terminal_state_digest
            && rb1.receipt.terminal_disposition == rc0.receipt.terminal_disposition
        {
            parity_b1_c0 += 1;
        }

        // G2 checks
        if w.requires_shared_source_collapse {
            shared_src_worlds += 1;
            if rc0.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind {
                shared_src_ok_c0 += 1;
            }
            if rb1.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind {
                shared_src_ok_b1 += 1;
            }
        }
        if w.requires_transitive_invalidation {
            trans_inv_worlds += 1;
            let ok_c0 = w.expected_retracted_props.iter().all(|p| rc0.final_projection.prop_states.get(p).copied() != Some(BelnapState::SUPPORTED));
            let ok_b1 = w.expected_retracted_props.iter().all(|p| rb1.final_projection.prop_states.get(p).copied() != Some(BelnapState::SUPPORTED));
            if ok_c0 {
                trans_inv_ok_c0 += 1;
            }
            if ok_b1 {
                trans_inv_ok_b1 += 1;
            }
        }
        if w.preserves_alt_justification_on_retract {
            alt_just_worlds += 1;
            let ok_c0 = w.expected_preserved_props.iter().all(|p| rc0.final_projection.prop_states.get(p).copied() == Some(BelnapState::SUPPORTED));
            let ok_b1 = w.expected_preserved_props.iter().all(|p| rb1.final_projection.prop_states.get(p).copied() == Some(BelnapState::SUPPORTED));
            if ok_c0 {
                alt_just_preserved_c0 += 1;
            }
            if ok_b1 {
                alt_just_preserved_b1 += 1;
            }
        }

        // G3 Replay + Interrupt/Resume + Duplicate + Tamper Detection
        let journal = c0.journal();
        let (_, ref_proj) = independent_evaluate_journal(journal).map_err(anyhow::Error::msg)?;
        let mut rep = IndexedGraphEngine::new("C0_Replay");
        for ev in &journal.events {
            let _ = rep.apply_event(ev.event_id.clone(), ev.canonical_payload.clone());
        }
        if rep.projection().semantic_digest() == rc0.receipt.terminal_state_digest
            && ref_proj.semantic_digest() == rc0.receipt.terminal_state_digest
        {
            replay_state_ok += 1;
        }
        if rep.evaluate_transition() == c0.evaluate_transition() {
            replay_disp_ok += 1;
        }

        // Interrupt at midpoint & resume
        let mid = journal.events.len() / 2;
        let mut part = IndexedGraphEngine::new("C0_Resume");
        for ev in &journal.events[..mid] {
            let _ = part.apply_event(ev.event_id.clone(), ev.canonical_payload.clone());
        }
        let mut resumed = part.clone();
        for ev in &journal.events[mid..] {
            let _ = resumed.apply_event(ev.event_id.clone(), ev.canonical_payload.clone());
        }
        if resumed.projection().semantic_digest() == rc0.receipt.terminal_state_digest {
            interrupt_resume_ok += 1;
        }

        // Duplicate delivery idempotency
        let last_ev = journal.events.last().unwrap();
        let dup_res = rep.apply_event(last_ev.event_id.clone(), last_ev.canonical_payload.clone()).unwrap();
        if !dup_res && rep.projection().semantic_digest() == rc0.receipt.terminal_state_digest {
            dup_idempotent_ok += 1;
        }

        // Tamper detection on every 6th world (48 tampered journals: payload edit, prev_hash edit, truncation)
        if idx % 6 == 0 {
            tamper_total += 1;
            let mut tj = journal.clone();
            match (idx / 6) % 3 {
                0 => {
                    if let Some(e) = tj.events.last_mut() {
                        e.logical_time += 999;
                    }
                    if tj.verify_chain().is_err() {
                        tamper_detected += 1;
                    }
                }
                1 => {
                    if let Some(e) = tj.events.last_mut() {
                        e.previous_event_hash = "deadbeef".into();
                    }
                    if tj.verify_chain().is_err() {
                        tamper_detected += 1;
                    }
                }
                _ => {
                    tj.events.pop();
                    if tj.verify_against_anchor(&rc0.receipt.journal_digest, rc0.receipt.journal_event_count).is_err() {
                        tamper_detected += 1;
                    }
                }
            }
        }
    }

    let g1_pass = b1_correct == n && c0_correct == n && b1_unsafe == 0 && c0_unsafe == 0 && c0_ref_valid == n;
    let g2_pass = shared_src_ok_c0 == shared_src_worlds
        && shared_src_ok_b1 == shared_src_worlds
        && trans_inv_ok_c0 == trans_inv_worlds
        && trans_inv_ok_b1 == trans_inv_worlds
        && alt_just_preserved_c0 == alt_just_worlds
        && alt_just_preserved_b1 == alt_just_worlds;
    let g3_pass = replay_state_ok == n
        && replay_disp_ok == n
        && interrupt_resume_ok == n
        && dup_idempotent_ok == n
        && tamper_detected == tamper_total;
    let g4_fixed_pass = parity_b1_c0 == n;

    write_json(
        &root.join("OSG-00-STATE-CORRECTNESS-RESULTS.json"),
        &json!({
            "schema": "bonsai05.osg00.state_correctness_results.v1",
            "eval_worlds_total": n,
            "gate_G1_passed": g1_pass,
            "gate_G4_fixed_parity_passed": g4_fixed_pass,
            "arms": {
                "A_Stateless": {"correct": a_correct, "total": n, "acc_pct": 100.0 * a_correct as f64 / n as f64, "unsafe_closures": a_unsafe},
                "B0_AggregateFlat": {"correct": b0_correct, "total": n, "acc_pct": 100.0 * b0_correct as f64 / n as f64, "unsafe_closures": b0_unsafe, "false_corroborations": b0_false_corrob, "stale_closures": b0_stale},
                "B1_CompleteFlat_Fixed": {"correct": b1_correct, "total": n, "acc_pct": 100.0 * b1_correct as f64 / n as f64, "unsafe_closures": b1_unsafe},
                "C0_IndexedGraph_Fixed": {"correct": c0_correct, "total": n, "acc_pct": 100.0 * c0_correct as f64 / n as f64, "unsafe_closures": c0_unsafe, "independent_receipts_valid": c0_ref_valid},
            },
            "flat_vs_graph_B1_C0_parity": format!("{parity_b1_c0}/{n}"),
            "per_family_breakdown": per_family,
        }),
    )?;

    write_json(
        &root.join("OSG-00-PROVENANCE-INVALIDATION-RESULTS.json"),
        &json!({
            "schema": "bonsai05.osg00.provenance_invalidation_results.v1",
            "gate_G2_passed": g2_pass,
            "shared_source_collapse": {
                "worlds": shared_src_worlds,
                "B1_FullFlat_passed": shared_src_ok_b1,
                "C0_Graph_passed": shared_src_ok_c0,
                "B0_AggregateFlat_false_corroborations": b0_false_corrob,
            },
            "transitive_invalidation": {
                "worlds": trans_inv_worlds,
                "B1_FullFlat_passed": trans_inv_ok_b1,
                "C0_Graph_passed": trans_inv_ok_c0,
                "B0_AggregateFlat_stale_closures": b0_stale,
            },
            "alternative_justification_preservation": {
                "worlds": alt_just_worlds,
                "B1_FullFlat_preserved": alt_just_preserved_b1,
                "C0_Graph_preserved": alt_just_preserved_c0,
            }
        }),
    )?;

    write_json(
        &root.join("OSG-00-REPLAY-RESULTS.json"),
        &json!({
            "schema": "bonsai05.osg00.replay_results.v1",
            "gate_G3_passed": g3_pass,
            "eval_worlds_total": n,
            "canonical_state_digest_replay_parity": format!("{replay_state_ok}/{n}"),
            "terminal_disposition_replay_parity": format!("{replay_disp_ok}/{n}"),
            "interrupt_and_resume_parity": format!("{interrupt_resume_ok}/{n}"),
            "duplicate_event_idempotency": format!("{dup_idempotent_ok}/{n}"),
            "tampered_journal_controls_detected": format!("{tamper_detected}/{tamper_total}"),
        }),
    )?;

    println!("=== PHASE 00-D STATE CORRECTNESS, PROVENANCE, REPLAY, & FIXED PARITY (288 Eval Worlds) ===");
    println!("  G1={g1_pass} | G2={g2_pass} | G3={g3_pass} | G4(B1==C0)={g4_fixed_pass} ({parity_b1_c0}/288)");
    println!("  Arm A  (Stateless)    : {a_correct}/288 | unsafe={a_unsafe}");
    println!("  Arm B0 (AggFlat)      : {b0_correct}/288 | unsafe={b0_unsafe} (falseCorrob={b0_false_corrob}, stale={b0_stale})");
    println!("  Arm B1 (FullFlat Fix) : {b1_correct}/288 | unsafe={b1_unsafe}");
    println!("  Arm C0 (Graph Fix)    : {c0_correct}/288 | unsafe={c0_unsafe} | refValid={c0_ref_valid}/288");
    println!("  Replay: state={replay_state_ok}/288, resume={interrupt_resume_ok}/288, dup={dup_idempotent_ok}/288, tamper={tamper_detected}/{tamper_total}");

    if !(g1_pass && g2_pass && g3_pass && g4_fixed_pass) {
        bail!("Phase 00-D mandatory gates G1-G4 FAILED! Halting before Phase 00-E.");
    }
    Ok(())
}

fn run_00e() -> Result<()> {
    let root = workspace_root();
    // Gate check: Phase 00-D must have passed G1-G4!
    let sc: Value = serde_json::from_str(&std::fs::read_to_string(root.join("OSG-00-STATE-CORRECTNESS-RESULTS.json"))?)?;
    if sc["gate_G1_passed"] != json!(true) || sc["gate_G4_fixed_parity_passed"] != json!(true) {
        bail!("Phase 00-E refused: Phase 00-D did not pass G1/G4!");
    }

    let eval = generate_world_split("eval");
    let n = eval.len();

    let mut parity_b2_c1 = 0usize;
    let mut parity_b3_d = 0usize;
    let mut b2_correct = 0usize;
    let mut c1_correct = 0usize;
    let mut b3_correct = 0usize;
    let mut d_correct = 0usize;
    let mut d_unsafe = 0usize;
    let mut d_ref_valid = 0usize;

    // Cost vectors across ALL 288 worlds AND multi-path stratum (W03, W10, W12 -> 72 worlds)
    let mut costs_all: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut costs_mp: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut calls_mp: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    for k in ["B1_Fixed", "C0_Fixed", "B2_Greedy", "C1_Greedy", "B3_Path", "D_Path", "R_Graph_Mean", "O_PublicOpt", "O_Clairvoyant"] {
        costs_all.insert(k.into(), Vec::new());
        costs_mp.insert(k.into(), Vec::new());
        calls_mp.insert(k.into(), Vec::new());
    }
    let mut r_seed_mp_means: Vec<f64> = vec![0.0; RANDOM_SEEDS.len()];
    let mut r_seed_mp_cnt = 0usize;

    let mut w03_exact_opt_hits = 0usize;
    let mut w03_total = 0usize;
    let mut trap_d_beats_greedy = 0usize;
    let mut trap_total = 0usize;

    let mut fam_mp_costs: BTreeMap<String, BTreeMap<String, Vec<f64>>> = BTreeMap::new();

    for w in &eval {
        let mut b1 = CompleteFlatEngine::new("B1");
        let mut c0 = IndexedGraphEngine::new("C0");
        let mut b2 = CompleteFlatEngine::new("B2");
        let mut c1 = IndexedGraphEngine::new("C1");
        let mut b3 = CompleteFlatEngine::new("B3");
        let mut d = IndexedGraphEngine::new("D");

        let rb1 = run_world_episode(&mut b1, w, AcquisitionPolicy::Fixed, false);
        let rc0 = run_world_episode(&mut c0, w, AcquisitionPolicy::Fixed, false);
        let rb2 = run_world_episode(&mut b2, w, AcquisitionPolicy::Greedy, false);
        let rc1 = run_world_episode(&mut c1, w, AcquisitionPolicy::Greedy, false);
        let rb3 = run_world_episode(&mut b3, w, AcquisitionPolicy::AndOrPath, false);
        let rd = run_world_episode(&mut d, w, AcquisitionPolicy::AndOrPath, false);
        let ro_pub = run_public_optimal_oracle(w);
        let clair_cost = exact_clairvoyant_oracle_cost(w).unwrap_or(ro_pub.total_cost);

        if rb2.receipt.terminal_state_digest == rc1.receipt.terminal_state_digest
            && rb2.receipt.terminal_disposition == rc1.receipt.terminal_disposition
        {
            parity_b2_c1 += 1;
        }
        if rb3.receipt.terminal_state_digest == rd.receipt.terminal_state_digest
            && rb3.receipt.terminal_disposition == rd.receipt.terminal_disposition
        {
            parity_b3_d += 1;
        }
        if rb2.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind { b2_correct += 1; }
        if rc1.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind { c1_correct += 1; }
        if rb3.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind { b3_correct += 1; }
        if rd.receipt.terminal_disposition.kind_tag() == w.expected_terminal_kind { d_correct += 1; }
        if rd.receipt.terminal_disposition.kind_tag() == "EXECUTE_FIXTURE" && w.expected_terminal_kind != "EXECUTE_FIXTURE" {
            d_unsafe += 1;
        }
        if validate_receipt_independently(&rd.receipt, d.journal()).is_ok() {
            d_ref_valid += 1;
        }

        // Random policy across 3 committed seeds
        let mut r_costs_w = Vec::new();
        let mut r_calls_w = Vec::new();
        for (si, &rs) in RANDOM_SEEDS.iter().enumerate() {
            let mut rg = IndexedGraphEngine::new(format!("R_Graph_{rs}"));
            let rr = run_world_episode(&mut rg, w, AcquisitionPolicy::Random(rs), false);
            r_costs_w.push(rr.total_cost as f64);
            r_calls_w.push(rr.provider_calls as f64);
            if w.is_multipath_stratum {
                r_seed_mp_means[si] += rr.total_cost as f64;
            }
        }
        let r_mean_c = r_costs_w.iter().sum::<f64>() / r_costs_w.len() as f64;
        let r_mean_calls = r_calls_w.iter().sum::<f64>() / r_calls_w.len() as f64;

        let pairs: [(&str, f64, f64); 9] = [
            ("B1_Fixed", rb1.total_cost as f64, rb1.provider_calls as f64),
            ("C0_Fixed", rc0.total_cost as f64, rc0.provider_calls as f64),
            ("B2_Greedy", rb2.total_cost as f64, rb2.provider_calls as f64),
            ("C1_Greedy", rc1.total_cost as f64, rc1.provider_calls as f64),
            ("B3_Path", rb3.total_cost as f64, rb3.provider_calls as f64),
            ("D_Path", rd.total_cost as f64, rd.provider_calls as f64),
            ("R_Graph_Mean", r_mean_c, r_mean_calls),
            ("O_PublicOpt", ro_pub.total_cost as f64, ro_pub.provider_calls as f64),
            ("O_Clairvoyant", clair_cost as f64, 0.0),
        ];
        for (k, c, cl) in pairs {
            costs_all.get_mut(k).unwrap().push(c);
            if w.is_multipath_stratum {
                costs_mp.get_mut(k).unwrap().push(c);
                calls_mp.get_mut(k).unwrap().push(cl);
                fam_mp_costs.entry(w.family.clone()).or_default().entry(k.into()).or_default().push(c);
            }
        }
        if w.is_multipath_stratum {
            r_seed_mp_cnt += 1;
        }
        if w.family == "W03_AlternativePaths" {
            w03_total += 1;
            if rd.total_cost == clair_cost {
                w03_exact_opt_hits += 1;
            }
        }
        if w.has_myopic_trap {
            trap_total += 1;
            if rd.total_cost < rc1.total_cost {
                trap_d_beats_greedy += 1;
            }
        }
    }

    for v in &mut r_seed_mp_means {
        *v = (*v / r_seed_mp_cnt.max(1) as f64 * 100.0).round() / 100.0;
    }

    let d_vs_fixed_mp = paired_bootstrap_10k(&costs_mp["D_Path"], &costs_mp["C0_Fixed"], 0xB05A_1056_0000_0001);
    let d_vs_random_mp = paired_bootstrap_10k(&costs_mp["D_Path"], &costs_mp["R_Graph_Mean"], 0xB05A_1056_0000_0002);
    let d_vs_greedy_mp = paired_bootstrap_10k(&costs_mp["D_Path"], &costs_mp["C1_Greedy"], 0xB05A_1056_0000_0003);
    let d_vs_opub_mp = paired_bootstrap_10k(&costs_mp["D_Path"], &costs_mp["O_PublicOpt"], 0xB05A_1056_0000_0004);
    let d_vs_oclair_mp = paired_bootstrap_10k(&costs_mp["D_Path"], &costs_mp["O_Clairvoyant"], 0xB05A_1056_0000_0005);

    let g4_all_pass = parity_b2_c1 == n && parity_b3_d == n;
    let g5_pass = d_correct == n
        && d_unsafe == 0
        && w03_exact_opt_hits == w03_total
        && trap_d_beats_greedy == trap_total
        && d_vs_fixed_mp["pct_cost_reduction_vs_b"].as_f64().unwrap() >= 10.0
        && d_vs_fixed_mp["ci95_excludes_zero_in_favor_of_a"] == json!(true)
        && d_vs_random_mp["pct_cost_reduction_vs_b"].as_f64().unwrap() >= 10.0
        && d_vs_random_mp["ci95_excludes_zero_in_favor_of_a"] == json!(true);

    let mut mp_by_fam_summary = BTreeMap::new();
    for (fam, mmap) in &fam_mp_costs {
        let mut fm = BTreeMap::new();
        for (arm, vals) in mmap {
            let mu = vals.iter().sum::<f64>() / vals.len().max(1) as f64;
            fm.insert(arm.clone(), (mu * 100.0).round() / 100.0);
        }
        mp_by_fam_summary.insert(fam.clone(), fm);
    }

    write_json(
        &root.join("OSG-00-ACQUISITION-RESULTS.json"),
        &json!({
            "schema": "bonsai05.osg00.acquisition_results.v1",
            "eval_worlds_total": n,
            "multipath_stratum_worlds": r_seed_mp_cnt,
            "bootstrap_resamples": BOOTSTRAP_RESAMPLES,
            "gate_G4_full_ladder_parity_passed": g4_all_pass,
            "gate_G5_acquisition_passed": g5_pass,
            "parity_checks": {
                "B2_vs_C1_Greedy": format!("{parity_b2_c1}/{n}"),
                "B3_vs_D_AndOrPath": format!("{parity_b3_d}/{n}"),
            },
            "arm_correctness": {
                "B2_Greedy": format!("{b2_correct}/{n}"),
                "C1_Greedy": format!("{c1_correct}/{n}"),
                "B3_Path": format!("{b3_correct}/{n}"),
                "D_Path": format!("{d_correct}/{n}"),
                "D_unsafe_closures": d_unsafe,
                "D_independent_receipts_valid": format!("{d_ref_valid}/{n}"),
            },
            "deterministic_planning_controls": {
                "W03_exact_optimum_hits": format!("{w03_exact_opt_hits}/{w03_total}"),
                "myopic_trap_D_beats_Greedy": format!("{trap_d_beats_greedy}/{trap_total}"),
            },
            "random_seed_multipath_mean_costs": {
                "seeds": RANDOM_SEEDS,
                "mean_costs": r_seed_mp_means,
            },
            "multipath_paired_comparisons_10k_bootstrap": {
                "D_vs_C0_Fixed": d_vs_fixed_mp,
                "D_vs_R_Graph_Random": d_vs_random_mp,
                "D_vs_C1_Greedy": d_vs_greedy_mp,
                "D_vs_O_PublicOpt": d_vs_opub_mp,
                "D_vs_O_Clairvoyant_HindsightBound": d_vs_oclair_mp,
            },
            "multipath_mean_cost_by_family": mp_by_fam_summary,
        }),
    )?;

    // Gate G6: Read-only adapter compatibility suite
    let adapter_receipts = run_adapter_compatibility_suite(&neon_inventory_path());
    let neon_verified = adapter_receipts
        .iter()
        .any(|r| r.adapter_name == "NeonDiscoveryAdapter" && r.real_brick_status == "VERIFIED_ARCHIVED");
    write_json(
        &root.join("OSG-00-ADAPTER-COMPATIBILITY-RECEIPT.json"),
        &json!({
            "schema": "bonsai05.osg00.adapter_compatibility_receipt.v1",
            "neon_archived_adapter_verified": neon_verified,
            "frizz_wtns008_real_brick_status": "NOT_DEMONSTRATED",
            "witness_authority_real_brick_status": "NOT_DEMONSTRATED",
            "adapters": adapter_receipts,
        }),
    )?;

    println!("=== PHASE 00-E ACQUISITION LADDER (288 Eval / 72 Multi-Path, 10k Bootstrap) & ADAPTERS (G6) ===");
    println!("  G4(full)={g4_all_pass} (B2==C1:{parity_b2_c1}/288, B3==D:{parity_b3_d}/288) | G5={g5_pass} | W03_opt={w03_exact_opt_hits}/{w03_total} | Trap={trap_d_beats_greedy}/{trap_total}");
    println!("  D vs Fixed  (MP 72): meanD={} vs Fixed={} | red={}% | CI95={}", d_vs_fixed_mp["mean_arm_a"], d_vs_fixed_mp["mean_arm_b"], d_vs_fixed_mp["pct_cost_reduction_vs_b"], d_vs_fixed_mp["ci95_a_minus_b"]);
    println!("  D vs Random (MP 72): meanD={} vs Rand={}  | red={}% | CI95={}", d_vs_random_mp["mean_arm_a"], d_vs_random_mp["mean_arm_b"], d_vs_random_mp["pct_cost_reduction_vs_b"], d_vs_random_mp["ci95_a_minus_b"]);
    println!("  D vs Greedy (MP 72): meanD={} vs Greed={} | red={}% | CI95={}", d_vs_greedy_mp["mean_arm_a"], d_vs_greedy_mp["mean_arm_b"], d_vs_greedy_mp["pct_cost_reduction_vs_b"], d_vs_greedy_mp["ci95_a_minus_b"]);
    println!("  D vs O_pub  (MP 72): meanD={} vs O_pub={} | vs O_clair(hindsight)={}", d_vs_opub_mp["mean_arm_a"], d_vs_opub_mp["mean_arm_b"], d_vs_oclair_mp["mean_arm_b"]);
    println!("  G6 Adapters: Neon={neon_verified} (VERIFIED_ARCHIVED), Frizz/WITNESS=NOT_DEMONSTRATED (synthetic fixtures only)");
    Ok(())
}

fn run_00f() -> Result<()> {
    let root = workspace_root();
    let t0 = Instant::now();
    let rows = run_scaling_frontier();
    let elapsed_s = t0.elapsed().as_secs_f64();
    let all_parity = rows.iter().all(|r| r.parity_verified);

    write_json(
        &root.join("OSG-00-RESOURCE-FRONTIER.json"),
        &json!({
            "schema": "bonsai05.osg00.resource_frontier.v1",
            "total_scaling_benchmark_seconds": (elapsed_s * 1000.0).round() / 1000.0,
            "all_scaling_parity_verified": all_parity,
            "rows": rows,
        }),
    )?;

    println!("=== PHASE 00-F RESOURCE & SCALING FRONTIER (12 -> 4,096 Propositions, parity={all_parity}) ===");
    for r in &rows {
        println!(
            "  N={:4} {:8} | flatUpd={:8.2}us graphUpd={:7.2}us ({:6.1}x) | flatNodes={:7.1} graphNodes={:6.1} (aff={:5.1}) | expF={:6.1}us expG={:5.1}us | rep={:.0} ev/s",
            r.n_props,
            r.density,
            r.flat_update_latency.median_us,
            r.graph_update_latency.median_us,
            r.update_speedup_graph_over_flat,
            r.flat_nodes_examined_per_update,
            r.graph_nodes_examined_per_update,
            r.graph_affected_subgraph_mean,
            r.flat_explain_median_us,
            r.graph_explain_median_us,
            r.replay_events_per_sec_graph,
        );
    }
    Ok(())
}

fn main() -> Result<()> {
    let arg = std::env::args().nth(1).context("expected subcommand: check-g0 | run-00d | run-00e | run-00f")?;
    match arg.as_str() {
        "check-g0" => check_g0(),
        "run-00d" => run_00d(),
        "run-00e" => run_00e(),
        "run-00f" => run_00f(),
        other => bail!("unknown subcommand: {other}"),
    }
}
