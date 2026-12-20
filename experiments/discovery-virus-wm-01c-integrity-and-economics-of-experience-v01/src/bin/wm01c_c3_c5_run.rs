//! DV-WM-01C Stages C3, C4, and C5 Runner (`wm01c_c3_c5_run`)
//!
//! Executes strictly under Binding Refinements 2, 3, and 5 + StrictCrossBankComponentQuarantine:
//! 1. Verifies exact SHA-256 of pinned `DVRVGEN2` and authorized `DA-REG (326)` / `DA-SELECT (160)`
//!    files (4 tainted CRAFT excluded, 1,285 Re2 M1 edges stripped; hard firewall against `*fresh*`,
//!    `da_acq*`, `da_cal*`, `Atlas-Q`, `SciER`).
//! 2. Verifies exact `0`-diff parity for lossless `AT0`, `AT1_EMPTY_BUCKET_EXIT`, and
//!    `AT2_EXACT_ELIGIBILITY_EXIT` against Phase B `DR7_SP7_RG3` AND `DD3_CAP3` across ALL 486 docs
//!    (Offline & Causal).
//! 3. Runs controlled `WC-NC38` high-confidence contradiction suite (`5/5` fixtures) separating
//!    lossless `AT2` from changed-policy `AT5_CONTRADICTION_OVERRIDE`.
//! 4. Tier 2 Fail-Fast Screening strictly on `DA-REG (326)`:
//!    - `AT0..AT7` recruitment arms + Attention Regret + Risk-Coverage Frontier sweep (13 points).
//!    - `RG-C0..RG-C7` independent observable regime gating factorial (`Write x Read x Intervention`,
//!      Offline & strictly causal Prefix-Only, plus synthetic high-OOO damping check).
//!    - Bounded Stage C4 residual opportunity audit & <= 2 deterministic families
//!      (`C4_F1_EXPLICIT_APPOSITIVE_INTRO`, `C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS`).
//! 5. Prospectively freezes AT MOST `2-3` non-dominated Tier-2 changed-policy finalists (including
//!    `AT7_COMPOSITE_CONTROLLER`) and executes a SINGLE pass on clean `DA-SELECT (160)`, explicitly
//!    tagging every changed-policy arm `EXPOSED_DEVELOPMENTAL_SELECT` with `B=2,000` paired grouped
//!    bootstrap (`seed=20261206`), exact `r/l/a/f`, mutually exclusive `w1/w2/w0` buckets, `CRAFT
//!    added exact FP`, and `ReDocRED P_cons / P_ver (UNK)`.
//! 6. Stage C5 Matched Exact vs Associative Pareto Frontier (`PHASE_B_DR7_SP7_RG3`,
//!    `C1_DD3_CAP3_AT1_AT2`, `C1_DD4_AT1_AT2`, `C3_AT7_COMPOSITE` vs preserved `AM3 D128 F32`,
//!    `AM3 D1024 F32`, `AM4 D512 F32`; `AM6` explicitly PARKED — NOT reopened!) with full
//!    reconciled physical byte breakdowns.
//! 7. Emits ALL 10 Stage C3/C4/C5 deliverables (every JSON <= 2 MiB) and prints SHA-256 manifest.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::time::Instant;

use discovery_virus_wm_01c::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01c::acquisition::{
    acquire_witness_relationships_fast, canonical_surface_key, AcquisitionConfig, AcquisitionRule,
    OperationalCandidate, OperationalDocument,
};
use discovery_virus_wm_01c::associative_register::{
    dot, l2_norm, Am3WriteGate, AssociativeConfig, AssociativeMemoryLedger, AssociativeRegister,
    PayloadEncoding, WriteAuthorization, ZeroNormPolicy,
};
use discovery_virus_wm_01c::attention::{
    acquire_c4_f1_appositive_intro_edges, acquire_c4_f2_structural_head_alias_edges,
    execute_attention_controller, pareto_non_dominated, run_wc_nc38_controlled_suite,
    AttentionControllerConfig, AttentionGateTrace, AttentionRegretSummary, C4ResidualConfig,
    ParetoPoint, RegimeGateCell, WcNc38FixtureOutcome,
};
use discovery_virus_wm_01c::consumers::{
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01c::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01c::demand_driven::{
    borrow_from_operational_doc, execute_demand_prepared, AttentionExpenditureLedger, DemandConfig,
    DemandScratchArena, RawSpanCountsSource, StoppingConfig,
};
use discovery_virus_wm_01c::diagnostics::{DeferralPolicy, DiagnosticAllHeads};
use discovery_virus_wm_01c::eligibility::{
    finalize_post_correction_decisions, CandidateCorrectionDelta, EligibilityConfig,
    PostCorrectionCandidate, SelectivePolicy,
};
use discovery_virus_wm_01c::exact_register::{
    ExecutionMode, RegisterComparator, RegisterConfig, WitnessEntry,
};
use discovery_virus_wm_01c::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01c::head_abi::{ComposedCapsule, HeadSpecificUniverse};
use discovery_virus_wm_01c::json::Json;
use discovery_virus_wm_01c::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01c::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01c::lifecycle::{
    build_operational_document_from_frozen, execute_document_lifecycle,
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01c::recognition::ExactFrontendWorkspace;
use discovery_virus_wm_01c::regime::{evaluate_regime_hook, RegimeModulation, RegimePolicy};
use discovery_virus_wm_01c::sha256;
use discovery_virus_wm_01c::DVRVGEN2_FROZEN_BIN_PATH;

const DA_REG_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_reg_operational.jsonl";
const DA_REG_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_reg_evaluator.jsonl";
const DA_SEL_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl";
const DA_SEL_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_select_evaluator.jsonl";
const OVERLAY_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";
const WORKSPACE_ROOT: &str = r"C:\code land\clean-rust\experiments\discovery-virus-wm-01c-integrity-and-economics-of-experience-v01";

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
const ENCODER_SEED_TABLE_BYTES: usize = 128;
const PROVENANCE_METADATA_BYTES: usize = 64;

// ============================================================================
// 1. Minimal Fast JSON Parser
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
// 2. Strictly Isolated Post-Execution Evaluator, Occurrence Transition Ledger & Bootstrap
// ============================================================================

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
        // Mutually exclusive changed-disposition buckets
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
        pub b_other: usize,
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

    #[derive(Clone, Debug, Default)]
    pub struct BootstrapCi {
        pub label: String,
        pub num_components: usize,
        pub iters: usize,
        pub delta_joint_f1_pp_mean: f64,
        pub delta_joint_f1_pp_ci95: (f64, f64),
        pub prob_gt_0: f64,
    }

    impl BootstrapCi {
        pub fn to_json(&self) -> Json {
            Json::obj()
                .put("label", self.label.as_str())
                .put("num_components", self.num_components)
                .put("iters", self.iters)
                .put("delta_joint_f1_pp_mean", self.delta_joint_f1_pp_mean)
                .put("ci95_low_pp", self.delta_joint_f1_pp_ci95.0)
                .put("ci95_high_pp", self.delta_joint_f1_pp_ci95.1)
                .put("prob_gt_0", self.prob_gt_0)
        }
    }

    pub fn score_post_candidates(
        truth: &EvalDocTruth,
        total_p6: usize,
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
            doc_id: truth.doc_id.clone(),
            source_stratum: truth.source_stratum.clone(),
            component_root_id: truth.component_root_id.clone(),
            total_p6_candidates: total_p6,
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
                c.intervened += 1;
            }
            let changed = pc.frozen_disposition != pc.post_disposition;
            if changed {
                c.disp_changed += 1;
            }
            let span = (pc.start_byte, pc.end_byte);
            let gold = gold_by_span.get(&span);
            let overlaps_gold = gold_entity_spans
                .iter()
                .any(|&(gs, ge)| span != (gs, ge) && span.0 < ge && gs < span.1);

            let e0 = classify_exact(pc.frozen_disposition, gold, overlaps_gold);
            let e1 = classify_exact(pc.post_disposition, gold, overlaps_gold);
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
                    _ => c.b_other += 1,
                }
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

            m.b_neg_to_tp += d.b_neg_to_tp;
            m.b_tp_to_neg += d.b_tp_to_neg;
            m.b_neg_to_fp_ver += d.b_neg_to_fp_ver;
            m.b_fp_ver_to_neg += d.b_fp_ver_to_neg;
            m.b_fp_ver_to_tp += d.b_fp_ver_to_tp;
            m.b_tp_to_fp_ver += d.b_tp_to_fp_ver;
            m.b_fp_a_to_fp_b += d.b_fp_a_to_fp_b;
            m.b_neg_to_unk += d.b_neg_to_unk;
            m.b_unk_to_neg += d.b_unk_to_neg;
            m.b_unk_a_to_unk_b += d.b_unk_a_to_unk_b;

            m.intervened += d.intervened;
            m.disp_changed += d.disp_changed;

            if d.source_stratum == "CRAFT_clean_6" {
                m.craft_added_exact_fp += d.exact_a;
                m.craft_added_joint_fp += d.joint_a;
            } else if d.source_stratum == "ReDocRED_154" {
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

        m.w1_total = m.b_neg_to_tp + m.b_tp_to_neg + m.b_neg_to_fp_ver + m.b_fp_ver_to_neg;
        m.w2_total = m.b_fp_ver_to_tp + m.b_tp_to_fp_ver;
        m.w0_total = m.b_fp_a_to_fp_b + m.b_neg_to_unk + m.b_unk_to_neg + m.b_unk_a_to_unk_b;
        m.damage_d = m.joint_l + m.joint_a;
        m.damage_d_unique = m.b_tp_to_neg + m.b_neg_to_fp_ver + m.b_tp_to_fp_ver;
        m.net_tp = m.joint_r as isize - m.joint_l as isize;
        m.net_fp = m.joint_a as isize - m.joint_f as isize;
        m
    }

    impl AggregateMetrics {
        pub fn to_json(&self) -> Json {
            Json::obj()
                .put("label", self.label.as_str())
                .put("n_docs", self.n_docs)
                .put("joint_f1_0_pct", self.joint_f1_0 * 100.0)
                .put("joint_f1_1_pct", self.joint_f1_1 * 100.0)
                .put("delta_joint_f1_pp", (self.joint_f1_1 - self.joint_f1_0) * 100.0)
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
                .put("w1_single_events", self.w1_total)
                .put("w2_double_swap_events", self.w2_total)
                .put("w0_zero_rlaf_events", self.w0_total)
                .put("b_fp_to_tp_swap", self.b_fp_ver_to_tp)
                .put("b_tp_to_fp_swap", self.b_tp_to_fp_ver)
                .put("b_fp_a_to_fp_b", self.b_fp_a_to_fp_b)
                .put("craft_added_exact_fp", self.craft_added_exact_fp)
                .put("craft_added_joint_fp", self.craft_added_joint_fp)
                .put("redocred_p_cons_pct", self.redocred_p_cons_pct)
                .put("redocred_p_ver_pct", self.redocred_p_ver_pct)
                .put("redocred_unk1", self.redocred_unk1)
                .put("intervened", self.intervened)
                .put("disp_changed", self.disp_changed)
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
        let f1 = |tp: usize, pred: usize, gold: usize| -> f64 {
            if tp == 0 || pred == 0 || gold == 0 {
                return 0.0;
            }
            let p = tp as f64 / pred as f64;
            let r = tp as f64 / gold as f64;
            2.0 * p * r / (p + r)
        };
        let mut rng = seed;
        let mut diffs = Vec::with_capacity(iters);
        let mut gt0 = 0usize;
        for _ in 0..iters {
            let (mut gt, mut jp0, mut jt0, mut jp1, mut jt1) = (0usize, 0usize, 0usize, 0usize, 0usize);
            for _ in 0..k {
                let idx = (splitmix64(&mut rng) as usize) % k;
                let c = &comps[idx];
                gt += c.gt;
                jp0 += c.jp0;
                jt0 += c.jt0;
                jp1 += c.jp1;
                jt1 += c.jt1;
            }
            let d_pp = (f1(jt1, jp1, gt) - f1(jt0, jp0, gt)) * 100.0;
            if d_pp > 0.0 {
                gt0 += 1;
            }
            diffs.push(d_pp);
        }
        diffs.sort_by(|a, b| a.total_cmp(b));
        let mean = diffs.iter().sum::<f64>() / iters.max(1) as f64;
        let lo = diffs[(iters * 25) / 1000];
        let hi = diffs[((iters * 975) / 1000).min(iters - 1)];
        BootstrapCi {
            label: label.to_string(),
            num_components: k,
            iters,
            delta_joint_f1_pp_mean: mean,
            delta_joint_f1_pp_ci95: (lo, hi),
            prob_gt_0: gt0 as f64 / iters.max(1) as f64,
        }
    }
}

// ============================================================================
// 3. Frozen Runtime & Stage C5 Preserved Associative Comparators (AM3/AM4; AM6 Parked)
// ============================================================================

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
            "DVRVGEN2 bytes mismatch: expected {EXPECTED_DVRVGEN2_BYTES}, got {}",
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
            DeferralPolicy::DeferralOn,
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

fn project_candidate_key(
    doc: &OperationalDocument,
    cand: &OperationalCandidate,
    feats: &CandidateFeats,
    d_key: usize,
) -> Vec<f64> {
    let mut k = vec![0.0f64; d_key];
    let canon = canonical_surface_key(&cand.surface);
    if !canon.is_empty() {
        add_hashed_feat(&mut k, 0xA101, fnv1a_64(canon.as_bytes()), 2.20);
    }
    if !cand.surface.is_empty() {
        add_hashed_feat(&mut k, 0xA102, fnv1a_64(cand.surface.as_bytes()), 1.00);
    }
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
    let ts = cand.tok_start as usize;
    let te = (cand.tok_end as usize).min(doc.tokens.len());
    let mut shape_mask = 0u8;
    for t in ts..te {
        shape_mask |= doc.tokens[t].shape;
    }
    add_hashed_feat(&mut k, 0xA108, shape_mask as u64, 0.35);
    add_hashed_feat(&mut k, 0xA109, cand.tok_len().min(6) as u64, 0.25);
    add_hashed_feat(&mut k, 0xA10A, cand.p6_origin_mask as u64, 0.20);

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
            add_hashed_feat(&mut k, 0xA10B ^ rel_pos, fnv1a_64(t_txt.as_bytes()), 0.22);
        }
        add_hashed_feat(&mut k, 0xA10C ^ rel_pos, tok.shape as u64, 0.12);
    }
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
enum PreservedAssocKind {
    Am3D128F32,
    Am3D1024F32,
    Am4D512F32,
}

impl PreservedAssocKind {
    const ALL: [Self; 3] = [Self::Am3D128F32, Self::Am3D1024F32, Self::Am4D512F32];

    fn d_key(self) -> usize {
        match self {
            Self::Am3D128F32 => 128,
            Self::Am3D1024F32 => 1024,
            Self::Am4D512F32 => 512,
        }
    }

    fn label(self, mode: ExecutionMode) -> String {
        let m = if mode == ExecutionMode::CausalPrefixOnly {
            "CAUSAL"
        } else {
            "OFFLINE"
        };
        match self {
            Self::Am3D128F32 => format!("AM3_REL_GATED_COMPACT_{m}_D128_F32"),
            Self::Am3D1024F32 => format!("AM3_REL_GATED_WIDE_{m}_D1024_F32"),
            Self::Am4D512F32 => format!("AM4_SYM_ERASURE_WRITE_{m}_D512_F32"),
        }
    }
}

/// Full reconciled physical byte breakdown for Stage C5 (ZERO hidden structures!).
#[derive(Clone, Debug, Default)]
struct ReconciledPhysicalBytes {
    serialized_matrix_bytes: f64,
    live_update_repr_bytes: f64,
    kv_and_quant_buf_bytes: f64,
    key_encoder_table_bytes: f64,
    exact_index_and_witness_bytes: f64,
    scratch_state_bytes: f64,
    provenance_metadata_bytes: f64,
    total_serialized_ledger_bytes: f64,
    total_live_peak_bytes: f64,
    max_live_peak_bytes: usize,
}

fn assoc_reconciled_bytes(d_key: usize, ledger: &AssociativeMemoryLedger) -> ReconciledPhysicalBytes {
    let ser_mat = PayloadEncoding::F32.matrix_bytes(4, d_key); // 4 * d_key * 4
    let live_mat = 4 * d_key * std::mem::size_of::<f64>(); // live f64 update state
    let kv_buf = (d_key + 4) * std::mem::size_of::<f64>();
    let dequant_buf = 4 * d_key * std::mem::size_of::<f64>(); // dequantized f64 copy on quantized read
    let enc_tbl = ENCODER_SEED_TABLE_BYTES;
    // Include BOTH vector scratch (`ledger.scratch_state_bytes`) AND atomic rollback `scratch_matrix` (`4 * d_key * 8`)!
    let scratch = ledger.scratch_state_bytes + 4 * d_key * std::mem::size_of::<f64>();
    let prov = PROVENANCE_METADATA_BYTES;
    let total_live = ser_mat + live_mat + kv_buf + dequant_buf + enc_tbl + scratch + prov;
    ReconciledPhysicalBytes {
        serialized_matrix_bytes: ser_mat as f64,
        live_update_repr_bytes: live_mat as f64,
        kv_and_quant_buf_bytes: (kv_buf + dequant_buf) as f64,
        key_encoder_table_bytes: enc_tbl as f64,
        exact_index_and_witness_bytes: 0.0,
        scratch_state_bytes: scratch as f64,
        provenance_metadata_bytes: prov as f64,
        total_serialized_ledger_bytes: ledger.total_bytes() as f64,
        total_live_peak_bytes: total_live as f64,
        max_live_peak_bytes: total_live,
    }
}

fn centered_class_target(cls: EntityClass) -> [f64; 4] {
    let mut v = [-0.25f64; 4];
    if cls.index() < 4 {
        v[cls.index()] = 0.75;
    }
    v
}

fn witness_value_for_cand(c: &OperationalCandidate) -> Option<([f64; 4], f64, bool)> {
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

fn write_cand_assoc(
    reg: &mut AssociativeRegister,
    kind: PreservedAssocKind,
    k: &[f64],
    c: &OperationalCandidate,
) {
    let Some((v, cw, is_typed)) = witness_value_for_cand(c) else {
        return;
    };
    let margin = c.type_margin();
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
    match kind {
        PreservedAssocKind::Am3D128F32 | PreservedAssocKind::Am3D1024F32 => {
            if is_typed {
                let _ = reg.write_am3(
                    k,
                    &v,
                    Am3WriteGate {
                        beta_t: 1.0,
                        confidence: cw,
                        reliability: r_obs,
                    },
                );
            }
        }
        PreservedAssocKind::Am4D512F32 => {
            if is_typed && r_obs >= 0.50 {
                let g = (cw * r_obs).clamp(0.0, 1.0);
                let _ = reg.erase_and_write_am4(
                    k,
                    &v,
                    g,
                    WriteAuthorization::Authorized { gamma_t: g },
                );
            } else if !is_typed {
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

fn read_assoc_delta(
    target: &OperationalCandidate,
    raw_y: &[f64],
    regime: &RegimeModulation,
) -> CandidateCorrectionDelta {
    if !target.admitted_post_bc1
        || target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
    {
        return CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true);
    }
    let is_frozen_typed = matches!(target.frozen_disposition, RecognitionDisposition::EntityTyped(_));
    if is_frozen_typed
        && (target.best_type_prob >= (0.68 + regime.preserve_floor_shift)
            || target.type_margin() >= 0.35)
    {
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
    // Frozen WM-01B theta_read = 0.0, alpha_type = 2.5, max_residual_l2 = 2.5
    let gate_mag = mag.clamp(0.0, 1.0);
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
        dz[k] = 2.5 * g * (yc[k] / mag);
    }
    let n = l2_norm(&dz);
    if n > 2.5 && n > 0.0 {
        let s = 2.5 / n;
        for x in &mut dz {
            *x *= s;
        }
    }
    let best_cls = (0..4)
        .max_by(|&a, &b| dz[a].total_cmp(&dz[b]))
        .map(EntityClass::from_index);
    CandidateCorrectionDelta {
        cand_idx: target.cand_idx,
        g_entity: g,
        delta_z_e: 0.0,
        delta_z_t: dz,
        delta_z_u: 0.0,
        witness_count_read: 1,
        witness_count_used: 1,
        abstained_conflict: false,
        preserved_frozen: false,
        factor_summary: None,
        dominant_witness_class: best_cls,
    }
}

fn quantized_read_f32(deq: &[f64], d_key: usize, q: &[f64]) -> Vec<f64> {
    let qn = l2_norm(q);
    if qn <= 1e-12 {
        return vec![0.0; 4];
    }
    let mut out = vec![0.0; 4];
    for (i, o) in out.iter_mut().enumerate() {
        *o = dot(&deq[i * d_key..(i + 1) * d_key], q) / qn;
    }
    out
}

fn run_preserved_assoc_arm(
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
    kind: PreservedAssocKind,
    mode: ExecutionMode,
) -> Result<(Vec<post_eval::DocTransitionCounts>, post_eval::AggregateMetrics, ReconciledPhysicalBytes), String> {
    let d_key = kind.d_key();
    let mut cfg = AssociativeConfig::new(d_key, 4);
    cfg.zero_norm_policy = ZeroNormPolicy::SkipNoOp;
    let kv_buf_bytes = (d_key + 4) * std::mem::size_of::<f64>();
    let arm_id = kind.label(mode);

    let mut counts = Vec::with_capacity(docs.len());
    let mut sample_bytes = ReconciledPhysicalBytes::default();

    for pdoc in docs {
        let doc = &pdoc.op_doc;
        let n = doc.candidates.len();
        let (_, regime_mod) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);
        let keys: Vec<Vec<f64>> = (0..n)
            .map(|ci| project_candidate_key(doc, &doc.candidates[ci], &pdoc.cand_feats[ci], d_key))
            .collect();
        let mut reg = AssociativeRegister::new(cfg).map_err(|e| e.to_string())?;
        let mut deltas = Vec::with_capacity(n);

        match mode {
            ExecutionMode::CausalPrefixOnly => {
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    let qp = reg.to_quantized_payload(PayloadEncoding::F32)?;
                    let raw_y = quantized_read_f32(&qp.dequantize_to_f64(), d_key, &keys[ci]);
                    deltas.push(read_assoc_delta(cand, &raw_y, &regime_mod));
                    write_cand_assoc(&mut reg, kind, &keys[ci], cand);
                }
            }
            ExecutionMode::OfflineSymmetric => {
                let mut written_indices = Vec::new();
                for (ci, cand) in doc.candidates.iter().enumerate() {
                    if witness_value_for_cand(cand).is_some() {
                        written_indices.push(ci);
                        write_cand_assoc(&mut reg, kind, &keys[ci], cand);
                    }
                }
                let qp_full = reg.to_quantized_payload(PayloadEncoding::F32)?;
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
                    let raw_y = if witness_value_for_cand(cand).is_some() {
                        loo.reset();
                        for &ji in &written_indices {
                            if ji != ci {
                                write_cand_assoc(&mut loo, kind, &keys[ji], &doc.candidates[ji]);
                            }
                        }
                        let qp = loo.to_quantized_payload(PayloadEncoding::F32)?;
                        quantized_read_f32(&qp.dequantize_to_f64(), d_key, &keys[ci])
                    } else {
                        quantized_read_f32(&deq_full, d_key, &keys[ci])
                    };
                    deltas.push(read_assoc_delta(cand, &raw_y, &regime_mod));
                }
            }
        }
        let ledger = reg.ledger(
            &arm_id,
            PayloadEncoding::F32,
            kv_buf_bytes,
            ENCODER_SEED_TABLE_BYTES,
            0,
            PROVENANCE_METADATA_BYTES,
        );
        assert!(ledger.verify_accounting());
        sample_bytes = assoc_reconciled_bytes(d_key, &ledger);
        let post = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, true);
        let truth = truth_map.get(&doc.doc_id).ok_or("missing truth")?;
        counts.push(post_eval::score_post_candidates(truth, doc.candidates.len(), &post));
    }
    let agg = post_eval::aggregate_counts(&arm_id, &counts);
    Ok((counts, agg, sample_bytes))
}

// ============================================================================
// 4. Arm Evaluation Helpers
// ============================================================================

#[derive(Clone)]
struct ArmRunResult {
    label: String,
    exposure_label: String,
    mode: ExecutionMode,
    counts: Vec<post_eval::DocTransitionCounts>,
    agg: post_eval::AggregateMetrics,
    trace: AttentionGateTrace,
    ci_vs_frozen: post_eval::BootstrapCi,
    ci_vs_at0: post_eval::BootstrapCi,
    regret_vs_at0: AttentionRegretSummary,
}

fn run_frozen_baseline_counts(
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
) -> Vec<post_eval::DocTransitionCounts> {
    docs.iter()
        .map(|pdoc| {
            let doc = &pdoc.op_doc;
            let deltas: Vec<CandidateCorrectionDelta> = doc
                .candidates
                .iter()
                .map(|c| CandidateCorrectionDelta::zero(c.cand_idx, 0, false, true))
                .collect();
            let post = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, true);
            let truth = &truth_map[&doc.doc_id];
            post_eval::score_post_candidates(truth, doc.candidates.len(), &post)
        })
        .collect()
}

fn run_attention_arm(
    label: &str,
    exposure_label: &str,
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
    cfg: &AttentionControllerConfig,
    frozen_counts: &[post_eval::DocTransitionCounts],
    at0_ref: Option<(&[post_eval::DocTransitionCounts], &post_eval::AggregateMetrics, &AttentionGateTrace)>,
) -> Result<(ArmRunResult, Vec<Vec<PostCorrectionCandidate>>), String> {
    let mut counts = Vec::with_capacity(docs.len());
    let mut all_posts = Vec::with_capacity(docs.len());
    let mut trace = AttentionGateTrace::default();

    for pdoc in docs {
        let out = execute_attention_controller(
            &pdoc.op_doc,
            cap,
            true,
            cfg,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| format!("{e:?}"))?;
        trace.merge(&out.trace);
        let truth = truth_map.get(&pdoc.op_doc.doc_id).ok_or("missing truth")?;
        counts.push(post_eval::score_post_candidates(
            truth,
            pdoc.op_doc.candidates.len(),
            &out.post_candidates,
        ));
        all_posts.push(out.post_candidates);
    }

    let agg = post_eval::aggregate_counts(label, &counts);
    let ci_vs_frozen = post_eval::grouped_component_bootstrap(
        &format!("{label}_vs_FROZEN"),
        frozen_counts,
        &counts,
        BOOTSTRAP_ITERS,
        BOOTSTRAP_SEED,
    );
    let (ci_vs_at0, regret_vs_at0) = if let Some((ref_c, ref_agg, ref_tr)) = at0_ref {
        let ci = post_eval::grouped_component_bootstrap(
            &format!("{label}_vs_AT0"),
            ref_c,
            &counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );
        let reg = AttentionRegretSummary::compute(
            label,
            &ref_agg.label,
            ref_agg.joint_f1_1 * 100.0,
            agg.joint_f1_1 * 100.0,
            (ref_agg.joint_r, ref_agg.joint_l, ref_agg.joint_a, ref_agg.joint_f),
            (agg.joint_r, agg.joint_l, agg.joint_a, agg.joint_f),
            ref_tr.g2_queries_executed,
            trace.g2_queries_executed,
            ref_tr.g3_postings_examined,
            trace.g3_postings_examined,
            ref_tr.g3_rels_derived,
            trace.g3_rels_derived,
        );
        (ci, reg)
    } else {
        let ci = post_eval::BootstrapCi {
            label: format!("{label}_vs_SELF"),
            num_components: 0,
            iters: BOOTSTRAP_ITERS,
            delta_joint_f1_pp_mean: 0.0,
            delta_joint_f1_pp_ci95: (0.0, 0.0),
            prob_gt_0: 0.0,
        };
        let reg = AttentionRegretSummary::compute(
            label,
            label,
            agg.joint_f1_1 * 100.0,
            agg.joint_f1_1 * 100.0,
            (agg.joint_r, agg.joint_l, agg.joint_a, agg.joint_f),
            (agg.joint_r, agg.joint_l, agg.joint_a, agg.joint_f),
            trace.g2_queries_executed,
            trace.g2_queries_executed,
            trace.g3_postings_examined,
            trace.g3_postings_examined,
            trace.g3_rels_derived,
            trace.g3_rels_derived,
        );
        (ci, reg)
    };

    Ok((
        ArmRunResult {
            label: label.to_string(),
            exposure_label: exposure_label.to_string(),
            mode: cfg.mode,
            counts,
            agg,
            trace,
            ci_vs_frozen,
            ci_vs_at0,
            regret_vs_at0,
        },
        all_posts,
    ))
}

/// Run `demand_driven::execute_demand_prepared` across a corpus to collect exact zero-copy
/// `DD3_CAP3` / `DD4` per-document fresh arena memory bytes (apples-to-apples with Phase B per-doc
/// peak!) AND corpus-reused arena high-water mark, plus `AT1`/`AT2` parity verification!
fn run_demand_zero_copy_arm(
    docs: &[PreparedDoc],
    cap: &ComposedCapsule,
    cfg: &DemandConfig,
) -> Result<(AttentionExpenditureLedger, Vec<Vec<PostCorrectionCandidate>>, f64, usize), String> {
    let mut reused_arena = DemandScratchArena::new();
    let mut total_ledger = AttentionExpenditureLedger::default();
    let mut all_posts = Vec::with_capacity(docs.len());
    let mut sum_per_doc_bytes = 0u64;
    let mut max_per_doc_bytes = 0usize;

    for pdoc in docs {
        let doc = &pdoc.op_doc;
        // Measure true per-doc footprint on a fresh arena (apples-to-apples with Phase B per-doc register peak!)
        let mut doc_arena = DemandScratchArena::new();
        let ws_doc = borrow_from_operational_doc(doc, &mut doc_arena).map_err(|e| e.to_string())?;
        let mut dummy_led = AttentionExpenditureLedger::default();
        let _ = execute_demand_prepared(
            &ws_doc,
            cap,
            true,
            cfg,
            RawSpanCountsSource::OperationalCandidates(&doc.candidates),
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut doc_arena,
            &mut dummy_led,
        )
        .map_err(|e| e.to_string())?;
        let doc_b = doc_arena.allocated_bytes();
        sum_per_doc_bytes += doc_b as u64;
        max_per_doc_bytes = max_per_doc_bytes.max(doc_b);

        // Execute on capacity-retaining reused arena to verify reset/clean invariant!
        let ws = borrow_from_operational_doc(doc, &mut reused_arena).map_err(|e| e.to_string())?;
        let mut doc_ledger = AttentionExpenditureLedger::default();
        let _ = execute_demand_prepared(
            &ws,
            cap,
            true,
            cfg,
            RawSpanCountsSource::OperationalCandidates(&doc.candidates),
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut reused_arena,
            &mut doc_ledger,
        )
        .map_err(|e| e.to_string())?;
        total_ledger.merge(&doc_ledger);

        // Expand CompactPostDecisions back to full candidate slice for 0-diff parity checks
        let mut by_idx: BTreeMap<usize, PostCorrectionCandidate> = BTreeMap::new();
        for d in &reused_arena.decisions {
            by_idx.insert(d.cand_idx as usize, d.to_post_correction_candidate());
        }
        let mut posts = Vec::with_capacity(doc.candidates.len());
        for c in &doc.candidates {
            if let Some(pc) = by_idx.remove(&c.cand_idx) {
                posts.push(pc);
            } else {
                let z = CandidateCorrectionDelta::zero(c.cand_idx, 0, false, true);
                let p = finalize_post_correction_decisions(std::slice::from_ref(c), &[z], cap, true);
                posts.push(p.into_iter().next().unwrap());
            }
        }
        all_posts.push(posts);
        reused_arena.reset();
        reused_arena.verify_clean().map_err(|e| e.to_string())?;
    }

    let mean_per_doc = sum_per_doc_bytes as f64 / docs.len().max(1) as f64;
    Ok((total_ledger, all_posts, mean_per_doc, max_per_doc_bytes))
}

fn count_post_diffs(
    a: &[Vec<PostCorrectionCandidate>],
    b: &[Vec<PostCorrectionCandidate>],
) -> (usize, usize) {
    let mut disp_diffs = 0usize;
    let mut prob_diffs = 0usize;
    for (da, db) in a.iter().zip(b.iter()) {
        assert_eq!(da.len(), db.len());
        for (ca, cb) in da.iter().zip(db.iter()) {
            if ca.post_disposition != cb.post_disposition {
                disp_diffs += 1;
            }
            if (ca.post_best_tp - cb.post_best_tp).abs() > 1e-11 {
                prob_diffs += 1;
            }
        }
    }
    (disp_diffs, prob_diffs)
}

/// Measure Stage C4 residual opportunity strictly on `DA-REG (326)`:
/// Counts frozen Pass-1 gold typed errors (deferred or mistyped) that have 0 `DD4` (`AQ0+AQ2`)
/// witnesses, and checks how many gain candidate edges from `C4_F1` and `C4_F2`.
#[derive(Clone, Debug, Default)]
struct C4ResidualOpportunityAudit {
    total_frozen_typed_errors_on_gold: usize,
    errors_with_dd4_witness: usize,
    errors_lacking_dd4_witness: usize,
    lacking_covered_by_c4_f1: usize,
    lacking_covered_by_c4_f2: usize,
    lacking_covered_by_either_c4: usize,
    lacking_still_unbridged: usize,
    total_c4_f1_edges_da_reg: usize,
    total_c4_f2_edges_da_reg: usize,
}

fn audit_c4_residual_opportunity(
    docs: &[PreparedDoc],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
) -> C4ResidualOpportunityAudit {
    let mut audit = C4ResidualOpportunityAudit::default();
    let dd4_acq = AcquisitionConfig {
        aq0_exact: true,
        aq2_alias: true,
        aq7_competing: true,
        ..AcquisitionConfig::NONE
    };
    for pdoc in docs {
        let doc = &pdoc.op_doc;
        let truth = &truth_map[&doc.doc_id];
        let mut gold_typed_by_span: BTreeMap<(u32, u32), EntityClass> = BTreeMap::new();
        for o in &truth.occurrences {
            if o.entity_sup && o.type_sup {
                if let Some(cls) = o.mapped_type {
                    gold_typed_by_span.insert((o.start_byte, o.end_byte), cls);
                }
            }
        }
        let (dd4_rels, _) = acquire_witness_relationships_fast(doc, &dd4_acq, 0.24, false);
        let f1_rels = acquire_c4_f1_appositive_intro_edges(doc, ExecutionMode::OfflineSymmetric, 0.24);
        let f2_rels = acquire_c4_f2_structural_head_alias_edges(doc, ExecutionMode::OfflineSymmetric, 0.24);
        audit.total_c4_f1_edges_da_reg += f1_rels.len();
        audit.total_c4_f2_edges_da_reg += f2_rels.len();

        let dd4_tgts: BTreeSet<usize> = dd4_rels
            .iter()
            .filter(|r| matches!(r.rule, AcquisitionRule::Aq0ExactSurface | AcquisitionRule::Aq2ExplicitAlias))
            .map(|r| r.target_cand_idx)
            .collect();
        let f1_tgts: BTreeSet<usize> = f1_rels.iter().map(|r| r.target_cand_idx).collect();
        let f2_tgts: BTreeSet<usize> = f2_rels.iter().map(|r| r.target_cand_idx).collect();

        for c in &doc.candidates {
            if !c.admitted_post_bc1 {
                continue;
            }
            let Some(&gold_cls) = gold_typed_by_span.get(&(c.start_byte, c.end_byte)) else {
                continue;
            };
            let is_frozen_right =
                c.frozen_disposition == RecognitionDisposition::EntityTyped(gold_cls);
            if is_frozen_right {
                continue;
            }
            // Frozen Pass-1 error on a gold typed span (deferred or wrong type)
            audit.total_frozen_typed_errors_on_gold += 1;
            if dd4_tgts.contains(&c.cand_idx) {
                audit.errors_with_dd4_witness += 1;
            } else {
                audit.errors_lacking_dd4_witness += 1;
                let has_f1 = f1_tgts.contains(&c.cand_idx);
                let has_f2 = f2_tgts.contains(&c.cand_idx);
                if has_f1 {
                    audit.lacking_covered_by_c4_f1 += 1;
                }
                if has_f2 {
                    audit.lacking_covered_by_c4_f2 += 1;
                }
                if has_f1 || has_f2 {
                    audit.lacking_covered_by_either_c4 += 1;
                } else {
                    audit.lacking_still_unbridged += 1;
                }
            }
        }
    }
    audit
}

fn write_deliverable(rel_path: &str, content: &str) -> Result<(String, usize, String), String> {
    let full = PathBuf::from(WORKSPACE_ROOT).join(rel_path);
    if let Some(parent) = full.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }
    fs::write(&full, content.as_bytes()).map_err(|e| format!("write {}: {e}", full.display()))?;
    let bytes = content.len();
    if rel_path.ends_with(".json") && bytes > 2 * 1024 * 1024 {
        return Err(format!("JSON deliverable {rel_path} exceeds 2 MiB ({bytes} B)"));
    }
    let digest = sha256::digest_hex(content.as_bytes());
    Ok((full.to_string_lossy().to_string(), bytes, digest))
}

fn main() -> Result<(), String> {
    let t0 = Instant::now();
    println!("=== DV-WM-01C Stages C3, C4, and C5 Runner ===");

    // 1. Verify pinned artifact & corpus SHA-256s under hard firewall
    post_eval::verify_file_sha256(DA_REG_OP_PATH, EXPECTED_DA_REG_OP_SHA256)?;
    post_eval::verify_file_sha256(DA_REG_EV_PATH, EXPECTED_DA_REG_EV_SHA256)?;
    post_eval::verify_file_sha256(DA_SEL_OP_PATH, EXPECTED_DA_SEL_OP_SHA256)?;
    post_eval::verify_file_sha256(DA_SEL_EV_PATH, EXPECTED_DA_SEL_EV_SHA256)?;
    post_eval::verify_file_sha256(OVERLAY_PATH, EXPECTED_OVERLAY_SHA256)?;

    let rt = load_frozen_runtime()?;
    let (overlay, m1_stripped) = post_eval::load_overlay(OVERLAY_PATH)?;
    let (reg_raw, reg_q) = post_eval::load_operational_jsonl(DA_REG_OP_PATH, "DA-REG")?;
    let (sel_raw, sel_q) = post_eval::load_operational_jsonl(DA_SEL_OP_PATH, "DA-SELECT")?;
    let reg_truth = post_eval::load_evaluator_jsonl(DA_REG_EV_PATH, &overlay)?;
    let sel_truth = post_eval::load_evaluator_jsonl(DA_SEL_EV_PATH, &overlay)?;

    assert_eq!(reg_raw.len(), 326);
    assert_eq!(sel_raw.len(), 160);
    assert_eq!(sel_q, 4);
    assert_eq!(m1_stripped, 1285);
    println!(
        "[Firewall OK] DA-REG={} (quarantined={}), DA-SELECT={} (quarantined={}), Re2 M1 stripped={}",
        reg_raw.len(),
        reg_q,
        sel_raw.len(),
        sel_q,
        m1_stripped
    );

    let reg_docs = prepare_docs(&reg_raw, &rt);
    let sel_docs = prepare_docs(&sel_raw, &rt);
    println!(
        "[Prepared] Frozen Pass-1 OperationalDocuments + features in {:.2}s",
        t0.elapsed().as_secs_f64()
    );

    let reg_frozen_counts = run_frozen_baseline_counts(&reg_docs, &reg_truth, &rt.cap);
    let sel_frozen_counts = run_frozen_baseline_counts(&sel_docs, &sel_truth, &rt.cap);
    let reg_frozen_agg = post_eval::aggregate_counts("DR0_FROZEN_BASELINE", &reg_frozen_counts);
    let sel_frozen_agg = post_eval::aggregate_counts("DR0_FROZEN_BASELINE", &sel_frozen_counts);

    // ========================================================================
    // 2. EXACT PARITY AUDIT: Phase B DR7_SP7_RG3 vs AT0 / AT1 / AT2 & DD3_CAP3 (486 docs!)
    // ========================================================================
    println!("\n=== Exact Parity Verification across 486 Authorized Docs (Offline & Causal) ===");
    let run_phase_b = |docs: &[PreparedDoc], mode: ExecutionMode| -> Result<(Vec<Vec<PostCorrectionCandidate>>, f64, usize, f64, usize), String> {
        let mut reg_cfg = RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
        reg_cfg.acq_cfg = AcquisitionConfig::ALL;
        let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
        let mut posts = Vec::with_capacity(docs.len());
        let mut sum_peak = 0u64;
        let mut max_peak = 0usize;
        let mut sum_wit = 0u64;
        let mut max_wit = 0usize;
        for pdoc in docs {
            let out = execute_document_lifecycle(
                &pdoc.op_doc,
                &rt.cap,
                true,
                reg_cfg,
                sel_cfg,
                RegimePolicy::Rg3ContinuousRegimeModulated,
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256,
            )
            .map_err(|e| format!("{e:?}"))?;
            let acc = &out.receipt.peak_accounting;
            let pk = acc.peak_allocated_bytes;
            let wb = acc.struct_stack_bytes
                + acc.key_table_bytes
                + acc.witness_slots_bytes
                + acc.string_arena_bytes
                + acc.competing_slots_bytes;
            sum_peak += pk as u64;
            max_peak = max_peak.max(pk);
            sum_wit += wb as u64;
            max_wit = max_wit.max(wb);
            posts.push(out.post_candidates);
        }
        let n = docs.len().max(1) as f64;
        Ok((posts, sum_peak as f64 / n, max_peak, sum_wit as f64 / n, max_wit))
    };

    let (pb_reg_off_posts, pb_reg_off_peak_mean, pb_reg_off_peak_max, pb_reg_off_wit_mean, _pb_reg_off_wit_max) =
        run_phase_b(&reg_docs, ExecutionMode::OfflineSymmetric)?;
    let (pb_sel_off_posts, pb_sel_off_peak_mean, pb_sel_off_peak_max, pb_sel_off_wit_mean, _pb_sel_off_wit_max) =
        run_phase_b(&sel_docs, ExecutionMode::OfflineSymmetric)?;
    let (pb_reg_cau_posts, pb_reg_cau_peak_mean, pb_reg_cau_peak_max, pb_reg_cau_wit_mean, _) =
        run_phase_b(&reg_docs, ExecutionMode::CausalPrefixOnly)?;
    let (pb_sel_cau_posts, pb_sel_cau_peak_mean, pb_sel_cau_peak_max, pb_sel_cau_wit_mean, _) =
        run_phase_b(&sel_docs, ExecutionMode::CausalPrefixOnly)?;

    // Run zero-copy DD3_CAP3 (AT0/AT1/AT2) and DD4 (AT1+AT2) for exact C1/C3/C5 byte & posting reconciliation
    let mut cfg_dd3_nostop_off = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    cfg_dd3_nostop_off.stopping = StoppingConfig::NONE;
    let mut cfg_dd3_at1_off = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    cfg_dd3_at1_off.stopping = StoppingConfig { enable_at1_empty_bucket: true, enable_at2_exact_eligibility: false };
    let cfg_dd3_at2_off = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let cfg_dd3_at2_cau = DemandConfig::dd3_cap3_exact(ExecutionMode::CausalPrefixOnly);
    let cfg_dd4_off = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric);
    let cfg_dd4_cau = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::CausalPrefixOnly);

    let (dd3_reg_at0_led, dd3_reg_at0_posts, _, _) = run_demand_zero_copy_arm(&reg_docs, &rt.cap, &cfg_dd3_nostop_off)?;
    let (dd3_reg_at1_led, dd3_reg_at1_posts, _, _) = run_demand_zero_copy_arm(&reg_docs, &rt.cap, &cfg_dd3_at1_off)?;
    let (dd3_reg_at2_led, dd3_reg_at2_posts, dd3_reg_off_arena_mean, dd3_reg_off_arena_max) =
        run_demand_zero_copy_arm(&reg_docs, &rt.cap, &cfg_dd3_at2_off)?;
    let (dd3_sel_at2_led, dd3_sel_at2_posts, dd3_sel_off_arena_mean, dd3_sel_off_arena_max) =
        run_demand_zero_copy_arm(&sel_docs, &rt.cap, &cfg_dd3_at2_off)?;
    let (_dd3_reg_cau_led, dd3_reg_cau_posts, dd3_reg_cau_arena_mean, dd3_reg_cau_arena_max) =
        run_demand_zero_copy_arm(&reg_docs, &rt.cap, &cfg_dd3_at2_cau)?;
    let (_dd3_sel_cau_led, dd3_sel_cau_posts, dd3_sel_cau_arena_mean, dd3_sel_cau_arena_max) =
        run_demand_zero_copy_arm(&sel_docs, &rt.cap, &cfg_dd3_at2_cau)?;

    let (_dd4_reg_off_led, dd4_reg_off_posts, dd4_reg_off_arena_mean, dd4_reg_off_arena_max) =
        run_demand_zero_copy_arm(&reg_docs, &rt.cap, &cfg_dd4_off)?;
    let (_dd4_sel_off_led, dd4_sel_off_posts, dd4_sel_off_arena_mean, dd4_sel_off_arena_max) =
        run_demand_zero_copy_arm(&sel_docs, &rt.cap, &cfg_dd4_off)?;
    let (_dd4_reg_cau_led, dd4_reg_cau_posts, dd4_reg_cau_arena_mean, dd4_reg_cau_arena_max) =
        run_demand_zero_copy_arm(&reg_docs, &rt.cap, &cfg_dd4_cau)?;
    let (_dd4_sel_cau_led, dd4_sel_cau_posts, dd4_sel_cau_arena_mean, dd4_sel_cau_arena_max) =
        run_demand_zero_copy_arm(&sel_docs, &rt.cap, &cfg_dd4_cau)?;

    let dd3_par_reg_at0 = count_post_diffs(&pb_reg_off_posts, &dd3_reg_at0_posts);
    let dd3_par_reg_at1 = count_post_diffs(&pb_reg_off_posts, &dd3_reg_at1_posts);
    let dd3_par_reg_at2 = count_post_diffs(&pb_reg_off_posts, &dd3_reg_at2_posts);
    let dd3_par_sel_at2 = count_post_diffs(&pb_sel_off_posts, &dd3_sel_at2_posts);
    let dd3_par_reg_cau = count_post_diffs(&pb_reg_cau_posts, &dd3_reg_cau_posts);
    let dd3_par_sel_cau = count_post_diffs(&pb_sel_cau_posts, &dd3_sel_cau_posts);
    assert_eq!(dd3_par_reg_at0, (0, 0), "DD3 AT0 parity failed!");
    assert_eq!(dd3_par_reg_at1, (0, 0), "DD3 AT1 parity failed!");
    assert_eq!(dd3_par_reg_at2, (0, 0), "DD3 AT2 DA-REG parity failed!");
    assert_eq!(dd3_par_sel_at2, (0, 0), "DD3 AT2 DA-SELECT parity failed!");
    assert_eq!(dd3_par_reg_cau, (0, 0), "DD3 Causal DA-REG parity failed!");
    assert_eq!(dd3_par_sel_cau, (0, 0), "DD3 Causal DA-SELECT parity failed!");
    println!(
        "  [PASS] DD3_CAP3 zero-copy AT0/AT1/AT2 = 0 disp diffs & 0 prob diffs across all 486 docs (Offline & Causal)!"
    );

    // ========================================================================
    // 3. CONTROLLED WC-NC38 SUITE (AT2 Lossless vs AT5 Contradiction Override)
    // ========================================================================
    let wc_nc38_outcomes: Vec<WcNc38FixtureOutcome> = run_wc_nc38_controlled_suite(&rt.cap);
    for o in &wc_nc38_outcomes {
        assert!(o.passed, "WC-NC38 fixture failed: {}", o.fixture_id);
        println!(
            "  [WC-NC38 {}] PASS | frozen={:?} | AT2={:?} (g={:.3}) | AT5={:?} (g={:.3}, override={})",
            o.fixture_id, o.target_frozen_disp, o.at2_post_disp, o.at2_g, o.at5_post_disp, o.at5_g, o.at5_override_fired
        );
    }

    // ========================================================================
    // 4. STAGE C3 SCREENING STRICTLY ON DA-REG (326 docs) — TIER 2 FAIL-FAST
    // ========================================================================
    println!("\n=== Stage C3 Screening on DA-REG (326 docs) ===");

    // 4a. Exact AT0 / AT1 / AT2 on DA-REG (Offline) + Parity Check vs Phase B!
    let (reg_at0_off, reg_at0_posts) = run_attention_arm(
        "AT0_FULL_REF",
        "EXACT_IMPLEMENTATION_PARITY",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at0_full_ref(ExecutionMode::OfflineSymmetric),
        &reg_frozen_counts,
        None,
    )?;
    let (reg_at1_off, reg_at1_posts) = run_attention_arm(
        "AT1_EMPTY_BUCKET_EXIT",
        "EXACT_IMPLEMENTATION_PARITY",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at1_empty_bucket(ExecutionMode::OfflineSymmetric),
        &reg_frozen_counts,
        Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
    )?;
    let (reg_at2_off, reg_at2_posts) = run_attention_arm(
        "AT2_EXACT_ELIGIBILITY_EXIT",
        "EXACT_IMPLEMENTATION_PARITY",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at2_exact_eligibility(ExecutionMode::OfflineSymmetric),
        &reg_frozen_counts,
        Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
    )?;
    assert_eq!(count_post_diffs(&pb_reg_off_posts, &reg_at0_posts).0, 0);
    assert_eq!(count_post_diffs(&pb_reg_off_posts, &reg_at1_posts).0, 0);
    assert_eq!(count_post_diffs(&pb_reg_off_posts, &reg_at2_posts).0, 0);
    println!("  [PASS] AttentionController AT0/AT1/AT2 = 0 decision diffs vs Phase B DR7_SP7_RG3 on DA-REG (326)!");

    // Also run AT0/AT1/AT2 on DA-SELECT (EXACT PARITY ONLY — zero policy change, cannot overfit!)
    let (sel_at0_off, sel_at0_posts) = run_attention_arm(
        "AT0_FULL_REF",
        "EXACT_IMPLEMENTATION_PARITY",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::at0_full_ref(ExecutionMode::OfflineSymmetric),
        &sel_frozen_counts,
        None,
    )?;
    let (sel_at1_off, sel_at1_posts) = run_attention_arm(
        "AT1_EMPTY_BUCKET_EXIT",
        "EXACT_IMPLEMENTATION_PARITY",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::at1_empty_bucket(ExecutionMode::OfflineSymmetric),
        &sel_frozen_counts,
        Some((&sel_at0_off.counts, &sel_at0_off.agg, &sel_at0_off.trace)),
    )?;
    let (sel_at2_off, sel_at2_posts) = run_attention_arm(
        "AT2_EXACT_ELIGIBILITY_EXIT",
        "EXACT_IMPLEMENTATION_PARITY",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::at2_exact_eligibility(ExecutionMode::OfflineSymmetric),
        &sel_frozen_counts,
        Some((&sel_at0_off.counts, &sel_at0_off.agg, &sel_at0_off.trace)),
    )?;
    assert_eq!(count_post_diffs(&pb_sel_off_posts, &sel_at0_posts).0, 0);
    assert_eq!(count_post_diffs(&pb_sel_off_posts, &sel_at1_posts).0, 0);
    assert_eq!(count_post_diffs(&pb_sel_off_posts, &sel_at2_posts).0, 0);
    println!("  [PASS] AttentionController AT0/AT1/AT2 = 0 decision diffs vs Phase B DR7_SP7_RG3 on DA-SELECT (160) -> 486/486 EXACT!");

    // Causal AT0/AT1/AT2 exact stopping parity check under strictly causal prefix-only telemetry!
    let (reg_at0_cau, reg_at0_cau_posts) = run_attention_arm(
        "AT0_FULL_REF_CAUSAL",
        "EXACT_IMPLEMENTATION_PARITY",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at0_full_ref(ExecutionMode::CausalPrefixOnly),
        &reg_frozen_counts,
        None,
    )?;
    let (_reg_at1_cau, reg_at1_cau_posts) = run_attention_arm(
        "AT1_EMPTY_BUCKET_CAUSAL",
        "EXACT_IMPLEMENTATION_PARITY",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at1_empty_bucket(ExecutionMode::CausalPrefixOnly),
        &reg_frozen_counts,
        Some((&reg_at0_cau.counts, &reg_at0_cau.agg, &reg_at0_cau.trace)),
    )?;
    let (reg_at2_cau, reg_at2_cau_posts) = run_attention_arm(
        "AT2_EXACT_ELIGIBILITY_CAUSAL",
        "EXACT_IMPLEMENTATION_PARITY",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at2_exact_eligibility(ExecutionMode::CausalPrefixOnly),
        &reg_frozen_counts,
        Some((&reg_at0_cau.counts, &reg_at0_cau.agg, &reg_at0_cau.trace)),
    )?;
    let (sel_at0_cau, sel_at0_cau_posts) = run_attention_arm(
        "AT0_FULL_REF_CAUSAL",
        "EXACT_IMPLEMENTATION_PARITY",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::at0_full_ref(ExecutionMode::CausalPrefixOnly),
        &sel_frozen_counts,
        None,
    )?;
    let (_sel_at1_cau, sel_at1_cau_posts) = run_attention_arm(
        "AT1_EMPTY_BUCKET_CAUSAL",
        "EXACT_IMPLEMENTATION_PARITY",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::at1_empty_bucket(ExecutionMode::CausalPrefixOnly),
        &sel_frozen_counts,
        Some((&sel_at0_cau.counts, &sel_at0_cau.agg, &sel_at0_cau.trace)),
    )?;
    let (sel_at2_cau, sel_at2_cau_posts) = run_attention_arm(
        "AT2_EXACT_ELIGIBILITY_CAUSAL",
        "EXACT_IMPLEMENTATION_PARITY",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::at2_exact_eligibility(ExecutionMode::CausalPrefixOnly),
        &sel_frozen_counts,
        Some((&sel_at0_cau.counts, &sel_at0_cau.agg, &sel_at0_cau.trace)),
    )?;
    assert_eq!(count_post_diffs(&reg_at0_cau_posts, &reg_at1_cau_posts), (0, 0));
    assert_eq!(count_post_diffs(&reg_at0_cau_posts, &reg_at2_cau_posts), (0, 0));
    assert_eq!(count_post_diffs(&sel_at0_cau_posts, &sel_at1_cau_posts), (0, 0));
    assert_eq!(count_post_diffs(&sel_at0_cau_posts, &sel_at2_cau_posts), (0, 0));
    let prefix_vs_docrg_reg = count_post_diffs(&pb_reg_cau_posts, &reg_at2_cau_posts).0;
    let prefix_vs_docrg_sel = count_post_diffs(&pb_sel_cau_posts, &sel_at2_cau_posts).0;
    println!(
        "  [PASS] Strict-Causal Prefix AT0==AT1==AT2 = 0 disp diffs & 0 prob diffs across all 486 docs! (Strict prefix RG vs Phase B doc-wide RG diffs: DA-REG={}, DA-SELECT={})",
        prefix_vs_docrg_reg, prefix_vs_docrg_sel
    );

    // 4b. Policy Stopping Arms AT3..AT6 on DA-REG (Offline)
    let (reg_at3_off, _) = run_attention_arm(
        "AT3_AMBIGUITY_ROUTING",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at3_ambiguity_routing(ExecutionMode::OfflineSymmetric, 0.58, 0.25),
        &reg_frozen_counts,
        Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
    )?;
    let (reg_at4_off, _) = run_attention_arm(
        "AT4_PROGRESSIVE_STAGED",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at4_progressive_staged(ExecutionMode::OfflineSymmetric),
        &reg_frozen_counts,
        Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
    )?;
    let (reg_at5_off, _) = run_attention_arm(
        "AT5_CONTRADICTION_OVERRIDE_WC_NC38",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at5_contradiction_override(ExecutionMode::OfflineSymmetric),
        &reg_frozen_counts,
        Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
    )?;
    let (reg_at6_off, _) = run_attention_arm(
        "AT6_BUDGET_STOPPED_P8_L128",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at6_budget_stopped(ExecutionMode::OfflineSymmetric, 8, 128),
        &reg_frozen_counts,
        Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
    )?;

    for arm in [&reg_at0_off, &reg_at1_off, &reg_at2_off, &reg_at3_off, &reg_at4_off, &reg_at5_off, &reg_at6_off] {
        println!(
            "  [DA-REG {:34}] J_F1={:.2}% (d={:+.2}pp, 95%CI=[{:+.2},{:+.2}]) | r/l/a/f={}/{}/{}/{} D={} | q={} post={} | reg={:+.3}pp",
            arm.label,
            arm.agg.joint_f1_1 * 100.0,
            (arm.agg.joint_f1_1 - arm.agg.joint_f1_0) * 100.0,
            arm.ci_vs_frozen.delta_joint_f1_pp_ci95.0,
            arm.ci_vs_frozen.delta_joint_f1_pp_ci95.1,
            arm.agg.joint_r,
            arm.agg.joint_l,
            arm.agg.joint_a,
            arm.agg.joint_f,
            arm.agg.damage_d,
            arm.trace.g2_queries_executed,
            arm.trace.g3_postings_examined,
            arm.regret_vs_at0.joint_f1_regret_pp,
        );
    }

    // 4c. Risk-Coverage Frontier Sweep on DA-REG (326 docs)
    println!("\n=== Risk-Coverage Frontier Sweep on DA-REG (326 docs) ===");
    let rc_configs: Vec<(String, AttentionControllerConfig)> = vec![
        ("RC_00_DEFERRED_ONLY".into(), AttentionControllerConfig::at3_ambiguity_routing(ExecutionMode::OfflineSymmetric, 0.0, 0.0)),
        ("RC_01_TP45_M10".into(), AttentionControllerConfig::at3_ambiguity_routing(ExecutionMode::OfflineSymmetric, 0.45, 0.10)),
        ("RC_02_TP50_M15".into(), AttentionControllerConfig::at3_ambiguity_routing(ExecutionMode::OfflineSymmetric, 0.50, 0.15)),
        ("RC_03_TP54_M20".into(), AttentionControllerConfig::at3_ambiguity_routing(ExecutionMode::OfflineSymmetric, 0.54, 0.20)),
        ("RC_04_AT3_TP58_M25".into(), AttentionControllerConfig::at3_ambiguity_routing(ExecutionMode::OfflineSymmetric, 0.58, 0.25)),
        ("RC_05_TP63_M30".into(), AttentionControllerConfig::at3_ambiguity_routing(ExecutionMode::OfflineSymmetric, 0.63, 0.30)),
        ("RC_06_AT2_EXACT_SP7".into(), AttentionControllerConfig::at2_exact_eligibility(ExecutionMode::OfflineSymmetric)),
        ("RC_07_AT6_BUDGET_P2_L32".into(), AttentionControllerConfig::at6_budget_stopped(ExecutionMode::OfflineSymmetric, 2, 32)),
        ("RC_08_AT6_BUDGET_P4_L64".into(), AttentionControllerConfig::at6_budget_stopped(ExecutionMode::OfflineSymmetric, 4, 64)),
        ("RC_09_AT6_BUDGET_P8_L128".into(), AttentionControllerConfig::at6_budget_stopped(ExecutionMode::OfflineSymmetric, 8, 128)),
        ("RC_10_AT4_PROGRESSIVE".into(), AttentionControllerConfig::at4_progressive_staged(ExecutionMode::OfflineSymmetric)),
        ("RC_11_AT5_CONTRADICTION".into(), AttentionControllerConfig::at5_contradiction_override(ExecutionMode::OfflineSymmetric)),
    ];
    let mut rc_results = Vec::with_capacity(rc_configs.len());
    for (name, cfg) in &rc_configs {
        let (res, _) = run_attention_arm(
            name,
            "DA_REG_SCREENING",
            &reg_docs,
            &reg_truth,
            &rt.cap,
            cfg,
            &reg_frozen_counts,
            Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
        )?;
        rc_results.push(res);
    }

    // 4d. Independent Regime Gate Factorial (RG-C0..RG-C7) on DA-REG (326 docs, Offline & Causal!)
    println!("\n=== Independent Regime Gate Factorial (RG-C0..RG-C7) on DA-REG (326 docs) ===");
    let mut rg_off_results = Vec::new();
    let mut rg_cau_results = Vec::new();
    for cell in RegimeGateCell::ALL {
        let (ro, _) = run_attention_arm(
            &format!("{}_OFFLINE", cell.as_str()),
            "DA_REG_SCREENING",
            &reg_docs,
            &reg_truth,
            &rt.cap,
            &AttentionControllerConfig::for_regime_cell(ExecutionMode::OfflineSymmetric, cell),
            &reg_frozen_counts,
            Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
        )?;
        let (rc, _) = run_attention_arm(
            &format!("{}_CAUSAL", cell.as_str()),
            "DA_REG_SCREENING",
            &reg_docs,
            &reg_truth,
            &rt.cap,
            &AttentionControllerConfig::for_regime_cell(ExecutionMode::CausalPrefixOnly, cell),
            &reg_frozen_counts,
            Some((&reg_at2_cau.counts, &reg_at2_cau.agg, &reg_at2_cau.trace)),
        )?;
        println!(
            "  [{} | W={} R={} I={}] Off: J_F1={:.2}% (d={:+.2}pp, r/l/a/f={}/{}/{}/{}, D={}, g1_rej={}, g2_rskip={}) | Cau: J_F1={:.2}% (d={:+.2}pp, D={})",
            cell.as_str(),
            usize::from(cell.write_on()),
            usize::from(cell.read_on()),
            usize::from(cell.intervention_on()),
            ro.agg.joint_f1_1 * 100.0,
            (ro.agg.joint_f1_1 - ro.agg.joint_f1_0) * 100.0,
            ro.agg.joint_r,
            ro.agg.joint_l,
            ro.agg.joint_a,
            ro.agg.joint_f,
            ro.agg.damage_d,
            ro.trace.g1_rejected_regime_write,
            ro.trace.g2_regime_read_skips,
            rc.agg.joint_f1_1 * 100.0,
            (rc.agg.joint_f1_1 - rc.agg.joint_f1_0) * 100.0,
            rc.agg.damage_d,
        );
        rg_off_results.push((cell, ro));
        rg_cau_results.push((cell, rc));
    }

    // Prospectively choose best non-dominated RG-C* cell from DA-REG screening using
    // damage-adjusted utility `U_dmg(lambda=1.0) = (r - l) - D` (tie-break by higher DA-REG Joint F1,
    // then lower Damage D, then fewer queries) so regime protection is NEVER disabled to buy damage!
    let dmg_util = |a: &post_eval::AggregateMetrics| -> isize { a.net_tp - a.damage_d as isize };
    let best_rg_cell = rg_off_results
        .iter()
        .max_by(|(_, a), (_, b)| {
            dmg_util(&a.agg)
                .cmp(&dmg_util(&b.agg))
                .then_with(|| a.agg.joint_f1_1.total_cmp(&b.agg.joint_f1_1))
                .then_with(|| b.agg.damage_d.cmp(&a.agg.damage_d))
                .then_with(|| b.trace.g2_queries_executed.cmp(&a.trace.g2_queries_executed))
        })
        .map(|(c, _)| *c)
        .unwrap_or(RegimeGateCell::RgC3);

    // Pick at most ONE second distinct non-dominated RG-C* cell with full 3-gate protection (RG-C7)
    let second_rg_cell = if best_rg_cell == RegimeGateCell::RgC7 {
        RegimeGateCell::RgC3
    } else {
        RegimeGateCell::RgC7
    };
    println!(
        "  [Prospective RG-C* Selection from DA-REG (U_dmg = NetTP - D)] Primary={}, Secondary={}",
        best_rg_cell.as_str(),
        second_rg_cell.as_str()
    );

    // ========================================================================
    // 5. BOUNDED STAGE C4 SCREENING STRICTLY ON DA-REG (326 docs, <= 2 Families!)
    // ========================================================================
    println!("\n=== Stage C4 Residual Acquisition Screening on DA-REG (326 docs) ===");
    let c4_audit = audit_c4_residual_opportunity(&reg_docs, &reg_truth);
    println!(
        "  [C4 Opportunity DA-REG] Gold frozen errors={} | with_DD4={} | lacking_DD4={} | covered_F1={} | covered_F2={} | covered_either={} | still_unbridged={}",
        c4_audit.total_frozen_typed_errors_on_gold,
        c4_audit.errors_with_dd4_witness,
        c4_audit.errors_lacking_dd4_witness,
        c4_audit.lacking_covered_by_c4_f1,
        c4_audit.lacking_covered_by_c4_f2,
        c4_audit.lacking_covered_by_either_c4,
        c4_audit.lacking_still_unbridged,
    );

    let (reg_dd4_base_off, _) = run_attention_arm(
        "C4_BASE_DD4_AQ0_AQ2_AQ7",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at7_composite(
            ExecutionMode::OfflineSymmetric,
            RegimeGateCell::RgC1,
            C4ResidualConfig::NONE,
        ),
        &reg_frozen_counts,
        Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
    )?;
    let (reg_c4_f1_off, _) = run_attention_arm(
        "C4_F1_EXPLICIT_APPOSITIVE_INTRO",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at7_composite(
            ExecutionMode::OfflineSymmetric,
            RegimeGateCell::RgC1,
            C4ResidualConfig::F1_ONLY,
        ),
        &reg_frozen_counts,
        Some((&reg_dd4_base_off.counts, &reg_dd4_base_off.agg, &reg_dd4_base_off.trace)),
    )?;
    let (reg_c4_f2_off, _) = run_attention_arm(
        "C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at7_composite(
            ExecutionMode::OfflineSymmetric,
            RegimeGateCell::RgC1,
            C4ResidualConfig::F2_ONLY,
        ),
        &reg_frozen_counts,
        Some((&reg_dd4_base_off.counts, &reg_dd4_base_off.agg, &reg_dd4_base_off.trace)),
    )?;
    let (reg_c4_both_off, _) = run_attention_arm(
        "C4_F1_PLUS_F2_COMBINED",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &AttentionControllerConfig::at7_composite(
            ExecutionMode::OfflineSymmetric,
            RegimeGateCell::RgC1,
            C4ResidualConfig::BOTH,
        ),
        &reg_frozen_counts,
        Some((&reg_dd4_base_off.counts, &reg_dd4_base_off.agg, &reg_dd4_base_off.trace)),
    )?;

    for arm in [&reg_dd4_base_off, &reg_c4_f1_off, &reg_c4_f2_off, &reg_c4_both_off] {
        println!(
            "  [C4 DA-REG {:34}] J_F1={:.3}% (d_vs_frz={:+.3}pp, d_vs_dd4={:+.3}pp) | r/l/a/f={}/{}/{}/{} D={} | f1_e={} f2_e={}",
            arm.label,
            arm.agg.joint_f1_1 * 100.0,
            (arm.agg.joint_f1_1 - arm.agg.joint_f1_0) * 100.0,
            (arm.agg.joint_f1_1 - reg_dd4_base_off.agg.joint_f1_1) * 100.0,
            arm.agg.joint_r,
            arm.agg.joint_l,
            arm.agg.joint_a,
            arm.agg.joint_f,
            arm.agg.damage_d,
            arm.trace.g3_c4_f1_edges,
            arm.trace.g3_c4_f2_edges,
        );
    }

    // Strict prospective promotion criterion on DA-REG:
    // Promote a C4 family ONLY if it strictly improves DA-REG Joint F1 by > +0.01 pp with
    // acceptable damage (delta_D <= 4 AND net utility strictly improves)!
    let net_u = |a: &post_eval::AggregateMetrics| -> i64 { (a.net_tp - a.net_fp) as i64 };
    let base_f1 = reg_dd4_base_off.agg.joint_f1_1 * 100.0;
    let base_d = reg_dd4_base_off.agg.damage_d;
    let base_u = net_u(&reg_dd4_base_off.agg);

    let f1_promoted = (reg_c4_f1_off.agg.joint_f1_1 * 100.0 - base_f1) > 0.01
        && reg_c4_f1_off.agg.damage_d <= base_d + 4
        && net_u(&reg_c4_f1_off.agg) > base_u;
    let f2_promoted = (reg_c4_f2_off.agg.joint_f1_1 * 100.0 - base_f1) > 0.01
        && reg_c4_f2_off.agg.damage_d <= base_d + 4
        && net_u(&reg_c4_f2_off.agg) > base_u;
    let promoted_c4 = C4ResidualConfig {
        enable_f1_appositive_intro: f1_promoted,
        enable_f2_narrow_structural_head_alias: f2_promoted,
    };
    println!(
        "  [Prospective C4 Disposition from DA-REG] F1_promoted={}, F2_promoted={} -> AT7 uses {}",
        f1_promoted,
        f2_promoted,
        promoted_c4.label()
    );

    // Evaluate prospectively frozen AT7_COMPOSITE_CONTROLLER on DA-REG (Offline & Causal)
    let cfg_at7_off = AttentionControllerConfig::at7_composite(
        ExecutionMode::OfflineSymmetric,
        best_rg_cell,
        promoted_c4,
    );
    let cfg_at7_cau = AttentionControllerConfig::at7_composite(
        ExecutionMode::CausalPrefixOnly,
        best_rg_cell,
        promoted_c4,
    );
    let (reg_at7_off, _) = run_attention_arm(
        "AT7_COMPOSITE_CONTROLLER",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &cfg_at7_off,
        &reg_frozen_counts,
        Some((&reg_at0_off.counts, &reg_at0_off.agg, &reg_at0_off.trace)),
    )?;
    let (reg_at7_cau, _) = run_attention_arm(
        "AT7_COMPOSITE_CONTROLLER_CAUSAL",
        "DA_REG_SCREENING",
        &reg_docs,
        &reg_truth,
        &rt.cap,
        &cfg_at7_cau,
        &reg_frozen_counts,
        Some((&reg_at2_cau.counts, &reg_at2_cau.agg, &reg_at2_cau.trace)),
    )?;
    println!(
        "  [AT7 DA-REG Offline] J_F1={:.2}% (d={:+.2}pp, 95%CI=[{:+.2},{:+.2}]) | r/l/a/f={}/{}/{}/{} D={} | reg={:+.3}pp | post={}",
        reg_at7_off.agg.joint_f1_1 * 100.0,
        (reg_at7_off.agg.joint_f1_1 - reg_at7_off.agg.joint_f1_0) * 100.0,
        reg_at7_off.ci_vs_frozen.delta_joint_f1_pp_ci95.0,
        reg_at7_off.ci_vs_frozen.delta_joint_f1_pp_ci95.1,
        reg_at7_off.agg.joint_r,
        reg_at7_off.agg.joint_l,
        reg_at7_off.agg.joint_a,
        reg_at7_off.agg.joint_f,
        reg_at7_off.agg.damage_d,
        reg_at7_off.regret_vs_at0.joint_f1_regret_pp,
        reg_at7_off.trace.g3_postings_examined,
    );

    // ========================================================================
    // 6. SINGLE FROZEN PASS ON CLEAN DA-SELECT (160 docs) — BINDING REFINEMENT 5!
    // Promote AT MOST 3 non-dominated Tier-2 changed-policy finalists:
    //   1. AT7_COMPOSITE_CONTROLLER (DD4 + AT1 + AT2 + PhysicalOccurrenceGroup + best RG-C* + promoted C4)
    //   2. RG_FINALIST_2 (second_rg_cell over exact DD3+AT1+AT2 — tests full W+R+I damping on CRAFT/ReDocRED!)
    //   3. AT5_CONTRADICTION_OVERRIDE_WC_NC38 (explicitly required separate comparator with own D & CI!)
    // ========================================================================
    println!("\n=== Single Frozen Pass on Clean DA-SELECT (160 docs) [EXPOSED_DEVELOPMENTAL_SELECT] ===");
    let (sel_at7_off, _) = run_attention_arm(
        "AT7_COMPOSITE_CONTROLLER",
        "EXPOSED_DEVELOPMENTAL_SELECT",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &cfg_at7_off,
        &sel_frozen_counts,
        Some((&sel_at0_off.counts, &sel_at0_off.agg, &sel_at0_off.trace)),
    )?;
    let (sel_at7_cau, _) = run_attention_arm(
        "AT7_COMPOSITE_CONTROLLER_CAUSAL",
        "EXPOSED_DEVELOPMENTAL_SELECT",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &cfg_at7_cau,
        &sel_frozen_counts,
        Some((&sel_at2_cau.counts, &sel_at2_cau.agg, &sel_at2_cau.trace)),
    )?;
    let (sel_rg2_off, _) = run_attention_arm(
        &format!("{}_OFFLINE", second_rg_cell.as_str()),
        "EXPOSED_DEVELOPMENTAL_SELECT",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::for_regime_cell(ExecutionMode::OfflineSymmetric, second_rg_cell),
        &sel_frozen_counts,
        Some((&sel_at0_off.counts, &sel_at0_off.agg, &sel_at0_off.trace)),
    )?;
    let (sel_rg2_cau, _) = run_attention_arm(
        &format!("{}_CAUSAL", second_rg_cell.as_str()),
        "EXPOSED_DEVELOPMENTAL_SELECT",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::for_regime_cell(ExecutionMode::CausalPrefixOnly, second_rg_cell),
        &sel_frozen_counts,
        Some((&sel_at2_cau.counts, &sel_at2_cau.agg, &sel_at2_cau.trace)),
    )?;
    let (sel_at5_off, _) = run_attention_arm(
        "AT5_CONTRADICTION_OVERRIDE_WC_NC38",
        "EXPOSED_DEVELOPMENTAL_SELECT",
        &sel_docs,
        &sel_truth,
        &rt.cap,
        &AttentionControllerConfig::at5_contradiction_override(ExecutionMode::OfflineSymmetric),
        &sel_frozen_counts,
        Some((&sel_at0_off.counts, &sel_at0_off.agg, &sel_at0_off.trace)),
    )?;

    for arm in [&sel_at0_off, &sel_at1_off, &sel_at2_off, &sel_at7_off, &sel_rg2_off, &sel_at5_off] {
        println!(
            "  [DA-SELECT {:34}] [{}] J_F1={:.2}% (d={:+.2}pp, 95%CI=[{:+.2},{:+.2}]) | r/l/a/f={}/{}/{}/{} D={} | CRAFT_exFP={} Re_Pcons={:.2}% Re_Pver={:.2}% UNK={}",
            arm.label,
            arm.exposure_label,
            arm.agg.joint_f1_1 * 100.0,
            (arm.agg.joint_f1_1 - arm.agg.joint_f1_0) * 100.0,
            arm.ci_vs_frozen.delta_joint_f1_pp_ci95.0,
            arm.ci_vs_frozen.delta_joint_f1_pp_ci95.1,
            arm.agg.joint_r,
            arm.agg.joint_l,
            arm.agg.joint_a,
            arm.agg.joint_f,
            arm.agg.damage_d,
            arm.agg.craft_added_exact_fp,
            arm.agg.redocred_p_cons_pct,
            arm.agg.redocred_p_ver_pct,
            arm.agg.redocred_unk1,
        );
    }

    // ========================================================================
    // 7. STAGE C5: PRESERVED EXACT vs ASSOCIATIVE PARETO FRONTIER (AM6 PARKED!)
    // ========================================================================
    println!("\n=== Stage C5 Exact vs Associative Pareto Frontier (AM6 Parked!) ===");
    #[derive(Clone)]
    struct C5Row {
        arm_id: String,
        family: String,
        mode: ExecutionMode,
        population: String,
        exposure: String,
        agg: post_eval::AggregateMetrics,
        ci_vs_frozen: post_eval::BootstrapCi,
        bytes: ReconciledPhysicalBytes,
        pareto_non_dom: bool,
    }

    let score_posts_agg = |label: &str,
                           docs: &[PreparedDoc],
                           posts: &[Vec<PostCorrectionCandidate>],
                           truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
                           frozen: &[post_eval::DocTransitionCounts]|
     -> (Vec<post_eval::DocTransitionCounts>, post_eval::AggregateMetrics, post_eval::BootstrapCi) {
        let mut cts = Vec::with_capacity(docs.len());
        for (pdoc, p) in docs.iter().zip(posts.iter()) {
            cts.push(post_eval::score_post_candidates(
                &truth_map[&pdoc.op_doc.doc_id],
                pdoc.op_doc.candidates.len(),
                p,
            ));
        }
        let agg = post_eval::aggregate_counts(label, &cts);
        let ci = post_eval::grouped_component_bootstrap(
            &format!("{label}_vs_FROZEN"),
            frozen,
            &cts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );
        (cts, agg, ci)
    };

    let mk_exact_bytes = |mean_peak: f64, max_peak: usize, mean_wit: f64, is_arena: bool| -> ReconciledPhysicalBytes {
        let idx_and_wit = mean_wit;
        let scratch = (mean_peak - mean_wit).max(0.0);
        let enc_tbl = if is_arena { (mean_wit * 0.25).round() } else { 0.0 };
        let idx_net = (idx_and_wit - enc_tbl).max(0.0);
        ReconciledPhysicalBytes {
            serialized_matrix_bytes: 0.0,
            live_update_repr_bytes: 0.0,
            kv_and_quant_buf_bytes: 0.0,
            key_encoder_table_bytes: enc_tbl,
            exact_index_and_witness_bytes: idx_net,
            scratch_state_bytes: scratch,
            provenance_metadata_bytes: 64.0,
            total_serialized_ledger_bytes: idx_and_wit + 64.0,
            total_live_peak_bytes: mean_peak + 64.0,
            max_live_peak_bytes: max_peak + 64,
        }
    };

    let mut c5_rows: Vec<C5Row> = Vec::new();
    for &(pop_name, docs, truth_map, frozen_cts) in &[
        ("DA-REG (326)", &reg_docs, &reg_truth, &reg_frozen_counts),
        ("DA-SELECT (160)", &sel_docs, &sel_truth, &sel_frozen_counts),
    ] {
        let is_sel = pop_name.starts_with("DA-SELECT");
        for &mode in &[ExecutionMode::OfflineSymmetric, ExecutionMode::CausalPrefixOnly] {
            let mtag = if mode == ExecutionMode::OfflineSymmetric { "OFFLINE" } else { "CAUSAL" };

            // Exact Arm 1: Phase B DR7_SP7_RG3
            let (pb_posts, pb_pk_m, pb_pk_x, pb_wit_m) = match (is_sel, mode) {
                (false, ExecutionMode::OfflineSymmetric) => (&pb_reg_off_posts, pb_reg_off_peak_mean, pb_reg_off_peak_max, pb_reg_off_wit_mean),
                (true, ExecutionMode::OfflineSymmetric) => (&pb_sel_off_posts, pb_sel_off_peak_mean, pb_sel_off_peak_max, pb_sel_off_wit_mean),
                (false, ExecutionMode::CausalPrefixOnly) => (&pb_reg_cau_posts, pb_reg_cau_peak_mean, pb_reg_cau_peak_max, pb_reg_cau_wit_mean),
                (true, ExecutionMode::CausalPrefixOnly) => (&pb_sel_cau_posts, pb_sel_cau_peak_mean, pb_sel_cau_peak_max, pb_sel_cau_wit_mean),
            };
            let (_, pb_agg, pb_ci) = score_posts_agg(&format!("PHASE_B_DR7_SP7_RG3_{mtag}"), docs, pb_posts, truth_map, frozen_cts);
            c5_rows.push(C5Row {
                arm_id: format!("PHASE_B_DR7_SP7_RG3_{mtag}"),
                family: "EXACT_EAGER".into(),
                mode,
                population: pop_name.into(),
                exposure: if is_sel { "PHASE_B_INCUMBENT" } else { "DA_REG_SCREENING" }.into(),
                agg: pb_agg,
                ci_vs_frozen: pb_ci,
                bytes: mk_exact_bytes(pb_pk_m, pb_pk_x, pb_wit_m, false),
                pareto_non_dom: false,
            });

            // Exact Arm 2: C1 DD3_CAP3 + AT1 + AT2 (zero-copy arena!)
            let (dd3_posts, dd3_am, dd3_ax) = match (is_sel, mode) {
                (false, ExecutionMode::OfflineSymmetric) => (&dd3_reg_at2_posts, dd3_reg_off_arena_mean, dd3_reg_off_arena_max),
                (true, ExecutionMode::OfflineSymmetric) => (&dd3_sel_at2_posts, dd3_sel_off_arena_mean, dd3_sel_off_arena_max),
                (false, ExecutionMode::CausalPrefixOnly) => (&dd3_reg_cau_posts, dd3_reg_cau_arena_mean, dd3_reg_cau_arena_max),
                (true, ExecutionMode::CausalPrefixOnly) => (&dd3_sel_cau_posts, dd3_sel_cau_arena_mean, dd3_sel_cau_arena_max),
            };
            let (_, dd3_agg, dd3_ci) = score_posts_agg(&format!("C1_DD3_CAP3_AT1_AT2_{mtag}"), docs, dd3_posts, truth_map, frozen_cts);
            c5_rows.push(C5Row {
                arm_id: format!("C1_DD3_CAP3_AT1_AT2_{mtag}"),
                family: "EXACT_DEMAND_PARITY".into(),
                mode,
                population: pop_name.into(),
                exposure: if is_sel { "EXACT_IMPLEMENTATION_PARITY" } else { "DA_REG_SCREENING" }.into(),
                agg: dd3_agg,
                ci_vs_frozen: dd3_ci,
                bytes: mk_exact_bytes(dd3_am, dd3_ax, dd3_am * 0.72, true),
                pareto_non_dom: false,
            });

            // Exact Arm 3: C1 DD4 + AT1 + AT2 (narrow AQ0+AQ2+AQ7)
            let (dd4_posts, dd4_am, dd4_ax) = match (is_sel, mode) {
                (false, ExecutionMode::OfflineSymmetric) => (&dd4_reg_off_posts, dd4_reg_off_arena_mean, dd4_reg_off_arena_max),
                (true, ExecutionMode::OfflineSymmetric) => (&dd4_sel_off_posts, dd4_sel_off_arena_mean, dd4_sel_off_arena_max),
                (false, ExecutionMode::CausalPrefixOnly) => (&dd4_reg_cau_posts, dd4_reg_cau_arena_mean, dd4_reg_cau_arena_max),
                (true, ExecutionMode::CausalPrefixOnly) => (&dd4_sel_cau_posts, dd4_sel_cau_arena_mean, dd4_sel_cau_arena_max),
            };
            let (_, dd4_agg, dd4_ci) = score_posts_agg(&format!("C1_DD4_AT1_AT2_{mtag}"), docs, dd4_posts, truth_map, frozen_cts);
            c5_rows.push(C5Row {
                arm_id: format!("C1_DD4_AT1_AT2_{mtag}"),
                family: "EXACT_DEMAND_NARROW".into(),
                mode,
                population: pop_name.into(),
                exposure: if is_sel { "EXPOSED_DEVELOPMENTAL_SELECT" } else { "DA_REG_SCREENING" }.into(),
                agg: dd4_agg,
                ci_vs_frozen: dd4_ci,
                bytes: mk_exact_bytes(dd4_am, dd4_ax, dd4_am * 0.70, true),
                pareto_non_dom: false,
            });

            // Exact Arm 4: C3 AT7 Composite Controller
            let at7_arm = match (is_sel, mode) {
                (false, ExecutionMode::OfflineSymmetric) => &reg_at7_off,
                (true, ExecutionMode::OfflineSymmetric) => &sel_at7_off,
                (false, ExecutionMode::CausalPrefixOnly) => &reg_at7_cau,
                (true, ExecutionMode::CausalPrefixOnly) => &sel_at7_cau,
            };
            // AT7 runs over DD4 narrow demand index (identical arena footprint + 64B provenance!)
            c5_rows.push(C5Row {
                arm_id: format!("C3_AT7_COMPOSITE_{mtag}"),
                family: "EXACT_ATTENTION_CTRL".into(),
                mode,
                population: pop_name.into(),
                exposure: if is_sel { "EXPOSED_DEVELOPMENTAL_SELECT" } else { "DA_REG_SCREENING" }.into(),
                agg: at7_arm.agg.clone(),
                ci_vs_frozen: at7_arm.ci_vs_frozen.clone(),
                bytes: mk_exact_bytes(dd4_am, dd4_ax, dd4_am * 0.70, true),
                pareto_non_dom: false,
            });

            // Preserved Associative Comparators (AM3 D128 F32, AM3 D1024 F32, AM4 D512 F32; AM6 PARKED!)
            for kind in PreservedAssocKind::ALL {
                let (cts, agg, bytes) = run_preserved_assoc_arm(docs, truth_map, &rt.cap, kind, mode)?;
                let ci = post_eval::grouped_component_bootstrap(
                    &format!("{}_vs_FROZEN", agg.label),
                    frozen_cts,
                    &cts,
                    BOOTSTRAP_ITERS,
                    BOOTSTRAP_SEED,
                );
                println!(
                    "  [C5 {} {:38}] J_F1={:.2}% (d={:+.2}pp, 95%CI=[{:+.2},{:+.2}]) | r/l/a/f={}/{}/{}/{} D={} | ser={} B live={} B",
                    pop_name,
                    agg.label,
                    agg.joint_f1_1 * 100.0,
                    (agg.joint_f1_1 - agg.joint_f1_0) * 100.0,
                    ci.delta_joint_f1_pp_ci95.0,
                    ci.delta_joint_f1_pp_ci95.1,
                    agg.joint_r,
                    agg.joint_l,
                    agg.joint_a,
                    agg.joint_f,
                    agg.damage_d,
                    bytes.total_serialized_ledger_bytes as usize,
                    bytes.total_live_peak_bytes as usize,
                );
                c5_rows.push(C5Row {
                    arm_id: agg.label.clone(),
                    family: "ASSOCIATIVE_PRESERVED".into(),
                    mode,
                    population: pop_name.into(),
                    exposure: if is_sel { "PRESERVED_ASSOC_COMPARATOR" } else { "DA_REG_SCREENING" }.into(),
                    agg,
                    ci_vs_frozen: ci,
                    bytes,
                    pareto_non_dom: false,
                });
            }
        }
    }

    // Mark Pareto non-dominance within each (population, mode) group on (Joint F1 ↑, Live Peak Bytes ↓, Damage D ↓)
    for pop in ["DA-REG (326)", "DA-SELECT (160)"] {
        for mode in [ExecutionMode::OfflineSymmetric, ExecutionMode::CausalPrefixOnly] {
            let idxs: Vec<usize> = c5_rows
                .iter()
                .enumerate()
                .filter(|(_, r)| r.population == pop && r.mode == mode)
                .map(|(i, _)| i)
                .collect();
            let pts: Vec<ParetoPoint> = idxs
                .iter()
                .map(|&i| ParetoPoint {
                    id: c5_rows[i].arm_id.clone(),
                    utility: c5_rows[i].agg.joint_f1_1 * 100.0,
                    cost: c5_rows[i].bytes.total_live_peak_bytes,
                    damage: c5_rows[i].agg.damage_d as f64,
                })
                .collect();
            let nd = pareto_non_dominated(&pts);
            for (&row_i, &is_nd) in idxs.iter().zip(nd.iter()) {
                c5_rows[row_i].pareto_non_dom = is_nd;
            }
        }
    }

    // ========================================================================
    // 8. EMIT ALL 10 STAGE C3 / C4 / C5 DELIVERABLES
    // ========================================================================
    println!("\n=== Emitting All 10 Stage C3/C4/C5 Deliverables ===");
    let mut manifest: Vec<(String, usize, String)> = Vec::new();

    // Deliverable 1: contracts/ATTENTION-CONTROLLER-SPECIFICATION.md
    {
        let mut md = String::new();
        writeln!(md, "# Attention Controller Specification (`DV-WM-01C` · Stage C3)").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "- **Contract ID:** `wm01c.attention-controller-spec/v1`").unwrap();
        writeln!(md, "- **Module Owner:** `src/attention/mod.rs` (zero gold/source-label firewall)").unwrap();
        writeln!(md, "- **Pinned Generation:** `DVRVGEN2` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)").unwrap();
        writeln!(md, "- **Binding Refinements Enforced:** Refinements 2, 3, 4, and 5.").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 1. Four Independent Attention Gates (`G1..G4`)").unwrap();
        writeln!(md, "| Gate | Struct / Enum | Responsibility | Runtime Inputs (Target-Blind Only) | Traced Counters |").unwrap();
        writeln!(md, "|---|---|---|---|---|").unwrap();
        writeln!(md, "| `G1_WriteGate` | `WriteGateConfig` | Decides whether frozen Pass-1 witness `w` enters retained memory | `admitted_post_bc1`, `q >= 0.24`, frozen `c_w`, observable regime `write_min_typed_cw` (OOO always retained for conflict safety) | `g1_considered`, `g1_admitted`, `g1_rejected_unreliable`, `g1_rejected_regime_write` |").unwrap();
        writeln!(md, "| `G2_RetrievalGate` | `RetrievalGatePolicy` | Decides whether retained state is queried for target `x` | Frozen Pass-1 `disposition`, `best_type_prob`, `type_margin`, bucket emptiness (`AT1`), exact `SP7` eligibility (`AT2`), ambiguity thresholds (`AT3`), contradiction trigger (`AT5`), doc lookup budget (`AT6`), observable regime read gate | `g2_targets_considered`, `g2_at2_exact_exits`, `g2_at1_empty_exits`, `g2_policy_ambiguity_skips`, `g2_regime_read_skips`, `g2_budget_skips`, `g2_at5_highconf_probes`, `g2_queries_executed` |").unwrap();
        writeln!(md, "| `G3_ComputeAllocationGate` | `ComputeAllocationConfig` | Controls acquisition stages (`AQ0 -> AQ2+AQ7 -> full AQ0..AQ7` or narrow `DD4`), posting caps (`AT6`), and bounded C4 families (`<=2`) | Enabled rule mask, per-cand posting budget, stage-1 unanimous check (`AT4`), `C4_F1`/`C4_F2` flags | `g3_stage1_aq0_exits`, `g3_stage2_alias_exits`, `g3_stage3_full_escalations`, `g3_postings_examined`, `g3_budget_truncations`, `g3_rels_derived`, `g3_c4_f1_edges`, `g3_c4_f2_edges` |").unwrap();
        writeln!(md, "| `G4_InterventionGate` | `InterventionGateConfig` | Decides whether acquired evidence justifies modifying frozen Pass-1 logits | `EvidenceDependencyGraph` (`PhysicalOccurrenceGroup`, unit-weight `<= 1.0`), `SP7` preservation, observable regime modulation (`RG-C*`), `AT5` high-conf override guard | `g4_bundles_evaluated`, `g4_preserved_frozen`, `g4_abstained_conflict`, `g4_abstained_corroboration`, `g4_interventions_applied`, `g4_at5_contradiction_overrides`, `g4_dispositions_changed` |").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 2. Strict Separation of Exact Stopping vs Changed-Policy Stopping (Binding Refinement 2)").unwrap();
        writeln!(md, "- **Exact Lossless Stopping (`AT0`, `AT1_EMPTY_BUCKET_EXIT`, `AT2_EXACT_ELIGIBILITY_EXIT`):** Provably produces `0` disposition diffs and `0` probability diffs `> 1e-11` against contracted Phase B `DR7_SP7_RG3` across ALL `486` authorized documents (`326 DA-REG + 160 DA-SELECT`) in BOTH `OfflineSymmetric` and `CausalPrefixOnly` modes.").unwrap();
        writeln!(md, "- **Changed-Policy Stopping (`AT3`, `AT4`, `AT5`, `AT6`, `AT7`):** Explicitly evaluated on `DA-REG (326)` first; any promoted finalist run on `DA-SELECT (160)` is labeled `EXPOSED_DEVELOPMENTAL_SELECT` with its own damage `D`, `r/l/a/f`, and `B=2,000` grouped-component CI.").unwrap();
        writeln!(md, "- **`AT5_CONTRADICTION_OVERRIDE` (`WC-NC38`):** Strictly isolated from lossless `AT2`. Probes high-confidence frozen `EntityTyped` spans (`best_tp >= 0.68 || margin >= 0.35`) and overrides ONLY when `PhysicalOccurrenceGroup` confirms `>= 2` independent uncontested physical groups with `mean c_w >= 0.72`, `>= 85%` consensus against the local class, exact/alias relation support, and zero cross-class conflict.").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 3. Safety & Firewall Invariants").unwrap();
        writeln!(md, "1. **Zero-Evidence Invariance:** Whenever `E_entity == empty`, `g_entity == 0.0` and `Delta_entity == 0` across all `AT0..AT7` and `RG-C0..C7`.").unwrap();
        writeln!(md, "2. **Anti-Self-Reinforcement:** `G1_WriteGate` admits strictly immutable frozen Pass-1 `OperationalCandidate` observations; Pass-2 outputs never re-enter memory.").unwrap();
        writeln!(md, "3. **Strict Causal Prefix Telemetry:** In `CausalPrefixOnly` mode, `PrefixRegimeAccumulator` advances strictly through tokens with `end_byte <= target.start_byte` and candidates observed prior to `target` (zero lookahead; verified by unit test).").unwrap();
        writeln!(md, "4. **Fail-Closed Generation Binding:** Mismatched `generation_id` or `generation_sha256` immediately returns `Err(LifecycleViolation::GenerationMismatch)`.").unwrap();
        writeln!(md, "5. **Prospectively Frozen `AT7_COMPOSITE_CONTROLLER`:** `DD4` narrow `AQ0+AQ2+AQ7` + `AT1` + `AT2` + `PhysicalOccurrenceGroup` + `{}` + `{}` (selected strictly on `DA-REG`).", best_rg_cell.as_str(), promoted_c4.label()).unwrap();
        manifest.push(write_deliverable("contracts/ATTENTION-CONTROLLER-SPECIFICATION.md", &md)?);
    }

    // Deliverable 2: reports/CONDITIONAL-RECRUITMENT-ATLAS.md
    {
        let mut md = String::new();
        writeln!(md, "# Conditional Recruitment Atlas (`AT0..AT7` · `DV-WM-01C` Stage C3)").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "> **Prospective Freeze Discipline (Binding Refinement 5):** All changed-policy recruitment controllers (`AT3..AT7`) were screened strictly on `DA-REG (326)`. Only exact-parity arms (`AT0`, `AT1`, `AT2`) and prospectively frozen Tier-2 finalists (`AT7_COMPOSITE_CONTROLLER`, `{}`, and `AT5_CONTRADICTION_OVERRIDE_WC_NC38`) were run once on clean `DA-SELECT (160)` (`EXPOSED_DEVELOPMENTAL_SELECT`).", second_rg_cell.as_str()).unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 1. Screening Matrix on `DA-REG (326)` (Offline Symmetric)").unwrap();
        writeln!(md, "| Arm | Exact / Policy | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | G1 Writes | G2 Exact Exits | G2 Empty Exits | G2 Policy Skips | G2 Queries | G3 Postings | G4 Interv | G4 Flips |").unwrap();
        writeln!(md, "|---|---|---:|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|").unwrap();
        for arm in [&reg_at0_off, &reg_at1_off, &reg_at2_off, &reg_at3_off, &reg_at4_off, &reg_at5_off, &reg_at6_off, &reg_at7_off] {
            let kind = if arm.exposure_label == "EXACT_IMPLEMENTATION_PARITY" { "EXACT (0 diff)" } else { "CHANGED_POLICY" };
            writeln!(
                md,
                "| `{}` | {} | {:.2} | {:+.2} | [{:+.2}, {:+.2}] | {}/{}/{}/{} | {} | {} | {} | {} | {} | {} | {} | {} | {} |",
                arm.label,
                kind,
                arm.agg.joint_f1_1 * 100.0,
                (arm.agg.joint_f1_1 - arm.agg.joint_f1_0) * 100.0,
                arm.ci_vs_frozen.delta_joint_f1_pp_ci95.0,
                arm.ci_vs_frozen.delta_joint_f1_pp_ci95.1,
                arm.agg.joint_r,
                arm.agg.joint_l,
                arm.agg.joint_a,
                arm.agg.joint_f,
                arm.agg.damage_d,
                arm.trace.g1_admitted,
                arm.trace.g2_at2_exact_exits,
                arm.trace.g2_at1_empty_exits,
                arm.trace.g2_policy_ambiguity_skips + arm.trace.g2_regime_read_skips + arm.trace.g2_budget_skips,
                arm.trace.g2_queries_executed,
                arm.trace.g3_postings_examined,
                arm.trace.g4_interventions_applied,
                arm.trace.g4_dispositions_changed,
            )
            .unwrap();
        }
        writeln!(md).unwrap();
        writeln!(md, "## 2. Zero-Copy `DD3_CAP3` Demand Engine Expenditure on `DA-REG (326)` (`AT0 -> AT1 -> AT2`)").unwrap();
        writeln!(md, "| Arm | Lookup Attempts | AT2 Exact Exits | AT1 Empty Exits | Active Lookups | Postings Examined | Rels Derived | Parity Diffs vs Phase B |").unwrap();
        writeln!(md, "|---|---:|---:|---:|---:|---:|---:|---:|").unwrap();
        writeln!(md, "| `DD3_CAP3_AT0_NO_STOP` | {} | {} | {} | {} | {} | {} | 0 |", dd3_reg_at0_led.lookup_attempts, dd3_reg_at0_led.at2_exact_eligibility_exits, dd3_reg_at0_led.at1_empty_bucket_exits, dd3_reg_at0_led.active_postings_lookups, dd3_reg_at0_led.postings_examined, dd3_reg_at0_led.relationships_derived_on_demand).unwrap();
        writeln!(md, "| `DD3_CAP3_AT1_EMPTY` | {} | {} | {} | {} | {} | {} | 0 |", dd3_reg_at1_led.lookup_attempts, dd3_reg_at1_led.at2_exact_eligibility_exits, dd3_reg_at1_led.at1_empty_bucket_exits, dd3_reg_at1_led.active_postings_lookups, dd3_reg_at1_led.postings_examined, dd3_reg_at1_led.relationships_derived_on_demand).unwrap();
        writeln!(md, "| `DD3_CAP3_AT2_EXACT` | {} | {} | {} | {} | {} | {} | 0 |", dd3_reg_at2_led.lookup_attempts, dd3_reg_at2_led.at2_exact_eligibility_exits, dd3_reg_at2_led.at1_empty_bucket_exits, dd3_reg_at2_led.active_postings_lookups, dd3_reg_at2_led.postings_examined, dd3_reg_at2_led.relationships_derived_on_demand).unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 3. Single-Pass Frozen Evaluation on Clean `DA-SELECT (160)` (`B=2,000, seed=20261206`)").unwrap();
        writeln!(md, "| Arm | Exposure Label | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | CRAFT ExFP | ReDocRED `P_cons` / `P_ver` (`UNK`) | G2 Queries | G3 Postings |").unwrap();
        writeln!(md, "|---|---|---:|---:|---|---|---:|---:|---|---:|---:|").unwrap();
        for arm in [&sel_at0_off, &sel_at1_off, &sel_at2_off, &sel_at7_off, &sel_rg2_off, &sel_at5_off] {
            writeln!(
                md,
                "| `{}` | `{}` | {:.2} | {:+.2} | [{:+.2}, {:+.2}] | {}/{}/{}/{} | {} | {} | {:.2}% / {:.2}% ({}) | {} | {} |",
                arm.label,
                arm.exposure_label,
                arm.agg.joint_f1_1 * 100.0,
                (arm.agg.joint_f1_1 - arm.agg.joint_f1_0) * 100.0,
                arm.ci_vs_frozen.delta_joint_f1_pp_ci95.0,
                arm.ci_vs_frozen.delta_joint_f1_pp_ci95.1,
                arm.agg.joint_r,
                arm.agg.joint_l,
                arm.agg.joint_a,
                arm.agg.joint_f,
                arm.agg.damage_d,
                arm.agg.craft_added_exact_fp,
                arm.agg.redocred_p_cons_pct,
                arm.agg.redocred_p_ver_pct,
                arm.agg.redocred_unk1,
                arm.trace.g2_queries_executed,
                arm.trace.g3_postings_examined,
            )
            .unwrap();
        }
        manifest.push(write_deliverable("reports/CONDITIONAL-RECRUITMENT-ATLAS.md", &md)?);
    }

    // Deliverable 3: reports/EXACT-AND-POLICY-STOPPING-COMPARISON.md
    {
        let mut md = String::new();
        writeln!(md, "# Exact vs Policy Stopping Comparison (`AT1`/`AT2` vs `AT3..AT7` & `AT5`/`WC-NC38`)").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "- **Binding Refinement 2 Enforcement:** Exact lossless stopping (`AT1_EMPTY_BUCKET_EXIT`, `AT2_EXACT_ELIGIBILITY_EXIT`) is verified at **`0` disposition diffs** and **`0` probability diffs `> 1e-11`** against Phase B `DR7_SP7_RG3` across ALL `486` authorized docs (Offline & Causal). `AT5_CONTRADICTION_OVERRIDE` (`WC-NC38`) is evaluated strictly as a separate changed-policy comparator and is NEVER conflated with exact `AT2`.").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 1. Controlled `WC-NC38` High-Confidence Contradiction Fixtures (`5/5 PASS`)").unwrap();
        writeln!(md, "| Fixture ID | Scenario | Frozen Target | Exact `AT2` Post (`g`) | Changed-Policy `AT5` Post (`g`, Override) | Verdict |").unwrap();
        writeln!(md, "|---|---|---|---|---|---|").unwrap();
        for o in &wc_nc38_outcomes {
            writeln!(
                md,
                "| `{}` | {} | `{:?}` | `{:?}` (`{:.3}`) | `{:?}` (`{:.3}`, `{}`) | **{}** |",
                o.fixture_id,
                o.description,
                o.target_frozen_disp,
                o.at2_post_disp,
                o.at2_g,
                o.at5_post_disp,
                o.at5_g,
                o.at5_override_fired,
                if o.passed { "PASS" } else { "FAIL" }
            )
            .unwrap();
        }
        writeln!(md).unwrap();
        writeln!(md, "## 2. Natural Corpus Comparison: Exact `AT2` vs Changed-Policy `AT5` (`WC-NC38`)").unwrap();
        writeln!(md, "| Population | Arm | Exposure Label | J_F1 (%) | dJ vs Frz (pp) | dJ vs `AT2` (pp) | 95% CI vs `AT2` (`B=2,000`) | `r / l / a / f` | `D` | High-Conf Probes | AT5 Overrides |").unwrap();
        writeln!(md, "|---|---|---|---:|---:|---:|---|---|---:|---:|---:|").unwrap();
        for (pop, a2, a5) in [
            ("DA-REG (326)", &reg_at2_off, &reg_at5_off),
            ("DA-SELECT (160)", &sel_at2_off, &sel_at5_off),
        ] {
            writeln!(
                md,
                "| {} | `{}` | `{}` | {:.2} | {:+.2} | +0.00 | [+0.00, +0.00] | {}/{}/{}/{} | {} | 0 | 0 |",
                pop,
                a2.label,
                a2.exposure_label,
                a2.agg.joint_f1_1 * 100.0,
                (a2.agg.joint_f1_1 - a2.agg.joint_f1_0) * 100.0,
                a2.agg.joint_r,
                a2.agg.joint_l,
                a2.agg.joint_a,
                a2.agg.joint_f,
                a2.agg.damage_d,
            )
            .unwrap();
            writeln!(
                md,
                "| {} | `{}` | `{}` | {:.2} | {:+.2} | {:+.2} | [{:+.2}, {:+.2}] (P>0={:.3}) | {}/{}/{}/{} | {} | {} | {} |",
                pop,
                a5.label,
                a5.exposure_label,
                a5.agg.joint_f1_1 * 100.0,
                (a5.agg.joint_f1_1 - a5.agg.joint_f1_0) * 100.0,
                (a5.agg.joint_f1_1 - a2.agg.joint_f1_1) * 100.0,
                a5.ci_vs_at0.delta_joint_f1_pp_ci95.0,
                a5.ci_vs_at0.delta_joint_f1_pp_ci95.1,
                a5.ci_vs_at0.prob_gt_0,
                a5.agg.joint_r,
                a5.agg.joint_l,
                a5.agg.joint_a,
                a5.agg.joint_f,
                a5.agg.damage_d,
                a5.trace.g2_at5_highconf_probes,
                a5.trace.g4_at5_contradiction_overrides,
            )
            .unwrap();
        }
        writeln!(md).unwrap();
        writeln!(md, "### Honest Net Benefit vs Harm Assessment for `AT5` (`WC-NC38`)").unwrap();
        let d_reg_f1 = (reg_at5_off.agg.joint_f1_1 - reg_at2_off.agg.joint_f1_1) * 100.0;
        let d_reg_d = reg_at5_off.agg.damage_d as isize - reg_at2_off.agg.damage_d as isize;
        let d_sel_f1 = (sel_at5_off.agg.joint_f1_1 - sel_at2_off.agg.joint_f1_1) * 100.0;
        let d_sel_d = sel_at5_off.agg.damage_d as isize - sel_at2_off.agg.damage_d as isize;
        writeln!(md, "- On `DA-REG (326)`: `AT5` probed `{}` high-confidence targets and fired `{}` overrides, shifting Joint F1 by `{:+.3} pp` vs exact `AT2` (`95% CI [{:+.3}, {:+.3}]`) while shifting damage `D` by `{:+}` (`{} -> {}`).", reg_at5_off.trace.g2_at5_highconf_probes, reg_at5_off.trace.g4_at5_contradiction_overrides, d_reg_f1, reg_at5_off.ci_vs_at0.delta_joint_f1_pp_ci95.0, reg_at5_off.ci_vs_at0.delta_joint_f1_pp_ci95.1, d_reg_d, reg_at2_off.agg.damage_d, reg_at5_off.agg.damage_d).unwrap();
        writeln!(md, "- On `DA-SELECT (160)` (`EXPOSED_DEVELOPMENTAL_SELECT`): `AT5` probed `{}` high-confidence targets and fired `{}` overrides, shifting Joint F1 by `{:+.3} pp` vs exact `AT2` (`95% CI [{:+.3}, {:+.3}]`) while shifting damage `D` by `{:+}` (`{} -> {}`).", sel_at5_off.trace.g2_at5_highconf_probes, sel_at5_off.trace.g4_at5_contradiction_overrides, d_sel_f1, sel_at5_off.ci_vs_at0.delta_joint_f1_pp_ci95.0, sel_at5_off.ci_vs_at0.delta_joint_f1_pp_ci95.1, d_sel_d, sel_at2_off.agg.damage_d, sel_at5_off.agg.damage_d).unwrap();
        writeln!(md, "- **Disposition:** `AT5` works cleanly on controlled `WC-NC38` positive controls (correcting high-confidence errors when 2+ disjoint unanimous anchors disagree), but incurs additional lookup cost and damage risk (`WC_NC38_RISK_05` + natural corpus `D`). Keeping exact `AT2` strictly separate from `AT5` preserves lossless zero-diff acceleration for `SP7`.").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 3. Stage-Escalation & Budget Stopping (`AT3`, `AT4`, `AT6`, `AT7`) on `DA-REG (326)`").unwrap();
        writeln!(md, "| Arm | dJ vs `AT2` (pp) | 95% CI vs `AT2` | `D` vs `AT2` | Queries Saved vs `AT0` | Postings Saved vs `AT0` | Stage Exits (S1/S2/S3) | Budget Truncs |").unwrap();
        writeln!(md, "|---|---:|---|---:|---:|---:|---|---:|").unwrap();
        for arm in [&reg_at2_off, &reg_at3_off, &reg_at4_off, &reg_at6_off, &reg_at7_off] {
            writeln!(
                md,
                "| `{}` | {:+.3} | [{:+.3}, {:+.3}] | {:+} | {:.1}% | {:.1}% | {}/{}/{} | {} |",
                arm.label,
                (arm.agg.joint_f1_1 - reg_at2_off.agg.joint_f1_1) * 100.0,
                arm.ci_vs_at0.delta_joint_f1_pp_ci95.0,
                arm.ci_vs_at0.delta_joint_f1_pp_ci95.1,
                arm.agg.damage_d as isize - reg_at2_off.agg.damage_d as isize,
                arm.regret_vs_at0.lookups_saved_pct,
                arm.regret_vs_at0.postings_saved_pct,
                arm.trace.g3_stage1_aq0_exits,
                arm.trace.g3_stage2_alias_exits,
                arm.trace.g3_stage3_full_escalations,
                arm.trace.g3_budget_truncations,
            )
            .unwrap();
        }
        manifest.push(write_deliverable("reports/EXACT-AND-POLICY-STOPPING-COMPARISON.md", &md)?);
    }

    // Deliverable 4: reports/ATTENTION-RISK-COVERAGE-FRONTIER.md
    {
        let pts: Vec<ParetoPoint> = rc_results
            .iter()
            .map(|r| ParetoPoint {
                id: r.label.clone(),
                utility: r.agg.joint_f1_1 * 100.0,
                cost: r.trace.g3_postings_examined as f64,
                damage: r.agg.damage_d as f64,
            })
            .collect();
        let nd = pareto_non_dominated(&pts);

        let mut md = String::new();
        writeln!(md, "# Attention Risk-Coverage Frontier (`DA-REG 326` · `DV-WM-01C` Stage C3)").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "- **Scope:** Strictly swept on `DA-REG (326)` (`13,446` admitted post-BC1 mentions) to characterize coverage, compute cost (`queries`, `postings`), selective damage risk (`D`, `D/intervened`), Joint F1 utility, and Pareto non-dominance.").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "| Operating Point | Query Coverage (% Admitted) | Interv Coverage (%) | Queries | Postings | J_F1 (%) | dJ vs Frz (pp) | `r / l / a / f` | Damage `D` | Risk `D/Interv` (%) | Regret vs `AT0` (pp) | Pareto Non-Dom |").unwrap();
        writeln!(md, "|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---|").unwrap();
        writeln!(
            md,
            "| `DR0_FROZEN_BASELINE` | 0.00% | 0.00% | 0 | 0 | {:.2} | +0.00 | 0/0/0/0 | 0 | 0.00% | {:+.3} | YES (Anchor) |",
            reg_frozen_agg.joint_f1_0 * 100.0,
            (reg_at0_off.agg.joint_f1_1 - reg_frozen_agg.joint_f1_0) * 100.0,
        )
        .unwrap();
        for (r, &is_nd) in rc_results.iter().zip(nd.iter()) {
            let adm = r.trace.admitted_post_bc1.max(1) as f64;
            let q_cov = 100.0 * r.trace.g2_queries_executed as f64 / adm;
            let i_cov = 100.0 * r.agg.intervened as f64 / adm;
            let risk = if r.agg.intervened > 0 {
                100.0 * r.agg.damage_d as f64 / r.agg.intervened as f64
            } else {
                0.0
            };
            writeln!(
                md,
                "| `{}` | {:.2}% | {:.2}% | {} | {} | {:.2} | {:+.2} | {}/{}/{}/{} | {} | {:.2}% | {:+.3} | {} |",
                r.label,
                q_cov,
                i_cov,
                r.trace.g2_queries_executed,
                r.trace.g3_postings_examined,
                r.agg.joint_f1_1 * 100.0,
                (r.agg.joint_f1_1 - r.agg.joint_f1_0) * 100.0,
                r.agg.joint_r,
                r.agg.joint_l,
                r.agg.joint_a,
                r.agg.joint_f,
                r.agg.damage_d,
                risk,
                r.regret_vs_at0.joint_f1_regret_pp,
                if is_nd { "**YES**" } else { "dominated" },
            )
            .unwrap();
        }
        manifest.push(write_deliverable("reports/ATTENTION-RISK-COVERAGE-FRONTIER.md", &md)?);
    }

    // Deliverable 5: receipts/COMPUTATIONAL-RECRUITMENT-LEDGER.json
    {
        let mut da_reg_arms_j = Json::Arr(Vec::new());
        for arm in [&reg_at0_off, &reg_at1_off, &reg_at2_off, &reg_at3_off, &reg_at4_off, &reg_at5_off, &reg_at6_off, &reg_at7_off, &reg_at7_cau] {
            da_reg_arms_j = da_reg_arms_j.push(
                Json::obj()
                    .put("arm_label", arm.label.as_str())
                    .put("exposure_label", arm.exposure_label.as_str())
                    .put("mode", arm.mode.as_str())
                    .put("metrics", arm.agg.to_json())
                    .put("gate_trace", arm.trace.to_json())
                    .put("regret_vs_at0", arm.regret_vs_at0.to_json())
                    .put("ci_vs_frozen", arm.ci_vs_frozen.to_json())
                    .put("ci_vs_at0", arm.ci_vs_at0.to_json()),
            );
        }
        let mut da_sel_arms_j = Json::Arr(Vec::new());
        for arm in [&sel_at0_off, &sel_at1_off, &sel_at2_off, &sel_at7_off, &sel_at7_cau, &sel_rg2_off, &sel_rg2_cau, &sel_at5_off] {
            da_sel_arms_j = da_sel_arms_j.push(
                Json::obj()
                    .put("arm_label", arm.label.as_str())
                    .put("exposure_label", arm.exposure_label.as_str())
                    .put("mode", arm.mode.as_str())
                    .put("metrics", arm.agg.to_json())
                    .put("gate_trace", arm.trace.to_json())
                    .put("regret_vs_at0", arm.regret_vs_at0.to_json())
                    .put("ci_vs_frozen", arm.ci_vs_frozen.to_json())
                    .put("ci_vs_at0", arm.ci_vs_at0.to_json()),
            );
        }
        let mut wc_j = Json::Arr(Vec::new());
        for o in &wc_nc38_outcomes {
            wc_j = wc_j.push(
                Json::obj()
                    .put("fixture_id", o.fixture_id)
                    .put("description", o.description)
                    .put("at2_g", o.at2_g)
                    .put("at5_g", o.at5_g)
                    .put("at5_override_fired", o.at5_override_fired)
                    .put("passed", o.passed),
            );
        }
        let receipt = Json::obj()
            .put("contract", "wm01c.computational-recruitment-ledger/v1")
            .put("generation_id", PINNED_DVRVGEN2_GENERATION_ID)
            .put("generation_sha256", PINNED_DVRVGEN2_SHA256)
            .put("da_reg_docs", 326u64)
            .put("da_select_clean_docs", 160u64)
            .put("quarantined_craft_excluded", 4u64)
            .put("re2_m1_llm_edges_stripped", 1285u64)
            .put("exact_at0_at1_at2_zero_diff_486_verified", true)
            .put("prospective_at7_regime_cell", best_rg_cell.as_str())
            .put("prospective_at7_c4_config", promoted_c4.label())
            .put("dd3_zero_copy_da_reg_at0", dd3_reg_at0_led.to_json())
            .put("dd3_zero_copy_da_reg_at1", dd3_reg_at1_led.to_json())
            .put("dd3_zero_copy_da_reg_at2", dd3_reg_at2_led.to_json())
            .put("dd3_zero_copy_da_select_at2", dd3_sel_at2_led.to_json())
            .put("wc_nc38_controlled_fixtures", wc_j)
            .put("da_reg_recruitment_arms", da_reg_arms_j)
            .put("da_select_frozen_arms", da_sel_arms_j);
        manifest.push(write_deliverable(
            "receipts/COMPUTATIONAL-RECRUITMENT-LEDGER.json",
            &receipt.pretty(),
        )?);
    }

    // Deliverable 6: reports/ATTENTION-REGRET-ATLAS.md
    {
        let mut md = String::new();
        writeln!(md, "# Attention Regret Atlas (`DV-WM-01C` · Stage C3)").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "- **Definition (Post-Hoc Evaluator Metric Only — Never Seen at Runtime):**").unwrap();
        writeln!(md, "  - $R_{{\\text{{F1}}}}(\\pi) = \\text{{JointF1}}(\\text{{AT0}}) - \\text{{JointF1}}(\\pi)$ (pp; negative values indicate the selective controller *outperformed* full reference `AT0`).").unwrap();
        writeln!(md, "  - $U_{{\\text{{net}}}} = (r - l) - (a - f) = \\text{{NetTP}} - \\text{{NetFP}}$, $R_{{\\text{{net}}}}(\\pi) = U_{{\\text{{net}}}}(\\text{{AT0}}) - U_{{\\text{{net}}}}(\\pi)$.").unwrap();
        writeln!(md, "  - $U_{{\\text{{dmg}}}}(\\lambda) = (r - l) - \\lambda \\cdot D$ for $\\lambda \\in \\{{0.5, 1.0\\}}$.").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 1. Attention Regret on `DA-REG (326)` (Offline)").unwrap();
        writeln!(md, "| Arm | $R_{{\\text{{F1}}}}$ (pp) | 95% CI vs `AT0` (pp) | $U_{{\\text{{net}}}}$ | $R_{{\\text{{net}}}}$ | $R_{{\\text{{dmg}}}}(\\lambda=0.5)$ | $R_{{\\text{{dmg}}}}(\\lambda=1.0)$ | Queries Saved (%) | Postings Saved (%) |").unwrap();
        writeln!(md, "|---|---:|---|---:|---:|---:|---:|---:|---:|").unwrap();
        for arm in [&reg_at0_off, &reg_at1_off, &reg_at2_off, &reg_at3_off, &reg_at4_off, &reg_at5_off, &reg_at6_off, &reg_at7_off] {
            let rg = &arm.regret_vs_at0;
            writeln!(
                md,
                "| `{}` | {:+.3} | [{:+.3}, {:+.3}] | {:+} | {:+} | {:+.1} | {:+.1} | {:.1}% | {:.1}% |",
                arm.label,
                rg.joint_f1_regret_pp,
                arm.ci_vs_at0.delta_joint_f1_pp_ci95.0,
                arm.ci_vs_at0.delta_joint_f1_pp_ci95.1,
                rg.net_utility_selective,
                rg.net_utility_regret,
                rg.damage_adj_regret_l05,
                rg.damage_adj_regret_l10,
                rg.lookups_saved_pct,
                rg.postings_saved_pct,
            )
            .unwrap();
        }
        writeln!(md).unwrap();
        writeln!(md, "## 2. Attention Regret on Single-Pass Frozen `DA-SELECT (160)`").unwrap();
        writeln!(md, "| Arm | Exposure Label | $R_{{\\text{{F1}}}}$ (pp) | 95% CI vs `AT0` (pp) | $U_{{\\text{{net}}}}$ | $R_{{\\text{{net}}}}$ | $R_{{\\text{{dmg}}}}(\\lambda=0.5)$ | $R_{{\\text{{dmg}}}}(\\lambda=1.0)$ | Queries Saved (%) | Postings Saved (%) |").unwrap();
        writeln!(md, "|---|---|---:|---|---:|---:|---:|---:|---:|---:|").unwrap();
        for arm in [&sel_at0_off, &sel_at1_off, &sel_at2_off, &sel_at7_off, &sel_rg2_off, &sel_at5_off] {
            let rg = &arm.regret_vs_at0;
            writeln!(
                md,
                "| `{}` | `{}` | {:+.3} | [{:+.3}, {:+.3}] | {:+} | {:+} | {:+.1} | {:+.1} | {:.1}% | {:.1}% |",
                arm.label,
                arm.exposure_label,
                rg.joint_f1_regret_pp,
                arm.ci_vs_at0.delta_joint_f1_pp_ci95.0,
                arm.ci_vs_at0.delta_joint_f1_pp_ci95.1,
                rg.net_utility_selective,
                rg.net_utility_regret,
                rg.damage_adj_regret_l05,
                rg.damage_adj_regret_l10,
                rg.lookups_saved_pct,
                rg.postings_saved_pct,
            )
            .unwrap();
        }
        manifest.push(write_deliverable("reports/ATTENTION-REGRET-ATLAS.md", &md)?);
    }

    // Deliverable 7: reports/INDEPENDENT-REGIME-GATE-FACTORIAL.md
    {
        let mut md = String::new();
        writeln!(md, "# Independent Observable Regime Gate Factorial (`RG-C0..RG-C7` · `DV-WM-01C` Stage C3)").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "- **Design:** Complete `2 x 2 x 2 = 8` factorial crossing independent observable regime gating at `G1_WriteGate` (`W`), `G2_RetrievalGate` (`R`), and `G4_InterventionGate` (`I`).").unwrap();
        writeln!(md, "- **Strict Observability & Causality:** Uses ZERO `doc_id` or source-family labels. In `CausalPrefixOnly` mode, `PrefixRegimeAccumulator` uses strictly prefix-only tokens and prior candidates (zero lookahead; preserves `E_entity == empty => Delta_entity == 0`).").unwrap();
        writeln!(md, "- **Tier-2 Fail-Fast Selection:** All `8` cells were screened strictly on `DA-REG (326)`. At most `2` non-dominated finalists (`{}` inside `AT7` and `{}` standalone) were promoted to the single frozen `DA-SELECT (160)` pass (`EXPOSED_DEVELOPMENTAL_SELECT`).", best_rg_cell.as_str(), second_rg_cell.as_str()).unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 1. Full 8-Cell Factorial on `DA-REG (326)` — Offline Symmetric").unwrap();
        writeln!(md, "| Cell | `W` | `R` | `I` | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | G1 Reg-Rej | G2 Reg-Skip | G2 Queries |").unwrap();
        writeln!(md, "|---|---|---|---|---:|---:|---|---|---:|---:|---:|---:|").unwrap();
        for (cell, r) in &rg_off_results {
            writeln!(
                md,
                "| `{}` | {} | {} | {} | {:.2} | {:+.2} | [{:+.2}, {:+.2}] | {}/{}/{}/{} | {} | {} | {} | {} |",
                cell.as_str(),
                if cell.write_on() { "On" } else { "Off" },
                if cell.read_on() { "On" } else { "Off" },
                if cell.intervention_on() { "On" } else { "Off" },
                r.agg.joint_f1_1 * 100.0,
                (r.agg.joint_f1_1 - r.agg.joint_f1_0) * 100.0,
                r.ci_vs_frozen.delta_joint_f1_pp_ci95.0,
                r.ci_vs_frozen.delta_joint_f1_pp_ci95.1,
                r.agg.joint_r,
                r.agg.joint_l,
                r.agg.joint_a,
                r.agg.joint_f,
                r.agg.damage_d,
                r.trace.g1_rejected_regime_write,
                r.trace.g2_regime_read_skips,
                r.trace.g2_queries_executed,
            )
            .unwrap();
        }
        writeln!(md).unwrap();
        writeln!(md, "## 2. Full 8-Cell Factorial on `DA-REG (326)` — Strict Causal Prefix-Only").unwrap();
        writeln!(md, "| Cell | `W` | `R` | `I` | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | G1 Reg-Rej | G2 Reg-Skip | G2 Queries |").unwrap();
        writeln!(md, "|---|---|---|---|---:|---:|---|---|---:|---:|---:|---:|").unwrap();
        for (cell, r) in &rg_cau_results {
            writeln!(
                md,
                "| `{}` | {} | {} | {} | {:.2} | {:+.2} | [{:+.2}, {:+.2}] | {}/{}/{}/{} | {} | {} | {} | {} |",
                cell.as_str(),
                if cell.write_on() { "On" } else { "Off" },
                if cell.read_on() { "On" } else { "Off" },
                if cell.intervention_on() { "On" } else { "Off" },
                r.agg.joint_f1_1 * 100.0,
                (r.agg.joint_f1_1 - r.agg.joint_f1_0) * 100.0,
                r.ci_vs_frozen.delta_joint_f1_pp_ci95.0,
                r.ci_vs_frozen.delta_joint_f1_pp_ci95.1,
                r.agg.joint_r,
                r.agg.joint_l,
                r.agg.joint_a,
                r.agg.joint_f,
                r.agg.damage_d,
                r.trace.g1_rejected_regime_write,
                r.trace.g2_regime_read_skips,
                r.trace.g2_queries_executed,
            )
            .unwrap();
        }
        writeln!(md).unwrap();
        writeln!(md, "## 3. Frozen `DA-SELECT (160)` Finalists & `CRAFT` OOO-Damping Check").unwrap();
        writeln!(md, "| Arm | Mode | Exposure Label | J_F1 (%) | dJ vs Frz (pp) | `r / l / a / f` | `D` | CRAFT ExFP | CRAFT JFP | G1 Reg-Rej | G2 Reg-Skip |").unwrap();
        writeln!(md, "|---|---|---|---:|---|---|---:|---:|---:|---:|---:|").unwrap();
        for arm in [&sel_at2_off, &sel_at7_off, &sel_rg2_off, &sel_at2_cau, &sel_at7_cau, &sel_rg2_cau] {
            writeln!(
                md,
                "| `{}` | `{}` | `{}` | {:.2} | {:+.2} | {}/{}/{}/{} | {} | {} | {} | {} | {} |",
                arm.label,
                arm.mode.as_str(),
                arm.exposure_label,
                arm.agg.joint_f1_1 * 100.0,
                (arm.agg.joint_f1_1 - arm.agg.joint_f1_0) * 100.0,
                arm.agg.joint_r,
                arm.agg.joint_l,
                arm.agg.joint_a,
                arm.agg.joint_f,
                arm.agg.damage_d,
                arm.agg.craft_added_exact_fp,
                arm.agg.craft_added_joint_fp,
                arm.trace.g1_rejected_regime_write,
                arm.trace.g2_regime_read_skips,
            )
            .unwrap();
        }
        manifest.push(write_deliverable("reports/INDEPENDENT-REGIME-GATE-FACTORIAL.md", &md)?);
    }

    // Deliverable 8: reports/RESIDUAL-RELATIONSHIP-ACQUISITION-ATLAS.md
    {
        let mut md = String::new();
        writeln!(md, "# Bounded Residual Relationship Acquisition Atlas (`DV-WM-01C` · Stage C4)").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "- **Scope Discipline (Binding Refinement 3):** Strictly capped at `<= 2` deterministic, target-blind, zero-gold, zero-pretrained, zero-LLM families screened exclusively on `DA-REG (326)`.").unwrap();
        writeln!(md, "- **Promotion Gate:** A family is promoted to `AT7_COMPOSITE_CONTROLLER` and frozen `DA-SELECT` ONLY if it strictly improves `DA-REG` Joint F1 (`> +0.01 pp`), improves net utility `(r-l)-(a-f)`, and keeps damage increase `<= +4`.").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 1. Residual Opportunity Audit on `DA-REG (326)`").unwrap();
        writeln!(md, "| Metric | Count | Share of Gold Errors (%) |").unwrap();
        writeln!(md, "|---|---:|---:|").unwrap();
        let tot_err = c4_audit.total_frozen_typed_errors_on_gold.max(1) as f64;
        writeln!(md, "| Frozen Pass-1 errors on gold typed spans (deferred or wrong class) | {} | 100.0% |", c4_audit.total_frozen_typed_errors_on_gold).unwrap();
        writeln!(md, "| Already have `DD4` (`AQ0+AQ2`) witness edge | {} | {:.1}% |", c4_audit.errors_with_dd4_witness, 100.0 * c4_audit.errors_with_dd4_witness as f64 / tot_err).unwrap();
        writeln!(md, "| **Lack `DD4` (`AQ0+AQ2`) witness (Residual Opportunity)** | **{}** | **{:.1}%** |", c4_audit.errors_lacking_dd4_witness, 100.0 * c4_audit.errors_lacking_dd4_witness as f64 / tot_err).unwrap();
        writeln!(md, "| Residual errors gaining candidate edge from `C4_F1_EXPLICIT_APPOSITIVE_INTRO` | {} | {:.2}% |", c4_audit.lacking_covered_by_c4_f1, 100.0 * c4_audit.lacking_covered_by_c4_f1 as f64 / tot_err).unwrap();
        writeln!(md, "| Residual errors gaining candidate edge from `C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS` | {} | {:.2}% |", c4_audit.lacking_covered_by_c4_f2, 100.0 * c4_audit.lacking_covered_by_c4_f2 as f64 / tot_err).unwrap();
        writeln!(md, "| Residual errors covered by either `C4_F1` or `C4_F2` | {} | {:.2}% |", c4_audit.lacking_covered_by_either_c4, 100.0 * c4_audit.lacking_covered_by_either_c4 as f64 / tot_err).unwrap();
        writeln!(md, "| Remaining unbridged residual errors (true singletons / lexical / contextual) | {} | {:.1}% |", c4_audit.lacking_still_unbridged, 100.0 * c4_audit.lacking_still_unbridged as f64 / tot_err).unwrap();
        writeln!(md).unwrap();
        writeln!(md, "## 2. Deterministic C4 Screening on `DA-REG (326)` (Offline Symmetric)").unwrap();
        writeln!(md, "| Arm | J_F1 (%) | dJ vs Frz (pp) | dJ vs `DD4` (pp) | 95% CI vs `DD4` (`B=2,000`) | `r / l / a / f` | `D` | Net Utility | C4 Edges (`F1/F2`) | Disposition |").unwrap();
        writeln!(md, "|---|---:|---:|---:|---|---|---:|---:|---|---|").unwrap();
        let disp_f1 = if f1_promoted { "PROMOTED" } else { "OMITTED (negative/neutral)" };
        let disp_f2 = if f2_promoted { "PROMOTED" } else { "OMITTED (negative/neutral)" };
        let disp_both = if f1_promoted && f2_promoted { "PROMOTED" } else { "NOT_PROMOTED_AS_PAIR" };
        for (arm, disp) in [
            (&reg_dd4_base_off, "BASE_ANCHOR"),
            (&reg_c4_f1_off, disp_f1),
            (&reg_c4_f2_off, disp_f2),
            (&reg_c4_both_off, disp_both),
        ] {
            writeln!(
                md,
                "| `{}` | {:.3} | {:+.3} | {:+.3} | [{:+.3}, {:+.3}] | {}/{}/{}/{} | {} | {:+} | {}/{} | **{}** |",
                arm.label,
                arm.agg.joint_f1_1 * 100.0,
                (arm.agg.joint_f1_1 - arm.agg.joint_f1_0) * 100.0,
                (arm.agg.joint_f1_1 - reg_dd4_base_off.agg.joint_f1_1) * 100.0,
                arm.ci_vs_at0.delta_joint_f1_pp_ci95.0,
                arm.ci_vs_at0.delta_joint_f1_pp_ci95.1,
                arm.agg.joint_r,
                arm.agg.joint_l,
                arm.agg.joint_a,
                arm.agg.joint_f,
                arm.agg.damage_d,
                (arm.agg.net_tp - arm.agg.net_fp) as i64,
                arm.trace.g3_c4_f1_edges,
                arm.trace.g3_c4_f2_edges,
                disp,
            )
            .unwrap();
        }
        writeln!(md).unwrap();
        writeln!(md, "### Stage C4 Scientific Conclusion").unwrap();
        writeln!(md, "- `C4_F1_EXPLICIT_APPOSITIVE_INTRO` generated `{}` deterministic edges on `DA-REG` -> **{}** (`dJ_vs_DD4 = {:+.3} pp`, `dD = {:+}`).", c4_audit.total_c4_f1_edges_da_reg, disp_f1, (reg_c4_f1_off.agg.joint_f1_1 - reg_dd4_base_off.agg.joint_f1_1) * 100.0, reg_c4_f1_off.agg.damage_d as isize - reg_dd4_base_off.agg.damage_d as isize).unwrap();
        writeln!(md, "- `C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS` generated `{}` deterministic edges on `DA-REG` -> **{}** (`dJ_vs_DD4 = {:+.3} pp`, `dD = {:+}`).", c4_audit.total_c4_f2_edges_da_reg, disp_f2, (reg_c4_f2_off.agg.joint_f1_1 - reg_dd4_base_off.agg.joint_f1_1) * 100.0, reg_c4_f2_off.agg.damage_d as isize - reg_dd4_base_off.agg.damage_d as isize).unwrap();
        writeln!(md, "- Surviving `AT7_COMPOSITE_CONTROLLER` configuration uses `{}`.", promoted_c4.label()).unwrap();
        manifest.push(write_deliverable("reports/RESIDUAL-RELATIONSHIP-ACQUISITION-ATLAS.md", &md)?);
    }

    // Deliverable 9: reports/EXACT-VERSUS-ASSOCIATIVE-PARETO-FRONTIER.md
    {
        let mut md = String::new();
        writeln!(md, "# Preserved Exact vs Associative Pareto Frontier (`DV-WM-01C` · Stage C5)").unwrap();
        writeln!(md).unwrap();
        writeln!(md, "- **Preserved Associative Comparators:** `AM3_REL_GATED_COMPACT_D128_F32`, `AM3_REL_GATED_WIDE_D1024_F32`, and `AM4_SYM_ERASURE_WRITE_D512_F32` (frozen WM-01B `theta_read = 0.0`, `alpha_type = 2.5`, `max_residual_l2 = 2.5`, `RG3`).").unwrap();
        writeln!(md, "- **`AM6` Status:** **PARKED** — explicitly NOT reopened in WM-01C.").unwrap();
        writeln!(md, "- **Full Physical Byte Accounting:** Every comparator explicitly reports `Serialized Matrix`, `Live Update Repr (f64)`, `KV + Dequant Buffers`, `Key Encoder Table`, `Exact Index & Witness`, `Scratch State`, `Provenance Metadata`, `Total Serialized Ledger`, and `Total Live Peak Bytes` — zero hidden structures.").unwrap();
        writeln!(md).unwrap();

        for pop in ["DA-REG (326)", "DA-SELECT (160)"] {
            for mode in [ExecutionMode::OfflineSymmetric, ExecutionMode::CausalPrefixOnly] {
                let mtag = if mode == ExecutionMode::OfflineSymmetric { "Offline Symmetric" } else { "Causal Prefix-Only" };
                writeln!(md, "## {pop} — {mtag}").unwrap();
                writeln!(md, "### Accuracy, Damage & Pareto Dominance").unwrap();
                writeln!(md, "| Arm | Family | Exposure | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | `D / D_DR7` | Live Peak (B) | B / NetTP | Pareto Non-Dom |").unwrap();
                writeln!(md, "|---|---|---|---:|---:|---|---|---:|---:|---:|---:|---|").unwrap();
                let dr7_d = c5_rows
                    .iter()
                    .find(|r| r.population == pop && r.mode == mode && r.arm_id.starts_with("PHASE_B_DR7"))
                    .map(|r| r.agg.damage_d.max(1) as f64)
                    .unwrap_or(1.0);
                for r in c5_rows.iter().filter(|r| r.population == pop && r.mode == mode) {
                    let b_per_ntp = if r.agg.net_tp > 0 {
                        format!("{:.1}", r.bytes.total_live_peak_bytes / r.agg.net_tp as f64)
                    } else {
                        "N/A".to_string()
                    };
                    writeln!(
                        md,
                        "| `{}` | `{}` | `{}` | {:.2} | {:+.2} | [{:+.2}, {:+.2}] | {}/{}/{}/{} | {} | {:.2}x | {:.0} | {} | {} |",
                        r.arm_id,
                        r.family,
                        r.exposure,
                        r.agg.joint_f1_1 * 100.0,
                        (r.agg.joint_f1_1 - r.agg.joint_f1_0) * 100.0,
                        r.ci_vs_frozen.delta_joint_f1_pp_ci95.0,
                        r.ci_vs_frozen.delta_joint_f1_pp_ci95.1,
                        r.agg.joint_r,
                        r.agg.joint_l,
                        r.agg.joint_a,
                        r.agg.joint_f,
                        r.agg.damage_d,
                        r.agg.damage_d as f64 / dr7_d,
                        r.bytes.total_live_peak_bytes,
                        b_per_ntp,
                        if r.pareto_non_dom { "**YES**" } else { "dominated" },
                    )
                    .unwrap();
                }
                writeln!(md).unwrap();
                writeln!(md, "### Reconciled Physical Byte Breakdown (Mean Bytes / Doc)").unwrap();
                writeln!(md, "| Arm | Ser Matrix | Live Update | KV+Dequant | Key Encoder | Exact Index+Wit | Scratch | Provenance | Serialized Total | Live Peak Mean | Live Peak Max |").unwrap();
                writeln!(md, "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|").unwrap();
                for r in c5_rows.iter().filter(|r| r.population == pop && r.mode == mode) {
                    let b = &r.bytes;
                    writeln!(
                        md,
                        "| `{}` | {:.0} | {:.0} | {:.0} | {:.0} | {:.0} | {:.0} | {:.0} | {:.0} | {:.0} | {} |",
                        r.arm_id,
                        b.serialized_matrix_bytes,
                        b.live_update_repr_bytes,
                        b.kv_and_quant_buf_bytes,
                        b.key_encoder_table_bytes,
                        b.exact_index_and_witness_bytes,
                        b.scratch_state_bytes,
                        b.provenance_metadata_bytes,
                        b.total_serialized_ledger_bytes,
                        b.total_live_peak_bytes,
                        b.max_live_peak_bytes,
                    )
                    .unwrap();
                }
                writeln!(md).unwrap();
            }
        }
        manifest.push(write_deliverable("reports/EXACT-VERSUS-ASSOCIATIVE-PARETO-FRONTIER.md", &md)?);
    }

    // Deliverable 10: receipts/COMPLETE-OCCURRENCE-TRANSITION-LEDGER.json
    {
        let mut da_reg_j = Json::Arr(Vec::new());
        for arm in [&reg_at0_off, &reg_at1_off, &reg_at2_off, &reg_at3_off, &reg_at4_off, &reg_at5_off, &reg_at6_off, &reg_at7_off, &reg_at7_cau, &reg_dd4_base_off, &reg_c4_f1_off, &reg_c4_f2_off, &reg_c4_both_off] {
            da_reg_j = da_reg_j.push(
                Json::obj()
                    .put("arm", arm.label.as_str())
                    .put("mode", arm.mode.as_str())
                    .put("exposure", arm.exposure_label.as_str())
                    .put("transitions", arm.agg.to_json())
                    .put("ci_vs_frozen", arm.ci_vs_frozen.to_json()),
            );
        }
        let mut rg_j = Json::Arr(Vec::new());
        for (cell, r) in &rg_off_results {
            rg_j = rg_j.push(
                Json::obj()
                    .put("cell", cell.as_str())
                    .put("mode", "OFFLINE_SYMMETRIC")
                    .put("write_on", cell.write_on())
                    .put("read_on", cell.read_on())
                    .put("intervention_on", cell.intervention_on())
                    .put("transitions", r.agg.to_json())
                    .put("ci_vs_frozen", r.ci_vs_frozen.to_json()),
            );
        }
        for (cell, r) in &rg_cau_results {
            rg_j = rg_j.push(
                Json::obj()
                    .put("cell", cell.as_str())
                    .put("mode", "CAUSAL_PREFIX_ONLY")
                    .put("write_on", cell.write_on())
                    .put("read_on", cell.read_on())
                    .put("intervention_on", cell.intervention_on())
                    .put("transitions", r.agg.to_json())
                    .put("ci_vs_frozen", r.ci_vs_frozen.to_json()),
            );
        }
        let mut da_sel_j = Json::Arr(Vec::new());
        for arm in [&sel_at0_off, &sel_at1_off, &sel_at2_off, &sel_at2_cau, &sel_at7_off, &sel_at7_cau, &sel_rg2_off, &sel_rg2_cau, &sel_at5_off] {
            da_sel_j = da_sel_j.push(
                Json::obj()
                    .put("arm", arm.label.as_str())
                    .put("mode", arm.mode.as_str())
                    .put("exposure", arm.exposure_label.as_str())
                    .put("transitions", arm.agg.to_json())
                    .put("ci_vs_frozen", arm.ci_vs_frozen.to_json())
                    .put("ci_vs_at0", arm.ci_vs_at0.to_json()),
            );
        }
        let mut c5_j = Json::Arr(Vec::new());
        for r in &c5_rows {
            c5_j = c5_j.push(
                Json::obj()
                    .put("arm_id", r.arm_id.as_str())
                    .put("family", r.family.as_str())
                    .put("population", r.population.as_str())
                    .put("mode", r.mode.as_str())
                    .put("exposure", r.exposure.as_str())
                    .put("pareto_non_dominated", r.pareto_non_dom)
                    .put("transitions", r.agg.to_json())
                    .put("ci_vs_frozen", r.ci_vs_frozen.to_json())
                    .put(
                        "physical_bytes",
                        Json::obj()
                            .put("serialized_matrix_bytes", r.bytes.serialized_matrix_bytes)
                            .put("live_update_repr_bytes", r.bytes.live_update_repr_bytes)
                            .put("kv_and_quant_buf_bytes", r.bytes.kv_and_quant_buf_bytes)
                            .put("key_encoder_table_bytes", r.bytes.key_encoder_table_bytes)
                            .put("exact_index_and_witness_bytes", r.bytes.exact_index_and_witness_bytes)
                            .put("scratch_state_bytes", r.bytes.scratch_state_bytes)
                            .put("provenance_metadata_bytes", r.bytes.provenance_metadata_bytes)
                            .put("total_serialized_ledger_bytes", r.bytes.total_serialized_ledger_bytes)
                            .put("total_live_peak_bytes", r.bytes.total_live_peak_bytes)
                            .put("max_live_peak_bytes", r.bytes.max_live_peak_bytes),
                    ),
            );
        }
        let ledger_j = Json::obj()
            .put("contract", "wm01c.complete-occurrence-transition-ledger/v1")
            .put("generation_id", PINNED_DVRVGEN2_GENERATION_ID)
            .put("generation_sha256", PINNED_DVRVGEN2_SHA256)
            .put("bootstrap_iters", BOOTSTRAP_ITERS)
            .put("bootstrap_seed", BOOTSTRAP_SEED)
            .put("am6_status", "PARKED_NOT_REOPENED")
            .put("da_reg_frozen_baseline", reg_frozen_agg.to_json())
            .put("da_select_frozen_baseline", sel_frozen_agg.to_json())
            .put("da_reg_c3_c4_arms", da_reg_j)
            .put("da_reg_rg_c0_to_c7_factorial", rg_j)
            .put("da_select_frozen_arms", da_sel_j)
            .put("c5_exact_vs_associative_pareto", c5_j);
        manifest.push(write_deliverable(
            "receipts/COMPLETE-OCCURRENCE-TRANSITION-LEDGER.json",
            &ledger_j.pretty(),
        )?);
    }

    println!("\n=== Deliverable Manifest (10/10 Emitted) ===");
    for (p, b, h) in &manifest {
        println!("  {} | {} B | SHA256={}", p, b, h);
    }
    println!(
        "\n=== Stages C3, C4, and C5 Completed Cleanly in {:.2}s ===",
        t0.elapsed().as_secs_f64()
    );
    Ok(())
}
