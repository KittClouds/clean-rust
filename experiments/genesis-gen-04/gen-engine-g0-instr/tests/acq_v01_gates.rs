//! GEN Engineering Flight 01 · GEN-ACQ v01 — Gate 1 invariants.
//!
//! These tests guard the descendant's containment and its declared mathematical invariants.
//! They do not measure retrieval quality (Gate 2) or regression behaviour (Gate 3).

use std::fs;
use std::path::PathBuf;

use anyhow::{ensure, Result};
use gen_engine::{
    AcqV01Config, AtlasPacket, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine,
    PassageRecord, QueryPlan, StemConfig, StemWinnerPolicy, TelemetryOff,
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

fn v02_bundle() -> Result<Bundle> {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(
        "../developmental-inputs/gen04-dev-v02-mechanism-discrimination-20261129/track1_bundle.json",
    );
    Ok(serde_json::from_slice(&fs::read(path)?)?)
}

fn plan_for<'a>(packet: &AtlasPacket, text: &'a str) -> QueryPlan<'a> {
    QueryPlan {
        query: text,
        pool: CandidatePoolPolicy::LegacyForMenuDepth(packet.primary_depth),
        menu_depth: packet.primary_depth,
        budget: DeliveryBudget {
            items: packet.item_budget,
            bytes: packet.byte_budget,
            tokens: packet.token_budget,
        },
    }
}

#[derive(Debug, PartialEq)]
struct Observation {
    pool: Vec<(u64, f64)>,
    menu: Vec<u64>,
    packed: Vec<u64>,
    complete: bool,
    used_bytes: usize,
}

fn observe(
    engine: &GenEngine,
    packet: &AtlasPacket,
    q: &gen_engine::AtlasQuery,
) -> Result<Observation> {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let plan = plan_for(packet, &q.text);
    let scored = engine
        .acquire_score(plan, &mut ws, &mut off)
        .map_err(anyhow::Error::msg)?;
    let mut pool = Vec::new();
    scored.candidate_snapshot_into(&mut pool);
    let selected = scored.select_menu(&mut off);
    let menu = selected.ids().to_vec();
    let out = selected.pack(&q.witness_alternatives, &q.semantic_foils, &mut off);
    Ok(Observation {
        pool,
        menu,
        packed: out.packed_ids().to_vec(),
        complete: out.summary.complete,
        used_bytes: out.summary.used_bytes,
    })
}

/// The descendant surface with every operator disabled must reproduce its frozen parent
/// bit-for-bit. This proves the GEN-ACQ branch itself (group construction, weights,
/// admission, rank key) introduces no drift before any operator is switched on.
#[test]
fn operator_free_descendant_reproduces_frozen_gen_and_gen_meta_on_v02() -> Result<()> {
    let bundle = v02_bundle()?;
    let mut checks = 0_u32;
    for base in [FrozenProfile::Gen, FrozenProfile::GenMeta] {
        for world in &bundle.worlds {
            let p = &world.packet;
            let frozen = GenEngine::build(&p.passages, p.multi_field, base);
            let parent = GenEngine::build_acq(
                &p.passages,
                p.multi_field,
                AcqV01Config::parent(base, "PARENT"),
            )
            .map_err(anyhow::Error::msg)?;
            for q in &p.queries {
                let a = observe(&frozen, p, q)?;
                let b = observe(&parent, p, q)?;
                ensure!(a == b, "{} parent drift on {}", base.as_str(), q.query_id);
                checks += 1;
            }
        }
    }
    assert_eq!(checks, 2_400);
    Ok(())
}

fn passage(id: u64, title: &str, text: &str) -> PassageRecord {
    PassageRecord {
        id,
        title: title.into(),
        text: text.into(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn exhaustive_plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::Exhaustive,
        menu_depth: 24,
        budget: DeliveryBudget {
            items: 24,
            bytes: 1 << 20,
            tokens: None,
        },
    }
}

fn tiers(engine: &GenEngine, query: &str) -> (Vec<(u64, f64, u8)>, gen_engine::AcqCounters) {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let scored = engine
        .acquire_score(exhaustive_plan(query), &mut ws, &mut off)
        .expect("query accepted");
    let mut out = Vec::new();
    scored.candidate_tiers_into(&mut out);
    (out, scored.acq_counters())
}

fn assert_tier_order(pool: &[(u64, f64, u8)]) {
    let first_t2 = pool.iter().position(|x| x.2 == 1).unwrap_or(pool.len());
    assert!(
        pool[first_t2..].iter().all(|x| x.2 == 1),
        "a Tier-1 candidate ranks below a Tier-2 candidate: {pool:?}"
    );
}

/// Every Tier-2 candidate ranks strictly below every Tier-1 candidate in the scored pool,
/// on every V02 query and on a backfill-forcing synthetic corpus.
#[test]
fn tier2_backfill_never_precedes_tier1_in_the_rank_key() -> Result<()> {
    let bundle = v02_bundle()?;
    let mut backfilled_queries = 0_u32;
    for world in &bundle.worlds {
        let p = &world.packet;
        let engine = GenEngine::build_acq(&p.passages, p.multi_field, AcqV01Config::gen_acq_v01())
            .map_err(anyhow::Error::msg)?;
        for q in &p.queries {
            let (pool, counters) = tiers(&engine, &q.text);
            assert_tier_order(&pool);
            backfilled_queries += u32::from(counters.tier2_backfilled > 0);
        }
    }
    // Synthetic, M07.1b isolated (unweighted coverage): the rare identifier is matched by one
    // document whose coverage (1/7) sits below the floor, while two documents clear it.
    let docs = vec![
        passage(1, "", "alpha beta gamma delta epsilon zeta report"),
        passage(2, "", "alpha beta gamma delta epsilon zeta summary"),
        passage(3, "", "the fastdocguardindex appendix"),
        passage(4, "", "the unrelated appendix"),
    ];
    let mut backfill_only = AcqV01Config::gen_acq_v01();
    backfill_only.idf_coverage = None;
    let engine = GenEngine::build_acq(&docs, false, backfill_only).unwrap();
    let (pool, counters) = tiers(
        &engine,
        "alpha beta gamma delta epsilon zeta fastdocguardindex",
    );
    assert_tier_order(&pool);
    assert_eq!(counters.tier2_backfilled, 1, "{pool:?}");
    assert_eq!(pool.last().map(|x| (x.0, x.2)), Some((3, 1)));
    assert!(
        backfilled_queries + counters.tier2_backfilled > 0,
        "test must not be vacuous"
    );
    Ok(())
}

/// A query whose matched evidence is only ubiquitous terms yields no backfill
/// (corpus-absent stopword flood guard).
#[test]
fn stopword_only_evidence_is_never_backfilled() {
    let docs: Vec<PassageRecord> = (1..=8)
        .map(|i| {
            passage(
                i,
                "",
                &format!("the record of item {i} is stored in the archive"),
            )
        })
        .collect();
    let engine = GenEngine::build_acq(&docs, false, AcqV01Config::gen_acq_v01()).unwrap();
    let (pool, counters) = tiers(&engine, "the of zyxquux plorbinator wibblecore");
    assert_eq!(counters.tier2_backfilled, 0);
    assert!(pool.iter().all(|x| x.2 == 0));
    assert_eq!(counters.oov_groups, 3);
    assert!(counters.unmet_oov_demand > 0.9);
    assert_eq!(counters.backfill_df_suppressed, 8);
}

/// Existential rarity: a document matching a rare identifier AND a ubiquitous word is
/// eligible (a universal condition would wrongly reject it because of `the`).
#[test]
fn rarity_eligibility_is_existential_not_universal() {
    let mut docs: Vec<PassageRecord> = (1..=8)
        .map(|i| passage(i, "", &format!("the filler record {i}")))
        .collect();
    docs.push(passage(9, "", "the fastdocguardindex overhead note"));
    let engine = GenEngine::build_acq(&docs, false, AcqV01Config::gen_acq_v01()).unwrap();
    let (pool, counters) = tiers(
        &engine,
        "the fastdocguardindex zyxquux plorbinator wibblecore frobnitz quanzle",
    );
    let hit = pool.iter().find(|x| x.0 == 9);
    assert_eq!(
        hit.map(|x| x.2),
        Some(1),
        "admitted by Tier-2: {pool:?} {counters:?}"
    );
    assert!(
        pool.iter().all(|x| x.0 == 9),
        "filler docs match only `the`: {pool:?}"
    );
}

fn rank_of(engine: &GenEngine, query: &str, id: u64) -> Option<usize> {
    let (pool, _) = tiers(engine, query);
    pool.iter().position(|x| x.0 == id)
}

/// `a_bc` vs `ab_c`: identity keys preserve segment boundaries in both orientations.
#[test]
fn compound_identity_never_merges_distinct_segment_boundaries() {
    let mut docs = vec![
        passage(1, "", "the token a_bc appears here"),
        passage(2, "", "the token ab_c appears here"),
    ];
    docs.extend((10..16).map(|i| passage(i, "", &format!("unrelated filler text {i}"))));
    let engine = GenEngine::build_acq(&docs, false, AcqV01Config::gen_acq_v01()).unwrap();
    for (query, target, foil) in [("token a_bc", 1, 2), ("token ab_c", 2, 1)] {
        let (pool, _) = tiers(&engine, query);
        assert_eq!(pool.first().map(|x| x.0), Some(target), "{query}: {pool:?}");
        let t = pool.iter().find(|x| x.0 == target).unwrap();
        if let Some(f) = pool.iter().find(|x| x.0 == foil) {
            assert!(
                t.1 > f.1,
                "{query}: target-minus-foil margin must be positive"
            );
        }
    }
}

/// Contiguous identity outranks scattered overlap, across separators.
#[test]
fn contiguous_compound_identity_outranks_scattered_fragments() {
    let docs = vec![
        passage(
            3,
            "",
            "worker checkpoint-seal-v3 crashed during compaction flush",
        ),
        passage(
            4,
            "",
            "worker checkpoint_seal_v3 crashed during compaction flush",
        ),
        passage(
            5,
            "",
            "worker checkpoint-init-v3 crashed during compaction; seal pending",
        ),
        passage(6, "", "unrelated maintenance window notes"),
    ];
    let engine = GenEngine::build_acq(&docs, false, AcqV01Config::gen_acq_v01()).unwrap();
    for q in [
        "compaction crash for checkpoint-seal-v3",
        "compaction crash for checkpoint_seal_v3",
    ] {
        let r3 = rank_of(&engine, q, 3).expect("hyphen surface admitted");
        let r4 = rank_of(&engine, q, 4).expect("underscore surface admitted");
        let r5 = rank_of(&engine, q, 5).unwrap_or(usize::MAX);
        assert!(r3 < r5 && r4 < r5, "{q}: {r3} {r4} {r5}");
    }
}

/// Protected identifiers are never inflected; ordinary words are, symmetrically.
#[test]
fn inflection_respects_protected_source_spans() {
    let docs = vec![
        passage(1, "", "FastDocGuardIndexes are rebuilt nightly"),
        passage(2, "", "the scheduler skips stale requests"),
        passage(3, "", "checkpoint_seal_v3s archive"),
    ];
    let engine = GenEngine::build_acq(&docs, false, AcqV01Config::gen_acq_v01()).unwrap();
    let (pool, c) = tiers(&engine, "FastDocGuardIndex");
    assert!(
        pool.iter().all(|x| x.0 != 1),
        "CamelCase identifier must not be inflected"
    );
    assert_eq!(c.stem_hits, 0);
    let (pool, c) = tiers(&engine, "why does the scheduler skip a stale request");
    assert!(pool.iter().any(|x| x.0 == 2));
    assert!(c.stem_hits >= 2, "skip/skips and request/requests: {c:?}");
    let (_, c) = tiers(&engine, "checkpoint_seal_v3");
    assert_eq!(c.stem_hits, 0);
}

/// Literal-first policy never lets an inflection key displace an exact literal winner.
#[test]
fn literal_first_policy_never_displaces_a_literal() -> Result<()> {
    let bundle = v02_bundle()?;
    let mut cfg = AcqV01Config::gen_acq_v01();
    cfg.stem = Some(StemConfig {
        quality: 0.80,
        policy: StemWinnerPolicy::LiteralFirst,
    });
    for world in bundle.worlds.iter().take(40) {
        let p = &world.packet;
        let engine =
            GenEngine::build_acq(&p.passages, p.multi_field, cfg).map_err(anyhow::Error::msg)?;
        for q in &p.queries {
            let (_, c) = tiers(&engine, &q.text);
            ensure!(c.stem_over_literal == 0, "{}", q.query_id);
        }
    }
    Ok(())
}

// ------------------------------------------------------------------------------------------
// GEN-ACQ v02 (OWNER:GO bounded corrective flight) invariants
// ------------------------------------------------------------------------------------------

/// Whole-identifier transport: siblings sharing segments earn no credit for the concept group,
/// while separator and CamelCase notations of the same identifier still correspond.
#[test]
fn v02_whole_identifier_transport_blocks_siblings_and_keeps_camelcase_bridge() {
    let mut docs = vec![
        passage(1, "", "phase alpha subsea-node-0-0 binds the link"),
        passage(2, "", "phase alpha subsea-node-0-1 binds the link"),
        passage(3, "", "sensor00104Unit setting marked blue"),
        passage(4, "", "sensor00104 setting marked blue"),
    ];
    docs.extend((10..16).map(|i| passage(i, "", &format!("unrelated filler text {i}"))));
    let engine = GenEngine::build_acq(&docs, false, AcqV01Config::gen_acq_v02()).unwrap();
    let (pool, c) = tiers(&engine, "subsea_node_0_0");
    assert_eq!(
        pool.iter().map(|x| x.0).collect::<Vec<_>>(),
        vec![1],
        "{pool:?} {c:?}"
    );
    let (pool, _) = tiers(&engine, "sensor00104_unit setting blue");
    assert_eq!(
        pool.first().map(|x| x.0),
        Some(3),
        "CamelCase witness must win: {pool:?}"
    );
    let s3 = pool.iter().find(|x| x.0 == 3).unwrap().1;
    if let Some(s4) = pool.iter().find(|x| x.0 == 4) {
        assert!(s3 > s4.1);
    }
}

/// A query with no observable group yields an explicit zero-visible marker and no evidence.
#[test]
fn v02_zero_visible_query_manufactures_nothing() {
    let docs: Vec<PassageRecord> = (1..=6)
        .map(|i| passage(i, "", &format!("ordinary record {i} text")))
        .collect();
    let engine = GenEngine::build_acq(&docs, false, AcqV01Config::gen_acq_v02()).unwrap();
    let (pool, c) = tiers(&engine, "zyxquux plorbinator wibblecore");
    assert!(pool.is_empty());
    assert_eq!(c.zero_visible_query, 1);
    assert_eq!(c.tier2_backfilled, 0);
    assert!(c.unmet_oov_demand > 0.99);
}

/// Bounded backfill: Tier-2 never exceeds max(0, min(10, K_target) - K1) and never precedes
/// Tier 1 on any V02 query; the visible-coverage gate is active.
#[test]
fn v02_backfill_is_bounded_and_ordered_on_v02() -> Result<()> {
    let bundle = v02_bundle()?;
    for world in &bundle.worlds {
        let p = &world.packet;
        let engine = GenEngine::build_acq(&p.passages, p.multi_field, AcqV01Config::gen_acq_v02())
            .map_err(anyhow::Error::msg)?;
        for q in &p.queries {
            let (pool, c) = tiers(&engine, &q.text);
            assert_tier_order(&pool);
            let k1 = c.tier1_admitted as usize;
            ensure!(
                (c.tier2_backfilled as usize) <= 10_usize.saturating_sub(k1),
                "{}: K1={k1} T2={}",
                q.query_id,
                c.tier2_backfilled
            );
        }
    }
    let docs = vec![
        passage(1, "", "alpha beta gamma delta epsilon zeta report"),
        passage(2, "", "the fastdocguardindex appendix"),
        passage(3, "", "the unrelated appendix"),
        passage(4, "", "other unrelated appendix"),
    ];
    let mut backfill_only = AcqV01Config::parent(FrozenProfile::Gen, "B");
    backfill_only.tier2 = Some(gen_engine::acq_v01::TIER2_V02);
    let engine = GenEngine::build_acq(&docs, false, backfill_only).unwrap();
    let (pool, c) = tiers(
        &engine,
        "alpha beta gamma delta epsilon zeta fastdocguardindex",
    );
    assert_tier_order(&pool);
    assert!(c.tier2_backfilled as usize <= 10_usize.saturating_sub(c.tier1_admitted as usize));
    Ok(())
}
