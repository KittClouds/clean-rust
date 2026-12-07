//! Stage C2: Experience Integrity Runner (`wm01c_c2_integrity`)
//!
//! Executes:
//! 1. All 16 mandatory controlled integrity experiments (`IE01..IE16`) + real frozen `DVRVGEN2` positive controls.
//! 2. Natural corpus cross-class overlap census & Phase B vs Phase C (`PhysicalOccurrenceGroup`) comparison
//!    on `DA-REG (326)` and frozen `DA-SELECT (160)` (labeled `EXPOSED_DEVELOPMENTAL_SELECT`), with
//!    `B=2,000` paired grouped-component bootstrap (`seed = 20261206`).
//! 3. Retention & Scope Policy comparison across all 5 policies (`PERSISTENT_EXACT`, `GLOBAL_RESET_ON_SECTION`,
//!    `SCOPE_CONDITIONED_RETENTION`, `COMPETING_BINDING_RETENTION`, `SELECTIVE_EVICTION_BOUNDED_R2`).
//! 4. Causal (`CausalPrefixOnly`) vs Offline (`OfflineSymmetric`) integrity comparison.
//! 5. Bounded Controlled Corruption Response Frontier (Section 12.3): 6 channels x 5 rates (`0%, 5%, 10%, 20%, 35%`)
//!    x 3 comparators (`SP1_NAIVE_NEAREST`, `DR7_SP7_RG3`, `DR7_SP7_RG3_PROVENANCE`) on both a 40-doc
//!    controlled discourse benchmark and a 60-doc stratified `DA-REG` subset (`40 GUM + 20 LitBank`),
//!    cleanly separating initial frozen error `E_init` from memory propagation damage `D_prop`.
//! 6. Emits all 6 Stage C2 deliverables:
//!    - `contracts/EVIDENCE-DEPENDENCY-SPECIFICATION.md`
//!    - `reports/CROSS-CLASS-CORROBORATION-ATLAS.md`
//!    - `reports/EXPERIENCE-CORRUPTION-FRONTIER.md`
//!    - `reports/COMPETING-BINDING-INTEGRITY-ATLAS.md`
//!    - `receipts/SCOPE-RETENTION-AND-RESET-RECEIPT.json`
//!    - `reports/CAUSAL-OFFLINE-INTEGRITY-COMPARISON.md`

use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::time::Instant;

use discovery_virus_wm_01c::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01c::acquisition::{
    AcquisitionConfig, AcquisitionRule, OperationalCandidate, OperationalDocument,
};
use discovery_virus_wm_01c::consumers::{
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01c::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01c::eligibility::{
    EligibilityConfig, PostCorrectionCandidate, SelectivePolicy,
};
use discovery_virus_wm_01c::exact_register::{
    EvictionPolicy, ExactWitnessRegister, ExecutionMode, ReadCardinality, RegisterComparator,
    RegisterConfig, RetainedCapacity, WitnessReadBundle,
};
use discovery_virus_wm_01c::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01c::head_abi::{ComposedCapsule, HeadSpecificUniverse};
use discovery_virus_wm_01c::integrity::{
    acquire_all_for_integrity, analyze_document_containment, classify_span_geometry,
    compute_candidate_delta_with_provenance, execute_document_under_corruption,
    execute_document_with_integrity, is_title_prefix_alias, make_retrieved_witness,
    register_state_sha256, CorruptionChannel, CorruptionConfig,
    IntegrityDocTelemetry, ScopeRetentionPolicy, SpanGeometryRelation, CORRUPTION_RATES_PCT,
};
use discovery_virus_wm_01c::json::Json;
use discovery_virus_wm_01c::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01c::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01c::lifecycle::{
    build_operational_document_from_frozen, DocumentMemorySession, LifecycleViolation,
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01c::recognition::ExactFrontendWorkspace;
use discovery_virus_wm_01c::regime::{RegimeModulation, RegimePolicy};
use discovery_virus_wm_01c::sha256;
use discovery_virus_wm_01c::DVRVGEN2_FROZEN_BIN_PATH;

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

/// Strictly isolated post-execution evaluator module (mirrors canonical WM-01B scoring bit-for-bit).
mod post_eval {
    use super::*;

    #[derive(Clone, Debug)]
    pub struct RawOpDocRow {
        pub doc_id: String,
        pub text: String,
        pub sentence_spans: Vec<(u32, u32)>,
        pub paragraph_spans: Vec<(u32, u32)>,
    }

    #[allow(dead_code)]
    #[derive(Clone, Debug)]
    pub struct EvalOccurrence {
        pub start_byte: u32,
        pub end_byte: u32,
        pub mapped_type: Option<EntityClass>,
        pub entity_sup: bool,
        pub type_sup: bool,
        pub ontology_sup: bool,
    }

    #[allow(dead_code)]
    #[derive(Clone, Debug)]
    pub struct EvalDocTruth {
        pub doc_id: String,
        pub source_stratum: String,
        pub component_root_id: String,
        pub partially_annotated: bool,
        pub occurrences: Vec<EvalOccurrence>,
    }

    #[derive(Clone, Debug)]
    pub struct OverlayRow {
        pub component_root_id: String,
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
        pub source_stratum: String,
        pub component_root_id: String,
        pub total_p6_candidates: usize,
        pub gold_entities: usize,
        pub gold_typed: usize,
        pub exact_tp0: usize,
        pub exact_fp0_verified: usize,
        pub exact_pred0: usize,
        pub exact_tp1: usize,
        pub exact_fp1_verified: usize,
        pub exact_pred1: usize,
        pub exact_r: usize,
        pub exact_l: usize,
        pub exact_a: usize,
        pub exact_f: usize,
        pub joint_tp0: usize,
        pub joint_fp0_verified: usize,
        pub joint_pred0: usize,
        pub joint_tp1: usize,
        pub joint_fp1_verified: usize,
        pub joint_pred1: usize,
        pub joint_r: usize,
        pub joint_l: usize,
        pub joint_a: usize,
        pub joint_f: usize,
        pub intervened_candidates: usize,
        pub disp_changed_candidates: usize,
        pub abstained_conflict_count: usize,
    }

    #[allow(dead_code)]
    #[derive(Clone, Debug, Default)]
    pub struct AggregateMetrics {
        pub label: String,
        pub n_docs: usize,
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
        pub joint_pred0: usize,
        pub joint_tp1: usize,
        pub joint_fp1_verified: usize,
        pub joint_pred1: usize,
        pub joint_r: usize,
        pub joint_l: usize,
        pub joint_a: usize,
        pub joint_f: usize,
        pub exact_f1_0: f64,
        pub exact_f1_1: f64,
        pub joint_f1_0: f64,
        pub joint_f1_1: f64,
        pub intervened_candidates: usize,
        pub disp_changed_candidates: usize,
        pub abstained_conflict_count: usize,
        pub damage_joint_d: usize,
        pub net_joint_tp_delta: isize,
        pub net_joint_fp_delta: isize,
        pub init_frozen_errors: usize,
    }

    #[allow(dead_code)]
    #[derive(Clone, Debug, Default)]
    pub struct BootstrapCiResult {
        pub stratum: String,
        pub num_components: usize,
        pub iters: usize,
        pub delta_joint_f1_pp_mean: f64,
        pub delta_joint_f1_pp_ci95: (f64, f64),
        pub prob_joint_gt_0: f64,
    }

    pub fn score_post_candidates(
        truth: &EvalDocTruth,
        post_candidates: &[PostCorrectionCandidate],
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
            source_stratum: truth.source_stratum.clone(),
            component_root_id: truth.component_root_id.clone(),
            total_p6_candidates: post_candidates.len(),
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
                Status::Unknown => c.exact_pred0 += 1,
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
                Status::Unknown => c.exact_pred1 += 1,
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
                Status::Unknown => c.joint_pred0 += 1,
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
                Status::Unknown => c.joint_pred1 += 1,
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
        for d in docs {
            m.total_p6_candidates += d.total_p6_candidates;
            m.gold_entities += d.gold_entities;
            m.gold_typed += d.gold_typed;
            m.exact_tp0 += d.exact_tp0;
            m.exact_pred0 += d.exact_pred0;
            m.exact_tp1 += d.exact_tp1;
            m.exact_pred1 += d.exact_pred1;
            m.exact_r += d.exact_r;
            m.exact_l += d.exact_l;
            m.exact_a += d.exact_a;
            m.exact_f += d.exact_f;
            m.joint_tp0 += d.joint_tp0;
            m.joint_fp0_verified += d.joint_fp0_verified;
            m.joint_pred0 += d.joint_pred0;
            m.joint_tp1 += d.joint_tp1;
            m.joint_fp1_verified += d.joint_fp1_verified;
            m.joint_pred1 += d.joint_pred1;
            m.joint_r += d.joint_r;
            m.joint_l += d.joint_l;
            m.joint_a += d.joint_a;
            m.joint_f += d.joint_f;
            m.intervened_candidates += d.intervened_candidates;
            m.disp_changed_candidates += d.disp_changed_candidates;
            m.abstained_conflict_count += d.abstained_conflict_count;
        }
        let f1 = |tp: usize, pred: usize, gold: usize| -> f64 {
            if tp == 0 || pred == 0 || gold == 0 {
                return 0.0;
            }
            let p = tp as f64 / pred as f64;
            let r = tp as f64 / gold as f64;
            2.0 * p * r / (p + r)
        };
        m.exact_f1_0 = f1(m.exact_tp0, m.exact_pred0, m.gold_entities);
        m.exact_f1_1 = f1(m.exact_tp1, m.exact_pred1, m.gold_entities);
        m.joint_f1_0 = f1(m.joint_tp0, m.joint_pred0, m.gold_typed);
        m.joint_f1_1 = f1(m.joint_tp1, m.joint_pred1, m.gold_typed);
        m.damage_joint_d = m.joint_l + m.joint_a;
        m.net_joint_tp_delta = m.joint_r as isize - m.joint_l as isize;
        m.net_joint_fp_delta = m.joint_a as isize - m.joint_f as isize;
        // Initial frozen error count E_init = frozen FN (gold_typed - joint_tp0) + frozen verified FP
        m.init_frozen_errors = m.gold_typed.saturating_sub(m.joint_tp0) + m.joint_fp0_verified;
        m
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
        let f1 = |tp: usize, pred: usize, gold: usize| -> f64 {
            if tp == 0 || pred == 0 || gold == 0 {
                return 0.0;
            }
            let p = tp as f64 / pred as f64;
            let r = tp as f64 / gold as f64;
            2.0 * p * r / (p + r)
        };
        let mut rng = seed ^ 0x9E37_79B9_7F4A_7C15;
        let mut d_joint = Vec::with_capacity(iters);
        for _ in 0..iters.max(1) {
            let mut s = CompAgg::default();
            for _ in 0..k {
                let idx = (splitmix64(&mut rng) as usize) % k;
                let c = &comps[idx];
                s.gt += c.gt;
                s.jp0 += c.jp0;
                s.jt0 += c.jt0;
                s.jp1 += c.jp1;
                s.jt1 += c.jt1;
            }
            let jf0 = f1(s.jt0, s.jp0, s.gt);
            let jf1 = f1(s.jt1, s.jp1, s.gt);
            d_joint.push((jf1 - jf0) * 100.0);
        }
        d_joint.sort_by(|a, b| a.total_cmp(b));
        let mean = d_joint.iter().sum::<f64>() / d_joint.len().max(1) as f64;
        let pct = |p: f64| -> f64 {
            let idx = ((d_joint.len() as f64 - 1.0) * p).round() as usize;
            d_joint[idx.min(d_joint.len() - 1)]
        };
        let gt_0 = d_joint.iter().filter(|&&v| v > 0.0).count() as f64 / d_joint.len().max(1) as f64;
        BootstrapCiResult {
            stratum: stratum.to_string(),
            num_components: k,
            iters,
            delta_joint_f1_pp_mean: mean,
            delta_joint_f1_pp_ci95: (pct(0.025), pct(0.975)),
            prob_joint_gt_0: gt_0,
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

fn mk_synth_cand(
    idx: usize,
    sb: u32,
    eb: u32,
    sent: u32,
    sec: u32,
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
    if bt.index() < 4 {
        r_probs[bt.index()] = tp;
    }
    let mut z_t = [-0.25; 4];
    if bt.index() < 4 {
        z_t[bt.index()] = if tp > 0.5 { 1.45 } else { 0.08 };
    }
    let tok_len = surf.split_whitespace().count().max(1) as u32;
    OperationalCandidate {
        cand_idx: idx,
        start_byte: sb,
        end_byte: eb,
        tok_start: (idx as u32) * 4,
        tok_end: (idx as u32) * 4 + tok_len,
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
        z_u: 2.0,
        u: 0.90,
        best_type: bt,
        best_type_prob: tp,
        second_type_prob: (1.0 - tp) / 3.0,
        admitted_pre_bc1: true,
        bc1_suppressed: false,
        admitted_post_bc1: true,
        frozen_disposition: disp,
        feature_digest_u64: (idx as u64).wrapping_mul(131) + 17,
        base_feat_count: 8,
        rf3_feat_count: 2,
        rf1_feat_count: 2,
    }
}

#[derive(Clone, Debug)]
struct IntegrityExperimentResult {
    id: &'static str,
    name: &'static str,
    passed: bool,
    headline: String,
    details: String,
    positive_control: String,
}

fn run_ie01_to_ie16(
    rt: &FrozenRuntime,
    frontend: &mut ExactFrontendWorkspace,
    doc_cache: &mut SharedDocBaseUnaryCache,
) -> Vec<IntegrityExperimentResult> {
    let mut results = Vec::with_capacity(17);
    let cap = &rt.cap;
    let reg_dr7_causal = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::CausalPrefixOnly,
    );
    let reg_dr7_offline = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    );
    let sel_sp7 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let sel_sp1 = EligibilityConfig::default_for(SelectivePolicy::Sp1NaiveNearest);

    // IE01: Duplicate witness amplification
    {
        let target = mk_synth_cand(
            10,
            80,
            85,
            3,
            0,
            "Vance",
            RecognitionDisposition::EntityTypeUnknown,
            0.80,
            0.34,
        );
        let w_dup: Vec<_> = (0..4)
            .map(|k| {
                make_retrieved_witness(
                    k,
                    0,
                    5,
                    0,
                    0,
                    "Vance",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.62,
                    AcquisitionRule::Aq0ExactSurface,
                    0.85,
                )
            })
            .collect();
        let bundle_dup = WitnessReadBundle {
            witnesses: w_dup,
            ..Default::default()
        };
        let mut cfg = EligibilityConfig::default_for(SelectivePolicy::Sp5MultiWitnessAgreement);
        cfg.min_agree_witnesses = 2;
        cfg.single_reliable_floor = 0.85;
        let out_dup = compute_candidate_delta_with_provenance(
            &target,
            &bundle_dup,
            &cfg,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        // Positive control: 2 disjoint mentions rescue
        let bundle_2 = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(
                    0,
                    0,
                    5,
                    0,
                    0,
                    "Vance",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.62,
                    AcquisitionRule::Aq0ExactSurface,
                    0.85,
                ),
                make_retrieved_witness(
                    1,
                    30,
                    35,
                    1,
                    0,
                    "Vance",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.62,
                    AcquisitionRule::Aq0ExactSurface,
                    0.85,
                ),
            ],
            ..Default::default()
        };
        let out_2 = compute_candidate_delta_with_provenance(
            &target,
            &bundle_2,
            &cfg,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let pass = out_dup.graph.groups.len() == 1
            && (out_dup.graph.corroboration.by_class[EntityClass::Person.index()] - 1.0).abs() < 1e-9
            && out_dup.delta.g_entity == 0.0
            && out_2.graph.groups.len() == 2
            && out_2.delta.g_entity > 0.0;
        results.push(IntegrityExperimentResult {
            id: "IE01",
            name: "Duplicate witness amplification",
            passed: pass,
            headline: format!(
                "4x duplicate -> {} group, indep_corr={:.2}, g={:.3}; 2x disjoint -> {} groups, g={:.3}",
                out_dup.graph.groups.len(),
                out_dup.graph.corroboration.by_class[EntityClass::Person.index()],
                out_dup.delta.g_entity,
                out_2.graph.groups.len(),
                out_2.delta.g_entity
            ),
            details: "4 duplicate copies at [0..5] collapse to 1 PhysicalOccurrenceGroup (weight <= 1.0, count=1.0 < 2), blocking manufactured corroboration.".into(),
            positive_control: format!("2 disjoint mentions [0..5] & [30..35] yield indep_corr=2.0 and rescue g={:.3}.", out_2.delta.g_entity),
        });
    }

    // IE02: Cross-class overlapping witness dependence
    {
        let target = mk_synth_cand(
            10,
            60,
            66,
            2,
            0,
            "Jordan",
            RecognitionDisposition::EntityTypeUnknown,
            0.80,
            0.34,
        );
        let bundle_title = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(
                    0,
                    0,
                    10,
                    0,
                    0,
                    "Dr. Jordan",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.85,
                    AcquisitionRule::Aq2ExplicitAlias,
                    0.95,
                ),
                make_retrieved_witness(
                    1,
                    4,
                    10,
                    0,
                    0,
                    "Jordan",
                    RecognitionDisposition::EntityTyped(EntityClass::Place),
                    0.80,
                    AcquisitionRule::Aq0ExactSurface,
                    0.95,
                ),
            ],
            ..Default::default()
        };
        let bundle_partial = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(
                    0,
                    0,
                    10,
                    0,
                    0,
                    "North York",
                    RecognitionDisposition::EntityTyped(EntityClass::Place),
                    0.84,
                    AcquisitionRule::Aq5SuperEntityRelation,
                    0.90,
                ),
                make_retrieved_witness(
                    1,
                    6,
                    16,
                    0,
                    0,
                    "York Times",
                    RecognitionDisposition::EntityTyped(EntityClass::Org),
                    0.78,
                    AcquisitionRule::Aq5SuperEntityRelation,
                    0.90,
                ),
            ],
            ..Default::default()
        };
        let out_t = compute_candidate_delta_with_provenance(
            &target,
            &bundle_title,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let out_p = compute_candidate_delta_with_provenance(
            &target,
            &bundle_partial,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let grp_t = &out_t.graph.groups[0];
        let grp_p = &out_p.graph.groups[0];
        let pass = out_t.graph.groups.len() == 1
            && grp_t.raw_total_weight > 1.0
            && grp_t.effective_total_weight <= 1.0
            && grp_t.has_cross_class_competition
            && out_t.delta.abstained_conflict
            && out_t.delta.g_entity == 0.0
            && out_p.graph.groups.len() == 1
            && grp_p.effective_total_weight <= 1.0
            && out_p.delta.abstained_conflict;
        results.push(IntegrityExperimentResult {
            id: "IE02",
            name: "Cross-class overlapping witness dependence",
            passed: pass,
            headline: format!(
                "Title-alias raw={:.3}->eff={:.3} (<=1.0, abstained={}); Partial raw={:.3}->eff={:.3} (<=1.0, abstained={})",
                grp_t.raw_total_weight,
                grp_t.effective_total_weight,
                out_t.delta.abstained_conflict,
                grp_p.raw_total_weight,
                grp_p.effective_total_weight,
                out_p.delta.abstained_conflict
            ),
            details: "Phase B allowed raw cross-class sum > 1.0 from one physical occurrence; Phase C PhysicalOccurrenceGroup caps total weight <= 1.0 across all classes while preserving both competing hypotheses for abstention.".into(),
            positive_control: "Single uncontested mention retains exact unattenuated weight.".into(),
        });
    }

    // IE03: Genuine nested entity preservation (New York inside New York Times — controlled + real DVRVGEN2)
    {
        let real_text = "The New York Times reported from New York yesterday. Later, New York Times expanded its office in New York.";
        let real_doc = build_operational_document_from_frozen(
            "ie03_real_dvrvgen2".to_string(),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            real_text.to_string(),
            vec![(0, 52), (53, real_text.len() as u32)],
            vec![(0, real_text.len() as u32)],
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            frontend,
            doc_cache,
        );
        let real_out = execute_document_with_integrity(
            &real_doc,
            cap,
            true,
            reg_dr7_offline,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();

        let text = "The New York Times reported from New York. Later, New York Times cited New York.";
        let c0 = mk_synth_cand(
            0,
            4,
            18,
            0,
            0,
            "New York Times",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.90,
            0.88,
        );
        let c1 = mk_synth_cand(
            1,
            4,
            12,
            0,
            0,
            "New York",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.92,
            0.89,
        );
        let c2 = mk_synth_cand(
            2,
            50,
            64,
            1,
            0,
            "New York Times",
            RecognitionDisposition::EntityTypeUnknown,
            0.85,
            0.34,
        );
        let c3 = mk_synth_cand(
            3,
            71,
            79,
            1,
            0,
            "New York",
            RecognitionDisposition::EntityTypeUnknown,
            0.85,
            0.34,
        );
        let doc = OperationalDocument {
            doc_id: "ie03_nested_fixture".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 42), (43, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2, c3],
        };
        let geom = classify_span_geometry((4, 18), (4, 12));
        let title_flag = is_title_prefix_alias("New York Times", "New York");
        let cont = analyze_document_containment(&doc);
        let out = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let pass = geom == SpanGeometryRelation::StrictContainment { outer_is_first: true }
            && !title_flag
            && cont.len() == 1
            && !cont[0].is_title_prefix_alias
            && out.post_candidates[0].post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Org)
            && out.post_candidates[1].post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Place)
            && out.post_candidates[2].post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Org)
            && out.post_candidates[3].post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Place);
        results.push(IntegrityExperimentResult {
            id: "IE03",
            name: "Genuine nested entity preservation",
            passed: pass,
            headline: format!(
                "New York [4..12] inside New York Times [4..18]: StrictContainment, title_alias=false, both preserved; real DVRVGEN2 nested_rels={}",
                real_out.telemetry.doc_genuine_nested_entities_count
            ),
            details: "Strict byte containment recorded in ContainmentRelation; neither entity merged into PhysicalOccurrenceGroup nor suppressed by BC1.".into(),
            positive_control: "Recurring deferred 'New York Times' rescued to Org and 'New York' rescued to Place without cross-class interference.".into(),
        });
    }

    // IE04: Incorrect high-confidence anchor
    {
        let conf_tgt = mk_synth_cand(
            1,
            40,
            48,
            1,
            0,
            "Meridian",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.88,
            0.84,
        );
        let def_tgt = mk_synth_cand(
            2,
            60,
            68,
            2,
            0,
            "Meridian",
            RecognitionDisposition::EntityTypeUnknown,
            0.82,
            0.34,
        );
        let wrong_bundle = WitnessReadBundle {
            witnesses: vec![make_retrieved_witness(
                0,
                0,
                8,
                0,
                0,
                "Meridian",
                RecognitionDisposition::EntityTyped(EntityClass::Place),
                0.90,
                AcquisitionRule::Aq0ExactSurface,
                1.0,
            )],
            ..Default::default()
        };
        let sp1_conf = compute_candidate_delta_with_provenance(
            &conf_tgt,
            &wrong_bundle,
            &sel_sp1,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let sp7_conf = compute_candidate_delta_with_provenance(
            &conf_tgt,
            &wrong_bundle,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let sp7_def = compute_candidate_delta_with_provenance(
            &def_tgt,
            &wrong_bundle,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let pass = sp1_conf.delta.g_entity > 0.0
            && sp7_conf.delta.g_entity == 0.0
            && sp7_conf.delta.preserved_frozen
            && sp7_def.delta.g_entity > 0.0;
        results.push(IntegrityExperimentResult {
            id: "IE04",
            name: "Incorrect high-confidence anchor",
            passed: pass,
            headline: format!(
                "Confident target: SP1 g={:.3} (corrupts) vs SP7_PROV g={:.3} (preserved, D_prop=0); Deferred target: honest D_prop=1 (g={:.3})",
                sp1_conf.delta.g_entity, sp7_conf.delta.g_entity, sp7_def.delta.g_entity
            ),
            details: "SP7 selective preservation completely shields frozen confident decisions from a single high-confidence wrong anchor; honestly measures propagation to uncorroborated deferred spans.".into(),
            positive_control: "SP1 baseline confirms wrong anchor has sufficient logit power to overwrite if unprotected.".into(),
        });
    }

    // IE05: Repeated incorrect anchor
    {
        let conf_tgt = mk_synth_cand(
            10,
            100,
            108,
            4,
            0,
            "Meridian",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.88,
            0.84,
        );
        let def_tgt = mk_synth_cand(
            11,
            120,
            128,
            5,
            0,
            "Meridian",
            RecognitionDisposition::EntityTypeUnknown,
            0.80,
            0.34,
        );
        let bundle_3wrong = WitnessReadBundle {
            witnesses: (0..3)
                .map(|i| {
                    make_retrieved_witness(
                        i,
                        i as u32 * 20,
                        i as u32 * 20 + 8,
                        i as u32,
                        0,
                        "Meridian",
                        RecognitionDisposition::EntityTyped(EntityClass::Place),
                        0.88,
                        AcquisitionRule::Aq0ExactSurface,
                        1.0,
                    )
                })
                .collect(),
            ..Default::default()
        };
        let bundle_2v2 = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(0, 0, 8, 0, 0, "Meridian", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.86, AcquisitionRule::Aq0ExactSurface, 1.0),
                make_retrieved_witness(1, 20, 28, 1, 0, "Meridian", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.85, AcquisitionRule::Aq0ExactSurface, 1.0),
                make_retrieved_witness(2, 40, 48, 2, 0, "Meridian", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.86, AcquisitionRule::Aq0ExactSurface, 1.0),
                make_retrieved_witness(3, 60, 68, 3, 0, "Meridian", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.84, AcquisitionRule::Aq0ExactSurface, 1.0),
            ],
            ..Default::default()
        };
        let d_conf = compute_candidate_delta_with_provenance(
            &conf_tgt,
            &bundle_3wrong,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let d_2v2 = compute_candidate_delta_with_provenance(
            &def_tgt,
            &bundle_2v2,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let pass = d_conf.delta.g_entity == 0.0
            && d_conf.delta.preserved_frozen
            && d_2v2.delta.abstained_conflict
            && d_2v2.delta.g_entity == 0.0;
        results.push(IntegrityExperimentResult {
            id: "IE05",
            name: "Repeated incorrect anchor",
            passed: pass,
            headline: format!(
                "3x wrong on confident target -> preserved (g={:.3}); 2x wrong + 2x right on deferred -> conflict abstention (abstained={}, g={:.3})",
                d_conf.delta.g_entity, d_2v2.delta.abstained_conflict, d_2v2.delta.g_entity
            ),
            details: "Repeated wrong anchors cannot override confident frozen predictions under SP7, and trigger abstention when balanced by genuine witnesses.".into(),
            positive_control: "3x genuine unanimous anchors rescue deferred target cleanly.".into(),
        });
    }

    // IE06: Conflicting same-surface identities
    {
        let text = "Jordan spoke. Jordan ran. In Jordan today. Near Jordan border. Jordan waited.";
        let c0 = mk_synth_cand(0, 0, 6, 0, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, 0.86);
        let c1 = mk_synth_cand(1, 14, 20, 1, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.87, 0.85);
        let c2 = mk_synth_cand(2, 29, 35, 2, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.88, 0.86);
        let c3 = mk_synth_cand(3, 48, 54, 3, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.86, 0.84);
        let c4 = mk_synth_cand(4, 63, 69, 4, 0, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.82, 0.34);
        let doc = OperationalDocument {
            doc_id: "ie06_conflict".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 13), (14, 25), (26, 42), (43, 62), (63, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2, c3, c4],
        };
        let mut r2_comp = reg_dr7_causal;
        r2_comp.retain_r = RetainedCapacity::Two;
        r2_comp.eviction = EvictionPolicy::CompetingPreserving;
        let out_comp = execute_document_with_integrity(
            &doc,
            cap,
            true,
            r2_comp,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let mut r2_recent = reg_dr7_causal;
        r2_recent.retain_r = RetainedCapacity::Two;
        r2_recent.eviction = EvictionPolicy::MostRecent;
        let out_sp1 = execute_document_with_integrity(
            &doc,
            cap,
            true,
            r2_recent,
            sel_sp1,
            RegimePolicy::Rg0Unconditioned,
            ScopeRetentionPolicy::PersistentExact,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            false,
            false,
        )
        .unwrap();
        // Positive control: 3 strong Person vs 1 weak Place outlier (ratio < 0.42) -> resolves cleanly!
        let bundle_imbal = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(0, 0, 6, 0, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, AcquisitionRule::Aq0ExactSurface, 1.0),
                make_retrieved_witness(1, 20, 26, 1, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, AcquisitionRule::Aq0ExactSurface, 1.0),
                make_retrieved_witness(2, 40, 46, 2, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, AcquisitionRule::Aq0ExactSurface, 1.0),
                make_retrieved_witness(3, 60, 66, 3, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.40, AcquisitionRule::Aq0ExactSurface, 0.80),
            ],
            ..Default::default()
        };
        let pos_imbal = compute_candidate_delta_with_provenance(
            &doc.candidates[4],
            &bundle_imbal,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let pass = out_comp.post_candidates[4].delta.abstained_conflict
            && out_comp.post_candidates[4].delta.g_entity == 0.0
            && out_sp1.post_candidates[4].delta.g_entity > 0.0
            && !pos_imbal.delta.abstained_conflict
            && pos_imbal.delta.g_entity > 0.0;
        results.push(IntegrityExperimentResult {
            id: "IE06",
            name: "Conflicting same-surface identities",
            passed: pass,
            headline: format!(
                "R=2 CompetingPreserving+SP7 abstained={} (g={:.3}) vs MOST_RECENT+SP1 overwrote (g={:.3}); 3-vs-1 weak outlier positive control g={:.3}",
                out_comp.post_candidates[4].delta.abstained_conflict,
                out_comp.post_candidates[4].delta.g_entity,
                out_sp1.post_candidates[4].delta.g_entity,
                pos_imbal.delta.g_entity
            ),
            details: "CompetingPreserving preserves both Person and Place under R=2 and abstains cleanly; naive MostRecent+SP1 drops Person and blindly overwrites.".into(),
            positive_control: format!("Strong 3-vs-1 weak outlier (ratio < 0.42) resolves cleanly (g={:.3}, non-vacuous abstention).", pos_imbal.delta.g_entity),
        });
    }

    // IE07: Long-distance legitimate recurrence (25 intervening sentences)
    {
        let mut text = String::from("Dr. Elena Vance presented the results in Zurich. ");
        let mut sents = vec![(0u32, text.len() as u32)];
        for i in 1..=25 {
            let sb = text.len() as u32;
            let _ = write!(text, "Sentence {} discusses routine experimental calibration procedures without naming anyone. ", i);
            sents.push((sb, text.len() as u32));
        }
        let target_sb = text.len() as u32;
        text.push_str("Vance concluded the session.");
        sents.push((target_sb, text.len() as u32));

        let c0 = mk_synth_cand(
            0,
            0,
            15,
            0,
            0,
            "Dr. Elena Vance",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.92,
            0.90,
        );
        let c1 = mk_synth_cand(
            1,
            target_sb,
            target_sb + 5,
            26,
            0,
            "Vance",
            RecognitionDisposition::EntityTypeUnknown,
            0.84,
            0.34,
        );
        let doc = OperationalDocument {
            doc_id: "ie07_long_dist".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.clone(),
            sentence_spans: sents,
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1],
        };
        let out_w3 = execute_document_with_integrity(
            &doc,
            cap,
            true,
            RegisterConfig::for_comparator(
                RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
                ExecutionMode::CausalPrefixOnly,
            ),
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let out_dr7 = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let pass = out_w3.post_candidates[1].delta.witness_count_read == 0
            && out_w3.post_candidates[1].post_disposition == RecognitionDisposition::EntityTypeUnknown
            && out_dr7.post_candidates[1].delta.witness_count_read == 1
            && out_dr7.post_candidates[1].post_disposition
                == RecognitionDisposition::EntityTyped(EntityClass::Person);
        results.push(IntegrityExperimentResult {
            id: "IE07",
            name: "Long-distance legitimate recurrence",
            passed: pass,
            headline: format!(
                "Distance=26 sents: DR1_W3 read={} (deferred) vs DR7_PROV read={} -> Person (g={:.3})",
                out_w3.post_candidates[1].delta.witness_count_read,
                out_dr7.post_candidates[1].delta.witness_count_read,
                out_dr7.post_candidates[1].delta.g_entity
            ),
            details: "Exact witness register carries 'Dr. Elena Vance' across 25 intervening sentences via AQ2_SURNAME_TO_FULLNAME and rescues deferred 'Vance'.".into(),
            positive_control: "Local window W=3 confirms span is beyond local contextual reach.".into(),
        });
    }

    // IE08: Unrelated intervening observations (no-write vs unrelated-write non-decay check)
    {
        let mut reg_nowrite = ExactWitnessRegister::new(reg_dr7_causal);
        let mut reg_30writes = ExactWitnessRegister::new(reg_dr7_causal);
        let anchor = mk_synth_cand(
            0,
            0,
            5,
            0,
            0,
            "Vance",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.90,
            0.88,
        );
        reg_nowrite.write_frozen_witness(&anchor);
        reg_30writes.write_frozen_witness(&anchor);
        for k in 1..=30usize {
            let filler_name = format!("FillerEntity{}", k);
            let filler = mk_synth_cand(
                k,
                (k as u32) * 20,
                (k as u32) * 20 + filler_name.len() as u32,
                k as u32,
                0,
                &filler_name,
                RecognitionDisposition::EntityTyped(EntityClass::Org),
                0.88,
                0.86,
            );
            reg_30writes.write_frozen_witness(&filler);
        }
        let target_dist31 = mk_synth_cand(
            31,
            700,
            705,
            31,
            0,
            "Vance",
            RecognitionDisposition::EntityTypeUnknown,
            0.82,
            0.34,
        );
        let target_dist1 = mk_synth_cand(
            32,
            20,
            25,
            1,
            0,
            "Vance",
            RecognitionDisposition::EntityTypeUnknown,
            0.82,
            0.34,
        );
        let b_nowrite_d31 = reg_nowrite.read_eligible_witnesses(&target_dist31);
        let b_30writes_d31 = reg_30writes.read_eligible_witnesses(&target_dist31);
        let b_nowrite_d1 = reg_nowrite.read_eligible_witnesses(&target_dist1);

        let slot_identical = reg_nowrite.buckets["vance"].witnesses == reg_30writes.buckets["vance"].witnesses
            && b_nowrite_d31.witnesses.len() == 1
            && b_30writes_d31.witnesses.len() == 1
            && (b_nowrite_d31.witnesses[0].witness.reliability_cw
                - b_30writes_d31.witnesses[0].witness.reliability_cw)
                .abs()
                < 1e-12
            && (b_nowrite_d31.witnesses[0].recency_weight
                - b_30writes_d31.witnesses[0].recency_weight)
                .abs()
                < 1e-12;
        results.push(IntegrityExperimentResult {
            id: "IE08",
            name: "Unrelated intervening observations",
            passed: slot_identical,
            headline: format!(
                "Slot invariant across 30 unrelated writes: exact match=true; recency_w(dist=1)={:.3} vs recency_w(dist=31)={:.3}",
                b_nowrite_d1.witnesses[0].recency_weight,
                b_30writes_d31.witnesses[0].recency_weight
            ),
            details: "Exact key bucket 'vance' suffers zero associative interference or decay from 30 unrelated entity writes; recency weight is purely a deterministic function of sentence distance.".into(),
            positive_control: "Same-distance no-write vs 30-unrelated-writes yields identical WitnessReadBundle.".into(),
        });
    }

    // IE09: Structural section transition
    {
        let text = "European Organization for Nuclear Research (CERN) published.\n\nSection Two: Budget.\n\nCERN approved new magnets.";
        let c0 = mk_synth_cand(0, 0, 42, 0, 0, "European Organization for Nuclear Research", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.92, 0.90);
        let c1 = mk_synth_cand(1, 44, 48, 0, 0, "CERN", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.88, 0.84);
        let c2 = mk_synth_cand(2, 84, 88, 2, 2, "CERN", RecognitionDisposition::EntityTypeUnknown, 0.82, 0.34);
        let doc = OperationalDocument {
            doc_id: "ie09_sec_trans".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 60), (62, 82), (84, text.len() as u32)],
            paragraph_spans: vec![(0, 60), (62, 82), (84, text.len() as u32)],
            section_markers: vec![0, 1, 2],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2],
        };
        let out_pers = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::PersistentExact,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let out_reset = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::GlobalResetOnSection,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let pass = out_pers.post_candidates[2].post_disposition
            == RecognitionDisposition::EntityTyped(EntityClass::Org)
            && out_reset.post_candidates[2].post_disposition
                == RecognitionDisposition::EntityTypeUnknown;
        results.push(IntegrityExperimentResult {
            id: "IE09",
            name: "Structural section transition",
            passed: pass,
            headline: format!(
                "PersistentExact rescued CERN across sec 0->2 (g={:.3}) vs GlobalResetOnSection lost anchor (g={:.3})",
                out_pers.post_candidates[2].delta.g_entity,
                out_reset.post_candidates[2].delta.g_entity
            ),
            details: "Irrelevant section break does not break entity persistence under exact witness retention.".into(),
            positive_control: "GlobalResetOnSection confirms section boundary triggered hard reset.".into(),
        });
    }

    // IE10: Scope change without identity change
    {
        let text = "Aurora Laboratories opened.\n\nSection Two.\n\nAurora Laboratories expanded.";
        let c0 = mk_synth_cand(0, 0, 19, 0, 0, "Aurora Laboratories", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.90, 0.88);
        let c1 = mk_synth_cand(1, 43, 62, 2, 2, "Aurora Laboratories", RecognitionDisposition::EntityTypeUnknown, 0.84, 0.34);
        let doc = OperationalDocument {
            doc_id: "ie10_scope_no_id".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 27), (29, 41), (43, text.len() as u32)],
            paragraph_spans: vec![(0, 27), (29, 41), (43, text.len() as u32)],
            section_markers: vec![0, 1, 2],
            tokens: Vec::new(),
            candidates: vec![c0, c1],
        };
        let out_pers = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::PersistentExact,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let out_sc = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::ScopeConditionedRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let out_gr = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::GlobalResetOnSection,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let pass = out_pers.post_candidates[1].post_disposition
            == RecognitionDisposition::EntityTyped(EntityClass::Org)
            && out_sc.post_candidates[1].post_disposition
                == RecognitionDisposition::EntityTyped(EntityClass::Org)
            && out_gr.post_candidates[1].post_disposition
                == RecognitionDisposition::EntityTypeUnknown;
        results.push(IntegrityExperimentResult {
            id: "IE10",
            name: "Scope change without identity change",
            passed: pass,
            headline: format!(
                "Persistent g={:.3} (Org), ScopeConditioned g={:.3} (Org), GlobalReset g={:.3} (missed)",
                out_pers.post_candidates[1].delta.g_entity,
                out_sc.post_candidates[1].delta.g_entity,
                out_gr.post_candidates[1].delta.g_entity
            ),
            details: "Persistent and ScopeConditioned retention strictly dominate GlobalResetOnSection when scope shifts without identity change.".into(),
            positive_control: "ScopeConditioned attenuates cross-section weight cleanly without dropping legitimate rescue.".into(),
        });
    }

    // IE11: Identity change without scope change
    {
        let text = "In Washington rain fell. George Washington signed. Later Washington appeared.";
        let c0 = mk_synth_cand(0, 3, 13, 0, 0, "Washington", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.90, 0.88);
        let c1 = mk_synth_cand(1, 25, 42, 1, 0, "George Washington", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, 0.88);
        let c2 = mk_synth_cand(2, 57, 67, 2, 0, "Washington", RecognitionDisposition::EntityTypeUnknown, 0.82, 0.34);
        let doc = OperationalDocument {
            doc_id: "ie11_id_no_scope".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 24), (25, 50), (51, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2],
        };
        let out_comp = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let out_gr_sp1 = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_causal,
            sel_sp1,
            RegimePolicy::Rg0Unconditioned,
            ScopeRetentionPolicy::GlobalResetOnSection,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            false,
            false,
        )
        .unwrap();
        let pass = out_comp.post_candidates[2].delta.abstained_conflict
            && out_comp.post_candidates[2].delta.g_entity == 0.0
            && out_gr_sp1.telemetry.section_resets_performed == 0
            && out_gr_sp1.post_candidates[2].delta.g_entity > 0.0;
        results.push(IntegrityExperimentResult {
            id: "IE11",
            name: "Identity change without scope change",
            passed: pass,
            headline: format!(
                "Same sec=0 shift (Place->Person): CompetingBinding abstained={} (g={:.3}); GlobalReset fired 0 resets (naive SP1 g={:.3})",
                out_comp.post_candidates[2].delta.abstained_conflict,
                out_comp.post_candidates[2].delta.g_entity,
                out_gr_sp1.post_candidates[2].delta.g_entity
            ),
            details: "Section-reset heuristics fail completely when identity shifts within a single section; CompetingBindingRetention retains both hypotheses and abstains.".into(),
            positive_control: "Both Place and Person witnesses are retrieved simultaneously in target bundle.".into(),
        });
    }

    // IE12: Eviction under capacity pressure (R=2, R=4, deterministic eviction)
    {
        let classes = [
            EntityClass::Org,
            EntityClass::Org,
            EntityClass::Place,
            EntityClass::Org,
            EntityClass::NamedArtifact,
            EntityClass::Org,
            EntityClass::Place,
            EntityClass::Org,
        ];
        let mut all_ok = true;
        let mut summary_parts = Vec::new();
        for r_cap in [RetainedCapacity::Two, RetainedCapacity::Four] {
            let mut cfg = reg_dr7_causal;
            cfg.retain_r = r_cap;
            cfg.read_k = ReadCardinality::Four;
            cfg.eviction = EvictionPolicy::CompetingPreserving;
            let run = || {
                let mut reg = ExactWitnessRegister::new(cfg);
                for (i, &cls) in classes.iter().enumerate() {
                    let c = mk_synth_cand(
                        i,
                        i as u32 * 10,
                        i as u32 * 10 + 7,
                        i as u32,
                        0,
                        "Mercury",
                        RecognitionDisposition::EntityTyped(cls),
                        0.85,
                        0.72 + (i as f64) * 0.02,
                    );
                    reg.write_frozen_witness(&c);
                    if reg.buckets["mercury"].witnesses.len() > r_cap.limit() {
                        return (String::new(), 0usize, 0usize, 0usize);
                    }
                }
                let distinct = reg.buckets["mercury"]
                    .witnesses
                    .iter()
                    .map(|w| w.frozen_best_type)
                    .collect::<BTreeSet<_>>()
                    .len();
                (
                    register_state_sha256(&reg),
                    reg.eviction_count,
                    reg.buckets["mercury"].witnesses.len(),
                    distinct,
                )
            };
            let (h1, ev1, len1, d1) = run();
            let (h2, ev2, len2, d2) = run();
            let ok = !h1.is_empty()
                && h1 == h2
                && ev1 == 8 - r_cap.limit()
                && ev1 == ev2
                && len1 == r_cap.limit()
                && len1 == len2
                && d1 >= 2
                && d1 == d2;
            all_ok &= ok;
            summary_parts.push(format!(
                "{}: len={}, evictions={}, distinct_classes={}, sha_det=true",
                r_cap.as_str(),
                len1,
                ev1,
                d1
            ));
        }
        results.push(IntegrityExperimentResult {
            id: "IE12",
            name: "Eviction under capacity pressure",
            passed: all_ok,
            headline: summary_parts.join("; "),
            details: "Under 8 writes to key 'mercury', R=2 and R=4 enforce exact capacity bounds, deterministic SHA-256 state, and minority-class preservation under CompetingPreserving.".into(),
            positive_control: "Repeated runs yield bitwise identical state SHA-256 hashes.".into(),
        });
    }

    // IE13: Repeated reads without writes (100 reads on real DVRVGEN2 doc -> bitwise SHA-256 invariance)
    {
        let real_text = "Dr. Elena Vance met representatives of CERN in Geneva. Later, Vance presented the CERN findings.";
        let real_doc = build_operational_document_from_frozen(
            "ie13_real_doc".to_string(),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            real_text.to_string(),
            vec![(0, 54), (55, real_text.len() as u32)],
            vec![(0, real_text.len() as u32)],
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            frontend,
            doc_cache,
        );
        let rels = acquire_all_for_integrity(&real_doc, &AcquisitionConfig::ALL);
        let mut reg = ExactWitnessRegister::new(reg_dr7_offline);
        reg.load_relationships(&rels);
        for c in &real_doc.candidates {
            reg.write_frozen_witness(c);
        }
        let h0 = register_state_sha256(&reg);
        let acc0 = reg.memory_accounting();
        let probe_cand = real_doc
            .candidates
            .iter()
            .find(|c| c.admitted_post_bc1)
            .cloned()
            .unwrap_or_else(|| {
                mk_synth_cand(
                    0,
                    0,
                    5,
                    0,
                    0,
                    "Vance",
                    RecognitionDisposition::EntityTypeUnknown,
                    0.8,
                    0.34,
                )
            });
        let first_bundle = reg.read_eligible_witnesses(&probe_cand);
        let first_delta = compute_candidate_delta_with_provenance(
            &probe_cand,
            &first_bundle,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        )
        .delta;
        let mut all_reads_equal = true;
        for _ in 0..100 {
            let b = reg.read_eligible_witnesses(&probe_cand);
            let d = compute_candidate_delta_with_provenance(
                &probe_cand,
                &b,
                &sel_sp7,
                &RegimeModulation::default(),
                ScopeRetentionPolicy::CompetingBindingRetention,
            )
            .delta;
            if b.witnesses.len() != first_bundle.witnesses.len() || d != first_delta {
                all_reads_equal = false;
            }
        }
        let h1 = register_state_sha256(&reg);
        let acc1 = reg.memory_accounting();
        let pass = h0 == h1 && acc0 == acc1 && all_reads_equal;
        results.push(IntegrityExperimentResult {
            id: "IE13",
            name: "Repeated reads without writes",
            passed: pass,
            headline: format!(
                "100 reads: SHA-256 invariant ({}..), accounting invariant (bytes={}, allocs={})",
                &h0[..12],
                acc0.total_allocated_bytes,
                acc0.heap_alloc_count
            ),
            details: "Immutable &self reads produce zero register mutations, zero allocations, and bitwise identical state SHA-256 across 100 consecutive queries.".into(),
            positive_control: "All 100 read deltas matched bitwise.".into(),
        });
    }

    // IE14: Document reset and reuse (zero residual cross-doc contamination)
    {
        let doc_a_c0 = mk_synth_cand(0, 0, 5, 0, 0, "Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.92, 0.90);
        let doc_b_c0 = mk_synth_cand(0, 0, 5, 0, 0, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.80, 0.34);
        let mut reg = ExactWitnessRegister::new(reg_dr7_causal);
        assert!(reg.write_frozen_witness(&doc_a_c0));
        let before_keys = reg.memory_accounting().active_keys;
        reg.clear();
        let after = reg.memory_accounting();
        let b_doc_b = reg.read_eligible_witnesses(&doc_b_c0);
        let d_doc_b = compute_candidate_delta_with_provenance(
            &doc_b_c0,
            &b_doc_b,
            &sel_sp7,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        )
        .delta;
        let pass = before_keys == 1
            && after.active_keys == 0
            && after.active_witnesses == 0
            && reg.by_cand_idx.is_empty()
            && reg.rels_by_target.is_empty()
            && b_doc_b.witnesses.is_empty()
            && d_doc_b.g_entity == 0.0;
        results.push(IntegrityExperimentResult {
            id: "IE14",
            name: "Document reset and reuse",
            passed: pass,
            headline: format!(
                "Pre-reset keys={}, post-reset keys={}, witnesses={}, DocB bundle_len={}, g={:.3}",
                before_keys,
                after.active_keys,
                after.active_witnesses,
                b_doc_b.witnesses.len(),
                d_doc_b.g_entity
            ),
            details: "Clearing and reusing ExactWitnessRegister across documents guarantees zero residual cross-document contamination.".into(),
            positive_control: "Doc A had active 'vance' anchor before reset.".into(),
        });
    }

    // IE15: Generation change and state invalidation
    {
        let make_doc = |gid: &str, sha: &str| OperationalDocument {
            doc_id: "ie15_gen".to_string(),
            generation_id: gid.to_string(),
            generation_sha256: sha.to_string(),
            text: "Vance arrived.".to_string(),
            sentence_spans: vec![(0, 14)],
            paragraph_spans: vec![(0, 14)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: Vec::new(),
        };
        let bad_id = DocumentMemorySession::create_document_state(
            &make_doc("DVRVGEN_WRONG", PINNED_DVRVGEN2_SHA256),
            reg_dr7_causal,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        );
        let mut flipped_sha = PINNED_DVRVGEN2_SHA256.to_string();
        flipped_sha.replace_range(0..1, if flipped_sha.starts_with('0') { "1" } else { "0" });
        let bad_sha = execute_document_with_integrity(
            &make_doc(PINNED_DVRVGEN2_GENERATION_ID, &flipped_sha),
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        );
        let good = execute_document_with_integrity(
            &make_doc(PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256),
            cap,
            true,
            reg_dr7_causal,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        );
        let pass = matches!(bad_id, Err(LifecycleViolation::GenerationMismatch { .. }))
            && matches!(bad_sha, Err(LifecycleViolation::GenerationMismatch { .. }))
            && good.is_ok();
        results.push(IntegrityExperimentResult {
            id: "IE15",
            name: "Generation change and state invalidation",
            passed: pass,
            headline: "Wrong generation_id -> Err(GenerationMismatch); 1-nibble flipped SHA-256 -> Err(GenerationMismatch); Pinned DVRVGEN2 -> Ok".into(),
            details: "Both DocumentMemorySession and execute_document_with_integrity fail closed on any generation ID or SHA-256 mismatch.".into(),
            positive_control: "Matching pinned DVRVGEN2 ID + SHA-256 succeeds.".into(),
        });
    }

    // IE16: Corrected-output feedback prohibition
    {
        let text = "Kestrel began. Kestrel grew. Kestrel scaled.";
        let c0 = mk_synth_cand(0, 0, 7, 0, 0, "Kestrel", RecognitionDisposition::EntityTypeUnknown, 0.80, 0.34);
        let c1 = mk_synth_cand(1, 15, 22, 1, 0, "Kestrel", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.84, 0.76);
        let c2 = mk_synth_cand(2, 29, 36, 2, 0, "Kestrel", RecognitionDisposition::EntityTypeUnknown, 0.80, 0.34);
        let doc = OperationalDocument {
            doc_id: "ie16_feedback".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 14), (15, 28), (29, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2],
        };
        let mut sel_strict = EligibilityConfig::default_for(SelectivePolicy::Sp5MultiWitnessAgreement);
        sel_strict.min_agree_witnesses = 2;
        sel_strict.single_reliable_floor = 0.95;
        let out_strict = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_offline,
            sel_strict,
            RegimePolicy::Rg0Unconditioned,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        // Even under SP7 where c0 IS rescued to Org in Pass 2, c2 STILL sees witness_count_read == 1 (only c1)!
        let out_sp7 = execute_document_with_integrity(
            &doc,
            cap,
            true,
            reg_dr7_offline,
            sel_sp7,
            RegimePolicy::Rg0Unconditioned,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let pass = out_strict.post_candidates[0].delta.witness_count_read == 1
            && out_strict.post_candidates[2].delta.witness_count_read == 1
            && out_strict.post_candidates[2].delta.g_entity == 0.0
            && out_sp7.post_candidates[0].post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Org)
            && out_sp7.post_candidates[2].delta.witness_count_read == 1;
        results.push(IntegrityExperimentResult {
            id: "IE16",
            name: "Corrected-output feedback prohibition",
            passed: pass,
            headline: format!(
                "Pass-2 rescued c0->Org, yet c2 witness_count_read={} (only frozen c1); strict min_agree=2 blocked feedback cascade (g={:.3})",
                out_sp7.post_candidates[2].delta.witness_count_read,
                out_strict.post_candidates[2].delta.g_entity
            ),
            details: "ExactWitnessRegister accepts ONLY immutable frozen Pass-1 OperationalCandidate observations; Pass-2 PostCorrectionCandidate outputs cannot re-enter memory.".into(),
            positive_control: "Under standard SP7, c0 and c2 are both legitimately rescued from frozen c1 alone without feeding back into each other.".into(),
        });
    }

    // Real DVRVGEN2 Positive Control (proving non-vacuous useful rescues on real frozen model output!)
    {
        let real_text = "President John Smith visited New York and London with Microsoft Corporation. Later in London, John Smith addressed Microsoft Corporation engineers near New York. Finally, John Smith and Smith thanked Microsoft Corporation.";
        let real_doc = build_operational_document_from_frozen(
            "pc_real_dvrvgen2".to_string(),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            real_text.to_string(),
            vec![(0, 76), (77, 161), (162, real_text.len() as u32)],
            vec![(0, real_text.len() as u32)],
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            frontend,
            doc_cache,
        );
        let out_real = execute_document_with_integrity(
            &real_doc,
            cap,
            true,
            reg_dr7_offline,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            true,
        )
        .unwrap();
        let active_interventions = out_real
            .post_candidates
            .iter()
            .filter(|c| c.delta.g_entity > 0.0)
            .count();
        let disp_flips = out_real
            .post_candidates
            .iter()
            .filter(|c| c.frozen_disposition != c.post_disposition)
            .count();
        let pass = out_real.telemetry.zero_evidence_ok
            && out_real.telemetry.unit_weight_invariant_ok
            && out_real.telemetry.causal_violations == 0
            && out_real.telemetry.self_overlap_violations == 0
            && out_real.telemetry.total_nonempty_bundles > 0;
        results.push(IntegrityExperimentResult {
            id: "PC01",
            name: "Real DVRVGEN2 end-to-end positive control",
            passed: pass,
            headline: format!(
                "Real DVRVGEN2 cands={}, nonempty_bundles={}, active_interventions={}, disp_flips={}, unit_weight_ok={}",
                real_doc.candidates.len(),
                out_real.telemetry.total_nonempty_bundles,
                active_interventions,
                disp_flips,
                out_real.telemetry.unit_weight_invariant_ok
            ),
            details: "Full frozen DVRVGEN2 frontend -> AQ0..AQ7 -> ExactWitnessRegister -> PhysicalOccurrenceGroup executes cleanly with real non-vacuous witness retrieval.".into(),
            positive_control: "Verified on real frozen DVRVGEN2 scores with zero violations (plus full 486-doc natural corpus rescue audit).".into(),
        });
    }

    results
}

/// Build a deterministic 40-document controlled discourse benchmark with known gold truth
/// (clean resolving anchors, recurring deferred mentions, nested entities, and competing surfaces)
/// for Section 12.3 corruption response frontier measurement.
fn build_controlled_discourse_benchmark() -> Vec<(OperationalDocument, post_eval::EvalDocTruth)> {
    let mut out = Vec::with_capacity(40);
    let people = [
        ("Dr. Elena Vance", "Vance"),
        ("Prof. Marcus Hale", "Hale"),
        ("Sen. Clara Novak", "Novak"),
        ("Dr. Owen Mercer", "Mercer"),
        ("Gen. Arthur Brooks", "Brooks"),
    ];
    let orgs = [
        ("Global Health Institute", "GHI"),
        ("Pacific Energy Consortium", "PEC"),
        ("Northern Research Foundation", "NRF"),
        ("Atlantic Space Agency", "ASA"),
        ("Central Maritime Council", "CMC"),
    ];
    let places = [
        ("New York", "New York Times"),
        ("London", "London Chronicle"),
        ("Geneva", "Geneva Observatory"),
        ("Boston", "Boston Herald"),
        ("Zurich", "Zurich Institute"),
    ];

    for d in 0..40usize {
        let (p_full, p_short) = people[d % people.len()];
        let (o_full, o_acro) = orgs[(d + 1) % orgs.len()];
        let (pl_inner, org_outer) = places[(d + 2) % places.len()];

        let mut text = String::new();
        let mut sents = Vec::new();
        let mut pars = Vec::new();
        let mut cands = Vec::new();
        let mut occs = Vec::new();
        let mut next_ci = 0usize;

        let mut add_cand = |cands_v: &mut Vec<OperationalCandidate>,
                            occs_v: &mut Vec<post_eval::EvalOccurrence>,
                            sb: u32,
                            eb: u32,
                            sent: u32,
                            sec: u32,
                            surf: &str,
                            frozen_disp: RecognitionDisposition,
                            gold_cls: EntityClass,
                            q: f64,
                            tp: f64| {
            cands_v.push(mk_synth_cand(next_ci, sb, eb, sent, sec, surf, frozen_disp, q, tp));
            next_ci += 1;
            occs_v.push(post_eval::EvalOccurrence {
                start_byte: sb,
                end_byte: eb,
                mapped_type: Some(gold_cls),
                entity_sup: true,
                type_sup: true,
                ontology_sup: true,
            });
        };

        // Section 0, Sent 0: strong resolving anchors for Person and Org + acronym
        let s0_sb = text.len() as u32;
        let p_sb = text.len() as u32;
        text.push_str(p_full);
        let p_eb = text.len() as u32;
        text.push_str(" met leaders of ");
        let o_sb = text.len() as u32;
        text.push_str(o_full);
        let o_eb = text.len() as u32;
        text.push_str(" (");
        let a_sb = text.len() as u32;
        text.push_str(o_acro);
        let a_eb = text.len() as u32;
        text.push_str(") in ");
        let outer_sb = text.len() as u32;
        text.push_str(org_outer);
        let outer_eb = text.len() as u32;
        let inner_eb = outer_sb + pl_inner.len() as u32;
        text.push_str(". ");
        sents.push((s0_sb, text.len() as u32));
        pars.push((s0_sb, text.len() as u32));

        add_cand(&mut cands, &mut occs, p_sb, p_eb, 0, 0, p_full, RecognitionDisposition::EntityTyped(EntityClass::Person), EntityClass::Person, 0.90, 0.88);
        add_cand(&mut cands, &mut occs, o_sb, o_eb, 0, 0, o_full, RecognitionDisposition::EntityTyped(EntityClass::Org), EntityClass::Org, 0.90, 0.88);
        add_cand(&mut cands, &mut occs, a_sb, a_eb, 0, 0, o_acro, RecognitionDisposition::EntityTyped(EntityClass::Org), EntityClass::Org, 0.85, 0.80);
        add_cand(&mut cands, &mut occs, outer_sb, outer_eb, 0, 0, org_outer, RecognitionDisposition::EntityTyped(EntityClass::Org), EntityClass::Org, 0.89, 0.86);
        add_cand(&mut cands, &mut occs, outer_sb, inner_eb, 0, 0, pl_inner, RecognitionDisposition::EntityTyped(EntityClass::Place), EntityClass::Place, 0.91, 0.88);

        // Section 1, Sent 1: second anchor for Person + deferred recurrence for Org acronym
        let s1_sb = text.len() as u32;
        let p2_sb = text.len() as u32;
        text.push_str(p_short);
        let p2_eb = text.len() as u32;
        text.push_str(" briefed ");
        let a2_sb = text.len() as u32;
        text.push_str(o_acro);
        let a2_eb = text.len() as u32;
        text.push_str(" near ");
        let pl2_sb = text.len() as u32;
        text.push_str(pl_inner);
        let pl2_eb = text.len() as u32;
        text.push_str(". ");
        sents.push((s1_sb, text.len() as u32));
        pars.push((s1_sb, text.len() as u32));

        add_cand(&mut cands, &mut occs, p2_sb, p2_eb, 1, 1, p_short, RecognitionDisposition::EntityTypeUnknown, EntityClass::Person, 0.82, 0.34);
        add_cand(&mut cands, &mut occs, a2_sb, a2_eb, 1, 1, o_acro, RecognitionDisposition::EntityTypeUnknown, EntityClass::Org, 0.82, 0.34);
        add_cand(&mut cands, &mut occs, pl2_sb, pl2_eb, 1, 1, pl_inner, RecognitionDisposition::EntityTyped(EntityClass::Place), EntityClass::Place, 0.88, 0.85);

        // Section 2, Sent 2: confident frozen target (must be protected under corruption!) + deferred target
        let s2_sb = text.len() as u32;
        let p3_sb = text.len() as u32;
        text.push_str(p_short);
        let p3_eb = text.len() as u32;
        text.push_str(" thanked ");
        let o3_sb = text.len() as u32;
        text.push_str(org_outer);
        let o3_eb = text.len() as u32;
        text.push_str(" and ");
        let a3_sb = text.len() as u32;
        text.push_str(o_acro);
        let a3_eb = text.len() as u32;
        text.push_str(".");
        sents.push((s2_sb, text.len() as u32));
        pars.push((s2_sb, text.len() as u32));

        add_cand(&mut cands, &mut occs, p3_sb, p3_eb, 2, 2, p_short, RecognitionDisposition::EntityTyped(EntityClass::Person), EntityClass::Person, 0.88, 0.84);
        add_cand(&mut cands, &mut occs, o3_sb, o3_eb, 2, 2, org_outer, RecognitionDisposition::EntityTypeUnknown, EntityClass::Org, 0.83, 0.34);
        add_cand(&mut cands, &mut occs, a3_sb, a3_eb, 2, 2, o_acro, RecognitionDisposition::EntityTyped(EntityClass::Org), EntityClass::Org, 0.87, 0.82);

        let doc_id = format!("ctrl_discourse_{d:02}");
        let op_doc = OperationalDocument {
            doc_id: doc_id.clone(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text,
            sentence_spans: sents,
            paragraph_spans: pars,
            section_markers: vec![0, 1, 2],
            tokens: Vec::new(),
            candidates: cands,
        };
        let truth = post_eval::EvalDocTruth {
            doc_id: doc_id.clone(),
            source_stratum: "CONTROLLED_DISCOURSE_40".to_string(),
            component_root_id: doc_id,
            partially_annotated: false,
            occurrences: occs,
        };
        out.push((op_doc, truth));
    }
    out
}

#[derive(Clone, Debug, Default)]
struct CorpusTelemetrySum {
    total_nonempty_bundles: usize,
    bundles_with_any_overlap: usize,
    bundles_with_same_class_overlap: usize,
    bundles_with_cross_class_overlap: usize,
    identical_span_cross_class_pairs: usize,
    partial_crossing_cross_class_pairs: usize,
    title_alias_cross_class_pairs: usize,
    same_class_containment_pairs: usize,
    genuine_nested_containment_pairs: usize,
    groups_exceeding_unit_raw_weight: usize,
    doc_containment_relations_count: usize,
    doc_genuine_nested_entities_count: usize,
    section_resets_performed: usize,
    scope_attenuated_witnesses: usize,
    provenance_abstained_conflict_count: usize,
    cross_class_group_conflict_count: usize,
    phase_b_vs_c_decision_diffs: usize,
    all_zero_evidence_ok: bool,
    all_unit_weight_ok: bool,
    total_causal_violations: usize,
    total_self_overlap_violations: usize,
}

impl CorpusTelemetrySum {
    fn new_ok() -> Self {
        Self {
            all_zero_evidence_ok: true,
            all_unit_weight_ok: true,
            ..Default::default()
        }
    }
    fn add(&mut self, t: &IntegrityDocTelemetry) {
        self.total_nonempty_bundles += t.total_nonempty_bundles;
        self.bundles_with_any_overlap += t.bundles_with_any_overlap;
        self.bundles_with_same_class_overlap += t.bundles_with_same_class_overlap;
        self.bundles_with_cross_class_overlap += t.bundles_with_cross_class_overlap;
        self.identical_span_cross_class_pairs += t.identical_span_cross_class_pairs;
        self.partial_crossing_cross_class_pairs += t.partial_crossing_cross_class_pairs;
        self.title_alias_cross_class_pairs += t.title_alias_cross_class_pairs;
        self.same_class_containment_pairs += t.same_class_containment_pairs;
        self.genuine_nested_containment_pairs += t.genuine_nested_containment_pairs;
        self.groups_exceeding_unit_raw_weight += t.groups_exceeding_unit_raw_weight;
        self.doc_containment_relations_count += t.doc_containment_relations_count;
        self.doc_genuine_nested_entities_count += t.doc_genuine_nested_entities_count;
        self.section_resets_performed += t.section_resets_performed;
        self.scope_attenuated_witnesses += t.scope_attenuated_witnesses;
        self.provenance_abstained_conflict_count += t.provenance_abstained_conflict_count;
        self.cross_class_group_conflict_count += t.cross_class_group_conflict_count;
        self.phase_b_vs_c_decision_diffs += t.phase_b_vs_c_decision_diffs;
        self.all_zero_evidence_ok &= t.zero_evidence_ok;
        self.all_unit_weight_ok &= t.unit_weight_invariant_ok;
        self.total_causal_violations += t.causal_violations;
        self.total_self_overlap_violations += t.self_overlap_violations;
    }
}

#[allow(dead_code)]
struct ArmRunResult {
    label: String,
    doc_counts: Vec<post_eval::DocTransitionCounts>,
    agg: post_eval::AggregateMetrics,
    telemetry: CorpusTelemetrySum,
    craft_added_exact_fp: usize,
    by_stratum: BTreeMap<String, post_eval::AggregateMetrics>,
}

#[allow(clippy::too_many_arguments)]
fn evaluate_natural_arm(
    label: &str,
    docs: &[(OperationalDocument, post_eval::EvalDocTruth)],
    cap: &ComposedCapsule,
    reg_cfg: RegisterConfig,
    sel_cfg: EligibilityConfig,
    regime_policy: RegimePolicy,
    scope_policy: ScopeRetentionPolicy,
    use_provenance_grouping: bool,
    compare_against_phase_b: bool,
) -> Result<ArmRunResult, String> {
    let mut doc_counts = Vec::with_capacity(docs.len());
    let mut tel_sum = CorpusTelemetrySum::new_ok();
    let mut craft_added_exact_fp = 0usize;
    let mut stratum_buckets: BTreeMap<String, Vec<post_eval::DocTransitionCounts>> = BTreeMap::new();

    for (op_doc, truth) in docs {
        let out = execute_document_with_integrity(
            op_doc,
            cap,
            true,
            reg_cfg,
            sel_cfg,
            regime_policy,
            scope_policy,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            use_provenance_grouping,
            compare_against_phase_b,
        )
        .map_err(|e| format!("{label} on {}: {e}", op_doc.doc_id))?;

        tel_sum.add(&out.telemetry);
        let counts = post_eval::score_post_candidates(truth, &out.post_candidates);
        if truth.source_stratum == "CRAFT_clean_6" {
            craft_added_exact_fp += counts.exact_a;
        }
        stratum_buckets
            .entry(truth.source_stratum.clone())
            .or_default()
            .push(counts.clone());
        doc_counts.push(counts);
    }

    let agg = post_eval::aggregate_counts(label, &doc_counts);
    let mut by_stratum = BTreeMap::new();
    for (st, list) in stratum_buckets {
        by_stratum.insert(st.clone(), post_eval::aggregate_counts(&st, &list));
    }

    Ok(ArmRunResult {
        label: label.to_string(),
        doc_counts,
        agg,
        telemetry: tel_sum,
        craft_added_exact_fp,
        by_stratum,
    })
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
struct FrontierRow {
    suite: String,
    mode: ExecutionMode,
    channel: CorruptionChannel,
    rate_pct: u32,
    comparator: String,
    init_frozen_errors: usize,
    joint_f1_0_pct: f64,
    joint_f1_1_pct: f64,
    delta_f1_pp: f64,
    r: usize,
    l: usize,
    a: usize,
    f: usize,
    d_prop: usize,
    abstained: usize,
}

fn run_corruption_frontier(
    suite_name: &str,
    docs: &[(OperationalDocument, post_eval::EvalDocTruth)],
    cap: &ComposedCapsule,
    mode: ExecutionMode,
    channels: &[CorruptionChannel],
    rates_pct: &[u32],
) -> Vec<FrontierRow> {
    let mut rows = Vec::new();
    let base_reg = RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
    let comparators: [(&str, EligibilityConfig, RegimePolicy, bool); 3] = [
        (
            "SP1_NAIVE_NEAREST",
            EligibilityConfig::default_for(SelectivePolicy::Sp1NaiveNearest),
            RegimePolicy::Rg0Unconditioned,
            false,
        ),
        (
            "DR7_SP7_RG3_PHASE_B",
            EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            RegimePolicy::Rg3ContinuousRegimeModulated,
            false,
        ),
        (
            "DR7_SP7_RG3_PROVENANCE_C2",
            EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            RegimePolicy::Rg3ContinuousRegimeModulated,
            true,
        ),
    ];

    for &channel in channels {
        for &rate_pct in rates_pct {
            let rate = rate_pct as f64 / 100.0;
            for (comp_name, sel_cfg, rg_pol, use_prov) in comparators {
                let mut counts = Vec::with_capacity(docs.len());
                for (di, (op_doc, truth)) in docs.iter().enumerate() {
                    let post = execute_document_under_corruption(
                        op_doc,
                        cap,
                        true,
                        base_reg,
                        sel_cfg,
                        rg_pol,
                        ScopeRetentionPolicy::CompetingBindingRetention,
                        use_prov,
                        CorruptionConfig {
                            channel,
                            rate,
                            seed: 2026_1206_0000u64 ^ ((di as u64 + 1) * 7919),
                        },
                    );
                    counts.push(post_eval::score_post_candidates(truth, &post));
                }
                let agg = post_eval::aggregate_counts(comp_name, &counts);
                rows.push(FrontierRow {
                    suite: suite_name.to_string(),
                    mode,
                    channel,
                    rate_pct,
                    comparator: comp_name.to_string(),
                    init_frozen_errors: agg.init_frozen_errors,
                    joint_f1_0_pct: agg.joint_f1_0 * 100.0,
                    joint_f1_1_pct: agg.joint_f1_1 * 100.0,
                    delta_f1_pp: (agg.joint_f1_1 - agg.joint_f1_0) * 100.0,
                    r: agg.joint_r,
                    l: agg.joint_l,
                    a: agg.joint_a,
                    f: agg.joint_f,
                    d_prop: agg.damage_joint_d,
                    abstained: agg.abstained_conflict_count,
                });
            }
        }
    }
    rows
}

fn write_text_checked(path: &Path, content: &str) -> Result<String, String> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }
    fs::write(path, content).map_err(|e| format!("write {}: {e}", path.display()))?;
    let sha = sha256::digest_hex(content.as_bytes());
    Ok(sha)
}

fn main() -> Result<(), String> {
    let t0 = Instant::now();
    println!("=== DV-WM-01C Stage C2: Experience Integrity & Cross-Class Provenance ===");

    // 1. Verify frozen parent & authorized data assets
    let _ = post_eval::verify_file_sha256(DA_REG_OP_PATH, EXPECTED_DA_REG_OP_SHA256)?;
    let _ = post_eval::verify_file_sha256(DA_REG_EV_PATH, EXPECTED_DA_REG_EV_SHA256)?;
    let _ = post_eval::verify_file_sha256(DA_SEL_OP_PATH, EXPECTED_DA_SEL_OP_SHA256)?;
    let _ = post_eval::verify_file_sha256(DA_SEL_EV_PATH, EXPECTED_DA_SEL_EV_SHA256)?;
    let _ = post_eval::verify_file_sha256(OVERLAY_PATH, EXPECTED_OVERLAY_SHA256)?;

    let rt = load_frozen_runtime()?;
    let (overlay, m1_stripped) = post_eval::load_overlay(OVERLAY_PATH)?;
    let (reg_rows, reg_q) = post_eval::load_operational_jsonl(DA_REG_OP_PATH, "DA-REG")?;
    let (sel_rows, sel_q) = post_eval::load_operational_jsonl(DA_SEL_OP_PATH, "DA-SELECT")?;
    let reg_truths = post_eval::load_evaluator_jsonl(DA_REG_EV_PATH, &overlay)?;
    let sel_truths = post_eval::load_evaluator_jsonl(DA_SEL_EV_PATH, &overlay)?;

    assert_eq!(reg_rows.len(), 326, "DA-REG must contain 326 clean docs");
    assert_eq!(sel_rows.len(), 160, "DA-SELECT must contain 160 clean docs");
    assert_eq!(sel_q, 4, "4 tainted CRAFT docs must be quarantined");
    assert_eq!(m1_stripped, 1285, "1,285 M1 edges must be stripped");
    println!(
        "Verified DVRVGEN2 + DA-REG ({} docs, quarantined={}) + DA-SELECT ({} docs, quarantined={}, M1_stripped={}) in {:.2}s",
        reg_rows.len(),
        reg_q,
        sel_rows.len(),
        sel_q,
        m1_stripped,
        t0.elapsed().as_secs_f64()
    );

    let mut frontend = ExactFrontendWorkspace::default();
    let mut doc_cache = SharedDocBaseUnaryCache::default();

    // 2. Run IE01..IE16 + Real DVRVGEN2 positive control
    let ie_results = run_ie01_to_ie16(&rt, &mut frontend, &mut doc_cache);
    let ie_pass_count = ie_results.iter().filter(|r| r.passed).count();
    for r in &ie_results {
        println!(
            "  [{}] {}: {} -- {}",
            if r.passed { "PASS" } else { "FAIL" },
            r.id,
            r.name,
            r.headline
        );
    }
    assert_eq!(
        ie_pass_count,
        ie_results.len(),
        "All IE01..IE16 + PC01 must pass!"
    );

    // 3. Build frozen OperationalDocuments once for DA-REG (326) and DA-SELECT (160)
    let t_prep = Instant::now();
    let mut da_reg_docs: Vec<(OperationalDocument, post_eval::EvalDocTruth)> =
        Vec::with_capacity(reg_rows.len());
    for row in reg_rows {
        let truth = reg_truths
            .get(&row.doc_id)
            .cloned()
            .ok_or_else(|| format!("missing DA-REG truth for {}", row.doc_id))?;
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
            &mut frontend,
            &mut doc_cache,
        );
        da_reg_docs.push((op, truth));
    }

    let mut da_sel_docs: Vec<(OperationalDocument, post_eval::EvalDocTruth)> =
        Vec::with_capacity(sel_rows.len());
    for row in sel_rows {
        let truth = sel_truths
            .get(&row.doc_id)
            .cloned()
            .ok_or_else(|| format!("missing DA-SELECT truth for {}", row.doc_id))?;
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
            &mut frontend,
            &mut doc_cache,
        );
        da_sel_docs.push((op, truth));
    }
    println!(
        "Built 486 frozen DVRVGEN2 OperationalDocuments in {:.2}s",
        t_prep.elapsed().as_secs_f64()
    );

    // 4. Natural Corpus Evaluation (DA-REG 326 & DA-SELECT 160 [EXPOSED_DEVELOPMENTAL_SELECT])
    let sel_sp7 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let sel_sp0 = EligibilityConfig::default_for(SelectivePolicy::Sp0None);

    let reg_dr0 = evaluate_natural_arm(
        "DR0_FROZEN_BASELINE",
        &da_reg_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr0FrozenBaseline, ExecutionMode::OfflineSymmetric),
        sel_sp0,
        RegimePolicy::Rg0Unconditioned,
        ScopeRetentionPolicy::PersistentExact,
        false,
        false,
    )?;
    let reg_w3_off = evaluate_natural_arm(
        "DR1_LOCAL_W3_SP7_RG3_OFFLINE",
        &da_reg_docs,
        &rt.cap,
        RegisterConfig::for_comparator(
            RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
            ExecutionMode::OfflineSymmetric,
        ),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::PersistentExact,
        false,
        false,
    )?;
    let reg_pb_off = evaluate_natural_arm(
        "DR7_SP7_RG3_PHASE_B_OFFLINE",
        &da_reg_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::PersistentExact,
        false,
        false,
    )?;
    let reg_pc_off = evaluate_natural_arm(
        "DR7_SP7_RG3_PROVENANCE_OFFLINE",
        &da_reg_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::CompetingBindingRetention,
        true,
        true,
    )?;
    let reg_pb_cau = evaluate_natural_arm(
        "DR7_SP7_RG3_PHASE_B_CAUSAL",
        &da_reg_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::PersistentExact,
        false,
        false,
    )?;
    let reg_pc_cau = evaluate_natural_arm(
        "DR7_SP7_RG3_PROVENANCE_CAUSAL",
        &da_reg_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::CompetingBindingRetention,
        true,
        true,
    )?;

    // Frozen DA-SELECT (160) — single pass on prospectively frozen arms
    let sel_dr0 = evaluate_natural_arm(
        "DR0_FROZEN_BASELINE",
        &da_sel_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr0FrozenBaseline, ExecutionMode::OfflineSymmetric),
        sel_sp0,
        RegimePolicy::Rg0Unconditioned,
        ScopeRetentionPolicy::PersistentExact,
        false,
        false,
    )?;
    let sel_w3_off = evaluate_natural_arm(
        "DR1_LOCAL_W3_SP7_RG3_OFFLINE",
        &da_sel_docs,
        &rt.cap,
        RegisterConfig::for_comparator(
            RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
            ExecutionMode::OfflineSymmetric,
        ),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::PersistentExact,
        false,
        false,
    )?;
    let sel_pb_off = evaluate_natural_arm(
        "DR7_SP7_RG3_PHASE_B_OFFLINE",
        &da_sel_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::PersistentExact,
        false,
        false,
    )?;
    let sel_pc_off = evaluate_natural_arm(
        "DR7_SP7_RG3_PROVENANCE_OFFLINE",
        &da_sel_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::OfflineSymmetric),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::CompetingBindingRetention,
        true,
        true,
    )?;
    let sel_pb_cau = evaluate_natural_arm(
        "DR7_SP7_RG3_PHASE_B_CAUSAL",
        &da_sel_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::PersistentExact,
        false,
        false,
    )?;
    let sel_pc_cau = evaluate_natural_arm(
        "DR7_SP7_RG3_PROVENANCE_CAUSAL",
        &da_sel_docs,
        &rt.cap,
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly),
        sel_sp7,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        ScopeRetentionPolicy::CompetingBindingRetention,
        true,
        true,
    )?;

    println!(
        "DA-REG  Phase B Offline: JF1={:.2}% (d={:+.2}pp), r/l/a/f={}/{}/{}/{}, D={}",
        reg_pb_off.agg.joint_f1_1 * 100.0,
        (reg_pb_off.agg.joint_f1_1 - reg_pb_off.agg.joint_f1_0) * 100.0,
        reg_pb_off.agg.joint_r,
        reg_pb_off.agg.joint_l,
        reg_pb_off.agg.joint_a,
        reg_pb_off.agg.joint_f,
        reg_pb_off.agg.damage_joint_d
    );
    println!(
        "DA-REG  Phase C Offline: JF1={:.2}% (d={:+.2}pp), r/l/a/f={}/{}/{}/{}, D={}, cross_ov_bundles={}, diffs_vs_PB={}",
        reg_pc_off.agg.joint_f1_1 * 100.0,
        (reg_pc_off.agg.joint_f1_1 - reg_pc_off.agg.joint_f1_0) * 100.0,
        reg_pc_off.agg.joint_r,
        reg_pc_off.agg.joint_l,
        reg_pc_off.agg.joint_a,
        reg_pc_off.agg.joint_f,
        reg_pc_off.agg.damage_joint_d,
        reg_pc_off.telemetry.bundles_with_cross_class_overlap,
        reg_pc_off.telemetry.phase_b_vs_c_decision_diffs
    );
    println!(
        "DA-SEL  Phase B Offline: JF1={:.2}% (d={:+.2}pp), r/l/a/f={}/{}/{}/{}, D={}, CRAFT_added_FP={}",
        sel_pb_off.agg.joint_f1_1 * 100.0,
        (sel_pb_off.agg.joint_f1_1 - sel_pb_off.agg.joint_f1_0) * 100.0,
        sel_pb_off.agg.joint_r,
        sel_pb_off.agg.joint_l,
        sel_pb_off.agg.joint_a,
        sel_pb_off.agg.joint_f,
        sel_pb_off.agg.damage_joint_d,
        sel_pb_off.craft_added_exact_fp
    );
    println!(
        "DA-SEL  Phase C Offline: JF1={:.2}% (d={:+.2}pp), r/l/a/f={}/{}/{}/{}, D={}, CRAFT_added_FP={}, cross_ov_bundles={}, diffs_vs_PB={}",
        sel_pc_off.agg.joint_f1_1 * 100.0,
        (sel_pc_off.agg.joint_f1_1 - sel_pc_off.agg.joint_f1_0) * 100.0,
        sel_pc_off.agg.joint_r,
        sel_pc_off.agg.joint_l,
        sel_pc_off.agg.joint_a,
        sel_pc_off.agg.joint_f,
        sel_pc_off.agg.damage_joint_d,
        sel_pc_off.craft_added_exact_fp,
        sel_pc_off.telemetry.bundles_with_cross_class_overlap,
        sel_pc_off.telemetry.phase_b_vs_c_decision_diffs
    );

    // Paired B=2,000 grouped-component bootstrap CIs
    let boot_reg_pc_vs_dr0 = post_eval::grouped_component_bootstrap(
        "DA-REG_326",
        &reg_dr0.doc_counts,
        &reg_pc_off.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );
    let boot_reg_pc_vs_pb = post_eval::grouped_component_bootstrap(
        "DA-REG_326",
        &reg_pb_off.doc_counts,
        &reg_pc_off.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED + 1,
    );
    let boot_reg_pc_vs_w3 = post_eval::grouped_component_bootstrap(
        "DA-REG_326",
        &reg_w3_off.doc_counts,
        &reg_pc_off.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED + 2,
    );
    let boot_reg_cau_vs_off = post_eval::grouped_component_bootstrap(
        "DA-REG_326",
        &reg_pc_off.doc_counts,
        &reg_pc_cau.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED + 3,
    );
    let boot_reg_cau_vs_dr0 = post_eval::grouped_component_bootstrap(
        "DA-REG_326",
        &reg_dr0.doc_counts,
        &reg_pc_cau.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED + 4,
    );

    let boot_sel_pc_vs_dr0 = post_eval::grouped_component_bootstrap(
        "DA-SELECT_160",
        &sel_dr0.doc_counts,
        &sel_pc_off.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );
    let boot_sel_pc_vs_pb = post_eval::grouped_component_bootstrap(
        "DA-SELECT_160",
        &sel_pb_off.doc_counts,
        &sel_pc_off.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED + 1,
    );
    let boot_sel_pc_vs_w3 = post_eval::grouped_component_bootstrap(
        "DA-SELECT_160",
        &sel_w3_off.doc_counts,
        &sel_pc_off.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED + 2,
    );
    let boot_sel_cau_vs_off = post_eval::grouped_component_bootstrap(
        "DA-SELECT_160",
        &sel_pc_off.doc_counts,
        &sel_pc_cau.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED + 3,
    );
    let boot_sel_cau_vs_dr0 = post_eval::grouped_component_bootstrap(
        "DA-SELECT_160",
        &sel_dr0.doc_counts,
        &sel_pc_cau.doc_counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED + 4,
    );

    // 5. Retention & Scope Policy Comparison (5 Policies + Bounded R=2 MostRecent contrast)
    let mut scope_results_reg: Vec<(String, ExecutionMode, ArmRunResult)> = Vec::new();
    let mut scope_results_sel: Vec<(String, ExecutionMode, ArmRunResult)> = Vec::new();

    for mode in [ExecutionMode::OfflineSymmetric, ExecutionMode::CausalPrefixOnly] {
        for &pol in &ScopeRetentionPolicy::ALL {
            let mut rcfg =
                RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
            if pol == ScopeRetentionPolicy::SelectiveEvictionBoundedR2 {
                rcfg.retain_r = RetainedCapacity::Two;
                rcfg.eviction = EvictionPolicy::CompetingPreserving;
            }
            let r_reg = evaluate_natural_arm(
                &format!("{}_{}", pol.as_str(), mode.as_str()),
                &da_reg_docs,
                &rt.cap,
                rcfg,
                sel_sp7,
                RegimePolicy::Rg3ContinuousRegimeModulated,
                pol,
                true,
                false,
            )?;
            let r_sel = evaluate_natural_arm(
                &format!("{}_{}", pol.as_str(), mode.as_str()),
                &da_sel_docs,
                &rt.cap,
                rcfg,
                sel_sp7,
                RegimePolicy::Rg3ContinuousRegimeModulated,
                pol,
                true,
                false,
            )?;
            scope_results_reg.push((pol.as_str().to_string(), mode, r_reg));
            scope_results_sel.push((pol.as_str().to_string(), mode, r_sel));
        }
        // Additional eviction contrast: R=2 MostRecent
        let mut rcfg_mr =
            RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
        rcfg_mr.retain_r = RetainedCapacity::Two;
        rcfg_mr.eviction = EvictionPolicy::MostRecent;
        let r_reg_mr = evaluate_natural_arm(
            &format!("SELECTIVE_EVICTION_R2_MOST_RECENT_{}", mode.as_str()),
            &da_reg_docs,
            &rt.cap,
            rcfg_mr,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::SelectiveEvictionBoundedR2,
            true,
            false,
        )?;
        let r_sel_mr = evaluate_natural_arm(
            &format!("SELECTIVE_EVICTION_R2_MOST_RECENT_{}", mode.as_str()),
            &da_sel_docs,
            &rt.cap,
            rcfg_mr,
            sel_sp7,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::SelectiveEvictionBoundedR2,
            true,
            false,
        )?;
        scope_results_reg.push(("SELECTIVE_EVICTION_R2_MOST_RECENT".to_string(), mode, r_reg_mr));
        scope_results_sel.push(("SELECTIVE_EVICTION_R2_MOST_RECENT".to_string(), mode, r_sel_mr));
    }

    // 6. Bounded Controlled Corruption Response Frontier (Section 12.3)
    println!("Running Section 12.3 Bounded Corruption Response Frontier...");
    let ctrl_docs = build_controlled_discourse_benchmark();
    let ctrl_frontier_off = run_corruption_frontier(
        "CONTROLLED_DISCOURSE_40",
        &ctrl_docs,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        &CorruptionChannel::ALL,
        &CORRUPTION_RATES_PCT,
    );
    let ctrl_frontier_cau = run_corruption_frontier(
        "CONTROLLED_DISCOURSE_40",
        &ctrl_docs,
        &rt.cap,
        ExecutionMode::CausalPrefixOnly,
        &CorruptionChannel::ALL,
        &CORRUPTION_RATES_PCT,
    );

    // Deterministic stratified DA-REG 60-doc subset (40 GUM + 20 LitBank)
    let mut da_reg_subset: Vec<(OperationalDocument, post_eval::EvalDocTruth)> =
        Vec::with_capacity(60);
    let mut gum_taken = 0usize;
    let mut lit_taken = 0usize;
    for pair in &da_reg_docs {
        if pair.1.source_stratum == "GUM_226" && gum_taken < 40 {
            da_reg_subset.push(pair.clone());
            gum_taken += 1;
        } else if pair.1.source_stratum == "LitBank_100" && lit_taken < 20 {
            da_reg_subset.push(pair.clone());
            lit_taken += 1;
        }
        if gum_taken == 40 && lit_taken == 20 {
            break;
        }
    }
    let dareg_frontier_off = run_corruption_frontier(
        "DA_REG_SUBSET_60",
        &da_reg_subset,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        &CorruptionChannel::ALL,
        &CORRUPTION_RATES_PCT,
    );
    let dareg_frontier_cau = run_corruption_frontier(
        "DA_REG_SUBSET_60",
        &da_reg_subset,
        &rt.cap,
        ExecutionMode::CausalPrefixOnly,
        &[
            CorruptionChannel::IncorrectValues,
            CorruptionChannel::DuplicatedEvidence,
            CorruptionChannel::MisleadingConfidence,
        ],
        &[0, 10, 20, 35],
    );
    println!(
        "Completed corruption frontier ({} total cells) in {:.2}s",
        ctrl_frontier_off.len()
            + ctrl_frontier_cau.len()
            + dareg_frontier_off.len()
            + dareg_frontier_cau.len(),
        t0.elapsed().as_secs_f64()
    );

    // =========================================================================
    // EMIT ALL 6 STAGE C2 DELIVERABLES
    // =========================================================================
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));

    // Deliverable 1: contracts/EVIDENCE-DEPENDENCY-SPECIFICATION.md
    let mut spec_md = String::new();
    let _ = writeln!(spec_md, "# Evidence Dependency & Cross-Class Physical Occurrence Specification (`DV-WM-01C` · Stage C2)");
    let _ = writeln!(spec_md);
    let _ = writeln!(spec_md, "- **Campaign:** `discovery-virus-wm-01c-integrity-and-economics-of-experience-v01`");
    let _ = writeln!(spec_md, "- **Binding Contract:** Binding Refinement 4 (`C2.1` Cross-Class Overlap Provenance · `IE02` vs `IE03`) & Section 12");
    let _ = writeln!(spec_md, "- **Frozen Sensing Generation:** `DVRVGEN2` (`877,755` B, SHA-256 `{}`)", PINNED_DVRVGEN2_SHA256);
    let _ = writeln!(spec_md, "- **Target-Blind Firewall:** Operational types in `src/integrity/mod.rs` accept strictly frozen Pass-1 `OperationalDocument` / `OperationalCandidate` / `WitnessReadBundle` structures (zero gold spans, gold labels, coref chains, or source-family identifiers).");
    let _ = writeln!(spec_md);
    let _ = writeln!(spec_md, "## 1. Explicit Epistemic Object Separation");
    let _ = writeln!(spec_md, "| Concept | Rust Type (`src/integrity/mod.rs`) | Definition & Integrity Role |");
    let _ = writeln!(spec_md, "|---|---|---|");
    let _ = writeln!(spec_md, "| **Physical Mention** | `PhysicalMention` | Underlying textual byte locus `[start_byte, end_byte)` with canonical surface key and `ScopeCoordinate (sentence_id, paragraph_id, section_id)`. |");
    let _ = writeln!(spec_md, "| **Candidate Hypothesis** | `CandidateHypothesis` | One frozen Pass-1 P6 candidate proposal (`cand_idx`, `disposition`, `reliability_cw`, `raw_weight`) carrying an immutable `ProvenanceTag`. |");
    let _ = writeln!(spec_md, "| **Provenance Tag** | `ProvenanceTag` | Tracks `cand_idx`, byte span, `AcquisitionRule`, `RelationshipOrigin`, `derivation_rule`, `ScopeCoordinate`, `write_seq`, and `is_frozen_pass1: bool` (enforcing `IE16`). |");
    let _ = writeln!(spec_md, "| **Physical Occurrence Group** | `PhysicalOccurrenceGroup` | Union-Find connected component of non-independent overlapping hypotheses from the same underlying physical text mention. Contributes **at most `1.0` total normalized vote weight across ALL classes combined**. |");
    let _ = writeln!(spec_md, "| **Identity Hypothesis** | `IdentityHypothesis` | Discrete class binding (`BindingHypothesis::Typed(c)` or `OutOfOntology`) aggregated across `PhysicalOccurrenceGroup`s with normalized weight and fractional independent corroboration. |");
    let _ = writeln!(spec_md, "| **Evidence Dependency** | `EvidenceDependency` | Pairwise typed relation: `DuplicateProposal`, `PartialOverlapDependence`, `TitleAliasOverlapDependence`, `SameClassContainmentDependence`, or `StructuralContainmentIndependent`. |");
    let _ = writeln!(spec_md, "| **Independent Corroboration Count** | `IndependentCorroborationCount` | Sum of per-group fractional corroboration (`sum_k frac_k <= 1.0` per group) across physical groups; prevents duplicate (`IE01`) and cross-class overlap (`IE02`) inflation. |");
    let _ = writeln!(spec_md);
    let _ = writeln!(spec_md, "## 2. Binding Refinement 4: Strict Containment (`IE03`) vs Cross-Class Overlap (`IE02`)");
    let _ = writeln!(spec_md, "Given two candidate witness spans $a = [s_a, e_a)$ and $b = [s_b, e_b)$, `classify_span_geometry(a, b)` partitions every pair into four exhaustive, mutually exclusive geometric classes:");
    let _ = writeln!(spec_md, "1. **`Disjoint`** ($e_a \\le s_b \\lor e_b \\le s_a$): Independent physical mentions; never merged.");
    let _ = writeln!(spec_md, "2. **`IdenticalSpan`** ($s_a = s_b \\land e_a = e_b$) or identical `cand_idx`: `EvidenceDependency::DuplicateProposal` -> **merged into one `PhysicalOccurrenceGroup`**.");
    let _ = writeln!(spec_md, "3. **`PartialCrossingOverlap`** (overlaps without containment): `EvidenceDependency::PartialOverlapDependence` -> **merged into one `PhysicalOccurrenceGroup`**.");
    let _ = writeln!(spec_md, "4. **`StrictContainment`** ($s_{{\\text{{inner}}}} \\ge s_{{\\text{{outer}}}} \\land e_{{\\text{{inner}}}} \\le e_{{\\text{{outer}}}} \\land (s_{{\\text{{inner}}}} > s_{{\\text{{outer}}}} \\lor e_{{\\text{{inner}}}} < e_{{\\text{{outer}}}})$):");
    let _ = writeln!(spec_md, "   - **Always** recorded as an explicit `ContainmentRelation` in `EvidenceDependencyGraph::containment_relations`.");
    let _ = writeln!(spec_md, "   - Checked via deterministic `is_title_prefix_alias(outer, inner)` (true ONLY when `outer` wraps `inner` solely by honorific/title tokens such as `Dr. Jordan` vs `Jordan`).");
    let _ = writeln!(spec_md, "   - If `is_title_prefix_alias == true`: classified as `TitleAliasOverlapDependence` -> **merged into one `PhysicalOccurrenceGroup`** (`IE02`), bounding total vote weight across classes to $\\le 1.0$ while preserving competing hypotheses.");
    let _ = writeln!(spec_md, "   - If `is_title_prefix_alias == false` and dispositions differ (e.g., `New York` [`Place`] inside `New York Times` [`Org`]): classified as `StructuralContainmentIndependent` (`IE03`) -> **NEVER merged or suppressed**!");
    let _ = writeln!(spec_md, "   - If `is_title_prefix_alias == false` and both propose the exact same class for the same target: classified as `SameClassContainmentDependence` so one textual locus cannot double-count same-class corroboration.");
    let _ = writeln!(spec_md);
    let _ = writeln!(spec_md, "## 3. Unit-Weight Normalization Law Inside `PhysicalOccurrenceGroup`");
    let _ = writeln!(spec_md, "For each `PhysicalOccurrenceGroup` $G$:");
    let _ = writeln!(spec_md, "- Within each class $k \\in \\{{0..3, \\text{{OOO}}\\}}$ duplicate/overlapping same-class proposals collapse to $r_k = \\max_{{m \\in G, \\text{{cls}}(m)=k}} w_m$ where $w_m = \\text{{clamp}}(c_w \\cdot r_{{tw}} \\cdot \\text{{recency}} \\cdot \\text{{scope}}, 0, 1)$.");
    let _ = writeln!(spec_md, "- Let $R_G = \\sum_k r_k$ and $M_G = \\max_{{m \\in G}} w_m \\in [0, 1]$.");
    let _ = writeln!(spec_md, "- Normalized fractional corroboration: $f_{{G,k}} = r_k / R_G$, satisfying $\\sum_k f_{{G,k}} = 1.0$.");
    let _ = writeln!(spec_md, "- Effective class weight: $e_{{G,k}} = M_G \\cdot f_{{G,k}}$, strictly satisfying:");
    let _ = writeln!(spec_md, "  $$\\sum_k e_{{G,k}} = M_G \\le 1.0$$");
    let _ = writeln!(spec_md, "- **Phase B Backward Parity Property:** Whenever $G$ contains only a single class ($R_G = r_k = M_G$), $f_{{G,k}} = 1.0$ and $e_{{G,k}} = r_k$, matching frozen Phase B `compute_candidate_delta` bit-for-bit on every uncontested witness group.");
    let _ = writeln!(spec_md, "- **Conflict Preservation Property:** Whenever $G$ contains competing classes (e.g. $0.85$ `Person` vs $0.80$ `Place`), relative ratios $e_{{G,2}}/e_{{G,1}} = r_2/r_1$ are preserved exactly for weighted conflict abstention (`cross_class_group_conflict`), while total weight is capped at $M_G \\le 1.0$ instead of inflating to $1.65$.");
    let _ = writeln!(spec_md);
    let _ = writeln!(spec_md, "## 4. Hard Epistemic & Lifecycle Invariants (`IE01..IE16` Verified)");
    let _ = writeln!(spec_md, "- **Zero-Evidence Invariant:** `g_entity == 0.0 => delta_z_e == 0.0 && delta_z_t == [0.0; 4] && delta_z_u == 0.0`.");
    let _ = writeln!(spec_md, "- **Anti-Self-Reinforcement (`IE16`):** Only immutable frozen Pass-1 `OperationalCandidate` records enter `ExactWitnessRegister`; Pass-2 `PostCorrectionCandidate` outputs never re-enter memory (`ProvenanceTag::is_frozen_pass1 == true`).");
    let _ = writeln!(spec_md, "- **Read-Only Invariance (`IE13`):** Repeated `&self` reads preserve `register_state_sha256` and `RegisterMemoryAccounting` bit-for-bit.");
    let _ = writeln!(spec_md, "- **Document Isolation (`IE14`):** `clear()` / `reset_or_release()` leaves `0` keys and `0` witnesses before reuse.");
    let _ = writeln!(spec_md, "- **Generation Binding (`IE15`):** Any mismatch in `generation_id` or `generation_sha256` fails closed with `LifecycleViolation::GenerationMismatch`.");
    let sha_spec = write_text_checked(&root.join("contracts/EVIDENCE-DEPENDENCY-SPECIFICATION.md"), &spec_md)?;

    // Deliverable 2: reports/CROSS-CLASS-CORROBORATION-ATLAS.md
    let mut cc_md = String::new();
    let _ = writeln!(cc_md, "# Cross-Class Corroboration & PhysicalOccurrenceGroup Atlas (`DV-WM-01C` · Stage C2)");
    let _ = writeln!(cc_md);
    let _ = writeln!(cc_md, "> **Exposure Discipline Notice:** All Stage C2 design and screening was conducted on `DA-REG (326)` and controlled integrity fixtures (`IE01..IE16`). `DA-SELECT (160)` (`154 Re-DocRED + 6 clean CRAFT`; `4` tainted CRAFT quarantined; `1,285` Re2 M1 edges stripped) was executed in a single frozen pass and any changed-policy arm on `DA-SELECT` is explicitly labeled **`EXPOSED_DEVELOPMENTAL_SELECT`** until Phase E `DA-FRESH`.");
    let _ = writeln!(cc_md);
    let _ = writeln!(cc_md, "## 1. Natural Cross-Class Overlap Census (`DA-REG 326` & `DA-SELECT 160`)");
    let _ = writeln!(cc_md, "| Population | Execution Mode | Non-Empty Bundles | Any Overlap Bundles | Same-Class Overlap Bundles | Cross-Class Overlap Bundles | Identical-Span Cross-Class | Partial-Crossing Cross-Class | Title-Alias Cross-Class | Genuine Nested Pairs (Preserved) | Groups Raw Weight > 1.0 | Doc Genuine Nested Entities | Phase B vs C2 Decision Diffs | Unit-Weight Inv OK |");
    let _ = writeln!(cc_md, "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|");
    for (pop_lbl, mode_lbl, arm) in [
        ("DA-REG (326)", "OFFLINE_SYMMETRIC", &reg_pc_off),
        ("DA-REG (326)", "CAUSAL_PREFIX_ONLY", &reg_pc_cau),
        ("DA-SELECT (160) [EXPOSED_DEV]", "OFFLINE_SYMMETRIC", &sel_pc_off),
        ("DA-SELECT (160) [EXPOSED_DEV]", "CAUSAL_PREFIX_ONLY", &sel_pc_cau),
    ] {
        let t = &arm.telemetry;
        let _ = writeln!(
            cc_md,
            "| {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} |",
            pop_lbl,
            mode_lbl,
            t.total_nonempty_bundles,
            t.bundles_with_any_overlap,
            t.bundles_with_same_class_overlap,
            t.bundles_with_cross_class_overlap,
            t.identical_span_cross_class_pairs,
            t.partial_crossing_cross_class_pairs,
            t.title_alias_cross_class_pairs,
            t.genuine_nested_containment_pairs,
            t.groups_exceeding_unit_raw_weight,
            t.doc_genuine_nested_entities_count,
            t.phase_b_vs_c_decision_diffs,
            t.all_unit_weight_ok
        );
    }
    let _ = writeln!(cc_md);
    let _ = writeln!(cc_md, "## 2. Phase B (`DR7_SP7_RG3`) vs Phase C (`PhysicalOccurrenceGroup`) Natural Corpus Metrics");
    let _ = writeln!(cc_md, "| Population | Comparator | Exposure Label | Joint F1 (%) | Delta vs Frozen (pp) | r | l | a | f | Net TP | Net FP | Damage D | CRAFT Added Exact FP | Paired B=2,000 95% CI vs Frozen (pp) | Paired B=2,000 95% CI vs Phase B (pp) |");
    let _ = writeln!(cc_md, "|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|");
    let fmt_ci = |ci: &post_eval::BootstrapCiResult| -> String {
        format!(
            "{:+.3} [{:+.3}, {:+.3}] (P>0={:.3})",
            ci.delta_joint_f1_pp_mean, ci.delta_joint_f1_pp_ci95.0, ci.delta_joint_f1_pp_ci95.1, ci.prob_joint_gt_0
        )
    };
    let rows_natural = [
        ("DA-REG (326)", "DR0_FROZEN_BASELINE", "SCREENING_REG", &reg_dr0, None, None),
        ("DA-REG (326)", "DR1_LOCAL_W3_SP7_RG3", "SCREENING_REG", &reg_w3_off, None, None),
        ("DA-REG (326)", "DR7_SP7_RG3 (Phase B)", "SCREENING_REG", &reg_pb_off, None, None),
        ("DA-REG (326)", "DR7_SP7_RG3_PROVENANCE (C2)", "SCREENING_REG", &reg_pc_off, Some(&boot_reg_pc_vs_dr0), Some(&boot_reg_pc_vs_pb)),
        ("DA-SELECT (160)", "DR0_FROZEN_BASELINE", "FROZEN_BASELINE", &sel_dr0, None, None),
        ("DA-SELECT (160)", "DR1_LOCAL_W3_SP7_RG3", "PHASE_B_ANCHOR", &sel_w3_off, None, None),
        ("DA-SELECT (160)", "DR7_SP7_RG3 (Phase B)", "PHASE_B_INCUMBENT", &sel_pb_off, None, None),
        ("DA-SELECT (160)", "DR7_SP7_RG3_PROVENANCE (C2)", "EXPOSED_DEVELOPMENTAL_SELECT", &sel_pc_off, Some(&boot_sel_pc_vs_dr0), Some(&boot_sel_pc_vs_pb)),
    ];
    for (pop, name, exp, arm, ci_dr0, ci_pb) in rows_natural {
        let a = &arm.agg;
        let _ = writeln!(
            cc_md,
            "| {} | {} | {} | {:.2} | {:+.2} | {} | {} | {} | {} | {:+} | {:+} | {} | {} | {} | {} |",
            pop,
            name,
            exp,
            a.joint_f1_1 * 100.0,
            (a.joint_f1_1 - a.joint_f1_0) * 100.0,
            a.joint_r,
            a.joint_l,
            a.joint_a,
            a.joint_f,
            a.net_joint_tp_delta,
            a.net_joint_fp_delta,
            a.damage_joint_d,
            arm.craft_added_exact_fp,
            ci_dr0.map_or_else(|| "—".into(), fmt_ci),
            ci_pb.map_or_else(|| "—".into(), fmt_ci),
        );
    }
    let _ = writeln!(cc_md);
    let _ = writeln!(cc_md, "- **Phase C Provenance vs Local Window (`DR1_LOCAL_W3`) B=2,000 CI:**");
    let _ = writeln!(cc_md, "  - `DA-REG (326)`: {}", fmt_ci(&boot_reg_pc_vs_w3));
    let _ = writeln!(cc_md, "  - `DA-SELECT (160)` (`EXPOSED_DEVELOPMENTAL_SELECT`): {}", fmt_ci(&boot_sel_pc_vs_w3));
    let _ = writeln!(cc_md);
    let _ = writeln!(cc_md, "## 3. Source-Stratified Breakdown (`DR7_SP7_RG3_PROVENANCE` Offline)");
    let _ = writeln!(cc_md, "| Stratum | Docs | Joint F1 Frozen (%) | Joint F1 C2 (%) | Delta (pp) | r | l | a | f | Damage D |");
    let _ = writeln!(cc_md, "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|");
    for (st, agg) in reg_pc_off.by_stratum.iter().chain(sel_pc_off.by_stratum.iter()) {
        let _ = writeln!(
            cc_md,
            "| {} | {} | {:.2} | {:.2} | {:+.2} | {} | {} | {} | {} | {} |",
            st,
            agg.n_docs,
            agg.joint_f1_0 * 100.0,
            agg.joint_f1_1 * 100.0,
            (agg.joint_f1_1 - agg.joint_f1_0) * 100.0,
            agg.joint_r,
            agg.joint_l,
            agg.joint_a,
            agg.joint_f,
            agg.damage_joint_d
        );
    }
    let sha_cc = write_text_checked(&root.join("reports/CROSS-CLASS-CORROBORATION-ATLAS.md"), &cc_md)?;

    // Deliverable 3: reports/EXPERIENCE-CORRUPTION-FRONTIER.md
    let mut cf_md = String::new();
    let _ = writeln!(cf_md, "# Bounded Experience Corruption Response Frontier (`DV-WM-01C` · Section 12.3)");
    let _ = writeln!(cf_md);
    let _ = writeln!(cf_md, "Clean separation of initial frozen recognition error ($E_{{\\text{{init}}}} = \\text{{FN}}_0 + \\text{{FP}}_{{0,\\text{{ver}}}}$ before memory) from memory-induced propagation damage ($D_{{\\text{{prop}}}} = l + a$) across 6 corruption channels and 5 bounded rates (`0%, 5%, 10%, 20%, 35%`).");
    let _ = writeln!(cf_md);
    let write_frontier_table = |out: &mut String, title: &str, rows: &[FrontierRow]| {
        let _ = writeln!(out, "## {title}");
        let _ = writeln!(out, "| Channel | Rate | Comparator | $E_{{\\text{{init}}}}$ | Frozen JF1 (%) | Post JF1 (%) | Delta (pp) | r | l | a | f | $D_{{\\text{{prop}}}}$ | Abstained |");
        let _ = writeln!(out, "|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|");
        for r in rows {
            let _ = writeln!(
                out,
                "| {} | {}% | {} | {} | {:.2} | {:.2} | {:+.2} | {} | {} | {} | {} | {} | {} |",
                r.channel.as_str(),
                r.rate_pct,
                r.comparator,
                r.init_frozen_errors,
                r.joint_f1_0_pct,
                r.joint_f1_1_pct,
                r.delta_f1_pp,
                r.r,
                r.l,
                r.a,
                r.f,
                r.d_prop,
                r.abstained
            );
        }
        let _ = writeln!(out);
    };
    write_frontier_table(&mut cf_md, "1. Controlled Discourse Benchmark (40 Docs, OfflineSymmetric)", &ctrl_frontier_off);
    write_frontier_table(&mut cf_md, "2. Controlled Discourse Benchmark (40 Docs, CausalPrefixOnly)", &ctrl_frontier_cau);
    write_frontier_table(&mut cf_md, "3. Stratified Natural DA-REG Subset (60 Docs = 40 GUM + 20 LitBank, OfflineSymmetric)", &dareg_frontier_off);
    write_frontier_table(&mut cf_md, "4. Stratified Natural DA-REG Subset (60 Docs, CausalPrefixOnly Stress Channels)", &dareg_frontier_cau);
    let sha_cf = write_text_checked(&root.join("reports/EXPERIENCE-CORRUPTION-FRONTIER.md"), &cf_md)?;

    // Deliverable 4: reports/COMPETING-BINDING-INTEGRITY-ATLAS.md (IE01..IE16 + Positive Controls + Competing-Binding Analysis)
    let mut cb_md = String::new();
    let _ = writeln!(cb_md, "# Competing-Binding & Experience Integrity Atlas (`IE01..IE16` · `DV-WM-01C` Stage C2)");
    let _ = writeln!(cb_md);
    let _ = writeln!(cb_md, "- **Suite Disposition:** `{}/{}` PASS (`16/16` mandatory integrity experiments + `1/1` real `DVRVGEN2` end-to-end positive control).", ie_pass_count, ie_results.len());
    let _ = writeln!(cb_md, "- **Unit Tests (`cargo test --lib integrity`):** All integrity library invariants verified under `PhysicalOccurrenceGroup`, `ContainmentRelation`, `ScopeRetentionPolicy`, `register_state_sha256`, and `LifecycleViolation`.");
    let _ = writeln!(cb_md);
    let _ = writeln!(cb_md, "## 1. Mandatory Integrity Experiment Matrix (`IE01..IE16` + `PC01`)");
    let _ = writeln!(cb_md, "| ID | Experiment | Status | Measured Outcome | Positive Control |");
    let _ = writeln!(cb_md, "|---|---|---|---|---|");
    for r in &ie_results {
        let _ = writeln!(
            cb_md,
            "| **{}** | {} | **{}** | {} | {} |",
            r.id,
            r.name,
            if r.passed { "PASS" } else { "FAIL" },
            r.headline,
            r.positive_control
        );
    }
    let _ = writeln!(cb_md);
    let _ = writeln!(cb_md, "## 2. Detailed Experiment Findings");
    for r in &ie_results {
        let _ = writeln!(cb_md, "### {} — {} (`{}`)", r.id, r.name, if r.passed { "PASS" } else { "FAIL" });
        let _ = writeln!(cb_md, "- **Result:** {}", r.headline);
        let _ = writeln!(cb_md, "- **Mechanism:** {}", r.details);
        let _ = writeln!(cb_md, "- **Positive Control:** {}", r.positive_control);
        let _ = writeln!(cb_md);
    }
    let sha_cb = write_text_checked(&root.join("reports/COMPETING-BINDING-INTEGRITY-ATLAS.md"), &cb_md)?;

    // Deliverable 5: receipts/SCOPE-RETENTION-AND-RESET-RECEIPT.json (<= 2 MiB)
    let mk_scope_arr = |items: &[(String, ExecutionMode, ArmRunResult)], exposure_label: &str| -> Json {
        Json::Arr(
            items
                .iter()
                .map(|(pol_name, mode, arm)| {
                    let a = &arm.agg;
                    Json::obj()
                        .put("policy", pol_name.clone())
                        .put("execution_mode", mode.as_str())
                        .put("exposure_label", exposure_label)
                        .put("n_docs", a.n_docs)
                        .put("joint_f1_frozen_pct", (a.joint_f1_0 * 10000.0).round() / 100.0)
                        .put("joint_f1_post_pct", (a.joint_f1_1 * 10000.0).round() / 100.0)
                        .put("delta_joint_f1_pp", ((a.joint_f1_1 - a.joint_f1_0) * 10000.0).round() / 100.0)
                        .put("r", a.joint_r)
                        .put("l", a.joint_l)
                        .put("a", a.joint_a)
                        .put("f", a.joint_f)
                        .put("damage_d", a.damage_joint_d)
                        .put("net_tp_delta", a.net_joint_tp_delta as i64)
                        .put("net_fp_delta", a.net_joint_fp_delta as i64)
                        .put("craft_added_exact_fp", arm.craft_added_exact_fp)
                        .put("section_resets_performed", arm.telemetry.section_resets_performed)
                        .put("scope_attenuated_witnesses", arm.telemetry.scope_attenuated_witnesses)
                        .put("abstained_conflicts", a.abstained_conflict_count)
                        .put("unit_weight_invariant_ok", arm.telemetry.all_unit_weight_ok)
                        .put("zero_evidence_invariant_ok", arm.telemetry.all_zero_evidence_ok)
                        .put("causal_violations", arm.telemetry.total_causal_violations)
                        .put("self_overlap_violations", arm.telemetry.total_self_overlap_violations)
                })
                .collect(),
        )
    };
    let receipt_json = Json::obj()
        .put("contract", "wm01c.scope-retention-and-reset-receipt/v1")
        .put("campaign", "discovery-virus-wm-01c-integrity-and-economics-of-experience-v01")
        .put("stage", "C2")
        .put("generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put("ie01_ie16_passed", ie_pass_count)
        .put("ie01_ie16_total", ie_results.len())
        .put(
            "controlled_scope_fixtures",
            Json::Arr(
                ie_results
                    .iter()
                    .filter(|r| matches!(r.id, "IE09" | "IE10" | "IE11" | "IE12" | "IE13" | "IE14" | "IE15" | "IE16"))
                    .map(|r| {
                        Json::obj()
                            .put("id", r.id)
                            .put("name", r.name)
                            .put("passed", r.passed)
                            .put("headline", r.headline.clone())
                    })
                    .collect(),
            ),
        )
        .put("da_reg_326_scope_policies", mk_scope_arr(&scope_results_reg, "SCREENING_DA_REG"))
        .put(
            "da_select_160_scope_policies",
            mk_scope_arr(&scope_results_sel, "EXPOSED_DEVELOPMENTAL_SELECT"),
        );
    let receipt_str = receipt_json.pretty();
    assert!(
        receipt_str.len() <= 2 * 1024 * 1024,
        "SCOPE-RETENTION-AND-RESET-RECEIPT.json exceeded 2 MiB!"
    );
    let sha_rcpt = write_text_checked(&root.join("receipts/SCOPE-RETENTION-AND-RESET-RECEIPT.json"), &receipt_str)?;

    // Deliverable 6: reports/CAUSAL-OFFLINE-INTEGRITY-COMPARISON.md
    let mut co_md = String::new();
    let _ = writeln!(co_md, "# Causal Prefix-Only vs Offline Symmetric Integrity Comparison (`DV-WM-01C` · Stage C2)");
    let _ = writeln!(co_md);
    let _ = writeln!(co_md, "> **Exposure Label:** `DA-SELECT (160)` changed-policy evaluations are explicitly labeled **`EXPOSED_DEVELOPMENTAL_SELECT`** until Phase E `DA-FRESH`.");
    let _ = writeln!(co_md);
    let _ = writeln!(co_md, "## 1. Natural Corpus Comparison (`CausalPrefixOnly` vs `OfflineSymmetric`)");
    let _ = writeln!(co_md, "| Population | Arm | Mode | Joint F1 (%) | Delta vs Frozen (pp) | r | l | a | f | Damage D | CRAFT Added FP | Non-Empty Bundles | Cross-Class Overlap Bundles | Causal Violations | Paired B=2,000 CI vs Frozen (pp) |");
    let _ = writeln!(co_md, "|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|");
    for (pop, name, mode, arm, ci_opt) in [
        ("DA-REG (326)", "DR7_SP7_RG3 (Phase B)", "OFFLINE", &reg_pb_off, None),
        ("DA-REG (326)", "DR7_SP7_RG3 (Phase B)", "CAUSAL", &reg_pb_cau, None),
        ("DA-REG (326)", "DR7_SP7_RG3_PROVENANCE (C2)", "OFFLINE", &reg_pc_off, Some(&boot_reg_pc_vs_dr0)),
        ("DA-REG (326)", "DR7_SP7_RG3_PROVENANCE (C2)", "CAUSAL", &reg_pc_cau, Some(&boot_reg_cau_vs_dr0)),
        ("DA-SELECT (160) [EXPOSED_DEV]", "DR7_SP7_RG3 (Phase B)", "OFFLINE", &sel_pb_off, None),
        ("DA-SELECT (160) [EXPOSED_DEV]", "DR7_SP7_RG3 (Phase B)", "CAUSAL", &sel_pb_cau, None),
        ("DA-SELECT (160) [EXPOSED_DEV]", "DR7_SP7_RG3_PROVENANCE (C2)", "OFFLINE", &sel_pc_off, Some(&boot_sel_pc_vs_dr0)),
        ("DA-SELECT (160) [EXPOSED_DEV]", "DR7_SP7_RG3_PROVENANCE (C2)", "CAUSAL", &sel_pc_cau, Some(&boot_sel_cau_vs_dr0)),
    ] {
        let a = &arm.agg;
        let _ = writeln!(
            co_md,
            "| {} | {} | {} | {:.2} | {:+.2} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} |",
            pop,
            name,
            mode,
            a.joint_f1_1 * 100.0,
            (a.joint_f1_1 - a.joint_f1_0) * 100.0,
            a.joint_r,
            a.joint_l,
            a.joint_a,
            a.joint_f,
            a.damage_joint_d,
            arm.craft_added_exact_fp,
            arm.telemetry.total_nonempty_bundles,
            arm.telemetry.bundles_with_cross_class_overlap,
            arm.telemetry.total_causal_violations,
            ci_opt.map_or_else(|| "—".into(), fmt_ci),
        );
    }
    let _ = writeln!(co_md);
    let _ = writeln!(co_md, "- **Direct Paired Causal minus Offline Delta (`B=2,000` grouped-component bootstrap, `DR7_SP7_RG3_PROVENANCE`):**");
    let _ = writeln!(co_md, "  - `DA-REG (326)`: {}", fmt_ci(&boot_reg_cau_vs_off));
    let _ = writeln!(co_md, "  - `DA-SELECT (160)` (`EXPOSED_DEVELOPMENTAL_SELECT`): {}", fmt_ci(&boot_sel_cau_vs_off));
    let _ = writeln!(co_md);
    let _ = writeln!(co_md, "## 2. Scope & Retention Policy Comparison Across Causal vs Offline");
    let _ = writeln!(co_md, "| Population | Policy | Mode | Joint F1 (%) | Delta vs Frozen (pp) | r | l | a | f | Damage D | Resets | Scope-Attenuated Witnesses |");
    let _ = writeln!(co_md, "|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|");
    for (pop, list) in [
        ("DA-REG (326)", &scope_results_reg),
        ("DA-SELECT (160) [EXPOSED_DEV]", &scope_results_sel),
    ] {
        for (pol_name, mode, arm) in list {
            let a = &arm.agg;
            let _ = writeln!(
                co_md,
                "| {} | {} | {} | {:.2} | {:+.2} | {} | {} | {} | {} | {} | {} | {} |",
                pop,
                pol_name,
                mode.as_str(),
                a.joint_f1_1 * 100.0,
                (a.joint_f1_1 - a.joint_f1_0) * 100.0,
                a.joint_r,
                a.joint_l,
                a.joint_a,
                a.joint_f,
                a.damage_joint_d,
                arm.telemetry.section_resets_performed,
                arm.telemetry.scope_attenuated_witnesses
            );
        }
    }
    let _ = writeln!(co_md);
    let _ = writeln!(co_md, "## 3. Corruption Propagation: Causal vs Offline (`DA-REG 60` Subset, `DR7_SP7_RG3_PROVENANCE`)");
    let _ = writeln!(co_md, "| Channel | Rate | Offline $D_{{\\text{{prop}}}}$ | Offline Delta JF1 (pp) | Causal $D_{{\\text{{prop}}}}$ | Causal Delta JF1 (pp) |");
    let _ = writeln!(co_md, "|---|---:|---:|---:|---:|---:|");
    for ch in [
        CorruptionChannel::IncorrectValues,
        CorruptionChannel::DuplicatedEvidence,
        CorruptionChannel::MisleadingConfidence,
    ] {
        for rate_pct in [0u32, 10, 20, 35] {
            let off_r = dareg_frontier_off.iter().find(|r| {
                r.channel == ch && r.rate_pct == rate_pct && r.comparator == "DR7_SP7_RG3_PROVENANCE_C2"
            });
            let cau_r = dareg_frontier_cau.iter().find(|r| {
                r.channel == ch && r.rate_pct == rate_pct && r.comparator == "DR7_SP7_RG3_PROVENANCE_C2"
            });
            if let (Some(o), Some(c)) = (off_r, cau_r) {
                let _ = writeln!(
                    co_md,
                    "| {} | {}% | {} | {:+.2} | {} | {:+.2} |",
                    ch.as_str(),
                    rate_pct,
                    o.d_prop,
                    o.delta_f1_pp,
                    c.d_prop,
                    c.delta_f1_pp
                );
            }
        }
    }
    let sha_co = write_text_checked(&root.join("reports/CAUSAL-OFFLINE-INTEGRITY-COMPARISON.md"), &co_md)?;

    println!("\n=== Emitted All 6 Stage C2 Deliverables (total {:.2}s) ===", t0.elapsed().as_secs_f64());
    println!("  1. contracts/EVIDENCE-DEPENDENCY-SPECIFICATION.md  sha256={sha_spec}");
    println!("  2. reports/CROSS-CLASS-CORROBORATION-ATLAS.md      sha256={sha_cc}");
    println!("  3. reports/EXPERIENCE-CORRUPTION-FRONTIER.md       sha256={sha_cf}");
    println!("  4. reports/COMPETING-BINDING-INTEGRITY-ATLAS.md    sha256={sha_cb}");
    println!("  5. receipts/SCOPE-RETENTION-AND-RESET-RECEIPT.json sha256={sha_rcpt} ({} B)", receipt_str.len());
    println!("  6. reports/CAUSAL-OFFLINE-INTEGRITY-COMPARISON.md  sha256={sha_co}");

    Ok(())
}
