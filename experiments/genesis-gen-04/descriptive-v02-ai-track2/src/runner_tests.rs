use super::*;
use crate::estimands_v01 as frozen_estimands;
use crate::pack_eval::{AtlasQuery, PassageRecord, SpanWitness};
use crate::track2::{
    AiAdjudication, AiAnnotation, CandidateLabel, PoolingContract, Span, Track2Judgment,
    Track2PoolMember,
};
use sha2::{Digest, Sha256};

fn packet(packet_id: String, axis: &str, novelty: &str, query_count: usize) -> AtlasPacket {
    let passages = vec![PassageRecord {
        id: 1,
        title: "alpha decision".into(),
        text: "alpha decision".into(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }];
    let queries = (0..query_count)
        .map(|i| AtlasQuery {
            query_id: format!("{packet_id}-q{i}"),
            axis: axis.into(),
            cell_id: format!("{axis}_cell"),
            novelty_tier: novelty.into(),
            family_id: format!("fam-{i}"),
            seed: i as u64,
            intended_property: "EXACT".into(),
            pair_group_id: None,
            pair_contrast_type: None,
            sub_type: None,
            text: "alpha decision".into(),
            outcome_insufficient: false,
            incomplete_gold: false,
            is_matched_collision_case: false,
            is_zero_overlap_control: false,
            expected_status: None,
            sentinel_role: None,
            witness_alternatives: vec![vec![SpanWitness {
                passage_id: 1,
                start_byte: 0,
                end_byte: 5,
                requires_attachment: false,
            }]],
            semantic_foils: vec![],
        })
        .collect();
    AtlasPacket {
        schema: "genesis_gen.atlas_packet/v1".into(),
        packet_id,
        exposure_status: "SYNTHETIC".into(),
        depths: vec![24, 32],
        primary_depth: 24,
        item_budget: 24,
        byte_budget: 32_768,
        token_budget: Some(1_500),
        multi_field: false,
        passages,
        queries,
    }
}

fn ai_annotation(label: CandidateLabel, raw: &str) -> AiAnnotation {
    AiAnnotation {
        status: "LABELED".into(),
        label: Some(label),
        confidence: Some(0.9),
        uncertainty: String::new(),
        raw_response: raw.to_string(),
        raw_response_sha256: raw_sha256(raw),
    }
}

fn ai_adjudication(outcome: &str, label: Option<CandidateLabel>, raw: &str) -> AiAdjudication {
    AiAdjudication {
        outcome: outcome.to_string(),
        label,
        confidence: Some(0.5),
        uncertainty: "synthetic ambiguity".into(),
        raw_response: raw.to_string(),
        raw_response_sha256: raw_sha256(raw),
    }
}

fn raw_sha256(raw: &str) -> String {
    Sha256::digest(raw.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

fn valid_bundles() -> (Track1Bundle, Track2Bundle) {
    let groups = estimands::GROUPS;
    let novelties = estimands::NOVELTIES;
    let mut worlds = Vec::with_capacity(120);
    for (gi, group) in groups.iter().enumerate() {
        for wi in 0..20 {
            let novelty = novelties[(wi + gi) % 3];
            let id = format!("{group}-{wi:02}");
            worlds.push(WorldInput {
                world_id: id.clone(),
                generator_template_id: format!("tpl-{gi}-{wi}"),
                group_axis: (*group).into(),
                novelty_stratum: novelty.into(),
                packet: packet(format!("pkt-{id}"), group, novelty, 1),
            });
        }
    }
    let mut ai_packet = packet("natural-prose".into(), "TRACK_II", "NATURAL_PROSE", 60);
    for (i, query) in ai_packet.queries.iter_mut().enumerate() {
        query.family_id = format!("natural-family-{}", i / 10);
    }
    let sources = [
        "OPT-DEV-ORD",
        "OPT-DEV-POOLED",
        "OPT-GEN",
        "OPT-DEV-ORD+META",
        "OPT-DEV-POOLED+META",
        "OPT-GEN+META",
        "independent_dense",
        "source_discovery",
    ];
    let pool_members = ai_packet
        .queries
        .iter()
        .map(|q| Track2PoolMember {
            query_id: q.query_id.clone(),
            passage_id: 1,
            sources: sources.iter().map(|x| (*x).to_string()).collect(),
        })
        .collect();
    let judgments = ai_packet
        .queries
        .iter()
        .map(|q| {
            let label = CandidateLabel {
                relevance_grade: 2,
                outcome_insufficient: false,
                ambiguous: false,
                requires_attachment: false,
                temporal_validity: "active".into(),
                spans: vec![Span {
                    start_byte: 0,
                    end_byte: 5,
                }],
            };
            let raw = r#"{"label":"relevant","confidence":0.9}"#;
            Track2Judgment {
                query_id: q.query_id.clone(),
                passage_id: 1,
                annotator_a: ai_annotation(label.clone(), raw),
                annotator_b: ai_annotation(label, raw),
                adjudication: None,
            }
        })
        .collect();
    let track2 = Track2Bundle {
        schema: "genesis_gen.gen04_track2_ai_exploratory_bundle/v1".into(),
        packet: ai_packet,
        pooling_contract: PoolingContract {
            version: "GEN-04-V02.1-D3".into(),
            top_k: 24,
            primary_depth: 24,
            freshly_constructed: true,
            disjoint_from_gen00: true,
            disjoint_from_track1: true,
            frozen_before_outcome_disclosure: true,
            candidate_sources: sources.iter().map(|x| (*x).to_string()).collect(),
            annotation_budget_applied: true,
        },
        pool_members,
        judgments,
        constructor_agent_id: "constructor".into(),
        annotator_a_agent_id: "annotator-a".into(),
        annotator_b_agent_id: "annotator-b".into(),
        adjudicator_agent_id: "adjudicator".into(),
        constructor_model_runtime: "synthetic-constructor-model-runtime".into(),
        distinct_task_contexts: true,
        annotations_frozen_before_outcome_disclosure: true,
        construction_prompt_sha256: "23".repeat(32),
        rubric_sha256: "34".repeat(32),
        annotation_prompt_sha256: "cd".repeat(32),
        adjudication_prompt_sha256: "ef".repeat(32),
        randomization_contract_sha256: "45".repeat(32),
        annotator_a_input_packet_sha256: "56".repeat(32),
        annotator_b_input_packet_sha256: "67".repeat(32),
        adjudicator_input_packet_sha256: "78".repeat(32),
        annotator_a_model_runtime: "synthetic-model-runtime-a".into(),
        annotator_b_model_runtime: "synthetic-model-runtime-b".into(),
        adjudicator_model_runtime: "synthetic-model-runtime-c".into(),
        role_isolation_receipt_sha256: "12".repeat(32),
        adjudication_receipt_sha256: "ab".repeat(32),
    };
    (
        Track1Bundle {
            schema: "genesis_gen.gen04_track1_world_bundle/v1".into(),
            independent_of_gen00_to_gen03: true,
            no_passive_enrichment_applied: true,
            worlds,
        },
        track2,
    )
}

#[test]
fn six_archived_contenders_match_the_exact_identity_lock() {
    let rows = verify_frozen_arms().unwrap();
    assert_eq!(rows.len(), 6);
    assert_eq!(
        rows[2].config_blake3,
        "4e93ce8c128982cb0a29fe3d9b4e1d4a82ff06c13ec8cf3046ca8e5da2411311"
    );
}

#[test]
fn synthetic_bundle_contract_checks_all_crossed_cells_and_ai_exploratory_track() {
    let (track1, track2) = valid_bundles();
    verify_bundle_metadata(&track1, &track2).unwrap();
}

#[test]
fn unequal_crossed_cells_allow_multiple_families_and_queries_per_world() {
    let (mut track1, track2) = valid_bundles();
    let counts = track1.worlds.iter().fold(
        std::collections::BTreeMap::<(String, String), usize>::new(),
        |mut counts, world| {
            *counts
                .entry((world.group_axis.clone(), world.novelty_stratum.clone()))
                .or_default() += 1;
            counts
        },
    );
    assert_eq!(counts.len(), 18);
    assert_eq!(counts.values().copied().min(), Some(6));
    assert_eq!(counts.values().copied().max(), Some(7));

    let world = track1
        .worlds
        .iter_mut()
        .find(|world| world.group_axis == "G1" && world.novelty_stratum == "N1")
        .unwrap();
    world.packet = packet(
        world.packet.packet_id.clone(),
        &world.group_axis,
        &world.novelty_stratum,
        3,
    );
    world.packet.queries[0].family_id = "family-a".into();
    world.packet.queries[1].family_id = "family-a".into();
    world.packet.queries[2].family_id = "family-b".into();

    verify_bundle_metadata(&track1, &track2).unwrap();
}

#[test]
fn target_cell_weighting_survives_unequal_family_and_query_counts() {
    let mut data = frozen_estimands::synthetic_fixture();
    let mut target_world_count = 0usize;
    for world in &mut data.worlds {
        let in_target_cell = world.group_axis == "G1" && world.novelty_stratum == "N1";
        if in_target_cell {
            target_world_count += 1;
            for family in &mut world.families {
                family.completeness.ord = 0.0;
                family.completeness.pooled = 1.0;
            }
            if world.families[0].n_queries == 2 {
                world.families[0].n_queries = 7;
            }
        } else {
            for family in &mut world.families {
                family.completeness.ord = 0.0;
                family.completeness.pooled = 0.0;
            }
        }
    }
    let target_world_id = {
        let first_target = data
            .worlds
            .iter_mut()
            .find(|world| world.group_axis == "G1" && world.novelty_stratum == "N1")
            .unwrap();
        let mut additional = first_target.families[0].clone();
        additional.family_id = "additional-independent-family".into();
        additional.n_queries = 11;
        first_target.families.push(additional);
        first_target.world_id.clone()
    };

    let report = frozen_estimands::analyze(&data).unwrap();
    let target_cell = report
        .per_cell
        .iter()
        .find(|cell| cell.group_axis == "G1" && cell.novelty_stratum == "N1")
        .unwrap();
    assert_eq!(target_cell.world_count, target_world_count);
    assert_eq!(target_cell.family_count, target_world_count + 1);
    assert!((target_cell.h1_pooled_minus_ord - 1.0).abs() < 1e-12);
    assert!((report.h1_pooled_minus_ord.target_cell_weighted - 1.0 / 18.0).abs() < 1e-12);
    let target_world = report
        .per_world
        .iter()
        .find(|world| world.world_id == target_world_id)
        .unwrap();
    assert_eq!(target_world.family_count, 2);
    assert_eq!(target_world.query_count, 18);
}

#[test]
fn weighted_cvar_fractional_tied_boundary_matches_independent_calculation() {
    let mut data = frozen_estimands::synthetic_fixture();
    let mut worlds_per_cell = std::collections::BTreeMap::<(String, String), usize>::new();
    for world in &data.worlds {
        *worlds_per_cell
            .entry((world.group_axis.clone(), world.novelty_stratum.clone()))
            .or_default() += 1;
    }
    let mut cumulative = 0.0;
    let mut weighted_values = Vec::new();
    for world in &mut data.worlds {
        let cell_count =
            worlds_per_cell[&(world.group_axis.clone(), world.novelty_stratum.clone())];
        let family_weight = 1.0 / 18.0 / cell_count as f64 / world.families.len() as f64;
        for family in &mut world.families {
            family.active_utility.pooled = 0.25;
            let value = if cumulative < 0.08 {
                0.10
            } else if cumulative < 0.31 {
                0.20
            } else {
                0.70
            };
            family.active_utility.gen = value;
            weighted_values.push((value, family_weight));
            cumulative += family_weight;
        }
    }

    weighted_values.sort_by(|a, b| a.0.total_cmp(&b.0));
    let mut remaining: f64 = 0.20;
    let mut integral = 0.0;
    let mut fractional_boundary = false;
    for (value, weight) in &weighted_values {
        if remaining <= 0.0 {
            break;
        }
        let used = remaining.min(*weight);
        fractional_boundary |= used < *weight - 1e-12;
        integral += value * used;
        remaining -= used;
    }
    assert!(
        fractional_boundary,
        "test fixture must cut an observation weight"
    );
    let expected_cvar = integral / 0.20;

    let report = frozen_estimands::analyze(&data).unwrap();
    assert!(
        (report.h2_gen_minus_pooled.target_cell_weighted - (expected_cvar - 0.25)).abs() < 1e-12
    );

    data.worlds.reverse();
    for world in &mut data.worlds {
        world.families.reverse();
    }
    let reordered = frozen_estimands::analyze(&data).unwrap();
    assert!(
        (reordered.h2_gen_minus_pooled.target_cell_weighted
            - report.h2_gen_minus_pooled.target_cell_weighted)
            .abs()
            < 1e-12
    );
}

#[test]
fn ai_disagreements_preserve_unresolved_status_without_a_forced_label() {
    let (_, mut bundle) = valid_bundles();
    bundle.annotator_b_agent_id = bundle.annotator_a_agent_id.clone();
    assert!(track2::validate_bundle(&bundle)
        .unwrap_err()
        .to_string()
        .contains("TRACK2_AI_ROLE_IDENTITIES_NOT_DISTINCT"));

    bundle.annotator_b_agent_id = "annotator-b".into();
    bundle.judgments[0]
        .annotator_b
        .label
        .as_mut()
        .unwrap()
        .relevance_grade = 1;
    bundle.judgments[0].adjudication = Some(ai_adjudication(
        "UNRESOLVED",
        None,
        r#"{"outcome":"UNRESOLVED","uncertainty":"cannot distinguish"}"#,
    ));
    track2::validate_bundle(&bundle).unwrap();

    bundle.judgments[0].adjudication = None;
    assert!(track2::validate_bundle(&bundle)
        .unwrap_err()
        .to_string()
        .contains("TRACK2_AI_DISAGREEMENT_STATUS_MISSING"));
}

#[test]
fn ai_refusal_malformed_and_unjudged_statuses_are_retained() {
    let (_, mut bundle) = valid_bundles();
    let refusal = "REFUSED: insufficient context";
    bundle.judgments[0].annotator_a.status = "REFUSED".into();
    bundle.judgments[0].annotator_a.label = None;
    bundle.judgments[0].annotator_a.uncertainty = "not enough context".into();
    bundle.judgments[0].annotator_a.raw_response = refusal.into();
    bundle.judgments[0].annotator_a.raw_response_sha256 = raw_sha256(refusal);

    let malformed = "<not-json>";
    bundle.judgments[1].annotator_b.status = "MALFORMED".into();
    bundle.judgments[1].annotator_b.label = None;
    bundle.judgments[1].annotator_b.raw_response = malformed.into();
    bundle.judgments[1].annotator_b.raw_response_sha256 = raw_sha256(malformed);

    let unjudged = "";
    bundle.judgments[2].annotator_b.status = "UNJUDGED".into();
    bundle.judgments[2].annotator_b.label = None;
    bundle.judgments[2].annotator_b.raw_response = unjudged.into();
    bundle.judgments[2].annotator_b.raw_response_sha256 = raw_sha256(unjudged);
    bundle.judgments[0].adjudication = Some(ai_adjudication(
        "UNRESOLVED",
        None,
        r#"{"outcome":"UNRESOLVED","uncertainty":"preserved"}"#,
    ));
    bundle.judgments[1].adjudication = Some(ai_adjudication(
        "REFUSED",
        None,
        r#"{"outcome":"REFUSED","uncertainty":"preserved"}"#,
    ));
    bundle.judgments[2].adjudication = Some(ai_adjudication(
        "MALFORMED",
        None,
        r#"{"outcome":"MALFORMED","uncertainty":"preserved"}"#,
    ));

    let mut no_cases = Vec::new();
    let report = track2::qualify_and_annotate(&bundle, &mut no_cases).unwrap();
    assert_eq!(report.annotation_refusal_count, 1);
    assert_eq!(report.annotation_malformed_count, 1);
    assert_eq!(report.annotation_unjudged_count, 1);
    assert_eq!(report.adjudication_unresolved_count, 1);
    assert_eq!(report.adjudication_refusal_count, 1);
    assert_eq!(report.adjudication_malformed_count, 1);
    assert_eq!(report.disagreement_count, 3);
    assert_eq!(report.adjudication_resolved_count, 0);
    assert_eq!(report.unresolved_judgment_count, 3);
}

#[test]
fn ai_role_provenance_hashes_fail_closed() {
    let (_, mut bundle) = valid_bundles();
    bundle.role_isolation_receipt_sha256.clear();
    assert!(track2::validate_bundle(&bundle)
        .unwrap_err()
        .to_string()
        .contains("TRACK2_AI_ROLE_ISOLATION_RECEIPT_UNBOUND"));

    let (_, mut bundle) = valid_bundles();
    bundle.annotator_a_input_packet_sha256 = "not-a-sha256".into();
    assert!(track2::validate_bundle(&bundle)
        .unwrap_err()
        .to_string()
        .contains("TRACK2_AI_annotator_a_input_packet_HASH_INVALID"));
}

#[test]
fn old_human_packet_schema_is_not_accepted_by_ai_track2_candidate() {
    let (_, mut bundle) = valid_bundles();
    bundle.schema = "genesis_gen.gen04_track2_human_bundle/v2".into();
    assert!(track2::validate_bundle(&bundle)
        .unwrap_err()
        .to_string()
        .contains("TRACK2_SCHEMA_MISMATCH"));
}

#[test]
fn synthetic_bundle_rejects_reused_world_templates() {
    let (mut track1, track2) = valid_bundles();
    track1.worlds[1].generator_template_id = track1.worlds[0].generator_template_id.clone();
    assert!(verify_bundle_metadata(&track1, &track2).is_err());
}

#[test]
fn natural_prose_contract_rejects_duplicate_slots() {
    let (_, mut track2) = valid_bundles();
    track2.packet.queries[1].query_id = track2.packet.queries[0].query_id.clone();
    assert!(track2::validate_bundle(&track2)
        .unwrap_err()
        .to_string()
        .contains("EMPTY_OR_DUPLICATE_PACKET_QUERY_ID"));
}

#[test]
fn packet_validation_rejects_duplicate_passages_and_invalid_utf8_spans() {
    let (_, mut track2) = valid_bundles();
    track2
        .packet
        .passages
        .push(track2.packet.passages[0].clone());
    assert!(validate_atlas_packet(&track2.packet)
        .unwrap_err()
        .to_string()
        .contains("DUPLICATE_PASSAGE_ID"));

    let (_, mut track2) = valid_bundles();
    track2.packet.passages[0].text = "😃".into();
    track2.packet.queries[0].witness_alternatives[0][0].start_byte = 1;
    track2.packet.queries[0].witness_alternatives[0][0].end_byte = 4;
    assert!(validate_atlas_packet(&track2.packet)
        .unwrap_err()
        .to_string()
        .contains("WITNESS_SPAN_INVALID_OR_NOT_UTF8_BOUNDARY"));
}

#[test]
fn synthetic_only_full_runner_covers_all_arms_brackets_and_regimes() {
    let (track1, track2) = valid_bundles();
    let report = execute_descriptive(&track1, &track2).unwrap();
    assert_eq!(report.track1_descriptive.per_world.len(), 120);
    assert_eq!(report.track1_cases.len(), 120 * 6 * 6);
    assert_eq!(report.track2_cases.len(), 60 * 6 * 6);
    assert_eq!(report.resource_telemetry.len(), (120 + 1) * 6 * 6);
    assert_eq!(report.resource_gate_summaries.len(), 2 * 6 * 6);
    assert_eq!(report.regime_summaries.len(), 2 * 6 * 6);
    assert!(report
        .resource_telemetry
        .iter()
        .all(|x| x.timing_sweeps == 11));
    let primary = report
        .regime_summaries
        .iter()
        .find(|x| x.track == "TRACK_I" && x.arm_id == "OPT-DEV-ORD" && x.regime == "NominalPrimary")
        .unwrap();
    assert_eq!(primary.total_queries, 120);
    assert_eq!(primary.n_budget_feasible, 120);
    assert_eq!(primary.n_complete_delivery, 120);
    let primary_resource = report
        .resource_gate_summaries
        .iter()
        .find(|x| x.track == "TRACK_I" && x.arm_id == "OPT-DEV-ORD" && x.regime == "NominalPrimary")
        .unwrap();
    assert!(primary_resource.passes_absolute_latency == Some(true));
    assert!(primary_resource.passes_zero_alloc_direct_pack);
    assert_eq!(
        report
            .track2_ai_exploratory_qualification
            .unjudged_slot_count,
        0
    );
    assert_eq!(
        report.track2_ai_exploratory_qualification.classification,
        "AI_ADJUDICATED_EXPLORATORY_NOT_HUMAN_VALIDATED"
    );
    assert!(
        !report
            .track2_ai_exploratory_qualification
            .adjudication_is_human_validated
    );
    assert!(
        report
            .track2_ai_exploratory_qualification
            .agreement_is_diagnostic_only
    );
    assert_eq!(report.frozen_contender_identity.len(), 6);
    assert!(!report.inferential_classifications_emitted);
    assert!(report
        .track1_cases
        .iter()
        .all(|case| case.complete_delivery));
    let report_json = serde_json::to_string(&report).unwrap();
    assert!(!report_json.contains("superiority_decision"));
    assert!(!report_json.contains("equivalence_classification"));
    let track1_case_json = serde_json::to_value(&report.track1_cases[0]).unwrap();
    assert_eq!(track1_case_json["human_ranking"], serde_json::Value::Null);
    assert!(track1_case_json.get("ai_exploratory_ranking").is_none());
    let track2_case_json = serde_json::to_value(&report.track2_cases[0]).unwrap();
    assert!(track2_case_json.get("ai_exploratory_ranking").is_some());
    assert!(!report_json.contains("independent_blinded_human_adjudication"));
}
