use crate::alloc_audit::{with_alloc_audit, AllocStats};
use crate::auditor::{family_active_utility, FamilyEndpoints};
use crate::direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
use crate::frozen_arms::{locked_v02_1_contenders, verify_locked_contenders, LockedContender};
use crate::pack_eval::{
    alternative_satisfied_by_ids, compute_ir, minimum_feasible_alt, passage_tokens_count,
    AtlasPacket, PassageRecord,
};
use crate::packet_validation::validate_atlas_packet;
use crate::reporting::{self, RegimeSummary, ResourceGateSummary, SemanticGuardSummary};
use crate::status::classify_status;
use crate::timing::{measure_interleaved_latency, InterleavedTiming};
use crate::track2::{
    self, AiExploratoryRankingMetrics, Track2AiExploratoryQualification, Track2Bundle,
};
use anyhow::{ensure, Context, Result};
use genesis_gen04_descriptive_v01 as estimands;
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

pub const RESOURCE_REGIMES: [(&str, usize, usize, usize); 6] = [
    ("NominalPrimary", 24, 32_768, 1_500),
    ("Loose", 32, 65_536, 3_000),
    ("Tight", 8, 8_192, 600),
    ("ByteStress", 24, 16_384, 1_500),
    ("TokenStress", 24, 32_768, 600),
    ("ItemStress", 6, 32_768, 1_500),
];

#[derive(Clone, Debug, Deserialize)]
pub struct Track1Bundle {
    pub schema: String,
    pub independent_of_gen00_to_gen03: bool,
    pub no_passive_enrichment_applied: bool,
    pub worlds: Vec<WorldInput>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct WorldInput {
    pub world_id: String,
    pub generator_template_id: String,
    pub group_axis: String,
    pub novelty_stratum: String,
    pub packet: AtlasPacket,
}

#[derive(Clone, Debug, Serialize)]
pub struct QueryCase {
    pub track: String,
    pub world_id: String,
    pub group_axis: String,
    pub novelty_stratum: String,
    pub arm_id: String,
    pub bracket: String,
    pub regime: String,
    pub query_id: String,
    pub family_id: String,
    pub status: String,
    pub requested_item_budget: usize,
    pub byte_budget: usize,
    pub token_budget: Option<usize>,
    pub returned_menu_count: usize,
    pub candidate_pool_count: usize,
    pub required_witness_alternatives: Vec<Vec<u64>>,
    pub corpus_witness_available: bool,
    pub pool_complete_set_acquired: bool,
    pub menu_complete_set: bool,
    pub budget_feasible: bool,
    pub complete_delivery: bool,
    pub used_bytes: usize,
    pub used_tokens: usize,
    pub foil_packed: bool,
    pub stale_evidence_excluded: bool,
    pub ndcg_at_10: f64,
    pub witness_minus_foil_score: Option<f64>,
    pub d4_non_agentive_by_checked: bool,
    pub d4_non_agentive_by_false_inversion: bool,
    pub d4_meta_policy_checked: bool,
    pub d4_meta_policy_false_demotion: bool,
    pub query_latency_ns: u64,
    pub returned_menu_ids: Vec<u64>,
    pub packed_passage_ids: Vec<u64>,
    pub human_ranking: Option<serde_json::Value>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ai_exploratory_ranking: Option<AiExploratoryRankingMetrics>,
}

#[derive(Clone, Debug, Serialize)]
pub struct ArmResourceTelemetry {
    pub track: String,
    pub world_id: String,
    pub arm_id: String,
    pub bracket: String,
    pub regime: String,
    pub p95_query_latency_us: Option<f64>,
    pub per_query_ids: Vec<String>,
    pub per_query_median_latency_ns: Vec<u64>,
    pub timing_sweeps: usize,
    pub index_bytes: usize,
    pub full_operation_allocations: AllocStats,
    pub direct_pack_checks: usize,
    pub direct_pack_alloc_calls: usize,
    pub direct_pack_realloc_calls: usize,
    pub warm_scratch_growth_queries: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct CampaignReport {
    pub schema: &'static str,
    pub disposition: &'static str,
    pub track1_descriptive: estimands::DescriptiveReport,
    pub track1_cases: Vec<QueryCase>,
    pub track2_ai_exploratory_qualification: Track2AiExploratoryQualification,
    pub track2_cases: Vec<QueryCase>,
    pub resource_telemetry: Vec<ArmResourceTelemetry>,
    pub regime_summaries: Vec<RegimeSummary>,
    pub resource_gate_summaries: Vec<ResourceGateSummary>,
    pub semantic_guard_summaries: Vec<SemanticGuardSummary>,
    pub frozen_contender_identity: Vec<crate::frozen_arms::VerifiedContenderManifestRow>,
    pub inferential_classifications_emitted: bool,
}

#[derive(Default, Clone)]
struct FamilyAccum {
    n: usize,
    complete: usize,
    ndcg: f64,
    stale_excluded: usize,
    foils: usize,
    sensitivity: BTreeMap<String, Vec<bool>>,
}

#[derive(Clone)]
struct PacketRun {
    cases: Vec<QueryCase>,
    families: BTreeMap<String, FamilyEndpoints>,
    telemetry: ArmResourceTelemetry,
}

pub fn verify_bundle_metadata(track1: &Track1Bundle, track2: &Track2Bundle) -> Result<()> {
    ensure!(
        track1.schema == "genesis_gen.gen04_track1_world_bundle/v1",
        "TRACK1_SCHEMA_MISMATCH"
    );
    ensure!(
        track1.independent_of_gen00_to_gen03,
        "TRACK1_INDEPENDENCE_ASSERTION_FAILED"
    );
    ensure!(
        track1.no_passive_enrichment_applied,
        "TRACK1_PASSIVE_ENRICHMENT_ASSERTION_FAILED"
    );
    ensure!(track1.worlds.len() == 120, "TRACK1_WORLD_COUNT_NOT_120");
    let mut world_ids = BTreeSet::new();
    let mut template_ids = BTreeSet::new();
    let mut packet_ids = BTreeSet::new();
    let mut query_ids = BTreeSet::new();
    let mut groups = BTreeMap::<String, usize>::new();
    let mut novelties = BTreeMap::<String, usize>::new();
    let mut cells = BTreeMap::<(String, String), usize>::new();
    for world in &track1.worlds {
        ensure!(
            !world.world_id.trim().is_empty() && world_ids.insert(&world.world_id),
            "EMPTY_OR_DUPLICATE_WORLD_ID"
        );
        ensure!(
            !world.generator_template_id.trim().is_empty()
                && template_ids.insert(&world.generator_template_id),
            "EMPTY_OR_REUSED_TEMPLATE_ID"
        );
        ensure!(
            estimands::GROUPS.contains(&world.group_axis.as_str()),
            "UNKNOWN_WORLD_GROUP:{}",
            world.group_axis
        );
        ensure!(
            estimands::NOVELTIES.contains(&world.novelty_stratum.as_str()),
            "UNKNOWN_WORLD_NOVELTY:{}",
            world.novelty_stratum
        );
        ensure!(
            !world.packet.queries.is_empty(),
            "WORLD_WITHOUT_QUERIES:{}",
            world.world_id
        );
        ensure!(
            packet_ids.insert(world.packet.packet_id.as_str()),
            "DUPLICATE_TRACK1_PACKET_ID:{}",
            world.packet.packet_id
        );
        validate_atlas_packet(&world.packet)?;
        ensure!(
            world.packet.primary_depth == 24,
            "TRACK1_PRIMARY_DEPTH_NOT_24:{}",
            world.world_id
        );
        ensure!(
            world.packet.depths.contains(&24) && world.packet.depths.contains(&32),
            "TRACK1_DEPTHS_24_32_MISSING:{}",
            world.world_id
        );
        ensure!(
            world.packet.item_budget == 24
                && world.packet.byte_budget == 32_768
                && world.packet.token_budget == Some(1_500),
            "TRACK1_BASE_BUDGET_MISMATCH:{}",
            world.world_id
        );
        let mut world_query_ids = BTreeSet::new();
        for query in &world.packet.queries {
            ensure!(
                !query.family_id.trim().is_empty(),
                "QUERY_WITHOUT_FAMILY:{}",
                query.query_id
            );
            ensure!(
                world_query_ids.insert(query.query_id.as_str()),
                "DUPLICATE_QUERY_ID_IN_WORLD:{}",
                query.query_id
            );
            ensure!(
                query_ids.insert(query.query_id.as_str()),
                "DUPLICATE_QUERY_ID_ACROSS_TRACK1:{}",
                query.query_id
            );
            ensure!(
                query.axis == world.group_axis,
                "QUERY_WORLD_GROUP_MISMATCH:{}",
                query.query_id
            );
        }
        *groups.entry(world.group_axis.clone()).or_default() += 1;
        *novelties.entry(world.novelty_stratum.clone()).or_default() += 1;
        *cells
            .entry((world.group_axis.clone(), world.novelty_stratum.clone()))
            .or_default() += 1;
    }
    for group in estimands::GROUPS {
        ensure!(
            groups.get(group).copied().unwrap_or(0) == 20,
            "GROUP_WORLD_COUNT_NOT_20:{group}"
        );
    }
    for novelty in estimands::NOVELTIES {
        ensure!(
            novelties.get(novelty).copied().unwrap_or(0) == 40,
            "NOVELTY_WORLD_COUNT_NOT_40:{novelty}"
        );
    }
    ensure!(cells.len() == 18, "CROSSED_CELL_COUNT_NOT_18");
    let min = cells.values().copied().min().unwrap_or(0);
    let max = cells.values().copied().max().unwrap_or(0);
    ensure!(
        max.saturating_sub(min) <= 1,
        "CROSSED_CELL_IMBALANCE:{min}:{max}"
    );

    track2::validate_bundle(track2)
}

pub fn verify_frozen_arms() -> Result<Vec<crate::frozen_arms::VerifiedContenderManifestRow>> {
    let rows = verify_locked_contenders()?;
    let expected = [
        "OPT-DEV-ORD",
        "OPT-DEV-POOLED",
        "OPT-GEN",
        "OPT-DEV-ORD+META",
        "OPT-DEV-POOLED+META",
        "OPT-GEN+META",
    ];
    ensure!(rows.len() == expected.len(), "FROZEN_ARM_COUNT_MISMATCH");
    for (row, name) in rows.iter().zip(expected) {
        ensure!(
            row.arm_id == name,
            "FROZEN_ARM_ORDER_OR_ID_MISMATCH:{}",
            row.arm_id
        );
    }
    Ok(rows)
}

pub fn execute_descriptive(track1: &Track1Bundle, track2: &Track2Bundle) -> Result<CampaignReport> {
    verify_bundle_metadata(track1, track2)?;
    let contender_rows = verify_frozen_arms()?;
    let arms = locked_v02_1_contenders();
    let mut outcome_worlds = Vec::with_capacity(track1.worlds.len());
    let mut all_cases = Vec::new();
    let mut telemetry = Vec::new();

    for world in &track1.worlds {
        let mut primary_by_arm: BTreeMap<String, BTreeMap<String, FamilyEndpoints>> =
            BTreeMap::new();
        for regime in RESOURCE_REGIMES {
            let timing = measure_interleaved_latency(&world.packet, &arms, regime)?;
            let mut arm_order: Vec<usize> = (0..arms.len()).collect();
            let rotation = world
                .world_id
                .bytes()
                .fold(0usize, |acc, b| acc.wrapping_add(b as usize))
                % arms.len();
            arm_order.rotate_left(rotation);
            for arm_index in arm_order {
                let arm = &arms[arm_index];
                let mut run = evaluate_packet(
                    "TRACK_I",
                    &world.world_id,
                    &world.group_axis,
                    &world.novelty_stratum,
                    &world.packet,
                    arm,
                    regime,
                )?;
                apply_timing(
                    &mut run,
                    timing
                        .get(arm.arm_id)
                        .context("missing interleaved Track I timing")?,
                );
                if regime.0 == "NominalPrimary" {
                    primary_by_arm.insert(arm.arm_id.to_string(), run.families.clone());
                }
                all_cases.extend(run.cases);
                telemetry.push(run.telemetry);
            }
        }
        outcome_worlds.push(build_world_outcome(world, &primary_by_arm)?);
    }

    let outcome_data = estimands::OutcomeDataset {
        schema: "genesis_gen.gen04_descriptive_outcomes/v1".into(),
        independent_of_gen00_to_gen03: true,
        no_passive_enrichment_applied: true,
        worlds: outcome_worlds,
    };
    let track1_descriptive = estimands::analyze(&outcome_data).map_err(anyhow::Error::msg)?;

    let mut track2_cases = Vec::new();
    for regime in RESOURCE_REGIMES {
        let timing = measure_interleaved_latency(&track2.packet, &arms, regime)?;
        for arm in &arms {
            let mut run = evaluate_packet(
                "TRACK_II",
                "NATURAL_PROSE_60",
                "TRACK_II",
                "NATURAL_PROSE",
                &track2.packet,
                arm,
                regime,
            )?;
            apply_timing(
                &mut run,
                timing
                    .get(arm.arm_id)
                    .context("missing interleaved Track II timing")?,
            );
            track2_cases.extend(run.cases);
            telemetry.push(run.telemetry);
        }
    }
    let track2_ai_exploratory_qualification =
        track2::qualify_and_annotate(track2, &mut track2_cases)?;

    all_cases.append(&mut track2_cases);
    let regime_summaries = reporting::summarize_regimes(&all_cases);
    let resource_gate_summaries = reporting::summarize_resource_gates(&telemetry);
    let semantic_guard_summaries = reporting::summarize_semantic_guards(&all_cases);
    let track2_cases = all_cases
        .iter()
        .filter(|c| c.track == "TRACK_II")
        .cloned()
        .collect();
    let track1_cases = all_cases
        .iter()
        .filter(|c| c.track == "TRACK_I")
        .cloned()
        .collect();
    Ok(CampaignReport {
        schema: "genesis_gen.gen04_descriptive_ai_track2_campaign_report/v1",
        disposition: "DESCRIPTIVE_ONLY_PRIMARY_PACKAGE_FROZEN_BEFORE_RESIDUAL_ATLAS",
        track1_descriptive,
        track1_cases,
        track2_ai_exploratory_qualification,
        track2_cases,
        resource_telemetry: telemetry,
        regime_summaries,
        resource_gate_summaries,
        semantic_guard_summaries,
        frozen_contender_identity: contender_rows,
        inferential_classifications_emitted: false,
    })
}

fn evaluate_packet(
    track: &str,
    world_id: &str,
    group_axis: &str,
    novelty_stratum: &str,
    source_packet: &AtlasPacket,
    arm: &LockedContender,
    regime: (&str, usize, usize, usize),
) -> Result<PacketRun> {
    let mut packet = source_packet.clone();
    packet.item_budget = regime.1;
    packet.byte_budget = regime.2;
    packet.token_budget = Some(regime.3);
    let cfg = arm.state.to_variant_config(arm.bracket);
    let didx = DenseIndex::build(&packet.passages, packet.multi_field, cfg);
    let mut scratch = DenseScratch::with_capacity(packet.passages.len(), didx.n_rev_groups());
    let corpus: HashMap<u64, &PassageRecord> = packet.passages.iter().map(|p| (p.id, p)).collect();
    let tok_counts: HashMap<u64, usize> = packet
        .passages
        .iter()
        .map(|p| (p.id, passage_tokens_count(p)))
        .collect();
    let mut out_ids = Vec::with_capacity(packet.primary_depth.max(64));
    let mut scores_by_id = HashMap::with_capacity(packet.passages.len().min(256));
    let mut group_strengths = HashMap::with_capacity(packet.passages.len().min(256));
    let mut pool_ids = Vec::with_capacity(packet.passages.len().min(512));
    let mut out_packed = Vec::with_capacity(packet.item_budget.min(64));

    for query in &packet.queries {
        let _ = run_mode_e2e_one(
            ExecMode::DirectDenseScratch,
            &didx,
            &mut scratch,
            &query.text,
            &query.witness_alternatives,
            &query.semantic_foils,
            &corpus,
            &tok_counts,
            &packet,
            &mut out_ids,
            &mut scores_by_id,
            &mut group_strengths,
            &mut pool_ids,
            &mut out_packed,
        );
    }
    let warmed = scratch.alloc_snapshot();
    let mut cases = Vec::with_capacity(packet.queries.len());
    let mut accum = BTreeMap::<String, FamilyAccum>::new();
    let mut alloc_total = AllocStats::default();
    let mut direct_pack_alloc_calls = 0usize;
    let mut direct_pack_realloc_calls = 0usize;
    let mut direct_pack_checks = 0usize;
    let mut warm_scratch_growth_queries = 0usize;

    for query in &packet.queries {
        let (summary, allocations) = with_alloc_audit(|| {
            run_mode_e2e_one(
                ExecMode::DirectDenseScratch,
                &didx,
                &mut scratch,
                &query.text,
                &query.witness_alternatives,
                &query.semantic_foils,
                &corpus,
                &tok_counts,
                &packet,
                &mut out_ids,
                &mut scores_by_id,
                &mut group_strengths,
                &mut pool_ids,
                &mut out_packed,
            )
        });
        alloc_total.alloc_calls += allocations.alloc_calls;
        alloc_total.realloc_calls += allocations.realloc_calls;
        alloc_total.dealloc_calls += allocations.dealloc_calls;
        alloc_total.allocated_bytes += allocations.allocated_bytes;
        let snap = scratch.alloc_snapshot();
        if snap != warmed {
            warm_scratch_growth_queries += 1;
        }

        let admitted = didx
            .search_into(
                &query.text,
                packet.primary_depth,
                &mut scratch,
                &mut out_ids,
            )
            .ok();
        if let Some(gcount) = admitted {
            didx.pool_scored_ids_into(&scratch, &mut pool_ids);
            didx.extract_menu_evidence(&scratch, gcount, &mut scores_by_id, &mut group_strengths);
        } else {
            pool_ids.clear();
            out_ids.clear();
        }
        let corpus_witness_available = query
            .witness_alternatives
            .iter()
            .any(|alt| alt.iter().all(|w| corpus.contains_key(&w.passage_id)));
        let pool_complete = alternative_satisfied_by_ids(&query.witness_alternatives, &pool_ids);
        let menu_complete = alternative_satisfied_by_ids(&query.witness_alternatives, &out_ids);
        let budget_feasible = minimum_feasible_alt(
            &query.witness_alternatives,
            None,
            &corpus,
            &tok_counts,
            packet.item_budget,
            packet.byte_budget,
            packet.token_budget,
        );
        let complete = summary.as_ref().is_some_and(|x| x.complete);
        let (used_bytes, used_tokens, foil_packed, stale_evidence_excluded) =
            summary.as_ref().map_or((0, 0, false, false), |x| {
                (
                    x.used_bytes,
                    x.used_tokens,
                    x.n_foils_packed > 0,
                    x.stale_evidence_excluded,
                )
            });
        let (_, _, _, ndcg, _) = compute_ir(
            &out_ids,
            &pool_ids,
            &query.witness_alternatives,
            packet.primary_depth,
        );
        let score_for_id = |id: u64| {
            didx.pool_scored_slice(&scratch)
                .iter()
                .find(|&&(_, doc)| didx.ext_id(doc) == id)
                .map_or(0.0, |x| x.0)
        };
        let witness_score = query
            .witness_alternatives
            .iter()
            .flat_map(|alt| alt.iter())
            .map(|w| score_for_id(w.passage_id))
            .fold(0.0f64, f64::max);
        let foil_score = query
            .semantic_foils
            .iter()
            .map(|f| score_for_id(f.passage_id))
            .fold(0.0f64, f64::max);
        let witness_minus_foil_score = if query.semantic_foils.is_empty() {
            None
        } else {
            Some(witness_score - foil_score)
        };
        let d4_non_agentive_by_checked = crate::envelopes_and_atlas::is_non_agentive_by_candidate(
            &query.text,
            query.sub_type.as_deref(),
        ) && !query.semantic_foils.is_empty();
        let d4_non_agentive_by_false_inversion =
            d4_non_agentive_by_checked && foil_score > witness_score + 1e-6;
        let d4_meta_policy_checked =
            crate::envelopes_and_atlas::is_meta_policy_standdown_query(&query.text, &query.cell_id);
        let d4_meta_policy_false_demotion =
            d4_meta_policy_checked && summary.as_ref().is_some_and(|x| !x.complete);
        let status = classify_status(
            query,
            admitted.is_some(),
            corpus_witness_available,
            pool_complete,
            menu_complete,
            budget_feasible,
            complete,
        );
        let case = QueryCase {
            track: track.to_string(),
            world_id: world_id.to_string(),
            group_axis: group_axis.to_string(),
            novelty_stratum: novelty_stratum.to_string(),
            arm_id: arm.arm_id.to_string(),
            bracket: arm.bracket.as_str().to_string(),
            regime: regime.0.to_string(),
            query_id: query.query_id.clone(),
            family_id: query.family_id.clone(),
            status,
            requested_item_budget: packet.item_budget,
            byte_budget: packet.byte_budget,
            token_budget: packet.token_budget,
            returned_menu_count: out_ids.len(),
            candidate_pool_count: pool_ids.len(),
            required_witness_alternatives: query
                .witness_alternatives
                .iter()
                .map(|alt| alt.iter().map(|w| w.passage_id).collect())
                .collect(),
            corpus_witness_available,
            pool_complete_set_acquired: pool_complete,
            menu_complete_set: menu_complete,
            budget_feasible,
            complete_delivery: complete,
            used_bytes,
            used_tokens,
            foil_packed,
            stale_evidence_excluded,
            ndcg_at_10: ndcg,
            witness_minus_foil_score,
            query_latency_ns: 0,
            d4_non_agentive_by_checked,
            d4_non_agentive_by_false_inversion,
            d4_meta_policy_checked,
            d4_meta_policy_false_demotion,
            returned_menu_ids: out_ids.clone(),
            packed_passage_ids: out_packed.clone(),
            human_ranking: None,
            ai_exploratory_ranking: None,
        };
        let fa = accum.entry(query.family_id.clone()).or_default();
        fa.n += 1;
        fa.complete += usize::from(complete);
        fa.ndcg += ndcg;
        fa.stale_excluded += usize::from(stale_evidence_excluded);
        fa.foils += usize::from(foil_packed);
        if query.pair_contrast_type.as_deref() == Some("true_bag_identical") {
            if let Some(pair) = &query.pair_group_id {
                fa.sensitivity
                    .entry(pair.clone())
                    .or_default()
                    .push(witness_score > foil_score + 1e-6);
            }
        }
        cases.push(case);

        if let Ok(gcount) = didx.search_into(
            &query.text,
            packet.primary_depth,
            &mut scratch,
            &mut out_ids,
        ) {
            let ((), allocs) = with_alloc_audit(|| {
                let _ = didx.pack_direct_into(
                    &mut scratch,
                    gcount,
                    &query.witness_alternatives,
                    &query.semantic_foils,
                    packet.item_budget,
                    packet.byte_budget,
                    packet.token_budget,
                    &mut out_packed,
                );
            });
            direct_pack_alloc_calls += allocs.alloc_calls;
            direct_pack_realloc_calls += allocs.realloc_calls;
            direct_pack_checks += 1;
        }
    }

    let families = accum
        .into_iter()
        .map(|(family_id, a)| {
            let sens = if a.sensitivity.is_empty() {
                None
            } else {
                let good = a
                    .sensitivity
                    .values()
                    .filter(|v| v.len() >= 2 && v.iter().all(|b| *b))
                    .count();
                Some(good as f64 / a.sensitivity.len() as f64)
            };
            let n = a.n.max(1);
            let endpoints = FamilyEndpoints {
                family_id: family_id.clone(),
                n_queries: a.n,
                comp: a.complete as f64 / n as f64,
                rank_ndcg10: a.ndcg / n as f64,
                sens,
                excl: 0.5 * (a.stale_excluded as f64 / n as f64)
                    + 0.5 * (1.0 - a.foils as f64 / n as f64),
            };
            (family_id, endpoints)
        })
        .collect::<BTreeMap<_, _>>();
    let p95 = None;
    Ok(PacketRun {
        cases,
        families,
        telemetry: ArmResourceTelemetry {
            track: track.to_string(),
            arm_id: arm.arm_id.to_string(),
            bracket: arm.bracket.as_str().to_string(),
            world_id: world_id.to_string(),
            regime: regime.0.to_string(),
            p95_query_latency_us: p95,
            per_query_ids: Vec::new(),
            per_query_median_latency_ns: Vec::new(),
            timing_sweeps: 0,
            index_bytes: didx.footprint.total_index_bytes,
            full_operation_allocations: alloc_total,
            direct_pack_checks,
            direct_pack_alloc_calls,
            direct_pack_realloc_calls,
            warm_scratch_growth_queries,
        },
    })
}

fn apply_timing(run: &mut PacketRun, timing: &InterleavedTiming) {
    run.telemetry.p95_query_latency_us = Some(timing.p95_query_latency_us);
    run.telemetry.per_query_ids = timing.query_medians_ns.keys().cloned().collect();
    run.telemetry.per_query_median_latency_ns = timing.query_medians_ns.values().copied().collect();
    run.telemetry.timing_sweeps = 11;
    run.telemetry.warm_scratch_growth_queries = timing.warm_scratch_growth_queries;
    for case in &mut run.cases {
        if let Some(ns) = timing.query_medians_ns.get(&case.query_id) {
            case.query_latency_ns = *ns;
        }
    }
}

fn build_world_outcome(
    world: &WorldInput,
    by_arm: &BTreeMap<String, BTreeMap<String, FamilyEndpoints>>,
) -> Result<estimands::WorldOutcome> {
    let arm = |name: &str| -> Result<&BTreeMap<String, FamilyEndpoints>> {
        by_arm
            .get(name)
            .with_context(|| format!("missing nominal family outcomes for {name}"))
    };
    let ord = arm("OPT-DEV-ORD")?;
    let pooled = arm("OPT-DEV-POOLED")?;
    let gen = arm("OPT-GEN")?;
    let ord_meta = arm("OPT-DEV-ORD+META")?;
    let pooled_meta = arm("OPT-DEV-POOLED+META")?;
    let gen_meta = arm("OPT-GEN+META")?;
    let all_ids: BTreeSet<&String> = ord.keys().collect();
    for map in [pooled, gen, ord_meta, pooled_meta, gen_meta] {
        ensure!(
            map.keys().collect::<BTreeSet<_>>() == all_ids,
            "FAMILY_SET_CHANGED_ACROSS_ARMS:{}",
            world.world_id
        );
    }
    let mut families = Vec::with_capacity(all_ids.len());
    for family_id in all_ids {
        let values = [
            ord.get(family_id).unwrap(),
            pooled.get(family_id).unwrap(),
            gen.get(family_id).unwrap(),
            ord_meta.get(family_id).unwrap(),
            pooled_meta.get(family_id).unwrap(),
            gen_meta.get(family_id).unwrap(),
        ];
        let complete = values.map(|v| v.comp);
        let utility = values
            .iter()
            .map(|v| family_active_utility(v).map_err(anyhow::Error::msg))
            .collect::<Result<Vec<_>>>()?;
        families.push(estimands::FamilyOutcome {
            family_id: family_id.clone(),
            n_queries: values[0].n_queries,
            completeness: estimands::ArmValues {
                ord: complete[0],
                pooled: complete[1],
                gen: complete[2],
                ord_meta: complete[3],
                pooled_meta: complete[4],
                gen_meta: complete[5],
            },
            active_utility: estimands::ArmValues {
                ord: utility[0],
                pooled: utility[1],
                gen: utility[2],
                ord_meta: utility[3],
                pooled_meta: utility[4],
                gen_meta: utility[5],
            },
        });
    }
    Ok(estimands::WorldOutcome {
        world_id: world.world_id.clone(),
        generator_template_id: world.generator_template_id.clone(),
        group_axis: world.group_axis.clone(),
        novelty_stratum: world.novelty_stratum.clone(),
        families,
    })
}

#[cfg(test)]
#[path = "runner_tests.rs"]
mod tests;
