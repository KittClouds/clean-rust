use crate::pack_eval::{AtlasPacket, AtlasQuery, PassageRecord, SpanWitness};
use crate::runner::{Track1Bundle, WorldInput};
use crate::track2::{
    CandidateLabel, PoolingContract, Span, Track2Bundle, Track2Judgment, Track2PoolMember,
};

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
    let mut human_packet = packet("SYN-NATURAL-PROSE".into(), "TRACK_II", "NATURAL_PROSE", 60);
    for (i, query) in human_packet.queries.iter_mut().enumerate() {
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
    let pool_members = human_packet
        .queries
        .iter()
        .map(|q| Track2PoolMember {
            query_id: q.query_id.clone(),
            passage_id: 1,
            sources: sources.iter().map(|x| (*x).to_string()).collect(),
        })
        .collect();
    let judgments = human_packet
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
            Track2Judgment {
                query_id: q.query_id.clone(),
                passage_id: 1,
                annotator_a: label.clone(),
                annotator_b: label,
                adjudicated: None,
            }
        })
        .collect();
    let track2 = Track2Bundle {
        schema: "genesis_gen.gen04_track2_human_bundle/v2".into(),
        packet: human_packet,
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
        annotator_a_id: "synthetic-a".into(),
        annotator_b_id: "synthetic-b".into(),
        third_reviewer_id: None,
        independent_blinded_human_adjudication: true,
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
