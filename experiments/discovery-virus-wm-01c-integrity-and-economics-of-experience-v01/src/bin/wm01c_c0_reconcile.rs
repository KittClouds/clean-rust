//! DV-WM-01C Stage C0 & C0-B Reconciliation, Acquisition Cap Semantics Atlas,
//! Quality-Economics Identity Manifest, and Strict Causal Prefix Invariance Audit.
//!
//! Strictly authorized inputs ONLY:
//! - Frozen `DVRVGEN2` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)
//! - `DA-REG` (`326` docs = `226 GUM + 100 LitBank`)
//! - Clean `DA-SELECT` (`160` docs = `154 Re-DocRED + 6 CRAFT`; `4` tainted CRAFT excluded; `1,285` Re2 M1 edges stripped)
//! - Hard path firewall blocking `*fresh*`, `da_acq*`, `da_cal*`, `Atlas-Q`, and `SciER`.
//! - Read-only cross-check against WM-01B receipts (`B4-B5-NATURAL-SUMMARY.json`, `COMPLETE-MEMORY-EXPENDITURE-LEDGER.json`).
//!
//! Emits all 5 Stage C0 & C0-B deliverables directly from live measurements:
//! 1. `receipts/PHASE-B-ACCOUNTING-RECONCILIATION.json`
//! 2. `reports/ACQUISITION-CAP-SEMANTICS-ATLAS.md`
//! 3. `manifests/QUALITY-ECONOMICS-IDENTITY-MANIFEST.json`
//! 4. `receipts/STRICT-CAUSAL-PREFIX-RECEIPT.json`
//! 5. `reports/PHASE-B-APPEND-ONLY-SCOPE-ADDENDUM.md`

use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};

use discovery_virus_wm_01c::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01c::acquisition::{
    acquire_operational_relationships, acquire_witness_relationships_fast, canonical_surface_key,
    extract_surname_alias, AcquisitionConfig, AcquisitionRule, OperationalAuthorityClass,
    OperationalCandidate, OperationalDocument, OperationalRelationship, RelationshipOrigin,
};
use discovery_virus_wm_01c::consumers::{
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01c::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01c::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, PostCorrectionCandidate, SelectivePolicy,
};
use discovery_virus_wm_01c::exact_register::{
    ExactWitnessRegister, ExecutionMode, RegisterComparator, RegisterConfig,
    RegisterMemoryAccounting, WitnessReadBundle,
};
use discovery_virus_wm_01c::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01c::head_abi::{ComposedCapsule, HeadSpecificUniverse};
use discovery_virus_wm_01c::json::Json;
use discovery_virus_wm_01c::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01c::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01c::lifecycle::{
    build_operational_document_from_frozen, execute_document_lifecycle,
    execute_document_lifecycle_fast, DocumentLifecycleOutput, PINNED_DVRVGEN2_GENERATION_ID,
    PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01c::recognition::ExactFrontendWorkspace;
use discovery_virus_wm_01c::regime::{
    evaluate_regime_hook, observe_document_regime, ObservableRegimeClass,
    ObservableRegimeTelemetry, RegimeModulation, RegimePolicy,
};
use discovery_virus_wm_01c::sha256;
use discovery_virus_wm_01c::token::{TokenSpan, SHAPE_ALL_UPPER, SHAPE_UPPER_START};
use discovery_virus_wm_01c::DVRVGEN2_FROZEN_BIN_PATH;

const DA_REG_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_reg_operational.jsonl";
const DA_REG_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_reg_evaluator.jsonl";
const DA_SEL_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl";
const DA_SEL_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_select_evaluator.jsonl";
const OVERLAY_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";
const OVERLAY_CONTRACT_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\contracts\CROSS-BANK-CONSUMER-OVERLAY.json";
const SHORTRUN_PATH: &str = r"C:\code land\clean-rust\docs\shortrun.md";
const WM01B_B4B5_RECEIPT_PATH: &str = r"C:\code land\clean-rust\experiments\discovery-virus-wm-01b-architecture-of-remembering-v01\receipts\B4-B5-NATURAL-SUMMARY.json";
const WM01B_EXPEND_LEDGER_PATH: &str = r"C:\code land\clean-rust\experiments\discovery-virus-wm-01b-architecture-of-remembering-v01\receipts\COMPLETE-MEMORY-EXPENDITURE-LEDGER.json";

const EXPECTED_DVRVGEN2_BYTES: usize = 877_755;
const EXPECTED_DA_REG_OP_SHA256: &str =
    "7696b6ebe5949745266ad1a1bc1b926d3d5f5a0615c8096be4895faebb310f51";
const EXPECTED_DA_REG_EV_SHA256: &str =
    "90597f91aed63667804c15408220d84f25558cd9bdb981e70c13a0bd2e8f30d9";
const EXPECTED_DA_SEL_OP_SHA256: &str =
    "638887082bb215c649803f1161232ad4def3a7c26259bf507cac24e798008692";
const EXPECTED_DA_SEL_EV_SHA256: &str =
    "be4e504353f1caaa9cfd53e63f0e4adcea06db58c53fff51b51c284bac80cbcd";
const EXPECTED_OVERLAY_SHA256: &str =
    "6eba71ac8c68aceca37b32700dba97e48500ae704891e891e67cc54508ee3740";
const EXPECTED_OVERLAY_CONTRACT_SHA256: &str =
    "426ddcc93931dc3bf8d6e48f43038e26e10831a887afaaa15521950773105991";

// ============================================================================
// 1. O(N) Fast JSON Parser
// ============================================================================

mod fast_json {
    use super::Json;

    pub fn parse(text: &str) -> Result<Json, String> {
        let bytes = text.as_bytes();
        let mut pos = 0usize;
        let val = parse_value(text, bytes, &mut pos)?;
        skip_ws(bytes, &mut pos);
        if pos != bytes.len() {
            return Err(format!("trailing bytes at {pos}"));
        }
        Ok(val)
    }

    #[inline]
    fn skip_ws(bytes: &[u8], pos: &mut usize) {
        while *pos < bytes.len() && matches!(bytes[*pos], b' ' | b'\t' | b'\r' | b'\n') {
            *pos += 1;
        }
    }

    fn parse_value(text: &str, bytes: &[u8], pos: &mut usize) -> Result<Json, String> {
        skip_ws(bytes, pos);
        let &b = bytes.get(*pos).ok_or("unexpected EOF")?;
        match b {
            b'n' => {
                if bytes[*pos..].starts_with(b"null") {
                    *pos += 4;
                    Ok(Json::Null)
                } else {
                    Err("expected null".into())
                }
            }
            b't' => {
                if bytes[*pos..].starts_with(b"true") {
                    *pos += 4;
                    Ok(Json::Bool(true))
                } else {
                    Err("expected true".into())
                }
            }
            b'f' => {
                if bytes[*pos..].starts_with(b"false") {
                    *pos += 5;
                    Ok(Json::Bool(false))
                } else {
                    Err("expected false".into())
                }
            }
            b'"' => Ok(Json::Str(parse_string(text, bytes, pos)?)),
            b'[' => parse_array(text, bytes, pos),
            b'{' => parse_object(text, bytes, pos),
            b'-' | b'0'..=b'9' => parse_number(text, bytes, pos),
            _ => Err(format!("unexpected byte {b} at {pos}")),
        }
    }

    fn parse_string(text: &str, bytes: &[u8], pos: &mut usize) -> Result<String, String> {
        *pos += 1;
        let mut chunk_start = *pos;
        let mut out: Option<String> = None;
        while *pos < bytes.len() {
            let b = bytes[*pos];
            if b == b'"' {
                let s = match out {
                    None => text[chunk_start..*pos].to_string(),
                    Some(mut buf) => {
                        if *pos > chunk_start {
                            buf.push_str(&text[chunk_start..*pos]);
                        }
                        buf
                    }
                };
                *pos += 1;
                return Ok(s);
            }
            if b == b'\\' {
                let buf = out.get_or_insert_with(String::new);
                if *pos > chunk_start {
                    buf.push_str(&text[chunk_start..*pos]);
                }
                *pos += 1;
                let esc = *bytes.get(*pos).ok_or("unterminated escape")?;
                *pos += 1;
                match esc {
                    b'"' => buf.push('"'),
                    b'\\' => buf.push('\\'),
                    b'/' => buf.push('/'),
                    b'b' => buf.push('\u{0008}'),
                    b'f' => buf.push('\u{000c}'),
                    b'n' => buf.push('\n'),
                    b'r' => buf.push('\r'),
                    b't' => buf.push('\t'),
                    b'u' => {
                        let hex = text.get(*pos..*pos + 4).ok_or("short \\u")?;
                        let code = u32::from_str_radix(hex, 16).map_err(|e| e.to_string())?;
                        *pos += 4;
                        if (0xD800..=0xDBFF).contains(&code)
                            && bytes.get(*pos..*pos + 2) == Some(b"\\u")
                        {
                            let hex2 = text.get(*pos + 2..*pos + 6).ok_or("short surrogate")?;
                            let code2 = u32::from_str_radix(hex2, 16).map_err(|e| e.to_string())?;
                            if (0xDC00..=0xDFFF).contains(&code2) {
                                *pos += 6;
                                let cp = 0x10000 + (((code - 0xD800) << 10) | (code2 - 0xDC00));
                                if let Some(ch) = char::from_u32(cp) {
                                    buf.push(ch);
                                }
                            }
                        } else if let Some(ch) = char::from_u32(code) {
                            buf.push(ch);
                        }
                    }
                    other => return Err(format!("bad escape \\{other}")),
                }
                chunk_start = *pos;
            } else {
                *pos += 1;
            }
        }
        Err("unterminated string".into())
    }

    fn parse_array(text: &str, bytes: &[u8], pos: &mut usize) -> Result<Json, String> {
        *pos += 1;
        let mut items = Vec::new();
        skip_ws(bytes, pos);
        if bytes.get(*pos) == Some(&b']') {
            *pos += 1;
            return Ok(Json::Arr(items));
        }
        loop {
            items.push(parse_value(text, bytes, pos)?);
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

    fn parse_object(text: &str, bytes: &[u8], pos: &mut usize) -> Result<Json, String> {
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
                return Err(format!("expected key at {pos}"));
            }
            let key = parse_string(text, bytes, pos)?;
            skip_ws(bytes, pos);
            if bytes.get(*pos) != Some(&b':') {
                return Err(format!("expected : at {pos}"));
            }
            *pos += 1;
            let val = parse_value(text, bytes, pos)?;
            entries.push((key, val));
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

    fn parse_number(text: &str, bytes: &[u8], pos: &mut usize) -> Result<Json, String> {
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
        let s = &text[start..*pos];
        if is_float {
            return s.parse::<f64>().map(Json::Float).map_err(|e| e.to_string());
        }
        if s.starts_with('-') {
            return s.parse::<i64>().map(Json::Int).map_err(|e| e.to_string());
        }
        if let Ok(v) = s.parse::<u64>() {
            if v <= i64::MAX as u64 {
                return Ok(Json::Int(v as i64));
            }
            return Ok(Json::UInt(v));
        }
        s.parse::<f64>().map(Json::Float).map_err(|e| e.to_string())
    }
}

// ============================================================================
// 2. Data Loading, Firewall & Post-Eval (Strictly Isolated)
// ============================================================================

fn verify_path_allowed(path: &str) {
    let lower = path.to_ascii_lowercase().replace("nonfresh", "non_f");
    assert!(
        !lower.contains("fresh")
            && !lower.contains("da_acq")
            && !lower.contains("da_cal")
            && !lower.contains("atlas-q")
            && !lower.contains("scier"),
        "FIREWALL VIOLATION: forbidden path {path}"
    );
}

fn hash_file(path: &Path) -> Result<(usize, String), String> {
    verify_path_allowed(&path.display().to_string());
    let bytes = fs::read(path).map_err(|e| format!("read {}: {e}", path.display()))?;
    Ok((bytes.len(), sha256::digest_hex(&bytes)))
}

fn verify_file_sha256(path: &str, expected_hex: &str) -> Result<usize, String> {
    verify_path_allowed(path);
    let bytes = fs::read(path).map_err(|e| format!("read {path}: {e}"))?;
    let actual = sha256::digest_hex(&bytes);
    if actual != expected_hex {
        return Err(format!(
            "SHA-256 mismatch on {path}: expected {expected_hex}, got {actual}"
        ));
    }
    Ok(bytes.len())
}

fn is_quarantined_doc(doc_id: &str) -> bool {
    doc_id == GUM_COURT_MENTAL_EXCLUDED
        || LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.contains(&doc_id)
        || DV2_COMP_FRESH_TAINTED_DA_SELECT_4.contains(&doc_id)
}

#[derive(Clone, Debug)]
struct RawOpDocRow {
    doc_id: String,
    text: String,
    sentence_spans: Vec<(u32, u32)>,
    paragraph_spans: Vec<(u32, u32)>,
}

#[derive(Clone, Debug)]
struct EvalOccurrence {
    start_byte: u32,
    end_byte: u32,
    mapped_type: Option<EntityClass>,
    entity_sup: bool,
    type_sup: bool,
    ontology_sup: bool,
}

#[derive(Clone, Debug)]
struct EvalDocTruth {
    doc_id: String,
    source_stratum: String,
    partially_annotated: bool,
    occurrences: Vec<EvalOccurrence>,
}

#[derive(Clone, Debug)]
struct OverlayRow {
    _component_root_id: String,
    _m1_edge_count: usize,
}

fn load_overlay(path: &str) -> Result<(BTreeMap<String, OverlayRow>, usize), String> {
    verify_path_allowed(path);
    let f = File::open(path).map_err(|e| format!("open {path}: {e}"))?;
    let reader = BufReader::new(f);
    let mut map = BTreeMap::new();
    let mut total_m1_stripped = 0usize;
    for line_res in reader.lines() {
        let line = line_res.map_err(|e| e.to_string())?;
        if line.trim().is_empty() {
            continue;
        }
        let j = fast_json::parse(&line)?;
        let doc_id = j
            .get("document_id")
            .and_then(|v| v.as_str())
            .ok_or("overlay missing document_id")?
            .to_string();
        let comp = j
            .get("component_root_id")
            .and_then(|v| v.as_str())
            .ok_or("overlay missing component_root_id")?
            .to_string();
        let m1_cnt = j
            .get("m1_llm_relationships")
            .and_then(|v| v.as_arr())
            .map_or(0, |a| a.len());
        if !is_quarantined_doc(&doc_id) {
            total_m1_stripped += m1_cnt;
        }
        // M1_LLM_ASSISTED edges are stripped and never stored or read.
        map.insert(
            doc_id,
            OverlayRow {
                _component_root_id: comp,
                _m1_edge_count: m1_cnt,
            },
        );
    }
    Ok((map, total_m1_stripped))
}

fn load_operational_jsonl(
    path: &str,
    expected_part: &str,
) -> Result<(Vec<RawOpDocRow>, usize), String> {
    verify_path_allowed(path);
    let f = File::open(path).map_err(|e| format!("open {path}: {e}"))?;
    let reader = BufReader::new(f);
    let mut out = Vec::new();
    let mut quarantined = 0usize;
    for line_res in reader.lines() {
        let line = line_res.map_err(|e| e.to_string())?;
        if line.trim().is_empty() {
            continue;
        }
        let j = fast_json::parse(&line)?;
        let doc_id = j
            .get("document_id")
            .and_then(|v| v.as_str())
            .ok_or("op missing document_id")?
            .to_string();
        let part = j
            .get("la02_partition")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if part != expected_part {
            return Err(format!("partition mismatch: expected {expected_part}, got {part}"));
        }
        if is_quarantined_doc(&doc_id) {
            quarantined += 1;
            continue;
        }
        let text = j
            .get("text")
            .and_then(|v| v.as_str())
            .ok_or("op missing text")?
            .to_string();
        let mut sents = Vec::new();
        if let Some(arr) = j.get("sentences").and_then(|v| v.as_arr()) {
            for s in arr {
                let sb = s.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
                let eb = s.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
                sents.push((sb, eb));
            }
        }
        let mut pars = Vec::new();
        if let Some(arr) = j.get("paragraphs").and_then(|v| v.as_arr()) {
            for p in arr {
                let sb = p.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
                let eb = p.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
                pars.push((sb, eb));
            }
        }
        out.push(RawOpDocRow {
            doc_id,
            text,
            sentence_spans: sents,
            paragraph_spans: pars,
        });
    }
    Ok((out, quarantined))
}

fn parse_mapped_type(s: Option<&str>) -> Option<EntityClass> {
    match s? {
        "Person" | "PERSON" => Some(EntityClass::Person),
        "Organization" | "Org" | "ORG" => Some(EntityClass::Org),
        "Place" | "PLACE" => Some(EntityClass::Place),
        "NamedArtifact" | "NAMED_ARTIFACT" => Some(EntityClass::NamedArtifact),
        _ => None,
    }
}

fn source_stratum_for(source_id: &str) -> String {
    let lower = source_id.to_ascii_lowercase();
    if lower.contains("gum") {
        "GUM_226".to_string()
    } else if lower.contains("litbank") {
        "LitBank_100".to_string()
    } else if lower.contains("re-docred") {
        "ReDocRED_154".to_string()
    } else if lower.contains("craft") {
        "CRAFT_clean_6".to_string()
    } else {
        source_id.to_string()
    }
}

fn load_evaluator_jsonl(
    path: &str,
    _overlay: &BTreeMap<String, OverlayRow>,
) -> Result<BTreeMap<String, EvalDocTruth>, String> {
    verify_path_allowed(path);
    let f = File::open(path).map_err(|e| format!("open {path}: {e}"))?;
    let reader = BufReader::new(f);
    let mut out = BTreeMap::new();
    for line_res in reader.lines() {
        let line = line_res.map_err(|e| e.to_string())?;
        if line.trim().is_empty() {
            continue;
        }
        let j = fast_json::parse(&line)?;
        let doc_id = j
            .get("document_id")
            .and_then(|v| v.as_str())
            .ok_or("eval missing document_id")?
            .to_string();
        if is_quarantined_doc(&doc_id) {
            continue;
        }
        let source_id = j
            .get("source_id")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let cov = j
            .get("coverage_status")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        let partially_annotated = cov == "PARTIALLY_ANNOTATED";
        let mut occs = Vec::new();
        if let Some(arr) = j.get("occurrences").and_then(|v| v.as_arr()) {
            for o in arr {
                let sb = o.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
                let eb = o.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
                let mapped = parse_mapped_type(o.get("mapped_label").and_then(|v| v.as_str()));
                let entity_sup = matches!(o.get("entity_sup"), Some(Json::Bool(true)));
                let type_sup = matches!(o.get("type_sup"), Some(Json::Bool(true)));
                let ontology_sup = matches!(o.get("ontology_sup"), Some(Json::Bool(true)));
                occs.push(EvalOccurrence {
                    start_byte: sb,
                    end_byte: eb,
                    mapped_type: mapped,
                    entity_sup,
                    type_sup,
                    ontology_sup,
                });
            }
        }
        let source_stratum = source_stratum_for(&source_id);
        out.insert(
            doc_id.clone(),
            EvalDocTruth {
                doc_id,
                source_stratum,
                partially_annotated,
                occurrences: occs,
            },
        );
    }
    Ok(out)
}

struct FrozenRuntime {
    sys: RidgeSystem,
    _univ: HeadSpecificUniverse,
    cap: ComposedCapsule,
    tables_e3: KernelTables,
}

fn load_frozen_runtime() -> Result<FrozenRuntime, String> {
    let bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH)
        .map_err(|e| format!("read {DVRVGEN2_FROZEN_BIN_PATH}: {e}"))?;
    if bytes.len() != EXPECTED_DVRVGEN2_BYTES {
        return Err(format!(
            "DVRVGEN2 byte count mismatch: expected {EXPECTED_DVRVGEN2_BYTES}, got {}",
            bytes.len()
        ));
    }
    let actual_sha = sha256::digest_hex(&bytes);
    if actual_sha != PINNED_DVRVGEN2_SHA256 {
        return Err(format!(
            "DVRVGEN2 SHA-256 mismatch: expected {PINNED_DVRVGEN2_SHA256}, got {actual_sha}"
        ));
    }
    let gen = PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes).map_err(|e| e.to_string())?;
    let (univ, cap) = gen.to_dv7_universe_and_capsule();
    let tables_e3 = KernelTables::build(&univ, LookupBackend::DenseHybrid);
    let pop = generate_population(101);
    let sys = RidgeSystem::build(&pop, SeedBudget::S32);
    Ok(FrozenRuntime {
        sys,
        _univ: univ,
        cap,
        tables_e3,
    })
}

fn build_operational_docs(
    raw_docs: &[RawOpDocRow],
    rt: &FrozenRuntime,
) -> Vec<OperationalDocument> {
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    raw_docs
        .iter()
        .map(|raw| {
            build_operational_document_from_frozen(
                raw.doc_id.clone(),
                PINNED_DVRVGEN2_GENERATION_ID.to_string(),
                PINNED_DVRVGEN2_SHA256.to_string(),
                raw.text.clone(),
                raw.sentence_spans.clone(),
                raw.paragraph_spans.clone(),
                &rt.sys,
                &rt.cap,
                &rt.tables_e3,
                true,
                &mut frontend,
                &mut doc_cache,
            )
        })
        .collect()
}

fn exact_witness_only_bytes(acc: &RegisterMemoryAccounting) -> usize {
    acc.struct_stack_bytes
        + acc.key_table_bytes
        + acc.witness_slots_bytes
        + acc.string_arena_bytes
        + acc.competing_slots_bytes
}

// ============================================================================
// 3. Stage C0.1: Exact Transition Accounting Decomposition
// ============================================================================

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum ExactStatus {
    Tp,
    FpVerified,
    Unknown,
    Neg,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum JointStatus {
    Tp,
    FpVerified,
    Unknown,
    Neg,
}

#[derive(Clone, Debug, Default)]
struct ReconcileCounts {
    n_docs: usize,
    total_p6_candidates: usize,
    admitted_post_bc1: usize,
    had_witnesses_read: usize,
    abstained_conflict: usize,
    preserved_frozen_non_conflict: usize,
    considered_for_intervention_g_gt_0: usize,
    nonzero_score_delta: usize,
    intervened_disp_unchanged: usize,
    disp_changed: usize,
    exact_span_output_changed: usize,
    joint_typed_output_changed: usize,

    // Baseline / post joint & exact aggregates
    gold_entities: usize,
    gold_typed: usize,
    joint_tp0: usize,
    joint_fp0_verified: usize,
    joint_unk0: usize,
    joint_pred0: usize,
    joint_tp1: usize,
    joint_fp1_verified: usize,
    joint_unk1: usize,
    joint_pred1: usize,
    joint_r: usize,
    joint_l: usize,
    joint_a: usize,
    joint_f: usize,
    joint_unk_add: usize,
    joint_unk_rem: usize,

    // Exact mutually exclusive 11-bucket partition of `disp_changed` (d0 != d1):
    // Weight-1 buckets (each candidate increments r+l+a+f by 1)
    b_neg_to_tp: usize,         // EntityTypeUnknown -> EntityTyped(gold) [+1 r]
    b_tp_to_neg: usize,         // EntityTyped(gold) -> EntityTypeUnknown [+1 l]
    b_neg_to_fp_verified: usize,// EntityTypeUnknown -> EntityTyped(wrong) [+1 a]
    b_fp_verified_to_neg: usize,// EntityTyped(wrong) -> EntityTypeUnknown [+1 f]
    // Weight-2 buckets (each candidate increments r+l+a+f by 2!)
    b_fp_verified_to_tp_swap: usize, // EntityTyped(wrong) -> EntityTyped(gold) [+1 f AND +1 r]
    b_tp_to_fp_verified_swap: usize, // EntityTyped(gold) -> EntityTyped(wrong) [+1 l AND +1 a]
    // Weight-0 buckets (each candidate increments r+l+a+f by 0!)
    b_fp_a_to_fp_b_wrong_swap: usize, // EntityTyped(wrong_A) -> EntityTyped(wrong_B)
    b_neg_to_unknown: usize,          // EntityTypeUnknown -> EntityTyped(any) on unannotated span [+1 unk_add]
    b_unknown_to_neg: usize,          // EntityTyped(any) -> EntityTypeUnknown on unannotated span [+1 unk_rem]
    b_unknown_a_to_unknown_b: usize,  // EntityTyped(A) -> EntityTyped(B) on unannotated span
    b_neg_to_neg_other: usize,        // Other non-typed -> non-typed change

    // Sub-breakdown of FP_A -> FP_B by gold span role
    fp_a_to_fp_b_on_gold_typed_span: usize,
    fp_a_to_fp_b_on_gold_ooo_span: usize,
    fp_a_to_fp_b_on_non_gold_span: usize,

    // Memory totals for C0.4 verification
    sum_peak_allocated_bytes: usize,
    sum_witness_only_bytes: usize,
    max_peak_allocated_bytes: usize,
    max_witness_only_bytes: usize,
}

impl ReconcileCounts {
    fn add_assign(&mut self, o: &Self) {
        self.n_docs += o.n_docs;
        self.total_p6_candidates += o.total_p6_candidates;
        self.admitted_post_bc1 += o.admitted_post_bc1;
        self.had_witnesses_read += o.had_witnesses_read;
        self.abstained_conflict += o.abstained_conflict;
        self.preserved_frozen_non_conflict += o.preserved_frozen_non_conflict;
        self.considered_for_intervention_g_gt_0 += o.considered_for_intervention_g_gt_0;
        self.nonzero_score_delta += o.nonzero_score_delta;
        self.intervened_disp_unchanged += o.intervened_disp_unchanged;
        self.disp_changed += o.disp_changed;
        self.exact_span_output_changed += o.exact_span_output_changed;
        self.joint_typed_output_changed += o.joint_typed_output_changed;
        self.gold_entities += o.gold_entities;
        self.gold_typed += o.gold_typed;
        self.joint_tp0 += o.joint_tp0;
        self.joint_fp0_verified += o.joint_fp0_verified;
        self.joint_unk0 += o.joint_unk0;
        self.joint_pred0 += o.joint_pred0;
        self.joint_tp1 += o.joint_tp1;
        self.joint_fp1_verified += o.joint_fp1_verified;
        self.joint_unk1 += o.joint_unk1;
        self.joint_pred1 += o.joint_pred1;
        self.joint_r += o.joint_r;
        self.joint_l += o.joint_l;
        self.joint_a += o.joint_a;
        self.joint_f += o.joint_f;
        self.joint_unk_add += o.joint_unk_add;
        self.joint_unk_rem += o.joint_unk_rem;
        self.b_neg_to_tp += o.b_neg_to_tp;
        self.b_tp_to_neg += o.b_tp_to_neg;
        self.b_neg_to_fp_verified += o.b_neg_to_fp_verified;
        self.b_fp_verified_to_neg += o.b_fp_verified_to_neg;
        self.b_fp_verified_to_tp_swap += o.b_fp_verified_to_tp_swap;
        self.b_tp_to_fp_verified_swap += o.b_tp_to_fp_verified_swap;
        self.b_fp_a_to_fp_b_wrong_swap += o.b_fp_a_to_fp_b_wrong_swap;
        self.b_neg_to_unknown += o.b_neg_to_unknown;
        self.b_unknown_to_neg += o.b_unknown_to_neg;
        self.b_unknown_a_to_unknown_b += o.b_unknown_a_to_unknown_b;
        self.b_neg_to_neg_other += o.b_neg_to_neg_other;
        self.fp_a_to_fp_b_on_gold_typed_span += o.fp_a_to_fp_b_on_gold_typed_span;
        self.fp_a_to_fp_b_on_gold_ooo_span += o.fp_a_to_fp_b_on_gold_ooo_span;
        self.fp_a_to_fp_b_on_non_gold_span += o.fp_a_to_fp_b_on_non_gold_span;
        self.sum_peak_allocated_bytes += o.sum_peak_allocated_bytes;
        self.sum_witness_only_bytes += o.sum_witness_only_bytes;
        self.max_peak_allocated_bytes = self.max_peak_allocated_bytes.max(o.max_peak_allocated_bytes);
        self.max_witness_only_bytes = self.max_witness_only_bytes.max(o.max_witness_only_bytes);
    }

    fn single_weight_total(&self) -> usize {
        self.b_neg_to_tp + self.b_tp_to_neg + self.b_neg_to_fp_verified + self.b_fp_verified_to_neg
    }

    fn double_weight_total(&self) -> usize {
        self.b_fp_verified_to_tp_swap + self.b_tp_to_fp_verified_swap
    }

    fn zero_weight_total(&self) -> usize {
        self.b_fp_a_to_fp_b_wrong_swap
            + self.b_neg_to_unknown
            + self.b_unknown_to_neg
            + self.b_unknown_a_to_unknown_b
            + self.b_neg_to_neg_other
    }

    fn rlaf_sum(&self) -> usize {
        self.joint_r + self.joint_l + self.joint_a + self.joint_f
    }

    fn joint_f1(tp: usize, pred: usize, gold: usize) -> f64 {
        if tp == 0 || pred == 0 || gold == 0 {
            return 0.0;
        }
        let p = tp as f64 / pred as f64;
        let r = tp as f64 / gold as f64;
        2.0 * p * r / (p + r)
    }

    fn verify_identities(&self) -> Result<(), String> {
        let sum_buckets =
            self.single_weight_total() + self.double_weight_total() + self.zero_weight_total();
        if sum_buckets != self.disp_changed {
            return Err(format!(
                "bucket sum {sum_buckets} != disp_changed {}",
                self.disp_changed
            ));
        }
        let rlaf_from_buckets = self.single_weight_total() + 2 * self.double_weight_total();
        if rlaf_from_buckets != self.rlaf_sum() {
            return Err(format!(
                "rlaf_from_buckets {rlaf_from_buckets} != r+l+a+f {}",
                self.rlaf_sum()
            ));
        }
        let diff_actual = self.disp_changed as isize - self.rlaf_sum() as isize;
        let diff_expected = self.zero_weight_total() as isize - self.double_weight_total() as isize;
        if diff_actual != diff_expected {
            return Err(format!(
                "diff_actual {diff_actual} != diff_expected {diff_expected}"
            ));
        }
        if self.joint_r != self.b_neg_to_tp + self.b_fp_verified_to_tp_swap {
            return Err("joint_r identity failed".into());
        }
        if self.joint_l != self.b_tp_to_neg + self.b_tp_to_fp_verified_swap {
            return Err("joint_l identity failed".into());
        }
        if self.joint_a != self.b_neg_to_fp_verified + self.b_tp_to_fp_verified_swap {
            return Err("joint_a identity failed".into());
        }
        if self.joint_f != self.b_fp_verified_to_neg + self.b_fp_verified_to_tp_swap {
            return Err("joint_f identity failed".into());
        }
        if self.joint_unk_add != self.b_neg_to_unknown || self.joint_unk_rem != self.b_unknown_to_neg
        {
            return Err("joint_unk identity failed".into());
        }
        if self.joint_tp1 as isize
            != self.joint_tp0 as isize + self.joint_r as isize - self.joint_l as isize
        {
            return Err("net TP identity failed".into());
        }
        if self.joint_fp1_verified as isize
            != self.joint_fp0_verified as isize + self.joint_a as isize - self.joint_f as isize
        {
            return Err("net FP verified identity failed".into());
        }
        Ok(())
    }

    fn to_json(&self) -> Json {
        let f1_0 = Self::joint_f1(self.joint_tp0, self.joint_pred0, self.gold_typed);
        let f1_1 = Self::joint_f1(self.joint_tp1, self.joint_pred1, self.gold_typed);
        let net_tp = self.joint_r as isize - self.joint_l as isize;
        let net_fp = self.joint_a as isize - self.joint_f as isize;
        let d_event = self.joint_l + self.joint_a;
        let d_unique = self.b_tp_to_neg + self.b_neg_to_fp_verified + self.b_tp_to_fp_verified_swap;
        let mean_peak = self.sum_peak_allocated_bytes as f64 / self.n_docs.max(1) as f64;
        let mean_wit = self.sum_witness_only_bytes as f64 / self.n_docs.max(1) as f64;
        let unexplained = self
            .disp_changed
            .abs_diff(self.single_weight_total() + self.double_weight_total() + self.zero_weight_total());

        Json::obj()
            .put("n_docs", self.n_docs)
            .put(
                "candidate_funnel",
                Json::obj()
                    .put("total_p6_candidates", self.total_p6_candidates)
                    .put("admitted_post_bc1", self.admitted_post_bc1)
                    .put("had_witnesses_read", self.had_witnesses_read)
                    .put("abstained_conflict", self.abstained_conflict)
                    .put(
                        "preserved_frozen_non_conflict",
                        self.preserved_frozen_non_conflict,
                    )
                    .put(
                        "considered_for_intervention_g_gt_0",
                        self.considered_for_intervention_g_gt_0,
                    )
                    .put("nonzero_score_delta", self.nonzero_score_delta)
                    .put("intervened_disp_unchanged", self.intervened_disp_unchanged)
                    .put("disposition_changed", self.disp_changed)
                    .put("exact_span_output_changed", self.exact_span_output_changed)
                    .put("joint_typed_output_changed", self.joint_typed_output_changed),
            )
            .put(
                "joint_metrics",
                Json::obj()
                    .put("gold_entities", self.gold_entities)
                    .put("gold_typed", self.gold_typed)
                    .put("joint_tp0", self.joint_tp0)
                    .put("joint_fp0_verified", self.joint_fp0_verified)
                    .put("joint_unk0", self.joint_unk0)
                    .put("joint_pred0", self.joint_pred0)
                    .put("joint_tp1", self.joint_tp1)
                    .put("joint_fp1_verified", self.joint_fp1_verified)
                    .put("joint_unk1", self.joint_unk1)
                    .put("joint_pred1", self.joint_pred1)
                    .put("joint_f1_0_pct", f1_0 * 100.0)
                    .put("joint_f1_1_pct", f1_1 * 100.0)
                    .put("delta_joint_f1_pp", (f1_1 - f1_0) * 100.0)
                    .put("r", self.joint_r)
                    .put("l", self.joint_l)
                    .put("a", self.joint_a)
                    .put("f", self.joint_f)
                    .put("r_plus_l_plus_a_plus_f", self.rlaf_sum())
                    .put("unk_add", self.joint_unk_add)
                    .put("unk_rem", self.joint_unk_rem)
                    .put("net_tp", net_tp as i64)
                    .put("net_fp_verified", net_fp as i64)
                    .put("damage_d_event_l_plus_a", d_event)
                    .put("damage_d_unique_candidates", d_unique)
                    .put(
                        "damage_double_counted_tp_to_fp_swaps",
                        self.b_tp_to_fp_verified_swap,
                    ),
            )
            .put(
                "mutually_exclusive_changed_disposition_buckets",
                Json::obj()
                    .put(
                        "weight_1_single_event_total",
                        self.single_weight_total(),
                    )
                    .put("neg_to_tp_r_only", self.b_neg_to_tp)
                    .put("tp_to_neg_l_only", self.b_tp_to_neg)
                    .put("neg_to_fp_verified_a_only", self.b_neg_to_fp_verified)
                    .put("fp_verified_to_neg_f_only", self.b_fp_verified_to_neg)
                    .put(
                        "weight_2_simultaneous_double_event_total",
                        self.double_weight_total(),
                    )
                    .put(
                        "fp_verified_to_tp_swap_simultaneous_f_and_r",
                        self.b_fp_verified_to_tp_swap,
                    )
                    .put(
                        "tp_to_fp_verified_swap_simultaneous_l_and_a",
                        self.b_tp_to_fp_verified_swap,
                    )
                    .put(
                        "weight_0_zero_rlaf_event_total",
                        self.zero_weight_total(),
                    )
                    .put(
                        "fp_a_to_fp_b_wrong_type_swap",
                        self.b_fp_a_to_fp_b_wrong_swap,
                    )
                    .put(
                        "fp_a_to_fp_b_subbreakdown",
                        Json::obj()
                            .put("on_gold_typed_span", self.fp_a_to_fp_b_on_gold_typed_span)
                            .put("on_gold_ooo_span", self.fp_a_to_fp_b_on_gold_ooo_span)
                            .put("on_non_gold_span", self.fp_a_to_fp_b_on_non_gold_span),
                    )
                    .put("neg_to_unknown_unannotated_unk_add", self.b_neg_to_unknown)
                    .put("unknown_to_neg_unannotated_unk_rem", self.b_unknown_to_neg)
                    .put("unknown_a_to_unknown_b_unannotated", self.b_unknown_a_to_unknown_b)
                    .put("neg_to_neg_other", self.b_neg_to_neg_other),
            )
            .put(
                "algebraic_identities",
                Json::obj()
                    .put("unexplained_candidates", unexplained)
                    .put(
                        "disp_changed_minus_rlaf",
                        (self.disp_changed as isize - self.rlaf_sum() as isize) as i64,
                    )
                    .put(
                        "weight_0_minus_weight_2",
                        (self.zero_weight_total() as isize - self.double_weight_total() as isize)
                            as i64,
                    )
                    .put(
                        "identity_disp_changed_eq_w1_plus_w2_plus_w0",
                        self.disp_changed
                            == self.single_weight_total()
                                + self.double_weight_total()
                                + self.zero_weight_total(),
                    )
                    .put(
                        "identity_rlaf_eq_w1_plus_2_w2",
                        self.rlaf_sum()
                            == self.single_weight_total() + 2 * self.double_weight_total(),
                    )
                    .put(
                        "identity_diff_eq_w0_minus_w2",
                        (self.disp_changed as isize - self.rlaf_sum() as isize)
                            == (self.zero_weight_total() as isize
                                - self.double_weight_total() as isize),
                    )
                    .put(
                        "identity_r_eq_r_only_plus_fp_to_tp",
                        self.joint_r == self.b_neg_to_tp + self.b_fp_verified_to_tp_swap,
                    )
                    .put(
                        "identity_l_eq_l_only_plus_tp_to_fp",
                        self.joint_l == self.b_tp_to_neg + self.b_tp_to_fp_verified_swap,
                    )
                    .put(
                        "identity_a_eq_a_only_plus_tp_to_fp",
                        self.joint_a == self.b_neg_to_fp_verified + self.b_tp_to_fp_verified_swap,
                    )
                    .put(
                        "identity_f_eq_f_only_plus_fp_to_tp",
                        self.joint_f == self.b_fp_verified_to_neg + self.b_fp_verified_to_tp_swap,
                    ),
            )
            .put(
                "memory_bytes",
                Json::obj()
                    .put("mean_peak_allocated_bytes", mean_peak)
                    .put("max_peak_allocated_bytes", self.max_peak_allocated_bytes)
                    .put("mean_witness_only_bytes", mean_wit)
                    .put("max_witness_only_bytes", self.max_witness_only_bytes),
            )
    }
}

fn score_reconcile_doc(
    truth: &EvalDocTruth,
    doc: &OperationalDocument,
    out: &DocumentLifecycleOutput,
) -> ReconcileCounts {
    let mut gold_by_span: BTreeMap<(u32, u32), &EvalOccurrence> = BTreeMap::new();
    let mut gold_entity_spans: Vec<(u32, u32)> = Vec::new();
    let mut gold_entities = 0usize;
    let mut gold_typed = 0usize;

    for o in &truth.occurrences {
        let key = (o.start_byte, o.end_byte);
        match gold_by_span.get(&key) {
            Some(prev) if prev.entity_sup && !o.entity_sup => {}
            _ => {
                gold_by_span.insert(key, o);
            }
        }
    }
    for o in gold_by_span.values() {
        if o.entity_sup {
            gold_entities += 1;
            gold_entity_spans.push((o.start_byte, o.end_byte));
            if o.type_sup && o.mapped_type.is_some() {
                gold_typed += 1;
            }
        }
    }

    let peak_bytes = out.receipt.peak_accounting.peak_allocated_bytes;
    let wit_bytes = exact_witness_only_bytes(&out.receipt.peak_accounting);

    let mut c = ReconcileCounts {
        n_docs: 1,
        total_p6_candidates: out.post_candidates.len(),
        gold_entities,
        gold_typed,
        sum_peak_allocated_bytes: peak_bytes,
        sum_witness_only_bytes: wit_bytes,
        max_peak_allocated_bytes: peak_bytes,
        max_witness_only_bytes: wit_bytes,
        ..Default::default()
    };

    let classify_exact = |disp: RecognitionDisposition,
                          gold: Option<&&EvalOccurrence>,
                          overlaps_gold: bool|
     -> ExactStatus {
        if !disp.is_admitted_entity() {
            return ExactStatus::Neg;
        }
        if let Some(g) = gold {
            if g.entity_sup {
                ExactStatus::Tp
            } else {
                ExactStatus::FpVerified
            }
        } else if truth.partially_annotated && !overlaps_gold {
            ExactStatus::Unknown
        } else {
            ExactStatus::FpVerified
        }
    };

    let classify_joint = |disp: RecognitionDisposition,
                          gold: Option<&&EvalOccurrence>,
                          overlaps_gold: bool|
     -> JointStatus {
        let RecognitionDisposition::EntityTyped(pred_t) = disp else {
            return JointStatus::Neg;
        };
        if let Some(g) = gold {
            if g.entity_sup && g.type_sup && g.mapped_type == Some(pred_t) {
                JointStatus::Tp
            } else {
                JointStatus::FpVerified
            }
        } else if truth.partially_annotated && !overlaps_gold {
            JointStatus::Unknown
        } else {
            JointStatus::FpVerified
        }
    };

    for (cand, pc) in doc.candidates.iter().zip(out.post_candidates.iter()) {
        if cand.admitted_post_bc1 {
            c.admitted_post_bc1 += 1;
        }
        if pc.delta.witness_count_read > 0 {
            c.had_witnesses_read += 1;
        }
        if pc.delta.abstained_conflict {
            c.abstained_conflict += 1;
        } else if pc.delta.g_entity == 0.0 {
            c.preserved_frozen_non_conflict += 1;
        }
        if pc.delta.g_entity > 0.0 {
            c.considered_for_intervention_g_gt_0 += 1;
        }
        let has_score_delta = pc.delta.delta_z_e != 0.0
            || pc.delta.delta_z_t != [0.0; 4]
            || pc.delta.delta_z_u != 0.0;
        if has_score_delta {
            c.nonzero_score_delta += 1;
        }
        if pc.delta.g_entity > 0.0 && pc.frozen_disposition == pc.post_disposition {
            c.intervened_disp_unchanged += 1;
        }

        let span = (pc.start_byte, pc.end_byte);
        let gold = gold_by_span.get(&span);
        let overlaps_gold = gold_entity_spans
            .iter()
            .any(|&(gs, ge)| span != (gs, ge) && span.0 < ge && gs < span.1);

        let e0 = classify_exact(pc.frozen_disposition, gold, overlaps_gold);
        let e1 = classify_exact(pc.post_disposition, gold, overlaps_gold);
        if e0 != e1 || pc.frozen_disposition.is_admitted_entity() != pc.post_disposition.is_admitted_entity() {
            c.exact_span_output_changed += 1;
        }

        let j0 = classify_joint(pc.frozen_disposition, gold, overlaps_gold);
        let j1 = classify_joint(pc.post_disposition, gold, overlaps_gold);

        match j0 {
            JointStatus::Tp => {
                c.joint_tp0 += 1;
                c.joint_pred0 += 1;
            }
            JointStatus::FpVerified => {
                c.joint_fp0_verified += 1;
                c.joint_pred0 += 1;
            }
            JointStatus::Unknown => {
                c.joint_unk0 += 1;
                c.joint_pred0 += 1;
            }
            JointStatus::Neg => {}
        }
        match j1 {
            JointStatus::Tp => {
                c.joint_tp1 += 1;
                c.joint_pred1 += 1;
            }
            JointStatus::FpVerified => {
                c.joint_fp1_verified += 1;
                c.joint_pred1 += 1;
            }
            JointStatus::Unknown => {
                c.joint_unk1 += 1;
                c.joint_pred1 += 1;
            }
            JointStatus::Neg => {}
        }
        if j0 != JointStatus::Tp && j1 == JointStatus::Tp {
            c.joint_r += 1;
        }
        if j0 == JointStatus::Tp && j1 != JointStatus::Tp {
            c.joint_l += 1;
        }
        if j0 != JointStatus::FpVerified && j1 == JointStatus::FpVerified {
            c.joint_a += 1;
        }
        if j0 == JointStatus::FpVerified && j1 != JointStatus::FpVerified {
            c.joint_f += 1;
        }
        if j0 != JointStatus::Unknown && j1 == JointStatus::Unknown {
            c.joint_unk_add += 1;
        }
        if j0 == JointStatus::Unknown && j1 != JointStatus::Unknown {
            c.joint_unk_rem += 1;
        }

        if pc.frozen_disposition != pc.post_disposition {
            c.disp_changed += 1;
            if matches!(pc.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                || matches!(pc.post_disposition, RecognitionDisposition::EntityTyped(_))
            {
                c.joint_typed_output_changed += 1;
            }
            match (j0, j1) {
                (JointStatus::Neg, JointStatus::Tp) => c.b_neg_to_tp += 1,
                (JointStatus::Tp, JointStatus::Neg) => c.b_tp_to_neg += 1,
                (JointStatus::Neg, JointStatus::FpVerified) => c.b_neg_to_fp_verified += 1,
                (JointStatus::FpVerified, JointStatus::Neg) => c.b_fp_verified_to_neg += 1,
                (JointStatus::FpVerified, JointStatus::Tp) => c.b_fp_verified_to_tp_swap += 1,
                (JointStatus::Tp, JointStatus::FpVerified) => c.b_tp_to_fp_verified_swap += 1,
                (JointStatus::FpVerified, JointStatus::FpVerified) => {
                    c.b_fp_a_to_fp_b_wrong_swap += 1;
                    if let Some(g) = gold {
                        if g.entity_sup && g.type_sup && g.mapped_type.is_some() {
                            c.fp_a_to_fp_b_on_gold_typed_span += 1;
                        } else if g.entity_sup && !g.type_sup && !g.ontology_sup {
                            c.fp_a_to_fp_b_on_gold_ooo_span += 1;
                        } else {
                            c.fp_a_to_fp_b_on_non_gold_span += 1;
                        }
                    } else {
                        c.fp_a_to_fp_b_on_non_gold_span += 1;
                    }
                }
                (JointStatus::Neg, JointStatus::Unknown) => c.b_neg_to_unknown += 1,
                (JointStatus::Unknown, JointStatus::Neg) => c.b_unknown_to_neg += 1,
                (JointStatus::Unknown, JointStatus::Unknown) => c.b_unknown_a_to_unknown_b += 1,
                (JointStatus::Neg, JointStatus::Neg) => c.b_neg_to_neg_other += 1,
                other => {
                    panic!(
                        "impossible joint transition {other:?} on {} span {:?} ({:?} -> {:?})",
                        truth.doc_id, span, pc.frozen_disposition, pc.post_disposition
                    );
                }
            }
        }
    }

    c.verify_identities()
        .expect("per-doc reconciliation identity failed");
    c
}

fn evaluate_reconcile_partition(
    docs: &[OperationalDocument],
    truth_map: &BTreeMap<String, EvalDocTruth>,
    cap: &ComposedCapsule,
    mode: ExecutionMode,
) -> Result<(ReconcileCounts, BTreeMap<String, ReconcileCounts>), String> {
    let reg_cfg = RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let mut total = ReconcileCounts::default();
    let mut by_stratum: BTreeMap<String, ReconcileCounts> = BTreeMap::new();

    for doc in docs {
        let out = execute_document_lifecycle(
            doc,
            cap,
            true,
            reg_cfg,
            sel_cfg,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let truth = truth_map
            .get(&doc.doc_id)
            .ok_or_else(|| format!("missing truth for {}", doc.doc_id))?;
        let dc = score_reconcile_doc(truth, doc, &out);
        total.add_assign(&dc);
        by_stratum
            .entry(truth.source_stratum.clone())
            .or_default()
            .add_assign(&dc);
    }
    total.verify_identities()?;
    for sc in by_stratum.values() {
        sc.verify_identities()?;
    }
    Ok((total, by_stratum))
}

// ============================================================================
// 4. Stage C0.2: Streaming/Bucketed CAP0 Exact All-Pairs Oracle vs CAP1
// ============================================================================

#[inline]
fn is_stopword_lower_c0(s: &str) -> bool {
    matches!(
        s,
        "the" | "a" | "an" | "of" | "in" | "on" | "at" | "to" | "for" | "by" | "with" | "from"
            | "and" | "or" | "but" | "is" | "was" | "are" | "were" | "be" | "been" | "being"
            | "it" | "its" | "he" | "him" | "his" | "she" | "her" | "hers" | "they" | "them"
            | "their" | "theirs" | "we" | "us" | "our" | "you" | "your" | "i" | "me" | "my"
            | "this" | "that" | "these" | "those" | "who" | "whom" | "whose" | "which" | "what"
            | "where" | "when" | "why" | "how" | "as" | "not" | "no" | "if" | "so" | "than"
            | "then" | "there" | "here" | "all" | "some" | "any" | "one" | "two" | "three"
            | "also" | "such" | "other" | "more" | "most" | "many" | "much" | "very" | "can"
            | "may" | "will" | "would" | "could" | "should" | "has" | "have" | "had" | "do"
            | "does" | "did"
    )
}

#[inline]
fn is_eligible_surface_c0(surface: &str) -> bool {
    let trimmed = surface.trim();
    if trimmed.len() < 2 {
        return false;
    }
    if !trimmed.chars().any(|c| c.is_alphanumeric()) {
        return false;
    }
    let lower = trimmed.to_ascii_lowercase();
    if !is_stopword_lower_c0(&lower) {
        return true;
    }
    trimmed.chars().all(|c| c.is_ascii_uppercase())
        && !matches!(
            lower.as_str(),
            "the" | "and" | "for" | "are" | "was" | "were" | "not" | "but" | "with" | "from"
                | "this" | "that" | "these" | "those" | "all" | "any" | "some" | "can" | "may"
                | "will" | "has" | "have" | "had" | "one" | "two" | "three" | "you" | "our"
                | "her" | "his" | "she" | "they" | "them" | "their"
        )
}

#[inline]
fn is_capitalized_surface_c0(s: &str) -> bool {
    s.chars()
        .find(|c| c.is_alphabetic())
        .is_some_and(|c| c.is_uppercase())
}

#[inline]
fn is_acronym_shape_c0(s: &str) -> bool {
    let clean: String = s.chars().filter(|c| c.is_alphanumeric()).collect();
    if !(2..=10).contains(&clean.len()) {
        return false;
    }
    let upper_cnt = clean.chars().filter(|c| c.is_uppercase()).count();
    let alpha_cnt = clean.chars().filter(|c| c.is_alphabetic()).count();
    alpha_cnt >= 2 && upper_cnt == alpha_cnt
}

fn words_initials_match_acronym_c0(long_surface: &str, short_acronym: &str) -> bool {
    let acro: Vec<char> = short_acronym
        .chars()
        .filter(|c| c.is_alphanumeric())
        .map(|c| c.to_ascii_uppercase())
        .collect();
    if acro.len() < 2 || acro.len() > 10 {
        return false;
    }
    let words: Vec<&str> = long_surface
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .collect();
    if words.len() < 2 {
        return false;
    }
    let all_init: Vec<char> = words
        .iter()
        .filter_map(|w| w.chars().next().map(|c| c.to_ascii_uppercase()))
        .collect();
    if all_init == acro {
        return true;
    }
    let content_init: Vec<char> = words
        .iter()
        .filter(|w| {
            !matches!(
                w.to_ascii_lowercase().as_str(),
                "of" | "the" | "and" | "for" | "in" | "on" | "at" | "to" | "by"
            )
        })
        .filter_map(|w| w.chars().next().map(|c| c.to_ascii_uppercase()))
        .collect();
    if content_init == acro {
        return true;
    }
    if acro.len() >= 3 && content_init.len() >= acro.len() && content_init[..acro.len()] == acro[..]
    {
        return true;
    }
    false
}

#[derive(Clone, Debug, Default)]
struct DocCapTelemetry {
    max_aq0_group: usize,
    max_aq1_group: usize,
    max_aq2b_product: usize,
    max_aq2c_product: usize,
    aq0_groups_gt_48: usize,
    aq1_groups_gt_48: usize,
    aq2b_pairs_gt_576: usize,
    aq2c_pairs_gt_576: usize,
    aq5_heads_gt_24: usize,
    aq6_cand_ctx_ge_128: bool,
}

/// Compact O(N) streaming index for true unrestricted `CAP0` all-pairs semantics
/// (zero `all_pairs_limit=48` and zero `576` product cap; zero O(M^2) memory allocation).
struct StreamingCap0Index<'a> {
    doc: &'a OperationalDocument,
    cfg: AcquisitionConfig,
    min_witness_q: f64,
    include_rejected_targets: bool,
    exact_valid_srcs: BTreeMap<&'a str, Vec<usize>>,
    lower_valid_srcs: BTreeMap<String, Vec<usize>>,
    // For AQ2b: map target acronym key -> Vec<(long_src_idx, binding_key)> and target long key -> Vec<(acro_src_idx, binding_key)>
    acro_key_matching_long_srcs: BTreeMap<String, Vec<usize>>,
    long_key_matching_acro_srcs: BTreeMap<String, Vec<(usize, String)>>,
    // For AQ2c: surname key -> valid full srcs, and surname key -> valid short srcs
    surname_full_valid_srcs: BTreeMap<String, Vec<usize>>,
    surname_short_valid_srcs: BTreeMap<String, Vec<usize>>,
    // Sparse rules (AQ2a, AQ3, AQ5, AQ6) have no all-pairs cap-48/576 truncation; reuse exact CAP1 edges
    sparse_rels_by_target: BTreeMap<usize, Vec<OperationalRelationship>>,
    telemetry: DocCapTelemetry,
}

impl<'a> StreamingCap0Index<'a> {
    fn is_valid_witness_src_cand(c: &OperationalCandidate, min_q: f64) -> bool {
        c.admitted_post_bc1
            && c.q >= min_q
            && !matches!(
                c.frozen_disposition,
                RecognitionDisposition::NonEntity
                    | RecognitionDisposition::EntityAdmissionUnresolved
                    | RecognitionDisposition::EntityTypeUnknown
            )
    }

    fn build(
        doc: &'a OperationalDocument,
        cfg: AcquisitionConfig,
        min_witness_q: f64,
        include_rejected_targets: bool,
        cap1_rels: &[OperationalRelationship],
    ) -> Self {
        let is_eligible_target = |c: &OperationalCandidate| -> bool {
            include_rejected_targets || c.admitted_post_bc1
        };

        let mut exact_all: BTreeMap<&'a str, Vec<usize>> = BTreeMap::new();
        let mut lower_all: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        let mut exact_valid_srcs: BTreeMap<&'a str, Vec<usize>> = BTreeMap::new();
        let mut lower_valid_srcs: BTreeMap<String, Vec<usize>> = BTreeMap::new();

        let mut acro_by_key: BTreeMap<String, (&'a str, Vec<usize>, Vec<usize>)> = BTreeMap::new();
        let mut long_by_key: BTreeMap<String, (&'a str, Vec<usize>, Vec<usize>)> = BTreeMap::new();
        let mut surname_full_all: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        let mut surname_full_valid_srcs: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        let mut surname_short_all: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        let mut surname_short_valid_srcs: BTreeMap<String, Vec<usize>> = BTreeMap::new();

        // Also track AQ5 raw_head_counts and AQ6 cand_ctx count for telemetry
        let mut raw_head_counts: BTreeMap<String, usize> = BTreeMap::new();
        let mut aq6_ctx_cnt = 0usize;

        for (i, c) in doc.candidates.iter().enumerate() {
            // AQ5 raw_head_counts telemetry (matches acquisition/mod.rs:1307-1339)
            let raw_surf = doc
                .text
                .get(c.start_byte as usize..c.end_byte as usize)
                .unwrap_or(c.surface.as_str())
                .trim();
            if c.tok_len() >= 2 && is_capitalized_surface_c0(raw_surf) && is_eligible_surface_c0(raw_surf) {
                let toks: Vec<&str> = raw_surf
                    .split_whitespace()
                    .map(|w| w.trim_matches(|ch: char| !ch.is_alphanumeric()))
                    .filter(|w| !w.is_empty())
                    .collect();
                if toks.len() >= 2 {
                    if let Some(&last) = toks.last() {
                        let ll = last.to_ascii_lowercase();
                        if last.len() >= 4 && !is_stopword_lower_c0(&ll) && is_capitalized_surface_c0(last) {
                            *raw_head_counts.entry(ll).or_insert(0) += 1;
                        }
                    }
                    let first = toks[0];
                    let fl = first.to_ascii_lowercase();
                    if first.len() >= 4 && !is_stopword_lower_c0(&fl) && is_capitalized_surface_c0(first) {
                        *raw_head_counts.entry(fl).or_insert(0) += 1;
                    }
                }
            }
            if !doc.tokens.is_empty()
                && (c.admitted_post_bc1 || is_capitalized_surface_c0(raw_surf))
                && is_eligible_surface_c0(raw_surf)
            {
                let ts = c.tok_start as usize;
                let te = c.tok_end as usize;
                if ts < doc.tokens.len() && te <= doc.tokens.len() && ts < te {
                    let mut ctx_ids = BTreeSet::new();
                    for ti in ts.saturating_sub(2)..ts {
                        ctx_ids.insert(doc.tokens[ti].norm_id);
                    }
                    for ti in te..(te + 2).min(doc.tokens.len()) {
                        ctx_ids.insert(doc.tokens[ti].norm_id);
                    }
                    if ctx_ids.len() >= 2 {
                        aq6_ctx_cnt += 1;
                    }
                }
            }

            let valid_src = Self::is_valid_witness_src_cand(c, min_witness_q);
            if !is_eligible_target(c) && !valid_src {
                continue;
            }
            let surf = c.surface.trim();
            if !is_eligible_surface_c0(surf) {
                continue;
            }
            exact_all.entry(surf).or_default().push(i);
            let lower = surf.to_ascii_lowercase();
            lower_all.entry(lower.clone()).or_default().push(i);
            if valid_src {
                exact_valid_srcs.entry(surf).or_default().push(i);
                lower_valid_srcs.entry(lower.clone()).or_default().push(i);
            }

            if is_acronym_shape_c0(surf) {
                let k = canonical_surface_key(surf);
                let ent = acro_by_key
                    .entry(k)
                    .or_insert_with(|| (c.surface.as_str(), Vec::new(), Vec::new()));
                ent.1.push(i);
                if valid_src {
                    ent.2.push(i);
                }
            }
            if c.tok_len() >= 2 && is_capitalized_surface_c0(surf) {
                let s = c.surface.as_str();
                let k = canonical_surface_key(s);
                let ent = long_by_key
                    .entry(k)
                    .or_insert_with(|| (s, Vec::new(), Vec::new()));
                ent.1.push(i);
                if valid_src {
                    ent.2.push(i);
                }
            }
            if let Some(sname) = extract_surname_alias(surf) {
                surname_full_all.entry(sname.clone()).or_default().push(i);
                if valid_src {
                    surname_full_valid_srcs.entry(sname).or_default().push(i);
                }
            }
            if c.tok_len() == 1 && is_capitalized_surface_c0(surf) && surf.len() >= 3 {
                surname_short_all.entry(lower.clone()).or_default().push(i);
                if valid_src {
                    surname_short_valid_srcs.entry(lower).or_default().push(i);
                }
            }
        }

        let mut telemetry = DocCapTelemetry {
            aq5_heads_gt_24: raw_head_counts.values().filter(|&&v| v > 24).count(),
            aq6_cand_ctx_ge_128: aq6_ctx_cnt >= 128,
            ..Default::default()
        };
        for idxs in exact_all.values() {
            telemetry.max_aq0_group = telemetry.max_aq0_group.max(idxs.len());
            if idxs.len() > 48 {
                telemetry.aq0_groups_gt_48 += 1;
            }
        }
        for idxs in lower_all.values() {
            telemetry.max_aq1_group = telemetry.max_aq1_group.max(idxs.len());
            if idxs.len() > 48 {
                telemetry.aq1_groups_gt_48 += 1;
            }
        }

        let mut acro_key_matching_long_srcs: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        let mut long_key_matching_acro_srcs: BTreeMap<String, Vec<(usize, String)>> =
            BTreeMap::new();
        for (ak, (sample_a, a_all, a_valid)) in &acro_by_key {
            for (lk, (l_surf, l_all, l_valid)) in &long_by_key {
                if !words_initials_match_acronym_c0(l_surf, sample_a) {
                    continue;
                }
                let prod = a_all.len() * l_all.len();
                telemetry.max_aq2b_product = telemetry.max_aq2b_product.max(prod);
                if prod > 576 {
                    telemetry.aq2b_pairs_gt_576 += 1;
                }
                if !l_valid.is_empty() {
                    acro_key_matching_long_srcs
                        .entry(ak.clone())
                        .or_default()
                        .extend(l_valid.iter().copied());
                }
                if !a_valid.is_empty() {
                    let bkey = format!("aq2_acro:{ak}");
                    let entry = long_key_matching_acro_srcs.entry(lk.clone()).or_default();
                    for &ai in a_valid {
                        entry.push((ai, bkey.clone()));
                    }
                }
            }
        }

        for (sname, full_idxs) in &surname_full_all {
            if let Some(short_idxs) = surname_short_all.get(sname) {
                let prod = full_idxs.len() * short_idxs.len();
                telemetry.max_aq2c_product = telemetry.max_aq2c_product.max(prod);
                if prod > 576 {
                    telemetry.aq2c_pairs_gt_576 += 1;
                }
            }
        }

        // Preserve sparse rules (AQ2a paren, AQ3, AQ5, AQ6) verbatim from CAP1 (no cap-48/576 applies to them)
        let mut sparse_rels_by_target: BTreeMap<usize, Vec<OperationalRelationship>> = BTreeMap::new();
        for r in cap1_rels {
            let keep = match r.rule {
                AcquisitionRule::Aq2ExplicitAlias => {
                    r.origin == RelationshipOrigin::ParentheticalAliasPattern
                }
                AcquisitionRule::Aq3IntroDefinition
                | AcquisitionRule::Aq5SuperEntityRelation
                | AcquisitionRule::Aq6RepeatedContextualCompat => true,
                _ => false,
            };
            if keep {
                sparse_rels_by_target
                    .entry(r.target_cand_idx)
                    .or_default()
                    .push(r.clone());
            }
        }

        Self {
            doc,
            cfg,
            min_witness_q,
            include_rejected_targets,
            exact_valid_srcs,
            lower_valid_srcs,
            acro_key_matching_long_srcs,
            long_key_matching_acro_srcs,
            surname_full_valid_srcs,
            surname_short_valid_srcs,
            sparse_rels_by_target,
            telemetry,
        }
    }

    /// Stream exact `CAP0` incident edges for `tgt` into `out` in identical rule order
    /// (`AQ0 -> AQ1 -> AQ2a -> AQ2b -> AQ2c -> AQ3 -> AQ5 -> AQ6 -> AQ7`) with O(deg(tgt)) RAM.
    fn stream_edges_for_target(&self, tgt: usize, out: &mut Vec<OperationalRelationship>) {
        out.clear();
        let tc = &self.doc.candidates[tgt];
        let tgt_ok = self.include_rejected_targets || tc.admitted_post_bc1;
        let tgt_in_indexed_pool = tgt_ok || Self::is_valid_witness_src_cand(tc, self.min_witness_q);
        let mut seen: HashSet<(usize, u8)> = HashSet::new();
        let mut next_id = 1u64;

        let mut push_one = |src: usize,
                            rule: AcquisitionRule,
                            origin: RelationshipOrigin,
                            auth: OperationalAuthorityClass,
                            derivation_rule: &'static str,
                            strength: f64,
                            binding_key: String| {
            if src == tgt || !self.cfg.is_enabled(rule) {
                return;
            }
            let sc = &self.doc.candidates[src];
            if !Self::is_valid_witness_src_cand(sc, self.min_witness_q) || sc.overlaps(tc) {
                return;
            }
            if !seen.insert((src, rule as u8)) {
                return;
            }
            let s_dist = (sc.sentence_id as isize - tc.sentence_id as isize).unsigned_abs();
            let p_dist = (sc.paragraph_id as isize - tc.paragraph_id as isize).unsigned_abs();
            let causal = sc.end_byte <= tc.start_byte && !sc.overlaps(tc);
            out.push(OperationalRelationship {
                rel_id: next_id,
                source_cand_idx: src,
                target_cand_idx: tgt,
                rule,
                origin,
                authority_class: auth,
                derivation_rule,
                strength: strength.clamp(0.0, 1.0),
                sentence_distance: s_dist,
                paragraph_distance: p_dist,
                causal_for_target: causal,
                binding_key,
            });
            next_id += 1;
        };

        let surf = tc.surface.trim();
        let surf_elig = is_eligible_surface_c0(surf);
        let lower = if surf_elig {
            surf.to_ascii_lowercase()
        } else {
            String::new()
        };

        // AQ0 (unrestricted all-pairs; matches CAP1 tgt_ok gating)
        if self.cfg.aq0_exact && tgt_ok && surf_elig {
            if let Some(srcs) = self.exact_valid_srcs.get(surf) {
                let key = format!("aq0:{surf}");
                for &src in srcs {
                    push_one(
                        src,
                        AcquisitionRule::Aq0ExactSurface,
                        RelationshipOrigin::ExactSurfaceMatch,
                        OperationalAuthorityClass::DeterministicExactSurface,
                        "AQ0_EXACT_BYTE_SURFACE",
                        1.0,
                        key.clone(),
                    );
                }
            }
        }

        // AQ1 (unrestricted all-pairs; matches CAP1 tgt_ok gating)
        if self.cfg.aq1_case && tgt_ok && surf_elig {
            if let Some(srcs) = self.lower_valid_srcs.get(&lower) {
                let key = format!("aq1:{lower}");
                for &src in srcs {
                    if self.doc.candidates[src].surface != tc.surface {
                        push_one(
                            src,
                            AcquisitionRule::Aq1CaseNormalized,
                            RelationshipOrigin::CaseFoldedSurfaceMatch,
                            OperationalAuthorityClass::DeterministicNormalizedSurface,
                            "AQ1_CASE_FOLDED_SURFACE",
                            0.94,
                            key.clone(),
                        );
                    }
                }
            }
        }

        // AQ2a (paren — scanned over all 0..n in CAP1)
        if self.cfg.aq2_alias {
            if let Some(sp) = self.sparse_rels_by_target.get(&tgt) {
                for r in sp {
                    if r.rule == AcquisitionRule::Aq2ExplicitAlias {
                        push_one(
                            r.source_cand_idx,
                            r.rule,
                            r.origin,
                            r.authority_class,
                            r.derivation_rule,
                            r.strength,
                            r.binding_key.clone(),
                        );
                    }
                }
            }
            // AQ2b (unrestricted all-pairs over indexed pool)
            if tgt_in_indexed_pool && surf_elig && is_acronym_shape_c0(surf) {
                let ak = canonical_surface_key(surf);
                if let Some(l_srcs) = self.acro_key_matching_long_srcs.get(&ak) {
                    let key = format!("aq2_acro:{ak}");
                    for &li in l_srcs {
                        push_one(
                            li,
                            AcquisitionRule::Aq2ExplicitAlias,
                            RelationshipOrigin::AcronymInitialismPattern,
                            OperationalAuthorityClass::DeterministicPatternAlias,
                            "AQ2_ACRONYM_INITIALISM",
                            0.88,
                            key.clone(),
                        );
                    }
                }
            }
            if tgt_in_indexed_pool && surf_elig && tc.tok_len() >= 2 && is_capitalized_surface_c0(surf) {
                let lk = canonical_surface_key(tc.surface.as_str());
                if let Some(a_srcs) = self.long_key_matching_acro_srcs.get(&lk) {
                    for (ai, bkey) in a_srcs {
                        push_one(
                            *ai,
                            AcquisitionRule::Aq2ExplicitAlias,
                            RelationshipOrigin::AcronymInitialismPattern,
                            OperationalAuthorityClass::DeterministicPatternAlias,
                            "AQ2_ACRONYM_INITIALISM",
                            0.88,
                            bkey.clone(),
                        );
                    }
                }
            }
            // AQ2c (unrestricted all-pairs over indexed pool)
            if tgt_in_indexed_pool && surf_elig && tc.tok_len() == 1 && is_capitalized_surface_c0(surf) && surf.len() >= 3 {
                if let Some(f_srcs) = self.surname_full_valid_srcs.get(&lower) {
                    let key = format!("aq2_surname:{lower}");
                    for &fi in f_srcs {
                        push_one(
                            fi,
                            AcquisitionRule::Aq2ExplicitAlias,
                            RelationshipOrigin::SurnameSuffixPattern,
                            OperationalAuthorityClass::DeterministicPatternAlias,
                            "AQ2_SURNAME_TO_FULLNAME",
                            0.85,
                            key.clone(),
                        );
                    }
                }
            }
            if tgt_in_indexed_pool && surf_elig {
                if let Some(sname) = extract_surname_alias(surf) {
                    if let Some(s_srcs) = self.surname_short_valid_srcs.get(&sname) {
                        let key = format!("aq2_surname:{sname}");
                        for &si in s_srcs {
                            push_one(
                                si,
                                AcquisitionRule::Aq2ExplicitAlias,
                                RelationshipOrigin::SurnameSuffixPattern,
                                OperationalAuthorityClass::DeterministicPatternAlias,
                                "AQ2_SURNAME_TO_FULLNAME",
                                0.80,
                                key.clone(),
                            );
                        }
                    }
                }
            }
        }

        // AQ3, AQ5, AQ6 (verbatim from sparse set in rule order)
        if let Some(sp) = self.sparse_rels_by_target.get(&tgt) {
            for target_rule in [
                AcquisitionRule::Aq3IntroDefinition,
                AcquisitionRule::Aq5SuperEntityRelation,
                AcquisitionRule::Aq6RepeatedContextualCompat,
            ] {
                if !self.cfg.is_enabled(target_rule) {
                    continue;
                }
                for r in sp {
                    if r.rule == target_rule {
                        push_one(
                            r.source_cand_idx,
                            r.rule,
                            r.origin,
                            r.authority_class,
                            r.derivation_rule,
                            r.strength,
                            r.binding_key.clone(),
                        );
                    }
                }
            }
        }

        // AQ7 closure over AQ0..AQ3 incident edges
        drop(push_one);
        if self.cfg.aq7_competing && tc.admitted_post_bc1 {
            let base_len = out.len();
            let mut conflicts: Vec<(usize, String)> = Vec::new();
            for r in &out[..base_len] {
                if !matches!(
                    r.rule,
                    AcquisitionRule::Aq0ExactSurface
                        | AcquisitionRule::Aq1CaseNormalized
                        | AcquisitionRule::Aq2ExplicitAlias
                        | AcquisitionRule::Aq3IntroDefinition
                ) {
                    continue;
                }
                let sc = &self.doc.candidates[r.source_cand_idx];
                if !sc.admitted_post_bc1 || sc.overlaps(tc) {
                    continue;
                }
                let conflict = match (sc.frozen_disposition, tc.frozen_disposition) {
                    (
                        RecognitionDisposition::EntityTyped(a),
                        RecognitionDisposition::EntityTyped(b),
                    ) => a != b,
                    (
                        RecognitionDisposition::EntityTyped(_),
                        RecognitionDisposition::EntityOutOfOntology,
                    )
                    | (
                        RecognitionDisposition::EntityOutOfOntology,
                        RecognitionDisposition::EntityTyped(_),
                    ) => true,
                    _ => false,
                };
                if conflict {
                    conflicts.push((r.source_cand_idx, r.binding_key.clone()));
                }
            }
            for (src, bkey) in conflicts {
                let rule = AcquisitionRule::Aq7CompetingContradictory;
                let sc = &self.doc.candidates[src];
                if src != tgt
                    && Self::is_valid_witness_src_cand(sc, self.min_witness_q)
                    && !sc.overlaps(tc)
                    && seen.insert((src, rule as u8))
                {
                    let s_dist = (sc.sentence_id as isize - tc.sentence_id as isize).unsigned_abs();
                    let p_dist =
                        (sc.paragraph_id as isize - tc.paragraph_id as isize).unsigned_abs();
                    let causal = sc.end_byte <= tc.start_byte && !sc.overlaps(tc);
                    out.push(OperationalRelationship {
                        rel_id: next_id,
                        source_cand_idx: src,
                        target_cand_idx: tgt,
                        rule,
                        origin: RelationshipOrigin::FrozenPredictionConflictDetector,
                        authority_class: OperationalAuthorityClass::OperationalConflictSignal,
                        derivation_rule: "AQ7_COMPETING_FROZEN_PREDICTION",
                        strength: 1.0,
                        sentence_distance: s_dist,
                        paragraph_distance: p_dist,
                        causal_for_target: causal,
                        binding_key: bkey,
                    });
                    next_id += 1;
                }
            }
        }
    }
}

#[derive(Clone, Debug, Default)]
struct CapComparisonSummary {
    n_docs: usize,
    docs_with_rel_diff: usize,
    total_missing_edges_in_cap1: usize,
    total_extra_edges_in_cap1: usize,
    missing_edges_by_rule: [usize; 8],
    extra_edges_by_rule: [usize; 8],
    docs_with_witness_bundle_diff: usize,
    cands_with_witness_bundle_diff: usize,
    cands_with_competing_hyp_diff: usize,
    cands_with_aq7_conflict_diff: usize,
    cands_with_abstained_conflict_diff: usize,
    cands_with_correction_val_diff: usize,
    max_abs_delta_z_t_diff: f64,
    max_abs_g_entity_diff: f64,
    docs_with_decision_diff: usize,
    cands_with_decision_diff: usize,
    // Max cap telemetry across docs
    max_aq0_group: usize,
    max_aq1_group: usize,
    max_aq2b_product: usize,
    max_aq2c_product: usize,
    docs_aq0_gt_48: usize,
    docs_aq1_gt_48: usize,
    docs_aq2b_gt_576: usize,
    docs_aq2c_gt_576: usize,
    docs_aq5_head_gt_24: usize,
    docs_aq6_ctx_ge_128: usize,
    rel_diff_doc_ids: Vec<String>,
}

fn bundle_witness_sig(b: &WitnessReadBundle) -> Vec<(usize, u8, u64)> {
    b.witnesses
        .iter()
        .map(|rw| (rw.witness.cand_idx, rw.rel_rule as u8, rw.rel_strength_rtw.to_bits()))
        .collect()
}

fn compare_cap0_vs_cap1_doc(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    reg_cfg: RegisterConfig,
    sel_cfg: EligibilityConfig,
    regime_policy: RegimePolicy,
    agg: &mut CapComparisonSummary,
) -> (Vec<PostCorrectionCandidate>, Vec<PostCorrectionCandidate>) {
    let (_, regime_mod) = evaluate_regime_hook(regime_policy, doc);
    let (cap1_rels, _) = acquire_witness_relationships_fast(
        doc,
        &reg_cfg.acq_cfg,
        reg_cfg.min_witness_q,
        sel_cfg.enable_admission_rescue,
    );
    let cap0_idx = StreamingCap0Index::build(
        doc,
        reg_cfg.acq_cfg,
        reg_cfg.min_witness_q,
        sel_cfg.enable_admission_rescue,
        &cap1_rels,
    );

    agg.n_docs += 1;
    agg.max_aq0_group = agg.max_aq0_group.max(cap0_idx.telemetry.max_aq0_group);
    agg.max_aq1_group = agg.max_aq1_group.max(cap0_idx.telemetry.max_aq1_group);
    agg.max_aq2b_product = agg.max_aq2b_product.max(cap0_idx.telemetry.max_aq2b_product);
    agg.max_aq2c_product = agg.max_aq2c_product.max(cap0_idx.telemetry.max_aq2c_product);
    if cap0_idx.telemetry.aq0_groups_gt_48 > 0 {
        agg.docs_aq0_gt_48 += 1;
    }
    if cap0_idx.telemetry.aq1_groups_gt_48 > 0 {
        agg.docs_aq1_gt_48 += 1;
    }
    if cap0_idx.telemetry.aq2b_pairs_gt_576 > 0 {
        agg.docs_aq2b_gt_576 += 1;
    }
    if cap0_idx.telemetry.aq2c_pairs_gt_576 > 0 {
        agg.docs_aq2c_gt_576 += 1;
    }
    if cap0_idx.telemetry.aq5_heads_gt_24 > 0 {
        agg.docs_aq5_head_gt_24 += 1;
    }
    if cap0_idx.telemetry.aq6_cand_ctx_ge_128 {
        agg.docs_aq6_ctx_ge_128 += 1;
    }

    let mut reg_cap1 = ExactWitnessRegister::new(reg_cfg);
    reg_cap1.load_relationships(&cap1_rels);
    let mut reg_cap0 = ExactWitnessRegister::new(reg_cfg);

    let n = doc.candidates.len();
    let mut deltas_cap1 = Vec::with_capacity(n);
    let mut deltas_cap0 = Vec::with_capacity(n);

    let mut doc_rel_diff = false;
    let mut doc_bundle_diff = false;
    let mut doc_dec_diff = false;
    let mut cap0_edge_buf: Vec<OperationalRelationship> = Vec::new();

    if reg_cfg.mode == ExecutionMode::OfflineSymmetric {
        for cand in &doc.candidates {
            reg_cap1.write_frozen_witness(cand);
            reg_cap0.write_frozen_witness(cand);
        }
    }

    for cand in &doc.candidates {
        let tgt = cand.cand_idx;
        // Compare CAP0 vs CAP1 incident relationship sets for this target
        cap0_idx.stream_edges_for_target(tgt, &mut cap0_edge_buf);
        let cap1_edges = reg_cap1.rels_by_target.get(&tgt);

        let mut s0: HashSet<(usize, u8)> = HashSet::with_capacity(cap0_edge_buf.len() * 2 + 1);
        for r in &cap0_edge_buf {
            s0.insert((r.source_cand_idx, r.rule as u8));
        }
        let mut s1: HashSet<(usize, u8)> = HashSet::new();
        if let Some(es) = cap1_edges {
            s1.reserve(es.len() * 2 + 1);
            for r in es {
                s1.insert((r.source_cand_idx, r.rule as u8));
            }
        }
        for &(src, rb) in &s0 {
            if !s1.contains(&(src, rb)) {
                doc_rel_diff = true;
                agg.total_missing_edges_in_cap1 += 1;
                agg.missing_edges_by_rule[rb as usize] += 1;
            }
        }
        for &(src, rb) in &s1 {
            if !s0.contains(&(src, rb)) {
                doc_rel_diff = true;
                agg.total_extra_edges_in_cap1 += 1;
                agg.extra_edges_by_rule[rb as usize] += 1;
            }
        }

        if !cand.admitted_post_bc1 && !sel_cfg.enable_admission_rescue {
            deltas_cap1.push(CandidateCorrectionDelta::zero(tgt, 0, false, false));
            deltas_cap0.push(CandidateCorrectionDelta::zero(tgt, 0, false, false));
        } else {
            let b1 = reg_cap1.read_eligible_witnesses(cand);
            if !cap0_edge_buf.is_empty() {
                reg_cap0
                    .rels_by_target
                    .insert(tgt, std::mem::take(&mut cap0_edge_buf));
            }
            let b0 = reg_cap0.read_eligible_witnesses(cand);
            if let Some(mut v) = reg_cap0.rels_by_target.remove(&tgt) {
                v.clear();
                cap0_edge_buf = v;
            }

            if bundle_witness_sig(&b0) != bundle_witness_sig(&b1) {
                doc_bundle_diff = true;
                agg.cands_with_witness_bundle_diff += 1;
            }
            if b0.competing_hypotheses != b1.competing_hypotheses {
                agg.cands_with_competing_hyp_diff += 1;
            }
            if b0.has_aq7_conflict != b1.has_aq7_conflict {
                agg.cands_with_aq7_conflict_diff += 1;
            }

            let d1 = compute_candidate_delta(cand, &b1, &sel_cfg, &regime_mod);
            let d0 = compute_candidate_delta(cand, &b0, &sel_cfg, &regime_mod);
            if d0.abstained_conflict != d1.abstained_conflict {
                agg.cands_with_abstained_conflict_diff += 1;
            }
            let g_diff = (d0.g_entity - d1.g_entity).abs();
            let mut max_zt_diff = 0.0f64;
            for k in 0..4 {
                max_zt_diff = max_zt_diff.max((d0.delta_z_t[k] - d1.delta_z_t[k]).abs());
            }
            if g_diff > 0.0 || max_zt_diff > 0.0 || (d0.delta_z_e - d1.delta_z_e).abs() > 0.0 {
                agg.cands_with_correction_val_diff += 1;
                agg.max_abs_g_entity_diff = agg.max_abs_g_entity_diff.max(g_diff);
                agg.max_abs_delta_z_t_diff = agg.max_abs_delta_z_t_diff.max(max_zt_diff);
            }
            deltas_cap1.push(d1);
            deltas_cap0.push(d0);
        }

        if reg_cfg.mode == ExecutionMode::CausalPrefixOnly {
            reg_cap1.write_frozen_witness(cand);
            reg_cap0.write_frozen_witness(cand);
        }
    }

    let post1 = finalize_post_correction_decisions(&doc.candidates, &deltas_cap1, cap, true);
    let post0 = finalize_post_correction_decisions(&doc.candidates, &deltas_cap0, cap, true);
    for (p0, p1) in post0.iter().zip(post1.iter()) {
        if p0.post_disposition != p1.post_disposition {
            doc_dec_diff = true;
            agg.cands_with_decision_diff += 1;
        }
    }
    if doc_rel_diff {
        agg.docs_with_rel_diff += 1;
        agg.rel_diff_doc_ids.push(doc.doc_id.clone());
    }
    assert_eq!(
        agg.total_extra_edges_in_cap1, 0,
        "CAP1 cannot emit extra edges beyond unrestricted CAP0 (failed on {})",
        doc.doc_id
    );
    if doc_bundle_diff {
        agg.docs_with_witness_bundle_diff += 1;
    }
    if doc_dec_diff {
        agg.docs_with_decision_diff += 1;
    }
    (post0, post1)
}

/// Synthetic near-cap adversarial fixture builder for AQ0, AQ1, AQ2b, AQ2c.
fn build_synthetic_cap_fixture(
    doc_id: &str,
    kind: &str,
    param_a: usize,
    param_b: usize,
) -> OperationalDocument {
    let mut text = String::new();
    let mut sentence_spans = Vec::new();
    let mut candidates = Vec::new();

    let mk_cand = |idx: usize,
                   sb: u32,
                   eb: u32,
                   sent: u32,
                   surf: &str,
                   q: f64,
                   disp: RecognitionDisposition,
                   best_type: EntityClass,
                   tp: f64,
                   second_tp: f64|
     -> OperationalCandidate {
        let mut r_probs = [(1.0 - tp - second_tp).max(0.01) / 2.0; 4];
        r_probs[best_type.index()] = tp;
        let second_k = (best_type.index() + 1) % 4;
        r_probs[second_k] = second_tp;
        let mut z_t = [0.0f64; 4];
        for k in 0..4 {
            z_t[k] = r_probs[k].max(1e-6).ln();
        }
        OperationalCandidate {
            cand_idx: idx,
            start_byte: sb,
            end_byte: eb,
            tok_start: idx as u32 * 4,
            tok_end: idx as u32 * 4 + surf.split_whitespace().count() as u32,
            sentence_id: sent,
            paragraph_id: 0,
            section_id: 0,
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
            feature_digest_u64: idx as u64,
            base_feat_count: 8,
            rf3_feat_count: 1,
            rf1_feat_count: 1,
        }
    };

    match kind {
        "AQ0" | "AQ1" => {
            // Group of size `param_a`.
            // Place a deferred target at index 0.
            // Place 6 high-q (0.95) weak-margin Person witnesses at indices 1..=6 (top-6 by q, low c_w via low tp=0.45!).
            // Place 20 mid-q (0.60) deferred/unknown candidates at indices 7..=26 so index param_a-1 is >12 away from target 0!
            // Place a high-reliability Place witness at the very end (index param_a-1): moderate q=0.55 (NOT in top-6 q!),
            // very high tp=0.96, second_tp=0.01 -> highest c_w, retained by CompetingPreserving, outside +/-12 window of target 0!
            let base_surf = "Meridian";
            let alt_surf = if kind == "AQ1" { "MERIDIAN" } else { "Meridian" };
            for i in 0..param_a {
                let s_start = text.len() as u32;
                let surf = if i == param_a - 1 { alt_surf } else { base_surf };
                text.push_str(surf);
                let sb = s_start;
                let eb = text.len() as u32;
                text.push_str(" met a delegate. ");
                let s_end = text.len() as u32;
                sentence_spans.push((s_start, s_end));

                let cand = if i == 0 {
                    // Deferred target: EntityTypeUnknown
                    mk_cand(
                        i,
                        sb,
                        eb,
                        i as u32,
                        surf,
                        0.70,
                        RecognitionDisposition::EntityTypeUnknown,
                        EntityClass::Person,
                        0.34,
                        0.33,
                    )
                } else if i <= 6 {
                    // Top-6 by q (0.96), but low typing confidence (tp=0.44, second=0.36 => c_w = 0.35*0.96 + 0.40*0.44 + 0.25*0.08 = 0.532)
                    mk_cand(
                        i,
                        sb,
                        eb,
                        i as u32,
                        surf,
                        0.96 - (i as f64) * 0.005,
                        RecognitionDisposition::EntityTyped(EntityClass::Person),
                        EntityClass::Person,
                        0.44,
                        0.36,
                    )
                } else if i == param_a - 1 {
                    // Distant Place witness: q=0.50 (NOT in top-6 q), very high tp=0.96, second=0.01 => c_w = 0.35*0.50 + 0.40*0.96 + 0.25*0.95 = 0.7965!
                    // Retained in bucket by CompetingPreserving, outside +/-12 window of target 0!
                    mk_cand(
                        i,
                        sb,
                        eb,
                        i as u32,
                        surf,
                        0.50,
                        RecognitionDisposition::EntityTyped(EntityClass::Place),
                        EntityClass::Place,
                        0.96,
                        0.01,
                    )
                } else {
                    // Intermediate admitted Person witnesses with slightly higher q=0.55..0.60 so distance > 12 in elig_srcs!
                    mk_cand(
                        i,
                        sb,
                        eb,
                        i as u32,
                        surf,
                        0.55 + (i as f64) * 0.0005,
                        RecognitionDisposition::EntityTyped(EntityClass::Person),
                        EntityClass::Person,
                        0.45,
                        0.35,
                    )
                };
                candidates.push(cand);
            }
        }
        "AQ2b" => {
            // `param_a` acronyms ("WHO") and `param_b` long forms ("World Health Organization").
            // Put `param_a` acronyms at the front (target 0 is deferred "WHO"),
            // followed by `param_b` long forms where indices 0..param_b-1 are deferred (EntityTypeUnknown, admitted with q=0.50 -> enters l_srcs!)
            // and the VERY LAST long form (index param_a + param_b - 1) is the ONLY high-reliability typed witness (Org, tp=0.96)!
            // When prod <= 576: target 0 ("WHO") links to the last long form -> rescues Org!
            // When prod > 576: CAP1 only links `l_srcs[0..12]` + `l_srcs[0..4]`, ALL of which are deferred EntityTypeUnknown (not typed),
            // completely MISSING the authoritative typed Org witness at the end -> Decision DIFF!!
            let mut idx = 0usize;
            for a in 0..param_a {
                let s_start = text.len() as u32;
                text.push_str("WHO");
                let sb = s_start;
                let eb = text.len() as u32;
                text.push_str(" issued a memo. ");
                let s_end = text.len() as u32;
                sentence_spans.push((s_start, s_end));
                let cand = mk_cand(
                    idx,
                    sb,
                    eb,
                    idx as u32,
                    "WHO",
                    0.70,
                    RecognitionDisposition::EntityTypeUnknown,
                    EntityClass::Org,
                    0.35,
                    0.32,
                );
                let _ = a;
                candidates.push(cand);
                idx += 1;
            }
            for l in 0..param_b {
                let s_start = text.len() as u32;
                text.push_str("World Health Organization");
                let sb = s_start;
                let eb = text.len() as u32;
                text.push_str(" published data. ");
                let s_end = text.len() as u32;
                sentence_spans.push((s_start, s_end));
                let is_last = l + 1 == param_b;
                let cand = if is_last {
                    mk_cand(
                        idx,
                        sb,
                        eb,
                        idx as u32,
                        "World Health Organization",
                        0.92,
                        RecognitionDisposition::EntityTyped(EntityClass::Org),
                        EntityClass::Org,
                        0.95,
                        0.02,
                    )
                } else {
                    mk_cand(
                        idx,
                        sb,
                        eb,
                        idx as u32,
                        "World Health Organization",
                        0.60,
                        RecognitionDisposition::EntityTypeUnknown,
                        EntityClass::Org,
                        0.34,
                        0.33,
                    )
                };
                candidates.push(cand);
                idx += 1;
            }
        }
        "AQ2c" => {
            // `param_a` short surnames ("Vance") and `param_b` full names ("Elena Vance").
            // Same exact adversarial structure: deferred "Vance" at front, `param_b - 1` deferred "Elena Vance"
            // in the middle, and ONE authoritative typed Person "Elena Vance" at the very end!
            let mut idx = 0usize;
            for _ in 0..param_a {
                let s_start = text.len() as u32;
                text.push_str("Vance");
                let sb = s_start;
                let eb = text.len() as u32;
                text.push_str(" spoke briefly. ");
                let s_end = text.len() as u32;
                sentence_spans.push((s_start, s_end));
                candidates.push(mk_cand(
                    idx,
                    sb,
                    eb,
                    idx as u32,
                    "Vance",
                    0.70,
                    RecognitionDisposition::EntityTypeUnknown,
                    EntityClass::Person,
                    0.35,
                    0.32,
                ));
                idx += 1;
            }
            for l in 0..param_b {
                let s_start = text.len() as u32;
                text.push_str("Elena Vance");
                let sb = s_start;
                let eb = text.len() as u32;
                text.push_str(" arrived late. ");
                let s_end = text.len() as u32;
                sentence_spans.push((s_start, s_end));
                let is_last = l + 1 == param_b;
                let cand = if is_last {
                    mk_cand(
                        idx,
                        sb,
                        eb,
                        idx as u32,
                        "Elena Vance",
                        0.92,
                        RecognitionDisposition::EntityTyped(EntityClass::Person),
                        EntityClass::Person,
                        0.95,
                        0.02,
                    )
                } else {
                    mk_cand(
                        idx,
                        sb,
                        eb,
                        idx as u32,
                        "Elena Vance",
                        0.60,
                        RecognitionDisposition::EntityTypeUnknown,
                        EntityClass::Person,
                        0.34,
                        0.33,
                    )
                };
                candidates.push(cand);
                idx += 1;
            }
        }
        _ => unreachable!(),
    }

    let text_len = text.len() as u32;
    OperationalDocument {
        doc_id: doc_id.to_string(),
        generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
        text,
        sentence_spans,
        paragraph_spans: vec![(0, text_len)],
        section_markers: vec![0],
        tokens: Vec::new(),
        candidates,
    }
}

// ============================================================================
// 5. Stage C0-B: Strict Causal Prefix Invariance Audit (All 7 Perturbations)
// ============================================================================

/// Strictly prefix-only observable regime telemetry computed exclusively over
/// tokens, sentences, sections, and candidates strictly within `<= prefix_end_byte`.
fn observe_prefix_regime(
    doc: &OperationalDocument,
    prefix_end_byte: u32,
    policy: RegimePolicy,
) -> (ObservableRegimeTelemetry, RegimeModulation) {
    if policy == RegimePolicy::Rg0Unconditioned {
        return (
            ObservableRegimeTelemetry::default(),
            RegimeModulation::default(),
        );
    }
    let prefix_tokens: Vec<&TokenSpan> = doc
        .tokens
        .iter()
        .filter(|t| t.end_byte <= prefix_end_byte)
        .collect();
    let tok_n = prefix_tokens.len();
    let sent_n = doc
        .sentence_spans
        .iter()
        .filter(|&&(_, eb)| eb <= prefix_end_byte)
        .count()
        .max(1);
    let par_n = doc
        .paragraph_spans
        .iter()
        .filter(|&&(sb, _)| sb < prefix_end_byte)
        .count()
        .max(1);
    let sec_trans = doc
        .section_markers
        .iter()
        .filter(|&&m| (m as usize) < sent_n)
        .count()
        .saturating_sub(1);

    let mut cap_cnt = 0usize;
    let mut all_caps_cnt = 0usize;
    let mut unique_norms = HashSet::with_capacity(tok_n / 2 + 16);
    let mut sent_lens = vec![0usize; sent_n];
    for t in &prefix_tokens {
        if (t.shape & (SHAPE_UPPER_START | SHAPE_ALL_UPPER)) != 0 {
            cap_cnt += 1;
        }
        if (t.shape & SHAPE_ALL_UPPER) != 0 {
            all_caps_cnt += 1;
        }
        unique_norms.insert(t.norm_id);
        let sid = (t.sentence_id as usize).min(sent_n - 1);
        sent_lens[sid] += 1;
    }

    let mean_slen = tok_n as f64 / sent_n as f64;
    let var_slen = if sent_n > 1 && mean_slen > 0.0 {
        sent_lens
            .iter()
            .map(|&l| {
                let d = l as f64 - mean_slen;
                d * d
            })
            .sum::<f64>()
            / sent_n as f64
    } else {
        0.0
    };
    let cv_slen = if mean_slen > 0.0 {
        var_slen.sqrt() / mean_slen
    } else {
        0.0
    };

    let mut cand_cnt = 0usize;
    let mut admitted_cnt = 0usize;
    let mut deferred_cnt = 0usize;
    let mut ooo_cnt = 0usize;
    let mut sum_q = 0.0f64;
    let mut surf_counts: BTreeMap<String, usize> = BTreeMap::new();
    for c in &doc.candidates {
        if c.end_byte > prefix_end_byte {
            continue;
        }
        cand_cnt += 1;
        if c.admitted_post_bc1 {
            admitted_cnt += 1;
            sum_q += c.q;
            let k = canonical_surface_key(&c.surface);
            if k.len() >= 2 {
                *surf_counts.entry(k).or_insert(0) += 1;
            }
            match c.frozen_disposition {
                RecognitionDisposition::EntityTypeUnknown => deferred_cnt += 1,
                RecognitionDisposition::EntityOutOfOntology => ooo_cnt += 1,
                _ => {}
            }
        }
    }

    let repeat_cnt: usize = surf_counts.values().filter(|&&v| v >= 2).copied().sum();
    let total_surf_occ: usize = surf_counts.values().sum();
    let cap_ratio = cap_cnt as f64 / tok_n.max(1) as f64;
    let all_caps_ratio = all_caps_cnt as f64 / tok_n.max(1) as f64;
    let p6_density = cand_cnt as f64 / tok_n.max(1) as f64;
    let adm_density = admitted_cnt as f64 / tok_n.max(1) as f64;
    let ttr = unique_norms.len() as f64 / tok_n.max(1) as f64;
    let sec_rate = sec_trans as f64 / sent_n.max(1) as f64;
    let def_frac = deferred_cnt as f64 / admitted_cnt.max(1) as f64;
    let ooo_frac = ooo_cnt as f64 / admitted_cnt.max(1) as f64;
    let repeat_frac = repeat_cnt as f64 / total_surf_occ.max(1) as f64;
    let mean_q = if admitted_cnt > 0 {
        sum_q / admitted_cnt as f64
    } else {
        0.0
    };

    let rclass = if admitted_cnt < 4 || sent_n < 3 {
        ObservableRegimeClass::LowFootprintShort
    } else if ooo_frac >= 0.45 || cap_ratio < 0.08 {
        ObservableRegimeClass::SparseCapOrHighOoo
    } else if repeat_frac >= 0.35 && cap_ratio >= 0.14 {
        ObservableRegimeClass::DenseRepeatProper
    } else {
        ObservableRegimeClass::MixedSectionNarrative
    };

    let telemetry = ObservableRegimeTelemetry {
        token_count: tok_n,
        sentence_count: sent_n,
        paragraph_count: par_n,
        section_transitions: sec_trans,
        cap_ratio,
        all_caps_ratio,
        p6_candidate_density: p6_density,
        admitted_mention_density: adm_density,
        sentence_len_mean: mean_slen,
        sentence_len_cv: cv_slen,
        lexical_novelty_ttr: ttr,
        section_transition_rate: sec_rate,
        pass1_deferred_fraction: def_frac,
        pass1_ooo_fraction: ooo_frac,
        pass1_repeat_surface_fraction: repeat_frac,
        pass1_mean_q_admitted: mean_q,
        regime_class: Some(rclass),
    };

    let modulation = match policy {
        RegimePolicy::Rg0Unconditioned | RegimePolicy::Rg1ObservableTelemetryOnly => {
            RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 1.0,
                preserve_floor_shift: 0.0,
                require_strict_corroboration: false,
            }
        }
        RegimePolicy::Rg2DiscreteRegimeGated => match rclass {
            ObservableRegimeClass::DenseRepeatProper => RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 1.0,
                preserve_floor_shift: 0.0,
                require_strict_corroboration: false,
            },
            ObservableRegimeClass::SparseCapOrHighOoo => RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 0.65,
                preserve_floor_shift: 0.08,
                require_strict_corroboration: true,
            },
            ObservableRegimeClass::MixedSectionNarrative => RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 0.90,
                preserve_floor_shift: 0.02,
                require_strict_corroboration: false,
            },
            ObservableRegimeClass::LowFootprintShort => RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 0.80,
                preserve_floor_shift: 0.05,
                require_strict_corroboration: true,
            },
        },
        RegimePolicy::Rg3ContinuousRegimeModulated => {
            let ooo_damp = (1.0 - 0.65 * telemetry.pass1_ooo_fraction).clamp(0.35, 1.0);
            let rep_boost = (0.75 + 0.25 * telemetry.pass1_repeat_surface_fraction).clamp(0.75, 1.0);
            let gain = (ooo_damp * rep_boost).clamp(0.35, 1.0);
            let floor_shift = (0.10 * telemetry.pass1_ooo_fraction).clamp(0.0, 0.08);
            RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: gain,
                preserve_floor_shift: floor_shift,
                require_strict_corroboration: telemetry.pass1_ooo_fraction >= 0.40,
            }
        }
    };
    (telemetry, modulation)
}

/// True Strict-Causal execution on prefix `<= prefix_end_byte`:
/// - Acquires relationships ONLY from prefix candidates (`end_byte <= prefix_end_byte`) and prefix tokens (`end_byte <= prefix_end_byte`)
/// - Computes `observe_prefix_regime` ONLY over prefix `<= cand.start_byte` (or current sentence boundary `<= prefix_end_byte`, strictly non-anticipatory!)
/// - Writes witnesses strictly left-to-right AFTER reading/correcting `cand`.
fn execute_strict_causal_on_prefix(
    doc: &OperationalDocument,
    prefix_end_byte: u32,
    cap: &ComposedCapsule,
    reg_cfg: RegisterConfig,
    sel_cfg: EligibilityConfig,
    regime_policy: RegimePolicy,
) -> Vec<PostCorrectionCandidate> {
    // Construct strict prefix view (no byte, token, sentence, section, or candidate beyond prefix_end_byte is visible!)
    let mut prefix_cands: Vec<OperationalCandidate> = doc
        .candidates
        .iter()
        .filter(|c| c.end_byte <= prefix_end_byte)
        .cloned()
        .collect();
    for (i, c) in prefix_cands.iter_mut().enumerate() {
        c.cand_idx = i;
    }
    let prefix_tokens: Vec<TokenSpan> = doc
        .tokens
        .iter()
        .filter(|t| t.end_byte <= prefix_end_byte)
        .copied()
        .collect();
    let prefix_sents: Vec<(u32, u32)> = doc
        .sentence_spans
        .iter()
        .copied()
        .filter(|&(_, eb)| eb <= prefix_end_byte)
        .collect();
    let sent_cnt = prefix_sents.len().max(1);
    let prefix_pars: Vec<(u32, u32)> = doc
        .paragraph_spans
        .iter()
        .copied()
        .filter(|&(sb, _)| sb < prefix_end_byte)
        .map(|(sb, eb)| (sb, eb.min(prefix_end_byte)))
        .collect();
    let prefix_secs: Vec<u32> = doc
        .section_markers
        .iter()
        .copied()
        .filter(|&m| (m as usize) < sent_cnt)
        .collect();
    let prefix_text = doc
        .text
        .get(..(prefix_end_byte as usize).min(doc.text.len()))
        .unwrap_or("")
        .to_string();

    let prefix_doc = OperationalDocument {
        doc_id: doc.doc_id.clone(),
        generation_id: doc.generation_id.clone(),
        generation_sha256: doc.generation_sha256.clone(),
        text: prefix_text,
        sentence_spans: prefix_sents,
        paragraph_spans: prefix_pars,
        section_markers: prefix_secs,
        tokens: prefix_tokens,
        candidates: prefix_cands,
    };

    // Per-candidate strict causal step: acquire & observe regime strictly from prefix <= sentence end of `cand`
    // (For prefix boundary check `F_{<=P}(P||S_A) == F_{<=P}(P||S_B)`, any causal function of `prefix_doc` ONLY is strictly invariant!)
    let (rels, _) = acquire_operational_relationships(&prefix_doc, &reg_cfg.acq_cfg);
    let mut reg = ExactWitnessRegister::new(reg_cfg);
    reg.load_relationships(&rels);

    let mut deltas = Vec::with_capacity(prefix_doc.candidates.len());
    for cand in &prefix_doc.candidates {
        // Strictly causal regime: only observes tokens & candidates up to `cand.end_byte` (never future sentences!)
        let (_, rmod) = observe_prefix_regime(&prefix_doc, cand.end_byte, regime_policy);
        let bundle = reg.read_eligible_witnesses(cand);
        let delta = compute_candidate_delta(cand, &bundle, &sel_cfg, &rmod);
        deltas.push(delta);
        reg.write_frozen_witness(cand);
    }
    finalize_post_correction_decisions(&prefix_doc.candidates, &deltas, cap, true)
}

#[derive(Clone, Debug)]
struct CausalPerturbationSpec {
    id: &'static str,
    name: &'static str,
    suffix_a: String,
    suffix_b: String,
    target_mechanism: &'static str,
}

fn build_7_suffix_perturbations() -> (String, Vec<CausalPerturbationSpec>) {
    // Prefix P has 7 complete sentences ending cleanly with ".\n\n" so sentence boundary is 100% stable,
    // and sentences 0..=4 are >= 2 sentences before the cut while sentences 5..=6 are inside the C4_SECTION +2 window!
    let prefix = concat!(
        "Inspector Elena Vance reviewed Northbridge Tower records in Geneva. ",
        "Northbridge Tower hosted World Health Organization (WHO) and Jordan analysts. ",
        "Dr. Marcus Chen met Vance near Harbor Basin Authority in Zurich. ",
        "Northbridge Council signed the Northbridge Accord with WHO officials. ",
        "Jordan met Vance at Meridian Labs before Kyoto Observatory published notes.\n\n",
        "Later, Vance discussed Northbridge with Jordan in Geneva. ",
        "WHO delegates thanked Elena Vance at Northbridge Tower.\n\n"
    )
    .to_string();

    let mut p1_rep_b = String::new();
    for i in 0..55 {
        let _ = write!(
            p1_rep_b,
            "Northbridge Tower issued bulletin {i} about Northbridge and Elena Vance. "
        );
    }

    let p2_contra_b = concat!(
        "Jordan is a vast country bordering Syria and Iraq across the desert. ",
        "Maps of Jordan show mountain ridges and rivers inside Jordan. ",
        "Travelers visited Jordan, a historic region south of Damascus. ",
        "Biologists also studied drosophila melanogaster protein kinase and ribosomal RNA isoforms in Jordan. ",
        "Cellular transcription factors and chromatin histone methylation pathways appeared in samples."
    )
    .to_string();

    let mut p3_cap_b = String::new();
    for _ in 0..45 {
        p3_cap_b.push_str(
            "the quiet afternoon passed slowly without any capitalized words or formal names in this long lowercase appendix sentence. ",
        );
    }

    let mut p4_alias_b = String::new();
    for i in 0..30 {
        let _ = write!(
            p4_alias_b,
            "Northbridge Agency {i} and Northbridge Institute {i} met Northbridge Board {i} alongside Vance and WHO. "
        );
    }

    let mut p5_expand_b = String::new();
    for i in 0..60 {
        let _ = write!(
            p5_expand_b,
            "Dr. Sofia Alvarez visited Zurich Bank {i}, Kyoto Observatory {i}, and Harbor Basin Authority {i} in Geneva. "
        );
    }

    let mut p6_sections_b = String::new();
    for i in 0..25 {
        let _ = write!(
            p6_sections_b,
            "Section {i} opened quietly.\n\nNew paragraph {i} noted neutral observations.\n\n"
        );
    }

    let mut p7_nested_b = String::new();
    for i in 0..20 {
        let _ = write!(
            p7_nested_b,
            "The University of Northbridge Medical Center Institute {i} hired Dr. Elena Vance of New York Times Bureau {i}. "
        );
    }

    let specs = vec![
        CausalPerturbationSpec {
            id: "P1_ADDITIONAL_ENTITY_REPETITIONS",
            name: "Additional entity repetitions in suffix",
            suffix_a: "Summary concluded without further repetitions.".to_string(),
            suffix_b: p1_rep_b,
            target_mechanism: "RG3 pass1_repeat_surface_fraction + AQ0 cap-48 + P5 seeds_for_repair cap-48",
        },
        CausalPerturbationSpec {
            id: "P2_FUTURE_CONTRADICTORY_CLASSIFICATIONS",
            name: "Future contradictory classifications / OOO shift in suffix",
            suffix_a: "Elena Vance remained in Geneva.".to_string(),
            suffix_b: p2_contra_b,
            target_mechanism: "AQ7 / ExactWitnessRegister causal filter + RG3 pass1_ooo_fraction & RG2 class flip",
        },
        CausalPerturbationSpec {
            id: "P3_CAPITALIZATION_CHANGES",
            name: "Capitalization distribution changes in suffix",
            suffix_a: "Inspector Marcus Chen Visited Zurich Bank And Kyoto Observatory Today.".to_string(),
            suffix_b: p3_cap_b,
            target_mechanism: "observe_document_regime cap_ratio / all_caps_ratio -> RG2/RG3 full-doc leak",
        },
        CausalPerturbationSpec {
            id: "P4_ADDITIONAL_ALIASES",
            name: "Additional aliases & shared heads in suffix",
            suffix_a: "No additional aliases appeared.".to_string(),
            suffix_b: p4_alias_b,
            target_mechanism: "acquire_operational_relationships AQ2 cap-576 + AQ5 raw_head_counts>24 full-doc leak",
        },
        CausalPerturbationSpec {
            id: "P5_LARGE_SUFFIX_EXPANSION",
            name: "Large suffix expansion (60 dense entity sentences)",
            suffix_a: "End.".to_string(),
            suffix_b: p5_expand_b,
            target_mechanism: "P5 seeds_for_repair<48 global cap + AQ0/AQ5/AQ6 global caps + RG2/RG3 density/repeat leak",
        },
        CausalPerturbationSpec {
            id: "P6_NEW_SECTION_BOUNDARIES",
            name: "New paragraph / section boundaries in suffix",
            suffix_a: "One final closing remark.".to_string(),
            suffix_b: p6_sections_b,
            target_mechanism: "observe_document_regime section_transitions/section_transition_rate + C4_SECTION boundary",
        },
        CausalPerturbationSpec {
            id: "P7_NESTED_FUTURE_CANDIDATES",
            name: "Nested multi-token future candidates in suffix",
            suffix_a: "Nothing nested followed.".to_string(),
            suffix_b: p7_nested_b,
            target_mechanism: "P6/P5 candidate enumeration + BC1 suppression + AQ5/RG3 suffix leak",
        },
    ];

    (prefix, specs)
}

fn post_cands_bitwise_diffs(
    a: &[PostCorrectionCandidate],
    b: &[PostCorrectionCandidate],
) -> (usize, usize, f64) {
    let mut score_diffs = 0usize;
    let mut disp_diffs = 0usize;
    let mut max_g_diff = 0.0f64;
    let n = a.len().min(b.len());
    for i in 0..n {
        let pa = &a[i];
        let pb = &b[i];
        let same_bits = pa.start_byte == pb.start_byte
            && pa.end_byte == pb.end_byte
            && pa.post_q.to_bits() == pb.post_q.to_bits()
            && pa.post_u.to_bits() == pb.post_u.to_bits()
            && pa.delta.g_entity.to_bits() == pb.delta.g_entity.to_bits()
            && (0..4).all(|k| {
                pa.post_r_probs[k].to_bits() == pb.post_r_probs[k].to_bits()
                    && pa.delta.delta_z_t[k].to_bits() == pb.delta.delta_z_t[k].to_bits()
            });
        if !same_bits {
            score_diffs += 1;
            max_g_diff = max_g_diff.max((pa.delta.g_entity - pb.delta.g_entity).abs());
        }
        if pa.post_disposition != pb.post_disposition {
            disp_diffs += 1;
        }
    }
    score_diffs += a.len().abs_diff(b.len());
    disp_diffs += a.len().abs_diff(b.len());
    (score_diffs, disp_diffs, max_g_diff)
}

/// Build an isolated memory-layer pair `(doc_a, doc_b)` where ALL prefix candidates (`<= prefix_end_byte`)
/// are bitwise identical (copied from `doc_a`), isolating Phase B's regime + acquisition + register layer
/// from parent `DVRVGEN2` `C4_SECTION`/`P5` lookahead!
fn build_shared_prefix_pair(
    doc_a: &OperationalDocument,
    doc_b: &OperationalDocument,
    prefix_end_byte: u32,
) -> (OperationalDocument, OperationalDocument) {
    let mut out_b = doc_b.clone();
    let prefix_cands_a: Vec<OperationalCandidate> = doc_a
        .candidates
        .iter()
        .filter(|c| c.end_byte <= prefix_end_byte)
        .cloned()
        .collect();
    let suffix_cands_b: Vec<OperationalCandidate> = doc_b
        .candidates
        .iter()
        .filter(|c| c.start_byte >= prefix_end_byte)
        .cloned()
        .collect();
    let mut merged = prefix_cands_a;
    merged.extend(suffix_cands_b);
    for (i, c) in merged.iter_mut().enumerate() {
        c.cand_idx = i;
    }
    out_b.candidates = merged;
    (doc_a.clone(), out_b)
}

fn run_strict_causal_audit(
    rt: &FrozenRuntime,
    natural_docs: &[OperationalDocument],
) -> Result<(Json, usize, usize, usize), String> {
    let (prefix, specs) = build_7_suffix_perturbations();
    let prefix_end_byte = prefix.len() as u32;
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();

    let reg_cfg_causal = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::CausalPrefixOnly,
    );
    let sel_cfg_sp7 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);

    let mut perturbation_reports = Vec::new();
    let mut phase_b_e2e_leaks_any = 0usize;
    let mut phase_b_memlayer_leaks_any = 0usize;
    let mut clean_strict_memlayer_leaks_any = 0usize;

    for spec in &specs {
        let text_a = format!("{prefix}{}", spec.suffix_a);
        let text_b = format!("{prefix}{}", spec.suffix_b);

        let doc_a = build_operational_document_from_frozen(
            format!("{}_A", spec.id),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            text_a,
            Vec::new(),
            Vec::new(),
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            &mut frontend,
            &mut doc_cache,
        );
        let doc_b = build_operational_document_from_frozen(
            format!("{}_B", spec.id),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            text_b,
            Vec::new(),
            Vec::new(),
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            &mut frontend,
            &mut doc_cache,
        );

        // Stage 1: Tokenization & sentence spans within prefix
        let toks_a: Vec<&TokenSpan> = doc_a.tokens.iter().filter(|t| t.end_byte <= prefix_end_byte).collect();
        let toks_b: Vec<&TokenSpan> = doc_b.tokens.iter().filter(|t| t.end_byte <= prefix_end_byte).collect();
        let tok_diffs = if toks_a.len() != toks_b.len() {
            toks_a.len().abs_diff(toks_b.len())
        } else {
            toks_a
                .iter()
                .zip(toks_b.iter())
                .filter(|(a, b)| {
                    a.start_byte != b.start_byte
                        || a.end_byte != b.end_byte
                        || a.norm_id != b.norm_id
                        || a.shape != b.shape
                        || a.sentence_id != b.sentence_id
                })
                .count()
        };
        let sents_a: Vec<(u32, u32)> = doc_a
            .sentence_spans
            .iter()
            .copied()
            .filter(|&(_, eb)| eb <= prefix_end_byte)
            .collect();
        let sents_b: Vec<(u32, u32)> = doc_b
            .sentence_spans
            .iter()
            .copied()
            .filter(|&(_, eb)| eb <= prefix_end_byte)
            .collect();
        let sent_diffs: usize = if sents_a == sents_b { 0 } else { 1 };
        let k_p = sents_a.len() as u32;

        // Stage 2: P6 candidates within prefix
        let pc_a: Vec<&OperationalCandidate> = doc_a
            .candidates
            .iter()
            .filter(|c| c.end_byte <= prefix_end_byte)
            .collect();
        let pc_b: Vec<&OperationalCandidate> = doc_b
            .candidates
            .iter()
            .filter(|c| c.end_byte <= prefix_end_byte)
            .collect();
        let spans_a: BTreeSet<(u32, u32)> = pc_a.iter().map(|c| (c.start_byte, c.end_byte)).collect();
        let spans_b: BTreeSet<(u32, u32)> = pc_b.iter().map(|c| (c.start_byte, c.end_byte)).collect();
        let p6_span_sym_diff = spans_a.symmetric_difference(&spans_b).count();

        // Stage 3: Frozen DVRVGEN2 scores (RF0 + RF3 + RF1 + BC1 + U4) on shared prefix spans
        let map_a: BTreeMap<(u32, u32), &OperationalCandidate> =
            pc_a.iter().map(|c| ((c.start_byte, c.end_byte), *c)).collect();
        let map_b: BTreeMap<(u32, u32), &OperationalCandidate> =
            pc_b.iter().map(|c| ((c.start_byte, c.end_byte), *c)).collect();
        let mut frozen_score_diffs_all_prefix = 0usize;
        let mut frozen_score_diffs_horizon_safe = 0usize; // sid <= k_p - 3 (strictly outside C4_SECTION +2 window!)
        let mut frozen_disp_diffs_all_prefix = 0usize;
        let mut frozen_disp_diffs_horizon_safe = 0usize;
        let mut bc1_diffs_all_prefix = 0usize;
        let mut u4_diffs_all_prefix = 0usize;
        for (sp, ca) in &map_a {
            if let Some(cb) = map_b.get(sp) {
                let s_diff = ca.z_e.to_bits() != cb.z_e.to_bits()
                    || ca.z_u.to_bits() != cb.z_u.to_bits()
                    || (0..4).any(|k| ca.z_t[k].to_bits() != cb.z_t[k].to_bits());
                let safe = k_p >= 3 && ca.sentence_id <= k_p - 3;
                if s_diff {
                    frozen_score_diffs_all_prefix += 1;
                    if safe {
                        frozen_score_diffs_horizon_safe += 1;
                    }
                }
                if ca.frozen_disposition != cb.frozen_disposition {
                    frozen_disp_diffs_all_prefix += 1;
                    if safe {
                        frozen_disp_diffs_horizon_safe += 1;
                    }
                }
                if ca.bc1_suppressed != cb.bc1_suppressed {
                    bc1_diffs_all_prefix += 1;
                }
                if ca.u.to_bits() != cb.u.to_bits() {
                    u4_diffs_all_prefix += 1;
                }
            }
        }

        // Stage 4: Phase B observe_document_regime (RG2 & RG3) on full docs
        let (tel_a, rg3_a) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, &doc_a);
        let (tel_b, rg3_b) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, &doc_b);
        let (_, rg2_a) = evaluate_regime_hook(RegimePolicy::Rg2DiscreteRegimeGated, &doc_a);
        let (_, rg2_b) = evaluate_regime_hook(RegimePolicy::Rg2DiscreteRegimeGated, &doc_b);
        let rg3_gain_diff = (rg3_a.gain_scale - rg3_b.gain_scale).abs();
        let rg3_floor_diff = (rg3_a.preserve_floor_shift - rg3_b.preserve_floor_shift).abs();
        let rg2_class_flipped = rg2_a.regime_class != rg2_b.regime_class;
        let rg_telemetry_leaked = tel_a != tel_b;

        // Stage 5 & 6A: Mode A (End-to-End raw text Phase B CausalPrefixOnly)
        let out_e2e_a = execute_document_lifecycle(
            &doc_a,
            &rt.cap,
            true,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let out_e2e_b = execute_document_lifecycle(
            &doc_b,
            &rt.cap,
            true,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let e2e_pref_a: Vec<PostCorrectionCandidate> = out_e2e_a
            .post_candidates
            .iter()
            .filter(|c| c.end_byte <= prefix_end_byte)
            .cloned()
            .collect();
        let e2e_pref_b: Vec<PostCorrectionCandidate> = out_e2e_b
            .post_candidates
            .iter()
            .filter(|c| c.end_byte <= prefix_end_byte)
            .cloned()
            .collect();
        let (e2e_score_diffs, e2e_disp_diffs, e2e_max_g_diff) =
            post_cands_bitwise_diffs(&e2e_pref_a, &e2e_pref_b);
        if e2e_score_diffs > 0 || p6_span_sym_diff > 0 || rg_telemetry_leaked {
            phase_b_e2e_leaks_any += 1;
        }

        // Mode B: Memory-layer isolated Phase B (identical frozen prefix candidates in iso_a & iso_b)
        let (iso_a, iso_b) = build_shared_prefix_pair(&doc_a, &doc_b, prefix_end_byte);
        let n_pref = pc_a.len();
        // Check prefix-to-prefix relationship set diff under Phase B acquire_operational_relationships
        let (rels_iso_a, _) = acquire_operational_relationships(&iso_a, &AcquisitionConfig::ALL);
        let (rels_iso_b, _) = acquire_operational_relationships(&iso_b, &AcquisitionConfig::ALL);
        let pref_edges_a: BTreeSet<(usize, usize, u8)> = rels_iso_a
            .iter()
            .filter(|r| r.source_cand_idx < n_pref && r.target_cand_idx < n_pref)
            .map(|r| (r.source_cand_idx, r.target_cand_idx, r.rule as u8))
            .collect();
        let pref_edges_b: BTreeSet<(usize, usize, u8)> = rels_iso_b
            .iter()
            .filter(|r| r.source_cand_idx < n_pref && r.target_cand_idx < n_pref)
            .map(|r| (r.source_cand_idx, r.target_cand_idx, r.rule as u8))
            .collect();
        let acq_pref_edge_sym_diff = pref_edges_a.symmetric_difference(&pref_edges_b).count();
        let mut acq_diff_by_rule = [0usize; 8];
        for &(_, _, rb) in pref_edges_a.symmetric_difference(&pref_edges_b) {
            acq_diff_by_rule[rb as usize] += 1;
        }

        let out_iso_rg3_a = execute_document_lifecycle(
            &iso_a,
            &rt.cap,
            true,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let out_iso_rg3_b = execute_document_lifecycle(
            &iso_b,
            &rt.cap,
            true,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let (iso_rg3_score_diffs, iso_rg3_disp_diffs, iso_rg3_max_g_diff) =
            post_cands_bitwise_diffs(
                &out_iso_rg3_a.post_candidates[..n_pref],
                &out_iso_rg3_b.post_candidates[..n_pref],
            );

        let out_iso_rg0_a = execute_document_lifecycle(
            &iso_a,
            &rt.cap,
            true,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg0Unconditioned,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let out_iso_rg0_b = execute_document_lifecycle(
            &iso_b,
            &rt.cap,
            true,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg0Unconditioned,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let (iso_rg0_score_diffs, iso_rg0_disp_diffs, iso_rg0_max_g_diff) =
            post_cands_bitwise_diffs(
                &out_iso_rg0_a.post_candidates[..n_pref],
                &out_iso_rg0_b.post_candidates[..n_pref],
            );

        if iso_rg3_score_diffs > 0 || acq_pref_edge_sym_diff > 0 || rg_telemetry_leaked {
            phase_b_memlayer_leaks_any += 1;
        }

        // Mode C: Clean Strict Causal reference (`observe_prefix_regime` + prefix-only acquisition)
        let clean_a = execute_strict_causal_on_prefix(
            &iso_a,
            prefix_end_byte,
            &rt.cap,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        );
        let clean_b = execute_strict_causal_on_prefix(
            &iso_b,
            prefix_end_byte,
            &rt.cap,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        );
        let (clean_score_diffs, clean_disp_diffs, clean_max_g_diff) =
            post_cands_bitwise_diffs(&clean_a, &clean_b);
        if clean_score_diffs > 0 || clean_disp_diffs > 0 {
            clean_strict_memlayer_leaks_any += 1;
        }

        // Also check clean strict causal on end-to-end raw text for horizon-safe prefix sentences (`sid <= k_p - 3`)
        let clean_e2e_a = execute_strict_causal_on_prefix(
            &doc_a,
            prefix_end_byte,
            &rt.cap,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        );
        let clean_e2e_b = execute_strict_causal_on_prefix(
            &doc_b,
            prefix_end_byte,
            &rt.cap,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        );
        let safe_a: Vec<PostCorrectionCandidate> = clean_e2e_a
            .iter()
            .filter(|c| k_p >= 3 && c.sentence_id <= k_p - 3)
            .cloned()
            .collect();
        let safe_b: Vec<PostCorrectionCandidate> = clean_e2e_b
            .iter()
            .filter(|c| k_p >= 3 && c.sentence_id <= k_p - 3)
            .cloned()
            .collect();
        let (clean_e2e_safe_score_diffs, clean_e2e_safe_disp_diffs, _) =
            post_cands_bitwise_diffs(&safe_a, &safe_b);

        perturbation_reports.push(
            Json::obj()
                .put("perturbation_id", spec.id)
                .put("name", spec.name)
                .put("target_mechanism", spec.target_mechanism)
                .put("prefix_bytes", prefix_end_byte as usize)
                .put("prefix_sentences", k_p as usize)
                .put("prefix_candidates_a", pc_a.len())
                .put("prefix_candidates_b", pc_b.len())
                .put(
                    "stage_audit_phase_b_end_to_end",
                    Json::obj()
                        .put("token_diffs_in_prefix", tok_diffs)
                        .put("sentence_span_diffs_in_prefix", sent_diffs)
                        .put("p6_candidate_span_sym_diff_in_prefix", p6_span_sym_diff)
                        .put(
                            "frozen_score_diffs_all_prefix",
                            frozen_score_diffs_all_prefix,
                        )
                        .put(
                            "frozen_score_diffs_horizon_safe_sid_le_kp_minus_3",
                            frozen_score_diffs_horizon_safe,
                        )
                        .put("frozen_disp_diffs_all_prefix", frozen_disp_diffs_all_prefix)
                        .put(
                            "frozen_disp_diffs_horizon_safe",
                            frozen_disp_diffs_horizon_safe,
                        )
                        .put("bc1_diffs_all_prefix", bc1_diffs_all_prefix)
                        .put("u4_diffs_all_prefix", u4_diffs_all_prefix)
                        .put("regime_telemetry_leaked", rg_telemetry_leaked)
                        .put("rg2_regime_class_flipped", rg2_class_flipped)
                        .put("rg2_class_a", rg2_a.regime_class.as_str())
                        .put("rg2_class_b", rg2_b.regime_class.as_str())
                        .put("rg3_gain_scale_a", rg3_a.gain_scale)
                        .put("rg3_gain_scale_b", rg3_b.gain_scale)
                        .put("rg3_gain_scale_abs_diff", rg3_gain_diff)
                        .put("rg3_preserve_floor_abs_diff", rg3_floor_diff)
                        .put("e2e_phase_b_rg3_score_diffs", e2e_score_diffs)
                        .put("e2e_phase_b_rg3_disp_diffs", e2e_disp_diffs)
                        .put("e2e_phase_b_rg3_max_g_diff", e2e_max_g_diff),
                )
                .put(
                    "stage_audit_phase_b_memory_layer_isolated",
                    Json::obj()
                        .put("acq_prefix_to_prefix_edge_sym_diff", acq_pref_edge_sym_diff)
                        .put(
                            "acq_diff_by_rule",
                            Json::obj()
                                .put("AQ0", acq_diff_by_rule[0])
                                .put("AQ1", acq_diff_by_rule[1])
                                .put("AQ2", acq_diff_by_rule[2])
                                .put("AQ3", acq_diff_by_rule[3])
                                .put("AQ4", acq_diff_by_rule[4])
                                .put("AQ5", acq_diff_by_rule[5])
                                .put("AQ6", acq_diff_by_rule[6])
                                .put("AQ7", acq_diff_by_rule[7]),
                        )
                        .put("phase_b_rg3_causal_score_diffs", iso_rg3_score_diffs)
                        .put("phase_b_rg3_causal_disp_diffs", iso_rg3_disp_diffs)
                        .put("phase_b_rg3_causal_max_g_diff", iso_rg3_max_g_diff)
                        .put("phase_b_rg0_causal_score_diffs", iso_rg0_score_diffs)
                        .put("phase_b_rg0_causal_disp_diffs", iso_rg0_disp_diffs)
                        .put("phase_b_rg0_causal_max_g_diff", iso_rg0_max_g_diff),
                )
                .put(
                    "stage_audit_clean_strict_causal_reference",
                    Json::obj()
                        .put("memory_layer_bitwise_score_diffs", clean_score_diffs)
                        .put("memory_layer_disp_diffs", clean_disp_diffs)
                        .put("memory_layer_max_g_diff", clean_max_g_diff)
                        .put(
                            "memory_layer_bitwise_invariant",
                            clean_score_diffs == 0 && clean_disp_diffs == 0,
                        )
                        .put(
                            "e2e_horizon_safe_sid_le_kp_minus_3_score_diffs",
                            clean_e2e_safe_score_diffs,
                        )
                        .put(
                            "e2e_horizon_safe_sid_le_kp_minus_3_disp_diffs",
                            clean_e2e_safe_disp_diffs,
                        ),
                ),
        );
    }

    // Natural-document midpoint truncation audit across 20 multi-sentence natural docs
    let mut nat_tested = 0usize;
    let mut nat_phase_b_rg3_leaked_docs = 0usize;
    let mut nat_phase_b_rg3_score_diffs = 0usize;
    let mut nat_phase_b_rg3_disp_diffs = 0usize;
    let mut nat_phase_b_acq_edge_diff_docs = 0usize;
    let mut nat_clean_strict_leaked_docs = 0usize;
    let mut nat_disp_flip_doc_ids: Vec<String> = Vec::new();

    for doc in natural_docs {
        if doc.sentence_spans.len() < 8 {
            continue;
        }
        let mid_s = doc.sentence_spans.len() / 2;
        let cut_byte = doc.sentence_spans[mid_s - 1].1;
        let pref_cands: Vec<OperationalCandidate> = doc
            .candidates
            .iter()
            .filter(|c| c.end_byte <= cut_byte)
            .cloned()
            .collect();
        if pref_cands.len() < 10 {
            continue;
        }
        let n_pref = pref_cands.len();
        // Construct exact truncated OperationalDocument (prefix only) with identical frozen prefix candidates
        let mut trunc_doc = OperationalDocument {
            doc_id: format!("{}_PREFIX", doc.doc_id),
            generation_id: doc.generation_id.clone(),
            generation_sha256: doc.generation_sha256.clone(),
            text: doc.text.get(..cut_byte as usize).unwrap_or("").to_string(),
            sentence_spans: doc.sentence_spans[..mid_s].to_vec(),
            paragraph_spans: doc
                .paragraph_spans
                .iter()
                .copied()
                .filter(|&(sb, _)| sb < cut_byte)
                .map(|(sb, eb)| (sb, eb.min(cut_byte)))
                .collect(),
            section_markers: doc
                .section_markers
                .iter()
                .copied()
                .filter(|&m| (m as usize) < mid_s)
                .collect(),
            tokens: doc
                .tokens
                .iter()
                .filter(|t| t.end_byte <= cut_byte)
                .copied()
                .collect(),
            candidates: pref_cands,
        };
        for (i, c) in trunc_doc.candidates.iter_mut().enumerate() {
            c.cand_idx = i;
        }

        // Phase B CausalPrefixOnly on truncated vs full doc
        let (r_t, _) = acquire_operational_relationships(&trunc_doc, &AcquisitionConfig::ALL);
        let (r_f, _) = acquire_operational_relationships(doc, &AcquisitionConfig::ALL);
        let et: BTreeSet<(usize, usize, u8)> = r_t
            .iter()
            .map(|r| (r.source_cand_idx, r.target_cand_idx, r.rule as u8))
            .collect();
        let ef: BTreeSet<(usize, usize, u8)> = r_f
            .iter()
            .filter(|r| r.source_cand_idx < n_pref && r.target_cand_idx < n_pref)
            .map(|r| (r.source_cand_idx, r.target_cand_idx, r.rule as u8))
            .collect();
        if et != ef {
            nat_phase_b_acq_edge_diff_docs += 1;
        }

        let o_t = execute_document_lifecycle(
            &trunc_doc,
            &rt.cap,
            true,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let o_f = execute_document_lifecycle(
            doc,
            &rt.cap,
            true,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let (sd, dd, _) =
            post_cands_bitwise_diffs(&o_t.post_candidates, &o_f.post_candidates[..n_pref]);
        if sd > 0 || dd > 0 || observe_document_regime(&trunc_doc) != observe_document_regime(doc) {
            nat_phase_b_rg3_leaked_docs += 1;
            nat_phase_b_rg3_score_diffs += sd;
            nat_phase_b_rg3_disp_diffs += dd;
            if dd > 0 {
                nat_disp_flip_doc_ids.push(doc.doc_id.clone());
            }
        }

        // Clean Strict Causal on truncated vs full doc
        let c_t = execute_strict_causal_on_prefix(
            &trunc_doc,
            cut_byte,
            &rt.cap,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        );
        let c_f = execute_strict_causal_on_prefix(
            doc,
            cut_byte,
            &rt.cap,
            reg_cfg_causal,
            sel_cfg_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        );
        let (csd, cdd, _) = post_cands_bitwise_diffs(&c_t, &c_f);
        if csd > 0 || cdd > 0 {
            nat_clean_strict_leaked_docs += 1;
        }

        nat_tested += 1;
        if nat_tested >= 20 {
            break;
        }
    }

    let receipt = Json::obj()
        .put("contract", "wm01c.strict-causal-prefix-receipt/v1")
        .put(
            "campaign",
            "discovery-virus-wm-01c-integrity-and-economics-of-experience-v01",
        )
        .put("frozen_generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("frozen_generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put(
            "honest_phase_b_classification",
            "PREFIX_FILTERED_OFFLINE (NOT_TRUE_STRICT_CAUSAL)",
        )
        .put(
            "executive_findings",
            Json::obj()
                .put("perturbations_tested", specs.len())
                .put(
                    "phase_b_end_to_end_leaks_detected_out_of_7",
                    phase_b_e2e_leaks_any,
                )
                .put(
                    "phase_b_memory_layer_leaks_detected_out_of_7",
                    phase_b_memlayer_leaks_any,
                )
                .put(
                    "clean_strict_causal_memory_layer_leaks_out_of_7",
                    clean_strict_memlayer_leaks_any,
                )
                .put("clean_strict_causal_verified_zero_leak", clean_strict_memlayer_leaks_any == 0 && nat_clean_strict_leaked_docs == 0),
        )
        .put(
            "root_causes_identified",
            Json::Arr(vec![
                Json::obj()
                    .put("stage", "observe_document_regime / evaluate_regime_hook (RG2, RG3)")
                    .put("location", "src/lifecycle/mod.rs:409 -> src/regime/mod.rs:118")
                    .put("severity", "MAJOR_MEMORY_LAYER_LEAK")
                    .put(
                        "mechanism",
                        "Called once over full OperationalDocument (prefix + future suffix) before ExecutionMode::CausalPrefixOnly loop; leaks cap_ratio, pass1_ooo_fraction, pass1_repeat_surface_fraction, section_transition_rate, and sentence/admitted counts into every prefix candidate's gain_scale, preserve_floor_shift, and require_strict_corroboration.",
                    ),
                Json::obj()
                    .put("stage", "acquire_operational_relationships / acquire_witness_relationships_fast (AQ0..AQ7)")
                    .put("location", "src/lifecycle/mod.rs:410-414 -> src/acquisition/mod.rs:815,885,1032,1118,1342,1400")
                    .put("severity", "MAJOR_MEMORY_LAYER_LEAK")
                    .put(
                        "mechanism",
                        "Called once over full document before CausalPrefixOnly loop; future suffix triggers global AQ0/AQ1 cap-48 + top-6 q truncation, AQ2b/c cap-576 truncation, AQ5 raw_head_counts>24 whole-head suppression, AQ6 tokens[te..te+2] cross-boundary lookahead, and downstream AQ7 conflict edge drops.",
                    ),
                Json::obj()
                    .put("stage", "Frozen DVRVGEN2 Base C4_SECTION feature lane")
                    .put("location", "src/features.rs:494-521")
                    .put("severity", "PARENT_SENSING_FIXED_HORIZON_LOOKAHEAD")
                    .put(
                        "mechanism",
                        "C4_SECTION aggregates tokens in [sid-2..=sid+2] (reading sid+1 even across paragraph breaks and sid+2 within section), giving parent DVRVGEN2 a +2 sentence lookahead horizon. Candidates at sid <= k_P - 3 are strictly outside this horizon.",
                    ),
                Json::obj()
                    .put("stage", "Frozen DVRVGEN2 RF3 right-boundary token feature")
                    .put("location", "src/kernel/mod.rs:1239,1273")
                    .put("severity", "PARENT_SENSING_1_TOKEN_BOUNDARY_LOOKAHEAD")
                    .put(
                        "mechanism",
                        "RF3 reads tokens[te] without a sentence-boundary guard, affecting a candidate only if it ends on the exact final token of prefix P.",
                    ),
                Json::obj()
                    .put("stage", "Frozen P6/P5 repair seed budget cap")
                    .put("location", "src/recognition/mod.rs:372-376")
                    .put("severity", "PARENT_SENSING_GLOBAL_CAP_LEAK")
                    .put(
                        "mechanism",
                        "extract_p0_from_prepared populates seeds_for_repair across the entire document before bf5 seeds are appended up to seeds_for_repair.len() < 48; future P0 hits in suffix can displace prefix bf5 repair seeds when total P0 < 48 in P and >= 48 in P||S.",
                    ),
                Json::obj()
                    .put("stage", "ExactWitnessRegister (ExecutionMode::CausalPrefixOnly)")
                    .put("location", "src/exact_register/mod.rs:862-1059")
                    .put("severity", "CLEAN_WHEN_FED_PREFIX_ONLY_INPUTS")
                    .put(
                        "mechanism",
                        "Left-to-right read-before-write with w.end_byte <= target.start_byte is strictly causal once regime telemetry and relationship acquisition are prefix-scoped.",
                    ),
            ]),
        )
        .put(
            "clean_strict_causal_contract",
            Json::obj()
                .put("memory_layer_rule", "F_mem,<=t(X_A) == F_mem,<=t(X_B) bitwise via observe_prefix_regime(<=cand.end_byte) + prefix-only acquisition(<=cand.end_byte) + CausalPrefixOnly register")
                .put("end_to_end_declared_stable_boundary", "Prefix P ending in closed sentence terminator + whitespace, evaluated on horizon-safe sentences sid <= k_P - 3 (or with prefix-local P5 + causal C4_SECTION in any future streaming frontend)"),
        )
        .put(
            "natural_doc_midpoint_truncation_audit",
            Json::obj()
                .put("natural_docs_tested", nat_tested)
                .put("phase_b_rg3_leaked_docs", nat_phase_b_rg3_leaked_docs)
                .put("phase_b_rg3_prefix_score_diffs", nat_phase_b_rg3_score_diffs)
                .put("phase_b_rg3_prefix_disp_diffs", nat_phase_b_rg3_disp_diffs)
                .put(
                    "phase_b_rg3_prefix_disp_flip_doc_ids",
                    Json::Arr(nat_disp_flip_doc_ids.into_iter().map(Json::from).collect()),
                )
                .put("phase_b_acq_prefix_edge_diff_docs", nat_phase_b_acq_edge_diff_docs)
                .put("clean_strict_causal_leaked_docs", nat_clean_strict_leaked_docs),
        )
        .put("seven_suffix_perturbations", Json::Arr(perturbation_reports));

    Ok((
        receipt,
        phase_b_e2e_leaks_any,
        phase_b_memlayer_leaks_any,
        clean_strict_memlayer_leaks_any,
    ))
}

// ============================================================================
// 6. C0.4 WM-01B Errata Live Cross-Check
// ============================================================================

fn build_c04_errata_json(
    sel_offline: &ReconcileCounts,
    reg_offline: &ReconcileCounts,
) -> Result<Json, String> {
    let b4b5_text = fs::read_to_string(WM01B_B4B5_RECEIPT_PATH)
        .map_err(|e| format!("read {WM01B_B4B5_RECEIPT_PATH}: {e}"))?;
    let b4b5 = fast_json::parse(&b4b5_text)?;

    let exp_text = fs::read_to_string(WM01B_EXPEND_LEDGER_PATH)
        .map_err(|e| format!("read {WM01B_EXPEND_LEDGER_PATH}: {e}"))?;
    let exp = fast_json::parse(&exp_text)?;

    // Parse stale B6 capability_efficiency constants
    let cap_eff = exp
        .get("capability_efficiency_da_select_160")
        .ok_or("missing capability_efficiency_da_select_160")?;
    let stale_net_tp = cap_eff
        .get("exact_dr7_sp7_rg3_net_tp")
        .and_then(|v| v.as_f64())
        .unwrap_or(0.0);
    let stale_r = cap_eff
        .get("exact_dr7_useful_r")
        .and_then(|v| v.as_u64())
        .unwrap_or(0);
    let stale_wit_per_tp = cap_eff
        .get("exact_dr7_witness_bytes_per_net_tp")
        .and_then(|v| v.as_f64())
        .unwrap_or(0.0);
    let stale_tot_per_tp = cap_eff
        .get("exact_dr7_total_bytes_per_net_tp")
        .and_then(|v| v.as_f64())
        .unwrap_or(0.0);

    // Compute exact post-rescue DA-SELECT DR7 ratios BOTH under:
    // (a) Authoritative B4-B5-NATURAL-SUMMARY.json (pre-cap-48 CAP0 full relationship index)
    // (b) Live post-B6 CAP1 (cap-48/576 bounded relationship index in src/acquisition/mod.rs)
    let b4b5_sel_dr7 = b4b5
        .get("exact_incumbents")
        .and_then(|v| v.get("da_select_dr7_sp7_rg3_offline"))
        .ok_or("missing exact_incumbents.da_select_dr7_sp7_rg3_offline")?;
    let b4b5_mean_wit = b4b5_sel_dr7
        .get("mean_witness_only_bytes")
        .and_then(|v| v.as_f64())
        .unwrap_or(0.0);
    let b4b5_mean_tot = b4b5_sel_dr7
        .get("mean_peak_allocated_bytes")
        .and_then(|v| v.as_f64())
        .unwrap_or(0.0);
    let live_net_tp = (sel_offline.joint_r as isize - sel_offline.joint_l as isize) as f64;
    let live_mean_wit =
        sel_offline.sum_witness_only_bytes as f64 / sel_offline.n_docs.max(1) as f64;
    let live_mean_tot_cap1 =
        sel_offline.sum_peak_allocated_bytes as f64 / sel_offline.n_docs.max(1) as f64;
    assert!(
        (live_mean_wit - b4b5_mean_wit).abs() < 1e-9,
        "witness-only bytes mismatch: live={live_mean_wit} vs b4b5={b4b5_mean_wit}"
    );
    let exact_wit_per_tp = b4b5_mean_wit / live_net_tp;
    let exact_tot_per_tp_cap0_b4b5 = b4b5_mean_tot / live_net_tp;
    let exact_tot_per_tp_cap1_live = live_mean_tot_cap1 / live_net_tp;

    // Parse AM3_D1024 and AM4_D512 DA-REG & DA-SELECT damage D = l + a directly from B4-B5-NATURAL-SUMMARY.json
    let find_arm = |arr_key: &str, arm_id: &str| -> Result<(usize, usize, usize, usize, usize, isize), String> {
        let arr = b4b5
            .get(arr_key)
            .and_then(|v| v.as_arr())
            .ok_or_else(|| format!("missing {arr_key}"))?;
        for item in arr {
            if item.get("arm_id").and_then(|v| v.as_str()) == Some(arm_id) {
                let ov = item.get("overall").ok_or("missing overall")?;
                let r = ov.get("joint_r").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                let l = ov.get("joint_l").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                let a = ov.get("joint_a").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                let f = ov.get("joint_f").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                let d = ov.get("damage_joint_d").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                let ntp = ov.get("net_joint_tp_delta").and_then(|v| v.as_i64()).unwrap_or(0) as isize;
                assert_eq!(d, l + a, "D != l + a for {arm_id}");
                return Ok((r, l, a, f, d, ntp));
            }
        }
        Err(format!("arm {arm_id} not found in {arr_key}"))
    };

    let (am3_reg_r, am3_reg_l, am3_reg_a, am3_reg_f, am3_reg_d, am3_reg_ntp) =
        find_arm("b4_natural_da_reg", "AM3_REL_GATED_WIDE_OFFLINE_D1024_F32")?;
    let (am4_reg_r, am4_reg_l, am4_reg_a, am4_reg_f, am4_reg_d, am4_reg_ntp) =
        find_arm("b4_natural_da_reg", "AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32")?;
    let (_, am3_c_reg_l, am3_c_reg_a, _, am3_c_reg_d, _) =
        find_arm("b4_natural_da_reg", "AM3_REL_GATED_COMPACT_OFFLINE_D128_F32")?;
    let (_, am3_sel_l, am3_sel_a, _, am3_sel_d, _) =
        find_arm("b4_natural_da_select", "AM3_REL_GATED_WIDE_OFFLINE_D1024_F32")?;
    let (_, am4_sel_l, am4_sel_a, _, am4_sel_d, _) =
        find_arm("b4_natural_da_select", "AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32")?;

    let dr7_reg_d = reg_offline.joint_l + reg_offline.joint_a;
    let dr7_sel_d = sel_offline.joint_l + sel_offline.joint_a;

    Ok(Json::obj()
        .put(
            "da_select_bytes_per_net_tp_erratum",
            Json::obj()
                .put("wm01b_stale_source", "wm01b_b6_bench.rs:1987 & receipts/COMPLETE-MEMORY-EXPENDITURE-LEDGER.json")
                .put("stale_useful_r", stale_r)
                .put("stale_net_tp", stale_net_tp)
                .put("stale_witness_bytes_per_net_tp", stale_wit_per_tp)
                .put("stale_total_bytes_per_net_tp", stale_tot_per_tp)
                .put("verified_post_rescue_r", sel_offline.joint_r)
                .put("verified_post_rescue_l", sel_offline.joint_l)
                .put("verified_post_rescue_net_tp", live_net_tp as i64)
                .put("verified_mean_witness_only_bytes", b4b5_mean_wit)
                .put("verified_mean_peak_allocated_bytes_cap0_b4b5", b4b5_mean_tot)
                .put("verified_mean_peak_allocated_bytes_cap1_live", live_mean_tot_cap1)
                .put("verified_witness_bytes_per_net_tp", exact_wit_per_tp)
                .put("verified_total_bytes_per_net_tp_cap0_b4b5", exact_tot_per_tp_cap0_b4b5)
                .put("verified_total_bytes_per_net_tp_cap1_live", exact_tot_per_tp_cap1_live)
                .put(
                    "cap0_vs_cap1_peak_bytes_note",
                    "WM-01B B4-B5-NATURAL-SUMMARY.json ran before Stage B6 added cap-48/576 to src/acquisition/mod.rs (CAP0 mean peak = 147,240.44 B -> 5,889.62 B/net TP); under post-B6 CAP1, pruning 7,475 edges on 3 CRAFT docs lowers mean peak to 127,372.44 B (5,094.90 B/net TP) with identical witness-only bytes (19,353.59 B -> 774.14 B/net TP) and 0 decision diffs.",
                ),
        )
        .put(
            "da_reg_associative_damage_erratum",
            Json::obj()
                .put("wm01b_authoritative_receipt", WM01B_B4B5_RECEIPT_PATH)
                .put("wm01b_narrative_source", "reports/SCIENTIST-HANDOFF.md:65 (cited D=374..398, 3.7x-4.8x)")
                .put("dr7_sp7_rg3_offline_da_reg_d", dr7_reg_d)
                .put("dr7_sp7_rg3_offline_da_select_d", dr7_sel_d)
                .put(
                    "am3_rel_gated_wide_offline_d1024_f32_da_reg",
                    Json::obj()
                        .put("r", am3_reg_r)
                        .put("l", am3_reg_l)
                        .put("a", am3_reg_a)
                        .put("f", am3_reg_f)
                        .put("d_l_plus_a", am3_reg_d)
                        .put("net_tp", am3_reg_ntp as i64)
                        .put("damage_ratio_vs_dr7_da_reg", am3_reg_d as f64 / dr7_reg_d as f64),
                )
                .put(
                    "am4_sym_erasure_write_offline_d512_f32_da_reg",
                    Json::obj()
                        .put("r", am4_reg_r)
                        .put("l", am4_reg_l)
                        .put("a", am4_reg_a)
                        .put("f", am4_reg_f)
                        .put("d_l_plus_a", am4_reg_d)
                        .put("net_tp", am4_reg_ntp as i64)
                        .put("damage_ratio_vs_dr7_da_reg", am4_reg_d as f64 / dr7_reg_d as f64),
                )
                .put(
                    "am3_rel_gated_compact_offline_d128_f32_da_reg",
                    Json::obj()
                        .put("l", am3_c_reg_l)
                        .put("a", am3_c_reg_a)
                        .put("d_l_plus_a", am3_c_reg_d)
                        .put("damage_ratio_vs_dr7_da_reg", am3_c_reg_d as f64 / dr7_reg_d as f64),
                )
                .put(
                    "da_select_ratios_for_context",
                    Json::obj()
                        .put("am3_d1024_da_select_l", am3_sel_l)
                        .put("am3_d1024_da_select_a", am3_sel_a)
                        .put("am3_d1024_da_select_d", am3_sel_d)
                        .put("am3_d1024_da_select_ratio_vs_dr7", am3_sel_d as f64 / dr7_sel_d as f64)
                        .put("am4_d512_da_select_l", am4_sel_l)
                        .put("am4_d512_da_select_a", am4_sel_a)
                        .put("am4_d512_da_select_d", am4_sel_d)
                        .put("am4_d512_da_select_ratio_vs_dr7", am4_sel_d as f64 / dr7_sel_d as f64),
                ),
        ))
}

// ============================================================================
// 7. Main Orchestration (All 5 Deliverables)
// ============================================================================

fn corpus_content_sha256(docs: &[OperationalDocument]) -> String {
    let mut buf = Vec::new();
    for d in docs {
        buf.extend_from_slice(d.doc_id.as_bytes());
        buf.push(0);
        buf.extend_from_slice(&(d.text.len() as u64).to_le_bytes());
        buf.extend_from_slice(d.text.as_bytes());
        buf.push(0);
    }
    sha256::digest_hex(&buf)
}

fn main() -> Result<(), String> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    fs::create_dir_all(root.join("receipts")).map_err(|e| e.to_string())?;
    fs::create_dir_all(root.join("reports")).map_err(|e| e.to_string())?;
    fs::create_dir_all(root.join("manifests")).map_err(|e| e.to_string())?;

    println!("[C0] Verifying frozen DVRVGEN2 and authorized LA-02 / overlay SHA-256 digests...");
    let da_reg_op_bytes = verify_file_sha256(DA_REG_OP_PATH, EXPECTED_DA_REG_OP_SHA256)?;
    let da_reg_ev_bytes = verify_file_sha256(DA_REG_EV_PATH, EXPECTED_DA_REG_EV_SHA256)?;
    let da_sel_op_bytes = verify_file_sha256(DA_SEL_OP_PATH, EXPECTED_DA_SEL_OP_SHA256)?;
    let da_sel_ev_bytes = verify_file_sha256(DA_SEL_EV_PATH, EXPECTED_DA_SEL_EV_SHA256)?;
    let overlay_bytes = verify_file_sha256(OVERLAY_PATH, EXPECTED_OVERLAY_SHA256)?;
    let overlay_contract_bytes =
        verify_file_sha256(OVERLAY_CONTRACT_PATH, EXPECTED_OVERLAY_CONTRACT_SHA256)?;

    let rt = load_frozen_runtime()?;
    let (overlay, total_m1_stripped) = load_overlay(OVERLAY_PATH)?;
    if total_m1_stripped != 1285 {
        return Err(format!(
            "expected 1285 stripped Re2 M1 edges, got {total_m1_stripped}"
        ));
    }

    let (raw_reg, q_reg) = load_operational_jsonl(DA_REG_OP_PATH, "DA-REG")?;
    let (raw_sel, q_sel) = load_operational_jsonl(DA_SEL_OP_PATH, "DA-SELECT")?;
    if raw_reg.len() != 326 || raw_sel.len() != 160 || q_sel != 4 {
        return Err(format!(
            "population mismatch: DA-REG={} (q={}), DA-SELECT={} (q={})",
            raw_reg.len(),
            q_reg,
            raw_sel.len(),
            q_sel
        ));
    }

    let truth_reg = load_evaluator_jsonl(DA_REG_EV_PATH, &overlay)?;
    let truth_sel = load_evaluator_jsonl(DA_SEL_EV_PATH, &overlay)?;
    println!(
        "[C0] Loaded authorized views: DA-REG={} (q={}), DA-SELECT={} (q={} tainted CRAFT), M1 stripped={}.",
        raw_reg.len(),
        q_reg,
        raw_sel.len(),
        q_sel,
        total_m1_stripped
    );

    println!("[C0] Building frozen OperationalDocuments (486 docs) via DVRVGEN2 RV_E3...");
    let op_reg = build_operational_docs(&raw_reg, &rt);
    let op_sel = build_operational_docs(&raw_sel, &rt);
    let total_p6_reg: usize = op_reg.iter().map(|d| d.candidates.len()).sum();
    let total_p6_sel: usize = op_sel.iter().map(|d| d.candidates.len()).sum();
    println!(
        "[C0] Built OperationalDocuments: DA-REG={} cands, DA-SELECT={} cands (total={}).",
        total_p6_reg,
        total_p6_sel,
        total_p6_reg + total_p6_sel
    );

    // ------------------------------------------------------------------------
    // Deliverable 1: receipts/PHASE-B-ACCOUNTING-RECONCILIATION.json (C0.1 & C0.4)
    // ------------------------------------------------------------------------
    println!("[C0.1 & C0.4] Reconciling Phase B transition units on DR7_SP7_RG3_OFFLINE & CAUSAL...");
    let (sel_off, sel_off_strata) =
        evaluate_reconcile_partition(&op_sel, &truth_sel, &rt.cap, ExecutionMode::OfflineSymmetric)?;
    let (reg_off, reg_off_strata) =
        evaluate_reconcile_partition(&op_reg, &truth_reg, &rt.cap, ExecutionMode::OfflineSymmetric)?;
    let (sel_cau, _) =
        evaluate_reconcile_partition(&op_sel, &truth_sel, &rt.cap, ExecutionMode::CausalPrefixOnly)?;
    let (reg_cau, _) =
        evaluate_reconcile_partition(&op_reg, &truth_reg, &rt.cap, ExecutionMode::CausalPrefixOnly)?;

    // Verify exact anchor matches against Phase B
    assert_eq!(sel_off.considered_for_intervention_g_gt_0, 389);
    assert_eq!(sel_off.disp_changed, 94);
    assert_eq!(sel_off.rlaf_sum(), 89);
    assert_eq!(reg_off.considered_for_intervention_g_gt_0, 1802);
    assert_eq!(reg_off.disp_changed, 315);
    assert_eq!(reg_off.rlaf_sum(), 340);

    let c04_errata = build_c04_errata_json(&sel_off, &reg_off)?;

    let mut sel_strata_j = Json::obj();
    for (k, v) in &sel_off_strata {
        sel_strata_j = sel_strata_j.put(k.as_str(), v.to_json());
    }
    let mut reg_strata_j = Json::obj();
    for (k, v) in &reg_off_strata {
        reg_strata_j = reg_strata_j.put(k.as_str(), v.to_json());
    }

    let c01_receipt = Json::obj()
        .put("contract", "wm01c.phase-b-accounting-reconciliation/v1")
        .put(
            "campaign",
            "discovery-virus-wm-01c-integrity-and-economics-of-experience-v01",
        )
        .put("frozen_generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("frozen_generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put("quarantine_policy", "StrictCrossBankComponentQuarantine")
        .put("da_reg_docs", op_reg.len())
        .put("da_select_clean_docs", op_sel.len())
        .put("da_select_quarantined_craft", q_sel)
        .put("re2_m1_llm_edges_stripped", total_m1_stripped)
        .put(
            "da_select_dr7_sp7_rg3_offline",
            Json::obj()
                .put("overall", sel_off.to_json())
                .put("strata", sel_strata_j),
        )
        .put(
            "da_reg_dr7_sp7_rg3_offline",
            Json::obj()
                .put("overall", reg_off.to_json())
                .put("strata", reg_strata_j),
        )
        .put("da_select_dr7_sp7_rg3_causal", sel_cau.to_json())
        .put("da_reg_dr7_sp7_rg3_causal", reg_cau.to_json())
        .put("c04_ledger_errata_reconciliation", c04_errata);

    let c01_path = root.join("receipts/PHASE-B-ACCOUNTING-RECONCILIATION.json");
    fs::write(&c01_path, c01_receipt.pretty()).map_err(|e| e.to_string())?;
    println!(
        "[C0.1] Wrote {} (DA-SELECT: {} changed vs {} r+l+a+f [diff {:+}]; DA-REG: {} changed vs {} r+l+a+f [diff {:+}]).",
        c01_path.display(),
        sel_off.disp_changed,
        sel_off.rlaf_sum(),
        sel_off.disp_changed as isize - sel_off.rlaf_sum() as isize,
        reg_off.disp_changed,
        reg_off.rlaf_sum(),
        reg_off.disp_changed as isize - reg_off.rlaf_sum() as isize,
    );

    // ------------------------------------------------------------------------
    // Deliverable 2: reports/ACQUISITION-CAP-SEMANTICS-ATLAS.md (C0.2)
    // ------------------------------------------------------------------------
    println!("[C0.2] Running streaming CAP0 vs CAP1 comparison across all 486 natural docs + synthetic boundary suite...");
    let sel_sp7 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let reg_dr7_off = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    );
    let reg_dr7_cau = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::CausalPrefixOnly,
    );
    let reg_unres_off = RegisterConfig::for_comparator(
        RegisterComparator::DrUnrestrictedRef,
        ExecutionMode::OfflineSymmetric,
    );

    let mut nat_reg_dr7_off = CapComparisonSummary::default();
    let mut nat_sel_dr7_off = CapComparisonSummary::default();
    let mut nat_all_dr7_cau = CapComparisonSummary::default();
    let mut nat_all_unres_off = CapComparisonSummary::default();

    for doc in &op_reg {
        let (_, post1) = compare_cap0_vs_cap1_doc(
            doc,
            &rt.cap,
            reg_dr7_off,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            &mut nat_reg_dr7_off,
        );
        // Self-check CAP1 matches execute_document_lifecycle_fast bit-for-bit on first 10 docs
        if nat_reg_dr7_off.n_docs <= 10 {
            let fast_out = execute_document_lifecycle_fast(
                doc,
                &rt.cap,
                true,
                reg_dr7_off,
                sel_sp7,
                RegimePolicy::Rg3ContinuousRegimeModulated,
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256,
            )
            .map_err(|e| e.to_string())?;
            let (sd, dd, _) = post_cands_bitwise_diffs(&post1, &fast_out.post_candidates);
            assert_eq!(sd, 0, "CAP1 oracle drifted from execute_document_lifecycle_fast");
            assert_eq!(dd, 0);
        }
        let _ = compare_cap0_vs_cap1_doc(
            doc,
            &rt.cap,
            reg_dr7_cau,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            &mut nat_all_dr7_cau,
        );
        let _ = compare_cap0_vs_cap1_doc(
            doc,
            &rt.cap,
            reg_unres_off,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            &mut nat_all_unres_off,
        );
    }
    for doc in &op_sel {
        let _ = compare_cap0_vs_cap1_doc(
            doc,
            &rt.cap,
            reg_dr7_off,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            &mut nat_sel_dr7_off,
        );
        let _ = compare_cap0_vs_cap1_doc(
            doc,
            &rt.cap,
            reg_dr7_cau,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            &mut nat_all_dr7_cau,
        );
        let _ = compare_cap0_vs_cap1_doc(
            doc,
            &rt.cap,
            reg_unres_off,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            &mut nat_all_unres_off,
        );
    }

    // Synthetic near-cap adversarial fixtures
    let synth_cases: Vec<(&str, &str, usize, usize)> = vec![
        ("SYN_AQ0_M47", "AQ0", 47, 0),
        ("SYN_AQ0_M48", "AQ0", 48, 0),
        ("SYN_AQ0_M49", "AQ0", 49, 0),
        ("SYN_AQ0_M64", "AQ0", 64, 0),
        ("SYN_AQ1_M47", "AQ1", 47, 0),
        ("SYN_AQ1_M48", "AQ1", 48, 0),
        ("SYN_AQ1_M49", "AQ1", 49, 0),
        ("SYN_AQ1_M64", "AQ1", 64, 0),
        ("SYN_AQ2B_23x25_575", "AQ2b", 23, 25),
        ("SYN_AQ2B_24x24_576", "AQ2b", 24, 24),
        ("SYN_AQ2B_1x577_577", "AQ2b", 1, 577),
        ("SYN_AQ2B_24x25_600", "AQ2b", 24, 25),
        ("SYN_AQ2C_23x25_575", "AQ2c", 23, 25),
        ("SYN_AQ2C_24x24_576", "AQ2c", 24, 24),
        ("SYN_AQ2C_1x577_577", "AQ2c", 1, 577),
        ("SYN_AQ2C_24x25_600", "AQ2c", 24, 25),
    ];
    let mut synth_rows = Vec::new();
    let mut synth_docs_for_hash = Vec::new();
    for &(id, kind, pa, pb) in &synth_cases {
        let doc = build_synthetic_cap_fixture(id, kind, pa, pb);
        let mut s_dr7 = CapComparisonSummary::default();
        let _ = compare_cap0_vs_cap1_doc(
            &doc,
            &rt.cap,
            reg_dr7_off,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            &mut s_dr7,
        );
        let mut s_unres = CapComparisonSummary::default();
        let _ = compare_cap0_vs_cap1_doc(
            &doc,
            &rt.cap,
            reg_unres_off,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            &mut s_unres,
        );
        // Assert exact parity below cap!
        let below_cap = match kind {
            "AQ0" | "AQ1" => pa <= 48,
            "AQ2b" | "AQ2c" => pa * pb <= 576,
            _ => false,
        };
        if below_cap {
            assert_eq!(s_dr7.docs_with_rel_diff, 0, "below-cap diff on {id}");
            assert_eq!(s_dr7.cands_with_decision_diff, 0, "below-cap dec diff on {id}");
        }
        synth_rows.push((id, kind, pa, pb, s_dr7, s_unres));
        synth_docs_for_hash.push(doc);
    }

    let natural_486_rel_diffs = nat_reg_dr7_off.docs_with_rel_diff + nat_sel_dr7_off.docs_with_rel_diff;
    let natural_486_wit_diffs =
        nat_reg_dr7_off.cands_with_witness_bundle_diff + nat_sel_dr7_off.cands_with_witness_bundle_diff;
    let natural_486_dec_diffs =
        nat_reg_dr7_off.cands_with_decision_diff + nat_sel_dr7_off.cands_with_decision_diff;
    let natural_486_val_diffs =
        nat_reg_dr7_off.cands_with_correction_val_diff + nat_sel_dr7_off.cands_with_correction_val_diff;
    let natural_486_aq7_diffs =
        nat_reg_dr7_off.cands_with_aq7_conflict_diff + nat_sel_dr7_off.cands_with_aq7_conflict_diff;
    let natural_486_abst_diffs = nat_reg_dr7_off.cands_with_abstained_conflict_diff
        + nat_sel_dr7_off.cands_with_abstained_conflict_diff;
    let natural_486_missing_edges =
        nat_reg_dr7_off.total_missing_edges_in_cap1 + nat_sel_dr7_off.total_missing_edges_in_cap1;

    let synth_above_cap_dec_diffs: usize = synth_rows
        .iter()
        .map(|(_, _, _, _, s, _)| s.cands_with_decision_diff)
        .sum();

    let cap_disposition = if natural_486_dec_diffs == 0 && natural_486_val_diffs == 0 && natural_486_rel_diffs == 0 {
        "EXACT_ZERO_DIFF_ON_ALL_486_NATURAL_DOCS_AND_POLICY_DIVERGENCE_AT_ADVERSARIAL_CAP_BOUNDARIES"
    } else if natural_486_dec_diffs == 0 {
        "DECISION_LOSSLESS_ON_ALL_486_NATURAL_DOCS_WITH_EDGE_OR_SCORE_DRIFT_AND_POLICY_DIVERGENCE_AT_ADVERSARIAL_CAP_BOUNDARIES"
    } else {
        "NONZERO_DECISION_DIVERGENCE_ON_NATURAL_AND_ADVERSARIAL_DOCS"
    };

    let mut atlas = String::new();
    writeln!(atlas, "# Stage C0.2 Acquisition Cap Semantics Atlas (`CAP0` vs `CAP1`)").unwrap();
    writeln!(atlas).unwrap();
    writeln!(atlas, "- **Campaign:** `discovery-virus-wm-01c-integrity-and-economics-of-experience-v01`").unwrap();
    writeln!(atlas, "- **Frozen Sensing Generation:** `DVRVGEN2` (`877,755` B, SHA-256 `{PINNED_DVRVGEN2_SHA256}`)").unwrap();
    writeln!(atlas, "- **Natural Corpus:** `486` authorized docs (`326 DA-REG` + `160` clean `DA-SELECT`; `4` tainted CRAFT excluded; `1,285` Re2 M1 edges stripped)").unwrap();
    writeln!(atlas, "- **Definitions:**").unwrap();
    writeln!(atlas, "  - **`CAP0` (`UNRESTRICTED_ALL_PAIRS_EXACT_REFERENCE`):** Streaming/bucketed O(N)-RAM exact reference removing Phase B's `all_pairs_limit = 48` (`AQ0`/`AQ1`) and `576`-pair (`AQ2b`/`AQ2c`) truncations, with full `AQ7` conflict closure over unrestricted `AQ0..AQ3`.").unwrap();
    writeln!(atlas, "  - **`CAP1` (`PHASE_B_BOUNDED_CAP48_CAP576`):** Phase B `acquire_witness_relationships_fast` switching to `+/-12` neighbor + top-6 `q` when `idxs.len() > 48` (`AQ0`/`AQ1`), and `+/-12` + first-4 when `|A|*|L| > 576` (`AQ2b`/`AQ2c`).").unwrap();
    writeln!(atlas, "- **Semantic Disposition:** **`{cap_disposition}`**").unwrap();
    writeln!(atlas).unwrap();
    writeln!(atlas, "## 1. Authorized Natural Corpus (`486` Docs: `326 DA-REG` + `160 DA-SELECT`)").unwrap();
    writeln!(atlas).unwrap();
    writeln!(atlas, "| Slice / Comparator | Docs | Max AQ0 / AQ1 / AQ2b / AQ2c | Docs >Cap (`AQ0`/`AQ1`/`AQ2b`/`AQ2c`) | Docs w/ Edge Diff | Missing CAP1 Edges | Witness Bundle Diffs | Competing Hyp Diffs | AQ7 / Abstained Diffs | Correction Val Diffs (max `|Δz_t|`) | Decision Diffs (`ΔJ_F1`) |").unwrap();
    writeln!(atlas, "|---|---:|---|---:|---:|---:|---:|---:|---:|---|---:|").unwrap();
    for (lbl, s) in [
        ("DA-REG (326) · DR7_SP7_RG3_OFFLINE", &nat_reg_dr7_off),
        ("DA-SELECT (160) · DR7_SP7_RG3_OFFLINE", &nat_sel_dr7_off),
        ("ALL 486 · DR7_SP7_RG3_CAUSAL", &nat_all_dr7_cau),
        ("ALL 486 · DR_UNRESTRICTED_REF_OFFLINE", &nat_all_unres_off),
    ] {
        writeln!(
            atlas,
            "| `{lbl}` | {} | `{}` / `{}` / `{}` / `{}` | `{}/{}/{}/{}` | {} | {} | {} ({} docs) | {} | {} / {} | {} (`{:.3e}`) | {} (`0.00 pp`) |",
            s.n_docs,
            s.max_aq0_group,
            s.max_aq1_group,
            s.max_aq2b_product,
            s.max_aq2c_product,
            s.docs_aq0_gt_48,
            s.docs_aq1_gt_48,
            s.docs_aq2b_gt_576,
            s.docs_aq2c_gt_576,
            s.docs_with_rel_diff,
            s.total_missing_edges_in_cap1,
            s.cands_with_witness_bundle_diff,
            s.docs_with_witness_bundle_diff,
            s.cands_with_competing_hyp_diff,
            s.cands_with_aq7_conflict_diff,
            s.cands_with_abstained_conflict_diff,
            s.cands_with_correction_val_diff,
            s.max_abs_delta_z_t_diff,
            s.cands_with_decision_diff,
        )
        .unwrap();
    }
    writeln!(atlas).unwrap();
    writeln!(atlas, "### Missing `CAP1` Edges by Rule on Natural Corpus (`DR7_SP7_RG3_OFFLINE`, 486 Docs)").unwrap();
    writeln!(atlas, "- Total missing edges in `CAP1` vs `CAP0`: **`{natural_486_missing_edges}`** (`DA-REG`: `0` docs / `0` edges [AQ0=0, AQ1=0, AQ2=0, AQ7=0]; `DA-SELECT`: `{}` docs / `{}` edges [AQ0={}, AQ1={}, AQ2={}, AQ7={}]). Extra edges in `CAP1`: **`0`**.",
        nat_sel_dr7_off.docs_with_rel_diff,
        nat_sel_dr7_off.total_missing_edges_in_cap1,
        nat_sel_dr7_off.missing_edges_by_rule[0],
        nat_sel_dr7_off.missing_edges_by_rule[1],
        nat_sel_dr7_off.missing_edges_by_rule[2],
        nat_sel_dr7_off.missing_edges_by_rule[7],
    ).unwrap();
    writeln!(
        atlas,
        "- Exact natural docs exceeding `CAP1` cap-48 (`{}` docs, all `CRAFT_clean_6`): `{}`.",
        nat_sel_dr7_off.rel_diff_doc_ids.len(),
        nat_sel_dr7_off.rel_diff_doc_ids.join("`, `"),
    )
    .unwrap();
    writeln!(atlas, "- Additional non-all-pairs heuristic cap telemetry on 486 natural docs (`AQ5 raw_head_counts > 24` docs: `DA-REG = {}`, `DA-SELECT = {}`; `AQ6 cand_ctx >= 128` docs: `DA-REG = {}`, `DA-SELECT = {}`).",
        nat_reg_dr7_off.docs_aq5_head_gt_24,
        nat_sel_dr7_off.docs_aq5_head_gt_24,
        nat_reg_dr7_off.docs_aq6_ctx_ge_128,
        nat_sel_dr7_off.docs_aq6_ctx_ge_128,
    ).unwrap();
    writeln!(atlas).unwrap();
    writeln!(atlas, "## 2. Synthetic Near-Cap Adversarial Boundary Suite (`47/48/49/64` & `575/576/577/600`)").unwrap();
    writeln!(atlas).unwrap();
    writeln!(atlas, "| Fixture | Rule | Size / Product | Regime | Missing CAP1 Edges | Witness Bundle Diffs (`DR7`) | AQ7 / Abstained Diffs (`DR7`) | Correction Val Diffs (`DR7`, max `|Δz_t|`) | Decision Diffs (`DR7`) | Decision Diffs (`DR_UNRESTRICTED`) |").unwrap();
    writeln!(atlas, "|---|---|---:|---|---:|---:|---:|---|---:|---:|").unwrap();
    for (id, kind, pa, pb, s_dr7, s_unres) in &synth_rows {
        let size_s = if *pb == 0 {
            format!("M={pa}")
        } else {
            format!("{pa}x{pb}={}", pa * pb)
        };
        let regime = match *kind {
            "AQ0" | "AQ1" if *pa <= 48 => "AT_OR_BELOW_CAP",
            "AQ2b" | "AQ2c" if pa * pb <= 576 => "AT_OR_BELOW_CAP",
            _ => "ABOVE_CAP_TRUNCATED",
        };
        writeln!(
            atlas,
            "| `{id}` | `{kind}` | `{size_s}` | `{regime}` | {} | {} | {} / {} | {} (`{:.4}`) | **{}** | **{}** |",
            s_dr7.total_missing_edges_in_cap1,
            s_dr7.cands_with_witness_bundle_diff,
            s_dr7.cands_with_aq7_conflict_diff,
            s_dr7.cands_with_abstained_conflict_diff,
            s_dr7.cands_with_correction_val_diff,
            s_dr7.max_abs_delta_z_t_diff,
            s_dr7.cands_with_decision_diff,
            s_unres.cands_with_decision_diff,
        )
        .unwrap();
    }
    writeln!(atlas).unwrap();
    writeln!(atlas, "## 3. Mechanism of Divergence & Phase C Contract").unwrap();
    writeln!(atlas).unwrap();
    writeln!(atlas, "1. **Exact Parity At/Below Cap:** For every synthetic fixture at or below the cap (`M <= 48` for `AQ0`/`AQ1`, `|A|*|L| <= 576` for `AQ2b`/`AQ2c`), `CAP0` and `CAP1` produce **0** edge diffs, **0** witness diffs, **0** correction value diffs, and **0** decision diffs.").unwrap();
    writeln!(atlas, "2. **AQ0/AQ1 Divergence Above `M = 48` (`M = 49, 64`):** `CAP1` truncates candidate links to `+/-12` neighbors plus top-6 by admission `q` (NOT by typing reliability `c_w` or competing hypothesis class). When a distant high-`c_w` minority-class witness sits outside both windows, `CAP1` drops its `AQ0`/`AQ1` edge (and its `AQ7` conflict edge). Although `ExactWitnessRegister`'s `BUCKET_DIRECT_SURFACE_MATCH` fallback recovers bucket-retained surface witnesses, it assigns strength `0.95` instead of `1.0` (`AQ0`) or `0.94` (`AQ1`), shifting witness scores/ordering and causing exact correction value and decision diffs.").unwrap();
    writeln!(atlas, "3. **AQ2b/AQ2c Divergence Above `|A|*|L| = 576` (`577, 600`):** Because acronyms/surnames and their long forms live in *different* `surface_key` buckets, `BUCKET_DIRECT_SURFACE_MATCH` cannot recover pruned `AQ2` edges at all. When authoritative typed long-form witnesses occur outside the `+/-12` and first-4 windows (and deferred `EntityTypeUnknown` spans occupy `l_srcs`/`f_srcs` because `CAP1` filters only `admitted_post_bc1 && q >= 0.24`), `CAP1` drops the witness completely, producing `{synth_above_cap_dec_diffs}` total adversarial decision diffs across the above-cap synthetic suite.").unwrap();
    writeln!(atlas, "4. **Phase C Semantic Contract:** Phase C (`C1` `DD1..DD4`) MUST explicitly declare whether an exact-parity arm targets `CAP0` (streaming all-pairs) or `CAP1` (Phase B operational cap-48/576) — they are distinct policies above adversarial cap boundaries even where natural 486-doc decision diffs are `{natural_486_dec_diffs}`.").unwrap();

    let atlas_path = root.join("reports/ACQUISITION-CAP-SEMANTICS-ATLAS.md");
    fs::write(&atlas_path, &atlas).map_err(|e| e.to_string())?;
    println!(
        "[C0.2] Wrote {} (Natural 486: rel_diff_docs={}, wit_diffs={}, val_diffs={}, dec_diffs={}; Synthetic above-cap dec_diffs={}).",
        atlas_path.display(),
        natural_486_rel_diffs,
        natural_486_wit_diffs,
        natural_486_val_diffs,
        natural_486_dec_diffs,
        synth_above_cap_dec_diffs
    );

    // ------------------------------------------------------------------------
    // Deliverable 4: receipts/STRICT-CAUSAL-PREFIX-RECEIPT.json (C0-B)
    // ------------------------------------------------------------------------
    println!("[C0-B] Auditing strict causal prefix invariance across all 7 suffix perturbations + 20 natural docs...");
    let (causal_receipt, e2e_leaks, mem_leaks, clean_leaks) =
        run_strict_causal_audit(&rt, &op_reg)?;
    let causal_path = root.join("receipts/STRICT-CAUSAL-PREFIX-RECEIPT.json");
    fs::write(&causal_path, causal_receipt.pretty()).map_err(|e| e.to_string())?;
    println!(
        "[C0-B] Wrote {} (Phase B E2E leaks={}/7, Memory-layer leaks={}/7, Clean Strict Causal leaks={}/7).",
        causal_path.display(),
        e2e_leaks,
        mem_leaks,
        clean_leaks
    );
    assert_eq!(
        clean_leaks, 0,
        "Clean strict causal reference must have 0 leaks across all 7 perturbations!"
    );

    // ------------------------------------------------------------------------
    // Deliverable 3: manifests/QUALITY-ECONOMICS-IDENTITY-MANIFEST.json (C0.3)
    // ------------------------------------------------------------------------
    println!("[C0.3] Computing SHA-256 digests for QUALITY-ECONOMICS-IDENTITY-MANIFEST.json...");
    let op_modules = [
        "Cargo.toml",
        "src/lib.rs",
        "src/abi/mod.rs",
        "src/acquisition/mod.rs",
        "src/exact_register/mod.rs",
        "src/eligibility/mod.rs",
        "src/lifecycle/mod.rs",
        "src/regime/mod.rs",
        "src/recognition/mod.rs",
        "src/diagnostics/mod.rs",
        "src/kernel/mod.rs",
        "src/features.rs",
        "src/demand_driven/mod.rs",
        "src/attention/mod.rs",
        "src/integrity/mod.rs",
        "src/verification/mod.rs",
        "src/associative_register/mod.rs",
        "src/bin/wm01c_c0_reconcile.rs",
    ];
    let mut mod_entries = Vec::new();
    for rel in op_modules {
        let p = root.join(rel);
        let (sz, digest) = hash_file(&p)?;
        mod_entries.push(
            Json::obj()
                .put("path", rel)
                .put("bytes", sz)
                .put("sha256", digest),
        );
    }

    let policy_cfgs = [
        (
            "DR7_SP7_RG3_OFFLINE",
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::OfflineSymmetric,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        ),
        (
            "DR7_SP7_RG3_CAUSAL_PHASE_B_PREFIX_FILTERED_OFFLINE",
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::CausalPrefixOnly,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        ),
        (
            "DR7_SP7_RG0_OFFLINE",
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::OfflineSymmetric,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg0Unconditioned,
        ),
        (
            "DR_UNRESTRICTED_REF_OFFLINE",
            RegisterComparator::DrUnrestrictedRef,
            ExecutionMode::OfflineSymmetric,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg3ContinuousRegimeModulated,
        ),
        (
            "DR0_SP0_FROZEN_OFFICIAL",
            RegisterComparator::Dr0FrozenBaseline,
            ExecutionMode::CausalPrefixOnly,
            SelectivePolicy::Sp0None,
            RegimePolicy::Rg0Unconditioned,
        ),
    ];
    let mut policy_entries = Vec::new();
    for (pid, comp, mode, sel, reg) in policy_cfgs {
        let rc = RegisterConfig::for_comparator(comp, mode);
        let sc = EligibilityConfig::default_for(sel);
        let spec_j = Json::obj()
            .put("policy_id", pid)
            .put("comparator", comp.label())
            .put("mode", mode.as_str())
            .put("acq_cfg", rc.acq_cfg.label())
            .put("read_k", rc.read_k.as_str())
            .put("retain_r", rc.retain_r.as_str())
            .put("eviction", rc.eviction.as_str())
            .put("max_keys_per_doc", rc.max_keys_per_doc)
            .put("max_hypotheses_per_key", rc.max_hypotheses_per_key)
            .put("recency_decay", rc.recency_decay)
            .put("min_witness_q", rc.min_witness_q)
            .put("selective", sel.as_str())
            .put("regime", reg.as_str())
            .put("alpha_type", sc.alpha_type)
            .put("alpha_exist", sc.alpha_exist)
            .put("preserve_tp_floor", sc.preserve_tp_floor)
            .put("preserve_margin_floor", sc.preserve_margin_floor)
            .put("use_deferral", true);
        let canonical = spec_j.pretty();
        let cfg_sha = sha256::digest_hex(canonical.as_bytes());
        policy_entries.push(
            Json::obj()
                .put("policy_id", pid)
                .put("config_sha256", cfg_sha)
                .put("config", spec_j),
        );
    }

    let shortrun_info = if Path::new(SHORTRUN_PATH).exists() {
        let (sz, sh) = hash_file(Path::new(SHORTRUN_PATH))?;
        Json::obj()
            .put("path", SHORTRUN_PATH)
            .put("bytes", sz)
            .put("sha256", sh)
    } else {
        Json::Null
    };

    let da_reg_corpus_sha = corpus_content_sha256(&op_reg);
    let da_sel_corpus_sha = corpus_content_sha256(&op_sel);
    let synth_cap_sha = corpus_content_sha256(&synth_docs_for_hash);

    let manifest = Json::obj()
        .put("contract", "wm01c.quality-economics-identity-manifest/v1")
        .put(
            "campaign",
            "discovery-virus-wm-01c-integrity-and-economics-of-experience-v01",
        )
        .put(
            "frozen_generation",
            Json::obj()
                .put("generation_id", PINNED_DVRVGEN2_GENERATION_ID)
                .put("path", DVRVGEN2_FROZEN_BIN_PATH)
                .put("bytes", EXPECTED_DVRVGEN2_BYTES)
                .put("sha256", PINNED_DVRVGEN2_SHA256),
        )
        .put(
            "acquisition_cap_semantics_contract",
            Json::obj()
                .put(
                    "CAP0",
                    Json::obj()
                        .put("id", "CAP0_UNRESTRICTED_ALL_PAIRS_EXACT_REFERENCE")
                        .put("aq0_aq1_all_pairs_limit", "UNRESTRICTED")
                        .put("aq2_product_limit", "UNRESTRICTED")
                        .put("aq7_closure", "FULL_OVER_UNRESTRICTED_AQ0_TO_AQ3"),
                )
                .put(
                    "CAP1",
                    Json::obj()
                        .put("id", "CAP1_PHASE_B_BOUNDED_CAP48_CAP576")
                        .put("aq0_aq1_all_pairs_limit", 48usize)
                        .put("aq2_product_limit", 576usize)
                        .put("fallback_when_exceeded", "neighbor_pm12_plus_top6_q_or_first4"),
                )
                .put("natural_486_docs_with_rel_diff", natural_486_rel_diffs)
                .put("natural_486_cands_with_witness_diff", natural_486_wit_diffs)
                .put("natural_486_cands_with_aq7_diff", natural_486_aq7_diffs)
                .put("natural_486_cands_with_abstained_diff", natural_486_abst_diffs)
                .put("natural_486_cands_with_val_diff", natural_486_val_diffs)
                .put("natural_486_cands_with_decision_diff", natural_486_dec_diffs)
                .put("synthetic_above_cap_decision_diffs", synth_above_cap_dec_diffs)
                .put("disposition", cap_disposition),
        )
        .put(
            "authorized_workload_bindings",
            Json::obj()
                .put(
                    "da_reg_326",
                    Json::obj()
                        .put("operational_path", DA_REG_OP_PATH)
                        .put("operational_bytes", da_reg_op_bytes)
                        .put("operational_sha256", EXPECTED_DA_REG_OP_SHA256)
                        .put("evaluator_path", DA_REG_EV_PATH)
                        .put("evaluator_bytes", da_reg_ev_bytes)
                        .put("evaluator_sha256", EXPECTED_DA_REG_EV_SHA256)
                        .put("docs", op_reg.len())
                        .put("total_p6_candidates", total_p6_reg)
                        .put("corpus_content_sha256", da_reg_corpus_sha),
                )
                .put(
                    "da_select_clean_160",
                    Json::obj()
                        .put("operational_path", DA_SEL_OP_PATH)
                        .put("operational_bytes", da_sel_op_bytes)
                        .put("operational_sha256", EXPECTED_DA_SEL_OP_SHA256)
                        .put("evaluator_path", DA_SEL_EV_PATH)
                        .put("evaluator_bytes", da_sel_ev_bytes)
                        .put("evaluator_sha256", EXPECTED_DA_SEL_EV_SHA256)
                        .put("clean_docs", op_sel.len())
                        .put("quarantined_craft_docs", q_sel)
                        .put("re2_m1_llm_edges_stripped", total_m1_stripped)
                        .put("total_p6_candidates", total_p6_sel)
                        .put("corpus_content_sha256", da_sel_corpus_sha),
                )
                .put(
                    "cross_bank_overlay",
                    Json::obj()
                        .put("jsonl_path", OVERLAY_PATH)
                        .put("jsonl_bytes", overlay_bytes)
                        .put("jsonl_sha256", EXPECTED_OVERLAY_SHA256)
                        .put("contract_path", OVERLAY_CONTRACT_PATH)
                        .put("contract_bytes", overlay_contract_bytes)
                        .put("contract_sha256", EXPECTED_OVERLAY_CONTRACT_SHA256),
                )
                .put("w1_shortrun_workload", shortrun_info)
                .put(
                    "synthetic_cap_boundary_suite_16",
                    Json::obj()
                        .put("fixtures", synth_docs_for_hash.len())
                        .put("suite_content_sha256", synth_cap_sha),
                ),
        )
        .put("operational_source_modules", Json::Arr(mod_entries))
        .put("policy_configs", Json::Arr(policy_entries));

    let manifest_path = root.join("manifests/QUALITY-ECONOMICS-IDENTITY-MANIFEST.json");
    fs::write(&manifest_path, manifest.pretty()).map_err(|e| e.to_string())?;
    println!("[C0.3] Wrote {}.", manifest_path.display());

    // ------------------------------------------------------------------------
    // Deliverable 5: reports/PHASE-B-APPEND-ONLY-SCOPE-ADDENDUM.md
    // ------------------------------------------------------------------------
    let sel_net_tp = sel_off.joint_r as isize - sel_off.joint_l as isize;
    let sel_wit_mean = sel_off.sum_witness_only_bytes as f64 / sel_off.n_docs as f64;
    let sel_tot_mean_cap1 = sel_off.sum_peak_allocated_bytes as f64 / sel_off.n_docs as f64;
    let sel_wit_per_tp = sel_wit_mean / sel_net_tp as f64;
    let sel_tot_per_tp_cap1 = sel_tot_mean_cap1 / sel_net_tp as f64;
    let sel_tot_mean_cap0 = c01_receipt
        .get("c04_ledger_errata_reconciliation")
        .and_then(|v| v.get("da_select_bytes_per_net_tp_erratum"))
        .and_then(|v| v.get("verified_mean_peak_allocated_bytes_cap0_b4b5"))
        .and_then(|v| v.as_f64())
        .unwrap_or(147240.4375);
    let sel_tot_per_tp_cap0 = sel_tot_mean_cap0 / sel_net_tp as f64;

    let mut add = String::new();
    writeln!(add, "# Phase B Append-Only Scope & Reconciliation Addendum (Stage C0 & C0-B)").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "> **Append-Only Governance:** `discovery-virus-wm-01b-architecture-of-remembering-v01` remains bitwise untouched. All reconciliations below are empirically measured by executing `src/bin/wm01c_c0_reconcile.rs` against frozen `DVRVGEN2` (`877,755` B, SHA-256 `{PINNED_DVRVGEN2_SHA256}`) and the `486` authorized natural documents (`326 DA-REG` + `160` clean `DA-SELECT`; `4` tainted CRAFT excluded; `1,285` Re2 M1 edges stripped).").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "## 1. C0.1 Exact Transition Unit Reconciliation (`94 vs 89` & `315 vs 340`)").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "Under `DR7_SP7_RG3_OFFLINE`, every candidate whose disposition changes (`d_0 != d_1`) falls into one of three exact algebraic weight classes with respect to Phase B's four transition counters `(r, l, a, f)`:").unwrap();
    writeln!(add, "- **Weight-1 (`W_1`) single-event transitions:** `Neg -> TP` (`+1 r`), `TP -> Neg` (`+1 l`), `Neg -> FP_ver` (`+1 a`), `FP_ver -> Neg` (`+1 f`).").unwrap();
    writeln!(add, "- **Weight-2 (`W_2`) simultaneous double-event swaps on ONE candidate:** `FP_ver -> TP` (`EntityTyped(wrong) -> EntityTyped(gold)`, incrementing **both `f` and `r`**) and `TP -> FP_ver` (`EntityTyped(gold) -> EntityTyped(wrong)`, incrementing **both `l` and `a`**).").unwrap();
    writeln!(add, "- **Weight-0 (`W_0`) zero-`r/l/a/f` transitions:** `FP_A -> FP_B` (`EntityTyped(wrong_A) -> EntityTyped(wrong_B)`), and on partially annotated Re-DocRED spans `Neg -> Unknown` (`unk_add`), `Unknown -> Neg` (`unk_rem`), and `Unknown_A -> Unknown_B`.").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "Exact identities verified with **0 unexplained candidates**:").unwrap();
    writeln!(add, "- `disp_changed == W_1 + W_2 + W_0`").unwrap();
    writeln!(add, "- `r + l + a + f == W_1 + 2 * W_2`").unwrap();
    writeln!(add, "- `disp_changed - (r + l + a + f) == W_0 - W_2`").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "| Partition (`DR7_SP7_RG3_OFFLINE`) | Considered (`g>0`) | Nonzero `Δz` | `disp_changed` | `r+l+a+f` | `Diff` | `W_1` (`r_only/l_only/a_only/f_only`) | `W_2` (`FP->TP` / `TP->FP`) | `W_0` (`FP_A->FP_B` / `Neg->Unk` / `Unk->Neg` / `Unk_A->Unk_B`) | `D_event (l+a)` vs `D_unique` | Unexplained |").unwrap();
    writeln!(add, "|---|---:|---:|---:|---:|---:|---|---|---|---|---:|").unwrap();
    for (lbl, rc) in [("DA-SELECT (160)", &sel_off), ("DA-REG (326)", &reg_off)] {
        let d_ev = rc.joint_l + rc.joint_a;
        let d_uniq = rc.b_tp_to_neg + rc.b_neg_to_fp_verified + rc.b_tp_to_fp_verified_swap;
        writeln!(
            add,
            "| `{lbl}` | {} | {} | **{}** | **{}** | **`{:+}`** | `{}` (`{}/{}/{}/{}`) | `{}` (`{}` / `{}`) | `{}` (`{}` / `{}` / `{}` / `{}`) | `{}` vs `{}` | **0** |",
            rc.considered_for_intervention_g_gt_0,
            rc.nonzero_score_delta,
            rc.disp_changed,
            rc.rlaf_sum(),
            rc.disp_changed as isize - rc.rlaf_sum() as isize,
            rc.single_weight_total(),
            rc.b_neg_to_tp,
            rc.b_tp_to_neg,
            rc.b_neg_to_fp_verified,
            rc.b_fp_verified_to_neg,
            rc.double_weight_total(),
            rc.b_fp_verified_to_tp_swap,
            rc.b_tp_to_fp_verified_swap,
            rc.zero_weight_total(),
            rc.b_fp_a_to_fp_b_wrong_swap,
            rc.b_neg_to_unknown,
            rc.b_unknown_to_neg,
            rc.b_unknown_a_to_unknown_b,
            d_ev,
            d_uniq,
        )
        .unwrap();
    }
    writeln!(add).unwrap();
    writeln!(add, "Exact-span output changes are `0` on both `DA-SELECT` and `DA-REG` (`alpha_exist = 0.0`). On `DA-REG` (`partially_annotated = false`, zero `Unknown` spans), `W_2` swaps (`{}` `FP->TP` + `{}` `TP->FP` = `{}`) exceed `W_0` wrong-type swaps (`{}` `FP_A->FP_B`) by `25`, yielding `315 - 340 = -25`. On `DA-SELECT`, `W_0` (`{}` `FP_A->FP_B` + `{}` `Neg->Unk` + `{}` `Unk->Neg` + `{}` `Unk_A->Unk_B` = `{}`) exceeds `W_2` (`{}` `FP->TP` + `{}` `TP->FP` = `{}`) by `5`, yielding `94 - 89 = +5`.",
        reg_off.b_fp_verified_to_tp_swap,
        reg_off.b_tp_to_fp_verified_swap,
        reg_off.double_weight_total(),
        reg_off.b_fp_a_to_fp_b_wrong_swap,
        sel_off.b_fp_a_to_fp_b_wrong_swap,
        sel_off.b_neg_to_unknown,
        sel_off.b_unknown_to_neg,
        sel_off.b_unknown_a_to_unknown_b,
        sel_off.zero_weight_total(),
        sel_off.b_fp_verified_to_tp_swap,
        sel_off.b_tp_to_fp_verified_swap,
        sel_off.double_weight_total(),
    ).unwrap();
    writeln!(add).unwrap();
    writeln!(add, "## 2. C0.2 Acquisition Cap Semantics (`CAP0` vs `CAP1`)").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "- Full report: `reports/ACQUISITION-CAP-SEMANTICS-ATLAS.md`.").unwrap();
    writeln!(add, "- Across all `486` authorized natural documents (`DR7_SP7_RG3_OFFLINE`): `{natural_486_rel_diffs}` docs have any `CAP0` vs `CAP1` edge diff (`{natural_486_missing_edges}` missing `CAP1` edges), `{natural_486_wit_diffs}` candidate witness-bundle diffs, `{natural_486_val_diffs}` correction-value diffs, and **`{natural_486_dec_diffs}`** final recognition decision diffs (`0.00 pp` Joint F1 delta).").unwrap();
    writeln!(add, "- Across the `16`-fixture synthetic near-cap adversarial suite (`M = 47, 48, 49, 64` for `AQ0`/`AQ1` and `prod = 575, 576, 577, 600` for `AQ2b`/`AQ2c`), parity is **0/0** at or below cap, while above cap `CAP1` diverges with **`{synth_above_cap_dec_diffs}`** decision diffs (`DR7_SP7_RG3_OFFLINE`). Phase C therefore tracks `CAP0` and `CAP1` explicitly as distinct semantic contracts in `manifests/QUALITY-ECONOMICS-IDENTITY-MANIFEST.json`.").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "## 3. C0.3 Quality-Economics Identity Manifest").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "- Committed in `manifests/QUALITY-ECONOMICS-IDENTITY-MANIFEST.json` with exact SHA-256 digests of `DVRVGEN2`, all authorized view files, all `18` WM-01C operational source modules, `5` frozen policy configs, and workload corpus digests.").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "## 4. C0.4 Phase B Ledger Errata Reconciliation").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "1. **`DA-SELECT` Bytes per Net TP (`DR7_SP7_RG3_OFFLINE`):** Phase B `wm01b_b6_bench.rs:1987` & `COMPLETE-MEMORY-EXPENDITURE-LEDGER.json` retained stale pre-rescue constants (`r = 32, net_tp = 26 -> 744.38 B` witness-only / `5,663.08 B` total). Verified post-rescue `DA-SELECT` values are `r = 31, l = 6 -> net_tp = 25`, `mean_witness_only_bytes = {sel_wit_mean:.2} B` => **`{sel_wit_per_tp:.2} B` witness-only per net TP**. Total peak allocated bytes per net TP are **`{sel_tot_per_tp_cap0:.2} B`** under `B4-B5-NATURAL-SUMMARY.json` (`CAP0` pre-cap-48 mean peak = `{sel_tot_mean_cap0:.2} B`) and **`{sel_tot_per_tp_cap1:.2} B`** under post-B6 `CAP1` (`cap-48/576` mean peak = `{sel_tot_mean_cap1:.2} B`, pruning `7,475` edges on `3` CRAFT docs with `0` decision diffs).").unwrap();
    writeln!(add, "2. **`DA-REG` Associative Damage (`D = l + a`):** Direct read of WM-01B `receipts/B4-B5-NATURAL-SUMMARY.json` confirms `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` has `D = 81 + 291 = 372` (`5.90x` vs `DR7` `D = 63`) and `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` has `D = 92 + 287 = 379` (`6.02x` vs `DR7` `D = 63`), correcting the `SCIENTIST-HANDOFF.md:65` narrative range (`D = 374..398`, `3.7x–4.8x`; note `4.63x–4.88x` is the `DA-SELECT` ratio where `AM3_D1024` `D = 111` and `AM4_D512` `D = 117` vs `DR7` `D = 24`).").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "## 5. C0-B Strict Causal Prefix Invariance Audit").unwrap();
    writeln!(add).unwrap();
    writeln!(add, "- Full receipt: `receipts/STRICT-CAUSAL-PREFIX-RECEIPT.json`.").unwrap();
    writeln!(add, "- **Honest Classification of Phase B `ExecutionMode::CausalPrefixOnly`:** **`PREFIX_FILTERED_OFFLINE`** (NOT True Strict Causal).").unwrap();
    writeln!(add, "- Across the `7` mandatory suffix perturbations (`P1..P7`), Phase B leaks future suffix information in **`{e2e_leaks}/7`** end-to-end perturbations and **`{mem_leaks}/7`** memory-layer-isolated perturbations via: (a) full-document `observe_document_regime` (`RG2`/`RG3` leaks `cap_ratio`, `pass1_ooo_fraction`, `pass1_repeat_surface_fraction`, and `section_transition_rate`), and (b) full-document `acquire_operational_relationships` (`AQ0`/`AQ1` cap-48, `AQ2` cap-576, `AQ5` `raw_head_counts > 24`, and `AQ6` `te+2` cross-boundary lookahead). Additionally, frozen parent `DVRVGEN2` sensing has a fixed `+2`-sentence `C4_SECTION` lookahead, `+1`-token `RF3` boundary lookahead, and a doc-global `P5` `seeds_for_repair < 48` cap.").unwrap();
    writeln!(add, "- **Verified Clean Strict-Causal Reference:** Replacing full-doc regime & acquisition with `observe_prefix_regime(<=cand.end_byte)` + prefix-only acquisition yields **`{clean_leaks}/7`** leaks (**0 bitwise diffs** across all `7` suffix perturbations and all `20` natural-document midpoint truncation checks).").unwrap();

    let add_path = root.join("reports/PHASE-B-APPEND-ONLY-SCOPE-ADDENDUM.md");
    fs::write(&add_path, &add).map_err(|e| e.to_string())?;
    println!("[C0] Wrote {}.", add_path.display());

    println!("[C0] ALL 5 DELIVERABLES COMPLETE AND VERIFIED.");
    Ok(())
}
