//! DV-WM-01C Stage C1 & C1-B: Demand-Driven Exact Attention, Zero-Copy Candidate Borrowing,
//! Lazy Parity Verification across 486 Authorized Docs, `W1_shortrun` Sub-Stage Timing
//! (`FastDoc + Reset < 2 ms` Target), Relationship Sufficiency Screening (`AQ-R0..R4`, `DD4`),
//! and Emission of All 6 Stage C1 Deliverables.
//!
//! Enforces Binding Refinements 1, 2, and 5 + StrictCrossBankComponentQuarantine:
//! - Zero access to `*fresh*`, `da_acq*`, `da_cal*`, `Atlas-Q`, `SciER`, or `M1_LLM_ASSISTED`.
//! - Prospective freeze discipline: screen `AQ-R0..R4` and `DD4` on `DA-REG (326)` first,
//!   freeze prospectively, then run ONE pass on `DA-SELECT (160)` explicitly labeling
//!   changed-policy arms as `EXPOSED_DEVELOPMENTAL_SELECT` with `B=2,000` paired grouped
//!   bootstrap (`seed=20261206`).

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::time::Instant;

use discovery_virus_wm_01c::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01c::acquisition::{AcquisitionRule, OperationalDocument};
use discovery_virus_wm_01c::consumers::{
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01c::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01c::demand_driven::{
    borrow_from_operational_doc, execute_demand_prepared, extract_borrowed_from_engine,
    profile_single_doc_demand, run_demand_on_text, AttentionExpenditureLedger, CapPolicy,
    CompactPostDecision, DemandConfig, DemandScratchArena, DemandSubStageTimings,
    RawSpanCountsSource, RelationshipTier, StoppingConfig,
};
use discovery_virus_wm_01c::eligibility::{
    EligibilityConfig, PostCorrectionCandidate, SelectivePolicy,
};
use discovery_virus_wm_01c::exact_register::{
    ExecutionMode, RegisterComparator, RegisterConfig,
};
use discovery_virus_wm_01c::frontier_and_eval::RidgeSystem;
use discovery_virus_wm_01c::head_abi::{ComposedCapsule, HeadSpecificUniverse};
use discovery_virus_wm_01c::json::Json;
use discovery_virus_wm_01c::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01c::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01c::lifecycle::{
    build_operational_document_from_frozen, execute_document_lifecycle,
    execute_document_lifecycle_fast, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01c::recognition::{ExactFrontendWorkspace, ExactRecognitionEngine};
use discovery_virus_wm_01c::regime::RegimePolicy;
use discovery_virus_wm_01c::sha256;
use discovery_virus_wm_01c::DVRVGEN2_FROZEN_BIN_PATH;

// ============================================================================
// 1. Zero-Overhead CountingAllocator (active ONLY during explicit allocation audit)
// ============================================================================

struct CountingAllocator;

static TRACK_ALLOC: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static DEALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static REALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
static LIVE_BYTES: AtomicI64 = AtomicI64::new(0);
static PEAK_LIVE_BYTES: AtomicI64 = AtomicI64::new(0);

#[inline(always)]
fn update_peak(v: i64) {
    let mut cur = PEAK_LIVE_BYTES.load(Ordering::Relaxed);
    while v > cur {
        match PEAK_LIVE_BYTES.compare_exchange_weak(cur, v, Ordering::Relaxed, Ordering::Relaxed) {
            Ok(_) => break,
            Err(a) => cur = a,
        }
    }
}

unsafe impl GlobalAlloc for CountingAllocator {
    #[inline]
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let p = System.alloc(layout);
        if TRACK_ALLOC.load(Ordering::Relaxed) && !p.is_null() {
            let sz = layout.size() as u64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(sz, Ordering::Relaxed);
            let nl = LIVE_BYTES.fetch_add(sz as i64, Ordering::Relaxed) + sz as i64;
            update_peak(nl);
        }
        p
    }
    #[inline]
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let p = System.alloc_zeroed(layout);
        if TRACK_ALLOC.load(Ordering::Relaxed) && !p.is_null() {
            let sz = layout.size() as u64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(sz, Ordering::Relaxed);
            let nl = LIVE_BYTES.fetch_add(sz as i64, Ordering::Relaxed) + sz as i64;
            update_peak(nl);
        }
        p
    }
    #[inline]
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        if TRACK_ALLOC.load(Ordering::Relaxed) {
            DEALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            LIVE_BYTES.fetch_sub(layout.size() as i64, Ordering::Relaxed);
        }
        System.dealloc(ptr, layout);
    }
    #[inline]
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let np = System.realloc(ptr, layout, new_size);
        if TRACK_ALLOC.load(Ordering::Relaxed) && !np.is_null() {
            REALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(new_size as u64, Ordering::Relaxed);
            let delta = new_size as i64 - layout.size() as i64;
            let nl = LIVE_BYTES.fetch_add(delta, Ordering::Relaxed) + delta;
            update_peak(nl);
        }
        np
    }
}

#[global_allocator]
static GLOBAL_ALLOC: CountingAllocator = CountingAllocator;

#[allow(dead_code)]
#[derive(Clone, Copy, Debug, Default)]
struct AllocDelta {
    alloc_calls: u64,
    dealloc_calls: u64,
    realloc_calls: u64,
    alloc_bytes: u64,
    peak_live_bytes: i64,
}

fn measure_alloc<T, F: FnOnce() -> T>(f: F) -> (T, AllocDelta) {
    TRACK_ALLOC.store(false, Ordering::SeqCst);
    ALLOC_CALLS.store(0, Ordering::SeqCst);
    DEALLOC_CALLS.store(0, Ordering::SeqCst);
    REALLOC_CALLS.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    LIVE_BYTES.store(0, Ordering::SeqCst);
    PEAK_LIVE_BYTES.store(0, Ordering::SeqCst);
    TRACK_ALLOC.store(true, Ordering::SeqCst);
    let out = f();
    TRACK_ALLOC.store(false, Ordering::SeqCst);
    (
        out,
        AllocDelta {
            alloc_calls: ALLOC_CALLS.load(Ordering::SeqCst),
            dealloc_calls: DEALLOC_CALLS.load(Ordering::SeqCst),
            realloc_calls: REALLOC_CALLS.load(Ordering::SeqCst),
            alloc_bytes: ALLOC_BYTES.load(Ordering::SeqCst),
            peak_live_bytes: PEAK_LIVE_BYTES.load(Ordering::SeqCst),
        },
    )
}

// ============================================================================
// 2. Constants, Firewall & Fast JSON Parser
// ============================================================================

const DA_REG_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_reg_operational.jsonl";
const DA_REG_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_reg_evaluator.jsonl";
const DA_SEL_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl";
const DA_SEL_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_select_evaluator.jsonl";
const OVERLAY_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";
const SHORTRUN_PATH: &str = r"C:\code land\clean-rust\docs\shortrun.md";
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
// 3. Strictly Isolated Post-Execution Evaluator & Paired Grouped Bootstrap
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
        pub joint_pred0: usize,
        pub joint_tp1: usize,
        pub joint_pred1: usize,
        pub joint_r: usize,
        pub joint_l: usize,
        pub joint_a: usize,
        pub joint_f: usize,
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
        pub exact_r: usize,
        pub exact_l: usize,
        pub exact_a: usize,
        pub exact_f: usize,
        pub joint_r: usize,
        pub joint_l: usize,
        pub joint_a: usize,
        pub joint_f: usize,
        pub yield_y: usize,
        pub damage_d: usize,
        pub net_tp: isize,
        pub net_fp: isize,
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
                .put("label", self.label.clone())
                .put("num_components", self.num_components)
                .put("iters", self.iters)
                .put("delta_joint_f1_pp_mean", self.delta_joint_f1_pp_mean)
                .put("ci95_low_pp", self.delta_joint_f1_pp_ci95.0)
                .put("ci95_high_pp", self.delta_joint_f1_pp_ci95.1)
                .put("prob_gt_0", self.prob_gt_0)
        }
    }

    pub fn score_compact_decisions(
        truth: &EvalDocTruth,
        total_p6: usize,
        decisions: &[CompactPostDecision],
    ) -> DocTransitionCounts {
        let post: Vec<PostCorrectionCandidate> = decisions
            .iter()
            .map(|d| d.to_post_correction_candidate())
            .collect();
        score_post_candidates(truth, total_p6, &post)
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
            if pc.frozen_disposition != pc.post_disposition {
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
            if j0 == Status::Tp {
                c.joint_tp0 += 1;
            }
            if j0 != Status::Neg {
                c.joint_pred0 += 1;
            }
            if j1 == Status::Tp {
                c.joint_tp1 += 1;
            }
            if j1 != Status::Neg {
                c.joint_pred1 += 1;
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
        let (mut et0, mut ep0, mut et1, mut ep1) = (0usize, 0usize, 0usize, 0usize);
        let (mut jt0, mut jp0, mut jt1, mut jp1) = (0usize, 0usize, 0usize, 0usize);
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
            jt0 += d.joint_tp0;
            jp0 += d.joint_pred0;
            jt1 += d.joint_tp1;
            jp1 += d.joint_pred1;
            m.joint_r += d.joint_r;
            m.joint_l += d.joint_l;
            m.joint_a += d.joint_a;
            m.joint_f += d.joint_f;
            m.intervened += d.intervened;
            m.disp_changed += d.disp_changed;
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
        m.joint_f1_0 = f1(jt0, jp0, m.gold_typed);
        m.joint_f1_1 = f1(jt1, jp1, m.gold_typed);
        m.yield_y = m.joint_r;
        m.damage_d = m.joint_l + m.joint_a;
        m.net_tp = m.joint_r as isize - m.joint_l as isize;
        m.net_fp = m.joint_a as isize - m.joint_f as isize;
        m
    }

    impl AggregateMetrics {
        pub fn to_json(&self) -> Json {
            Json::obj()
                .put("label", self.label.clone())
                .put("n_docs", self.n_docs)
                .put("exact_f1_0_pct", self.exact_f1_0 * 100.0)
                .put("exact_f1_1_pct", self.exact_f1_1 * 100.0)
                .put("joint_f1_0_pct", self.joint_f1_0 * 100.0)
                .put("joint_f1_1_pct", self.joint_f1_1 * 100.0)
                .put("delta_joint_f1_pp", (self.joint_f1_1 - self.joint_f1_0) * 100.0)
                .put("exact_a", self.exact_a)
                .put("joint_r", self.joint_r)
                .put("joint_l", self.joint_l)
                .put("joint_a", self.joint_a)
                .put("joint_f", self.joint_f)
                .put("yield_y", self.yield_y)
                .put("damage_d", self.damage_d)
                .put("net_tp", self.net_tp as i64)
                .put("net_fp", self.net_fp as i64)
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
        let mut rng = seed ^ 0x9E37_79B9_7F4A_7C15;
        let mut deltas = Vec::with_capacity(iters);
        let mut gt0 = 0usize;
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
            let d = (f1(s.jt1, s.jp1, s.gt) - f1(s.jt0, s.jp0, s.gt)) * 100.0;
            if d > 0.0 {
                gt0 += 1;
            }
            deltas.push(d);
        }
        deltas.sort_by(|a, b| a.total_cmp(b));
        let mean = deltas.iter().sum::<f64>() / deltas.len() as f64;
        let lo = deltas[(deltas.len() as f64 * 0.025) as usize];
        let hi = deltas[((deltas.len() as f64 * 0.975) as usize).min(deltas.len() - 1)];
        BootstrapCi {
            label: label.to_string(),
            num_components: k,
            iters,
            delta_joint_f1_pp_mean: mean,
            delta_joint_f1_pp_ci95: (lo, hi),
            prob_gt_0: gt0 as f64 / deltas.len() as f64,
        }
    }
}

// ============================================================================
// 4. Runtime Loading & Helper Functions
// ============================================================================

struct FrozenRuntime {
    sys: RidgeSystem,
    univ: HeadSpecificUniverse,
    cap: ComposedCapsule,
    tables_e3: KernelTables,
}

fn load_frozen_runtime() -> Result<FrozenRuntime, String> {
    let bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH)
        .map_err(|e| format!("read DVRVGEN2 {}: {e}", DVRVGEN2_FROZEN_BIN_PATH))?;
    if bytes.len() != EXPECTED_DVRVGEN2_BYTES {
        return Err(format!(
            "DVRVGEN2 size mismatch: expected {EXPECTED_DVRVGEN2_BYTES}, got {}",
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
        univ,
        cap,
        tables_e3,
    })
}

fn build_op_docs(
    rows: &[post_eval::RawOpDocRow],
    rt: &FrozenRuntime,
) -> Vec<OperationalDocument> {
    let mut fe = ExactFrontendWorkspace::new();
    let mut cache = SharedDocBaseUnaryCache::new();
    let mut out = Vec::with_capacity(rows.len());
    for r in rows {
        let doc = build_operational_document_from_frozen(
            r.doc_id.clone(),
            PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            PINNED_DVRVGEN2_SHA256.to_string(),
            r.text.clone(),
            r.sentence_spans.clone(),
            r.paragraph_spans.clone(),
            &rt.sys,
            &rt.cap,
            &rt.tables_e3,
            true,
            &mut fe,
            &mut cache,
        );
        out.push(doc);
    }
    out
}

fn median_p95(vals: &[f64]) -> (f64, f64, f64) {
    if vals.is_empty() {
        return (0.0, 0.0, 0.0);
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let p50 = if n % 2 == 1 {
        s[n / 2]
    } else {
        0.5 * (s[n / 2 - 1] + s[n / 2])
    };
    let p95 = s[((n - 1) * 95) / 100];
    let mean = s.iter().sum::<f64>() / n as f64;
    (p50, p95, mean)
}

#[derive(Clone, Debug, Default)]
struct ParityCheckSummary {
    arm_label: String,
    docs_checked: usize,
    candidates_checked: usize,
    disposition_mismatches: usize,
    prob_mismatches_gt_1e11: usize,
    mismatch_examples: Vec<String>,
}

impl ParityCheckSummary {
    fn to_json(&self) -> Json {
        Json::obj()
            .put("arm_label", self.arm_label.clone())
            .put("docs_checked", self.docs_checked)
            .put("candidates_checked", self.candidates_checked)
            .put("disposition_mismatches", self.disposition_mismatches)
            .put("prob_mismatches_gt_1e11", self.prob_mismatches_gt_1e11)
            .put("zero_diff_passed", self.disposition_mismatches == 0 && self.prob_mismatches_gt_1e11 == 0)
            .put(
                "mismatch_examples",
                Json::Arr(self.mismatch_examples.iter().map(|s| Json::Str(s.clone())).collect()),
            )
    }
}

fn verify_parity_against_phase_b(
    label: &str,
    docs: &[OperationalDocument],
    cap: &ComposedCapsule,
    mode: ExecutionMode,
    dd_cfg: &DemandConfig,
    ref_fast_mode: bool,
) -> Result<(ParityCheckSummary, AttentionExpenditureLedger), String> {
    let mut reg_cfg =
        RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
    reg_cfg.acq_cfg = dd_cfg.reg_cfg.acq_cfg;
    let sel_cfg = dd_cfg.sel_cfg;
    let mut arena = DemandScratchArena::new();
    let mut ledger = AttentionExpenditureLedger::default();
    let mut sum = ParityCheckSummary {
        arm_label: label.to_string(),
        ..Default::default()
    };

    for doc in docs {
        let ref_out = if ref_fast_mode {
            execute_document_lifecycle_fast(
                doc,
                cap,
                true,
                reg_cfg,
                sel_cfg,
                dd_cfg.regime_policy,
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256,
            )
        } else {
            execute_document_lifecycle(
                doc,
                cap,
                true,
                reg_cfg,
                sel_cfg,
                dd_cfg.regime_policy,
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256,
            )
        }
        .map_err(|e| format!("ref lifecycle {}: {e}", doc.doc_id))?;

        let ws = borrow_from_operational_doc(doc, &mut arena).map_err(|e| e.to_string())?;
        let raw_src = if dd_cfg.cap_policy == CapPolicy::BoundedCap1 {
            if ref_fast_mode {
                RawSpanCountsSource::None
            } else {
                RawSpanCountsSource::OperationalCandidates(&doc.candidates)
            }
        } else {
            RawSpanCountsSource::None
        };
        execute_demand_prepared(
            &ws,
            cap,
            true,
            dd_cfg,
            raw_src,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut ledger,
        )
        .map_err(|e| format!("demand {}: {e}", doc.doc_id))?;

        // Map admitted decisions by cand_idx and compare EVERY single candidate in doc!
        let mut dec_by_idx: BTreeMap<usize, CompactPostDecision> = BTreeMap::new();
        for &d in &arena.decisions {
            dec_by_idx.insert(d.cand_idx as usize, d);
        }
        sum.docs_checked += 1;
        for rc in &ref_out.post_candidates {
            sum.candidates_checked += 1;
            let (d_disp, d_tp) = match dec_by_idx.get(&rc.cand_idx) {
                Some(d) => (d.post_disposition, d.post_best_tp),
                None => (rc.frozen_disposition, rc.post_best_tp),
            };
            if d_disp != rc.post_disposition {
                sum.disposition_mismatches += 1;
                if sum.mismatch_examples.len() < 10 {
                    sum.mismatch_examples.push(format!(
                        "{}:cand={} ref={:?} dd={:?} surf={:?}",
                        doc.doc_id,
                        rc.cand_idx,
                        rc.post_disposition,
                        d_disp,
                        doc.candidates[rc.cand_idx].surface
                    ));
                }
            }
            if (d_tp - rc.post_best_tp).abs() > 1e-11 {
                sum.prob_mismatches_gt_1e11 += 1;
                if sum.mismatch_examples.len() < 10 {
                    sum.mismatch_examples.push(format!(
                        "{}:cand={} prob ref={:.6} dd={:.6}",
                        doc.doc_id, rc.cand_idx, rc.post_best_tp, d_tp
                    ));
                }
            }
        }

        arena.reset();
        arena.verify_clean().map_err(|e| e.to_string())?;
    }

    Ok((sum, ledger))
}

#[derive(Clone, Debug)]
struct ArmEvalResult {
    arm_id: String,
    exposure_label: String,
    changed_policy: bool,
    mode: ExecutionMode,
    overall: post_eval::AggregateMetrics,
    craft_exact_a: usize,
    doc_counts: Vec<post_eval::DocTransitionCounts>,
    ledger: AttentionExpenditureLedger,
}

fn evaluate_demand_arm(
    arm_id: &str,
    exposure_label: &str,
    changed_policy: bool,
    docs: &[OperationalDocument],
    truth: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
    dd_cfg: &DemandConfig,
) -> Result<ArmEvalResult, String> {
    let mut arena = DemandScratchArena::new();
    let mut ledger = AttentionExpenditureLedger::default();
    let mut doc_counts = Vec::with_capacity(docs.len());

    for doc in docs {
        let ws = borrow_from_operational_doc(doc, &mut arena).map_err(|e| e.to_string())?;
        let raw_src = if dd_cfg.cap_policy == CapPolicy::BoundedCap1 {
            RawSpanCountsSource::OperationalCandidates(&doc.candidates)
        } else {
            RawSpanCountsSource::None
        };
        execute_demand_prepared(
            &ws,
            cap,
            true,
            dd_cfg,
            raw_src,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut ledger,
        )
        .map_err(|e| format!("arm {arm_id} doc {}: {e}", doc.doc_id))?;

        let tr = truth
            .get(&doc.doc_id)
            .ok_or_else(|| format!("missing truth for {}", doc.doc_id))?;
        doc_counts.push(post_eval::score_compact_decisions(
            tr,
            doc.candidates.len(),
            &arena.decisions,
        ));
        arena.reset();
        arena.verify_clean().map_err(|e| e.to_string())?;
    }

    let overall = post_eval::aggregate_counts(arm_id, &doc_counts);
    let craft_exact_a: usize = doc_counts
        .iter()
        .filter(|d| d.source_stratum == "CRAFT_clean_6")
        .map(|d| d.exact_a)
        .sum();
    Ok(ArmEvalResult {
        arm_id: arm_id.to_string(),
        exposure_label: exposure_label.to_string(),
        changed_policy,
        mode: dd_cfg.reg_cfg.mode,
        overall,
        craft_exact_a,
        doc_counts,
        ledger,
    })
}

fn evaluate_frozen_dr0(
    docs: &[OperationalDocument],
    truth: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
) -> Result<Vec<post_eval::DocTransitionCounts>, String> {
    let reg_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr0FrozenBaseline,
        ExecutionMode::CausalPrefixOnly,
    );
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp0None);
    let mut counts = Vec::with_capacity(docs.len());
    for doc in docs {
        let out = execute_document_lifecycle(
            doc,
            cap,
            true,
            reg_cfg,
            sel_cfg,
            RegimePolicy::Rg0Unconditioned,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let tr = &truth[&doc.doc_id];
        counts.push(post_eval::score_post_candidates(
            tr,
            doc.candidates.len(),
            &out.post_candidates,
        ));
    }
    Ok(counts)
}

// ============================================================================
// 5. W1_shortrun Sub-Stage Timing & Zero-Copy Allocation Audit
// ============================================================================

#[allow(dead_code)]
#[derive(Clone, Debug, Default)]
struct ShortrunBenchSummary {
    doc_bytes: usize,
    p6_candidates: usize,
    admitted_survivors: usize,
    base_e3_p50_ms: f64,
    base_e3_p95_ms: f64,
    fastdoc_delta_p50_ms: f64,
    index_build_p50_ms: f64,
    lazy_acq_read_p50_ms: f64,
    elig_finalize_p50_ms: f64,
    reset_p50_ms: f64,
    fastdoc_plus_reset_p50_ms: f64,
    fastdoc_plus_reset_p95_ms: f64,
    dd3_cap3_total_p50_ms: f64,
    dd3_cap3_total_p95_ms: f64,
    dd3_cap2_total_p50_ms: f64,
    dd3_cap2_total_p95_ms: f64,
    dd2_aq_r0_total_p50_ms: f64,
    dd4_aq_r2_total_p50_ms: f64,
    phase_b_fast_total_p50_ms: f64,
    phase_b_fastdoc_only_p50_ms: f64,
    steady_state_dd3_alloc_calls: u64,
    steady_state_dd3_alloc_bytes: u64,
    steady_state_dd3_index_read_alloc_calls: u64,
    steady_state_dd3_index_read_alloc_bytes: u64,
    shortrun_e2e_parity_diffs: usize,
    shortrun_ledger: AttentionExpenditureLedger,
}

fn benchmark_w1_shortrun(rt: &FrozenRuntime) -> Result<ShortrunBenchSummary, String> {
    let text = fs::read_to_string(SHORTRUN_PATH)
        .map_err(|e| format!("read W1_shortrun {}: {e}", SHORTRUN_PATH))?;
    let mut engine = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let mut arena = DemandScratchArena::new();
    let cfg_cap3 = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let cfg_cap2 = DemandConfig::dd3_cap2_uncapped(ExecutionMode::OfflineSymmetric);
    let cfg_dd2 = DemandConfig::dd2_exact_surface(ExecutionMode::OfflineSymmetric);
    let cfg_dd4 = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric);

    // End-to-end zero-copy parity check on W1_shortrun against Phase B DR7_SP7_RG3
    let mut diag_fe = ExactFrontendWorkspace::new();
    let mut diag_cache = SharedDocBaseUnaryCache::new();
    let ref_doc = build_operational_document_from_frozen(
        "W1_shortrun".to_string(),
        PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        PINNED_DVRVGEN2_SHA256.to_string(),
        text.clone(),
        Vec::new(),
        Vec::new(),
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        true,
        &mut diag_fe,
        &mut diag_cache,
    );
    let ref_reg = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    );
    let ref_sel = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let ref_out = execute_document_lifecycle(
        &ref_doc,
        &rt.cap,
        true,
        ref_reg,
        ref_sel,
        RegimePolicy::Rg3ContinuousRegimeModulated,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
    )
    .map_err(|e| e.to_string())?;

    let mut parity_ledger = AttentionExpenditureLedger::default();
    let (e2e_decs, _) = run_demand_on_text(
        "W1_shortrun",
        &text,
        &rt.sys,
        &rt.cap,
        &mut engine,
        true,
        &cfg_cap3,
        &mut arena,
        &mut parity_ledger,
    )
    .map_err(|e| e.to_string())?;
    let mut dec_map: BTreeMap<usize, RecognitionDisposition> = BTreeMap::new();
    for d in &e2e_decs {
        dec_map.insert(d.cand_idx as usize, d.post_disposition);
    }
    let mut shortrun_e2e_diffs = 0usize;
    for rc in &ref_out.post_candidates {
        let got = dec_map
            .get(&rc.cand_idx)
            .copied()
            .unwrap_or(rc.frozen_disposition);
        if got != rc.post_disposition {
            shortrun_e2e_diffs += 1;
        }
    }

    // 5 warmups
    for _ in 0..5 {
        let _ = profile_single_doc_demand(
            "W1_shortrun",
            &text,
            &rt.sys,
            &rt.cap,
            &mut engine,
            &cfg_cap3,
            &mut arena,
        )
        .map_err(|e| e.to_string())?;
    }

    // Measure steady-state allocations AFTER warmup (zero capacity growth!)
    let mut alloc_ledger = AttentionExpenditureLedger::default();
    let (_, dd3_alloc_full) = measure_alloc(|| {
        let ws = extract_borrowed_from_engine(
            "W1_shortrun",
            &text,
            None,
            None,
            &rt.sys,
            &rt.cap,
            &engine.tables,
            true,
            &mut engine.frontend,
            &mut engine.ctx_scratch,
            &mut engine.scratch,
            &mut arena,
        )
        .unwrap();
        let raw_src = match ws.raw_spans {
            Some(s) => RawSpanCountsSource::CandidateSpans(s),
            None => RawSpanCountsSource::None,
        };
        let _ = execute_demand_prepared(
            &ws,
            &rt.cap,
            true,
            &cfg_cap3,
            raw_src,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut alloc_ledger,
        )
        .unwrap();
        arena.reset();
    });

    // Measure steady-state allocations of JUST IndexBuild + LazyAcq+Read + Elig + Reset (excluding frontend P6)
    let ws_warm = extract_borrowed_from_engine(
        "W1_shortrun",
        &text,
        None,
        None,
        &rt.sys,
        &rt.cap,
        &engine.tables,
        true,
        &mut engine.frontend,
        &mut engine.ctx_scratch,
        &mut engine.scratch,
        &mut arena,
    )
    .map_err(|e| e.to_string())?;
    let p6_cands = ws_warm.total_p6_candidates as usize;
    let admitted_surv = arena.candidates.len();
    let mut mem_only_ledger = AttentionExpenditureLedger::default();
    mem_only_ledger.fanout_samples.reserve(2048);
    let (_, dd3_alloc_mem_only) = measure_alloc(|| {
        let raw_src = match ws_warm.raw_spans {
            Some(s) => RawSpanCountsSource::CandidateSpans(s),
            None => RawSpanCountsSource::None,
        };
        let _ = execute_demand_prepared(
            &ws_warm,
            &rt.cap,
            true,
            &cfg_cap3,
            raw_src,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut mem_only_ledger,
        )
        .unwrap();
        arena.reset();
    });

    // 30 measured reps for sub-stage breakdown (DD3_CAP3 + AT1 + AT2)
    let reps = 30usize;
    let mut v_base = Vec::with_capacity(reps);
    let mut v_fd = Vec::with_capacity(reps);
    let mut v_idx = Vec::with_capacity(reps);
    let mut v_acq = Vec::with_capacity(reps);
    let mut v_elig = Vec::with_capacity(reps);
    let mut v_rst = Vec::with_capacity(reps);
    let mut v_fdrst = Vec::with_capacity(reps);
    let mut v_cap3 = Vec::with_capacity(reps);
    let mut v_cap2 = Vec::with_capacity(reps);
    let mut v_dd2 = Vec::with_capacity(reps);
    let mut v_dd4 = Vec::with_capacity(reps);
    let mut last_ledger = AttentionExpenditureLedger::default();

    for _ in 0..reps {
        let (t, led, kept): (DemandSubStageTimings, AttentionExpenditureLedger, usize) =
            profile_single_doc_demand(
                "W1_shortrun",
                &text,
                &rt.sys,
                &rt.cap,
                &mut engine,
                &cfg_cap3,
                &mut arena,
            )
            .map_err(|e| e.to_string())?;
        std::hint::black_box(kept);
        v_base.push(t.base_e3_ms);
        v_fd.push(t.fastdoc_delta_ms);
        v_idx.push(t.index_build_ms);
        v_acq.push(t.lazy_acq_read_ms);
        v_elig.push(t.elig_finalize_ms);
        v_rst.push(t.reset_ms);
        v_fdrst.push(t.fastdoc_plus_reset_ms);
        v_cap3.push(t.total_end_to_end_ms);
        last_ledger = led;

        // End-to-end DD3_CAP2
        let t0 = Instant::now();
        let mut l2 = AttentionExpenditureLedger::default();
        let ws2 = extract_borrowed_from_engine(
            "W1_shortrun",
            &text,
            None,
            None,
            &rt.sys,
            &rt.cap,
            &engine.tables,
            true,
            &mut engine.frontend,
            &mut engine.ctx_scratch,
            &mut engine.scratch,
            &mut arena,
        )
        .map_err(|e| e.to_string())?;
        let _ = execute_demand_prepared(
            &ws2,
            &rt.cap,
            true,
            &cfg_cap2,
            RawSpanCountsSource::None,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l2,
        )
        .map_err(|e| e.to_string())?;
        std::hint::black_box(arena.decisions.len());
        arena.reset();
        v_cap2.push(t0.elapsed().as_secs_f64() * 1000.0);

        // End-to-end DD2 (AQ-R0)
        let t0 = Instant::now();
        let mut l_dd2 = AttentionExpenditureLedger::default();
        let ws_d2 = extract_borrowed_from_engine(
            "W1_shortrun",
            &text,
            None,
            None,
            &rt.sys,
            &rt.cap,
            &engine.tables,
            true,
            &mut engine.frontend,
            &mut engine.ctx_scratch,
            &mut engine.scratch,
            &mut arena,
        )
        .map_err(|e| e.to_string())?;
        let _ = execute_demand_prepared(
            &ws_d2,
            &rt.cap,
            true,
            &cfg_dd2,
            RawSpanCountsSource::None,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l_dd2,
        )
        .map_err(|e| e.to_string())?;
        std::hint::black_box(arena.decisions.len());
        arena.reset();
        v_dd2.push(t0.elapsed().as_secs_f64() * 1000.0);

        // End-to-end DD4 (AQ0+AQ2+AQ7)
        let t0 = Instant::now();
        let mut l_dd4 = AttentionExpenditureLedger::default();
        let ws_d4 = extract_borrowed_from_engine(
            "W1_shortrun",
            &text,
            None,
            None,
            &rt.sys,
            &rt.cap,
            &engine.tables,
            true,
            &mut engine.frontend,
            &mut engine.ctx_scratch,
            &mut engine.scratch,
            &mut arena,
        )
        .map_err(|e| e.to_string())?;
        let _ = execute_demand_prepared(
            &ws_d4,
            &rt.cap,
            true,
            &cfg_dd4,
            RawSpanCountsSource::None,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l_dd4,
        )
        .map_err(|e| e.to_string())?;
        std::hint::black_box(arena.decisions.len());
        arena.reset();
        v_dd4.push(t0.elapsed().as_secs_f64() * 1000.0);
    }

    // Apples-to-apples Phase B fast operational comparator on same process (10 reps)
    let mut v_pb_total = Vec::with_capacity(10);
    let mut v_pb_mem = Vec::with_capacity(10);
    for _ in 0..10 {
        let t0 = Instant::now();
        let out = execute_document_lifecycle_fast(
            &ref_doc,
            &rt.cap,
            true,
            ref_reg,
            ref_sel,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        std::hint::black_box(out.post_candidates.len());
        let mem_ms = t0.elapsed().as_secs_f64() * 1000.0;
        v_pb_mem.push(mem_ms);
        v_pb_total.push(median_p95(&v_base).0 + mem_ms);
    }

    let (base_p50, base_p95, _) = median_p95(&v_base);
    let (fd_p50, _, _) = median_p95(&v_fd);
    let (idx_p50, _, _) = median_p95(&v_idx);
    let (acq_p50, _, _) = median_p95(&v_acq);
    let (elig_p50, _, _) = median_p95(&v_elig);
    let (rst_p50, _, _) = median_p95(&v_rst);
    let (fdrst_p50, fdrst_p95, _) = median_p95(&v_fdrst);
    let (cap3_p50, cap3_p95, _) = median_p95(&v_cap3);
    let (cap2_p50, cap2_p95, _) = median_p95(&v_cap2);
    let (dd2_p50, _, _) = median_p95(&v_dd2);
    let (dd4_p50, _, _) = median_p95(&v_dd4);
    let (pb_tot_p50, _, _) = median_p95(&v_pb_total);
    let (pb_mem_p50, _, _) = median_p95(&v_pb_mem);

    Ok(ShortrunBenchSummary {
        doc_bytes: text.len(),
        p6_candidates: p6_cands,
        admitted_survivors: admitted_surv,
        base_e3_p50_ms: base_p50,
        base_e3_p95_ms: base_p95,
        fastdoc_delta_p50_ms: fd_p50,
        index_build_p50_ms: idx_p50,
        lazy_acq_read_p50_ms: acq_p50,
        elig_finalize_p50_ms: elig_p50,
        reset_p50_ms: rst_p50,
        fastdoc_plus_reset_p50_ms: fdrst_p50,
        fastdoc_plus_reset_p95_ms: fdrst_p95,
        dd3_cap3_total_p50_ms: cap3_p50,
        dd3_cap3_total_p95_ms: cap3_p95,
        dd3_cap2_total_p50_ms: cap2_p50,
        dd3_cap2_total_p95_ms: cap2_p95,
        dd2_aq_r0_total_p50_ms: dd2_p50,
        dd4_aq_r2_total_p50_ms: dd4_p50,
        phase_b_fast_total_p50_ms: pb_tot_p50,
        phase_b_fastdoc_only_p50_ms: pb_mem_p50,
        steady_state_dd3_alloc_calls: dd3_alloc_full.alloc_calls,
        steady_state_dd3_alloc_bytes: dd3_alloc_full.alloc_bytes,
        steady_state_dd3_index_read_alloc_calls: dd3_alloc_mem_only.alloc_calls,
        steady_state_dd3_index_read_alloc_bytes: dd3_alloc_mem_only.alloc_bytes,
        shortrun_e2e_parity_diffs: shortrun_e2e_diffs,
        shortrun_ledger: last_ledger,
    })
}

// ============================================================================
// 6. Main Driver & Emission of All 6 Stage C1 Deliverables
// ============================================================================

fn main() -> Result<(), String> {
    let t_start = Instant::now();
    println!("=== DV-WM-01C Stage C1 & C1-B: Demand-Driven Exact Attention ===");

    // 1. Verify all SHA-256 hashes & firewall paths
    let _ = post_eval::verify_file_sha256(DA_REG_OP_PATH, EXPECTED_DA_REG_OP_SHA256)?;
    let _ = post_eval::verify_file_sha256(DA_REG_EV_PATH, EXPECTED_DA_REG_EV_SHA256)?;
    let _ = post_eval::verify_file_sha256(DA_SEL_OP_PATH, EXPECTED_DA_SEL_OP_SHA256)?;
    let _ = post_eval::verify_file_sha256(DA_SEL_EV_PATH, EXPECTED_DA_SEL_EV_SHA256)?;
    let _ = post_eval::verify_file_sha256(OVERLAY_PATH, EXPECTED_OVERLAY_SHA256)?;
    let rt = load_frozen_runtime()?;
    println!("[OK] DVRVGEN2 (877,755 B) & all 5 authorized JSONL SHA-256s verified.");

    // 2. Load 326 DA-REG + 160 clean DA-SELECT = 486 docs
    let (overlay, m1_stripped) = post_eval::load_overlay(OVERLAY_PATH)?;
    let (reg_rows, reg_quar) = post_eval::load_operational_jsonl(DA_REG_OP_PATH, "DA-REG")?;
    let (sel_rows, sel_quar) = post_eval::load_operational_jsonl(DA_SEL_OP_PATH, "DA-SELECT")?;
    let reg_truth = post_eval::load_evaluator_jsonl(DA_REG_EV_PATH, &overlay)?;
    let sel_truth = post_eval::load_evaluator_jsonl(DA_SEL_EV_PATH, &overlay)?;
    assert_eq!(reg_rows.len(), 326, "expected 326 DA-REG docs");
    assert_eq!(sel_rows.len(), 160, "expected 160 clean DA-SELECT docs");
    println!(
        "[OK] Loaded 486 authorized docs (DA-REG={} [quar={}], DA-SELECT={} [quar={}], M1 stripped={}).",
        reg_rows.len(),
        reg_quar,
        sel_rows.len(),
        sel_quar,
        m1_stripped
    );

    println!("[..] Building frozen DVRVGEN2 OperationalDocuments for 486 docs...");
    let reg_docs = build_op_docs(&reg_rows, &rt);
    let sel_docs = build_op_docs(&sel_rows, &rt);
    let mut all_docs = Vec::with_capacity(486);
    all_docs.extend_from_slice(&reg_docs);
    all_docs.extend_from_slice(&sel_docs);

    // 3. Exact Parity Verification across ALL 486 docs!
    println!("[..] Verifying 0-diff parity across ALL 486 docs (Offline + Causal)...");
    let cfg_cap3_off = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let cfg_cap3_cau = DemandConfig::dd3_cap3_exact(ExecutionMode::CausalPrefixOnly);
    let mut cfg_cap3_off_nostop = cfg_cap3_off;
    cfg_cap3_off_nostop.stopping = StoppingConfig::NONE;
    let cfg_cap2_off = DemandConfig::dd3_cap2_uncapped(ExecutionMode::OfflineSymmetric);
    let cfg_cap2_cau = DemandConfig::dd3_cap2_uncapped(ExecutionMode::CausalPrefixOnly);

    let (par_cap3_off, led_cap3_off_486) = verify_parity_against_phase_b(
        "DD3_CAP3_AT1_AT2_OFFLINE_vs_PHASEB_DR7_SP7_RG3_OFFLINE",
        &all_docs,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        &cfg_cap3_off,
        false,
    )?;
    let (par_cap3_cau, led_cap3_cau_486) = verify_parity_against_phase_b(
        "DD3_CAP3_AT1_AT2_CAUSAL_vs_PHASEB_DR7_SP7_RG3_CAUSAL",
        &all_docs,
        &rt.cap,
        ExecutionMode::CausalPrefixOnly,
        &cfg_cap3_cau,
        false,
    )?;
    let (par_cap3_off_nostop, led_cap3_off_nostop_486) = verify_parity_against_phase_b(
        "DD3_CAP3_NO_STOP_OFFLINE_vs_PHASEB_DR7_SP7_RG3_OFFLINE",
        &all_docs,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        &cfg_cap3_off_nostop,
        false,
    )?;
    let (par_cap2_off, led_cap2_off_486) = verify_parity_against_phase_b(
        "DD3_CAP2_UNCAPPED_OFFLINE_vs_PHASEB_DR7_SP7_RG3_OFFLINE",
        &all_docs,
        &rt.cap,
        ExecutionMode::OfflineSymmetric,
        &cfg_cap2_off,
        false,
    )?;
    let (par_cap2_cau, led_cap2_cau_486) = verify_parity_against_phase_b(
        "DD3_CAP2_UNCAPPED_CAUSAL_vs_PHASEB_DR7_SP7_RG3_CAUSAL",
        &all_docs,
        &rt.cap,
        ExecutionMode::CausalPrefixOnly,
        &cfg_cap2_cau,
        false,
    )?;

    println!(
        "  [PARITY 486] DD3_CAP3+AT1+AT2 OFFLINE: disp_diffs={}, prob_diffs={}",
        par_cap3_off.disposition_mismatches, par_cap3_off.prob_mismatches_gt_1e11
    );
    println!(
        "  [PARITY 486] DD3_CAP3+AT1+AT2 CAUSAL : disp_diffs={}, prob_diffs={}",
        par_cap3_cau.disposition_mismatches, par_cap3_cau.prob_mismatches_gt_1e11
    );
    println!(
        "  [PARITY 486] DD3_CAP3 NO_STOP OFFLINE: disp_diffs={}, prob_diffs={}",
        par_cap3_off_nostop.disposition_mismatches, par_cap3_off_nostop.prob_mismatches_gt_1e11
    );
    println!(
        "  [PARITY 486] DD3_CAP2 UNCAPPED OFFLINE vs CAP1 ref: disp_diffs={}, prob_diffs={}",
        par_cap2_off.disposition_mismatches, par_cap2_off.prob_mismatches_gt_1e11
    );
    println!(
        "  [PARITY 486] DD3_CAP2 UNCAPPED CAUSAL  vs CAP1 ref: disp_diffs={}, prob_diffs={}",
        par_cap2_cau.disposition_mismatches, par_cap2_cau.prob_mismatches_gt_1e11
    );
    for ex in par_cap3_off
        .mismatch_examples
        .iter()
        .chain(par_cap3_cau.mismatch_examples.iter())
    {
        println!("    MISMATCH: {ex}");
    }

    // 4. W1_shortrun sub-stage timing & zero-copy allocation audit
    println!("[..] Benchmarking W1_shortrun (5 warmups + 30 measured reps)...");
    let bench = benchmark_w1_shortrun(&rt)?;
    println!(
        "  [W1_shortrun] bytes={} p6={} admitted={} | e2e_parity_diffs={}",
        bench.doc_bytes, bench.p6_candidates, bench.admitted_survivors, bench.shortrun_e2e_parity_diffs
    );
    println!(
        "  [W1_shortrun] Base E3 p50={:.3} ms (p95={:.3}) | FastDoc delta={:.3} ms | Reset={:.4} ms | FastDoc+Reset={:.3} ms (p95={:.3} ms) [target <2.0 ms]",
        bench.base_e3_p50_ms,
        bench.base_e3_p95_ms,
        bench.fastdoc_delta_p50_ms,
        bench.reset_p50_ms,
        bench.fastdoc_plus_reset_p50_ms,
        bench.fastdoc_plus_reset_p95_ms,
    );
    println!(
        "  [W1_shortrun] IndexBuild={:.3} ms | LazyAcq+Read={:.3} ms | Elig={:.3} ms | Full DD3_CAP3={:.3} ms (p95={:.3}) | Full DD3_CAP2={:.3} ms | DD2={:.3} ms | DD4={:.3} ms",
        bench.index_build_p50_ms,
        bench.lazy_acq_read_p50_ms,
        bench.elig_finalize_p50_ms,
        bench.dd3_cap3_total_p50_ms,
        bench.dd3_cap3_total_p95_ms,
        bench.dd3_cap2_total_p50_ms,
        bench.dd2_aq_r0_total_p50_ms,
        bench.dd4_aq_r2_total_p50_ms,
    );
    println!(
        "  [W1_shortrun] Steady-state DD3 mem-only allocs: calls={} bytes={} | Phase B mem-only p50={:.3} ms",
        bench.steady_state_dd3_index_read_alloc_calls,
        bench.steady_state_dd3_index_read_alloc_bytes,
        bench.phase_b_fastdoc_only_p50_ms,
    );

    // 5. Screen AQ-R0..R4 & DD4 strictly on DA-REG (326) FIRST (Prospective Freeze!)
    println!("[..] Screening AQ-R0..R4 & DD4 strictly on DA-REG (326)...");
    let reg_dr0_counts = evaluate_frozen_dr0(&reg_docs, &reg_truth, &rt.cap)?;
    let reg_arms_spec: Vec<(&str, bool, DemandConfig)> = vec![
        (
            "AQ_R0_DD2_EXACT_SURFACE_OFFLINE",
            true,
            DemandConfig::for_tier(
                RelationshipTier::AqR0ExactSurface,
                CapPolicy::UncappedCap0,
                ExecutionMode::OfflineSymmetric,
            ),
        ),
        (
            "AQ_R1_EXACT_PLUS_CONTRADICTION_OFFLINE",
            true,
            DemandConfig::for_tier(
                RelationshipTier::AqR1ExactPlusContradiction,
                CapPolicy::UncappedCap0,
                ExecutionMode::OfflineSymmetric,
            ),
        ),
        (
            "AQ_R2_DD4_EXACT_ALIAS_CONTRADICTION_OFFLINE",
            true,
            DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric),
        ),
        (
            "AQ_R3_DD3_CAP3_FULL_EXACT_OFFLINE",
            false,
            DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric),
        ),
        (
            "AQ_R3_DD3_CAP2_UNCAPPED_OFFLINE",
            false,
            DemandConfig::dd3_cap2_uncapped(ExecutionMode::OfflineSymmetric),
        ),
        (
            "AQ_R4_PROGRESSIVE_DEMAND_OFFLINE",
            true,
            DemandConfig::for_tier(
                RelationshipTier::AqR4ProgressiveDemandDriven,
                CapPolicy::UncappedCap0,
                ExecutionMode::OfflineSymmetric,
            ),
        ),
        (
            "AQ_R0_DD2_EXACT_SURFACE_CAUSAL",
            true,
            DemandConfig::for_tier(
                RelationshipTier::AqR0ExactSurface,
                CapPolicy::UncappedCap0,
                ExecutionMode::CausalPrefixOnly,
            ),
        ),
        (
            "AQ_R2_DD4_EXACT_ALIAS_CONTRADICTION_CAUSAL",
            true,
            DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::CausalPrefixOnly),
        ),
        (
            "AQ_R3_DD3_CAP3_FULL_EXACT_CAUSAL",
            false,
            DemandConfig::dd3_cap3_exact(ExecutionMode::CausalPrefixOnly),
        ),
    ];

    let mut reg_results = Vec::new();
    for (id, chg, cfg) in &reg_arms_spec {
        let res = evaluate_demand_arm(id, "DA_REG_SCREENING", *chg, &reg_docs, &reg_truth, &rt.cap, cfg)?;
        println!(
            "  [DA-REG 326] {:44} | J_F1={:.2}% (d={:+.2}pp, r={}, l={}, a={}, f={}, D={}) | rels={} posts={}",
            res.arm_id,
            res.overall.joint_f1_1 * 100.0,
            (res.overall.joint_f1_1 - res.overall.joint_f1_0) * 100.0,
            res.overall.joint_r,
            res.overall.joint_l,
            res.overall.joint_a,
            res.overall.joint_f,
            res.overall.damage_d,
            res.ledger.relationships_derived_on_demand,
            res.ledger.postings_examined,
        );
        reg_results.push(res);
    }

    // Prospective Freeze: freeze the exact hierarchy AQ-R0..R4 + DD3_CAP3/CAP2 + DD4 for ONE evaluation on DA-SELECT (160)
    println!("[..] Running SINGLE prospectively frozen evaluation on DA-SELECT (160)...");
    let sel_dr0_counts = evaluate_frozen_dr0(&sel_docs, &sel_truth, &rt.cap)?;
    let mut sel_results = Vec::new();
    for (id, chg, cfg) in &reg_arms_spec {
        let exp_lbl = if *chg {
            "EXPOSED_DEVELOPMENTAL_SELECT"
        } else if *id == "AQ_R3_DD3_CAP2_UNCAPPED_OFFLINE" {
            "EXACT_CAP0_UNCAPPED_POLICY"
        } else {
            "EXACT_IMPLEMENTATION_PARITY"
        };
        let res = evaluate_demand_arm(id, exp_lbl, *chg, &sel_docs, &sel_truth, &rt.cap, cfg)?;
        println!(
            "  [DA-SEL 160] {:44} [{:28}] | J_F1={:.2}% (d={:+.2}pp, r={}, l={}, a={}, f={}, D={}, CRAFT_a={}) | rels={} posts={}",
            res.arm_id,
            res.exposure_label,
            res.overall.joint_f1_1 * 100.0,
            (res.overall.joint_f1_1 - res.overall.joint_f1_0) * 100.0,
            res.overall.joint_r,
            res.overall.joint_l,
            res.overall.joint_a,
            res.overall.joint_f,
            res.overall.damage_d,
            res.craft_exact_a,
            res.ledger.relationships_derived_on_demand,
            res.ledger.postings_examined,
        );
        sel_results.push(res);
    }

    // Paired grouped bootstrap (B=2000, seed=20261206) vs Frozen Base AND vs DD3_CAP3_FULL_EXACT_OFFLINE
    let reg_ref_idx = reg_results
        .iter()
        .position(|r| r.arm_id == "AQ_R3_DD3_CAP3_FULL_EXACT_OFFLINE")
        .unwrap();
    let sel_ref_idx = sel_results
        .iter()
        .position(|r| r.arm_id == "AQ_R3_DD3_CAP3_FULL_EXACT_OFFLINE")
        .unwrap();

    let mut reg_boot_vs_base = Vec::new();
    let mut reg_boot_vs_full = Vec::new();
    for r in &reg_results {
        reg_boot_vs_base.push(post_eval::grouped_component_bootstrap(
            &format!("{}_vs_FROZEN", r.arm_id),
            &reg_dr0_counts,
            &r.doc_counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        ));
        reg_boot_vs_full.push(post_eval::grouped_component_bootstrap(
            &format!("{}_vs_DD3_CAP3", r.arm_id),
            &reg_results[reg_ref_idx].doc_counts,
            &r.doc_counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        ));
    }

    let mut sel_boot_vs_base = Vec::new();
    let mut sel_boot_vs_full = Vec::new();
    for r in &sel_results {
        sel_boot_vs_base.push(post_eval::grouped_component_bootstrap(
            &format!("{}_vs_FROZEN", r.arm_id),
            &sel_dr0_counts,
            &r.doc_counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        ));
        sel_boot_vs_full.push(post_eval::grouped_component_bootstrap(
            &format!("{}_vs_DD3_CAP3", r.arm_id),
            &sel_results[sel_ref_idx].doc_counts,
            &r.doc_counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        ));
    }

    // 6. Emit ALL 6 Stage C1 Deliverables!
    let ws_root = PathBuf::from(WORKSPACE_ROOT);
    let contracts_dir = ws_root.join("contracts");
    let reports_dir = ws_root.join("reports");
    let receipts_dir = ws_root.join("receipts");
    fs::create_dir_all(&contracts_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&reports_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&receipts_dir).map_err(|e| e.to_string())?;

    // Deliverable 4: receipts/LAZY-ACQUISITION-PARITY-RECEIPT.json
    let parity_json = Json::obj()
        .put("contract", "wm01c.lazy-acquisition-parity-receipt/v1")
        .put("campaign", "discovery-virus-wm-01c-integrity-and-economics-of-experience-v01")
        .put("generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put("authorized_docs_checked", 486usize)
        .put("da_reg_docs", 326usize)
        .put("da_select_docs", 160usize)
        .put("quarantined_craft_docs_excluded", sel_quar)
        .put("re2_m1_llm_edges_stripped", m1_stripped)
        .put("dd3_cap3_at1_at2_offline_parity", par_cap3_off.to_json())
        .put("dd3_cap3_at1_at2_causal_parity", par_cap3_cau.to_json())
        .put("dd3_cap3_no_stop_offline_parity", par_cap3_off_nostop.to_json())
        .put("dd3_cap2_uncapped_offline_vs_cap1_ref", par_cap2_off.to_json())
        .put("dd3_cap2_uncapped_causal_vs_cap1_ref", par_cap2_cau.to_json())
        .put("w1_shortrun_zero_copy_e2e_parity_diffs", bench.shortrun_e2e_parity_diffs)
        .put(
            "overall_exact_parity_verdict",
            if par_cap3_off.disposition_mismatches == 0
                && par_cap3_off.prob_mismatches_gt_1e11 == 0
                && par_cap3_cau.disposition_mismatches == 0
                && par_cap3_cau.prob_mismatches_gt_1e11 == 0
                && bench.shortrun_e2e_parity_diffs == 0
            {
                "PASS_ZERO_DIFF_486_OFFLINE_AND_CAUSAL"
            } else {
                "FAIL_DIFF_DETECTED"
            },
        );
    let p_parity = receipts_dir.join("LAZY-ACQUISITION-PARITY-RECEIPT.json");
    fs::write(&p_parity, parity_json.pretty()).map_err(|e| e.to_string())?;

    // Deliverable 6: receipts/ACQUISITION-EXPENDITURE-LEDGER.json
    let mut reg_arm_jsons = Vec::new();
    for (idx, r) in reg_results.iter().enumerate() {
        let regret_pp = (reg_results[reg_ref_idx].overall.joint_f1_1 - r.overall.joint_f1_1) * 100.0;
        reg_arm_jsons.push(
            Json::obj()
                .put("arm_id", r.arm_id.clone())
                .put("exposure_label", r.exposure_label.clone())
                .put("changed_policy", r.changed_policy)
                .put("mode", r.mode.as_str())
                .put("metrics", r.overall.to_json())
                .put("point_regret_vs_dd3_cap3_pp", regret_pp)
                .put("bootstrap_vs_frozen", reg_boot_vs_base[idx].to_json())
                .put("bootstrap_vs_dd3_cap3", reg_boot_vs_full[idx].to_json())
                .put("expenditure_ledger", r.ledger.to_json()),
        );
    }
    let mut sel_arm_jsons = Vec::new();
    for (idx, r) in sel_results.iter().enumerate() {
        let regret_pp = (sel_results[sel_ref_idx].overall.joint_f1_1 - r.overall.joint_f1_1) * 100.0;
        sel_arm_jsons.push(
            Json::obj()
                .put("arm_id", r.arm_id.clone())
                .put("exposure_label", r.exposure_label.clone())
                .put("changed_policy", r.changed_policy)
                .put("mode", r.mode.as_str())
                .put("metrics", r.overall.to_json())
                .put("craft_clean_6_added_exact_fp", r.craft_exact_a)
                .put("point_regret_vs_dd3_cap3_pp", regret_pp)
                .put("bootstrap_vs_frozen", sel_boot_vs_base[idx].to_json())
                .put("bootstrap_vs_dd3_cap3", sel_boot_vs_full[idx].to_json())
                .put("expenditure_ledger", r.ledger.to_json()),
        );
    }
    let ledger_json = Json::obj()
        .put("contract", "wm01c.acquisition-expenditure-ledger/v1")
        .put("campaign", "discovery-virus-wm-01c-integrity-and-economics-of-experience-v01")
        .put("bootstrap_iters", BOOTSTRAP_ITERS)
        .put("bootstrap_seed", BOOTSTRAP_SEED)
        .put(
            "w1_shortrun_preliminary_timing",
            Json::obj()
                .put("doc_bytes", bench.doc_bytes)
                .put("p6_candidates", bench.p6_candidates)
                .put("admitted_survivors", bench.admitted_survivors)
                .put("base_e3_p50_ms", bench.base_e3_p50_ms)
                .put("base_e3_p95_ms", bench.base_e3_p95_ms)
                .put("fastdoc_delta_p50_ms", bench.fastdoc_delta_p50_ms)
                .put("index_build_p50_ms", bench.index_build_p50_ms)
                .put("lazy_acq_read_p50_ms", bench.lazy_acq_read_p50_ms)
                .put("elig_finalize_p50_ms", bench.elig_finalize_p50_ms)
                .put("reset_p50_ms", bench.reset_p50_ms)
                .put("fastdoc_plus_reset_p50_ms", bench.fastdoc_plus_reset_p50_ms)
                .put("fastdoc_plus_reset_p95_ms", bench.fastdoc_plus_reset_p95_ms)
                .put("fastdoc_plus_reset_target_ms", 2.0)
                .put("fastdoc_plus_reset_pass", bench.fastdoc_plus_reset_p50_ms < 2.0)
                .put("dd3_cap3_total_p50_ms", bench.dd3_cap3_total_p50_ms)
                .put("dd3_cap3_total_p95_ms", bench.dd3_cap3_total_p95_ms)
                .put("dd3_cap2_total_p50_ms", bench.dd3_cap2_total_p50_ms)
                .put("dd3_cap2_total_p95_ms", bench.dd3_cap2_total_p95_ms)
                .put("dd2_aq_r0_total_p50_ms", bench.dd2_aq_r0_total_p50_ms)
                .put("dd4_aq_r2_total_p50_ms", bench.dd4_aq_r2_total_p50_ms)
                .put("phase_b_mem_only_p50_ms", bench.phase_b_fastdoc_only_p50_ms)
                .put("steady_state_dd3_full_alloc_calls", bench.steady_state_dd3_alloc_calls)
                .put("steady_state_dd3_full_alloc_bytes", bench.steady_state_dd3_alloc_bytes)
                .put("steady_state_dd3_mem_only_alloc_calls", bench.steady_state_dd3_index_read_alloc_calls)
                .put("steady_state_dd3_mem_only_alloc_bytes", bench.steady_state_dd3_index_read_alloc_bytes)
                .put("shortrun_expenditure_ledger", bench.shortrun_ledger.to_json()),
        )
        .put("corpus_486_dd3_cap3_at1_at2_offline_ledger", led_cap3_off_486.to_json())
        .put("corpus_486_dd3_cap3_at1_at2_causal_ledger", led_cap3_cau_486.to_json())
        .put("corpus_486_dd3_cap3_no_stop_offline_ledger", led_cap3_off_nostop_486.to_json())
        .put("corpus_486_dd3_cap2_uncapped_offline_ledger", led_cap2_off_486.to_json())
        .put("corpus_486_dd3_cap2_uncapped_causal_ledger", led_cap2_cau_486.to_json())
        .put("da_reg_326_screening_arms", Json::Arr(reg_arm_jsons))
        .put("da_select_160_frozen_arms", Json::Arr(sel_arm_jsons));
    let p_ledger = receipts_dir.join("ACQUISITION-EXPENDITURE-LEDGER.json");
    fs::write(&p_ledger, ledger_json.pretty()).map_err(|e| e.to_string())?;

    // Deliverable 1: contracts/DEMAND-DRIVEN-INDEX-SPECIFICATION.md
    let mut spec_md = String::new();
    writeln!(&mut spec_md, "# Demand-Driven Index Specification (`DD1..DD4`, `AT1`, `AT2`)").unwrap();
    writeln!(&mut spec_md).unwrap();
    writeln!(&mut spec_md, "- **Campaign:** `discovery-virus-wm-01c-integrity-and-economics-of-experience-v01`").unwrap();
    writeln!(&mut spec_md, "- **Stage:** C1 (`src/demand_driven/mod.rs`)").unwrap();
    writeln!(&mut spec_md, "- **Parent Sensing:** Frozen `DVRVGEN2` (`877,755` B, SHA-256 `{PINNED_DVRVGEN2_SHA256}`), `RV_E3` (`DenseHybrid`), deferral ON (`tau_defer = 0.40`).").unwrap();
    writeln!(&mut spec_md, "- **Binding Refinements:** Refinement 1 (Zero-copy `DD1`, `FastDoc + Reset < 2 ms`), Refinement 2 (Exact lossless `AT2_EXACT_ELIGIBILITY_EXIT`), Refinement 5 (`DA-SELECT` single-pass exposure discipline).").unwrap();
    writeln!(&mut spec_md).unwrap();
    writeln!(&mut spec_md, "## 1. Zero-Copy `DD1` Observation Representation & Reusable Arena").unwrap();
    writeln!(&mut spec_md, "- **`BorrowedCandidate`:** Flat `Copy` struct (`{} B`) referencing `&'a str` slices directly in the source document via checked `u32` byte offsets (`start_byte`, `end_byte`) and token offsets (`tok_start`, `tok_end`). Contains **ZERO owned `String` fields and ZERO heap `Vec` pointers**.", std::mem::size_of::<discovery_virus_wm_01c::demand_driven::BorrowedCandidate>()).unwrap();
    writeln!(&mut spec_md, "- **Rejected-Span Bypass:** During integrated Pass 1 (`extract_borrowed_from_engine`), the ~92% `P6` spans failing `q < tau_exist (0.24)` are never materialized into `BorrowedCandidate`, never interned, and never written to postings.").unwrap();
    writeln!(&mut spec_md, "- **`SurfaceInterner`:** Contiguous flat `bytes: Vec<u8>` arena + `(u32, u32)` span table + power-of-two open-addressed hash table with **exact byte equality verification** (100% immune to 64-bit hash collisions) and O(active keys) `dirty_slots` reset retaining full capacity across documents.").unwrap();
    writeln!(&mut spec_md, "- **Postings Layout:**").unwrap();
    writeln!(&mut spec_md, "  - `OfflineSymmetric`: Contiguous position-sorted Compressed Sparse Row (`CsrPostings`: `offsets: Vec<u32>` + `entries: Vec<WitnessHandle>`), built in 2 linear passes with zero per-key `Vec` allocations.").unwrap();
    writeln!(&mut spec_md, "  - `CausalPrefixOnly`: Strictly streaming flat intrusive `SlabPostings` (`head`, `tail`, `nodes`), O(1) append after target evaluation, zero future visibility, zero per-key `Vec` allocations.").unwrap();
    writeln!(&mut spec_md, "- **Compact Inline Buckets (`CompactKeyBucket`):** Inline `[CompactWitnessSlot; 4]` and `[CompactHypSlot; 4]` cover `DR7` (`R=4, max_hyp=4, COMPETING_PRESERVING, max_keys=512`) with **zero per-bucket heap allocations**.").unwrap();
    writeln!(&mut spec_md, "- **Reset Contract (`DemandScratchArena::reset`):** Clears all vectors while retaining capacity (`free()` churn = 0 in steady state) and fail-closed verifies `active_keys == 0 && active_witnesses == 0`.").unwrap();
    writeln!(&mut spec_md).unwrap();
    writeln!(&mut spec_md, "## 2. Candidate Organizations (`DD1..DD4`) & Cap Policies (`CAP2` vs `CAP3`)").unwrap();
    writeln!(&mut spec_md, "| Organization | Active Rules | Cap Policy | Policy Class |").unwrap();
    writeln!(&mut spec_md, "|---|---|---|---|").unwrap();
    writeln!(&mut spec_md, "| `DD1` | Zero-copy borrowed workspace + arena | — | Exact infrastructure |").unwrap();
    writeln!(&mut spec_md, "| `DD2` | `AQ0` exact-surface CSR postings | `CAP2` | Changed policy (`EXPOSED_DEVELOPMENTAL_SELECT`) |").unwrap();
    writeln!(&mut spec_md, "| `DD3_CAP3` | Full `AQ0..AQ7` lazy factorized | `CAP3` (`BoundedCap1`: 48/576/24/128 + `DR7`) | **Exact implementation parity (`0` diffs vs `DR7_SP7_RG3`)** |").unwrap();
    writeln!(&mut spec_md, "| `DD3_CAP2` | Full `AQ0..AQ7` lazy factorized | `CAP2` (`UncappedCap0`: no pair caps, retains `DR7`) | Exact uncapped lazy semantics |").unwrap();
    writeln!(&mut spec_md, "| `DD4` | Narrow `AQ0 + AQ2 + AQ7` lazy | `CAP2` | Changed policy (`EXPOSED_DEVELOPMENTAL_SELECT`) |").unwrap();
    writeln!(&mut spec_md).unwrap();
    writeln!(&mut spec_md, "## 3. Exact Lossless Stopping Contracts (`AT1` & `AT2`)").unwrap();
    writeln!(&mut spec_md, "- **`AT2_EXACT_ELIGIBILITY_EXIT` (Provably Lossless):** Evaluated on frozen Pass-1 scores *before* touching any posting list or deriving any relationship. Exits immediately with `Delta == 0` iff `SP0`, or `!admitted_post_bc1 && !can_rescue_admission`, or `EntityOutOfOntology && !allow_ooo_override`, or (`SP4/SP5/SP7` with `!enable_contradictory_override` and confident `EntityTyped` satisfying `best_tp >= preserve_tp_floor + regime.preserve_floor_shift || margin >= preserve_margin_floor`).").unwrap();
    writeln!(&mut spec_md, "- **`AT1_EMPTY_BUCKET_EXIT` (Provably Lossless):** Returns `Delta == 0` immediately when no posting or neighbor exists for the target's active interned keys.").unwrap();
    writeln!(&mut spec_md).unwrap();
    writeln!(&mut spec_md, "## 4. Preliminary `W1_shortrun` Sub-Stage Performance (`5 warmups + 30 reps`)").unwrap();
    writeln!(&mut spec_md, "- Document: `docs/shortrun.md` (`{} B`, `{}` P6 candidates, `{}` admitted survivors)", bench.doc_bytes, bench.p6_candidates, bench.admitted_survivors).unwrap();
    writeln!(&mut spec_md, "- `Base E3` (`RV_E3` DenseHybrid): **p50 = {:.3} ms** (p95 = {:.3} ms)", bench.base_e3_p50_ms, bench.base_e3_p95_ms).unwrap();
    writeln!(&mut spec_md, "- `FastDoc` delta (zero-copy `DD1`): **p50 = {:.3} ms**", bench.fastdoc_delta_p50_ms).unwrap();
    writeln!(&mut spec_md, "- `Reset` (capacity-retaining arena clear): **p50 = {:.4} ms**", bench.reset_p50_ms).unwrap();
    writeln!(&mut spec_md, "- **`FastDoc + Reset`: p50 = {:.3} ms (p95 = {:.3} ms) vs `< 2.0 ms` target -> {}**", bench.fastdoc_plus_reset_p50_ms, bench.fastdoc_plus_reset_p95_ms, if bench.fastdoc_plus_reset_p50_ms < 2.0 { "PASS" } else { "FAIL" }).unwrap();
    writeln!(&mut spec_md, "- `IndexBuild`: p50 = {:.3} ms | `LazyAcq+Read`: p50 = {:.3} ms | `Elig+Finalize`: p50 = {:.3} ms", bench.index_build_p50_ms, bench.lazy_acq_read_p50_ms, bench.elig_finalize_p50_ms).unwrap();
    writeln!(&mut spec_md, "- Full end-to-end `DD3_CAP3 + AT1 + AT2`: **p50 = {:.3} ms** (p95 = {:.3} ms) | `DD3_CAP2`: **p50 = {:.3} ms** | `DD2`: **{:.3} ms** | `DD4`: **{:.3} ms**", bench.dd3_cap3_total_p50_ms, bench.dd3_cap3_total_p95_ms, bench.dd3_cap2_total_p50_ms, bench.dd2_aq_r0_total_p50_ms, bench.dd4_aq_r2_total_p50_ms).unwrap();
    writeln!(&mut spec_md, "- Steady-state memory-stage (`IndexBuild + LazyAcq + Read + Elig + Reset`) heap allocations after warmup: **{} calls, {} bytes** (vs Phase B `execute_document_lifecycle_fast` mem-only p50 = {:.3} ms).", bench.steady_state_dd3_index_read_alloc_calls, bench.steady_state_dd3_index_read_alloc_bytes, bench.phase_b_fastdoc_only_p50_ms).unwrap();
    fs::write(contracts_dir.join("DEMAND-DRIVEN-INDEX-SPECIFICATION.md"), spec_md)
        .map_err(|e| e.to_string())?;

    // Deliverable 3: contracts/SPAN-HANDLE-AND-PROVENANCE-CONTRACT.md
    let mut handle_md = String::new();
    writeln!(&mut handle_md, "# Span Handle, UTF-8 Boundary, and Provenance Contract (`DD1`)").unwrap();
    writeln!(&mut handle_md).unwrap();
    writeln!(&mut handle_md, "## 1. Checked `u32` Span & Handle Representation").unwrap();
    writeln!(&mut handle_md, "- **`WitnessHandle(pub u32)`:** Dense 0-based index into `DemandScratchArena::candidates`. `WitnessHandle::EMPTY = WitnessHandle(u32::MAX)` is reserved as sentinel. `WitnessHandle::try_from_usize(idx)` fails closed with `DemandError::CandidateIndexOverflow` for any `idx >= u32::MAX as usize`.").unwrap();
    writeln!(&mut handle_md, "- **Checked Byte & Token Offsets:** All document lengths, byte offsets (`start_byte`, `end_byte`), token indices (`tok_start`, `tok_end`), and interner byte offsets pass through `checked_u32(field, value)` returning `DemandError::SpanOffsetOverflow` if `> u32::MAX`.").unwrap();
    writeln!(&mut handle_md, "- **UTF-8 Boundary Safety:** Every admitted candidate span is validated at ingestion via `validate_utf8_span(text, start_byte, end_byte)` confirming `start <= end <= text.len()` AND `text.is_char_boundary(start)` AND `text.is_char_boundary(end)`. Non-character boundaries fail closed with `DemandError::InvalidUtf8Boundary`.").unwrap();
    writeln!(&mut handle_md, "- **Zero-Copy Borrow Provenance:** `BorrowedCandidate::surface<'a>(&self, text: &'a str) -> &'a str` borrows directly from the immutable document slice without allocating any `String`.").unwrap();
    writeln!(&mut handle_md).unwrap();
    writeln!(&mut handle_md, "## 2. Hash-Collision & Cross-Document Leakage Safety").unwrap();
    writeln!(&mut handle_md, "- **Exact Byte Verification:** `SurfaceInterner` probes open-addressed slots by 64-bit FNV-1a+SplitMix64 hash AND verifies `&self.bytes[start..start+len] == probe_bytes` on every match. Adversarial 100% hash collision unit test (`interner_is_immune_to_64bit_hash_collisions_and_resets_cleanly`) verifies zero false merges.").unwrap();
    writeln!(&mut handle_md, "- **Generation Binding:** `execute_demand_prepared` fails closed with `DemandError::GenerationMismatch` unless `generation_id == DVRVGEN2` and `generation_sha256 == {PINNED_DVRVGEN2_SHA256}`.").unwrap();
    writeln!(&mut handle_md, "- **Anti-Self-Reinforcement & Causal Guards:** Every lazily retrieved witness is runtime-verified against `w.cand_idx != target.cand_idx`, `!w.overlaps(target)`, and (in `CausalPrefixOnly`) `w.end_byte <= target.start_byte` (`DemandError::SelfOrOverlapLeak` / `DemandError::CausalOrderViolation`).").unwrap();
    writeln!(&mut handle_md, "- **Cross-Document Reset Proof:** `DemandScratchArena::verify_clean()` asserts `active_keys == 0 && active_witnesses == 0` and empty interners/candidates after every document reset.").unwrap();
    fs::write(
        contracts_dir.join("SPAN-HANDLE-AND-PROVENANCE-CONTRACT.md"),
        handle_md,
    )
    .map_err(|e| e.to_string())?;

    // Deliverable 2: reports/EXACT-RELATIONSHIP-FACTORIZATION-REPORT.md
    let (f_mean_486, f_p50_486, f_p95_486, f_p99_486, f_max_486) = led_cap3_off_486.fanout_quantiles();
    let (f_mean_ns, f_p50_ns, f_p95_ns, f_p99_ns, f_max_ns) = led_cap3_off_nostop_486.fanout_quantiles();
    let mut fact_md = String::new();
    writeln!(&mut fact_md, "# Exact Relationship Factorization & Lazy Parity Report (`Stage C1`)").unwrap();
    writeln!(&mut fact_md).unwrap();
    writeln!(&mut fact_md, "## 1. Exact Factorization of `AQ0..AQ7` Without All-Pairs Materialization").unwrap();
    writeln!(&mut fact_md, "| Rule | Phase B Eager Formulation | Stage C1 Demand-Driven Factorization | Complexity per Eligible Target |").unwrap();
    writeln!(&mut fact_md, "|---|---|---|---|").unwrap();
    writeln!(&mut fact_md, "| `AQ0` | Eager `BTreeMap<&str, Vec<usize>>` + all-pairs emit | Interned `exact_surf_id` -> `CsrPostings` (`Offline`) / `SlabPostings` (`Causal`) | O(postings for key) |").unwrap();
    writeln!(&mut fact_md, "| `AQ1` | Eager `BTreeMap<String, Vec<usize>>` + all-pairs emit | Interned `lower_surf_id` -> `CsrPostings` / `SlabPostings`, skip exact surface match | O(postings for lower key) |").unwrap();
    writeln!(&mut fact_md, "| `AQ2a` | O(N^2) sentence pair scan | Position-sorted local neighbor scan within `+-6 B` in same sentence | O(1) local neighbors |").unwrap();
    writeln!(&mut fact_md, "| `AQ2b` | `BTreeMap<String, Vec>` acronym x multi-cap product | Compact unique witness acronym / multi-cap key tables + CSR postings | O(unique matching alias keys) |").unwrap();
    writeln!(&mut fact_md, "| `AQ2c` | `BTreeMap<String, Vec>` surname x single-cap product | Interned `surname_id` -> `surname_full_csr` / `single_cap_csr` | O(postings for surname) |").unwrap();
    writeln!(&mut fact_md, "| `AQ3` | O(N^2) sentence pair scan | Position-sorted local neighbor scan within `+-24 B` in same sentence | O(1) local neighbors |").unwrap();
    writeln!(&mut fact_md, "| `AQ4` | O(N log N) containment (always skipped in register) | Pruned identically (`0` edges materialized) | O(0) |").unwrap();
    writeln!(&mut fact_md, "| `AQ5` | `BTreeMap<String, Vec>` + `BTreeSet<&str>` per pair | Interned `head_first_id`/`head_last_id` CSR + zero-alloc stack subphrase check | O(head postings) |").unwrap();
    writeln!(&mut fact_md, "| `AQ6` | O(128^2) with `BTreeSet<u32>` per candidate | Factorized by `head_norm: u32` (exact identity `hi == hj`) + `[u32; 4]` stack window | O(log W + same-head entries) |").unwrap();
    writeln!(&mut fact_md, "| `AQ7` | Second eager pass over all `AQ0..AQ3` edges | Computed inline on-the-fly during enabled `AQ0..AQ3` probes; **needs ZERO excluded channels** | O(0) extra lookups |").unwrap();
    writeln!(&mut fact_md).unwrap();
    writeln!(&mut fact_md, "## 2. Exact 486-Document Parity Verification (`DA-REG 326` + `DA-SELECT 160`)").unwrap();
    writeln!(&mut fact_md, "| Verification Pair | Docs | Candidates Checked | Disposition Diffs | Prob Diffs (`>1e-11`) | Verdict |").unwrap();
    writeln!(&mut fact_md, "|---|---:|---:|---:|---:|---|").unwrap();
    for p in [&par_cap3_off, &par_cap3_cau, &par_cap3_off_nostop, &par_cap2_off, &par_cap2_cau] {
        writeln!(
            &mut fact_md,
            "| `{}` | {} | {} | {} | {} | {} |",
            p.arm_label,
            p.docs_checked,
            p.candidates_checked,
            p.disposition_mismatches,
            p.prob_mismatches_gt_1e11,
            if p.disposition_mismatches == 0 && p.prob_mismatches_gt_1e11 == 0 {
                "ZERO_DIFF"
            } else {
                "DIFF_DETECTED"
            }
        )
        .unwrap();
    }
    writeln!(&mut fact_md, "- End-to-end zero-copy `ExactRecognitionEngine` -> `DD3_CAP3 + AT1 + AT2` on `W1_shortrun`: **{} decision diffs**.", bench.shortrun_e2e_parity_diffs).unwrap();
    writeln!(&mut fact_md).unwrap();
    writeln!(&mut fact_md, "## 3. Exact Stopping Expenditure Reduction (`486` Docs, `DD3_CAP3` Offline)").unwrap();
    writeln!(&mut fact_md, "| Metric | `DD3_CAP3` (No Stop) | `DD3_CAP3 + AT1 + AT2` | Reduction |").unwrap();
    writeln!(&mut fact_md, "|---|---:|---:|---:|").unwrap();
    writeln!(&mut fact_md, "| Total P6 candidates | {} | {} | — |", led_cap3_off_nostop_486.total_p6_candidates, led_cap3_off_486.total_p6_candidates).unwrap();
    writeln!(&mut fact_md, "| Admitted lookup attempts | {} | {} | — |", led_cap3_off_nostop_486.lookup_attempts, led_cap3_off_486.lookup_attempts).unwrap();
    writeln!(&mut fact_md, "| `AT2_EXACT_ELIGIBILITY_EXIT` skips | {} | {} ({:.2}% of admitted) | Lossless 0-diff |", led_cap3_off_nostop_486.at2_exact_eligibility_exits, led_cap3_off_486.at2_exact_eligibility_exits, 100.0 * led_cap3_off_486.at2_exact_eligibility_exits as f64 / led_cap3_off_486.lookup_attempts.max(1) as f64).unwrap();
    writeln!(&mut fact_md, "| `AT1_EMPTY_BUCKET_EXIT` skips | {} | {} | Lossless 0-diff |", led_cap3_off_nostop_486.at1_empty_bucket_exits, led_cap3_off_486.at1_empty_bucket_exits).unwrap();
    writeln!(&mut fact_md, "| Postings entries examined | {} | {} | {:.2}x fewer |", led_cap3_off_nostop_486.postings_examined, led_cap3_off_486.postings_examined, led_cap3_off_nostop_486.postings_examined as f64 / led_cap3_off_486.postings_examined.max(1) as f64).unwrap();
    writeln!(&mut fact_md, "| Relationships derived on demand | {} | {} | {:.2}x fewer |", led_cap3_off_nostop_486.relationships_derived_on_demand, led_cap3_off_486.relationships_derived_on_demand, led_cap3_off_nostop_486.relationships_derived_on_demand as f64 / led_cap3_off_486.relationships_derived_on_demand.max(1) as f64).unwrap();
    writeln!(&mut fact_md, "| Lookup fanout (mean / p50 / p95 / p99 / max) | {:.2} / {} / {} / {} / {} | {:.2} / {} / {} / {} / {} | — |", f_mean_ns, f_p50_ns, f_p95_ns, f_p99_ns, f_max_ns, f_mean_486, f_p50_486, f_p95_486, f_p99_486, f_max_486).unwrap();
    writeln!(&mut fact_md, "| Corrections applied / Dispositions changed | {} / {} | {} / {} | Identical |", led_cap3_off_nostop_486.corrections_applied, led_cap3_off_nostop_486.dispositions_changed, led_cap3_off_486.corrections_applied, led_cap3_off_486.dispositions_changed).unwrap();
    writeln!(&mut fact_md).unwrap();
    writeln!(&mut fact_md, "## 4. Verification of `AQ7` Channel Dependency (`DD4` = `AQ0 + AQ2 + AQ7`)").unwrap();
    writeln!(&mut fact_md, "- In `acquisition/mod.rs` (lines 1463-1498), `AQ7` inspects only links already produced by active rules within `{{AQ0, AQ1, AQ2, AQ3}}` and flags conflicting frozen Pass-1 dispositions.").unwrap();
    writeln!(&mut fact_md, "- Therefore, `DD4` (`AQ0 + AQ2 + AQ7`) derives `AQ7` strictly inline on `AQ0` and `AQ2` links with **zero dependence on excluded channels (`AQ1`, `AQ3`, `AQ4`, `AQ5`, `AQ6`)**.").unwrap();
    writeln!(&mut fact_md, "- Note also: under `SP7`, `has_aq7_conflict` is only consulted as an extra abstention trigger under `SP4`; under `SP7`, competing hypotheses are enforced via the target's bucket `competing_hypotheses` and read-bundle `second_sup / best_sup >= conflict_ratio`.").unwrap();
    fs::write(
        reports_dir.join("EXACT-RELATIONSHIP-FACTORIZATION-REPORT.md"),
        fact_md,
    )
    .map_err(|e| e.to_string())?;

    // Deliverable 5: reports/RELATIONSHIP-SUFFICIENCY-ATLAS.md
    let mut atlas_md = String::new();
    writeln!(&mut atlas_md, "# Relationship Sufficiency Atlas (`AQ-R0..R4` & `DD2..DD4`)").unwrap();
    writeln!(&mut atlas_md).unwrap();
    writeln!(&mut atlas_md, "- **Protocol (Binding Refinement 5):** All relationship tiers (`AQ-R0..R4`) and `DD4` were screened strictly on `DA-REG (326)` (`226 GUM + 100 LitBank`), frozen prospectively, and evaluated **once** on clean `DA-SELECT (160)` (`154 Re-DocRED + 6 CRAFT`; 4 tainted CRAFT excluded; 1,285 Re2 M1 edges stripped).").unwrap();
    writeln!(&mut atlas_md, "- **Exposure Discipline:** Exact-parity arms (`DD3_CAP3`, `0` diffs vs Phase B `DR7_SP7_RG3`) cannot overfit; all changed-policy arms (`DD2/AQ-R0`, `AQ-R1`, `DD4/AQ-R2`, `AQ-R4`) are explicitly labeled **`EXPOSED_DEVELOPMENTAL_SELECT`** until Phase E `DA-FRESH`.").unwrap();
    writeln!(&mut atlas_md, "- **Bootstrap:** Paired independent document-component bootstrap, `B = 2,000`, `seed = 20261206`.").unwrap();
    writeln!(&mut atlas_md).unwrap();

    writeln!(&mut atlas_md, "## 1. Screening on `DA-REG (326)` (Prospective Selection Split)").unwrap();
    writeln!(&mut atlas_md, "| Arm | Mode | J_F1 (%) | dJ vs Frozen (pp) | 95% CI vs Frozen | Regret vs `DD3_CAP3` (pp) | `r / l / a / f` | `D` | Postings | Rels Derived |").unwrap();
    writeln!(&mut atlas_md, "|---|---|---:|---:|---|---:|---|---:|---:|---:|").unwrap();
    for (idx, r) in reg_results.iter().enumerate() {
        let reg_pp = (reg_results[reg_ref_idx].overall.joint_f1_1 - r.overall.joint_f1_1) * 100.0;
        let b = &reg_boot_vs_base[idx];
        writeln!(
            &mut atlas_md,
            "| `{}` | {} | {:.2} | {:+.2} | [{:+.2}, {:+.2}] | {:+.3} | {}/{}/{}/{} | {} | {} | {} |",
            r.arm_id,
            if r.mode == ExecutionMode::OfflineSymmetric { "Offline" } else { "Causal" },
            r.overall.joint_f1_1 * 100.0,
            (r.overall.joint_f1_1 - r.overall.joint_f1_0) * 100.0,
            b.delta_joint_f1_pp_ci95.0,
            b.delta_joint_f1_pp_ci95.1,
            reg_pp,
            r.overall.joint_r,
            r.overall.joint_l,
            r.overall.joint_a,
            r.overall.joint_f,
            r.overall.damage_d,
            r.ledger.postings_examined,
            r.ledger.relationships_derived_on_demand,
        )
        .unwrap();
    }
    writeln!(&mut atlas_md).unwrap();

    writeln!(&mut atlas_md, "## 2. Single-Pass Frozen Evaluation on `DA-SELECT (160)`").unwrap();
    writeln!(&mut atlas_md, "| Arm | Exposure Label | J_F1 (%) | dJ vs Frozen (pp) | 95% CI vs Frozen | Regret vs `DD3_CAP3` (pp) | 95% CI vs `DD3_CAP3` | `r / l / a / f` | `D` | CRAFT FP+ | Postings | Rels |").unwrap();
    writeln!(&mut atlas_md, "|---|---|---:|---:|---|---:|---|---|---:|---:|---:|---:|").unwrap();
    for (idx, r) in sel_results.iter().enumerate() {
        let reg_pp = (sel_results[sel_ref_idx].overall.joint_f1_1 - r.overall.joint_f1_1) * 100.0;
        let bf = &sel_boot_vs_base[idx];
        let br = &sel_boot_vs_full[idx];
        writeln!(
            &mut atlas_md,
            "| `{}` | `{}` | {:.2} | {:+.2} | [{:+.2}, {:+.2}] | {:+.3} | [{:+.3}, {:+.3}] | {}/{}/{}/{} | {} | {} | {} | {} |",
            r.arm_id,
            r.exposure_label,
            r.overall.joint_f1_1 * 100.0,
            (r.overall.joint_f1_1 - r.overall.joint_f1_0) * 100.0,
            bf.delta_joint_f1_pp_ci95.0,
            bf.delta_joint_f1_pp_ci95.1,
            reg_pp,
            br.delta_joint_f1_pp_ci95.0,
            br.delta_joint_f1_pp_ci95.1,
            r.overall.joint_r,
            r.overall.joint_l,
            r.overall.joint_a,
            r.overall.joint_f,
            r.overall.damage_d,
            r.craft_exact_a,
            r.ledger.postings_examined,
            r.ledger.relationships_derived_on_demand,
        )
        .unwrap();
    }
    writeln!(&mut atlas_md).unwrap();
    writeln!(&mut atlas_md, "## 3. Rule-Level Demand Derivation Breakdown (`DD3_CAP3 + AT1 + AT2` Offline, 486 Docs)").unwrap();
    writeln!(&mut atlas_md, "| Rule | Derived On-Demand (`486` Docs) | Share (%) |").unwrap();
    writeln!(&mut atlas_md, "|---|---:|---:|").unwrap();
    let tot_rel = led_cap3_off_486.relationships_derived_on_demand.max(1) as f64;
    for r in AcquisitionRule::ALL {
        let cnt = led_cap3_off_486.relationships_derived_by_rule[r as usize];
        writeln!(
            &mut atlas_md,
            "| `{}` | {} | {:.2}% |",
            r.as_str(),
            cnt,
            100.0 * cnt as f64 / tot_rel
        )
        .unwrap();
    }
    fs::write(reports_dir.join("RELATIONSHIP-SUFFICIENCY-ATLAS.md"), atlas_md)
        .map_err(|e| e.to_string())?;

    // Check JSON file sizes <= 2 MiB
    for p in [&p_parity, &p_ledger] {
        let sz = fs::metadata(p).map_err(|e| e.to_string())?.len();
        if sz > 2 * 1024 * 1024 {
            return Err(format!("JSON deliverable {} exceeds 2 MiB: {} B", p.display(), sz));
        }
        println!("[OK] Emitted {} ({} bytes <= 2 MiB)", p.display(), sz);
    }

    println!(
        "[DONE] Stage C1 & C1-B finished in {:.2} s.",
        t_start.elapsed().as_secs_f64()
    );
    Ok(())
}
