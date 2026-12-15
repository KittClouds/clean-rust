//! DV-WM-01B Stage B0: Scientific Instrument Reconciliation & Controlled Identifiability Repair.
//!
//! Strictly enforces `LA-02` / `DV-BANKV2-00 V01.2` data firewalls:
//! - ZERO access to any `*fresh*`, `da_acq*`, `da_cal*`, `atlas-q`, or `scier` path.
//! - Restricted exclusively to `DA-REG` (`326` docs: `226` GUM + `100` LitBank, `GUM_court_mental` excluded)
//!   and `DA-SELECT` (`160` strictly clean docs under `StrictCrossBankComponentQuarantine`:
//!   `154` Re-DocRED + `6` CRAFT excluding `15040800`, `16110338`, `16579849`, `17022820`;
//!   `1,285` Re2 `M1_LLM_ASSISTED` edges stripped).
//! - Evaluates frozen `DVRVGEN2` (`D:\Kinetic-Kammi\Research-Banks\DV-RV-01\frozen_rendezvous_gen_v2.bin`)
//!   with zero coefficient updates, verifying bit-exact parity against `DV7CAP01` and `HashMapScalarRefVerifier`.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::time::Instant;

use discovery_virus_wm_01b::abi::SourceAbiFormat;
use discovery_virus_wm_01b::consumers::{
    compute_w1_discourse_opportunity_atlas, compute_w2_oracle_sufficiency,
    CandidateEvalOutcome, ConsumerQuarantinePolicy, DiscourseRelationType, DvRv01Consumer,
    DvRv01DiagnosticCandidate, GoldObservationRecord, ObservabilityRegime, RawConsumerDocInput,
    RawDiscourseEdge, RecognitionPolicyArm, Wm01aConsumer, Wm01aRecognizedDoc,
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    PRECOMMITTED_BOOTSTRAP_ITERS,
};
use discovery_virus_wm_01b::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01b::diagnostics::{DeferralPolicy, DiagnosticAllHeads, DiagnosticCandidateRecord};
use discovery_virus_wm_01b::features::FeatureLane;
use discovery_virus_wm_01b::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01b::generation::{
    GenerationLifecycleManager, GenerationSource, HashMapScalarRefVerifier,
};
use discovery_virus_wm_01b::json::Json;
use discovery_virus_wm_01b::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01b::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01b::recognition::ExactFrontendWorkspace;
use discovery_virus_wm_01b::rendezvous_l_prep::AccessibilityResidual;
use discovery_virus_wm_01b::sha256;
use discovery_virus_wm_01b::token::SentencePolicy;
use discovery_virus_wm_01b::{DVRVGEN2_FROZEN_BIN_PATH, DV7_FROZEN_CAP_PATH};

const DVRVGEN2_EXPECTED_SHA256: &str =
    "91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb";
const DV7_EXPECTED_SHA256: &str =
    "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a";

const LA02_VIEW_ROOT: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1";
const BV2_NONFRESH_OVERLAY_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";
const RV01_ROOT: &str =
    r"C:\code land\clean-rust\experiments\discovery-virus-dv-rv-01-deterministic-rendezvous-v01";
const WM01B_ROOT: &str =
    r"C:\code land\clean-rust\experiments\discovery-virus-wm-01b-architecture-of-remembering-v01";

// ============================================================================
// Firewall & Surrogate-Pair-Safe JSON Parser
// ============================================================================

fn assert_safe_path(p: &Path) {
    let s = p.to_string_lossy().to_ascii_lowercase().replace("nonfresh", "");
    for banned in [
        "fresh",
        "eval_fresh",
        "ag_natural_fresh",
        "da_acq",
        "da_cal",
        "atlas-q",
        "scier",
    ] {
        assert!(
            !s.contains(banned),
            "FIREWALL VIOLATION: attempted to access forbidden path '{}'",
            p.display()
        );
    }
}

fn read_text_guarded(p: &Path) -> String {
    assert_safe_path(p);
    fs::read_to_string(p).unwrap_or_else(|e| panic!("failed reading {}: {e}", p.display()))
}

fn write_json(p: &Path, j: &Json) {
    assert_safe_path(p);
    if let Some(parent) = p.parent() {
        fs::create_dir_all(parent).expect("create parent dir");
    }
    let rendered = format!("{}\n", j.pretty());
    assert!(
        rendered.len() <= 2 * 1024 * 1024,
        "artifact '{}' exceeds 2 MiB limit ({} bytes)",
        p.display(),
        rendered.len()
    );
    fs::write(p, rendered).expect("write json");
}

mod json_utf16 {
    use discovery_virus_wm_01b::json::Json;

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
// Data Loading (Read-Only LA-02 Non-Fresh + BV2 Overlay)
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
    assert_safe_path(path);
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
    assert_safe_path(op_path);
    assert_safe_path(ev_path);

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
// B0.1, B0.2, B0.3, B0.4 Reconciliation Helpers
// ============================================================================

#[derive(Clone, Copy, Debug, Default)]
struct WitnessCurvePoint {
    max_k: usize,
    gold_typed: usize,
    pred_typed: usize,
    joint_tp: usize,
    unannotated_pred_all_adm: usize,
    unannotated_pred_typed: usize,
    joint_precision_cons: f64,
    joint_recall: f64,
    joint_f1: f64,
}

fn eval_k_curve(docs: &[Wm01aRecognizedDoc], arm: RecognitionPolicyArm) -> Vec<WitnessCurvePoint> {
    let mut rows = Vec::new();
    for max_k in [0usize, 1, 2, 3, usize::MAX] {
        let mut gold_typed = 0usize;
        let mut pred_typed = 0usize;
        let mut joint_tp = 0usize;
        let mut unann_all = 0usize;
        let mut unann_typed = 0usize;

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
                if disps[i].is_admitted_entity()
                    && !c.is_gold_entity
                    && doc.partially_annotated
                    && !c.overlaps_gold_entity
                {
                    unann_all += 1;
                }
                if let RecognitionDisposition::EntityTyped(pcls) = disps[i] {
                    pred_typed += 1;
                    if c.is_gold_typed && c.gold_mapped_type == Some(pcls) {
                        joint_tp += 1;
                    } else if !c.is_gold_entity
                        && doc.partially_annotated
                        && !c.overlaps_gold_entity
                    {
                        unann_typed += 1;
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
        rows.push(WitnessCurvePoint {
            max_k,
            gold_typed,
            pred_typed,
            joint_tp,
            unannotated_pred_all_adm: unann_all,
            unannotated_pred_typed: unann_typed,
            joint_precision_cons: jp,
            joint_recall: jr,
            joint_f1: jf1,
        });
    }
    rows
}

fn eval_l3_dedup_variant(
    docs: &[Wm01aRecognizedDoc],
    arm: RecognitionPolicyArm,
    dedup_witnesses: bool,
    include_bridging: bool,
    repair_ooo: bool,
) -> (usize, usize, usize, usize, f64, f64) {
    let mut gold_entities = 0usize;
    let mut gold_typed = 0usize;
    let mut pred_adm = 0usize;
    let mut pred_typed = 0usize;
    let mut exact_tp = 0usize;
    let mut joint_tp = 0usize;

    for doc in docs {
        let mut disps: Vec<RecognitionDisposition> =
            doc.candidates.iter().map(|c| c.disposition_for(arm)).collect();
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
            let rel_ok = matches!(
                e.rel_type,
                DiscourseRelationType::Identity
                    | DiscourseRelationType::Apposition
                    | DiscourseRelationType::Copular
            ) || (include_bridging && e.rel_type == DiscourseRelationType::Bridging);
            if rel_ok {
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
            if !c.is_gold_entity || c.accessibility_residual != AccessibilityResidual::AccessibleExact
            {
                continue;
            }
            let needs_repair = match orig[i] {
                RecognitionDisposition::NonEntity | RecognitionDisposition::EntityTypeUnknown => true,
                RecognitionDisposition::EntityOutOfOntology => repair_ooo,
                _ => false,
            };
            if !needs_repair {
                continue;
            }
            let mut votes: BTreeMap<EntityClass, usize> = BTreeMap::new();
            if dedup_witnesses {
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
                for wi in all_w {
                    if let RecognitionDisposition::EntityTyped(cls) = orig[wi] {
                        *votes.entry(cls).or_insert(0) += 1;
                    }
                }
            } else {
                if let Some(cid) = c.identity_cluster_id.as_deref() {
                    if let Some(ms) = cluster_members.get(cid) {
                        for &mi in ms {
                            if mi != i {
                                if let RecognitionDisposition::EntityTyped(cls) = orig[mi] {
                                    *votes.entry(cls).or_insert(0) += 1;
                                }
                            }
                        }
                    }
                }
                if let Some(nbs) = adj.get(&i) {
                    for &nb in nbs {
                        if nb != i {
                            if let RecognitionDisposition::EntityTyped(cls) = orig[nb] {
                                *votes.entry(cls).or_insert(0) += 1;
                            }
                        }
                    }
                }
            }
            if let Some((&best_cls, _)) = votes
                .iter()
                .max_by(|a, b| a.1.cmp(b.1).then_with(|| a.0.cmp(b.0)))
            {
                disps[i] = RecognitionDisposition::EntityTyped(best_cls);
            }
        }

        for (i, c) in doc.candidates.iter().enumerate() {
            if c.is_gold_entity {
                gold_entities += 1;
                if c.is_gold_typed {
                    gold_typed += 1;
                }
            }
            if disps[i].is_admitted_entity() {
                pred_adm += 1;
                if c.is_gold_entity {
                    exact_tp += 1;
                }
                if let RecognitionDisposition::EntityTyped(pcls) = disps[i] {
                    pred_typed += 1;
                    if c.is_gold_typed && c.gold_mapped_type == Some(pcls) {
                        joint_tp += 1;
                    }
                }
            }
        }
    }

    let ep = exact_tp as f64 / pred_adm.max(1) as f64;
    let er = exact_tp as f64 / gold_entities.max(1) as f64;
    let ef1 = if ep + er > 0.0 {
        2.0 * ep * er / (ep + er)
    } else {
        0.0
    };
    let jp = joint_tp as f64 / pred_typed.max(1) as f64;
    let jr = joint_tp as f64 / gold_typed.max(1) as f64;
    let jf1 = if jp + jr > 0.0 {
        2.0 * jp * jr / (jp + jr)
    } else {
        0.0
    };
    (exact_tp, joint_tp, pred_adm, pred_typed, ef1, jf1)
}

#[derive(Clone, Debug, Default)]
struct CensusDecomposition {
    docs: usize,
    p6_evaluated_spans: usize,
    p6_gold_entity: usize,
    p6_gold_non_entity_obs: usize,
    p6_no_gold_obs: usize,
    gold_only_unproposed_spans: usize,
    gold_only_entity_fn_unproposed: usize,
    gold_only_non_entity_obs: usize,
    total_bound_spans: usize,
    tn_total: usize,
    tn_from_p6_rejected_no_gold: usize,
    tn_from_p6_rejected_gold_non_entity: usize,
    tn_from_gold_only_non_entity: usize,
    fp_total: usize,
    fp_no_gold_obs: usize,
    fp_with_gold_non_entity_obs: usize,
    unannotated_w1_census: usize,
    unannotated_w2_all_admitted: usize,
    unannotated_w2_typed_only: usize,
    unannotated_extra_with_gold_non_entity_obs: usize,
    accessible_gold_entities: usize,
    accessible_hits: usize,
    accessible_failures: usize,
    accessible_witnessed_w1_with_bridging: usize,
    unproposed_witnessed_w1_with_bridging: usize,
    accessible_witnessed_w2_no_bridging: usize,
    accessible_needs_repair_w2_no_bridging: usize,
    accessible_needs_repair_witnessed_w2: usize,
    accessible_mistyped_witnessed_w1: usize,
}

fn compute_census_decomposition(docs: &[Wm01aRecognizedDoc], arm: RecognitionPolicyArm) -> CensusDecomposition {
    let mut dec = CensusDecomposition {
        docs: docs.len(),
        ..Default::default()
    };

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
        let mut adj_w1: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
        let mut adj_w2: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
        for e in &doc.relations {
            let is_core = matches!(
                e.rel_type,
                DiscourseRelationType::Identity
                    | DiscourseRelationType::Apposition
                    | DiscourseRelationType::Copular
            );
            let is_bridg = e.rel_type == DiscourseRelationType::Bridging;
            if is_core || is_bridg {
                if let (Some(&si), Some(&ti)) = (
                    obs_to_cand.get(e.source_occ_id.as_str()),
                    obs_to_cand.get(e.target_occ_id.as_str()),
                ) {
                    if si != ti {
                        adj_w1.entry(si).or_default().push(ti);
                        adj_w1.entry(ti).or_default().push(si);
                        if is_core {
                            adj_w2.entry(si).or_default().push(ti);
                            adj_w2.entry(ti).or_default().push(si);
                        }
                    }
                }
            }
        }

        for (ci, c) in doc.candidates.iter().enumerate() {
            dec.total_bound_spans += 1;
            let has_diag = c.diag.is_some();
            let has_gold_obs = c.gold_obs_id.is_some();
            if has_diag {
                dec.p6_evaluated_spans += 1;
                if c.is_gold_entity {
                    dec.p6_gold_entity += 1;
                } else if has_gold_obs {
                    dec.p6_gold_non_entity_obs += 1;
                } else {
                    dec.p6_no_gold_obs += 1;
                }
            } else {
                dec.gold_only_unproposed_spans += 1;
                if c.is_gold_entity {
                    dec.gold_only_entity_fn_unproposed += 1;
                } else {
                    dec.gold_only_non_entity_obs += 1;
                }
            }

            let out = c.outcome_for(arm);
            let disp = c.disposition_for(arm);
            if out == CandidateEvalOutcome::OutOfTaskOrNonEntityTrueNeg {
                dec.tn_total += 1;
                if !has_diag {
                    dec.tn_from_gold_only_non_entity += 1;
                } else if has_gold_obs {
                    dec.tn_from_p6_rejected_gold_non_entity += 1;
                } else {
                    dec.tn_from_p6_rejected_no_gold += 1;
                }
            }
            if matches!(
                out,
                CandidateEvalOutcome::FalsePositiveBackground
                    | CandidateEvalOutcome::FalsePositiveExpandedBoundary
                    | CandidateEvalOutcome::FalsePositivePartialBoundary
            ) {
                dec.fp_total += 1;
                if has_gold_obs {
                    dec.fp_with_gold_non_entity_obs += 1;
                } else {
                    dec.fp_no_gold_obs += 1;
                }
            }
            if out == CandidateEvalOutcome::UnannotatedUnknownStatus {
                dec.unannotated_w1_census += 1;
            }
            if disp.is_admitted_entity()
                && !c.is_gold_entity
                && doc.partially_annotated
                && !c.overlaps_gold_entity
            {
                dec.unannotated_w2_all_admitted += 1;
                if matches!(disp, RecognitionDisposition::EntityTyped(_)) {
                    dec.unannotated_w2_typed_only += 1;
                }
                if has_gold_obs {
                    dec.unannotated_extra_with_gold_non_entity_obs += 1;
                }
            }

            if c.is_gold_entity {
                let accessible = c.accessibility_residual == AccessibilityResidual::AccessibleExact;
                if accessible {
                    dec.accessible_gold_entities += 1;
                    if matches!(
                        out,
                        CandidateEvalOutcome::HitExactTyped | CandidateEvalOutcome::HitExactOoo
                    ) {
                        dec.accessible_hits += 1;
                    } else {
                        dec.accessible_failures += 1;
                    }
                }

                let is_opp = matches!(
                    out,
                    CandidateEvalOutcome::MisTyped
                        | CandidateEvalOutcome::DeferredUnknown
                        | CandidateEvalOutcome::MisroutedToOoo
                        | CandidateEvalOutcome::FalseNegativeUnproposed
                        | CandidateEvalOutcome::FalseNegativeBelowTauExist
                        | CandidateEvalOutcome::FalseNegativeBc1Pruned
                );
                if is_opp {
                    let has_op_w = |adj_map: &BTreeMap<usize, Vec<usize>>| -> bool {
                        let mut ws = BTreeSet::new();
                        if let Some(cid) = c.identity_cluster_id.as_deref() {
                            if let Some(ms) = cluster_members.get(cid) {
                                for &mi in ms {
                                    if mi != ci {
                                        ws.insert(mi);
                                    }
                                }
                            }
                        }
                        if let Some(nbs) = adj_map.get(&ci) {
                            for &nb in nbs {
                                if nb != ci {
                                    ws.insert(nb);
                                }
                            }
                        }
                        ws.into_iter().any(|wi| {
                            matches!(
                                doc.candidates[wi].disposition_for(arm),
                                RecognitionDisposition::EntityTyped(_)
                            )
                        })
                    };
                    let has_w1 = has_op_w(&adj_w1);
                    let has_w2 = has_op_w(&adj_w2);
                    if !accessible {
                        if has_w1 {
                            dec.unproposed_witnessed_w1_with_bridging += 1;
                        }
                    } else {
                        if has_w1 {
                            dec.accessible_witnessed_w1_with_bridging += 1;
                            if out == CandidateEvalOutcome::MisTyped {
                                dec.accessible_mistyped_witnessed_w1 += 1;
                            }
                        }
                        if has_w2 {
                            dec.accessible_witnessed_w2_no_bridging += 1;
                        }
                        let needs_repair = matches!(
                            disp,
                            RecognitionDisposition::NonEntity
                                | RecognitionDisposition::EntityTypeUnknown
                                | RecognitionDisposition::EntityOutOfOntology
                        );
                        if needs_repair {
                            dec.accessible_needs_repair_w2_no_bridging += 1;
                            if has_w2 {
                                dec.accessible_needs_repair_witnessed_w2 += 1;
                            }
                        }
                    }
                }
            }
        }
    }
    dec
}

impl CensusDecomposition {
    fn to_json(&self) -> Json {
        Json::obj()
            .put("docs", self.docs)
            .put("p6_evaluated_spans", self.p6_evaluated_spans)
            .put("p6_gold_entity", self.p6_gold_entity)
            .put("p6_gold_non_entity_obs", self.p6_gold_non_entity_obs)
            .put("p6_no_gold_obs", self.p6_no_gold_obs)
            .put("gold_only_unproposed_spans", self.gold_only_unproposed_spans)
            .put("gold_only_entity_fn_unproposed", self.gold_only_entity_fn_unproposed)
            .put("gold_only_non_entity_obs", self.gold_only_non_entity_obs)
            .put("total_bound_spans", self.total_bound_spans)
            .put("tn_total", self.tn_total)
            .put("tn_from_p6_rejected_no_gold", self.tn_from_p6_rejected_no_gold)
            .put("tn_from_p6_rejected_gold_non_entity", self.tn_from_p6_rejected_gold_non_entity)
            .put("tn_from_gold_only_non_entity", self.tn_from_gold_only_non_entity)
            .put("fp_total", self.fp_total)
            .put("fp_no_gold_obs", self.fp_no_gold_obs)
            .put("fp_with_gold_non_entity_obs", self.fp_with_gold_non_entity_obs)
            .put("unannotated_w1_census", self.unannotated_w1_census)
            .put("unannotated_w2_all_admitted", self.unannotated_w2_all_admitted)
            .put("unannotated_w2_typed_only", self.unannotated_w2_typed_only)
            .put(
                "unannotated_extra_with_gold_non_entity_obs",
                self.unannotated_extra_with_gold_non_entity_obs,
            )
            .put("accessible_gold_entities", self.accessible_gold_entities)
            .put("accessible_hits", self.accessible_hits)
            .put("accessible_failures", self.accessible_failures)
            .put(
                "accessible_witnessed_w1_with_bridging",
                self.accessible_witnessed_w1_with_bridging,
            )
            .put(
                "unproposed_witnessed_w1_with_bridging",
                self.unproposed_witnessed_w1_with_bridging,
            )
            .put(
                "accessible_witnessed_w2_no_bridging",
                self.accessible_witnessed_w2_no_bridging,
            )
            .put(
                "accessible_needs_repair_w2_no_bridging",
                self.accessible_needs_repair_w2_no_bridging,
            )
            .put(
                "accessible_needs_repair_witnessed_w2",
                self.accessible_needs_repair_witnessed_w2,
            )
            .put(
                "accessible_mistyped_witnessed_w1",
                self.accessible_mistyped_witnessed_w1,
            )
    }
}

// ============================================================================
// B0.5 Controlled Identifiability Instrument (Native phi_base, phi_RF3, phi_RF1)
// ============================================================================

#[derive(Clone, Debug, PartialEq, Eq)]
struct ExtractedFeatureSignature {
    /// Raw left-to-right `(key_u64, fid_u32, val_bits_u32)` sequence for Base.
    base_seq: Vec<(u64, u32, u32)>,
    /// Raw left-to-right `(key_u64, fid_u32, val_bits_u32)` sequence for RF3.
    rf3_seq: Vec<(u64, u32, u32)>,
    /// Raw left-to-right `(key_u64, fid_u32, val_bits_u32)` sequence for RF1.
    rf1_seq: Vec<(u64, u32, u32)>,
    /// Canonical sorted `(key_u64, fid_u32, multiplicity, sum_f64_bits_u64)` for Base.
    base_bag: Vec<(u64, u32, usize, u64)>,
    /// C0-only `(C0Shape + C0Surface)` sequence from Base.
    c0_seq: Vec<(u64, u32, u32)>,
}

fn lane_of_key(k: u64) -> FeatureLane {
    match (k >> 60) as u8 {
        0 => FeatureLane::C0Shape,
        1 => FeatureLane::C0Surface,
        2 => FeatureLane::C1Window,
        3 => FeatureLane::C2Frame,
        4 => FeatureLane::C3Sentence,
        _ => FeatureLane::C4Section,
    }
}

fn canonical_bag(seq: &[(u64, u32, f32)]) -> Vec<(u64, u32, usize, u64)> {
    let mut items: Vec<(u64, u32, f32)> = seq.to_vec();
    items.sort_unstable_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
    let mut out = Vec::with_capacity(items.len());
    let mut i = 0usize;
    while i < items.len() {
        let (k, fid, v) = items[i];
        let mut mult = 1usize;
        let mut sum_v = v as f64;
        i += 1;
        while i < items.len() && items[i].0 == k && items[i].1 == fid {
            mult += 1;
            sum_v += items[i].2 as f64;
            i += 1;
        }
        out.push((k, fid, mult, sum_v.to_bits()));
    }
    out
}

fn hash_seq(seq: &[(u64, u32, u32)]) -> String {
    let mut bytes = Vec::with_capacity(8 + seq.len() * 16);
    bytes.extend_from_slice(&(seq.len() as u64).to_le_bytes());
    for &(k, fid, vb) in seq {
        bytes.extend_from_slice(&k.to_le_bytes());
        bytes.extend_from_slice(&fid.to_le_bytes());
        bytes.extend_from_slice(&vb.to_le_bytes());
    }
    sha256::digest_hex(&bytes)
}

fn hash_bag(bag: &[(u64, u32, usize, u64)]) -> String {
    let mut bytes = Vec::with_capacity(8 + bag.len() * 28);
    bytes.extend_from_slice(&(bag.len() as u64).to_le_bytes());
    for &(k, fid, mult, sum_bits) in bag {
        bytes.extend_from_slice(&k.to_le_bytes());
        bytes.extend_from_slice(&fid.to_le_bytes());
        bytes.extend_from_slice(&(mult as u64).to_le_bytes());
        bytes.extend_from_slice(&sum_bits.to_le_bytes());
    }
    sha256::digest_hex(&bytes)
}

fn hash_full_native(base_h: &str, rf3_h: &str, rf1_h: &str) -> String {
    let combined = format!("{base_h}|{rf3_h}|{rf1_h}");
    sha256::digest_hex(combined.as_bytes())
}

fn extract_sig_from_record(rec: &DiagnosticCandidateRecord) -> ExtractedFeatureSignature {
    let base_seq: Vec<(u64, u32, u32)> = rec
        .base_features
        .iter()
        .map(|&(k, fid, v)| (k, fid, v.to_bits()))
        .collect();
    let rf3_seq: Vec<(u64, u32, u32)> = rec
        .rf3_features
        .iter()
        .map(|&(k, fid, v)| (k, fid, v.to_bits()))
        .collect();
    let rf1_seq: Vec<(u64, u32, u32)> = rec
        .rf1_features
        .iter()
        .map(|&(k, fid, v)| (k, fid, v.to_bits()))
        .collect();
    let c0_seq: Vec<(u64, u32, u32)> = base_seq
        .iter()
        .copied()
        .filter(|&(k, _, _)| matches!(lane_of_key(k), FeatureLane::C0Shape | FeatureLane::C0Surface))
        .collect();
    let base_bag = canonical_bag(&rec.base_features);
    ExtractedFeatureSignature {
        base_seq,
        rf3_seq,
        rf1_seq,
        base_bag,
        c0_seq,
    }
}

#[derive(Clone, Debug)]
struct TwinCandidateMeta {
    stratum: &'static str,
    doc_id: String,
    source_id: String,
    start_byte: u32,
    end_byte: u32,
    sentence_id: u32,
    surface_text: String,
    surface_lower: String,
    is_gold_entity: bool,
    is_gold_typed: bool,
    gold_mapped_type: Option<EntityClass>,
    official_outcome: CandidateEvalOutcome,
    official_disposition: RecognitionDisposition,
    q: f64,
    best_type_prob: f64,
    u: f64,
    has_remote_gold_witness: bool,
    has_remote_op_witness: bool,
    remote_op_witness_types: BTreeSet<EntityClass>,
    base_seq_sha256: String,
    base_rf1_seq_sha256: String,
    base_rf3_seq_sha256: String,
    full_seq_sha256: String,
    full_bag_sha256: String,
    c0_seq_sha256: String,
}

fn outcome_name(o: CandidateEvalOutcome) -> &'static str {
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

fn feature_vec_to_json(seq: &[(u64, u32, u32)], max_items: usize) -> Json {
    let mut mults: BTreeMap<u32, usize> = BTreeMap::new();
    for &(_, fid, _) in seq {
        *mults.entry(fid).or_insert(0) += 1;
    }
    let items: Vec<Json> = seq
        .iter()
        .take(max_items)
        .enumerate()
        .map(|(ord, &(k, fid, vb))| {
            Json::obj()
                .put("ord", ord)
                .put("key_hex", format!("0x{k:016x}"))
                .put("fid", fid)
                .put("val_f32", f32::from_bits(vb) as f64)
                .put("val_bits_hex", format!("0x{vb:08x}"))
        })
        .collect();
    Json::obj()
        .put("length", seq.len())
        .put("distinct_fids", mults.len())
        .put("sha256", hash_seq(seq))
        .put("truncated", seq.len() > max_items)
        .put("entries", Json::Arr(items))
}

fn diff_feature_seqs(a: &[(u64, u32, u32)], b: &[(u64, u32, u32)]) -> Json {
    let mut map_a: BTreeMap<(u64, u32), Vec<(usize, u32)>> = BTreeMap::new();
    let mut map_b: BTreeMap<(u64, u32), Vec<(usize, u32)>> = BTreeMap::new();
    for (i, &(k, fid, vb)) in a.iter().enumerate() {
        map_a.entry((k, fid)).or_default().push((i, vb));
    }
    for (i, &(k, fid, vb)) in b.iter().enumerate() {
        map_b.entry((k, fid)).or_default().push((i, vb));
    }
    let keys_a: BTreeSet<(u64, u32)> = map_a.keys().copied().collect();
    let keys_b: BTreeSet<(u64, u32)> = map_b.keys().copied().collect();
    let shared_keys = keys_a.intersection(&keys_b).count();
    let only_a = keys_a.difference(&keys_b).count();
    let only_b = keys_b.difference(&keys_a).count();
    let exact_seq_equal = a == b;
    let mut same_bag_diff_order = false;
    if !exact_seq_equal && only_a == 0 && only_b == 0 {
        let mut sorted_a = a.to_vec();
        let mut sorted_b = b.to_vec();
        sorted_a.sort_unstable();
        sorted_b.sort_unstable();
        same_bag_diff_order = sorted_a == sorted_b;
    }
    Json::obj()
        .put("exact_byte_seq_equal", exact_seq_equal)
        .put("same_multiset_diff_order", same_bag_diff_order)
        .put("len_a", a.len())
        .put("len_b", b.len())
        .put("shared_distinct_fids", shared_keys)
        .put("only_in_a_fids", only_a)
        .put("only_in_b_fids", only_b)
}

// ============================================================================
// Main Reconciliation Driver
// ============================================================================

fn main() {
    let t_total = Instant::now();
    let rv01_root = Path::new(RV01_ROOT);
    let wm01b_root = Path::new(WM01B_ROOT);
    let la02_view = Path::new(LA02_VIEW_ROOT);

    // ------------------------------------------------------------------------
    // 1. Bind & Verify Frozen DVRVGEN2 (+ Bitwise Parity vs DV7CAP01)
    // ------------------------------------------------------------------------
    let mut mgr = GenerationLifecycleManager::new();
    let verifier = HashMapScalarRefVerifier::default();
    let dvrv_src = GenerationSource::File {
        path: PathBuf::from(DVRVGEN2_FROZEN_BIN_PATH),
        expected_sha256: Some(DVRVGEN2_EXPECTED_SHA256.to_string()),
        format_hint: Some(SourceAbiFormat::DvRvGen2),
    };
    let dv7_src = GenerationSource::File {
        path: PathBuf::from(DV7_FROZEN_CAP_PATH),
        expected_sha256: Some(DV7_EXPECTED_SHA256.to_string()),
        format_hint: Some(SourceAbiFormat::Dv7Cap01),
    };

    let dv7_mat = mgr
        .load_and_activate(&dv7_src, Some(&verifier))
        .expect("validate DV7CAP01");
    let dvrv_mat = mgr
        .load_and_activate(&dvrv_src, Some(&verifier))
        .expect("validate + activate DVRVGEN2");

    assert_eq!(dvrv_mat.gen.base_keys, dv7_mat.gen.base_keys);
    assert_eq!(dvrv_mat.gen.rf3_keys, dv7_mat.gen.rf3_keys);
    assert_eq!(dvrv_mat.gen.rf1_keys, dv7_mat.gen.rf1_keys);
    assert_eq!(dvrv_mat.gen.w_e, dv7_mat.gen.w_e);
    assert_eq!(dvrv_mat.gen.w_t, dv7_mat.gen.w_t);
    assert_eq!(dvrv_mat.gen.tau_exist_bits_check(), dv7_mat.gen.tau_exist_bits_check());

    let (univ, cap) = dvrv_mat.gen.to_dv7_universe_and_capsule();
    assert!(cap.cfg.use_deferral, "DVRVGEN2 official deferral must be ON");

    let dev_pop = generate_population(101);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let tables = KernelTables::build(&univ, LookupBackend::DenseHybrid);
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();

    // ------------------------------------------------------------------------
    // 2. Load Non-Fresh LA-02 Views & Enforce StrictCrossBankComponentQuarantine
    // ------------------------------------------------------------------------
    let bv2_overlay = load_bv2_nonfresh_overlay(Path::new(BV2_NONFRESH_OVERLAY_PATH));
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
    assert_eq!(raw_da_reg.len(), 326);
    assert_eq!(raw_da_sel_all.len(), 164);

    let consumer = Wm01aConsumer {
        quarantine_policy: ConsumerQuarantinePolicy::StrictCrossBankComponentQuarantine,
    };
    assert!(consumer
        .validate_doc_authority(GUM_COURT_MENTAL_EXCLUDED, "atlas:source:gum:v12.2.0", "DA-REG")
        .is_err());

    let mut raw_da_sel_clean = Vec::with_capacity(160);
    for d in raw_da_sel_all {
        if consumer
            .validate_doc_authority(&d.document_id, &d.source_id, &d.partition)
            .is_err()
        {
            assert!(DV2_COMP_FRESH_TAINTED_DA_SELECT_4.contains(&d.document_id.as_str()));
        } else {
            raw_da_sel_clean.push(d);
        }
    }
    assert_eq!(raw_da_sel_clean.len(), 160);

    // ------------------------------------------------------------------------
    // 3. Score & Bind All 486 Docs + Extract Native Feature Fingerprints
    // ------------------------------------------------------------------------
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let mut twin_metas: Vec<TwinCandidateMeta> = Vec::with_capacity(250_000);

    let mut run_and_bind =
        |raw_docs: &[LoadedRawDoc], stratum: &'static str| -> (Vec<Wm01aRecognizedDoc>, usize, usize) {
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
                assert_eq!(off_sum.n_candidates, oa10_sum.n_candidates);
                assert_eq!(oa10_sum.n_deferred_type_unknown, 0);

                let raw_p6 =
                    sys.propose_p6_raw(&rd.text, &frontend.toks, policy, -4.0, true, true, true);
                let raw_p6_spans: Vec<(u32, u32)> = raw_p6
                    .iter()
                    .map(|c| (c.span.start_byte, c.span.end_byte))
                    .collect();

                let mut diag_cands = Vec::with_capacity(off_recs.len());
                let mut sig_by_span: BTreeMap<(u32, u32), ExtractedFeatureSignature> =
                    BTreeMap::new();

                for ((off_r, oa10_r), sp) in off_recs
                    .iter()
                    .zip(oa10_recs.iter())
                    .zip(frontend.spans.iter())
                {
                    let dc = DvRv01DiagnosticCandidate::from_diagnostic_pair(
                        off_r,
                        oa10_r,
                        sp.sentence_id,
                    );
                    sig_by_span.insert(
                        (off_r.start_byte, off_r.end_byte),
                        extract_sig_from_record(off_r),
                    );
                    diag_cands.push(dc);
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

                // Build witness adjacency for twin metadata
                let mut obs_to_cand: BTreeMap<&str, usize> = BTreeMap::new();
                let mut cluster_members: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
                for (ci, c) in bound.candidates.iter().enumerate() {
                    if let Some(oid) = c.gold_obs_id.as_deref() {
                        obs_to_cand.insert(oid, ci);
                    }
                    if let Some(cid) = c.identity_cluster_id.as_deref() {
                        cluster_members.entry(cid).or_default().push(ci);
                    }
                }
                let mut edge_adj: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
                for e in &bound.relations {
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

                for (ci, c) in bound.candidates.iter().enumerate() {
                    let Some(sig) = sig_by_span.get(&(c.start_byte, c.end_byte)) else {
                        continue;
                    };
                    let mut ws = BTreeSet::new();
                    if let Some(cid) = c.identity_cluster_id.as_deref() {
                        if let Some(ms) = cluster_members.get(cid) {
                            for &mi in ms {
                                if mi != ci {
                                    ws.insert(mi);
                                }
                            }
                        }
                    }
                    if let Some(nbs) = edge_adj.get(&ci) {
                        for &nb in nbs {
                            if nb != ci {
                                ws.insert(nb);
                            }
                        }
                    }
                    let has_remote_gold_witness = ws
                        .iter()
                        .any(|&wi| bound.candidates[wi].sentence_id != c.sentence_id);
                    let mut remote_op_witness_types = BTreeSet::new();
                    let mut has_remote_op_witness = false;
                    for &wi in &ws {
                        let w = &bound.candidates[wi];
                        if w.sentence_id != c.sentence_id {
                            if let RecognitionDisposition::EntityTyped(cls) =
                                w.disposition_for(RecognitionPolicyArm::OfficialDeferralOn)
                            {
                                has_remote_op_witness = true;
                                remote_op_witness_types.insert(cls);
                            }
                        }
                    }

                    let base_h = hash_seq(&sig.base_seq);
                    let rf3_h = hash_seq(&sig.rf3_seq);
                    let rf1_h = hash_seq(&sig.rf1_seq);
                    let base_rf1_h = hash_full_native(&base_h, "", &rf1_h);
                    let base_rf3_h = hash_full_native(&base_h, &rf3_h, "");
                    let full_h = hash_full_native(&base_h, &rf3_h, &rf1_h);
                    let base_bag_h = hash_bag(&sig.base_bag);
                    let full_bag_h = hash_full_native(&base_bag_h, &rf3_h, &rf1_h);
                    let c0_h = hash_seq(&sig.c0_seq);
                    let d = c.diag.as_ref().unwrap();

                    twin_metas.push(TwinCandidateMeta {
                        stratum,
                        doc_id: bound.document_id.clone(),
                        source_id: bound.source_id.clone(),
                        start_byte: c.start_byte,
                        end_byte: c.end_byte,
                        sentence_id: c.sentence_id,
                        surface_text: c.surface_text.clone(),
                        surface_lower: c.surface_text.to_ascii_lowercase(),
                        is_gold_entity: c.is_gold_entity,
                        is_gold_typed: c.is_gold_typed,
                        gold_mapped_type: c.gold_mapped_type,
                        official_outcome: c.official_outcome,
                        official_disposition: d.official_disposition,
                        q: d.q,
                        best_type_prob: d.best_type_prob,
                        u: d.u,
                        has_remote_gold_witness,
                        has_remote_op_witness,
                        remote_op_witness_types,
                        base_seq_sha256: base_h,
                        base_rf1_seq_sha256: base_rf1_h,
                        base_rf3_seq_sha256: base_rf3_h,
                        full_seq_sha256: full_h,
                        full_bag_sha256: full_bag_h,
                        c0_seq_sha256: c0_h,
                    });
                }

                bound_docs.push(bound);
            }
            (bound_docs, total_cands, total_stripped_llm)
        };

    let (bound_da_reg, reg_cands, reg_stripped) = run_and_bind(&raw_da_reg, "DA-REG");
    let (bound_da_sel, sel_cands, sel_stripped) = run_and_bind(&raw_da_sel_clean, "DA-SELECT");
    assert_eq!(reg_cands, 200_783);
    assert_eq!(sel_cands, 45_152);
    assert_eq!(reg_stripped, 0);
    assert_eq!(sel_stripped, 1285);

    let mut bound_combined = Vec::with_capacity(bound_da_reg.len() + bound_da_sel.len());
    bound_combined.extend(bound_da_reg.iter().cloned());
    bound_combined.extend(bound_da_sel.iter().cloned());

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

    // ------------------------------------------------------------------------
    // 4. Audit All W1 & W2 Numbers Against DV-RV-01 Receipts
    // ------------------------------------------------------------------------
    let w1_saved = json_utf16::parse(&read_text_guarded(
        &rv01_root.join("receipts\\WM01A-W1-DISCOURSE-OPPORTUNITY-ATLAS.json"),
    ))
    .expect("parse saved W1");
    let w2_saved = json_utf16::parse(&read_text_guarded(
        &rv01_root.join("receipts\\WM01A-W2-ORACLE-SUFFICIENCY.json"),
    ))
    .expect("parse saved W2");

    let seed = 20261206u64;
    let w1_live_comb_off =
        compute_w1_discourse_opportunity_atlas(&bound_combined, RecognitionPolicyArm::OfficialDeferralOn);
    let w1_live_reg_off =
        compute_w1_discourse_opportunity_atlas(&bound_da_reg, RecognitionPolicyArm::OfficialDeferralOn);
    let w1_live_sel_off =
        compute_w1_discourse_opportunity_atlas(&bound_da_sel, RecognitionPolicyArm::OfficialDeferralOn);
    let w1_live_redoc_off = compute_w1_discourse_opportunity_atlas(
        &bound_sel_redocred,
        RecognitionPolicyArm::OfficialDeferralOn,
    );

    let w2_live_reg_off = compute_w2_oracle_sufficiency(
        &bound_da_reg,
        RecognitionPolicyArm::OfficialDeferralOn,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_live_reg_oa10 = compute_w2_oracle_sufficiency(
        &bound_da_reg,
        RecognitionPolicyArm::DiagnosticOa10NoDeferral,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_live_redoc_off = compute_w2_oracle_sufficiency(
        &bound_sel_redocred,
        RecognitionPolicyArm::OfficialDeferralOn,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_live_sel_off = compute_w2_oracle_sufficiency(
        &bound_da_sel,
        RecognitionPolicyArm::OfficialDeferralOn,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );
    let w2_live_comb_off = compute_w2_oracle_sufficiency(
        &bound_combined,
        RecognitionPolicyArm::OfficialDeferralOn,
        3,
        PRECOMMITTED_BOOTSTRAP_ITERS,
        seed,
    );

    // Verify exact parity between live DVRVGEN2 run and DV-RV-01 saved W1/W2 JSONs
    let check_w1_exact = |saved_node: &Json, live: &discovery_virus_wm_01b::consumers::W1DiscourseOpportunityAtlas, label: &str| {
        let lj = live.to_json();
        assert_eq!(
            j_usize(saved_node, "total_gold_entities"),
            j_usize(&lj, "total_gold_entities"),
            "W1 gold_entities mismatch on {label}"
        );
        assert_eq!(
            saved_node.get("outcome_census").unwrap().pretty(),
            lj.get("outcome_census").unwrap().pretty(),
            "W1 outcome_census mismatch on {label}"
        );
        assert_eq!(
            saved_node.get("witness_reachability").unwrap().pretty(),
            lj.get("witness_reachability").unwrap().pretty(),
            "W1 witness_reachability mismatch on {label}"
        );
    };
    check_w1_exact(
        w1_saved.get("combined_486").unwrap().get("official_deferral_on").unwrap(),
        &w1_live_comb_off,
        "combined_486",
    );
    check_w1_exact(
        w1_saved.get("da_reg_326").unwrap().get("official_deferral_on").unwrap(),
        &w1_live_reg_off,
        "da_reg_326",
    );
    check_w1_exact(
        w1_saved.get("da_select_160_clean").unwrap().get("official_deferral_on").unwrap(),
        &w1_live_sel_off,
        "da_select_160_clean",
    );
    check_w1_exact(
        w1_saved.get("source_strata").unwrap().get("da_select_redocred_154_official").unwrap(),
        &w1_live_redoc_off,
        "da_select_redocred_154",
    );

    let check_w2_exact = |saved_node: &Json, live: &discovery_virus_wm_01b::consumers::W2OracleSufficiencyReport, label: &str| {
        let lj = live.to_json();
        let st = saved_node.get("tiers").unwrap().as_arr().unwrap();
        let lt = lj.get("tiers").unwrap().as_arr().unwrap();
        assert_eq!(st.len(), lt.len());
        for (a, b) in st.iter().zip(lt.iter()) {
            assert_eq!(j_usize(a, "exact_tp"), j_usize(b, "exact_tp"), "W2 exact_tp mismatch on {label}");
            assert_eq!(j_usize(a, "joint_tp"), j_usize(b, "joint_tp"), "W2 joint_tp mismatch on {label}");
            assert_eq!(j_usize(a, "pred_admitted"), j_usize(b, "pred_admitted"), "W2 pred_adm mismatch on {label}");
            assert_eq!(j_usize(a, "pred_typed"), j_usize(b, "pred_typed"), "W2 pred_typed mismatch on {label}");
            assert_eq!(j_usize(a, "unannotated_pred"), j_usize(b, "unannotated_pred"), "W2 unann mismatch on {label}");
        }
    };
    check_w2_exact(
        w2_saved.get("da_reg_326").unwrap().get("official_deferral_on").unwrap(),
        &w2_live_reg_off,
        "da_reg_326_off",
    );
    check_w2_exact(
        w2_saved.get("da_reg_326").unwrap().get("oa10_deferral_off").unwrap(),
        &w2_live_reg_oa10,
        "da_reg_326_oa10",
    );
    check_w2_exact(
        w2_saved.get("da_select_redocred_154").unwrap().get("official_deferral_on").unwrap(),
        &w2_live_redoc_off,
        "da_select_redocred_154_off",
    );
    check_w2_exact(
        w2_saved.get("da_select_160_clean").unwrap().get("official_deferral_on").unwrap(),
        &w2_live_sel_off,
        "da_select_160_off",
    );
    check_w2_exact(
        w2_saved.get("combined_486").unwrap().get("official_deferral_on").unwrap(),
        &w2_live_comb_off,
        "combined_486_off",
    );
    println!("[AUDIT] Bitwise exact W1 & W2 parity verified across all strata under DVRVGEN2!");

    // ------------------------------------------------------------------------
    // 5. B0.2: Authority & Leakage Reconciliation (ORACLE-AUTHORITY-RECONCILIATION.json)
    // ------------------------------------------------------------------------
    let strata_list: [(&str, &[Wm01aRecognizedDoc]); 5] = [
        ("da_reg_326", &bound_da_reg),
        ("da_select_redocred_154", &bound_sel_redocred),
        ("da_select_craft_6", &bound_sel_craft),
        ("da_select_160_clean", &bound_da_sel),
        ("combined_486", &bound_combined),
    ];

    let mut pred_adm_minus_exact_tp_j = Json::obj();
    let mut l3_variant_ablation_j = Json::obj();

    for &(sname, sdocs) in &strata_list {
        let rep = compute_w2_oracle_sufficiency(
            sdocs,
            RecognitionPolicyArm::OfficialDeferralOn,
            3,
            10,
            seed,
        );
        let mut diffs = Vec::new();
        for t in &rep.tiers {
            let fp_plus_unann = t.pred_admitted - t.exact_tp;
            diffs.push(
                Json::obj()
                    .put("tier", t.tier_name.clone())
                    .put("pred_admitted", t.pred_admitted)
                    .put("exact_tp", t.exact_tp)
                    .put("pred_adm_minus_exact_tp", fp_plus_unann)
                    .put("unannotated_pred", t.unannotated_pred),
            );
        }
        pred_adm_minus_exact_tp_j = pred_adm_minus_exact_tp_j.put(sname, Json::Arr(diffs));

        let v_main = eval_l3_dedup_variant(sdocs, RecognitionPolicyArm::OfficialDeferralOn, false, false, true);
        let v_dedup = eval_l3_dedup_variant(sdocs, RecognitionPolicyArm::OfficialDeferralOn, true, false, true);
        let v_dedup_no_ooo = eval_l3_dedup_variant(sdocs, RecognitionPolicyArm::OfficialDeferralOn, true, false, false);
        let v_dedup_bridg = eval_l3_dedup_variant(sdocs, RecognitionPolicyArm::OfficialDeferralOn, true, true, true);
        let mk_v = |v: (usize, usize, usize, usize, f64, f64)| -> Json {
            Json::obj()
                .put("exact_tp", v.0)
                .put("joint_tp", v.1)
                .put("pred_admitted", v.2)
                .put("pred_typed", v.3)
                .put("exact_f1", v.4)
                .put("joint_f1", v.5)
        };
        l3_variant_ablation_j = l3_variant_ablation_j.put(
            sname,
            Json::obj()
                .put("main_l3_double_counted_cluster_plus_edge_repair_ooo", mk_v(v_main))
                .put("dedup_witnesses_repair_ooo_matches_k_curve_all", mk_v(v_dedup))
                .put("dedup_witnesses_preserve_hit_ooo", mk_v(v_dedup_no_ooo))
                .put("dedup_witnesses_with_bridging_edges", mk_v(v_dedup_bridg)),
        );
    }

    let treatment_classifications = Json::Arr(vec![
        Json::obj()
            .put("treatment_id", "L0_BASELINE_FROZEN_OFFICIAL")
            .put("authority_class", "OPERATIONAL_TARGET_BLIND")
            .put("source_ref", "src/consumers/mod.rs:1611-1617")
            .put("uses_gold_target_mask", false)
            .put("uses_gold_links_or_clusters", false)
            .put("uses_gold_labels", false)
            .put("notes", "Frozen DVRVGEN2 / DV7CAP01 output with deferral ON (tau_defer=0.40); gold used post-hoc for scoring only."),
        Json::obj()
            .put("treatment_id", "L0_BASELINE_OA10_NO_DEFERRAL")
            .put("authority_class", "OPERATIONAL_TARGET_BLIND")
            .put("source_ref", "src/consumers/mod.rs:299-307,1611-1617")
            .put("uses_gold_target_mask", false)
            .put("uses_gold_links_or_clusters", false)
            .put("uses_gold_labels", false)
            .put("notes", "Diagnostic comparator disabling deferral (EntityTypeUnknown -> EntityTyped(best_type))."),
        Json::obj()
            .put("treatment_id", "OPERATIONAL_ANCHOR_FRONTIER")
            .put("authority_class", "OPERATIONAL_TARGET_BLIND")
            .put("source_ref", "src/bin/wm01a_rv01_run.rs:872-928")
            .put("uses_gold_target_mask", false)
            .put("uses_gold_links_or_clusters", false)
            .put("uses_gold_labels", false)
            .put("notes", "Thresholding on operational (q, best_type_prob) only; unannotated_pred counts EntityTyped only (102 vs 138 in W2)."),
        Json::obj()
            .put("treatment_id", "L1_ENLARGED_LOCAL_WINDOW_W1_W3_W5")
            .put("authority_class", "EVALUATOR_ADDRESSED")
            .put("source_ref", "src/consumers/mod.rs:1653-1723")
            .put("uses_gold_target_mask", true)
            .put("uses_gold_links_or_clusters", true)
            .put("uses_gold_labels", false)
            .put("notes", "Masks targets via !c.is_gold_entity, retrieves witnesses via evaluator-only identity_cluster_id + doc.relations filtered to |sd|<=W, and reads operational orig_disps[wi]. Also repairs EntityOutOfOntology on gold OOO spans into EntityTyped."),
        Json::obj()
            .put("treatment_id", "L2_CAUSAL_OPERATIONAL_DISCOURSE")
            .put("authority_class", "EVALUATOR_ADDRESSED")
            .put("source_ref", "src/consumers/mod.rs:1653-1723")
            .put("uses_gold_target_mask", true)
            .put("uses_gold_links_or_clusters", true)
            .put("uses_gold_labels", false)
            .put("notes", "Same evaluator-addressed target mask and gold cluster/edge addressing as L1, restricted to w.start_byte < c.start_byte and excluding OmniscientWriterGold edges."),
        Json::obj()
            .put("treatment_id", "L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE")
            .put("authority_class", "EVALUATOR_ADDRESSED")
            .put("source_ref", "src/consumers/mod.rs:1653-1723")
            .put("uses_gold_target_mask", true)
            .put("uses_gold_links_or_clusters", true)
            .put("uses_gold_labels", false)
            .put("notes", "Evaluator-addressed bidirectional repair over gold cluster/edge links (Identity/Apposition/Copular; excludes Bridging; double-counts cluster+edge witnesses)."),
        Json::obj()
            .put("treatment_id", "MINIMUM_WITNESS_L3_CURVE_K0")
            .put("authority_class", "OPERATIONAL_TARGET_BLIND")
            .put("source_ref", "src/bin/wm01a_rv01_run.rs:948-950")
            .put("uses_gold_target_mask", false)
            .put("uses_gold_links_or_clusters", false)
            .put("uses_gold_labels", false)
            .put("notes", "max_k=0 skips repair loop, reproducing L0_BASELINE_FROZEN."),
        Json::obj()
            .put("treatment_id", "MINIMUM_WITNESS_L3_CURVE_K1_K2_K3_ALL")
            .put("authority_class", "EVALUATOR_ADDRESSED")
            .put("source_ref", "src/bin/wm01a_rv01_run.rs:982-1037")
            .put("uses_gold_target_mask", true)
            .put("uses_gold_links_or_clusters", true)
            .put("uses_gold_labels", false)
            .put("notes", "Evaluator-addressed like L3, but deduplicates cluster+edge witnesses via BTreeSet<usize> before nearest-k sorting."),
        Json::obj()
            .put("treatment_id", "L4_PRIVILEGED_GOLD_ORACLE_UPPER_BOUND")
            .put("authority_class", "PRIVILEGED_ORACLE")
            .put("source_ref", "src/consumers/mod.rs:1666-1675")
            .put("uses_gold_target_mask", true)
            .put("uses_gold_links_or_clusters", true)
            .put("uses_gold_labels", true)
            .put("notes", "Directly assigns gold_mapped_type / EntityOutOfOntology on all AccessibleExact gold entities."),
        Json::obj()
            .put("treatment_id", "W1_OUTCOME_AND_ACCESSIBILITY_CENSUS")
            .put("authority_class", "OPERATIONAL_TARGET_BLIND")
            .put("source_ref", "src/consumers/mod.rs:1248-1300")
            .put("uses_gold_target_mask", false)
            .put("uses_gold_links_or_clusters", false)
            .put("uses_gold_labels", false)
            .put("notes", "Generator is target-blind L0; evaluator classifies outcomes post-hoc."),
        Json::obj()
            .put("treatment_id", "W1_WITNESS_REACHABILITY_AND_DISTANCE")
            .put("authority_class", "EVALUATOR_ADDRESSED")
            .put("source_ref", "src/consumers/mod.rs:1342-1444")
            .put("uses_gold_target_mask", true)
            .put("uses_gold_links_or_clusters", true)
            .put("uses_gold_labels", false)
            .put("notes", "Includes Bridging edges in addition to Identity/Apposition/Copular; evaluates operational EntityTyped witnesses on target failure opportunities."),
        Json::obj()
            .put("treatment_id", "W1_CUE_FIDELITY_AND_SURFACE_TWINS")
            .put("authority_class", "PRIVILEGED_ORACLE")
            .put("source_ref", "src/bin/wm01a_rv01_run.rs:774-823; src/consumers/mod.rs:1369-1455")
            .put("uses_gold_target_mask", true)
            .put("uses_gold_links_or_clusters", true)
            .put("uses_gold_labels", true)
            .put("notes", "Diagnostic oracle-stratified measurements reading c.gold_mapped_type to measure cue agreement and surface twin label diversity."),
    ]);

    let auth_reconcile_json = Json::obj()
        .put("contract", "wm01b.oracle-authority-reconciliation/v1")
        .put("generation_id", dvrv_mat.generation_id.clone())
        .put("generation_sha256", dvrv_mat.gen.generation_sha256.clone())
        .put("treatment_classifications", treatment_classifications)
        .put("pred_admitted_minus_exact_tp_invariance", pred_adm_minus_exact_tp_j)
        .put("l3_double_counting_and_edge_ablation", l3_variant_ablation_j);
    write_json(
        &wm01b_root.join("receipts\\ORACLE-AUTHORITY-RECONCILIATION.json"),
        &auth_reconcile_json,
    );

    // ------------------------------------------------------------------------
    // 6. B0.3: Witness Curve & Denominator Receipt (WITNESS-CURVE-DENOMINATOR-RECEIPT.json)
    // ------------------------------------------------------------------------
    let mut curve_strata_j = Json::obj();
    for &(sname, sdocs) in &[
        ("da_reg_326", bound_da_reg.as_slice()),
        ("da_select_redocred_154", bound_sel_redocred.as_slice()),
        ("da_select_160_clean", bound_da_sel.as_slice()),
        ("combined_486", bound_combined.as_slice()),
    ] {
        let mut arm_obj = Json::obj();
        for &(arm_k, arm) in &[
            ("official_deferral_on", RecognitionPolicyArm::OfficialDeferralOn),
            ("oa10_deferral_off", RecognitionPolicyArm::DiagnosticOa10NoDeferral),
        ] {
            let pts = eval_k_curve(sdocs, arm);
            let main_w2 = compute_w2_oracle_sufficiency(sdocs, arm, 3, 10, seed);
            let l0_w2 = main_w2
                .tiers
                .iter()
                .find(|t| t.tier_name == "L0_BASELINE_FROZEN")
                .unwrap();
            let l3_w2 = main_w2
                .tiers
                .iter()
                .find(|t| t.tier_name == "L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE")
                .unwrap();

            let k0 = pts[0];
            let k1 = pts[1];
            let kall = pts[4];

            let f1_gain_k1 = k1.joint_f1 - k0.joint_f1;
            let f1_gain_kall = kall.joint_f1 - k0.joint_f1;
            let f1_gain_main_l3 = l3_w2.joint_typed_f1 - l0_w2.joint_typed_f1;

            let tp_gain_k1 = k1.joint_tp as i64 - k0.joint_tp as i64;
            let tp_gain_kall = kall.joint_tp as i64 - k0.joint_tp as i64;
            let tp_gain_main_l3 = l3_w2.joint_tp as i64 - l0_w2.joint_tp as i64;

            let pts_j: Vec<Json> = pts
                .iter()
                .map(|p| {
                    let lbl = if p.max_k == usize::MAX {
                        "all".to_string()
                    } else {
                        format!("k_le_{}", p.max_k)
                    };
                    Json::obj()
                        .put("cap", lbl)
                        .put("gold_typed", p.gold_typed)
                        .put("pred_typed", p.pred_typed)
                        .put("joint_tp", p.joint_tp)
                        .put("unannotated_pred_w2_all_adm", p.unannotated_pred_all_adm)
                        .put("unannotated_pred_typed_only", p.unannotated_pred_typed)
                        .put("joint_precision_conservative", p.joint_precision_cons)
                        .put("joint_recall", p.joint_recall)
                        .put("joint_f1", p.joint_f1)
                })
                .collect();

            arm_obj = arm_obj.put(
                arm_k,
                Json::obj()
                    .put("curve_points", Json::Arr(pts_j))
                    .put(
                        "main_w2_l3_reference",
                        Json::obj()
                            .put("l0_joint_tp", l0_w2.joint_tp)
                            .put("l0_joint_f1", l0_w2.joint_typed_f1)
                            .put("l3_joint_tp", l3_w2.joint_tp)
                            .put("l3_pred_typed", l3_w2.pred_typed)
                            .put("l3_joint_f1", l3_w2.joint_typed_f1),
                    )
                    .put(
                        "k1_retention_reconciliation",
                        Json::obj()
                            .put("k1_joint_f1_gain_pp", f1_gain_k1 * 100.0)
                            .put("kall_joint_f1_gain_pp", f1_gain_kall * 100.0)
                            .put("main_l3_joint_f1_gain_pp", f1_gain_main_l3 * 100.0)
                            .put("k1_joint_tp_gain", tp_gain_k1)
                            .put("kall_joint_tp_gain", tp_gain_kall)
                            .put("main_l3_joint_tp_gain", tp_gain_main_l3)
                            .put(
                                "pct_joint_f1_gain_retained_vs_kall",
                                if f1_gain_kall > 0.0 {
                                    (f1_gain_k1 / f1_gain_kall) * 100.0
                                } else {
                                    0.0
                                },
                            )
                            .put(
                                "pct_joint_tp_gain_retained_vs_kall",
                                if tp_gain_kall > 0 {
                                    (tp_gain_k1 as f64 / tp_gain_kall as f64) * 100.0
                                } else {
                                    0.0
                                },
                            )
                            .put(
                                "pct_joint_f1_gain_retained_vs_main_l3",
                                if f1_gain_main_l3 > 0.0 {
                                    (f1_gain_k1 / f1_gain_main_l3) * 100.0
                                } else {
                                    0.0
                                },
                            )
                            .put(
                                "pct_joint_tp_gain_retained_vs_main_l3",
                                if tp_gain_main_l3 > 0 {
                                    (tp_gain_k1 as f64 / tp_gain_main_l3 as f64) * 100.0
                                } else {
                                    0.0
                                },
                            ),
                    ),
            );
        }
        curve_strata_j = curve_strata_j.put(sname, arm_obj);
    }

    let witness_curve_json = Json::obj()
        .put("contract", "wm01b.witness-curve-denominator-receipt/v1")
        .put("handoff_errata_documented", Json::obj()
            .put("da_reg_claimed_kall_gain_pp", 8.20)
            .put("da_reg_actual_kall_gain_pp", 8.30428479558493)
            .put("da_reg_95_5_pct_is_joint_tp_ratio_vs_kall", "1471 / 1541 = 95.457%")
            .put("da_reg_94_2_pct_is_joint_f1_ratio_vs_kall_and_tp_vs_main_l3", "7.82855 / 8.30428 = 94.271% (F1 vs kall); 1471 / 1561 = 94.234% (TP vs main L3)")
            .put("da_reg_92_8_pct_is_joint_f1_ratio_vs_main_l3", "7.82855 / 8.44021 = 92.753%")
            .put("redocred_97_0_pct_is_joint_tp_ratio_vs_kall", "227 / 234 = 97.009%")
            .put("redocred_95_5_pct_is_joint_f1_ratio_vs_kall", "5.10326 / 5.34131 = 95.543%")
            .put("redocred_96_8_pct_is_joint_f1_ratio_vs_main_l3", "5.10326 / 5.27330 = 96.775%"))
        .put("strata", curve_strata_j);
    write_json(
        &wm01b_root.join("receipts\\WITNESS-CURVE-DENOMINATOR-RECEIPT.json"),
        &witness_curve_json,
    );

    // ------------------------------------------------------------------------
    // 7. B0.4: Occurrence Census Reconciliation (OCCURRENCE-CENSUS-RECONCILIATION.json)
    // ------------------------------------------------------------------------
    let mut census_j = Json::obj();
    for &(sname, sdocs) in &strata_list {
        let dec_off = compute_census_decomposition(sdocs, RecognitionPolicyArm::OfficialDeferralOn);
        let dec_oa10 =
            compute_census_decomposition(sdocs, RecognitionPolicyArm::DiagnosticOa10NoDeferral);
        census_j = census_j.put(
            sname,
            Json::obj()
                .put("official_deferral_on", dec_off.to_json())
                .put("oa10_deferral_off", dec_oa10.to_json()),
        );
    }

    let comb_dec =
        compute_census_decomposition(&bound_combined, RecognitionPolicyArm::OfficialDeferralOn);
    let reg_dec =
        compute_census_decomposition(&bound_da_reg, RecognitionPolicyArm::OfficialDeferralOn);

    let occ_reconcile_json = Json::obj()
        .put("contract", "wm01b.occurrence-census-reconciliation/v1")
        .put(
            "da_reg_span_vs_tn_reconciliation",
            Json::obj()
                .put("p6_evaluated_spans", reg_dec.p6_evaluated_spans)
                .put("gold_only_unproposed_spans", reg_dec.gold_only_unproposed_spans)
                .put("total_bound_all_spans", reg_dec.total_bound_spans)
                .put("tn_total_in_w1", reg_dec.tn_total)
                .put("tn_from_p6_rejected_no_gold", reg_dec.tn_from_p6_rejected_no_gold)
                .put(
                    "tn_from_p6_rejected_gold_non_entity",
                    reg_dec.tn_from_p6_rejected_gold_non_entity,
                )
                .put(
                    "tn_from_gold_only_non_entity",
                    reg_dec.tn_from_gold_only_non_entity,
                )
                .put("fn_unproposed_gold_entities", reg_dec.gold_only_entity_fn_unproposed),
        )
        .put(
            "accessible_witnessed_failure_reconciliation",
            Json::obj()
                .put(
                    "w1_total_witnessed_opportunities_with_bridging",
                    comb_dec.accessible_witnessed_w1_with_bridging
                        + comb_dec.unproposed_witnessed_w1_with_bridging,
                )
                .put(
                    "w1_unproposed_witnessed_opportunities",
                    comb_dec.unproposed_witnessed_w1_with_bridging,
                )
                .put(
                    "w1_accessible_witnessed_opportunities",
                    comb_dec.accessible_witnessed_w1_with_bridging,
                )
                .put("total_accessible_failures", comb_dec.accessible_failures)
                .put(
                    "accessible_witnessed_pct",
                    (comb_dec.accessible_witnessed_w1_with_bridging as f64
                        / comb_dec.accessible_failures as f64)
                        * 100.0,
                )
                .put(
                    "w2_accessible_witnessed_no_bridging",
                    comb_dec.accessible_witnessed_w2_no_bridging,
                )
                .put(
                    "w2_accessible_needs_repair_total",
                    comb_dec.accessible_needs_repair_w2_no_bridging,
                )
                .put(
                    "w2_accessible_needs_repair_witnessed",
                    comb_dec.accessible_needs_repair_witnessed_w2,
                )
                .put(
                    "accessible_mistyped_witnessed_w1_not_repaired_in_w2",
                    comb_dec.accessible_mistyped_witnessed_w1,
                ),
        )
        .put("strata", census_j);
    write_json(
        &wm01b_root.join("receipts\\OCCURRENCE-CENSUS-RECONCILIATION.json"),
        &occ_reconcile_json,
    );

    // ------------------------------------------------------------------------
    // 8. B0.5: Repaired Controlled Identifiability Instrument
    // ------------------------------------------------------------------------
    // Group candidates across all 486 docs:
    // (A) Surface-twin groups (`surface_lower`) — WM-01A proxy
    // (B) C0-only feature-identical twins (`c0_seq_sha256` among gold entities)
    // (C) Native `phi_base` sequence-identical twins (`base_seq_sha256`)
    // (D) Native full `(phi_base, phi_RF3, phi_RF1)` sequence-identical twins (`full_seq_sha256`)
    // (E) Canonical bag `(phi_base_bag, phi_RF3, phi_RF1)` twins (`full_bag_sha256`)

    let mut by_surface_typed: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut by_c0_gold_typed: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut by_base_gold_typed: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut by_base_rf1_gold_typed: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut by_full_gold_typed: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut by_bag_gold_typed: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut by_full_all_p6: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut by_base_all_p6: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut by_base_rf3_all_p6: BTreeMap<&str, Vec<usize>> = BTreeMap::new();

    for (idx, m) in twin_metas.iter().enumerate() {
        by_full_all_p6
            .entry(m.full_seq_sha256.as_str())
            .or_default()
            .push(idx);
        by_base_all_p6
            .entry(m.base_seq_sha256.as_str())
            .or_default()
            .push(idx);
        by_base_rf3_all_p6
            .entry(m.base_rf3_seq_sha256.as_str())
            .or_default()
            .push(idx);
        if m.is_gold_typed {
            by_surface_typed
                .entry(m.surface_lower.as_str())
                .or_default()
                .push(idx);
            by_c0_gold_typed
                .entry(m.c0_seq_sha256.as_str())
                .or_default()
                .push(idx);
            by_base_gold_typed
                .entry(m.base_seq_sha256.as_str())
                .or_default()
                .push(idx);
            by_base_rf1_gold_typed
                .entry(m.base_rf1_seq_sha256.as_str())
                .or_default()
                .push(idx);
            by_full_gold_typed
                .entry(m.full_seq_sha256.as_str())
                .or_default()
                .push(idx);
            by_bag_gold_typed
                .entry(m.full_bag_sha256.as_str())
                .or_default()
                .push(idx);
        }
    }

    // Also compute WM-01A's exact all-gold surface twins (including FN_UNPROPOSED)
    let mut all_gold_surf_map: BTreeMap<String, Vec<(Option<EntityClass>, bool, bool)>> =
        BTreeMap::new();
    for doc in &bound_combined {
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
            let mut ws = BTreeSet::new();
            if let Some(cid) = c.identity_cluster_id.as_deref() {
                if let Some(ms) = cluster_members.get(cid) {
                    for &mi in ms {
                        if mi != ci {
                            ws.insert(mi);
                        }
                    }
                }
            }
            if let Some(nbs) = edge_adj.get(&ci) {
                for &nb in nbs {
                    if nb != ci {
                        ws.insert(nb);
                    }
                }
            }
            let rem_gold = ws.iter().any(|&wi| doc.candidates[wi].sentence_id != c.sentence_id);
            let rem_op = ws.iter().any(|&wi| {
                doc.candidates[wi].sentence_id != c.sentence_id
                    && matches!(
                        doc.candidates[wi].disposition_for(RecognitionPolicyArm::OfficialDeferralOn),
                        RecognitionDisposition::EntityTyped(_)
                    )
            });
            all_gold_surf_map
                .entry(c.surface_text.to_ascii_lowercase())
                .or_default()
                .push((c.gold_mapped_type, rem_gold, rem_op));
        }
    }
    let mut wm01a_typed_surf_groups = 0usize;
    let mut wm01a_typed_surf_occs = 0usize;
    let mut wm01a_typed_surf_rem_gold = 0usize;
    let mut wm01a_typed_surf_rem_op = 0usize;
    for occs in all_gold_surf_map.values() {
        let distinct_typed: BTreeSet<EntityClass> = occs.iter().filter_map(|&(t, _, _)| t).collect();
        if distinct_typed.len() > 1 {
            wm01a_typed_surf_groups += 1;
            wm01a_typed_surf_occs += occs.len();
            wm01a_typed_surf_rem_gold += occs.iter().filter(|&&(_, g, _)| g).count();
            wm01a_typed_surf_rem_op += occs.iter().filter(|&&(_, _, o)| o).count();
        }
    }

    // Count groups with >=2 distinct K=4 types (or >=2 distinct Option<EntityClass> / is_gold_entity)
    let count_typed_ambig = |map: &BTreeMap<&str, Vec<usize>>| -> (usize, usize, usize, usize) {
        let mut groups = 0usize;
        let mut occs = 0usize;
        let mut rem_gold = 0usize;
        let mut rem_op = 0usize;
        for idxs in map.values() {
            let classes: BTreeSet<EntityClass> = idxs
                .iter()
                .filter_map(|&i| twin_metas[i].gold_mapped_type)
                .collect();
            if classes.len() > 1 {
                groups += 1;
                occs += idxs.len();
                rem_gold += idxs
                    .iter()
                    .filter(|&&i| twin_metas[i].has_remote_gold_witness)
                    .count();
                rem_op += idxs
                    .iter()
                    .filter(|&&i| twin_metas[i].has_remote_op_witness)
                    .count();
            }
        }
        (groups, occs, rem_gold, rem_op)
    };

    let count_entity_vs_nonent_ambig = |map: &BTreeMap<&str, Vec<usize>>| -> (usize, usize, usize) {
        let mut groups = 0usize;
        let mut occs = 0usize;
        let mut k4_ambig_groups = 0usize;
        for idxs in map.values() {
            let mut has_ent = false;
            let mut has_non = false;
            let mut k4s = BTreeSet::new();
            for &i in idxs {
                if twin_metas[i].is_gold_entity {
                    has_ent = true;
                } else {
                    has_non = true;
                }
                if let Some(t) = twin_metas[i].gold_mapped_type {
                    k4s.insert(t);
                }
            }
            if has_ent && has_non {
                groups += 1;
                occs += idxs.len();
            }
            if k4s.len() > 1 {
                k4_ambig_groups += 1;
            }
        }
        (groups, occs, k4_ambig_groups)
    };

    let surf_typed_stats = count_typed_ambig(&by_surface_typed);
    let c0_gold_stats = count_typed_ambig(&by_c0_gold_typed);
    let base_typed_stats = count_typed_ambig(&by_base_gold_typed);
    let base_rf1_typed_stats = count_typed_ambig(&by_base_rf1_gold_typed);
    let full_typed_stats = count_typed_ambig(&by_full_gold_typed);
    let bag_typed_stats = count_typed_ambig(&by_bag_gold_typed);
    let full_all_p6_stats = count_entity_vs_nonent_ambig(&by_full_all_p6);
    let base_all_p6_stats = count_entity_vs_nonent_ambig(&by_base_all_p6);
    let base_rf3_all_p6_stats = count_entity_vs_nonent_ambig(&by_base_rf3_all_p6);

    // Within the 90 WM-01A surface-twin groups (wait: surface_typed vs WM-01A's all-gold surface_twins),
    // check how many surface-twin groups contain ANY pair with matching base_seq, full_seq, or c0_seq!
    let mut surf_groups_with_any_base_match = 0usize;
    let mut surf_groups_with_any_full_match = 0usize;
    let mut surf_groups_with_any_c0_match = 0usize;
    let mut surf_groups_local_info_limitation = 0usize;
    let mut local_info_limitation_occs = 0usize;
    let mut local_info_limitation_remote_op_resolvable = 0usize;

    let mut lexical_pair_indices: Option<(usize, usize)> = None;
    let mut local_lim_pair_indices: Option<(usize, usize)> = None;

    for idxs in by_surface_typed.values() {
        let classes: BTreeSet<EntityClass> = idxs
            .iter()
            .filter_map(|&i| twin_metas[i].gold_mapped_type)
            .collect();
        if classes.len() <= 1 {
            continue;
        }
        let mut found_base = false;
        let mut found_full = false;
        let mut found_c0 = false;
        let mut has_local_lim = false;
        for a in 0..idxs.len() {
            let ma = &twin_metas[idxs[a]];
            let is_local_fail = matches!(
                ma.official_outcome,
                CandidateEvalOutcome::DeferredUnknown
                    | CandidateEvalOutcome::MisTyped
                    | CandidateEvalOutcome::MisroutedToOoo
                    | CandidateEvalOutcome::FalseNegativeBelowTauExist
                    | CandidateEvalOutcome::FalseNegativeBc1Pruned
            );
            if is_local_fail {
                has_local_lim = true;
                local_info_limitation_occs += 1;
                if ma.has_remote_op_witness {
                    local_info_limitation_remote_op_resolvable += 1;
                }
            }
            for b in (a + 1)..idxs.len() {
                let mb = &twin_metas[idxs[b]];
                if ma.gold_mapped_type != mb.gold_mapped_type {
                    if ma.base_seq_sha256 == mb.base_seq_sha256 {
                        found_base = true;
                    }
                    if ma.full_seq_sha256 == mb.full_seq_sha256 {
                        found_full = true;
                    }
                    if ma.c0_seq_sha256 == mb.c0_seq_sha256 {
                        found_c0 = true;
                    }
                    if lexical_pair_indices.is_none() && ma.full_seq_sha256 != mb.full_seq_sha256 {
                        lexical_pair_indices = Some((idxs[a], idxs[b]));
                    }
                    if local_lim_pair_indices.is_none()
                        && is_local_fail
                        && ma.has_remote_op_witness
                        && ma.full_seq_sha256 != mb.full_seq_sha256
                    {
                        local_lim_pair_indices = Some((idxs[a], idxs[b]));
                    }
                }
            }
        }
        if found_base {
            surf_groups_with_any_base_match += 1;
        }
        if found_full {
            surf_groups_with_any_full_match += 1;
        }
        if found_c0 {
            surf_groups_with_any_c0_match += 1;
        }
        if has_local_lim {
            surf_groups_local_info_limitation += 1;
        }
    }

    let collect_k4_pairs = |map: &BTreeMap<&str, Vec<usize>>| -> Vec<(usize, usize)> {
        let mut out = Vec::new();
        for idxs in map.values() {
            let classes: BTreeSet<EntityClass> = idxs
                .iter()
                .filter_map(|&i| twin_metas[i].gold_mapped_type)
                .collect();
            if classes.len() > 1 {
                'pair_loop: for a in 0..idxs.len() {
                    for b in (a + 1)..idxs.len() {
                        if twin_metas[idxs[a]].gold_mapped_type != twin_metas[idxs[b]].gold_mapped_type {
                            out.push((idxs[a], idxs[b]));
                            break 'pair_loop;
                        }
                    }
                }
            }
        }
        out
    };
    let collect_ent_vs_non_pairs = |map: &BTreeMap<&str, Vec<usize>>| -> Vec<(usize, usize)> {
        let mut out = Vec::new();
        for idxs in map.values() {
            let mut ent_i = None;
            let mut non_i = None;
            for &i in idxs {
                if twin_metas[i].is_gold_entity && ent_i.is_none() {
                    ent_i = Some(i);
                } else if !twin_metas[i].is_gold_entity && non_i.is_none() {
                    non_i = Some(i);
                }
            }
            if let (Some(ei), Some(ni)) = (ent_i, non_i) {
                out.push((ei, ni));
            }
        }
        out
    };

    let base_k4_twin_pairs = collect_k4_pairs(&by_base_gold_typed);
    let base_rf1_k4_twin_pairs = collect_k4_pairs(&by_base_rf1_gold_typed);
    let full_k4_twin_pairs = collect_k4_pairs(&by_full_gold_typed);
    let base_ent_vs_non_pairs = collect_ent_vs_non_pairs(&by_base_all_p6);
    let base_rf3_ent_vs_non_pairs = collect_ent_vs_non_pairs(&by_base_rf3_all_p6);
    let full_ent_vs_non_pairs = collect_ent_vs_non_pairs(&by_full_all_p6);

    // Re-extract exact native feature vectors for selected pairs and verify byte-for-byte equality!
    let mut target_doc_spans: BTreeMap<String, BTreeSet<(u32, u32)>> = BTreeMap::new();
    let mut register_pair = |pair: Option<(usize, usize)>| {
        if let Some((ia, ib)) = pair {
            let ma = &twin_metas[ia];
            let mb = &twin_metas[ib];
            target_doc_spans
                .entry(ma.doc_id.clone())
                .or_default()
                .insert((ma.start_byte, ma.end_byte));
            target_doc_spans
                .entry(mb.doc_id.clone())
                .or_default()
                .insert((mb.start_byte, mb.end_byte));
        }
    };
    register_pair(lexical_pair_indices);
    register_pair(local_lim_pair_indices);
    for &p in base_k4_twin_pairs.iter().take(3) {
        register_pair(Some(p));
    }
    for &p in base_rf1_k4_twin_pairs.iter().take(3) {
        register_pair(Some(p));
    }
    for &p in full_k4_twin_pairs.iter().take(3) {
        register_pair(Some(p));
    }
    for &p in base_ent_vs_non_pairs.iter().take(2) {
        register_pair(Some(p));
    }
    for &p in base_rf3_ent_vs_non_pairs.iter().take(2) {
        register_pair(Some(p));
    }
    for &p in full_ent_vs_non_pairs.iter().take(2) {
        register_pair(Some(p));
    }

    // Extract exact raw DiagnosticCandidateRecord features on target documents
    let mut exact_sigs: BTreeMap<(String, u32, u32), ExtractedFeatureSignature> = BTreeMap::new();
    for rd in raw_da_reg.iter().chain(raw_da_sel_clean.iter()) {
        let Some(needed_spans) = target_doc_spans.get(&rd.document_id) else {
            continue;
        };
        let (off_recs, _) = DiagnosticAllHeads::collect_all_heads(
            &rd.text,
            &rd.document_id,
            &sys,
            &cap,
            &tables,
            DeferralPolicy::DeferralOn,
            &mut frontend,
            &mut doc_cache,
        );
        for rec in &off_recs {
            let key = (rec.start_byte, rec.end_byte);
            if needed_spans.contains(&key) {
                exact_sigs.insert(
                    (rd.document_id.clone(), rec.start_byte, rec.end_byte),
                    extract_sig_from_record(rec),
                );
            }
        }
    }

    // Byte-for-byte verification across ALL full_k4_twin_pairs and full_ent_vs_non_pairs (on the sampled ones)
    let describe_pair = |regime: &str, ia: usize, ib: usize| -> Json {
        let ma = &twin_metas[ia];
        let mb = &twin_metas[ib];
        let sa = &exact_sigs[&(ma.doc_id.clone(), ma.start_byte, ma.end_byte)];
        let sb = &exact_sigs[&(mb.doc_id.clone(), mb.start_byte, mb.end_byte)];

        let meta_j = |m: &TwinCandidateMeta| -> Json {
            let rem_types: Vec<Json> = m
                .remote_op_witness_types
                .iter()
                .map(|c| Json::Str(c.as_str().to_string()))
                .collect();
            Json::obj()
                .put("stratum", m.stratum)
                .put("doc_id", m.doc_id.clone())
                .put("source_id", m.source_id.clone())
                .put("start_byte", m.start_byte)
                .put("end_byte", m.end_byte)
                .put("sentence_id", m.sentence_id)
                .put("surface_text", m.surface_text.clone())
                .put("is_gold_entity", m.is_gold_entity)
                .put(
                    "gold_mapped_type",
                    m.gold_mapped_type
                        .map(|t| t.as_str().to_string())
                        .unwrap_or_else(|| "NONE".to_string()),
                )
                .put("official_outcome", outcome_name(m.official_outcome))
                .put("official_disposition", m.official_disposition.as_str())
                .put("q", m.q)
                .put("best_type_prob", m.best_type_prob)
                .put("u", m.u)
                .put("has_remote_gold_witness", m.has_remote_gold_witness)
                .put("has_remote_op_witness", m.has_remote_op_witness)
                .put("remote_op_witness_types", Json::Arr(rem_types))
        };

        let base_eq = sa.base_seq == sb.base_seq;
        let rf3_eq = sa.rf3_seq == sb.rf3_seq;
        let rf1_eq = sa.rf1_seq == sb.rf1_seq;
        let full_eq = base_eq && rf3_eq && rf1_eq;

        Json::obj()
            .put("regime", regime)
            .put("occurrence_a", meta_j(ma))
            .put("occurrence_b", meta_j(mb))
            .put(
                "byte_level_verification",
                Json::obj()
                    .put("phi_base_byte_seq_equal", base_eq)
                    .put("phi_rf3_byte_seq_equal", rf3_eq)
                    .put("phi_rf1_byte_seq_equal", rf1_eq)
                    .put("full_native_phi_byte_equal", full_eq)
                    .put("c0_byte_seq_equal", sa.c0_seq == sb.c0_seq)
                    .put("phi_base_diff", diff_feature_seqs(&sa.base_seq, &sb.base_seq))
                    .put("phi_rf3_diff", diff_feature_seqs(&sa.rf3_seq, &sb.rf3_seq))
                    .put("phi_rf1_diff", diff_feature_seqs(&sa.rf1_seq, &sb.rf1_seq)),
            )
            .put(
                "occurrence_a_vectors",
                Json::obj()
                    .put("phi_base", feature_vec_to_json(&sa.base_seq, 64))
                    .put("phi_rf3", feature_vec_to_json(&sa.rf3_seq, 16))
                    .put("phi_rf1", feature_vec_to_json(&sa.rf1_seq, 16)),
            )
            .put(
                "occurrence_b_vectors",
                Json::obj()
                    .put("phi_base", feature_vec_to_json(&sb.base_seq, 64))
                    .put("phi_rf3", feature_vec_to_json(&sb.rf3_seq, 16))
                    .put("phi_rf1", feature_vec_to_json(&sb.rf1_seq, 16)),
            )
    };

    let mut exemplar_pairs = Vec::new();
    if let Some((ia, ib)) = lexical_pair_indices {
        exemplar_pairs.push(describe_pair("LEXICAL_SURFACE_AMBIGUITY_CONTEXT_DIFFERS", ia, ib));
    }
    if let Some((ia, ib)) = local_lim_pair_indices {
        exemplar_pairs.push(describe_pair("LOCAL_INFORMATION_LIMITATION_REMOTE_RESOLVED", ia, ib));
    }
    for &(ia, ib) in base_k4_twin_pairs.iter().take(3) {
        let ma = &twin_metas[ia];
        let mb = &twin_metas[ib];
        let sa = &exact_sigs[&(ma.doc_id.clone(), ma.start_byte, ma.end_byte)];
        let sb = &exact_sigs[&(mb.doc_id.clone(), mb.start_byte, mb.end_byte)];
        assert_eq!(sa.base_seq, sb.base_seq, "verified byte-exact phi_base mismatch");
        exemplar_pairs.push(describe_pair(
            "INDISTINGUISHABLE_PHI_BASE_ONLY_K4_FEATURE_EXACT",
            ia,
            ib,
        ));
    }
    for &(ia, ib) in base_rf1_k4_twin_pairs.iter().take(3) {
        let ma = &twin_metas[ia];
        let mb = &twin_metas[ib];
        let sa = &exact_sigs[&(ma.doc_id.clone(), ma.start_byte, ma.end_byte)];
        let sb = &exact_sigs[&(mb.doc_id.clone(), mb.start_byte, mb.end_byte)];
        assert_eq!(sa.base_seq, sb.base_seq);
        assert_eq!(sa.rf1_seq, sb.rf1_seq);
        exemplar_pairs.push(describe_pair(
            "INDISTINGUISHABLE_TYPING_HEAD_PHI_BASE_RF1_K4_EXACT",
            ia,
            ib,
        ));
    }
    for &(ia, ib) in full_k4_twin_pairs.iter().take(3) {
        let ma = &twin_metas[ia];
        let mb = &twin_metas[ib];
        let sa = &exact_sigs[&(ma.doc_id.clone(), ma.start_byte, ma.end_byte)];
        let sb = &exact_sigs[&(mb.doc_id.clone(), mb.start_byte, mb.end_byte)];
        assert_eq!(sa.base_seq, sb.base_seq);
        assert_eq!(sa.rf3_seq, sb.rf3_seq);
        assert_eq!(sa.rf1_seq, sb.rf1_seq);
        exemplar_pairs.push(describe_pair(
            "INDISTINGUISHABLE_HISTORY_K4_FEATURE_EXACT",
            ia,
            ib,
        ));
    }
    for &(ia, ib) in base_ent_vs_non_pairs.iter().take(2) {
        let ma = &twin_metas[ia];
        let mb = &twin_metas[ib];
        let sa = &exact_sigs[&(ma.doc_id.clone(), ma.start_byte, ma.end_byte)];
        let sb = &exact_sigs[&(mb.doc_id.clone(), mb.start_byte, mb.end_byte)];
        assert_eq!(sa.base_seq, sb.base_seq);
        exemplar_pairs.push(describe_pair(
            "INDISTINGUISHABLE_PHI_BASE_ONLY_ENTITY_VS_NONENTITY",
            ia,
            ib,
        ));
    }
    for &(ia, ib) in base_rf3_ent_vs_non_pairs.iter().take(2) {
        let ma = &twin_metas[ia];
        let mb = &twin_metas[ib];
        let sa = &exact_sigs[&(ma.doc_id.clone(), ma.start_byte, ma.end_byte)];
        let sb = &exact_sigs[&(mb.doc_id.clone(), mb.start_byte, mb.end_byte)];
        assert_eq!(sa.base_seq, sb.base_seq);
        assert_eq!(sa.rf3_seq, sb.rf3_seq);
        exemplar_pairs.push(describe_pair(
            "INDISTINGUISHABLE_ADMISSION_HEAD_PHI_BASE_RF3_ENTITY_VS_NONENTITY",
            ia,
            ib,
        ));
    }
    for &(ia, ib) in full_ent_vs_non_pairs.iter().take(2) {
        let ma = &twin_metas[ia];
        let mb = &twin_metas[ib];
        let sa = &exact_sigs[&(ma.doc_id.clone(), ma.start_byte, ma.end_byte)];
        let sb = &exact_sigs[&(mb.doc_id.clone(), mb.start_byte, mb.end_byte)];
        assert_eq!(sa.base_seq, sb.base_seq);
        assert_eq!(sa.rf3_seq, sb.rf3_seq);
        assert_eq!(sa.rf1_seq, sb.rf1_seq);
        exemplar_pairs.push(describe_pair(
            "INDISTINGUISHABLE_HISTORY_ENTITY_VS_NONENTITY_FEATURE_EXACT",
            ia,
            ib,
        ));
    }

    let twin_receipt_json = Json::obj()
        .put("contract", "wm01b.controlled-feature-twin-receipt/v1")
        .put("generation_id", dvrv_mat.generation_id.clone())
        .put("generation_sha256", dvrv_mat.gen.generation_sha256.clone())
        .put("total_p6_evaluated_spans", twin_metas.len())
        .put(
            "wm01a_surface_proxy_audit",
            Json::obj()
                .put("wm01a_all_gold_typed_surface_twin_groups", wm01a_typed_surf_groups)
                .put("wm01a_all_gold_typed_surface_twin_occurrences", wm01a_typed_surf_occs)
                .put("wm01a_all_gold_typed_surface_twin_remote_gold", wm01a_typed_surf_rem_gold)
                .put("wm01a_all_gold_typed_surface_twin_remote_op", wm01a_typed_surf_rem_op)
                .put("accessible_only_typed_surface_twin_groups", surf_typed_stats.0)
                .put("accessible_only_typed_surface_twin_occurrences", surf_typed_stats.1)
                .put("accessible_only_typed_surface_twin_remote_gold", surf_typed_stats.2)
                .put("accessible_only_typed_surface_twin_remote_op", surf_typed_stats.3)
                .put("surface_groups_with_any_c0_exact_match", surf_groups_with_any_c0_match)
                .put("surface_groups_with_any_phi_base_exact_match", surf_groups_with_any_base_match)
                .put("surface_groups_with_any_full_native_phi_exact_match", surf_groups_with_any_full_match)
                .put("surface_groups_with_local_info_limitation_occ", surf_groups_local_info_limitation)
                .put("local_info_limitation_occurrences", local_info_limitation_occs)
                .put(
                    "local_info_limitation_with_remote_op_witness",
                    local_info_limitation_remote_op_resolvable,
                ),
        )
        .put(
            "repaired_native_identifiability_census",
            Json::obj()
                .put(
                    "c0_shape_surface_identical_k4_ambiguous",
                    Json::obj()
                        .put("groups", c0_gold_stats.0)
                        .put("occurrences", c0_gold_stats.1)
                        .put("with_remote_gold_witness", c0_gold_stats.2)
                        .put("with_remote_op_witness", c0_gold_stats.3),
                )
                .put(
                    "phi_base_byte_identical_k4_ambiguous",
                    Json::obj()
                        .put("groups", base_typed_stats.0)
                        .put("occurrences", base_typed_stats.1)
                        .put("with_remote_gold_witness", base_typed_stats.2)
                        .put("with_remote_op_witness", base_typed_stats.3),
                )
                .put(
                    "typing_head_phi_base_rf1_byte_identical_k4_ambiguous",
                    Json::obj()
                        .put("groups", base_rf1_typed_stats.0)
                        .put("occurrences", base_rf1_typed_stats.1)
                        .put("with_remote_gold_witness", base_rf1_typed_stats.2)
                        .put("with_remote_op_witness", base_rf1_typed_stats.3),
                )
                .put(
                    "full_native_phi_base_rf3_rf1_byte_identical_k4_ambiguous",
                    Json::obj()
                        .put("groups", full_typed_stats.0)
                        .put("occurrences", full_typed_stats.1)
                        .put("with_remote_gold_witness", full_typed_stats.2)
                        .put("with_remote_op_witness", full_typed_stats.3),
                )
                .put(
                    "canonical_bag_phi_base_rf3_rf1_identical_k4_ambiguous",
                    Json::obj()
                        .put("groups", bag_typed_stats.0)
                        .put("occurrences", bag_typed_stats.1)
                        .put("with_remote_gold_witness", bag_typed_stats.2)
                        .put("with_remote_op_witness", bag_typed_stats.3),
                )
                .put(
                    "all_p6_spans_full_native_phi_entity_vs_non_entity_ambiguous",
                    Json::obj()
                        .put("groups", full_all_p6_stats.0)
                        .put("occurrences", full_all_p6_stats.1)
                        .put("k4_ambig_groups_across_all_p6", full_all_p6_stats.2),
                )
                .put(
                    "all_p6_spans_admission_head_phi_base_rf3_entity_vs_non_entity_ambiguous",
                    Json::obj()
                        .put("groups", base_rf3_all_p6_stats.0)
                        .put("occurrences", base_rf3_all_p6_stats.1)
                        .put("k4_ambig_groups_across_all_p6", base_rf3_all_p6_stats.2),
                )
                .put(
                    "all_p6_spans_phi_base_entity_vs_non_entity_ambiguous",
                    Json::obj()
                        .put("groups", base_all_p6_stats.0)
                        .put("occurrences", base_all_p6_stats.1)
                        .put("k4_ambig_groups_across_all_p6", base_all_p6_stats.2),
                ),
        )
        .put("verified_exemplar_pairs", Json::Arr(exemplar_pairs));
    write_json(
        &wm01b_root.join("receipts\\CONTROLLED-FEATURE-TWIN-RECEIPT.json"),
        &twin_receipt_json,
    );

    println!(
        "DONE B0 RECONCILE in {:.2}s | p6_cands={} (reg={}, sel={}) | surf_k4_groups={} | full_phi_k4_groups={} (occs={}) | full_phi_ent_vs_non_groups={} (occs={})",
        t_total.elapsed().as_secs_f64(),
        twin_metas.len(),
        reg_cands,
        sel_cands,
        surf_typed_stats.0,
        full_typed_stats.0,
        full_typed_stats.1,
        full_all_p6_stats.0,
        full_all_p6_stats.1,
    );
}

trait TauCheckExt {
    fn tau_exist_bits_check(&self) -> u64;
}
impl TauCheckExt for discovery_virus_wm_01b::abi::PortableRendezvousGenV2 {
    fn tau_exist_bits_check(&self) -> u64 {
        self.cal.tau_exist.to_bits()
    }
}
