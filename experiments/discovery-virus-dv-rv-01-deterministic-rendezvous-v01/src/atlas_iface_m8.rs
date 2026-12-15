//! Stage M8: Read-Only Linguistic Atlas Acquisition Adapter (`dv-acquisition-v1`) & Fail-Closed Validator.
//!
//! Strictly decoupled from unfinished Drive D: Atlas files: operates exclusively on versioned
//! manifest JSON records (`contract_version = "dv-acquisition-v1"`), enforces UTF-8 source
//! coordinate bounds, SHA-256 content hashes, approved partitions (`acquisition` / `calibration`
//! only), provenance metadata isolation, and produces masked `MaskedExample`s cleanly for `M2`.

use std::collections::HashSet;

use crate::candidates::{CandidateOrigin, CandidateSpan};
use crate::corpus_synth::EntityClass;
use crate::features::{DocContext, LaneMask};
use crate::features_m4::{ExtFeatureConfig, LocalCandidateIndex};
use crate::frontier_and_eval::RidgeSystem;
use crate::json::{self, Json};
use crate::kernel_m2::MaskedExample;
use crate::learners_m1::{extract_masked_features, obs_group_for_span};
use crate::sha256;
use crate::stage_a::token_bounds_for_mention;
use crate::token::{tokenize_with_policy, SentencePolicy};

pub const ATLAS_CONTRACT_VERSION: &str = "dv-acquisition-v1";
pub const ALLOWED_PARTITIONS: [&str; 2] = ["acquisition", "calibration"];
pub const KNOWN_CONTRACTS: [&str; 2] = ["fewnerd-sup-v1", "gum-litbank-nested-v1"];
pub const KNOWN_ONTOLOGY_VERSIONS: [&str; 1] = ["dv-ont-k4-v1"];

#[derive(Clone, Debug)]
pub struct AtlasObservation {
    pub observation_id: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub native_label: String,
    pub mapped_type: Option<String>,
    pub entity_target: Option<bool>,
    pub entity_supervision_available: bool,
    pub type_supervision_available: bool,
    pub annotation_authority: String,
    pub coverage_status: String,
}

#[derive(Clone, Debug)]
pub struct AtlasDocumentRecord {
    pub contract_version: String,
    pub document_id: String,
    pub document_content_sha256: String,
    pub text: String,
    pub coordinate_origin: String,
    pub annotation_contract_id: String,
    pub ontology_mapping_version: String,
    pub partition: String,
    pub root_id: String,
    pub observations: Vec<AtlasObservation>,
}

fn parse_mapped_type(s: &str) -> Option<EntityClass> {
    match s.to_ascii_uppercase().as_str() {
        "PERSON" => Some(EntityClass::Person),
        "ORG" | "ORGANIZATION" => Some(EntityClass::Org),
        "PLACE" | "LOC" | "LOCATION" | "GPE" => Some(EntityClass::Place),
        "NAMED_ARTIFACT" | "ARTIFACT" | "PRODUCT" => Some(EntityClass::NamedArtifact),
        _ => None,
    }
}

/// Fail-closed parser & validator for `dv-acquisition-v1` JSON records.
pub fn validate_and_parse_record(
    raw_json: &str,
    seen_doc_ids: &mut HashSet<String>,
) -> Result<AtlasDocumentRecord, String> {
    let val = json::parse(raw_json).map_err(|e| format!("json_parse_error: {e}"))?;
    let cv = val
        .get("contract_version")
        .and_then(|v| v.as_str())
        .ok_or("missing contract_version")?;
    if cv != ATLAS_CONTRACT_VERSION {
        return Err(format!("unsupported_contract_version: {cv}"));
    }
    let doc_id = val
        .get("document_id")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or("missing document_id")?;
    if !seen_doc_ids.insert(doc_id.to_string()) {
        return Err(format!("duplicate_document_id: {doc_id}"));
    }
    let text = val
        .get("text")
        .and_then(|v| v.as_str())
        .ok_or("missing text")?;
    let claimed_sha = val
        .get("document_content_sha256")
        .and_then(|v| v.as_str())
        .ok_or("missing document_content_sha256")?;
    let actual_sha = sha256::hex(&sha256::digest(text.as_bytes()));
    if claimed_sha != actual_sha {
        return Err(format!(
            "content_sha256_mismatch: claimed={claimed_sha} actual={actual_sha}"
        ));
    }
    let coord_origin = val
        .get("coordinate_origin")
        .and_then(|v| v.as_str())
        .ok_or("missing coordinate_origin")?;
    if !matches!(coord_origin, "original" | "reconstructed") {
        return Err(format!("invalid_coordinate_origin: {coord_origin}"));
    }
    let contract_id = val
        .get("annotation_contract_id")
        .and_then(|v| v.as_str())
        .ok_or("missing annotation_contract_id")?;
    if !KNOWN_CONTRACTS.contains(&contract_id) {
        return Err(format!("unrecognized_annotation_contract: {contract_id}"));
    }
    let ont_ver = val
        .get("ontology_mapping_version")
        .and_then(|v| v.as_str())
        .ok_or("missing ontology_mapping_version")?;
    if !KNOWN_ONTOLOGY_VERSIONS.contains(&ont_ver) {
        return Err(format!("unrecognized_ontology_mapping_version: {ont_ver}"));
    }
    let partition = val
        .get("partition")
        .and_then(|v| v.as_str())
        .ok_or("missing partition")?;
    if !ALLOWED_PARTITIONS.contains(&partition) {
        return Err(format!("forbidden_partition: {partition}"));
    }
    let root_id = val
        .get("root_id")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or("missing provenance root_id")?;
    let obs_arr = val
        .get("observations")
        .and_then(|v| v.as_arr())
        .ok_or("missing observations array")?;

    let mut observations = Vec::with_capacity(obs_arr.len());
    for (i, item) in obs_arr.iter().enumerate() {
        let oid = item
            .get("observation_id")
            .and_then(|v| v.as_str())
            .ok_or(format!("missing observation_id at {i}"))?;
        let sb = item
            .get("start_byte")
            .and_then(|v| v.as_u64())
            .ok_or(format!("missing start_byte at {i}"))? as usize;
        let eb = item
            .get("end_byte")
            .and_then(|v| v.as_u64())
            .ok_or(format!("missing end_byte at {i}"))? as usize;
        if sb >= eb || eb > text.len() || !text.is_char_boundary(sb) || !text.is_char_boundary(eb) {
            return Err(format!("invalid_utf8_byte_interval: [{sb}, {eb}) at {oid}"));
        }
        let auth = item
            .get("annotation_authority")
            .and_then(|v| v.as_str())
            .ok_or(format!("missing annotation_authority at {oid}"))?;
        if matches!(
            auth,
            "model_generated" | "synthetic_llm" | "unverified_pseudo"
        ) {
            return Err(format!("prohibited_supervision_authority: {auth} at {oid}"));
        }
        let native_label = item
            .get("native_label")
            .and_then(|v| v.as_str())
            .ok_or(format!("missing native_label at {oid}"))?;
        let mapped_type = item
            .get("mapped_type")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());
        let entity_target = item.get("entity_target").and_then(|v| match v {
            Json::Bool(b) => Some(*b),
            _ => None,
        });
        let e_avail = item
            .get("entity_supervision_available")
            .and_then(|v| match v {
                Json::Bool(b) => Some(*b),
                _ => None,
            })
            .ok_or(format!("missing entity_supervision_available at {oid}"))?;
        let t_avail = item
            .get("type_supervision_available")
            .and_then(|v| match v {
                Json::Bool(b) => Some(*b),
                _ => None,
            })
            .ok_or(format!("missing type_supervision_available at {oid}"))?;

        if t_avail && !e_avail {
            return Err(format!(
                "inconsistent_supervision_mask: type without entity at {oid}"
            ));
        }
        if t_avail && mapped_type.as_deref().and_then(parse_mapped_type).is_none() {
            return Err(format!(
                "type_supervision_true_with_invalid_mapped_type at {oid}"
            ));
        }
        let cov = item
            .get("coverage_status")
            .and_then(|v| v.as_str())
            .unwrap_or("annotated_complete");

        observations.push(AtlasObservation {
            observation_id: oid.to_string(),
            start_byte: sb as u32,
            end_byte: eb as u32,
            native_label: native_label.to_string(),
            mapped_type,
            entity_target,
            entity_supervision_available: e_avail,
            type_supervision_available: t_avail,
            annotation_authority: auth.to_string(),
            coverage_status: cov.to_string(),
        });
    }

    Ok(AtlasDocumentRecord {
        contract_version: cv.to_string(),
        document_id: doc_id.to_string(),
        document_content_sha256: claimed_sha.to_string(),
        text: text.to_string(),
        coordinate_origin: coord_origin.to_string(),
        annotation_contract_id: contract_id.to_string(),
        ontology_mapping_version: ont_ver.to_string(),
        partition: partition.to_string(),
        root_id: root_id.to_string(),
        observations,
    })
}

/// Convert a validated read-only `AtlasDocumentRecord` directly into masked training examples
/// (ignoring provenance metadata as features cleanly!).
pub fn record_to_masked_examples(
    rec: &AtlasDocumentRecord,
    sys: &RidgeSystem,
    lane_mask: LaneMask,
    ext_cfg: ExtFeatureConfig,
) -> Vec<MaskedExample> {
    let mut v = sys.proposer.vocab.fork();
    let (toks, sents) =
        tokenize_with_policy(&rec.text, &mut v, SentencePolicy::UnicodeClosingQuotes);
    let ctx = DocContext::build(
        &rec.text,
        &toks,
        &sents,
        sys.proposer.vocab.base_len(),
        &sys.idf,
        &sys.proposer.vocab,
    );
    let p6_b02 = sys.p6_thresholds[1].1;
    let raw = sys.propose_p6_raw(
        &rec.text,
        &toks,
        SentencePolicy::UnicodeClosingQuotes,
        -4.0,
        true,
        true,
        true,
    );
    let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
    let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
    let lidx = LocalCandidateIndex::build(&spans);

    let mut examples = Vec::new();
    for obs in &rec.observations {
        if let Some((ts, te)) = token_bounds_for_mention(&toks, obs.start_byte, obs.end_byte) {
            let matched = spans
                .iter()
                .position(|s| s.start_byte == obs.start_byte && s.end_byte == obs.end_byte);
            let cand = CandidateSpan {
                start_byte: obs.start_byte,
                end_byte: obs.end_byte,
                tok_start: ts as u32,
                tok_end: te as u32,
                sentence_id: toks[ts].sentence_id,
                origin: CandidateOrigin::GoldOracle,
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
            let e_mask = if obs.entity_supervision_available && obs.entity_target.is_some() {
                1.0
            } else {
                0.0
            };
            let t_cls = obs.mapped_type.as_deref().and_then(parse_mapped_type);
            let (t_tgt, t_mask) = if e_tgt && obs.type_supervision_available {
                if let Some(c) = t_cls {
                    (c.index().min(3), 1.0)
                } else {
                    (0, 0.0)
                }
            } else {
                (0, 0.0)
            };
            examples.push(MaskedExample {
                feats,
                entity_target: e_tgt,
                entity_mask: e_mask,
                type_target: t_tgt,
                type_mask: t_mask,
                obs_group: obs_group_for_span(
                    &rec.text,
                    &cand,
                    if ci < spans.len() { Some(&lidx) } else { None },
                    ci,
                ),
                obs_mode: 0,
                sample_weight: 1.0,
            });
        }
    }
    examples
}

#[allow(clippy::too_many_arguments)]
fn build_fixture_json(
    cv: &str,
    doc_id: &str,
    text: &str,
    sha_override: Option<&str>,
    coord_origin: &str,
    contract_id: &str,
    ont_ver: &str,
    partition: &str,
    root_id: &str,
    obs: Vec<Json>,
) -> String {
    let sha = sha_override
        .map(|s| s.to_string())
        .unwrap_or_else(|| sha256::hex(&sha256::digest(text.as_bytes())));
    let mut obj = Json::obj()
        .put("contract_version", cv)
        .put("document_id", doc_id)
        .put("document_content_sha256", sha.as_str())
        .put("text", text)
        .put("coordinate_origin", coord_origin)
        .put("annotation_contract_id", contract_id)
        .put("ontology_mapping_version", ont_ver)
        .put("partition", partition);
    if !root_id.is_empty() {
        obj = obj.put("root_id", root_id);
    }
    obj.put("observations", Json::Arr(obs))
        .put("boundary_relations", Json::Arr(Vec::new()))
        .pretty()
}

#[allow(clippy::too_many_arguments)]
fn mk_obs(
    oid: &str,
    sb: usize,
    eb: usize,
    native_lbl: &str,
    mapped: Option<&str>,
    e_tgt: Option<bool>,
    e_avail: bool,
    t_avail: bool,
    auth: &str,
    cov: &str,
) -> Json {
    let mut o = Json::obj()
        .put("observation_id", oid)
        .put("start_byte", sb)
        .put("end_byte", eb)
        .put("native_label", native_lbl);
    o = match mapped {
        Some(m) => o.put("mapped_type", m),
        None => o.put("mapped_type", Json::Null),
    };
    o = match e_tgt {
        Some(b) => o.put("entity_target", b),
        None => o.put("entity_target", Json::Null),
    };
    o.put("entity_supervision_available", e_avail)
        .put("type_supervision_available", t_avail)
        .put("annotation_authority", auth)
        .put("coverage_status", cov)
}

pub fn run_stage_m8_adapter_fixtures(sys: &RidgeSystem) -> (Json, Json, Vec<MaskedExample>) {
    // 6 Positive synthetic interface fixtures + 6 Fail-closed negative fixtures = 12 total!
    let t_uni = "Consul \u{201C}S\u{00F8}r\u{00E9}n Hald\u{201D} visited West Harbor.";
    let uni_sb = t_uni.find("S\u{00F8}r\u{00E9}n Hald").unwrap();
    let uni_eb = uni_sb + "S\u{00F8}r\u{00E9}n Hald".len();

    let t_nest = "Petitioners met North Veka Board yesterday.";
    let out_sb = t_nest.find("North Veka Board").unwrap();
    let out_eb = out_sb + "North Veka Board".len();
    let in_sb = t_nest.find("Veka").unwrap();
    let in_eb = in_sb + "Veka".len();

    let t_common = "Caretaker carried the lantern inside.";
    let com_sb = t_common.find("lantern").unwrap();
    let com_eb = com_sb + "lantern".len();

    let t_ooo = "Engineers activated Sarn-Protocol yesterday.";
    let ooo_sb = t_ooo.find("Sarn-Protocol").unwrap();
    let ooo_eb = ooo_sb + "Sarn-Protocol".len();

    let t_missing = "Courier Koru Marb arrived at sunrise.";
    let mis_sb = t_missing.find("Koru Marb").unwrap();
    let mis_eb = mis_sb + "Koru Marb".len();

    let t_cal = "Organization Durn Foundry signed the treaty.";
    let cal_sb = t_cal.find("Durn Foundry").unwrap();
    let cal_eb = cal_sb + "Durn Foundry".len();

    let cases: Vec<(&str, bool, String)> = vec![
        (
            "FIX01_pos_unicode_offsets",
            true,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_01_uni",
                t_uni,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_01",
                vec![mk_obs(
                    "o1",
                    uni_sb,
                    uni_eb,
                    "person-other",
                    Some("PERSON"),
                    Some(true),
                    true,
                    true,
                    "human_adjudicated",
                    "annotated_complete",
                )],
            ),
        ),
        (
            "FIX02_pos_nested_entities",
            true,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_02_nest",
                t_nest,
                None,
                "original",
                "gum-litbank-nested-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_02",
                vec![
                    mk_obs(
                        "o2_out",
                        out_sb,
                        out_eb,
                        "ORG",
                        Some("ORG"),
                        Some(true),
                        true,
                        true,
                        "human_adjudicated",
                        "annotated_complete",
                    ),
                    mk_obs(
                        "o2_in",
                        in_sb,
                        in_eb,
                        "PLACE",
                        Some("PLACE"),
                        Some(true),
                        true,
                        true,
                        "human_adjudicated",
                        "annotated_complete",
                    ),
                ],
            ),
        ),
        (
            "FIX03_pos_explicit_common_nonentity",
            true,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_03_ne",
                t_common,
                None,
                "reconstructed",
                "gum-litbank-nested-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_03",
                vec![mk_obs(
                    "o3",
                    com_sb,
                    com_eb,
                    "NON_ENTITY_COMMON",
                    None,
                    Some(false),
                    true,
                    false,
                    "human_adjudicated",
                    "explicit_negative",
                )],
            ),
        ),
        (
            "FIX04_pos_unsupported_ontology_entity_only",
            true,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_04_ooo",
                t_ooo,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_04",
                vec![mk_obs(
                    "o4",
                    ooo_sb,
                    ooo_eb,
                    "EVENT_PROTOCOL",
                    None,
                    Some(true),
                    true,
                    false,
                    "human_adjudicated",
                    "out_of_ontology",
                )],
            ),
        ),
        (
            "FIX05_pos_missing_annotation_masked",
            true,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_05_mask",
                t_missing,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_05",
                vec![mk_obs(
                    "o5",
                    mis_sb,
                    mis_eb,
                    "UNANNOTATED",
                    None,
                    None,
                    false,
                    false,
                    "human_adjudicated",
                    "missing_annotation",
                )],
            ),
        ),
        (
            "FIX06_pos_calibration_partition",
            true,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_06_cal",
                t_cal,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "calibration",
                "root_fix_06",
                vec![mk_obs(
                    "o6",
                    cal_sb,
                    cal_eb,
                    "organization-company",
                    Some("ORG"),
                    Some(true),
                    true,
                    true,
                    "human_adjudicated",
                    "annotated_complete",
                )],
            ),
        ),
        // Negatives (MUST FAIL CLOSED!)
        (
            "FIX07_neg_forbidden_eval_partition",
            false,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_07_eval",
                t_cal,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "eval",
                "root_fix_07",
                vec![],
            ),
        ),
        (
            "FIX08_neg_invalid_utf8_split",
            false,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_08_utf8",
                t_uni,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_08",
                vec![mk_obs(
                    "o8",
                    uni_sb + 2,
                    uni_eb,
                    "PER",
                    Some("PERSON"),
                    Some(true),
                    true,
                    true,
                    "human_adjudicated",
                    "annotated_complete",
                )],
            ),
        ),
        (
            "FIX09_neg_unsupported_contract_version",
            false,
            build_fixture_json(
                "dv-acquisition-v99",
                "fix_09_cv",
                t_cal,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_09",
                vec![],
            ),
        ),
        (
            "FIX10_neg_missing_provenance_root",
            false,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_10_root",
                t_cal,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "",
                vec![],
            ),
        ),
        (
            "FIX11_neg_prohibited_model_generated_supervision",
            false,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_11_llm",
                t_cal,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_11",
                vec![mk_obs(
                    "o11",
                    cal_sb,
                    cal_eb,
                    "ORG",
                    Some("ORG"),
                    Some(true),
                    true,
                    true,
                    "model_generated",
                    "annotated_complete",
                )],
            ),
        ),
        (
            "FIX12_neg_duplicate_document_id",
            false,
            build_fixture_json(
                ATLAS_CONTRACT_VERSION,
                "fix_01_uni",
                t_uni,
                None,
                "original",
                "fewnerd-sup-v1",
                "dv-ont-k4-v1",
                "acquisition",
                "root_fix_12",
                vec![],
            ),
        ),
    ];

    let mut seen_ids = HashSet::new();
    let mut fixture_manifest_rows = Vec::new();
    let mut receipt_rows = Vec::new();
    let mut collected_examples = Vec::new();
    let mut all_matched_expectation = true;

    for (name, expect_accept, raw) in &cases {
        let res = validate_and_parse_record(raw, &mut seen_ids);
        let accepted = res.is_ok();
        let expectation_met = accepted == *expect_accept;
        if !expectation_met {
            all_matched_expectation = false;
        }
        let detail = match &res {
            Ok(rec) => {
                let ex = record_to_masked_examples(
                    rec,
                    sys,
                    LaneMask::ALL,
                    ExtFeatureConfig::GENERALIZED_FULL,
                );
                let ex_cnt = ex.len();
                collected_examples.extend(ex);
                format!(
                    "accepted=true, observations={}, masked_examples={ex_cnt}",
                    rec.observations.len()
                )
            }
            Err(err) => format!("rejected_fail_closed: {err}"),
        };
        fixture_manifest_rows.push(
            Json::obj()
                .put("fixture_id", *name)
                .put("expected_accept", *expect_accept)
                .put(
                    "sha256",
                    sha256::hex(&sha256::digest(raw.as_bytes())).as_str(),
                ),
        );
        receipt_rows.push(
            Json::obj()
                .put("fixture_id", *name)
                .put("expected_accept", *expect_accept)
                .put("actual_accept", accepted)
                .put("pass", expectation_met)
                .put("detail", detail.as_str()),
        );
    }

    let manifest_json = Json::obj()
        .put("contract", "dv00a3bm.atlas-fixture-manifest/v1")
        .put("adapter_contract_version", ATLAS_CONTRACT_VERSION)
        .put("fixtures", Json::Arr(fixture_manifest_rows));
    let receipt_json = Json::obj()
        .put("contract", "dv00a3bm.atlas-adapter-validation/v1")
        .put("all_12_fixtures_pass", all_matched_expectation)
        .put("positive_examples_ingested", collected_examples.len())
        .put("results", Json::Arr(receipt_rows));

    (manifest_json, receipt_json, collected_examples)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::corpus_synth::{generate_population, SeedBudget};
    use crate::frontier_and_eval::RidgeSystem;

    #[test]
    fn atlas_adapter_enforces_fail_closed_positive_and_negative_fixtures() {
        let dev = generate_population(101);
        let sys = RidgeSystem::build(&dev, SeedBudget::S32);
        let (_, receipt, examples) = run_stage_m8_adapter_fixtures(&sys);
        assert!(receipt
            .get("all_12_fixtures_pass")
            .and_then(|v| match v {
                Json::Bool(b) => Some(*b),
                _ => None,
            })
            .unwrap_or(false));
        assert!(examples.len() >= 5);
    }
}
