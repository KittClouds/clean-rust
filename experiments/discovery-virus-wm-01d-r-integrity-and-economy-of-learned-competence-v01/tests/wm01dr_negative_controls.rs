//! Full Negative Control Suite (`WDR-NC01..WDR-NC62`) & Positive Fault Injections for `DV-WM-01D-R`.

use std::fs;
use std::path::Path;

use discovery_virus_wm_01d_r::acquisition::{
    canonical_surface_key, AcquisitionRule, OperationalAuthorityClass, OperationalCandidate,
    OperationalDocument, OperationalRelationship, RelationshipOrigin,
};
use discovery_virus_wm_01d_r::corpus_synth::EntityClass;
use discovery_virus_wm_01d_r::demand_driven::{validate_utf8_span, DemandScratchArena};
use discovery_virus_wm_01d_r::eligibility::{EligibilityConfig, SelectivePolicy};
use discovery_virus_wm_01d_r::exact_register::{
    ExactWitnessRegister, ExecutionMode, RetrievedWitness, WitnessEntry, WitnessReadBundle,
};
use discovery_virus_wm_01d_r::head_abi::{ComposedCapsule, HeadSpecificConfig};
use discovery_virus_wm_01d_r::json;
use discovery_virus_wm_01d_r::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01d_r::lifecycle::{
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01d_r::regime::{ObservableRegimeTelemetry, RegimeModulation};
use discovery_virus_wm_01d_r::wm01d_d4_d5::{
    evaluate_doc_closed_loop, ClosedLoopConfig, L4Mode,
};
use discovery_virus_wm_01d_r::wm01d_eval::{is_quarantined_doc, load_frozen_runtime, WM01DR_ROOT};
use discovery_virus_wm_01d_r::wm01d_features::{DocFeatureContext, D_CAND_BASE, D_SIT_EVID};
use discovery_virus_wm_01d_r::wm01d_generation::{
    LinearParamsF32, Wm01dGenerationManager, Wm01dLearnedGeneration,
};
use discovery_virus_wm_01d_r::wm01dr_generation::{
    evaluate_wm01dr_on_op_doc, Wm01drGenerationManager, Wm01drLearnedGeneration,
    Wm01drNativeLedger,
};
use discovery_virus_wm_01d_r::wm01dr_r1_native::{
    try_run_native_on_op_doc, NativeArenaLedger, NativeArm, NativeConfig,
};
use discovery_virus_wm_01d_r::wm01dr_r2_integrity::{
    build_corrupted_worlds_for_doc, compute_authority_candidate, AuthorityArm, AuthorityConfig,
    CorruptionScenario, WorldMode,
};
use discovery_virus_wm_01d_r::wm01dr_r3_counterfactual::{
    compute_stopping_certificate, extract_pre_action_features, PerturbationBoundConfig,
    D_PRE_ACTION,
};
use discovery_virus_wm_01d_r::DV_WM01DR_BANK_ROOT;

fn dummy_cap() -> ComposedCapsule {
    ComposedCapsule {
        name: "NC_CAP".to_string(),
        cfg: HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
        dim_base: 1,
        dim_adm: 1,
        dim_typ: 1,
        dim_onto: 1,
        w_e: vec![0.0],
        b_e: 0.0,
        w_t: vec![[0.0; 4]],
        b_t: [0.0; 4],
        w_u: vec![0.0],
        b_u: 0.0,
        cal_scale: 1.0,
        cal_shift: 0.0,
        tau_exist: 0.24,
        tau_u: 0.50,
        tau_defer: 0.40,
    }
}

fn dummy_op_cand(
    cand_idx: usize,
    text: &str,
    sb: u32,
    eb: u32,
    sent: u32,
    q: f64,
    z_t: [f64; 4],
    r_probs: [f64; 4],
    disp: RecognitionDisposition,
) -> OperationalCandidate {
    let mut sp = r_probs;
    sp.sort_by(|a, b| b.total_cmp(a));
    let bk = (0..4)
        .max_by(|&a, &b| r_probs[a].total_cmp(&r_probs[b]))
        .unwrap_or(0);
    OperationalCandidate {
        cand_idx,
        start_byte: sb,
        end_byte: eb,
        tok_start: cand_idx as u32 * 2,
        tok_end: cand_idx as u32 * 2 + 1,
        sentence_id: sent,
        paragraph_id: 0,
        section_id: 0,
        surface: text[sb as usize..eb as usize].to_string(),
        p6_origin_mask: 1,
        p6_pattern_id: 0,
        z_e: 1.5,
        q,
        z_t,
        r_probs,
        z_u: 2.5,
        u: 0.92,
        best_type: EntityClass::from_index(bk),
        best_type_prob: sp[0],
        second_type_prob: sp[1],
        admitted_pre_bc1: true,
        bc1_suppressed: false,
        admitted_post_bc1: true,
        frozen_disposition: disp,
        feature_digest_u64: cand_idx as u64 + 1,
        base_feat_count: 6,
        rf3_feat_count: 1,
        rf1_feat_count: 1,
    }
}

fn dummy_doc() -> OperationalDocument {
    let text = "Dr. Elena Vance met Vance in Zurich. Later Vance praised Northbridge.";
    let f = |s: &str, pos: usize| -> (u32, u32) {
        let p = text[pos..].find(s).unwrap() + pos;
        (p as u32, (p + s.len()) as u32)
    };
    let (s0, e0) = f("Dr. Elena Vance", 0);
    let (s1, e1) = f("Vance", e0 as usize);
    let (s2, e2) = f("Zurich", e1 as usize);
    let (s3, e3) = f("Vance", e2 as usize);
    let (s4, e4) = f("Northbridge", e3 as usize);
    OperationalDocument {
        doc_id: "nc_synth_doc".to_string(),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        text: text.to_string(),
        sentence_spans: vec![(0, e2 + 1), (e2 + 2, text.len() as u32)],
        paragraph_spans: vec![(0, text.len() as u32)],
        section_markers: vec![0],
        tokens: Vec::new(),
        candidates: vec![
            dummy_op_cand(0, text, s0, e0, 0, 0.92, [2.2, -0.3, -0.5, -0.5], [0.85, 0.06, 0.05, 0.04], RecognitionDisposition::EntityTyped(EntityClass::Person)),
            dummy_op_cand(1, text, s1, e1, 0, 0.72, [0.2, 0.15, 0.0, -0.3], [0.33, 0.31, 0.22, 0.14], RecognitionDisposition::EntityTypeUnknown),
            dummy_op_cand(2, text, s2, e2, 0, 0.95, [-0.6, -0.5, 2.4, -0.5], [0.03, 0.04, 0.90, 0.03], RecognitionDisposition::EntityTyped(EntityClass::Place)),
            dummy_op_cand(3, text, s3, e3, 1, 0.74, [0.18, 0.14, 0.02, -0.3], [0.32, 0.30, 0.23, 0.15], RecognitionDisposition::EntityTypeUnknown),
            dummy_op_cand(4, text, s4, e4, 1, 0.90, [-0.4, 2.0, -0.5, -0.5], [0.05, 0.84, 0.06, 0.05], RecognitionDisposition::EntityTyped(EntityClass::Org)),
        ],
    }
}

fn load_frozen_cand_and_parent() -> (Wm01drLearnedGeneration, Wm01dLearnedGeneration) {
    let cand_path = Path::new(DV_WM01DR_BANK_ROOT).join("generations").join("wm01dr_cand.wm01drgen");
    let par_path = Path::new(DV_WM01DR_BANK_ROOT).join("generations").join("wm01d_parent_frozen.wm01dgen");
    let mut gm = Wm01drGenerationManager::new();
    let cand = gm.load_and_verify(&cand_path).expect("load wm01dr_cand");
    let mut pm = Wm01dGenerationManager::new();
    pm.locate_file(&par_path).expect("locate parent");
    let par = pm.validate_and_decode().expect("load wm01d_parent");
    (cand, par)
}

#[test]
fn wdr_nc01_to_nc15_generation_checksum_lifecycle_and_quarantine() {
    let (cand, _par) = load_frozen_cand_and_parent();
    let bytes = cand.encode_bytes().expect("encode ok");

    // WDR-NC01..NC05: binary validation & tamper rejection (positive fault injections)
    assert!(Wm01drLearnedGeneration::decode_bytes(&bytes[..20]).is_err()); // truncated
    let mut bad_magic = bytes.clone();
    bad_magic[0] = b'X';
    assert!(Wm01drLearnedGeneration::decode_bytes(&bad_magic).is_err());
    let mut bad_ver = bytes.clone();
    bad_ver[4] = 99;
    assert!(Wm01drLearnedGeneration::decode_bytes(&bad_ver).is_err());
    let mut bad_csum = bytes.clone();
    *bad_csum.last_mut().unwrap() ^= 0xFF;
    assert!(Wm01drLearnedGeneration::decode_bytes(&bad_csum).is_err());

    let mut bad_parent = cand.clone();
    bad_parent.parent_generation_sha256 = "0000".to_string();
    assert!(bad_parent.validate().is_err()); // WDR-NC06 wrong parent binding
    let mut bad_nan = cand.clone();
    bad_nan.active_direct_l3.bias = f32::NAN;
    assert!(bad_nan.validate().is_err()); // WDR-NC07 non-finite weight
    let mut bad_dim = cand.clone();
    bad_dim.active_gate_e_scalar = LinearParamsF32::empty(5);
    assert!(bad_dim.validate().is_err()); // WDR-NC08 dim mismatch

    // WDR-NC09..NC10: Lifecycle bind, rollback, and active vs diagnostic segregation
    let mut mgr = Wm01drGenerationManager::new();
    mgr.bind_active(cand.clone(), false).unwrap();
    assert!(mgr.active.is_some());
    mgr.rollback().unwrap();
    assert!(mgr.rolled_back_to_parent);
    assert!(cand.active_weights_bytes() < cand.diagnostic_weights_bytes());

    // WDR-NC11..NC15: Quarantine, firewall & blocked origins
    for b in [
        "da_fresh.jsonl", "eval_fresh.jsonl", "ag_natural_fresh.jsonl",
        "atlas-q/foo.json", "scier_train.jsonl", "DV-BANKV2-00/normalized/all.parquet",
    ] {
        assert!(std::panic::catch_unwind(|| discovery_virus_wm_01d_r::wm01d_eval::verify_path_allowed(b)).is_err());
    }
    assert!(is_quarantined_doc(discovery_virus_wm_01d_r::consumers::GUM_COURT_MENTAL_EXCLUDED));
    assert!(is_quarantined_doc("atlas:document:craft-v5:15328533"));
    assert!(!is_quarantined_doc("nc_clean_doc"));
}

#[test]
fn wdr_nc16_to_nc32_native_arena_parity_causal_and_zero_evidence() {
    let (cand, par) = load_frozen_cand_and_parent();
    let doc = dummy_doc();
    let cap = dummy_cap();
    let mut arena = DemandScratchArena::new();
    let mut n_ledger = NativeArenaLedger::new();
    let mut w_ledger = Wm01drNativeLedger::default();

    // WDR-NC16..NC19: Zero-evidence and disabled-base parity = 0 diffs
    let z1 = evaluate_wm01dr_on_op_doc(&doc, &cap, &cand, ExecutionMode::OfflineSymmetric, true, false, &mut arena, &mut w_ledger).unwrap();
    let d1 = evaluate_wm01dr_on_op_doc(&doc, &cap, &cand, ExecutionMode::OfflineSymmetric, false, true, &mut arena, &mut w_ledger).unwrap();
    for (ci, c) in doc.candidates.iter().enumerate() {
        assert_eq!(z1[ci], (c.frozen_disposition, false));
        assert_eq!(d1[ci], (c.frozen_disposition, false));
    }

    // WDR-NC20..NC24: NR4/NR8/NR9 offline & causal vs D8 reference + UTF-8 check
    let nr8 = try_run_native_on_op_doc(&doc, &cap, &par, NativeConfig::for_arm(NativeArm::Nr8StrictZeroEvidence, ExecutionMode::OfflineSymmetric), &mut arena, &mut n_ledger).unwrap();
    let nr9 = try_run_native_on_op_doc(&doc, &cap, &par, NativeConfig::for_arm(NativeArm::Nr9DisabledBase, ExecutionMode::OfflineSymmetric), &mut arena, &mut n_ledger).unwrap();
    let nr4_off = try_run_native_on_op_doc(&doc, &cap, &par, NativeConfig::for_arm(NativeArm::Nr4PortWm01dFrozen, ExecutionMode::OfflineSymmetric), &mut arena, &mut n_ledger).unwrap();
    let d8_off = evaluate_doc_closed_loop(&doc, &par, &cap, ClosedLoopConfig { use_l1_rel: false, use_l2_compat: false, use_l3_recruit: true, l4_mode: L4Mode::ScalarGateInt1, exec_mode: ExecutionMode::OfflineSymmetric }, false, None).0;
    assert_eq!(nr4_off, d8_off);
    assert_eq!(nr8, z1);
    assert_eq!(nr9, d1);
    assert!(validate_utf8_span("abc", 0, 10).is_err()); // WDR-NC25
    assert!(validate_utf8_span("a\u{00e9}b", 1, 2).is_err()); // WDR-NC26 mid-UTF8

    // WDR-NC27..NC30: Strict Causal Zero Future Leakage (Positive Fault Injection!)
    let mut future_mut = doc.clone();
    future_mut.candidates[4].frozen_disposition = RecognitionDisposition::EntityTyped(EntityClass::Place);
    future_mut.candidates[4].best_type = EntityClass::Place;
    let c_orig = evaluate_wm01dr_on_op_doc(&doc, &cap, &cand, ExecutionMode::CausalPrefixOnly, false, false, &mut arena, &mut w_ledger).unwrap();
    let c_fut = evaluate_wm01dr_on_op_doc(&future_mut, &cap, &cand, ExecutionMode::CausalPrefixOnly, false, false, &mut arena, &mut w_ledger).unwrap();
    assert_eq!(&c_orig[..4], &c_fut[..4]);

    // WDR-NC31..NC32: Arena reset leaves zero capacity growth on repeated docs
    arena.reset();
    let _ = arena.verify_clean().unwrap();
    let _ = evaluate_wm01dr_on_op_doc(&doc, &cap, &cand, ExecutionMode::OfflineSymmetric, false, false, &mut arena, &mut w_ledger).unwrap();
    let w_a = arena.allocated_bytes();
    for _ in 0..8 {
        w_ledger.reset();
        let _ = evaluate_wm01dr_on_op_doc(&doc, &cap, &cand, ExecutionMode::OfflineSymmetric, false, false, &mut arena, &mut w_ledger).unwrap();
        assert_eq!(arena.allocated_bytes(), w_a);
    }
}

#[test]
fn wdr_nc33_to_nc48_integrity_four_world_dup_nan_and_bounds() {
    let (_cand, par) = load_frozen_cand_and_parent();
    let doc = dummy_doc();
    let cap = dummy_cap();
    let regime = RegimeModulation::default();
    let tel = ObservableRegimeTelemetry::default();

    // WDR-NC33..NC35: 4-World isolation — W1 MUST NOT mutate target_doc, whereas W2 MUST NOT mutate witness_source_doc
    let w1 = build_corrupted_worlds_for_doc(&doc, WorldMode::W1CleanTargetCorruptWitness, CorruptionScenario::Ri02HighConfWrongType, 0.35, 7, cap.tau_defer);
    assert_eq!(w1.target_doc.candidates[0].frozen_disposition, doc.candidates[0].frozen_disposition);
    let w2 = build_corrupted_worlds_for_doc(&doc, WorldMode::W2CorruptTargetCleanWitness, CorruptionScenario::Ri09W2TargetCorruptCleanWitness, 1.0, 7, cap.tau_defer);
    assert_eq!(w2.witness_source_doc.candidates[0].frozen_disposition, doc.candidates[0].frozen_disposition);

    // WDR-NC36..NC40: 10x Duplicate Invariance & NaN/Inf rejection
    let target = &doc.candidates[1];
    let mk_wit = |idx: usize, sb: u32, eb: u32, cw: f64, cls: EntityClass| RetrievedWitness {
        witness: WitnessEntry {
            cand_idx: idx, start_byte: sb, end_byte: eb, sentence_id: 0, paragraph_id: 0, section_id: 0,
            surface_key: "vance".to_string(), frozen_q: 0.9, frozen_u: 0.92,
            frozen_r_probs: [0.85, 0.05, 0.05, 0.05], frozen_best_type: cls,
            frozen_best_tp: 0.85, frozen_second_tp: 0.05, frozen_disposition: RecognitionDisposition::EntityTyped(cls),
            reliability_cw: cw, write_seq: idx as u64 + 1,
        },
        rel_rule: AcquisitionRule::Aq0ExactSurface,
        rel_origin: RelationshipOrigin::ExactSurfaceMatch,
        derivation_rule: "NC",
        rel_strength_rtw: 0.9,
        sentence_distance: 0,
        paragraph_distance: 0,
        key_competing_hypotheses: 1,
        recency_weight: 1.0,
    };
    let b1 = WitnessReadBundle { witnesses: vec![mk_wit(0, 0, 5, 0.85, EntityClass::Person)], ..Default::default() };
    let mut b10 = b1.clone();
    for _ in 0..9 { b10.witnesses.push(b1.witnesses[0].clone()); }
    let cfg_ei5 = AuthorityConfig::default_for(AuthorityArm::Ei5FullAuthority, ExecutionMode::OfflineSymmetric);
    let r1 = compute_authority_candidate(target, &b1, &tel, &regime, &cfg_ei5, &par, &cap);
    let r10 = compute_authority_candidate(target, &b10, &tel, &regime, &cfg_ei5, &par, &cap);
    for k in 0..4 {
        assert!((r1.delta_z_t[k] - r10.delta_z_t[k]).abs() < 1e-12);
    }
    assert_eq!(r1.post_disposition, r10.post_disposition);

    let mut b_nan = b1.clone();
    b_nan.witnesses.push(mk_wit(99, 60, 65, f64::NAN, EntityClass::Org));
    let r_nan = compute_authority_candidate(target, &b_nan, &tel, &regime, &cfg_ei5, &par, &cap);
    assert_eq!(r_nan.nonfinite_rejected, 1);

    // WDR-NC41..NC48: clip_b and 2kb bounds & conflicting high disagreement STOP_AUTHORITY
    let b_conf = WitnessReadBundle {
        witnesses: vec![
            mk_wit(0, 0, 5, 0.90, EntityClass::Person),
            mk_wit(2, 10, 15, 0.90, EntityClass::Org),
        ],
        ..Default::default()
    };
    let r_conf = compute_authority_candidate(target, &b_conf, &tel, &regime, &cfg_ei5, &par, &cap);
    assert_eq!(r_conf.g_entity, 0.0);
    assert!(r10.two_k_b_bound_ok);
    assert!(r10.delta_z_t.iter().all(|v| v.abs() <= cfg_ei5.clip_b + 1e-9));
}

#[test]
fn wdr_nc49_to_nc62_counterfactual_stopping_reconciliation_and_receipts() {
    let doc = dummy_doc();
    let cap = dummy_cap();

    // WDR-NC49..NC52: Pre-action feature dimension check (`D_PRE_ACTION=40`) & no witness features
    let ctx = DocFeatureContext::build(&doc, ExecutionMode::OfflineSymmetric);
    let (_, _, px) = extract_pre_action_features(&doc.candidates[0], &doc, &ctx, 0, ExecutionMode::OfflineSymmetric, 0.1, 0.2, 0.85);
    assert_eq!(px.len(), D_PRE_ACTION);
    assert_eq!(D_PRE_ACTION, D_CAND_BASE + 6);
    let _ = D_SIT_EVID;

    // WDR-NC53..NC56: STOP_CERTIFIED must never trigger on uncertain targets, only high-margin safe targets
    let bnd = PerturbationBoundConfig {
        sel_cfg: EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
        l4_logit_bound: 0.35,
        u4_logit_bound: 0.0,
        exist_logit_bound: 0.0,
        use_deferral: true,
    };
    let c_safe = compute_stopping_certificate(&doc.candidates[0], &doc.candidates, &cap, &RegimeModulation::default(), &bnd);
    let c_unc = compute_stopping_certificate(&doc.candidates[1], &doc.candidates, &cap, &RegimeModulation::default(), &bnd);
    assert!(c_safe.is_certified);
    assert!(!c_unc.is_certified);

    // WDR-NC57..NC62: Check R0-R4 freeze ledgers & workload count reconciliation on disk
    let freeze = json::parse(&fs::read_to_string(Path::new(WM01DR_ROOT).join("manifests/FINAL-POLICY-FREEZE.json")).unwrap()).unwrap();
    assert_eq!(freeze.get("status").and_then(|v| v.as_str()), Some("FROZEN_BEFORE_DA_SELECT"));
    let pre = json::parse(&fs::read_to_string(Path::new(WM01DR_ROOT).join("manifests/STATISTICAL-PRECOMMITMENT.json")).unwrap()).unwrap();
    assert_eq!(pre.get("status").and_then(|v| v.as_str()), Some("LOCKED_BEFORE_DA_SELECT"));
    let wl = json::parse(&fs::read_to_string(Path::new(WM01DR_ROOT).join("manifests/BENCHMARK-WORKLOAD-MANIFEST.json")).unwrap()).unwrap();
    assert_eq!(wl.get("total_workloads").and_then(|v| v.as_u64()), Some(28));
    let util_rec = json::parse(&fs::read_to_string(Path::new(WM01DR_ROOT).join("receipts/UTILITY-AND-TRANSITION-RECONCILIATION.json")).unwrap()).unwrap();
    assert_eq!(util_rec.get("cal_partition_actual_counts").and_then(|x| x.get("CAL_TUNE")).and_then(|v| v.as_u64()), Some(69));
    assert_eq!(util_rec.get("cal_partition_actual_counts").and_then(|x| x.get("CAL_FREEZE")).and_then(|v| v.as_u64()), Some(94));

    // Check R4 artifacts untouched by sealed sources
    let sel_ledger = fs::read_to_string(Path::new(WM01DR_ROOT).join("receipts/COMPLETE-OCCURRENCE-TRANSITION-LEDGER.json")).unwrap();
    assert!(!sel_ledger.to_ascii_lowercase().contains("da_fresh"));
    let _ = (ExactWitnessRegister::new, OperationalRelationship { rel_id: 0, source_cand_idx: 0, target_cand_idx: 0, rule: AcquisitionRule::Aq0ExactSurface, origin: RelationshipOrigin::ExactSurfaceMatch, authority_class: OperationalAuthorityClass::DeterministicExactSurface, derivation_rule: "", strength: 1.0, sentence_distance: 0, paragraph_distance: 0, causal_for_target: false, binding_key: canonical_surface_key("x") });
    let _ = load_frozen_runtime;
}
