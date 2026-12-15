//! DV-WM-01B Target-Blind Operational Execution, Prospective Freeze, and Exact Transition Evaluation.
//!
//! Enforces strict target-blind firewall:
//! - Operational modules (`acquisition`, `exact_register`, `eligibility`, `lifecycle`, `regime`)
//!   receive ONLY target-blind `OperationalDocument` structs.
//! - `post_eval` joins operational predictions to `evaluator_only` JSONLs ONLY AFTER all
//!   document predictions are finalized.
//! - Enforces `StrictCrossBankComponentQuarantine` (326 DA-REG + 160 clean DA-SELECT;
//!   4 tainted CRAFT docs excluded; 1,285 Re2 M1_LLM_ASSISTED edges stripped).
//! - Two-phase prospective workflow:
//!   `--phase reg`    : verifies DVRVGEN2 parity, screens B1-B5 on DA-REG (326 docs), and
//!                      writes `receipts/PROSPECTIVE-POLICY-FREEZE.json`.
//!   `--phase select` : reads frozen policies from `PROSPECTIVE-POLICY-FREEZE.json`, evaluates
//!                      clean DA-SELECT (160 docs), runs evaluator perturbation invariance &
//!                      B=2000 grouped component bootstrap, and writes all receipts.

use std::collections::{BTreeMap, BTreeSet};
use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};

use discovery_virus_wm_01b::abi::PortableRendezvousGenV2;
use discovery_virus_wm_01b::acquisition::{
    acquire_operational_relationships, AcquisitionConfig, AcquisitionRule, OperationalDocument,
};
use discovery_virus_wm_01b::consumers::{
    DV2_COMP_FRESH_TAINTED_DA_SELECT_4, GUM_COURT_MENTAL_EXCLUDED,
    LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14,
};
use discovery_virus_wm_01b::corpus_synth::{generate_population, EntityClass, SeedBudget};
use discovery_virus_wm_01b::diagnostics::{DeferralPolicy as DiagDeferralPolicy, DiagnosticAllHeads};
use discovery_virus_wm_01b::eligibility::{EligibilityConfig, SelectivePolicy};
use discovery_virus_wm_01b::exact_register::{
    EvictionPolicy, ExecutionMode, ReadCardinality, RegisterComparator, RegisterConfig,
    RegisterMemoryAccounting, RetainedCapacity,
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
use discovery_virus_wm_01b::recognition::{ExactFrontendWorkspace, ExactRecognitionEngine};
use discovery_virus_wm_01b::regime::RegimePolicy;
use discovery_virus_wm_01b::sha256;
use discovery_virus_wm_01b::{DVRVGEN2_FROZEN_BIN_PATH};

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

/// O(N) safe UTF-8 JSON parser (avoids O(N^2) per-byte re-validation in `crate::json::parse` on 89MB JSONLs).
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
        *pos += 1; // skip opening '"'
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

#[derive(Clone, Debug)]
struct PolicySpec {
    policy_id: String,
    comparator: RegisterComparator,
    mode: ExecutionMode,
    acq_cfg: AcquisitionConfig,
    read_k: ReadCardinality,
    retain_r: RetainedCapacity,
    eviction: EvictionPolicy,
    selective: SelectivePolicy,
    regime: RegimePolicy,
    use_deferral: bool,
    alpha_type: f64,
    alpha_exist: f64,
    rescue_q_min: f64,
    enable_contradictory_override: bool,
    preserve_tp_floor: f64,
    preserve_margin_floor: f64,
}

impl PolicySpec {
    fn from_parts(
        policy_id: impl Into<String>,
        comparator: RegisterComparator,
        mode: ExecutionMode,
        selective: SelectivePolicy,
        regime: RegimePolicy,
    ) -> Self {
        let rc = RegisterConfig::for_comparator(comparator, mode);
        let sc = EligibilityConfig::default_for(selective);
        Self {
            policy_id: policy_id.into(),
            comparator,
            mode,
            acq_cfg: rc.acq_cfg,
            read_k: rc.read_k,
            retain_r: rc.retain_r,
            eviction: rc.eviction,
            selective,
            regime,
            use_deferral: true,
            alpha_type: sc.alpha_type,
            alpha_exist: sc.alpha_exist,
            rescue_q_min: sc.rescue_q_min,
            enable_contradictory_override: sc.enable_contradictory_override,
            preserve_tp_floor: sc.preserve_tp_floor,
            preserve_margin_floor: sc.preserve_margin_floor,
        }
    }

    fn to_register_config(&self) -> RegisterConfig {
        let mut rc = RegisterConfig::for_comparator(self.comparator, self.mode);
        rc.acq_cfg = self.acq_cfg;
        rc.read_k = self.read_k;
        rc.retain_r = self.retain_r;
        rc.eviction = self.eviction;
        rc
    }

    fn to_eligibility_config(&self) -> EligibilityConfig {
        let mut sc = EligibilityConfig::default_for(self.selective);
        sc.alpha_type = self.alpha_type;
        sc.alpha_exist = self.alpha_exist;
        sc.enable_admission_rescue = self.alpha_exist > 0.0;
        sc.rescue_q_min = self.rescue_q_min;
        sc.enable_contradictory_override = self.enable_contradictory_override;
        sc.preserve_tp_floor = self.preserve_tp_floor;
        sc.preserve_margin_floor = self.preserve_margin_floor;
        sc
    }

    fn to_json(&self) -> Json {
        Json::obj()
            .put("policy_id", self.policy_id.clone())
            .put("comparator", self.comparator.label())
            .put("mode", self.mode.as_str())
            .put("acq_cfg", self.acq_cfg.label())
            .put("read_k", self.read_k.as_str())
            .put("retain_r", self.retain_r.as_str())
            .put("eviction", self.eviction.as_str())
            .put("selective", self.selective.as_str())
            .put("regime", self.regime.as_str())
            .put("use_deferral", self.use_deferral)
            .put("alpha_type", self.alpha_type)
            .put("alpha_exist", self.alpha_exist)
            .put("rescue_q_min", self.rescue_q_min)
            .put(
                "enable_contradictory_override",
                self.enable_contradictory_override,
            )
            .put("preserve_tp_floor", self.preserve_tp_floor)
            .put("preserve_margin_floor", self.preserve_margin_floor)
    }

    fn from_json(j: &Json) -> Result<Self, String> {
        let pid = j
            .get("policy_id")
            .and_then(|v| v.as_str())
            .ok_or("missing policy_id")?
            .to_string();
        let comp_s = j
            .get("comparator")
            .and_then(|v| v.as_str())
            .ok_or("missing comparator")?;
        let comparator = match comp_s {
            "DR0_FROZEN_BASELINE" => RegisterComparator::Dr0FrozenBaseline,
            "DR1_LOCAL_W1" => RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 1 },
            "DR1_LOCAL_W3" => RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
            "DR1_LOCAL_W5" => RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 5 },
            "DR2_OBS_DOC_STATS" => RegisterComparator::Dr2ObservableDocStats,
            "DR3_EXACT_SURFACE" => RegisterComparator::Dr3ExactSurface,
            "DR4_SOFT_STRUCT_ALIAS" => RegisterComparator::Dr4SoftStructuralAlias,
            "DR5_RECENCY_CONDITIONED" => RegisterComparator::Dr5RecencyConditioned,
            "DR6_COMPETING_SCOPED" => RegisterComparator::Dr6CompetingScopedBindings,
            "DR7_BOUNDED_MULTI_WITNESS" => RegisterComparator::Dr7BoundedMultiWitness,
            "DR_UNRESTRICTED_REF" => RegisterComparator::DrUnrestrictedRef,
            other => return Err(format!("unknown comparator {other}")),
        };
        let mode = match j.get("mode").and_then(|v| v.as_str()).unwrap_or("") {
            "CAUSAL_PREFIX_ONLY" => ExecutionMode::CausalPrefixOnly,
            "OFFLINE_SYMMETRIC" => ExecutionMode::OfflineSymmetric,
            other => return Err(format!("unknown mode {other}")),
        };
        let acq_s = j.get("acq_cfg").and_then(|v| v.as_str()).unwrap_or("AQ_NONE");
        let acq_cfg = AcquisitionConfig {
            aq0_exact: acq_s.contains("AQ0"),
            aq1_case: acq_s.contains("AQ1"),
            aq2_alias: acq_s.contains("AQ2"),
            aq3_intro: acq_s.contains("AQ3"),
            aq4_containment: acq_s.contains("AQ4"),
            aq5_super_entity: acq_s.contains("AQ5"),
            aq6_context_compat: acq_s.contains("AQ6"),
            aq7_competing: acq_s.contains("AQ7"),
        };
        let read_k = match j.get("read_k").and_then(|v| v.as_str()).unwrap_or("") {
            "k_read=1" => ReadCardinality::One,
            "k_read=2" => ReadCardinality::Two,
            "k_read=4" => ReadCardinality::Four,
            "k_read=all" => ReadCardinality::All,
            other => return Err(format!("unknown read_k {other}")),
        };
        let retain_r = match j.get("retain_r").and_then(|v| v.as_str()).unwrap_or("") {
            "R=1" => RetainedCapacity::One,
            "R=2" => RetainedCapacity::Two,
            "R=4" => RetainedCapacity::Four,
            "R=all" => RetainedCapacity::All,
            other => return Err(format!("unknown retain_r {other}")),
        };
        let eviction = match j.get("eviction").and_then(|v| v.as_str()).unwrap_or("") {
            "FIRST_RELIABLE" => EvictionPolicy::FirstReliable,
            "MOST_RECENT" => EvictionPolicy::MostRecent,
            "HIGHEST_CONFIDENCE" => EvictionPolicy::HighestConfidence,
            "NEAREST_ELIGIBLE" => EvictionPolicy::NearestEligible,
            "COMPETING_PRESERVING" => EvictionPolicy::CompetingPreserving,
            other => return Err(format!("unknown eviction {other}")),
        };
        let selective = match j.get("selective").and_then(|v| v.as_str()).unwrap_or("") {
            "SP0_NONE" => SelectivePolicy::Sp0None,
            "SP1_NAIVE_NEAREST" => SelectivePolicy::Sp1NaiveNearest,
            "SP2_STRONGEST" => SelectivePolicy::Sp2Strongest,
            "SP3_CONFIDENCE_WEIGHTED" => SelectivePolicy::Sp3ConfidenceWeighted,
            "SP4_COMPETING_ABSTENTION" => SelectivePolicy::Sp4CompetingAbstention,
            "SP5_MULTI_WITNESS_AGREEMENT" => SelectivePolicy::Sp5MultiWitnessAgreement,
            "SP6_CONTRADICTORY_CORRECTION" => SelectivePolicy::Sp6ContradictoryCorrection,
            "SP7_SELECTIVE_PRESERVATION" => SelectivePolicy::Sp7SelectivePreservation,
            other => return Err(format!("unknown selective {other}")),
        };
        let regime = match j.get("regime").and_then(|v| v.as_str()).unwrap_or("") {
            "RG0_UNCONDITIONED" => RegimePolicy::Rg0Unconditioned,
            "RG1_TELEMETRY_ONLY" => RegimePolicy::Rg1ObservableTelemetryOnly,
            "RG2_DISCRETE_REGIME_GATED" => RegimePolicy::Rg2DiscreteRegimeGated,
            "RG3_CONTINUOUS_MODULATED" => RegimePolicy::Rg3ContinuousRegimeModulated,
            other => return Err(format!("unknown regime {other}")),
        };
        Ok(Self {
            policy_id: pid,
            comparator,
            mode,
            acq_cfg,
            read_k,
            retain_r,
            eviction,
            selective,
            regime,
            use_deferral: matches!(j.get("use_deferral"), Some(Json::Bool(true))),
            alpha_type: j.get("alpha_type").and_then(|v| v.as_f64()).unwrap_or(2.25),
            alpha_exist: j.get("alpha_exist").and_then(|v| v.as_f64()).unwrap_or(0.0),
            rescue_q_min: j.get("rescue_q_min").and_then(|v| v.as_f64()).unwrap_or(0.08),
            enable_contradictory_override: matches!(
                j.get("enable_contradictory_override"),
                Some(Json::Bool(true))
            ),
            preserve_tp_floor: j
                .get("preserve_tp_floor")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.55),
            preserve_margin_floor: j
                .get("preserve_margin_floor")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.22),
        })
    }
}

/// Post-execution evaluator module (STRICTLY ISOLATED from operational modules!).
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
            // M1 LLM edges are explicitly NOT stored (stripped!)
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
        // Baseline (s_0)
        pub exact_tp0: usize,
        pub exact_fp0_verified: usize,
        pub exact_unk0: usize,
        pub exact_pred0: usize,
        pub joint_tp0: usize,
        pub joint_fp0_verified: usize,
        pub joint_unk0: usize,
        pub joint_pred0: usize,
        // Post-memory (s_1)
        pub exact_tp1: usize,
        pub exact_fp1_verified: usize,
        pub exact_unk1: usize,
        pub exact_pred1: usize,
        pub joint_tp1: usize,
        pub joint_fp1_verified: usize,
        pub joint_unk1: usize,
        pub joint_pred1: usize,
        // Exact-span transitions
        pub exact_r: usize,
        pub exact_l: usize,
        pub exact_a: usize,
        pub exact_f: usize,
        pub exact_unk_add: usize,
        pub exact_unk_rem: usize,
        // Joint-typed transitions
        pub joint_r: usize,
        pub joint_l: usize,
        pub joint_a: usize,
        pub joint_f: usize,
        pub joint_unk_add: usize,
        pub joint_unk_rem: usize,
        // Intervention / BC1 / Memory telemetry
        pub intervened_candidates: usize,
        pub disp_changed_candidates: usize,
        pub abstained_conflict_count: usize,
        pub bc1_newly_suppressed: usize,
        pub bc1_unsuppressed: usize,
        pub peak_allocated_bytes: usize,
        pub eviction_count: usize,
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
        pub bc1_newly_suppressed: usize,
        pub bc1_unsuppressed: usize,
        pub max_peak_allocated_bytes: usize,
        pub mean_peak_allocated_bytes: f64,
        pub total_evictions: usize,
        // Derived metrics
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
        pub yield_rate_joint: f64,
        pub damage_rate_joint: f64,
        pub net_joint_tp_delta: isize,
        pub net_joint_fp_delta: isize,
        pub net_exact_tp_delta: isize,
        pub net_exact_fp_delta: isize,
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
        pub prob_joint_ge_2pp: f64,
        pub prob_joint_gt_0: f64,
    }

    pub fn score_document_transitions(
        truth: &EvalDocTruth,
        out: &DocumentLifecycleOutput,
    ) -> DocTransitionCounts {
        let mut gold_by_span: BTreeMap<(u32, u32), &EvalOccurrence> = BTreeMap::new();
        let mut gold_entity_spans: Vec<(u32, u32)> = Vec::new();
        let mut gold_entities = 0usize;
        let mut gold_typed = 0usize;
        let mut gold_ooo = 0usize;

        for o in &truth.occurrences {
            let key = (o.start_byte, o.end_byte);
            // Prefer supervised entity row if duplicate span exists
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
            total_p6_candidates: out.post_candidates.len(),
            gold_entities,
            gold_typed,
            gold_ooo,
            peak_allocated_bytes: out.receipt.peak_accounting.peak_allocated_bytes,
            eviction_count: out.receipt.peak_accounting.eviction_count,
            ..Default::default()
        };

        #[derive(Clone, Copy, PartialEq, Eq)]
        enum ExactStatus {
            Tp,
            FpVerified,
            Unknown,
            Neg,
        }
        #[derive(Clone, Copy, PartialEq, Eq)]
        enum JointStatus {
            Tp,
            FpVerified,
            Unknown,
            Neg,
        }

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

        for pc in &out.post_candidates {
            if pc.delta.g_entity > 0.0 {
                c.intervened_candidates += 1;
            }
            if pc.delta.abstained_conflict {
                c.abstained_conflict_count += 1;
            }
            if pc.frozen_disposition != pc.post_disposition {
                c.disp_changed_candidates += 1;
            }
            if pc.bc1_changed_by_cascade {
                if pc.bc1_suppressed {
                    c.bc1_newly_suppressed += 1;
                } else {
                    c.bc1_unsuppressed += 1;
                }
            }

            let span = (pc.start_byte, pc.end_byte);
            let gold = gold_by_span.get(&span);
            let overlaps_gold = gold_entity_spans
                .iter()
                .any(|&(gs, ge)| span != (gs, ge) && span.0 < ge && gs < span.1);

            let e0 = classify_exact(pc.frozen_disposition, gold, overlaps_gold);
            let e1 = classify_exact(pc.post_disposition, gold, overlaps_gold);
            match e0 {
                ExactStatus::Tp => {
                    c.exact_tp0 += 1;
                    c.exact_pred0 += 1;
                }
                ExactStatus::FpVerified => {
                    c.exact_fp0_verified += 1;
                    c.exact_pred0 += 1;
                }
                ExactStatus::Unknown => {
                    c.exact_unk0 += 1;
                    c.exact_pred0 += 1;
                }
                ExactStatus::Neg => {}
            }
            match e1 {
                ExactStatus::Tp => {
                    c.exact_tp1 += 1;
                    c.exact_pred1 += 1;
                }
                ExactStatus::FpVerified => {
                    c.exact_fp1_verified += 1;
                    c.exact_pred1 += 1;
                }
                ExactStatus::Unknown => {
                    c.exact_unk1 += 1;
                    c.exact_pred1 += 1;
                }
                ExactStatus::Neg => {}
            }
            if e0 != ExactStatus::Tp && e1 == ExactStatus::Tp {
                c.exact_r += 1;
            }
            if e0 == ExactStatus::Tp && e1 != ExactStatus::Tp {
                c.exact_l += 1;
            }
            if e0 != ExactStatus::FpVerified && e1 == ExactStatus::FpVerified {
                c.exact_a += 1;
            }
            if e0 == ExactStatus::FpVerified && e1 != ExactStatus::FpVerified {
                c.exact_f += 1;
            }
            if e0 != ExactStatus::Unknown && e1 == ExactStatus::Unknown {
                c.exact_unk_add += 1;
            }
            if e0 == ExactStatus::Unknown && e1 != ExactStatus::Unknown {
                c.exact_unk_rem += 1;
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
        }

        // Verify exact transition identities per document!
        debug_assert_eq!(
            c.exact_tp1 as isize,
            c.exact_tp0 as isize + c.exact_r as isize - c.exact_l as isize
        );
        debug_assert_eq!(
            c.exact_fp1_verified as isize,
            c.exact_fp0_verified as isize + c.exact_a as isize - c.exact_f as isize
        );
        debug_assert_eq!(
            c.joint_tp1 as isize,
            c.joint_tp0 as isize + c.joint_r as isize - c.joint_l as isize
        );
        debug_assert_eq!(
            c.joint_fp1_verified as isize,
            c.joint_fp0_verified as isize + c.joint_a as isize - c.joint_f as isize
        );

        c
    }

    pub fn aggregate_counts(label: &str, docs: &[DocTransitionCounts]) -> AggregateMetrics {
        let mut m = AggregateMetrics {
            label: label.to_string(),
            n_docs: docs.len(),
            ..Default::default()
        };
        let mut sum_peak = 0usize;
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
            m.bc1_newly_suppressed += d.bc1_newly_suppressed;
            m.bc1_unsuppressed += d.bc1_unsuppressed;
            m.max_peak_allocated_bytes = m.max_peak_allocated_bytes.max(d.peak_allocated_bytes);
            sum_peak += d.peak_allocated_bytes;
            m.total_evictions += d.eviction_count;
        }
        m.mean_peak_allocated_bytes = sum_peak as f64 / docs.len().max(1) as f64;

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
        m.yield_rate_joint = m.joint_r as f64 / m.intervened_candidates.max(1) as f64;
        m.damage_rate_joint = (m.joint_l + m.joint_a) as f64 / m.intervened_candidates.max(1) as f64;
        m.net_joint_tp_delta = m.joint_r as isize - m.joint_l as isize;
        m.net_joint_fp_delta = m.joint_a as isize - m.joint_f as isize;
        m.net_exact_tp_delta = m.exact_r as isize - m.exact_l as isize;
        m.net_exact_fp_delta = m.exact_a as isize - m.exact_f as isize;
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
                .put("exact_fp0_verified", self.exact_fp0_verified)
                .put("exact_unk0", self.exact_unk0)
                .put("exact_pred0", self.exact_pred0)
                .put("exact_tp1", self.exact_tp1)
                .put("exact_fp1_verified", self.exact_fp1_verified)
                .put("exact_unk1", self.exact_unk1)
                .put("exact_pred1", self.exact_pred1)
                .put("exact_r", self.exact_r)
                .put("exact_l", self.exact_l)
                .put("exact_a", self.exact_a)
                .put("exact_f", self.exact_f)
                .put("net_exact_tp_delta", self.net_exact_tp_delta as i64)
                .put("net_exact_fp_delta", self.net_exact_fp_delta as i64)
                .put("exact_p0_cons", self.exact_p0_cons)
                .put("exact_p0_ver", self.exact_p0_ver)
                .put("exact_r0", self.exact_r0)
                .put("exact_f1_0", self.exact_f1_0)
                .put("exact_p1_cons", self.exact_p1_cons)
                .put("exact_p1_ver", self.exact_p1_ver)
                .put("exact_r1", self.exact_r1)
                .put("exact_f1_1", self.exact_f1_1)
                .put("joint_tp0", self.joint_tp0)
                .put("joint_fp0_verified", self.joint_fp0_verified)
                .put("joint_unk0", self.joint_unk0)
                .put("joint_pred0", self.joint_pred0)
                .put("joint_tp1", self.joint_tp1)
                .put("joint_fp1_verified", self.joint_fp1_verified)
                .put("joint_unk1", self.joint_unk1)
                .put("joint_pred1", self.joint_pred1)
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
                .put("bc1_newly_suppressed", self.bc1_newly_suppressed)
                .put("bc1_unsuppressed", self.bc1_unsuppressed)
                .put("rho_all_candidates", self.rho_all_candidates)
                .put("rho_disp_changed", self.rho_disp_changed)
                .put("yield_joint_y", self.yield_joint_y)
                .put("damage_joint_d", self.damage_joint_d)
                .put("yield_rate_joint", self.yield_rate_joint)
                .put("damage_rate_joint", self.damage_rate_joint)
                .put("max_peak_allocated_bytes", self.max_peak_allocated_bytes)
                .put("mean_peak_allocated_bytes", self.mean_peak_allocated_bytes)
                .put("total_evictions", self.total_evictions)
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

    /// Paired `B=2000` grouped component bootstrap comparing `cand_docs` against `base_docs`.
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
        let ge_2 = d_joint.iter().filter(|&&v| v >= 2.0).count() as f64 / d_joint.len().max(1) as f64;
        let gt_0 = d_joint.iter().filter(|&&v| v > 0.0).count() as f64 / d_joint.len().max(1) as f64;

        BootstrapCiResult {
            stratum: stratum.to_string(),
            num_components: k,
            iters,
            delta_exact_f1_pp_mean: mean(&d_exact),
            delta_exact_f1_pp_ci95: (pct(&d_exact, 0.025), pct(&d_exact, 0.975)),
            delta_joint_f1_pp_mean: mean(&d_joint),
            delta_joint_f1_pp_ci95: (pct(&d_joint, 0.025), pct(&d_joint, 0.975)),
            prob_joint_ge_2pp: ge_2,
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
                .put("prob_joint_ge_2pp", self.prob_joint_ge_2pp)
                .put("prob_joint_gt_0", self.prob_joint_gt_0)
        }
    }
}

struct FrozenRuntime {
    sys: RidgeSystem,
    _univ: HeadSpecificUniverse,
    cap: ComposedCapsule,
    tables_e2: KernelTables,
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
    let gen = PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes)
        .map_err(|e| e.to_string())?;
    let (univ, cap) = gen.to_dv7_universe_and_capsule();
    let tables_e2 = KernelTables::build(&univ, LookupBackend::PerNamespaceOpenAddr);
    let tables_e3 = KernelTables::build(&univ, LookupBackend::DenseHybrid);
    let pop = generate_population(101);
    let sys = RidgeSystem::build(&pop, SeedBudget::S32);
    Ok(FrozenRuntime {
        sys,
        _univ: univ,
        cap,
        tables_e2,
        tables_e3,
    })
}

/// Convert strictly target-blind operational JSONL rows into `OperationalDocument`s
/// and verify exact bit-parity (`RV_E2`, `RV_E3`, `DiagnosticAllHeads`, `DR0/SP0`).
fn prepare_and_verify_parity(
    raw_docs: &[post_eval::RawOpDocRow],
    rt: &FrozenRuntime,
) -> Result<(Vec<OperationalDocument>, usize, usize), String> {
    let mut op_docs = Vec::with_capacity(raw_docs.len());
    let mut frontend = ExactFrontendWorkspace::new();
    let mut doc_cache = SharedDocBaseUnaryCache::new();
    let mut engine_e2 = ExactRecognitionEngine::new(&rt._univ, LookupBackend::PerNamespaceOpenAddr);
    let mut engine_e3 = ExactRecognitionEngine::new(&rt._univ, LookupBackend::DenseHybrid);
    let mut total_p6 = 0usize;
    let mut parity_exact_docs = 0usize;

    let dr0_cfg = RegisterConfig::for_comparator(
        RegisterComparator::Dr0FrozenBaseline,
        ExecutionMode::CausalPrefixOnly,
    );
    let sp0_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp0None);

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
        total_p6 += op_doc.candidates.len();

        // Verify bit-for-bit parity with RV_E2 and RV_E3 ExactRecognitionEngine AND DR0/SP0
        let out_e2 = engine_e2.execute_operational(&raw.text, &rt.sys, &rt.cap, true, 60_000.0);
        let out_e3 = engine_e3.execute_operational(&raw.text, &rt.sys, &rt.cap, true, 60_000.0);
        let out_dr0 = execute_document_lifecycle(
            &op_doc,
            &rt.cap,
            true,
            dr0_cfg,
            sp0_cfg,
            RegimePolicy::Rg0Unconditioned,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| e.to_string())?;

        // Also check DiagnosticAllHeads under RV_E2 matches RV_E3 without cloning every record
        let mut e2_diag_cnt = 0usize;
        let _ = DiagnosticAllHeads::stream_all_heads(
            &raw.text,
            &raw.doc_id,
            &rt.sys,
            &rt.cap,
            &rt.tables_e2,
            DiagDeferralPolicy::DeferralOn,
            &mut frontend,
            &mut doc_cache,
            |_| {
                e2_diag_cnt += 1;
            },
        );
        if e2_diag_cnt != op_doc.candidates.len() {
            return Err(format!("E2 vs E3 candidate count mismatch on {}", raw.doc_id));
        }

        let dr0_kept: Vec<(u32, u32, u64, u64, u64, RecognitionDisposition)> = out_dr0
            .post_candidates
            .iter()
            .filter(|c| c.post_disposition.is_admitted_entity())
            .map(|c| {
                (
                    c.start_byte,
                    c.end_byte,
                    c.post_q.to_bits(),
                    c.post_u.to_bits(),
                    c.post_best_tp.to_bits(),
                    c.post_disposition,
                )
            })
            .collect();
        let e2_kept: Vec<(u32, u32, u64, u64, u64, RecognitionDisposition)> = out_e2
            .spans
            .iter()
            .map(|s| {
                (
                    s.start_byte,
                    s.end_byte,
                    s.q.to_bits(),
                    s.u.to_bits(),
                    s.best_tp.to_bits(),
                    s.disposition,
                )
            })
            .collect();
        let e3_kept: Vec<(u32, u32, u64, u64, u64, RecognitionDisposition)> = out_e3
            .spans
            .iter()
            .map(|s| {
                (
                    s.start_byte,
                    s.end_byte,
                    s.q.to_bits(),
                    s.u.to_bits(),
                    s.best_tp.to_bits(),
                    s.disposition,
                )
            })
            .collect();

        if dr0_kept != e2_kept || e2_kept != e3_kept {
            return Err(format!(
                "Bit-parity mismatch on {}: dr0={} e2={} e3={}",
                raw.doc_id,
                dr0_kept.len(),
                e2_kept.len(),
                e3_kept.len()
            ));
        }
        parity_exact_docs += 1;
        op_docs.push(op_doc);
    }
    Ok((op_docs, total_p6, parity_exact_docs))
}

/// Build OA10 (`use_deferral = false`) views of the same `OperationalDocument`s cleanly from frozen Pass-1 scores.
fn make_oa10_docs(docs: &[OperationalDocument], cap: &ComposedCapsule) -> Vec<OperationalDocument> {
    docs.iter()
        .map(|d| {
            let mut d2 = d.clone();
            for c in &mut d2.candidates {
                if c.admitted_post_bc1 {
                    if cap.cfg.use_u4 && c.u < cap.tau_u {
                        c.frozen_disposition = RecognitionDisposition::EntityOutOfOntology;
                    } else {
                        c.frozen_disposition = RecognitionDisposition::EntityTyped(c.best_type);
                    }
                }
            }
            d2
        })
        .collect()
}

fn run_policy_on_docs(
    docs: &[OperationalDocument],
    truth_map: &BTreeMap<String, post_eval::EvalDocTruth>,
    cap: &ComposedCapsule,
    spec: &PolicySpec,
) -> Result<(Vec<DocumentLifecycleOutput>, Vec<post_eval::DocTransitionCounts>), String> {
    let reg_cfg = spec.to_register_config();
    let sel_cfg = spec.to_eligibility_config();
    let mut outputs = Vec::with_capacity(docs.len());
    let mut counts = Vec::with_capacity(docs.len());

    // Step 1: Strictly target-blind operational execution across all docs
    for doc in docs {
        let out = execute_document_lifecycle(
            doc,
            cap,
            spec.use_deferral,
            reg_cfg,
            sel_cfg,
            spec.regime,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .map_err(|e| format!("lifecycle error on {} ({}): {e}", doc.doc_id, spec.policy_id))?;
        outputs.push(out);
    }

    // Step 2: Post-execution join to evaluator truth ONLY AFTER operational outputs are finalized!
    for out in &outputs {
        let truth = truth_map
            .get(&out.doc_id)
            .ok_or_else(|| format!("missing truth for {}", out.doc_id))?;
        counts.push(post_eval::score_document_transitions(truth, out));
    }
    Ok((outputs, counts))
}

fn summarize_stratified(
    label: &str,
    counts: &[post_eval::DocTransitionCounts],
) -> (post_eval::AggregateMetrics, BTreeMap<String, post_eval::AggregateMetrics>) {
    let overall = post_eval::aggregate_counts(label, counts);
    let mut by_stratum: BTreeMap<String, Vec<post_eval::DocTransitionCounts>> = BTreeMap::new();
    for c in counts {
        by_stratum
            .entry(c.source_stratum.clone())
            .or_default()
            .push(c.clone());
    }
    let mut strat_agg = BTreeMap::new();
    for (s, vec_c) in by_stratum {
        strat_agg.insert(s.clone(), post_eval::aggregate_counts(&s, &vec_c));
    }
    (overall, strat_agg)
}

fn digest_lifecycle_outputs(outputs: &[DocumentLifecycleOutput]) -> String {
    let mut buf = Vec::with_capacity(outputs.len() * 128);
    for out in outputs {
        buf.extend_from_slice(out.doc_id.as_bytes());
        buf.push(0);
        for pc in &out.post_candidates {
            buf.extend_from_slice(&pc.start_byte.to_le_bytes());
            buf.extend_from_slice(&pc.end_byte.to_le_bytes());
            buf.extend_from_slice(&pc.post_q.to_bits().to_le_bytes());
            buf.extend_from_slice(&pc.post_best_tp.to_bits().to_le_bytes());
            buf.extend_from_slice(pc.post_disposition.as_str().as_bytes());
            buf.extend_from_slice(&pc.delta.g_entity.to_bits().to_le_bytes());
        }
        for r in &out.relationships {
            buf.extend_from_slice(&r.rel_id.to_le_bytes());
            buf.extend_from_slice(&(r.source_cand_idx as u64).to_le_bytes());
            buf.extend_from_slice(&(r.target_cand_idx as u64).to_le_bytes());
            buf.push(r.rule as u8);
        }
        buf.extend_from_slice(&(out.receipt.peak_accounting.peak_allocated_bytes as u64).to_le_bytes());
        buf.extend_from_slice(&(out.receipt.peak_accounting.active_witnesses as u64).to_le_bytes());
    }
    sha256::digest_hex(&buf)
}

fn build_da_reg_screening_suite() -> Vec<PolicySpec> {
    let mut specs = Vec::new();

    // 1. Frozen baseline (DR0 / SP0)
    specs.push(PolicySpec::from_parts(
        "DR0_SP0_FROZEN_OFFICIAL",
        RegisterComparator::Dr0FrozenBaseline,
        ExecutionMode::CausalPrefixOnly,
        SelectivePolicy::Sp0None,
        RegimePolicy::Rg0Unconditioned,
    ));

    // 2. Matched enlarged-local comparators (W=1,3,5; Causal & Offline; using SP7_SELECTIVE_PRESERVATION)
    for &w in &[1usize, 3, 5] {
        for &mode in &[ExecutionMode::CausalPrefixOnly, ExecutionMode::OfflineSymmetric] {
            let mtag = if mode == ExecutionMode::CausalPrefixOnly {
                "CAUSAL"
            } else {
                "OFFLINE"
            };
            let mut s = PolicySpec::from_parts(
                format!("DR1_LOCAL_W{w}_{mtag}_SP7"),
                RegisterComparator::Dr1EnlargedLocalWindow { window_sents: w },
                mode,
                SelectivePolicy::Sp7SelectivePreservation,
                RegimePolicy::Rg0Unconditioned,
            );
            s.acq_cfg = AcquisitionConfig::ALL;
            specs.push(s);
        }
    }

    // Also run DR1_W3 with SP3 for matched SP3 local vs remote comparison
    for &mode in &[ExecutionMode::CausalPrefixOnly, ExecutionMode::OfflineSymmetric] {
        let mtag = if mode == ExecutionMode::CausalPrefixOnly {
            "CAUSAL"
        } else {
            "OFFLINE"
        };
        let mut s = PolicySpec::from_parts(
            format!("DR1_LOCAL_W3_{mtag}_SP3"),
            RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
            mode,
            SelectivePolicy::Sp3ConfidenceWeighted,
            RegimePolicy::Rg0Unconditioned,
        );
        s.acq_cfg = AcquisitionConfig::ALL;
        specs.push(s);
    }

    // 3. Register comparators DR2..DR7 + DrUnrestrictedRef (using SP7 under Offline & Causal)
    for &comp in &[
        RegisterComparator::Dr2ObservableDocStats,
        RegisterComparator::Dr3ExactSurface,
        RegisterComparator::Dr4SoftStructuralAlias,
        RegisterComparator::Dr5RecencyConditioned,
        RegisterComparator::Dr6CompetingScopedBindings,
        RegisterComparator::Dr7BoundedMultiWitness,
        RegisterComparator::DrUnrestrictedRef,
    ] {
        for &mode in &[ExecutionMode::CausalPrefixOnly, ExecutionMode::OfflineSymmetric] {
            let mtag = if mode == ExecutionMode::CausalPrefixOnly {
                "CAUSAL"
            } else {
                "OFFLINE"
            };
            let sel = if comp == RegisterComparator::Dr6CompetingScopedBindings {
                SelectivePolicy::Sp4CompetingAbstention
            } else {
                SelectivePolicy::Sp7SelectivePreservation
            };
            specs.push(PolicySpec::from_parts(
                format!("{}_{mtag}", comp.label()),
                comp,
                mode,
                sel,
                RegimePolicy::Rg0Unconditioned,
            ));
        }
    }

    // 4. Selective correction policy ablation (SP1..SP7) on DR7 Offline & Causal
    for &sel in &[
        SelectivePolicy::Sp1NaiveNearest,
        SelectivePolicy::Sp2Strongest,
        SelectivePolicy::Sp3ConfidenceWeighted,
        SelectivePolicy::Sp4CompetingAbstention,
        SelectivePolicy::Sp5MultiWitnessAgreement,
        SelectivePolicy::Sp6ContradictoryCorrection,
        SelectivePolicy::Sp7SelectivePreservation,
    ] {
        for &mode in &[ExecutionMode::CausalPrefixOnly, ExecutionMode::OfflineSymmetric] {
            let mtag = if mode == ExecutionMode::CausalPrefixOnly {
                "CAUSAL"
            } else {
                "OFFLINE"
            };
            specs.push(PolicySpec::from_parts(
                format!("DR7_{}_{mtag}", sel.as_str()),
                RegisterComparator::Dr7BoundedMultiWitness,
                mode,
                sel,
                RegimePolicy::Rg0Unconditioned,
            ));
        }
    }

    // 5. SP7 Contradictory override & Admission rescue variants on DR7
    {
        let mut s_ov = PolicySpec::from_parts(
            "DR7_SP7_OVERRIDE_OFFLINE",
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::OfflineSymmetric,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg0Unconditioned,
        );
        s_ov.enable_contradictory_override = true;
        specs.push(s_ov);

        let mut s_res = PolicySpec::from_parts(
            "DR7_SP7_RESCUE_OFFLINE",
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::OfflineSymmetric,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg0Unconditioned,
        );
        s_res.alpha_exist = 1.25;
        s_res.rescue_q_min = 0.14;
        specs.push(s_res.clone());

        let mut s_res_c = s_res;
        s_res_c.policy_id = "DR7_SP7_RESCUE_CAUSAL".to_string();
        s_res_c.mode = ExecutionMode::CausalPrefixOnly;
        specs.push(s_res_c);
    }

    // 6. Stage B5 Regime hook variants RG1..RG3 on DR7 SP7 (Causal & Offline)
    for &rg in &[
        RegimePolicy::Rg1ObservableTelemetryOnly,
        RegimePolicy::Rg2DiscreteRegimeGated,
        RegimePolicy::Rg3ContinuousRegimeModulated,
    ] {
        for &mode in &[ExecutionMode::CausalPrefixOnly, ExecutionMode::OfflineSymmetric] {
            let mtag = if mode == ExecutionMode::CausalPrefixOnly {
                "CAUSAL"
            } else {
                "OFFLINE"
            };
            specs.push(PolicySpec::from_parts(
                format!("DR7_SP7_{}_{mtag}", rg.as_str()),
                RegisterComparator::Dr7BoundedMultiWitness,
                mode,
                SelectivePolicy::Sp7SelectivePreservation,
                rg,
            ));
        }
    }

    // 7. Read x Retain cardinality grid (k_read in {1,2,4,all} x R in {1,2,4,all}) on DR7 Offline SP7
    for &rk in &ReadCardinality::ALL_LEVELS {
        for &rr in &RetainedCapacity::ALL_LEVELS {
            let mut s = PolicySpec::from_parts(
                format!("GRID_DR7_{}_{}", rk.as_str(), rr.as_str()),
                RegisterComparator::Dr7BoundedMultiWitness,
                ExecutionMode::OfflineSymmetric,
                SelectivePolicy::Sp7SelectivePreservation,
                RegimePolicy::Rg0Unconditioned,
            );
            s.read_k = rk;
            s.retain_r = rr;
            specs.push(s);
        }
    }

    // 8. Eviction policy sweep on R=2, k_read=4 DR7 Offline SP7
    for &ev in &EvictionPolicy::ALL {
        let mut s = PolicySpec::from_parts(
            format!("EVICT_R2_K4_{}", ev.as_str()),
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::OfflineSymmetric,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg0Unconditioned,
        );
        s.retain_r = RetainedCapacity::Two;
        s.read_k = ReadCardinality::Four;
        s.eviction = ev;
        specs.push(s);
    }

    // 9. Acquisition rule frontier (AQ0..AQ7 cumulative) on DR_UNRESTRICTED_REF Offline SP7
    for &(label, acq) in &[
        ("AQ_FRONTIER_AQ0", AcquisitionConfig::AQ0_ONLY),
        ("AQ_FRONTIER_AQ0_1", AcquisitionConfig::AQ0_TO_AQ1),
        ("AQ_FRONTIER_AQ0_2", AcquisitionConfig::up_to(AcquisitionRule::Aq2ExplicitAlias)),
        ("AQ_FRONTIER_AQ0_3", AcquisitionConfig::AQ0_TO_AQ3),
        ("AQ_FRONTIER_AQ0_5", AcquisitionConfig::AQ0_TO_AQ5),
        ("AQ_FRONTIER_AQ0_6", AcquisitionConfig::up_to(AcquisitionRule::Aq6RepeatedContextualCompat)),
        ("AQ_FRONTIER_AQ0_7", AcquisitionConfig::ALL),
    ] {
        let mut s = PolicySpec::from_parts(
            label,
            RegisterComparator::DrUnrestrictedRef,
            ExecutionMode::OfflineSymmetric,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg0Unconditioned,
        );
        s.acq_cfg = acq;
        specs.push(s);
    }

    specs
}

fn run_phase_reg(root: &Path, rt: &FrozenRuntime) -> Result<(), String> {
    println!("[WM-01B] Running Phase REG (DA-REG 326 docs)...");
    post_eval::verify_file_sha256(DA_REG_OP_PATH, EXPECTED_DA_REG_OP_SHA256)?;
    post_eval::verify_file_sha256(DA_REG_EV_PATH, EXPECTED_DA_REG_EV_SHA256)?;
    post_eval::verify_file_sha256(OVERLAY_PATH, EXPECTED_OVERLAY_SHA256)?;

    let (overlay, m1_stripped) = post_eval::load_overlay(OVERLAY_PATH)?;
    let (raw_reg, q_reg) = post_eval::load_operational_jsonl(DA_REG_OP_PATH, "DA-REG")?;
    if raw_reg.len() != 326 || q_reg != 0 {
        return Err(format!("expected 326 clean DA-REG docs, got {} (quarantined={q_reg})", raw_reg.len()));
    }
    let reg_truth = post_eval::load_evaluator_jsonl(DA_REG_EV_PATH, &overlay)?;
    let (reg_docs, total_p6, parity_docs) = prepare_and_verify_parity(&raw_reg, rt)?;
    println!(
        "[WM-01B] DA-REG prepared: docs={}, total_p6={}, parity_exact_docs={}",
        reg_docs.len(),
        total_p6,
        parity_docs
    );

    // Acquisition census on DA-REG
    let mut acq_totals = [0usize; 8];
    let mut acq_causal = 0usize;
    let mut acq_non_ov = 0usize;
    for d in &reg_docs {
        let (_, rep) = acquire_operational_relationships(d, &AcquisitionConfig::ALL);
        for k in 0..8 {
            acq_totals[k] += rep.counts_by_rule[k];
        }
        acq_causal += rep.causal_relationships;
        acq_non_ov += rep.non_overlapping_relationships;
    }

    let suite = build_da_reg_screening_suite();
    let mut baseline_counts: Option<Vec<post_eval::DocTransitionCounts>> = None;
    let mut local_w3_causal_counts: Option<Vec<post_eval::DocTransitionCounts>> = None;
    let mut local_w3_offline_counts: Option<Vec<post_eval::DocTransitionCounts>> = None;

    let mut summary_rows = Vec::new();
    let mut best_causal: Option<(f64, PolicySpec)> = None;
    let mut best_offline: Option<(f64, PolicySpec)> = None;

    for spec in &suite {
        let (_, counts) = run_policy_on_docs(&reg_docs, &reg_truth, &rt.cap, spec)?;
        let (overall, by_stratum) = summarize_stratified(&spec.policy_id, &counts);
        if spec.policy_id == "DR0_SP0_FROZEN_OFFICIAL" {
            baseline_counts = Some(counts.clone());
        } else if spec.policy_id == "DR1_LOCAL_W3_CAUSAL_SP7" {
            local_w3_causal_counts = Some(counts.clone());
        } else if spec.policy_id == "DR1_LOCAL_W3_OFFLINE_SP7" {
            local_w3_offline_counts = Some(counts.clone());
        }

        // Track best bounded remote policies on DA-REG (joint F1 improvement without net damage)
        if matches!(
            spec.comparator,
            RegisterComparator::Dr7BoundedMultiWitness | RegisterComparator::Dr6CompetingScopedBindings
        ) && spec.selective != SelectivePolicy::Sp0None
            && !spec.policy_id.starts_with("GRID_")
            && !spec.policy_id.starts_with("EVICT_")
        {
            if spec.mode == ExecutionMode::CausalPrefixOnly {
                if best_causal.as_ref().is_none_or(|b| overall.joint_f1_1 > b.0) {
                    best_causal = Some((overall.joint_f1_1, spec.clone()));
                }
            } else if best_offline.as_ref().is_none_or(|b| overall.joint_f1_1 > b.0) {
                best_offline = Some((overall.joint_f1_1, spec.clone()));
            }
        }

        let base_ref = baseline_counts.as_deref().unwrap_or(&counts);
        let ci_all = post_eval::grouped_component_bootstrap(
            "DA-REG_326",
            base_ref,
            &counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );
        let mut boot_strata = vec![ci_all.to_json()];
        for strat in ["GUM_226", "LitBank_100"] {
            let b_sub: Vec<_> = base_ref
                .iter()
                .filter(|x| x.source_stratum == strat)
                .cloned()
                .collect();
            let c_sub: Vec<_> = counts
                .iter()
                .filter(|x| x.source_stratum == strat)
                .cloned()
                .collect();
            boot_strata.push(
                post_eval::grouped_component_bootstrap(
                    strat,
                    &b_sub,
                    &c_sub,
                    BOOTSTRAP_ITERS,
                    BOOTSTRAP_SEED,
                )
                .to_json(),
            );
        }

        // Also bootstrap vs matched local W=3 when available
        let vs_w3 = if spec.mode == ExecutionMode::CausalPrefixOnly {
            local_w3_causal_counts.as_ref().map(|w3| {
                post_eval::grouped_component_bootstrap(
                    "DA-REG_326_vs_DR1_W3_CAUSAL",
                    w3,
                    &counts,
                    BOOTSTRAP_ITERS,
                    BOOTSTRAP_SEED,
                )
                .to_json()
            })
        } else {
            local_w3_offline_counts.as_ref().map(|w3| {
                post_eval::grouped_component_bootstrap(
                    "DA-REG_326_vs_DR1_W3_OFFLINE",
                    w3,
                    &counts,
                    BOOTSTRAP_ITERS,
                    BOOTSTRAP_SEED,
                )
                .to_json()
            })
        };

        println!(
            "  [DA-REG] {:36} | J_F1={:.2}% -> {:.2}% (d={:+.2}pp, r={}, l={}, a={}, f={}, rho={:.4})",
            spec.policy_id,
            overall.joint_f1_0 * 100.0,
            overall.joint_f1_1 * 100.0,
            (overall.joint_f1_1 - overall.joint_f1_0) * 100.0,
            overall.joint_r,
            overall.joint_l,
            overall.joint_a,
            overall.joint_f,
            overall.rho_disp_changed
        );

        let mut strat_j = Json::obj();
        for (k, v) in by_stratum {
            strat_j = strat_j.put(&k, v.to_json());
        }
        let mut row = Json::obj()
            .put("spec", spec.to_json())
            .put("overall", overall.to_json())
            .put("strata", strat_j)
            .put("bootstrap_vs_frozen", Json::Arr(boot_strata));
        if let Some(vw3) = vs_w3 {
            row = row.put("bootstrap_vs_local_w3", vw3);
        }
        summary_rows.push(row);
    }

    // Also run OA10 diagnostic comparator on DA-REG (frozen OA10 vs DR7_SP7_OFFLINE OA10)
    let reg_oa10_docs = make_oa10_docs(&reg_docs, &rt.cap);
    let mut oa10_base = PolicySpec::from_parts(
        "OA10_DR0_SP0",
        RegisterComparator::Dr0FrozenBaseline,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp0None,
        RegimePolicy::Rg0Unconditioned,
    );
    oa10_base.use_deferral = false;
    let mut oa10_dr7 = PolicySpec::from_parts(
        "OA10_DR7_SP7_OFFLINE",
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg0Unconditioned,
    );
    oa10_dr7.use_deferral = false;
    let (_, oa10_base_c) = run_policy_on_docs(&reg_oa10_docs, &reg_truth, &rt.cap, &oa10_base)?;
    let (_, oa10_dr7_c) = run_policy_on_docs(&reg_oa10_docs, &reg_truth, &rt.cap, &oa10_dr7)?;
    let oa10_base_m = post_eval::aggregate_counts("OA10_DR0_SP0", &oa10_base_c);
    let oa10_dr7_m = post_eval::aggregate_counts("OA10_DR7_SP7_OFFLINE", &oa10_dr7_c);

    let mut acq_json = Json::obj();
    for r in AcquisitionRule::ALL {
        acq_json = acq_json.put(r.as_str(), acq_totals[r as usize]);
    }
    acq_json = acq_json
        .put("causal_relationships", acq_causal)
        .put("non_overlapping_relationships", acq_non_ov);

    let screening_receipt = Json::obj()
        .put("contract", "wm01b.da-reg-screening/v1")
        .put("docs_evaluated", reg_docs.len())
        .put("total_p6_candidates", total_p6)
        .put("parity_exact_docs", parity_docs)
        .put("overlay_m1_stripped_total", m1_stripped)
        .put("acquisition_census", acq_json)
        .put("oa10_diagnostic_base", oa10_base_m.to_json())
        .put("oa10_diagnostic_dr7_sp7", oa10_dr7_m.to_json())
        .put("results", Json::Arr(summary_rows));

    let receipts_dir = root.join("receipts");
    fs::create_dir_all(&receipts_dir).map_err(|e| e.to_string())?;
    let screen_path = receipts_dir.join("DA-REG-SCREENING-SUMMARY.json");
    fs::write(&screen_path, screening_receipt.pretty()).map_err(|e| e.to_string())?;

    // Prospectively freeze a compact bounded candidate set for DA-SELECT BEFORE touching DA-SELECT!
    let mut frozen_policies = Vec::new();
    let keep_ids = [
        "DR0_SP0_FROZEN_OFFICIAL",
        "DR1_LOCAL_W1_CAUSAL_SP7",
        "DR1_LOCAL_W3_CAUSAL_SP7",
        "DR1_LOCAL_W5_CAUSAL_SP7",
        "DR1_LOCAL_W3_CAUSAL_SP3",
        "DR1_LOCAL_W1_OFFLINE_SP7",
        "DR1_LOCAL_W3_OFFLINE_SP7",
        "DR1_LOCAL_W5_OFFLINE_SP7",
        "DR1_LOCAL_W3_OFFLINE_SP3",
        "DR2_OBS_DOC_STATS_OFFLINE",
        "DR3_EXACT_SURFACE_OFFLINE",
        "DR4_SOFT_STRUCT_ALIAS_OFFLINE",
        "DR5_RECENCY_CONDITIONED_OFFLINE",
        "DR6_COMPETING_SCOPED_OFFLINE",
        "DR7_BOUNDED_MULTI_WITNESS_CAUSAL",
        "DR7_BOUNDED_MULTI_WITNESS_OFFLINE",
        "DR_UNRESTRICTED_REF_CAUSAL",
        "DR_UNRESTRICTED_REF_OFFLINE",
        "DR7_SP1_NAIVE_NEAREST_OFFLINE",
        "DR7_SP3_CONFIDENCE_WEIGHTED_CAUSAL",
        "DR7_SP3_CONFIDENCE_WEIGHTED_OFFLINE",
        "DR7_SP4_COMPETING_ABSTENTION_OFFLINE",
        "DR7_SP5_MULTI_WITNESS_AGREEMENT_OFFLINE",
        "DR7_SP6_CONTRADICTORY_CORRECTION_OFFLINE",
        "DR7_SP7_OVERRIDE_OFFLINE",
        "DR7_SP7_RESCUE_CAUSAL",
        "DR7_SP7_RESCUE_OFFLINE",
        "DR7_SP7_RG2_DISCRETE_REGIME_GATED_CAUSAL",
        "DR7_SP7_RG2_DISCRETE_REGIME_GATED_OFFLINE",
        "DR7_SP7_RG3_CONTINUOUS_MODULATED_CAUSAL",
        "DR7_SP7_RG3_CONTINUOUS_MODULATED_OFFLINE",
    ];
    for id in keep_ids {
        if let Some(s) = suite.iter().find(|p| p.policy_id == id) {
            frozen_policies.push(s.clone());
        }
    }
    if let Some((_, bc)) = best_causal {
        if !frozen_policies.iter().any(|p| p.policy_id == bc.policy_id) {
            frozen_policies.push(bc);
        }
    }
    if let Some((_, bo)) = best_offline {
        if !frozen_policies.iter().any(|p| p.policy_id == bo.policy_id) {
            frozen_policies.push(bo);
        }
    }

    let freeze_json = Json::obj()
        .put("contract", "wm01b.prospective-policy-freeze/v1")
        .put("campaign", "discovery-virus-wm-01b-architecture-of-remembering-v01")
        .put("screened_exclusively_on", "DA-REG (226 GUM + 100 LitBank = 326 docs)")
        .put("da_select_accessed_before_freeze", false)
        .put("frozen_generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("frozen_generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put(
            "frozen_policies",
            Json::Arr(frozen_policies.iter().map(|p| p.to_json()).collect()),
        );
    let freeze_path = receipts_dir.join("PROSPECTIVE-POLICY-FREEZE.json");
    fs::write(&freeze_path, freeze_json.pretty()).map_err(|e| e.to_string())?;
    println!(
        "[WM-01B] Prospective freeze written: {} ({} frozen policies)",
        freeze_path.display(),
        frozen_policies.len()
    );
    Ok(())
}

fn run_phase_select(root: &Path, rt: &FrozenRuntime) -> Result<(), String> {
    println!("[WM-01B] Running Phase SELECT (DA-SELECT 160 clean docs + Perturbation + Lifecycle Receipts)...");
    let receipts_dir = root.join("receipts");
    let freeze_path = receipts_dir.join("PROSPECTIVE-POLICY-FREEZE.json");
    let freeze_txt = fs::read_to_string(&freeze_path)
        .map_err(|e| format!("must run --phase reg first ({}): {e}", freeze_path.display()))?;
    let freeze_j = fast_json::parse(&freeze_txt)?;
    let arr = freeze_j
        .get("frozen_policies")
        .and_then(|v| v.as_arr())
        .ok_or("PROSPECTIVE-POLICY-FREEZE.json missing frozen_policies")?;
    let mut frozen_policies = Vec::with_capacity(arr.len());
    for item in arr {
        frozen_policies.push(PolicySpec::from_json(item)?);
    }

    post_eval::verify_file_sha256(DA_REG_OP_PATH, EXPECTED_DA_REG_OP_SHA256)?;
    post_eval::verify_file_sha256(DA_REG_EV_PATH, EXPECTED_DA_REG_EV_SHA256)?;
    post_eval::verify_file_sha256(DA_SEL_OP_PATH, EXPECTED_DA_SEL_OP_SHA256)?;
    post_eval::verify_file_sha256(DA_SEL_EV_PATH, EXPECTED_DA_SEL_EV_SHA256)?;
    post_eval::verify_file_sha256(OVERLAY_PATH, EXPECTED_OVERLAY_SHA256)?;

    let (overlay, m1_stripped) = post_eval::load_overlay(OVERLAY_PATH)?;
    let (raw_reg, q_reg) = post_eval::load_operational_jsonl(DA_REG_OP_PATH, "DA-REG")?;
    let (raw_sel, q_sel) = post_eval::load_operational_jsonl(DA_SEL_OP_PATH, "DA-SELECT")?;
    if raw_reg.len() != 326 || q_reg != 0 {
        return Err("DA-REG count mismatch".into());
    }
    if raw_sel.len() != 160 || q_sel != 4 {
        return Err(format!(
            "DA-SELECT strict quarantine mismatch: expected 160 clean + 4 quarantined, got {} + {}",
            raw_sel.len(),
            q_sel
        ));
    }

    let reg_truth = post_eval::load_evaluator_jsonl(DA_REG_EV_PATH, &overlay)?;
    let sel_truth = post_eval::load_evaluator_jsonl(DA_SEL_EV_PATH, &overlay)?;

    let (reg_docs, reg_p6, reg_parity) = prepare_and_verify_parity(&raw_reg, rt)?;
    let (sel_docs, sel_p6, sel_parity) = prepare_and_verify_parity(&raw_sel, rt)?;
    println!(
        "[WM-01B] Clean DA-SELECT prepared: docs={}, total_p6={}, parity_exact_docs={}",
        sel_docs.len(),
        sel_p6,
        sel_parity
    );

    // 1. Evaluator Perturbation Invariance Test (across active DR7_SP7_OFFLINE + RG2)
    let perturb_spec = frozen_policies
        .iter()
        .find(|p| p.policy_id == "DR7_SP7_RG2_DISCRETE_REGIME_GATED_OFFLINE")
        .cloned()
        .unwrap_or_else(|| frozen_policies[0].clone());
    let (reg_outs_a, _) = run_policy_on_docs(&reg_docs, &reg_truth, &rt.cap, &perturb_spec)?;
    let (sel_outs_a, _) = run_policy_on_docs(&sel_docs, &sel_truth, &rt.cap, &perturb_spec)?;
    let digest_reg_a = digest_lifecycle_outputs(&reg_outs_a);
    let digest_sel_a = digest_lifecycle_outputs(&sel_outs_a);

    // Adversarially mutate ALL evaluator truth (gold spans, labels, coref clusters, masks, source labels)!
    let mut reg_truth_mut = reg_truth.clone();
    for tr in reg_truth_mut.values_mut() {
        tr.source_id = "ADVERSARIAL_PERTURBED_SOURCE".to_string();
        tr.partially_annotated = !tr.partially_annotated;
        for occ in &mut tr.occurrences {
            occ.start_byte = occ.start_byte.saturating_add(3);
            occ.end_byte = occ.end_byte.saturating_add(5);
            occ.mapped_type = Some(EntityClass::NamedArtifact);
            occ.entity_sup = !occ.entity_sup;
            occ.type_sup = !occ.type_sup;
            occ.cluster_id = Some("PERTURBED_CLUSTER_999".to_string());
        }
    }
    let mut sel_truth_mut = sel_truth.clone();
    for tr in sel_truth_mut.values_mut() {
        tr.source_id = "ADVERSARIAL_PERTURBED_SOURCE".to_string();
        tr.partially_annotated = !tr.partially_annotated;
        for occ in &mut tr.occurrences {
            occ.start_byte = occ.start_byte.saturating_add(1);
            occ.mapped_type = None;
            occ.entity_sup = false;
            occ.cluster_id = None;
        }
    }
    let (reg_outs_b, _) = run_policy_on_docs(&reg_docs, &reg_truth_mut, &rt.cap, &perturb_spec)?;
    let (sel_outs_b, _) = run_policy_on_docs(&sel_docs, &sel_truth_mut, &rt.cap, &perturb_spec)?;
    let digest_reg_b = digest_lifecycle_outputs(&reg_outs_b);
    let digest_sel_b = digest_lifecycle_outputs(&sel_outs_b);
    if digest_reg_a != digest_reg_b || digest_sel_a != digest_sel_b {
        return Err("EVALUATOR PERTURBATION INVARIANCE FAILED!".into());
    }

    let perturb_receipt = Json::obj()
        .put("contract", "wm01b.evaluator-perturbation-receipt/v1")
        .put("policy_tested", perturb_spec.policy_id.clone())
        .put("da_reg_docs", reg_docs.len())
        .put("da_select_clean_docs", sel_docs.len())
        .put("da_reg_operational_sha256_before", digest_reg_a.clone())
        .put("da_reg_operational_sha256_after", digest_reg_b)
        .put("da_select_operational_sha256_before", digest_sel_a.clone())
        .put("da_select_operational_sha256_after", digest_sel_b)
        .put("byte_identical_under_gold_span_label_coref_mask_perturbation", true);
    fs::write(
        receipts_dir.join("EVALUATOR-PERTURBATION-RECEIPT.json"),
        perturb_receipt.pretty(),
    )
    .map_err(|e| e.to_string())?;

    // 2. All-Candidate Execution & Lifecycle Receipts across all 486 docs
    let mut all_docs = Vec::with_capacity(reg_docs.len() + sel_docs.len());
    all_docs.extend_from_slice(&reg_docs);
    all_docs.extend_from_slice(&sel_docs);
    let mut all_truth = reg_truth.clone();
    for (k, v) in &sel_truth {
        all_truth.insert(k.clone(), v.clone());
    }
    let (all_outs_dr7, _) = run_policy_on_docs(&all_docs, &all_truth, &rt.cap, &perturb_spec)?;
    let mut all_gen_ok = true;
    let mut all_read_zero_mut = true;
    let mut all_anti_sr = true;
    let mut all_zero_ev = true;
    let mut all_zero_leak = true;
    let mut total_cand_checked = 0usize;
    let mut total_rejected_p6 = 0usize;
    let mut total_bc1_suppressed_p6 = 0usize;
    let mut total_deferred_p6 = 0usize;
    let mut total_ooo_p6 = 0usize;
    let mut total_typed_p6 = 0usize;
    let mut max_peak_mem = 0usize;
    let mut sum_peak_mem = 0usize;

    for (d, o) in all_docs.iter().zip(all_outs_dr7.iter()) {
        all_gen_ok &= o.receipt.generation_id_verified;
        all_read_zero_mut &= o.receipt.read_zero_mutation_verified;
        all_anti_sr &= o.receipt.anti_self_reinforcing_verified;
        all_zero_ev &= o.receipt.zero_evidence_invariant_verified;
        all_zero_leak &= o.receipt.zero_cross_doc_leakage_verified;
        max_peak_mem = max_peak_mem.max(o.receipt.peak_accounting.peak_allocated_bytes);
        sum_peak_mem += o.receipt.peak_accounting.peak_allocated_bytes;
        total_cand_checked += d.candidates.len();
        for c in &d.candidates {
            if !c.admitted_pre_bc1 {
                total_rejected_p6 += 1;
            } else if c.bc1_suppressed {
                total_bc1_suppressed_p6 += 1;
            } else {
                match c.frozen_disposition {
                    RecognitionDisposition::EntityTypeUnknown => total_deferred_p6 += 1,
                    RecognitionDisposition::EntityOutOfOntology => total_ooo_p6 += 1,
                    RecognitionDisposition::EntityTyped(_) => total_typed_p6 += 1,
                    _ => {}
                }
            }
        }
    }

    let all_cand_receipt = Json::obj()
        .put("contract", "wm01b.all-candidate-execution-receipt/v1")
        .put("authorized_docs_total", all_docs.len())
        .put("da_reg_docs", reg_docs.len())
        .put("da_select_clean_docs", sel_docs.len())
        .put("quarantined_craft_docs_excluded", q_sel)
        .put("re2_m1_llm_edges_stripped", m1_stripped)
        .put("total_p6_candidates_exercised", total_cand_checked)
        .put("p6_rejected_below_tau_exist", total_rejected_p6)
        .put("p6_bc1_suppressed", total_bc1_suppressed_p6)
        .put("p6_kept_ooo", total_ooo_p6)
        .put("p6_kept_deferred_unknown", total_deferred_p6)
        .put("p6_kept_typed", total_typed_p6)
        .put("rv_e2_rv_e3_dr0_sp0_exact_bit_parity_docs", reg_parity + sel_parity)
        .put("zero_evidence_invariant_verified_all_docs", all_zero_ev);
    fs::write(
        receipts_dir.join("ALL-CANDIDATE-EXECUTION-RECEIPT.json"),
        all_cand_receipt.pretty(),
    )
    .map_err(|e| e.to_string())?;

    // Accounting table across DR0..DR7 + DrUnrestrictedRef on DA-SELECT
    let mut mem_by_comp = Vec::new();
    for comp in [
        RegisterComparator::Dr0FrozenBaseline,
        RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
        RegisterComparator::Dr2ObservableDocStats,
        RegisterComparator::Dr3ExactSurface,
        RegisterComparator::Dr4SoftStructuralAlias,
        RegisterComparator::Dr5RecencyConditioned,
        RegisterComparator::Dr6CompetingScopedBindings,
        RegisterComparator::Dr7BoundedMultiWitness,
        RegisterComparator::DrUnrestrictedRef,
    ] {
        let sp = PolicySpec::from_parts(
            comp.label(),
            comp,
            ExecutionMode::OfflineSymmetric,
            SelectivePolicy::Sp7SelectivePreservation,
            RegimePolicy::Rg0Unconditioned,
        );
        let (outs, _) = run_policy_on_docs(&sel_docs, &sel_truth, &rt.cap, &sp)?;
        let mut max_b = 0usize;
        let mut sum_b = 0usize;
        let mut max_w = 0usize;
        let mut evicts = 0usize;
        for o in &outs {
            let acc: &RegisterMemoryAccounting = &o.receipt.peak_accounting;
            max_b = max_b.max(acc.peak_allocated_bytes);
            sum_b += acc.peak_allocated_bytes;
            max_w = max_w.max(acc.active_witnesses);
            evicts += acc.eviction_count;
        }
        mem_by_comp.push(
            Json::obj()
                .put("comparator", comp.label())
                .put("max_peak_allocated_bytes", max_b)
                .put("mean_peak_allocated_bytes", sum_b as f64 / outs.len().max(1) as f64)
                .put("max_active_witnesses", max_w)
                .put("total_evictions", evicts),
        );
    }

    let lifecycle_receipt = Json::obj()
        .put("contract", "wm01b.register-lifecycle-receipt/v1")
        .put("generation_id_verified_all_docs", all_gen_ok)
        .put("read_zero_mutation_verified_all_docs", all_read_zero_mut)
        .put("anti_self_reinforcing_verified_all_docs", all_anti_sr)
        .put("zero_evidence_invariant_verified_all_docs", all_zero_ev)
        .put("zero_cross_doc_leakage_verified_all_docs", all_zero_leak)
        .put("da_all_486_max_peak_allocated_bytes", max_peak_mem)
        .put(
            "da_all_486_mean_peak_allocated_bytes",
            sum_peak_mem as f64 / all_docs.len().max(1) as f64,
        )
        .put("da_select_memory_accounting_by_comparator", Json::Arr(mem_by_comp));
    fs::write(
        receipts_dir.join("REGISTER-LIFECYCLE-RECEIPT.json"),
        lifecycle_receipt.pretty(),
    )
    .map_err(|e| e.to_string())?;

    // 3. Evaluate ALL frozen policies on clean DA-SELECT (160 docs: 154 ReDocRED + 6 CRAFT)
    let mut sel_base_counts: Option<Vec<post_eval::DocTransitionCounts>> = None;
    let mut sel_w3_causal_counts: Option<Vec<post_eval::DocTransitionCounts>> = None;
    let mut sel_w3_offline_counts: Option<Vec<post_eval::DocTransitionCounts>> = None;
    let mut sel_ledger_rows = Vec::new();

    for spec in &frozen_policies {
        let (_, counts) = run_policy_on_docs(&sel_docs, &sel_truth, &rt.cap, spec)?;
        let (overall, by_stratum) = summarize_stratified(&spec.policy_id, &counts);
        if spec.policy_id == "DR0_SP0_FROZEN_OFFICIAL" {
            sel_base_counts = Some(counts.clone());
        } else if spec.policy_id == "DR1_LOCAL_W3_CAUSAL_SP7" {
            sel_w3_causal_counts = Some(counts.clone());
        } else if spec.policy_id == "DR1_LOCAL_W3_OFFLINE_SP7" {
            sel_w3_offline_counts = Some(counts.clone());
        }

        let base_ref = sel_base_counts.as_deref().unwrap_or(&counts);
        let ci_sel = post_eval::grouped_component_bootstrap(
            "DA-SELECT_160",
            base_ref,
            &counts,
            BOOTSTRAP_ITERS,
            BOOTSTRAP_SEED,
        );
        let mut boot_strata = vec![ci_sel.to_json()];
        for strat in ["ReDocRED_154", "CRAFT_clean_6"] {
            let b_sub: Vec<_> = base_ref
                .iter()
                .filter(|x| x.source_stratum == strat)
                .cloned()
                .collect();
            let c_sub: Vec<_> = counts
                .iter()
                .filter(|x| x.source_stratum == strat)
                .cloned()
                .collect();
            boot_strata.push(
                post_eval::grouped_component_bootstrap(
                    strat,
                    &b_sub,
                    &c_sub,
                    BOOTSTRAP_ITERS,
                    BOOTSTRAP_SEED,
                )
                .to_json(),
            );
        }

        let vs_w3 = if spec.mode == ExecutionMode::CausalPrefixOnly {
            sel_w3_causal_counts.as_ref().map(|w3| {
                post_eval::grouped_component_bootstrap(
                    "DA-SELECT_160_vs_DR1_W3_CAUSAL",
                    w3,
                    &counts,
                    BOOTSTRAP_ITERS,
                    BOOTSTRAP_SEED,
                )
                .to_json()
            })
        } else {
            sel_w3_offline_counts.as_ref().map(|w3| {
                post_eval::grouped_component_bootstrap(
                    "DA-SELECT_160_vs_DR1_W3_OFFLINE",
                    w3,
                    &counts,
                    BOOTSTRAP_ITERS,
                    BOOTSTRAP_SEED,
                )
                .to_json()
            })
        };

        println!(
            "  [DA-SELECT] {:40} | E_F1={:.2}%->{:.2}% | J_F1={:.2}%->{:.2}% (d={:+.2}pp, r={}, l={}, a={}, f={}, rho={:.4})",
            spec.policy_id,
            overall.exact_f1_0 * 100.0,
            overall.exact_f1_1 * 100.0,
            overall.joint_f1_0 * 100.0,
            overall.joint_f1_1 * 100.0,
            (overall.joint_f1_1 - overall.joint_f1_0) * 100.0,
            overall.joint_r,
            overall.joint_l,
            overall.joint_a,
            overall.joint_f,
            overall.rho_disp_changed
        );

        let mut strat_j = Json::obj();
        for (k, v) in by_stratum {
            strat_j = strat_j.put(&k, v.to_json());
        }
        let mut row = Json::obj()
            .put("spec", spec.to_json())
            .put("overall", overall.to_json())
            .put("strata", strat_j)
            .put("bootstrap_vs_frozen", Json::Arr(boot_strata));
        if let Some(vw3) = vs_w3 {
            row = row.put("bootstrap_vs_local_w3", vw3);
        }
        sel_ledger_rows.push(row);
    }

    // Also include OA10 diagnostic on DA-SELECT
    let sel_oa10_docs = make_oa10_docs(&sel_docs, &rt.cap);
    let mut oa10_base = PolicySpec::from_parts(
        "OA10_DR0_SP0",
        RegisterComparator::Dr0FrozenBaseline,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp0None,
        RegimePolicy::Rg0Unconditioned,
    );
    oa10_base.use_deferral = false;
    let mut oa10_dr7 = PolicySpec::from_parts(
        "OA10_DR7_SP7_OFFLINE",
        RegisterComparator::Dr7BoundedMultiWitness,
        ExecutionMode::OfflineSymmetric,
        SelectivePolicy::Sp7SelectivePreservation,
        RegimePolicy::Rg0Unconditioned,
    );
    oa10_dr7.use_deferral = false;
    let (_, oa10_base_c) = run_policy_on_docs(&sel_oa10_docs, &sel_truth, &rt.cap, &oa10_base)?;
    let (_, oa10_dr7_c) = run_policy_on_docs(&sel_oa10_docs, &sel_truth, &rt.cap, &oa10_dr7)?;

    let ledger = Json::obj()
        .put("contract", "wm01b.exact-occurrence-transition-ledger/v1")
        .put("bootstrap_iters", BOOTSTRAP_ITERS)
        .put("bootstrap_seed", BOOTSTRAP_SEED)
        .put("da_reg_docs", reg_docs.len())
        .put("da_reg_p6_candidates", reg_p6)
        .put("da_select_clean_docs", sel_docs.len())
        .put("da_select_p6_candidates", sel_p6)
        .put("da_select_quarantined_craft", q_sel)
        .put("re2_m1_llm_edges_stripped", m1_stripped)
        .put(
            "da_select_oa10_base",
            post_eval::aggregate_counts("OA10_DR0_SP0", &oa10_base_c).to_json(),
        )
        .put(
            "da_select_oa10_dr7_sp7",
            post_eval::aggregate_counts("OA10_DR7_SP7_OFFLINE", &oa10_dr7_c).to_json(),
        )
        .put("da_select_frozen_policy_results", Json::Arr(sel_ledger_rows));

    fs::write(
        receipts_dir.join("EXACT-OCCURRENCE-TRANSITION-LEDGER.json"),
        ledger.pretty(),
    )
    .map_err(|e| e.to_string())?;

    println!("[WM-01B] Phase SELECT completed cleanly.");
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<String> = env::args().collect();
    let phase = args
        .windows(2)
        .find(|w| w[0] == "--phase")
        .map(|w| w[1].as_str())
        .unwrap_or("both");

    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let rt = load_frozen_runtime()?;

    match phase {
        "reg" => run_phase_reg(&root, &rt)?,
        "select" => run_phase_select(&root, &rt)?,
        "both" => {
            run_phase_reg(&root, &rt)?;
            run_phase_select(&root, &rt)?;
        }
        other => return Err(format!("unknown --phase {other}; expected reg|select|both")),
    }
    Ok(())
}
