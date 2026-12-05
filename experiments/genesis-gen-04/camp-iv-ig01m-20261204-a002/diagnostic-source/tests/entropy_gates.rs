//! GEN-V3-ENTROPY-00 micro-instruments through the real index (mathematical behaviour only,
//! not retrieval effectiveness).
//!
//! IDX-COLD-01: these tests build entropy channels. The compressed positional layouts refuse the
//! entropy channel explicitly (see `tests/idx_entropy_boundary.rs`), so this file is compiled only
//! for the nested reference build.
#![cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]

use std::fs;
use std::path::PathBuf;

use anyhow::{ensure, Result};
use gen_engine::entropy_math::EntropyArm;
use gen_engine::v3_math::BOUND_TOLERANCE;
use gen_engine::{
    AtlasPacket, CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan,
    TelemetryOff, V3Config,
};
use serde::Deserialize;

fn passage(id: u64, text: &str) -> PassageRecord {
    PassageRecord {
        id,
        title: String::new(),
        text: text.into(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn plan(q: &str) -> QueryPlan<'_> {
    QueryPlan {
        query: q,
        pool: CandidatePoolPolicy::Exhaustive,
        menu_depth: 24,
        budget: DeliveryBudget {
            items: 24,
            bytes: 1 << 20,
            tokens: None,
        },
    }
}

fn arms() -> [V3Config; 5] {
    [
        V3Config::entropy_arm("E1", EntropyArm::PciCoverage),
        V3Config::entropy_arm("E2", EntropyArm::PciLexical),
        V3Config::entropy_arm("E3a", EntropyArm::AddUnit),
        V3Config::entropy_arm("E3b", EntropyArm::AddMean { mu: 0.5 }),
        V3Config::entropy_arm("E4", EntropyArm::ResoEntropy),
    ]
}

fn row<'a>(
    rows: &'a [gen_engine::direct_runtime::EntropyTermRow],
    channel: &str,
    term: &str,
) -> &'a gen_engine::direct_runtime::EntropyTermRow {
    rows.iter()
        .find(|r| r.channel == channel && r.term == term)
        .unwrap_or_else(|| panic!("missing {channel}:{term}"))
}

/// 6. Synthetic aliases of one physical occurrence never add occurrence mass, and channels
/// are kept separate.
#[test]
fn aliases_of_one_occurrence_do_not_add_mass() {
    let docs = vec![
        passage(1, "worker checkpoint-seal-v3 crashed during the request"),
        passage(2, "the scheduler skips stale requests and one request"),
        passage(3, "unrelated filler text here"),
    ];
    let e = GenEngine::build_v3(&docs, false, arms()[0]).unwrap();
    let rows = e.entropy_term_rows();
    assert_eq!(row(&rows, "compound", "cs:checkpoint-seal-v3").total_occ, 1);
    assert_eq!(row(&rows, "compound", "cx:checkpoint|seal|v3").total_occ, 1);
    assert_eq!(row(&rows, "lit", "checkpoint").total_occ, 1);
    // `request` and `requests` are two physical tokens mapped to one inflection key.
    assert_eq!(row(&rows, "lit", "request").total_occ, 2);
    assert_eq!(row(&rows, "lit", "requests").total_occ, 1);
    assert_eq!(row(&rows, "stem", "request").total_occ, 3);
    assert_eq!(e.entropy_index().unwrap().duplicate_occurrences_removed, 0);
}

/// 2. Equal occurrence rates in documents of unequal length: rate PCI zero, raw PCI positive.
#[test]
fn equal_rates_unequal_lengths_through_the_index() {
    let docs = vec![
        passage(1, "alpha zz"),
        passage(2, "alpha alpha yy yy"),
        passage(3, "alpha alpha alpha xx xx xx"),
        passage(4, "filler text"),
    ];
    let e = GenEngine::build_v3(&docs, false, arms()[0]).unwrap();
    let rows = e.entropy_term_rows();
    let a = row(&rows, "lit", "alpha");
    assert!(a.pci_rate.abs() < 1e-6, "{a:?}");
    assert!(a.pci_raw > 0.0, "{a:?}");
    assert!((a.h - 1.0).abs() < 1e-6);
}

/// 7. Empty and entirely OOV queries manufacture nothing; the additive coefficient is zero.
#[test]
fn oov_queries_are_neutral() {
    let docs: Vec<PassageRecord> = (1..=4)
        .map(|i| passage(i, "ordinary text record"))
        .collect();
    for arm in arms() {
        let e = GenEngine::build_v3(&docs, false, arm).unwrap();
        let mut ws = e.workspace();
        let out = e
            .run(
                plan("zyxquux plorbinator"),
                &mut ws,
                &[],
                &[],
                &mut TelemetryOff,
            )
            .unwrap();
        assert!(out.packed_ids().is_empty(), "{}", arm.label);
        let d = e.entropy_diagnostics(&ws);
        assert_eq!(d.visible_groups, 0);
        assert_eq!(d.additive_coefficient, 0.0);
        assert!(e
            .run(plan(""), &mut ws, &[], &[], &mut TelemetryOff)
            .is_err());
    }
}

/// 9. With one visible group, sum E_g = 1 and E4 equals E3a exactly.
#[test]
fn single_visible_group_makes_entropy_modulation_constant() {
    let docs = vec![
        passage(1, "checkpoint timeout set to 120 seconds"),
        passage(2, "checkpoint stored after write"),
        passage(3, "checkpoint checkpoint checkpoint recovery"),
        passage(4, "unrelated filler"),
    ];
    let unit = GenEngine::build_v3(&docs, false, arms()[2]).unwrap();
    let reso = GenEngine::build_v3(&docs, false, arms()[4]).unwrap();
    let (mut wu, mut wr) = (unit.workspace(), reso.workspace());
    let a = unit
        .acquire_score(plan("checkpoint"), &mut wu, &mut TelemetryOff)
        .unwrap();
    let mut pa = Vec::new();
    a.candidate_snapshot_into(&mut pa);
    drop(a);
    let b = reso
        .acquire_score(plan("checkpoint"), &mut wr, &mut TelemetryOff)
        .unwrap();
    let mut pb = Vec::new();
    b.candidate_snapshot_into(&mut pb);
    drop(b);
    assert!((reso.entropy_diagnostics(&wr).sum_e - 1.0).abs() < 1e-9);
    assert_eq!(pa, pb, "E4 == E3a when only one group is visible");
}

#[derive(Deserialize)]
struct Bundle {
    worlds: Vec<World>,
}
#[derive(Deserialize)]
struct World {
    packet: AtlasPacket,
}

/// 10. Bounds, determinism, and E0 structural pool identity for the additive arms on V02.
#[test]
fn bounds_determinism_and_pool_identity_on_v02() -> Result<()> {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(
        "../developmental-inputs/gen04-dev-v02-mechanism-discrimination-20261129/track1_bundle.json",
    );
    let bundle: Bundle = serde_json::from_slice(&fs::read(path)?)?;
    let mut checked = 0;
    for w in &bundle.worlds {
        let p = &w.packet;
        let e0 = GenEngine::build_v3(&p.passages, p.multi_field, V3Config::v3_ab())
            .map_err(anyhow::Error::msg)?;
        let mut w0 = e0.workspace();
        for arm in arms() {
            let e =
                GenEngine::build_v3(&p.passages, p.multi_field, arm).map_err(anyhow::Error::msg)?;
            let mut ws = e.workspace();
            for q in &p.queries {
                let qp = QueryPlan {
                    query: &q.text,
                    pool: CandidatePoolPolicy::LegacyForMenuDepth(p.primary_depth),
                    menu_depth: p.primary_depth,
                    budget: DeliveryBudget {
                        items: p.item_budget,
                        bytes: p.byte_budget,
                        tokens: p.token_budget,
                    },
                };
                let first = e
                    .run(
                        qp,
                        &mut ws,
                        &q.witness_alternatives,
                        &q.semantic_foils,
                        &mut TelemetryOff,
                    )
                    .map_err(anyhow::Error::msg)?
                    .packed_ids()
                    .to_vec();
                let d = e.v3_diagnostics(&ws);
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
                let again = e
                    .run(
                        qp,
                        &mut ws,
                        &q.witness_alternatives,
                        &q.semantic_foils,
                        &mut TelemetryOff,
                    )
                    .map_err(anyhow::Error::msg)?
                    .packed_ids()
                    .to_vec();
                ensure!(first == again, "non-deterministic {}", q.query_id);
                if arm.entropy.is_some_and(|a| a.is_additive()) {
                    let mut a = Vec::new();
                    let mut b = Vec::new();
                    e.acquire_score(qp, &mut ws, &mut TelemetryOff)
                        .map_err(anyhow::Error::msg)?
                        .candidate_snapshot_into(&mut a);
                    e0.acquire_score(qp, &mut w0, &mut TelemetryOff)
                        .map_err(anyhow::Error::msg)?
                        .candidate_snapshot_into(&mut b);
                    let mut ia: Vec<u64> = a.iter().map(|x| x.0).collect();
                    let mut ib: Vec<u64> = b.iter().map(|x| x.0).collect();
                    ia.sort_unstable();
                    ib.sort_unstable();
                    ensure!(
                        ia == ib,
                        "{}: additive arm changed the E0 structural pool {}",
                        arm.label,
                        q.query_id
                    );
                }
                checked += 1;
            }
        }
    }
    assert_eq!(checked, 5 * 1_200);
    Ok(())
}
