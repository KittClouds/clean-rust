use crate::pack_eval::{AtlasPacket, AtlasQuery, PassageRecord, SpanWitness};
use crate::runner::{Track1Bundle, WorldInput};
use crate::track2::{
    AiAnnotation, CandidateLabel, PoolingContract, Span, Track2Bundle, Track2Judgment,
    Track2PoolMember,
};
use sha2::{Digest, Sha256};

pub fn full_runner_fixture() -> (Track1Bundle, Track2Bundle) {
    let groups = crate::estimands_v01::GROUPS;
    let novelties = crate::estimands_v01::NOVELTIES;
    let mut worlds = Vec::with_capacity(120);
    for (gi, group) in groups.iter().enumerate() {
        for wi in 0..20 {
            let novelty = novelties[(wi + gi) % 3];
            let id = format!("SYN-{group}-{wi:02}");
            worlds.push(WorldInput {
                world_id: id.clone(),
                generator_template_id: format!("SYN-TPL-{gi}-{wi}"),
                group_axis: (*group).into(),
                novelty_stratum: novelty.into(),
                packet: packet(format!("SYN-PKT-{id}"), group, novelty, 1),
            });
        }
    }
    let mut ai_packet = packet("SYN-NATURAL-PROSE".into(), "TRACK_II", "NATURAL_PROSE", 60);
    for (i, query) in ai_packet.queries.iter_mut().enumerate() {
        query.family_id = format!("SYN-NATURAL-FAMILY-{}", i / 10);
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
            let raw_response =
                r#"{"label":"synthetic-relevance-2","uncertainty":"none","confidence":1.0}"#
                    .to_string();
            let raw_response_sha256: String = Sha256::digest(raw_response.as_bytes())
                .iter()
                .map(|b| format!("{b:02x}"))
                .collect();
            Track2Judgment {
                query_id: q.query_id.clone(),
                passage_id: 1,
                annotator_a: AiAnnotation {
                    status: "LABELED".into(),
                    label: Some(label.clone()),
                    confidence: Some(1.0),
                    uncertainty: String::new(),
                    raw_response: raw_response.clone(),
                    raw_response_sha256: raw_response_sha256.clone(),
                },
                annotator_b: AiAnnotation {
                    status: "LABELED".into(),
                    label: Some(label),
                    confidence: Some(1.0),
                    uncertainty: String::new(),
                    raw_response,
                    raw_response_sha256,
                },
                adjudication: None,
            }
        })
        .collect();
    let track2 = Track2Bundle {
        schema: "genesis_gen.gen04_track2_ai_exploratory_bundle/v1".into(),
        packet: ai_packet,
        pooling_contract: PoolingContract {
            version: "SYNTHETIC-CONTRACT-NOT-A-REAL-POOL".into(),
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
        constructor_agent_id: "synthetic-constructor".into(),
        annotator_a_agent_id: "synthetic-a".into(),
        annotator_b_agent_id: "synthetic-b".into(),
        adjudicator_agent_id: "synthetic-adjudicator".into(),
        constructor_model_runtime: "synthetic-only-constructor-model-runtime".into(),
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
        annotator_a_model_runtime: "synthetic-only-model-runtime-a".into(),
        annotator_b_model_runtime: "synthetic-only-model-runtime-b".into(),
        adjudicator_model_runtime: "synthetic-only-model-runtime-c".into(),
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
            family_id: format!("SYN-FAM-{i}"),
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
