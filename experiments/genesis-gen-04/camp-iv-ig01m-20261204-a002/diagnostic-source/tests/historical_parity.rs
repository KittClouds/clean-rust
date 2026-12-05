#[allow(dead_code)]
#[path = "../../../../genesis-gen-03/crates/gen_03_flight/src/direct_runtime.rs"]
mod direct_runtime;
#[allow(dead_code)]
#[path = "../../../../genesis-gen-02/crates/gen_02_phase1/src/engine.rs"]
mod engine;
#[allow(dead_code)]
#[path = "../../../../genesis-gen-02/crates/gen_02_phase1/src/pack_eval.rs"]
mod pack_eval;

use std::fs;
use std::path::PathBuf;

use anyhow::{ensure, Result};
use gen_engine::direct_runtime::CandidatePoolPolicy;
use gen_engine::{DeliveryBudget, FrozenProfile, GenEngine, QueryPlan, TelemetryOff};
use serde::Deserialize;

#[derive(Deserialize)]
struct Bundle {
    schema: String,
    independent_of_gen00_to_gen03: bool,
    no_passive_enrichment_applied: bool,
    worlds: Vec<World>,
}

#[derive(Deserialize)]
struct NewBundle {
    worlds: Vec<NewWorld>,
}

#[derive(Deserialize)]
struct NewWorld {
    packet: gen_engine::AtlasPacket,
}

#[derive(Deserialize)]
struct World {
    packet: pack_eval::AtlasPacket,
}

fn historical_config(profile: FrozenProfile) -> engine::VariantConfig {
    let mut config = engine::VariantConfig::incumbent();
    config.id = profile.historical_arm_id().to_owned();
    config.family = "GENESIS_FROZEN_PROFILE".to_owned();
    match profile {
        FrozenProfile::Qps => {}
        FrozenProfile::Pooled => {
            config.m01_menu_lambda = Some(0.25);
            config.m01_pack_alpha = Some(0.25);
            config.m01_pack_beta = Some(0.25);
            config.m04_compound_alias_quality = Some(0.85);
            config.m06_text_stale_factor = Some(0.10);
        }
        FrozenProfile::Gen => {
            config.m01_menu_lambda = Some(0.25);
            config.m01_pack_alpha = Some(0.10);
            config.m01_pack_beta = Some(0.25);
            config.m04_compound_alias_quality = Some(0.85);
            config.m05_passive_max_window = Some(6);
            config.m05_voice_order_bonus = 0.85;
            config.m06_text_stale_factor = Some(0.10);
        }
        FrozenProfile::GenMeta => {
            config.m01_menu_lambda = Some(0.25);
            config.m01_pack_alpha = Some(0.25);
            config.m01_pack_beta = Some(0.25);
            config.m04_compound_alias_quality = Some(0.85);
            config.m05_passive_max_window = Some(6);
            config.m05_voice_order_bonus = 0.85;
            config.m06_meta_mode = engine::TemporalMode::HardFilter;
        }
        FrozenProfile::QpsMeta => config.m06_meta_mode = engine::TemporalMode::HardFilter,
        FrozenProfile::PooledMeta => {
            config.m01_menu_lambda = Some(0.25);
            config.m01_pack_alpha = Some(0.25);
            config.m01_pack_beta = Some(0.50);
            config.m04_compound_alias_quality = Some(0.85);
            config.m06_meta_mode = engine::TemporalMode::HardFilter;
        }
    }
    config
}

#[test]
fn all_six_profiles_match_original_gen03_on_exposed_v02_queries() -> Result<()> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let input = manifest.join("../developmental-inputs/gen04-dev-v02-mechanism-discrimination-20261129/track1_bundle.json");
    let source = fs::read(&input)?;
    let bundle: Bundle = serde_json::from_slice(&source)?;
    let new_bundle: NewBundle = serde_json::from_slice(&source)?;
    ensure!(bundle.schema == "genesis_gen.gen04_track1_world_bundle/v1");
    ensure!(bundle.independent_of_gen00_to_gen03);
    ensure!(bundle.no_passive_enrichment_applied);
    ensure!(bundle.worlds.len() == 120);
    ensure!(new_bundle.worlds.len() == bundle.worlds.len());

    let mut checks = 0_u64;
    let mut query_count = 0_u64;
    for (world, new_world) in bundle.worlds.iter().zip(&new_bundle.worlds) {
        let packet = &new_world.packet;
        for profile in FrozenProfile::ALL {
            let old_index = direct_runtime::DenseIndex::build(
                &world.packet.passages,
                world.packet.multi_field,
                historical_config(profile),
            );
            let new_engine = GenEngine::build(&packet.passages, packet.multi_field, profile);
            let mut old_scratch =
                direct_runtime::DenseScratch::with_capacity(world.packet.passages.len(), 512);
            let mut old_menu = Vec::with_capacity(world.packet.primary_depth);
            let mut old_packed = Vec::with_capacity(world.packet.item_budget);
            let mut new_workspace = new_engine.workspace();
            let mut telemetry = TelemetryOff;

            for (old_query, new_query) in world.packet.queries.iter().zip(&packet.queries) {
                let old_group_count = old_index
                    .search_into(
                        &old_query.text,
                        world.packet.primary_depth,
                        &mut old_scratch,
                        &mut old_menu,
                    )
                    .map_err(anyhow::Error::msg)?;
                let old_pool: Vec<(u64, f64)> = old_index
                    .pool_scored_slice(&old_scratch)
                    .iter()
                    .map(|&(score, internal)| (old_index.ext_id(internal), score))
                    .collect();
                let old_summary = old_index.pack_direct_into(
                    &mut old_scratch,
                    old_group_count,
                    &old_query.witness_alternatives,
                    &old_query.semantic_foils,
                    world.packet.item_budget,
                    world.packet.byte_budget,
                    world.packet.token_budget,
                    &mut old_packed,
                );

                let plan = QueryPlan {
                    query: &new_query.text,
                    pool: CandidatePoolPolicy::LegacyForMenuDepth(packet.primary_depth),
                    menu_depth: packet.primary_depth,
                    budget: DeliveryBudget {
                        items: packet.item_budget,
                        bytes: packet.byte_budget,
                        tokens: packet.token_budget,
                    },
                };
                let scored = new_engine
                    .acquire_score(plan, &mut new_workspace, &mut telemetry)
                    .map_err(anyhow::Error::msg)?;
                let mut new_pool = Vec::with_capacity(old_pool.len());
                scored.candidate_snapshot_into(&mut new_pool);
                ensure!(
                    old_pool == new_pool,
                    "candidate score/order mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                let selected = scored.select_menu(&mut telemetry);
                ensure!(
                    old_menu == selected.ids(),
                    "menu mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                let new_outcome = selected.pack(
                    &new_query.witness_alternatives,
                    &new_query.semantic_foils,
                    &mut telemetry,
                );
                ensure!(
                    old_packed == new_outcome.packed_ids(),
                    "packed IDs mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                ensure!(
                    old_summary.complete == new_outcome.summary.complete,
                    "delivery completeness mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                ensure!(
                    old_summary.used_bytes == new_outcome.summary.used_bytes,
                    "byte accounting mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                ensure!(
                    old_summary.used_tokens == new_outcome.summary.used_tokens,
                    "token accounting mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                ensure!(
                    old_summary.n_foils_packed == new_outcome.summary.n_foils_packed,
                    "foil count mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                ensure!(
                    old_summary.n_stale_packed == new_outcome.summary.n_stale_packed,
                    "stale count mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                ensure!(
                    old_summary.stale_evidence_excluded
                        == new_outcome.summary.stale_evidence_excluded,
                    "stale-exclusion result mismatch for {} / {}",
                    profile.as_str(),
                    new_query.query_id
                );
                checks += 1;
            }
            query_count += world.packet.queries.len() as u64;
        }
    }
    assert_eq!(query_count, 7_200);
    assert_eq!(checks, 7_200);
    Ok(())
}
