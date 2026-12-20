//! GENESIS-GEN · GEN-03 Dual-Scientist Computational Composition Flight (`gen_03_flight`).
//!
//! Executes EXP-3A -> EXP-3B -> EXP-3C -> EXP-3D -> EXP-3E Adjudication in an isolated workspace,
//! strictly after pre-execution forecast & factorial locks are frozen on disk.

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

mod alloc_audit;
mod direct_runtime;
mod exp3a;
mod exp3b_3c;
mod exp3d_3e;
mod mobius;
mod shared;

#[global_allocator]
static GLOBAL: alloc_audit::CountingAlloc = alloc_audit::CountingAlloc;

use std::fs;
use std::path::{Path, PathBuf};

use anyhow::{ensure, Context, Result};

use containment::{
    ArmAncestorReference, ABSOLUTE_P95_CEILING_US, FROZEN_GEN00_ORD_INDEX_BYTES, FROZEN_GEN00_TX_INDEX_BYTES,
};
use shared::{load_exposed_dataset, pure_tx_a0_g4_foil, sha256_file};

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
        "experiments/genesis-gen-02/results",
        "experiments/genesis-gen-02/crates",
    ] {
        let out = std::process::Command::new("git")
            .args(["-C", &repo_root.to_string_lossy(), "diff", "--name-only", rel])
            .output()
            .with_context(|| format!("git diff {rel}"))?;
        ensure!(
            out.status.success() && String::from_utf8_lossy(&out.stdout).trim().is_empty(),
            "Tracked substrate/archive modified: {rel}"
        );
    }
    Ok(())
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let gen03_dir = repo_root.join("experiments/genesis-gen-03");
    let res_dir = gen03_dir.join("results");
    fs::create_dir_all(&res_dir)?;

    verify_clean_substrates(&repo_root)?;

    // Verify pre-execution locks exist BEFORE executing any experiment
    let fore_path = gen03_dir.join("EXP_3E_PRE_EXECUTION_FORECASTS_V01.json");
    let lock_path = gen03_dir.join("EXP_3C_FACTORIAL_LOCK_V01.json");
    ensure!(fore_path.exists() && lock_path.exists(), "Pre-execution locks must be frozen first");
    let fore_b3 = sha256_file(&fore_path)?;
    let lock_b3 = sha256_file(&lock_path)?;

    let ds = load_exposed_dataset(&repo_root)?;
    let tx_a0_g4 = pure_tx_a0_g4_foil(&ds)?;
    println!("[PRECHECK] 488 exposed queries verified; pure TX A0 G4 slot_foil_rate = {tx_a0_g4:.4} (floor <= {:.4})", tx_a0_g4 + 0.05);

    let anc_tx = ArmAncestorReference {
        g_a_comp: 1.0,
        g_a_ndcg10: 0.9416,
        g4_slot_foil_rate: Some(tx_a0_g4),
        g5_len_slot_foil_rate: 0.7500,
        ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
        tx_index_bytes: Some(FROZEN_GEN00_TX_INDEX_BYTES),
        p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
    };

    // 1. EXP-3A
    let r_3a = exp3a::run_exp3a(&ds)?;
    let p_3a = res_dir.join("exp3a_execution_equivalence_receipt_v01.json");
    fs::write(&p_3a, serde_json::to_string_pretty(&r_3a)?)?;
    ensure!(fs::metadata(&p_3a)?.len() <= 2 * 1024 * 1024);

    // 2. EXP-3B
    let r_3b = exp3b_3c::run_exp3b(&ds, &anc_tx)?;
    let p_3b = res_dir.join("exp3b_execution_conditioned_discovery_receipt_v01.json");
    fs::write(&p_3b, serde_json::to_string_pretty(&r_3b)?)?;
    ensure!(fs::metadata(&p_3b)?.len() <= 2 * 1024 * 1024);

    // 3. EXP-3C
    let r_3c = exp3b_3c::run_exp3c(&gen03_dir, &ds, &anc_tx, &lock_b3)?;
    let p_3c = res_dir.join("exp3c_composition_factorial_receipt_v01.json");
    fs::write(&p_3c, serde_json::to_string_pretty(&r_3c)?)?;
    ensure!(fs::metadata(&p_3c)?.len() <= 2 * 1024 * 1024);

    // 4. EXP-3D
    let r_3d = exp3d_3e::run_exp3d(&ds)?;
    let p_3d = res_dir.join("exp3d_residual_anatomy_receipt_v01.json");
    fs::write(&p_3d, serde_json::to_string_pretty(&r_3d)?)?;
    ensure!(fs::metadata(&p_3d)?.len() <= 2 * 1024 * 1024);

    // 5. EXP-3E Adjudication
    let r_3e = exp3d_3e::run_exp3e_adjudication(&gen03_dir, &fore_b3, &r_3a, &r_3b, &r_3c, &r_3d, &anc_tx)?;
    let p_3e = res_dir.join("exp3e_forecast_adjudication_receipt_v01.json");
    fs::write(&p_3e, serde_json::to_string_pretty(&r_3e)?)?;
    ensure!(fs::metadata(&p_3e)?.len() <= 2 * 1024 * 1024);

    println!("[DONE] GEN-03 Flight receipts written cleanly under {}", res_dir.display());
    Ok(())
}

#[cfg(test)]
mod tests {
    use crate::alloc_audit::with_alloc_audit;
    use crate::direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
    use crate::mobius::analyze_2p4;
    use crate::pack_eval::{passage_tokens_count, AtlasPacket, PassageRecord, SemanticFoil, SpanWitness};
    use crate::policy::{BracketKind, CandidateState, M01Spec};
    use crate::shared::ensure_div;
    use hashbrown::HashMap;

    #[test]
    fn test_mobius_and_shapley_nonadditive_identities() {
        let mut vals = [0.0_f64; 16];
        for m in 0..16_usize {
            let a = if m & 1 != 0 { 1.0 } else { 0.0 };
            let b = if m & 2 != 0 { 2.0 } else { 0.0 };
            let c = if m & 4 != 0 { 0.5 } else { 0.0 };
            let d = if m & 8 != 0 { -0.25 } else { 0.0 };
            vals[m] = 10.0 + a + b + c + d + 3.0 * a * c - 1.5 * a * b * d;
        }
        let rep = analyze_2p4("test_metric", ["A", "B", "C", "D"], &vals).unwrap();
        assert!(rep.max_inverse_residual < 1e-9);
        assert!(rep.shapley_efficiency_residual < 1e-9);
        // Pure triple dividend A+B+D == -1.5, pair A+C == +3.0
        let ac = rep.mobius_terms.iter().find(|t| t.subset_label == "A+C").unwrap();
        assert!((ac.dividend - 1.5).abs() < 1e-6);
        let abd = rep.mobius_terms.iter().find(|t| t.subset_label == "A+B+D").unwrap();
        assert!((abd.dividend - 0.75).abs() < 1e-6);
    }

    #[test]
    fn test_direct_dense_scratch_parity_and_pack_zero_alloc() {
        let passages = vec![
            PassageRecord { id: 10, title: "alpha route".to_string(), text: "alpha protocol packet alpha".to_string(), attachment_bytes: 0, validity_from_ms: None, validity_to_ms: None, revision_group: None, is_stale_revision: false },
            PassageRecord { id: 20, title: "beta node".to_string(), text: "beta route checksum beta".to_string(), attachment_bytes: 0, validity_from_ms: None, validity_to_ms: None, revision_group: None, is_stale_revision: false },
        ];
        let pkt = AtlasPacket {
            schema: "test".to_string(), packet_id: "p".to_string(), exposure_status: "dev".to_string(),
            depths: vec![24], primary_depth: 24, item_budget: 2, byte_budget: 500, token_budget: Some(100),
            multi_field: true, passages: passages.clone(), queries: vec![],
        };
        let mut st = CandidateState::incumbent();
        st.m01 = Some(M01Spec::Combined(0.25, 0.10, 0.25));
        let cfg = st.to_variant_config(BracketKind::NakedLexicalPos);
        let didx = DenseIndex::build(&passages, true, cfg);
        let mut dscr = DenseScratch::with_capacity(passages.len(), 0);
        let mut corpus_ref: HashMap<u64, &PassageRecord> = HashMap::new();
        let mut tok_counts: HashMap<u64, usize> = HashMap::new();
        for p in &passages { corpus_ref.insert(p.id, p); tok_counts.insert(p.id, passage_tokens_count(p)); }

        let alts = vec![vec![
            SpanWitness { passage_id: 10, start_byte: 0, end_byte: 5, requires_attachment: false },
            SpanWitness { passage_id: 20, start_byte: 0, end_byte: 4, requires_attachment: false },
        ]];
        let foils: Vec<SemanticFoil> = vec![];
        let mut out_ids = Vec::with_capacity(64);
        let mut scores_by = HashMap::with_capacity(64);
        let mut g_str = HashMap::with_capacity(64);
        let mut pool_ids = Vec::with_capacity(64);
        let mut pack_a = Vec::with_capacity(64);
        let mut pack_b = Vec::with_capacity(64);

        let ra = run_mode_e2e_one(
            ExecMode::BaselineMaterialized, &didx, &mut dscr, "alpha beta", &alts, &foils,
            &corpus_ref, &tok_counts, &pkt, &mut out_ids, &mut scores_by, &mut g_str, &mut pool_ids, &mut pack_a,
        ).unwrap();
        let rb = run_mode_e2e_one(
            ExecMode::DirectDenseScratch, &didx, &mut dscr, "alpha beta", &alts, &foils,
            &corpus_ref, &tok_counts, &pkt, &mut out_ids, &mut scores_by, &mut g_str, &mut pool_ids, &mut pack_b,
        ).unwrap();
        assert_eq!(pack_a, pack_b);
        assert_eq!(ra.complete, rb.complete);
        assert!(rb.complete);

        // Verify pack_direct_into itself performs 0 heap allocations once DenseScratch is warmed!
        let gc = didx.search_into("alpha beta", 24, &mut dscr, &mut out_ids).unwrap();
        let (p_direct, p_allocs) = with_alloc_audit(|| {
            didx.pack_direct_into(&mut dscr, gc, &alts, &foils, 2, 500, Some(100), &mut pack_b)
        });
        assert!(p_direct.complete);
        assert_eq!(p_allocs.alloc_calls, 0);
        assert_eq!(p_allocs.realloc_calls, 0);
    }

    #[test]
    fn test_empty_slice_guard() {
        assert!(ensure_div(0.0, 0, "empty").is_err());
    }
}
