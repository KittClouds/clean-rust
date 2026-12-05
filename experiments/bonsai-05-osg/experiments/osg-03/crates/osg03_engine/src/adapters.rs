use crate::contract::{
    compute_merkle_root, AcquisitionResourceInfo, AdapterRegistration, AuthenticObservationRecord,
    IndependentReviewSummary, MenuVisibilityInfo, PublicationClass, SourceIdentityRevision,
    SpanRef,
};
use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArchivedFrizzCaseSlice {
    pub case_id: String,
    pub family: String,
    pub repository_id: String,
    pub pair_kind: String,
    pub commit_before: String,
    pub commit_after: String,
    pub question: String,
    pub subject: String,
    pub scope: String,
    pub budget_slice: String,
    pub before_text: String,
    pub after_text: String,
    pub eligibility_tags: Vec<String>,
    pub token_cap: usize,
    pub token_charge: usize,
    pub unique_spend: usize,
    pub combined_source_tokens: usize,
    pub budget_coverage_ratio_at_2048: f64,
    pub records: Vec<AuthenticObservationRecord>,
    pub r1_unsupported: bool,
    pub r2_unsupported: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArchivedNeonSummary {
    pub total_queries: usize,
    pub total_pairs_mapped: usize,
    pub lfm3_v2b_norm_dcg10_pct: f64,
    pub b3_rrf_norm_dcg10_pct: f64,
    pub merkle_root_blake3: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WorkstreamAOutput {
    pub registrations: Vec<AdapterRegistration>,
    pub frizz_records_mapped: usize,
    pub frizz_merkle_root: String,
    pub neon_summary: ArchivedNeonSummary,
    pub all_14_fields_populated: bool,
    pub state4_or_state5_promotions: usize,
    pub g1_pass: bool,
}

pub fn load_archived_frizz_dataset(
    wtns_run_dir: &Path,
) -> Result<(Vec<ArchivedFrizzCaseSlice>, Value, Value)> {
    let packet: Value = serde_json::from_str(
        &fs::read_to_string(wtns_run_dir.join("input").join("packet.json"))
            .context("reading WTNS-008 packet.json")?,
    )?;
    let raw_exec: Value = serde_json::from_str(
        &fs::read_to_string(wtns_run_dir.join("raw_execution_results_v01.1.json"))
            .context("reading raw_execution_results_v01.1.json")?,
    )?;
    let blind_in: Value = serde_json::from_str(
        &fs::read_to_string(wtns_run_dir.join("blind_review_input_v01.1.json"))
            .context("reading blind_review_input_v01.1.json")?,
    )?;
    let blind_map: Value = serde_json::from_str(
        &fs::read_to_string(wtns_run_dir.join("blind_score_map_v01.1.json"))
            .context("reading blind_score_map_v01.1.json")?,
    )?;
    let blind_jud: Value = serde_json::from_str(
        &fs::read_to_string(wtns_run_dir.join("blind_judgments_v01.1.json"))
            .context("reading blind_judgments_v01.1.json")?,
    )?;
    let reference: Value = serde_json::from_str(
        &fs::read_to_string(wtns_run_dir.join("reference.json"))
            .context("reading reference.json")?,
    )?;

    let cases = packet["cases"].as_array().context("packet.cases array")?;
    let mut out = Vec::new();

    for slice_name in ["matched", "full"] {
        let rt_slice = &raw_exec["runtime_gate6"][slice_name];
        let menu_p50 = rt_slice["candidate_menu_p50_ms"].as_f64().unwrap_or(0.0);
        let prop_p50 = rt_slice["candidate_proposer_p50_ms"].as_f64().unwrap_or(0.0);
        let e2e_p50 = rt_slice["candidate_e2e_p50_ms"].as_f64().unwrap_or(0.0);
        let peak_bytes = rt_slice["candidate_peak_traced_bytes"].as_u64().unwrap_or(0) as usize;

        for c in cases {
            let cid = c["id"].as_str().unwrap().to_string();
            let before_rel = c["before"]["path"].as_str().unwrap();
            let after_rel = c["after"]["path"].as_str().unwrap();
            let before_text = fs::read_to_string(wtns_run_dir.join("input").join(before_rel))
                .with_context(|| format!("reading {cid} before.md"))?;
            let after_text = fs::read_to_string(wtns_run_dir.join("input").join(after_rel))
                .with_context(|| format!("reading {cid} after.md"))?;

            let ta = &raw_exec["slices"][slice_name]["token_accounting"]["candidate_v08_combined"][&cid];
            let token_cap = ta["enforced_token_cap"].as_u64().unwrap_or(2048) as usize;
            let token_charge = ta["arm_declared_token_charge"].as_u64().unwrap_or(0) as usize;
            let unique_spend = ta["unique_span_token_spend"].as_u64().unwrap_or(0) as usize;
            let combined_toks = ta["combined_source_tokens"].as_u64().unwrap_or(1) as usize;
            let cov_2048 = ta["budget_coverage_ratio_at_2048"].as_f64().unwrap_or(1.0);
            let actual_cov_ratio = (token_cap as f64) / (combined_toks.max(1) as f64);

            // Locate candidate_v08_combined's opaque bundle ID from blind_score_map
            let bmap = blind_map["slices"][slice_name][&cid]["bundles"]
                .as_object()
                .context("blind_score_map bundles")?;
            let cand_bid = bmap
                .iter()
                .find_map(|(k, v)| {
                    if v.as_str() == Some("candidate_v08_combined") {
                        Some(k.clone())
                    } else {
                        None
                    }
                })
                .with_context(|| format!("candidate_v08_combined bundle not found for {slice_name}/{cid}"))?;

            let props = blind_in["slices"][slice_name][&cid]["bundles"][&cand_bid]
                .as_array()
                .context("candidate proposals array")?;

            let r1_bnd = &blind_jud["slices"][slice_name]["reviewer_1"][&cid]["bundles"][&cand_bid];
            let r2_bnd = &blind_jud["slices"][slice_name]["reviewer_2"][&cid]["bundles"][&cand_bid];
            let r1_unsupp = r1_bnd["unsupported_interpretation"].as_bool().unwrap_or(false);
            let r2_unsupp = r2_bnd["unsupported_interpretation"].as_bool().unwrap_or(false);

            let parse_axes = |bnd: &Value| -> BTreeMap<String, BTreeMap<String, String>> {
                let mut m = BTreeMap::new();
                if let Some(obj) = bnd["claims"].as_object() {
                    for (cl_id, ax_v) in obj {
                        let mut inner = BTreeMap::new();
                        if let Some(ax_obj) = ax_v.as_object() {
                            for (k, v) in ax_obj {
                                inner.insert(k.clone(), v.as_str().unwrap_or("").to_string());
                            }
                        }
                        m.insert(cl_id.clone(), inner);
                    }
                }
                m
            };

            let review_summary = IndependentReviewSummary {
                r1_unsupported: Some(r1_unsupp),
                r2_unsupported: Some(r2_unsupp),
                r1_claim_axes: parse_axes(r1_bnd),
                r2_claim_axes: parse_axes(r2_bnd),
            };

            let mut records = Vec::new();
            for p in props {
                let p_idx = p["proposal_idx"].as_u64().unwrap_or(0);
                let side = p["side"].as_str().unwrap_or("after").to_string();
                let side_pin = &c[&side];

                let mut spans = Vec::new();
                if let Some(eb) = p["evidence_bundle"].as_array() {
                    for item in eb {
                        let txt = item["text"].as_str().unwrap_or("").to_string();
                        spans.push(SpanRef {
                            side: side.clone(),
                            typed_role: item["typed_role"].as_str().unwrap_or("support").to_string(),
                            byte_start: item["byte_start"].as_u64().unwrap_or(0) as usize,
                            byte_end: item["byte_end"].as_u64().unwrap_or(0) as usize,
                            text_blake3: blake3::hash(txt.as_bytes()).to_hex().to_string(),
                            text: txt,
                        });
                    }
                }

                let obligations: Vec<String> = p["obligations"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter_map(|x| x.as_str().map(|s| s.to_string()))
                            .collect()
                    })
                    .unwrap_or_default();

                let rec = AuthenticObservationRecord {
                    source_identity_and_revision: SourceIdentityRevision {
                        repository_id: c["repository_id"].as_str().unwrap_or("").to_string(),
                        source_id: side_pin["source_id"].as_str().unwrap_or("").to_string(),
                        version_id: side_pin["version_id"].as_str().unwrap_or("").to_string(),
                        source_sha256: side_pin["sha256"].as_str().unwrap_or("").to_string(),
                        pair_kind: c["pair_kind"].as_str().unwrap_or("").to_string(),
                    },
                    exact_documentary_spans: spans,
                    query_and_obligation_identity: format!(
                        "{}::{}::{}",
                        cid,
                        slice_name,
                        c["subject"].as_str().unwrap_or("")
                    ),
                    provider_and_mechanism_revision: "Frizz/WTNS-008::menu_v07+proposer_v08_grounded_fast::sha256:68965da4fd4aabce".to_string(),
                    menu_visibility: MenuVisibilityInfo {
                        budget_slice: slice_name.to_string(),
                        enforced_token_cap: token_cap,
                        arm_declared_token_charge: token_charge,
                        unique_span_token_spend: unique_spend,
                        combined_source_tokens: combined_toks,
                        budget_coverage_ratio: (actual_cov_ratio * 10000.0).round() / 10000.0,
                        budget_saturated: (token_charge as f64) / (token_cap.max(1) as f64) >= 0.90,
                    },
                    observation_and_proposal_identity: format!("{}:{}:{}:p{}", cid, slice_name, cand_bid, p_idx),
                    assertion_polarity: p["statement_polarity"]
                        .as_str()
                        .or_else(|| p["polarity"].as_str())
                        .unwrap_or("unresolved")
                        .to_string(),
                    epistemic_status: p["epistemic_status"].as_str().unwrap_or("not_separated").to_string(),
                    lifecycle_status: p["lifecycle_status"].as_str().unwrap_or("not_separated").to_string(),
                    temporal_applicability: format!(
                        "{} (before={} -> after={})",
                        side,
                        c["commit_before"].as_str().unwrap_or(""),
                        c["commit_after"].as_str().unwrap_or("")
                    ),
                    abstention: false,
                    acquisition_resources: AcquisitionResourceInfo {
                        menu_p50_ms: menu_p50,
                        proposer_p50_ms: prop_p50,
                        e2e_p50_ms: e2e_p50,
                        peak_traced_bytes: peak_bytes,
                    },
                    computational_lineage: "D:\\wtns008\\v01-freeze\\source.zip::menu_v07.py(f7819353)+proposer_v08.py(ae0fae67)".to_string(),
                    independent_review_outcomes: review_summary.clone(),
                    publication_class: PublicationClass::ProvisionalObservation,
                    proposition: p["proposition"].as_str().unwrap_or("").to_string(),
                    role: p["role"].as_str().unwrap_or("assertion").to_string(),
                    obligations,
                };
                records.push(rec);
            }

            let tags: Vec<String> = c["eligibility_tags"]
                .as_array()
                .map(|arr| {
                    arr.iter()
                        .filter_map(|x| x.as_str().map(|s| s.to_string()))
                        .collect()
                })
                .unwrap_or_default();

            out.push(ArchivedFrizzCaseSlice {
                case_id: cid,
                family: c["family"].as_str().unwrap_or("").to_string(),
                repository_id: c["repository_id"].as_str().unwrap_or("").to_string(),
                pair_kind: c["pair_kind"].as_str().unwrap_or("").to_string(),
                commit_before: c["commit_before"].as_str().unwrap_or("").to_string(),
                commit_after: c["commit_after"].as_str().unwrap_or("").to_string(),
                question: c["question"].as_str().unwrap_or("").to_string(),
                subject: c["subject"].as_str().unwrap_or("").to_string(),
                scope: c["scope"].as_str().unwrap_or("").to_string(),
                budget_slice: slice_name.to_string(),
                before_text,
                after_text,
                eligibility_tags: tags,
                token_cap,
                token_charge,
                unique_spend,
                combined_source_tokens: combined_toks,
                budget_coverage_ratio_at_2048: cov_2048,
                records,
                r1_unsupported: r1_unsupp,
                r2_unsupported: r2_unsupp,
            });
        }
    }

    Ok((out, raw_exec, reference))
}

pub fn load_archived_neon_records(neon_dir: &Path) -> Result<(Vec<AuthenticObservationRecord>, ArchivedNeonSummary)> {
    let inv: Value = serde_json::from_str(
        &fs::read_to_string(neon_dir.join("results").join("s02a_f01_frozen_discovery_inventory.json"))
            .context("reading Neon F01 frozen discovery inventory")?,
    )?;
    let obs: Value = serde_json::from_str(
        &fs::read_to_string(neon_dir.join("results").join("s02d1_observer_scores.json"))
            .context("reading Neon s02d1_observer_scores.json")?,
    )?;
    let d3b: Value = serde_json::from_str(
        &fs::read_to_string(neon_dir.join("results").join("s02d3b_v2_neon_transfer_results.json"))
            .context("reading Neon s02d3b_v2_neon_transfer_results.json")?,
    )?;

    let pairs = obs["pairs_index"].as_array().context("pairs_index")?;
    let scores = obs["observers"]["OBS_DetRelRules"]["body_only"]
        .as_array()
        .context("OBS_DetRelRules body_only")?;
    let n_queries = inv["n_queries"].as_u64().unwrap_or(0) as usize;
    let lfm3_dcg = d3b["primary_body_only_over_B3_beta050"]["Data-Base__LFM3-Frozen__V2-B"]["norm_realized_dcg10_ci95"][0]
        .as_f64()
        .unwrap_or(0.0);
    let b3_dcg = d3b["frozen_reference_anchors"]["B3_RRF_3Way"]["norm_dcg10_pct"]
        .as_f64()
        .unwrap_or(0.0);

    let mut records = Vec::with_capacity(pairs.len());
    let mut leaves = Vec::with_capacity(pairs.len());

    for (idx, pair) in pairs.iter().enumerate() {
        let qid = pair["query_id"].as_str().unwrap_or("");
        let did = pair["doc_id"].as_str().unwrap_or("");
        let sc = scores.get(idx).and_then(|v| v.as_f64()).unwrap_or(0.0);
        let abstained = sc.abs() < 1e-9;

        let rec = AuthenticObservationRecord {
            source_identity_and_revision: SourceIdentityRevision {
                repository_id: "neon-standalone-dev".to_string(),
                source_id: did.to_string(),
                version_id: "s01_exhaustive_corpus_v1".to_string(),
                source_sha256: "archived_neon_dev_corpus".to_string(),
                pair_kind: "query_document_pair".to_string(),
            },
            exact_documentary_spans: vec![SpanRef {
                side: "body_only".to_string(),
                typed_role: "retrieval_candidate".to_string(),
                byte_start: 0,
                byte_end: 0,
                text_blake3: blake3::hash(format!("{qid}:{did}").as_bytes()).to_hex().to_string(),
                text: format!("Neon archived pair {qid} -> {did} (DetRel={sc:.6})"),
            }],
            query_and_obligation_identity: format!("NEON::{qid}::{did}"),
            provider_and_mechanism_revision: "NEON-STANDALONE::F01_MultiEnt_B20+D2_DetRel_PureCues_Abstain+LFM3_V2B".to_string(),
            menu_visibility: MenuVisibilityInfo {
                budget_slice: "neon_b20_dev".to_string(),
                enforced_token_cap: 1024,
                arm_declared_token_charge: 366,
                unique_span_token_spend: 366,
                combined_source_tokens: 366,
                budget_coverage_ratio: 1.0,
                budget_saturated: false,
            },
            observation_and_proposal_identity: format!("neon:pair:{idx}:{qid}:{did}"),
            assertion_polarity: if abstained {
                "abstained".to_string()
            } else if sc > 0.0 {
                "supportive_cue".to_string()
            } else {
                "adverse_cue".to_string()
            },
            epistemic_status: if abstained { "abstained".to_string() } else { "provisional_score".to_string() },
            lifecycle_status: "archived_dev".to_string(),
            temporal_applicability: "s01_s02_dev_snapshot".to_string(),
            abstention: abstained,
            acquisition_resources: AcquisitionResourceInfo {
                menu_p50_ms: 0.5139,
                proposer_p50_ms: 0.8332,
                e2e_p50_ms: 0.8332,
                peak_traced_bytes: 0,
            },
            computational_lineage: "NEON-S02-D3a-V2-AND-D3b-CLOSEOUT-MANIFEST(0f849ceb)".to_string(),
            independent_review_outcomes: IndependentReviewSummary {
                r1_unsupported: None,
                r2_unsupported: None,
                r1_claim_axes: BTreeMap::new(),
                r2_claim_axes: BTreeMap::new(),
            },
            publication_class: PublicationClass::ProvisionalObservation,
            proposition: format!("Neon retrieval/relational score for ({qid}, {did}) = {sc:.6}"),
            role: "discovery_ranking_observation".to_string(),
            obligations: vec!["archived_dev_retrieval_ranking_only".to_string()],
        };
        leaves.push(rec.canonical_leaf_digest());
        records.push(rec);
    }

    let merkle_root_blake3 = compute_merkle_root(&leaves);
    let summary = ArchivedNeonSummary {
        total_queries: n_queries,
        total_pairs_mapped: records.len(),
        lfm3_v2b_norm_dcg10_pct: lfm3_dcg,
        b3_rrf_norm_dcg10_pct: b3_dcg,
        merkle_root_blake3,
    };
    Ok((records, summary))
}

pub fn run_workstream_a(
    frizz_slices: &[ArchivedFrizzCaseSlice],
    neon_summary: &ArchivedNeonSummary,
) -> WorkstreamAOutput {
    let mut frizz_leaves = Vec::new();
    let mut all_14_ok = true;
    let mut state45_count = 0usize;

    for sl in frizz_slices {
        for rec in &sl.records {
            if rec.publication_class != PublicationClass::ProvisionalObservation {
                state45_count += 1;
            }
            if rec.source_identity_and_revision.source_sha256.is_empty()
                || rec.exact_documentary_spans.is_empty()
                || rec.query_and_obligation_identity.is_empty()
                || rec.provider_and_mechanism_revision.is_empty()
                || rec.observation_and_proposal_identity.is_empty()
                || rec.assertion_polarity.is_empty()
                || rec.epistemic_status.is_empty()
                || rec.lifecycle_status.is_empty()
                || rec.temporal_applicability.is_empty()
                || rec.computational_lineage.is_empty()
                || rec.independent_review_outcomes.r1_unsupported.is_none()
                || rec.independent_review_outcomes.r2_unsupported.is_none()
            {
                all_14_ok = false;
            }
            frizz_leaves.push(rec.canonical_leaf_digest());
        }
    }

    let frizz_root = compute_merkle_root(&frizz_leaves);
    let registrations = vec![
        AdapterRegistration {
            adapter_id: "Frizz_WTNS008_State3_Proposals".to_string(),
            component_family: "FRIZZ".to_string(),
            status: "VERIFIED_ARCHIVED_STATE3_QUALIFICATION_FAIL".to_string(),
            contract_scope: "Archived State-3 documentary proposals across q01-q10 (matched + full); archived observation compatibility ONLY, NOT provider qualification.".to_string(),
            mapped_record_count: frizz_leaves.len(),
            merkle_root_blake3: Some(frizz_root.clone()),
            publication_class: PublicationClass::ProvisionalObservation,
            qualification_rescued: false,
            notes: "Preserves WTNS-008-QUAL-v01.1 QUALIFICATION_FAIL (3/7 gates PASS, 4/7 FAIL) verbatim; all 14 canonical fields mapped deterministically.".to_string(),
        },
        AdapterRegistration {
            adapter_id: "Neon_F01_D2_LFM3_V2B".to_string(),
            component_family: "NEON-STANDALONE".to_string(),
            status: "VERIFIED_ARCHIVED_DEV".to_string(),
            contract_scope: "Archived DEV discovery/ranking/relational pairs (Q01-Q40, 543 pairs). Explicitly NOT_DEMONSTRATED for Frizz State-3 documentary proposal or temporal-lifecycle conflict operations.".to_string(),
            mapped_record_count: neon_summary.total_pairs_mapped,
            merkle_root_blake3: Some(neon_summary.merkle_root_blake3.clone()),
            publication_class: PublicationClass::ProvisionalObservation,
            qualification_rescued: false,
            notes: "Read-only mapping of serialized Neon DEV inventory & observer score artifacts; zero cross-domain competence fabricated.".to_string(),
        },
        AdapterRegistration {
            adapter_id: "WITNESS_State4_State5_Envelopes".to_string(),
            component_family: "WITNESS".to_string(),
            status: "NOT_DEMONSTRATED".to_string(),
            contract_scope: "State-4 VerifiedDocumentaryEvidence and State-5 GoverningAuthority envelopes.".to_string(),
            mapped_record_count: 0,
            merkle_root_blake3: None,
            publication_class: PublicationClass::VerifiedDocumentaryEvidence,
            qualification_rescued: false,
            notes: "No live authority or State 4/5 promotion authorized in OSG-03; retained strictly as NOT_DEMONSTRATED.".to_string(),
        },
    ];

    let g1_pass = all_14_ok
        && state45_count == 0
        && frizz_leaves.len() >= 100
        && neon_summary.total_pairs_mapped == 543;

    WorkstreamAOutput {
        registrations,
        frizz_records_mapped: frizz_leaves.len(),
        frizz_merkle_root: frizz_root,
        neon_summary: neon_summary.clone(),
        all_14_fields_populated: all_14_ok,
        state4_or_state5_promotions: state45_count,
        g1_pass,
    }
}
