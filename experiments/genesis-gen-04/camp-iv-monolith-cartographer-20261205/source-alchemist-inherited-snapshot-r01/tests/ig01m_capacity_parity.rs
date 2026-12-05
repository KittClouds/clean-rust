#![cfg(feature = "ig01m_instrument")]

use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, SemanticFoil,
    SpanWitness,
};
use std::collections::BTreeMap;

type TermRow = (u8, u32, Option<String>, u32, Option<u32>);
type PostingRow = (u8, u32, u64, u64, u32);
type OccurrenceRow = (u8, u64, u32, Vec<(u16, u32, u16)>);
type CandidateRow = (u64, u64);
type DeliveryRow = (Vec<CandidateRow>, Vec<u64>, Vec<u64>, (usize, usize, bool, usize, usize, bool));

fn passages() -> Vec<PassageRecord> {
    let templates = [
        "The checkpoint timeout is 120 seconds and the service remains active.",
        "Deployment reverted to the earlier release after verification failed.",
        "Phoenix V3 failed promotion; V2 remains active in production.",
        "The operator coordinates segmented document index records.",
        "A restart directory stores term stream headers for lookup.",
        "The checkpoint policy preserves the earlier revision until validation.",
    ];
    (0..72)
        .map(|i| PassageRecord {
            id: 1_000 + i as u64,
            title: format!("{} record {i}", ["Checkpoint", "Deployment", "Phoenix", "Index"][i % 4]),
            text: templates[i % templates.len()].to_owned(),
            attachment_bytes: (i % 5) * 17,
            validity_from_ms: (i % 3 == 0).then_some(1_000),
            validity_to_ms: (i % 3 == 0).then_some(2_000),
            revision_group: (i % 4 == 0).then(|| format!("revision-{}", i / 4)),
            is_stale_revision: i % 11 == 0,
        })
        .collect()
}

fn capture_index(engine: &GenEngine) -> (Vec<TermRow>, Vec<PostingRow>, Vec<OccurrenceRow>) {
    let mut terms = Vec::new();
    let mut postings = Vec::new();
    engine.ig01m_visit_postings(
        |channel, term_id, text, count, stored_df| {
            terms.push((channel, term_id, text.map(str::to_owned), count, stored_df));
        },
        |channel, term_id, external_doc, gap, impact_bits| {
            postings.push((channel, term_id, external_doc, gap, impact_bits));
        },
    );
    let mut occurrences = Vec::new();
    engine
        .ig01m_visit_occurrence_spans(|channel, external_doc, term_id, values| {
            occurrences.push((
                channel,
                external_doc,
                term_id,
                values.iter().map(|p| (p.field, p.pos, p.seg)).collect(),
            ));
        })
        .expect("all occurrence streams decode");
    (terms, postings, occurrences)
}

fn capture_query(engine: &GenEngine, query: &str, witness: SpanWitness) -> DeliveryRow {
    let mut workspace = engine.workspace();
    let mut telemetry = gen_engine::telemetry::TelemetryOff;
    let scored = engine
        .acquire_score(
            QueryPlan {
                query,
                pool: CandidatePoolPolicy::LegacyForMenuDepth(128),
                menu_depth: 16,
                budget: DeliveryBudget {
                    items: 12,
                    bytes: 512,
                    tokens: None,
                },
            },
            &mut workspace,
            &mut telemetry,
        )
        .expect("fixture query is within the supported query contract");
    let mut candidates = Vec::new();
    scored.candidate_snapshot_into(&mut candidates);
    let candidates = candidates
        .into_iter()
        .map(|(id, score)| (id, score.to_bits()))
        .collect();
    let selected = scored.select_menu(&mut telemetry);
    let menu = selected.ids().to_vec();
    let witnesses = vec![vec![witness]];
    let foils = [SemanticFoil {
        passage_id: 1_011,
        foil_reason: "synthetic stale-revision control".to_owned(),
        stale_revision: true,
    }];
    let outcome = selected.pack(&witnesses, &foils, &mut telemetry);
    let summary = outcome.summary;
    (
        candidates,
        menu,
        outcome.packed_ids().to_vec(),
        (
            summary.used_bytes,
            summary.used_tokens,
            summary.complete,
            summary.n_foils_packed,
            summary.n_stale_packed,
            summary.stale_evidence_excluded,
        ),
    )
}

#[test]
fn exact_capacity_preserves_postings_bits_occurrences_and_query_outputs() {
    let docs = passages();
    let mut engine = GenEngine::build_v3(&docs, false, gen_engine::V3Config::v3_ab())
        .expect("frozen V3-AB reference configuration builds");

    let before_index = capture_index(&engine);
    let before_anatomy: BTreeMap<_, _> = engine
        .allocation_anatomy()
        .into_iter()
        .map(|(name, logical, capacity)| (name, (logical, capacity)))
        .collect();
    let queries = [
        (
            "checkpoint timeout seconds",
            SpanWitness {
                passage_id: 1_000,
                start_byte: 4,
                end_byte: 32,
                requires_attachment: false,
            },
        ),
        (
            "deployment rollback verification",
            SpanWitness {
                passage_id: 1_001,
                start_byte: 11,
                end_byte: 52,
                requires_attachment: false,
            },
        ),
        (
            "Phoenix V3 promotion V2 active",
            SpanWitness {
                passage_id: 1_002,
                start_byte: 0,
                end_byte: 45,
                requires_attachment: false,
            },
        ),
        (
            "restart directory term headers",
            SpanWitness {
                passage_id: 1_004,
                start_byte: 2,
                end_byte: 40,
                requires_attachment: false,
            },
        ),
    ];
    let before_queries: Vec<_> = queries
        .iter()
        .map(|(query, witness)| capture_query(&engine, query, witness.clone()))
        .collect();

    engine.compact_exact_capacities();

    let after_index = capture_index(&engine);
    assert_eq!(after_index, before_index, "logical index records and impact bits are identical");
    let after_anatomy: BTreeMap<_, _> = engine
        .allocation_anatomy()
        .into_iter()
        .map(|(name, logical, capacity)| (name, (logical, capacity)))
        .collect();
    assert_eq!(after_anatomy.len(), before_anatomy.len());
    let mut reduced_components = 0;
    for (name, (before_logical, before_capacity)) in &before_anatomy {
        let (after_logical, after_capacity) = after_anatomy
            .get(name)
            .unwrap_or_else(|| panic!("missing component {name}"));
        assert_eq!(*after_logical, *before_logical, "logical bytes changed in {name}");
        assert!(*after_capacity <= *before_capacity, "capacity increased in {name}");
        reduced_components += usize::from(*after_capacity < *before_capacity);
    }
    assert!(reduced_components > 0, "fixture must expose actual capacity slack");

    let after_queries: Vec<_> = queries
        .iter()
        .map(|(query, witness)| capture_query(&engine, query, witness.clone()))
        .collect();
    assert_eq!(after_queries, before_queries, "candidate scores, ordering, menus and delivery are identical");
}
