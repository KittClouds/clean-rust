use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;

use anyhow::{ensure, Context, Result};
use gen_engine::direct_runtime::{CandidatePoolPolicy, DenseIndex, DenseScratch};
use gen_engine::engine::TemporalMode;
use gen_engine::{AtlasPacket, FrozenProfile, MechanismId, StageTelemetry};
use serde::{Deserialize, Serialize};

const DEFAULT_INPUT: &str = "experiments/genesis-gen-04/developmental-inputs/gen04-dev-v02-mechanism-discrimination-20261129/track1_bundle.json";
const DEFAULT_OUTPUT: &str =
    "experiments/genesis-gen-04/gen-engine/results/ARMORFORGE_STAGE0_M05_M01_DIAGNOSTIC_V02.json";

#[derive(Deserialize)]
struct Bundle {
    schema: String,
    independent_of_gen00_to_gen03: bool,
    no_passive_enrichment_applied: bool,
    worlds: Vec<World>,
}

#[derive(Deserialize)]
struct World {
    world_id: String,
    group_axis: String,
    novelty_stratum: String,
    packet: AtlasPacket,
}

struct ArmRuntime {
    index: DenseIndex,
    scratch: DenseScratch,
    menu: Vec<u64>,
    packed: Vec<u64>,
}

#[derive(Clone)]
struct Observation {
    pool: Vec<(u64, u64)>,
    menu: Vec<u64>,
    packed: Vec<u64>,
    complete: bool,
    m05_evaluated: u32,
    m05_triggered: u32,
    m05_score_changes: u32,
    m05_score_delta_sum: f64,
}

#[derive(Default, Clone, Serialize)]
struct ComparisonSummary {
    matched_query_pairs: u64,
    candidate_membership_changed: u64,
    candidate_order_changed: u64,
    candidate_scores_changed: u64,
    menu_changed: u64,
    packed_order_changed: u64,
    delivery_status_changed: u64,
    delivery_improved: u64,
    delivery_regressed: u64,
}

#[derive(Default, Clone, Serialize)]
struct MechanismUsage {
    evaluated_configurations: u64,
    configurations_triggered: u64,
    trigger_events: u64,
    output_change_events: u64,
    signed_score_delta_sum: f64,
}

#[derive(Default, Clone, Serialize)]
struct FactorialSummary {
    m05_2_fixed_pack_parameters: ComparisonSummary,
    alpha_fixed_m05_beta: ComparisonSummary,
    beta_fixed_m05_alpha: ComparisonSummary,
    m05_pack_interaction_alpha: u64,
    m05_pack_interaction_beta: u64,
    alpha_beta_upstream_invariance_checks: u64,
    alpha_beta_upstream_invariance_failures: u64,
    staged_compatibility_checks: u64,
    staged_compatibility_failures: u64,
    m05_2_usage: MechanismUsage,
}

#[derive(Default, Serialize)]
struct CellSummary {
    cell_id: String,
    worlds: u64,
    queries: u64,
    m05_2: ComparisonSummary,
    alpha: ComparisonSummary,
    beta: ComparisonSummary,
}

#[derive(Serialize)]
struct Report {
    schema: &'static str,
    source_path: String,
    source_blake3: String,
    source_schema: String,
    source_worlds: usize,
    world_ids: Vec<String>,
    source_independent_of_gen00_to_gen03: bool,
    source_no_passive_enrichment: bool,
    queries: u64,
    arm_cells: usize,
    factorial: FactorialSummary,
    cells: Vec<CellSummary>,
    interpretation_boundary: &'static str,
}

fn same_members(a: &[(u64, u64)], b: &[(u64, u64)]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut left: Vec<u64> = a.iter().map(|x| x.0).collect();
    let mut right: Vec<u64> = b.iter().map(|x| x.0).collect();
    left.sort_unstable();
    right.sort_unstable();
    left == right
}

fn compare(a: &Observation, b: &Observation, summary: &mut ComparisonSummary) {
    summary.matched_query_pairs += 1;
    if !same_members(&a.pool, &b.pool) {
        summary.candidate_membership_changed += 1;
    }
    if a.pool.iter().map(|x| x.0).ne(b.pool.iter().map(|x| x.0)) {
        summary.candidate_order_changed += 1;
    }
    let scores_changed = a.pool.iter().any(|(id, score)| {
        b.pool
            .iter()
            .find(|(other, _)| other == id)
            .is_some_and(|(_, other_score)| other_score != score)
    });
    if scores_changed {
        summary.candidate_scores_changed += 1;
    }
    if a.menu != b.menu {
        summary.menu_changed += 1;
    }
    if a.packed != b.packed {
        summary.packed_order_changed += 1;
    }
    if a.complete != b.complete {
        summary.delivery_status_changed += 1;
        if !a.complete && b.complete {
            summary.delivery_improved += 1;
        } else if a.complete && !b.complete {
            summary.delivery_regressed += 1;
        }
    }
}

fn build_runtimes(packet: &AtlasPacket) -> Vec<ArmRuntime> {
    let mut arms = Vec::with_capacity(8);
    for m05_enabled in [false, true] {
        for alpha in [0.25, 0.10] {
            for beta in [0.25, 0.50] {
                let mut config = FrozenProfile::Pooled.config();
                config.m01_pack_alpha = Some(alpha);
                config.m01_pack_beta = Some(beta);
                if m05_enabled {
                    config.m05_passive_max_window = Some(6);
                    config.m05_voice_order_bonus = 0.85;
                }
                debug_assert_eq!(config.m06_meta_mode, TemporalMode::Disabled);
                let index = DenseIndex::build(&packet.passages, packet.multi_field, config);
                let scratch = index.new_scratch();
                arms.push(ArmRuntime {
                    index,
                    scratch,
                    menu: Vec::with_capacity(packet.primary_depth),
                    packed: Vec::with_capacity(packet.item_budget),
                });
            }
        }
    }
    arms
}

fn run_query(
    arm: &mut ArmRuntime,
    packet: &AtlasPacket,
    query: &gen_engine::AtlasQuery,
) -> Result<Observation> {
    let mut telemetry = StageTelemetry::default();
    let group_count = arm
        .index
        .acquire_score_into(
            &query.text,
            CandidatePoolPolicy::LegacyForMenuDepth(packet.primary_depth),
            &mut arm.scratch,
            &mut telemetry,
        )
        .map_err(anyhow::Error::msg)?;
    let pool: Vec<(u64, u64)> = arm
        .index
        .pool_scored_slice(&arm.scratch)
        .iter()
        .map(|&(score, internal)| (arm.index.ext_id(internal), score.to_bits()))
        .collect();
    arm.index.select_menu_into(
        group_count,
        packet.primary_depth,
        &mut arm.scratch,
        &mut arm.menu,
        &mut telemetry,
    );
    let summary = arm.index.pack_direct_into(
        &mut arm.scratch,
        group_count,
        &query.witness_alternatives,
        &query.semantic_foils,
        packet.item_budget,
        packet.byte_budget,
        packet.token_budget,
        &mut arm.packed,
    );
    Ok(Observation {
        pool,
        menu: arm.menu.clone(),
        packed: arm.packed.clone(),
        complete: summary.complete,
        m05_evaluated: telemetry.activity(MechanismId::M05_2Passive).evaluated,
        m05_triggered: telemetry.activity(MechanismId::M05_2Passive).triggered,
        m05_score_changes: telemetry.activity(MechanismId::M05_2Passive).output_changes,
        m05_score_delta_sum: telemetry
            .activity(MechanismId::M05_2Passive)
            .score_delta_sum,
    })
}

fn compare_all(observations: &[Observation; 8], out: &mut FactorialSummary) {
    let idx = |m05: usize, alpha: usize, beta: usize| m05 * 4 + alpha * 2 + beta;
    for alpha in 0..2 {
        for beta in 0..2 {
            compare(
                &observations[idx(0, alpha, beta)],
                &observations[idx(1, alpha, beta)],
                &mut out.m05_2_fixed_pack_parameters,
            );
        }
    }
    for m05 in 0..2 {
        for beta in 0..2 {
            compare(
                &observations[idx(m05, 0, beta)],
                &observations[idx(m05, 1, beta)],
                &mut out.alpha_fixed_m05_beta,
            );
        }
        for alpha in 0..2 {
            compare(
                &observations[idx(m05, alpha, 0)],
                &observations[idx(m05, alpha, 1)],
                &mut out.beta_fixed_m05_alpha,
            );
        }
    }
    for alpha in 0..2 {
        for beta in 0..2 {
            let activity = &observations[idx(1, alpha, beta)];
            out.m05_2_usage.evaluated_configurations += u64::from(activity.m05_evaluated > 0);
            out.m05_2_usage.configurations_triggered += u64::from(activity.m05_triggered > 0);
            out.m05_2_usage.trigger_events += u64::from(activity.m05_triggered);
            out.m05_2_usage.output_change_events += u64::from(activity.m05_score_changes);
            out.m05_2_usage.signed_score_delta_sum += activity.m05_score_delta_sum;
        }
    }
    for m05 in 0..2 {
        let first = &observations[idx(m05, 0, 0)];
        for alpha in 0..2 {
            for beta in 0..2 {
                if alpha != 0 || beta != 0 {
                    out.alpha_beta_upstream_invariance_checks += 1;
                    let item = &observations[idx(m05, alpha, beta)];
                    if first.pool != item.pool || first.menu != item.menu {
                        out.alpha_beta_upstream_invariance_failures += 1;
                    }
                }
            }
        }
    }
    for beta in 0..2 {
        let off_low = &observations[idx(0, 0, beta)].complete;
        let off_high = &observations[idx(0, 1, beta)].complete;
        let on_low = &observations[idx(1, 0, beta)].complete;
        let on_high = &observations[idx(1, 1, beta)].complete;
        if (off_low != on_low) != (off_high != on_high) {
            out.m05_pack_interaction_alpha += 1;
        }
    }
    for alpha in 0..2 {
        let off_low = &observations[idx(0, alpha, 0)].complete;
        let off_high = &observations[idx(0, alpha, 1)].complete;
        let on_low = &observations[idx(1, alpha, 0)].complete;
        let on_high = &observations[idx(1, alpha, 1)].complete;
        if (off_low != on_low) != (off_high != on_high) {
            out.m05_pack_interaction_beta += 1;
        }
    }
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let input = PathBuf::from(args.get(0).map(String::as_str).unwrap_or(DEFAULT_INPUT));
    let output = PathBuf::from(args.get(1).map(String::as_str).unwrap_or(DEFAULT_OUTPUT));
    let bytes = fs::read(&input)
        .with_context(|| format!("read exposed diagnostic bundle {}", input.display()))?;
    let bundle: Bundle =
        serde_json::from_slice(&bytes).context("parse exposed V02 developmental bundle")?;
    ensure!(
        bundle.schema == "genesis_gen.gen04_track1_world_bundle/v1",
        "unexpected development bundle schema"
    );
    ensure!(
        bundle.independent_of_gen00_to_gen03,
        "bundle provenance flag failed"
    );
    ensure!(
        bundle.no_passive_enrichment_applied,
        "passive enrichment boundary failed"
    );
    ensure!(!bundle.worlds.is_empty(), "empty world cohort");

    let mut factorial = FactorialSummary::default();
    let mut cells: BTreeMap<String, CellSummary> = BTreeMap::new();
    let mut query_count = 0_u64;
    let mut staged_compatibility_failures = 0_u64;
    let mut staged_compatibility_checks = 0_u64;

    for world in &bundle.worlds {
        let packet = &world.packet;
        let mut arms = build_runtimes(packet);
        let cell_id = format!("{}-{}", world.group_axis, world.novelty_stratum);
        let cell = cells.entry(cell_id.clone()).or_insert_with(|| CellSummary {
            cell_id,
            ..Default::default()
        });
        cell.worlds += 1;
        for query in &packet.queries {
            let mut observations: [Observation; 8] = std::array::from_fn(|_| Observation {
                pool: Vec::new(),
                menu: Vec::new(),
                packed: Vec::new(),
                complete: false,
                m05_evaluated: 0,
                m05_triggered: 0,
                m05_score_changes: 0,
                m05_score_delta_sum: 0.0,
            });
            for (i, arm) in arms.iter_mut().enumerate() {
                observations[i] = run_query(arm, packet, query)?;
                staged_compatibility_checks += 1;
                let mut compat_scratch = arm.index.new_scratch();
                let mut compat_menu = Vec::with_capacity(packet.primary_depth);
                arm.index
                    .search_into(
                        &query.text,
                        packet.primary_depth,
                        &mut compat_scratch,
                        &mut compat_menu,
                    )
                    .map_err(anyhow::Error::msg)?;
                let mut compat_pool = Vec::new();
                arm.index
                    .pool_scored_ids_into(&compat_scratch, &mut compat_pool);
                let staged_pool: Vec<u64> = observations[i].pool.iter().map(|x| x.0).collect();
                if staged_pool != compat_pool || observations[i].menu != compat_menu {
                    staged_compatibility_failures += 1;
                }
            }
            compare_all(&observations, &mut factorial);
            compare(&observations[0], &observations[4], &mut cell.m05_2);
            compare(&observations[0], &observations[2], &mut cell.alpha);
            compare(&observations[0], &observations[1], &mut cell.beta);
            cell.queries += 1;
            query_count += 1;
        }
    }

    factorial.staged_compatibility_checks = staged_compatibility_checks;
    factorial.staged_compatibility_failures = staged_compatibility_failures;
    let report = Report {
        schema: "gen_engine.stage0_m05_m01_factorial/v1",
        source_path: input.to_string_lossy().into_owned(),
        source_blake3: blake3::hash(&bytes).to_hex().to_string(),
        source_schema: bundle.schema,
        source_worlds: bundle.worlds.len(),
        world_ids: bundle.worlds.iter().map(|world| world.world_id.clone()).collect(),
        source_independent_of_gen00_to_gen03: bundle.independent_of_gen00_to_gen03,
        source_no_passive_enrichment: bundle.no_passive_enrichment_applied,
        queries: query_count,
        arm_cells: 8,
        factorial,
        cells: cells.into_values().collect(),
        interpretation_boundary: "Exposed synthetic Developmental V02 diagnostic only; not an independent qualification or a change to V02 results. M05.2 is compared at matched alpha/beta; alpha and beta are separately varied and checked for upstream invariance. The original V02 null contrasts and A3 lower-tail saturation remain preserved in their historical report.",
    };
    if let Some(parent) = output.parent() {
        fs::create_dir_all(parent)?;
    }
    let serialized = serde_json::to_vec_pretty(&report)?;
    fs::write(&output, serialized)?;
    println!("wrote {} for {} worlds / {} queries; staged parity {}/{} failed; upstream packing-invariance failures={}",
        output.display(), bundle.worlds.len(), query_count,
        staged_compatibility_failures, staged_compatibility_checks,
        report.factorial.alpha_beta_upstream_invariance_failures);
    Ok(())
}
