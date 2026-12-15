use genesis_core::pipeline::QueryWorkspace;
use genesis_core::profile::FrozenProfile;
use genesis_core::telemetry::TelemetryOff;
use genesis_core::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan,
};

const DOCS: usize = 16_513;
const POOL: usize = 128;

#[derive(Clone, Debug, PartialEq, Eq)]
struct Observation {
    pre_cap_count: usize,
    candidates: Vec<(u64, u64)>,
    tiers: Vec<(u64, u64, u8)>,
    winner_scores: Vec<(u64, u64, Vec<u32>)>,
    winner_positions: Vec<(u64, Vec<(usize, u8, u32, Vec<(u16, u32, u16)>)>)>,
    menu: Vec<u64>,
    packed: Vec<u64>,
    pack_summary: (usize, usize, bool, usize, usize, bool),
}

fn synthetic_population() -> Vec<PassageRecord> {
    (0..DOCS)
        .map(|i| PassageRecord {
            id: 10_000 + i as u64,
            title: String::new(),
            text: if i == 0 || i + 1 == DOCS {
                "common edgeonly boundary".to_owned()
            } else if i % 2 == 0 {
                "common alpha beta".to_owned()
            } else {
                "common gamma delta".to_owned()
            },
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect()
}

fn observe(engine: &GenEngine, workspace: &mut QueryWorkspace, query: &str) -> Observation {
    let mut telemetry = TelemetryOff;
    let scored = engine
        .acquire_score(
            QueryPlan {
                query,
                pool: CandidatePoolPolicy::ExactLimit(POOL),
                menu_depth: 24,
                budget: DeliveryBudget {
                    items: 24,
                    bytes: 32_768,
                    tokens: None,
                },
            },
            workspace,
            &mut telemetry,
        )
        .expect("supported exact native query");

    let mut candidates = Vec::new();
    let mut tiers = Vec::new();
    let mut features = Vec::new();
    let mut winner_positions = Vec::new();
    let pre_cap_count = scored.pre_cap_candidate_count();
    scored.candidate_snapshot_into(&mut candidates);
    scored.candidate_tiers_into(&mut tiers);
    scored.pool_features_into(&mut features);
    scored.winner_positions_into(&mut winner_positions);

    let winner_scores = features
        .into_iter()
        .map(|(id, score, values)| {
            (
                id,
                score.to_bits(),
                values.into_iter().map(f32::to_bits).collect(),
            )
        })
        .collect();
    let candidates = candidates
        .into_iter()
        .map(|(id, score)| (id, score.to_bits()))
        .collect();
    let tiers = tiers
        .into_iter()
        .map(|(id, score, tier)| (id, score.to_bits(), tier))
        .collect();

    let selected = scored.select_menu(&mut telemetry);
    let menu = selected.ids().to_vec();
    let outcome = selected.pack(&[], &[], &mut telemetry);
    let packed = outcome.packed_ids().to_vec();
    let summary = outcome.summary;

    Observation {
        pre_cap_count,
        candidates,
        tiers,
        winner_scores,
        winner_positions,
        menu,
        packed,
        pack_summary: (
            summary.used_bytes,
            summary.used_tokens,
            summary.complete,
            summary.n_foils_packed,
            summary.n_stale_packed,
            summary.stale_evidence_excluded,
        ),
    }
}

#[test]
fn dense_and_reused_window_workspaces_match_across_boundaries() {
    let passages = synthetic_population();
    let engine = GenEngine::build(&passages, false, FrozenProfile::Gen);
    let mut dense = engine.workspace();

    let queries = [
        "common",                  // population-wide exact tie, crossing every boundary
        "alpha beta gamma",        // query-width transition and overlapping candidate sets
        "edgeonly",                // first and final partial window; intervening empty windows
        "zzzznotpresent",          // valid empty result after a nonempty query
        "common delta",            // reuse after empty query
        "gamma common alpha beta", // wider query after workspace reuse
    ];

    let mut window_observations = Vec::new();
    for window_docs in [256, 2_048, 16_384] {
        let mut windowed = engine
            .windowed_workspace(window_docs)
            .expect("positive supported window size");
        assert_eq!(windowed.window_capacity(), Some(window_docs));
        assert!(!windowed.winner_observation_is_complete());
        assert!(!windowed.diagnostic_inventory_is_complete());

        let first = observe(&engine, &mut dense, queries[0]);
        let dense_w1 = dense.w1_storage();
        assert_eq!(dense_w1.docs, DOCS);
        let bounded = observe(&engine, &mut windowed, queries[0]);
        assert_eq!(bounded, first, "tie-heavy pool at W={window_docs}");
        assert!(first
            .candidates
            .windows(2)
            .all(|pair| pair[0].0 < pair[1].0));
        let mut deliberately_wrong_tie_order = first.candidates.clone();
        deliberately_wrong_tie_order.reverse();
        assert_ne!(
            deliberately_wrong_tie_order, first.candidates,
            "the exact comparator must detect a reversed equal-score tie order"
        );
        assert!(windowed.retained_winner_document_count().unwrap() <= POOL);
        let w1 = windowed.w1_storage();
        assert_eq!(w1.docs, window_docs.min(DOCS));
        assert!(w1.score_capacity < dense_w1.score_capacity);
        assert!(w1.ord_capacity < dense_w1.ord_capacity);

        for query in queries.iter().skip(1) {
            let expected = observe(&engine, &mut dense, query);
            let actual = observe(&engine, &mut windowed, query);
            assert_eq!(actual, expected, "query={query:?}, W={window_docs}");
            if *query == "edgeonly" {
                assert_eq!(
                    expected
                        .candidates
                        .iter()
                        .map(|row| row.0)
                        .collect::<Vec<_>>(),
                    [10_000, 10_000 + DOCS as u64 - 1],
                    "both the first document and final partial-window document must survive"
                );
                assert_ne!(
                    &expected.candidates[..1],
                    &expected.candidates,
                    "oracle must notice an omitted boundary candidate"
                );
            }
        }
        window_observations.push((window_docs, w1.score_capacity, w1.ord_capacity));
    }

    assert_eq!(window_observations.len(), 3);
    assert_eq!(
        window_observations
            .iter()
            .map(|(_, score, ord)| (score, ord))
            .collect::<std::collections::HashSet<_>>()
            .len(),
        3,
        "winner capacity should track the configured window ladder",
    );

    drop(dense);
    drop(engine);
    let acq = GenEngine::build_acq(&passages, false, AcqV01Config::gen_acq_v01()).unwrap();
    let mut acq_dense = acq.workspace();
    let tier2_query =
        "edgeonly missinga missingb missingc missingd missinge missingf missingg missingh missingi";
    let expected = observe(&acq, &mut acq_dense, tier2_query);
    assert!(
        expected.tiers.iter().any(|row| row.2 == 1),
        "fixture must trigger Tier-2"
    );
    for window_docs in [256, 2_048, 16_384] {
        let mut acq_windowed = acq.windowed_workspace(window_docs).unwrap();
        let actual = observe(&acq, &mut acq_windowed, tier2_query);
        assert_eq!(
            actual, expected,
            "global Tier-2 admission at W={window_docs}"
        );
    }
}

#[test]
fn window_contract_rejects_invalid_sizes_and_underprovisioned_pool() {
    let passages = synthetic_population();
    let engine = GenEngine::build(&passages[..256], false, FrozenProfile::Gen);
    assert!(engine.windowed_workspace(0).is_err());

    let mut workspace = engine.windowed_workspace(64).unwrap();
    let mut telemetry = TelemetryOff;
    let result = engine.acquire_score(
        QueryPlan {
            query: "common",
            pool: CandidatePoolPolicy::ExactLimit(128),
            menu_depth: 24,
            budget: DeliveryBudget {
                items: 24,
                bytes: 32_768,
                tokens: None,
            },
        },
        &mut workspace,
        &mut telemetry,
    );
    assert!(result.is_err(), "pool larger than window must fail closed");
}

#[test]
fn opt_in_touched_inventory_preserves_dense_first_encounter_order() {
    let passages = synthetic_population();
    let engine = GenEngine::build(&passages, false, FrozenProfile::Gen);
    let mut dense = engine.workspace();
    let mut windowed = engine.windowed_workspace(256).unwrap();
    let mut telemetry = TelemetryOff;

    for query in ["common", "alpha beta gamma", "edgeonly", "zzzznotpresent"] {
        let plan = QueryPlan {
            query,
            pool: CandidatePoolPolicy::ExactLimit(POOL),
            menu_depth: 24,
            budget: DeliveryBudget {
                items: 24,
                bytes: 32_768,
                tokens: None,
            },
        };
        let dense_rows = {
            let scored = engine
                .acquire_score(plan, &mut dense, &mut telemetry)
                .expect("dense reference query");
            let mut rows = Vec::new();
            scored.touched_coverage_into(&mut rows);
            rows
        };

        assert!(!windowed.diagnostic_inventory_is_complete());
        let unavailable = {
            let scored = engine
                .acquire_score(plan, &mut windowed, &mut telemetry)
                .expect("default window query");
            let mut rows = Vec::new();
            scored.touched_coverage_into(&mut rows);
            rows
        };
        assert!(
            unavailable.is_empty(),
            "disabled capture must not leak a partial inventory"
        );

        windowed.set_complete_touched_inventory_capture(true);
        let captured = {
            let scored = engine
                .acquire_score(plan, &mut windowed, &mut telemetry)
                .expect("captured window query");
            let mut rows = Vec::new();
            scored.touched_coverage_into(&mut rows);
            rows
        };
        assert!(windowed.diagnostic_inventory_is_complete());
        assert_eq!(
            captured
                .iter()
                .map(|(id, coverage)| (*id, coverage.to_bits()))
                .collect::<Vec<_>>(),
            dense_rows
                .iter()
                .map(|(id, coverage)| (*id, coverage.to_bits()))
                .collect::<Vec<_>>(),
            "complete touched inventory must preserve dense ordering and exact coverage for {query:?}"
        );
        windowed.set_complete_touched_inventory_capture(false);
        assert!(!windowed.diagnostic_inventory_is_complete());
    }
}

#[cfg(feature = "s1_counters")]
#[test]
fn windowed_traversal_consumes_the_same_logical_postings_as_dense() {
    let passages = synthetic_population();
    let engine = GenEngine::build(&passages, false, FrozenProfile::Gen);
    let mut dense = engine.workspace();
    let mut off = TelemetryOff;

    for width in [256, 2_048, 16_384] {
        let mut windowed = engine.windowed_workspace(width).unwrap();
        for query in ["common", "alpha beta gamma", "edgeonly", "zzzznotpresent"] {
            let plan = QueryPlan {
                query,
                pool: CandidatePoolPolicy::ExactLimit(POOL),
                menu_depth: 24,
                budget: DeliveryBudget {
                    items: 24,
                    bytes: 32_768,
                    tokens: None,
                },
            };

            dense.s1w_reset();
            {
                let _scored = engine
                    .acquire_score(plan, &mut dense, &mut off)
                    .expect("dense counter query");
            }
            let expected = dense.s1w_counters();

            windowed.s1w_reset();
            {
                let _scored = engine
                    .acquire_score(plan, &mut windowed, &mut off)
                    .expect("window counter query");
            }
            let actual = windowed.s1w_counters();
            let fields = |c: genesis_core::direct_runtime::S1WorkCounters| {
                [
                    c.posting_visits,
                    c.touched_first,
                    c.occupied_slots,
                    c.winner_updates,
                    c.additive_accumulations,
                    c.max_replacements,
                    c.initial_max_assignments,
                    c.equal_impact_ties,
                    c.groups,
                    c.singleton_groups,
                    c.singleton_posting_visits,
                    c.structural_attempts,
                    c.structural_excluded,
                ]
            };
            assert_eq!(
                fields(actual),
                fields(expected),
                "logical work counters differ at W={width} for {query:?}"
            );
        }
    }
}

#[test]
fn observation_oracle_rejects_deliberate_slipstream_defects() {
    let passages = synthetic_population();
    let engine = GenEngine::build(&passages, false, FrozenProfile::Gen);
    let mut dense = engine.workspace();
    let common = observe(&engine, &mut dense, "common");
    let edge = observe(&engine, &mut dense, "edgeonly");

    // Cursor-boundary mutant: omit the first document that has a boundary-only term.
    let mut skipped_boundary = edge.clone();
    skipped_boundary.candidates.remove(0);
    assert_ne!(skipped_boundary, edge, "boundary omission must be observable");

    // Stale-window mutant: reuse the preceding query's result after a workspace transition.
    assert_ne!(common, edge, "stale query state must be observable");

    // Global tie mutant: reverse the deterministic order among equal-score candidates.
    let mut wrong_tie_order = common.clone();
    wrong_tie_order.candidates.reverse();
    assert_ne!(wrong_tie_order, common, "tie-order changes must be observable");

    // Survivor mutant: drop a globally admitted candidate from the exact result.
    let mut omitted_survivor = common.clone();
    omitted_survivor.candidates.pop();
    assert_ne!(omitted_survivor, common, "survivor omission must be observable");

    // Arithmetic-order mutant: reassociation changes a single-precision result's exact bits.
    let a = 1.0e20_f32;
    let b = -1.0e20_f32;
    let c = 3.0_f32;
    let incumbent_order = (a + b) + c;
    let reassociated = a + (b + c);
    assert_ne!(incumbent_order.to_bits(), reassociated.to_bits());
    let mut changed_arithmetic = common.clone();
    changed_arithmetic.winner_scores[0].2[0] = reassociated.to_bits();
    assert_ne!(changed_arithmetic, common, "score-bit changes must be observable");
}
