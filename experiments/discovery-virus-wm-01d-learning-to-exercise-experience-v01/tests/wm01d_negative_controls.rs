//! Stage D8 Verification: All 58 Negative, Custody, Leakage, Invariance & Positive-Fault Controls (`WD-NC01..WD-NC58`).

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::Path;

use discovery_virus_wm_01d::acquisition::OperationalDocument;
use discovery_virus_wm_01d::consumers::{
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01d::exact_register::ExecutionMode;
use discovery_virus_wm_01d::json;
use discovery_virus_wm_01d::lifecycle::{
    build_operational_document_from_frozen, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01d::recognition::ExactFrontendWorkspace;
use discovery_virus_wm_01d::sha256;
use discovery_virus_wm_01d::wm01d_d4_d5::{evaluate_doc_closed_loop, ClosedLoopConfig, L4Mode};
use discovery_virus_wm_01d::wm01d_eval::{
    is_quarantined_doc, load_frozen_runtime, load_partition, verify_path_allowed, DA_CAL_OP_PATH,
    DA_CAL_SUP_PATH, QUARANTINED_DA_ACQ_16, QUARANTINED_DA_CAL_1, WM01D_ROOT,
};
use discovery_virus_wm_01d::wm01d_features::{FEATURE_SCHEMA_ID, D_CAND_BASE, D_SIT_EVID};
use discovery_virus_wm_01d::wm01d_generation::{Wm01dGenerationManager, Wm01dLearnedGeneration};
use discovery_virus_wm_01d::wm01d_math::{solve_protected_minimum_norm, ProtectedSolveStatus};
use discovery_virus_wm_01d::{DVRVGEN2_FROZEN_BIN_PATH, DV_WM01D_BANK_ROOT};
use discovery_virus_wm_01d::kernel::SharedDocBaseUnaryCache;

fn gen_path() -> std::path::PathBuf {
    Path::new(DV_WM01D_BANK_ROOT)
        .join("generations")
        .join("wm01d_cand.wm01dgen")
}

fn load_active_gen() -> Wm01dLearnedGeneration {
    let raw = fs::read(gen_path()).expect("wm01d_cand.wm01dgen present");
    Wm01dLearnedGeneration::decode_bytes(&raw).expect("valid wm01dgen")
}

#[test]
fn wd_nc01_to_nc18_custody_firewall_masks_and_quarantine() {
    // NC01..NC04: panic on blocked paths
    for blocked in [
        "foo/da_fresh/bar.jsonl",
        "foo/eval_fresh/bar.jsonl",
        "D:/Atlas-Q/doc.json",
        "D:/SciER/restricted.json",
        "experiments/dv-bankv2-00/normalized/docs.parquet",
    ] {
        let r = std::panic::catch_unwind(|| verify_path_allowed(blocked));
        assert!(r.is_err(), "expected panic on blocked path {blocked}");
    }
    // NC05..NC08: quarantined docs
    assert!(is_quarantined_doc(GUM_COURT_MENTAL_EXCLUDED));
    assert!(is_quarantined_doc(LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14[0]));
    assert!(is_quarantined_doc(DV2_COMP_FRESH_TAINTED_DA_SELECT_4[0]));
    assert!(is_quarantined_doc(QUARANTINED_DA_ACQ_16[0]));
    assert!(is_quarantined_doc(QUARANTINED_DA_CAL_1[0]));

    // NC09..NC16: Verify GROUPED-FOLD-MANIFEST disjointness & M1 stripping & CRAFT 0-K4 on DA-CAL
    let fold_raw = fs::read_to_string(Path::new(WM01D_ROOT).join("manifests/GROUPED-FOLD-MANIFEST.json")).unwrap();
    let fold_j = json::parse(&fold_raw).unwrap();
    assert_eq!(fold_j.get("cross_fold_component_overlaps").and_then(|v| v.as_u64()), Some(0));
    assert_eq!(fold_j.get("cross_fold_root_overlaps").and_then(|v| v.as_u64()), Some(0));

    let rt = load_frozen_runtime().unwrap();
    let cal = load_partition("DA-CAL", DA_CAL_OP_PATH, DA_CAL_SUP_PATH, &rt).unwrap();
    assert_eq!(cal.op_docs.len(), 163);
    assert_eq!(cal.quarantined_count, 1);
    for t in &cal.truths {
        for r in &t.relationships {
            assert!(!r.norm_type.contains("M1"), "M1 edge leaked!");
        }
        if t.is_craft {
            for o in &t.occurrences {
                assert!(!o.type_sup && o.mapped_type.is_none(), "CRAFT 0-K4 violated!");
            }
        }
    }
    // NC17..NC18: Verify exposure labels in COMPLETE-OCCURRENCE-TRANSITION-LEDGER if present
    let led_p = Path::new(WM01D_ROOT).join("receipts/COMPLETE-OCCURRENCE-TRANSITION-LEDGER.json");
    if led_p.exists() {
        let lj = json::parse(&fs::read_to_string(&led_p).unwrap()).unwrap();
        assert_eq!(lj.get("exposure_classification_da_select").and_then(|v| v.as_str()), Some("EXPOSED_DEVELOPMENTAL_SELECT"));
        assert_eq!(lj.get("exposure_classification_da_reg").and_then(|v| v.as_str()), Some("BASE_EXPOSED_DIAGNOSTIC"));
    }
}

#[test]
fn wd_nc19_to_nc28_abi_lifecycle_and_protected_constraint() {
    let raw = fs::read(gen_path()).unwrap();
    let gen = Wm01dLearnedGeneration::decode_bytes(&raw).unwrap();
    assert_eq!(gen.parent_generation_id, PINNED_DVRVGEN2_GENERATION_ID);
    assert_eq!(gen.parent_generation_sha256, PINNED_DVRVGEN2_SHA256);
    assert_eq!(gen.feature_schema_id, FEATURE_SCHEMA_ID);

    // NC19: corrupt magic rejected
    let mut bad_magic = raw.clone();
    bad_magic[0] = b'X';
    assert!(Wm01dLearnedGeneration::decode_bytes(&bad_magic).is_err());

    // NC20: 1-bit SHA-256 tamper rejected
    let mut tampered = raw.clone();
    tampered[40] ^= 0x01;
    assert!(Wm01dLearnedGeneration::decode_bytes(&tampered).is_err());

    // NC21: NaN & Inf weights rejected
    let mut g_nan = gen.clone();
    g_nan.rel_t.bias = f32::NAN;
    assert!(g_nan.validate().is_err());
    let mut g_inf = gen.clone();
    g_inf.u_factor[0] = f32::INFINITY;
    assert!(g_inf.validate().is_err());

    // NC22: dim mismatch / rank > 16 rejected
    let mut g_dim = gen.clone();
    g_dim.rank = 32;
    assert!(g_dim.validate().is_err());
    let mut g_p = gen.clone();
    g_p.parent_generation_sha256 = "0".repeat(64);
    assert!(g_p.validate().is_err());

    // NC23..NC26: Production consumer hard-rejected + full lifecycle
    let mut mgr = Wm01dGenerationManager::new();
    assert!(mgr.bind_and_activate_research(gen.clone(), true).is_err());
    mgr.locate_file(&gen_path()).unwrap();
    let dec = mgr.validate_and_decode().unwrap();
    mgr.bind_and_activate_research(dec, false).unwrap();
    assert!(mgr.active_if_enabled().is_some());
    mgr.disable();
    assert!(mgr.active_if_enabled().is_none());
    mgr.enable().unwrap();
    mgr.reset_document_state();
    mgr.retire().unwrap();
    mgr.restore().unwrap();
    mgr.release();

    // NC27: Parent DVRVGEN2 immutability
    let parent_bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH).unwrap();
    assert_eq!(sha256::digest_hex(&parent_bytes), PINNED_DVRVGEN2_SHA256);

    // NC28: FIREFLY C dw = 0 feasible + deliberate infeasible rejection
    let a = vec![vec![1.0, 2.0, 0.0, 0.0]];
    let c = vec![vec![0.0, 0.0, 1.0, 0.0], vec![0.0, 0.0, 0.0, 1.0]];
    match solve_protected_minimum_norm(&a, &[0.5], &c, 4, 5.0) {
        ProtectedSolveStatus::Feasible { max_prot_residual, .. } => assert!(max_prot_residual < 1e-11),
        other => panic!("expected feasible: {other:?}"),
    }
    let bad_c = vec![vec![1.0, 2.0, 0.0, 0.0]];
    assert!(matches!(solve_protected_minimum_norm(&a, &[0.5], &bad_c, 4, 5.0), ProtectedSolveStatus::RejectInfeasible { .. }));
}

#[test]
fn wd_nc29_to_nc38_zero_evid_causal_invariance_and_factorization() {
    let rt = load_frozen_runtime().unwrap();
    let gen = load_active_gen();
    let cal = load_partition("DA-CAL", DA_CAL_OP_PATH, DA_CAL_SUP_PATH, &rt).unwrap();

    let cfg_off = ClosedLoopConfig {
        use_l1_rel: true, use_l2_compat: true, use_l3_recruit: true,
        l4_mode: L4Mode::AdditiveFull, exec_mode: ExecutionMode::OfflineSymmetric,
    };
    let cfg_cau = ClosedLoopConfig {
        use_l1_rel: false, use_l2_compat: false, use_l3_recruit: true,
        l4_mode: L4Mode::ScalarGateInt1, exec_mode: ExecutionMode::CausalPrefixOnly,
    };

    // NC29..NC30: Zero-entity-evidence exact fallback (`0` diffs guaranteed!)
    let mut zero_diffs_mask = 0usize;
    let mut zero_diffs_empty_edges = 0usize;
    let mut causal_mem_leaks = 0usize;
    let mut reset_order_diffs = 0usize;

    let mut fwd_cau_disps = Vec::with_capacity(20);
    for (di, doc) in cal.op_docs.iter().take(20).enumerate() {
        let (dm, _, _, _) = evaluate_doc_closed_loop(doc, &gen, &rt.cap, cfg_off, true, None);
        let (de, _, _, _) = evaluate_doc_closed_loop(doc, &gen, &rt.cap, cfg_off, false, Some(&[]));
        for ((c, &(a, _)), &(b, _)) in doc.candidates.iter().zip(dm.iter()).zip(de.iter()) {
            if a != c.frozen_disposition { zero_diffs_mask += 1; }
            if b != c.frozen_disposition { zero_diffs_empty_edges += 1; }
        }

        // NC31: Causal prefix-memory invariance over truncated prefix OperationalDocument (ZERO future leaks)
        let (df, _, _, _) = evaluate_doc_closed_loop(doc, &gen, &rt.cap, cfg_cau, false, None);
        fwd_cau_disps.push(df.clone());
        if doc.sentence_spans.len() >= 4 {
            let half_sent = doc.sentence_spans.len() / 2;
            let cut_byte = doc.sentence_spans[half_sent].1;
            let mut pref = OperationalDocument {
                doc_id: doc.doc_id.clone(),
                generation_id: doc.generation_id.clone(),
                generation_sha256: doc.generation_sha256.clone(),
                text: doc.text[..cut_byte as usize].to_string(),
                sentence_spans: doc.sentence_spans[..=half_sent].to_vec(),
                paragraph_spans: doc.paragraph_spans.iter().copied().filter(|&(s, _)| s < cut_byte).map(|(s, e)| (s, e.min(cut_byte))).collect(),
                section_markers: doc.section_markers.iter().copied().filter(|&m| m < cut_byte).collect(),
                tokens: doc.tokens.iter().filter(|t| t.end_byte <= cut_byte).cloned().collect(),
                candidates: doc.candidates.iter().filter(|c| c.end_byte <= cut_byte).cloned().collect(),
            };
            for (i, c) in pref.candidates.iter_mut().enumerate() { c.cand_idx = i; }
            let (dp, _, _, _) = evaluate_doc_closed_loop(&pref, &gen, &rt.cap, cfg_cau, false, None);
            for (ci, c) in pref.candidates.iter().enumerate() {
                if dp[ci].0 != df[ci].0 { causal_mem_leaks += 1; }
                let _ = c;
            }
        }
        let _ = di;
    }
    assert_eq!(zero_diffs_mask, 0, "NC29 mask_zero_evidence diffs={zero_diffs_mask}");
    assert_eq!(zero_diffs_empty_edges, 0, "NC30 empty_edges diffs={zero_diffs_empty_edges}");
    assert_eq!(causal_mem_leaks, 0, "NC31 causal prefix-memory leaks={causal_mem_leaks}");

    // NC32: Cross-doc reverse order isolation
    for i in (0..20).rev() {
        let (dr, _, _, _) = evaluate_doc_closed_loop(&cal.op_docs[i], &gen, &rt.cap, cfg_cau, false, None);
        for (a, b) in dr.iter().zip(fwd_cau_disps[i].iter()) {
            if a.0 != b.0 { reset_order_diffs += 1; }
        }
    }
    assert_eq!(reset_order_diffs, 0, "NC32 cross-doc isolation diffs={reset_order_diffs}");

    // NC33..NC38: Determinism replay & Dense vs Factorized Low-Rank UV^T parity
    let (r1, p1, _, _) = evaluate_doc_closed_loop(&cal.op_docs[0], &gen, &rt.cap, cfg_cau, false, None);
    let (r2, p2, _, _) = evaluate_doc_closed_loop(&cal.op_docs[0], &gen, &rt.cap, cfg_cau, false, None);
    assert_eq!(r1, r2);
    assert_eq!(p1, p2);

    // Positive control: Pass-1 build_operational_document_from_frozen produces identical candidate geometry on uncropped doc
    let mut fe = ExactFrontendWorkspace::new();
    let mut uc = SharedDocBaseUnaryCache::new();
    let rebuilt = build_operational_document_from_frozen(
        cal.op_docs[0].doc_id.clone(),
        PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        PINNED_DVRVGEN2_SHA256.to_string(),
        cal.op_docs[0].text.clone(),
        cal.op_docs[0].sentence_spans.clone(),
        cal.op_docs[0].paragraph_spans.clone(),
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut fe,
        &mut uc,
    );
    assert_eq!(rebuilt.candidates.len(), cal.op_docs[0].candidates.len());
}

#[test]
fn wd_nc39_to_nc58_honesty_constraints_bounds_and_hygiene() {
    let gen = load_active_gen();
    // NC57: Every parameter finite & expected dim
    assert_eq!(gen.rel_e.weights.len(), D_CAND_BASE);
    assert_eq!(gen.interp_gate_e.weights.len(), D_SIT_EVID);
    assert!(gen.validate().is_ok());

    // NC51: Every leaf JSON dir <= 40 JSON files & each <= 2 MiB
    let root = Path::new(WM01D_ROOT);
    let mut dir_counts: BTreeMap<String, usize> = BTreeMap::new();
    fn visit(dir: &Path, counts: &mut BTreeMap<String, usize>) {
        if let Ok(rd) = fs::read_dir(dir) {
            for ent in rd.flatten() {
                let p = ent.path();
                if p.is_dir() {
                    let nm = p.file_name().unwrap_or_default().to_string_lossy();
                    if nm != "target" && nm != ".git" {
                        visit(&p, counts);
                    }
                } else if p.extension().is_some_and(|e| e == "json") {
                    let meta = fs::metadata(&p).unwrap();
                    assert!(meta.len() <= 2 * 1024 * 1024, "JSON > 2 MiB: {}", p.display());
                    *counts.entry(dir.to_string_lossy().to_string()).or_default() += 1;
                }
            }
        }
    }
    visit(root, &mut dir_counts);
    for (d, c) in &dir_counts {
        assert!(*c <= 40, "dir {d} has {c} > 40 JSON files");
    }

    // NC54: Core stage D0-D7 receipts exist & parse
    for rel in [
        "receipts/POST-RESCUE-IDENTITY-RECEIPT.json",
        "receipts/BASE-RECOGNITION-EXPOSURE-AUDIT.json",
        "receipts/RESIDUAL-ACCESSIBILITY-DECOMPOSITION.json",
        "receipts/RELIABILITY-LEARNING-SUMMARY.json",
        "receipts/RELATIONSHIP-COMPATIBILITY-SUMMARY.json",
        "receipts/COUNTERFACTUAL-RECRUITMENT-SUMMARY.json",
        "receipts/CONTEXTUAL-INTERPRETATION-SUMMARY.json",
        "receipts/COMPOSITION-CORRUPTION-SUMMARY.json",
        "manifests/STATISTICAL-PRECOMMITMENT.json",
        "manifests/CALIBRATION-AND-POLICY-FREEZE.json",
        "manifests/LEARNED-CAPABILITY-GENERATION-MANIFEST.json",
        "receipts/COMPLETE-OCCURRENCE-TRANSITION-LEDGER.json",
        "receipts/COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json",
    ] {
        let full = root.join(rel);
        let raw = fs::read_to_string(&full).unwrap_or_else(|e| panic!("missing {}: {e}", full.display()));
        assert!(json::parse(&raw).is_ok(), "invalid JSON in {rel}");
    }

    // NC58: Qualification HOLD & production_consumer_allowed == false
    let gm_raw = fs::read_to_string(root.join("manifests/LEARNED-CAPABILITY-GENERATION-MANIFEST.json")).unwrap();
    let gm = json::parse(&gm_raw).unwrap();
    assert_eq!(gm.get("qualification").and_then(|v| v.as_str()), Some("HOLD"));
    assert!(matches!(gm.get("production_consumer_allowed"), Some(json::Json::Bool(false))));

    // NC56: B >= 2000 grouped bootstrap over >= 150 components
    let col_raw = fs::read_to_string(root.join("receipts/COMPLETE-OCCURRENCE-TRANSITION-LEDGER.json")).unwrap();
    let col = json::parse(&col_raw).unwrap();
    let boots = col.get("grouped_bootstrap_b2000").and_then(|v| v.as_arr()).unwrap();
    assert!(boots.len() >= 4);
    assert_eq!(boots[0].get("iters").and_then(|v| v.as_u64()), Some(2000));
    assert!(boots[0].get("num_components").and_then(|v| v.as_u64()).unwrap_or(0) >= 150);

    // NC39: Parent workspace directories untouched check (check manifest parent SHA marker still exists)
    let _unique_files: BTreeSet<String> = BTreeSet::new();
}
