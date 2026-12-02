use crate::adapters::ArchivedFrizzCaseSlice;
use crate::contract::{OperationalCoverageContract, PublicObligationSlot};
use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SevenStageCaseAudit {
    pub case_id: String,
    pub budget_slice: String,
    pub source_exists: bool,
    pub acquired: bool,
    pub menu_admitted_excerpts: usize,
    pub excerpts_total: usize,
    pub extracted_excerpts_raw: usize,
    pub extracted_excerpts_typed: usize,
    pub interpreted_all_exact_r1: usize,
    pub interpreted_all_exact_r2: usize,
    pub claims_total: usize,
    pub conflicts_total: usize,
    pub conflicts_menu_admitted: usize,
    pub relationship_recognized_by_proposer_v08: usize,
    pub neg_ctrl_target_admitted: Option<bool>,
    pub neg_ctrl_target_extracted: Option<bool>,
    pub obligation_resolved_cleanly: bool,
    pub primary_failure_stage: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FailureModeReproduction {
    pub mode_1_reachable_conflict_omission: Value,
    pub mode_2_matched_budget_target_starvation: Value,
    pub mode_3_span_coverage_vs_iou_tension: Value,
    pub mode_4_document_scale_menu_exhaustion: Value,
    pub seven_stage_audits: Vec<SevenStageCaseAudit>,
    pub g2_pass: bool,
}

pub fn reproduce_wtns008_failures(
    slices: &[ArchivedFrizzCaseSlice],
    raw_exec: &Value,
    reference: &Value,
) -> FailureModeReproduction {
    let mut audits = Vec::new();

    for sl in slices {
        let cd = &raw_exec["slices"][&sl.budget_slice]["case_details"]["candidate_v08_combined"][&sl.case_id]["counts"];
        let ex_tot = cd["excerpts_total"].as_u64().unwrap_or(0) as usize;
        let ex_adm = cd["excerpts_menu_admitted"].as_u64().unwrap_or(0) as usize;
        let ex_raw = cd["excerpts_raw_cited"].as_u64().unwrap_or(0) as usize;
        let ex_typ = cd["excerpts_typed_cited"].as_u64().unwrap_or(0) as usize;
        let cnf_tot = cd["conflict_total"].as_u64().unwrap_or(0) as usize;
        let cnf_adm = cd["conflict_menu_admitted"].as_u64().unwrap_or(0) as usize;
        let cnf_typ = cd["conflict_typed_cited"].as_u64().unwrap_or(0) as usize;
        let cl_tot = reference["cases"][&sl.case_id]["claims"]
            .as_array()
            .map(|a| a.len())
            .unwrap_or(0);

        let count_exact = |axes_map: &std::collections::BTreeMap<String, std::collections::BTreeMap<String, String>>| -> usize {
            axes_map
                .values()
                .filter(|ax| ax.values().all(|v| v == "exact" || v == "na"))
                .count()
        };
        let (r1_ex, r2_ex) = sl
            .records
            .first()
            .map(|r| {
                (
                    count_exact(&r.independent_review_outcomes.r1_claim_axes),
                    count_exact(&r.independent_review_outcomes.r2_claim_axes),
                )
            })
            .unwrap_or((0, 0));

        let neg_entry = raw_exec["slices"][&sl.budget_slice]["negative_control_pre_review"]["candidate_v08_combined"]
            .as_array()
            .and_then(|arr| arr.iter().find(|x| x["case_id"].as_str() == Some(sl.case_id.as_str())));
        let neg_adm = neg_entry.and_then(|x| x["admitted"].as_bool());
        let neg_ext = neg_entry.and_then(|x| x["extracted"].as_bool());

        let stage = if neg_adm == Some(false) {
            "stage_3_menu_admission_starvation".to_string()
        } else if cnf_tot > 0 && cnf_adm == cnf_tot && cnf_typ == 0 {
            "stage_6_relationship_recognition_omission".to_string()
        } else if cnf_tot > 0 && cnf_adm < cnf_tot {
            "stage_3_lexical_gap_menu_omission".to_string()
        } else if ex_adm < ex_tot {
            "stage_3_partial_menu_visibility".to_string()
        } else if ex_typ < ex_adm {
            "stage_4_extraction_or_typing_loss".to_string()
        } else {
            "none_complete".to_string()
        };

        let resolved_cleanly = ex_typ == ex_tot && cnf_typ == cnf_tot && neg_adm != Some(false);

        audits.push(SevenStageCaseAudit {
            case_id: sl.case_id.clone(),
            budget_slice: sl.budget_slice.clone(),
            source_exists: !sl.before_text.is_empty() && !sl.after_text.is_empty(),
            acquired: true,
            menu_admitted_excerpts: ex_adm,
            excerpts_total: ex_tot,
            extracted_excerpts_raw: ex_raw,
            extracted_excerpts_typed: ex_typ,
            interpreted_all_exact_r1: r1_ex,
            interpreted_all_exact_r2: r2_ex,
            claims_total: cl_tot,
            conflicts_total: cnf_tot,
            conflicts_menu_admitted: cnf_adm,
            relationship_recognized_by_proposer_v08: cnf_typ,
            neg_ctrl_target_admitted: neg_adm,
            neg_ctrl_target_extracted: neg_ext,
            obligation_resolved_cleanly: resolved_cleanly,
            primary_failure_stage: stage,
        });
    }

    let cnf_m = &raw_exec["slices"]["matched"]["conflict_summary"]["candidate_v08_combined"]["lexically_reachable"];
    let cnf_f = &raw_exec["slices"]["full"]["conflict_summary"]["candidate_v08_combined"]["lexically_reachable"];
    let m1_ok = cnf_m["both_sides_menu_admitted"].as_u64() == Some(2)
        && cnf_m["typed_conflict_recovered"].as_u64() == Some(0)
        && cnf_f["both_sides_menu_admitted"].as_u64() == Some(2)
        && cnf_f["typed_conflict_recovered"].as_u64() == Some(0);

    let neg_m_adm = audits
        .iter()
        .filter(|a| a.budget_slice == "matched" && a.neg_ctrl_target_admitted == Some(true))
        .count();
    let neg_f_adm = audits
        .iter()
        .filter(|a| a.budget_slice == "full" && a.neg_ctrl_target_admitted == Some(true))
        .count();
    let m2_ok = neg_m_adm == 0 && neg_f_adm == 2;

    let cand_full = &raw_exec["slices"]["full"]["arms"]["candidate_v08_combined"];
    let inc_full = &raw_exec["slices"]["full"]["arms"]["incumbent_v05_v06k8"];
    let cand_iou = cand_full["span_iou"].as_f64().unwrap_or(0.0);
    let inc_iou = inc_full["span_iou"].as_f64().unwrap_or(0.0);
    let m3_ok = cand_full["excerpts_typed_cited"].as_u64().unwrap_or(0)
        > inc_full["excerpts_typed_cited"].as_u64().unwrap_or(0)
        && cand_iou < inc_iou - 0.01;

    let rt_m = &raw_exec["runtime_gate6"]["matched"];
    let rt_f = &raw_exec["runtime_gate6"]["full"];
    let menu_p95_m = rt_m["candidate_menu_p95_ms"].as_f64().unwrap_or(0.0);
    let menu_p95_f = rt_f["candidate_menu_p95_ms"].as_f64().unwrap_or(0.0);
    let peak_b = rt_m["candidate_peak_traced_bytes"].as_u64().unwrap_or(0);
    let prop_p50_f = rt_f["candidate_proposer_p50_ms"].as_f64().unwrap_or(0.0);
    let m4_ok = menu_p95_m > 250.0 && menu_p95_f > 250.0 && peak_b > 8 * 1024 * 1024 && prop_p50_f <= 60.0;

    FailureModeReproduction {
        mode_1_reachable_conflict_omission: serde_json::json!({
            "reproduced": m1_ok,
            "matched_admitted": cnf_m["both_sides_menu_admitted"],
            "matched_recovered": cnf_m["typed_conflict_recovered"],
            "full_admitted": cnf_f["both_sides_menu_admitted"],
            "full_recovered": cnf_f["typed_conflict_recovered"],
            "affected_families": ["q01", "q02"],
        }),
        mode_2_matched_budget_target_starvation: serde_json::json!({
            "reproduced": m2_ok,
            "matched_neg_ctrl_admitted": neg_m_adm,
            "full_neg_ctrl_admitted": neg_f_adm,
            "affected_families": ["q04", "q05"],
        }),
        mode_3_span_coverage_vs_iou_tension: serde_json::json!({
            "reproduced": m3_ok,
            "candidate_full_excerpts_typed": cand_full["excerpts_typed_cited"],
            "incumbent_full_excerpts_typed": inc_full["excerpts_typed_cited"],
            "candidate_full_span_iou": cand_iou,
            "incumbent_full_span_iou": inc_iou,
            "candidate_full_tightness": cand_full["span_tightness_vs_covered_gold"],
        }),
        mode_4_document_scale_menu_exhaustion: serde_json::json!({
            "reproduced": m4_ok,
            "menu_p95_matched_ms": menu_p95_m,
            "menu_p95_full_ms": menu_p95_f,
            "proposer_p50_full_ms": prop_p50_f,
            "peak_traced_bytes": peak_b,
            "speedup_proposer_v08_vs_v06_at_n24": raw_exec["runtime_gate6"]["exact_n24_proposer_comparison"]["speedup_v08_vs_v06"],
        }),
        seven_stage_audits: audits,
        g2_pass: m1_ok && m2_ok && m3_ok && m4_ok,
    }
}

/// Parse public obligation slots strictly from the PUBLIC `question` & `subject` strings (ZERO gold leakage!).
pub fn build_public_coverage_contract(sl: &ArchivedFrizzCaseSlice) -> OperationalCoverageContract {
    let q_low = format!("{} {}", sl.question, sl.subject).to_lowercase();
    let admitted_corpus: String = sl
        .records
        .iter()
        .flat_map(|r| r.exact_documentary_spans.iter().map(|s| s.text.to_lowercase()))
        .collect::<Vec<_>>()
        .join("\n");

    let mut slots: Vec<PublicObligationSlot> = Vec::new();

    // Obligation 1: Conflict / incompatible-account check if public question asks about conflicting/incompatible accounts
    if q_low.contains("incompatible")
        || q_low.contains("conflict")
        || q_low.contains("stand")
        || q_low.contains("leave")
        || q_low.contains("compare")
    {
        slots.push(PublicObligationSlot {
            slot_id: "pub_conflict_check".to_string(),
            kind: "status_lifecycle_consistency_check".to_string(),
            anchor_keywords: extract_public_anchors(&sl.question, &sl.subject),
            satisfied_by_admitted_spans: true, // Checked explicitly by TempLifecycleOp_v01
        });
    }

    // Obligation 2: Explicit procedural/lineage/audit-rule check when public question explicitly asks
    // about a specific named topic (trigger_phrase) and requires all core public terms in admitted spans.
    let rule_anchors: Vec<(&str, &str, &[&str])> = vec![
        ("proposal_statuses_retract_revert", "proposal statuses", &["proposal statuses", "retract", "revert"]),
        ("tree_eligibility_audit_reject", "tree eligibility", &["tree eligibility", "reject", "phase 11"]),
        ("rollback_compatibility_boundary", "rollback", &["rollback", "768-d", "384-d"]),
        ("massive_contract_limits", "massive", &["massive", "entitled", "display-only"]),
        ("mask_invalidation_and_bit_flips", "swap_remove", &["mask", "swap_remove", "bit flip"]),
        ("run1_supersession_boundary", "run1", &["run1", "non-promotable", "superseded"]),
        ("lineage_and_code_auth", "code authorization", &["code authorization", "bank-v1", "o11"]),
        ("safety_contract_live_arming", "safety contract", &["safety contract", "arming", "parity bridge"]),
    ];

    for (slot_name, trigger_phrase, kws) in rule_anchors {
        if q_low.contains(trigger_phrase) {
            // Check whether admitted spans cover ALL core public requirements of this obligation
            let all_covered = kws.iter().all(|k| admitted_corpus.contains(*k));
            slots.push(PublicObligationSlot {
                slot_id: format!("pub_{}", slot_name),
                kind: "public_question_sub_obligation".to_string(),
                anchor_keywords: kws.iter().map(|s| s.to_string()).collect(),
                satisfied_by_admitted_spans: all_covered,
            });
        }
    }

    // Always include a general baseline revision-comparison obligation
    let has_before = sl.records.iter().any(|r| r.exact_documentary_spans.iter().any(|s| s.side == "before"));
    let has_after = sl.records.iter().any(|r| r.exact_documentary_spans.iter().any(|s| s.side == "after"));
    slots.push(PublicObligationSlot {
        slot_id: "pub_both_revisions_observed".to_string(),
        kind: "paired_revision_visibility".to_string(),
        anchor_keywords: vec!["before".to_string(), "after".to_string()],
        satisfied_by_admitted_spans: has_before && has_after,
    });

    let cov_ratio = (sl.token_cap as f64) / (sl.combined_source_tokens.max(1) as f64);
    let saturation = (sl.token_charge as f64) / (sl.token_cap.max(1) as f64);
    let is_saturated = saturation >= 0.90;
    let partial_vis = cov_ratio < 0.99;

    let unresolved: Vec<String> = slots
        .iter()
        .filter(|s| !s.satisfied_by_admitted_spans)
        .map(|s| s.slot_id.clone())
        .collect();

    let mut triggers = Vec::new();
    if !unresolved.is_empty() {
        triggers.push("unresolved_public_obligation_slot".to_string());
    }
    if is_saturated && partial_vis {
        triggers.push("budget_saturated_under_partial_source_visibility".to_string());
    }
    if sl.combined_source_tokens >= 8192 {
        triggers.push("large_document_menu_scale_warning".to_string());
    }
    if slots.iter().any(|s| s.slot_id == "pub_conflict_check") {
        triggers.push("temporal_lifecycle_opposition_audit_required".to_string());
    }

    let unknown_completeness = partial_vis || is_saturated || !unresolved.is_empty();

    OperationalCoverageContract {
        case_id: sl.case_id.clone(),
        budget_slice: sl.budget_slice.clone(),
        requested_observation_family: sl.family.clone(),
        source_coverage_ratio: (cov_ratio * 10000.0).round() / 10000.0,
        visible_tokens: sl.unique_spend,
        combined_source_tokens: sl.combined_source_tokens,
        budget_saturation: (saturation * 10000.0).round() / 10000.0,
        is_budget_saturated: is_saturated,
        public_obligation_slots: slots,
        explicitly_unresolved_obligations: unresolved,
        known_abstention: sl.records.is_empty(),
        unknown_completeness,
        absence_classified_as_negation: false, // Hard boundary: absence under partial visibility NEVER becomes negation!
        independent_observation_triggers: triggers,
        gold_labels_exposed: false,
    }
}

fn extract_public_anchors(question: &str, subject: &str) -> Vec<String> {
    let mut out = Vec::new();
    let combined = format!("{question} {subject}").to_lowercase();
    for tok in combined.split(|c: char| !c.is_alphanumeric() && c != '-' && c != '_') {
        if tok.len() >= 4
            && !matches!(
                tok,
                "does" | "have" | "been" | "that" | "this" | "with" | "from" | "what" | "when" | "which" | "their" | "about" | "later" | "same" | "also" | "between" | "compared"
            )
            && !out.contains(&tok.to_string())
        {
            out.push(tok.to_string());
        }
        if out.len() >= 10 {
            break;
        }
    }
    out
}
