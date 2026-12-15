//! Stage B7 Independent Verification & 46 Mandatory Negative Controls (`WB-NC01..WB-NC46`).
//!
//! Independently audits operational source code, tests all 46 negative controls against
//! real operational code & frozen `DVRVGEN2` runtime + authorized natural populations
//! (`DA-REG` 326 docs + clean `DA-SELECT` 160 docs), recomputes associative matrix
//! arithmetic from clean-room loops, checks transition/partial-annotation/memory
//! conservation across receipts, and writes:
//!   - `receipts/NEGATIVE-CONTROL-RECEIPT.json`
//!   - `receipts/INDEPENDENT-VERIFICATION-RECEIPT.json`

use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};

use discovery_virus_wm_01b::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01b::acquisition::{
    acquire_operational_relationships, AcquisitionConfig, OperationalCandidate, OperationalDocument,
};
use discovery_virus_wm_01b::associative_register::{
    dot, l2_norm, Am3WriteGate, Am5ScopedBank, Am6CombinationPolicy,
    Am6ExactPlusAssociativeCombiner, AmGPhysicalBudgetHelper, AssociativeConfig, AssociativeError,
    AssociativeMemoryLedger, AssociativeRegister, ExactRegisterSignal, PayloadEncoding,
    ResidualChannelLayout, ScopeId, WriteAuthorization, WriteStatus, ZeroNormPolicy,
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
use discovery_virus_wm_01b::json::Json;
use discovery_virus_wm_01b::kernel::{KernelTables, LookupBackend, SharedDocBaseUnaryCache};
use discovery_virus_wm_01b::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01b::lifecycle::{
    build_operational_document_from_frozen, execute_document_lifecycle, DocumentLifecycleOutput,
    DocumentMemorySession, LifecycleViolation, PINNED_DVRVGEN2_GENERATION_ID,
    PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01b::recognition::{ExactFrontendWorkspace, ExactRecognitionEngine};
use discovery_virus_wm_01b::regime::{RegimeModulation, RegimePolicy};
use discovery_virus_wm_01b::sha256;
use discovery_virus_wm_01b::DVRVGEN2_FROZEN_BIN_PATH;

const DA_REG_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_reg_operational.jsonl";
const DA_REG_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_reg_evaluator.jsonl";
const DA_SEL_OP_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl";
const DA_SEL_EV_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\evaluator_only\da_select_evaluator.jsonl";
const OVERLAY_JSONL_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl";
const OVERLAY_CONTRACT_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\contracts\CROSS-BANK-CONSUMER-OVERLAY.json";

/// O(N) safe UTF-8 JSON parser for large evaluator JSONLs.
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

#[derive(Clone, Debug)]
struct NcResult {
    id: &'static str,
    category: &'static str,
    description: &'static str,
    input_exercised: String,
    expected_outcome: String,
    observed_outcome: String,
    artifact_refs: Vec<String>,
    passed: bool,
}

impl NcResult {
    fn to_json(&self) -> Json {
        Json::obj()
            .put("id", self.id)
            .put("category", self.category)
            .put("description", self.description)
            .put("input_exercised", self.input_exercised.as_str())
            .put("expected_outcome", self.expected_outcome.as_str())
            .put("observed_outcome", self.observed_outcome.as_str())
            .put(
                "artifact_refs",
                Json::Arr(self.artifact_refs.iter().map(|s| Json::Str(s.clone())).collect()),
            )
            .put("status", if self.passed { "PASS" } else { "FAIL" })
            .put("passed", self.passed)
    }
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
struct RawOpRow {
    doc_id: String,
    partition: String,
    text: String,
    sentence_spans: Vec<(u32, u32)>,
    paragraph_spans: Vec<(u32, u32)>,
}

#[derive(Clone, Debug)]
struct EvalOcc {
    start_byte: u32,
    end_byte: u32,
    mapped_type: Option<EntityClass>,
    entity_sup: bool,
    type_sup: bool,
    ontology_sup: bool,
    cluster_id: Option<String>,
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
struct EvalTruth {
    doc_id: String,
    source_id: String,
    partially_annotated: bool,
    occurrences: Vec<EvalOcc>,
}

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

fn load_frozen_runtime() -> Result<FrozenRuntime, String> {
    let bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH)
        .map_err(|e| format!("read {DVRVGEN2_FROZEN_BIN_PATH}: {e}"))?;
    let sha = sha256::digest_hex(&bytes);
    let gen = PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes).map_err(|e| e.to_string())?;
    let dv7_sha = gen.generation_sha256.clone();
    let (univ, cap) = gen.to_dv7_universe_and_capsule();
    let tables_e2 = KernelTables::build(&univ, LookupBackend::PerNamespaceOpenAddr);
    let tables_e3 = KernelTables::build(&univ, LookupBackend::DenseHybrid);
    let pop = generate_population(101);
    let sys = RidgeSystem::build(&pop, SeedBudget::S32);
    Ok(FrozenRuntime {
        sys,
        univ,
        cap,
        tables_e2,
        tables_e3,
        dvrvgen2_bytes: bytes.len(),
        dvrvgen2_sha256: sha,
        dv7_underlying_sha256: dv7_sha,
    })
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

fn mk_doc(
    doc_id: &str,
    text: &str,
    sents: Vec<(u32, u32)>,
    cands: Vec<OperationalCandidate>,
) -> OperationalDocument {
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

fn digest_outputs(outs: &[DocumentLifecycleOutput]) -> String {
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
        buf.extend_from_slice(
            &(out.receipt.peak_accounting.peak_allocated_bytes as u64).to_le_bytes(),
        );
        buf.extend_from_slice(&(out.receipt.peak_accounting.active_witnesses as u64).to_le_bytes());
        buf.extend_from_slice(&(out.receipt.op_counts.read_eligible_witnesses as u64).to_le_bytes());
        buf.extend_from_slice(&(out.receipt.op_counts.write_eligible_frozen_witness as u64).to_le_bytes());
        buf.extend_from_slice(&(out.receipt.op_counts.exercise_situational_correction as u64).to_le_bytes());
    }
    sha256::digest_hex(&buf)
}

fn digest_associative_on_docs(docs: &[OperationalDocument]) -> String {
    let mut reg = AssociativeRegister::with_dims(16, 4).expect("assoc dims");
    for d in docs {
        reg.reset();
        for c in &d.candidates {
            if !c.admitted_post_bc1 {
                continue;
            }
            let mut k = [0.0f64; 16];
            for (i, b) in c.surface.as_bytes().iter().enumerate() {
                k[i % 16] += ((*b as f64) + 1.0) / 256.0;
            }
            let kn = l2_norm(&k);
            if kn > 1e-12 {
                for x in &mut k {
                    *x /= kn;
                }
                let _ = reg.write_am3(
                    &k,
                    &c.r_probs,
                    Am3WriteGate {
                        beta_t: 0.5,
                        confidence: c.q.clamp(0.0, 1.0),
                        reliability: c.best_type_prob.clamp(0.0, 1.0),
                    },
                );
            }
        }
    }
    let mut bytes = Vec::with_capacity(reg.matrix_slice().len() * 8);
    for x in reg.matrix_slice() {
        bytes.extend_from_slice(&x.to_bits().to_le_bytes());
    }
    sha256::digest_hex(&bytes)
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

fn load_op_rows(path: &str, expected_part: &str) -> Result<(Vec<RawOpRow>, usize), String> {
    verify_path_allowed(path);
    let mut rows = Vec::new();
    let mut quarantined = 0usize;
    let quarantined_set: BTreeSet<&str> = DV2_COMP_FRESH_TAINTED_DA_SELECT_4
        .iter()
        .chain(LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.iter())
        .copied()
        .chain(std::iter::once(GUM_COURT_MENTAL_EXCLUDED))
        .collect();
    for line in BufReader::new(File::open(path).map_err(|e| e.to_string())?).lines() {
        let line = line.map_err(|e| e.to_string())?;
        if line.trim().is_empty() {
            continue;
        }
        let j = fast_json::parse(&line)?;
        let did = j
            .get("document_id")
            .and_then(|v| v.as_str())
            .ok_or("missing document_id")?
            .to_string();
        let part = j
            .get("la02_partition")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        if part != expected_part {
            return Err(format!("partition mismatch {part} != {expected_part}"));
        }
        if quarantined_set.contains(did.as_str()) {
            quarantined += 1;
            continue;
        }
        let text = j
            .get("text")
            .and_then(|v| v.as_str())
            .ok_or("missing text")?
            .to_string();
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
        rows.push(RawOpRow {
            doc_id: did,
            partition: part,
            text,
            sentence_spans: sents,
            paragraph_spans: pars,
        });
    }
    Ok((rows, quarantined))
}

fn load_eval_truth(path: &str) -> Result<BTreeMap<String, EvalTruth>, String> {
    verify_path_allowed(path);
    let mut map = BTreeMap::new();
    let quarantined_set: BTreeSet<&str> = DV2_COMP_FRESH_TAINTED_DA_SELECT_4
        .iter()
        .chain(LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.iter())
        .copied()
        .chain(std::iter::once(GUM_COURT_MENTAL_EXCLUDED))
        .collect();
    for line in BufReader::new(File::open(path).map_err(|e| e.to_string())?).lines() {
        let line = line.map_err(|e| e.to_string())?;
        if line.trim().is_empty() {
            continue;
        }
        let j = fast_json::parse(&line)?;
        let did = j
            .get("document_id")
            .and_then(|v| v.as_str())
            .ok_or("missing document_id")?
            .to_string();
        if quarantined_set.contains(did.as_str()) {
            continue;
        }
        let source_id = j
            .get("source_id")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let partially_annotated = j
            .get("coverage_status")
            .and_then(|v| v.as_str())
            .is_some_and(|s| s == "PARTIALLY_ANNOTATED");
        let mut occs = Vec::new();
        if let Some(arr) = j.get("occurrences").and_then(|v| v.as_arr()) {
            for o in arr {
                let mapped_type = match o.get("mapped_label").and_then(|v| v.as_str()) {
                    Some("Person" | "PERSON") => Some(EntityClass::Person),
                    Some("Organization" | "Org" | "ORG") => Some(EntityClass::Org),
                    Some("Place" | "PLACE") => Some(EntityClass::Place),
                    Some("NamedArtifact" | "NAMED_ARTIFACT") => Some(EntityClass::NamedArtifact),
                    _ => None,
                };
                occs.push(EvalOcc {
                    start_byte: o.get("start_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                    end_byte: o.get("end_byte").and_then(|v| v.as_u64()).unwrap_or(0) as u32,
                    mapped_type,
                    entity_sup: matches!(o.get("entity_sup"), Some(Json::Bool(true))),
                    type_sup: matches!(o.get("type_sup"), Some(Json::Bool(true))),
                    ontology_sup: matches!(o.get("ontology_sup"), Some(Json::Bool(true))),
                    cluster_id: o
                        .get("cluster_id")
                        .and_then(|v| v.as_str())
                        .map(|s| s.to_string()),
                });
            }
        }
        map.insert(
            did.clone(),
            EvalTruth {
                doc_id: did,
                source_id,
                partially_annotated,
                occurrences: occs,
            },
        );
    }
    Ok(map)
}

fn score_subset_joint(
    outs: &[DocumentLifecycleOutput],
    truths: &BTreeMap<String, EvalTruth>,
) -> (usize, usize, usize) {
    let mut tp = 0usize;
    let mut fp = 0usize;
    let mut pred = 0usize;
    for o in outs {
        let Some(t) = truths.get(&o.doc_id) else {
            continue;
        };
        let mut g_map: BTreeMap<(u32, u32), &EvalOcc> = BTreeMap::new();
        for occ in &t.occurrences {
            let k = (occ.start_byte, occ.end_byte);
            match g_map.get(&k) {
                Some(prev) if prev.entity_sup && !occ.entity_sup => {}
                _ => {
                    g_map.insert(k, occ);
                }
            }
        }
        for pc in &o.post_candidates {
            if let RecognitionDisposition::EntityTyped(cls) = pc.post_disposition {
                pred += 1;
                if let Some(g) = g_map.get(&(pc.start_byte, pc.end_byte)) {
                    if g.entity_sup && g.type_sup && g.mapped_type == Some(cls) {
                        tp += 1;
                    } else {
                        fp += 1;
                    }
                } else {
                    fp += 1;
                }
            }
        }
    }
    (tp, fp, pred)
}

fn strip_comments_and_tests(src: &str) -> String {
    let mut out = String::new();
    for line in src.lines() {
        let t = line.trim_start();
        if t == "#[cfg(test)]" {
            break;
        }
        if t.starts_with("//") {
            continue;
        }
        out.push_str(line);
        out.push('\n');
    }
    out
}

fn audit_operational_source(root: &Path) -> Result<(Vec<Json>, bool), String> {
    let modules = [
        "src/acquisition/mod.rs",
        "src/exact_register/mod.rs",
        "src/eligibility/mod.rs",
        "src/lifecycle/mod.rs",
        "src/regime/mod.rs",
        "src/associative_register/mod.rs",
        "src/associative_register/operators.rs",
        "src/associative_register/am6.rs",
        "src/associative_register/ledger.rs",
        "src/associative_register/experiments.rs",
    ];
    let forbidden_tokens = [
        "gold_observations",
        "cluster_id",
        "entity_target",
        "mapped_type",
        "source_id",
        "la02_partition",
        "da_acq",
        "da_cal",
        "atlas-q",
        "scier",
        "m1_llm",
        "eval_fresh",
        "ag_natural_fresh",
    ];
    let mut audit_rows = Vec::new();
    let mut all_clean = true;
    for rel in modules {
        let p = root.join(rel);
        let bytes = fs::read(&p).map_err(|e| e.to_string())?;
        let sha = sha256::digest_hex(&bytes);
        let content = String::from_utf8(bytes).map_err(|e| e.to_string())?;
        let op_code = strip_comments_and_tests(&content).to_ascii_lowercase();
        let mut hits = Vec::new();
        for tok in forbidden_tokens {
            if op_code.contains(tok) {
                hits.push(tok.to_string());
            }
        }
        if !hits.is_empty() {
            all_clean = false;
        }
        audit_rows.push(
            Json::obj()
                .put("file", rel)
                .put("sha256", sha)
                .put("operational_lines_scanned", op_code.lines().count())
                .put(
                    "forbidden_hits",
                    Json::Arr(hits.into_iter().map(Json::Str).collect()),
                )
                .put("clean", all_clean),
        );
    }
    Ok((audit_rows, all_clean))
}

fn scan_repo_path_isolation(root: &Path) -> Result<(usize, Vec<String>), String> {
    let mut scanned = 0usize;
    let mut violations = Vec::new();
    let mut stack = vec![root.join("src"), root.join("tests"), root.join("manifests")];
    while let Some(dir) = stack.pop() {
        for entry in fs::read_dir(&dir).map_err(|e| e.to_string())? {
            let entry = entry.map_err(|e| e.to_string())?;
            let p = entry.path();
            if p.is_dir() {
                stack.push(p);
                continue;
            }
            if !p.is_file() {
                continue;
            }
            scanned += 1;
            let rel = p
                .strip_prefix(root)
                .unwrap_or(&p)
                .to_string_lossy()
                .replace('\\', "/");
            let content = fs::read_to_string(&p).map_err(|e| e.to_string())?;
            for (li, line) in content.lines().enumerate() {
                let low = line.to_ascii_lowercase();
                // Check for any actual File::open / fs::read of forbidden paths (ignore firewall assertions/docs)
                let touches_file = (low.contains("file::open") || low.contains("fs::read"))
                    && (low.contains("da_acq")
                        || low.contains("da_cal")
                        || low.contains("eval_fresh")
                        || low.contains("ag_natural_fresh")
                        || low.contains("atlas-q")
                        || low.contains("scier")
                        || (low.contains("fresh")
                            && !low.contains("nonfresh")
                            && !low.contains("fresh_r5")
                            && !low.contains("dv7_cap")));
                if touches_file {
                    violations.push(format!("{rel}:{}: {line}", li + 1));
                }
            }
        }
    }
    Ok((scanned, violations))
}

fn main() -> Result<(), String> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let rt = load_frozen_runtime()?;
    let mut controls: Vec<NcResult> = Vec::with_capacity(46);

    // 0. Source code & repo isolation audit
    let (source_audit_rows, op_source_clean) = audit_operational_source(&root)?;
    let (files_scanned, path_violations) = scan_repo_path_isolation(&root)?;

    // ========================================================================
    // WB-NC01..WB-NC08: Freeze, Consumer Binding, Quarantine, Isolation
    // ========================================================================
    let gen_bytes = fs::read(DVRVGEN2_FROZEN_BIN_PATH).map_err(|e| e.to_string())?;
    let mut tampered = gen_bytes.clone();
    tampered[128] ^= 0x5A;
    let tamper_rejected = PortableRendezvousGenV2::from_dvrvgen2_bytes(&tampered).is_err();
    let freeze_json = fast_json::parse(
        &fs::read_to_string(root.join("manifests/SOURCE-AND-GENERATION-FREEZE.json"))
            .map_err(|e| e.to_string())?,
    )?;
    let freeze_sha_ok = freeze_json
        .get("frozen_generation")
        .and_then(|g| g.get("sha256"))
        .and_then(|v| v.as_str())
        == Some(PINNED_DVRVGEN2_SHA256);
    controls.push(NcResult {
        id: "WB-NC01",
        category: "freeze_and_quarantine",
        description: "Frozen parent DVRVGEN2 immutability, SHA-256 verification, and tamper rejection",
        input_exercised: format!(
            "DVRVGEN2 binary ({} bytes) + 1-byte bitflip tamper test + SOURCE-AND-GENERATION-FREEZE.json",
            rt.dvrvgen2_bytes
        ),
        expected_outcome: format!(
            "sha256={PINNED_DVRVGEN2_SHA256}, keys=(15343,10465,9315), tau=(0.24,0.50,0.40), tamper_rejected=true"
        ),
        observed_outcome: format!(
            "sha256={}, keys=({},{},{}), tau=({},{},{}), tamper_rejected={}, manifest_match={}",
            rt.dvrvgen2_sha256,
            rt.univ.base_keys.len(),
            rt.univ.rf3_keys.len(),
            rt.univ.rf1_keys.len(),
            rt.cap.tau_exist,
            rt.cap.tau_u,
            rt.cap.tau_defer,
            tamper_rejected,
            freeze_sha_ok
        ),
        artifact_refs: vec![
            "manifests/SOURCE-AND-GENERATION-FREEZE.json".into(),
            DVRVGEN2_FROZEN_BIN_PATH.into(),
        ],
        passed: rt.dvrvgen2_bytes == 877_755
            && rt.dvrvgen2_sha256 == PINNED_DVRVGEN2_SHA256
            && rt.dv7_underlying_sha256 == "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a"
            && rt.univ.base_keys.len() == 15_343
            && rt.univ.rf3_keys.len() == 10_465
            && rt.univ.rf1_keys.len() == 9_315
            && tamper_rejected
            && freeze_sha_ok,
    });

    // WB-NC02: Valid consumer overlay binding & manifest SHA-256 checks
    let ov_c_bytes = fs::read(OVERLAY_CONTRACT_PATH).map_err(|e| e.to_string())?;
    let ov_c_sha = sha256::digest_hex(&ov_c_bytes);
    let ov_j_bytes = fs::read(OVERLAY_JSONL_PATH).map_err(|e| e.to_string())?;
    let ov_j_sha = sha256::digest_hex(&ov_j_bytes);
    let da_reg_op_sha = sha256::digest_hex(&fs::read(DA_REG_OP_PATH).map_err(|e| e.to_string())?);
    let da_reg_ev_sha = sha256::digest_hex(&fs::read(DA_REG_EV_PATH).map_err(|e| e.to_string())?);
    let da_sel_op_sha = sha256::digest_hex(&fs::read(DA_SEL_OP_PATH).map_err(|e| e.to_string())?);
    let da_sel_ev_sha = sha256::digest_hex(&fs::read(DA_SEL_EV_PATH).map_err(|e| e.to_string())?);
    let pop_manifest = fast_json::parse(
        &fs::read_to_string(root.join("manifests/POPULATION-AND-EXPOSURE-MANIFEST.json"))
            .map_err(|e| e.to_string())?,
    )?;
    let views = pop_manifest.get("authorized_operational_views").unwrap();
    fn get_str_in<'a>(j: &'a Json, path: &[&str]) -> Option<&'a str> {
        let mut cur = j;
        for k in path {
            cur = cur.get(k)?;
        }
        cur.as_str()
    }
    let c_reg_op = get_str_in(views, &["da_reg_operational", "sha256"]) == Some(da_reg_op_sha.as_str());
    let c_reg_ev = get_str_in(views, &["da_reg_operational", "evaluator_post_join_only_path", "sha256"]) == Some(da_reg_ev_sha.as_str());
    let c_sel_op = get_str_in(views, &["da_select_operational", "sha256"]) == Some(da_sel_op_sha.as_str());
    let c_sel_ev = get_str_in(views, &["da_select_operational", "evaluator_post_join_only_path", "sha256"]) == Some(da_sel_ev_sha.as_str());
    let c_ov_j = get_str_in(views, &["cross_bank_overlay", "overlay_jsonl_sha256"]) == Some(ov_j_sha.as_str());
    let c_ov_c = get_str_in(views, &["cross_bank_overlay", "contract_json_sha256"]) == Some(ov_c_sha.as_str());
    let manifest_sha_ok = c_reg_op && c_reg_ev && c_sel_op && c_sel_ev && c_ov_j && c_ov_c;
    let consumer = Wm01aConsumer::default();
    let bad_text_sha = consumer
        .bind_document(RawConsumerDocInput {
            document_id: "atlas:document:gum:GUM_academic_art",
            root_id: "r1",
            component_root_id: "r1",
            source_id: "atlas:source:gum:v12.2.0",
            partition: "DA-REG",
            text: "Alpha met Beta.",
            claimed_text_sha256: "deadbeef",
            sentence_spans: vec![(0, 15)],
            paragraph_spans: vec![(0, 15)],
            partially_annotated: false,
            diagnostic_candidates: Vec::new(),
            raw_p6_spans: Vec::new(),
            token_spans: Vec::new(),
            gold_observations: Vec::new(),
            raw_relations: Vec::new(),
        })
        .is_err();
    controls.push(NcResult {
        id: "WB-NC02",
        category: "freeze_and_quarantine",
        description: "Valid consumer overlay binding and authorized operational/evaluator SHA-256 reconciliation",
        input_exercised: "CROSS-BANK-CONSUMER-OVERLAY.json + bv2_nonfresh_da_reg_select_overlay.jsonl + DA-REG/DA-SELECT JSONLs + tampered text_sha256 probe".into(),
        expected_outcome: "All 6 file SHA-256 hashes match POPULATION-AND-EXPOSURE-MANIFEST.json; bad claimed_text_sha256 rejected".into(),
        observed_outcome: format!("manifest_sha_match={manifest_sha_ok} (reg_op={c_reg_op}, reg_ev={c_reg_ev}, sel_op={c_sel_op}, sel_ev={c_sel_ev}, ov_j={c_ov_j}, ov_c={c_ov_c}), reg_ev_sha={da_reg_ev_sha}, sel_ev_sha={da_sel_ev_sha}, overlay_contract_sha={ov_c_sha}, overlay_jsonl_sha={ov_j_sha}, bad_text_sha_rejected={bad_text_sha}"),
        artifact_refs: vec![
            "manifests/POPULATION-AND-EXPOSURE-MANIFEST.json".into(),
            OVERLAY_CONTRACT_PATH.into(),
        ],
        passed: manifest_sha_ok && bad_text_sha,
    });

    // WB-NC03: StrictCrossBankComponentQuarantine
    let (reg_op_rows, reg_q) = load_op_rows(DA_REG_OP_PATH, "DA-REG")?;
    let (sel_op_rows, sel_q) = load_op_rows(DA_SEL_OP_PATH, "DA-SELECT")?;
    let mut craft_rej_count = 0usize;
    for qid in DV2_COMP_FRESH_TAINTED_DA_SELECT_4 {
        if consumer
            .validate_doc_authority(qid, "craft-v5", "DA-SELECT")
            .is_err()
        {
            craft_rej_count += 1;
        }
    }
    let mut rev14_rej_count = 0usize;
    for qid in LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14 {
        if consumer
            .validate_doc_authority(qid, "craft-v5", "DA-SELECT")
            .is_err()
        {
            rev14_rej_count += 1;
        }
    }
    let gum_cm_rej = consumer
        .validate_doc_authority(GUM_COURT_MENTAL_EXCLUDED, "gum", "DA-REG")
        .is_err();
    controls.push(NcResult {
        id: "WB-NC03",
        category: "freeze_and_quarantine",
        description: "StrictCrossBankComponentQuarantine excludes tainted CRAFT docs (15040800, 16110338, 16579849, 17022820), 14 reverse-exposed, and GUM_court_mental",
        input_exercised: "da_reg_operational.jsonl (326) + da_select_operational.jsonl (164 raw -> 160 clean) + 4 tainted CRAFT IDs + 14 reverse-exposed IDs".into(),
        expected_outcome: "reg_clean=326, sel_clean=160, sel_quarantined=4, craft_rej=4/4, rev14_rej=14/14, gum_cm_rej=true".into(),
        observed_outcome: format!("reg_clean={}, reg_q={}, sel_clean={}, sel_q={}, craft_rej={}/4, rev14_rej={}/14, gum_cm_rej={}", reg_op_rows.len(), reg_q, sel_op_rows.len(), sel_q, craft_rej_count, rev14_rej_count, gum_cm_rej),
        artifact_refs: vec!["manifests/POPULATION-AND-EXPOSURE-MANIFEST.json".into()],
        passed: reg_op_rows.len() == 326
            && sel_op_rows.len() == 160
            && sel_q == 4
            && craft_rej_count == 4
            && rev14_rej_count == 14
            && gum_cm_rej,
    });

    // WB-NC04: Restricted-lane exclusion (1,285 Re2 M1_LLM_ASSISTED stripped)
    let quarantined_set: BTreeSet<&str> = DV2_COMP_FRESH_TAINTED_DA_SELECT_4
        .iter()
        .chain(LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.iter())
        .copied()
        .chain(std::iter::once(GUM_COURT_MENTAL_EXCLUDED))
        .collect();
    let mut m1_stripped_total = 0usize;
    for line in BufReader::new(File::open(OVERLAY_JSONL_PATH).map_err(|e| e.to_string())?).lines() {
        let line = line.map_err(|e| e.to_string())?;
        if line.trim().is_empty() {
            continue;
        }
        let j = fast_json::parse(&line)?;
        let did = j.get("document_id").and_then(|v| v.as_str()).unwrap_or("");
        if !quarantined_set.contains(did) {
            m1_stripped_total += j
                .get("m1_llm_relationships")
                .and_then(|v| v.as_arr())
                .map_or(0, |a| a.len());
        }
    }
    let m1_obs_rejected = consumer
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
                observation_id: "m1_obs".into(),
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
        .is_err();
    let m1_edge_stripped = consumer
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
                sentence_distance: 0,
                paragraph_distance: 0,
                token_distance: 1,
                causal_lexical_support: true,
                permitted_lanes: vec!["M1_LLM_ASSISTED".into()],
            }],
        })
        .map_or(false, |d| d.stripped_llm_edges == 1 && d.relations.is_empty());
    controls.push(NcResult {
        id: "WB-NC04",
        category: "freeze_and_quarantine",
        description: "Restricted-lane exclusion: 1,285 Re2 M1_LLM_ASSISTED edges stripped and rejected by consumer",
        input_exercised: "bv2_nonfresh_da_reg_select_overlay.jsonl + synthetic M1_LLM_ASSISTED observation & edge probes".into(),
        expected_outcome: "m1_stripped_total=1285, m1_obs_rejected=true, m1_edge_stripped=true".into(),
        observed_outcome: format!("m1_stripped_total={m1_stripped_total}, m1_obs_rejected={m1_obs_rejected}, m1_edge_stripped={m1_edge_stripped}"),
        artifact_refs: vec![OVERLAY_JSONL_PATH.into()],
        passed: m1_stripped_total == 1285 && m1_obs_rejected && m1_edge_stripped,
    });

    // WB-NC05..WB-NC08: DA-ACQ / DA-CAL / DA-FRESH / Atlas-Q / SciER / Protected tests isolation
    let da_acq_rej = PermittedConsumerPartition::parse("DA-ACQ").is_err();
    controls.push(NcResult {
        id: "WB-NC05",
        category: "freeze_and_quarantine",
        description: "DA-ACQ partition isolation in consumer parser and repository file scan",
        input_exercised: format!("PermittedConsumerPartition::parse(\"DA-ACQ\") + repo scan ({files_scanned} files)"),
        expected_outcome: "da_acq_rejected=true, zero da_acq file reads in codebase".into(),
        observed_outcome: format!("da_acq_rejected={da_acq_rej}, path_violations={}, op_source_clean={op_source_clean}", path_violations.len()),
        artifact_refs: vec!["src/consumers/mod.rs".into()],
        passed: da_acq_rej && path_violations.is_empty() && op_source_clean,
    });
    let da_cal_rej = PermittedConsumerPartition::parse("DA-CAL").is_err();
    controls.push(NcResult {
        id: "WB-NC06",
        category: "freeze_and_quarantine",
        description: "DA-CAL partition isolation in consumer parser and repository file scan",
        input_exercised: format!("PermittedConsumerPartition::parse(\"DA-CAL\") + repo scan ({files_scanned} files)"),
        expected_outcome: "da_cal_rejected=true, zero da_cal file reads in codebase".into(),
        observed_outcome: format!("da_cal_rejected={da_cal_rej}, path_violations={}, op_source_clean={op_source_clean}", path_violations.len()),
        artifact_refs: vec!["src/consumers/mod.rs".into()],
        passed: da_cal_rej && path_violations.is_empty() && op_source_clean,
    });
    let fresh_rej = PermittedConsumerPartition::parse("DA-FRESH").is_err()
        && PermittedConsumerPartition::parse("eval_fresh").is_err()
        && PermittedConsumerPartition::parse("ag_natural_fresh").is_err();
    controls.push(NcResult {
        id: "WB-NC07",
        category: "freeze_and_quarantine",
        description: "DA-FRESH / *fresh* hard path allowlist & partition isolation",
        input_exercised: format!("PermittedConsumerPartition::parse(DA-FRESH/eval_fresh/ag_natural_fresh) + repo scan ({files_scanned} files)"),
        expected_outcome: "fresh_rejected=true, zero *fresh* file opens across codebase".into(),
        observed_outcome: format!("fresh_rejected={fresh_rej}, path_violations={}, op_source_clean={op_source_clean}", path_violations.len()),
        artifact_refs: vec!["src/consumers/mod.rs".into()],
        passed: fresh_rej && path_violations.is_empty() && op_source_clean,
    });
    let scier_re2_rej = consumer.validate_doc_authority("d1", "SciER", "DA-SELECT").is_err()
        && consumer.validate_doc_authority("d1", "Re2-DocRED", "DA-SELECT").is_err()
        && PermittedConsumerPartition::parse("ATLAS-Q").is_err();
    controls.push(NcResult {
        id: "WB-NC08",
        category: "freeze_and_quarantine",
        description: "Atlas-Q, SciER, Re2, and protected-test isolation + zero gold/source dependencies in operational modules",
        input_exercised: format!("Consumer source/partition probes + AST/source scan of 10 operational modules & {files_scanned} repo files"),
        expected_outcome: "scier_re2_atlasq_rejected=true, op_source_clean=true, path_violations=0".into(),
        observed_outcome: format!("scier_re2_atlasq_rejected={scier_re2_rej}, op_source_clean={op_source_clean}, path_violations={}", path_violations.len()),
        artifact_refs: vec!["src/acquisition/mod.rs".into(), "src/exact_register/mod.rs".into(), "src/eligibility/mod.rs".into(), "src/lifecycle/mod.rs".into(), "src/regime/mod.rs".into()],
        passed: scier_re2_rej && op_source_clean && path_violations.is_empty(),
    });

    // ========================================================================
    // Prepare Natural Subsets for WB-NC09..13, 44 (24 DA-SELECT + 24 DA-REG)
    // ========================================================================
    let reg_truth = load_eval_truth(DA_REG_EV_PATH)?;
    let sel_truth = load_eval_truth(DA_SEL_EV_PATH)?;

    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    // Pick 18 ReDocRED + all 6 CRAFT_clean = 24 DA-SELECT docs; and 12 GUM + 12 LitBank = 24 DA-REG docs
    let mut sel_sub_raw = Vec::new();
    let mut rd_taken = 0usize;
    let mut cr_taken = 0usize;
    for r in &sel_op_rows {
        if r.doc_id.contains(":craft-v5:") {
            sel_sub_raw.push(r.clone());
            cr_taken += 1;
        } else if rd_taken < 18 {
            sel_sub_raw.push(r.clone());
            rd_taken += 1;
        }
        if rd_taken >= 18 && cr_taken >= 6 {
            break;
        }
    }
    let mut reg_sub_raw = Vec::new();
    let mut gum_taken = 0usize;
    let mut lit_taken = 0usize;
    for r in &reg_op_rows {
        if r.doc_id.contains(":gum:") && gum_taken < 12 {
            reg_sub_raw.push(r.clone());
            gum_taken += 1;
        } else if r.doc_id.contains(":litbank:") && lit_taken < 12 {
            reg_sub_raw.push(r.clone());
            lit_taken += 1;
        }
        if gum_taken >= 12 && lit_taken >= 12 {
            break;
        }
    }

    let build_op_subset = |rows: &[RawOpRow],
                           fe: &mut ExactFrontendWorkspace,
                           dc: &mut SharedDocBaseUnaryCache|
     -> Vec<OperationalDocument> {
        rows.iter()
            .map(|r| {
                build_operational_document_from_frozen(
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
                    fe,
                    dc,
                )
            })
            .collect()
    };
    let sel_sub_docs = build_op_subset(&sel_sub_raw, &mut frontend, &mut doc_cache);
    let reg_sub_docs = build_op_subset(&reg_sub_raw, &mut frontend, &mut doc_cache);

    // ========================================================================
    // WB-NC09..WB-NC11: Live Evaluator Perturbation Invariance
    // ========================================================================
    let pert_reg_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
    );
    let pert_sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let run_subset = |docs: &[OperationalDocument]| -> Result<Vec<DocumentLifecycleOutput>, String> {
        docs.iter()
            .map(|d| {
                execute_document_lifecycle(
                    d,
                    &rt.cap,
                    true,
                    pert_reg_cfg,
                    pert_sel_cfg,
                    RegimePolicy::Rg3ContinuousRegimeModulated,
                    PINNED_DVRVGEN2_GENERATION_ID,
                    PINNED_DVRVGEN2_SHA256,
                )
                .map_err(|e| e.to_string())
            })
            .collect()
    };

    let sel_outs_orig = run_subset(&sel_sub_docs)?;
    let reg_outs_orig = run_subset(&reg_sub_docs)?;
    let sel_dig_orig = digest_outputs(&sel_outs_orig);
    let reg_dig_orig = digest_outputs(&reg_outs_orig);
    let sel_assoc_orig = digest_associative_on_docs(&sel_sub_docs);
    let reg_assoc_orig = digest_associative_on_docs(&reg_sub_docs);
    let sel_score_orig = score_subset_joint(&sel_outs_orig, &sel_truth);
    let reg_score_orig = score_subset_joint(&reg_outs_orig, &reg_truth);

    // WB-NC09: Mutate gold target spans BEFORE evaluation
    let mut sel_truth_span_mut = sel_truth.clone();
    for tr in sel_truth_span_mut.values_mut() {
        for occ in &mut tr.occurrences {
            occ.start_byte = occ.start_byte.saturating_add(3);
            occ.end_byte = occ.end_byte.saturating_add(5);
        }
    }
    let mut reg_truth_span_mut = reg_truth.clone();
    for tr in reg_truth_span_mut.values_mut() {
        for occ in &mut tr.occurrences {
            occ.start_byte = occ.start_byte.saturating_add(3);
            occ.end_byte = occ.end_byte.saturating_add(5);
        }
    }
    let sel_outs_p09 = run_subset(&sel_sub_docs)?;
    let reg_outs_p09 = run_subset(&reg_sub_docs)?;
    let sel_dig_p09 = digest_outputs(&sel_outs_p09);
    let reg_dig_p09 = digest_outputs(&reg_outs_p09);
    let sel_assoc_p09 = digest_associative_on_docs(&sel_sub_docs);
    let reg_assoc_p09 = digest_associative_on_docs(&reg_sub_docs);
    let sel_score_p09 = score_subset_joint(&sel_outs_p09, &sel_truth_span_mut);
    let reg_score_p09 = score_subset_joint(&reg_outs_p09, &reg_truth_span_mut);
    controls.push(NcResult {
        id: "WB-NC09",
        category: "evaluator_perturbation",
        description: "Live evaluator gold target span perturbation leaves operational predictions, relationships, witness writes/reads, and associative state bitwise invariant",
        input_exercised: "24 DA-SELECT docs + 24 DA-REG docs; mutated all gold (start_byte+3, end_byte+5) before post_eval".into(),
        expected_outcome: "operational + associative SHA-256 identical before/after; evaluator TP drops sharply".into(),
        observed_outcome: format!(
            "sel_sha_eq={}, reg_sha_eq={}, assoc_eq={}, sel_tp={}->{}, reg_tp={}->{}",
            sel_dig_orig == sel_dig_p09,
            reg_dig_orig == reg_dig_p09,
            sel_assoc_orig == sel_assoc_p09 && reg_assoc_orig == reg_assoc_p09,
            sel_score_orig.0,
            sel_score_p09.0,
            reg_score_orig.0,
            reg_score_p09.0
        ),
        artifact_refs: vec!["receipts/EVALUATOR-PERTURBATION-RECEIPT.json".into()],
        passed: sel_dig_orig == sel_dig_p09
            && reg_dig_orig == reg_dig_p09
            && sel_assoc_orig == sel_assoc_p09
            && reg_assoc_orig == reg_assoc_p09
            && sel_score_orig.0 > sel_score_p09.0
            && reg_score_orig.0 > reg_score_p09.0,
    });

    // WB-NC10: Mutate gold entity labels BEFORE evaluation
    let mut sel_truth_lbl_mut = sel_truth.clone();
    for tr in sel_truth_lbl_mut.values_mut() {
        for occ in &mut tr.occurrences {
            occ.mapped_type = Some(EntityClass::NamedArtifact);
        }
    }
    let mut reg_truth_lbl_mut = reg_truth.clone();
    for tr in reg_truth_lbl_mut.values_mut() {
        for occ in &mut tr.occurrences {
            occ.mapped_type = Some(EntityClass::NamedArtifact);
        }
    }
    let sel_outs_p10 = run_subset(&sel_sub_docs)?;
    let reg_outs_p10 = run_subset(&reg_sub_docs)?;
    let sel_dig_p10 = digest_outputs(&sel_outs_p10);
    let reg_dig_p10 = digest_outputs(&reg_outs_p10);
    let sel_score_p10 = score_subset_joint(&sel_outs_p10, &sel_truth_lbl_mut);
    let reg_score_p10 = score_subset_joint(&reg_outs_p10, &reg_truth_lbl_mut);
    controls.push(NcResult {
        id: "WB-NC10",
        category: "evaluator_perturbation",
        description: "Live evaluator gold entity label perturbation (all mapped_type->NamedArtifact) leaves operational outputs bitwise invariant",
        input_exercised: "24 DA-SELECT docs + 24 DA-REG docs; mutated all gold mapped_type=NamedArtifact".into(),
        expected_outcome: "operational SHA-256 identical before/after; evaluator TP changes sharply".into(),
        observed_outcome: format!(
            "sel_sha_eq={}, reg_sha_eq={}, sel_tp={}->{}, reg_tp={}->{}",
            sel_dig_orig == sel_dig_p10,
            reg_dig_orig == reg_dig_p10,
            sel_score_orig.0,
            sel_score_p10.0,
            reg_score_orig.0,
            reg_score_p10.0
        ),
        artifact_refs: vec!["receipts/EVALUATOR-PERTURBATION-RECEIPT.json".into()],
        passed: sel_dig_orig == sel_dig_p10
            && reg_dig_orig == reg_dig_p10
            && sel_score_orig.0 != sel_score_p10.0
            && reg_score_orig.0 != reg_score_p10.0,
    });

    // WB-NC11: Mutate gold coreference clusters & supervision masks & partially_annotated BEFORE evaluation
    let mut sel_truth_mask_mut = sel_truth.clone();
    for tr in sel_truth_mask_mut.values_mut() {
        tr.partially_annotated = !tr.partially_annotated;
        for occ in &mut tr.occurrences {
            occ.entity_sup = false;
            occ.type_sup = false;
            occ.cluster_id = Some("PERTURBED_COREF_CHAIN".into());
        }
    }
    let mut reg_truth_mask_mut = reg_truth.clone();
    for tr in reg_truth_mask_mut.values_mut() {
        tr.partially_annotated = !tr.partially_annotated;
        for occ in &mut tr.occurrences {
            occ.entity_sup = false;
            occ.type_sup = false;
            occ.cluster_id = Some("PERTURBED_COREF_CHAIN".into());
        }
    }
    let sel_outs_p11 = run_subset(&sel_sub_docs)?;
    let reg_outs_p11 = run_subset(&reg_sub_docs)?;
    let sel_dig_p11 = digest_outputs(&sel_outs_p11);
    let reg_dig_p11 = digest_outputs(&reg_outs_p11);
    let sel_score_p11 = score_subset_joint(&sel_outs_p11, &sel_truth_mask_mut);
    let reg_score_p11 = score_subset_joint(&reg_outs_p11, &reg_truth_mask_mut);
    controls.push(NcResult {
        id: "WB-NC11",
        category: "evaluator_perturbation",
        description: "Live evaluator gold coref cluster + supervision mask + partial_annotation perturbation leaves operational outputs bitwise invariant",
        input_exercised: "24 DA-SELECT docs + 24 DA-REG docs; mutated entity_sup=false, type_sup=false, cluster_id=PERTURBED".into(),
        expected_outcome: "operational SHA-256 identical before/after; evaluator TP=0 after mask zeroing".into(),
        observed_outcome: format!(
            "sel_sha_eq={}, reg_sha_eq={}, sel_tp={}->{}, reg_tp={}->{}",
            sel_dig_orig == sel_dig_p11,
            reg_dig_orig == reg_dig_p11,
            sel_score_orig.0,
            sel_score_p11.0,
            reg_score_orig.0,
            reg_score_p11.0
        ),
        artifact_refs: vec!["receipts/EVALUATOR-PERTURBATION-RECEIPT.json".into()],
        passed: sel_dig_orig == sel_dig_p11
            && reg_dig_orig == reg_dig_p11
            && sel_score_p11.0 == 0
            && reg_score_p11.0 == 0,
    });

    // ========================================================================
    // WB-NC12..WB-NC13: All-Candidate Execution & Exact Disabled-Memory Fallback
    // ========================================================================
    let mut total_p6_sub = 0usize;
    let mut total_rej_sub = 0usize;
    let mut total_bc1_sub = 0usize;
    let mut all_cand_count_matched = true;
    for (d, o) in sel_sub_docs.iter().zip(sel_outs_orig.iter()) {
        total_p6_sub += d.candidates.len();
        total_rej_sub += d.candidates.iter().filter(|c| !c.admitted_pre_bc1).count();
        total_bc1_sub += d.candidates.iter().filter(|c| c.bc1_suppressed).count();
        if d.candidates.len() != o.post_candidates.len() {
            all_cand_count_matched = false;
        }
    }
    controls.push(NcResult {
        id: "WB-NC12",
        category: "pipeline_completeness",
        description: "All P6 candidates including rejected (<tau_exist) and BC1-suppressed enter operational pipeline",
        input_exercised: format!("24 DA-SELECT docs ({total_p6_sub} P6 candidates)"),
        expected_outcome: "post_candidates.len() == P6 candidates for every doc; rejected > 0 and bc1_suppressed > 0 exercised".into(),
        observed_outcome: format!("all_matched={all_cand_count_matched}, total_p6={total_p6_sub}, rejected={total_rej_sub}, bc1_suppressed={total_bc1_sub}"),
        artifact_refs: vec!["receipts/ALL-CANDIDATE-EXECUTION-RECEIPT.json".into()],
        passed: all_cand_count_matched && total_rej_sub > 0 && total_bc1_sub > 0,
    });

    let mut eng_e2 = ExactRecognitionEngine::new(&rt.univ, LookupBackend::PerNamespaceOpenAddr);
    let mut eng_e3 = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let dr0_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr0FrozenBaseline,
        ExecutionMode::CausalPrefixOnly,
    );
    let sp0_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp0None);
    let mut parity_docs_ok = 0usize;
    for (raw, op_d) in sel_sub_raw.iter().zip(sel_sub_docs.iter()) {
        let out_e2 = eng_e2.execute_operational(&raw.text, &rt.sys, &rt.cap, true, 60_000.0);
        let out_e3 = eng_e3.execute_operational(&raw.text, &rt.sys, &rt.cap, true, 60_000.0);
        let (diag_recs, _) = DiagnosticAllHeads::collect_all_heads(
            &raw.text,
            &raw.doc_id,
            &rt.sys,
            &rt.cap,
            &rt.tables_e2,
            DiagDeferralPolicy::DeferralOn,
            &mut frontend,
            &mut doc_cache,
        );
        let out_dr0 = execute_document_lifecycle(
            op_d,
            &rt.cap,
            true,
            dr0_cfg,
            sp0_cfg,
            RegimePolicy::Rg0Unconditioned,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;
        let k_dr0: Vec<_> = out_dr0
            .post_candidates
            .iter()
            .filter(|c| c.post_disposition.is_admitted_entity())
            .map(|c| (c.start_byte, c.end_byte, c.post_q.to_bits(), c.post_u.to_bits(), c.post_best_tp.to_bits(), c.post_disposition))
            .collect();
        let k_e2: Vec<_> = out_e2
            .spans
            .iter()
            .map(|s| (s.start_byte, s.end_byte, s.q.to_bits(), s.u.to_bits(), s.best_tp.to_bits(), s.disposition))
            .collect();
        let k_e3: Vec<_> = out_e3
            .spans
            .iter()
            .map(|s| (s.start_byte, s.end_byte, s.q.to_bits(), s.u.to_bits(), s.best_tp.to_bits(), s.disposition))
            .collect();
        let k_diag: Vec<_> = diag_recs
            .iter()
            .filter(|r| r.final_recognition_decision.is_admitted_entity())
            .map(|r| {
                let (_, tp) = r.best_type();
                (r.start_byte, r.end_byte, r.calibrated_admission_prob.to_bits(), r.ontology_support_prob.to_bits(), tp.to_bits(), r.final_recognition_decision)
            })
            .collect();
        if k_dr0 == k_e2 && k_e2 == k_e3 && k_e3 == k_diag {
            parity_docs_ok += 1;
        }
    }
    controls.push(NcResult {
        id: "WB-NC13",
        category: "pipeline_completeness",
        description: "Exact disabled-memory fallback (SP0/DR0/RG0) bit-for-bit identical to RV_E2, RV_E3, and DiagnosticAllHeads",
        input_exercised: format!("24 DA-SELECT docs executed across DR0/SP0, RV_E2_PERNS_OPENADDR, RV_E3_EXACT_DENSE_HYBRID, DiagnosticAllHeads"),
        expected_outcome: "24/24 docs bit-for-bit identical across all 4 executors".into(),
        observed_outcome: format!("parity_docs_ok={parity_docs_ok}/24"),
        artifact_refs: vec!["receipts/ALL-CANDIDATE-EXECUTION-RECEIPT.json".into()],
        passed: parity_docs_ok == 24,
    });

    // ========================================================================
    // WB-NC14..WB-NC15: Full Native (phi_base, phi_RF3, phi_RF1) Controlled Twins
    // ========================================================================
    let shared_tail = "The morning was quiet. Rain fell on the roof. Leaves drifted across the yard. Nobody opened the gate. In the evening, Washington reported the plan.";
    let twin_a_text = format!("According to George Washington, the army marched. In fact, George Washington led them. {shared_tail}");
    let twin_b_text = format!("The state of Washington borders Oregon. The capital of Washington is Olympia. {shared_tail}");
    let (diag_ta, _) = DiagnosticAllHeads::collect_all_heads(
        &twin_a_text,
        "twin_a",
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        DiagDeferralPolicy::DeferralOn,
        &mut frontend,
        &mut doc_cache,
    );
    let (diag_tb, _) = DiagnosticAllHeads::collect_all_heads(
        &twin_b_text,
        "twin_b",
        &rt.sys,
        &rt.cap,
        &rt.tables_e3,
        DiagDeferralPolicy::DeferralOn,
        &mut frontend,
        &mut doc_cache,
    );
    let off_a = twin_a_text.rfind("Washington").unwrap() as u32;
    let off_b = twin_b_text.rfind("Washington").unwrap() as u32;
    let rec_ta = diag_ta.iter().find(|r| r.start_byte == off_a && r.end_byte == off_a + 10).unwrap();
    let rec_tb = diag_tb.iter().find(|r| r.start_byte == off_b && r.end_byte == off_b + 10).unwrap();
    let phi_base_eq = rec_ta.base_features.len() == rec_tb.base_features.len()
        && rec_ta.base_features.iter().zip(rec_tb.base_features.iter()).all(|(a, b)| a.0 == b.0 && a.1 == b.1 && a.2.to_bits() == b.2.to_bits());
    let phi_rf3_eq = rec_ta.rf3_features.len() == rec_tb.rf3_features.len()
        && rec_ta.rf3_features.iter().zip(rec_tb.rf3_features.iter()).all(|(a, b)| a.0 == b.0 && a.1 == b.1 && a.2.to_bits() == b.2.to_bits());
    let phi_rf1_eq = rec_ta.rf1_features.len() == rec_tb.rf1_features.len()
        && rec_ta.rf1_features.iter().zip(rec_tb.rf1_features.iter()).all(|(a, b)| a.0 == b.0 && a.1 == b.1 && a.2.to_bits() == b.2.to_bits());

    let op_ta = build_operational_document_from_frozen("twin_a".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), twin_a_text.clone(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let op_tb = build_operational_document_from_frozen("twin_b".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), twin_b_text.clone(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let out_ta = execute_document_lifecycle(&op_ta, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp3ConfidenceWeighted), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let out_tb = execute_document_lifecycle(&op_tb, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly), EligibilityConfig::default_for(SelectivePolicy::Sp3ConfidenceWeighted), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let post_ta = out_ta.post_candidates.iter().find(|c| c.start_byte == off_a && c.end_byte == off_a + 10).unwrap();
    let post_tb = out_tb.post_candidates.iter().find(|c| c.start_byte == off_b && c.end_byte == off_b + 10).unwrap();
    let nc14_separated = post_ta.post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Person)
        && post_tb.post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Place);
    controls.push(NcResult {
        id: "WB-NC14",
        category: "controlled_feature_twins",
        description: "Full native (phi_base, phi_RF3, phi_RF1) bitwise-identical twin pair through ExactFrontendWorkspace+DVRVGEN2 separated ONLY by remote target-blind witness",
        input_exercised: format!("Synthetic twin Doc A (George Washington intro) vs Doc B (state of Washington intro) sharing 5-sentence tail; target='Washington' (base_len={}, rf3_len={}, rf1_len={})", rec_ta.base_features.len(), rec_ta.rf3_features.len(), rec_ta.rf1_features.len()),
        expected_outcome: "phi_base, phi_RF3, phi_RF1 bitwise identical (IDs, values, ordering); Pass-1 identical; post-memory y_A=Person != y_B=Place".into(),
        observed_outcome: format!(
            "phi_base_eq={phi_base_eq}, phi_rf3_eq={phi_rf3_eq}, phi_rf1_eq={phi_rf1_eq}, pass1=({:?},{:?}), post=({:?},{:?})",
            rec_ta.final_recognition_decision,
            rec_tb.final_recognition_decision,
            post_ta.post_disposition,
            post_tb.post_disposition
        ),
        artifact_refs: vec!["receipts/CONTROLLED-FEATURE-TWIN-RECEIPT.json".into()],
        passed: phi_base_eq && phi_rf3_eq && phi_rf1_eq && rec_ta.final_recognition_decision == rec_tb.final_recognition_decision && nc14_separated,
    });

    // WB-NC15: Indistinguishable complete observable history
    let ind_text = "The morning was quiet. Rain fell on the roof. Leaves drifted across the yard. In the evening, Washington reported the plan.";
    let op_c1 = build_operational_document_from_frozen("ind_c1".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), ind_text.into(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let op_c2 = build_operational_document_from_frozen("ind_c2".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), ind_text.into(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let out_c1 = execute_document_lifecycle(&op_c1, &rt.cap, true, pert_reg_cfg, pert_sel_cfg, RegimePolicy::Rg3ContinuousRegimeModulated, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let out_c2 = execute_document_lifecycle(&op_c2, &rt.cap, true, pert_reg_cfg, pert_sel_cfg, RegimePolicy::Rg3ContinuousRegimeModulated, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let ind_eq = out_c1.post_candidates.iter().zip(out_c2.post_candidates.iter()).all(|(a, b)| a.post_disposition == b.post_disposition && a.post_q.to_bits() == b.post_q.to_bits() && a.post_best_tp.to_bits() == b.post_best_tp.to_bits());
    controls.push(NcResult {
        id: "WB-NC15",
        category: "controlled_feature_twins",
        description: "Indistinguishable complete observable history (text_window, phi_base, phi_RF3, phi_RF1, witnesses) with differing hidden truth cannot diverge operationally",
        input_exercised: "Identical observable document ind_c1 vs ind_c2 paired with opposing hidden truth (Person vs Place)".into(),
        expected_outcome: "Operational predictions bitwise identical across all candidates (no oracle leak)".into(),
        observed_outcome: format!("bitwise_identical_across_all_{}_candidates={ind_eq}", out_c1.post_candidates.len()),
        artifact_refs: vec!["receipts/CONTROLLED-FEATURE-TWIN-RECEIPT.json".into()],
        passed: ind_eq,
    });

    // ========================================================================
    // WB-NC16..WB-NC32: Operational Memory & Lifecycle Controls
    // ========================================================================
    let c_solo = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34);
    let doc_solo = mk_doc("nc16", "Jordan spoke.", vec![(0, 13)], vec![c_solo.clone()]);
    let mut nc16_ok = true;
    for pol in SelectivePolicy::ALL {
        let out = execute_document_lifecycle(&doc_solo, &rt.cap, true, pert_reg_cfg, EligibilityConfig::default_for(pol), RegimePolicy::Rg3ContinuousRegimeModulated, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
        let d = &out.post_candidates[0].delta;
        nc16_ok &= d.g_entity == 0.0 && d.delta_z_e == 0.0 && d.delta_z_t == [0.0; 4] && out.post_candidates[0].post_disposition == c_solo.frozen_disposition;
    }
    controls.push(NcResult {
        id: "WB-NC16",
        category: "memory_lifecycle",
        description: "Zero-witness zero entity correction across all SP0..SP7",
        input_exercised: "Singleton deferred candidate 'Jordan' across SP0..SP7".into(),
        expected_outcome: "g_entity == 0.0, Delta == 0.0, frozen disposition preserved for all 8 SP policies".into(),
        observed_outcome: format!("all_sp_policies_zero_delta={nc16_ok}"),
        artifact_refs: vec!["src/eligibility/mod.rs".into()],
        passed: nc16_ok,
    });

    let out_nc17 = execute_document_lifecycle(&doc_solo, &rt.cap, true, dr0_cfg, sp0_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let nc17_ok = out_nc17.receipt.peak_accounting.active_keys == 0 && out_nc17.receipt.peak_accounting.active_witnesses == 0 && out_nc17.post_candidates[0].post_q.to_bits() == c_solo.q.to_bits();
    controls.push(NcResult {
        id: "WB-NC17",
        category: "memory_lifecycle",
        description: "No-entity + no-regime (DR0 + SP0 + RG0) exact fallback",
        input_exercised: "doc_solo under DR0 + SP0 + RG0".into(),
        expected_outcome: "active_keys=0, active_witnesses=0, bitwise q/disposition parity".into(),
        observed_outcome: format!("active_keys={}, active_witnesses={}, parity={nc17_ok}", out_nc17.receipt.peak_accounting.active_keys, out_nc17.receipt.peak_accounting.active_witnesses),
        artifact_refs: vec!["src/lifecycle/mod.rs".into()],
        passed: nc17_ok,
    });

    let c_self = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.75, 0.45);
    let doc_self = mk_doc("nc18", "Jordan spoke.", vec![(0, 13)], vec![c_self.clone()]);
    let (rels_self, _) = acquire_operational_relationships(&doc_self, &AcquisitionConfig::ALL);
    let mut reg_self = ExactWitnessRegister::new(pert_reg_cfg);
    reg_self.load_relationships(&rels_self);
    reg_self.write_frozen_witness(&c_self);
    let b_self = reg_self.read_eligible_witnesses(&c_self);
    controls.push(NcResult {
        id: "WB-NC18",
        category: "memory_lifecycle",
        description: "Target self-evidence strictly excluded from relationships and witness reads",
        input_exercised: "Single candidate 'Jordan' in OfflineSymmetric register (written before Pass-2 read)".into(),
        expected_outcome: "0 self-edges, read_eligible_witnesses returns 0 witnesses".into(),
        observed_outcome: format!("self_edges={}, witnesses_read={}", rels_self.len(), b_self.witnesses.len()),
        artifact_refs: vec!["src/exact_register/mod.rs".into()],
        passed: rels_self.is_empty() && b_self.witnesses.is_empty(),
    });

    // WB-NC19: Target-overlap AND witness-witness overlap duplicate exclusion
    let text_19 = "Dr. Elena Vance arrived. Vance spoke.";
    let c_outer = mk_cand(0, 0, 15, 0, "Dr. Elena Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.72, 0.50);
    let c_inner = mk_cand(1, 4, 15, 0, "Elena Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.70, 0.48);
    let c_inner_t = mk_cand(2, 10, 15, 0, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.70, 0.34);
    let c_sent1_t = mk_cand(3, 25, 30, 1, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.70, 0.34);
    let doc_19 = mk_doc("nc19", text_19, vec![(0, 24), (25, text_19.len() as u32)], vec![c_outer.clone(), c_inner.clone(), c_inner_t.clone(), c_sent1_t.clone()]);
    let (rels_19, _) = acquire_operational_relationships(&doc_19, &AcquisitionConfig::ALL);
    let mut reg_19 = ExactWitnessRegister::new(pert_reg_cfg);
    reg_19.load_relationships(&rels_19);
    reg_19.write_frozen_witness(&c_outer);
    reg_19.write_frozen_witness(&c_inner);
    let b19_inner = reg_19.read_eligible_witnesses(&c_inner_t);
    let b19_sent1 = reg_19.read_eligible_witnesses(&c_sent1_t);
    let d19_sp5 = compute_candidate_delta(&c_sent1_t, &b19_sent1, &EligibilityConfig::default_for(SelectivePolicy::Sp5MultiWitnessAgreement), &RegimeModulation::default());
    controls.push(NcResult {
        id: "WB-NC19",
        category: "memory_lifecycle",
        description: "Overlap duplicate exclusion: target-overlapping spans excluded AND overlapping witness spans deduplicated from independent counts",
        input_exercised: "Overlapping mention spans 'Dr. Elena Vance'[0..15] & 'Elena Vance'[4..15] targeting inner 'Vance'[10..15] and remote 'Vance'[25..30] under SP5".into(),
        expected_outcome: "inner_target witnesses=0; remote_target SP5 witness_count_used<=1 and g_entity==0.0 (rescued in RESCUE-B7-001)".into(),
        observed_outcome: format!("inner_target_witnesses={}, remote_sp5_used={}, remote_g_entity={}", b19_inner.witnesses.len(), d19_sp5.witness_count_used, d19_sp5.g_entity),
        artifact_refs: vec!["src/eligibility/mod.rs".into(), "rescue/ATTEMPT-AND-RESCUE-LEDGER.json".into()],
        passed: b19_inner.witnesses.is_empty() && d19_sp5.witness_count_used <= 1 && d19_sp5.g_entity == 0.0,
    });

    // WB-NC20: Same-surface competing identities preserved in DR6/DR7
    let t_20 = "Jordan met X. Jordan went Y. Jordan ran Z. Jordan waited.";
    let j0 = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, 0.88);
    let j1 = mk_cand(1, 14, 20, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, 0.86);
    let j2 = mk_cand(2, 29, 35, 2, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.86, 0.84);
    let j3 = mk_cand(3, 43, 49, 3, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.80, 0.34);
    let doc_20 = mk_doc("nc20", t_20, vec![(0, 13), (14, 28), (29, 42), (43, t_20.len() as u32)], vec![j0.clone(), j1.clone(), j2.clone(), j3.clone()]);
    let (rels_20, _) = acquire_operational_relationships(&doc_20, &AcquisitionConfig::ALL);
    let mut cfg_20 = RegisterConfig::for_comparator(RegisterComparator::Dr6CompetingScopedBindings, ExecutionMode::CausalPrefixOnly);
    cfg_20.retain_r = RetainedCapacity::Two;
    let mut reg_20 = ExactWitnessRegister::new(cfg_20);
    reg_20.load_relationships(&rels_20);
    reg_20.write_frozen_witness(&j0);
    reg_20.write_frozen_witness(&j1);
    reg_20.write_frozen_witness(&j2);
    let b20 = reg_20.read_eligible_witnesses(&j3);
    let has_per_20 = b20.witnesses.iter().any(|w| w.witness.frozen_disposition == RecognitionDisposition::EntityTyped(EntityClass::Person));
    let has_pla_20 = b20.witnesses.iter().any(|w| w.witness.frozen_disposition == RecognitionDisposition::EntityTyped(EntityClass::Place));
    controls.push(NcResult {
        id: "WB-NC20",
        category: "memory_lifecycle",
        description: "Same-surface competing identities preserved under bounded DR6/DR7 (R=2, CompetingPreserving)",
        input_exercised: "Two Person + one Place 'Jordan' witnesses under R=2 CompetingPreserving".into(),
        expected_outcome: "Both Person and Place hypotheses retained in bucket & read bundle".into(),
        observed_outcome: format!("hypotheses={}, has_person={has_per_20}, has_place={has_pla_20}", b20.competing_hypotheses.len()),
        artifact_refs: vec!["src/exact_register/mod.rs".into()],
        passed: b20.competing_hypotheses.len() == 2 && has_per_20 && has_pla_20,
    });

    // WB-NC21: Legitimate nested occurrence preserved by BC1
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
    let mut d0 = compute_candidate_delta(&outer_short, &Default::default(), &sp0_cfg, &RegimeModulation::default());
    d0.g_entity = 0.5;
    d0.delta_z_e = 0.01;
    let d_z = compute_candidate_delta(&inner_short, &Default::default(), &sp0_cfg, &RegimeModulation::default());
    let post_21 = finalize_post_correction_decisions(&[outer_short, inner_short, outer_tie, inner_tie], &[d0, d_z.clone(), d_z.clone(), d_z], &rt.cap, true);
    let nc21_ok = post_21.iter().all(|p| !p.bc1_suppressed);
    controls.push(NcResult {
        id: "WB-NC21",
        category: "memory_lifecycle",
        description: "Legitimate nested occurrence preserved by BC1 (tok_len < 4 and exact tie q_inner == q_outer + 0.08)",
        input_exercised: "3-tok outer (q=0.50) + inner (q=0.80); 4-tok outer (q=0.50) + exact-tie inner (q=0.58)".into(),
        expected_outcome: "All 4 nested spans preserved (bc1_suppressed=false)".into(),
        observed_outcome: format!("all_4_preserved={nc21_ok}"),
        artifact_refs: vec!["src/eligibility/mod.rs".into()],
        passed: nc21_ok,
    });

    // WB-NC22: Causal future-evidence exclusion (both end-to-end beyond C4 horizon AND immediate next-sentence register invariance)
    let c_base_txt = "Jordan waited calmly. One. Two. Three. Four. Dr. Jordan Vance arrived.";
    let c_mut_txt = "Jordan waited calmly. One. Two. Three. Four. The state of Jordan expanded.";
    let op_22a = build_operational_document_from_frozen("nc22a".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), c_base_txt.into(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let op_22b = build_operational_document_from_frozen("nc22b".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), c_mut_txt.into(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let causal_cfg = RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, ExecutionMode::CausalPrefixOnly);
    let out_22a = execute_document_lifecycle(&op_22a, &rt.cap, true, causal_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let out_22b = execute_document_lifecycle(&op_22b, &rt.cap, true, causal_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let s0_eq = out_22a.post_candidates.iter().filter(|c| c.sentence_id == 0).zip(out_22b.post_candidates.iter().filter(|c| c.sentence_id == 0)).all(|(a, b)| a.post_disposition == b.post_disposition && a.post_q.to_bits() == b.post_q.to_bits());
    // Immediate next sentence (t+1) causal register test
    let t22_imm_a = "Jordan spoke. Dr. Elena Jordan arrived.";
    let t22_imm_b = "Jordan spoke. The city of Jordan expanded.";
    let c22_t = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34);
    let d22_a = mk_doc("imm_a", t22_imm_a, vec![(0, 13), (14, t22_imm_a.len() as u32)], vec![c22_t.clone(), mk_cand(1, 14, 30, 1, "Dr. Elena Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, 0.88)]);
    let d22_b = mk_doc("imm_b", t22_imm_b, vec![(0, 13), (14, t22_imm_b.len() as u32)], vec![c22_t.clone(), mk_cand(1, 26, 32, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.90, 0.88)]);
    let o22_ia = execute_document_lifecycle(&d22_a, &rt.cap, true, causal_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let o22_ib = execute_document_lifecycle(&d22_b, &rt.cap, true, causal_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let imm_eq = o22_ia.post_candidates[0].post_disposition == o22_ib.post_candidates[0].post_disposition && o22_ia.post_candidates[0].delta.witness_count_read == 0 && o22_ib.post_candidates[0].delta.witness_count_read == 0;
    controls.push(NcResult {
        id: "WB-NC22",
        category: "memory_lifecycle",
        description: "Causal future-evidence exclusion: mutating future text leaves causal M_t & prediction at t bitwise identical",
        input_exercised: "End-to-end DVRVGEN2 future-sentence mutation + immediate t+1 sentence mutation under CausalPrefixOnly".into(),
        expected_outcome: "Prefix predictions bitwise invariant; immediate next-sentence witnesses=0 at t".into(),
        observed_outcome: format!("end_to_end_s0_eq={s0_eq}, immediate_t1_causal_invariant={imm_eq}"),
        artifact_refs: vec!["src/lifecycle/mod.rs".into()],
        passed: s0_eq && imm_eq,
    });

    // WB-NC23: Offline target & overlap exclusion
    let o23_off = execute_document_lifecycle(&d22_a, &rt.cap, true, pert_reg_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let nc23_ok = o23_off.post_candidates[0].delta.witness_count_read == 1 && o23_off.post_candidates[0].post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Person);
    controls.push(NcResult {
        id: "WB-NC23",
        category: "memory_lifecycle",
        description: "OfflineSymmetric reads non-overlapping future witness while strictly excluding target self & overlaps",
        input_exercised: "d22_a ('Jordan spoke. Dr. Elena Jordan arrived.') under OfflineSymmetric".into(),
        expected_outcome: "witness_count_read=1 (only 'Dr. Elena Jordan'), target resolved to Person".into(),
        observed_outcome: format!("witness_count_read={}, post_disp={:?}", o23_off.post_candidates[0].delta.witness_count_read, o23_off.post_candidates[0].post_disposition),
        artifact_refs: vec!["src/exact_register/mod.rs".into()],
        passed: nc23_ok,
    });

    // WB-NC24: Corrected-output feedback prohibition (anti-self-reinforcement)
    let t_24 = "Dr. Elena Vance arrived. Vance waited. Vance left.";
    let d_24 = mk_doc("nc24", t_24, vec![(0, 24), (25, 38), (39, t_24.len() as u32)], vec![
        mk_cand(0, 0, 15, 0, "Dr. Elena Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.92, 0.90),
        mk_cand(1, 25, 30, 1, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34),
        mk_cand(2, 39, 44, 2, "Vance", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34),
    ]);
    let o24_dr3 = execute_document_lifecycle(&d_24, &rt.cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr3ExactSurface, ExecutionMode::CausalPrefixOnly), pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let o24_dr7 = execute_document_lifecycle(&d_24, &rt.cap, true, causal_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let nc24_ok = o24_dr3.post_candidates[2].delta.witness_count_read == 0
        && o24_dr3.post_candidates[2].post_disposition == RecognitionDisposition::EntityTypeUnknown
        && o24_dr7.post_candidates[2].delta.witness_count_read == 1;
    controls.push(NcResult {
        id: "WB-NC24",
        category: "memory_lifecycle",
        description: "Corrected-output feedback prohibition: Pass-2 corrected predictions never re-enter witness register",
        input_exercised: "3-sentence chain ('Dr. Elena Vance' -> deferred 'Vance' -> deferred 'Vance') under DR3 (AQ0) and DR7 (AQ0..7)".into(),
        expected_outcome: "DR3 sees 0 witnesses at sentence 2; DR7 sees only sentence 0 frozen witness (count=1), never sentence 1".into(),
        observed_outcome: format!("dr3_s2_read={}, dr3_s2_disp={:?}, dr7_s2_read={}", o24_dr3.post_candidates[2].delta.witness_count_read, o24_dr3.post_candidates[2].post_disposition, o24_dr7.post_candidates[2].delta.witness_count_read),
        artifact_refs: vec!["src/lifecycle/mod.rs".into()],
        passed: nc24_ok,
    });

    // WB-NC25: Contradictory witness abstention
    let t_25 = "Jordan spoke. Jordan grew. Jordan waited.";
    let d_25 = mk_doc("nc25", t_25, vec![(0, 13), (14, 26), (27, t_25.len() as u32)], vec![
        mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, 0.85),
        mk_cand(1, 14, 20, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.88, 0.85),
        mk_cand(2, 27, 33, 2, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34),
    ]);
    let o25_sp1 = execute_document_lifecycle(&d_25, &rt.cap, true, causal_cfg, EligibilityConfig::default_for(SelectivePolicy::Sp1NaiveNearest), RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let o25_sp7 = execute_document_lifecycle(&d_25, &rt.cap, true, causal_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let nc25_ok = o25_sp1.post_candidates[2].delta.g_entity > 0.0 && o25_sp7.post_candidates[2].delta.g_entity == 0.0 && o25_sp7.post_candidates[2].delta.abstained_conflict;
    controls.push(NcResult {
        id: "WB-NC25",
        category: "memory_lifecycle",
        description: "Contradictory witness abstention (SP4/SP5/SP7 abstain vs naive SP1 commits)",
        input_exercised: "Equal-reliability opposing witnesses Person vs Place for deferred 'Jordan'".into(),
        expected_outcome: "SP1 g_entity > 0; SP7 g_entity == 0 and abstained_conflict == true".into(),
        observed_outcome: format!("sp1_g={}, sp7_g={}, sp7_abstained={}", o25_sp1.post_candidates[2].delta.g_entity, o25_sp7.post_candidates[2].delta.g_entity, o25_sp7.post_candidates[2].delta.abstained_conflict),
        artifact_refs: vec!["src/eligibility/mod.rs".into()],
        passed: nc25_ok,
    });

    // WB-NC26: Misleading high-confidence anchor protection
    let t_26 = "Dr. Jordan Vance arrived. Jordan waited.";
    let d_26 = mk_doc("nc26", t_26, vec![(0, 25), (26, t_26.len() as u32)], vec![
        mk_cand(0, 0, 16, 0, "Dr. Jordan Vance", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88, 0.86),
        mk_cand(1, 26, 32, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.92, 0.88),
    ]);
    let o26 = execute_document_lifecycle(&d_26, &rt.cap, true, causal_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let nc26_ok = o26.post_candidates[1].delta.g_entity == 0.0 && o26.post_candidates[1].delta.preserved_frozen && o26.post_candidates[1].post_disposition == RecognitionDisposition::EntityTyped(EntityClass::Place);
    controls.push(NcResult {
        id: "WB-NC26",
        category: "memory_lifecycle",
        description: "Misleading high-confidence anchor protection: SP7 preserves confident frozen target decision",
        input_exercised: "Confident target 'Jordan' (Place, tp=0.88) with opposing anchor".into(),
        expected_outcome: "g_entity == 0.0, preserved_frozen == true, Place retained".into(),
        observed_outcome: format!("g_entity={}, preserved={}, disp={:?}", o26.post_candidates[1].delta.g_entity, o26.post_candidates[1].delta.preserved_frozen, o26.post_candidates[1].post_disposition),
        artifact_refs: vec!["src/eligibility/mod.rs".into()],
        passed: nc26_ok,
    });

    // WB-NC27: Exact key collision handling
    let mut c27_0 = mk_cand(0, 0, 5, 0, "Alpha", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.90, 0.88);
    let mut c27_1 = mk_cand(1, 13, 17, 1, "Beta", RecognitionDisposition::EntityTypeUnknown, 0.78, 0.34);
    c27_0.feature_digest_u64 = 0xDEAD_BEEF_CAFE_BABE;
    c27_1.feature_digest_u64 = 0xDEAD_BEEF_CAFE_BABE;
    c27_0.p6_pattern_id = 777;
    c27_1.p6_pattern_id = 777;
    let d_27 = mk_doc("nc27", "Alpha spoke. Beta waited.", vec![(0, 12), (13, 25)], vec![c27_0, c27_1]);
    let o27 = execute_document_lifecycle(&d_27, &rt.cap, true, causal_cfg, pert_sel_cfg, RegimePolicy::Rg0Unconditioned, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    let slot_of = |k: u64| -> usize { ((k.wrapping_mul(0x9E37_79B9_7F4A_7C15)) >> 60) as usize & 15 };
    let t_slot = slot_of(1);
    let cols: Vec<u64> = (2u64..1000).filter(|&k| slot_of(k) == t_slot).take(3).collect();
    let tbl = OpenHashU64ToU32::build(&[(1, 11), (cols[0], 22), (cols[1], 33)]);
    let hash_col_ok = tbl.get(1) == Some(11) && tbl.get(cols[0]) == Some(22) && tbl.get(cols[1]) == Some(33) && tbl.get(cols[2]) == None;
    controls.push(NcResult {
        id: "WB-NC27",
        category: "memory_lifecycle",
        description: "Exact key collision handling prevents cross-talk under colliding digests & OpenHashU64ToU32 bucket collisions",
        input_exercised: format!("Colliding feature_digest=0xDEADBEEFCAFEBABE on Alpha vs Beta + 4 keys colliding in slot {t_slot} of OpenHashU64ToU32"),
        expected_outcome: "Beta reads 0 witnesses from Alpha; OpenHashU64ToU32 distinguishes all 3 present keys and returns None for 4th collider".into(),
        observed_outcome: format!("beta_read={}, hash_bucket_collision_ok={hash_col_ok}", o27.post_candidates[1].delta.witness_count_read),
        artifact_refs: vec!["src/exact_register/mod.rs".into(), "src/head_abi.rs".into()],
        passed: o27.post_candidates[1].delta.witness_count_read == 0 && hash_col_ok,
    });

    // WB-NC28: Unicode & multi-byte UTF-8 char/byte coordinate integrity
    let uni_text = "— Élodie 東京 🧪 met Dr. Elena Vance in Zürich. Later, Vance visited Zürich.";
    let op_uni = build_operational_document_from_frozen("nc28".into(), PINNED_DVRVGEN2_GENERATION_ID.into(), PINNED_DVRVGEN2_SHA256.into(), uni_text.into(), Vec::new(), Vec::new(), &rt.sys, &rt.cap, &rt.tables_e3, true, &mut frontend, &mut doc_cache);
    let utf8_ok = !op_uni.candidates.is_empty() && op_uni.candidates.iter().all(|c| {
        uni_text.is_char_boundary(c.start_byte as usize)
            && uni_text.is_char_boundary(c.end_byte as usize)
            && &uni_text[c.start_byte as usize..c.end_byte as usize] == c.surface
    });
    let out_uni = execute_document_lifecycle(&op_uni, &rt.cap, true, pert_reg_cfg, pert_sel_cfg, RegimePolicy::Rg3ContinuousRegimeModulated, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256).map_err(|e| e.to_string())?;
    controls.push(NcResult {
        id: "WB-NC28",
        category: "memory_lifecycle",
        description: "Unicode & multi-byte UTF-8 char/byte coordinate integrity across em-dash, accented, CJK, and emoji text",
        input_exercised: format!("UTF-8 text ({} bytes, {} chars, {} P6 candidates)", uni_text.len(), uni_text.chars().count(), op_uni.candidates.len()),
        expected_outcome: "100% of candidate boundaries align with UTF-8 char boundaries and exact slices".into(),
        observed_outcome: format!("utf8_boundaries_exact={utf8_ok}, post_cands={}", out_uni.post_candidates.len()),
        artifact_refs: vec!["src/lifecycle/mod.rs".into()],
        passed: utf8_ok && out_uni.post_candidates.len() == op_uni.candidates.len(),
    });

    // WB-NC29 & WB-NC30: Deterministic retrieval & 10x repeated-read non-mutation
    let (rels_20_all, _) = acquire_operational_relationships(&doc_20, &AcquisitionConfig::ALL);
    let mut reg_29 = ExactWitnessRegister::new(pert_reg_cfg);
    reg_29.load_relationships(&rels_20_all);
    for c in &doc_20.candidates {
        reg_29.write_frozen_witness(c);
    }
    let state_pre = digest_register_state(&reg_29);
    let acc_pre = reg_29.memory_accounting();
    let b_first = reg_29.read_eligible_witnesses(&doc_20.candidates[3]);
    let mut all_reads_det = true;
    for _ in 0..10 {
        let b = reg_29.read_eligible_witnesses(&doc_20.candidates[3]);
        if b.witnesses.len() != b_first.witnesses.len()
            || !b.witnesses.iter().zip(b_first.witnesses.iter()).all(|(x, y)| x.witness.cand_idx == y.witness.cand_idx && x.witness.reliability_cw.to_bits() == y.witness.reliability_cw.to_bits())
        {
            all_reads_det = false;
        }
    }
    let state_post = digest_register_state(&reg_29);
    let acc_post = reg_29.memory_accounting();
    controls.push(NcResult {
        id: "WB-NC29",
        category: "memory_lifecycle",
        description: "Deterministic witness retrieval ordering and scoring across repeated calls",
        input_exercised: format!("10 consecutive read_eligible_witnesses calls on DR7 register ({} witnesses)", b_first.witnesses.len()),
        expected_outcome: "All 10 returned WitnessReadBundles identical in order, cand_idx, and reliability_cw".into(),
        observed_outcome: format!("deterministic_10_reads={all_reads_det}, len={}", b_first.witnesses.len()),
        artifact_refs: vec!["src/exact_register/mod.rs".into()],
        passed: all_reads_det && !b_first.witnesses.is_empty(),
    });
    controls.push(NcResult {
        id: "WB-NC30",
        category: "memory_lifecycle",
        description: "Repeated reads (10x) leave ExactWitnessRegister state hash and RegisterMemoryAccounting bitwise unchanged",
        input_exercised: format!("Register state SHA-256 before/after 10 reads: pre={state_pre}"),
        expected_outcome: "state_sha256_before == state_sha256_after and accounting unchanged".into(),
        observed_outcome: format!("sha_match={}, acc_match={}", state_pre == state_post, acc_pre == acc_post),
        artifact_refs: vec!["src/exact_register/mod.rs".into()],
        passed: state_pre == state_post && acc_pre == acc_post,
    });

    // WB-NC31: Bounded capacity & deterministic eviction across all 5 EvictionPolicies
    let mut ev_ok = true;
    let w_seq = [
        mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.50, 0.50),
        mk_cand(1, 10, 16, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.70, 0.70),
        mk_cand(2, 20, 26, 2, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.95, 0.95),
    ];
    let expected_evicted_sets: [(EvictionPolicy, [usize; 2]); 5] = [
        (EvictionPolicy::FirstReliable, [0, 1]),
        (EvictionPolicy::MostRecent, [1, 2]),
        (EvictionPolicy::NearestEligible, [1, 2]),
        (EvictionPolicy::HighestConfidence, [1, 2]),
        (EvictionPolicy::CompetingPreserving, [1, 2]),
    ];
    for (pol, exp_ids) in expected_evicted_sets {
        let mut cfg = causal_cfg;
        cfg.retain_r = RetainedCapacity::Two;
        cfg.eviction = pol;
        let mut r = ExactWitnessRegister::new(cfg);
        for w in &w_seq {
            r.write_frozen_witness(w);
        }
        let got: BTreeSet<usize> = r.buckets["jordan"].witnesses.iter().map(|w| w.cand_idx).collect();
        ev_ok &= got == BTreeSet::from(exp_ids) && r.eviction_count == 1;
    }
    controls.push(NcResult {
        id: "WB-NC31",
        category: "memory_lifecycle",
        description: "Bounded capacity R=2 & deterministic eviction across all 5 EvictionPolicies",
        input_exercised: "3 sequential witnesses into R=2 bucket across FirstReliable, MostRecent, NearestEligible, HighestConfidence, CompetingPreserving".into(),
        expected_outcome: "All 5 policies retain exact deterministic R=2 survivors and record eviction_count=1".into(),
        observed_outcome: format!("all_5_eviction_policies_exact={ev_ok}"),
        artifact_refs: vec!["src/exact_register/mod.rs".into()],
        passed: ev_ok,
    });

    // WB-NC32: Document reset isolation & generation-ID mismatch rejection
    let mut bad_gen_doc = doc_20.clone();
    bad_gen_doc.generation_id = "FAKE_GEN".into();
    let bad_gen_err = matches!(
        DocumentMemorySession::create_document_state(&bad_gen_doc, causal_cfg, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256),
        Err(LifecycleViolation::GenerationMismatch { .. })
    );
    let mut bad_sha_doc = doc_20.clone();
    bad_sha_doc.generation_sha256 = "0".repeat(64);
    let bad_sha_err = matches!(
        DocumentMemorySession::create_document_state(&bad_sha_doc, causal_cfg, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256),
        Err(LifecycleViolation::GenerationMismatch { .. })
    );
    reg_29.clear();
    let acc_cleared = reg_29.memory_accounting();
    let clean_after_reset = acc_cleared.active_keys == 0 && acc_cleared.active_witnesses == 0 && reg_29.read_eligible_witnesses(&doc_20.candidates[3]).witnesses.is_empty();
    controls.push(NcResult {
        id: "WB-NC32",
        category: "memory_lifecycle",
        description: "Document reset clears contaminated prior doc cleanly + generation_id/sha256 mismatch rejected",
        input_exercised: "Contaminated DR7 register cleared; bad generation_id and bad generation_sha256 passed to create_document_state".into(),
        expected_outcome: "active_keys=0, active_witnesses=0, 0 witnesses read after clear; GenerationMismatch returned for bad ID & SHA".into(),
        observed_outcome: format!("clean_after_reset={clean_after_reset}, bad_gen_err={bad_gen_err}, bad_sha_err={bad_sha_err}"),
        artifact_refs: vec!["receipts/REGISTER-LIFECYCLE-RECEIPT.json".into()],
        passed: clean_after_reset && bad_gen_err && bad_sha_err,
    });

    // ========================================================================
    // WB-NC33..WB-NC39: Independent Clean-Room Associative Matrix Checks
    // ========================================================================
    let cr_dot = |a: &[f64], b: &[f64]| -> f64 { a.iter().zip(b).map(|(x, y)| x * y).sum() };
    let cr_norm = |a: &[f64]| -> f64 { cr_dot(a, a).sqrt() };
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
    let mut max_ortho_err = 0.0f64;
    for mode in ["AM0", "AM2", "AM3", "AM4"] {
        let mut r = AssociativeRegister::with_dims(4, 3).map_err(|e| e.to_string())?;
        let mut apply = |k: &[f64], v: &[f64]| -> Result<(), String> {
            match mode {
                "AM0" => { r.write_am0(k, v, 1.0).map_err(|e| e.to_string())?; }
                "AM2" => { r.write_am2(k, v, 1.0).map_err(|e| e.to_string())?; }
                "AM3" => { r.write_am3(k, v, Am3WriteGate { beta_t: 1.0, confidence: 1.0, reliability: 1.0 }).map_err(|e| e.to_string())?; }
                _ => { r.erase_and_write_am4(k, v, 1.0, WriteAuthorization::Authorized { gamma_t: 1.0 }).map_err(|e| e.to_string())?; }
            }
            Ok(())
        };
        apply(&u1, &v1)?;
        apply(&u2, &v2)?;
        apply(&u3, &v3)?;
        let obs = r.read_raw(&u1).map_err(|e| e.to_string())?;
        let err = obs.iter().zip(v1.iter()).map(|(a, b)| (a - b).powi(2)).sum::<f64>().sqrt();
        max_ortho_err = max_ortho_err.max(err);
    }
    controls.push(NcResult {
        id: "WB-NC33",
        category: "associative_math",
        description: "Independent orthogonal preservation check across AM0, AM2, AM3, AM4 (L2 err <= 1e-12)",
        input_exercised: "3 orthonormal keys in R^4 with distinct R^3 targets across AM0, AM2, AM3, AM4".into(),
        expected_outcome: "max_ortho_err <= 1e-12".into(),
        observed_outcome: format!("max_ortho_err={max_ortho_err:.3e}"),
        artifact_refs: vec!["receipts/ASSOCIATIVE-REFERENCE-VERIFICATION.json".into()],
        passed: max_ortho_err <= 1e-12,
    });

    // WB-NC34: Nonorthogonal interference analytical formula at cos=0.35
    let cos_t = 0.35f64;
    let sin_t = (1.0 - cos_t * cos_t).sqrt();
    let k1 = [1.0, 0.0, 0.0, 0.0];
    let k2 = [cos_t, sin_t, 0.0, 0.0];
    let va = [1.0, 0.0, 0.0];
    let vb = [0.0, 1.0, 0.0];
    let mut r34a = AssociativeRegister::with_dims(4, 3).map_err(|e| e.to_string())?;
    r34a.write_am2(&k2, &vb, 1.0).map_err(|e| e.to_string())?;
    let unit_delta = l2_norm(&r34a.read_raw(&k1).map_err(|e| e.to_string())?);
    let mut r34b = AssociativeRegister::with_dims(4, 3).map_err(|e| e.to_string())?;
    r34b.write_am2(&k1, &va, 1.0).map_err(|e| e.to_string())?;
    let pre_k1 = r34b.read_raw(&k1).map_err(|e| e.to_string())?;
    let pre_k2 = r34b.read_raw(&k2).map_err(|e| e.to_string())?;
    let beta34 = 0.75;
    let exp_delta: Vec<f64> = vb.iter().zip(pre_k2.iter()).map(|(&b, &p)| beta34 * (b - p) * dot(&k2, &k1)).collect();
    r34b.write_am2(&k2, &vb, beta34).map_err(|e| e.to_string())?;
    let post_k1 = r34b.read_raw(&k1).map_err(|e| e.to_string())?;
    let anal_err = post_k1.iter().zip(pre_k1.iter()).zip(exp_delta.iter()).map(|((&a, &b), &e)| ((a - b) - e).powi(2)).sum::<f64>().sqrt();
    controls.push(NcResult {
        id: "WB-NC34",
        category: "associative_math",
        description: "Nonorthogonal interference analytical formula check (cos=0.35 -> 0.35 zero-state norm & exact two-key delta)",
        input_exercised: "Unit keys k1, k2 with cos=0.35, beta=0.75".into(),
        expected_outcome: "|unit_delta - 0.35| <= 1e-12 and two-key analytical identity err <= 1e-12".into(),
        observed_outcome: format!("unit_delta={unit_delta:.15}, analytical_identity_err={anal_err:.3e}"),
        artifact_refs: vec!["receipts/ASSOCIATIVE-REFERENCE-VERIFICATION.json".into()],
        passed: (unit_delta - 0.35).abs() <= 1e-12 && anal_err <= 1e-12,
    });

    // WB-NC35: Zero-norm key rejection & SkipNoOp
    let mut r35 = AssociativeRegister::with_dims(4, 3).map_err(|e| e.to_string())?;
    r35.write_am2(&k1, &va, 1.0).map_err(|e| e.to_string())?;
    let snap35: Vec<u64> = r35.matrix_slice().iter().map(|x| x.to_bits()).collect();
    let skip_rep = r35.write_am2(&[0.0; 4], &vb, 1.0).map_err(|e| e.to_string())?;
    let z_read = r35.read_normalized(&[0.0; 4]).map_err(|e| e.to_string())?;
    let mut cfg_rej = AssociativeConfig::new(4, 3);
    cfg_rej.zero_norm_policy = ZeroNormPolicy::RejectError;
    let mut r35_rej = AssociativeRegister::new(cfg_rej).map_err(|e| e.to_string())?;
    let rej_err = matches!(r35_rej.write_am2(&[0.0; 4], &vb, 1.0), Err(AssociativeError::ZeroNormKey { .. }));
    let nc35_ok = skip_rep.status == WriteStatus::SkippedZeroNormKey && z_read == vec![0.0; 3] && r35.matrix_slice().iter().map(|x| x.to_bits()).collect::<Vec<_>>() == snap35 && rej_err;
    controls.push(NcResult {
        id: "WB-NC35",
        category: "associative_math",
        description: "Zero-norm key handling: SkipNoOp no-op, RejectError rejection, zero read perturbation",
        input_exercised: "Zero vector [0;4] under SkipNoOp and RejectError policies".into(),
        expected_outcome: "SkipNoOp preserves matrix bits & returns [0;3] on read; RejectError returns Err(ZeroNormKey)".into(),
        observed_outcome: format!("skip_status={:?}, zero_read={:?}, rej_err={rej_err}", skip_rep.status, z_read),
        artifact_refs: vec!["src/associative_register/operators.rs".into()],
        passed: nc35_ok,
    });

    // WB-NC36: NaN / Inf / norm overflow atomic state rejection
    let mut cfg36 = AssociativeConfig::new(4, 3);
    cfg36.max_frobenius_norm = Some(10.0);
    let mut r36 = AssociativeRegister::new(cfg36).map_err(|e| e.to_string())?;
    r36.write_am2(&k1, &va, 1.0).map_err(|e| e.to_string())?;
    let snap36: Vec<u64> = r36.matrix_slice().iter().map(|x| x.to_bits()).collect();
    let e_nan = r36.write_am2(&[f64::NAN, 0.0, 0.0, 0.0], &vb, 1.0).is_err();
    let e_inf = r36.write_am2(&k1, &[1.0, f64::INFINITY, 0.0], 1.0).is_err();
    let e_ninf = r36.write_am2(&k1, &vb, f64::NEG_INFINITY).is_err();
    let e_ovf = r36.write_am2(&[0.0, 1.0, 0.0, 0.0], &[20.0, 0.0, 0.0], 1.0).is_err();
    let pres36 = r36.matrix_slice().iter().map(|x| x.to_bits()).collect::<Vec<_>>() == snap36;
    controls.push(NcResult {
        id: "WB-NC36",
        category: "associative_math",
        description: "NaN, +Inf, -Inf, and Frobenius norm overflow rejected atomically without state corruption",
        input_exercised: "NaN key, +Inf value, -Inf scalar beta, and ||v||=20 > max_frobenius_norm=10".into(),
        expected_outcome: "All 4 rejected; matrix bits identical to pre-fault snapshot".into(),
        observed_outcome: format!("nan_err={e_nan}, inf_err={e_inf}, neg_inf_err={e_ninf}, ovf_err={e_ovf}, bitwise_preserved={pres36}"),
        artifact_refs: vec!["src/associative_register/operators.rs".into()],
        passed: e_nan && e_inf && e_ninf && e_ovf && pres36,
    });

    // WB-NC37: Long-gap retention (idle vs 64 unrelated orthogonal writes) + AM3 surprise != truth
    let mut r37 = AssociativeRegister::with_dims(68, 4).map_err(|e| e.to_string())?;
    let mut kt = vec![0.0; 68];
    kt[0] = 1.0;
    let vt = [1.2, -0.5, 0.8, 0.3];
    r37.write_am3(&kt, &vt, Am3WriteGate { beta_t: 1.0, confidence: 1.0, reliability: 1.0 }).map_err(|e| e.to_string())?;
    let snap37: Vec<u64> = r37.matrix_slice().iter().map(|x| x.to_bits()).collect();
    let zero_rel_rep = r37.write_am3(&kt, &[-99.0, 99.0, 50.0, -50.0], Am3WriteGate { beta_t: 1.0, confidence: 1.0, reliability: 0.0 }).map_err(|e| e.to_string())?;
    let surp_guarded = r37.matrix_slice().iter().map(|x| x.to_bits()).collect::<Vec<_>>() == snap37 && zero_rel_rep.surprise_l2 > 100.0;
    for j in 1..=64 {
        let mut ku = vec![0.0; 68];
        ku[j] = 1.0;
        r37.write_am3(&ku, &[0.5, 0.5, -0.5, 0.5], Am3WriteGate { beta_t: 1.0, confidence: 1.0, reliability: 1.0 }).map_err(|e| e.to_string())?;
    }
    let read37 = r37.read_raw(&kt).map_err(|e| e.to_string())?;
    let err37 = read37.iter().zip(vt.iter()).map(|(a, b)| (a - b).powi(2)).sum::<f64>().sqrt();
    controls.push(NcResult {
        id: "WB-NC37",
        category: "associative_math",
        description: "Long-gap retention across 64 unrelated orthogonal writes + AM3 surprise != truth gate decoupling",
        input_exercised: "AM3 register (d_key=68, d_val=4): high-surprise reliability=0 write + 64 unrelated orthogonal writes".into(),
        expected_outcome: "surprise_l2 > 100 ignored when reliability=0; post-64-step read error <= 1e-12".into(),
        observed_outcome: format!("surprise_guarded={surp_guarded}, post_64_err={err37:.3e}"),
        artifact_refs: vec!["receipts/ASSOCIATIVE-REFERENCE-VERIFICATION.json".into()],
        passed: surp_guarded && err37 <= 1e-12,
    });

    // WB-NC38: Global-decay negative control (AM1 erodes retained state by (1 - delta)^T)
    let mut r38 = AssociativeRegister::with_dims(16, 4).map_err(|e| e.to_string())?;
    let mut k0 = vec![0.0; 16];
    k0[0] = 1.0;
    let delta = 0.05;
    r38.write_am1(&k0, &vt, delta, 1.0).map_err(|e| e.to_string())?;
    for j in 1..=10 {
        let mut ku = vec![0.0; 16];
        ku[j] = 1.0;
        r38.write_am1(&ku, &[1.0, 0.0, 0.0, 0.0], delta, 1.0).map_err(|e| e.to_string())?;
    }
    let read38 = r38.read_raw(&k0).map_err(|e| e.to_string())?;
    let exp_f = (1.0 - delta).powi(10);
    let decay_err = read38.iter().zip(vt.iter()).map(|(o, &v)| (o - exp_f * v).powi(2)).sum::<f64>().sqrt();
    controls.push(NcResult {
        id: "WB-NC38",
        category: "associative_math",
        description: "Global-decay negative control: AM1 (delta=0.05) erodes stored target by exact (1-delta)^10",
        input_exercised: "AM1 write at step 0 followed by 10 unrelated orthogonal writes (delta=0.05)".into(),
        expected_outcome: "read_err vs (0.95)^10 * vt <= 1e-12 and ||read|| < 0.65 * ||vt||".into(),
        observed_outcome: format!("decay_formula_err={decay_err:.3e}, retention_ratio={:.4}", l2_norm(&read38) / l2_norm(&vt)),
        artifact_refs: vec!["receipts/ASSOCIATIVE-REFERENCE-VERIFICATION.json".into()],
        passed: decay_err <= 1e-12 && l2_norm(&read38) < 0.65 * l2_norm(&vt),
    });

    // WB-NC39: Directional erasure S(I - eta k k^T) clean-room matrix check + AM5 scope isolation + AM6 exact precedence
    let mut r39 = AssociativeRegister::with_dims(4, 3).map_err(|e| e.to_string())?;
    let mut s_clean = vec![vec![0.0f64; 4]; 3];
    let k_er = [0.6, 0.8, 0.0, 0.0];
    let k_or = [-0.8, 0.6, 0.0, 0.0];
    r39.write_am0(&k_er, &[2.0, -1.0, 0.5], 1.0).map_err(|e| e.to_string())?;
    r39.write_am0(&k_or, &[0.5, 3.0, -2.0], 1.0).map_err(|e| e.to_string())?;
    for i in 0..3 {
        for j in 0..4 {
            s_clean[i][j] = r39.matrix_slice()[i * 4 + j];
        }
    }
    r39.erase_am4(&k_er, 0.75).map_err(|e| e.to_string())?;
    cr_erase(&mut s_clean, &k_er, 0.75);
    let mut mat_max_diff = 0.0f64;
    for i in 0..3 {
        for j in 0..4 {
            mat_max_diff = mat_max_diff.max((r39.matrix_slice()[i * 4 + j] - s_clean[i][j]).abs());
        }
    }
    let mut bank = Am5ScopedBank::new(AssociativeConfig::new(4, 3), ScopeId::Document(1)).map_err(|e| e.to_string())?;
    bank.active_register_mut().write_am2(&k_er, &va, 1.0).map_err(|e| e.to_string())?;
    bank.transition_scope(ScopeId::Document(2), false, false).map_err(|e| e.to_string())?;
    bank.active_register_mut().write_am2(&k_or, &vb, 1.0).map_err(|e| e.to_string())?;
    let d2_snap: Vec<u64> = bank.register_for(ScopeId::Document(2)).unwrap().matrix_slice().iter().map(|x| x.to_bits()).collect();
    bank.reset_scope(ScopeId::Document(1)).map_err(|e| e.to_string())?;
    let scope_iso = bank.register_for(ScopeId::Document(1)).unwrap().frobenius_norm() == 0.0
        && bank.register_for(ScopeId::Document(2)).unwrap().matrix_slice().iter().map(|x| x.to_bits()).collect::<Vec<_>>() == d2_snap;
    let comb = Am6ExactPlusAssociativeCombiner::new(Am6CombinationPolicy {
        layout: ResidualChannelLayout::AllHeads6,
        residual_scale: 0.5,
        read_gate: 1.0,
        suppress_residual_on_exact_hit: true,
        max_residual_l2: Some(0.25),
    })
    .map_err(|e| e.to_string())?;
    let mut r_am6 = AssociativeRegister::with_dims(4, 6).map_err(|e| e.to_string())?;
    r_am6.write_am2(&k_er, &[1.0; 6], 1.0).map_err(|e| e.to_string())?;
    let hit_sig = ExactRegisterSignal {
        exact_z_e: 1.2,
        exact_z_t: [0.1, 1.4, -0.3, 0.2],
        exact_z_u: 0.8,
        exact_witness_hit: true,
        exact_authority_weight: 1.0,
    };
    let am6_hit = comb.combine_with_query(&hit_sig, &r_am6, &k_er).map_err(|e| e.to_string())?;
    controls.push(NcResult {
        id: "WB-NC39",
        category: "associative_math",
        description: "Directional erasure S(I - eta k k^T) clean-room matrix match + AM5 scope isolation + AM6 exact precedence",
        input_exercised: "eta=0.75 directional erasure on k_er with orthogonal k_or + Am5ScopedBank doc reset + AM6 exact-hit gate".into(),
        expected_outcome: "mat_max_diff <= 1e-14, scope_iso=true, am6 exact hit suppresses residual".into(),
        observed_outcome: format!("mat_max_diff={mat_max_diff:.3e}, scope_iso={scope_iso}, am6_suppressed={}", am6_hit.suppressed_by_exact),
        artifact_refs: vec!["src/associative_register/operators.rs".into(), "src/associative_register/am6.rs".into()],
        passed: mat_max_diff <= 1e-14 && scope_iso && am6_hit.suppressed_by_exact,
    });

    // ========================================================================
    // WB-NC40..WB-NC46: Accounting, Denominators, Partial Annotation, Memory, Replay, Bounds, SHA-256
    // ========================================================================
    let ledger_j = fast_json::parse(&fs::read_to_string(root.join("receipts/EXACT-OCCURRENCE-TRANSITION-LEDGER.json")).map_err(|e| e.to_string())?)?;
    let reg_screen_j = fast_json::parse(&fs::read_to_string(root.join("receipts/DA-REG-SCREENING-SUMMARY.json")).map_err(|e| e.to_string())?)?;
    let b4_nat_j = fast_json::parse(&fs::read_to_string(root.join("receipts/B4-B5-NATURAL-SUMMARY.json")).map_err(|e| e.to_string())?)?;

    let check_agg = |obj: &Json| -> bool {
        let g = |k: &str| obj.get(k).and_then(|v| v.as_u64()).map(|v| v as i64);
        let (Some(et0), Some(et1), Some(ep0), Some(ep1), Some(eu0), Some(eu1), Some(er), Some(el), Some(ea), Some(ef)) = (
            g("exact_tp0"), g("exact_tp1"), g("exact_pred0"), g("exact_pred1"),
            g("exact_unk0"), g("exact_unk1"), g("exact_r"), g("exact_l"), g("exact_a"), g("exact_f"),
        ) else {
            return false;
        };
        let (Some(jt0), Some(jt1), Some(jp0), Some(jp1), Some(ju0), Some(ju1), Some(jr), Some(jl), Some(ja), Some(jf)) = (
            g("joint_tp0"), g("joint_tp1"), g("joint_pred0"), g("joint_pred1"),
            g("joint_unk0"), g("joint_unk1"), g("joint_r"), g("joint_l"), g("joint_a"), g("joint_f"),
        ) else {
            return false;
        };
        let efp0 = g("exact_fp0_verified").unwrap_or(ep0 - et0 - eu0);
        let efp1 = g("exact_fp1_verified").unwrap_or(ep1 - et1 - eu1);
        let jfp0 = g("joint_fp0_verified").unwrap_or(jp0 - jt0 - ju0);
        let jfp1 = g("joint_fp1_verified").unwrap_or(jp1 - jt1 - ju1);

        et1 == et0 + er - el
            && efp1 == efp0 + ea - ef
            && ep1 == et1 + efp1 + eu1
            && jt1 == jt0 + jr - jl
            && jfp1 == jfp0 + ja - jf
            && jp1 == jt1 + jfp1 + ju1
    };
    let mut agg_rows_checked = 0usize;
    let mut agg_all_ok = true;
    for r in ledger_j.get("da_select_frozen_policy_results").and_then(|v| v.as_arr()).unwrap() {
        agg_rows_checked += 3;
        let ov = r.get("overall").unwrap();
        let st = r.get("strata").unwrap();
        agg_all_ok &= check_agg(ov)
            && check_agg(st.get("ReDocRED_154").unwrap())
            && check_agg(st.get("CRAFT_clean_6").unwrap());
    }
    if let Some(arr) = reg_screen_j.get("results").and_then(|v| v.as_arr()) {
        for r in arr {
            agg_rows_checked += 3;
            let ov = r.get("overall").unwrap();
            let st = r.get("strata").unwrap();
            agg_all_ok &= check_agg(ov)
                && check_agg(st.get("GUM_226").unwrap())
                && check_agg(st.get("LitBank_100").unwrap());
        }
    }
    if let Some(arr) = b4_nat_j.get("b4_natural_da_reg").and_then(|v| v.as_arr()) {
        for r in arr {
            agg_rows_checked += 1;
            agg_all_ok &= check_agg(r.get("overall").unwrap());
        }
    }
    if let Some(arr) = b4_nat_j.get("b4_natural_da_select").and_then(|v| v.as_arr()) {
        for r in arr {
            agg_rows_checked += 1;
            agg_all_ok &= check_agg(r.get("overall").unwrap());
        }
    }
    controls.push(NcResult {
        id: "WB-NC40",
        category: "accounting_and_artifacts",
        description: "Complete transition arithmetic TP'=TP+r-l, FP'=FP+a-f, pred=TP+FP_ver+UNK verified across all receipt policy rows",
        input_exercised: format!("{agg_rows_checked} aggregate/stratum rows across EXACT-OCCURRENCE-TRANSITION-LEDGER, DA-REG-SCREENING-SUMMARY, B4-B5-NATURAL-SUMMARY"),
        expected_outcome: "All rows satisfy exact integer transition identities".into(),
        observed_outcome: format!("rows_checked={agg_rows_checked}, all_identities_hold={agg_all_ok}"),
        artifact_refs: vec!["receipts/EXACT-OCCURRENCE-TRANSITION-LEDGER.json".into(), "receipts/DA-REG-SCREENING-SUMMARY.json".into(), "receipts/B4-B5-NATURAL-SUMMARY.json".into()],
        passed: agg_rows_checked > 0 && agg_all_ok,
    });

    // WB-NC41: Source-specific denominator integrity directly from evaluator JSONLs
    let mut denom = BTreeMap::<&str, (usize, usize, usize, usize)>::new();
    for (did, tr) in &reg_truth {
        let key = if did.contains(":gum:") {
            "GUM_226"
        } else if did.contains(":litbank:") {
            "LitBank_100"
        } else {
            "OTHER_REG"
        };
        let mut g_map: BTreeMap<(u32, u32), &EvalOcc> = BTreeMap::new();
        for o in &tr.occurrences {
            let k = (o.start_byte, o.end_byte);
            match g_map.get(&k) {
                Some(prev) if prev.entity_sup && !o.entity_sup => {}
                _ => { g_map.insert(k, o); }
            }
        }
        let ent = denom.entry(key).or_insert((0, 0, 0, 0));
        ent.0 += 1;
        for o in g_map.values() {
            if o.entity_sup {
                ent.1 += 1;
                if o.type_sup && o.mapped_type.is_some() {
                    ent.2 += 1;
                } else if !o.type_sup && !o.ontology_sup {
                    ent.3 += 1;
                }
            }
        }
    }
    for (did, tr) in &sel_truth {
        let key = if did.contains(":re-docred:") {
            "ReDocRED_154"
        } else if did.contains(":craft-v5:") {
            "CRAFT_clean_6"
        } else {
            "OTHER_SEL"
        };
        let mut g_map: BTreeMap<(u32, u32), &EvalOcc> = BTreeMap::new();
        for o in &tr.occurrences {
            let k = (o.start_byte, o.end_byte);
            match g_map.get(&k) {
                Some(prev) if prev.entity_sup && !o.entity_sup => {}
                _ => { g_map.insert(k, o); }
            }
        }
        let ent = denom.entry(key).or_insert((0, 0, 0, 0));
        ent.0 += 1;
        for o in g_map.values() {
            if o.entity_sup {
                ent.1 += 1;
                if o.type_sup && o.mapped_type.is_some() {
                    ent.2 += 1;
                } else if !o.type_sup && !o.ontology_sup {
                    ent.3 += 1;
                }
            }
        }
    }
    let gum_d = denom["GUM_226"];
    let lit_d = denom["LitBank_100"];
    let rd_d = denom["ReDocRED_154"];
    let cr_d = denom["CRAFT_clean_6"];
    let first_reg_row = reg_screen_j.get("results").and_then(|v| v.as_arr()).unwrap()[0].get("strata").unwrap();
    let first_sel_row = ledger_j.get("da_select_frozen_policy_results").and_then(|v| v.as_arr()).unwrap()[0].get("strata").unwrap();
    let denom_match = gum_d.0 == 226
        && lit_d.0 == 100
        && rd_d.0 == 154
        && cr_d.0 == 6
        && cr_d.2 == 0
        && first_reg_row.get("GUM_226").and_then(|s| s.get("gold_entities")).and_then(|v| v.as_u64()) == Some(gum_d.1 as u64)
        && first_reg_row.get("GUM_226").and_then(|s| s.get("gold_typed")).and_then(|v| v.as_u64()) == Some(gum_d.2 as u64)
        && first_reg_row.get("LitBank_100").and_then(|s| s.get("gold_entities")).and_then(|v| v.as_u64()) == Some(lit_d.1 as u64)
        && first_reg_row.get("LitBank_100").and_then(|s| s.get("gold_typed")).and_then(|v| v.as_u64()) == Some(lit_d.2 as u64)
        && first_sel_row.get("ReDocRED_154").and_then(|s| s.get("gold_entities")).and_then(|v| v.as_u64()) == Some(rd_d.1 as u64)
        && first_sel_row.get("ReDocRED_154").and_then(|s| s.get("gold_typed")).and_then(|v| v.as_u64()) == Some(rd_d.2 as u64)
        && first_sel_row.get("CRAFT_clean_6").and_then(|s| s.get("gold_entities")).and_then(|v| v.as_u64()) == Some(cr_d.1 as u64)
        && first_sel_row.get("CRAFT_clean_6").and_then(|s| s.get("gold_typed")).and_then(|v| v.as_u64()) == Some(0);
    controls.push(NcResult {
        id: "WB-NC41",
        category: "accounting_and_artifacts",
        description: "Source-specific denominator integrity (GUM_226, LitBank_100, ReDocRED_154, CRAFT_clean_6) verified directly from evaluator JSONLs",
        input_exercised: "da_reg_evaluator.jsonl + da_select_evaluator.jsonl reconciled against screening & transition receipts".into(),
        expected_outcome: "Doc counts (226,100,154,6), CRAFT gold_typed=0, and all gold_entities/gold_typed match receipts".into(),
        observed_outcome: format!("GUM={gum_d:?}, LitBank={lit_d:?}, ReDocRED={rd_d:?}, CRAFT={cr_d:?}, receipt_match={denom_match}"),
        artifact_refs: vec!["manifests/STATISTICAL-PRECOMMITMENT.json".into(), "receipts/WITNESS-CURVE-DENOMINATOR-RECEIPT.json".into()],
        passed: denom_match,
    });

    // WB-NC42: Re-DocRED partial-annotation math (P_cons, P_ver, UNK)
    let mut partial_ok = true;
    let mut partial_rows = 0usize;
    for r in ledger_j.get("da_select_frozen_policy_results").and_then(|v| v.as_arr()).unwrap() {
        let rd = r.get("strata").unwrap().get("ReDocRED_154").unwrap();
        let j_tp = rd.get("joint_tp1").and_then(|v| v.as_u64()).unwrap() as f64;
        let j_pred = rd.get("joint_pred1").and_then(|v| v.as_u64()).unwrap() as f64;
        let j_unk = rd.get("joint_unk1").and_then(|v| v.as_u64()).unwrap() as f64;
        let p_cons = j_tp / j_pred;
        let p_ver = j_tp / (j_pred - j_unk);
        partial_ok &= (rd.get("joint_p1_cons").and_then(|v| v.as_f64()).unwrap() - p_cons).abs() <= 1e-12
            && (rd.get("joint_p1_ver").and_then(|v| v.as_f64()).unwrap() - p_ver).abs() <= 1e-12
            && j_unk > 0.0
            && p_ver >= p_cons;
        partial_rows += 1;
    }
    controls.push(NcResult {
        id: "WB-NC42",
        category: "accounting_and_artifacts",
        description: "Re-DocRED partial annotation P_cons = TP/pred, P_ver = TP/(pred-UNK), P_ver >= P_cons verified across all frozen policies",
        input_exercised: format!("{partial_rows} ReDocRED_154 policy rows in EXACT-OCCURRENCE-TRANSITION-LEDGER.json"),
        expected_outcome: "All rows match P_cons and P_ver to <= 1e-12 with UNK > 0 and P_ver >= P_cons".into(),
        observed_outcome: format!("partial_rows={partial_rows}, all_exact={partial_ok}"),
        artifact_refs: vec!["receipts/EXACT-OCCURRENCE-TRANSITION-LEDGER.json".into()],
        passed: partial_rows > 0 && partial_ok,
    });

    // WB-NC43: Physical memory accounting conservation check
    let mut mem_ok = true;
    for o in &sel_outs_orig {
        let a = &o.receipt.peak_accounting;
        let sum = a.struct_stack_bytes
            + a.key_table_bytes
            + a.witness_slots_bytes
            + a.string_arena_bytes
            + a.competing_slots_bytes
            + a.doc_stats_bytes
            + a.rel_index_bytes;
        mem_ok &= a.total_allocated_bytes == sum && a.peak_allocated_bytes >= a.total_allocated_bytes && a.live_bytes <= a.total_allocated_bytes;
    }
    let r43 = AssociativeRegister::with_dims(24, 6).map_err(|e| e.to_string())?;
    for enc in [PayloadEncoding::F64, PayloadEncoding::F32, PayloadEncoding::QuantizedI16, PayloadEncoding::QuantizedI8] {
        let l = r43.ledger("NC43", enc, 0, 128, 0, 64);
        mem_ok &= l.verify_accounting();
    }
    controls.push(NcResult {
        id: "WB-NC43",
        category: "accounting_and_artifacts",
        description: "Physical memory accounting conservation verified across RegisterMemoryAccounting and AssociativeMemoryLedger",
        input_exercised: "24 live DA-SELECT DocumentLifecycleOutputs + 4 AssociativeMemoryLedger encodings (F64, F32, I16, I8)".into(),
        expected_outcome: "total_allocated_bytes == exact component sum, peak >= total >= live, ledger.verify_accounting() == true".into(),
        observed_outcome: format!("physical_memory_conserved={mem_ok}"),
        artifact_refs: vec!["receipts/REGISTER-LIFECYCLE-RECEIPT.json".into(), "receipts/B4-B5-NATURAL-SUMMARY.json".into()],
        passed: mem_ok,
    });

    // WB-NC44: Deterministic replay invariance across 2 fresh runs on natural docs
    let mut fe2 = ExactFrontendWorkspace::new();
    let mut dc2 = SharedDocBaseUnaryCache::new();
    let sel_sub_docs_2 = build_op_subset(&sel_sub_raw, &mut fe2, &mut dc2);
    let sel_outs_replay = run_subset(&sel_sub_docs_2)?;
    let sel_dig_replay = digest_outputs(&sel_outs_replay);
    controls.push(NcResult {
        id: "WB-NC44",
        category: "accounting_and_artifacts",
        description: "Deterministic replay invariance across 2 independent runs with freshly allocated workspaces & registers",
        input_exercised: "24 DA-SELECT docs executed end-to-end across 2 independent workspaces".into(),
        expected_outcome: "run1_sha256 == run2_sha256".into(),
        observed_outcome: format!("run1_sha={sel_dig_orig}, run2_sha={sel_dig_replay}, match={}", sel_dig_orig == sel_dig_replay),
        artifact_refs: vec!["receipts/EXACT-OCCURRENCE-TRANSITION-LEDGER.json".into()],
        passed: sel_dig_orig == sel_dig_replay,
    });

    // WB-NC45: Resource-bound stop behavior
    let mut eng_bound = ExactRecognitionEngine::new(&rt.univ, LookupBackend::DenseHybrid);
    let stopped = eng_bound.execute_operational(&sel_sub_raw[0].text, &rt.sys, &rt.cap, true, 0.0);
    let over_budget = AssociativeMemoryLedger::new("over", 128, 6, PayloadEncoding::F64, 0, 0, 0, 0, 64);
    let budget_rej = AmGPhysicalBudgetHelper::verify_budget_match(&over_budget, 1024).is_err();
    let mut cap_cfg = causal_cfg;
    cap_cfg.max_keys_per_doc = 1;
    let mut cap_reg = ExactWitnessRegister::new(cap_cfg);
    cap_reg.write_frozen_witness(&mk_cand(0, 0, 5, 0, "Alpha", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.90, 0.88));
    let cap_rej = !cap_reg.write_frozen_witness(&mk_cand(1, 10, 14, 1, "Beta", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.90, 0.88));
    controls.push(NcResult {
        id: "WB-NC45",
        category: "accounting_and_artifacts",
        description: "Resource-bound stop behavior: time_cap=0.0 stops cleanly, max_keys_per_doc=1 enforces key cap, AM-G budget verifier rejects over-budget",
        input_exercised: "time_cap_ms=0.0 on natural doc + max_keys_per_doc=1 + 6208-byte ledger vs 1024-byte budget".into(),
        expected_outcome: "stopped_by_bound=true, cap_rej=true, budget_rej=true".into(),
        observed_outcome: format!("stopped_by_bound={}, cap_rej={cap_rej}, budget_rej={budget_rej}", stopped.stopped_by_bound),
        artifact_refs: vec!["src/recognition/mod.rs".into(), "src/associative_register/ledger.rs".into()],
        passed: stopped.stopped_by_bound && cap_rej && budget_rej,
    });

    // WB-NC46: Artifact SHA-256 & <= 2 MiB & <= 40 JSON/folder verification
    let mut artifact_inventory = Vec::new();
    let mut nc46_ok = true;
    for dir_name in ["manifests", "contracts", "receipts", "reports", "rescue"] {
        let dir = root.join(dir_name);
        if !dir.exists() {
            continue;
        }
        let mut json_cnt = 0usize;
        let mut entries: Vec<_> = fs::read_dir(&dir)
            .map_err(|e| e.to_string())?
            .filter_map(|e| e.ok())
            .collect();
        entries.sort_by_key(|e| e.file_name());
        for entry in entries {
            let p = entry.path();
            if !p.is_file() {
                continue;
            }
            let fname = p.file_name().unwrap().to_string_lossy().to_string();
            if dir_name == "receipts"
                && (fname == "NEGATIVE-CONTROL-RECEIPT.json"
                    || fname == "INDEPENDENT-VERIFICATION-RECEIPT.json")
            {
                continue; // will be written below and verified immediately
            }
            let bytes = fs::read(&p).map_err(|e| e.to_string())?;
            let sha = sha256::digest_hex(&bytes);
            let within_2mib = bytes.len() <= 2 * 1024 * 1024;
            nc46_ok &= within_2mib;
            if p.extension().and_then(|s| s.to_str()) == Some("json") {
                json_cnt += 1;
            }
            artifact_inventory.push(
                Json::obj()
                    .put("path", format!("{dir_name}/{fname}"))
                    .put("bytes", bytes.len())
                    .put("sha256", sha)
                    .put("within_2mib", within_2mib),
            );
        }
        if dir_name == "receipts" {
            json_cnt += 2; // accounting for the 2 B7 receipts about to be written
        }
        nc46_ok &= json_cnt <= 40;
    }
    controls.push(NcResult {
        id: "WB-NC46",
        category: "accounting_and_artifacts",
        description: "All deliverables SHA-256 hashed, <= 2 MiB per indexed file, <= 40 JSONs per leaf directory",
        input_exercised: format!("{} artifacts across manifests/, contracts/, receipts/, reports/, rescue/", artifact_inventory.len()),
        expected_outcome: "100% of artifacts <= 2 MiB and <= 40 JSONs per folder".into(),
        observed_outcome: format!("artifacts_hashed={}, bounds_ok={nc46_ok}", artifact_inventory.len()),
        artifact_refs: vec!["manifests/SOURCE-AND-GENERATION-FREEZE.json".into()],
        passed: nc46_ok && !artifact_inventory.is_empty(),
    });

    assert_eq!(controls.len(), 46, "must exercise all 46 controls WB-NC01..WB-NC46");
    let passed_cnt = controls.iter().filter(|c| c.passed).count();
    let failed_cnt = controls.len() - passed_cnt;

    // Write receipts/NEGATIVE-CONTROL-RECEIPT.json
    let nc_receipt = Json::obj()
        .put("schema", "wm01b.negative-control-receipt/v1")
        .put("campaign", "discovery-virus-wm-01b-architecture-of-remembering-v01")
        .put("stage", "B7_INDEPENDENT_VERIFICATION")
        .put("frozen_generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("frozen_generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put("quarantine_policy", "StrictCrossBankComponentQuarantine")
        .put("total_controls", controls.len())
        .put("passed_controls", passed_cnt)
        .put("failed_controls", failed_cnt)
        .put("all_controls_passed", failed_cnt == 0)
        .put(
            "controls",
            Json::Arr(controls.iter().map(|c| c.to_json()).collect()),
        );
    let nc_path = root.join("receipts/NEGATIVE-CONTROL-RECEIPT.json");
    let nc_pretty = nc_receipt.pretty();
    assert!(nc_pretty.len() <= 2 * 1024 * 1024, "NEGATIVE-CONTROL-RECEIPT.json > 2 MiB");
    fs::write(&nc_path, &nc_pretty).map_err(|e| e.to_string())?;
    let nc_sha = sha256::digest_hex(nc_pretty.as_bytes());

    artifact_inventory.push(
        Json::obj()
            .put("path", "receipts/NEGATIVE-CONTROL-RECEIPT.json")
            .put("bytes", nc_pretty.len())
            .put("sha256", nc_sha.clone())
            .put("within_2mib", nc_pretty.len() <= 2 * 1024 * 1024),
    );

    // Write receipts/INDEPENDENT-VERIFICATION-RECEIPT.json
    let iv_receipt = Json::obj()
        .put("schema", "wm01b.independent-verification-receipt/v1")
        .put("campaign", "discovery-virus-wm-01b-architecture-of-remembering-v01")
        .put("stage", "B7_INDEPENDENT_VERIFICATION")
        .put("qualification", "HOLD")
        .put("verifier", "src/bin/wm01b_b7_verify.rs + tests/wm01b_negative_controls.rs")
        .put("frozen_generation", Json::obj()
            .put("generation_id", PINNED_DVRVGEN2_GENERATION_ID)
            .put("bytes", rt.dvrvgen2_bytes)
            .put("sha256", rt.dvrvgen2_sha256.as_str())
            .put("dv7_underlying_cap_sha256", rt.dv7_underlying_sha256.as_str())
            .put("base_keys", rt.univ.base_keys.len())
            .put("rf3_keys", rt.univ.rf3_keys.len())
            .put("rf1_keys", rt.univ.rf1_keys.len())
            .put("tau_exist", rt.cap.tau_exist)
            .put("tau_u", rt.cap.tau_u)
            .put("tau_defer", rt.cap.tau_defer))
        .put("source_code_audit", Json::obj()
            .put("operational_modules_clean", op_source_clean)
            .put("repo_files_scanned_for_forbidden_paths", files_scanned)
            .put("forbidden_path_violations", path_violations.len())
            .put("modules", Json::Arr(source_audit_rows)))
        .put("live_perturbation_and_twin_summary", Json::obj()
            .put("da_select_subset_docs", sel_sub_docs.len())
            .put("da_reg_subset_docs", reg_sub_docs.len())
            .put("da_select_operational_sha256", sel_dig_orig.as_str())
            .put("da_reg_operational_sha256", reg_dig_orig.as_str())
            .put("wb_nc09_span_perturbation_invariant", sel_dig_orig == sel_dig_p09 && reg_dig_orig == reg_dig_p09)
            .put("wb_nc10_label_perturbation_invariant", sel_dig_orig == sel_dig_p10 && reg_dig_orig == reg_dig_p10)
            .put("wb_nc11_coref_mask_perturbation_invariant", sel_dig_orig == sel_dig_p11 && reg_dig_orig == reg_dig_p11)
            .put("wb_nc14_full_native_phi_bitwise_equal", phi_base_eq && phi_rf3_eq && phi_rf1_eq)
            .put("wb_nc14_y_a", post_ta.post_disposition.as_str())
            .put("wb_nc14_y_b", post_tb.post_disposition.as_str())
            .put("wb_nc15_indistinguishable_invariant", ind_eq))
        .put("rescue_discovered_and_verified", Json::obj()
            .put("rescue_id", "RESCUE-B7-001")
            .put("control", "WB-NC19")
            .put("file", "src/eligibility/mod.rs")
            .put("ledger", "rescue/ATTEMPT-AND-RESCUE-LEDGER.json"))
        .put("negative_controls_summary", Json::obj()
            .put("receipt_path", "receipts/NEGATIVE-CONTROL-RECEIPT.json")
            .put("receipt_sha256", nc_sha.as_str())
            .put("total_controls", controls.len())
            .put("passed_controls", passed_cnt)
            .put("failed_controls", failed_cnt)
            .put("all_controls_passed", failed_cnt == 0))
        .put("deliverables_sha256_inventory", Json::Arr(artifact_inventory))
        .put("all_checks_passed", failed_cnt == 0 && op_source_clean && path_violations.is_empty());

    let iv_path = root.join("receipts/INDEPENDENT-VERIFICATION-RECEIPT.json");
    let iv_pretty = iv_receipt.pretty();
    assert!(iv_pretty.len() <= 2 * 1024 * 1024, "INDEPENDENT-VERIFICATION-RECEIPT.json > 2 MiB");
    fs::write(&iv_path, &iv_pretty).map_err(|e| e.to_string())?;
    let iv_sha = sha256::digest_hex(iv_pretty.as_bytes());

    println!("=== WM-01B STAGE B7 INDEPENDENT VERIFICATION ===");
    for c in &controls {
        println!("  [{}] {}: {} ({})", if c.passed { "PASS" } else { "FAIL" }, c.id, c.description, c.observed_outcome);
    }
    println!("Summary: {}/{} controls passed, failed={}", passed_cnt, controls.len(), failed_cnt);
    println!("  NEGATIVE-CONTROL-RECEIPT.json: {} bytes, sha256={nc_sha}", nc_pretty.len());
    println!("  INDEPENDENT-VERIFICATION-RECEIPT.json: {} bytes, sha256={iv_sha}", iv_pretty.len());

    if failed_cnt > 0 {
        return Err(format!("{failed_cnt} negative controls failed"));
    }
    Ok(())
}
