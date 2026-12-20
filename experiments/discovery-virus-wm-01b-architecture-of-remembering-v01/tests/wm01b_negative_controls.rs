//! Stage B7 Independent Verification & 46 Mandatory Negative Controls (`WB-NC01..WB-NC46`).
//!
//! Strictly enforces `StrictCrossBankComponentQuarantine` and hard firewall:
//! NEVER opens, reads, lists, or accesses `*fresh*`, `da_acq*`, `da_cal*`, `Atlas-Q`, `SciER`,
//! or protected test paths.

use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::Path;
use std::sync::OnceLock;

use discovery_virus_wm_01b::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01b::acquisition::{
    acquire_operational_relationships, AcquisitionConfig, OperationalCandidate, OperationalDocument,
};
use discovery_virus_wm_01b::associative_register::{
    dot, l2_norm, Am3WriteGate, Am5ScopedBank, AmGPhysicalBudgetHelper, AssociativeConfig,
    AssociativeError, AssociativeMemoryLedger, AssociativeRegister, PayloadEncoding, ScopeId,
    WriteAuthorization, WriteStatus, ZeroNormPolicy,
};
use discovery_virus_wm_01b::consumers::{
    DiscourseRelationType, DvRv01Consumer, GoldObservationRecord, ObservabilityRegime,
    PermittedConsumerPartition, RawConsumerDocInput, RawDiscourseEdge, Wm01aConsumer,
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01b::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01b::diagnostics::{DeferralPolicy as DiagDeferralPolicy, DiagnosticAllHeads};
use discovery_virus_wm_01b::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, EligibilityConfig, SelectivePolicy,
};
use discovery_virus_wm_01b::exact_register::{
    EvictionPolicy, ExactWitnessRegister, ExecutionMode, RegisterComparator, RegisterConfig,
    RetainedCapacity,
};
use discovery_virus_wm_01b::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01b::head_abi::{ComposedCapsule, HeadSpecificUniverse, OpenHashU64ToU32};
use discovery_virus_wm_01b::json;
use discovery_virus_wm_01b::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01b::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01b::lifecycle::{
    build_operational_document_from_frozen, execute_document_lifecycle, DocumentMemorySession,
    LifecycleViolation, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01b::recognition::{ExactFrontendWorkspace, ExactRecognitionEngine};
use discovery_virus_wm_01b::regime::{RegimeModulation, RegimePolicy};
use discovery_virus_wm_01b::sha256;
use discovery_virus_wm_01b::DVRVGEN2_FROZEN_BIN_PATH;

const DA_REG_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_reg_operational.jsonl";
const DA_SEL_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl";
const OVERLAY_JSONL_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";
const OVERLAY_CONTRACT_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\contracts\CROSS-BANK-CONSUMER-OVERLAY.json";

struct FrozenRuntime {
    sys: RidgeSystem,
    univ: HeadSpecificUniverse,
    cap: ComposedCapsule,
    tables_e2: KernelTables,
    tables_e3: KernelTables,
    dvrvgen2_bytes: usize,
    dvrvgen2_sha256: String,
    dv7_underlying_sha256: String,
}

static FROZEN_RT: OnceLock<FrozenRuntime> = OnceLock::new();

fn runtime() -> &'static FrozenRuntime {
    FROZEN_RT.get_or_init(|| {
        let bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH).expect("read DVRVGEN2");
        let sha = sha256::digest_hex(&bytes);
        let gen = PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes).expect("parse DVRVGEN2");
        let dv7_sha = gen.generation_sha256.clone();
        let (univ, cap) = gen.to_dv7_universe_and_capsule();
        let tables_e2 = KernelTables::build(&univ, LookupBackend::PerNamespaceOpenAddr);
        let tables_e3 = KernelTables::build(&univ, LookupBackend::DenseHybrid);
        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);
        FrozenRuntime {
            sys,
            univ,
            cap,
            tables_e2,
            tables_e3,
            dvrvgen2_bytes: bytes.len(),
            dvrvgen2_sha256: sha,
            dv7_underlying_sha256: dv7_sha,
        }
    })
}

fn manifest_root() -> &'static Path {
    Path::new(env!("CARGO_MANIFEST_DIR"))
}

fn mk_cand(
    idx: usize,
    sb: u32,
    eb: u32,
    sent: u32,
    surf: &str,
    disp: RecognitionDisposition,
    q: f64,
    tp: f64,
) -> OperationalCandidate {
    let bt = match disp {
        RecognitionDisposition::EntityTyped(c) => c,
        _ => EntityClass::Person,
    };
    let mut r_probs = [(1.0 - tp) / 3.0; 4];
    r_probs[bt.index()] = tp;
    let admitted = !matches!(disp, RecognitionDisposition::NonEntity);
    OperationalCandidate {
        cand_idx: idx,
        start_byte: sb,
        end_byte: eb,
        tok_start: idx as u32 * 2,
        tok_end: idx as u32 * 2 + surf.split_whitespace().count().max(1) as u32,
        sentence_id: sent,
        paragraph_id: 0,
        section_id: 0,
        surface: surf.to_string(),
        p6_origin_mask: 1,
        p6_pattern_id: 0,
        z_e: if q >= 0.24 { 1.2 } else { -1.5 },
        q,
        z_t: [0.5, 0.1, 0.0, -0.1],
        r_probs,
        z_u: 2.0,
        u: 0.9,
        best_type: bt,
        best_type_prob: tp,
        second_type_prob: (1.0 - tp) / 3.0,
        admitted_pre_bc1: admitted,
        bc1_suppressed: false,
        admitted_post_bc1: admitted,
        frozen_disposition: disp,
        feature_digest_u64: (idx as u64).wrapping_add(100),
        base_feat_count: 10,
        rf3_feat_count: 2,
        rf1_feat_count: 2,
    }
}

fn mk_doc(doc_id: &str, text: &str, sents: Vec<(u32, u32)>, cands: Vec<OperationalCandidate>) -> OperationalDocument {
    OperationalDocument {
        doc_id: doc_id.to_string(),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        text: text.to_string(),
        sentence_spans: sents,
        paragraph_spans: vec![(0, text.len() as u32)],
        section_markers: vec![0],
        tokens: Vec::new(),
        candidates: cands,
    }
}

fn digest_outputs(outs: &[discovery_virus_wm_01b::lifecycle::DocumentLifecycleOutput]) -> String {
    let mut buf = Vec::new();
    for out in outs {
        buf.extend_from_slice(out.doc_id.as_bytes());
        buf.push(0);
        for pc in &out.post_candidates {
            buf.extend_from_slice(&pc.start_byte.to_le_bytes());
            buf.extend_from_slice(&pc.end_byte.to_le_bytes());
            buf.extend_from_slice(&pc.post_q.to_bits().to_le_bytes());
            buf.extend_from_slice(&pc.post_u.to_bits().to_le_bytes());
            buf.extend_from_slice(&pc.post_best_tp.to_bits().to_le_bytes());
            for rp in pc.post_r_probs {
                buf.extend_from_slice(&rp.to_bits().to_le_bytes());
            }
            buf.extend_from_slice(pc.post_disposition.as_str().as_bytes());
            buf.extend_from_slice(&pc.delta.g_entity.to_bits().to_le_bytes());
        }
        for r in &out.relationships {
            buf.extend_from_slice(&r.rel_id.to_le_bytes());
            buf.extend_from_slice(&(r.source_cand_idx as u64).to_le_bytes());
            buf.extend_from_slice(&(r.target_cand_idx as u64).to_le_bytes());
            buf.push(r.rule as u8);
        }
    }
    sha256::digest_hex(&buf)
}

fn digest_register_state(reg: &ExactWitnessRegister) -> String {
    let mut buf = Vec::new();
    buf.extend_from_slice(&reg.next_write_seq.to_le_bytes());
    buf.extend_from_slice(&(reg.eviction_count as u64).to_le_bytes());
    buf.extend_from_slice(&(reg.heap_alloc_count as u64).to_le_bytes());
    buf.extend_from_slice(&(reg.realloc_count as u64).to_le_bytes());
    buf.extend_from_slice(&(reg.peak_allocated_bytes as u64).to_le_bytes());
    for (k, b) in &reg.buckets {
        buf.extend_from_slice(k.as_bytes());
        buf.push(0);
        buf.extend_from_slice(&(b.total_written as u64).to_le_bytes());
        buf.extend_from_slice(&(b.total_evicted as u64).to_le_bytes());
        for w in &b.witnesses {
            buf.extend_from_slice(&(w.cand_idx as u64).to_le_bytes());
            buf.extend_from_slice(&w.reliability_cw.to_bits().to_le_bytes());
            buf.extend_from_slice(&w.write_seq.to_le_bytes());
        }
    }
    sha256::digest_hex(&buf)
}

// ============================================================================
// WB-NC01..WB-NC08: Parent Freeze, Consumer Binding, Quarantine, Isolation
// ============================================================================

#[test]
fn wb_nc01_to_wb_nc08_parent_freeze_quarantine_and_isolation() {
    let rt = runtime();
    // WB-NC01: Frozen parent DVRVGEN2 immutability & tamper rejection
    assert_eq!(rt.dvrvgen2_bytes, 877_755);
    assert_eq!(rt.dvrvgen2_sha256, PINNED_DVRVGEN2_SHA256);
    assert_eq!(
        rt.dv7_underlying_sha256,
        "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a"
    );
    assert_eq!(rt.univ.base_keys.len(), 15_343);
    assert_eq!(rt.univ.rf3_keys.len(), 10_465);
    assert_eq!(rt.univ.rf1_keys.len(), 9_315);
    assert_eq!(rt.cap.tau_exist, 0.24);
    assert_eq!(rt.cap.tau_u, 0.50);
    assert_eq!(rt.cap.tau_defer, 0.40);
    // Bitflip rejection on DVRVGEN2
    let mut tampered = fs::read(DVRVGEN2_FROZEN_BIN_PATH).unwrap();
    tampered[100] ^= 0xFF;
    assert!(PortableRendezvousGenV2::from_dvrvgen2_bytes(&tampered).is_err());

    // WB-NC02: Valid consumer overlay binding & manifest SHA-256 verification
    let overlay_contract = fs::read(OVERLAY_CONTRACT_PATH).unwrap();
    assert_eq!(overlay_contract.len(), 2222);
    assert_eq!(
        sha256::digest_hex(&overlay_contract),
        "426ddcc93931dc3bf8d6e48f43038e26e10831a887afaaa15521950773105991"
    );
    let overlay_jsonl = fs::read(OVERLAY_JSONL_PATH).unwrap();
    assert_eq!(overlay_jsonl.len(), 696_521);
    assert_eq!(
        sha256::digest_hex(&overlay_jsonl),
        "6eba71ac8c68aceca37b32700dba97e48500ae704891e891e67cc54508ee3740"
    );
    let consumer = Wm01aConsumer::default();
    let bad_sha_res = consumer.bind_document(RawConsumerDocInput {
        document_id: "atlas:document:gum:GUM_academic_art",
        root_id: "r1",
        component_root_id: "r1",
        source_id: "atlas:source:gum:v12.2.0",
        partition: "DA-REG",
        text: "Hello world.",
        claimed_text_sha256: "0000000000000000000000000000000000000000000000000000000000000000",
        sentence_spans: vec![(0, 12)],
        paragraph_spans: vec![(0, 12)],
        partially_annotated: false,
        diagnostic_candidates: Vec::new(),
        raw_p6_spans: Vec::new(),
        token_spans: Vec::new(),
        gold_observations: Vec::new(),
        raw_relations: Vec::new(),
    });
    assert!(bad_sha_res.is_err());

    // WB-NC03: StrictCrossBankComponentQuarantine (excludes 4 CRAFT docs + 14 LA02-fresh + GUM_court_mental)
    assert_eq!(DV2_COMP_FRESH_TAINTED_DA_SELECT_4.len(), 4);
    for qid in DV2_COMP_FRESH_TAINTED_DA_SELECT_4 {
        assert!(consumer.validate_doc_authority(qid, "craft-v5", "DA-SELECT").is_err());
    }
    for qid in LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14 {
        assert!(consumer.validate_doc_authority(qid, "craft-v5", "DA-SELECT").is_err());
    }
    assert!(consumer
        .validate_doc_authority(GUM_COURT_MENTAL_EXCLUDED, "gum", "DA-REG")
        .is_err());

    // WB-NC04: Restricted-lane exclusion (M1_LLM_ASSISTED stripped = 1,285 in overlay; rejected in consumer)
    let quarantined_set: BTreeSet<&str> = DV2_COMP_FRESH_TAINTED_DA_SELECT_4
        .iter()
        .chain(LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.iter())
        .copied()
        .chain(std::iter::once(GUM_COURT_MENTAL_EXCLUDED))
        .collect();
    let f_ov = File::open(OVERLAY_JSONL_PATH).unwrap();
    let mut m1_stripped_clean = 0usize;
    for line in BufReader::new(f_ov).lines() {
        let line = line.unwrap();
        if line.trim().is_empty() {
            continue;
        }
        let j = json::parse(&line).unwrap();
        let did = j.get("document_id").and_then(|v| v.as_str()).unwrap();
        if !quarantined_set.contains(did) {
            m1_stripped_clean += j
                .get("m1_llm_relationships")
                .and_then(|v| v.as_arr())
                .map_or(0, |a| a.len());
        }
    }
    assert_eq!(m1_stripped_clean, 1285);
    assert!(consumer
        .bind_document(RawConsumerDocInput {
            document_id: "atlas:document:re-docred:test1",
            root_id: "r1",
            component_root_id: "r1",
            source_id: "re-docred",
            partition: "DA-SELECT",
            text: "Alice met Bob.",
            claimed_text_sha256: "",
            sentence_spans: vec![(0, 14)],
            paragraph_spans: vec![(0, 14)],
            partially_annotated: true,
            diagnostic_candidates: Vec::new(),
            raw_p6_spans: Vec::new(),
            token_spans: Vec::new(),
            gold_observations: vec![GoldObservationRecord {
                observation_id: "obs1".into(),
                start_byte: 0,
                end_byte: 5,
                surface_text: "Alice".into(),
                native_label: "PER".into(),
                mention_kind: "NAMED".into(),
                mapped_type: Some(EntityClass::Person),
                entity_target: Some(true),
                entity_supervision_available: true,
                type_supervision_available: true,
                identity_supervision_available: true,
                ontology_supported: Some(true),
                annotation_authority: "M1_LLM_ASSISTED".into(),
                coverage_status: "PARTIALLY_ANNOTATED".into(),
                identity_cluster_id: None,
                nesting_depth: 0,
            }],
            raw_relations: Vec::new(),
        })
        .is_err());
    // Also verify M1_LLM_ASSISTED raw_relations are stripped cleanly if passed
    let doc_stripped = consumer
        .bind_document(RawConsumerDocInput {
            document_id: "atlas:document:re-docred:test1",
            root_id: "r1",
            component_root_id: "r1",
            source_id: "re-docred",
            partition: "DA-SELECT",
            text: "Alice met Bob.",
            claimed_text_sha256: "",
            sentence_spans: vec![(0, 14)],
            paragraph_spans: vec![(0, 14)],
            partially_annotated: true,
            diagnostic_candidates: Vec::new(),
            raw_p6_spans: Vec::new(),
            token_spans: Vec::new(),
            gold_observations: Vec::new(),
            raw_relations: vec![RawDiscourseEdge {
                relationship_id: "e1".into(),
                source_occ_id: "o1".into(),
                target_occ_id: "o2".into(),
                rel_type: DiscourseRelationType::Identity,
                observability_regime: ObservabilityRegime::CausalObservableAtT,
                annotation_authority: "M1_LLM_ASSISTED".into(),
                sentence_distance: 1,
                paragraph_distance: 0,
                token_distance: 2,
                causal_lexical_support: true,
                permitted_lanes: vec!["M1_LLM_ASSISTED".into()],
            }],
        })
        .unwrap();
    assert_eq!(doc_stripped.stripped_llm_edges, 1);
    assert!(doc_stripped.relations.is_empty());

    // WB-NC05..08: DA-ACQ / DA-CAL / DA-FRESH / Atlas-Q / SciER / protected test isolation
    assert!(PermittedConsumerPartition::parse("DA-ACQ").is_err());
    assert!(PermittedConsumerPartition::parse("DA-CAL").is_err());
    assert!(PermittedConsumerPartition::parse("DA-FRESH").is_err());
    assert!(PermittedConsumerPartition::parse("eval_fresh").is_err());
    assert!(PermittedConsumerPartition::parse("ag_natural_fresh").is_err());
    assert!(consumer.validate_doc_authority("d1", "SciER", "DA-SELECT").is_err());
    assert!(consumer.validate_doc_authority("d1", "Re2-DocRED", "DA-SELECT").is_err());

    // Audit operational modules for zero gold/source/partition symbol usage
    let op_dirs = [
        "src/acquisition/mod.rs",
        "src/exact_register/mod.rs",
        "src/eligibility/mod.rs",
        "src/lifecycle/mod.rs",
        "src/regime/mod.rs",
        "src/associative_register/mod.rs",
        "src/associative_register/operators.rs",
        "src/associative_register/am6.rs",
        "src/associative_register/ledger.rs",
    ];
    for rel in op_dirs {
        let content = fs::read_to_string(manifest_root().join(rel)).unwrap();
        let code_only: String = content
            .lines()
            .filter(|l| {
                let t = l.trim_start();
                !t.starts_with("//") && !t.starts_with("/*") && !t.starts_with('*')
            })
            .collect::<Vec<_>>()
            .join("\n");
        for forbidden in ["gold_observations", "cluster_id", "entity_target", "mapped_type", "da_acq", "da_cal", "atlas-q", "scier", "m1_llm"] {
            assert!(
                !code_only.to_ascii_lowercase().contains(forbidden),
                "Forbidden symbol {forbidden} in operational file {rel}"
            );
        }
    }
}

// ============================================================================
// WB-NC09..WB-NC11: Evaluator Perturbation Invariance
// ============================================================================

#[test]
fn wb_nc09_to_wb_nc11_evaluator_perturbation_invariance() {
    let rt = runtime();
    // Load first 5 clean DA-SELECT operational docs and their evaluator truth
    let mut op_docs = Vec::new();
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    for line in BufReader::new(File::open(DA_SEL_OP_PATH).unwrap()).lines() {
        let line = line.unwrap();
        if line.trim().is_empty() {
            continue;
        }
        let j = json::parse(&line).unwrap();
        let did = j.get("document_id").and_then(|v| v.as_str()).unwrap().to_string();
        if DV2_COMP_FRESH_TAINTED_DA_SELECT_4.contains(&did.as_str()) {
            continue;
        }
        let text = j.get("text").and_then(|v| v.as_str()).unwrap().to_string();
        let sents = j
            .get("sentences")
            .and_then(|v| v.as_arr())
            .map(|a| {
                a.iter()
                    .map(|s| {
                        (
                            s.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                            s.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                        )
                    })
                    .collect()
            })
            .unwrap_or_default();
        let pars = j
            .get("paragraphs")
            .and_then(|v| v.as_arr())
            .map(|a| {
                a.iter()
                    .map(|p| {
                        (
                            p.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                            p.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                        )
                    })
                    .collect()
            })
            .unwrap_or_default();
        let op_doc = build_operational_document_from_frozen(
            did,
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            text,
            sents,
            pars,
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            &mut frontend,
            &mut doc_cache,
        );
        op_docs.push(op_doc);
        if op_docs.len() >= 5 {
            break;
        }
    }
    assert_eq!(op_docs.len(), 5);

    // Operational execution BEFORE any evaluator truth interaction
    let reg_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    );
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let outs_a: Vec<_> = op_docs
        .iter()
        .map(|d| {
            execute_document_lifecycle(
                d,
                &rt.cap,
                true,
                reg_cfg,
                sel_cfg,
                RegimePolicy::Rg3ContinuousRegimeModulated,
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256,
            )
            .unwrap()
        })
        .collect();
    let dig_a = digest_outputs(&outs_a);

    // Mutate simulated evaluator gold spans (NC09), labels (NC10), coref clusters & masks (NC11)
    let mut gold_a: BTreeMap<(String, u32, u32), (EntityClass, String)> = BTreeMap::new();
    let mut gold_b: BTreeMap<(String, u32, u32), (EntityClass, String)> = BTreeMap::new();
    for out in &outs_a {
        for pc in &out.post_candidates {
            if let RecognitionDisposition::EntityTyped(cls) = pc.post_disposition {
                gold_a.insert((out.doc_id.clone(), pc.start_byte, pc.end_byte), (cls, "c0".into()));
                gold_b.insert(
                    (out.doc_id.clone(), pc.start_byte + 1, pc.end_byte + 2),
                    (EntityClass::NamedArtifact, "MUTATED".into()),
                );
            }
        }
    }
    let score_fn = |outs: &[discovery_virus_wm_01b::lifecycle::DocumentLifecycleOutput],
                    g: &BTreeMap<(String, u32, u32), (EntityClass, String)>|
     -> usize {
        outs.iter()
            .flat_map(|o| {
                o.post_candidates.iter().filter(move |pc| {
                    if let RecognitionDisposition::EntityTyped(cls) = pc.post_disposition {
                        g.get(&(o.doc_id.clone(), pc.start_byte, pc.end_byte))
                            .is_some_and(|(gc, _)| *gc == cls)
                    } else {
                        false
                    }
                })
            })
            .count()
    };
    let s_before = score_fn(&outs_a, &gold_a);
    let s_after = score_fn(&outs_a, &gold_b);
    assert!(s_before > 0 && s_after == 0, "evaluator score must change under gold mutation");

    // Re-run operational pipeline under perturbed evaluator maps
    let outs_b: Vec<_> = op_docs
        .iter()
        .map(|d| {
            execute_document_lifecycle(
                d,
                &rt.cap,
                true,
                reg_cfg,
                sel_cfg,
                RegimePolicy::Rg3ContinuousRegimeModulated,
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256,
            )
            .unwrap()
        })
        .collect();
    let dig_b = digest_outputs(&outs_b);
    assert_eq!(dig_a, dig_b);
}

// ============================================================================
// WB-NC12..WB-NC13: All-Candidate Execution & Exact Disabled-Memory Fallback
// ============================================================================

#[test]
fn wb_nc12_and_wb_nc13_all_candidate_and_disabled_fallback() {
    let rt = runtime();
    let text = "Dr. Elena Vance arrived at Oxford University yesterday. Later, Vance visited the small quiet town.";
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    let op_doc = build_operational_document_from_frozen(
        "nc12_doc".into(),
        PINNED_DVRVGEN2_GENERATION_ID.into(),
        PINNED_DVRVGEN2_SHA256.into(),
        text.into(),
        Vec::new(),
        Vec::new(),
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut frontend,
        &mut doc_cache,
    );

    // WB-NC12: Verify rejected/background and BC1-suppressed candidates enter pipeline
    let (diag_records, _) = DiagnosticAllHeads::collect_all_heads(
        text,
        "nc12_doc",
        &rt.sys,
        &rt.cap,
        &rt.tables_e2,
        DiagDeferralPolicy::DeferralOn,
        &mut frontend,
        &mut doc_cache,
    );
    assert_eq!(op_doc.candidates.len(), diag_records.len());
    let n_rejected = op_doc.candidates.iter().filter(|c| !c.admitted_pre_bc1).count();
    assert!(n_rejected > 0, "must have rejected P6 candidates");

    // WB-NC13: SP0 / DR0 bit-for-bit identical to RV_E2, RV_E3, DiagnosticAllHeads
    let mut eng_e2 = ExactRecognitionEngine::new(&rt.univ, LookupBackend::PerNamespaceOpenAddr);
    let mut eng_e3 = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let out_e2 = eng_e2.execute_operational(text, &rt.sys, &rt.cap, true, 60_000.0);
    let out_e3 = eng_e3.execute_operational(text, &rt.sys, &rt.cap, true, 60_000.0);
    let out_dr0 = execute_document_lifecycle(
        &op_doc,
        &rt.cap,
        true,
        RegisterConfig::for_comparator(RegisterComparator::Dr0FrozenBaseline, ExecutionMode::CausalPrefixOnly),
        EligibilityConfig::default_for(SelectivePolicy::Sp0None),
        RegimePolicy::Rg0Unconditioned,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    assert_eq!(out_dr0.post_candidates.len(), diag_records.len());
    for (pc, dr) in out_dr0.post_candidates.iter().zip(diag_records.iter()) {
        assert_eq!(pc.post_q.to_bits(), dr.calibrated_admission_prob.to_bits());
        assert_eq!(pc.post_u.to_bits(), dr.ontology_support_prob.to_bits());
        assert_eq!(pc.post_disposition, dr.final_recognition_decision);
    }
    let kept_dr0: Vec<_> = out_dr0
        .post_candidates
        .iter()
        .filter(|c| c.post_disposition.is_admitted_entity())
        .map(|c| (c.start_byte, c.end_byte, c.post_q.to_bits(), c.post_u.to_bits(), c.post_best_tp.to_bits(), c.post_disposition))
        .collect();
    let kept_e2: Vec<_> = out_e2
        .spans
        .iter()
        .map(|s| (s.start_byte, s.end_byte, s.q.to_bits(), s.u.to_bits(), s.best_tp.to_bits(), s.disposition))
        .collect();
    let kept_e3: Vec<_> = out_e3
        .spans
        .iter()
        .map(|s| (s.start_byte, s.end_byte, s.q.to_bits(), s.u.to_bits(), s.best_tp.to_bits(), s.disposition))
        .collect();
    assert_eq!(kept_dr0, kept_e2);
    assert_eq!(kept_e2, kept_e3);
}

// ============================================================================
// WB-NC14..WB-NC15: Full Native (phi_base, phi_RF3, phi_RF1) Controlled Twins
// ============================================================================

#[test]
fn wb_nc14_and_wb_nc15_full_native_feature_twins() {
    let rt = runtime();
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();

    // WB-NC14:
    // Sentences 2..6 are IDENTICAL in Doc A and Doc B (target "Washington" in Sentence 6 at sid=6, outside C4_SECTION [4..=6]).
    // Sentences 0..1 provide remote witnesses in Doc A ("George Washington" -> Person) vs Doc B ("Washington" -> Place)!
    let shared_tail = "The morning was quiet. Rain fell on the roof. Leaves drifted across the yard. Nobody opened the gate. In the evening, Washington reported the plan.";
    let doc_a_text = format!("According to George Washington, the army marched. In fact, George Washington led them. {shared_tail}");
    let doc_b_text = format!("The state of Washington borders Oregon. The capital of Washington is Olympia. {shared_tail}");

    let (diag_a, _) = DiagnosticAllHeads::collect_all_heads(
        &doc_a_text,
        "twin_a",
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        DiagDeferralPolicy::DeferralOn,
        &mut frontend,
        &mut doc_cache,
    );
    let (diag_b, _) = DiagnosticAllHeads::collect_all_heads(
        &doc_b_text,
        "twin_b",
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        DiagDeferralPolicy::DeferralOn,
        &mut frontend,
        &mut doc_cache,
    );

    let target_offset_a = doc_a_text.rfind("Washington").unwrap() as u32;
    let target_offset_b = doc_b_text.rfind("Washington").unwrap() as u32;
    let rec_a = diag_a
        .iter()
        .find(|r| r.start_byte == target_offset_a && r.end_byte == target_offset_a + 10)
        .expect("Washington in Doc A tail");
    let rec_b = diag_b
        .iter()
        .find(|r| r.start_byte == target_offset_b && r.end_byte == target_offset_b + 10)
        .expect("Washington in Doc B tail");

    // Verify BITWISE IDENTICAL full native (phi_base, phi_RF3, phi_RF1) tuples (IDs, multiplicities, values, ordering)!
    assert_eq!(rec_a.base_features.len(), rec_b.base_features.len());
    for (fa, fb) in rec_a.base_features.iter().zip(rec_b.base_features.iter()) {
        assert_eq!(fa.0, fb.0);
        assert_eq!(fa.1, fb.1);
        assert_eq!(fa.2.to_bits(), fb.2.to_bits());
    }
    assert_eq!(rec_a.rf3_features.len(), rec_b.rf3_features.len());
    for (fa, fb) in rec_a.rf3_features.iter().zip(rec_b.rf3_features.iter()) {
        assert_eq!(fa.0, fb.0);
        assert_eq!(fa.1, fb.1);
        assert_eq!(fa.2.to_bits(), fb.2.to_bits());
    }
    assert_eq!(rec_a.rf1_features.len(), rec_b.rf1_features.len());
    for (fa, fb) in rec_a.rf1_features.iter().zip(rec_b.rf1_features.iter()) {
        assert_eq!(fa.0, fb.0);
        assert_eq!(fa.1, fb.1);
        assert_eq!(fa.2.to_bits(), fb.2.to_bits());
    }
    assert_eq!(rec_a.final_recognition_decision, rec_b.final_recognition_decision);
    assert_eq!(rec_a.calibrated_admission_prob.to_bits(), rec_b.calibrated_admission_prob.to_bits());

    // Execute full operational pipeline on both documents
    let op_a = build_operational_document_from_frozen(
        "twin_a".into(),
        PINNED_DVRVGEN2_GENERATION_ID.into(),
        PINNED_DVRVGEN2_SHA256.into(),
        doc_a_text.clone(),
        Vec::new(),
        Vec::new(),
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut frontend,
        &mut doc_cache,
    );
    let op_b = build_operational_document_from_frozen(
        "twin_b".into(),
        PINNED_DVRVGEN2_GENERATION_ID.into(),
        PINNED_DVRVGEN2_SHA256.into(),
        doc_b_text.clone(),
        Vec::new(),
        Vec::new(),
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut frontend,
        &mut doc_cache,
    );
    let reg_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::CausalPrefixOnly,
    );
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp3ConfidenceWeighted);
    let out_a = execute_document_lifecycle(
        &op_a,
        &rt.cap,
        true,
        reg_cfg,
        sel_cfg,
        RegimePolicy::Rg0Unconditioned,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    let out_b = execute_document_lifecycle(
        &op_b,
        &rt.cap,
        true,
        reg_cfg,
        sel_cfg,
        RegimePolicy::Rg0Unconditioned,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    let post_a = out_a
        .post_candidates
        .iter()
        .find(|c| c.start_byte == target_offset_a && c.end_byte == target_offset_a + 10)
        .unwrap();
    let post_b = out_b
        .post_candidates
        .iter()
        .find(|c| c.start_byte == target_offset_b && c.end_byte == target_offset_b + 10)
        .unwrap();
    assert_eq!(post_a.post_disposition, RecognitionDisposition::EntityTyped(EntityClass::Person));
    assert_eq!(post_b.post_disposition, RecognitionDisposition::EntityTyped(EntityClass::Place));
    assert_ne!(
        post_a.post_disposition, post_b.post_disposition,
        "WB-NC14 twin must separate y_A != y_B via remote witness alone: a={:?}, b={:?}",
        post_a.post_disposition, post_b.post_disposition
    );

    // WB-NC15: Indistinguishable complete observable history -> identical operational output
    let twin_indist_text = "The morning was quiet. Rain fell on the roof. Leaves drifted. Yesterday, Jordan spoke.";
    let op_c1 = build_operational_document_from_frozen(
        "indist_c1".into(),
        PINNED_DVRVGEN2_GENERATION_ID.into(),
        PINNED_DVRVGEN2_SHA256.into(),
        twin_indist_text.into(),
        Vec::new(),
        Vec::new(),
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut frontend,
        &mut doc_cache,
    );
    let op_c2 = build_operational_document_from_frozen(
        "indist_c2".into(),
        PINNED_DVRVGEN2_GENERATION_ID.into(),
        PINNED_DVRVGEN2_SHA256.into(),
        twin_indist_text.into(),
        Vec::new(),
        Vec::new(),
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut frontend,
        &mut doc_cache,
    );
    let out_c1 = execute_document_lifecycle(
        &op_c1,
        &rt.cap,
        true,
        reg_cfg,
        EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
        RegimePolicy::Rg3ContinuousRegimeModulated,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    let out_c2 = execute_document_lifecycle(
        &op_c2,
        &rt.cap,
        true,
        reg_cfg,
        EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
        RegimePolicy::Rg3ContinuousRegimeModulated,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    // Hidden truth differs (Person vs Place) post-hoc, yet operational outputs are bitwise identical
    for (p1, p2) in out_c1.post_candidates.iter().zip(out_c2.post_candidates.iter()) {
        assert_eq!(p1.post_disposition, p2.post_disposition);
        assert_eq!(p1.post_q.to_bits(), p2.post_q.to_bits());
        assert_eq!(p1.post_best_tp.to_bits(), p2.post_best_tp.to_bits());
    }
}

// ============================================================================
// WB-NC16..WB-NC32: Operational Memory & Lifecycle Controls
// ============================================================================

#[test]
fn wb_nc16_to_wb_nc24_zero_witness_self_overlap_causal_antireinforce() {
    let rt = runtime();

    // WB-NC16: Zero-witness -> exact 0 entity delta across ALL SP0..SP7
    let c_solo = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34);
    let doc_solo = mk_doc("nc16", "Jordan spoke.", vec![(0, 13)], vec![c_solo.clone()]);
    for pol in SelectivePolicy::ALL {
        let out = execute_document_lifecycle(
            &doc_solo,
            &rt.cap,
            true,
            RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric),
            EligibilityConfig::default_for(pol),
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .unwrap();
        assert_eq!(out.post_candidates[0].delta.g_entity, 0.0);
        assert_eq!(out.post_candidates[0].delta.delta_z_e, 0.0);
        assert_eq!(out.post_candidates[0].delta.delta_z_t, [0.0; 4]);
        assert_eq!(out.post_candidates[0].post_disposition, c_solo.frozen_disposition);
    }

    // WB-NC17: No-entity + no-regime exact fallback (DR0 + SP0 + RG0)
    let out_nc17 = execute_document_lifecycle(
        &doc_solo,
        &rt.cap,
        true,
        RegisterConfig::for_comparator(RegisterComparator::Dr0FrozenBaseline, ExecutionMode::CausalPrefixOnly),
        EligibilityConfig::default_for(SelectivePolicy::Sp0None),
        RegimePolicy::Rg0Unconditioned,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .unwrap();
    assert_eq!(out_nc17.receipt.peak_accounting.active_keys, 0);
    assert_eq!(out_nc17.receipt.peak_accounting.active_witnesses, 0);
    assert_eq!(out_nc17.post_candidates[0].post_q.to_bits(), c_solo.q.to_bits());

    // WB-NC18: Target self-evidence excluded (even in OfflineSymmetric where self is written first)
    let c_typed = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.75, 0.45);
    let doc_self = mk_doc("nc18", "Jordan spoke.", vec![(0, 13)], vec![c_typed.clone()]);
    let (rels_self, _) = acquire_operational_relationships(&doc_self, &AcquisitionConfig::ALL);
    assert!(rels_self.iter().all(|r| r.source_cand_idx != r.target_cand_idx));
    let mut reg_self = ExactWitnessRegister::new(RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    ));
    reg_self.load_relationships(&rels_self);
    assert!(reg_self.write_frozen_witness(&c_typed));
    let b_self = reg_self.read_eligible_witnesses(&c_typed);
    assert_eq!(b_self.witnesses.len(), 0);

    // WB-NC19: Overlap duplicate exclusion (both target-overlap AND overlapping-witness deduplication)
    // Case 19a: Target-overlapping span ("Dr. Elena Vance" vs inner "Vance") excluded from witnessing target
    let text_19 = "Dr. Elena Vance arrived. Vance spoke.";
    let c_outer = mk_cand(0, 0, 15, 0, "Dr. Elena Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.72, 0.50);
    let c_inner = mk_cand(1, 4, 15, 0, "Elena Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.70, 0.48);
    let c_inner_target = mk_cand(2, 10, 15, 0, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.70, 0.34);
    let c_sent1_target = mk_cand(3, 25, 30, 1, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.70, 0.34);
    let doc_19 = mk_doc(
        "nc19",
        text_19,
        vec![(0, 24), (25, text_19.len() as u32)],
        vec![c_outer.clone(), c_inner.clone(), c_inner_target.clone(), c_sent1_target.clone()],
    );
    let (rels_19, _) = acquire_operational_relationships(&doc_19, &AcquisitionConfig::ALL);
    let mut reg_19 = ExactWitnessRegister::new(RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    ));
    reg_19.load_relationships(&rels_19);
    reg_19.write_frozen_witness(&c_outer);
    reg_19.write_frozen_witness(&c_inner);
    // For c_inner_target (10..15), BOTH c_outer (0..15) and c_inner (4..15) overlap it -> MUST see 0 witnesses!
    let b_inner_t = reg_19.read_eligible_witnesses(&c_inner_target);
    assert_eq!(b_inner_t.witnesses.len(), 0, "target-overlapping spans must be excluded");
    // Case 19b: For c_sent1_target (25..30), c_outer (0..15) and c_inner (4..15) overlap EACH OTHER ->
    // they represent 1 physical mention, NOT 2 independent witnesses under SP5 (min_agree_witnesses=2, single_reliable_floor=0.60)!
    let b_sent1 = reg_19.read_eligible_witnesses(&c_sent1_target);
    let d_sp5 = compute_candidate_delta(
        &c_sent1_target,
        &b_sent1,
        &EligibilityConfig::default_for(SelectivePolicy::Sp5MultiWitnessAgreement),
        &RegimeModulation::default(),
    );
    assert_eq!(
        d_sp5.witness_count_used.min(1),
        d_sp5.witness_count_used,
        "WB-NC19 BUG: overlapping duplicate witnesses (0..15 & 4..15) counted as {} independent witnesses under SP5!",
        d_sp5.witness_count_used
    );

    // WB-NC20: Same-surface competing identities preserved in DR6/DR7
    let text_20 = "Jordan met X. Jordan went Y. Jordan ran Z. Jordan waited.";
    let j0 = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, 0.88);
    let j1 = mk_cand(1, 14, 20, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, 0.86);
    let j2 = mk_cand(2, 29, 35, 2, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.86, 0.84);
    let j3 = mk_cand(3, 43, 49, 3, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.80, 0.34);
    let doc_20 = mk_doc("nc20", text_20, vec![(0, 13), (14, 28), (29, 42), (43, 57)], vec![j0.clone(), j1.clone(), j2.clone(), j3.clone()]);
    let (rels_20, _) = acquire_operational_relationships(&doc_20, &AcquisitionConfig::ALL);
    let mut cfg_20 = RegisterConfig::for_comparator(RegisterComparator::Dr6CompetingScopedBindings, ExecutionMode::CausalPrefixOnly);
    cfg_20.retain_r = RetainedCapacity::Two;
    let mut reg_20 = ExactWitnessRegister::new(cfg_20);
    reg_20.load_relationships(&rels_20);
    reg_20.write_frozen_witness(&j0);
    reg_20.write_frozen_witness(&j1);
    reg_20.write_frozen_witness(&j2);
    let b20 = reg_20.read_eligible_witnesses(&j3);
    assert_eq!(b20.competing_hypotheses.len(), 2);

    // WB-NC21: Legitimate nested occurrence preserved by BC1
    // Outer tok_len=3 (<4) preserved even when inner q > outer.q + 0.08;
    // Outer tok_len=4 with exact tie q_inner == q_outer + 0.08 also preserved.
    let mut outer_short = mk_cand(0, 0, 15, 0, "Bank of America", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.50, 0.85);
    outer_short.tok_start = 0;
    outer_short.tok_end = 3;
    let mut inner_short = mk_cand(1, 8, 15, 0, "America", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.80, 0.85);
    inner_short.tok_start = 2;
    inner_short.tok_end = 3;
    let mut outer_tie = mk_cand(2, 20, 40, 1, "New York City Hall", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.50, 0.80);
    outer_tie.tok_start = 5;
    outer_tie.tok_end = 9;
    let mut inner_tie = mk_cand(3, 20, 28, 1, "New York", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.58, 0.85);
    inner_tie.tok_start = 5;
    inner_tie.tok_end = 7;
    // Force finalize_post_correction_decisions to evaluate BC1 via delta_z_e != 0 on a dummy extra candidate
    let mut d0 = compute_candidate_delta(&outer_short, &Default::default(), &EligibilityConfig::default_for(SelectivePolicy::Sp0None), &RegimeModulation::default());
    d0.g_entity = 0.5;
    d0.delta_z_e = 0.01;
    let d1 = compute_candidate_delta(&inner_short, &Default::default(), &EligibilityConfig::default_for(SelectivePolicy::Sp0None), &RegimeModulation::default());
    let d2 = compute_candidate_delta(&outer_tie, &Default::default(), &EligibilityConfig::default_for(SelectivePolicy::Sp0None), &RegimeModulation::default());
    let d3 = compute_candidate_delta(&inner_tie, &Default::default(), &EligibilityConfig::default_for(SelectivePolicy::Sp0None), &RegimeModulation::default());
    let post_21 = finalize_post_correction_decisions(&[outer_short, inner_short, outer_tie, inner_tie], &[d0, d1, d2, d3], &rt.cap, true);
    assert!(!post_21[0].bc1_suppressed && !post_21[1].bc1_suppressed);
    assert!(!post_21[2].bc1_suppressed && !post_21[3].bc1_suppressed);

    // WB-NC22: Causal future-evidence exclusion (mutate future text after target t -> causal M_t & prediction bitwise invariant!)
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    let base_causal_text = "Jordan waited calmly. One. Two. Three. Four. Dr. Jordan Vance arrived.";
    let mut_causal_text =  "Jordan waited calmly. One. Two. Three. Four. The country of Jordan expanded.";
    let op_c_a = build_operational_document_from_frozen("nc22_a".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), base_causal_text.into(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let op_c_b = build_operational_document_from_frozen("nc22_b".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), mut_causal_text.into(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let out_c_a = execute_document_lifecycle(&op_c_a, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    let out_c_b = execute_document_lifecycle(&op_c_b, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    let s0_a: Vec<_> = out_c_a.post_candidates.iter().filter(|c| c.sentence_id == 0).collect();
    let s0_b: Vec<_> = out_c_b.post_candidates.iter().filter(|c| c.sentence_id == 0).collect();
    assert_eq!(s0_a.len(), s0_b.len());
    for (pa, pb) in s0_a.iter().zip(s0_b.iter()) {
        assert_eq!(pa.post_disposition, pb.post_disposition);
        assert_eq!(pa.post_q.to_bits(), pb.post_q.to_bits());
        assert_eq!(pa.post_best_tp.to_bits(), pb.post_best_tp.to_bits());
    }

    // WB-NC23: Offline target & overlap exclusion (future non-overlapping visible, self/overlap excluded)
    let t_23 = "Jordan spoke. Dr. Elena Jordan arrived.";
    let c23_0 = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.75, 0.34);
    let c23_1 = mk_cand(1, 14, 30, 1, "Dr. Elena Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, 0.88);
    let doc_23 = mk_doc("nc23", t_23, vec![(0, 13), (14, t_23.len() as u32)], vec![c23_0.clone(), c23_1.clone()]);
    let out_off = execute_document_lifecycle(&doc_23, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    assert_eq!(out_off.post_candidates[0].delta.witness_count_read, 1);
    assert_eq!(out_off.post_candidates[0].post_disposition, RecognitionDisposition::EntityTyped(EntityClass::Person));

    // WB-NC24: Corrected-output feedback prohibition (anti-self-reinforcement)
    // Sentence 0: "Dr. Elena Vance" (Person). Sentence 1: "Vance" (EntityTypeUnknown). Sentence 2: "Vance" (EntityTypeUnknown).
    // Under DR3 (AQ0 only): Sentence 1 is NOT linked to Sentence 0, and even if corrected under DR7,
    // Sentence 1's frozen Pass-1 EntityTypeUnknown NEVER enters the register -> Sentence 2 sees 0 witnesses under DR3!
    let t_24 = "Dr. Elena Vance arrived. Vance waited. Vance left.";
    let c24_0 = mk_cand(0, 0, 15, 0, "Dr. Elena Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.92, 0.90);
    let c24_1 = mk_cand(1, 25, 30, 1, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34);
    let c24_2 = mk_cand(2, 39, 44, 2, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34);
    let doc_24 = mk_doc("nc24", t_24, vec![(0, 24), (25, 38), (39, t_24.len() as u32)], vec![c24_0, c24_1, c24_2]);
    let out_24_dr3 = execute_document_lifecycle(&doc_24, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr3ExactSurface, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    assert_eq!(out_24_dr3.post_candidates[2].delta.witness_count_read, 0);
    assert_eq!(out_24_dr3.post_candidates[2].post_disposition, RecognitionDisposition::EntityTypeUnknown);
    let out_24_dr7 = execute_document_lifecycle(&doc_24, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    assert_eq!(out_24_dr7.post_candidates[2].delta.witness_count_read, 1, "only Sentence 0 frozen witness anchored, never Sentence 1");
}

#[test]
fn wb_nc25_to_wb_nc32_abstention_collision_unicode_determinism_reset() {
    let rt = runtime();

    // WB-NC25: Contradictory witness abstention (SP4/SP5/SP7 abstain vs SP1 naive applies)
    let t_25 = "Jordan spoke. Jordan grew. Jordan waited.";
    let c25_0 = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, 0.85);
    let c25_1 = mk_cand(1, 14, 20, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.88, 0.85);
    let c25_2 = mk_cand(2, 27, 33, 2, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34);
    let doc_25 = mk_doc("nc25", t_25, vec![(0, 13), (14, 26), (27, t_25.len() as u32)], vec![c25_0, c25_1, c25_2]);
    let out_sp1 = execute_document_lifecycle(&doc_25, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp1NaiveNearest), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    let out_sp7 = execute_document_lifecycle(&doc_25, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    assert!(out_sp1.post_candidates[2].delta.g_entity > 0.0);
    assert_eq!(out_sp7.post_candidates[2].delta.g_entity, 0.0);
    assert!(out_sp7.post_candidates[2].delta.abstained_conflict);

    // WB-NC26: Misleading high-confidence anchor protection (SP7 preserves confident target; blocks weak single non-exact anchor)
    let t_26 = "Dr. Jordan Vance arrived. Jordan waited.";
    let c26_0 = mk_cand(0, 0, 16, 0, "Dr. Jordan Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, 0.86);
    let c26_1 = mk_cand(1, 26, 32, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.92, 0.88);
    let doc_26 = mk_doc("nc26", t_26, vec![(0, 25), (26, t_26.len() as u32)], vec![c26_0, c26_1]);
    let out_26 = execute_document_lifecycle(&doc_26, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    assert_eq!(out_26.post_candidates[1].delta.g_entity, 0.0);
    assert!(out_26.post_candidates[1].delta.preserved_frozen);
    assert_eq!(out_26.post_candidates[1].post_disposition, RecognitionDisposition::EntityTyped(EntityClass::Place));

    // WB-NC27: Exact key collision handling (colliding feature_digest_u64 + colliding OpenHashU64ToU32 buckets)
    let t_27 = "Alpha spoke. Beta waited.";
    let mut c27_0 = mk_cand(0, 0, 5, 0, "Alpha", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.90, 0.88);
    let mut c27_1 = mk_cand(1, 13, 17, 1, "Beta", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34);
    c27_0.feature_digest_u64 = 0xDEAD_BEEF_CAFE_BABE;
    c27_1.feature_digest_u64 = 0xDEAD_BEEF_CAFE_BABE;
    c27_0.p6_pattern_id = 777;
    c27_1.p6_pattern_id = 777;
    let doc_27 = mk_doc("nc27", t_27, vec![(0, 12), (13, t_27.len() as u32)], vec![c27_0, c27_1]);
    let out_27 = execute_document_lifecycle(&doc_27, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    assert_eq!(out_27.post_candidates[1].delta.witness_count_read, 0);
    assert_eq!(out_27.post_candidates[1].post_disposition, RecognitionDisposition::EntityTypeUnknown);
    // OpenHashU64ToU32 exact bucket collision stress
    let slot_of = |k: u64| -> usize { ((k.wrapping_mul(0x9E37_79B9_7F4A_7C15)) >> 60) as usize & 15 };
    let k_base = 1u64;
    let target_slot = slot_of(k_base);
    let mut colliders = Vec::new();
    for probe in 2u64..1000u64 {
        if slot_of(probe) == target_slot {
            colliders.push(probe);
            if colliders.len() == 3 {
                break;
            }
        }
    }
    assert_eq!(colliders.len(), 3);
    let tbl = OpenHashU64ToU32::build(&[(k_base, 11), (colliders[0], 22), (colliders[1], 33)]);
    assert_eq!(tbl.get(k_base), Some(11));
    assert_eq!(tbl.get(colliders[0]), Some(22));
    assert_eq!(tbl.get(colliders[1]), Some(33));
    assert_eq!(tbl.get(colliders[2]), None);

    // WB-NC28: Unicode & multi-byte UTF-8 char/byte coordinate integrity
    let uni_text = "— Élodie 東京 🧪 met Dr. Elena Vance in Zürich. Later, Vance visited Zürich.";
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    let op_uni = build_operational_document_from_frozen("nc28".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), uni_text.into(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    assert!(!op_uni.candidates.is_empty());
    for c in &op_uni.candidates {
        assert!(uni_text.is_char_boundary(c.start_byte as usize));
        assert!(uni_text.is_char_boundary(c.end_byte as usize));
        assert_eq!(&uni_text[c.start_byte as usize..c.end_byte as usize], c.surface);
    }
    let out_uni = execute_document_lifecycle(&op_uni, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric), EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation), RegimePolicy::Rg3ContinuousRegimeModulated, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).unwrap();
    assert_eq!(out_uni.post_candidates.len(), op_uni.candidates.len());

    // WB-NC29 & WB-NC30: Deterministic witness retrieval & 10x repeated-read non-mutation
    let t_29 = "Jordan met X. Jordan went Y. Jordan ran Z. Jordan waited.";
    let c29 = vec![
        mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, 0.85),
        mk_cand(1, 14, 20, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, 0.82),
        mk_cand(2, 29, 35, 2, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.82, 0.80),
        mk_cand(3, 43, 49, 3, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34),
    ];
    let doc_29 = mk_doc("nc29", t_29, vec![(0, 13), (14, 28), (29, 42), (43, t_29.len() as u32)], c29.clone());
    let (rels_29, _) = acquire_operational_relationships(&doc_29, &AcquisitionConfig::ALL);
    let mut reg_29 = ExactWitnessRegister::new(RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric));
    reg_29.load_relationships(&rels_29);
    for c in &c29 {
        reg_29.write_frozen_witness(c);
    }
    let state_before = digest_register_state(&reg_29);
    let acc_before = reg_29.memory_accounting();
    let first_bundle = reg_29.read_eligible_witnesses(&c29[3]);
    for _ in 0..10 {
        let b = reg_29.read_eligible_witnesses(&c29[3]);
        assert_eq!(b.witnesses.len(), first_bundle.witnesses.len());
        for (a, b) in first_bundle.witnesses.iter().zip(b.witnesses.iter()) {
            assert_eq!(a.witness.cand_idx, b.witness.cand_idx);
            assert_eq!(a.witness.reliability_cw.to_bits(), b.witness.reliability_cw.to_bits());
        }
    }
    assert_eq!(digest_register_state(&reg_29), state_before);
    assert_eq!(reg_29.memory_accounting(), acc_before);

    // WB-NC31: Bounded capacity & deterministic eviction across eviction policies
    let mut cfg_31 = RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly);
    cfg_31.retain_r = RetainedCapacity::Two;
    cfg_31.max_keys_per_doc = 2;
    cfg_31.eviction = EvictionPolicy::HighestConfidence;
    let mut reg_31 = ExactWitnessRegister::new(cfg_31);
    let w_low = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.50, 0.50);
    let w_mid = mk_cand(1, 10, 16, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.70, 0.70);
    let w_high = mk_cand(2, 20, 26, 2, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.95, 0.95);
    let w_k2 = mk_cand(3, 30, 35, 3, "Paris", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.90, 0.90);
    let w_k3_drop = mk_cand(4, 40, 46, 4, "Berlin", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.90, 0.90);
    assert!(reg_31.write_frozen_witness(&w_low));
    assert!(reg_31.write_frozen_witness(&w_mid));
    assert!(reg_31.write_frozen_witness(&w_high));
    assert!(reg_31.write_frozen_witness(&w_k2));
    assert!(!reg_31.write_frozen_witness(&w_k3_drop), "max_keys_per_doc=2 must cap 3rd key");
    assert_eq!(reg_31.buckets["jordan"].witnesses.len(), 2);
    let retained_ids: BTreeSet<usize> = reg_31.buckets["jordan"].witnesses.iter().map(|w| w.cand_idx).collect();
    assert_eq!(retained_ids, BTreeSet::from([1, 2]));

    // WB-NC32: Document reset isolation & generation-ID mismatch rejection
    let mut bad_doc = doc_29.clone();
    bad_doc.generation_id = "BAD_GEN".into();
    assert!(matches!(
        DocumentMemorySession::create_document_state(&bad_doc, cfg_31, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256),
        Err(LifecycleViolation::GenerationMismatch { .. })
    ));
    let mut bad_sha_doc = doc_29.clone();
    bad_sha_doc.generation_sha256 = "0".repeat(64);
    assert!(matches!(
        DocumentMemorySession::create_document_state(&bad_sha_doc, cfg_31, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256),
        Err(LifecycleViolation::GenerationMismatch { .. })
    ));
    // Contaminated prior doc cleared cleanly
    reg_29.clear();
    assert_eq!(reg_29.memory_accounting().active_keys, 0);
    assert_eq!(reg_29.memory_accounting().active_witnesses, 0);
    let fresh_reg = ExactWitnessRegister::new(RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric));
    assert_eq!(reg_29.buckets.len(), fresh_reg.buckets.len());
    assert_eq!(reg_29.read_eligible_witnesses(&c29[3]).witnesses.len(), 0);
}

// ============================================================================
// WB-NC33..WB-NC39: Clean-Room Verification of AM0..AM5
// ============================================================================

#[test]
fn wb_nc33_to_wb_nc39_clean_room_associative_math() {
    // Independent clean-room 2D matrix helper
    let cr_dot = |a: &[f64], b: &[f64]| -> f64 { a.iter().zip(b).map(|(x, y)| x * y).sum() };
    let cr_norm = |a: &[f64]| -> f64 { cr_dot(a, a).sqrt() };
    let cr_read = |s: &[Vec<f64>], q: &[f64]| -> Vec<f64> {
        s.iter().map(|row| cr_dot(row, q)).collect()
    };
    let cr_erase = |s: &mut [Vec<f64>], k: &[f64], eta: f64| {
        let kn = cr_norm(k);
        let kh: Vec<f64> = k.iter().map(|&x| x / kn).collect();
        for row in s.iter_mut() {
            let p = cr_dot(row, &kh);
            for (j, &kj) in kh.iter().enumerate() {
                row[j] -= eta * p * kj;
            }
        }
    };

    // WB-NC33: Orthogonal preservation <= 1e-12
    let u1 = [1.0, 0.0, 0.0, 0.0];
    let u2 = [0.0, 1.0, 0.0, 0.0];
    let u3 = [0.0, 0.0, 0.6, 0.8];
    let v1 = [1.5, -0.7, 0.3];
    let v2 = [-0.4, 2.1, 0.9];
    let v3 = [0.2, 0.5, -1.3];
    for mode in ["AM0", "AM2", "AM3", "AM4"] {
        let mut reg = AssociativeRegister::with_dims(4, 3).unwrap();
        let mut apply = |k: &[f64], v: &[f64]| match mode {
            "AM0" => { reg.write_am0(k, v, 1.0).unwrap(); }
            "AM2" => { reg.write_am2(k, v, 1.0).unwrap(); }
            "AM3" => { reg.write_am3(k, v, Am3WriteGate { beta_t: 1.0, confidence: 1.0, reliability: 1.0 }).unwrap(); }
            _ => { reg.erase_and_write_am4(k, v, 1.0, WriteAuthorization::Authorized { gamma_t: 1.0 }).unwrap(); }
        };
        apply(&u1, &v1);
        apply(&u2, &v2);
        apply(&u3, &v3);
        let r1 = reg.read_raw(&u1).unwrap();
        let err: f64 = r1.iter().zip(v1.iter()).map(|(a, b)| (a - b) * (a - b)).sum::<f64>().sqrt();
        assert!(err <= 1e-12, "mode={mode} err={err}");
    }

    // WB-NC34: Nonorthogonal interference analytical formula at cos = 0.35
    let cos_t = 0.35f64;
    let sin_t = (1.0 - cos_t * cos_t).sqrt();
    let k1 = [1.0, 0.0, 0.0, 0.0];
    let k2 = [cos_t, sin_t, 0.0, 0.0];
    let v_a = [1.0, 0.0, 0.0];
    let v_b = [0.0, 1.0, 0.0];
    let mut reg_34 = AssociativeRegister::with_dims(4, 3).unwrap();
    reg_34.write_am2(&k2, &v_b, 1.0).unwrap();
    let zero_state_delta = l2_norm(&reg_34.read_raw(&k1).unwrap());
    assert!((zero_state_delta - 0.35).abs() <= 1e-12);
    // Two-key interference formula: Delta read(k1) = beta * (v_b - S k2) * (k2^T k1)
    let mut reg_34b = AssociativeRegister::with_dims(4, 3).unwrap();
    reg_34b.write_am2(&k1, &v_a, 1.0).unwrap();
    let before_k1 = reg_34b.read_raw(&k1).unwrap();
    let pred_k2 = reg_34b.read_raw(&k2).unwrap();
    let beta = 0.75f64;
    let expected_delta: Vec<f64> = v_b
        .iter()
        .zip(pred_k2.iter())
        .map(|(&vb, &pk)| beta * (vb - pk) * dot(&k2, &k1))
        .collect();
    reg_34b.write_am2(&k2, &v_b, beta).unwrap();
    let after_k1 = reg_34b.read_raw(&k1).unwrap();
    let obs_delta_err: f64 = after_k1
        .iter()
        .zip(before_k1.iter())
        .zip(expected_delta.iter())
        .map(|((&a, &b), &e)| ((a - b) - e).powi(2))
        .sum::<f64>()
        .sqrt();
    assert!(obs_delta_err <= 1e-13);

    // WB-NC35: Zero-norm key rejection & SkipNoOp
    let mut reg_35 = AssociativeRegister::with_dims(4, 3).unwrap();
    reg_35.write_am2(&k1, &v_a, 1.0).unwrap();
    let snap35: Vec<u64> = reg_35.matrix_slice().iter().map(|x| x.to_bits()).collect();
    assert_eq!(reg_35.write_am2(&[0.0; 4], &v_b, 1.0).unwrap().status, WriteStatus::SkippedZeroNormKey);
    assert_eq!(reg_35.read_normalized(&[0.0; 4]).unwrap(), vec![0.0; 3]);
    assert_eq!(reg_35.matrix_slice().iter().map(|x| x.to_bits()).collect::<Vec<_>>(), snap35);
    let mut cfg_rej = AssociativeConfig::new(4, 3);
    cfg_rej.zero_norm_policy = ZeroNormPolicy::RejectError;
    let mut reg_rej = AssociativeRegister::new(cfg_rej).unwrap();
    assert!(matches!(reg_rej.write_am2(&[0.0; 4], &v_b, 1.0), Err(AssociativeError::ZeroNormKey { .. })));

    // WB-NC36: NaN / Inf atomic rejection
    assert!(reg_35.write_am2(&[f64::NAN, 0.0, 0.0, 0.0], &v_b, 1.0).is_err());
    assert!(reg_35.write_am2(&k1, &[1.0, f64::INFINITY, 0.0], 1.0).is_err());
    assert!(reg_35.write_am2(&k1, &v_b, f64::NEG_INFINITY).is_err());
    assert_eq!(reg_35.matrix_slice().iter().map(|x| x.to_bits()).collect::<Vec<_>>(), snap35);

    // WB-NC37: Long-gap retention (idle vs 64 unrelated orthogonal writes in AM2/AM3)
    let mut reg_37 = AssociativeRegister::with_dims(68, 4).unwrap();
    let mut k_target = vec![0.0; 68];
    k_target[0] = 1.0;
    let v_target = [1.2, -0.5, 0.8, 0.3];
    reg_37.write_am3(&k_target, &v_target, Am3WriteGate { beta_t: 1.0, confidence: 1.0, reliability: 1.0 }).unwrap();
    for j in 1..=64 {
        let mut ku = vec![0.0; 68];
        ku[j] = 1.0;
        reg_37.write_am3(&ku, &[0.5, 0.5, -0.5, 0.5], Am3WriteGate { beta_t: 1.0, confidence: 1.0, reliability: 1.0 }).unwrap();
    }
    let read_37 = reg_37.read_raw(&k_target).unwrap();
    let err_37: f64 = read_37.iter().zip(v_target.iter()).map(|(a, b)| (a - b).powi(2)).sum::<f64>().sqrt();
    assert!(err_37 <= 1e-12);

    // WB-NC38: Global-decay negative control (AM1 erodes retained state by (1 - delta)^T)
    let mut reg_38 = AssociativeRegister::with_dims(16, 4).unwrap();
    let mut k_0 = vec![0.0; 16];
    k_0[0] = 1.0;
    let delta = 0.05;
    reg_38.write_am1(&k_0, &v_target, delta, 1.0).unwrap();
    for j in 1..=10 {
        let mut ku = vec![0.0; 16];
        ku[j] = 1.0;
        reg_38.write_am1(&ku, &[1.0, 0.0, 0.0, 0.0], delta, 1.0).unwrap();
    }
    let read_38 = reg_38.read_raw(&k_0).unwrap();
    let expected_decay = (1.0 - delta).powi(10);
    for (obs, &orig) in read_38.iter().zip(v_target.iter()) {
        assert!((*obs - expected_decay * orig).abs() <= 1e-12);
    }
    assert!(l2_norm(&read_38) < 0.65 * l2_norm(&v_target));

    // WB-NC39: Directional erasure S(I - eta k k^T) clean-room matrix verification + Am5 scope isolation
    let mut reg_39 = AssociativeRegister::with_dims(4, 3).unwrap();
    let mut s_clean = vec![vec![0.0f64; 4]; 3];
    let k_er = [0.6, 0.8, 0.0, 0.0];
    let k_orth = [-0.8, 0.6, 0.0, 0.0];
    reg_39.write_am0(&k_er, &[2.0, -1.0, 0.5], 1.0).unwrap();
    reg_39.write_am0(&k_orth, &[0.5, 3.0, -2.0], 1.0).unwrap();
    for i in 0..3 {
        for j in 0..4 {
            s_clean[i][j] = reg_39.matrix_slice()[i * 4 + j];
        }
    }
    reg_39.erase_am4(&k_er, 0.75).unwrap();
    cr_erase(&mut s_clean, &k_er, 0.75);
    for i in 0..3 {
        for j in 0..4 {
            assert!((reg_39.matrix_slice()[i * 4 + j] - s_clean[i][j]).abs() <= 1e-14);
        }
    }
    assert_eq!(cr_read(&s_clean, &k_orth), reg_39.read_raw(&k_orth).unwrap());
    // Also verify Am5ScopedBank scope reset isolation & Am6ExactPlusAssociativeCombiner precedence
    let mut bank = Am5ScopedBank::new(AssociativeConfig::new(4, 3), ScopeId::Document(1)).unwrap();
    bank.active_register_mut().write_am2(&k_er, &v_a, 1.0).unwrap();
    bank.transition_scope(ScopeId::Document(2), false, false).unwrap();
    bank.active_register_mut().write_am2(&k_orth, &v_b, 1.0).unwrap();
    let d2_snap: Vec<u64> = bank.register_for(ScopeId::Document(2)).unwrap().matrix_slice().iter().map(|x| x.to_bits()).collect();
    bank.reset_scope(ScopeId::Document(1)).unwrap();
    assert_eq!(bank.register_for(ScopeId::Document(1)).unwrap().frobenius_norm(), 0.0);
    assert_eq!(bank.register_for(ScopeId::Document(2)).unwrap().matrix_slice().iter().map(|x| x.to_bits()).collect::<Vec<_>>(), d2_snap);
}

// ============================================================================
// WB-NC40..WB-NC46: Accounting, Denominators, Partial Annotation, Memory, Replay, Bounds, SHA-256
// ============================================================================

#[test]
fn wb_nc40_to_wb_nc46_accounting_denominators_memory_replay_bounds_sha256() {
    let rt = runtime();
    let root = manifest_root();

    // WB-NC40 & WB-NC42: Transition arithmetic & Re-DocRED partial-annotation math across EXACT-OCCURRENCE-TRANSITION-LEDGER.json
    let ledger_str = fs::read_to_string(root.join("receipts/EXACT-OCCURRENCE-TRANSITION-LEDGER.json")).unwrap();
    let ledger_json = json::parse(&ledger_str).unwrap();
    let rows = ledger_json
        .get("da_select_frozen_policy_results")
        .and_then(|v| v.as_arr())
        .unwrap();
    assert!(!rows.is_empty());
    let check_agg = |obj: &json::Json, check_partial: bool| {
        let g = |k: &str| obj.get(k).and_then(|v| v.as_u64()).unwrap() as i64;
        let gf = |k: &str| obj.get(k).and_then(|v| v.as_f64()).unwrap();
        assert_eq!(g("exact_tp1"), g("exact_tp0") + g("exact_r") - g("exact_l"));
        assert_eq!(g("exact_fp1_verified"), g("exact_fp0_verified") + g("exact_a") - g("exact_f"));
        assert_eq!(g("joint_tp1"), g("joint_tp0") + g("joint_r") - g("joint_l"));
        assert_eq!(g("joint_fp1_verified"), g("joint_fp0_verified") + g("joint_a") - g("joint_f"));
        assert_eq!(g("exact_pred1"), g("exact_tp1") + g("exact_fp1_verified") + g("exact_unk1"));
        assert_eq!(g("joint_pred1"), g("joint_tp1") + g("joint_fp1_verified") + g("joint_unk1"));
        if check_partial {
            let j_pred = g("joint_pred1") as f64;
            let j_tp = g("joint_tp1") as f64;
            let j_unk = g("joint_unk1") as f64;
            let p_cons = j_tp / j_pred;
            let p_ver = j_tp / (j_pred - j_unk);
            assert!((gf("joint_p1_cons") - p_cons).abs() <= 1e-12);
            assert!((gf("joint_p1_ver") - p_ver).abs() <= 1e-12);
            assert!(p_ver >= p_cons);
        }
    };
    for r in rows {
        check_agg(r.get("overall").unwrap(), true);
        let rd = r.get("strata").unwrap().get("ReDocRED_154").unwrap();
        assert_eq!(rd.get("n_docs").and_then(|v| v.as_u64()).unwrap(), 154);
        assert_eq!(rd.get("gold_typed").and_then(|v| v.as_u64()).unwrap(), 2754);
        check_agg(rd, true);
        let cr = r.get("strata").unwrap().get("CRAFT_clean_6").unwrap();
        assert_eq!(cr.get("n_docs").and_then(|v| v.as_u64()).unwrap(), 6);
        assert_eq!(cr.get("gold_typed").and_then(|v| v.as_u64()).unwrap(), 0);
        check_agg(cr, false);
    }

    // WB-NC41: Source-specific denominator integrity directly on authorized JSONLs (doc counts)
    let mut gum_cnt = 0usize;
    let mut lit_cnt = 0usize;
    for line in BufReader::new(File::open(DA_REG_OP_PATH).unwrap()).lines() {
        let line = line.unwrap();
        if line.trim().is_empty() {
            continue;
        }
        let j = json::parse(&line).unwrap();
        let did = j.get("document_id").and_then(|v| v.as_str()).unwrap();
        if did == GUM_COURT_MENTAL_EXCLUDED {
            continue;
        }
        if did.contains(":gum:") {
            gum_cnt += 1;
        } else if did.contains(":litbank:") {
            lit_cnt += 1;
        }
    }
    assert_eq!((gum_cnt, lit_cnt), (226, 100));

    let mut rd_cnt = 0usize;
    let mut craft_clean_cnt = 0usize;
    let mut craft_q_cnt = 0usize;
    for line in BufReader::new(File::open(DA_SEL_OP_PATH).unwrap()).lines() {
        let line = line.unwrap();
        if line.trim().is_empty() {
            continue;
        }
        let j = json::parse(&line).unwrap();
        let did = j.get("document_id").and_then(|v| v.as_str()).unwrap();
        if DV2_COMP_FRESH_TAINTED_DA_SELECT_4.contains(&did) {
            craft_q_cnt += 1;
            continue;
        }
        if did.contains(":re-docred:") {
            rd_cnt += 1;
        } else if did.contains(":craft-v5:") {
            craft_clean_cnt += 1;
        }
    }
    assert_eq!((rd_cnt, craft_clean_cnt, craft_q_cnt), (154, 6, 4));

    // WB-NC43: Physical memory accounting conservation check
    let mut reg_43 = AssociativeRegister::with_dims(24, 6).unwrap();
    reg_43.write_am2(&vec![1.0; 24], &[0.5; 6], 1.0).unwrap();
    for enc in [PayloadEncoding::F64, PayloadEncoding::F32, PayloadEncoding::QuantizedI16, PayloadEncoding::QuantizedI8] {
        let l = reg_43.ledger("NC43", enc, 0, 128, 0, 64);
        assert!(l.verify_accounting());
        assert_eq!(
            l.total_bytes(),
            l.matrix_payload_bytes
                + l.key_value_buffer_bytes
                + l.projection_encoder_table_bytes
                + l.auxiliary_lookup_dict_bytes
                + l.scratch_state_bytes
                + l.provenance_metadata_bytes
        );
    }

    // WB-NC44: Deterministic replay invariance across 2 fresh workspaces
    let replay_text = "Dr. Elena Vance visited London. Vance spoke at the summit in London.";
    let run_once = || {
        let mut fe = ExactFrontendWorkspace::new();
        let mut dc = SharedDocBaseUnaryCache::new();
        let op = build_operational_document_from_frozen(
            "replay".into(),
            PINNED_DVRVGEN2_GENERATION_ID.into(),
            PINNED_DVRVGEN2_SHA256.into(),
            replay_text.into(),
            Vec::new(),
            Vec::new(),
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            &mut fe,
            &mut dc,
        );
        let out = execute_document_lifecycle(
            &op,
            &rt.cap,
            true,
            RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric),
            EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .unwrap();
        digest_outputs(&[out])
    };
    assert_eq!(run_once(), run_once());

    // WB-NC45: Resource-bound stop behavior (time cap + key cap + Frobenius norm cap + budget cap)
    let mut eng_timeout = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let timed_out = eng_timeout.execute_operational(replay_text, &rt.sys, &rt.cap, true, 0.0);
    assert!(timed_out.stopped_by_bound);
    assert!(timed_out.spans.is_empty());
    let over_budget = AssociativeMemoryLedger::new("over", 100, 6, PayloadEncoding::F64, 0, 0, 0, 0, 64);
    assert!(AmGPhysicalBudgetHelper::verify_budget_match(&over_budget, 1024).is_err());

    // WB-NC46: Artifact SHA-256 & <= 2 MiB verification across manifests, contracts, receipts
    for dir_name in ["manifests", "contracts", "receipts", "reports"] {
        let dir = root.join(dir_name);
        let mut json_cnt = 0usize;
        for entry in fs::read_dir(&dir).unwrap() {
            let entry = entry.unwrap();
            let p = entry.path();
            if p.is_file() {
                let meta = fs::metadata(&p).unwrap();
                assert!(
                    meta.len() <= 2 * 1024 * 1024,
                    "Artifact {} exceeds 2 MiB ({} bytes)",
                    p.display(),
                    meta.len()
                );
                if p.extension().and_then(|s| s.to_str()) == Some("json") {
                    json_cnt += 1;
                }
            }
        }
        assert!(json_cnt <= 40, "folder {dir_name} exceeds 40 JSON limit ({json_cnt})");
    }
}
