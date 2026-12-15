use crate::runner::{ArmResourceTelemetry, QueryCase, RESOURCE_REGIMES};
use serde::Serialize;
use std::collections::BTreeMap;

#[derive(Clone, Debug, Serialize)]
pub struct RegimeSummary {
    pub track: String,
    pub arm_id: String,
    pub bracket: String,
    pub regime: String,
    pub total_queries: usize,
    pub effective_menu_item_cap: usize,
    pub n_corpus_witness_available: usize,
    pub n_pool_complete: usize,
    pub n_menu_complete: usize,
    pub n_budget_feasible: usize,
    pub n_complete_delivery: usize,
    pub completeness_total: f64,
    pub completeness_feasible: Option<f64>,
    pub n_admission_rejected: usize,
    pub n_corpus_absent: usize,
    pub n_budget_infeasible: usize,
    pub n_acquisition_or_candidate_recall_failure: usize,
    pub n_ranking_failure: usize,
    pub n_packing_failure: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct ResourceGateSummary {
    pub track: String,
    pub arm_id: String,
    pub bracket: String,
    pub regime: String,
    pub baseline_arm_id: String,
    pub median_world_p95_us: Option<f64>,
    pub max_world_p95_us: Option<f64>,
    pub aggregate_query_p95_us: Option<f64>,
    pub scale_ratio_to_bracket_baseline_p95: Option<f64>,
    pub median_world_scale_ratio: Option<f64>,
    pub max_world_scale_ratio: Option<f64>,
    pub max_index_bytes: usize,
    pub max_index_ratio_to_frozen_gen00: f64,
    pub max_index_ratio_to_bracket_baseline: Option<f64>,
    pub full_operation_allocations: usize,
    pub full_operation_reallocations: usize,
    pub full_operation_allocated_bytes: usize,
    pub direct_pack_checks: usize,
    pub direct_pack_alloc_calls: usize,
    pub direct_pack_realloc_calls: usize,
    pub warm_scratch_growth_queries: usize,
    pub passes_absolute_latency: Option<bool>,
    pub passes_relative_latency: Option<bool>,
    pub passes_index_memory: bool,
    pub passes_zero_growth: bool,
    pub passes_zero_alloc_direct_pack: bool,
    pub passes_combined_resource_gates: Option<bool>,
}

#[derive(Clone, Debug, Serialize)]
pub struct SemanticGuardSummary {
    pub track: String,
    pub arm_id: String,
    pub bracket: String,
    pub regime: String,
    pub non_agentive_by_checked: usize,
    pub non_agentive_by_false_inversions: usize,
    pub non_agentive_by_rate: Option<f64>,
    pub non_agentive_by_wilson95: Option<[f64; 2]>,
    pub non_agentive_by_gate_pass: Option<bool>,
    pub meta_policy_queries_checked: usize,
    pub meta_policy_false_demotions: usize,
}

pub fn summarize_regimes(cases: &[QueryCase]) -> Vec<RegimeSummary> {
    let mut groups = BTreeMap::<(String, String, String, String), Vec<&QueryCase>>::new();
    for c in cases {
        groups
            .entry((
                c.track.clone(),
                c.arm_id.clone(),
                c.bracket.clone(),
                c.regime.clone(),
            ))
            .or_default()
            .push(c);
    }
    groups
        .into_iter()
        .map(|((track, arm_id, bracket, regime), rows)| {
            let total = rows.len();
            let available = rows.iter().filter(|c| c.corpus_witness_available).count();
            let pool = rows.iter().filter(|c| c.pool_complete_set_acquired).count();
            let menu = rows.iter().filter(|c| c.menu_complete_set).count();
            let feasible = rows.iter().filter(|c| c.budget_feasible).count();
            let complete = rows.iter().filter(|c| c.complete_delivery).count();
            let effective_menu_item_cap = RESOURCE_REGIMES
                .iter()
                .find(|x| x.0 == regime)
                .map_or(0, |x| x.1.min(24));
            let n_status = |needle: &str| rows.iter().filter(|c| c.status.contains(needle)).count();
            RegimeSummary {
                track,
                arm_id,
                bracket,
                regime,
                total_queries: total,
                effective_menu_item_cap,
                n_corpus_witness_available: available,
                n_pool_complete: pool,
                n_menu_complete: menu,
                n_budget_feasible: feasible,
                n_complete_delivery: complete,
                completeness_total: ratio(complete, total),
                completeness_feasible: (feasible > 0).then(|| {
                    ratio(
                        rows.iter()
                            .filter(|c| c.budget_feasible && c.complete_delivery)
                            .count(),
                        feasible,
                    )
                }),
                n_admission_rejected: n_status("A1QueryAdmissionRejected"),
                n_corpus_absent: n_status("A2CorpusAbsentInsufficient"),
                n_budget_infeasible: n_status("A4EvidenceBudgetInfeasible"),
                n_acquisition_or_candidate_recall_failure: n_status(
                    "P3AcquisitionOrCandidateRecallFailure",
                ),
                n_ranking_failure: n_status("P4RankingFailure"),
                n_packing_failure: n_status("P5PackingFailure"),
            }
        })
        .collect()
}

pub fn summarize_resource_gates(rows: &[ArmResourceTelemetry]) -> Vec<ResourceGateSummary> {
    let mut groups =
        BTreeMap::<(String, String, String, String), Vec<&ArmResourceTelemetry>>::new();
    let mut by_world =
        BTreeMap::<(String, String, String, String, String), &ArmResourceTelemetry>::new();
    for r in rows {
        groups
            .entry((
                r.track.clone(),
                r.arm_id.clone(),
                r.bracket.clone(),
                r.regime.clone(),
            ))
            .or_default()
            .push(r);
        by_world.insert(
            (
                r.track.clone(),
                r.arm_id.clone(),
                r.bracket.clone(),
                r.regime.clone(),
                r.world_id.clone(),
            ),
            r,
        );
    }
    groups
        .into_iter()
        .map(|((track, arm_id, bracket, regime), group)| {
            let baseline_arm_id = if bracket == "NAKED_LEXICAL_POS" {
                "OPT-DEV-ORD"
            } else {
                "OPT-DEV-ORD+META"
            }
            .to_string();
            let world_ratios: Vec<f64> = group
                .iter()
                .filter_map(|r| {
                    let base = by_world.get(&(
                        track.clone(),
                        baseline_arm_id.clone(),
                        bracket.clone(),
                        regime.clone(),
                        r.world_id.clone(),
                    ))?;
                    match (r.p95_query_latency_us, base.p95_query_latency_us) {
                        (Some(a), Some(b)) if b > 0.0 => Some(a / b),
                        _ => None,
                    }
                })
                .collect();
            let mut world_p95: Vec<f64> = group
                .iter()
                .filter_map(|r| r.p95_query_latency_us)
                .collect();
            world_p95.sort_by(f64::total_cmp);
            let mut world_ratios_sorted = world_ratios;
            world_ratios_sorted.sort_by(f64::total_cmp);
            let max_index_bytes = group.iter().map(|r| r.index_bytes).max().unwrap_or(0);
            let frozen_bytes = if bracket == "NAKED_LEXICAL_POS" {
                crate::containment::FROZEN_GEN00_ORD_INDEX_BYTES
            } else {
                crate::containment::FROZEN_GEN00_TX_INDEX_BYTES
            };
            let max_index_ratio_to_frozen_gen00 = max_index_bytes as f64 / frozen_bytes as f64;
            let max_index_ratio_to_bracket_baseline = group
                .iter()
                .filter_map(|r| {
                    let base = by_world.get(&(
                        track.clone(),
                        baseline_arm_id.clone(),
                        bracket.clone(),
                        regime.clone(),
                        r.world_id.clone(),
                    ))?;
                    (base.index_bytes > 0).then_some(r.index_bytes as f64 / base.index_bytes as f64)
                })
                .max_by(f64::total_cmp);
            let mut query_medians: Vec<u64> = group
                .iter()
                .flat_map(|r| r.per_query_median_latency_ns.iter().copied())
                .collect();
            query_medians.sort_unstable();
            let aggregate_query_p95_us = if query_medians.is_empty() {
                None
            } else {
                Some(crate::shared::pct_u64(&query_medians, 0.95) as f64 / 1_000.0)
            };
            let mut baseline_query_medians = Vec::new();
            for r in &group {
                let Some(base) = by_world.get(&(
                    track.clone(),
                    baseline_arm_id.clone(),
                    bracket.clone(),
                    regime.clone(),
                    r.world_id.clone(),
                )) else {
                    continue;
                };
                let base_by_id: BTreeMap<&str, u64> = base
                    .per_query_ids
                    .iter()
                    .map(String::as_str)
                    .zip(base.per_query_median_latency_ns.iter().copied())
                    .collect();
                baseline_query_medians.extend(
                    r.per_query_ids
                        .iter()
                        .map(String::as_str)
                        .filter_map(|id| base_by_id.get(id).copied()),
                );
            }
            baseline_query_medians.sort_unstable();
            let baseline_query_p95_us = if baseline_query_medians.is_empty() {
                None
            } else {
                Some(crate::shared::pct_u64(&baseline_query_medians, 0.95) as f64 / 1_000.0)
            };
            let scale_ratio_to_bracket_baseline_p95 =
                match (aggregate_query_p95_us, baseline_query_p95_us) {
                    (Some(a), Some(b)) if b > 0.0 => Some(a / b),
                    _ => None,
                };
            let full_operation_allocations = group
                .iter()
                .map(|r| r.full_operation_allocations.alloc_calls)
                .sum();
            let full_operation_reallocations = group
                .iter()
                .map(|r| r.full_operation_allocations.realloc_calls)
                .sum();
            let full_operation_allocated_bytes = group
                .iter()
                .map(|r| r.full_operation_allocations.allocated_bytes)
                .sum();
            let direct_pack_checks = group.iter().map(|r| r.direct_pack_checks).sum();
            let direct_pack_alloc_calls = group.iter().map(|r| r.direct_pack_alloc_calls).sum();
            let direct_pack_realloc_calls = group.iter().map(|r| r.direct_pack_realloc_calls).sum();
            let warm_scratch_growth_queries =
                group.iter().map(|r| r.warm_scratch_growth_queries).sum();
            let median_world_p95_us = percentile(&world_p95, 0.50);
            let max_world_p95_us = world_p95.last().copied();
            let median_world_scale_ratio = percentile(&world_ratios_sorted, 0.50);
            let max_world_scale_ratio = world_ratios_sorted.last().copied();
            let passes_absolute_latency = aggregate_query_p95_us.map(|x| x <= 88.8);
            let passes_relative_latency = scale_ratio_to_bracket_baseline_p95.map(|x| x <= 3.0);
            let passes_index_memory = max_index_ratio_to_frozen_gen00 <= 2.0
                && max_index_ratio_to_bracket_baseline.is_some_and(|x| x <= 2.0);
            let passes_zero_growth = warm_scratch_growth_queries == 0;
            let passes_zero_alloc_direct_pack = direct_pack_checks > 0
                && direct_pack_alloc_calls == 0
                && direct_pack_realloc_calls == 0;
            let passes_combined_resource_gates = passes_absolute_latency
                .zip(passes_relative_latency)
                .map(|(a, b)| {
                    a && b
                        && passes_index_memory
                        && passes_zero_growth
                        && passes_zero_alloc_direct_pack
                });
            ResourceGateSummary {
                track,
                arm_id,
                bracket,
                regime,
                baseline_arm_id,
                median_world_p95_us,
                max_world_p95_us,
                aggregate_query_p95_us,
                scale_ratio_to_bracket_baseline_p95,
                median_world_scale_ratio,
                max_world_scale_ratio,
                max_index_bytes,
                max_index_ratio_to_frozen_gen00,
                max_index_ratio_to_bracket_baseline,
                full_operation_allocations,
                full_operation_reallocations,
                full_operation_allocated_bytes,
                direct_pack_checks,
                direct_pack_alloc_calls,
                direct_pack_realloc_calls,
                warm_scratch_growth_queries,
                passes_absolute_latency,
                passes_relative_latency,
                passes_index_memory,
                passes_zero_growth,
                passes_zero_alloc_direct_pack,
                passes_combined_resource_gates,
            }
        })
        .collect()
}

pub fn summarize_semantic_guards(cases: &[QueryCase]) -> Vec<SemanticGuardSummary> {
    let mut groups = BTreeMap::<(String, String, String, String), Vec<&QueryCase>>::new();
    for c in cases {
        groups
            .entry((
                c.track.clone(),
                c.arm_id.clone(),
                c.bracket.clone(),
                c.regime.clone(),
            ))
            .or_default()
            .push(c);
    }
    groups
        .into_iter()
        .map(|((track, arm_id, bracket, regime), rows)| {
            let by_n = rows.iter().filter(|c| c.d4_non_agentive_by_checked).count();
            let by_inv = rows
                .iter()
                .filter(|c| c.d4_non_agentive_by_false_inversion)
                .count();
            let (by_rate, by_ci, by_gate) = if by_n == 0 {
                (None, None, None)
            } else {
                let (lo, hi) = wilson95(by_inv, by_n);
                (
                    Some(by_inv as f64 / by_n as f64),
                    Some([lo, hi]),
                    Some(hi <= 0.02),
                )
            };
            SemanticGuardSummary {
                track,
                arm_id,
                bracket,
                regime,
                non_agentive_by_checked: by_n,
                non_agentive_by_false_inversions: by_inv,
                non_agentive_by_rate: by_rate,
                non_agentive_by_wilson95: by_ci,
                non_agentive_by_gate_pass: by_gate,
                meta_policy_queries_checked: rows
                    .iter()
                    .filter(|c| c.d4_meta_policy_checked)
                    .count(),
                meta_policy_false_demotions: rows
                    .iter()
                    .filter(|c| c.d4_meta_policy_false_demotion)
                    .count(),
            }
        })
        .collect()
}

fn ratio(a: usize, b: usize) -> f64 {
    if b == 0 {
        0.0
    } else {
        a as f64 / b as f64
    }
}
fn percentile(values: &[f64], q: f64) -> Option<f64> {
    if values.is_empty() {
        None
    } else {
        Some(values[((values.len() - 1) as f64 * q).round() as usize])
    }
}
fn wilson95(successes: usize, n: usize) -> (f64, f64) {
    const Z: f64 = 1.959_963_984_540_054;
    let p = successes as f64 / n as f64;
    let z2 = Z * Z;
    let den = 1.0 + z2 / n as f64;
    let center = (p + z2 / (2.0 * n as f64)) / den;
    let half = Z * (((p * (1.0 - p) / n as f64) + z2 / (4.0 * (n as f64).powi(2))).sqrt()) / den;
    ((center - half).max(0.0), (center + half).min(1.0))
}
