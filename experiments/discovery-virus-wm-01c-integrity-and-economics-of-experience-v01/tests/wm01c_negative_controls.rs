//! DV-WM-01C Stage C7 Integration Test Suite (`wm01c_negative_controls`).
//!
//! Exercises core operational invariants across `WC-NC01..WC-NC46` directly against
//! the integrated `discovery-virus-wm-01c` library, pinned `DVRVGEN2`, and real
//! synthetic/natural operational inputs.

use std::fs;
use std::path::Path;

use discovery_virus_wm_01c::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01c::acquisition::{
    acquire_witness_relationships_fast, canonical_surface_key, AcquisitionConfig, AcquisitionRule,
    OperationalCandidate, OperationalDocument, RelationshipOrigin,
};
use discovery_virus_wm_01c::attention::{
    execute_attention_controller, run_wc_nc38_controlled_suite, AttentionControllerConfig,
    PrefixRegimeAccumulator, RegimeGateCell,
};
use discovery_virus_wm_01c::consumers::{
    ConsumerQuarantinePolicy, PermittedConsumerPartition, Wm01aConsumer,
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01c::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01c::demand_driven::{
    borrow_from_operational_doc, checked_u32, execute_demand_prepared,
    extract_borrowed_from_engine, run_demand_on_text, validate_utf8_span,
    AttentionExpenditureLedger, CapPolicy, DemandConfig, DemandError, DemandScratchArena,
    RawSpanCountsSource, StoppingConfig, SurfaceInterner, WitnessHandle,
};
use discovery_virus_wm_01c::eligibility::{EligibilityConfig, SelectivePolicy};
use discovery_virus_wm_01c::exact_register::{
    EvictionPolicy, ExactWitnessRegister, ExecutionMode, ReadCardinality, RegisterComparator,
    RegisterConfig, RetainedCapacity, WitnessReadBundle,
};
use discovery_virus_wm_01c::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01c::head_abi::{ComposedCapsule, HeadSpecificUniverse};
use discovery_virus_wm_01c::integrity::{
    classify_span_geometry, compute_candidate_delta_with_provenance,
    execute_document_with_integrity, make_retrieved_witness, register_state_sha256,
    CandidateHypothesis, EvidenceDependencyGraph, PhysicalMention, ProvenanceTag,
    ScopeCoordinate, ScopeRetentionPolicy, SpanGeometryRelation,
};
use discovery_virus_wm_01c::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01c::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01c::lifecycle::{
    build_operational_document_from_frozen, execute_document_lifecycle_fast, LifecycleViolation,
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01c::recognition::{ExactFrontendWorkspace, ExactRecognitionEngine};
use discovery_virus_wm_01c::regime::{observe_document_regime, RegimeModulation, RegimePolicy};
use discovery_virus_wm_01c::sha256;
use discovery_virus_wm_01c::token::{tokenize, Vocab};
use discovery_virus_wm_01c::DVRVGEN2_FROZEN_BIN_PATH;

struct TestRuntime {
    sys: RidgeSystem,
    univ: HeadSpecificUniverse,
    cap: ComposedCapsule,
    tables_e3: KernelTables,
    tables_e2: KernelTables,
}

fn load_runtime() -> TestRuntime {
    let bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH).expect("read DVRVGEN2");
    assert_eq!(bytes.len(), 877_755, "DVRVGEN2 exact byte length");
    assert_eq!(
        sha256::digest_hex(&bytes),
        PINNED_DVRVGEN2_SHA256,
        "DVRVGEN2 exact SHA-256"
    );
    let gen = PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes).expect("decode DVRVGEN2");
    let (univ, cap) = gen.to_dv7_universe_and_capsule();
    let tables_e3 = KernelTables::build(&univ, LookupBackend::DenseHybrid);
    let tables_e2 = KernelTables::build(&univ, LookupBackend::PerNamespaceOpenAddr);
    let pop = generate_population(101);
    let sys = RidgeSystem::build(&pop, SeedBudget::S32);
    TestRuntime {
        sys,
        univ,
        cap,
        tables_e3,
        tables_e2,
    }
}

fn mk_cand(
    idx: usize,
    sb: u32,
    eb: u32,
    sent: u32,
    sec: u32,
    surf: &str,
    q: f64,
    disp: RecognitionDisposition,
    best_type: EntityClass,
    tp: f64,
    second_tp: f64,
) -> OperationalCandidate {
    let mut r_probs = [(1.0 - tp - second_tp).max(0.01) / 2.0; 4];
    r_probs[best_type.index()] = tp;
    r_probs[(best_type.index() + 1) % 4] = second_tp;
    let mut z_t = [0.0f64; 4];
    for k in 0..4 {
        z_t[k] = r_probs[k].max(1e-6).ln();
    }
    OperationalCandidate {
        cand_idx: idx,
        start_byte: sb,
        end_byte: eb,
        tok_start: idx as u32 * 4,
        tok_end: idx as u32 * 4 + surf.split_whitespace().count().max(1) as u32,
        sentence_id: sent,
        paragraph_id: sec,
        section_id: sec,
        surface: surf.to_string(),
        p6_origin_mask: 1,
        p6_pattern_id: 0,
        z_e: 1.5,
        q,
        z_t,
        r_probs,
        z_u: 2.5,
        u: 0.92,
        best_type,
        best_type_prob: tp,
        second_type_prob: second_tp,
        admitted_pre_bc1: true,
        bc1_suppressed: false,
        admitted_post_bc1: true,
        frozen_disposition: disp,
        feature_digest_u64: idx as u64 + 1,
        base_feat_count: 8,
        rf3_feat_count: 1,
        rf1_feat_count: 1,
    }
}

fn build_cap48_fixture(m_count: usize, case_variant: bool) -> OperationalDocument {
    let mut text = String::new();
    let mut sentence_spans = Vec::new();
    let mut candidates = Vec::new();
    for i in 0..m_count {
        let s_start = text.len() as u32;
        let surf = if case_variant && i == m_count - 1 {
            "MERIDIAN"
        } else {
            "Meridian"
        };
        text.push_str(surf);
        let sb = s_start;
        let eb = text.len() as u32;
        text.push_str(" met a delegate. ");
        let s_end = text.len() as u32;
        sentence_spans.push((s_start, s_end));
        let c = if i == 0 {
            mk_cand(
                i,
                sb,
                eb,
                i as u32,
                0,
                surf,
                0.70,
                RecognitionDisposition::EntityTypeUnknown,
                EntityClass::Person,
                0.34,
                0.33,
            )
        } else if i <= 6 {
            mk_cand(
                i,
                sb,
                eb,
                i as u32,
                0,
                surf,
                0.96,
                RecognitionDisposition::EntityTyped(EntityClass::Person),
                EntityClass::Person,
                0.44,
                0.36,
            )
        } else if i == m_count - 1 {
            mk_cand(
                i,
                sb,
                eb,
                i as u32,
                0,
                surf,
                0.50,
                RecognitionDisposition::EntityTyped(EntityClass::Place),
                EntityClass::Place,
                0.96,
                0.01,
            )
        } else {
            mk_cand(
                i,
                sb,
                eb,
                i as u32,
                0,
                surf,
                0.55 + (i as f64) * 0.0005,
                RecognitionDisposition::EntityTyped(EntityClass::Person),
                EntityClass::Person,
                0.45,
                0.35,
            )
        };
        candidates.push(c);
    }
    let (tokens, _) = tokenize(&text, &mut Vocab::from_tokens(std::iter::empty::<String>()));
    OperationalDocument {
        doc_id: format!("SYN_CAP48_{m_count}"),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        paragraph_spans: vec![(0, text.len() as u32)],
        section_markers: vec![0],
        sentence_spans,
        text,
        tokens,
        candidates,
    }
}

fn build_cap576_aq2b_fixture(n_acro: usize, n_full: usize) -> OperationalDocument {
    let mut text = String::new();
    let mut sentence_spans = Vec::new();
    let mut candidates = Vec::new();
    let mut idx = 0usize;
    for a in 0..n_acro {
        let s_start = text.len() as u32;
        let surf = "UN";
        text.push_str(surf);
        let sb = s_start;
        let eb = text.len() as u32;
        text.push_str(" convened today. ");
        let s_end = text.len() as u32;
        sentence_spans.push((s_start, s_end));
        let c = if a == 0 {
            mk_cand(
                idx,
                sb,
                eb,
                idx as u32,
                0,
                surf,
                0.70,
                RecognitionDisposition::EntityTypeUnknown,
                EntityClass::Person,
                0.34,
                0.33,
            )
        } else {
            mk_cand(
                idx,
                sb,
                eb,
                idx as u32,
                0,
                surf,
                0.52,
                RecognitionDisposition::EntityTypeUnknown,
                EntityClass::Person,
                0.35,
                0.32,
            )
        };
        candidates.push(c);
        idx += 1;
    }
    for f in 0..n_full {
        let s_start = text.len() as u32;
        let surf = "United Nations";
        text.push_str(surf);
        let sb = s_start;
        let eb = text.len() as u32;
        text.push_str(" released a report. ");
        let s_end = text.len() as u32;
        sentence_spans.push((s_start, s_end));
        let c = if f == n_full - 1 {
            mk_cand(
                idx,
                sb,
                eb,
                idx as u32,
                0,
                surf,
                0.55,
                RecognitionDisposition::EntityTyped(EntityClass::Org),
                EntityClass::Org,
                0.96,
                0.01,
            )
        } else {
            mk_cand(
                idx,
                sb,
                eb,
                idx as u32,
                0,
                surf,
                0.95,
                RecognitionDisposition::EntityTyped(EntityClass::Place),
                EntityClass::Place,
                0.44,
                0.36,
            )
        };
        candidates.push(c);
        idx += 1;
    }
    let (tokens, _) = tokenize(&text, &mut Vocab::from_tokens(std::iter::empty::<String>()));
    OperationalDocument {
        doc_id: format!("SYN_CAP576_{n_acro}x{n_full}"),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        paragraph_spans: vec![(0, text.len() as u32)],
        section_markers: vec![0],
        sentence_spans,
        text,
        tokens,
        candidates,
    }
}

#[test]
fn wc_nc01_nc09_nc10_frozen_gen_e2_e3_and_zero_copy_parity() {
    let rt = load_runtime();
    let sample = "European Organization for Nuclear Research (CERN) announced new detector results in Geneva. \
                  Later, CERN confirmed that Dr. Maria Rossi and Rossi joined the Geneva institute. \
                  New York Times reported from New York on Friday.";

    let mut fe = ExactFrontendWorkspace::new();
    let mut cache = SharedDocBaseUnaryCache::new();
    let doc_e3 = build_operational_document_from_frozen(
        "SYN_PARITY".to_string(),
        PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        PINNED_DVRVGEN2_SHA256.to_string(),
        sample.to_string(),
        vec![],
        vec![],
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut fe,
        &mut cache,
    );
    let doc_e2 = build_operational_document_from_frozen(
        "SYN_PARITY".to_string(),
        PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        PINNED_DVRVGEN2_SHA256.to_string(),
        sample.to_string(),
        vec![],
        vec![],
        &rt.sys,
        &rt.cap,
        &rt.tables_e2,
        true,
        &mut fe,
        &mut cache,
    );

    // WC-NC01: RV_E2 == RV_E3 bit-exact
    assert_eq!(doc_e2.candidates.len(), doc_e3.candidates.len());
    for (c2, c3) in doc_e2.candidates.iter().zip(doc_e3.candidates.iter()) {
        assert_eq!(c2.frozen_disposition, c3.frozen_disposition);
        assert!((c2.q - c3.q).abs() < 1e-12);
        assert!((c2.best_type_prob - c3.best_type_prob).abs() < 1e-12);
    }

    // WC-NC09 & WC-NC10: Zero-copy engine DD3_CAP3_AT1_AT2 == Phase B DR7_SP7_RG3 (Offline & Causal)
    let mut engine = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let mut arena = DemandScratchArena::new();
    for mode in [ExecutionMode::OfflineSymmetric, ExecutionMode::CausalPrefixOnly] {
        let reg_cfg = RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
        let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
        let ref_out = execute_document_lifecycle_fast(
            &doc_e3,
            &rt.cap,
            true,
            reg_cfg,
            sel_cfg,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .expect("Phase B ref lifecycle");

        let dd_cfg = DemandConfig::dd3_cap3_exact(mode);
        let mut ledger = AttentionExpenditureLedger::default();
        let (zc_decs, _) = run_demand_on_text(
            "SYN_PARITY",
            sample,
            &rt.sys,
            &rt.cap,
            &mut engine,
            true,
            &dd_cfg,
            &mut arena,
            &mut ledger,
        )
        .expect("zero-copy demand");

        let zc_map: std::collections::BTreeMap<usize, _> = zc_decs
            .iter()
            .map(|d| (d.cand_idx as usize, *d))
            .collect();
        for rc in &ref_out.post_candidates {
            if let Some(d) = zc_map.get(&rc.cand_idx) {
                assert_eq!(d.post_disposition, rc.post_disposition);
                assert!((d.post_best_tp - rc.post_best_tp).abs() <= 1e-11);
            } else {
                assert_eq!(rc.post_disposition, rc.frozen_disposition);
                assert_eq!(rc.delta.g_entity, 0.0);
            }
        }
    }
}

#[test]
fn wc_nc04_quarantine_authority_rejects_tainted_docs() {
    let consumer = Wm01aConsumer::default();
    for &id in &DV2_COMP_FRESH_TAINTED_DA_SELECT_4 {
        assert!(
            consumer.validate_doc_authority(id, "craft-v5", "DA-SELECT").is_err(),
            "tainted CRAFT doc {id} must be rejected"
        );
    }
    for &id in &LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14 {
        assert!(
            consumer.validate_doc_authority(id, "gum", "DA-REG").is_err(),
            "LA02 fresh-exposed doc {id} must be rejected"
        );
    }
    assert!(
        consumer
            .validate_doc_authority(GUM_COURT_MENTAL_EXCLUDED, "gum", "DA-REG")
            .is_err(),
        "GUM_court_mental must be rejected"
    );
    let _ = (ConsumerQuarantinePolicy::StrictCrossBankComponentQuarantine, PermittedConsumerPartition::DaReg);
}

#[test]
fn wc_nc07_nc08_cap48_and_cap576_boundary_semantics() {
    let rt = load_runtime();
    let mut arena = DemandScratchArena::new();

    // Cap-48 boundaries: <= 48 identical, > 48 diverges deterministically
    for m in [47usize, 48, 49, 64] {
        let doc = build_cap48_fixture(m, false);
        let mut cfg_cap0 = DemandConfig::dd3_cap2_uncapped(ExecutionMode::OfflineSymmetric);
        cfg_cap0.stopping = StoppingConfig::NONE;
        let mut cfg_cap1 = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
        cfg_cap1.stopping = StoppingConfig::NONE;

        let mut l0 = AttentionExpenditureLedger::default();
        let ws0 = borrow_from_operational_doc(&doc, &mut arena).unwrap();
        execute_demand_prepared(
            &ws0,
            &rt.cap,
            true,
            &cfg_cap0,
            RawSpanCountsSource::None,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l0,
        )
        .unwrap();
        let d0 = arena.decisions.clone();
        arena.reset();

        let mut l1 = AttentionExpenditureLedger::default();
        let ws1 = borrow_from_operational_doc(&doc, &mut arena).unwrap();
        execute_demand_prepared(
            &ws1,
            &rt.cap,
            true,
            &cfg_cap1,
            RawSpanCountsSource::OperationalCandidates(&doc.candidates),
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l1,
        )
        .unwrap();
        let d1 = arena.decisions.clone();
        arena.reset();

        let diffs = d0
            .iter()
            .zip(d1.iter())
            .filter(|(a, b)| a.post_disposition != b.post_disposition || (a.g_entity - b.g_entity).abs() > 1e-11)
            .count();
        if m <= 48 {
            assert_eq!(diffs, 0, "M={m} <= 48 must have 0 diffs");
        } else {
            assert!(diffs > 0, "M={m} > 48 must show deterministic cap-48 pruning divergence");
        }
    }

    // Cap-576 boundaries: 575 & 576 identical, 598 & 600 diverge
    for (a, b) in [(23usize, 25usize), (24, 24), (23, 26), (24, 25)] {
        let doc = build_cap576_aq2b_fixture(a, b);
        let prod = a * b;
        let mut cfg_cap0 = DemandConfig::dd3_cap2_uncapped(ExecutionMode::OfflineSymmetric);
        cfg_cap0.stopping = StoppingConfig::NONE;
        let mut cfg_cap1 = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
        cfg_cap1.stopping = StoppingConfig::NONE;

        let mut l0 = AttentionExpenditureLedger::default();
        let ws0 = borrow_from_operational_doc(&doc, &mut arena).unwrap();
        execute_demand_prepared(
            &ws0,
            &rt.cap,
            true,
            &cfg_cap0,
            RawSpanCountsSource::None,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l0,
        )
        .unwrap();
        let d0 = arena.decisions.clone();
        arena.reset();

        let mut l1 = AttentionExpenditureLedger::default();
        let ws1 = borrow_from_operational_doc(&doc, &mut arena).unwrap();
        execute_demand_prepared(
            &ws1,
            &rt.cap,
            true,
            &cfg_cap1,
            RawSpanCountsSource::OperationalCandidates(&doc.candidates),
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l1,
        )
        .unwrap();
        let d1 = arena.decisions.clone();
        arena.reset();

        let diffs = d0
            .iter()
            .zip(d1.iter())
            .filter(|(x, y)| x.post_disposition != y.post_disposition || (x.g_entity - y.g_entity).abs() > 1e-11)
            .count();
        if prod <= 576 {
            assert_eq!(diffs, 0, "prod={prod} <= 576 must have 0 diffs");
        } else {
            assert!(diffs > 0, "prod={prod} > 576 must show deterministic cap-576 divergence");
        }
    }
}

#[test]
fn wc_nc13_nc14_nc15_unicode_overflow_and_interner_collisions() {
    let rt = load_runtime();
    let text = "José García visited München — “London” 🚀 and 東京 with François Müller. \
                Later, José García met François Müller in München again.";

    // Valid UTF-8 boundary check & interior-byte rejection
    let rocket_pos = text.find('🚀').unwrap() as u32;
    assert!(validate_utf8_span(text, rocket_pos + 1, rocket_pos + 4).is_err());
    assert!(validate_utf8_span(text, 0, 5).is_ok());

    let mut engine = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let mut arena = DemandScratchArena::new();
    let mut ledger = AttentionExpenditureLedger::default();
    let cfg = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let (zc_decs, _) = run_demand_on_text(
        "SYN_UNICODE",
        text,
        &rt.sys,
        &rt.cap,
        &mut engine,
        true,
        &cfg,
        &mut arena,
        &mut ledger,
    )
    .expect("unicode zero-copy run");
    for d in &zc_decs {
        assert!(text.is_char_boundary(d.start_byte as usize));
        assert!(text.is_char_boundary(d.end_byte as usize));
    }

    let mut fe = ExactFrontendWorkspace::new();
    let mut cache = SharedDocBaseUnaryCache::new();
    let op_doc = build_operational_document_from_frozen(
        "SYN_UNICODE".to_string(),
        PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        PINNED_DVRVGEN2_SHA256.to_string(),
        text.to_string(),
        vec![],
        vec![],
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut fe,
        &mut cache,
    );
    let ref_out = execute_document_lifecycle_fast(
        &op_doc,
        &rt.cap,
        true,
        RegisterConfig::for_comparator(
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::OfflineSymmetric,
        ),
        EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
        RegimePolicy::Rg3ContinuousRegimeModulated,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    let zc_map: std::collections::BTreeMap<usize, _> = zc_decs
        .iter()
        .map(|d| (d.cand_idx as usize, *d))
        .collect();
    for rc in &ref_out.post_candidates {
        if let Some(d) = zc_map.get(&rc.cand_idx) {
            assert_eq!(d.post_disposition, rc.post_disposition);
        } else {
            assert_eq!(rc.post_disposition, rc.frozen_disposition);
        }
    }

    // WC-NC14: Overflow protection
    assert!(WitnessHandle::try_from_usize(u32::MAX as usize).is_err());
    assert!(WitnessHandle::try_from_usize(usize::MAX).is_err());
    assert!(checked_u32("test_span", (u32::MAX as usize) + 1).is_err());
    assert!(checked_u32("test_span", usize::MAX).is_err());
    assert!(WitnessHandle::try_from_usize(0).is_ok());

    // WC-NC15: Interner exact byte-equality collision immunity
    let mut interner = SurfaceInterner::with_capacity(64, 4096);
    let mut ids = Vec::new();
    for i in 0..300 {
        let s = format!("Entity_Key_{i:04}");
        let id = interner.intern_str(&s).unwrap();
        ids.push((s, id));
    }
    let id_upper = interner.intern_str("Alpha").unwrap();
    let id_lower = interner.intern_str("alpha").unwrap();
    assert_ne!(id_upper, id_lower);
    for (s, id) in &ids {
        assert_eq!(interner.resolve(*id), s.as_str());
        assert_eq!(interner.lookup_str(s), Some(*id));
    }
}

#[test]
fn wc_nc19_nc20_nc21_nc22_strict_causal_invariance_and_suffix_isolation() {
    let rt = load_runtime();

    // Prefix P with target CERN at sent 0 (uncertain) and Meridian anchor + target
    let p_text = "CERN opened the lab. Meridian signed a treaty. Meridian attended the summit. ";
    let c0 = mk_cand(
        0,
        0,
        4,
        0,
        0,
        "CERN",
        0.70,
        RecognitionDisposition::EntityTypeUnknown,
        EntityClass::Person,
        0.35,
        0.33,
    );
    let c1 = mk_cand(
        1,
        21,
        29,
        1,
        0,
        "Meridian",
        0.92,
        RecognitionDisposition::EntityTyped(EntityClass::Org),
        EntityClass::Org,
        0.92,
        0.03,
    );
    let c2 = mk_cand(
        2,
        47,
        55,
        2,
        0,
        "Meridian",
        0.65,
        RecognitionDisposition::EntityTypeUnknown,
        EntityClass::Person,
        0.34,
        0.33,
    );

    let (toks_p, sents_p) = tokenize(p_text, &mut Vocab::from_tokens(std::iter::empty::<String>()));
    let doc_p = OperationalDocument {
        doc_id: "SYN_PREFIX_P".to_string(),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        text: p_text.to_string(),
        sentence_spans: sents_p,
        paragraph_spans: vec![(0, p_text.len() as u32)],
        section_markers: vec![0],
        tokens: toks_p,
        candidates: vec![c0.clone(), c1.clone(), c2.clone()],
    };

    // Build P || S with:
    // - Future alias expansion for CERN (WC-NC21)
    // - 55 repeated future mentions of Meridian (WC-NC22)
    // - High-OOO ALL-CAPS regime perturbation suffix (WC-NC20)
    let mut ps_text = p_text.to_string();
    let mut ps_cands = vec![c0, c1, c2];
    let alias_start = ps_text.len() as u32;
    ps_text.push_str("European Organization for Nuclear Research (CERN) is huge. ");
    let full_eb = alias_start + "European Organization for Nuclear Research".len() as u32;
    ps_cands.push(mk_cand(
        3,
        alias_start,
        full_eb,
        3,
        0,
        "European Organization for Nuclear Research",
        0.95,
        RecognitionDisposition::EntityTyped(EntityClass::Org),
        EntityClass::Org,
        0.95,
        0.02,
    ));
    for k in 0..55usize {
        let sb = ps_text.len() as u32;
        ps_text.push_str("Meridian");
        let eb = ps_text.len() as u32;
        ps_text.push_str(" ALLCAPS NOISE OOO REPORT. ");
        ps_cands.push(mk_cand(
            4 + k,
            sb,
            eb,
            4 + k as u32,
            0,
            "Meridian",
            0.94,
            RecognitionDisposition::EntityOutOfOntology,
            EntityClass::Person,
            0.40,
            0.35,
        ));
    }
    let (toks_ps, sents_ps) = tokenize(&ps_text, &mut Vocab::from_tokens(std::iter::empty::<String>()));
    let doc_ps = OperationalDocument {
        doc_id: "SYN_PREFIX_PS".to_string(),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        text: ps_text,
        sentence_spans: sents_ps,
        paragraph_spans: vec![(0, ps_cands.last().unwrap().end_byte + 28)],
        section_markers: vec![0],
        tokens: toks_ps,
        candidates: ps_cands,
    };

    // Global observe_document_regime DOES shift between P and P||S
    let global_p = observe_document_regime(&doc_p);
    let global_ps = observe_document_regime(&doc_ps);
    assert!(
        (global_p.pass1_ooo_fraction - global_ps.pass1_ooo_fraction).abs() > 0.1,
        "global regime must actually shift to prove perturbation is non-trivial"
    );

    // WC-NC20: PrefixRegimeAccumulator is strictly invariant across all prefix candidates
    let mut acc_p = PrefixRegimeAccumulator::new();
    let mut acc_ps = PrefixRegimeAccumulator::new();
    for i in 0..3 {
        acc_p.advance_tokens_to_byte(&doc_p, doc_p.candidates[i].start_byte);
        acc_ps.advance_tokens_to_byte(&doc_ps, doc_ps.candidates[i].start_byte);
        let tp = acc_p.current_telemetry();
        let tps = acc_ps.current_telemetry();
        assert_eq!(tp.cap_ratio.to_bits(), tps.cap_ratio.to_bits());
        assert_eq!(
            tp.pass1_ooo_fraction.to_bits(),
            tps.pass1_ooo_fraction.to_bits()
        );
        assert_eq!(tp.token_count, tps.token_count);
        acc_p.observe_past_candidate(&doc_p.candidates[i]);
        acc_ps.observe_past_candidate(&doc_ps.candidates[i]);
    }

    // WC-NC19/21/22: Strict causal DD3_CAP2 (UncappedCap0 + Rg0) produces 0 prefix diffs and 0 future alias reads
    let mut cfg_strict = DemandConfig::dd3_cap2_uncapped(ExecutionMode::CausalPrefixOnly);
    cfg_strict.regime_policy = RegimePolicy::Rg0Unconditioned;
    let mut arena = DemandScratchArena::new();
    let mut l_p = AttentionExpenditureLedger::default();
    let ws_p = borrow_from_operational_doc(&doc_p, &mut arena).unwrap();
    execute_demand_prepared(
        &ws_p,
        &rt.cap,
        true,
        &cfg_strict,
        RawSpanCountsSource::None,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
        &mut arena,
        &mut l_p,
    )
    .unwrap();
    let decs_p = arena.decisions.clone();
    arena.reset();

    let mut l_ps = AttentionExpenditureLedger::default();
    let ws_ps = borrow_from_operational_doc(&doc_ps, &mut arena).unwrap();
    execute_demand_prepared(
        &ws_ps,
        &rt.cap,
        true,
        &cfg_strict,
        RawSpanCountsSource::None,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
        &mut arena,
        &mut l_ps,
    )
    .unwrap();
    let decs_ps = arena.decisions.clone();
    arena.reset();

    for i in 0..3 {
        assert_eq!(decs_p[i].post_disposition, decs_ps[i].post_disposition);
        assert_eq!(decs_p[i].g_entity.to_bits(), decs_ps[i].g_entity.to_bits());
        assert_eq!(decs_p[i].witness_count_read, decs_ps[i].witness_count_read);
    }
    // WC-NC21: CERN at index 0 MUST have 0 witnesses read in causal mode despite future expansion!
    assert_eq!(decs_ps[0].witness_count_read, 0);
}

#[test]
fn wc_nc24_nc25_nc26_cross_class_overlap_vs_nested_vs_duplicate() {
    let mk_hyp = |local: usize,
                  cand: usize,
                  sb: u32,
                  eb: u32,
                  surf: &str,
                  cls: EntityClass|
     -> CandidateHypothesis {
        CandidateHypothesis {
            local_idx: local,
            cand_idx: cand,
            mention: PhysicalMention {
                start_byte: sb,
                end_byte: eb,
                surface_key: canonical_surface_key(surf),
                surface_raw: surf.to_string(),
                scope: ScopeCoordinate {
                    sentence_id: 0,
                    paragraph_id: 0,
                    section_id: 0,
                },
            },
            disposition: RecognitionDisposition::EntityTyped(cls),
            reliability_cw: 0.90,
            rel_strength_rtw: 1.0,
            recency_weight: 0.95,
            scope_weight: 1.0,
            raw_weight: 0.855,
            provenance: ProvenanceTag {
                cand_idx: cand,
                start_byte: sb,
                end_byte: eb,
                rel_rule: AcquisitionRule::Aq0ExactSurface,
                rel_origin: RelationshipOrigin::ExactSurfaceMatch,
                derivation_rule: "TEST",
                scope: ScopeCoordinate {
                    sentence_id: 0,
                    paragraph_id: 0,
                    section_id: 0,
                },
                write_seq: cand as u64 + 1,
                is_frozen_pass1: true,
            },
        }
    };

    // WC-NC24: Cross-class overlapping non-nested spans -> 1 group, total weight <= 1.0
    let g_cross = EvidenceDependencyGraph::build_from_hypotheses(vec![
        mk_hyp(0, 10, 0, 6, "Jordan", EntityClass::Person),
        mk_hyp(1, 11, 0, 6, "Jordan", EntityClass::Place),
    ]);
    assert_eq!(g_cross.groups.len(), 1);
    assert!(g_cross.groups[0].has_cross_class_competition);
    assert!(g_cross.groups[0].satisfies_unit_weight_invariant());
    assert!(g_cross.groups[0].effective_total_weight <= 1.0 + 1e-9);

    // WC-NC25: Genuine nested entity ("New York" inside "New York Times") -> 2 separate groups
    assert_eq!(
        classify_span_geometry((0, 14), (0, 8)),
        SpanGeometryRelation::StrictContainment {
            outer_is_first: true
        }
    );
    let g_nest = EvidenceDependencyGraph::build_from_hypotheses(vec![
        mk_hyp(0, 20, 0, 8, "New York", EntityClass::Place),
        mk_hyp(1, 21, 0, 14, "New York Times", EntityClass::Org),
    ]);
    assert_eq!(g_nest.groups.len(), 2);
    assert_eq!(g_nest.genuine_nested_pair_count, 1);

    // WC-NC26: Duplicate identical-span witnesses -> collapsed to 1 physical group
    let g_dup = EvidenceDependencyGraph::build_from_hypotheses(vec![
        mk_hyp(0, 30, 10, 14, "CERN", EntityClass::Org),
        mk_hyp(1, 31, 10, 14, "CERN", EntityClass::Org),
        mk_hyp(2, 32, 10, 14, "CERN", EntityClass::Org),
    ]);
    assert_eq!(g_dup.groups.len(), 1);
    assert_eq!(g_dup.corroboration.total_physical_groups, 1);
    assert!(g_dup.duplicate_pair_count >= 2);
}

#[test]
fn wc_nc35_nc36_nc38_nc41_reset_gen_isolation_contradiction_and_docid_invariance() {
    let rt = load_runtime();

    // WC-NC38: 5/5 controlled contradiction suite
    let nc38 = run_wc_nc38_controlled_suite(&rt.cap);
    assert_eq!(nc38.len(), 5);
    assert!(nc38.iter().all(|o| o.passed), "all 5 WC-NC38 fixtures must pass");
    assert!(nc38.iter().any(|o| o.fixture_id == "WC_NC38_RISK_05"));

    // WC-NC35: DemandScratchArena::reset() zero cross-doc bleed
    let doc_a = "European Organization for Nuclear Research (CERN) met in Geneva. CERN confirmed results.";
    let doc_b = "Dr. Elena Vance visited Oslo. Later Vance returned to Oslo.";
    let cfg = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let mut engine = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);

    let mut reused_arena = DemandScratchArena::new();
    let mut l_a = AttentionExpenditureLedger::default();
    let _ = run_demand_on_text(
        "DOC_A",
        doc_a,
        &rt.sys,
        &rt.cap,
        &mut engine,
        true,
        &cfg,
        &mut reused_arena,
        &mut l_a,
    )
    .unwrap();
    reused_arena.reset();
    assert!(reused_arena.verify_clean().is_ok());
    assert_eq!(reused_arena.active_keys(), 0);
    assert_eq!(reused_arena.active_witnesses(), 0);

    let mut l_b1 = AttentionExpenditureLedger::default();
    let (decs_reused, _) = run_demand_on_text(
        "DOC_B",
        doc_b,
        &rt.sys,
        &rt.cap,
        &mut engine,
        true,
        &cfg,
        &mut reused_arena,
        &mut l_b1,
    )
    .unwrap();

    let mut fresh_arena = DemandScratchArena::new();
    let mut l_b2 = AttentionExpenditureLedger::default();
    let (decs_fresh, _) = run_demand_on_text(
        "DOC_B",
        doc_b,
        &rt.sys,
        &rt.cap,
        &mut engine,
        true,
        &cfg,
        &mut fresh_arena,
        &mut l_b2,
    )
    .unwrap();
    assert_eq!(decs_reused, decs_fresh);

    // WC-NC36: Generation-change isolation fails loudly across all 4 entrypoints
    let mut fe = ExactFrontendWorkspace::new();
    let mut cache = SharedDocBaseUnaryCache::new();
    let mut op_doc = build_operational_document_from_frozen(
        "DOC_GEN_TEST".to_string(),
        PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        PINNED_DVRVGEN2_SHA256.to_string(),
        doc_b.to_string(),
        vec![],
        vec![],
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut fe,
        &mut cache,
    );
    op_doc.generation_id = "WRONG_GEN_ID".to_string();
    let mut l_err = AttentionExpenditureLedger::default();
    let ws_err = borrow_from_operational_doc(&op_doc, &mut fresh_arena).unwrap();
    assert!(matches!(
        execute_demand_prepared(
            &ws_err,
            &rt.cap,
            true,
            &cfg,
            RawSpanCountsSource::None,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut fresh_arena,
            &mut l_err,
        ),
        Err(DemandError::GenerationMismatch { .. })
    ));
    fresh_arena.reset();
    assert!(matches!(
        execute_document_lifecycle_fast(
            &op_doc,
            &rt.cap,
            true,
            RegisterConfig::for_comparator(
                RegisterComparator::Dr7BoundedMultiWitness,
                ExecutionMode::OfflineSymmetric,
            ),
            EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        ),
        Err(LifecycleViolation::GenerationMismatch { .. })
    ));
    assert!(matches!(
        execute_attention_controller(
            &op_doc,
            &rt.cap,
            true,
            &AttentionControllerConfig::at2_exact_eligibility(ExecutionMode::OfflineSymmetric),
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        ),
        Err(LifecycleViolation::GenerationMismatch { .. })
    ));
    assert!(matches!(
        execute_document_with_integrity(
            &op_doc,
            &rt.cap,
            true,
            RegisterConfig::for_comparator(
                RegisterComparator::Dr7BoundedMultiWitness,
                ExecutionMode::OfflineSymmetric,
            ),
            EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        ),
        Err(LifecycleViolation::GenerationMismatch { .. })
    ));

    // WC-NC41: Evaluator / doc_id perturbation invariance
    let mut doc_id_1 = build_operational_document_from_frozen(
        "atlas:document:gum:GUM_news_orig".to_string(),
        PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        PINNED_DVRVGEN2_SHA256.to_string(),
        doc_a.to_string(),
        vec![],
        vec![],
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut fe,
        &mut cache,
    );
    let mut doc_id_2 = doc_id_1.clone();
    doc_id_2.doc_id = "PERTURBED_EVAL_LABEL_99999".to_string();
    let out1 = execute_attention_controller(
        &doc_id_1,
        &rt.cap,
        true,
        &AttentionControllerConfig::for_regime_cell(
            ExecutionMode::OfflineSymmetric,
            RegimeGateCell::RgC2,
        ),
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    let out2 = execute_attention_controller(
        &doc_id_2,
        &rt.cap,
        true,
        &AttentionControllerConfig::for_regime_cell(
            ExecutionMode::OfflineSymmetric,
            RegimeGateCell::RgC2,
        ),
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    assert_eq!(out1.post_candidates.len(), out2.post_candidates.len());
    for (a, b) in out1.post_candidates.iter().zip(out2.post_candidates.iter()) {
        assert_eq!(a.post_disposition, b.post_disposition);
        assert_eq!(a.post_best_tp.to_bits(), b.post_best_tp.to_bits());
    }
    doc_id_1.doc_id = "ANOTHER_ID".to_string();
    let mut l_p1 = AttentionExpenditureLedger::default();
    let (d_p1, _) = run_demand_on_text(
        "ID_ALPHA",
        doc_a,
        &rt.sys,
        &rt.cap,
        &mut engine,
        true,
        &DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric),
        &mut fresh_arena,
        &mut l_p1,
    )
    .unwrap();
    let mut l_p2 = AttentionExpenditureLedger::default();
    let (d_p2, _) = run_demand_on_text(
        "ID_BETA_PERTURBED",
        doc_a,
        &rt.sys,
        &rt.cap,
        &mut engine,
        true,
        &DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric),
        &mut fresh_arena,
        &mut l_p2,
    )
    .unwrap();
    assert_eq!(d_p1, d_p2);
}

#[test]
fn wc_nc29_nc30_nc31_nc33_nc34_feedback_longgap_intervening_read_purity_and_eviction() {
    let rt = load_runtime();

    // WC-NC33: Repeated-read non-mutation
    let mut reg_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    );
    reg_cfg.retain_r = RetainedCapacity::Four;
    reg_cfg.read_k = ReadCardinality::Four;
    reg_cfg.eviction = EvictionPolicy::CompetingPreserving;
    let mut reg = ExactWitnessRegister::new(reg_cfg);
    let w = mk_cand(
        0,
        0,
        4,
        0,
        0,
        "CERN",
        0.95,
        RecognitionDisposition::EntityTyped(EntityClass::Org),
        EntityClass::Org,
        0.95,
        0.02,
    );
    let t = mk_cand(
        1,
        30,
        34,
        5,
        0,
        "CERN",
        0.65,
        RecognitionDisposition::EntityTypeUnknown,
        EntityClass::Person,
        0.35,
        0.32,
    );
    reg.write_frozen_witness(&w);
    let sha_before = register_state_sha256(&reg);
    let acct_before = reg.memory_accounting();
    let b0 = reg.read_eligible_witnesses(&t);
    for _ in 0..30 {
        let bi = reg.read_eligible_witnesses(&t);
        assert_eq!(bi.witnesses.len(), b0.witnesses.len());
    }
    assert_eq!(sha_before, register_state_sha256(&reg));
    assert_eq!(
        acct_before.total_allocated_bytes,
        reg.memory_accounting().total_allocated_bytes
    );

    // WC-NC34: Deterministic eviction under R=2
    let mut ev_cfg = reg_cfg;
    ev_cfg.retain_r = RetainedCapacity::Two;
    ev_cfg.max_keys_per_doc = 4;
    let run_evict = || {
        let mut r = ExactWitnessRegister::new(ev_cfg);
        for i in 0..16usize {
            let cls = EntityClass::ALL[i % 4];
            let surf = format!("Key{}", i % 6);
            let c = mk_cand(
                i,
                i as u32 * 10,
                i as u32 * 10 + 4,
                i as u32,
                0,
                &surf,
                0.90,
                RecognitionDisposition::EntityTyped(cls),
                cls,
                0.90,
                0.03,
            );
            r.write_frozen_witness(&c);
        }
        (register_state_sha256(&r), r.memory_accounting().eviction_count)
    };
    let (s1, e1) = run_evict();
    let (s2, e2) = run_evict();
    assert_eq!(s1, s2);
    assert!(e1 > 0 && e1 == e2);

    // WC-NC30 & WC-NC31: Long-gap (65 sents) + 120 unrelated intervening writes
    let mut r_long = ExactWitnessRegister::new(reg_cfg);
    r_long.write_frozen_witness(&w);
    for k in 0..120usize {
        let surf = format!("UnrelatedEntity{k:03}");
        let u = mk_cand(
            10 + k,
            100 + k as u32 * 20,
            115 + k as u32 * 20,
            1 + (k % 64) as u32,
            0,
            &surf,
            0.91,
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            EntityClass::Person,
            0.91,
            0.03,
        );
        r_long.write_frozen_witness(&u);
    }
    let t_far = mk_cand(
        200,
        5000,
        5004,
        66,
        0,
        "CERN",
        0.65,
        RecognitionDisposition::EntityTypeUnknown,
        EntityClass::Person,
        0.35,
        0.33,
    );
    let b_far = r_long.read_eligible_witnesses(&t_far);
    assert_eq!(b_far.witnesses.len(), 1);
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let d_far = compute_candidate_delta_with_provenance(
        &t_far,
        &b_far,
        &sel_cfg,
        &RegimeModulation::default(),
        ScopeRetentionPolicy::CompetingBindingRetention,
    );
    assert!(d_far.delta.g_entity > 0.0);

    // WC-NC29: No corrected-output feedback (frozen Pass-1 witnesses only)
    let c0_uncertain = mk_cand(
        0,
        0,
        4,
        0,
        0,
        "CERN",
        0.70,
        RecognitionDisposition::EntityTypeUnknown,
        EntityClass::Person,
        0.34,
        0.33,
    );
    let c1_frozen = mk_cand(
        1,
        20,
        24,
        1,
        0,
        "CERN",
        0.94,
        RecognitionDisposition::EntityTyped(EntityClass::Org),
        EntityClass::Org,
        0.94,
        0.02,
    );
    let c2_target = mk_cand(
        2,
        40,
        44,
        2,
        0,
        "CERN",
        0.70,
        RecognitionDisposition::EntityTypeUnknown,
        EntityClass::Person,
        0.34,
        0.33,
    );
    let text = "CERN met first.     CERN confirmed.     CERN closed.";
    let (toks, sents) = tokenize(text, &mut Vocab::from_tokens(std::iter::empty::<String>()));
    let doc_fb = OperationalDocument {
        doc_id: "SYN_FEEDBACK".to_string(),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        text: text.to_string(),
        sentence_spans: sents,
        paragraph_spans: vec![(0, text.len() as u32)],
        section_markers: vec![0],
        tokens: toks,
        candidates: vec![c0_uncertain, c1_frozen, c2_target],
    };
    let mut strict_sel = EligibilityConfig::default_for(SelectivePolicy::Sp5MultiWitnessAgreement);
    strict_sel.min_agree_witnesses = 2;
    strict_sel.single_reliable_floor = 0.99;
    let out_fb = execute_document_with_integrity(
        &doc_fb,
        &rt.cap,
        true,
        RegisterConfig::for_comparator(
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::CausalPrefixOnly,
        ),
        strict_sel,
        RegimePolicy::Rg0Unconditioned,
        ScopeRetentionPolicy::CompetingBindingRetention,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
        true,
        false,
    )
    .unwrap();
    // c2 can only see frozen c1 (count=1), NOT Pass-2 rescued c0!
    assert_eq!(out_fb.post_candidates[2].delta.witness_count_read, 1);
    assert_eq!(out_fb.post_candidates[2].delta.g_entity, 0.0);

    // Silence unused imports check if needed
    let _ = (Path::new(DVRVGEN2_FROZEN_BIN_PATH), AcquisitionConfig::ALL, WitnessReadBundle::default(), acquire_witness_relationships_fast, make_retrieved_witness, extract_borrowed_from_engine, CapPolicy::BoundedCap1);
}
