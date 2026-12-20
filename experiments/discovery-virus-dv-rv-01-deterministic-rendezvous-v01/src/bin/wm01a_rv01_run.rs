//! WM-01A Conditional Continuation (`W0.4 -> W1 -> W2`) via `DV-RV-01`.
//!
//! Strictly enforces `LA-02` / `DV-BANKV2-00 V01.2` data firewalls:
//! - ZERO access to any `*fresh*` path (`DA-FRESH`, `eval_fresh`, `ag_natural_fresh`).
//! - Restricted exclusively to `DA-REG` (`326` eligible / `327` raw; excludes `GUM_court_mental`)
//!   and `DA-SELECT` (`160` strictly clean under `StrictCrossBankComponentQuarantine` / `164` LA-02).
//! - Strips all `1,285` `M1_LLM_ASSISTED` Re2 edges and enforces `0` `CRAFT` `K=4` NE positives.
//! - Evaluates BOTH `OfficialDeferralOn` (`use_deferral = true`) AND `OA10` (`use_deferral = false`).
//! - Stops cleanly BEFORE Phase B / learning (`WM-01B`).

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::time::Instant;

use discovery_virus_dv_rv_01::abi::SourceAbiFormat;
use discovery_virus_dv_rv_01::consumers::{
    compute_w1_discourse_opportunity_atlas, compute_w2_oracle_sufficiency,
    diagnose_document_with_capsule, CandidateEvalOutcome, ConsumerQuarantinePolicy,
    DiscourseRelationType, DvRv01Consumer,
    DvRv01DiagnosticCandidate, GoldObservationRecord, ObservabilityRegime, RawConsumerDocInput,
    RawDiscourseEdge, RecognitionPolicyArm, Wm01aConsumer, Wm01aRecognizedDoc,
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    PRECOMMITTED_BOOTSTRAP_ITERS, PRECOMMITTED_ORACLE_DELTA_PP,
};
use discovery_virus_dv_rv_01::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_dv_rv_01::diagnostics::{DeferralPolicy, DiagnosticAllHeads};
use discovery_virus_dv_rv_01::frontier_and_eval::RidgeSystem;
use discovery_virus_dv_rv_01::generation::{
    GenerationLifecycleManager, GenerationSource, HashMapScalarRefVerifier,
};
use discovery_virus_dv_rv_01::json::Json;
use discovery_virus_dv_rv_01::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_dv_rv_01::kernel_m2::RecognitionDisposition;
use discovery_virus_dv_rv_01::recognition::ExactFrontendWorkspace;
use discovery_virus_dv_rv_01::rendezvous_l_prep::AccessibilityResidual;
use discovery_virus_dv_rv_01::sha256;
use discovery_virus_dv_rv_01::token::SentencePolicy;
use discovery_virus_dv_rv_01::{DV7_FROZEN_CAP_PATH, EK01_FROZEN_BIN_PATH};

const PARENT_HOLD_RUN_KEY: &str =
    "research:run:discovery-virus-wm-01a-discourse-anatomy:wm-01a-w0-hold-v01:a001";

const DV7_EXPECTED_SHA256: &str =
    "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a";
const EK01_EXPECTED_SHA256: &str =
    "875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277";

const LA02_VIEW_ROOT: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1";
const BV2_NONFRESH_OVERLAY_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";
const WM01A_ROOT: &str =
    r"C:\code land\clean-rust\experiments\discovery-virus-wm-01a-discourse-anatomy-v01";
const RV01_ROOT: &str =
    r"C:\code land\clean-rust\experiments\discovery-virus-dv-rv-01-deterministic-rendezvous-v01";

// ============================================================================
// Firewall & Surrogate-Pair-Safe JSON Parser
// ============================================================================

fn assert_no_fresh_path(p: &Path) {
    let s = p.to_string_lossy().to_ascii_lowercase().replace("nonfresh", "");
    for banned in ["fresh", "eval_fresh", "ag_natural_fresh"] {
        assert!(
            !s.contains(banned),
            "FIREWALL VIOLATION: attempted to access forbidden path '{}'",
            p.display()
        );
    }
}

fn read_text_guarded(p: &Path) -> String {
    assert_no_fresh_path(p);
    fs::read_to_string(p).unwrap_or_else(|e| panic!("failed reading {}: {e}", p.display()))
}

fn sha256_file_guarded(p: &Path) -> (usize, String) {
    assert_no_fresh_path(p);
    let bytes = fs::read(p).unwrap_or_else(|e| panic!("failed reading {}: {e}", p.display()));
    let len = bytes.len();
    let hex = sha256::digest_hex(&bytes);
    (len, hex)
}

fn write_json(p: &Path, j: &Json) {
    assert_no_fresh_path(p);
    if let Some(parent) = p.parent() {
        fs::create_dir_all(parent).expect("create parent dir");
    }
    fs::write(p, format!("{}\n", j.pretty())).expect("write json");
}

mod json_utf16 {
    use discovery_virus_dv_rv_01::json::Json;

    pub fn parse(text: &str) -> Result<Json, String> {
        let bytes = text.as_bytes();
        let mut pos = 0usize;
        let value = parse_value(bytes, &mut pos)?;
        skip_ws(bytes, &mut pos);
        if pos != bytes.len() {
            return Err(format!("trailing data at byte {pos}"));
        }
        Ok(value)
    }

    fn skip_ws(bytes: &[u8], pos: &mut usize) {
        while *pos < bytes.len() && matches!(bytes[*pos], b' ' | b'\t' | b'\r' | b'\n') {
            *pos += 1;
        }
    }

    fn parse_value(bytes: &[u8], pos: &mut usize) -> Result<Json, String> {
        skip_ws(bytes, pos);
        let Some(&b) = bytes.get(*pos) else {
            return Err("unexpected end of input".into());
        };
        match b {
            b'n' => expect_literal(bytes, pos, b"null", Json::Null),
            b't' => expect_literal(bytes, pos, b"true", Json::Bool(true)),
            b'f' => expect_literal(bytes, pos, b"false", Json::Bool(false)),
            b'"' => Ok(Json::Str(parse_string(bytes, pos)?)),
            b'[' => parse_array(bytes, pos),
            b'{' => parse_object(bytes, pos),
            b'-' | b'0'..=b'9' => parse_number(bytes, pos),
            _ => Err(format!("unexpected byte {:?} at {pos}", b as char)),
        }
    }

    fn expect_literal(
        bytes: &[u8],
        pos: &mut usize,
        lit: &[u8],
        value: Json,
    ) -> Result<Json, String> {
        if bytes[*pos..].starts_with(lit) {
            *pos += lit.len();
            Ok(value)
        } else {
            Err(format!("expected literal at {pos}"))
        }
    }

    fn read_hex4(bytes: &[u8], pos: &mut usize) -> Result<u32, String> {
        let hex = bytes
            .get(*pos..*pos + 4)
            .ok_or_else(|| "short unicode escape".to_string())?;
        let s = std::str::from_utf8(hex).map_err(|e| e.to_string())?;
        let v = u32::from_str_radix(s, 16).map_err(|e| e.to_string())?;
        *pos += 4;
        Ok(v)
    }

    fn parse_string(bytes: &[u8], pos: &mut usize) -> Result<String, String> {
        *pos += 1;
        let mut out = String::new();
        while *pos < bytes.len() {
            let b = bytes[*pos];
            match b {
                b'"' => {
                    *pos += 1;
                    return Ok(out);
                }
                b'\\' => {
                    *pos += 1;
                    let esc = *bytes.get(*pos).ok_or("unterminated escape")?;
                    *pos += 1;
                    match esc {
                        b'"' => out.push('"'),
                        b'\\' => out.push('\\'),
                        b'/' => out.push('/'),
                        b'b' => out.push('\u{0008}'),
                        b'f' => out.push('\u{000c}'),
                        b'n' => out.push('\n'),
                        b'r' => out.push('\r'),
                        b't' => out.push('\t'),
                        b'u' => {
                            let code = read_hex4(bytes, pos)?;
                            if (0xD800..=0xDBFF).contains(&code) {
                                if bytes.get(*pos..*pos + 2) == Some(b"\\u") {
                                    *pos += 2;
                                    let lo = read_hex4(bytes, pos)?;
                                    if (0xDC00..=0xDFFF).contains(&lo) {
                                        let cp = 0x10000
                                            + ((code - 0xD800) << 10)
                                            + (lo - 0xDC00);
                                        if let Some(ch) = char::from_u32(cp) {
                                            out.push(ch);
                                        }
                                    }
                                }
                            } else if let Some(ch) = char::from_u32(code) {
                                out.push(ch);
                            }
                        }
                        other => return Err(format!("invalid escape \\{}", other as char)),
                    }
                }
                _ => {
                    let rest = std::str::from_utf8(&bytes[*pos..]).map_err(|e| e.to_string())?;
                    let ch = rest.chars().next().ok_or("invalid utf8")?;
                    out.push(ch);
                    *pos += ch.len_utf8();
                }
            }
        }
        Err("unterminated string".into())
    }

    fn parse_array(bytes: &[u8], pos: &mut usize) -> Result<Json, String> {
        *pos += 1;
        let mut items = Vec::new();
        skip_ws(bytes, pos);
        if bytes.get(*pos) == Some(&b']') {
            *pos += 1;
            return Ok(Json::Arr(items));
        }
        loop {
            items.push(parse_value(bytes, pos)?);
            skip_ws(bytes, pos);
            match bytes.get(*pos) {
                Some(b',') => *pos += 1,
                Some(b']') => {
                    *pos += 1;
                    return Ok(Json::Arr(items));
                }
                _ => return Err(format!("expected , or ] at {pos}")),
            }
        }
    }

    fn parse_object(bytes: &[u8], pos: &mut usize) -> Result<Json, String> {
        *pos += 1;
        let mut entries = Vec::new();
        skip_ws(bytes, pos);
        if bytes.get(*pos) == Some(&b'}') {
            *pos += 1;
            return Ok(Json::Obj(entries));
        }
        loop {
            skip_ws(bytes, pos);
            if bytes.get(*pos) != Some(&b'"') {
                return Err(format!("expected key string at {pos}"));
            }
            let key = parse_string(bytes, pos)?;
            skip_ws(bytes, pos);
            if bytes.get(*pos) != Some(&b':') {
                return Err(format!("expected : at {pos}"));
            }
            *pos += 1;
            let value = parse_value(bytes, pos)?;
            entries.push((key, value));
            skip_ws(bytes, pos);
            match bytes.get(*pos) {
                Some(b',') => *pos += 1,
                Some(b'}') => {
                    *pos += 1;
                    return Ok(Json::Obj(entries));
                }
                _ => return Err(format!("expected , or }} at {pos}")),
            }
        }
    }

    fn parse_number(bytes: &[u8], pos: &mut usize) -> Result<Json, String> {
        let start = *pos;
        if bytes.get(*pos) == Some(&b'-') {
            *pos += 1;
        }
        while *pos < bytes.len() && bytes[*pos].is_ascii_digit() {
            *pos += 1;
        }
        let mut is_float = false;
        if bytes.get(*pos) == Some(&b'.') {
            is_float = true;
            *pos += 1;
            while *pos < bytes.len() && bytes[*pos].is_ascii_digit() {
                *pos += 1;
            }
        }
        if matches!(bytes.get(*pos), Some(b'e') | Some(b'E')) {
            is_float = true;
            *pos += 1;
            if matches!(bytes.get(*pos), Some(b'+') | Some(b'-')) {
                *pos += 1;
            }
            while *pos < bytes.len() && bytes[*pos].is_ascii_digit() {
                *pos += 1;
            }
        }
        let text = std::str::from_utf8(&bytes[start..*pos]).map_err(|e| e.to_string())?;
        if is_float {
            return text.parse::<f64>().map(Json::Float).map_err(|e| e.to_string());
        }
        if text.starts_with('-') {
            return text.parse::<i64>().map(Json::Int).map_err(|e| e.to_string());
        }
        if let Ok(v) = text.parse::<u64>() {
            if v <= i64::MAX as u64 {
                return Ok(Json::Int(v as i64));
            }
            return Ok(Json::UInt(v));
        }
        text.parse::<f64>().map(Json::Float).map_err(|e| e.to_string())
    }
}

fn j_str<'a>(j: &'a Json, key: &str) -> &'a str {
    j.get(key)
        .and_then(|v| v.as_str())
        .unwrap_or_else(|| panic!("missing str key '{key}'"))
}

fn j_opt_str<'a>(j: &'a Json, key: &str) -> Option<&'a str> {
    j.get(key).and_then(|v| v.as_str())
}

fn j_bool(j: &Json, key: &str) -> bool {
    match j.get(key) {
        Some(Json::Bool(b)) => *b,
        _ => panic!("missing bool key '{key}'"),
    }
}

fn j_u32(j: &Json, key: &str) -> u32 {
    j.get(key)
        .and_then(|v| v.as_u64())
        .unwrap_or_else(|| panic!("missing u32 key '{key}'")) as u32
}

fn j_usize(j: &Json, key: &str) -> usize {
    j.get(key)
        .and_then(|v| v.as_u64())
        .unwrap_or_else(|| panic!("missing usize key '{key}'")) as usize
}

fn map_entity_class(s: &str) -> Option<EntityClass> {
    match s {
        "Person" | "PERSON" => Some(EntityClass::Person),
        "Organization" | "ORG" => Some(EntityClass::Org),
        "Place" | "PLACE" => Some(EntityClass::Place),
        "NamedArtifact" | "NAMED_ARTIFACT" => Some(EntityClass::NamedArtifact),
        _ => None,
    }
}

fn map_rel_type(s: &str) -> DiscourseRelationType {
    match s {
        "IDENTITY" => DiscourseRelationType::Identity,
        "APPOSITION" => DiscourseRelationType::Apposition,
        "COPULAR" => DiscourseRelationType::Copular,
        "BRIDGING" => DiscourseRelationType::Bridging,
        "CONTAINMENT" => DiscourseRelationType::Containment,
        _ => DiscourseRelationType::SemanticRelation,
    }
}

fn map_obs_regime(s: &str) -> ObservabilityRegime {
    match s {
        "OMNISCIENT_WRITER_GOLD" => ObservabilityRegime::OmniscientWriterGold,
        "CAUSAL_OBSERVABLE_AT_T" => ObservabilityRegime::CausalObservableAtT,
        _ => ObservabilityRegime::StandardLocal,
    }
}

// ============================================================================
// Loaded Non-Fresh Document Input
// ============================================================================

struct LoadedRawDoc {
    document_id: String,
    root_id: String,
    component_root_id: String,
    source_id: String,
    partition: String,
    text: String,
    text_sha256: String,
    sentence_spans: Vec<(u32, u32)>,
    paragraph_spans: Vec<(u32, u32)>,
    partially_annotated: bool,
    gold_observations: Vec<GoldObservationRecord>,
    raw_relations: Vec<RawDiscourseEdge>,
}

struct Bv2OverlayEntry {
    component_root_id: String,
    m1_edges: Vec<RawDiscourseEdge>,
}

fn load_bv2_nonfresh_overlay(path: &Path) -> BTreeMap<String, Bv2OverlayEntry> {
    assert_no_fresh_path(path);
    let file = fs::File::open(path).expect("open bv2 overlay");
    let reader = BufReader::new(file);
    let mut out = BTreeMap::new();
    for line in reader.lines() {
        let line = line.expect("read line");
        if line.trim().is_empty() {
            continue;
        }
        let j = json_utf16::parse(&line).expect("parse bv2 overlay line");
        let doc_id = j_str(&j, "document_id").to_string();
        let comp_id = j_str(&j, "component_root_id").to_string();
        let mut m1_edges = Vec::new();
        if let Some(arr) = j.get("m1_llm_relationships").and_then(|v| v.as_arr()) {
            for r in arr {
                let lanes = r
                    .get("permitted_lanes")
                    .and_then(|v| v.as_arr())
                    .map(|xs| {
                        xs.iter()
                            .filter_map(|x| x.as_str().map(|s| s.to_string()))
                            .collect()
                    })
                    .unwrap_or_default();
                m1_edges.push(RawDiscourseEdge {
                    relationship_id: j_str(r, "relationship_id").to_string(),
                    source_occ_id: j_str(r, "source_occurrence_id").to_string(),
                    target_occ_id: j_str(r, "target_occurrence_id").to_string(),
                    rel_type: map_rel_type(j_str(r, "normalized_relationship_type")),
                    observability_regime: map_obs_regime(j_str(r, "observability_regime")),
                    annotation_authority: j_str(r, "annotation_authority").to_string(),
                    sentence_distance: j_usize(r, "sentence_distance"),
                    paragraph_distance: j_usize(r, "paragraph_distance"),
                    token_distance: j_usize(r, "token_distance"),
                    causal_lexical_support: j_bool(r, "causal_lexical_support"),
                    permitted_lanes: lanes,
                });
            }
        }
        out.insert(
            doc_id,
            Bv2OverlayEntry {
                component_root_id: comp_id,
                m1_edges,
            },
        );
    }
    out
}

fn load_la02_split_docs(
    op_path: &Path,
    ev_path: &Path,
    overlay: &BTreeMap<String, Bv2OverlayEntry>,
) -> Vec<LoadedRawDoc> {
    assert_no_fresh_path(op_path);
    assert_no_fresh_path(ev_path);

    let mut op_by_id: BTreeMap<String, Json> = BTreeMap::new();
    {
        let f = fs::File::open(op_path).expect("open operational jsonl");
        for line in BufReader::new(f).lines() {
            let line = line.expect("read op line");
            if line.trim().is_empty() {
                continue;
            }
            let j = json_utf16::parse(&line).expect("parse op jsonl");
            let doc_id = j_str(&j, "document_id").to_string();
            op_by_id.insert(doc_id, j);
        }
    }

    let mut docs = Vec::with_capacity(op_by_id.len());
    {
        let f = fs::File::open(ev_path).expect("open evaluator jsonl");
        for line in BufReader::new(f).lines() {
            let line = line.expect("read ev line");
            if line.trim().is_empty() {
                continue;
            }
            let ev = json_utf16::parse(&line).expect("parse ev jsonl");
            let doc_id = j_str(&ev, "document_id").to_string();
            let op = op_by_id
                .remove(&doc_id)
                .unwrap_or_else(|| panic!("missing operational row for {doc_id}"));

            let root_id = j_str(&op, "root_id").to_string();
            let source_id = j_str(&op, "source_id").to_string();
            let partition = j_str(&op, "la02_partition").to_string();
            let text = j_str(&op, "text").to_string();
            let text_sha256 = j_str(&op, "text_sha256").to_string();
            let ev_sha = j_str(&ev, "text_sha256");
            assert_eq!(text_sha256, ev_sha, "op vs ev sha mismatch on {doc_id}");
            let actual_sha = sha256::digest_hex(text.as_bytes());
            assert_eq!(
                text_sha256, actual_sha,
                "actual UTF-8 text sha mismatch on {doc_id}"
            );

            let sentence_spans: Vec<(u32, u32)> = op
                .get("sentences")
                .and_then(|v| v.as_arr())
                .expect("sentences")
                .iter()
                .map(|s| (j_u32(s, "start_byte"), j_u32(s, "end_byte")))
                .collect();
            let paragraph_spans: Vec<(u32, u32)> = op
                .get("paragraphs")
                .and_then(|v| v.as_arr())
                .expect("paragraphs")
                .iter()
                .map(|p| (j_u32(p, "start_byte"), j_u32(p, "end_byte")))
                .collect();

            let cov = j_str(&ev, "coverage_status");
            let partially_annotated = cov == "PARTIALLY_ANNOTATED";

            let mut gold_observations = Vec::new();
            for o in ev
                .get("occurrences")
                .and_then(|v| v.as_arr())
                .expect("occurrences")
            {
                let entity_sup = j_bool(o, "entity_sup");
                let type_sup = j_bool(o, "type_sup");
                let identity_sup = j_bool(o, "identity_sup");
                let ontology_sup = j_bool(o, "ontology_sup");
                let dv_disp = j_str(o, "dv_disposition");
                let mapped_type = j_opt_str(o, "mapped_label").and_then(map_entity_class);

                let entity_target = if entity_sup {
                    Some(true)
                } else if dv_disp == "KNOWN_OUT_OF_TASK_VALUE" {
                    Some(false)
                } else {
                    None
                };
                let ontology_supported = if entity_sup { Some(ontology_sup) } else { None };

                gold_observations.push(GoldObservationRecord {
                    observation_id: j_str(o, "occurrence_id").to_string(),
                    start_byte: j_u32(o, "start_byte"),
                    end_byte: j_u32(o, "end_byte"),
                    surface_text: j_str(o, "surface_text").to_string(),
                    native_label: j_str(o, "native_label").to_string(),
                    mention_kind: j_str(o, "mention_kind").to_string(),
                    mapped_type,
                    entity_target,
                    entity_supervision_available: entity_sup,
                    type_supervision_available: type_sup,
                    identity_supervision_available: identity_sup,
                    ontology_supported,
                    annotation_authority: j_str(o, "authority").to_string(),
                    coverage_status: cov.to_string(),
                    identity_cluster_id: j_opt_str(o, "cluster_id").map(|s| s.to_string()),
                    nesting_depth: j_usize(o, "nesting_depth") as u16,
                });
            }

            let mut raw_relations = Vec::new();
            for r in ev
                .get("relationships")
                .and_then(|v| v.as_arr())
                .expect("relationships")
            {
                raw_relations.push(RawDiscourseEdge {
                    relationship_id: j_str(r, "relationship_id").to_string(),
                    source_occ_id: j_str(r, "src_id").to_string(),
                    target_occ_id: j_str(r, "tgt_id").to_string(),
                    rel_type: map_rel_type(j_str(r, "norm_type")),
                    observability_regime: ObservabilityRegime::StandardLocal,
                    annotation_authority: j_str(r, "authority").to_string(),
                    sentence_distance: j_usize(r, "sent_dist"),
                    paragraph_distance: j_usize(r, "par_dist"),
                    token_distance: j_usize(r, "tok_dist"),
                    causal_lexical_support: false,
                    permitted_lanes: Vec::new(),
                });
            }

            let ov = overlay
                .get(&doc_id)
                .unwrap_or_else(|| panic!("missing bv2 overlay for {doc_id}"));
            raw_relations.extend(ov.m1_edges.iter().cloned());

            docs.push(LoadedRawDoc {
                document_id: doc_id,
                root_id,
                component_root_id: ov.component_root_id.clone(),
                source_id,
                partition,
                text,
                text_sha256,
                sentence_spans,
                paragraph_spans,
                partially_annotated,
                gold_observations,
                raw_relations,
            });
        }
    }
    assert!(op_by_id.is_empty(), "unmatched operational rows");
    docs
}

// ============================================================================
// Supplemental W1 & W2 Scientific Diagnostics
// ============================================================================

fn outcome_key(o: CandidateEvalOutcome) -> &'static str {
    match o {
        CandidateEvalOutcome::HitExactTyped => "HIT_EXACT_TYPED",
        CandidateEvalOutcome::HitExactOoo => "HIT_EXACT_OOO",
        CandidateEvalOutcome::MisTyped => "MIS_TYPED",
        CandidateEvalOutcome::DeferredUnknown => "DEFERRED_UNKNOWN",
        CandidateEvalOutcome::MisroutedToOoo => "MISROUTED_TO_OOO",
        CandidateEvalOutcome::FalseNegativeUnproposed => "FN_UNPROPOSED",
        CandidateEvalOutcome::FalseNegativeBelowTauExist => "FN_BELOW_TAU_EXIST",
        CandidateEvalOutcome::FalseNegativeBc1Pruned => "FN_BC1_PRUNED",
        CandidateEvalOutcome::FalsePositivePartialBoundary => "FP_PARTIAL_BOUNDARY",
        CandidateEvalOutcome::FalsePositiveExpandedBoundary => "FP_EXPANDED_BOUNDARY",
        CandidateEvalOutcome::FalsePositiveBackground => "FP_BACKGROUND",
        CandidateEvalOutcome::UnannotatedUnknownStatus => "UNANNOTATED_UNKNOWN_STATUS",
        CandidateEvalOutcome::OutOfTaskOrNonEntityTrueNeg => "TN_OUT_OF_TASK_OR_NON_ENTITY",
    }
}

fn is_opportunity_outcome(o: CandidateEvalOutcome) -> bool {
    matches!(
        o,
        CandidateEvalOutcome::MisTyped
            | CandidateEvalOutcome::DeferredUnknown
            | CandidateEvalOutcome::MisroutedToOoo
            | CandidateEvalOutcome::FalseNegativeUnproposed
            | CandidateEvalOutcome::FalseNegativeBelowTauExist
            | CandidateEvalOutcome::FalseNegativeBc1Pruned
    )
}

fn compute_w1_supplemental(docs: &[Wm01aRecognizedDoc], arm: RecognitionPolicyArm) -> Json {
    let mut opp_by_outcome_witness: BTreeMap<&'static str, BTreeMap<&'static str, usize>> =
        BTreeMap::new();
    let mut cue_correct_typed = 0usize;
    let mut cue_wrong_typed = 0usize;
    let mut cue_tied = 0usize;
    let mut cue_no_op_witness = 0usize;

    let mut nested_hits = 0usize;
    let mut nested_misses = 0usize;
    let mut flat_hits = 0usize;
    let mut flat_misses = 0usize;

    let mut min_witness_hist: BTreeMap<String, [usize; 3]> = BTreeMap::new(); // [total, majority_correct, majority_wrong]

    // Surface twin detail (typed gold only)
    let mut twin_map: BTreeMap<String, Vec<(Option<EntityClass>, bool, bool)>> = BTreeMap::new();

    for doc in docs {
        let mut obs_to_cand: BTreeMap<&str, usize> = BTreeMap::new();
        let mut cluster_members: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
        for (ci, c) in doc.candidates.iter().enumerate() {
            if let Some(oid) = c.gold_obs_id.as_deref() {
                obs_to_cand.insert(oid, ci);
            }
            if let Some(cid) = c.identity_cluster_id.as_deref() {
                cluster_members.entry(cid).or_default().push(ci);
            }
        }
        let mut edge_adj: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
        for e in &doc.relations {
            if matches!(
                e.rel_type,
                DiscourseRelationType::Identity
                    | DiscourseRelationType::Apposition
                    | DiscourseRelationType::Copular
                    | DiscourseRelationType::Bridging
            ) {
                if let (Some(&si), Some(&ti)) = (
                    obs_to_cand.get(e.source_occ_id.as_str()),
                    obs_to_cand.get(e.target_occ_id.as_str()),
                ) {
                    if si != ti {
                        edge_adj.entry(si).or_default().push(ti);
                        edge_adj.entry(ti).or_default().push(si);
                    }
                }
            }
        }

        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.is_gold_entity {
                continue;
            }
            let out = c.outcome_for(arm);
            let is_hit = matches!(
                out,
                CandidateEvalOutcome::HitExactTyped | CandidateEvalOutcome::HitExactOoo
            );
            if c.nesting_depth > 0 {
                if is_hit {
                    nested_hits += 1;
                } else {
                    nested_misses += 1;
                }
            } else if is_hit {
                flat_hits += 1;
            } else {
                flat_misses += 1;
            }

            let mut witnesses: BTreeSet<usize> = BTreeSet::new();
            if let Some(cid) = c.identity_cluster_id.as_deref() {
                if let Some(ms) = cluster_members.get(cid) {
                    for &mi in ms {
                        if mi != ci {
                            witnesses.insert(mi);
                        }
                    }
                }
            }
            if let Some(nbs) = edge_adj.get(&ci) {
                for &nb in nbs {
                    if nb != ci {
                        witnesses.insert(nb);
                    }
                }
            }

            let has_remote_gold = witnesses
                .iter()
                .any(|&wi| doc.candidates[wi].sentence_id != c.sentence_id);
            let has_remote_op = witnesses.iter().any(|&wi| {
                let w = &doc.candidates[wi];
                w.sentence_id != c.sentence_id
                    && matches!(w.disposition_for(arm), RecognitionDisposition::EntityTyped(_))
            });
            twin_map
                .entry(c.surface_text.to_ascii_lowercase())
                .or_default()
                .push((c.gold_mapped_type, has_remote_gold, has_remote_op));

            if !is_opportunity_outcome(out) {
                continue;
            }

            let mut votes: BTreeMap<EntityClass, usize> = BTreeMap::new();
            let mut op_witness_count = 0usize;
            let mut min_sd: Option<usize> = None;
            let mut has_gold_w = false;
            for &wi in &witnesses {
                has_gold_w = true;
                let w = &doc.candidates[wi];
                if let RecognitionDisposition::EntityTyped(cls) = w.disposition_for(arm) {
                    *votes.entry(cls).or_insert(0) += 1;
                    op_witness_count += 1;
                    let sd = (c.sentence_id as isize - w.sentence_id as isize).unsigned_abs();
                    min_sd = Some(min_sd.map_or(sd, |m| m.min(sd)));
                }
            }

            let reach_k = if votes.len() > 1 {
                "CONTRADICTORY_OPERATIONAL_WITNESS"
            } else if let Some(sd) = min_sd {
                if sd == 0 {
                    "OPERATIONAL_WITNESS_SAME_SENTENCE"
                } else if sd <= 3 {
                    "OPERATIONAL_WITNESS_ENLARGED_WINDOW_W3"
                } else {
                    "OPERATIONAL_WITNESS_LONG_RANGE"
                }
            } else if has_gold_w {
                "POTENTIAL_GOLD_WITNESS_ONLY"
            } else {
                "NO_WITNESS"
            };
            *opp_by_outcome_witness
                .entry(outcome_key(out))
                .or_default()
                .entry(reach_k)
                .or_insert(0) += 1;

            if c.is_gold_typed {
                let gt = c.gold_mapped_type.unwrap();
                let bucket = match op_witness_count {
                    0 => "k0_no_op_witness",
                    1 => "k1",
                    2 => "k2",
                    3 => "k3",
                    _ => "k_ge_4",
                };
                let entry = min_witness_hist.entry(bucket.to_string()).or_insert([0, 0, 0]);
                entry[0] += 1;

                if votes.is_empty() {
                    cue_no_op_witness += 1;
                } else {
                    let max_v = *votes.values().max().unwrap();
                    let winners: Vec<EntityClass> = votes
                        .iter()
                        .filter(|&(_, &cnt)| cnt == max_v)
                        .map(|(&cls, _)| cls)
                        .collect();
                    if winners.len() > 1 {
                        cue_tied += 1;
                    } else if winners[0] == gt {
                        cue_correct_typed += 1;
                        entry[1] += 1;
                    } else {
                        cue_wrong_typed += 1;
                        entry[2] += 1;
                    }
                }
            }
        }
    }

    let mut typed_twin_groups = 0usize;
    let mut typed_twin_occ = 0usize;
    let mut typed_twin_remote_gold = 0usize;
    let mut typed_twin_remote_op = 0usize;
    for occs in twin_map.values() {
        let distinct_typed: BTreeSet<EntityClass> =
            occs.iter().filter_map(|&(t, _, _)| t).collect();
        if distinct_typed.len() > 1 {
            typed_twin_groups += 1;
            typed_twin_occ += occs.len();
            typed_twin_remote_gold += occs.iter().filter(|&&(_, g, _)| g).count();
            typed_twin_remote_op += occs.iter().filter(|&&(_, _, o)| o).count();
        }
    }

    let mut matrix_j = Json::obj();
    for (out_k, inner) in opp_by_outcome_witness {
        let mut ij = Json::obj();
        for (rk, cnt) in inner {
            ij = ij.put(rk, cnt);
        }
        matrix_j = matrix_j.put(out_k, ij);
    }
    let mut mw_j = Json::obj();
    for (bk, arr) in min_witness_hist {
        mw_j = mw_j.put(
            &bk,
            Json::obj()
                .put("opportunities", arr[0])
                .put("majority_correct_gold_type", arr[1])
                .put("majority_wrong_gold_type", arr[2]),
        );
    }

    Json::obj()
        .put("opportunity_by_outcome_and_witness", matrix_j)
        .put(
            "typed_opportunity_witness_cue_fidelity",
            Json::obj()
                .put("majority_correct_gold_type", cue_correct_typed)
                .put("majority_wrong_gold_type_contradiction", cue_wrong_typed)
                .put("tied_operational_witness", cue_tied)
                .put("no_operational_witness", cue_no_op_witness),
        )
        .put("minimum_witness_opportunity_histogram", mw_j)
        .put(
            "nesting_hit_miss",
            Json::obj()
                .put("nested_hits", nested_hits)
                .put("nested_misses", nested_misses)
                .put("flat_hits", flat_hits)
                .put("flat_misses", flat_misses),
        )
        .put(
            "typed_controlled_twins",
            Json::obj()
                .put("groups_ge2_distinct_k4_types", typed_twin_groups)
                .put("occurrences", typed_twin_occ)
                .put("with_remote_gold_witness", typed_twin_remote_gold)
                .put("with_remote_operational_witness", typed_twin_remote_op),
        )
}

fn compute_anchor_frontier(docs: &[Wm01aRecognizedDoc], arm: RecognitionPolicyArm) -> Json {
    let mut bands = Vec::new();
    for &(label, min_q, min_tp) in &[
        ("all_typed_predictions", 0.0, 0.0),
        ("q_ge_0.50_tp_ge_0.60", 0.50, 0.60),
        ("q_ge_0.75_tp_ge_0.80", 0.75, 0.80),
        ("q_ge_0.85_tp_ge_0.90", 0.85, 0.90),
    ] {
        let mut pred_total = 0usize;
        let mut unannotated_pred = 0usize;
        let mut joint_tp = 0usize;
        let mut span_tp = 0usize;
        let mut gold_typed_total = 0usize;
        for doc in docs {
            for c in &doc.candidates {
                if c.is_gold_typed {
                    gold_typed_total += 1;
                }
                if let RecognitionDisposition::EntityTyped(pred_cls) = c.disposition_for(arm) {
                    let (q, tp) = c
                        .diag
                        .as_ref()
                        .map_or((0.0, 0.0), |d| (d.calibrated_admission_prob_or_q(), d.best_type_prob));
                    if q >= min_q && tp >= min_tp {
                        pred_total += 1;
                        if c.is_gold_entity {
                            span_tp += 1;
                            if c.gold_mapped_type == Some(pred_cls) {
                                joint_tp += 1;
                            }
                        } else if doc.partially_annotated && !c.overlaps_gold_entity {
                            unannotated_pred += 1;
                        }
                    }
                }
            }
        }
        let prec_cons = joint_tp as f64 / pred_total.max(1) as f64;
        let prec_ver = joint_tp as f64 / pred_total.saturating_sub(unannotated_pred).max(1) as f64;
        let recall = joint_tp as f64 / gold_typed_total.max(1) as f64;
        bands.push(
            Json::obj()
                .put("band", label)
                .put("min_q", min_q)
                .put("min_best_type_prob", min_tp)
                .put("pred_typed", pred_total)
                .put("span_tp", span_tp)
                .put("joint_tp", joint_tp)
                .put("unannotated_pred", unannotated_pred)
                .put("gold_typed", gold_typed_total)
                .put("joint_precision_conservative", prec_cons)
                .put("joint_precision_verified_only", prec_ver)
                .put("joint_recall", recall),
        );
    }
    Json::Arr(bands)
}

trait DiagProbExt {
    fn calibrated_admission_prob_or_q(&self) -> f64;
}
impl DiagProbExt for DvRv01DiagnosticCandidate {
    fn calibrated_admission_prob_or_q(&self) -> f64 {
        self.q
    }
}

fn compute_k_capped_l3_curve(docs: &[Wm01aRecognizedDoc], arm: RecognitionPolicyArm) -> Json {
    let mut rows = Vec::new();
    for max_k in [0usize, 1, 2, 3, usize::MAX] {
        let mut gold_typed = 0usize;
        let mut pred_typed = 0usize;
        let mut joint_tp = 0usize;
        let mut unann = 0usize;

        for doc in docs {
            let mut disps: Vec<RecognitionDisposition> =
                doc.candidates.iter().map(|c| c.disposition_for(arm)).collect();
            if max_k > 0 {
                let mut cluster_members: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
                let mut obs_to_idx: BTreeMap<&str, usize> = BTreeMap::new();
                for (i, c) in doc.candidates.iter().enumerate() {
                    if let Some(oid) = c.gold_obs_id.as_deref() {
                        obs_to_idx.insert(oid, i);
                    }
                    if let Some(cid) = c.identity_cluster_id.as_deref() {
                        cluster_members.entry(cid).or_default().push(i);
                    }
                }
                let mut adj: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
                for e in &doc.relations {
                    if matches!(
                        e.rel_type,
                        DiscourseRelationType::Identity
                            | DiscourseRelationType::Apposition
                            | DiscourseRelationType::Copular
                    ) {
                        if let (Some(&si), Some(&ti)) = (
                            obs_to_idx.get(e.source_occ_id.as_str()),
                            obs_to_idx.get(e.target_occ_id.as_str()),
                        ) {
                            if si != ti {
                                adj.entry(si).or_default().push(ti);
                                adj.entry(ti).or_default().push(si);
                            }
                        }
                    }
                }

                let orig = disps.clone();
                for (i, c) in doc.candidates.iter().enumerate() {
                    if !c.is_gold_entity
                        || c.accessibility_residual != AccessibilityResidual::AccessibleExact
                    {
                        continue;
                    }
                    let needs_repair = matches!(
                        orig[i],
                        RecognitionDisposition::NonEntity
                            | RecognitionDisposition::EntityTypeUnknown
                            | RecognitionDisposition::EntityOutOfOntology
                    );
                    if !needs_repair {
                        continue;
                    }
                    let mut all_w: BTreeSet<usize> = BTreeSet::new();
                    if let Some(cid) = c.identity_cluster_id.as_deref() {
                        if let Some(ms) = cluster_members.get(cid) {
                            for &mi in ms {
                                if mi != i {
                                    all_w.insert(mi);
                                }
                            }
                        }
                    }
                    if let Some(nbs) = adj.get(&i) {
                        for &nb in nbs {
                            if nb != i {
                                all_w.insert(nb);
                            }
                        }
                    }
                    // Take up to max_k nearest operational witnesses by byte distance
                    let mut op_w: Vec<(u32, EntityClass)> = all_w
                        .into_iter()
                        .filter_map(|wi| {
                            if let RecognitionDisposition::EntityTyped(cls) = orig[wi] {
                                let d = c.start_byte.abs_diff(doc.candidates[wi].start_byte);
                                Some((d, cls))
                            } else {
                                None
                            }
                        })
                        .collect();
                    op_w.sort_by_key(|x| x.0);
                    let mut votes: BTreeMap<EntityClass, usize> = BTreeMap::new();
                    for &(_, cls) in op_w.iter().take(max_k) {
                        *votes.entry(cls).or_insert(0) += 1;
                    }
                    if let Some((&best_cls, _)) = votes
                        .iter()
                        .max_by(|a, b| a.1.cmp(b.1).then_with(|| a.0.cmp(b.0)))
                    {
                        disps[i] = RecognitionDisposition::EntityTyped(best_cls);
                    }
                }
            }

            for (i, c) in doc.candidates.iter().enumerate() {
                if c.is_gold_typed {
                    gold_typed += 1;
                }
                if disps[i].is_admitted_entity() && !c.is_gold_entity && doc.partially_annotated && !c.overlaps_gold_entity {
                    unann += 1;
                }
                if let RecognitionDisposition::EntityTyped(pcls) = disps[i] {
                    pred_typed += 1;
                    if c.is_gold_typed && c.gold_mapped_type == Some(pcls) {
                        joint_tp += 1;
                    }
                }
            }
        }
        let jp = joint_tp as f64 / pred_typed.max(1) as f64;
        let jr = joint_tp as f64 / gold_typed.max(1) as f64;
        let jf1 = if jp + jr > 0.0 {
            2.0 * jp * jr / (jp + jr)
        } else {
            0.0
        };
        let label = if max_k == usize::MAX {
            "all".to_string()
        } else {
            format!("k_le_{max_k}")
        };
        rows.push(
            Json::obj()
                .put("cap", label)
                .put("joint_tp", joint_tp)
                .put("pred_typed", pred_typed)
                .put("gold_typed", gold_typed)
                .put("unannotated_pred", unann)
                .put("joint_precision_conservative", jp)
                .put("joint_recall", jr)
                .put("joint_f1", jf1),
        );
    }
    Json::Arr(rows)
}

// ============================================================================
// Main Orchestrator (`W0.4 -> W1 -> W2`)
// ============================================================================

fn main() {
    let t_total = Instant::now();
    let rv01_root = Path::new(RV01_ROOT);
    let wm01a_root = Path::new(WM01A_ROOT);
    let la02_view = Path::new(LA02_VIEW_ROOT);

    // ------------------------------------------------------------------------
    // 1. W0.1–W0.5 Revalidation & W0.4 Generation Binding (GenerationLifecycleManager)
    // ------------------------------------------------------------------------
    let t_gen = Instant::now();
    let mut mgr = GenerationLifecycleManager::new();
    let verifier = HashMapScalarRefVerifier::default();

    let dv7_src = GenerationSource::File {
        path: PathBuf::from(DV7_FROZEN_CAP_PATH),
        expected_sha256: Some(DV7_EXPECTED_SHA256.to_string()),
        format_hint: Some(SourceAbiFormat::Dv7Cap01),
    };
    let ek01_src = GenerationSource::File {
        path: PathBuf::from(EK01_FROZEN_BIN_PATH),
        expected_sha256: Some(EK01_EXPECTED_SHA256.to_string()),
        format_hint: Some(SourceAbiFormat::DvEkGen1),
    };

    // Activate & verify DV7, then verify EK01 and atomically restore DV7
    let dv7_mat = mgr
        .load_and_activate(&dv7_src, Some(&verifier))
        .expect("validate + activate DV7");
    let ek01_mat = mgr
        .load_and_activate(&ek01_src, Some(&verifier))
        .expect("validate + verify EK01");
    let restored_dv7 = mgr
        .restore_previous()
        .expect("restore DV7 as active generation");
    assert_eq!(
        restored_dv7.gen.generation_sha256,
        dv7_mat.gen.generation_sha256
    );
    let active_dv7 = mgr.active().expect("active DV7").clone();
    let (univ, cap) = active_dv7.gen.to_dv7_universe_and_capsule();
    assert!(cap.cfg.use_deferral, "DV7 official must have deferral ON");

    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let tables = KernelTables::build(&univ, LookupBackend::DenseHybrid);
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    let gen_bind_ms = t_gen.elapsed().as_secs_f64() * 1000.0;

    // Verify W0.1-W0.5 parent receipts & overlays (strictly non-fresh)
    let p_bank_bind = wm01a_root.join("receipts\\BANK-CONSUMER-BINDING.json");
    let p_overlay = wm01a_root.join("contracts\\CROSS-BANK-CONSUMER-OVERLAY.json");
    let p_precommit = wm01a_root.join("contracts\\STATISTICAL-PRECOMMITMENT.json");
    let p_pop_man = wm01a_root.join("receipts\\POPULATION-AND-EXPOSURE-MANIFEST.json");
    let p_auth_rcpt = rv01_root.join("receipts\\WM01A-CONSUMER-AUTHORITY-RECEIPT.json");
    let p_bv2_overlay = Path::new(BV2_NONFRESH_OVERLAY_PATH);

    let (bank_bind_bytes, bank_bind_sha) = sha256_file_guarded(&p_bank_bind);
    let (overlay_bytes, overlay_sha) = sha256_file_guarded(&p_overlay);
    let (precommit_bytes, precommit_sha) = sha256_file_guarded(&p_precommit);
    let (pop_man_bytes, pop_man_sha) = sha256_file_guarded(&p_pop_man);
    let (auth_rcpt_bytes, auth_rcpt_sha) = sha256_file_guarded(&p_auth_rcpt);
    let (bv2_ov_bytes, bv2_ov_sha) = sha256_file_guarded(p_bv2_overlay);

    let bank_bind_j = json_utf16::parse(&read_text_guarded(&p_bank_bind)).unwrap();
    assert_eq!(j_usize(&bank_bind_j, "physical_integrity_files_verified"), 39);
    assert_eq!(j_usize(&bank_bind_j, "physical_integrity_mismatches"), 0);
    let precommit_j = json_utf16::parse(&read_text_guarded(&p_precommit)).unwrap();
    let precommit_delta_pp = precommit_j
        .get("minimum_meaningful_opportunity_reference")
        .and_then(|m| m.get("aggregate_oracle_f1_delta_pp"))
        .and_then(|v| v.as_f64())
        .unwrap();
    assert!((precommit_delta_pp - PRECOMMITTED_ORACLE_DELTA_PP).abs() < 1e-12);

    // ------------------------------------------------------------------------
    // 2. Load Non-Fresh LA-02 DA-REG (326) + DA-SELECT (164) & BV2 Overlay
    // ------------------------------------------------------------------------
    let bv2_overlay = load_bv2_nonfresh_overlay(p_bv2_overlay);
    let raw_da_reg = load_la02_split_docs(
        &la02_view.join("da_reg_operational.jsonl"),
        &la02_view.join("evaluator_only\\da_reg_evaluator.jsonl"),
        &bv2_overlay,
    );
    let raw_da_sel_all = load_la02_split_docs(
        &la02_view.join("da_select_operational.jsonl"),
        &la02_view.join("evaluator_only\\da_select_evaluator.jsonl"),
        &bv2_overlay,
    );
    assert_eq!(raw_da_reg.len(), 326, "must load exactly 326 DA-REG docs");
    assert_eq!(
        raw_da_sel_all.len(),
        164,
        "must load exactly 164 LA-02 canonical DA-SELECT docs"
    );

    // ------------------------------------------------------------------------
    // 3. Consumer Firewall Self-Tests (Quarantined 4, DA-FRESH, SciER, Re2)
    // ------------------------------------------------------------------------
    let consumer = Wm01aConsumer {
        quarantine_policy: ConsumerQuarantinePolicy::StrictCrossBankComponentQuarantine,
    };
    assert!(consumer
        .validate_doc_authority("probe", "atlas:source:re-docred:v1", "DA-FRESH")
        .is_err());
    assert!(consumer
        .validate_doc_authority("probe", "atlas:source:scier:acl2024", "DA-SELECT")
        .is_err());
    assert!(consumer
        .validate_doc_authority("probe", "atlas:source:re2:v1", "DA-SELECT")
        .is_err());
    assert!(consumer
        .validate_doc_authority(
            GUM_COURT_MENTAL_EXCLUDED,
            "atlas:source:gum:v12.2.0",
            "DA-REG"
        )
        .is_err());

    let mut quarantined_rejected_ids = Vec::new();
    let mut raw_da_sel_clean = Vec::with_capacity(160);
    for d in raw_da_sel_all {
        if consumer
            .validate_doc_authority(&d.document_id, &d.source_id, &d.partition)
            .is_err()
        {
            assert!(DV2_COMP_FRESH_TAINTED_DA_SELECT_4.contains(&d.document_id.as_str()));
            quarantined_rejected_ids.push(d.document_id);
        } else {
            raw_da_sel_clean.push(d);
        }
    }
    quarantined_rejected_ids.sort();
    assert_eq!(quarantined_rejected_ids.len(), 4);
    assert_eq!(raw_da_sel_clean.len(), 160);

    // ------------------------------------------------------------------------
    // 4. Execute DiagnosticAllHeads (OfficialDeferralOn + OA10) & Bind All 486 Docs
    // ------------------------------------------------------------------------
    let t_infer = Instant::now();
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let mut parity_verified_with_diagnose_fn = false;

    let mut run_and_bind = |raw_docs: &[LoadedRawDoc]| -> (Vec<Wm01aRecognizedDoc>, usize, usize) {
        let mut bound_docs = Vec::with_capacity(raw_docs.len());
        let mut total_cands = 0usize;
        let mut total_stripped_llm = 0usize;
        for rd in raw_docs {
            let (off_recs, off_sum) = DiagnosticAllHeads::collect_all_heads(
                &rd.text,
                &rd.document_id,
                &sys,
                &cap,
                &tables,
                DeferralPolicy::DeferralOn,
                &mut frontend,
                &mut doc_cache,
            );
            let (oa10_recs, oa10_sum) = DiagnosticAllHeads::collect_all_heads(
                &rd.text,
                &rd.document_id,
                &sys,
                &cap,
                &tables,
                DeferralPolicy::DeferralOffOa10,
                &mut frontend,
                &mut doc_cache,
            );
            assert_eq!(off_recs.len(), oa10_recs.len());
            assert_eq!(off_recs.len(), frontend.spans.len());
            assert_eq!(off_sum.n_candidates, oa10_sum.n_candidates);
            assert_eq!(oa10_sum.n_deferred_type_unknown, 0);

            if !parity_verified_with_diagnose_fn {
                let (diag_ref, _, _, _) =
                    diagnose_document_with_capsule(&rd.text, &sys, &univ, &cap);
                assert_eq!(diag_ref.len(), off_recs.len());
                for ((dr, orec), oa10r) in
                    diag_ref.iter().zip(off_recs.iter()).zip(oa10_recs.iter())
                {
                    assert_eq!(dr.start_byte, orec.start_byte);
                    assert_eq!(dr.end_byte, orec.end_byte);
                    assert_eq!(dr.q.to_bits(), orec.calibrated_admission_prob.to_bits());
                    assert_eq!(dr.u.to_bits(), orec.ontology_support_prob.to_bits());
                    assert_eq!(dr.official_disposition, orec.final_recognition_decision);
                    assert_eq!(dr.oa10_disposition, oa10r.final_recognition_decision);
                }
                parity_verified_with_diagnose_fn = true;
            }

            let raw_p6 =
                sys.propose_p6_raw(&rd.text, &frontend.toks, policy, -4.0, true, true, true);
            let raw_p6_spans: Vec<(u32, u32)> = raw_p6
                .iter()
                .map(|c| (c.span.start_byte, c.span.end_byte))
                .collect();

            let mut diag_cands = Vec::with_capacity(off_recs.len());
            for ((off_r, oa10_r), sp) in off_recs
                .iter()
                .zip(oa10_recs.iter())
                .zip(frontend.spans.iter())
            {
                assert_eq!(off_r.start_byte, sp.start_byte);
                assert_eq!(off_r.end_byte, sp.end_byte);
                assert_eq!(oa10_r.start_byte, sp.start_byte);
                assert_eq!(oa10_r.end_byte, sp.end_byte);
                diag_cands.push(DvRv01DiagnosticCandidate::from_diagnostic_pair(
                    off_r,
                    oa10_r,
                    sp.sentence_id,
                ));
            }
            total_cands += diag_cands.len();

            let raw_input = RawConsumerDocInput {
                document_id: &rd.document_id,
                root_id: &rd.root_id,
                component_root_id: &rd.component_root_id,
                source_id: &rd.source_id,
                partition: &rd.partition,
                text: &rd.text,
                claimed_text_sha256: &rd.text_sha256,
                sentence_spans: rd.sentence_spans.clone(),
                paragraph_spans: rd.paragraph_spans.clone(),
                partially_annotated: rd.partially_annotated,
                diagnostic_candidates: diag_cands,
                raw_p6_spans,
                token_spans: frontend.toks.clone(),
                gold_observations: rd.gold_observations.clone(),
                raw_relations: rd.raw_relations.clone(),
            };
            let bound = consumer.bind_document(raw_input).expect("bind_document");
            total_stripped_llm += bound.stripped_llm_edges;
            bound_docs.push(bound);
        }
        (bound_docs, total_cands, total_stripped_llm)
    };

    let (bound_da_reg, reg_cands, reg_stripped_llm) = run_and_bind(&raw_da_reg);
    let (bound_da_sel, sel_cands, sel_stripped_llm) = run_and_bind(&raw_da_sel_clean);
    let infer_ms = t_infer.elapsed().as_secs_f64() * 1000.0;

    assert!(parity_verified_with_diagnose_fn);
    assert_eq!(reg_stripped_llm, 0);
    assert_eq!(
        sel_stripped_llm, 1285,
        "must strip exact 1,285 M1_LLM_ASSISTED Re2 edges"
    );

    let mut bound_combined = Vec::with_capacity(bound_da_reg.len() + bound_da_sel.len());
    bound_combined.extend(bound_da_reg.iter().cloned());
    bound_combined.extend(bound_da_sel.iter().cloned());

    // Verify zero CRAFT K4 NE positives across all bound CRAFT docs
    let mut craft_k4_positives = 0usize;
    let mut craft_role_breakdown: BTreeMap<&'static str, usize> = BTreeMap::new();
    for d in &bound_da_sel {
        if d.source_id.contains("craft") {
            for g in &d.gold_observations {
                if g.type_supervision_available || g.mapped_type.is_some() {
                    craft_k4_positives += 1;
                }
            }
            for c in &d.candidates {
                if let Some(role) = c.craft_role {
                    *craft_role_breakdown.entry(role.as_str()).or_insert(0) += 1;
                }
            }
        }
    }
    assert_eq!(craft_k4_positives, 0);

    // Split DA-SELECT into Re-DocRED (154) and CRAFT (6) for honest reporting
    let bound_sel_redocred: Vec<Wm01aRecognizedDoc> = bound_da_sel
        .iter()
        .filter(|d| d.source_id.contains("re-docred"))
        .cloned()
        .collect();
    let bound_sel_craft: Vec<Wm01aRecognizedDoc> = bound_da_sel
        .iter()
        .filter(|d| d.source_id.contains("craft"))
        .cloned()
        .collect();
    let bound_reg_gum: Vec<Wm01aRecognizedDoc> = bound_da_reg
        .iter()
        .filter(|d| d.source_id.contains("gum"))
        .cloned()
        .collect();
    let bound_reg_litbank: Vec<Wm01aRecognizedDoc> = bound_da_reg
        .iter()
        .filter(|d| d.source_id.contains("litbank"))
        .cloned()
        .collect();
    assert_eq!(bound_sel_redocred.len(), 154);
    assert_eq!(bound_sel_craft.len(), 6);
    assert_eq!(bound_reg_gum.len(), 226);
    assert_eq!(bound_reg_litbank.len(), 100);

    // ------------------------------------------------------------------------
    // 5. Emit WM01A-GENERATION-BINDING.json & WM01A-RESUMPTION-RECEIPT.json
    // ------------------------------------------------------------------------
    let dv7_bd = active_dv7.dv7_breakdown.as_ref().expect("dv7 breakdown");
    let dv7_fp = active_dv7.state_footprint_bytes();
    let gen_binding_json = Json::obj()
        .put("contract", "wm01a.generation-binding/v1")
        .put("parent_hold_run_key", PARENT_HOLD_RUN_KEY)
        .put("previous_wa_g1_status", "FAIL_BLOCKER")
        .put("current_wa_g1_status", "PASS")
        .put("silent_waiver_applied", false)
        .put("lifecycle_manager", "GenerationLifecycleManager")
        .put("generation_bind_ms", gen_bind_ms)
        .put("diagnostic_inference_ms", infer_ms)
        .put(
            "dv7_active_generation",
            Json::obj()
                .put("generation_id", active_dv7.generation_id.clone())
                .put("path", DV7_FROZEN_CAP_PATH)
                .put("file_sha256", active_dv7.gen.generation_sha256.clone())
                .put("actual_bytes", dv7_bd.actual_total_bytes)
                .put("ledger_bytes", dv7_bd.ledger_reported_bytes)
                .put("ledger_delta_bytes", dv7_bd.total_ledger_delta as i64)
                .put("dim_base", active_dv7.namespace_summary.dim_base)
                .put("dim_rf3", active_dv7.namespace_summary.dim_rf3)
                .put("dim_rf1", active_dv7.namespace_summary.dim_rf1)
                .put("total_keys", active_dv7.namespace_summary.total_keys)
                .put("base_sha256", active_dv7.namespace_summary.base_sha256.clone())
                .put("rf3_sha256", active_dv7.namespace_summary.rf3_sha256.clone())
                .put("rf1_sha256", active_dv7.namespace_summary.rf1_sha256.clone())
                .put("tau_exist", active_dv7.gen.cal.tau_exist)
                .put("tau_u", active_dv7.gen.tau_u)
                .put("tau_defer", active_dv7.gen.deferral.tau_defer)
                .put("official_use_deferral", active_dv7.gen.cfg.use_deferral)
                .put("comparator_oa10_use_deferral", false)
                .put(
                    "parity_verified_against_ref",
                    active_dv7
                        .gen
                        .parity_verified_against_ref
                        .clone()
                        .unwrap_or_default(),
                )
                .put("materialized_bytes", dv7_fp.total_materialized_bytes),
        )
        .put(
            "ek01_verified_sibling",
            Json::obj()
                .put("generation_id", ek01_mat.generation_id.clone())
                .put("path", EK01_FROZEN_BIN_PATH)
                .put("file_sha256", ek01_mat.gen.generation_sha256.clone())
                .put("dim_base", ek01_mat.namespace_summary.dim_base)
                .put(
                    "parity_verified_against_ref",
                    ek01_mat
                        .gen
                        .parity_verified_against_ref
                        .clone()
                        .unwrap_or_default(),
                ),
        )
        .put(
            "diagnostic_parity_checks",
            Json::obj()
                .put("diagnostic_all_heads_vs_diagnose_capsule_exact", parity_verified_with_diagnose_fn)
                .put("oa10_zero_deferral_verified", true)
                .put("da_reg_candidates_scored", reg_cands)
                .put("da_select_clean_candidates_scored", sel_cands),
        )
        .put("lifecycle_audit_events", mgr.audit_log().len());
    write_json(
        &rv01_root.join("receipts\\WM01A-GENERATION-BINDING.json"),
        &gen_binding_json,
    );

    let mut craft_roles_j = Json::obj();
    for (k, v) in &craft_role_breakdown {
        craft_roles_j = craft_roles_j.put(k, *v);
    }

    let resumption_json = Json::obj()
        .put("contract", "wm01a.resumption-receipt/v1")
        .put("parent_hold_run_key", PARENT_HOLD_RUN_KEY)
        .put("parent_disposition", "FOUNDATION_RENDEZVOUS_HOLD")
        .put("resumed_disposition", "W0_REVALIDATED__W1_W2_EXECUTED__STOPPED_BEFORE_PHASE_B")
        .put("qualification", "HOLD")
        .put("authority_status", "proposed")
        .put(
            "firewall_enforced",
            Json::obj()
                .put("da_fresh_accessed", false)
                .put("eval_fresh_accessed", false)
                .put("ag_natural_fresh_accessed", false)
                .put("phase_b_learning_started", false)
                .put("scier_docs_admitted", 0usize)
                .put("re2_m1_llm_edges_stripped", sel_stripped_llm)
                .put("craft_k4_ne_positives", craft_k4_positives)
                .put("craft_clean_6_role_breakdown", craft_roles_j),
        )
        .put(
            "w0_revalidation",
            Json::obj()
                .put("W0_1_WA_G2_physical_bank_integrity", "PASS (39/39 files, 0 mismatches)")
                .put("W0_2_WA_G3_cross_bank_overlay_quarantine", "PASS (StrictCrossBankComponentQuarantine: 4 tainted DA-SELECT CRAFT excluded -> 160 clean DA-SELECT, 326 DA-REG)")
                .put("W0_3_WA_G4_semantic_authority", "PASS (0 CRAFT K4 NE positives; 1,285 Re2 M1_LLM_ASSISTED edges stripped)")
                .put("W0_4_WA_G1_generation_bind", "PASS (DV7 35,123 keys + EK01 15,343 keys verified & activated via GenerationLifecycleManager)")
                .put("W0_5_WA_G5_fresh_isolation_and_precommitment", "PASS (0 DA-FRESH reads; B=2000 grouped component bootstrap; 2.0 pp reference)"),
        )
        .put(
            "bound_populations",
            Json::obj()
                .put("da_reg_eligible_docs", bound_da_reg.len())
                .put("da_reg_gum_docs", bound_reg_gum.len())
                .put("da_reg_litbank_docs", bound_reg_litbank.len())
                .put("da_select_la02_canonical_docs", 164usize)
                .put(
                    "da_select_quarantined_ids",
                    Json::Arr(quarantined_rejected_ids.iter().map(|s| s.as_str().into()).collect()),
                )
                .put("da_select_clean_docs", bound_da_sel.len())
                .put("da_select_redocred_docs", bound_sel_redocred.len())
                .put("da_select_craft_clean_docs", bound_sel_craft.len())
                .put("total_bound_docs", bound_combined.len()),
        )
        .put(
            "input_evidence_sha256",
            Json::obj()
                .put(
                    "BANK-CONSUMER-BINDING.json",
                    Json::obj().put("bytes", bank_bind_bytes).put("sha256", bank_bind_sha),
                )
                .put(
                    "CROSS-BANK-CONSUMER-OVERLAY.json",
                    Json::obj().put("bytes", overlay_bytes).put("sha256", overlay_sha),
                )
                .put(
                    "STATISTICAL-PRECOMMITMENT.json",
                    Json::obj().put("bytes", precommit_bytes).put("sha256", precommit_sha),
                )
                .put(
                    "POPULATION-AND-EXPOSURE-MANIFEST.json",
                    Json::obj().put("bytes", pop_man_bytes).put("sha256", pop_man_sha),
                )
                .put(
                    "WM01A-CONSUMER-AUTHORITY-RECEIPT.json",
                    Json::obj().put("bytes", auth_rcpt_bytes).put("sha256", auth_rcpt_sha),
                )
                .put(
                    "bv2_nonfresh_da_reg_select_overlay.jsonl",
                    Json::obj().put("bytes", bv2_ov_bytes).put("sha256", bv2_ov_sha),
                ),
        );
    write_json(
        &rv01_root.join("receipts\\WM01A-RESUMPTION-RECEIPT.json"),
        &resumption_json,
    );

    // ------------------------------------------------------------------------
    // 6. W1: Discourse Opportunity Atlas (OfficialDeferralOn & OA10)
    // ------------------------------------------------------------------------
    let w1_comb_off =
        compute_w1_discourse_opportunity_atlas(&bound_combined, RecognitionPolicyArm::OfficialDeferralOn);
    let w1_comb_oa10 = compute_w1_discourse_opportunity_atlas(
        &bound_combined,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
    );
    let w1_reg_off =
        compute_w1_discourse_opportunity_atlas(&bound_da_reg, RecognitionPolicyArm::OfficialDeferralOn);
    let w1_reg_oa10 = compute_w1_discourse_opportunity_atlas(
        &bound_da_reg,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
    );
    let w1_sel_off =
        compute_w1_discourse_opportunity_atlas(&bound_da_sel, RecognitionPolicyArm::OfficialDeferralOn);
    let w1_sel_oa10 = compute_w1_discourse_opportunity_atlas(
        &bound_da_sel,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
    );
    let w1_redoc_off = compute_w1_discourse_opportunity_atlas(
        &bound_sel_redocred,
        RecognitionPolicyArm::OfficialDeferralOn,
    );
    let w1_redoc_oa10 = compute_w1_discourse_opportunity_atlas(
        &bound_sel_redocred,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
    );
    let w1_craft_off = compute_w1_discourse_opportunity_atlas(
        &bound_sel_craft,
        RecognitionPolicyArm::OfficialDeferralOn,
    );
    let w1_craft_oa10 = compute_w1_discourse_opportunity_atlas(
        &bound_sel_craft,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
    );
    let w1_gum_off =
        compute_w1_discourse_opportunity_atlas(&bound_reg_gum, RecognitionPolicyArm::OfficialDeferralOn);
    let w1_lit_off = compute_w1_discourse_opportunity_atlas(
        &bound_reg_litbank,
        RecognitionPolicyArm::OfficialDeferralOn,
    );

    let w1_json = Json::obj()
        .put("contract", "wm01a.w1-discourse-opportunity-atlas-bundle/v1")
        .put("parent_hold_run_key", PARENT_HOLD_RUN_KEY)
        .put("quarantine_policy", "StrictCrossBankComponentQuarantine")
        .put("stripped_m1_llm_edges", sel_stripped_llm)
        .put(
            "combined_486",
            Json::obj()
                .put("official_deferral_on", w1_comb_off.to_json())
                .put("oa10_deferral_off", w1_comb_oa10.to_json())
                .put(
                    "supplemental_official",
                    compute_w1_supplemental(&bound_combined, RecognitionPolicyArm::OfficialDeferralOn),
                )
                .put(
                    "supplemental_oa10",
                    compute_w1_supplemental(
                        &bound_combined,
                        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
                    ),
                ),
        )
        .put(
            "da_reg_326",
            Json::obj()
                .put("official_deferral_on", w1_reg_off.to_json())
                .put("oa10_deferral_off", w1_reg_oa10.to_json())
                .put(
                    "supplemental_official",
                    compute_w1_supplemental(&bound_da_reg, RecognitionPolicyArm::OfficialDeferralOn),
                )
                .put(
                    "supplemental_oa10",
                    compute_w1_supplemental(
                        &bound_da_reg,
                        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
                    ),
                ),
        )
        .put(
            "da_select_160_clean",
            Json::obj()
                .put("official_deferral_on", w1_sel_off.to_json())
                .put("oa10_deferral_off", w1_sel_oa10.to_json())
                .put(
                    "supplemental_official",
                    compute_w1_supplemental(&bound_da_sel, RecognitionPolicyArm::OfficialDeferralOn),
                )
                .put(
                    "supplemental_oa10",
                    compute_w1_supplemental(
                        &bound_da_sel,
                        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
                    ),
                ),
        )
        .put(
            "source_strata",
            Json::obj()
                .put("da_select_redocred_154_official", w1_redoc_off.to_json())
                .put("da_select_redocred_154_oa10", w1_redoc_oa10.to_json())
                .put(
                    "da_select_redocred_154_supplemental_official",
                    compute_w1_supplemental(
                        &bound_sel_redocred,
                        RecognitionPolicyArm::OfficialDeferralOn,
                    ),
                )
                .put(
                    "da_select_redocred_154_supplemental_oa10",
                    compute_w1_supplemental(
                        &bound_sel_redocred,
                        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
                    ),
                )
                .put("da_select_craft_6_official", w1_craft_off.to_json())
                .put("da_select_craft_6_oa10", w1_craft_oa10.to_json())
                .put("da_reg_gum_226_official", w1_gum_off.to_json())
                .put("da_reg_litbank_100_official", w1_lit_off.to_json()),
        );
    write_json(
        &rv01_root.join("receipts\\WM01A-W1-DISCOURSE-OPPORTUNITY-ATLAS.json"),
        &w1_json,
    );

    // ------------------------------------------------------------------------
    // 7. W2: Oracle Information Sufficiency & Grouped Component Bootstrap
    // ------------------------------------------------------------------------
    let seed = 20261206u64;
    let w2_reg_off = compute_w2_oracle_sufficiency(
        &bound_da_reg,
        RecognitionPolicyArm::OfficialDeferralOn,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_reg_oa10 = compute_w2_oracle_sufficiency(
        &bound_da_reg,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_sel_off = compute_w2_oracle_sufficiency(
        &bound_da_sel,
        RecognitionPolicyArm::OfficialDeferralOn,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_sel_oa10 = compute_w2_oracle_sufficiency(
        &bound_da_sel,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_redoc_off = compute_w2_oracle_sufficiency(
        &bound_sel_redocred,
        RecognitionPolicyArm::OfficialDeferralOn,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_redoc_oa10 = compute_w2_oracle_sufficiency(
        &bound_sel_redocred,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_comb_off = compute_w2_oracle_sufficiency(
        &bound_combined,
        RecognitionPolicyArm::OfficialDeferralOn,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_comb_oa10 = compute_w2_oracle_sufficiency(
        &bound_combined,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );

    // Local window sensitivity W=1,3,5 on DA-REG and DA-SELECT Re-DocRED
    let mut win_sens = Json::obj();
    for w_sz in [1usize, 3, 5] {
        let r_off = compute_w2_oracle_sufficiency(
            &bound_da_reg,
            RecognitionPolicyArm::OfficialDeferralOn,
            w_sz,
            PRECOMMITTED_BOOTSTRAP_ITERS,
            seed,
        );
        let s_off = compute_w2_oracle_sufficiency(
            &bound_sel_redocred,
            RecognitionPolicyArm::OfficialDeferralOn,
            w_sz,
            PRECOMMITTED_BOOTSTRAP_ITERS,
            seed,
        );
        let r_l1 = r_off
            .tiers
            .iter()
            .find(|t| t.tier_name == "L1_ENLARGED_LOCAL_WINDOW")
            .unwrap();
        let s_l1 = s_off
            .tiers
            .iter()
            .find(|t| t.tier_name == "L1_ENLARGED_LOCAL_WINDOW")
            .unwrap();
        win_sens = win_sens.put(
            &format!("W_{w_sz}"),
            Json::obj()
                .put("da_reg_l1_joint_f1", r_l1.joint_typed_f1)
                .put("da_reg_l1_exact_f1", r_l1.exact_span_f1)
                .put("redocred_l1_joint_f1", s_l1.joint_typed_f1)
                .put("redocred_l1_exact_f1", s_l1.exact_span_f1),
        );
    }

    let w2_json = Json::obj()
        .put("contract", "wm01a.w2-oracle-sufficiency-bundle/v1")
        .put("parent_hold_run_key", PARENT_HOLD_RUN_KEY)
        .put("bootstrap_iters", PRECOMMITTED_BOOTSTRAP_ITERS)
        .put("precommitted_delta_pp", PRECOMMITTED_ORACLE_DELTA_PP)
        .put("local_window_sents_primary", 3usize)
        .put(
            "da_reg_326",
            Json::obj()
                .put("official_deferral_on", w2_reg_off.to_json())
                .put("oa10_deferral_off", w2_reg_oa10.to_json())
                .put(
                    "minimum_witness_l3_curve_official",
                    compute_k_capped_l3_curve(&bound_da_reg, RecognitionPolicyArm::OfficialDeferralOn),
                )
                .put(
                    "minimum_witness_l3_curve_oa10",
                    compute_k_capped_l3_curve(
                        &bound_da_reg,
                        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
                    ),
                )
                .put(
                    "operational_anchor_frontier_official",
                    compute_anchor_frontier(&bound_da_reg, RecognitionPolicyArm::OfficialDeferralOn),
                )
                .put(
                    "operational_anchor_frontier_oa10",
                    compute_anchor_frontier(
                        &bound_da_reg,
                        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
                    ),
                ),
        )
        .put(
            "da_select_160_clean",
            Json::obj()
                .put("official_deferral_on", w2_sel_off.to_json())
                .put("oa10_deferral_off", w2_sel_oa10.to_json())
                .put(
                    "minimum_witness_l3_curve_official",
                    compute_k_capped_l3_curve(&bound_da_sel, RecognitionPolicyArm::OfficialDeferralOn),
                )
                .put(
                    "operational_anchor_frontier_official",
                    compute_anchor_frontier(&bound_da_sel, RecognitionPolicyArm::OfficialDeferralOn),
                ),
        )
        .put(
            "da_select_redocred_154",
            Json::obj()
                .put("official_deferral_on", w2_redoc_off.to_json())
                .put("oa10_deferral_off", w2_redoc_oa10.to_json())
                .put(
                    "minimum_witness_l3_curve_official",
                    compute_k_capped_l3_curve(
                        &bound_sel_redocred,
                        RecognitionPolicyArm::OfficialDeferralOn,
                    ),
                )
                .put(
                    "operational_anchor_frontier_official",
                    compute_anchor_frontier(
                        &bound_sel_redocred,
                        RecognitionPolicyArm::OfficialDeferralOn,
                    ),
                ),
        )
        .put(
            "combined_486",
            Json::obj()
                .put("official_deferral_on", w2_comb_off.to_json())
                .put("oa10_deferral_off", w2_comb_oa10.to_json()),
        )
        .put("local_window_sensitivity_w1_w3_w5", win_sens);
    write_json(
        &rv01_root.join("receipts\\WM01A-W2-ORACLE-SUFFICIENCY.json"),
        &w2_json,
    );

    // ------------------------------------------------------------------------
    // 8. Scientific Handoff Report (`reports/WM01A-W1-W2-SCIENTIFIC-HANDOFF.md`)
    // ------------------------------------------------------------------------
    let fmt_pct = |x: f64| format!("{:.2}%", x * 100.0);
    let fmt_pp = |x: f64| format!("{:+.2} pp", x);

    let tier_row = |t: &discovery_virus_dv_rv_01::consumers::TierEvaluationSummary| -> String {
        format!(
            "| `{}` | {} | {} | {} | {} | {} | {} | {} | {} | {} |",
            t.tier_name,
            t.exact_tp,
            t.joint_tp,
            t.pred_admitted,
            t.pred_typed,
            t.unannotated_pred,
            fmt_pct(t.exact_span_f1),
            fmt_pct(t.joint_typed_precision_conservative),
            fmt_pct(t.joint_typed_precision_verified_only),
            fmt_pct(t.joint_typed_f1),
        )
    };

    let mut md = String::new();
    md.push_str("# DV-WM-01A · W0.4–W2 Scientific Handoff (Deterministic Rendezvous Continuation)\n\n");
    md.push_str("**Campaign:** `discovery-virus-wm-01a-discourse-anatomy-v01` bound via `DV-RV-01`  \n");
    md.push_str(&format!("**Parent Hold Run Key:** `{PARENT_HOLD_RUN_KEY}`  \n"));
    md.push_str("**Qualification:** `HOLD` (`authority_status: proposed`, zero `DA-FRESH` accessed, stopped cleanly BEFORE Phase B / learning `WM-01B`)  \n\n");

    md.push_str("## 1. W0 Revalidation & Generation Binding (`WA-G1..WA-G5 PASS`)\n");
    md.push_str(&format!(
        "- **W0.4 Generation Binding (`DV7` + `EK01`):** Activated `{}` (`DV7-FROZEN-GENERATION.dv7cap`, SHA-256 `{}`) via `GenerationLifecycleManager` with `HashMapScalarRefVerifier` (`max_q_diff = 0.0`, `decision_diffs = 0`). Verified sibling `{}` (`frozen_gen_k3_v1.bin`). `DiagnosticAllHeads` matched `diagnose_document_with_capsule` bit-for-bit (`0` diffs).\n",
        active_dv7.generation_id, active_dv7.gen.generation_sha256, ek01_mat.generation_id
    ));
    md.push_str(&format!(
        "- **Strict Firewall & Quarantine:** `0` `*fresh*` paths read; `GUM_court_mental` excluded (`326` `DA-REG`: `226` GUM + `100` LitBank); `4` `dv2:comp:0005/0011` CRAFT docs excluded (`{:?}` -> `160` clean `DA-SELECT`: `154` Re-DocRED + `6` CRAFT); `0` `CRAFT` `K=4` named-entity positives; **`{}` `Re2` `M1_LLM_ASSISTED` edges stripped**.\n\n",
        quarantined_rejected_ids, sel_stripped_llm
    ));

    md.push_str("## 2. W1 · Discourse Opportunity Atlas (`OfficialDeferralOn` vs `OA10`)\n");
    md.push_str("### 2.1 Population Outcome & Accessibility Census\n");
    for (label, w1o, w1a) in [
        ("Combined (`486` docs)", &w1_comb_off, &w1_comb_oa10),
        ("`DA-REG` (`326` docs: GUM+LitBank)", &w1_reg_off, &w1_reg_oa10),
        ("`DA-SELECT` (`160` clean: Re-DocRED+CRAFT)", &w1_sel_off, &w1_sel_oa10),
        ("`DA-SELECT Re-DocRED` (`154` partial)", &w1_redoc_off, &w1_redoc_oa10),
    ] {
        md.push_str(&format!(
            "- **{label}:** `gold_entities={} (typed={}, ooo={})`\n",
            w1o.total_gold_entities, w1o.total_gold_typed, w1o.total_gold_ooo
        ));
        md.push_str(&format!("  - Accessibility residuals: `{:?}`\n", w1o.accessibility_residuals));
        md.push_str(&format!("  - Official outcomes (`use_deferral=true`): `{:?}`\n", w1o.outcome_census));
        md.push_str(&format!("  - OA10 outcomes (`use_deferral=false`): `{:?}`\n", w1a.outcome_census));
        md.push_str(&format!("  - Official witness reachability: `{:?}`\n", w1o.witness_reachability));
        md.push_str(&format!("  - OA10 witness reachability: `{:?}`\n", w1a.witness_reachability));
        md.push_str(&format!(
            "  - Controlled twins: `{}` surface groups (`{}` occs, `{}` remote witness); contradictory clusters: `{}` (Official) / `{}` (OA10)\n",
            w1o.controlled_twin_surface_groups,
            w1o.controlled_twin_ambiguous_occurrences,
            w1o.controlled_twin_with_remote_witness,
            w1o.contradictory_cluster_count,
            w1a.contradictory_cluster_count
        ));
    }

    md.push_str("\n## 3. W2 · Oracle Information Sufficiency & Grouped Component Bootstrap (`B=2000`, `2.0 pp` Precommitment)\n");
    for (label, rep) in [
        ("DA-REG (`326` docs, `326` components) — Official (`use_deferral=true`)", &w2_reg_off),
        ("DA-REG (`326` docs, `326` components) — OA10 (`use_deferral=false`)", &w2_reg_oa10),
        ("DA-SELECT Re-DocRED (`154` docs, `153` components, partial) — Official (`use_deferral=true`)", &w2_redoc_off),
        ("DA-SELECT Re-DocRED (`154` docs, `153` components, partial) — OA10 (`use_deferral=false`)", &w2_redoc_oa10),
        ("DA-SELECT All Clean (`160` docs, `159` components) — Official (`use_deferral=true`)", &w2_sel_off),
        ("Combined (`486` docs, `485` components) — Official (`use_deferral=true`)", &w2_comb_off),
    ] {
        md.push_str(&format!("\n### 3.x {label}\n"));
        md.push_str("| Tier | Exact TP | Joint TP | Pred Adm | Pred Typed | Unann Pred | Exact F1 | Joint P (Cons) | Joint P (Ver) | Joint F1 |\n");
        md.push_str("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|\n");
        for t in &rep.tiers {
            md.push_str(&tier_row(t));
            md.push('\n');
        }
        md.push_str("\n**Grouped Component Bootstrap vs `L1_ENLARGED_LOCAL_WINDOW` (`W=3`):**\n");
        for c in &rep.comparisons_vs_local_window {
            md.push_str(&format!(
                "- `{}` (`K={}`): ΔExactF1 = `{}` (95% CI `[{}, {}]`), ΔJointF1 = `{}` (95% CI `[{}, {}]`), `P(ΔJoint >= 2pp) = {:.3}`, `exceeds_2pp = {}`\n",
                c.comparison_name,
                c.num_components,
                fmt_pp(c.delta_exact_f1_pp_mean),
                fmt_pp(c.delta_exact_f1_pp_ci95.0),
                fmt_pp(c.delta_exact_f1_pp_ci95.1),
                fmt_pp(c.delta_joint_f1_pp_mean),
                fmt_pp(c.delta_joint_f1_pp_ci95.0),
                fmt_pp(c.delta_joint_f1_pp_ci95.1),
                c.prob_joint_delta_ge_2pp,
                c.exceeds_precommitted_2pp_threshold
            ));
        }
    }

    md.push_str("\n## 4. Phase Gate & Next-Step Disposition\n");
    md.push_str("- **Executed cleanly:** `W0.4` revalidation + `W1` Discourse Opportunity Atlas + `W2` Oracle Information Sufficiency.\n");
    md.push_str("- **Stopped cleanly BEFORE Phase B / learning (`WM-01B`):** Zero training/fitting run on `DA-ACQ`/`DA-CAL`; zero `DA-FRESH` access.\n");
    md.push_str(&format!(
        "- **Total execution wall time:** `{:.2} s`.\n",
        t_total.elapsed().as_secs_f64()
    ));

    let report_path = rv01_root.join("reports\\WM01A-W1-W2-SCIENTIFIC-HANDOFF.md");
    assert_no_fresh_path(&report_path);
    fs::create_dir_all(report_path.parent().unwrap()).expect("create reports dir");
    fs::write(&report_path, md).expect("write handoff report");

    // Print concise verified summary to stdout
    let print_summary = |name: &str, rep: &discovery_virus_dv_rv_01::consumers::W2OracleSufficiencyReport| {
        println!("=== W2 {name} ===");
        for t in &rep.tiers {
            println!(
                "  {:<38} ExactF1={:.4} JointF1={:.4} (JointP_cons={:.4} JointP_ver={:.4} JointR={:.4} ExactTP={} JointTP={} PredAdm={} PredTyp={} Unann={})",
                t.tier_name,
                t.exact_span_f1,
                t.joint_typed_f1,
                t.joint_typed_precision_conservative,
                t.joint_typed_precision_verified_only,
                t.joint_typed_recall,
                t.exact_tp,
                t.joint_tp,
                t.pred_admitted,
                t.pred_typed,
                t.unannotated_pred
            );
        }
        for c in &rep.comparisons_vs_local_window {
            println!(
                "  CMP {} (K={}): dExact={:+.3}pp [{:+.3}, {:+.3}] | dJoint={:+.3}pp [{:+.3}, {:+.3}] | P>=2pp={:.3} exceed={}",
                c.comparison_name,
                c.num_components,
                c.delta_exact_f1_pp_mean,
                c.delta_exact_f1_pp_ci95.0,
                c.delta_exact_f1_pp_ci95.1,
                c.delta_joint_f1_pp_mean,
                c.delta_joint_f1_pp_ci95.0,
                c.delta_joint_f1_pp_ci95.1,
                c.prob_joint_delta_ge_2pp,
                c.exceeds_precommitted_2pp_threshold
            );
        }
    };

    println!(
        "DONE WM01A W0.4->W1->W2 in {:.2}s (gen_bind={:.1}ms, infer={:.1}ms)",
        t_total.elapsed().as_secs_f64(),
        gen_bind_ms,
        infer_ms
    );
    println!(
        "DA-REG={} ({} cands), DA-SELECT_CLEAN={} ({} cands, quarantined={:?}), stripped_m1_llm={}, craft_k4_pos={}",
        bound_da_reg.len(),
        reg_cands,
        bound_da_sel.len(),
        sel_cands,
        quarantined_rejected_ids,
        sel_stripped_llm,
        craft_k4_positives
    );
    print_summary("DA-REG-326 OFFICIAL", &w2_reg_off);
    print_summary("DA-REG-326 OA10", &w2_reg_oa10);
    print_summary("DA-SELECT-REDOCRED-154 OFFICIAL", &w2_redoc_off);
    print_summary("DA-SELECT-REDOCRED-154 OA10", &w2_redoc_oa10);
    print_summary("DA-SELECT-CLEAN-160 OFFICIAL", &w2_sel_off);
    print_summary("COMBINED-486 OFFICIAL", &w2_comb_off);
}
