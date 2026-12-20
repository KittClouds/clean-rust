//! GEN-V3-MATH-00 invariants: eligibility contract, structural depth, bounded scores,
//! deterministic adaptive delivery, feasibility and identifier boundaries.

use std::fs;
use std::path::PathBuf;

use anyhow::{ensure, Result};
use gen_engine::v3_math::BOUND_TOLERANCE;
use gen_engine::{
    AtlasPacket, CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan,
    StopReason, TelemetryOff, V3Config,
};
use serde::Deserialize;

#[derive(Deserialize)]
struct Bundle {
    worlds: Vec<World>,
}
#[derive(Deserialize)]
struct World {
    packet: AtlasPacket,
}

fn passage(id: u64, text: &str, att: usize) -> PassageRecord {
    PassageRecord {
        id,
        title: String::new(),
        text: text.into(),
        attachment_bytes: att,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn plan(query: &str, bytes: usize) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::Exhaustive,
        menu_depth: 24,
        budget: DeliveryBudget {
            items: 24,
            bytes,
            tokens: None,
        },
    }
}

/// Every V3 arm keeps every bounded score in [0, 1] (raw ratio checked before clamping) and
/// respects eligible >= admitted >= structurally scored <= K_R on all 1,200 V02 queries.
#[test]
fn bounded_scores_and_capacities_hold_on_v02_for_all_arms() -> Result<()> {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(
        "../developmental-inputs/gen04-dev-v02-mechanism-discrimination-20261129/track1_bundle.json",
    );
    let bundle: Bundle = serde_json::from_slice(&fs::read(path)?)?;
    let mut checked = 0;
    for arm in V3Config::matrix() {
        for w in &bundle.worlds {
            let p = &w.packet;
            let engine =
                GenEngine::build_v3(&p.passages, p.multi_field, arm).map_err(anyhow::Error::msg)?;
            let mut ws = engine.workspace();
            for q in &p.queries {
                let plan = QueryPlan {
                    query: &q.text,
                    pool: CandidatePoolPolicy::LegacyForMenuDepth(p.primary_depth),
                    menu_depth: p.primary_depth,
                    budget: DeliveryBudget {
                        items: p.item_budget,
                        bytes: p.byte_budget,
                        tokens: p.token_budget,
                    },
                };
                engine
                    .run(
                        plan,
                        &mut ws,
                        &q.witness_alternatives,
                        &q.semantic_foils,
                        &mut TelemetryOff,
                    )
                    .map_err(anyhow::Error::msg)?;
                let d = engine.v3_diagnostics(&ws);
                ensure!(
                    d.bound_violations == 0,
                    "{} {}: {d:?}",
                    arm.label,
                    q.query_id
                );
                ensure!(
                    d.score_hat_max <= 1.0 + BOUND_TOLERANCE
                        && d.lexical_ratio_max <= 1.0 + BOUND_TOLERANCE
                );
                ensure!(d.eligible >= d.admitted && d.admitted >= d.structurally_scored);
                ensure!(d.structurally_scored as usize <= arm.structural_depth);
                if matches!(arm.delivery, gen_engine::V3Delivery::MarginalUtility(_)) {
                    ensure!(d.selected_undelivered == 0, "{}: {d:?}", q.query_id);
                }
                checked += 1;
            }
        }
    }
    assert_eq!(checked, 6 * 1_200);
    Ok(())
}

/// Tier-2 rarity is not imposed on Tier-1 candidates: a document clearing the floor with only
/// common words is eligible; a below-floor document needs rarity and visible coverage.
#[test]
fn eligibility_union_does_not_impose_rarity_on_tier1() {
    let docs: Vec<PassageRecord> = (1..=6)
        .map(|i| passage(i, &format!("the shared record of item {i}"), 0))
        .collect();
    let engine = GenEngine::build_v3(&docs, false, V3Config::v3_ab()).unwrap();
    let mut ws = engine.workspace();
    let scored = engine
        .acquire_score(
            plan("the shared record", 1 << 20),
            &mut ws,
            &mut TelemetryOff,
        )
        .unwrap();
    let mut pool = Vec::new();
    scored.candidate_tiers_into(&mut pool);
    assert_eq!(pool.len(), 6, "common-word Tier-1 documents stay eligible");
    assert!(pool.iter().all(|x| x.2 == 0));
}

/// Continuous arms rank a high-lexical below-floor document by the smooth law (no tier
/// priority), while the tiered control keeps Tier 1 first; provenance is retained.
#[test]
fn continuous_law_removes_the_tier_discontinuity_but_keeps_provenance() {
    let docs = vec![
        passage(1, "alpha beta gamma delta eta theta iota kappa", 0),
        passage(2, "zyxrare zyxrare zyxrare zyxrare", 0),
        passage(3, "filler text one", 0),
        passage(4, "filler text two", 0),
        passage(5, "alpha filler", 0),
    ];
    let q = "zyxrare alpha beta gamma delta eta theta iota kappa";
    for (arm, tier_first) in [(V3Config::v3_b(), true), (V3Config::v3_ab(), false)] {
        let engine = GenEngine::build_v3(&docs, false, arm).unwrap();
        let mut ws = engine.workspace();
        let scored = engine
            .acquire_score(plan(q, 1 << 20), &mut ws, &mut TelemetryOff)
            .unwrap();
        let mut pool = Vec::new();
        scored.candidate_tiers_into(&mut pool);
        let tiers: Vec<u8> = pool.iter().map(|x| x.2).collect();
        assert!(
            tiers.contains(&1),
            "{}: a Tier-2-eligible candidate exists {pool:?}",
            arm.label
        );
        let sorted_by_tier = tiers.windows(2).all(|w| w[0] <= w[1]);
        if tier_first {
            assert!(sorted_by_tier, "{}: tiered order {pool:?}", arm.label);
        } else {
            let by_score = pool.windows(2).all(|w| w[0].1 >= w[1].1);
            assert!(by_score, "{}: smooth order {pool:?}", arm.label);
        }
    }
}

/// Zero-visible queries manufacture nothing; adaptive arms report an empty menu.
#[test]
fn zero_visible_queries_deliver_nothing() {
    let docs: Vec<PassageRecord> = (1..=4).map(|i| passage(i, "ordinary text", 0)).collect();
    for arm in V3Config::matrix() {
        let engine = GenEngine::build_v3(&docs, false, arm).unwrap();
        let mut ws = engine.workspace();
        let out = engine
            .run(
                plan("zyxquux plorbinator", 1 << 20),
                &mut ws,
                &[],
                &[],
                &mut TelemetryOff,
            )
            .unwrap();
        assert!(out.packed_ids().is_empty());
        let d = engine.v3_diagnostics(&ws);
        assert!(
            d.zero_visible && d.eligible == 0 && d.delivered == 0,
            "{}: {d:?}",
            arm.label
        );
        if arm.label != "V3-AB" {
            assert!(matches!(
                d.stop_reason,
                StopReason::EmptyMenu | StopReason::NotAdaptive
            ));
        }
    }
}

/// Marginal-utility delivery: deterministic, skips infeasible candidates instead of selecting
/// and losing them, counts each payload (text + attachment) once, never exceeds the budget.
#[test]
fn marginal_utility_is_deterministic_and_feasibility_aware() {
    let big = "checkpoint timeout ".repeat(60);
    let docs = vec![
        passage(1, &big, 0),
        passage(2, "checkpoint timeout is 120 seconds", 400),
        passage(3, "checkpoint stored after write", 0),
        passage(4, "timeout policy for retries", 0),
    ];
    let engine = GenEngine::build_v3(&docs, false, V3Config::v3_abc()).unwrap();
    let mut ws = engine.workspace();
    let first = engine
        .run(
            plan("checkpoint timeout", 600),
            &mut ws,
            &[],
            &[],
            &mut TelemetryOff,
        )
        .unwrap()
        .packed_ids()
        .to_vec();
    let d1 = engine.v3_diagnostics(&ws);
    let second = engine
        .run(
            plan("checkpoint timeout", 600),
            &mut ws,
            &[],
            &[],
            &mut TelemetryOff,
        )
        .unwrap()
        .packed_ids()
        .to_vec();
    assert_eq!(first, second);
    assert_eq!(d1, engine.v3_diagnostics(&ws));
    assert!(
        !first.contains(&1),
        "oversized payload must not be delivered"
    );
    assert!(d1.infeasible_skips > 0, "{d1:?}");
    assert_eq!(
        d1.selected_undelivered, 0,
        "selected evidence is never silently lost: {d1:?}"
    );
    let mut selected = Vec::new();
    engine.v3_selected_into(&ws, &mut selected);
    let bytes: usize = selected
        .iter()
        .map(|&id| {
            docs.iter()
                .find(|p| p.id == id)
                .map_or(0, |p| p.text.len() + p.attachment_bytes)
        })
        .sum();
    assert!(
        bytes <= 600,
        "text + attachment counted once and within budget: {bytes}"
    );
}

/// Whole-identifier boundaries survive V3: siblings earn no concept credit.
#[test]
fn identifier_boundaries_are_preserved() {
    let mut docs = vec![
        passage(1, "phase alpha subsea-node-0-0 binds the link", 0),
        passage(2, "phase alpha subsea-node-0-1 binds the link", 0),
        passage(3, "the token a_bc appears here", 0),
        passage(4, "the token ab_c appears here", 0),
    ];
    docs.extend((10..16).map(|i| passage(i, &format!("unrelated filler text {i}"), 0)));
    for arm in V3Config::matrix() {
        let engine = GenEngine::build_v3(&docs, false, arm).unwrap();
        let mut ws = engine.workspace();
        let scored = engine
            .acquire_score(plan("subsea_node_0_0", 1 << 20), &mut ws, &mut TelemetryOff)
            .unwrap();
        let mut pool = Vec::new();
        scored.candidate_tiers_into(&mut pool);
        assert_eq!(
            pool.iter().map(|x| x.0).collect::<Vec<_>>(),
            vec![1],
            "{}",
            arm.label
        );
        drop(scored);
        let scored = engine
            .acquire_score(plan("token a_bc", 1 << 20), &mut ws, &mut TelemetryOff)
            .unwrap();
        scored.candidate_tiers_into(&mut pool);
        assert_eq!(pool.first().map(|x| x.0), Some(3), "{}", arm.label);
    }
}
