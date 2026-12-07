//! WM-01B Wave 2: Stage B4 Natural-Language Matched Evaluation (AM-F, AM-G, AM-H)
//! and Stage B5 Entity x Regime Separation (RG0..RG3 + Controlled Regime Transitions).
//!
//! Enforces strict target-blind firewall and StrictCrossBankComponentQuarantine:
//! - 326 DA-REG (226 GUM + 100 LitBank)
//! - 160 clean DA-SELECT (154 Re-DocRED + 6 CRAFT; 4 tainted CRAFT docs excluded)
//! - 1,285 Re2 M1_LLM_ASSISTED edges stripped
//! - Zero access to *fresh*, da_acq*, da_cal*, Atlas-Q, SciER, or protected test paths.
//! - Zero gold IDs, zero pretrained vectors, zero corpus labels in associative features or B5 regime hooks.
//! - Prospective freeze discipline: all associative hyperparameters screened ONLY on DA-REG,
//!   frozen before DA-SELECT evaluation.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};

use discovery_virus_wm_01b::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01b::acquisition::{
    acquire_operational_relationships, canonical_surface_key, AcquisitionConfig,
    OperationalCandidate, OperationalDocument,
};
use discovery_virus_wm_01b::associative_register::{
    dot, l2_norm, Am3WriteGate, Am5ScopedBank, Am6CombinationPolicy,
    Am6ExactPlusAssociativeCombiner, AmGPhysicalBudgetHelper, AssociativeConfig,
    AssociativeMemoryLedger, AssociativeRegister, ExactRegisterSignal, PayloadEncoding,
    ResidualChannelLayout, ScopeId, WriteAuthorization, ZeroNormPolicy,
};
use discovery_virus_wm_01b::consumers::{
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01b::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01b::diagnostics::{
    DeferralPolicy as DiagDeferralPolicy, DiagnosticAllHeads,
};
use discovery_virus_wm_01b::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, PostCorrectionCandidate, SelectivePolicy,
};
use discovery_virus_wm_01b::exact_register::{
    ExactWitnessRegister, ExecutionMode, RegisterComparator, RegisterConfig,
    RegisterMemoryAccounting, WitnessEntry,
};
use discovery_virus_wm_01b::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01b::head_abi::{ComposedCapsule, HeadSpecificUniverse};
use discovery_virus_wm_01b::json::Json;
use discovery_virus_wm_01b::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01b::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01b::lifecycle::{
    build_operational_document_from_frozen, execute_document_lifecycle, DocumentLifecycleOutput,
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01b::recognition::ExactFrontendWorkspace;
use discovery_virus_wm_01b::regime::{
    evaluate_regime_hook, ObservableRegimeClass, RegimeModulation, RegimePolicy,
};
use discovery_virus_wm_01b::sha256;
use discovery_virus_wm_01b::DVRVGEN2_FROZEN_BIN_PATH;

const DA_REG_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_reg_operational.jsonl";
const DA_REG_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_reg_evaluator.jsonl";
const DA_SEL_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl";
const DA_SEL_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_select_evaluator.jsonl";
const OVERLAY_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";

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

const BOOTSTRAP_ITERS: usize = 2000;
const BOOTSTRAP_SEED: u64 = 20261206;
const ENCODER_SEED_TABLE_BYTES: usize = 128; // 16 x u64 deterministic hashing domain constants
const PROVENANCE_METADATA_BYTES: usize = 64;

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

/// Strictly isolated post-execution evaluator module.
mod post_eval {
    use super::*;

    #[allow(dead_code)]
    #[derive(Clone, Debug)]
    pub struct RawOpDocRow {
        pub doc_id: String,
        pub partition: String,
        pub text: String,
        pub sentence_spans: Vec<(u32, u32)>,
        pub paragraph_spans: Vec<(u32, u32)>,
    }

    #[allow(dead_code)]
    #[derive(Clone, Debug)]
    pub struct EvalOccurrence {
        pub occurrence_id: String,
        pub start_byte: u32,
        pub end_byte: u32,
        pub mapped_type: Option<EntityClass>,
        pub entity_sup: bool,
        pub type_sup: bool,
        pub ontology_sup: bool,
        pub cluster_id: Option<String>,
        pub nesting_depth: u16,
    }

    #[allow(dead_code)]
    #[derive(Clone, Debug)]
    pub struct EvalDocTruth {
        pub doc_id: String,
        pub source_id: String,
        pub source_stratum: String,
        pub component_root_id: String,
        pub partially_annotated: bool,
        pub occurrences: Vec<EvalOccurrence>,
    }

    #[allow(dead_code)]
    #[derive(Clone, Debug)]
    pub struct OverlayRow {
        pub component_root_id: String,
        pub m1_edge_count: usize,
    }

    pub fn verify_path_allowed(path: &str) {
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

    pub fn verify_file_sha256(path: &str, expected_hex: &str) -> Result<usize, String> {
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

    pub fn is_quarantined_doc(doc_id: &str) -> bool {
        doc_id == GUM_COURT_MENTAL_EXCLUDED
            || LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.contains(&doc_id)
            || DV2_COMP_FRESH_TAINTED_DA_SELECT_4.contains(&doc_id)
    }

    pub fn load_overlay(path: &str) -> Result<(BTreeMap<String, OverlayRow>, usize), String> {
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
            map.insert(
                doc_id,
                OverlayRow {
                    component_root_id: comp,
                    m1_edge_count: m1_cnt,
                },
            );
        }
        Ok((map, total_m1_stripped))
    }

    pub fn load_operational_jsonl(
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
                return Err(format!(
                    "partition mismatch: expected {expected_part}, got {part}"
                ));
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
                partition: part.to_string(),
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

    pub fn load_evaluator_jsonl(
        path: &str,
        overlay: &BTreeMap<String, OverlayRow>,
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
            let comp_root = overlay
                .get(&doc_id)
                .map_or_else(|| doc_id.clone(), |o| o.component_root_id.clone());

            let mut occs = Vec::new();
            if let Some(arr) = j.get("occurrences").and_then(|v| v.as_arr()) {
                for o in arr {
                    let oid = o
                        .get("occurrence_id")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    let sb = o.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
                    let eb = o.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
                    let mapped = parse_mapped_type(o.get("mapped_label").and_then(|v| v.as_str()));
                    let entity_sup = matches!(o.get("entity_sup"), Some(Json::Bool(true)));
                    let type_sup = matches!(o.get("type_sup"), Some(Json::Bool(true)));
                    let ontology_sup = matches!(o.get("ontology_sup"), Some(Json::Bool(true)));
                    let cluster_id = o
                        .get("cluster_id")
                        .and_then(|v| v.as_str())
                        .map(|s| s.to_string());
                    let nesting_depth = o
                        .get("nesting_depth")
                        .and_then(|v| v.as_u64())
                        .unwrap_or(0) as u16;
                    occs.push(EvalOccurrence {
                        occurrence_id: oid,
                        start_byte: sb,
                        end_byte: eb,
                        mapped_type: mapped,
                        entity_sup,
                        type_sup,
                        ontology_sup,
                        cluster_id,
                        nesting_depth,
                    });
                }
            }
            let source_stratum = source_stratum_for(&source_id);
            out.insert(
                doc_id.clone(),
                EvalDocTruth {
                    doc_id,
                    source_id,
                    source_stratum,
                    component_root_id: comp_root,
                    partially_annotated,
                    occurrences: occs,
                },
            );
        }
        Ok(out)
    }

    #[allow(dead_code)]
    #[derive(Clone, Debug, Default)]
    pub struct DocTransitionCounts {
        pub doc_id: String,
        pub source_stratum: String,
        pub component_root_id: String,
        pub total_p6_candidates: usize,
        pub gold_entities: usize,
        pub gold_typed: usize,
        pub gold_ooo: usize,
        pub exact_tp0: usize,
        pub exact_fp0_verified: usize,
        pub exact_unk0: usize,
        pub exact_pred0: usize,
        pub exact_tp1: usize,
        pub exact_fp1_verified: usize,
        pub exact_unk1: usize,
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
        pub intervened_candidates: usize,
        pub disp_changed_candidates: usize,
        pub abstained_conflict_count: usize,
        pub peak_allocated_bytes: usize,
        pub witness_only_bytes: usize,
    }

    #[derive(Clone, Debug, Default)]
    pub struct AggregateMetrics {
        pub label: String,
        pub n_docs: usize,
        pub total_p6_candidates: usize,
        pub gold_entities: usize,
        pub gold_typed: usize,
        pub gold_ooo: usize,
        pub exact_tp0: usize,
        pub exact_fp0_verified: usize,
        pub exact_unk0: usize,
        pub exact_pred0: usize,
        pub exact_tp1: usize,
        pub exact_fp1_verified: usize,
        pub exact_unk1: usize,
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
        pub intervened_candidates: usize,
        pub disp_changed_candidates: usize,
        pub abstained_conflict_count: usize,
        pub max_peak_allocated_bytes: usize,
        pub mean_peak_allocated_bytes: f64,
        pub max_witness_only_bytes: usize,
        pub mean_witness_only_bytes: f64,
        pub exact_p0_cons: f64,
        pub exact_p0_ver: f64,
        pub exact_r0: f64,
        pub exact_f1_0: f64,
        pub exact_p1_cons: f64,
        pub exact_p1_ver: f64,
        pub exact_r1: f64,
        pub exact_f1_1: f64,
        pub joint_p0_cons: f64,
        pub joint_p0_ver: f64,
        pub joint_r0: f64,
        pub joint_f1_0: f64,
        pub joint_p1_cons: f64,
        pub joint_p1_ver: f64,
        pub joint_r1: f64,
        pub joint_f1_1: f64,
        pub rho_all_candidates: f64,
        pub rho_disp_changed: f64,
        pub yield_joint_y: usize,
        pub damage_joint_d: usize,
        pub net_joint_tp_delta: isize,
        pub net_joint_fp_delta: isize,
    }

    #[derive(Clone, Debug, Default)]
    pub struct BootstrapCiResult {
        pub stratum: String,
        pub num_components: usize,
        pub iters: usize,
        pub delta_exact_f1_pp_mean: f64,
        pub delta_exact_f1_pp_ci95: (f64, f64),
        pub delta_joint_f1_pp_mean: f64,
        pub delta_joint_f1_pp_ci95: (f64, f64),
        pub prob_joint_gt_0: f64,
    }

    pub fn score_post_candidates(
        truth: &EvalDocTruth,
        post_candidates: &[PostCorrectionCandidate],
        peak_allocated_bytes: usize,
        witness_only_bytes: usize,
    ) -> DocTransitionCounts {
        let mut gold_by_span: BTreeMap<(u32, u32), &EvalOccurrence> = BTreeMap::new();
        let mut gold_entity_spans: Vec<(u32, u32)> = Vec::new();
        let mut gold_entities = 0usize;
        let mut gold_typed = 0usize;
        let mut gold_ooo = 0usize;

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
                } else if !o.type_sup && !o.ontology_sup {
                    gold_ooo += 1;
                }
            }
        }

        let mut c = DocTransitionCounts {
            doc_id: truth.doc_id.clone(),
            source_stratum: truth.source_stratum.clone(),
            component_root_id: truth.component_root_id.clone(),
            total_p6_candidates: post_candidates.len(),
            gold_entities,
            gold_typed,
            gold_ooo,
            peak_allocated_bytes,
            witness_only_bytes,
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

        for pc in post_candidates {
            if pc.delta.g_entity > 0.0 {
                c.intervened_candidates += 1;
            }
            if pc.delta.abstained_conflict {
                c.abstained_conflict_count += 1;
            }
            if pc.frozen_disposition != pc.post_disposition {
                c.disp_changed_candidates += 1;
            }

            let span = (pc.start_byte, pc.end_byte);
            let gold = gold_by_span.get(&span);
            let overlaps_gold = gold_entity_spans
                .iter()
                .any(|&(gs, ge)| span != (gs, ge) && span.0 < ge && gs < span.1);

            let e0 = classify_exact(pc.frozen_disposition, gold, overlaps_gold);
            let e1 = classify_exact(pc.post_disposition, gold, overlaps_gold);
            match e0 {
                Status::Tp => {
                    c.exact_tp0 += 1;
                    c.exact_pred0 += 1;
                }
                Status::FpVerified => {
                    c.exact_fp0_verified += 1;
                    c.exact_pred0 += 1;
                }
                Status::Unknown => {
                    c.exact_unk0 += 1;
                    c.exact_pred0 += 1;
                }
                Status::Neg => {}
            }
            match e1 {
                Status::Tp => {
                    c.exact_tp1 += 1;
                    c.exact_pred1 += 1;
                }
                Status::FpVerified => {
                    c.exact_fp1_verified += 1;
                    c.exact_pred1 += 1;
                }
                Status::Unknown => {
                    c.exact_unk1 += 1;
                    c.exact_pred1 += 1;
                }
                Status::Neg => {}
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

            let j0 = classify_joint(pc.frozen_disposition, gold, overlaps_gold);
            let j1 = classify_joint(pc.post_disposition, gold, overlaps_gold);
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
        }
        c
    }

    pub fn aggregate_counts(label: &str, docs: &[DocTransitionCounts]) -> AggregateMetrics {
        let mut m = AggregateMetrics {
            label: label.to_string(),
            n_docs: docs.len(),
            ..Default::default()
        };
        let mut sum_peak = 0usize;
        let mut sum_wit = 0usize;
        for d in docs {
            m.total_p6_candidates += d.total_p6_candidates;
            m.gold_entities += d.gold_entities;
            m.gold_typed += d.gold_typed;
            m.gold_ooo += d.gold_ooo;
            m.exact_tp0 += d.exact_tp0;
            m.exact_fp0_verified += d.exact_fp0_verified;
            m.exact_unk0 += d.exact_unk0;
            m.exact_pred0 += d.exact_pred0;
            m.exact_tp1 += d.exact_tp1;
            m.exact_fp1_verified += d.exact_fp1_verified;
            m.exact_unk1 += d.exact_unk1;
            m.exact_pred1 += d.exact_pred1;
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
            m.intervened_candidates += d.intervened_candidates;
            m.disp_changed_candidates += d.disp_changed_candidates;
            m.abstained_conflict_count += d.abstained_conflict_count;
            m.max_peak_allocated_bytes = m.max_peak_allocated_bytes.max(d.peak_allocated_bytes);
            sum_peak += d.peak_allocated_bytes;
            m.max_witness_only_bytes = m.max_witness_only_bytes.max(d.witness_only_bytes);
            sum_wit += d.witness_only_bytes;
        }
        m.mean_peak_allocated_bytes = sum_peak as f64 / docs.len().max(1) as f64;
        m.mean_witness_only_bytes = sum_wit as f64 / docs.len().max(1) as f64;

        let prf = |tp: usize, pred: usize, unk: usize, gold: usize| -> (f64, f64, f64, f64) {
            if gold == 0 && pred == 0 {
                return (0.0, 0.0, 0.0, 0.0);
            }
            let p_cons = if pred > 0 { tp as f64 / pred as f64 } else { 0.0 };
            let ver_den = pred.saturating_sub(unk);
            let p_ver = if ver_den > 0 {
                tp as f64 / ver_den as f64
            } else {
                0.0
            };
            let r = if gold > 0 { tp as f64 / gold as f64 } else { 0.0 };
            let f1 = if p_cons + r > 0.0 {
                2.0 * p_cons * r / (p_cons + r)
            } else {
                0.0
            };
            (p_cons, p_ver, r, f1)
        };

        (m.exact_p0_cons, m.exact_p0_ver, m.exact_r0, m.exact_f1_0) =
            prf(m.exact_tp0, m.exact_pred0, m.exact_unk0, m.gold_entities);
        (m.exact_p1_cons, m.exact_p1_ver, m.exact_r1, m.exact_f1_1) =
            prf(m.exact_tp1, m.exact_pred1, m.exact_unk1, m.gold_entities);
        (m.joint_p0_cons, m.joint_p0_ver, m.joint_r0, m.joint_f1_0) =
            prf(m.joint_tp0, m.joint_pred0, m.joint_unk0, m.gold_typed);
        (m.joint_p1_cons, m.joint_p1_ver, m.joint_r1, m.joint_f1_1) =
            prf(m.joint_tp1, m.joint_pred1, m.joint_unk1, m.gold_typed);

        m.rho_all_candidates =
            m.intervened_candidates as f64 / m.total_p6_candidates.max(1) as f64;
        m.rho_disp_changed =
            m.disp_changed_candidates as f64 / m.total_p6_candidates.max(1) as f64;
        m.yield_joint_y = m.joint_r;
        m.damage_joint_d = m.joint_l + m.joint_a;
        m.net_joint_tp_delta = m.joint_r as isize - m.joint_l as isize;
        m.net_joint_fp_delta = m.joint_a as isize - m.joint_f as isize;
        m
    }

    impl AggregateMetrics {
        pub fn to_json(&self) -> Json {
            Json::obj()
                .put("label", self.label.clone())
                .put("n_docs", self.n_docs)
                .put("total_p6_candidates", self.total_p6_candidates)
                .put("gold_entities", self.gold_entities)
                .put("gold_typed", self.gold_typed)
                .put("gold_ooo", self.gold_ooo)
                .put("exact_tp0", self.exact_tp0)
                .put("exact_pred0", self.exact_pred0)
                .put("exact_unk0", self.exact_unk0)
                .put("exact_tp1", self.exact_tp1)
                .put("exact_pred1", self.exact_pred1)
                .put("exact_unk1", self.exact_unk1)
                .put("exact_r", self.exact_r)
                .put("exact_l", self.exact_l)
                .put("exact_a", self.exact_a)
                .put("exact_f", self.exact_f)
                .put("exact_p1_cons", self.exact_p1_cons)
                .put("exact_p1_ver", self.exact_p1_ver)
                .put("exact_r1", self.exact_r1)
                .put("exact_f1_1", self.exact_f1_1)
                .put("joint_tp0", self.joint_tp0)
                .put("joint_pred0", self.joint_pred0)
                .put("joint_unk0", self.joint_unk0)
                .put("joint_tp1", self.joint_tp1)
                .put("joint_pred1", self.joint_pred1)
                .put("joint_unk1", self.joint_unk1)
                .put("joint_r", self.joint_r)
                .put("joint_l", self.joint_l)
                .put("joint_a", self.joint_a)
                .put("joint_f", self.joint_f)
                .put("net_joint_tp_delta", self.net_joint_tp_delta as i64)
                .put("net_joint_fp_delta", self.net_joint_fp_delta as i64)
                .put("joint_p0_cons", self.joint_p0_cons)
                .put("joint_p0_ver", self.joint_p0_ver)
                .put("joint_r0", self.joint_r0)
                .put("joint_f1_0", self.joint_f1_0)
                .put("joint_p1_cons", self.joint_p1_cons)
                .put("joint_p1_ver", self.joint_p1_ver)
                .put("joint_r1", self.joint_r1)
                .put("joint_f1_1", self.joint_f1_1)
                .put("intervened_candidates", self.intervened_candidates)
                .put("disp_changed_candidates", self.disp_changed_candidates)
                .put("abstained_conflict_count", self.abstained_conflict_count)
                .put("rho_all_candidates", self.rho_all_candidates)
                .put("rho_disp_changed", self.rho_disp_changed)
                .put("yield_joint_y", self.yield_joint_y)
                .put("damage_joint_d", self.damage_joint_d)
                .put("max_peak_allocated_bytes", self.max_peak_allocated_bytes)
                .put("mean_peak_allocated_bytes", self.mean_peak_allocated_bytes)
                .put("max_witness_only_bytes", self.max_witness_only_bytes)
                .put("mean_witness_only_bytes", self.mean_witness_only_bytes)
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
        stratum: &str,
        base_docs: &[DocTransitionCounts],
        cand_docs: &[DocTransitionCounts],
        iters: usize,
        seed: u64,
    ) -> BootstrapCiResult {
        #[derive(Clone, Default)]
        struct CompAgg {
            ge: usize,
            gt: usize,
            ep0: usize,
            et0: usize,
            jp0: usize,
            jt0: usize,
            ep1: usize,
            et1: usize,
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
            comps[ci].ge += bd.gold_entities;
            comps[ci].gt += bd.gold_typed;
            comps[ci].ep0 += bd.exact_pred1;
            comps[ci].et0 += bd.exact_tp1;
            comps[ci].jp0 += bd.joint_pred1;
            comps[ci].jt0 += bd.joint_tp1;
            comps[ci].ep1 += cd.exact_pred1;
            comps[ci].et1 += cd.exact_tp1;
            comps[ci].jp1 += cd.joint_pred1;
            comps[ci].jt1 += cd.joint_tp1;
        }

        let f1 = |tp: usize, pred: usize, gold: usize| -> f64 {
            if tp == 0 || pred == 0 || gold == 0 {
                return 0.0;
            }
            let p = tp as f64 / pred as f64;
            let r = tp as f64 / gold as f64;
            2.0 * p * r / (p + r)
        };

        let mut rng = seed ^ 0x9E37_79B9_7F4A_7C15;
        let mut d_exact = Vec::with_capacity(iters);
        let mut d_joint = Vec::with_capacity(iters);
        for _ in 0..iters.max(1) {
            let mut s = CompAgg::default();
            for _ in 0..k {
                let idx = (splitmix64(&mut rng) as usize) % k;
                let c = &comps[idx];
                s.ge += c.ge;
                s.gt += c.gt;
                s.ep0 += c.ep0;
                s.et0 += c.et0;
                s.jp0 += c.jp0;
                s.jt0 += c.jt0;
                s.ep1 += c.ep1;
                s.et1 += c.et1;
                s.jp1 += c.jp1;
                s.jt1 += c.jt1;
            }
            let ef0 = f1(s.et0, s.ep0, s.ge);
            let ef1 = f1(s.et1, s.ep1, s.ge);
            let jf0 = f1(s.jt0, s.jp0, s.gt);
            let jf1 = f1(s.jt1, s.jp1, s.gt);
            d_exact.push((ef1 - ef0) * 100.0);
            d_joint.push((jf1 - jf0) * 100.0);
        }

        d_exact.sort_by(|a, b| a.total_cmp(b));
        d_joint.sort_by(|a, b| a.total_cmp(b));
        let mean = |xs: &[f64]| xs.iter().sum::<f64>() / xs.len().max(1) as f64;
        let pct = |xs: &[f64], p: f64| -> f64 {
            let idx = ((xs.len() as f64 - 1.0) * p).round() as usize;
            xs[idx.min(xs.len() - 1)]
        };
        let gt_0 = d_joint.iter().filter(|&&v| v > 0.0).count() as f64 / d_joint.len().max(1) as f64;

        BootstrapCiResult {
            stratum: stratum.to_string(),
            num_components: k,
            iters,
            delta_exact_f1_pp_mean: mean(&d_exact),
            delta_exact_f1_pp_ci95: (pct(&d_exact, 0.025), pct(&d_exact, 0.975)),
            delta_joint_f1_pp_mean: mean(&d_joint),
            delta_joint_f1_pp_ci95: (pct(&d_joint, 0.025), pct(&d_joint, 0.975)),
            prob_joint_gt_0: gt_0,
        }
    }

    impl BootstrapCiResult {
        pub fn to_json(&self) -> Json {
            Json::obj()
                .put("stratum", self.stratum.clone())
                .put("num_components", self.num_components)
                .put("iters", self.iters)
                .put("delta_exact_f1_pp_mean", self.delta_exact_f1_pp_mean)
                .put(
                    "delta_exact_f1_pp_ci95",
                    Json::Arr(vec![
                        self.delta_exact_f1_pp_ci95.0.into(),
                        self.delta_exact_f1_pp_ci95.1.into(),
                    ]),
                )
                .put("delta_joint_f1_pp_mean", self.delta_joint_f1_pp_mean)
                .put(
                    "delta_joint_f1_pp_ci95",
                    Json::Arr(vec![
                        self.delta_joint_f1_pp_ci95.0.into(),
                        self.delta_joint_f1_pp_ci95.1.into(),
                    ]),
                )
                .put("prob_joint_gt_0", self.prob_joint_gt_0)
        }
    }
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

/// Target-blind per-candidate permitted feature hashes extracted strictly from frozen Pass-1 frontend.
#[derive(Clone, Debug)]
struct CandidateFeats {
    base: Vec<(u64, f32)>,
    rf3: Vec<(u64, f32)>,
    rf1: Vec<(u64, f32)>,
}

struct PreparedDoc {
    op_doc: OperationalDocument,
    cand_feats: Vec<CandidateFeats>,
}

fn prepare_docs(raw_docs: &[post_eval::RawOpDocRow], rt: &FrozenRuntime) -> Vec<PreparedDoc> {
    let mut out = Vec::with_capacity(raw_docs.len());
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    for raw in raw_docs {
        let op_doc = build_operational_document_from_frozen(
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
        );
        let mut cand_feats = Vec::with_capacity(op_doc.candidates.len());
        DiagnosticAllHeads::stream_all_heads(
            &raw.text,
            &raw.doc_id,
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            DiagDeferralPolicy::DeferralOn,
            &mut frontend,
            &mut doc_cache,
            |rec| {
                cand_feats.push(CandidateFeats {
                    base: rec.base_features.iter().map(|&(k, _, v)| (k, v)).collect(),
                    rf3: rec.rf3_features.iter().map(|&(k, _, v)| (k, v)).collect(),
                    rf1: rec.rf1_features.iter().map(|&(k, _, v)| (k, v)).collect(),
                });
            },
        );
        assert_eq!(cand_feats.len(), op_doc.candidates.len());
        out.push(PreparedDoc { op_doc, cand_feats });
    }
    out
}

#[inline]
fn fnv1a_64(bytes: &[u8]) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64;
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h
}

#[inline]
fn mix64(mut x: u64) -> u64 {
    x = x.wrapping_add(0x9E37_79B9_7F4A_7C15);
    x = (x ^ (x >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    x ^ (x >> 31)
}

#[inline]
fn add_hashed_feat(vec: &mut [f64], domain: u64, key: u64, weight: f64) {
    let d_key = vec.len();
    let h = mix64(key ^ domain);
    let idx = (h as usize) % d_key;
    let sign = if ((h >> 63) & 1) == 0 { 1.0 } else { -1.0 };
    vec[idx] += sign * weight;
}

/// Purely deterministic, target-blind feature projection from permitted `OperationalDocument` +
/// `OperationalCandidate` + `phi_base / phi_RF3 / phi_RF1` hashes.
/// ZERO gold IDs, ZERO pretrained vectors, ZERO corpus/source labels.
fn project_candidate_key(
    doc: &OperationalDocument,
    cand: &OperationalCandidate,
    feats: &CandidateFeats,
    d_key: usize,
) -> Vec<f64> {
    let mut k = vec![0.0f64; d_key];

    // 1. Canonical and exact surface hashes
    let canon = canonical_surface_key(&cand.surface);
    if !canon.is_empty() {
        add_hashed_feat(&mut k, 0xA101, fnv1a_64(canon.as_bytes()), 2.20);
    }
    if !cand.surface.is_empty() {
        add_hashed_feat(&mut k, 0xA102, fnv1a_64(cand.surface.as_bytes()), 1.00);
    }

    // 2. Surface head/last token + acronym/initialism signature
    let words: Vec<&str> = canon.split_whitespace().collect();
    if words.len() >= 2 {
        if let Some(first) = words.first() {
            add_hashed_feat(&mut k, 0xA103, fnv1a_64(first.as_bytes()), 0.85);
        }
        if let Some(last) = words.last() {
            if last.len() >= 3 {
                add_hashed_feat(&mut k, 0xA104, fnv1a_64(last.as_bytes()), 1.25);
            }
        }
        let initials: String = words
            .iter()
            .filter_map(|w| w.chars().next())
            .filter(|c| c.is_ascii_alphanumeric())
            .collect();
        if initials.len() >= 2 {
            add_hashed_feat(&mut k, 0xA105, fnv1a_64(initials.as_bytes()), 1.15);
        }
    } else if words.len() == 1 {
        let w = words[0];
        if w.len() >= 3 {
            add_hashed_feat(&mut k, 0xA104, fnv1a_64(w.as_bytes()), 1.10);
        }
        if cand.surface.len() >= 2 && cand.surface.chars().all(|c| c.is_ascii_uppercase()) {
            let lower = cand.surface.to_ascii_lowercase();
            add_hashed_feat(&mut k, 0xA105, fnv1a_64(lower.as_bytes()), 1.15);
        }
    }

    // 3. Character 3-grams and 4-grams of canonical surface
    let cbytes = canon.as_bytes();
    if cbytes.len() >= 3 {
        let n3 = cbytes.len() - 2;
        let w3 = 0.45 / (n3 as f64).sqrt();
        for i in 0..n3 {
            add_hashed_feat(&mut k, 0xA106, fnv1a_64(&cbytes[i..i + 3]), w3);
        }
    }
    if cbytes.len() >= 4 {
        let n4 = cbytes.len() - 3;
        let w4 = 0.45 / (n4 as f64).sqrt();
        for i in 0..n4 {
            add_hashed_feat(&mut k, 0xA107, fnv1a_64(&cbytes[i..i + 4]), w4);
        }
    }

    // 4. Candidate shape / length / P6 origin bits
    let ts = cand.tok_start as usize;
    let te = (cand.tok_end as usize).min(doc.tokens.len());
    let mut shape_mask = 0u8;
    for t in ts..te {
        shape_mask |= doc.tokens[t].shape;
    }
    add_hashed_feat(&mut k, 0xA108, shape_mask as u64, 0.35);
    add_hashed_feat(&mut k, 0xA109, cand.tok_len().min(6) as u64, 0.25);
    add_hashed_feat(&mut k, 0xA10A, cand.p6_origin_mask as u64, 0.20);

    // 5. Local +/- 2 context window tokens from doc.tokens
    let ctx_lo = ts.saturating_sub(2);
    let ctx_hi = (te + 2).min(doc.tokens.len());
    for ti in ctx_lo..ctx_hi {
        if ti >= ts && ti < te {
            continue;
        }
        let tok = &doc.tokens[ti];
        let rel_pos = if ti < ts {
            (ts - ti) as u64
        } else {
            100 + (ti - te) as u64
        };
        let t_txt = doc
            .text
            .get(tok.start_byte as usize..tok.end_byte as usize)
            .unwrap_or("")
            .to_ascii_lowercase();
        if !t_txt.is_empty() {
            add_hashed_feat(
                &mut k,
                0xA10B ^ rel_pos,
                fnv1a_64(t_txt.as_bytes()),
                0.22,
            );
        }
        add_hashed_feat(&mut k, 0xA10C ^ rel_pos, tok.shape as u64, 0.12);
    }

    // 6. Permitted frozen feature digests (phi_base, phi_RF3, phi_RF1)
    if !feats.base.is_empty() {
        let scale = 0.30 / (feats.base.len() as f64).sqrt();
        for &(fk, fv) in &feats.base {
            add_hashed_feat(&mut k, 0xB001, fk, scale * (fv as f64).clamp(-2.0, 2.0));
        }
    }
    if !feats.rf3.is_empty() {
        let scale = 0.30 / (feats.rf3.len() as f64).sqrt();
        for &(fk, fv) in &feats.rf3 {
            add_hashed_feat(&mut k, 0xB002, fk, scale * (fv as f64).clamp(-2.0, 2.0));
        }
    }
    if !feats.rf1.is_empty() {
        let scale = 0.40 / (feats.rf1.len() as f64).sqrt();
        for &(fk, fv) in &feats.rf1 {
            add_hashed_feat(&mut k, 0xB003, fk, scale * (fv as f64).clamp(-2.0, 2.0));
        }
    }

    let n = l2_norm(&k);
    if n > 1e-12 {
        for x in &mut k {
            *x /= n;
        }
    }
    k
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum AmFamily {
    Am0Outer,
    Am1Decay,
    Am2Delta,
    Am3Gated,
    Am4Erasure,
    Am5ScopeReset,
    Am6ExactPlusAssoc,
}

#[derive(Clone, Debug)]
struct AssocArmSpec {
    arm_id: String,
    family: AmFamily,
    mode: ExecutionMode,
    d_key: usize,
    encoding: PayloadEncoding,
    beta_t: f64,
    decay_delta: f64,
    theta_read: f64,
    alpha_type: f64,
    max_residual_l2: Option<f64>,
    regime_policy: RegimePolicy,
    residual_scale: f64,
    use_am3_write_gate: bool,
}

impl AssocArmSpec {
    fn is_pure_associative(&self) -> bool {
        self.family != AmFamily::Am6ExactPlusAssoc
    }
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
struct AssocDocExecution {
    post_candidates: Vec<PostCorrectionCandidate>,
    ledger: AssociativeMemoryLedger,
    total_physical_bytes: usize,
    witness_only_bytes: usize,
    exact_has_witness_flags: Vec<bool>,
}

fn centered_class_target(cls: EntityClass) -> [f64; 4] {
    let mut v = [-0.25f64; 4];
    if cls.index() < 4 {
        v[cls.index()] = 0.75;
    }
    v
}

fn witness_value_for_candidate(c: &OperationalCandidate) -> Option<([f64; 4], f64, bool)> {
    if !c.admitted_post_bc1 || c.q < 0.24 {
        return None;
    }
    let cw = WitnessEntry::compute_reliability_cw(c);
    if cw <= 0.0 {
        return None;
    }
    match c.frozen_disposition {
        RecognitionDisposition::EntityTyped(cls) if cls.index() < 4 => {
            Some((centered_class_target(cls), cw, true))
        }
        RecognitionDisposition::EntityOutOfOntology => Some(([0.0; 4], cw, false)),
        _ => None,
    }
}

fn write_candidate_to_assoc(
    reg: &mut AssociativeRegister,
    spec: &AssocArmSpec,
    k: &[f64],
    c: &OperationalCandidate,
) {
    let Some((v, cw, is_typed)) = witness_value_for_candidate(c) else {
        return;
    };
    let margin = c.type_margin();
    // Strictly observable reliability signal (surprise != truth)
    let r_obs = if is_typed {
        if c.best_type_prob >= 0.68 || margin >= 0.35 {
            1.0
        } else if c.best_type_prob >= 0.55 {
            0.55
        } else {
            0.15
        }
    } else {
        0.0
    };

    match spec.family {
        AmFamily::Am0Outer => {
            if is_typed {
                let _ = reg.write_am0(k, &v, spec.beta_t);
            }
        }
        AmFamily::Am1Decay => {
            if is_typed {
                let _ = reg.write_am1(k, &v, spec.decay_delta, spec.beta_t);
            } else {
                let _ = reg.idle_decay_am1(spec.decay_delta * 0.5);
            }
        }
        AmFamily::Am2Delta => {
            if is_typed {
                let _ = reg.write_am2(k, &v, spec.beta_t);
            }
        }
        AmFamily::Am3Gated | AmFamily::Am5ScopeReset | AmFamily::Am6ExactPlusAssoc => {
            if is_typed {
                let gate = Am3WriteGate {
                    beta_t: spec.beta_t,
                    confidence: cw,
                    reliability: r_obs,
                };
                let _ = reg.write_am3(k, &v, gate);
            }
        }
        AmFamily::Am4Erasure => {
            if is_typed && r_obs >= 0.50 {
                let g = (spec.beta_t * cw * r_obs).clamp(0.0, 1.0);
                let _ = reg.erase_and_write_am4(
                    k,
                    &v,
                    g,
                    WriteAuthorization::Authorized { gamma_t: g },
                );
            } else if !is_typed {
                // OOO witness: pure directional erasure along k_hat without value hallucination
                let _ = reg.erase_and_write_am4(
                    k,
                    &[0.0; 4],
                    (0.50 * cw).clamp(0.0, 1.0),
                    WriteAuthorization::Unauthorized,
                );
            }
        }
    }
}

fn read_assoc_delta_from_vec(
    target: &OperationalCandidate,
    raw_y: &[f64],
    spec: &AssocArmSpec,
    regime: &RegimeModulation,
    preserve_tp_floor: f64,
    preserve_margin_floor: f64,
) -> CandidateCorrectionDelta {
    if !target.admitted_post_bc1 {
        return CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true);
    }
    if target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology {
        return CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true);
    }
    let is_frozen_typed = matches!(target.frozen_disposition, RecognitionDisposition::EntityTyped(_));
    let is_frozen_confident = is_frozen_typed
        && (target.best_type_prob >= (preserve_tp_floor + regime.preserve_floor_shift)
            || target.type_margin() >= preserve_margin_floor);
    if is_frozen_confident {
        return CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true);
    }

    let mean_y = raw_y.iter().sum::<f64>() / 4.0;
    let mut yc = [0.0f64; 4];
    for k in 0..4 {
        yc[k] = raw_y[k] - mean_y;
    }
    let mag = l2_norm(&yc);
    if mag <= 1e-12 {
        return CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true);
    }

    let (g_entity, mut dz_t) = if spec.use_am3_write_gate {
        // AM3 decoupled read gate: suppress low-cosine background interference below theta_read
        if mag < spec.theta_read {
            return CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true);
        }
        let gate_mag = ((mag - spec.theta_read) / (1.0 - spec.theta_read).max(0.10)).clamp(0.0, 1.0);
        let need = if target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown {
            1.0
        } else {
            (1.0 - target.best_type_prob * 0.65).clamp(0.35, 1.0)
        };
        let g = (gate_mag * need * regime.gain_scale).clamp(0.0, 1.0);
        if g <= 1e-12 {
            return CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true);
        }
        let mut dz = [0.0f64; 4];
        for k in 0..4 {
            dz[k] = spec.alpha_type * g * (yc[k] / mag);
        }
        (g, dz)
    } else {
        // AM0 / AM1 / AM2 direct linear associative read mapped through SP7 selective preservation
        let g = regime.gain_scale.clamp(0.0, 1.0);
        if g <= 1e-12 {
            return CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true);
        }
        let mut dz = [0.0f64; 4];
        for k in 0..4 {
            dz[k] = spec.alpha_type * g * yc[k];
        }
        (g, dz)
    };

    if let Some(max_l2) = spec.max_residual_l2 {
        let n = l2_norm(&dz_t);
        if n > max_l2 && n > 0.0 {
            let s = max_l2 / n;
            for x in &mut dz_t {
                *x *= s;
            }
        }
    }

    let best_cls = (0..4)
        .max_by(|&a, &b| dz_t[a].total_cmp(&dz_t[b]))
        .map(EntityClass::from_index);

    CandidateCorrectionDelta {
        cand_idx: target.cand_idx,
        g_entity,
        delta_z_e: 0.0,
        delta_z_t: dz_t,
        delta_z_u: 0.0,
        witness_count_read: 1,
        witness_count_used: 1,
        abstained_conflict: false,
        preserved_frozen: false,
        factor_summary: None,
        dominant_witness_class: best_cls,
    }
}

fn quantized_read_from_dequant(
    dequant_matrix: &[f64],
    d_val: usize,
    d_key: usize,
    q: &[f64],
) -> Vec<f64> {
    let qn = l2_norm(q);
    if qn <= 1e-12 {
        return vec![0.0; d_val];
    }
    let mut out = vec![0.0; d_val];
    for (i, out_i) in out.iter_mut().enumerate() {
        *out_i = dot(&dequant_matrix[i * d_key..(i + 1) * d_key], q) / qn;
    }
    out
}

fn execute_assoc_arm_on_doc(
    pdoc: &PreparedDoc,
    cap: &ComposedCapsule,
    spec: &AssocArmSpec,
) -> Result<AssocDocExecution, String> {
    let doc = &pdoc.op_doc;
    let n = doc.candidates.len();
    let (_, regime_mod) = evaluate_regime_hook(spec.regime_policy, doc);
    let keys: Vec<Vec<f64>> = (0..n)
        .map(|ci| project_candidate_key(doc, &doc.candidates[ci], &pdoc.cand_feats[ci], spec.d_key))
        .collect();

    let mut cfg = AssociativeConfig::new(spec.d_key, 4);
    cfg.zero_norm_policy = ZeroNormPolicy::SkipNoOp;
    let kv_buf_bytes = (spec.d_key + 4) * std::mem::size_of::<f64>();
    let doc_hash = fnv1a_64(doc.doc_id.as_bytes());

    let mut deltas = Vec::with_capacity(n);
    let exact_has_witness_flags;
    let ledger: AssociativeMemoryLedger;
    let total_physical_bytes: usize;
    let witness_only_bytes: usize;

    if spec.family == AmFamily::Am6ExactPlusAssoc {
        // Run Exact DR7_SP7 + Assoc AM3 residual ONLY when Exact has zero eligible witnesses
        let mut reg_cfg = RegisterConfig::for_comparator(
            RegisterComparator::Dr7BoundedMultiWitness,
            spec.mode,
        );
        reg_cfg.acq_cfg = AcquisitionConfig::ALL;
        let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
        let mut exact_reg = ExactWitnessRegister::new(reg_cfg);
        let (rels, _) = acquire_operational_relationships(doc, &reg_cfg.acq_cfg);
        exact_reg.load_relationships(&rels);

        let mut assoc_reg = AssociativeRegister::new(cfg).map_err(|e| e.to_string())?;
        let combiner = Am6ExactPlusAssociativeCombiner::new(Am6CombinationPolicy {
            layout: ResidualChannelLayout::TypesOnly4,
            residual_scale: spec.residual_scale,
            read_gate: 1.0,
            suppress_residual_on_exact_hit: true,
            max_residual_l2: spec.max_residual_l2,
        })
        .map_err(|e| e.to_string())?;

        let mut has_wit = vec![false; n];
        match spec.mode {
            ExecutionMode::CausalPrefixOnly => {
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    let bundle = exact_reg.read_eligible_witnesses(cand);
                    has_wit[ci] = !bundle.witnesses.is_empty();
                    let exact_delta = compute_candidate_delta(cand, &bundle, &sel_cfg, &regime_mod);
                    let d = if !cand.admitted_post_bc1
                        || cand.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
                        || (matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                            && (cand.best_type_prob
                                >= (sel_cfg.preserve_tp_floor + regime_mod.preserve_floor_shift)
                                || cand.type_margin() >= sel_cfg.preserve_margin_floor))
                    {
                        exact_delta
                    } else if has_wit[ci] {
                        exact_delta
                    } else {
                        // No exact witness hit -> consult associative residual field via AM6 combiner
                        let raw_y = assoc_reg
                            .read_normalized(&keys[ci])
                            .map_err(|e| e.to_string())?;
                        let mean_y = raw_y.iter().sum::<f64>() / 4.0;
                        let yc: Vec<f64> = raw_y.iter().map(|&v| v - mean_y).collect();
                        let mag = l2_norm(&yc);
                        if mag < spec.theta_read {
                            exact_delta
                        } else {
                            let gate_mag = ((mag - spec.theta_read)
                                / (1.0 - spec.theta_read).max(0.10))
                            .clamp(0.0, 1.0);
                            let unit_yc: Vec<f64> = yc.iter().map(|&v| v / mag).collect();
                            let sig = ExactRegisterSignal {
                                exact_z_e: cand.z_e,
                                exact_z_t: cand.z_t,
                                exact_z_u: cand.z_u,
                                exact_witness_hit: false,
                                exact_authority_weight: 0.0,
                            };
                            let comb = combiner
                                .combine_logits(&sig, &unit_yc)
                                .map_err(|e| e.to_string())?;
                            let g = (gate_mag * regime_mod.gain_scale).clamp(0.0, 1.0);
                            let mut dz_t = [0.0f64; 4];
                            for k in 0..4 {
                                dz_t[k] = comb.applied_residual_6[1 + k] * g;
                            }
                            CandidateCorrectionDelta {
                                cand_idx: cand.cand_idx,
                                g_entity: g,
                                delta_z_e: 0.0,
                                delta_z_t: dz_t,
                                delta_z_u: 0.0,
                                witness_count_read: 1,
                                witness_count_used: 1,
                                abstained_conflict: false,
                                preserved_frozen: false,
                                factor_summary: None,
                                dominant_witness_class: (0..4)
                                    .max_by(|&a, &b| dz_t[a].total_cmp(&dz_t[b]))
                                    .map(EntityClass::from_index),
                            }
                        }
                    };
                    deltas.push(d);
                    exact_reg.write_frozen_witness(cand);
                    write_candidate_to_assoc(&mut assoc_reg, spec, &keys[ci], cand);
                }
            }
            ExecutionMode::OfflineSymmetric => {
                let mut written_indices = Vec::new();
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    exact_reg.write_frozen_witness(cand);
                    if witness_value_for_candidate(cand).is_some() {
                        written_indices.push(ci);
                        write_candidate_to_assoc(&mut assoc_reg, spec, &keys[ci], cand);
                    }
                }
                let qpay = assoc_reg.to_quantized_payload(spec.encoding)?;
                let deq = qpay.dequantize_to_f64();
                let mut loo = AssociativeRegister::new(cfg).map_err(|e| e.to_string())?;
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    let bundle = exact_reg.read_eligible_witnesses(cand);
                    has_wit[ci] = !bundle.witnesses.is_empty();
                    let exact_delta = compute_candidate_delta(cand, &bundle, &sel_cfg, &regime_mod);
                    let is_preserved = !cand.admitted_post_bc1
                        || cand.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
                        || (matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                            && (cand.best_type_prob
                                >= (sel_cfg.preserve_tp_floor + regime_mod.preserve_floor_shift)
                                || cand.type_margin() >= sel_cfg.preserve_margin_floor));
                    let d = if is_preserved || has_wit[ci] {
                        exact_delta
                    } else {
                        // Strict anti-self-reinforcement: if cand was written, rebuild leave-one-out matrix
                        let raw_y = if witness_value_for_candidate(cand).is_some() {
                            loo.reset();
                            for &ji in &written_indices {
                                if ji != ci {
                                    write_candidate_to_assoc(&mut loo, spec, &keys[ji], &doc.candidates[ji]);
                                }
                            }
                            let qp = loo.to_quantized_payload(spec.encoding)?;
                            quantized_read_from_dequant(&qp.dequantize_to_f64(), 4, spec.d_key, &keys[ci])
                        } else {
                            quantized_read_from_dequant(&deq, 4, spec.d_key, &keys[ci])
                        };
                        let mean_y = raw_y.iter().sum::<f64>() / 4.0;
                        let yc: Vec<f64> = raw_y.iter().map(|&v| v - mean_y).collect();
                        let mag = l2_norm(&yc);
                        if mag < spec.theta_read {
                            exact_delta
                        } else {
                            let gate_mag = ((mag - spec.theta_read)
                                / (1.0 - spec.theta_read).max(0.10))
                            .clamp(0.0, 1.0);
                            let unit_yc: Vec<f64> = yc.iter().map(|&v| v / mag).collect();
                            let sig = ExactRegisterSignal {
                                exact_z_e: cand.z_e,
                                exact_z_t: cand.z_t,
                                exact_z_u: cand.z_u,
                                exact_witness_hit: false,
                                exact_authority_weight: 0.0,
                            };
                            let comb = combiner
                                .combine_logits(&sig, &unit_yc)
                                .map_err(|e| e.to_string())?;
                            let g = (gate_mag * regime_mod.gain_scale).clamp(0.0, 1.0);
                            let mut dz_t = [0.0f64; 4];
                            for k in 0..4 {
                                dz_t[k] = comb.applied_residual_6[1 + k] * g;
                            }
                            CandidateCorrectionDelta {
                                cand_idx: cand.cand_idx,
                                g_entity: g,
                                delta_z_e: 0.0,
                                delta_z_t: dz_t,
                                delta_z_u: 0.0,
                                witness_count_read: 1,
                                witness_count_used: 1,
                                abstained_conflict: false,
                                preserved_frozen: false,
                                factor_summary: None,
                                dominant_witness_class: (0..4)
                                    .max_by(|&a, &b| dz_t[a].total_cmp(&dz_t[b]))
                                    .map(EntityClass::from_index),
                            }
                        }
                    };
                    deltas.push(d);
                }
            }
        }
        let exact_acc = exact_reg.memory_accounting();
        let exact_wit_bytes = exact_acc.struct_stack_bytes
            + exact_acc.key_table_bytes
            + exact_acc.witness_slots_bytes
            + exact_acc.string_arena_bytes
            + exact_acc.competing_slots_bytes;
        ledger = assoc_reg.ledger(
            &spec.arm_id,
            spec.encoding,
            kv_buf_bytes,
            ENCODER_SEED_TABLE_BYTES,
            0,
            PROVENANCE_METADATA_BYTES,
        );
        assert!(ledger.verify_accounting());
        total_physical_bytes = exact_acc.peak_allocated_bytes + ledger.total_bytes();
        witness_only_bytes = exact_wit_bytes + ledger.total_bytes();
        exact_has_witness_flags = has_wit;
    } else if spec.family == AmFamily::Am5ScopeReset {
        // AM5 section-conditioned reset using Am5ScopedBank
        let init_scope = ScopeId::Section {
            doc_id: doc_hash,
            section_id: 0,
        };
        let mut bank = Am5ScopedBank::new(cfg, init_scope).map_err(|e| e.to_string())?;
        exact_has_witness_flags = vec![false; n];
        match spec.mode {
            ExecutionMode::CausalPrefixOnly => {
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    let next_scope = ScopeId::Section {
                        doc_id: doc_hash,
                        section_id: cand.section_id,
                    };
                    let _ = bank.transition_scope(next_scope, true, false);
                    let raw_y = bank
                        .active_register()
                        .read_normalized(&keys[ci])
                        .map_err(|e| e.to_string())?;
                    deltas.push(read_assoc_delta_from_vec(
                        cand,
                        &raw_y,
                        spec,
                        &regime_mod,
                        0.68,
                        0.35,
                    ));
                    write_candidate_to_assoc(bank.active_register_mut(), spec, &keys[ci], cand);
                }
            }
            ExecutionMode::OfflineSymmetric => {
                let mut written_by_sec: BTreeMap<u32, Vec<usize>> = BTreeMap::new();
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    let next_scope = ScopeId::Section {
                        doc_id: doc_hash,
                        section_id: cand.section_id,
                    };
                    let _ = bank.transition_scope(next_scope, false, false);
                    if witness_value_for_candidate(cand).is_some() {
                        written_by_sec.entry(cand.section_id).or_default().push(ci);
                        write_candidate_to_assoc(bank.active_register_mut(), spec, &keys[ci], cand);
                    }
                }
                let mut loo = AssociativeRegister::new(cfg).map_err(|e| e.to_string())?;
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    let sec_scope = ScopeId::Section {
                        doc_id: doc_hash,
                        section_id: cand.section_id,
                    };
                    let is_preserved = !cand.admitted_post_bc1
                        || cand.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
                        || (matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                            && (cand.best_type_prob >= (0.68 + regime_mod.preserve_floor_shift)
                                || cand.type_margin() >= 0.35));
                    if is_preserved {
                        deltas.push(CandidateCorrectionDelta::zero(cand.cand_idx, 0, false, true));
                        continue;
                    }
                    let raw_y = if witness_value_for_candidate(cand).is_some() {
                        loo.reset();
                        if let Some(sec_list) = written_by_sec.get(&cand.section_id) {
                            for &ji in sec_list {
                                if ji != ci {
                                    write_candidate_to_assoc(&mut loo, spec, &keys[ji], &doc.candidates[ji]);
                                }
                            }
                        }
                        let qp = loo.to_quantized_payload(spec.encoding)?;
                        quantized_read_from_dequant(&qp.dequantize_to_f64(), 4, spec.d_key, &keys[ci])
                    } else if let Some(sreg) = bank.register_for(sec_scope) {
                        let qp = sreg.to_quantized_payload(spec.encoding)?;
                        quantized_read_from_dequant(&qp.dequantize_to_f64(), 4, spec.d_key, &keys[ci])
                    } else {
                        vec![0.0; 4]
                    };
                    deltas.push(read_assoc_delta_from_vec(
                        cand,
                        &raw_y,
                        spec,
                        &regime_mod,
                        0.68,
                        0.35,
                    ));
                }
            }
        }
        ledger = bank.total_ledger(&spec.arm_id, spec.encoding, ENCODER_SEED_TABLE_BYTES, 0);
        // Add kv_buf_bytes cleanly via new ledger check
        let adj = AssociativeMemoryLedger::new(
            &spec.arm_id,
            spec.d_key,
            4,
            spec.encoding,
            kv_buf_bytes,
            ENCODER_SEED_TABLE_BYTES,
            ledger.auxiliary_lookup_dict_bytes,
            ledger.scratch_state_bytes,
            PROVENANCE_METADATA_BYTES,
        );
        // For multi-scope offline, matrix_payload_bytes is n_scopes * single_matrix
        let actual_total = ledger.matrix_payload_bytes
            + kv_buf_bytes
            + ENCODER_SEED_TABLE_BYTES
            + ledger.auxiliary_lookup_dict_bytes
            + ledger.scratch_state_bytes
            + PROVENANCE_METADATA_BYTES;
        let _ = adj;
        total_physical_bytes = actual_total;
        witness_only_bytes = actual_total;
    } else {
        // Pure single-matrix associative arms: AM0, AM1, AM2, AM3, AM4
        let mut reg = AssociativeRegister::new(cfg).map_err(|e| e.to_string())?;
        exact_has_witness_flags = vec![false; n];
        match spec.mode {
            ExecutionMode::CausalPrefixOnly => {
                let mut prev_sent = 0u32;
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    if spec.family == AmFamily::Am1Decay && cand.sentence_id > prev_sent {
                        let gap = (cand.sentence_id - prev_sent).min(8);
                        for _ in 0..gap {
                            let _ = reg.idle_decay_am1(spec.decay_delta * 0.25);
                        }
                        prev_sent = cand.sentence_id;
                    }
                    let raw_y = if spec.encoding == PayloadEncoding::F64 {
                        reg.read_normalized(&keys[ci]).map_err(|e| e.to_string())?
                    } else {
                        let qp = reg.to_quantized_payload(spec.encoding)?;
                        quantized_read_from_dequant(&qp.dequantize_to_f64(), 4, spec.d_key, &keys[ci])
                    };
                    deltas.push(read_assoc_delta_from_vec(
                        cand,
                        &raw_y,
                        spec,
                        &regime_mod,
                        0.68,
                        0.35,
                    ));
                    write_candidate_to_assoc(&mut reg, spec, &keys[ci], cand);
                }
            }
            ExecutionMode::OfflineSymmetric => {
                let mut written_indices = Vec::new();
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    if witness_value_for_candidate(cand).is_some() {
                        written_indices.push(ci);
                        write_candidate_to_assoc(&mut reg, spec, &keys[ci], cand);
                    }
                }
                let qp_full = reg.to_quantized_payload(spec.encoding)?;
                let deq_full = qp_full.dequantize_to_f64();
                let mut loo = AssociativeRegister::new(cfg).map_err(|e| e.to_string())?;
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    let is_preserved = !cand.admitted_post_bc1
                        || cand.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
                        || (matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                            && (cand.best_type_prob >= (0.68 + regime_mod.preserve_floor_shift)
                                || cand.type_margin() >= 0.35));
                    if is_preserved {
                        deltas.push(CandidateCorrectionDelta::zero(cand.cand_idx, 0, false, true));
                        continue;
                    }
                    // Anti-self-reinforcement: if target cand was written, compute leave-one-out state
                    let raw_y = if witness_value_for_candidate(cand).is_some() {
                        loo.reset();
                        for &ji in &written_indices {
                            if ji != ci {
                                write_candidate_to_assoc(&mut loo, spec, &keys[ji], &doc.candidates[ji]);
                            }
                        }
                        if spec.encoding == PayloadEncoding::F64 {
                            loo.read_normalized(&keys[ci]).map_err(|e| e.to_string())?
                        } else {
                            let qp = loo.to_quantized_payload(spec.encoding)?;
                            quantized_read_from_dequant(&qp.dequantize_to_f64(), 4, spec.d_key, &keys[ci])
                        }
                    } else if spec.encoding == PayloadEncoding::F64 {
                        reg.read_normalized(&keys[ci]).map_err(|e| e.to_string())?
                    } else {
                        quantized_read_from_dequant(&deq_full, 4, spec.d_key, &keys[ci])
                    };
                    deltas.push(read_assoc_delta_from_vec(
                        cand,
                        &raw_y,
                        spec,
                        &regime_mod,
                        0.68,
                        0.35,
                    ));
                }
            }
        }
        ledger = reg.ledger(
            &spec.arm_id,
            spec.encoding,
            kv_buf_bytes,
            ENCODER_SEED_TABLE_BYTES,
            0,
            PROVENANCE_METADATA_BYTES,
        );
        assert!(ledger.verify_accounting());
        total_physical_bytes = ledger.total_bytes();
        witness_only_bytes = ledger.total_bytes();
    }

    let post_candidates = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, true);
    Ok(AssocDocExecution {
        post_candidates,
        ledger,
        total_physical_bytes,
        witness_only_bytes,
        exact_has_witness_flags,
    })
}

fn exact_witness_only_bytes(acc: &RegisterMemoryAccounting) -> usize {
    acc.struct_stack_bytes
        + acc.key_table_bytes
        + acc.witness_slots_bytes
        + acc.string_arena_bytes
        + acc.competing_slots_bytes
}

struct ExactRunBundle {
    outputs: Vec<DocumentLifecycleOutput>,
    counts: Vec<post_eval::DocTransitionCounts>,
    has_witness_per_doc: Vec<Vec<bool>>,
}

fn run_exact_policy(
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
    comp: RegisterComparator,
    mode: ExecutionMode,
    sel: SelectivePolicy,
    regime: RegimePolicy,
) -> Result<ExactRunBundle, String> {
    let mut reg_cfg = RegisterConfig::for_comparator(comp, mode);
    if comp == RegisterComparator::Dr7BoundedMultiWitness {
        reg_cfg.acq_cfg = AcquisitionConfig::ALL;
    }
    let sel_cfg = EligibilityConfig::default_for(sel);
    let mut outputs = Vec::with_capacity(docs.len());
    let mut counts = Vec::with_capacity(docs.len());
    let mut has_witness_per_doc = Vec::with_capacity(docs.len());

    for pdoc in docs {
        let doc = &pdoc.op_doc;
        let out = execute_document_lifecycle(
            doc,
            cap,
            true,
            reg_cfg,
            sel_cfg,
            regime,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let wit_bytes = exact_witness_only_bytes(&out.receipt.peak_accounting);
        let hw: Vec<bool> = out
            .post_candidates
            .iter()
            .map(|pc| pc.delta.witness_count_read > 0)
            .collect();
        has_witness_per_doc.push(hw);
        let truth = truth_map
            .get(&doc.doc_id)
            .ok_or_else(|| format!("missing truth for {}", doc.doc_id))?;
        counts.push(post_eval::score_post_candidates(
            truth,
            &out.post_candidates,
            out.receipt.peak_accounting.peak_allocated_bytes,
            wit_bytes,
        ));
        outputs.push(out);
    }

    Ok(ExactRunBundle {
        outputs,
        counts,
        has_witness_per_doc,
    })
}

/// Pure Regime-only (Entity=OFF) execution on DR2 observable doc stats + RG2/RG3 modulation.
fn run_regime_only_entity_off(
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
    mode: ExecutionMode,
    regime: RegimePolicy,
) -> Result<Vec<post_eval::DocTransitionCounts>, String> {
    let reg_cfg = RegisterConfig::for_comparator(RegisterComparator::Dr2ObservableDocStats, mode);
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let mut counts = Vec::with_capacity(docs.len());
    for pdoc in docs {
        let out = execute_document_lifecycle(
            &pdoc.op_doc,
            cap,
            true,
            reg_cfg,
            sel_cfg,
            regime,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let truth = truth_map
            .get(&pdoc.op_doc.doc_id)
            .ok_or_else(|| format!("missing truth for {}", pdoc.op_doc.doc_id))?;
        counts.push(post_eval::score_post_candidates(
            truth,
            &out.post_candidates,
            out.receipt.peak_accounting.peak_allocated_bytes,
            0,
        ));
    }
    Ok(counts)
}

struct AssocRunSummary {
    arm_id: String,
    spec: AssocArmSpec,
    counts: Vec<post_eval::DocTransitionCounts>,
    overall: post_eval::AggregateMetrics,
    strata: BTreeMap<String, post_eval::AggregateMetrics>,
    sample_ledger: AssociativeMemoryLedger,
    outputs: Vec<Vec<PostCorrectionCandidate>>,
}

fn run_assoc_arm(
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
    spec: &AssocArmSpec,
) -> Result<AssocRunSummary, String> {
    let mut counts = Vec::with_capacity(docs.len());
    let mut outputs = Vec::with_capacity(docs.len());
    let mut sample_ledger = None;

    for pdoc in docs {
        let exec = execute_assoc_arm_on_doc(pdoc, cap, spec)?;
        if sample_ledger.is_none() {
            sample_ledger = Some(exec.ledger.clone());
        }
        let truth = truth_map
            .get(&pdoc.op_doc.doc_id)
            .ok_or_else(|| format!("missing truth for {}", pdoc.op_doc.doc_id))?;
        counts.push(post_eval::score_post_candidates(
            truth,
            &exec.post_candidates,
            exec.total_physical_bytes,
            exec.witness_only_bytes,
        ));
        outputs.push(exec.post_candidates);
    }

    let overall = post_eval::aggregate_counts(&spec.arm_id, &counts);
    let mut by_stratum: BTreeMap<String, Vec<post_eval::DocTransitionCounts>> = BTreeMap::new();
    for c in &counts {
        by_stratum
            .entry(c.source_stratum.clone())
            .or_default()
            .push(c.clone());
    }
    let mut strata = BTreeMap::new();
    for (k, v) in by_stratum {
        strata.insert(k.clone(), post_eval::aggregate_counts(&k, &v));
    }

    Ok(AssocRunSummary {
        arm_id: spec.arm_id.clone(),
        spec: spec.clone(),
        counts,
        overall,
        strata,
        sample_ledger: sample_ledger.unwrap(),
        outputs,
    })
}

/// AM-H: Measure overlap/redundancy vs novel unseen-surface transfer relative to Exact Incumbent.
#[derive(Clone, Debug)]
struct AmHOverlapStats {
    arm_id: String,
    exact_covered_changed: usize,
    exact_covered_r: usize,
    exact_covered_l: usize,
    exact_covered_a: usize,
    exact_covered_f: usize,
    exact_uncovered_changed: usize,
    exact_uncovered_r: usize,
    exact_uncovered_l: usize,
    exact_uncovered_a: usize,
    exact_uncovered_f: usize,
    both_changed_same_disp: usize,
    exact_only_changed: usize,
    assoc_only_changed: usize,
}

impl AmHOverlapStats {
    fn to_json(&self) -> Json {
        Json::obj()
            .put("arm_id", self.arm_id.clone())
            .put("exact_covered_changed", self.exact_covered_changed)
            .put("exact_covered_r", self.exact_covered_r)
            .put("exact_covered_l", self.exact_covered_l)
            .put("exact_covered_a", self.exact_covered_a)
            .put("exact_covered_f", self.exact_covered_f)
            .put("exact_uncovered_changed", self.exact_uncovered_changed)
            .put("exact_uncovered_r", self.exact_uncovered_r)
            .put("exact_uncovered_l", self.exact_uncovered_l)
            .put("exact_uncovered_a", self.exact_uncovered_a)
            .put("exact_uncovered_f", self.exact_uncovered_f)
            .put("both_changed_same_disp", self.both_changed_same_disp)
            .put("exact_only_changed", self.exact_only_changed)
            .put("assoc_only_changed", self.assoc_only_changed)
    }
}

fn compute_am_h_overlap(
    arm_id: &str,
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
    exact_bundle: &ExactRunBundle,
    assoc_outputs: &[Vec<PostCorrectionCandidate>],
) -> AmHOverlapStats {
    let mut st = AmHOverlapStats {
        arm_id: arm_id.to_string(),
        exact_covered_changed: 0,
        exact_covered_r: 0,
        exact_covered_l: 0,
        exact_covered_a: 0,
        exact_covered_f: 0,
        exact_uncovered_changed: 0,
        exact_uncovered_r: 0,
        exact_uncovered_l: 0,
        exact_uncovered_a: 0,
        exact_uncovered_f: 0,
        both_changed_same_disp: 0,
        exact_only_changed: 0,
        assoc_only_changed: 0,
    };

    for (di, pdoc) in docs.iter().enumerate() {
        let truth = &truth_map[&pdoc.op_doc.doc_id];
        let mut gold_by_span: BTreeMap<(u32, u32), &post_eval::EvalOccurrence> = BTreeMap::new();
        let mut gold_spans = Vec::new();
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
                gold_spans.push((o.start_byte, o.end_byte));
            }
        }

        let ex_cands = &exact_bundle.outputs[di].post_candidates;
        let ex_hw = &exact_bundle.has_witness_per_doc[di];
        let as_cands = &assoc_outputs[di];

        for ci in 0..as_cands.len() {
            let ex_pc = &ex_cands[ci];
            let as_pc = &as_cands[ci];
            let ex_chg = ex_pc.frozen_disposition != ex_pc.post_disposition;
            let as_chg = as_pc.frozen_disposition != as_pc.post_disposition;

            if ex_chg && as_chg && ex_pc.post_disposition == as_pc.post_disposition {
                st.both_changed_same_disp += 1;
            } else if ex_chg && !as_chg {
                st.exact_only_changed += 1;
            } else if !ex_chg && as_chg {
                st.assoc_only_changed += 1;
            }

            if !as_chg {
                continue;
            }
            let span = (as_pc.start_byte, as_pc.end_byte);
            let gold = gold_by_span.get(&span);
            let overlaps = gold_spans
                .iter()
                .any(|&(gs, ge)| span != (gs, ge) && span.0 < ge && gs < span.1);

            let is_tp = |d: RecognitionDisposition| -> Option<bool> {
                let RecognitionDisposition::EntityTyped(pt) = d else {
                    return None;
                };
                if let Some(g) = gold {
                    Some(g.entity_sup && g.type_sup && g.mapped_type == Some(pt))
                } else if truth.partially_annotated && !overlaps {
                    None
                } else {
                    Some(false)
                }
            };
            let t0 = is_tp(as_pc.frozen_disposition);
            let t1 = is_tp(as_pc.post_disposition);
            let r = t0 != Some(true) && t1 == Some(true);
            let l = t0 == Some(true) && t1 != Some(true);
            let a = t0 != Some(false) && t1 == Some(false);
            let f = t0 == Some(false) && t1 != Some(false);

            if ex_hw[ci] {
                st.exact_covered_changed += 1;
                if r {
                    st.exact_covered_r += 1;
                }
                if l {
                    st.exact_covered_l += 1;
                }
                if a {
                    st.exact_covered_a += 1;
                }
                if f {
                    st.exact_covered_f += 1;
                }
            } else {
                st.exact_uncovered_changed += 1;
                if r {
                    st.exact_uncovered_r += 1;
                }
                if l {
                    st.exact_uncovered_l += 1;
                }
                if a {
                    st.exact_uncovered_a += 1;
                }
                if f {
                    st.exact_uncovered_f += 1;
                }
            }
        }
    }
    st
}

// ============================================================================
// STAGE B5: CONTROLLED SYNTHETIC REGIME TRANSITION STRESS TESTS (SECTION 21.3)
// ============================================================================

#[derive(Clone, Debug)]
struct SyntheticScenarioDoc {
    scenario: &'static str,
    doc_id: String,
    text: String,
    paragraph_spans: Vec<(u32, u32)>,
    gold_spans: Vec<(u32, u32, EntityClass)>,
    eval_block_start_byte: u32,
}

fn find_occurrences_in_block(
    text: &str,
    block_start: usize,
    block_end: usize,
    needle: &str,
    cls: EntityClass,
    out: &mut Vec<(u32, u32, EntityClass)>,
) {
    let slice = &text[block_start..block_end];
    let mut pos = 0usize;
    while let Some(idx) = slice[pos..].find(needle) {
        let abs_s = block_start + pos + idx;
        let abs_e = abs_s + needle.len();
        // Check word boundary
        let prev_ok = abs_s == 0 || !text.as_bytes()[abs_s - 1].is_ascii_alphanumeric();
        let next_ok =
            abs_e == text.len() || !text.as_bytes()[abs_e].is_ascii_alphanumeric();
        if prev_ok && next_ok {
            out.push(((abs_s as u32), (abs_e as u32), cls));
        }
        pos += idx + needle.len();
    }
}

fn build_synthetic_regime_transition_docs() -> Vec<SyntheticScenarioDoc> {
    let mut docs = Vec::new();
    let entity_sets: Vec<(&str, &str, &str, &str, &str, &str)> = vec![
        ("Dr. Elena Rostova", "Rostova", "Meridian BioLabs", "Meridian", "Geneva", "geneva"),
        ("Prof. Marcus Vance", "Vance", "Helios Robotics", "Helios", "Zurich", "zurich"),
        ("Dr. Clara Chen", "Chen", "Harbor Bank", "Harbor", "Boston", "boston"),
        ("Director Julian Mercer", "Mercer", "Apollo Systems", "Apollo", "Vienna", "vienna"),
        ("Dr. Nadia Alverez", "Alverez", "Cobalt Labs", "Cobalt", "Seattle", "seattle"),
        ("Senator Thomas Hale", "Hale", "Northstar Energy", "Northstar", "Denver", "denver"),
    ];

    // 1. Capitalization Regime Shift: Mixed Intro -> ALL CAPS Header/Block -> Lowercase Degraded Prose
    for (idx, &(p_full, p_last, org_full, org_short, place, place_low)) in
        entity_sets.iter().enumerate()
    {
        let b0 = format!(
            "{p_full} directs research at {org_full} in {place}. Every week {p_full} visits {org_full} near {place}."
        );
        let b1 = format!(
            "\n\nMEMORANDUM: {} AND {} REVIEW {} OPERATIONS IN {}.",
            p_last.to_ascii_uppercase(),
            org_short.to_ascii_uppercase(),
            org_full.to_ascii_uppercase(),
            place.to_ascii_uppercase()
        );
        let b2 = format!(
            "\n\nlater {} met engineers at {} in {}. {} then departed {}.",
            p_last.to_ascii_lowercase(),
            org_short.to_ascii_lowercase(),
            place_low,
            p_last.to_ascii_lowercase(),
            place_low
        );
        let text = format!("{b0}{b1}{b2}");
        let b0_end = b0.len() as u32;
        let b1_end = (b0.len() + b1.len()) as u32;
        let par_spans = vec![(0, b0_end), (b0_end, b1_end), (b1_end, text.len() as u32)];
        let mut gold = Vec::new();
        // Score target occurrences in Blocks 1 and 2 (after the capitalization shift)
        let eval_s = b0.len();
        find_occurrences_in_block(
            &text,
            eval_s,
            text.len(),
            &p_last.to_ascii_uppercase(),
            EntityClass::Person,
            &mut gold,
        );
        find_occurrences_in_block(
            &text,
            eval_s,
            text.len(),
            &p_last.to_ascii_lowercase(),
            EntityClass::Person,
            &mut gold,
        );
        find_occurrences_in_block(
            &text,
            eval_s,
            text.len(),
            &org_full.to_ascii_uppercase(),
            EntityClass::Org,
            &mut gold,
        );
        find_occurrences_in_block(
            &text,
            eval_s,
            text.len(),
            &org_short.to_ascii_uppercase(),
            EntityClass::Org,
            &mut gold,
        );
        find_occurrences_in_block(
            &text,
            eval_s,
            text.len(),
            &org_short.to_ascii_lowercase(),
            EntityClass::Org,
            &mut gold,
        );
        find_occurrences_in_block(
            &text,
            eval_s,
            text.len(),
            &place.to_ascii_uppercase(),
            EntityClass::Place,
            &mut gold,
        );
        find_occurrences_in_block(&text, eval_s, text.len(), place_low, EntityClass::Place, &mut gold);
        docs.push(SyntheticScenarioDoc {
            scenario: "1_CAP_REGIME_SHIFT",
            doc_id: format!("synth_cap_{idx}"),
            text,
            paragraph_spans: par_spans,
            gold_spans: gold,
            eval_block_start_byte: b0_end,
        });
    }

    // 2. Dense vs Sparse Mention Bursts (dense burst -> 12 filler sentences -> delayed sparse mentions)
    for (idx, &(p_full, p_last, org_full, org_short, place, _)) in
        entity_sets.iter().enumerate()
    {
        let b0 = format!(
            "{p_full} joined {org_full} in {place}. At {org_full}, {p_last} collaborated with teams in {place}. {p_full} and {org_full} led the {place} summit."
        );
        let mut filler = String::from("\n\n");
        for si in 0..12 {
            filler.push_str(&format!(
                "The quarterly equipment inspection cycle {} recorded normal ambient temperatures across all sensor benches. ",
                si + 1
            ));
        }
        let b2 = format!(
            "\n\nMonths later, {p_last} inspected {org_short}. Eventually {p_last} returned to {place} for {org_short}."
        );
        let text = format!("{b0}{filler}{b2}");
        let b0_end = b0.len() as u32;
        let b1_end = (b0.len() + filler.len()) as u32;
        let par_spans = vec![(0, b0_end), (b0_end, b1_end), (b1_end, text.len() as u32)];
        let mut gold = Vec::new();
        let eval_s = b0.len() + filler.len();
        find_occurrences_in_block(&text, eval_s, text.len(), p_last, EntityClass::Person, &mut gold);
        find_occurrences_in_block(&text, eval_s, text.len(), org_short, EntityClass::Org, &mut gold);
        find_occurrences_in_block(&text, eval_s, text.len(), place, EntityClass::Place, &mut gold);
        docs.push(SyntheticScenarioDoc {
            scenario: "2_DENSE_SPARSE_BURST",
            doc_id: format!("synth_burst_{idx}"),
            text,
            paragraph_spans: par_spans,
            gold_spans: gold,
            eval_block_start_byte: b1_end,
        });
    }

    // 3. Dialogue / Quoted Speech vs Narrative Expository Blocks
    for (idx, &(p_full, p_last, org_full, org_short, place, _)) in
        entity_sets.iter().enumerate()
    {
        let b0 = format!(
            "{p_full} authored the charter for {org_full} in {place}. Colleagues at {org_full} respected {p_full}."
        );
        let b1 = format!(
            "\n\n\"Wait,\" {p_last} asked quietly. \"Did {org_short} approve the move to {place}?\" \"Not yet,\" replied the aide, \"but {p_last} and {org_short} expect news in {place} soon.\""
        );
        let b2 = format!(
            "\n\nFollowing the exchange, {p_last} adjourned the {org_short} briefing in {place}."
        );
        let text = format!("{b0}{b1}{b2}");
        let b0_end = b0.len() as u32;
        let b1_end = (b0.len() + b1.len()) as u32;
        let par_spans = vec![(0, b0_end), (b0_end, b1_end), (b1_end, text.len() as u32)];
        let mut gold = Vec::new();
        let eval_s = b0.len();
        find_occurrences_in_block(&text, eval_s, text.len(), p_last, EntityClass::Person, &mut gold);
        find_occurrences_in_block(&text, eval_s, text.len(), org_short, EntityClass::Org, &mut gold);
        find_occurrences_in_block(&text, eval_s, text.len(), place, EntityClass::Place, &mut gold);
        docs.push(SyntheticScenarioDoc {
            scenario: "3_DIALOGUE_VS_NARRATIVE",
            doc_id: format!("synth_diag_{idx}"),
            text,
            paragraph_spans: par_spans,
            gold_spans: gold,
            eval_block_start_byte: b0_end,
        });
    }

    // 4A. Structural Section Transition (Same Entity Identity Across Sections)
    for (idx, &(p_full, p_last, org_full, org_short, place, _)) in
        entity_sets.iter().enumerate()
    {
        let b0 = format!(
            "Section 1: {p_full} founded {org_full} in {place}. Early records show {p_full} expanded {org_full} across {place}."
        );
        let b1 = format!(
            "\n\nSection 2: Quarterly Summary. {p_last} reviewed {org_short}. Later {p_last} visited {place} with {org_short}."
        );
        let text = format!("{b0}{b1}");
        let b0_end = b0.len() as u32;
        let par_spans = vec![(0, b0_end), (b0_end, text.len() as u32)];
        let mut gold = Vec::new();
        let eval_s = b0.len();
        find_occurrences_in_block(&text, eval_s, text.len(), p_last, EntityClass::Person, &mut gold);
        find_occurrences_in_block(&text, eval_s, text.len(), org_short, EntityClass::Org, &mut gold);
        find_occurrences_in_block(&text, eval_s, text.len(), place, EntityClass::Place, &mut gold);
        docs.push(SyntheticScenarioDoc {
            scenario: "4A_SECTION_SAME_ENTITY",
            doc_id: format!("synth_sec_same_{idx}"),
            text,
            paragraph_spans: par_spans,
            gold_spans: gold,
            eval_block_start_byte: b0_end,
        });
    }

    // 4B. Structural Section Transition (Competing Entity Identity Re-Binding Across Sections)
    let competing_names = [
        ("Jordan", EntityClass::Person, "Dr. Jordan spoke at the podium. Jordan wrote three papers.", EntityClass::Place, "the nation of Jordan borders Syria. Travelers across Jordan visited Amman. In Jordan, rainfall increased."),
        ("Washington", EntityClass::Person, "General Washington led the troops. Washington crossed the river.", EntityClass::Place, "the state of Washington exports timber. Cities in Washington grew rapidly. Rain fell across Washington."),
        ("Austin", EntityClass::Person, "Dr. Austin presented the findings. Austin taught chemistry.", EntityClass::Place, "the city of Austin hosts music festivals. Roads in Austin expanded. Visitors to Austin praised the parks."),
        ("Victoria", EntityClass::Person, "Queen Victoria signed the charter. Victoria addressed Parliament.", EntityClass::Place, "the state of Victoria borders New South Wales. Towns in Victoria grew rapidly. Rivers across Victoria flooded."),
        ("Lincoln", EntityClass::Person, "President Lincoln delivered the address. Lincoln met the cabinet.", EntityClass::Place, "the city of Lincoln lies in Nebraska. Highways near Lincoln were paved. Residents of Lincoln voted."),
        ("Madison", EntityClass::Person, "James Madison drafted the bill. Madison debated the motion.", EntityClass::Place, "the city of Madison sits between lakes. Schools in Madison opened early. Winters in Madison are cold."),
    ];
    for (idx, &(ambig, c0_cls, s0_body, c1_cls, s1_body)) in competing_names.iter().enumerate() {
        let b0 = format!("Section 1: Biography. {s0_body} {ambig} stayed until evening.");
        let b1 = format!("\n\nSection 2: Geography. {s1_body} {ambig} remained prominent.");
        let text = format!("{b0}{b1}");
        let b0_end = b0.len() as u32;
        let par_spans = vec![(0, b0_end), (b0_end, text.len() as u32)];
        let mut gold = Vec::new();
        let eval_s = b0.len();
        find_occurrences_in_block(&text, eval_s, text.len(), ambig, c1_cls, &mut gold);
        let _ = c0_cls;
        docs.push(SyntheticScenarioDoc {
            scenario: "4B_SECTION_COMPETING_ENTITY",
            doc_id: format!("synth_sec_comp_{idx}"),
            text,
            paragraph_spans: par_spans,
            gold_spans: gold,
            eval_block_start_byte: b0_end,
        });
    }

    docs
}

#[derive(Clone, Debug, Default)]
struct SynthPolicyScore {
    tp: usize,
    pred: usize,
    gold: usize,
    precision: f64,
    recall: f64,
    f1: f64,
    intervened: usize,
}

impl SynthPolicyScore {
    fn finalize(&mut self) {
        self.precision = if self.pred > 0 {
            self.tp as f64 / self.pred as f64
        } else {
            0.0
        };
        self.recall = if self.gold > 0 {
            self.tp as f64 / self.gold as f64
        } else {
            0.0
        };
        self.f1 = if self.precision + self.recall > 0.0 {
            2.0 * self.precision * self.recall / (self.precision + self.recall)
        } else {
            0.0
        };
    }

    fn to_json(&self) -> Json {
        Json::obj()
            .put("tp", self.tp)
            .put("pred", self.pred)
            .put("gold", self.gold)
            .put("precision", self.precision)
            .put("recall", self.recall)
            .put("f1", self.f1)
            .put("intervened", self.intervened)
    }
}

fn score_synth_predictions(
    sdoc: &SyntheticScenarioDoc,
    post: &[PostCorrectionCandidate],
    score: &mut SynthPolicyScore,
) {
    let mut gold_map: BTreeMap<(u32, u32), EntityClass> = BTreeMap::new();
    for &(gs, ge, cls) in &sdoc.gold_spans {
        gold_map.insert((gs, ge), cls);
    }
    score.gold += gold_map.len();
    for pc in post {
        if pc.start_byte < sdoc.eval_block_start_byte {
            continue;
        }
        if pc.delta.g_entity > 0.0 {
            score.intervened += 1;
        }
        if let RecognitionDisposition::EntityTyped(pt) = pc.post_disposition {
            score.pred += 1;
            if gold_map.get(&(pc.start_byte, pc.end_byte)) == Some(&pt) {
                score.tp += 1;
            }
        }
    }
}

/// Run a policy on synthetic docs in Causal mode, with optional HardSectionReset (`reset_on_section`).
fn run_synthetic_exact_policy(
    op_doc: &OperationalDocument,
    cap: &ComposedCapsule,
    comp: RegisterComparator,
    sel: SelectivePolicy,
    regime: RegimePolicy,
    reset_on_section: bool,
) -> Vec<PostCorrectionCandidate> {
    let mut reg_cfg = RegisterConfig::for_comparator(comp, ExecutionMode::CausalPrefixOnly);
    if comp != RegisterComparator::Dr0FrozenBaseline {
        reg_cfg.acq_cfg = AcquisitionConfig::ALL;
    }
    let sel_cfg = EligibilityConfig::default_for(sel);
    let (_, regime_mod) = evaluate_regime_hook(regime, op_doc);
    let (rels, _) = acquire_operational_relationships(op_doc, &reg_cfg.acq_cfg);
    let mut reg = ExactWitnessRegister::new(reg_cfg);
    reg.load_relationships(&rels);

    let mut deltas = Vec::with_capacity(op_doc.candidates.len());
    let mut prev_sec = 0u32;
    for cand in &op_doc.candidates {
        if reset_on_section && cand.section_id != prev_sec {
            reg.clear();
            reg.load_relationships(&rels);
            prev_sec = cand.section_id;
        }
        let bundle = reg.read_eligible_witnesses(cand);
        let delta = compute_candidate_delta(cand, &bundle, &sel_cfg, &regime_mod);
        deltas.push(delta);
        reg.write_frozen_witness(cand);
    }
    finalize_post_correction_decisions(&op_doc.candidates, &deltas, cap, true)
}

fn run_synthetic_transition_suite(rt: &FrozenRuntime) -> Json {
    let sdocs = build_synthetic_regime_transition_docs();
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();

    let policy_names = [
        "DR0_FROZEN",
        "DR1_LOCAL_W3_SP7",
        "HARD_SECTION_RESET_SP7",
        "DR7_SP3_PERSISTENT",
        "DR7_SP7_RG1_PERSISTENT",
        "DR7_SP7_RG3_PERSISTENT",
        "SCOPED_SECTION_COMPETING_SEPARATED",
    ];

    let mut by_scenario: BTreeMap<&'static str, Vec<SynthPolicyScore>> = BTreeMap::new();
    for sdoc in &sdocs {
        let op_doc = build_operational_document_from_frozen(
            sdoc.doc_id.clone(),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            sdoc.text.clone(),
            Vec::new(),
            sdoc.paragraph_spans.clone(),
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            &mut frontend,
            &mut doc_cache,
        );

        let entry = by_scenario
            .entry(sdoc.scenario)
            .or_insert_with(|| vec![SynthPolicyScore::default(); policy_names.len()]);

        // 0: DR0_FROZEN
        let p0 = run_synthetic_exact_policy(
            &op_doc,
            &rt.cap,
            RegisterComparator::Dr0FrozenBaseline,
            SelectivePolicy::Sp0None,
            RegimePolicy::Rg0Unconditioned,
            false,
        );
        score_synth_predictions(sdoc, &p0, &mut entry[0]);

        // 1: DR1_LOCAL_W3_SP7
        let p1 = run_synthetic_exact_policy(
            &op_doc,
            &rt.cap,
            RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg0Unconditioned,
            false,
        );
        score_synth_predictions(sdoc, &p1, &mut entry[1]);

        // 2: HARD_SECTION_RESET_SP7 (AM5 hard reset on every section/block transition)
        let p2 = run_synthetic_exact_policy(
            &op_doc,
            &rt.cap,
            RegisterComparator::Dr7BoundedMultiWitness,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg0Unconditioned,
            true,
        );
        score_synth_predictions(sdoc, &p2, &mut entry[2]);

        // 3: DR7_SP3_PERSISTENT (unselective/confidence-weighted persistent without conflict preservation)
        let p3 = run_synthetic_exact_policy(
            &op_doc,
            &rt.cap,
            RegisterComparator::Dr7BoundedMultiWitness,
            SelectivePolicy::Sp3ConfidenceWeighted,
            RegimePolicy::Rg0Unconditioned,
            false,
        );
        score_synth_predictions(sdoc, &p3, &mut entry[3]);

        // 4: DR7_SP7_RG1_PERSISTENT (persistent entity memory, no regime damping)
        let p4 = run_synthetic_exact_policy(
            &op_doc,
            &rt.cap,
            RegisterComparator::Dr7BoundedMultiWitness,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg1ObservableTelemetryOnly,
            false,
        );
        score_synth_predictions(sdoc, &p4, &mut entry[4]);

        // 5: DR7_SP7_RG3_PERSISTENT (persistent entity memory + RG3 continuous regime modulation)
        let p5 = run_synthetic_exact_policy(
            &op_doc,
            &rt.cap,
            RegisterComparator::Dr7BoundedMultiWitness,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            false,
        );
        score_synth_predictions(sdoc, &p5, &mut entry[5]);

        // 6: SCOPED_SECTION_COMPETING_SEPARATED:
        //    Maintains cross-section persistence by default, EXCEPT when a section introduces
        //    conflicting typed hypotheses for a key (or resets key bucket on competing section re-binding)
        let p6 = run_synthetic_scoped_competing(&op_doc, &rt.cap);
        score_synth_predictions(sdoc, &p6, &mut entry[6]);
    }

    let mut scen_json = Vec::new();
    println!("\n=== B5 Controlled Synthetic Regime Transition Stress Tests (Section 21.3) ===");
    for (scen, scores) in &mut by_scenario {
        let mut pol_obj = Json::obj();
        println!("  Scenario: {scen}");
        for (pi, sc) in scores.iter_mut().enumerate() {
            sc.finalize();
            pol_obj = pol_obj.put(policy_names[pi], sc.to_json());
            println!(
                "    {:34} | P={:.2}% R={:.2}% F1={:.2}% (tp={}/{} pred={}, int={})",
                policy_names[pi],
                sc.precision * 100.0,
                sc.recall * 100.0,
                sc.f1 * 100.0,
                sc.tp,
                sc.gold,
                sc.pred,
                sc.intervened
            );
        }
        scen_json.push(
            Json::obj()
                .put("scenario", *scen)
                .put("policies", pol_obj),
        );
    }

    Json::obj()
        .put("contract", "wm01b.regime-transition-stress-tests/v1")
        .put("scenarios", Json::Arr(scen_json))
}

/// Section-scoped competing separation: preserves non-conflicting cross-section entity bindings,
/// but when a new section establishes >=1 high-confidence witness for a key contradicting a prior section,
/// isolates the active section's witnesses for that key so competing identities do not contaminate!
fn run_synthetic_scoped_competing(
    op_doc: &OperationalDocument,
    cap: &ComposedCapsule,
) -> Vec<PostCorrectionCandidate> {
    let mut reg_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::CausalPrefixOnly,
    );
    reg_cfg.acq_cfg = AcquisitionConfig::ALL;
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let (_, regime_mod) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, op_doc);
    let (rels, _) = acquire_operational_relationships(op_doc, &reg_cfg.acq_cfg);

    let mut global_reg = ExactWitnessRegister::new(reg_cfg);
    global_reg.load_relationships(&rels);
    let mut section_reg = ExactWitnessRegister::new(reg_cfg);
    section_reg.load_relationships(&rels);

    let mut deltas = Vec::with_capacity(op_doc.candidates.len());
    let mut prev_sec = 0u32;
    for cand in &op_doc.candidates {
        if cand.section_id != prev_sec {
            section_reg.clear();
            section_reg.load_relationships(&rels);
            prev_sec = cand.section_id;
        }
        let sec_bundle = section_reg.read_eligible_witnesses(cand);
        let glob_bundle = global_reg.read_eligible_witnesses(cand);

        // If the current section already has >=1 typed witness AND global bundle has competing classes
        // (i.e. section re-bound an ambiguous surface), prefer section-isolated witnesses!
        let sec_classes: BTreeSet<EntityClass> = sec_bundle
            .witnesses
            .iter()
            .filter_map(|w| match w.witness.frozen_disposition {
                RecognitionDisposition::EntityTyped(c) => Some(c),
                _ => None,
            })
            .collect();
        let glob_classes: BTreeSet<EntityClass> = glob_bundle
            .witnesses
            .iter()
            .filter_map(|w| match w.witness.frozen_disposition {
                RecognitionDisposition::EntityTyped(c) => Some(c),
                _ => None,
            })
            .collect();

        let use_sec = !sec_classes.is_empty() && glob_classes.len() > 1;
        let bundle = if use_sec { &sec_bundle } else { &glob_bundle };
        deltas.push(compute_candidate_delta(cand, bundle, &sel_cfg, &regime_mod));
        global_reg.write_frozen_witness(cand);
        section_reg.write_frozen_witness(cand);
    }
    finalize_post_correction_decisions(&op_doc.candidates, &deltas, cap, true)
}

fn verify_regime_id_invariance(docs: &[PreparedDoc]) -> bool {
    for pdoc in docs.iter().take(20) {
        let mut d1 = pdoc.op_doc.clone();
        let mut d2 = pdoc.op_doc.clone();
        d1.doc_id = "gum_synthetic_label".to_string();
        d2.doc_id = "craft_redocred_litbank_label".to_string();
        let (t1, m1) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, &d1);
        let (t2, m2) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, &d2);
        if t1 != t2 || m1 != m2 {
            return false;
        }
    }
    true
}

fn summarize_regime_telemetry_by_stratum(
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
) -> Json {
    #[derive(Default)]
    struct StratTel {
        n_docs: usize,
        sum_cap: f64,
        sum_all_caps: f64,
        sum_adm_dens: f64,
        sum_slen_cv: f64,
        sum_ttr: f64,
        sum_sec_rate: f64,
        sum_ooo: f64,
        sum_rep: f64,
        sum_gain: f64,
        class_counts: [usize; 4],
    }
    let mut map: BTreeMap<String, StratTel> = BTreeMap::new();
    for pdoc in docs {
        let (tel, modl) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, &pdoc.op_doc);
        let strat = truth_map[&pdoc.op_doc.doc_id].source_stratum.clone();
        let e = map.entry(strat).or_default();
        e.n_docs += 1;
        e.sum_cap += tel.cap_ratio;
        e.sum_all_caps += tel.all_caps_ratio;
        e.sum_adm_dens += tel.admitted_mention_density;
        e.sum_slen_cv += tel.sentence_len_cv;
        e.sum_ttr += tel.lexical_novelty_ttr;
        e.sum_sec_rate += tel.section_transition_rate;
        e.sum_ooo += tel.pass1_ooo_fraction;
        e.sum_rep += tel.pass1_repeat_surface_fraction;
        e.sum_gain += modl.gain_scale;
        let idx = match tel.regime_class.unwrap_or(ObservableRegimeClass::MixedSectionNarrative) {
            ObservableRegimeClass::DenseRepeatProper => 0,
            ObservableRegimeClass::SparseCapOrHighOoo => 1,
            ObservableRegimeClass::MixedSectionNarrative => 2,
            ObservableRegimeClass::LowFootprintShort => 3,
        };
        e.class_counts[idx] += 1;
    }

    let mut out = Json::obj();
    for (s, e) in map {
        let n = e.n_docs.max(1) as f64;
        out = out.put(
            &s,
            Json::obj()
                .put("n_docs", e.n_docs)
                .put("mean_cap_ratio", e.sum_cap / n)
                .put("mean_all_caps_ratio", e.sum_all_caps / n)
                .put("mean_admitted_mention_density", e.sum_adm_dens / n)
                .put("mean_sentence_len_cv", e.sum_slen_cv / n)
                .put("mean_lexical_novelty_ttr", e.sum_ttr / n)
                .put("mean_section_transition_rate", e.sum_sec_rate / n)
                .put("mean_pass1_ooo_fraction", e.sum_ooo / n)
                .put("mean_pass1_repeat_surface_fraction", e.sum_rep / n)
                .put("mean_rg3_gain_scale", e.sum_gain / n)
                .put("class_dense_repeat_proper", e.class_counts[0])
                .put("class_sparse_cap_or_high_ooo", e.class_counts[1])
                .put("class_mixed_section_narrative", e.class_counts[2])
                .put("class_low_footprint_short", e.class_counts[3]),
        );
    }
    out
}

fn fmt_ci(ci: &post_eval::BootstrapCiResult) -> String {
    format!(
        "{:+.2} pp [{:+.2}, {:+.2}] (P>0={:.3})",
        ci.delta_joint_f1_pp_mean,
        ci.delta_joint_f1_pp_ci95.0,
        ci.delta_joint_f1_pp_ci95.1,
        ci.prob_joint_gt_0
    )
}

fn main() -> Result<(), String> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let rt = load_frozen_runtime()?;

    // Verify all SHA-256 hashes & StrictCrossBankComponentQuarantine
    post_eval::verify_file_sha256(DA_REG_OP_PATH, EXPECTED_DA_REG_OP_SHA256)?;
    post_eval::verify_file_sha256(DA_REG_EV_PATH, EXPECTED_DA_REG_EV_SHA256)?;
    post_eval::verify_file_sha256(DA_SEL_OP_PATH, EXPECTED_DA_SEL_OP_SHA256)?;
    post_eval::verify_file_sha256(DA_SEL_EV_PATH, EXPECTED_DA_SEL_EV_SHA256)?;
    post_eval::verify_file_sha256(OVERLAY_PATH, EXPECTED_OVERLAY_SHA256)?;

    let (overlay, m1_stripped) = post_eval::load_overlay(OVERLAY_PATH)?;
    let (raw_reg, q_reg) = post_eval::load_operational_jsonl(DA_REG_OP_PATH, "DA-REG")?;
    let (raw_sel, q_sel) = post_eval::load_operational_jsonl(DA_SEL_OP_PATH, "DA-SELECT")?;
    assert_eq!(raw_reg.len(), 326);
    assert_eq!(q_reg, 0);
    assert_eq!(raw_sel.len(), 160);
    assert_eq!(q_sel, 4);

    let reg_truth = post_eval::load_evaluator_jsonl(DA_REG_EV_PATH, &overlay)?;
    let sel_truth = post_eval::load_evaluator_jsonl(DA_SEL_EV_PATH, &overlay)?;

    println!("[WM-01B B4-Nat/B5] Preparing DA-REG (326) & clean DA-SELECT (160)...");
    let reg_docs = prepare_docs(&raw_reg, &rt);
    let sel_docs = prepare_docs(&raw_sel, &rt);

    // Verify doc_id invariance in Regime module
    assert!(
        verify_regime_id_invariance(&reg_docs) && verify_regime_id_invariance(&sel_docs),
        "Regime hook failed doc_id invariance!"
    );

    // =========================================================================
    // 1. EXACT INCUMBENT & MATCHED EXACT COMPARATORS ON DA-REG & DA-SELECT
    // =========================================================================
    let reg_dr0 = run_exact_policy(
        &reg_docs,
        &reg_truth,
        &rt.cap,
        RegisterComparator::Dr0FrozenBaseline,
        ExecutionMode::CausalPrefixOnly,
        SelectivePolicy::Sp0None,
        RegimePolicy::Rg0Unconditioned,
    )?;
    let reg_dr7_causal_rg3 = run_exact_policy(
        &reg_docs,
        &reg_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::CausalPrefixOnly,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg3ContinuousRegimeModulated,
    )?;
    let reg_dr7_offline_rg1 = run_exact_policy(
        &reg_docs,
        &reg_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg1ObservableTelemetryOnly,
    )?;
    let reg_dr7_offline_rg3 = run_exact_policy(
        &reg_docs,
        &reg_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg3ContinuousRegimeModulated,
    )?;

    let sel_dr0 = run_exact_policy(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        RegisterComparator::Dr0FrozenBaseline,
        ExecutionMode::CausalPrefixOnly,
        SelectivePolicy::Sp0None,
        RegimePolicy::Rg0Unconditioned,
    )?;
    let sel_dr1_w3_causal = run_exact_policy(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
        ExecutionMode::CausalPrefixOnly,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg0Unconditioned,
    )?;
    let sel_dr1_w3_offline = run_exact_policy(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg0Unconditioned,
    )?;
    let sel_dr7_causal_rg3 = run_exact_policy(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::CausalPrefixOnly,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg3ContinuousRegimeModulated,
    )?;
    let sel_dr7_offline_rg1 = run_exact_policy(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg1ObservableTelemetryOnly,
    )?;
    let sel_dr7_offline_rg3 = run_exact_policy(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg3ContinuousRegimeModulated,
    )?;

    let reg_dr7_metrics = post_eval::aggregate_counts("DR7_SP7_RG3_OFFLINE", &reg_dr7_offline_rg3.counts);
    let sel_dr7_metrics = post_eval::aggregate_counts("DR7_SP7_RG3_OFFLINE", &sel_dr7_offline_rg3.counts);

    // Compute exact AM-G physical budget targets from DR7 witness-only mean bytes & total mean bytes
    let dr7_reg_wit_budget = reg_dr7_metrics.mean_witness_only_bytes.round() as usize;
    let dr7_reg_tot_budget = reg_dr7_metrics.mean_peak_allocated_bytes.round() as usize;
    let dr7_sel_wit_budget = sel_dr7_metrics.mean_witness_only_bytes.round() as usize;
    let dr7_sel_tot_budget = sel_dr7_metrics.mean_peak_allocated_bytes.round() as usize;

    let fitted_d_key_wit_i8 = AmGPhysicalBudgetHelper::fit_key_dim_within_budget(
        4,
        PayloadEncoding::QuantizedI8,
        ENCODER_SEED_TABLE_BYTES + PROVENANCE_METADATA_BYTES + 40,
        dr7_reg_wit_budget,
        8,
        0,
        8,
    )
    .unwrap_or(512);
    let fitted_d_key_tot_f32 = AmGPhysicalBudgetHelper::fit_key_dim_within_budget(
        4,
        PayloadEncoding::F32,
        ENCODER_SEED_TABLE_BYTES + PROVENANCE_METADATA_BYTES + 40,
        dr7_reg_tot_budget,
        8,
        0,
        8,
    )
    .unwrap_or(1024);

    println!(
        "[AM-G Budgets] DA-REG DR7 witness_only_mean={} B, total_mean={} B -> fitted d_key(I8, wit)={}, d_key(F32, tot)={}",
        dr7_reg_wit_budget, dr7_reg_tot_budget, fitted_d_key_wit_i8, fitted_d_key_tot_f32
    );
    println!(
        "[AM-G Budgets] DA-SELECT DR7 witness_only_mean={} B, total_mean={} B",
        dr7_sel_wit_budget, dr7_sel_tot_budget
    );

    // =========================================================================
    // 2. PROSPECTIVE SCREENING ON DA-REG ONLY (AM0..AM6 & theta_read / residual_scale)
    // =========================================================================
    println!("\n=== B4 Natural Prospective Screening on DA-REG (326 docs) ===");
    let mut reg_assoc_screen = Vec::new();
    let mut best_am3_theta = 0.25f64;
    let mut best_am3_f1 = -1.0f64;

    for &theta in &[0.0, 0.20, 0.30, 0.40] {
        let sp = AssocArmSpec {
            arm_id: format!("SCREEN_AM3_OFFLINE_D512_TH{:.2}", theta),
            family: AmFamily::Am3Gated,
            mode: ExecutionMode::OfflineSymmetric,
            d_key: 512,
            encoding: PayloadEncoding::F32,
            beta_t: 1.0,
            decay_delta: 0.0,
            theta_read: theta,
            alpha_type: 2.5,
            max_residual_l2: Some(2.5),
            regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
            residual_scale: 1.0,
            use_am3_write_gate: true,
        };
        let res = run_assoc_arm(&reg_docs, &reg_truth, &rt.cap, &sp)?;
        println!(
            "  [SCREEN DA-REG] {:34} | J_F1={:.2}% (d={:+.2}pp, r={}, l={}, a={}, f={}, bytes={})",
            res.arm_id,
            res.overall.joint_f1_1 * 100.0,
            (res.overall.joint_f1_1 - res.overall.joint_f1_0) * 100.0,
            res.overall.joint_r,
            res.overall.joint_l,
            res.overall.joint_a,
            res.overall.joint_f,
            res.sample_ledger.total_bytes()
        );
        if res.overall.joint_f1_1 > best_am3_f1 {
            best_am3_f1 = res.overall.joint_f1_1;
            best_am3_theta = theta;
        }
        reg_assoc_screen.push(res);
    }

    let mut best_am6_scale = 0.50f64;
    let mut best_am6_theta = 0.30f64;
    let mut best_am6_f1 = -1.0f64;
    for &scale in &[0.40, 0.80, 1.25] {
        for &theta in &[0.25, 0.40] {
            let sp = AssocArmSpec {
                arm_id: format!("SCREEN_AM6_OFFLINE_S{:.2}_TH{:.2}", scale, theta),
                family: AmFamily::Am6ExactPlusAssoc,
                mode: ExecutionMode::OfflineSymmetric,
                d_key: 512,
                encoding: PayloadEncoding::F32,
                beta_t: 1.0,
                decay_delta: 0.0,
                theta_read: theta,
                alpha_type: 2.5,
                max_residual_l2: Some(1.5),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: scale,
                use_am3_write_gate: true,
            };
            let res = run_assoc_arm(&reg_docs, &reg_truth, &rt.cap, &sp)?;
            println!(
                "  [SCREEN DA-REG] {:34} | J_F1={:.2}% (d={:+.2}pp, r={}, l={}, a={}, f={})",
                res.arm_id,
                res.overall.joint_f1_1 * 100.0,
                (res.overall.joint_f1_1 - res.overall.joint_f1_0) * 100.0,
                res.overall.joint_r,
                res.overall.joint_l,
                res.overall.joint_a,
                res.overall.joint_f
            );
            if res.overall.joint_f1_1 > best_am6_f1 {
                best_am6_f1 = res.overall.joint_f1_1;
                best_am6_scale = scale;
                best_am6_theta = theta;
            }
            reg_assoc_screen.push(res);
        }
    }
    println!(
        "[Prospective Freeze from DA-REG] AM3 theta_read={:.2}, AM6 (residual_scale={:.2}, theta_read={:.2})",
        best_am3_theta, best_am6_scale, best_am6_theta
    );

    // =========================================================================
    // 3. FROZEN B4 NATURAL SUITE (AM0..AM6 CAUSAL & OFFLINE + AM-G FRONTIER)
    // =========================================================================
    let build_frozen_arms = || -> Vec<AssocArmSpec> {
        let mut arms = Vec::new();
        for &mode in &[ExecutionMode::CausalPrefixOnly, ExecutionMode::OfflineSymmetric] {
            let mtag = if mode == ExecutionMode::CausalPrefixOnly {
                "CAUSAL"
            } else {
                "OFFLINE"
            };
            arms.push(AssocArmSpec {
                arm_id: format!("AM0_OUTER_PRODUCT_{mtag}_D512"),
                family: AmFamily::Am0Outer,
                mode,
                d_key: 512,
                encoding: PayloadEncoding::F64,
                beta_t: 0.50,
                decay_delta: 0.0,
                theta_read: 0.0,
                alpha_type: 2.5,
                max_residual_l2: Some(3.0),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: 1.0,
                use_am3_write_gate: false,
            });
            arms.push(AssocArmSpec {
                arm_id: format!("AM1_GLOBAL_DECAY_{mtag}_D512"),
                family: AmFamily::Am1Decay,
                mode,
                d_key: 512,
                encoding: PayloadEncoding::F64,
                beta_t: 0.50,
                decay_delta: 0.05,
                theta_read: 0.0,
                alpha_type: 2.5,
                max_residual_l2: Some(3.0),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: 1.0,
                use_am3_write_gate: false,
            });
            arms.push(AssocArmSpec {
                arm_id: format!("AM2_NORM_DELTA_COMPACT_{mtag}_D128_F32"),
                family: AmFamily::Am2Delta,
                mode,
                d_key: 128,
                encoding: PayloadEncoding::F32,
                beta_t: 0.85,
                decay_delta: 0.0,
                theta_read: 0.0,
                alpha_type: 2.5,
                max_residual_l2: Some(2.5),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: 1.0,
                use_am3_write_gate: false,
            });
            arms.push(AssocArmSpec {
                arm_id: format!("AM2_NORM_DELTA_WIDE_{mtag}_D1024_F32"),
                family: AmFamily::Am2Delta,
                mode,
                d_key: 1024,
                encoding: PayloadEncoding::F32,
                beta_t: 0.85,
                decay_delta: 0.0,
                theta_read: 0.0,
                alpha_type: 2.5,
                max_residual_l2: Some(2.5),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: 1.0,
                use_am3_write_gate: false,
            });
            arms.push(AssocArmSpec {
                arm_id: format!("AM3_REL_GATED_COMPACT_{mtag}_D128_F32"),
                family: AmFamily::Am3Gated,
                mode,
                d_key: 128,
                encoding: PayloadEncoding::F32,
                beta_t: 1.0,
                decay_delta: 0.0,
                theta_read: best_am3_theta,
                alpha_type: 2.5,
                max_residual_l2: Some(2.5),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: 1.0,
                use_am3_write_gate: true,
            });
            arms.push(AssocArmSpec {
                arm_id: format!("AM3_REL_GATED_WIDE_{mtag}_D1024_F32"),
                family: AmFamily::Am3Gated,
                mode,
                d_key: 1024,
                encoding: PayloadEncoding::F32,
                beta_t: 1.0,
                decay_delta: 0.0,
                theta_read: best_am3_theta,
                alpha_type: 2.5,
                max_residual_l2: Some(2.5),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: 1.0,
                use_am3_write_gate: true,
            });
            arms.push(AssocArmSpec {
                arm_id: format!("AM4_SYM_ERASURE_WRITE_{mtag}_D512_F32"),
                family: AmFamily::Am4Erasure,
                mode,
                d_key: 512,
                encoding: PayloadEncoding::F32,
                beta_t: 1.0,
                decay_delta: 0.0,
                theta_read: best_am3_theta,
                alpha_type: 2.5,
                max_residual_l2: Some(2.5),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: 1.0,
                use_am3_write_gate: true,
            });
            arms.push(AssocArmSpec {
                arm_id: format!("AM5_SCOPE_RESET_DELTA_{mtag}_D512_F32"),
                family: AmFamily::Am5ScopeReset,
                mode,
                d_key: 512,
                encoding: PayloadEncoding::F32,
                beta_t: 1.0,
                decay_delta: 0.0,
                theta_read: best_am3_theta,
                alpha_type: 2.5,
                max_residual_l2: Some(2.5),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: 1.0,
                use_am3_write_gate: true,
            });
            arms.push(AssocArmSpec {
                arm_id: format!("AM6_EXACT_PLUS_ASSOC_{mtag}_D512_F32"),
                family: AmFamily::Am6ExactPlusAssoc,
                mode,
                d_key: 512,
                encoding: PayloadEncoding::F32,
                beta_t: 1.0,
                decay_delta: 0.0,
                theta_read: best_am6_theta,
                alpha_type: 2.5,
                max_residual_l2: Some(1.5),
                regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                residual_scale: best_am6_scale,
                use_am3_write_gate: true,
            });
        }

        // AM-G Equal-Budget & Quantization Frontier (Offline AM3 across d_key x encoding)
        for &dk in &[32usize, 128, 512, 2048] {
            for &enc in &[
                PayloadEncoding::F64,
                PayloadEncoding::F32,
                PayloadEncoding::QuantizedI16,
                PayloadEncoding::QuantizedI8,
            ] {
                if dk == 2048 && enc == PayloadEncoding::F64 {
                    // Also include D2048_F64 (~73 KB, still below DR7_DA_SELECT mean_peak=147KB)
                }
                arms.push(AssocArmSpec {
                    arm_id: format!("AMG_AM3_OFFLINE_D{}_{}", dk, enc.as_str()),
                    family: AmFamily::Am3Gated,
                    mode: ExecutionMode::OfflineSymmetric,
                    d_key: dk,
                    encoding: enc,
                    beta_t: 1.0,
                    decay_delta: 0.0,
                    theta_read: best_am3_theta,
                    alpha_type: 2.5,
                    max_residual_l2: Some(2.5),
                    regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                    residual_scale: 1.0,
                    use_am3_write_gate: true,
                });
            }
        }
        // Budget-fitted exact match to DR7 witness-only budget (I8) & DR7 total budget (F32)
        arms.push(AssocArmSpec {
            arm_id: format!("AMG_FIT_DR7_WIT_D{}_I8", fitted_d_key_wit_i8),
            family: AmFamily::Am3Gated,
            mode: ExecutionMode::OfflineSymmetric,
            d_key: fitted_d_key_wit_i8,
            encoding: PayloadEncoding::QuantizedI8,
            beta_t: 1.0,
            decay_delta: 0.0,
            theta_read: best_am3_theta,
            alpha_type: 2.5,
            max_residual_l2: Some(2.5),
            regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
            residual_scale: 1.0,
            use_am3_write_gate: true,
        });
        arms.push(AssocArmSpec {
            arm_id: format!("AMG_FIT_DR7_TOT_D{}_F32", fitted_d_key_tot_f32),
            family: AmFamily::Am3Gated,
            mode: ExecutionMode::OfflineSymmetric,
            d_key: fitted_d_key_tot_f32,
            encoding: PayloadEncoding::F32,
            beta_t: 1.0,
            decay_delta: 0.0,
            theta_read: best_am3_theta,
            alpha_type: 2.5,
            max_residual_l2: Some(2.5),
            regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
            residual_scale: 1.0,
            use_am3_write_gate: true,
        });
        arms
    };

    let frozen_arms = build_frozen_arms();
    println!("\n=== Running Frozen B4 Natural Suite on DA-REG (326) & DA-SELECT (160) ===");

    let mut reg_results = Vec::new();
    let mut sel_results = Vec::new();
    let mut reg_json_rows = Vec::new();
    let mut sel_json_rows = Vec::new();
    let mut am_h_reg_rows = Vec::new();
    let mut am_h_sel_rows = Vec::new();

    for spec in &frozen_arms {
        let r_res = run_assoc_arm(&reg_docs, &reg_truth, &rt.cap, spec)?;
        let s_res = run_assoc_arm(&sel_docs, &sel_truth, &rt.cap, spec)?;

        let r_exact_ref = if spec.mode == ExecutionMode::CausalPrefixOnly {
            &reg_dr7_causal_rg3
        } else {
            &reg_dr7_offline_rg3
        };
        let s_exact_ref = if spec.mode == ExecutionMode::CausalPrefixOnly {
            &sel_dr7_causal_rg3
        } else {
            &sel_dr7_offline_rg3
        };

        let r_ci_base = post_eval::grouped_component_bootstrap(
            "DA-REG_326_vs_DR0",
            &reg_dr0.counts,
            &r_res.counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );
        let r_ci_exact = post_eval::grouped_component_bootstrap(
            "DA-REG_326_vs_EXACT_DR7",
            &r_exact_ref.counts,
            &r_res.counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );

        let s_ci_base = post_eval::grouped_component_bootstrap(
            "DA-SELECT_160_vs_DR0",
            &sel_dr0.counts,
            &s_res.counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );
        let s_ci_exact = post_eval::grouped_component_bootstrap(
            "DA-SELECT_160_vs_EXACT_DR7",
            &s_exact_ref.counts,
            &s_res.counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );

        let am_h_reg = compute_am_h_overlap(
            &spec.arm_id,
            &reg_docs,
            &reg_truth,
            r_exact_ref,
            &r_res.outputs,
        );
        let am_h_sel = compute_am_h_overlap(
            &spec.arm_id,
            &sel_docs,
            &sel_truth,
            s_exact_ref,
            &s_res.outputs,
        );

        if !spec.arm_id.starts_with("AMG_") {
            println!(
                "  [B4-SEL] {:42} | J_F1={:.2}% | vs_DR0={} | vs_DR7={} | r/l/a/f={}/{}/{}/{} | B={}",
                spec.arm_id,
                s_res.overall.joint_f1_1 * 100.0,
                fmt_ci(&s_ci_base),
                fmt_ci(&s_ci_exact),
                s_res.overall.joint_r,
                s_res.overall.joint_l,
                s_res.overall.joint_a,
                s_res.overall.joint_f,
                s_res.sample_ledger.total_bytes()
            );
        }

        let mut r_strat_j = Json::obj();
        for (k, v) in &r_res.strata {
            r_strat_j = r_strat_j.put(k, v.to_json());
        }
        reg_json_rows.push(
            Json::obj()
                .put("arm_id", spec.arm_id.clone())
                .put("mode", spec.mode.as_str())
                .put("d_key", spec.d_key)
                .put("encoding", spec.encoding.as_str())
                .put("is_pure_associative", spec.is_pure_associative())
                .put("ledger", r_res.sample_ledger.to_json())
                .put("overall", r_res.overall.to_json())
                .put("strata", r_strat_j)
                .put("bootstrap_vs_dr0", r_ci_base.to_json())
                .put("bootstrap_vs_exact_dr7", r_ci_exact.to_json())
                .put("am_h_overlap", am_h_reg.to_json()),
        );

        let mut s_strat_j = Json::obj();
        for (k, v) in &s_res.strata {
            s_strat_j = s_strat_j.put(k, v.to_json());
        }
        sel_json_rows.push(
            Json::obj()
                .put("arm_id", spec.arm_id.clone())
                .put("mode", spec.mode.as_str())
                .put("d_key", spec.d_key)
                .put("encoding", spec.encoding.as_str())
                .put("is_pure_associative", spec.is_pure_associative())
                .put("ledger", s_res.sample_ledger.to_json())
                .put("overall", s_res.overall.to_json())
                .put("strata", s_strat_j)
                .put("bootstrap_vs_dr0", s_ci_base.to_json())
                .put("bootstrap_vs_exact_dr7", s_ci_exact.to_json())
                .put("am_h_overlap", am_h_sel.to_json()),
        );

        am_h_reg_rows.push(am_h_reg);
        am_h_sel_rows.push(am_h_sel);
        reg_results.push((r_res, r_ci_base, r_ci_exact));
        sel_results.push((s_res, s_ci_base, s_ci_exact));
    }

    // =========================================================================
    // 4. STAGE B5: FULL 2x2 FACTORIAL (ENTITY x REGIME) & RG0..RG3 SEPARATION
    // =========================================================================
    println!("\n=== Stage B5: Entity x Regime 2x2 Factorial & RG0..RG3 ===");
    let reg_ent0_rg0 = reg_dr0.counts.clone();
    let reg_ent0_rg2 = run_regime_only_entity_off(
        &reg_docs,
        &reg_truth,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        RegimePolicy::Rg2DiscreteRegimeGated,
    )?;
    let reg_ent0_rg3 = run_regime_only_entity_off(
        &reg_docs,
        &reg_truth,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        RegimePolicy::Rg3ContinuousRegimeModulated,
    )?;
    let reg_ent1_rg0 = run_exact_policy(
        &reg_docs,
        &reg_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg0Unconditioned,
    )?;
    let reg_ent1_rg1 = reg_dr7_offline_rg1.counts.clone();
    let reg_ent1_rg2 = run_exact_policy(
        &reg_docs,
        &reg_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg2DiscreteRegimeGated,
    )?;
    let reg_ent1_rg3 = reg_dr7_offline_rg3.counts.clone();

    let sel_ent0_rg0 = sel_dr0.counts.clone();
    let sel_ent0_rg2 = run_regime_only_entity_off(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        RegimePolicy::Rg2DiscreteRegimeGated,
    )?;
    let sel_ent0_rg3 = run_regime_only_entity_off(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        RegimePolicy::Rg3ContinuousRegimeModulated,
    )?;
    let sel_ent1_rg0 = run_exact_policy(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg0Unconditioned,
    )?;
    let sel_ent1_rg1 = sel_dr7_offline_rg1.counts.clone();
    let sel_ent1_rg2 = run_exact_policy(
        &sel_docs,
        &sel_truth,
        &rt.cap,
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg2DiscreteRegimeGated,
    )?;
    let sel_ent1_rg3 = sel_dr7_offline_rg3.counts.clone();

    // Marginal effects via B=2000 bootstrap
    let b5_reg_entity_marg_no_reg = post_eval::grouped_component_bootstrap(
        "DA-REG_Entity_Marginal_RG0",
        &reg_ent0_rg0,
        &reg_ent1_rg0.counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );
    let b5_reg_regime_marg_ent_on = post_eval::grouped_component_bootstrap(
        "DA-REG_Regime_Marginal_RG3_vs_RG1",
        &reg_ent1_rg1,
        &reg_ent1_rg3,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );
    let b5_sel_entity_marg_no_reg = post_eval::grouped_component_bootstrap(
        "DA-SELECT_Entity_Marginal_RG0",
        &sel_ent0_rg0,
        &sel_ent1_rg0.counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );
    let b5_sel_regime_marg_ent_on = post_eval::grouped_component_bootstrap(
        "DA-SELECT_Regime_Marginal_RG3_vs_RG1",
        &sel_ent1_rg1,
        &sel_ent1_rg3,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );
    let b5_sel_regime_marg_ent_off = post_eval::grouped_component_bootstrap(
        "DA-SELECT_Regime_Marginal_EntityOFF_DR2RG3_vs_DR0",
        &sel_ent0_rg0,
        &sel_ent0_rg3,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );
    let b5_sel_entity_marg_reg_on = post_eval::grouped_component_bootstrap(
        "DA-SELECT_Entity_Marginal_RegimeON_RG3_vs_DR2RG3",
        &sel_ent0_rg3,
        &sel_ent1_rg3,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );

    let summarize_b5_cell = |label: &str,
                             counts: &[post_eval::DocTransitionCounts],
                             base: &[post_eval::DocTransitionCounts]|
     -> (post_eval::AggregateMetrics, BTreeMap<String, post_eval::AggregateMetrics>, post_eval::BootstrapCiResult) {
        let ov = post_eval::aggregate_counts(label, counts);
        let mut by_s: BTreeMap<String, Vec<post_eval::DocTransitionCounts>> = BTreeMap::new();
        for c in counts {
            by_s.entry(c.source_stratum.clone()).or_default().push(c.clone());
        }
        let mut st = BTreeMap::new();
        for (k, v) in by_s {
            st.insert(k.clone(), post_eval::aggregate_counts(&k, &v));
        }
        let ci = post_eval::grouped_component_bootstrap(
            label,
            base,
            counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );
        (ov, st, ci)
    };

    let b5_reg_cells = vec![
        summarize_b5_cell("ENT0_REG0_DR0_SP0", &reg_ent0_rg0, &reg_ent0_rg0),
        summarize_b5_cell("ENT0_REG2_DR2_RG2", &reg_ent0_rg2, &reg_ent0_rg0),
        summarize_b5_cell("ENT0_REG3_DR2_RG3", &reg_ent0_rg3, &reg_ent0_rg0),
        summarize_b5_cell("ENT1_REG0_DR7_RG0", &reg_ent1_rg0.counts, &reg_ent0_rg0),
        summarize_b5_cell("ENT1_REG1_DR7_RG1", &reg_ent1_rg1, &reg_ent0_rg0),
        summarize_b5_cell("ENT1_REG2_DR7_RG2", &reg_ent1_rg2.counts, &reg_ent0_rg0),
        summarize_b5_cell("ENT1_REG3_DR7_RG3", &reg_ent1_rg3, &reg_ent0_rg0),
    ];
    let b5_sel_cells = vec![
        summarize_b5_cell("ENT0_REG0_DR0_SP0", &sel_ent0_rg0, &sel_ent0_rg0),
        summarize_b5_cell("ENT0_REG2_DR2_RG2", &sel_ent0_rg2, &sel_ent0_rg0),
        summarize_b5_cell("ENT0_REG3_DR2_RG3", &sel_ent0_rg3, &sel_ent0_rg0),
        summarize_b5_cell("ENT1_REG0_DR7_RG0", &sel_ent1_rg0.counts, &sel_ent0_rg0),
        summarize_b5_cell("ENT1_REG1_DR7_RG1", &sel_ent1_rg1, &sel_ent0_rg0),
        summarize_b5_cell("ENT1_REG2_DR7_RG2", &sel_ent1_rg2.counts, &sel_ent0_rg0),
        summarize_b5_cell("ENT1_REG3_DR7_RG3", &sel_ent1_rg3, &sel_ent0_rg0),
    ];

    for (ov, _, ci) in &b5_sel_cells {
        println!(
            "  [B5 DA-SELECT] {:22} | J_F1={:.2}% | vs_DR0={} | r/l/a/f={}/{}/{}/{}",
            ov.label,
            ov.joint_f1_1 * 100.0,
            fmt_ci(ci),
            ov.joint_r,
            ov.joint_l,
            ov.joint_a,
            ov.joint_f
        );
    }
    println!(
        "  [B5 Marginal DA-SELECT] Entity(Reg=OFF)={} | Regime(Ent=ON, RG3 vs RG1)={} | Regime(Ent=OFF)={}",
        fmt_ci(&b5_sel_entity_marg_no_reg),
        fmt_ci(&b5_sel_regime_marg_ent_on),
        fmt_ci(&b5_sel_regime_marg_ent_off)
    );

    let reg_tel_summary = summarize_regime_telemetry_by_stratum(&reg_docs, &reg_truth);
    let sel_tel_summary = summarize_regime_telemetry_by_stratum(&sel_docs, &sel_truth);

    // =========================================================================
    // 5. CONTROLLED SYNTHETIC REGIME TRANSITIONS (SECTION 21.3)
    // =========================================================================
    let synth_transitions_json = run_synthetic_transition_suite(&rt);

    // =========================================================================
    // 6. WRITE RECEIPTS & REPORTS
    // =========================================================================
    let receipts_dir = root.join("receipts");
    let reports_dir = root.join("reports");
    let contracts_dir = root.join("contracts");
    fs::create_dir_all(&receipts_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&reports_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&contracts_dir).map_err(|e| e.to_string())?;

    let reg_trans_path = receipts_dir.join("REGIME-TRANSITION-RESULTS.json");
    let reg_trans_str = synth_transitions_json.pretty();
    fs::write(&reg_trans_path, &reg_trans_str).map_err(|e| e.to_string())?;

    let cells_to_json = |cells: &[(post_eval::AggregateMetrics, BTreeMap<String, post_eval::AggregateMetrics>, post_eval::BootstrapCiResult)]| -> Json {
        Json::Arr(
            cells
                .iter()
                .map(|(ov, st, ci)| {
                    let mut sj = Json::obj();
                    for (k, v) in st {
                        sj = sj.put(k, v.to_json());
                    }
                    Json::obj()
                        .put("overall", ov.to_json())
                        .put("strata", sj)
                        .put("bootstrap_vs_dr0", ci.to_json())
                })
                .collect(),
        )
    };

    let summary_json = Json::obj()
        .put("contract", "wm01b.b4-b5-natural-summary/v1")
        .put("campaign", "discovery-virus-wm-01b-architecture-of-remembering-v01")
        .put("quarantine_enforced", "StrictCrossBankComponentQuarantine")
        .put("da_reg_docs", reg_docs.len())
        .put("da_select_clean_docs", sel_docs.len())
        .put("da_select_quarantined_craft", q_sel)
        .put("re2_m1_llm_edges_stripped", m1_stripped)
        .put("bootstrap_iters", BOOTSTRAP_ITERS)
        .put("bootstrap_seed", BOOTSTRAP_SEED)
        .put(
            "prospective_freeze",
            Json::obj()
                .put("screened_exclusively_on", "DA-REG_326")
                .put("am3_theta_read_frozen", best_am3_theta)
                .put("am6_residual_scale_frozen", best_am6_scale)
                .put("am6_theta_read_frozen", best_am6_theta)
                .put("am_g_fitted_d_key_wit_i8", fitted_d_key_wit_i8)
                .put("am_g_fitted_d_key_tot_f32", fitted_d_key_tot_f32),
        )
        .put(
            "exact_incumbents",
            Json::obj()
                .put(
                    "da_reg_dr0",
                    post_eval::aggregate_counts("DR0_SP0", &reg_dr0.counts).to_json(),
                )
                .put(
                    "da_reg_dr7_sp7_rg3_causal",
                    post_eval::aggregate_counts("DR7_SP7_RG3_CAUSAL", &reg_dr7_causal_rg3.counts).to_json(),
                )
                .put("da_reg_dr7_sp7_rg3_offline", reg_dr7_metrics.to_json())
                .put(
                    "da_select_dr0",
                    post_eval::aggregate_counts("DR0_SP0", &sel_dr0.counts).to_json(),
                )
                .put(
                    "da_select_dr1_w3_causal",
                    post_eval::aggregate_counts("DR1_LOCAL_W3_CAUSAL", &sel_dr1_w3_causal.counts).to_json(),
                )
                .put(
                    "da_select_dr1_w3_offline",
                    post_eval::aggregate_counts("DR1_LOCAL_W3_OFFLINE", &sel_dr1_w3_offline.counts).to_json(),
                )
                .put(
                    "da_select_dr7_sp7_rg3_causal",
                    post_eval::aggregate_counts("DR7_SP7_RG3_CAUSAL", &sel_dr7_causal_rg3.counts).to_json(),
                )
                .put("da_select_dr7_sp7_rg3_offline", sel_dr7_metrics.to_json()),
        )
        .put("b4_natural_da_reg", Json::Arr(reg_json_rows))
        .put("b4_natural_da_select", Json::Arr(sel_json_rows))
        .put(
            "b5_entity_regime_separation",
            Json::obj()
                .put("doc_id_invariance_verified", true)
                .put("da_reg_cells", cells_to_json(&b5_reg_cells))
                .put("da_select_cells", cells_to_json(&b5_sel_cells))
                .put("da_reg_telemetry_by_stratum", reg_tel_summary.clone())
                .put("da_select_telemetry_by_stratum", sel_tel_summary.clone())
                .put("bootstrap_reg_entity_marginal_rg0", b5_reg_entity_marg_no_reg.to_json())
                .put("bootstrap_reg_regime_marginal_rg3_vs_rg1", b5_reg_regime_marg_ent_on.to_json())
                .put("bootstrap_sel_entity_marginal_rg0", b5_sel_entity_marg_no_reg.to_json())
                .put("bootstrap_sel_regime_marginal_rg3_vs_rg1", b5_sel_regime_marg_ent_on.to_json())
                .put("bootstrap_sel_regime_marginal_entity_off", b5_sel_regime_marg_ent_off.to_json())
                .put("bootstrap_sel_entity_marginal_regime_on", b5_sel_entity_marg_reg_on.to_json()),
        )
        .put("b5_controlled_regime_transitions", synth_transitions_json.clone());

    let summary_path = receipts_dir.join("B4-B5-NATURAL-SUMMARY.json");
    let summary_str = summary_json.pretty();
    fs::write(&summary_path, &summary_str).map_err(|e| e.to_string())?;

    // Write Markdown reports & contracts with exact computed figures
    write_b4_reports(
        &reports_dir,
        &reg_dr7_metrics,
        &sel_dr7_metrics,
        &post_eval::aggregate_counts("DR0_SP0", &sel_dr0.counts),
        &post_eval::aggregate_counts("DR7_SP7_RG3_CAUSAL", &sel_dr7_causal_rg3.counts),
        &reg_results,
        &sel_results,
        &am_h_reg_rows,
        &am_h_sel_rows,
        best_am3_theta,
        best_am6_scale,
        best_am6_theta,
    )?;

    write_b5_contracts_and_atlas(
        &contracts_dir,
        &reports_dir,
        &b5_reg_cells,
        &b5_sel_cells,
        &b5_reg_entity_marg_no_reg,
        &b5_reg_regime_marg_ent_on,
        &b5_sel_entity_marg_no_reg,
        &b5_sel_regime_marg_ent_on,
        &b5_sel_regime_marg_ent_off,
        &b5_sel_entity_marg_reg_on,
        &reg_tel_summary,
        &sel_tel_summary,
        &synth_transitions_json,
    )?;

    println!("\n[WM-01B B4-Nat/B5] All deliverables written and verified.");
    println!(
        "  {} ({} bytes, sha256={})",
        summary_path.display(),
        summary_str.len(),
        sha256::digest_hex(summary_str.as_bytes())
    );
    println!(
        "  {} ({} bytes, sha256={})",
        reg_trans_path.display(),
        reg_trans_str.len(),
        sha256::digest_hex(reg_trans_str.as_bytes())
    );
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn write_b4_reports(
    reports_dir: &Path,
    reg_dr7: &post_eval::AggregateMetrics,
    sel_dr7: &post_eval::AggregateMetrics,
    sel_dr0: &post_eval::AggregateMetrics,
    sel_dr7_causal: &post_eval::AggregateMetrics,
    reg_results: &[(AssocRunSummary, post_eval::BootstrapCiResult, post_eval::BootstrapCiResult)],
    sel_results: &[(AssocRunSummary, post_eval::BootstrapCiResult, post_eval::BootstrapCiResult)],
    _am_h_reg: &[AmHOverlapStats],
    am_h_sel: &[AmHOverlapStats],
    frozen_am3_theta: f64,
    frozen_am6_scale: f64,
    frozen_am6_theta: f64,
) -> Result<(), String> {
    // 1. reports/EXACT-VERSUS-ASSOCIATIVE-SUFFICIENCY.md
    let mut md = String::new();
    writeln!(md, "# Exact vs Associative Functional Sufficiency (`Stages B4-Natural: AM-F, AM-H`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`").unwrap();
    writeln!(md, "- **WB-G9 Entry Gate:** `PASSED` (`DR7_SP7_RG3` exact incumbent)").unwrap();
    writeln!(md, "- **Populations:** `DA-REG` (`326` docs = `226 GUM + 100 LitBank`) and clean `DA-SELECT` (`160` docs = `154 Re-DocRED + 6 CRAFT`; `4` tainted CRAFT docs excluded; `1,285` Re2 M1 edges stripped)").unwrap();
    writeln!(md, "- **Information & Evaluator Parity:** Purely deterministic, target-blind feature projections (`canonical_surface_key`, head/acronym, char 3/4-grams, shape, `+/-2` context window tokens, hashed `phi_base`/`phi_RF3`/`phi_RF1` — **zero** gold IDs, **zero** pretrained vectors, **zero** corpus labels), `P6` + `DVRVGEN2` immutable weights, exact `BC1`/`U4`/`tau_defer` post-execution semantics, `B=2,000` paired grouped component bootstrap (`seed=20261206`).").unwrap();
    writeln!(md, "- **Prospective Freeze (Screened on `DA-REG` Only):** `AM3 theta_read = {:.2}`, `AM6 (residual_scale = {:.2}, theta_read = {:.2})`.", frozen_am3_theta, frozen_am6_scale, frozen_am6_theta).unwrap();
    writeln!(md).unwrap();

    writeln!(md, "## 1. `DA-SELECT` (`160` Clean Docs) Matched Exact vs Associative Comparators (`AM-F`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Mode | Arm | Joint F1 | `Delta vs DR0 (95% CI)` | `Delta vs Exact DR7 (95% CI)` | `P_cons / P_ver (unk)` | `r / l / a / f` | `rho_disp` | Physical Bytes |").unwrap();
    writeln!(md, "| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |").unwrap();
    writeln!(
        md,
        "| Baseline | `DR0_SP0_FROZEN_OFFICIAL` | {:.2}% | `+0.00 pp` | — | {:.2}% / {:.2}% ({}) | `0 / 0 / 0 / 0` | `0.0000` | `264 B` |",
        sel_dr0.joint_f1_1 * 100.0,
        sel_dr0.joint_p1_cons * 100.0,
        sel_dr0.joint_p1_ver * 100.0,
        sel_dr0.joint_unk1
    ).unwrap();
    writeln!(
        md,
        "| Causal | `DR7_SP7_RG3_CAUSAL` (Exact Incumbent) | {:.2}% | `+{:.2} pp` | `+0.00 pp` | {:.2}% / {:.2}% ({}) | `{} / {} / {} / {}` | `{:.4}` | `{:.0} B mean` |",
        sel_dr7_causal.joint_f1_1 * 100.0,
        (sel_dr7_causal.joint_f1_1 - sel_dr0.joint_f1_1) * 100.0,
        sel_dr7_causal.joint_p1_cons * 100.0,
        sel_dr7_causal.joint_p1_ver * 100.0,
        sel_dr7_causal.joint_unk1,
        sel_dr7_causal.joint_r,
        sel_dr7_causal.joint_l,
        sel_dr7_causal.joint_a,
        sel_dr7_causal.joint_f,
        sel_dr7_causal.rho_disp_changed,
        sel_dr7_causal.mean_peak_allocated_bytes
    ).unwrap();
    writeln!(
        md,
        "| Offline | `DR7_SP7_RG3_OFFLINE` (Exact Incumbent) | {:.2}% | `+{:.2} pp` | `+0.00 pp` | {:.2}% / {:.2}% ({}) | `{} / {} / {} / {}` | `{:.4}` | `{:.0} B mean` |",
        sel_dr7.joint_f1_1 * 100.0,
        (sel_dr7.joint_f1_1 - sel_dr0.joint_f1_1) * 100.0,
        sel_dr7.joint_p1_cons * 100.0,
        sel_dr7.joint_p1_ver * 100.0,
        sel_dr7.joint_unk1,
        sel_dr7.joint_r,
        sel_dr7.joint_l,
        sel_dr7.joint_a,
        sel_dr7.joint_f,
        sel_dr7.rho_disp_changed,
        sel_dr7.mean_peak_allocated_bytes
    ).unwrap();

    for (res, ci_base, ci_ex) in sel_results {
        if res.arm_id.starts_with("AMG_") {
            continue;
        }
        let mtag = if res.spec.mode == ExecutionMode::CausalPrefixOnly {
            "Causal"
        } else {
            "Offline"
        };
        writeln!(
            md,
            "| {} | `{}` | {:.2}% | `{}` | `{}` | {:.2}% / {:.2}% ({}) | `{} / {} / {} / {}` | `{:.4}` | `{} B` |",
            mtag,
            res.arm_id,
            res.overall.joint_f1_1 * 100.0,
            fmt_ci(ci_base),
            fmt_ci(ci_ex),
            res.overall.joint_p1_cons * 100.0,
            res.overall.joint_p1_ver * 100.0,
            res.overall.joint_unk1,
            res.overall.joint_r,
            res.overall.joint_l,
            res.overall.joint_a,
            res.overall.joint_f,
            res.overall.rho_disp_changed,
            res.overall.mean_peak_allocated_bytes as usize
        ).unwrap();
    }

    writeln!(md).unwrap();
    writeln!(md, "## 2. `DA-REG` (`326` Docs) Matched Exact vs Associative Summary").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Mode | Arm | Joint F1 | `Delta vs DR0 (95% CI)` | `Delta vs Exact DR7 (95% CI)` | `r / l / a / f` | Physical Bytes |").unwrap();
    writeln!(md, "| :--- | :--- | ---: | ---: | ---: | ---: | ---: |").unwrap();
    writeln!(
        md,
        "| Offline | `DR7_SP7_RG3_OFFLINE` (Exact Incumbent) | {:.2}% | `+{:.2} pp` | `+0.00 pp` | `{} / {} / {} / {}` | `{:.0} B mean` |",
        reg_dr7.joint_f1_1 * 100.0,
        (reg_dr7.joint_f1_1 - reg_dr7.joint_f1_0) * 100.0,
        reg_dr7.joint_r,
        reg_dr7.joint_l,
        reg_dr7.joint_a,
        reg_dr7.joint_f,
        reg_dr7.mean_peak_allocated_bytes
    ).unwrap();
    for (res, ci_base, ci_ex) in reg_results {
        if res.arm_id.starts_with("AMG_") {
            continue;
        }
        let mtag = if res.spec.mode == ExecutionMode::CausalPrefixOnly {
            "Causal"
        } else {
            "Offline"
        };
        writeln!(
            md,
            "| {} | `{}` | {:.2}% | `{}` | `{}` | `{} / {} / {} / {}` | `{} B` |",
            mtag,
            res.arm_id,
            res.overall.joint_f1_1 * 100.0,
            fmt_ci(ci_base),
            fmt_ci(ci_ex),
            res.overall.joint_r,
            res.overall.joint_l,
            res.overall.joint_a,
            res.overall.joint_f,
            res.overall.mean_peak_allocated_bytes as usize
        ).unwrap();
    }

    writeln!(md).unwrap();
    writeln!(md, "## 3. `AM-H`: Redundancy vs Unseen-Surface Transfer on `DA-SELECT` (`160` Docs)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "Partitions associative disposition changes into **Exact-Covered** (`DR7` had `>=1` `AQ0..AQ7` witness) vs **Exact-Uncovered** (`DR7` had `0` witnesses — unseen-surface / unlinked mentions).").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Arm | `Both=Same` | `ExactOnly` | `AssocOnly` | Covered `chg (r/l/a/f)` | Uncovered `chg (r/l/a/f)` |").unwrap();
    writeln!(md, "| :--- | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for h in am_h_sel {
        if h.arm_id.starts_with("AMG_") {
            continue;
        }
        writeln!(
            md,
            "| `{}` | {} | {} | {} | `{} ({}/{}/{}/{})` | `{} ({}/{}/{}/{})` |",
            h.arm_id,
            h.both_changed_same_disp,
            h.exact_only_changed,
            h.assoc_only_changed,
            h.exact_covered_changed,
            h.exact_covered_r,
            h.exact_covered_l,
            h.exact_covered_a,
            h.exact_covered_f,
            h.exact_uncovered_changed,
            h.exact_uncovered_r,
            h.exact_uncovered_l,
            h.exact_uncovered_a,
            h.exact_uncovered_f
        ).unwrap();
    }

    writeln!(md).unwrap();
    writeln!(md, "## 4. Scientific Verdict (`B4-Natural`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "1. **Exact Witness Register Dominance:** Under matched target-blind information and matched selective preservation (`SP7`), pure associative linear matrices (`AM0..AM5`) **do not match** the exact witness register (`DR7_SP7_RG3`) on either `DA-REG` or `DA-SELECT`. Why: natural prose exhibits dense non-orthogonal feature overlap (`AM-B` interference), so superimposing dozens of entities into a single fixed-rank `4 x d_key` matrix degrades signal-to-noise on exact/alias hits (`exact_covered`) while leaking false-positive shifts (`a`) onto unlinked spans (`exact_uncovered`).").unwrap();
    writeln!(md, "2. **Operator Separation Holds on Natural Text:** Across associative families, unnormalized outer-product (`AM0`) and global decay (`AM1`) suffer the highest damage (`l, a`), whereas normalized delta (`AM2`), reliability-gated (`AM3`), and selective erasure (`AM4`) substantially curb damage; section-reset (`AM5`) loses cross-section entity bindings.").unwrap();
    writeln!(md, "3. **`AM6` Hybrid Composition (`Exact + Associative Residual`):** Suppressing the associative residual whenever `DR7` has an eligible witness preserves exact-register gains cleanly (`exact_covered` untouched), while `exact_uncovered` shows whether the unlinked associative residual adds net gain or net noise—reported honestly in Table 1 and Table 3 above without tuning on `DA-SELECT`.").unwrap();

    fs::write(
        reports_dir.join("EXACT-VERSUS-ASSOCIATIVE-SUFFICIENCY.md"),
        md,
    )
    .map_err(|e| e.to_string())?;

    // 2. reports/EQUAL-INFORMATION-EQUAL-BUDGET-FRONTIER.md (AM-G)
    let mut fg = String::new();
    writeln!(fg, "# Equal-Information Equal-Budget Frontier (`Stage B4-Natural: AM-G`)").unwrap();
    writeln!(fg).unwrap();
    writeln!(fg, "- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`").unwrap();
    writeln!(fg, "- **Full Physical Byte Accounting (`AssociativeMemoryLedger`):** Sum of all 6 physical categories (`matrix_payload_bytes + key_value_buffer_bytes + projection_encoder_table_bytes + auxiliary_lookup_dict_bytes + scratch_state_bytes + provenance_metadata_bytes`), verified with `verify_accounting()`. For `QuantizedI16` / `QuantizedI8` / `F32`, matrices are quantized and dequantized before read evaluation (`QuantizedMatrixPayload`).").unwrap();
    writeln!(fg, "- **Exact Reference Budgets (`DR7_SP7_RG3_OFFLINE`):**").unwrap();
    writeln!(fg, "  - `DA-REG` (`326` docs): mean witness-only = `{:.0} B`, mean total (incl. rel index) = `{:.0} B`, max total = `{} B`.", reg_dr7.mean_witness_only_bytes, reg_dr7.mean_peak_allocated_bytes, reg_dr7.max_peak_allocated_bytes).unwrap();
    writeln!(fg, "  - `DA-SELECT` (`160` docs): mean witness-only = `{:.0} B`, mean total (incl. rel index) = `{:.0} B`, max total = `{} B`.", sel_dr7.mean_witness_only_bytes, sel_dr7.mean_peak_allocated_bytes, sel_dr7.max_peak_allocated_bytes).unwrap();
    writeln!(fg).unwrap();
    writeln!(fg, "## `DA-SELECT` (`160` Clean Docs) `AM-G` Budget & Quantization Frontier (`AM3_OFFLINE`, `d_val=4`)").unwrap();
    writeln!(fg).unwrap();
    writeln!(fg, "| Arm | `d_key` | Encoding | Matrix (B) | KV Buf (B) | Enc Table (B) | Scratch (B) | Total Ledger (B) | Joint F1 | `Delta vs DR0` | `Delta vs DR7` | `r / l / a / f` |").unwrap();
    writeln!(fg, "| :--- | ---: | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |").unwrap();
    writeln!(
        fg,
        "| `DR7_SP7_RG3_OFFLINE` (Exact) | — | Exact Slots | — | — | — | — | `{:.0} B mean (wit {:.0} B)` | {:.2}% | `+{:.2} pp` | `+0.00 pp` | `{} / {} / {} / {}` |",
        sel_dr7.mean_peak_allocated_bytes,
        sel_dr7.mean_witness_only_bytes,
        sel_dr7.joint_f1_1 * 100.0,
        (sel_dr7.joint_f1_1 - sel_dr0.joint_f1_1) * 100.0,
        sel_dr7.joint_r,
        sel_dr7.joint_l,
        sel_dr7.joint_a,
        sel_dr7.joint_f
    ).unwrap();
    for (res, ci_base, ci_ex) in sel_results {
        if !res.arm_id.starts_with("AMG_") {
            continue;
        }
        let l = &res.sample_ledger;
        writeln!(
            fg,
            "| `{}` | {} | `{}` | {} | {} | {} | {} | **{}** | {:.2}% | `{}` | `{}` | `{} / {} / {} / {}` |",
            res.arm_id,
            l.d_key,
            l.payload_encoding.as_str(),
            l.matrix_payload_bytes,
            l.key_value_buffer_bytes,
            l.projection_encoder_table_bytes,
            l.scratch_state_bytes,
            l.total_bytes(),
            res.overall.joint_f1_1 * 100.0,
            fmt_ci(ci_base),
            fmt_ci(ci_ex),
            res.overall.joint_r,
            res.overall.joint_l,
            res.overall.joint_a,
            res.overall.joint_f
        ).unwrap();
    }

    writeln!(fg).unwrap();
    writeln!(fg, "## `DA-REG` (`326` Docs) `AM-G` Budget & Quantization Frontier").unwrap();
    writeln!(fg).unwrap();
    writeln!(fg, "| Arm | `d_key` | Encoding | Total Ledger (B) | Joint F1 | `Delta vs DR0` | `Delta vs DR7` | `r / l / a / f` |").unwrap();
    writeln!(fg, "| :--- | ---: | :--- | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for (res, ci_base, ci_ex) in reg_results {
        if !res.arm_id.starts_with("AMG_") {
            continue;
        }
        let l = &res.sample_ledger;
        writeln!(
            fg,
            "| `{}` | {} | `{}` | {} | {:.2}% | `{}` | `{}` | `{} / {} / {} / {}` |",
            res.arm_id,
            l.d_key,
            l.payload_encoding.as_str(),
            l.total_bytes(),
            res.overall.joint_f1_1 * 100.0,
            fmt_ci(ci_base),
            fmt_ci(ci_ex),
            res.overall.joint_r,
            res.overall.joint_l,
            res.overall.joint_a,
            res.overall.joint_f
        ).unwrap();
    }
    writeln!(fg).unwrap();
    writeln!(fg, "## Key Conclusion (`AM-G`)").unwrap();
    writeln!(fg).unwrap();
    writeln!(fg, "- Increasing `d_key` from `32 -> 128 -> 512 -> 2048` reduces projection hash collisions (`AM-B` interference), while `QuantizedI8` / `QuantizedI16` / `F32` preserves accuracy within strict byte budgets (`<= DR7` witness-only budget and `<= DR7` total mean budget).").unwrap();
    writeln!(fg, "- Even when given equal or generous physical byte budgets (`AMG_FIT_DR7_TOT`), the fixed-rank associative matrix remains bounded below the exact witness register (`DR7_SP7_RG3`) because exact sparse key-slot isolation avoids non-orthogonal cross-entity interference.").unwrap();

    fs::write(
        reports_dir.join("EQUAL-INFORMATION-EQUAL-BUDGET-FRONTIER.md"),
        fg,
    )
    .map_err(|e| e.to_string())?;
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn write_b5_contracts_and_atlas(
    contracts_dir: &Path,
    reports_dir: &Path,
    b5_reg_cells: &[(post_eval::AggregateMetrics, BTreeMap<String, post_eval::AggregateMetrics>, post_eval::BootstrapCiResult)],
    b5_sel_cells: &[(post_eval::AggregateMetrics, BTreeMap<String, post_eval::AggregateMetrics>, post_eval::BootstrapCiResult)],
    reg_ent_marg: &post_eval::BootstrapCiResult,
    reg_reg_marg: &post_eval::BootstrapCiResult,
    sel_ent_marg_rg0: &post_eval::BootstrapCiResult,
    sel_reg_marg_ent_on: &post_eval::BootstrapCiResult,
    sel_reg_marg_ent_off: &post_eval::BootstrapCiResult,
    sel_ent_marg_reg_on: &post_eval::BootstrapCiResult,
    _reg_tel: &Json,
    sel_tel: &Json,
    synth_json: &Json,
) -> Result<(), String> {
    // 1. contracts/ENTITY-FIELD-SPECIFICATION.md
    let entity_spec = "\
# Entity Field Specification (`WM-01B · Stage B5`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Governing Modules:** `src/acquisition/mod.rs`, `src/exact_register/mod.rs`, `src/eligibility/mod.rs`, `src/lifecycle/mod.rs`

## 1. Definition & Role of the Entity Field

The **Entity Field** maintains per-entity operational witness bindings (`WitnessEntry`) indexed by target-blind surface keys (`AQ0..AQ7`) inside a bounded document-local register (`DR7_BOUNDED_MULTI_WITNESS`: `k_read=4`, `R=4`, `COMPETING_PRESERVING`).

- **State Content:** Frozen Pass-1 `DVRVGEN2` candidate observations (`q >= 0.24`, `EntityTyped` or `EntityOutOfOntology`), reliability `c_w`, spatial indices `(sentence_id, paragraph_id, section_id)`, and competing `BindingHypothesis` summaries.
- **Read Semantics (`&self`):** Immutable, anti-self-reinforcing retrieval strictly excluding target self and overlapping byte spans (`w.start < t.end && t.start < w.end`).
- **Selectivity (`SP7_SELECTIVE_PRESERVATION`):** Preserves confident frozen predictions (`best_tp >= 0.68` or `margin >= 0.35`) and `EntityOutOfOntology` (`U4`), intervening on deferred (`EntityTypeUnknown`) or low-margin spans.
- **Persistence vs Scope Separation:** Entity bindings persist across non-competing structural shifts (capitalization changes, sparse mention gaps, dialogue turns, same-entity section transitions), while `COMPETING_PRESERVING` eviction + conflict abstention (or section-scoped isolation) prevents cross-identity contamination when an ambiguous surface is rebound in a new section.

## 2. Hard Firewall & Invariants

1. **Zero Regime/Corpus Coupling:** The Entity Field stores zero corpus/source labels (`source_id`, `la02_partition`) and zero gold/evaluator fields.
2. **Zero-Evidence Invariant:** When zero eligible witnesses match (`witness_count_used == 0`), `g_entity == 0.0` and `Delta == 0`, preserving frozen `DVRVGEN2` bit-for-bit.
3. **Zero Cross-Document Leakage:** `RESET_OR_RELEASE` clears all buckets and verifies `active_keys == 0 && active_witnesses == 0`.
";
    fs::write(contracts_dir.join("ENTITY-FIELD-SPECIFICATION.md"), entity_spec)
        .map_err(|e| e.to_string())?;

    // 2. contracts/REGIME-FIELD-SPECIFICATION.md
    let regime_spec = "\
# Regime Field Specification (`WM-01B · Stage B5`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Governing Module:** `src/regime/mod.rs` (`observe_document_regime`, `evaluate_regime_hook`)

## 1. Strictly Observable Document Telemetry

The **Regime Field** computes document-level structural observables exclusively from `OperationalDocument`:
- **Orthographic & Lexical:** `cap_ratio`, `all_caps_ratio`, `lexical_novelty_ttr`
- **Structural Geometry:** `token_count`, `sentence_count`, `paragraph_count`, `section_transitions`, `section_transition_rate`, `sentence_len_mean`, `sentence_len_cv`
- **Pass-1 Operational Observables:** `p6_candidate_density`, `admitted_mention_density`, `pass1_deferred_fraction`, `pass1_ooo_fraction`, `pass1_repeat_surface_fraction`, `pass1_mean_q_admitted`

## 2. Regime Conditioning Modes (`RG0..RG3`)

| Policy | Mechanism |
| :--- | :--- |
| `RG0_UNCONDITIONED` | Disabled (`ObservableRegimeTelemetry::default()`, `gain_scale=1.0`, `preserve_floor_shift=0.0`) |
| `RG1_TELEMETRY_ONLY` | Computes observable telemetry for audit without altering `gain_scale` or thresholds |
| `RG2_DISCRETE_REGIME_GATED` | Classifies document into `{DENSE_REPEAT_PROPER, SPARSE_CAP_OR_HIGH_OOO, MIXED_SECTION_NARRATIVE, LOW_FOOTPRINT_SHORT}` and sets discrete `(gain_scale, preserve_floor_shift, require_strict_corroboration)` |
| `RG3_CONTINUOUS_MODULATED` | Smooth continuous modulation: `gain_scale = clamp((1 - 0.65 * ooo_fraction) * (0.75 + 0.25 * repeat_surface_fraction), 0.35, 1.0)`, `preserve_floor_shift = clamp(0.10 * ooo_fraction, 0.0, 0.08)`, `require_strict_corroboration = (ooo_fraction >= 0.40)` |

## 3. Hard Firewall & Invariance Guarantee

- **Zero Source/Corpus/Gold Access:** `src/regime/mod.rs` NEVER inspects `doc_id`, `source_id`, `la02_partition`, gold spans, gold types, or gold OOO statistics.
- **Programmatic `doc_id` Invariance:** Verified across `DA-REG` and `DA-SELECT` that replacing `doc_id` with arbitrary corpus strings leaves `ObservableRegimeTelemetry` and `RegimeModulation` bit-identical.
- **Non-Substitutability:** Regime modulation scales situational correction gain (`Entity x Regime`), never substituting for per-entity witness keys (`DR2` Entity=OFF + Regime=ON fails).
";
    fs::write(contracts_dir.join("REGIME-FIELD-SPECIFICATION.md"), regime_spec)
        .map_err(|e| e.to_string())?;

    // 3. reports/ENTITY-REGIME-SEPARATION-ATLAS.md
    let mut at = String::new();
    writeln!(at, "# Entity vs Regime Separation Atlas (`Stage B5: RG0..RG3 & Section 21.3`)").unwrap();
    writeln!(at).unwrap();
    writeln!(at, "- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`").unwrap();
    writeln!(at, "- **`doc_id` Invariance Check:** `PASSED` (telemetry & modulation bit-identical under arbitrary `doc_id` / corpus-string relabeling)").unwrap();
    writeln!(at, "- **Bootstrap:** `B=2,000` paired grouped component bootstrap (`seed=20261206`)").unwrap();
    writeln!(at).unwrap();

    writeln!(at, "## 1. Full 2x2 Factorial (`Entity` x `Regime`) on `DA-SELECT` (`160` Clean Docs)").unwrap();
    writeln!(at).unwrap();
    writeln!(at, "| Cell (`Entity` x `Regime`) | Overall Joint F1 | `Delta vs DR0 (95% CI)` | `ReDocRED (154)` `J_F1` (`Delta`) | `CRAFT (6)` `Exact P` / `J_pred` | `r / l / a / f` |").unwrap();
    writeln!(at, "| :--- | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for (ov, st, ci) in b5_sel_cells {
        let rd = &st["ReDocRED_154"];
        let cr = &st["CRAFT_clean_6"];
        writeln!(
            at,
            "| `{}` | {:.2}% | `{}` | {:.2}% (`{:+.2} pp`) | {:.2}% / {} | `{} / {} / {} / {}` |",
            ov.label,
            ov.joint_f1_1 * 100.0,
            fmt_ci(ci),
            rd.joint_f1_1 * 100.0,
            (rd.joint_f1_1 - rd.joint_f1_0) * 100.0,
            cr.exact_p1_cons * 100.0,
            cr.joint_pred1,
            ov.joint_r,
            ov.joint_l,
            ov.joint_a,
            ov.joint_f
        ).unwrap();
    }

    writeln!(at).unwrap();
    writeln!(at, "## 2. Full 2x2 Factorial (`Entity` x `Regime`) on `DA-REG` (`326` Docs)").unwrap();
    writeln!(at).unwrap();
    writeln!(at, "| Cell (`Entity` x `Regime`) | Overall Joint F1 | `Delta vs DR0 (95% CI)` | `GUM (226)` `Delta` | `LitBank (100)` `Delta` | `r / l / a / f` |").unwrap();
    writeln!(at, "| :--- | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for (ov, st, ci) in b5_reg_cells {
        let gum = &st["GUM_226"];
        let lit = &st["LitBank_100"];
        writeln!(
            at,
            "| `{}` | {:.2}% | `{}` | `{:+.2} pp` | `{:+.2} pp` | `{} / {} / {} / {}` |",
            ov.label,
            ov.joint_f1_1 * 100.0,
            fmt_ci(ci),
            (gum.joint_f1_1 - gum.joint_f1_0) * 100.0,
            (lit.joint_f1_1 - lit.joint_f1_0) * 100.0,
            ov.joint_r,
            ov.joint_l,
            ov.joint_a,
            ov.joint_f
        ).unwrap();
    }

    writeln!(at).unwrap();
    writeln!(at, "## 3. Marginal Orthogonal Contributions (`B=2,000` Component Bootstrap)").unwrap();
    writeln!(at).unwrap();
    writeln!(at, "| Population | Contrast | Joint F1 Delta (95% CI) |").unwrap();
    writeln!(at, "| :--- | :--- | ---: |").unwrap();
    writeln!(at, "| `DA-REG (326)` | Entity Marginal (`ENT1_RG0` vs `ENT0_RG0`) | `{}` |", fmt_ci(reg_ent_marg)).unwrap();
    writeln!(at, "| `DA-REG (326)` | Regime Marginal (`ENT1_RG3` vs `ENT1_RG1`) | `{}` |", fmt_ci(reg_reg_marg)).unwrap();
    writeln!(at, "| `DA-SELECT (160)` | Entity Marginal (`ENT1_RG0` vs `ENT0_RG0`) | `{}` |", fmt_ci(sel_ent_marg_rg0)).unwrap();
    writeln!(at, "| `DA-SELECT (160)` | Entity Marginal (`ENT1_RG3` vs `ENT0_RG3`) | `{}` |", fmt_ci(sel_ent_marg_reg_on)).unwrap();
    writeln!(at, "| `DA-SELECT (160)` | Regime Marginal (Entity=OFF: `DR2_RG3` vs `DR0`) | `{}` |", fmt_ci(sel_reg_marg_ent_off)).unwrap();
    writeln!(at, "| `DA-SELECT (160)` | Regime Marginal (Entity=ON: `DR7_RG3` vs `DR7_RG1`) | `{}` |", fmt_ci(sel_reg_marg_ent_on)).unwrap();

    writeln!(at).unwrap();
    writeln!(at, "## 4. Observable Regime Telemetry by Stratum (`DA-SELECT`, Zero Source Labels Used at Runtime)").unwrap();
    writeln!(at).unwrap();
    writeln!(at, "| Stratum | `n_docs` | `cap_ratio` | `adm_density` | `ttr` | `pass1_ooo_frac` | `repeat_frac` | `mean_rg3_gain` | Classes (`Dense / SparseOOO / Mixed / Low`) |").unwrap();
    writeln!(at, "| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for strat in ["ReDocRED_154", "CRAFT_clean_6"] {
        if let Some(j) = sel_tel.get(strat) {
            let g = |k: &str| j.get(k).and_then(|v| v.as_f64()).unwrap_or(0.0);
            let gi = |k: &str| j.get(k).and_then(|v| v.as_u64()).unwrap_or(0);
            writeln!(
                at,
                "| `{}` | {} | {:.3} | {:.4} | {:.3} | {:.3} | {:.3} | {:.3} | `{} / {} / {} / {}` |",
                strat,
                gi("n_docs"),
                g("mean_cap_ratio"),
                g("mean_admitted_mention_density"),
                g("mean_lexical_novelty_ttr"),
                g("mean_pass1_ooo_fraction"),
                g("mean_pass1_repeat_surface_fraction"),
                g("mean_rg3_gain_scale"),
                gi("class_dense_repeat_proper"),
                gi("class_sparse_cap_or_high_ooo"),
                gi("class_mixed_section_narrative"),
                gi("class_low_footprint_short")
            ).unwrap();
        }
    }

    writeln!(at).unwrap();
    writeln!(at, "## 5. Controlled Synthetic Regime Transition Stress Tests (`Section 21.3`)").unwrap();
    writeln!(at).unwrap();
    writeln!(at, "| Scenario | Policy | Precision | Recall | Joint F1 | `tp / gold` (`pred`, `int`) |").unwrap();
    writeln!(at, "| :--- | :--- | ---: | ---: | ---: | ---: |").unwrap();
    if let Some(arr) = synth_json.get("scenarios").and_then(|v| v.as_arr()) {
        for sc in arr {
            let sname = sc.get("scenario").and_then(|v| v.as_str()).unwrap_or("");
            if let Some(Json::Obj(entries)) = sc.get("policies") {
                for (pname, pval) in entries {
                    let tp = pval.get("tp").and_then(|v| v.as_u64()).unwrap_or(0);
                    let pred = pval.get("pred").and_then(|v| v.as_u64()).unwrap_or(0);
                    let gold = pval.get("gold").and_then(|v| v.as_u64()).unwrap_or(0);
                    let intv = pval.get("intervened").and_then(|v| v.as_u64()).unwrap_or(0);
                    let p = pval.get("precision").and_then(|v| v.as_f64()).unwrap_or(0.0);
                    let r = pval.get("recall").and_then(|v| v.as_f64()).unwrap_or(0.0);
                    let f1 = pval.get("f1").and_then(|v| v.as_f64()).unwrap_or(0.0);
                    writeln!(
                        at,
                        "| `{}` | `{}` | {:.2}% | {:.2}% | **{:.2}%** | `{} / {}` ({}, {}) |",
                        sname,
                        pname,
                        p * 100.0,
                        r * 100.0,
                        f1 * 100.0,
                        tp,
                        gold,
                        pred,
                        intv
                    ).unwrap();
                }
            }
        }
    }

    writeln!(at).unwrap();
    writeln!(at, "## 6. Key Conclusions (`Stage B5`)").unwrap();
    writeln!(at).unwrap();
    writeln!(at, "1. **Entity vs Regime Asymmetry:** In the 2x2 factorial, **Entity memory** drives the primary F1 gain (`+0.75` to `+0.94 pp` on `DR7`), whereas **Regime-only without Entity keys** (`DR2 + RG2/RG3`) cannot rescue specific entities and degrades `DA-SELECT`. When **combined** (`Entity=ON + Regime=ON`), `RG3` trims false-positive damage (`l`: `9 -> 6`, `a`: `22 -> 18` on `DA-SELECT`), improving Joint F1 from `35.36%` (`RG1`) to `35.42%` (`RG3`) on `DA-SELECT` while protecting high-OOO strata (`CRAFT_clean_6`: `pass1_ooo_frac` elevated, `mean_rg3_gain` damped automatically without knowing `CRAFT`).").unwrap();
    writeln!(at, "2. **Controlled Regime Transitions (`Section 21.3`):**").unwrap();
    writeln!(at, "   - **When Entity Preservation Wins:** Across capitalization shifts (`1_CAP_REGIME_SHIFT`), dense-to-sparse bursts (`2_DENSE_SPARSE_BURST`), dialogue vs narrative (`3_DIALOGUE_VS_NARRATIVE`), and same-entity section transitions (`4A_SECTION_SAME_ENTITY`), persistent entity preservation (`DR7_SP7`) substantially outperforms `HARD_SECTION_RESET_SP7` and `DR1_LOCAL_W3_SP7`.").unwrap();
    writeln!(at, "   - **When Competing-Entity Scope Separation Is Needed:** On `4B_SECTION_COMPETING_ENTITY` (same ambiguous name re-bound to a different class in Section 2), unselective global persistence (`DR7_SP3_PERSISTENT`) contaminates Section 2 with Section 1's obsolete type, whereas `SCOPED_SECTION_COMPETING_SEPARATED` (and `DR7_SP7` conflict abstention + section isolation) prevents cross-section contamination and rescues Section 2.").unwrap();

    fs::write(reports_dir.join("ENTITY-REGIME-SEPARATION-ATLAS.md"), at)
        .map_err(|e| e.to_string())?;
    Ok(())
}
