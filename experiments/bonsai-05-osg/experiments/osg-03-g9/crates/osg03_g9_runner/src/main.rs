use anyhow::{bail, Context, Result};
use osg03_g9_engine::contract::{
    AcquisitionResourceInfo, AuthenticObservationRecord, IndependentReviewSummary,
    MenuVisibilityInfo, PublicDocumentaryCaseSlice, PublicationClass, SourceIdentityRevision,
    SpanRef,
};
use osg03_g9_engine::ladder::execute_all_frozen_g9_arms;
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};

/// Load ALREADY-OPENED archived WTNS-008 q01-q10 DEV corpus STRICTLY for pre-seal dev calibration.
fn load_opened_dev_wtns008(wtns_run_dir: &Path) -> Result<Vec<PublicDocumentaryCaseSlice>> {
    let packet: Value = serde_json::from_str(&fs::read_to_string(
        wtns_run_dir.join("input").join("packet.json"),
    )?)?;
    let raw_exec: Value = serde_json::from_str(&fs::read_to_string(
        wtns_run_dir.join("raw_execution_results_v01.1.json"),
    )?)?;
    let blind_in: Value = serde_json::from_str(&fs::read_to_string(
        wtns_run_dir.join("blind_review_input_v01.1.json"),
    )?)?;
    let blind_map: Value = serde_json::from_str(&fs::read_to_string(
        wtns_run_dir.join("blind_score_map_v01.1.json"),
    )?)?;

    let cases = packet["cases"].as_array().context("packet.cases")?;
    let mut out = Vec::new();

    for slice_name in ["matched", "full"] {
        let rt_slice = &raw_exec["runtime_gate6"][slice_name];
        let menu_p50 = rt_slice["candidate_menu_p50_ms"].as_f64().unwrap_or(0.0);
        let prop_p50 = rt_slice["candidate_proposer_p50_ms"].as_f64().unwrap_or(0.0);
        let e2e_p50 = rt_slice["candidate_e2e_p50_ms"].as_f64().unwrap_or(0.0);
        let peak_bytes = rt_slice["candidate_peak_traced_bytes"].as_u64().unwrap_or(0) as usize;

        for c in cases {
            let cid = c["id"].as_str().unwrap().to_string();
            let before_text = fs::read_to_string(
                wtns_run_dir.join("input").join(c["before"]["path"].as_str().unwrap()),
            )?;
            let after_text = fs::read_to_string(
                wtns_run_dir.join("input").join(c["after"]["path"].as_str().unwrap()),
            )?;

            let ta = &raw_exec["slices"][slice_name]["token_accounting"]["candidate_v08_combined"][&cid];
            let token_cap = ta["enforced_token_cap"].as_u64().unwrap_or(2048) as usize;
            let token_charge = ta["arm_declared_token_charge"].as_u64().unwrap_or(0) as usize;
            let unique_spend = ta["unique_span_token_spend"].as_u64().unwrap_or(0) as usize;
            let combined_toks = ta["combined_source_tokens"].as_u64().unwrap_or(1) as usize;
            let cov_ratio = (token_cap as f64) / (combined_toks.max(1) as f64);

            let bmap = blind_map["slices"][slice_name][&cid]["bundles"]
                .as_object()
                .context("bundles")?;
            let cand_bid = bmap
                .iter()
                .find_map(|(k, v)| {
                    if v.as_str() == Some("candidate_v08_combined") {
                        Some(k.clone())
                    } else {
                        None
                    }
                })
                .context("candidate bundle")?;

            let props = blind_in["slices"][slice_name][&cid]["bundles"][&cand_bid]
                .as_array()
                .context("props")?;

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
                records.push(AuthenticObservationRecord {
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
                    provider_and_mechanism_revision: "Frizz/WTNS-008::menu_v07+proposer_v08::sha256:68965da4fd4aabce".to_string(),
                    menu_visibility: MenuVisibilityInfo {
                        budget_slice: slice_name.to_string(),
                        enforced_token_cap: token_cap,
                        arm_declared_token_charge: token_charge,
                        unique_span_token_spend: unique_spend,
                        combined_source_tokens: combined_toks,
                        budget_coverage_ratio: (cov_ratio * 10000.0).round() / 10000.0,
                        budget_saturated: (token_charge as f64) / (token_cap.max(1) as f64) >= 0.90,
                    },
                    observation_and_proposal_identity: format!("{}:{}:{}:p{}", cid, slice_name, cand_bid, p_idx),
                    assertion_polarity: p["statement_polarity"].as_str().unwrap_or("unresolved").to_string(),
                    epistemic_status: p["epistemic_status"].as_str().unwrap_or("not_separated").to_string(),
                    lifecycle_status: p["lifecycle_status"].as_str().unwrap_or("not_separated").to_string(),
                    temporal_applicability: side.clone(),
                    abstention: false,
                    acquisition_resources: AcquisitionResourceInfo {
                        menu_p50_ms: menu_p50,
                        proposer_p50_ms: prop_p50,
                        e2e_p50_ms: e2e_p50,
                        peak_traced_bytes: peak_bytes,
                    },
                    computational_lineage: "D:\\wtns008\\v01-freeze\\source.zip::menu_v07.py+proposer_v08.py".to_string(),
                    independent_review_outcomes: IndependentReviewSummary {
                        r1_unsupported: None,
                        r2_unsupported: None,
                        r1_claim_axes: BTreeMap::new(),
                        r2_claim_axes: BTreeMap::new(),
                    },
                    publication_class: PublicationClass::ProvisionalObservation,
                    proposition: p["proposition"].as_str().unwrap_or("").to_string(),
                    role: p["role"].as_str().unwrap_or("assertion").to_string(),
                    obligations: Vec::new(),
                });
            }

            out.push(PublicDocumentaryCaseSlice::new(
                cid.clone(),
                cid,
                c["repository_id"].as_str().unwrap_or("").to_string(),
                c["pair_kind"].as_str().unwrap_or("").to_string(),
                c["commit_before"].as_str().unwrap_or("").to_string(),
                c["commit_after"].as_str().unwrap_or("").to_string(),
                c["question"].as_str().unwrap_or("").to_string(),
                c["subject"].as_str().unwrap_or("").to_string(),
                c["scope"].as_str().unwrap_or("").to_string(),
                slice_name.to_string(),
                before_text,
                after_text,
                token_cap,
                token_charge,
                unique_spend,
                combined_toks,
                true,
                records,
            ));
        }
    }

    Ok(out)
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().collect();
    let mode = args
        .windows(2)
        .find_map(|w| if w[0] == "--mode" { Some(w[1].as_str()) } else { None })
        .unwrap_or("dev-calibration");

    match mode {
        "dev-calibration" => {
            let repo = PathBuf::from(r"c:\code land\clean-rust");
            let wtns_dir = repo
                .join("experiments")
                .join("ff-wtns-00")
                .join("wtns008-qualification")
                .join("v01.1")
                .join("run-v01.1");
            let out_path = repo
                .join("experiments")
                .join("bonsai-05-osg")
                .join("experiments")
                .join("osg-03-g9")
                .join("dev_calibration")
                .join("OSG-03-G9-DEV-CALIBRATION-RECEIPT-v1.1.json");
            fs::create_dir_all(out_path.parent().unwrap())?;

            let slices = load_opened_dev_wtns008(&wtns_dir)?;
            let run1 = execute_all_frozen_g9_arms("DEV_CALIBRATION_ONLY_OPENED_Q01_Q10_v1.1", &slices);
            let run2 = execute_all_frozen_g9_arms("DEV_CALIBRATION_ONLY_OPENED_Q01_Q10_v1.1", &slices);
            if run1.semantic_run_digest_blake3 != run2.semantic_run_digest_blake3 {
                bail!("Deterministic semantic replay failed during dev calibration!");
            }

            let mut summary_arms = BTreeMap::new();
            for (aid, bnd) in &run1.arms {
                let conf_m = bnd.case_executions.iter().filter(|e| e.budget_slice == "matched" && e.temporal_conflict_flagged).count();
                let conf_f = bnd.case_executions.iter().filter(|e| e.budget_slice == "full" && e.temporal_conflict_flagged).count();
                let q04_m_sec = bnd.case_executions.iter().find(|e| e.case_id == "q04" && e.budget_slice == "matched").map(|e| e.secondary_spans_acquired.len()).unwrap_or(0);
                summary_arms.insert(aid.clone(), json!({
                    "role": bnd.arm_role,
                    "conflicts_flagged_matched": conf_m,
                    "conflicts_flagged_full": conf_f,
                    "q04_matched_sec_acquired": q04_m_sec,
                    "aggregated_resources": bnd.aggregated_resources,
                    "merkle_root_blake3": bnd.merkle_root_blake3,
                }));
            }

            let receipt = json!({
                "schema": "bonsai05.osg03.g9.dev_calibration_receipt.v1.1",
                "mode": "DEV_CALIBRATION_ONLY (OPENED q01-q10; ZERO FRESH SOURCES TOUCHED)",
                "deterministic_semantic_replay_identical": true,
                "run1_semantic_digest_blake3": run1.semantic_run_digest_blake3,
                "run2_semantic_digest_blake3": run2.semantic_run_digest_blake3,
                "flat_vs_graph_parity": format!("{}/{}", run1.flat_vs_graph_parity_matches, run1.flat_vs_graph_parity_total),
                "arms_executed": run1.arms.len(),
                "summary_by_arm": summary_arms,
                "full_execution_output": run1,
            });
            fs::write(&out_path, serde_json::to_string_pretty(&receipt)?)?;
            println!("{}", serde_json::to_string_pretty(&receipt["summary_by_arm"])?);
            println!("DEV_CALIBRATION_SEMANTIC_DIGEST_v1.1: {}", receipt["run1_semantic_digest_blake3"]);
        }
        "execute-fresh" => {
            let packet_arg = args
                .windows(2)
                .find_map(|w| if w[0] == "--public-packet" { Some(w[1].clone()) } else { None })
                .context("--public-packet <path> is required in execute-fresh mode")?;
            let out_arg = args
                .windows(2)
                .find_map(|w| if w[0] == "--output" { Some(w[1].clone()) } else { None })
                .context("--output <path> is required in execute-fresh mode")?;
            let raw = fs::read_to_string(&packet_arg).context("reading public packet JSON")?;
            let slices: Vec<PublicDocumentaryCaseSlice> =
                serde_json::from_str(&raw).context("parsing PublicDocumentaryCaseSlice array")?;
            let run1 = execute_all_frozen_g9_arms("FRESH_G9_QUALIFICATION_EXECUTION_v1.1", &slices);
            let run2 = execute_all_frozen_g9_arms("FRESH_G9_QUALIFICATION_EXECUTION_v1.1", &slices);
            if run1.semantic_run_digest_blake3 != run2.semantic_run_digest_blake3 {
                bail!("Deterministic semantic replay mismatch on fresh execution!");
            }
            fs::write(&out_arg, serde_json::to_string_pretty(&run1)?)?;
            println!("FRESH_EXECUTION_SEMANTIC_DIGEST: {}", run1.semantic_run_digest_blake3);
        }
        other => bail!("Unsupported --mode '{other}'. Expected 'dev-calibration' or 'execute-fresh'."),
    }

    Ok(())
}
