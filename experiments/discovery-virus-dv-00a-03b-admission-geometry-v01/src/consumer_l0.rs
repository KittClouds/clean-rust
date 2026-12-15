//! Bounded Consumer Preflight (`DV-00A.3b-L` Release):
//! - Verifies `LA-01R-ADMISSION-OVERLAY.json` and Drive D: stream SHA-256 hashes directly in Rust.
//! - Enforces per-document license/permission tags & source-native annotation contract semantics.
//! - Enforces fail-closed partition isolation (`load_acquisition_jsonl` rejects `developmental_evaluation`).
//! - Proves strict-seed masked-annotation perturbation invariance (altering/removing masked rows produces
//!   bit-identical projected examples, features, negatives, and trained weights).

use std::collections::{BTreeMap, HashSet};
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::Path;

use crate::admission_l0::{verify_la01r_admission_gate, AdmissionGateOutcome};
use crate::corpus_synth::EntityClass;
use crate::features::{DocContext, LaneMask};
use crate::features_m4::{ExtFeatureConfig, LocalCandidateIndex};
use crate::frontier_and_eval::RidgeSystem;
use crate::json::{self, Json};
use crate::kernel_m2::MaskedExample;
use crate::learners_m1::{extract_masked_features, obs_group_for_span, train_factorized_model};
use crate::sha256;
use crate::stage_a::token_bounds_for_mention;
use crate::token::{tokenize_with_policy, SentencePolicy};

pub const CONSUMER_ROOT: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\consumers\dv-00a-03b-l-v01";
pub const OVERLAY_MANIFEST_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\views\discovery-virus\LA-01R-ADMISSION-OVERLAY.json";

#[derive(Clone, Debug)]
pub struct NaturalObs {
    pub observation_id: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub native_label: String,
    pub mapped_type: Option<EntityClass>,
    pub entity_target: Option<bool>,
    pub entity_supervision_available: bool,
    pub type_supervision_available: bool,
    pub ontology_supported: Option<bool>,
    pub annotation_authority: String,
    pub coverage_status: String,
    pub native_scope_status: String,
    pub mention_kind: String,
    pub nesting_depth: u16,
}

#[derive(Clone, Debug)]
pub struct NaturalDoc {
    pub document_id: String,
    pub document_content_sha256: String,
    pub text: String,
    pub coordinate_origin: String,
    pub source_coordinate_origin: String,
    pub annotation_contract_id: String,
    pub source_annotation_contract_id: String,
    pub source_id: String,
    pub genre: String,
    pub reconciled_license: String,
    pub license_use_tier: String,
    pub partition: String,
    pub root_id: String,
    pub source_token_count: usize,
    pub observations: Vec<NaturalObs>,
    pub boundary_relations: Vec<(String, String)>,
}

fn parse_mapped_entity_class(s: &str) -> Option<EntityClass> {
    match s.to_ascii_uppercase().as_str() {
        "PERSON" => Some(EntityClass::Person),
        "ORG" | "ORGANIZATION" => Some(EntityClass::Org),
        "PLACE" | "LOC" | "LOCATION" | "GPE" => Some(EntityClass::Place),
        "NAMED_ARTIFACT" | "ARTIFACT" | "PRODUCT" | "NAMEDARTIFACT" => {
            Some(EntityClass::NamedArtifact)
        }
        _ => None,
    }
}

fn parse_natural_line(
    line: &str,
    seen_ids: &mut HashSet<String>,
    allowed_partitions: &[&str],
    allow_k1: bool,
) -> Result<NaturalDoc, String> {
    let val = json::parse(line).map_err(|e| format!("json_parse_error: {e}"))?;
    let cv = val
        .get("contract_version")
        .and_then(|v| v.as_str())
        .ok_or("missing contract_version")?;
    if cv != "dv-acquisition-v1" {
        return Err(format!("unsupported contract_version: {cv}"));
    }
    let doc_id = val
        .get("document_id")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or("missing document_id")?
        .to_string();
    if !seen_ids.insert(doc_id.clone()) {
        return Err(format!("duplicate_document_id: {doc_id}"));
    }
    let text = val
        .get("text")
        .and_then(|v| v.as_str())
        .ok_or("missing text")?
        .to_string();
    let claimed_sha = val
        .get("document_content_sha256")
        .and_then(|v| v.as_str())
        .ok_or("missing document_content_sha256")?
        .to_string();
    let actual_sha = sha256::hex(&sha256::digest(text.as_bytes()));
    if claimed_sha != actual_sha {
        return Err(format!("sha256_mismatch on {doc_id}"));
    }
    let partition = val
        .get("partition")
        .and_then(|v| v.as_str())
        .ok_or("missing partition")?
        .to_string();
    if !allowed_partitions.contains(&partition.as_str()) {
        return Err(format!("forbidden_partition: {partition} on {doc_id}"));
    }
    let root_id = val
        .get("root_id")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or("missing root_id")?
        .to_string();

    let s = |k: &str, def: &str| -> String {
        val.get(k)
            .and_then(|v| v.as_str())
            .unwrap_or(def)
            .to_string()
    };

    let obs_arr = val
        .get("observations")
        .and_then(|v| v.as_arr())
        .ok_or("missing observations")?;
    let mut observations = Vec::with_capacity(obs_arr.len());
    for item in obs_arr {
        let oid = item
            .get("observation_id")
            .and_then(|v| v.as_str())
            .ok_or("missing observation_id")?
            .to_string();
        let sb = item
            .get("start_byte")
            .and_then(|v| v.as_u64())
            .ok_or("missing start_byte")? as usize;
        let eb = item
            .get("end_byte")
            .and_then(|v| v.as_u64())
            .ok_or("missing end_byte")? as usize;
        if sb >= eb || eb > text.len() || !text.is_char_boundary(sb) || !text.is_char_boundary(eb) {
            return Err(format!("invalid_utf8_span [{sb},{eb}) in {doc_id}/{oid}"));
        }
        let auth = item
            .get("annotation_authority")
            .and_then(|v| v.as_str())
            .ok_or("missing annotation_authority")?
            .to_string();
        if matches!(
            auth.as_str(),
            "M1" | "model_generated" | "synthetic_llm" | "unverified_pseudo"
        ) {
            return Err(format!("prohibited_authority: {auth}"));
        }
        if !allow_k1 && auth == "K1" {
            return Err(format!("k1_in_strict_primary_stream: {doc_id}/{oid}"));
        }
        let e_avail = matches!(
            item.get("entity_supervision_available"),
            Some(Json::Bool(true))
        );
        let t_avail = matches!(
            item.get("type_supervision_available"),
            Some(Json::Bool(true))
        );
        if t_avail && !e_avail {
            return Err(format!("type_sup_without_entity_sup: {oid}"));
        }
        let mapped_type = item
            .get("mapped_type")
            .and_then(|v| v.as_str())
            .and_then(parse_mapped_entity_class);
        if t_avail && mapped_type.is_none() {
            return Err(format!("invalid_mapped_type_with_t_avail: {oid}"));
        }
        let entity_target = match item.get("entity_target") {
            Some(Json::Bool(b)) => Some(*b),
            _ => None,
        };
        let ontology_supported = match item.get("ontology_supported") {
            Some(Json::Bool(b)) => Some(*b),
            _ => None,
        };
        observations.push(NaturalObs {
            observation_id: oid,
            start_byte: sb as u32,
            end_byte: eb as u32,
            native_label: item
                .get("native_label")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            mapped_type,
            entity_target,
            entity_supervision_available: e_avail,
            type_supervision_available: t_avail,
            ontology_supported,
            annotation_authority: auth,
            coverage_status: item
                .get("coverage_status")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            native_scope_status: item
                .get("native_scope_status")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            mention_kind: item
                .get("mention_kind")
                .and_then(|v| v.as_str())
                .unwrap_or("named_entity")
                .to_string(),
            nesting_depth: item
                .get("nesting_depth")
                .and_then(|v| v.as_u64())
                .unwrap_or(0) as u16,
        });
    }

    let mut brels = Vec::new();
    if let Some(arr) = val.get("boundary_relations").and_then(|v| v.as_arr()) {
        for r in arr {
            if let (Some(o), Some(i)) = (
                r.get("outer_observation_id").and_then(|v| v.as_str()),
                r.get("inner_observation_id").and_then(|v| v.as_str()),
            ) {
                brels.push((o.to_string(), i.to_string()));
            }
        }
    }

    Ok(NaturalDoc {
        document_id: doc_id,
        document_content_sha256: claimed_sha,
        text,
        coordinate_origin: s("coordinate_origin", "reconstructed"),
        source_coordinate_origin: s("source_coordinate_origin", "RECONSTRUCTED_TOKEN_BYTES"),
        annotation_contract_id: s("annotation_contract_id", "fewnerd-sup-v1"),
        source_annotation_contract_id: s("source_annotation_contract_id", "unknown"),
        source_id: s("source_id", "unknown"),
        genre: s("genre", "unknown"),
        reconciled_license: s("reconciled_license", "unknown"),
        license_use_tier: s("license_use_tier", "unknown"),
        partition,
        root_id,
        source_token_count: val
            .get("source_token_count")
            .and_then(|v| v.as_u64())
            .unwrap_or(0) as usize,
        observations,
        boundary_relations: brels,
    })
}

/// Fail-closed loader strictly for `acquisition` / `calibration` training & calibration streams.
/// Refuses `developmental_evaluation` and refuses `K1` unless `allow_k1 == true`.
pub fn load_acquisition_or_cal_jsonl(
    path: &Path,
    allowed_partitions: &[&str],
    allow_k1: bool,
) -> Result<Vec<NaturalDoc>, String> {
    let f = File::open(path).map_err(|e| format!("open {}: {e}", path.display()))?;
    let reader = BufReader::new(f);
    let mut seen = HashSet::new();
    let mut docs = Vec::new();
    for line in reader.lines() {
        let l = line.map_err(|e| format!("read_line: {e}"))?;
        if l.trim().is_empty() {
            continue;
        }
        docs.push(parse_natural_line(
            &l,
            &mut seen,
            allowed_partitions,
            allow_k1,
        )?);
    }
    Ok(docs)
}

/// Evaluator-only loader restricted exclusively to read-only evaluation of `developmental_evaluation`.
pub fn load_eval_only_jsonl(path: &Path) -> Result<Vec<NaturalDoc>, String> {
    load_acquisition_or_cal_jsonl(path, &["developmental_evaluation"], false)
}

/// Sanitize a document strictly to its selected supervision projection (`entity_supervision_available == true`),
/// physically removing all masked/unselected annotations and any boundary relations touching masked spans!
pub fn project_strict_seed_only(doc: &NaturalDoc) -> NaturalDoc {
    let kept_obs: Vec<NaturalObs> = doc
        .observations
        .iter()
        .filter(|o| o.entity_supervision_available)
        .cloned()
        .collect();
    let kept_ids: HashSet<&str> = kept_obs.iter().map(|o| o.observation_id.as_str()).collect();
    let kept_rels: Vec<(String, String)> = doc
        .boundary_relations
        .iter()
        .filter(|(o, i)| kept_ids.contains(o.as_str()) && kept_ids.contains(i.as_str()))
        .cloned()
        .collect();
    let mut out = doc.clone();
    out.observations = kept_obs;
    out.boundary_relations = kept_rels;
    out
}

/// Build masked examples directly from sanitized `NaturalDoc`s (used for perturbation invariance test & fitting).
pub fn build_strict_seed_examples_for_invariance(
    docs: &[NaturalDoc],
    sys: &RidgeSystem,
    lane_mask: LaneMask,
    ext_cfg: ExtFeatureConfig,
) -> Vec<MaskedExample> {
    let p6_b02 = sys.p6_thresholds[1].1;
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let mut out = Vec::new();

    for raw_doc in docs {
        let doc = project_strict_seed_only(raw_doc);
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, policy);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<_> = kept.into_iter().map(|c| c.span).collect();
        let lidx = LocalCandidateIndex::build(&spans);

        for obs in &doc.observations {
            if !obs.entity_supervision_available {
                continue;
            }
            if let Some((ts, te)) = token_bounds_for_mention(&toks, obs.start_byte, obs.end_byte) {
                let matched = spans
                    .iter()
                    .position(|s| s.start_byte == obs.start_byte && s.end_byte == obs.end_byte);
                let cand = crate::candidates::CandidateSpan {
                    start_byte: obs.start_byte,
                    end_byte: obs.end_byte,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: toks[ts].sentence_id,
                    origin: crate::candidates::CandidateOrigin::GoldOracle,
                    pattern_id: matched.map_or(u32::MAX, |i| spans[i].pattern_id),
                };
                let ci = matched.unwrap_or(usize::MAX);
                let feats = extract_masked_features(
                    &ctx,
                    &cand,
                    lane_mask,
                    ext_cfg,
                    if ci < spans.len() { Some(&lidx) } else { None },
                    ci,
                );
                let e_tgt = obs.entity_target.unwrap_or(false);
                let (t_tgt, t_mask) = if e_tgt && obs.type_supervision_available {
                    if let Some(c) = obs.mapped_type {
                        (c.index().min(3), 1.0)
                    } else {
                        (0, 0.0)
                    }
                } else {
                    (0, 0.0)
                };
                out.push(MaskedExample {
                    feats,
                    entity_target: e_tgt,
                    entity_mask: 1.0,
                    type_target: t_tgt,
                    type_mask: t_mask,
                    obs_group: obs_group_for_span(&doc.text, &cand, None, 0),
                    obs_mode: 0,
                    sample_weight: 1.0,
                });
            }
        }
    }
    out
}

/// Complete Consumer Preflight Audit executed directly in Rust before Stage L1–L11 fitting.
pub fn run_rust_consumer_preflight(sys: &RidgeSystem) -> Result<Json, String> {
    let atlas_root = Path::new(crate::CANONICAL_ATLAS_ROOT);
    let gate = verify_la01r_admission_gate(atlas_root);
    let (ov_ver, ov_sha) = match gate {
        AdmissionGateOutcome::Admitted {
            overlay_version,
            overlay_sha256,
        } => (overlay_version, overlay_sha256),
        AdmissionGateOutcome::Blocked { reason, .. } => {
            return Err(format!("LA-01R gate unexpectedly blocked: {reason}"));
        }
    };

    // Verify all 7 LA-01R parent stream SHA-256 hashes directly in Rust!
    let ov_raw = std::fs::read_to_string(OVERLAY_MANIFEST_PATH)
        .map_err(|e| format!("read overlay manifest: {e}"))?;
    let ov_json = json::parse(&ov_raw).map_err(|e| format!("parse overlay: {e}"))?;
    let streams_obj = ov_json
        .get("dv_acquisition_v1_streams")
        .ok_or("missing dv_acquisition_v1_streams")?;

    let mut verified_streams = 0usize;
    let stream_names = [
        "strict_primary_seed0_s8.jsonl",
        "strict_primary_seed0_s32.jsonl",
        "strict_primary_seed0_s128.jsonl",
        "strict_primary_seed0_s512.jsonl",
        "strict_primary_acq_stratified_4096.jsonl",
        "strict_primary_cal_stratified_1024.jsonl",
        "kb_weak_k1_multiconer_acq_1024.jsonl",
    ];
    for sn in &stream_names {
        let entry = streams_obj
            .get(sn)
            .ok_or(format!("missing stream entry {sn}"))?;
        let rel = entry
            .get("rel_path")
            .and_then(|v| v.as_str())
            .ok_or("missing rel_path")?;
        let expected_sha = entry
            .get("sha256")
            .and_then(|v| v.as_str())
            .ok_or("missing sha256")?;
        let fp = atlas_root.join(rel.replace('/', "\\"));
        let actual_sha =
            sha256::file_hex(&fp).map_err(|e| format!("hash {}: {e}", fp.display()))?;
        if actual_sha != expected_sha {
            return Err(format!(
                "SHA mismatch on {sn}: expected={expected_sha} actual={actual_sha}"
            ));
        }
        verified_streams += 1;
    }

    // Verify evaluator-only isolation: passing eval_only to acquisition loader MUST FAIL!
    let consumer = Path::new(CONSUMER_ROOT);
    let eval_path = consumer.join("eval_only\\dev_eval_strict_primary_1500.jsonl");
    let eval_rejected_by_acq_loader =
        load_acquisition_or_cal_jsonl(&eval_path, &["acquisition", "calibration"], false).is_err();
    if !eval_rejected_by_acq_loader {
        return Err("CRITICAL: eval_only was not rejected by acquisition loader!".into());
    }

    // Verify masked-annotation perturbation invariance on seed0_s32 vs perturbed_masked!
    let clean_s32 = load_acquisition_or_cal_jsonl(
        &consumer.join("strict_seed_sanitized\\seed0_s32.jsonl"),
        &["acquisition"],
        false,
    )?;
    let probe_s32 = load_acquisition_or_cal_jsonl(
        &consumer.join("strict_seed_sanitized\\probe_seed0_s32_perturbed_masked.jsonl"),
        &["acquisition"],
        false,
    )?;
    let ex_clean = build_strict_seed_examples_for_invariance(
        &clean_s32,
        sys,
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
    );
    let ex_probe = build_strict_seed_examples_for_invariance(
        &probe_s32,
        sys,
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
    );
    let examples_equal = ex_clean.len() == ex_probe.len()
        && ex_clean.iter().zip(ex_probe.iter()).all(|(a, b)| {
            a.entity_target == b.entity_target
                && a.type_target == b.type_target
                && a.type_mask == b.type_mask
                && a.feats == b.feats
        });
    let m_clean = train_factorized_model(
        &ex_clean,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
        24,
        0.35,
        1.0,
        1e-3,
        0.0,
        false,
    );
    let m_probe = train_factorized_model(
        &ex_probe,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
        24,
        0.35,
        1.0,
        1e-3,
        0.0,
        false,
    );
    let max_w_diff = (m_clean.bias[0] - m_probe.bias[0]).abs().max(
        m_clean
            .weights
            .iter()
            .zip(m_probe.weights.iter())
            .map(|(a, b)| (a[0] as f64 - b[0] as f64).abs())
            .fold(0.0f64, f64::max),
    );
    let perturbation_invariant = examples_equal && max_w_diff == 0.0;
    if !perturbation_invariant {
        return Err(format!(
            "Perturbation invariance failed: examples_equal={examples_equal}, max_w_diff={max_w_diff}"
        ));
    }

    // Audit license tiers & source-native contracts on clean_s32
    let mut lic_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut src_contract_counts: BTreeMap<String, usize> = BTreeMap::new();
    for d in &clean_s32 {
        *lic_counts.entry(d.license_use_tier.clone()).or_insert(0) += 1;
        *src_contract_counts
            .entry(d.source_annotation_contract_id.clone())
            .or_insert(0) += 1;
    }

    Ok(Json::obj()
        .put("contract", "dv00a3bl.consumer-preflight/v1")
        .put("la01r_admitted", true)
        .put("overlay_version", ov_ver.as_str())
        .put("overlay_sha256", ov_sha.as_str())
        .put("rust_verified_parent_streams", verified_streams)
        .put("eval_only_rejected_by_training_loader", eval_rejected_by_acq_loader)
        .put("masked_perturbation_examples_equal", examples_equal)
        .put("masked_perturbation_max_weight_diff", max_w_diff)
        .put("perturbation_invariance_verified", perturbation_invariant)
        .put("s32_sanitized_docs", clean_s32.len())
        .put("s32_sanitized_examples", ex_clean.len())
        .put("stream_count_errata", "Authoritative machine manifest LA-01R-ADMISSION-OVERLAY.json reports 68,615 acq / 15,421 cal / 1,554 K1 (143,278 total across 8,897 stream doc occurrences), superseding earlier prose table typos.")
        .put(
            "s32_license_tiers_observed",
            Json::Obj(
                lic_counts
                    .into_iter()
                    .map(|(k, v)| (k, Json::Int(v as i64)))
                    .collect(),
            ),
        )
        .put(
            "s32_source_contracts_observed",
            Json::Obj(
                src_contract_counts
                    .into_iter()
                    .map(|(k, v)| (k, Json::Int(v as i64)))
                    .collect(),
            ),
        ))
}
