//! Partition Loader, Strict Component Quarantine, Supervision Masks, and Evaluator (`DV-WM-01D`).
//!
//! Enforces:
//! - Hard path block against `*da_fresh*`, `*eval_fresh*`, `*atlas_q*`, `*scier*`, `*parquet`.
//! - Strict cross-bank connected-component quarantine (`16` DA-ACQ + `1` DA-CAL + `4` DA-SELECT + `14` + `GUM_court_mental`).
//! - Exact supervision masks (`M_entity`, `M_type`, `M_identity`, `M_boundary`, `M_discourse`), stripping `M1_LLM_ASSISTED`.
//! - Exact Phase C `DocTransitionCounts`, `AggregateMetrics`, `grouped_component_bootstrap`, and `CRAFT`/`Re-DocRED` stratification.

use std::collections::{BTreeMap, BTreeSet};
use std::fs::File;
use std::io::{BufRead, BufReader};

use crate::consumers::{
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use crate::acquisition::{OperationalCandidate, OperationalDocument};
use crate::corpus_synth::EntityClass;
use crate::demand_driven::CompactPostDecision;
use crate::eligibility::PostCorrectionCandidate;
use crate::json::Json;
use crate::kernel::SharedDocBaseUnaryCache;
use crate::kernel_m2::RecognitionDisposition;
use crate::lifecycle::{
    build_operational_document_from_frozen, PINNED_DVRVGEN2_GENERATION_ID,
    PINNED_DVRVGEN2_SHA256,
};
use crate::recognition::ExactFrontendWorkspace;
use crate::abi::PortableRendezvousGenV2;
use crate::frontier_and_eval::RidgeSystem;
use crate::DVRVGEN2_FROZEN_BIN_PATH;
use crate::kernel::KernelTables;
use crate::corpus_synth::{generate_population, SeedBudget};
use crate::head_abi::{ComposedCapsule, HeadSpecificUniverse};

pub const LA02_VIEWS_DIR: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1";
pub const DA_ACQ_OP_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_acq_operational.jsonl";
pub const DA_ACQ_SUP_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_acq_supervised.jsonl";
pub const DA_CAL_OP_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_cal_operational.jsonl";
pub const DA_CAL_SUP_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_cal_supervised.jsonl";
pub const DA_REG_OP_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_reg_operational.jsonl";
pub const DA_REG_EV_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_reg_evaluator.jsonl";
pub const DA_SEL_OP_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl";
pub const DA_SEL_EV_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_select_evaluator.jsonl";
pub const OVERLAY_PATH: &str =
    r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";
pub const WM01D_ROOT: &str =
    r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01";
pub const WM01DR_ROOT: &str =
    r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-r-integrity-and-economy-of-learned-competence-v01";

/// 16 `DA-ACQ` documents quarantined by strict cross-bank connected-component closure.
pub const QUARANTINED_DA_ACQ_16: [&str; 16] = [
    "atlas:document:craft-v5:12546709",
    "atlas:document:craft-v5:14737183",
    "atlas:document:craft-v5:15314655",
    "atlas:document:craft-v5:15320950",
    "atlas:document:craft-v5:15492776",
    "atlas:document:craft-v5:15760270",
    "atlas:document:craft-v5:15917436",
    "atlas:document:craft-v5:16628246",
    "atlas:document:craft-v5:17069463",
    "atlas:document:craft-v5:17083276",
    "atlas:document:craft-v5:17447844",
    "atlas:document:craft-v5:17608565",
    "atlas:document:re-docred:train_revised:0659_Wigram_baronets",
    "atlas:document:re-docred:train_revised:1179_Exile_Casualty",
    "atlas:document:re-docred:train_revised:1897_Synn_ve_Svab",
    "atlas:document:re-docred:train_revised:2483_Groat_Road",
];

/// 1 `DA-CAL` document quarantined by strict cross-bank connected-component closure.
pub const QUARANTINED_DA_CAL_1: [&str; 1] = ["atlas:document:craft-v5:15328533"];

pub fn verify_path_allowed(path: &str) {
    let low = path.to_ascii_lowercase();
    assert!(
        !low.contains("da_fresh")
            && !low.contains("eval_fresh")
            && !low.contains("ag_natural_fresh")
            && !low.contains("atlas_q")
            && !low.contains("atlas-q")
            && !low.contains("scier")
            && !low.ends_with(".parquet"),
        "FIREWALL_BLOCKED_PATH: {path}"
    );
}

pub fn is_quarantined_doc(doc_id: &str) -> bool {
    doc_id == GUM_COURT_MENTAL_EXCLUDED
        || DV2_COMP_FRESH_TAINTED_DA_SELECT_4.contains(&doc_id)
        || LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.contains(&doc_id)
        || QUARANTINED_DA_ACQ_16.contains(&doc_id)
        || QUARANTINED_DA_CAL_1.contains(&doc_id)
}

pub mod fast_json {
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
                *pos += 4;
                Ok(Json::Null)
            }
            b't' => {
                *pos += 4;
                Ok(Json::Bool(true))
            }
            b'f' => {
                *pos += 5;
                Ok(Json::Bool(false))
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
                let esc = *bytes.get(*pos).ok_or("eof esc")?;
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
                        let hex = text.get(*pos..*pos + 4).ok_or("short u")?;
                        let code = u32::from_str_radix(hex, 16).map_err(|e| e.to_string())?;
                        *pos += 4;
                        if (0xD800..=0xDBFF).contains(&code)
                            && bytes.get(*pos..*pos + 2) == Some(b"\\u")
                        {
                            let hex2 = text.get(*pos + 2..*pos + 6).ok_or("short sur")?;
                            let code2 =
                                u32::from_str_radix(hex2, 16).map_err(|e| e.to_string())?;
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
                    other => return Err(format!("bad esc {other}")),
                }
                chunk_start = *pos;
            } else {
                *pos += 1;
            }
        }
        Err("unterminated str".into())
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
        s.parse::<u64>().map(Json::UInt).map_err(|e| e.to_string())
    }
}

pub struct FrozenRuntime {
    pub cap: ComposedCapsule,
    pub univ: HeadSpecificUniverse,
    pub sys: RidgeSystem,
    pub tables_e3: KernelTables,
}

pub fn load_frozen_runtime() -> Result<FrozenRuntime, String> {
    let bytes = std::fs::read(DVRVGEN2_FROZEN_BIN_PATH)
        .map_err(|e| format!("read DVRVGEN2: {e}"))?;
    let gen = PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes).map_err(|e| e.to_string())?;
    let (univ, cap) = gen.to_dv7_universe_and_capsule();
    let pop = generate_population(101);
    let sys = RidgeSystem::build(&pop, SeedBudget::S32);
    let tables_e3 = KernelTables::build(&univ, crate::kernel::LookupBackend::DenseHybrid);
    Ok(FrozenRuntime {
        cap,
        univ,
        sys,
        tables_e3,
    })
}

#[derive(Clone, Debug)]
pub struct RawOpDocRow {
    pub doc_id: String,
    pub source_id: String,
    pub root_id: String,
    pub text: String,
    pub sentence_spans: Vec<(u32, u32)>,
    pub paragraph_spans: Vec<(u32, u32)>,
}

#[derive(Clone, Debug)]
pub struct EvalOccurrence {
    pub occurrence_id: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub mapped_type: Option<EntityClass>,
    pub entity_sup: bool,
    pub type_sup: bool,
    pub identity_sup: bool,
    pub ontology_sup: bool,
    pub cluster_id: Option<String>,
    pub authority: String,
    pub mention_kind: String,
    pub dv_disposition: String,
    pub nesting_depth: u16,
}

#[derive(Clone, Debug)]
pub struct EvalRelEdge {
    pub src_id: String,
    pub tgt_id: String,
    pub norm_type: String,
    pub sent_dist: usize,
}

#[derive(Clone, Debug)]
pub struct EvalDocTruth {
    pub doc_id: String,
    pub root_id: String,
    pub source_id: String,
    pub source_stratum: String,
    pub component_root_id: String,
    pub partially_annotated: bool,
    pub is_craft: bool,
    pub fold_id: Option<usize>,
    pub cal_sub: Option<String>,
    pub occurrences: Vec<EvalOccurrence>,
    pub relationships: Vec<EvalRelEdge>,
}

pub struct LoadedPartition {
    pub partition_name: String,
    pub op_docs: Vec<OperationalDocument>,
    pub truths: Vec<EvalDocTruth>,
    pub quarantined_count: usize,
    pub m1_stripped: usize,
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
    let low = source_id.to_ascii_lowercase();
    if low.contains("gum") {
        "GUM".to_string()
    } else if low.contains("litbank") {
        "LitBank".to_string()
    } else if low.contains("re-docred") {
        "ReDocRED".to_string()
    } else if low.contains("craft") {
        "CRAFT".to_string()
    } else {
        source_id.to_string()
    }
}

pub fn load_overlay_components() -> Result<(BTreeMap<String, String>, usize), String> {
    verify_path_allowed(OVERLAY_PATH);
    let f = File::open(OVERLAY_PATH).map_err(|e| format!("open overlay: {e}"))?;
    let reader = BufReader::new(f);
    let mut comp_map = BTreeMap::new();
    let mut m1_stripped = 0usize;
    for line in reader.lines() {
        let l = line.map_err(|e| e.to_string())?;
        if l.trim().is_empty() {
            continue;
        }
        let j = fast_json::parse(&l)?;
        let did = j
            .get("document_id")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let comp = j
            .get("component_root_id")
            .and_then(|v| v.as_str())
            .unwrap_or(&did)
            .to_string();
        let m1_cnt = j
            .get("m1_llm_relationships")
            .and_then(|v| v.as_arr())
            .map_or(0, |a| a.len());
        if !is_quarantined_doc(&did) {
            m1_stripped += m1_cnt;
        }
        comp_map.insert(did, comp);
    }
    Ok((comp_map, m1_stripped))
}

pub fn load_fold_manifest() -> Result<(BTreeMap<String, usize>, BTreeMap<String, String>), String> {
    let p = std::path::Path::new(WM01D_ROOT)
        .join("manifests")
        .join("GROUPED-FOLD-MANIFEST.json");
    let raw = std::fs::read_to_string(&p).map_err(|e| format!("read fold manifest: {e}"))?;
    let j = fast_json::parse(&raw)?;
    let mut doc_to_fold = BTreeMap::new();
    if let Some(Json::Obj(entries)) = j.get("doc_to_fold") {
        for (k, v) in entries {
            if let Some(f) = v.as_u64() {
                doc_to_fold.insert(k.clone(), f as usize);
            }
        }
    }
    let mut doc_to_cal = BTreeMap::new();
    if let Some(Json::Obj(entries)) = j.get("doc_to_cal_sub") {
        for (k, v) in entries {
            if let Some(s) = v.as_str() {
                doc_to_cal.insert(k.clone(), s.to_string());
            }
        }
    }
    Ok((doc_to_fold, doc_to_cal))
}

pub fn load_partition(
    part_name: &str,
    op_path: &str,
    sup_path: &str,
    rt: &FrozenRuntime,
) -> Result<LoadedPartition, String> {
    verify_path_allowed(op_path);
    verify_path_allowed(sup_path);
    let (overlay_comps, m1_stripped) = load_overlay_components()?;
    let (doc_to_fold, doc_to_cal) = load_fold_manifest()?;

    let mut raw_ops = Vec::new();
    let mut quarantined = 0usize;
    {
        let f = File::open(op_path).map_err(|e| format!("open {op_path}: {e}"))?;
        let reader = BufReader::new(f);
        for line in reader.lines() {
            let l = line.map_err(|e| e.to_string())?;
            if l.trim().is_empty() {
                continue;
            }
            let j = fast_json::parse(&l)?;
            let doc_id = j
                .get("document_id")
                .and_then(|v| v.as_str())
                .ok_or("missing document_id")?
                .to_string();
            let part = j
                .get("la02_partition")
                .and_then(|v| v.as_str())
                .unwrap_or("");
            if part != part_name {
                return Err(format!("partition mismatch: {part} != {part_name}"));
            }
            if is_quarantined_doc(&doc_id) {
                quarantined += 1;
                continue;
            }
            let source_id = j
                .get("source_id")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let root_id = j
                .get("root_id")
                .and_then(|v| v.as_str())
                .unwrap_or(&doc_id)
                .to_string();
            let text = j
                .get("text")
                .and_then(|v| v.as_str())
                .ok_or("missing text")?
                .to_string();
            let mut sents = Vec::new();
            if let Some(arr) = j.get("sentences").and_then(|v| v.as_arr()) {
                for s in arr {
                    sents.push((
                        s.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                        s.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                    ));
                }
            }
            let mut pars = Vec::new();
            if let Some(arr) = j.get("paragraphs").and_then(|v| v.as_arr()) {
                for p in arr {
                    pars.push((
                        p.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                        p.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                    ));
                }
            }
            raw_ops.push(RawOpDocRow {
                doc_id,
                source_id,
                root_id,
                text,
                sentence_spans: sents,
                paragraph_spans: pars,
            });
        }
    }

    let mut truth_map: BTreeMap<String, EvalDocTruth> = BTreeMap::new();
    {
        let f = File::open(sup_path).map_err(|e| format!("open {sup_path}: {e}"))?;
        let reader = BufReader::new(f);
        for line in reader.lines() {
            let l = line.map_err(|e| e.to_string())?;
            if l.trim().is_empty() {
                continue;
            }
            let j = fast_json::parse(&l)?;
            let doc_id = j
                .get("document_id")
                .and_then(|v| v.as_str())
                .ok_or("missing document_id")?
                .to_string();
            if is_quarantined_doc(&doc_id) {
                continue;
            }
            let source_id = j
                .get("source_id")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let root_id = j
                .get("root_id")
                .and_then(|v| v.as_str())
                .unwrap_or(&doc_id)
                .to_string();
            let cov = j
                .get("coverage_status")
                .and_then(|v| v.as_str())
                .unwrap_or("");
            let partially_annotated = cov == "PARTIALLY_ANNOTATED";
            let is_craft = source_id.to_ascii_lowercase().contains("craft");
            let comp_root = overlay_comps
                .get(&doc_id)
                .cloned()
                .unwrap_or_else(|| root_id.clone());

            let mut occs = Vec::new();
            if let Some(arr) = j.get("occurrences").and_then(|v| v.as_arr()) {
                for o in arr {
                    let authority = o
                        .get("authority")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    if authority.contains("M1") {
                        continue;
                    }
                    let entity_sup = matches!(o.get("entity_sup"), Some(Json::Bool(true)));
                    // Enforce strict CRAFT 0 K=4 named-entity rule!
                    let type_sup = !is_craft && matches!(o.get("type_sup"), Some(Json::Bool(true)));
                    let mapped_type = if type_sup {
                        parse_mapped_type(o.get("mapped_label").and_then(|v| v.as_str()))
                    } else {
                        None
                    };
                    occs.push(EvalOccurrence {
                        occurrence_id: o
                            .get("occurrence_id")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_string(),
                        start_byte: o.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0)
                            as u32,
                        end_byte: o.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                        mapped_type,
                        entity_sup,
                        type_sup,
                        identity_sup: matches!(o.get("identity_sup"), Some(Json::Bool(true))),
                        ontology_sup: matches!(o.get("ontology_sup"), Some(Json::Bool(true))),
                        cluster_id: o
                            .get("cluster_id")
                            .and_then(|v| v.as_str())
                            .map(|s| s.to_string()),
                        authority,
                        mention_kind: o
                            .get("mention_kind")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_string(),
                        dv_disposition: o
                            .get("dv_disposition")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_string(),
                        nesting_depth: o
                            .get("nesting_depth")
                            .and_then(|v| v.as_u64())
                            .unwrap_or(0) as u16,
                    });
                }
            }
            let mut rels = Vec::new();
            if let Some(arr) = j.get("relationships").and_then(|v| v.as_arr()) {
                for r in arr {
                    let auth = r.get("authority").and_then(|v| v.as_str()).unwrap_or("");
                    if auth.contains("M1") {
                        continue;
                    }
                    let src_id = r
                        .get("src_id")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    let tgt_id = r
                        .get("tgt_id")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    let norm_type = r
                        .get("norm_type")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    let sent_dist = r.get("sent_dist").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                    rels.push(EvalRelEdge {
                        src_id,
                        tgt_id,
                        norm_type,
                        sent_dist,
                    });
                }
            }
            let source_stratum = source_stratum_for(&source_id);
            let fold_id = doc_to_fold.get(&doc_id).copied();
            let cal_sub = doc_to_cal.get(&doc_id).cloned();
            truth_map.insert(
                doc_id.clone(),
                EvalDocTruth {
                    doc_id,
                    root_id,
                    source_id,
                    source_stratum,
                    component_root_id: comp_root,
                    partially_annotated,
                    is_craft,
                    fold_id,
                    cal_sub,
                    occurrences: occs,
                    relationships: rels,
                },
            );
        }
    }

    let mut fe = ExactFrontendWorkspace::new();
    let mut cache = SharedDocBaseUnaryCache::new();
    let mut op_docs = Vec::with_capacity(raw_ops.len());
    let mut truths = Vec::with_capacity(raw_ops.len());
    for row in raw_ops {
        let tr = truth_map
            .remove(&row.doc_id)
            .ok_or_else(|| format!("missing truth for {}", row.doc_id))?;
        let op = build_operational_document_from_frozen(
            row.doc_id,
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            row.text,
            row.sentence_spans,
            row.paragraph_spans,
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            &mut fe,
            &mut cache,
        );
        op_docs.push(op);
        truths.push(tr);
    }

    Ok(LoadedPartition {
        partition_name: part_name.to_string(),
        op_docs,
        truths,
        quarantined_count: quarantined,
        m1_stripped,
    })
}

#[derive(Clone, Debug, Default)]
pub struct DocTransitionCounts {
    pub doc_id: String,
    pub source_stratum: String,
    pub component_root_id: String,
    pub total_p6_candidates: usize,
    pub gold_entities: usize,
    pub gold_typed: usize,
    pub exact_tp0: usize,
    pub exact_pred0: usize,
    pub exact_tp1: usize,
    pub exact_pred1: usize,
    pub exact_r: usize,
    pub exact_l: usize,
    pub exact_a: usize,
    pub exact_f: usize,
    pub joint_tp0: usize,
    pub joint_fp0_verified: usize,
    pub joint_unk0: usize,
    pub joint_pred0: usize,
    pub joint_tp1: usize,
    pub joint_fp1_verified: usize,
    pub joint_unk1: usize,
    pub joint_pred1: usize,
    pub joint_r: usize,
    pub joint_l: usize,
    pub joint_a: usize,
    pub joint_f: usize,
    pub unk_add: usize,
    pub unk_rem: usize,
    pub b_neg_to_tp: usize,
    pub b_tp_to_neg: usize,
    pub b_neg_to_fp_ver: usize,
    pub b_fp_ver_to_neg: usize,
    pub b_fp_ver_to_tp: usize,
    pub b_tp_to_fp_ver: usize,
    pub b_fp_a_to_fp_b: usize,
    pub b_neg_to_unk: usize,
    pub b_unk_to_neg: usize,
    pub b_unk_a_to_unk_b: usize,
    pub intervened: usize,
    pub disp_changed: usize,
}

#[derive(Clone, Debug, Default)]
pub struct AggregateMetrics {
    pub label: String,
    pub n_docs: usize,
    pub total_p6_candidates: usize,
    pub gold_entities: usize,
    pub gold_typed: usize,
    pub exact_f1_0: f64,
    pub exact_f1_1: f64,
    pub joint_f1_0: f64,
    pub joint_f1_1: f64,
    pub joint_tp0: usize,
    pub joint_fp0_verified: usize,
    pub joint_unk0: usize,
    pub joint_pred0: usize,
    pub joint_tp1: usize,
    pub joint_fp1_verified: usize,
    pub joint_unk1: usize,
    pub joint_pred1: usize,
    pub p_cons_1: f64,
    pub p_ver_1: f64,
    pub exact_r: usize,
    pub exact_l: usize,
    pub exact_a: usize,
    pub exact_f: usize,
    pub joint_r: usize,
    pub joint_l: usize,
    pub joint_a: usize,
    pub joint_f: usize,
    pub unk_add: usize,
    pub unk_rem: usize,
    pub w1_total: usize,
    pub w2_total: usize,
    pub w0_total: usize,
    pub b_fp_ver_to_tp: usize,
    pub b_tp_to_fp_ver: usize,
    pub b_fp_a_to_fp_b: usize,
    pub damage_d: usize,
    pub damage_d_unique: usize,
    pub net_tp: isize,
    pub net_fp: isize,
    pub craft_added_exact_fp: usize,
    pub craft_added_joint_fp: usize,
    pub redocred_p_cons_pct: f64,
    pub redocred_p_ver_pct: f64,
    pub redocred_unk1: usize,
    pub intervened: usize,
    pub disp_changed: usize,
}

impl AggregateMetrics {
    pub fn delta_joint_pp(&self) -> f64 {
        (self.joint_f1_1 - self.joint_f1_0) * 100.0
    }

    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("label", self.label.as_str())
            .put("n_docs", self.n_docs)
            .put("exact_f1_0_pct", self.exact_f1_0 * 100.0)
            .put("exact_f1_1_pct", self.exact_f1_1 * 100.0)
            .put("joint_f1_0_pct", self.joint_f1_0 * 100.0)
            .put("joint_f1_1_pct", self.joint_f1_1 * 100.0)
            .put("delta_joint_f1_pp", self.delta_joint_pp())
            .put("r", self.joint_r)
            .put("l", self.joint_l)
            .put("a", self.joint_a)
            .put("f", self.joint_f)
            .put("net_tp", self.net_tp as i64)
            .put("net_fp", self.net_fp as i64)
            .put("damage_d_event", self.damage_d)
            .put("damage_d_unique", self.damage_d_unique)
            .put("unk_add", self.unk_add)
            .put("unk_rem", self.unk_rem)
            .put("w1_total", self.w1_total)
            .put("w2_total", self.w2_total)
            .put("w0_total", self.w0_total)
            .put("craft_added_exact_fp", self.craft_added_exact_fp)
            .put("craft_added_joint_fp", self.craft_added_joint_fp)
            .put("redocred_p_cons_pct", self.redocred_p_cons_pct)
            .put("redocred_p_ver_pct", self.redocred_p_ver_pct)
            .put("redocred_unk1", self.redocred_unk1)
            .put("intervened", self.intervened)
            .put("disp_changed", self.disp_changed)
    }
}

pub fn score_dispositions_on_doc(
    truth: &EvalDocTruth,
    op_cands: &[OperationalCandidate],
    post_disps: &[(RecognitionDisposition, bool)], // (post_disp, intervened)
) -> DocTransitionCounts {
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

    let mut c = DocTransitionCounts {
        doc_id: truth.doc_id.clone(),
        source_stratum: truth.source_stratum.clone(),
        component_root_id: truth.component_root_id.clone(),
        total_p6_candidates: op_cands.len(),
        gold_entities,
        gold_typed,
        ..Default::default()
    };

    #[derive(Clone, Copy, PartialEq, Eq)]
    enum Status {
        Tp,
        FpVerified,
        Unknown,
        Neg,
    }

    let classify_exact = |disp: RecognitionDisposition,
                          gold: Option<&&EvalOccurrence>,
                          overlaps_gold: bool|
     -> Status {
        if !disp.is_admitted_entity() {
            return Status::Neg;
        }
        if let Some(g) = gold {
            if g.entity_sup {
                Status::Tp
            } else {
                Status::FpVerified
            }
        } else if truth.partially_annotated && !overlaps_gold {
            Status::Unknown
        } else {
            Status::FpVerified
        }
    };

    let classify_joint = |disp: RecognitionDisposition,
                          gold: Option<&&EvalOccurrence>,
                          overlaps_gold: bool|
     -> Status {
        let RecognitionDisposition::EntityTyped(pred_t) = disp else {
            return Status::Neg;
        };
        if let Some(g) = gold {
            if g.entity_sup && g.type_sup && g.mapped_type == Some(pred_t) {
                Status::Tp
            } else {
                Status::FpVerified
            }
        } else if truth.partially_annotated && !overlaps_gold {
            Status::Unknown
        } else {
            Status::FpVerified
        }
    };

    for (cand, &(post_disp, intervened)) in op_cands.iter().zip(post_disps.iter()) {
        if intervened {
            c.intervened += 1;
        }
        let changed = cand.frozen_disposition != post_disp;
        if changed {
            c.disp_changed += 1;
        }
        let span = (cand.start_byte, cand.end_byte);
        let gold = gold_by_span.get(&span);
        let overlaps_gold = gold_entity_spans
            .iter()
            .any(|&(gs, ge)| span != (gs, ge) && span.0 < ge && gs < span.1);

        let e0 = classify_exact(cand.frozen_disposition, gold, overlaps_gold);
        let e1 = classify_exact(post_disp, gold, overlaps_gold);
        if e0 == Status::Tp {
            c.exact_tp0 += 1;
        }
        if e0 != Status::Neg {
            c.exact_pred0 += 1;
        }
        if e1 == Status::Tp {
            c.exact_tp1 += 1;
        }
        if e1 != Status::Neg {
            c.exact_pred1 += 1;
        }
        if e0 != Status::Tp && e1 == Status::Tp {
            c.exact_r += 1;
        }
        if e0 == Status::Tp && e1 != Status::Tp {
            c.exact_l += 1;
        }
        if e0 != Status::FpVerified && e1 == Status::FpVerified {
            c.exact_a += 1;
        }
        if e0 == Status::FpVerified && e1 != Status::FpVerified {
            c.exact_f += 1;
        }

        let j0 = classify_joint(cand.frozen_disposition, gold, overlaps_gold);
        let j1 = classify_joint(post_disp, gold, overlaps_gold);
        match j0 {
            Status::Tp => {
                c.joint_tp0 += 1;
                c.joint_pred0 += 1;
            }
            Status::FpVerified => {
                c.joint_fp0_verified += 1;
                c.joint_pred0 += 1;
            }
            Status::Unknown => {
                c.joint_unk0 += 1;
                c.joint_pred0 += 1;
            }
            Status::Neg => {}
        }
        match j1 {
            Status::Tp => {
                c.joint_tp1 += 1;
                c.joint_pred1 += 1;
            }
            Status::FpVerified => {
                c.joint_fp1_verified += 1;
                c.joint_pred1 += 1;
            }
            Status::Unknown => {
                c.joint_unk1 += 1;
                c.joint_pred1 += 1;
            }
            Status::Neg => {}
        }
        if j0 != Status::Tp && j1 == Status::Tp {
            c.joint_r += 1;
        }
        if j0 == Status::Tp && j1 != Status::Tp {
            c.joint_l += 1;
        }
        if j0 != Status::FpVerified && j1 == Status::FpVerified {
            c.joint_a += 1;
        }
        if j0 == Status::FpVerified && j1 != Status::FpVerified {
            c.joint_f += 1;
        }
        if j0 != Status::Unknown && j1 == Status::Unknown {
            c.unk_add += 1;
        }
        if j0 == Status::Unknown && j1 != Status::Unknown {
            c.unk_rem += 1;
        }
        if changed {
            match (j0, j1) {
                (Status::Neg, Status::Tp) => c.b_neg_to_tp += 1,
                (Status::Tp, Status::Neg) => c.b_tp_to_neg += 1,
                (Status::Neg, Status::FpVerified) => c.b_neg_to_fp_ver += 1,
                (Status::FpVerified, Status::Neg) => c.b_fp_ver_to_neg += 1,
                (Status::FpVerified, Status::Tp) => c.b_fp_ver_to_tp += 1,
                (Status::Tp, Status::FpVerified) => c.b_tp_to_fp_ver += 1,
                (Status::FpVerified, Status::FpVerified) => c.b_fp_a_to_fp_b += 1,
                (Status::Neg, Status::Unknown) => c.b_neg_to_unk += 1,
                (Status::Unknown, Status::Neg) => c.b_unk_to_neg += 1,
                (Status::Unknown, Status::Unknown) => c.b_unk_a_to_unk_b += 1,
                _ => {}
            }
        }
    }
    c
}

pub fn score_compact_decisions_on_doc(
    truth: &EvalDocTruth,
    op_cands: &[OperationalCandidate],
    compact: &[CompactPostDecision],
) -> DocTransitionCounts {
    let mut disps: Vec<(RecognitionDisposition, bool)> = op_cands
        .iter()
        .map(|c| (c.frozen_disposition, false))
        .collect();
    for d in compact {
        let idx = d.cand_idx as usize;
        if idx < disps.len() {
            disps[idx] = (d.post_disposition, d.g_entity > 0.0);
        }
    }
    score_dispositions_on_doc(truth, op_cands, &disps)
}

pub fn score_post_cands_on_doc(
    truth: &EvalDocTruth,
    op_cands: &[OperationalCandidate],
    post: &[PostCorrectionCandidate],
) -> DocTransitionCounts {
    let mut disps: Vec<(RecognitionDisposition, bool)> = op_cands
        .iter()
        .map(|c| (c.frozen_disposition, false))
        .collect();
    for p in post {
        if p.cand_idx < disps.len() {
            disps[p.cand_idx] = (p.post_disposition, p.delta.g_entity > 0.0);
        }
    }
    score_dispositions_on_doc(truth, op_cands, &disps)
}

pub fn aggregate_counts(label: &str, docs: &[DocTransitionCounts]) -> AggregateMetrics {
    let mut m = AggregateMetrics {
        label: label.to_string(),
        n_docs: docs.len(),
        ..Default::default()
    };
    let (mut et0, mut ep0, mut et1, mut ep1) = (0usize, 0usize, 0usize, 0usize);
    let (mut re_tp1, mut re_fp1, mut re_unk1) = (0usize, 0usize, 0usize);

    for d in docs {
        m.total_p6_candidates += d.total_p6_candidates;
        m.gold_entities += d.gold_entities;
        m.gold_typed += d.gold_typed;
        et0 += d.exact_tp0;
        ep0 += d.exact_pred0;
        et1 += d.exact_tp1;
        ep1 += d.exact_pred1;
        m.exact_r += d.exact_r;
        m.exact_l += d.exact_l;
        m.exact_a += d.exact_a;
        m.exact_f += d.exact_f;

        m.joint_tp0 += d.joint_tp0;
        m.joint_fp0_verified += d.joint_fp0_verified;
        m.joint_unk0 += d.joint_unk0;
        m.joint_pred0 += d.joint_pred0;
        m.joint_tp1 += d.joint_tp1;
        m.joint_fp1_verified += d.joint_fp1_verified;
        m.joint_unk1 += d.joint_unk1;
        m.joint_pred1 += d.joint_pred1;

        m.joint_r += d.joint_r;
        m.joint_l += d.joint_l;
        m.joint_a += d.joint_a;
        m.joint_f += d.joint_f;
        m.unk_add += d.unk_add;
        m.unk_rem += d.unk_rem;

        m.b_fp_ver_to_tp += d.b_fp_ver_to_tp;
        m.b_tp_to_fp_ver += d.b_tp_to_fp_ver;
        m.b_fp_a_to_fp_b += d.b_fp_a_to_fp_b;

        m.w1_total += d.b_neg_to_tp + d.b_tp_to_neg + d.b_neg_to_fp_ver + d.b_fp_ver_to_neg;
        m.w2_total += d.b_fp_ver_to_tp + d.b_tp_to_fp_ver;
        m.w0_total += d.b_fp_a_to_fp_b + d.b_neg_to_unk + d.b_unk_to_neg + d.b_unk_a_to_unk_b;

        m.intervened += d.intervened;
        m.disp_changed += d.disp_changed;

        if d.source_stratum == "CRAFT" {
            m.craft_added_exact_fp += d.exact_a;
            m.craft_added_joint_fp += d.joint_a;
        } else if d.source_stratum == "ReDocRED" {
            re_tp1 += d.joint_tp1;
            re_fp1 += d.joint_fp1_verified;
            re_unk1 += d.joint_unk1;
        }
    }

    let f1 = |tp: usize, pred: usize, gold: usize| -> f64 {
        if tp == 0 || pred == 0 || gold == 0 {
            return 0.0;
        }
        let p = tp as f64 / pred as f64;
        let r = tp as f64 / gold as f64;
        2.0 * p * r / (p + r)
    };
    m.exact_f1_0 = f1(et0, ep0, m.gold_entities);
    m.exact_f1_1 = f1(et1, ep1, m.gold_entities);
    m.joint_f1_0 = f1(m.joint_tp0, m.joint_pred0, m.gold_typed);
    m.joint_f1_1 = f1(m.joint_tp1, m.joint_pred1, m.gold_typed);
    m.p_cons_1 = if m.joint_pred1 > 0 {
        m.joint_tp1 as f64 / m.joint_pred1 as f64
    } else {
        0.0
    };
    m.p_ver_1 = if m.joint_tp1 + m.joint_fp1_verified > 0 {
        m.joint_tp1 as f64 / (m.joint_tp1 + m.joint_fp1_verified) as f64
    } else {
        0.0
    };
    if re_tp1 + re_fp1 + re_unk1 > 0 {
        m.redocred_p_cons_pct = 100.0 * re_tp1 as f64 / (re_tp1 + re_fp1 + re_unk1) as f64;
    }
    if re_tp1 + re_fp1 > 0 {
        m.redocred_p_ver_pct = 100.0 * re_tp1 as f64 / (re_tp1 + re_fp1) as f64;
    }
    m.redocred_unk1 = re_unk1;
    m.damage_d = m.joint_l + m.joint_a;
    m.damage_d_unique = m.joint_l + m.joint_a - m.b_tp_to_fp_ver;
    m.net_tp = m.joint_r as isize - m.joint_l as isize;
    m.net_fp = m.joint_a as isize - m.joint_f as isize;
    m
}

#[derive(Clone, Debug, Default)]
pub struct BootstrapCi {
    pub label: String,
    pub num_components: usize,
    pub iters: usize,
    pub delta_joint_f1_pp_mean: f64,
    pub ci95_low_pp: f64,
    pub ci95_high_pp: f64,
    pub prob_gt_0: f64,
}

impl BootstrapCi {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("label", self.label.as_str())
            .put("num_components", self.num_components)
            .put("iters", self.iters)
            .put("delta_joint_f1_pp_mean", self.delta_joint_f1_pp_mean)
            .put("ci95_low_pp", self.ci95_low_pp)
            .put("ci95_high_pp", self.ci95_high_pp)
            .put("prob_gt_0", self.prob_gt_0)
    }
}

#[inline]
fn splitmix64(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

pub fn grouped_component_bootstrap(
    label: &str,
    base_docs: &[DocTransitionCounts],
    cand_docs: &[DocTransitionCounts],
    iters: usize,
    seed: u64,
) -> BootstrapCi {
    #[derive(Clone, Default)]
    struct CompAgg {
        gt: usize,
        jp0: usize,
        jt0: usize,
        jp1: usize,
        jt1: usize,
    }
    let mut comp_ids: BTreeSet<&str> = BTreeSet::new();
    for d in base_docs {
        comp_ids.insert(d.component_root_id.as_str());
    }
    let comp_map: BTreeMap<&str, usize> = comp_ids
        .iter()
        .enumerate()
        .map(|(i, &s)| (s, i))
        .collect();
    let k = comp_ids.len().max(1);
    let mut comps = vec![CompAgg::default(); k];
    for (bd, cd) in base_docs.iter().zip(cand_docs.iter()) {
        let ci = comp_map[bd.component_root_id.as_str()];
        comps[ci].gt += bd.gold_typed;
        comps[ci].jp0 += bd.joint_pred1;
        comps[ci].jt0 += bd.joint_tp1;
        comps[ci].jp1 += cd.joint_pred1;
        comps[ci].jt1 += cd.joint_tp1;
    }

    let mut deltas = Vec::with_capacity(iters.max(1));
    let mut rng = seed ^ 0xA5A5_5A5A_1234_5678;
    let f1 = |tp: usize, pred: usize, gt: usize| -> f64 {
        if tp == 0 || pred == 0 || gt == 0 {
            0.0
        } else {
            let p = tp as f64 / pred as f64;
            let r = tp as f64 / gt as f64;
            2.0 * p * r / (p + r)
        }
    };
    let mut gt_0 = 0usize;
    for _ in 0..iters.max(1) {
        let (mut gt, mut jp0, mut jt0, mut jp1, mut jt1) = (0, 0, 0, 0, 0);
        for _ in 0..k {
            let idx = (splitmix64(&mut rng) as usize) % k;
            let c = &comps[idx];
            gt += c.gt;
            jp0 += c.jp0;
            jt0 += c.jt0;
            jp1 += c.jp1;
            jt1 += c.jt1;
        }
        let d = (f1(jt1, jp1, gt) - f1(jt0, jp0, gt)) * 100.0;
        if d > 0.0 {
            gt_0 += 1;
        }
        deltas.push(d);
    }
    deltas.sort_by(|a, b| a.total_cmp(b));
    let mean = deltas.iter().sum::<f64>() / deltas.len().max(1) as f64;
    let pct = |p: f64| -> f64 {
        let idx = ((deltas.len() as f64 - 1.0) * p).round() as usize;
        deltas[idx.min(deltas.len() - 1)]
    };
    BootstrapCi {
        label: label.to_string(),
        num_components: k,
        iters: iters.max(1),
        delta_joint_f1_pp_mean: mean,
        ci95_low_pp: pct(0.025),
        ci95_high_pp: pct(0.975),
        prob_gt_0: gt_0 as f64 / deltas.len().max(1) as f64,
    }
}
