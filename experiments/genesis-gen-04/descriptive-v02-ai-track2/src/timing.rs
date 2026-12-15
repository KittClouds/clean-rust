use crate::direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
use crate::frozen_arms::LockedContender;
use crate::pack_eval::{passage_tokens_count, AtlasPacket, PassageRecord};
use anyhow::{ensure, Result};
use hashbrown::HashMap;
use std::collections::BTreeMap;
use std::time::Instant;

pub(crate) struct InterleavedTiming {
    pub(crate) p95_query_latency_us: f64,
    pub(crate) query_medians_ns: BTreeMap<String, u64>,
    pub(crate) warm_scratch_growth_queries: usize,
}

struct TimingState {
    index: DenseIndex,
    scratch: DenseScratch,
    out_ids: Vec<u64>,
    scores: HashMap<u64, f64>,
    group_strengths: HashMap<u64, Vec<f32>>,
    pool_ids: Vec<u64>,
    packed_ids: Vec<u64>,
}

/// Historical 11-sweep schedule: warm each arm once over the packet, then cycle arm order
/// within each query/sweep. The returned metric is the p95 across per-query sweep medians.
pub(crate) fn measure_interleaved_latency(
    source_packet: &AtlasPacket,
    arms: &[LockedContender],
    regime: (&str, usize, usize, usize),
) -> Result<BTreeMap<String, InterleavedTiming>> {
    let mut packet = source_packet.clone();
    packet.item_budget = regime.1;
    packet.byte_budget = regime.2;
    packet.token_budget = Some(regime.3);
    let corpus: HashMap<u64, &PassageRecord> = packet.passages.iter().map(|p| (p.id, p)).collect();
    let token_counts: HashMap<u64, usize> = packet
        .passages
        .iter()
        .map(|p| (p.id, passage_tokens_count(p)))
        .collect();
    let mut states = arms
        .iter()
        .map(|arm| {
            let index = DenseIndex::build(
                &packet.passages,
                packet.multi_field,
                arm.state.to_variant_config(arm.bracket),
            );
            let scratch = DenseScratch::with_capacity(packet.passages.len(), index.n_rev_groups());
            TimingState {
                index,
                scratch,
                out_ids: Vec::with_capacity(packet.primary_depth.max(64)),
                scores: HashMap::with_capacity(packet.passages.len().min(256)),
                group_strengths: HashMap::with_capacity(packet.passages.len().min(256)),
                pool_ids: Vec::with_capacity(packet.passages.len().min(512)),
                packed_ids: Vec::with_capacity(packet.item_budget.min(64)),
            }
        })
        .collect::<Vec<_>>();
    for state in &mut states {
        for query in &packet.queries {
            let _ = run_mode_e2e_one(
                ExecMode::DirectDenseScratch,
                &state.index,
                &mut state.scratch,
                &query.text,
                &query.witness_alternatives,
                &query.semantic_foils,
                &corpus,
                &token_counts,
                &packet,
                &mut state.out_ids,
                &mut state.scores,
                &mut state.group_strengths,
                &mut state.pool_ids,
                &mut state.packed_ids,
            );
        }
    }
    let mut samples = (0..arms.len())
        .map(|_| {
            (0..packet.queries.len())
                .map(|_| Vec::with_capacity(11))
                .collect::<Vec<_>>()
        })
        .collect::<Vec<_>>();
    let mut growth = vec![0usize; arms.len()];
    for sweep in 0..11 {
        for (qi, query) in packet.queries.iter().enumerate() {
            let rotation = (sweep + qi) % arms.len();
            for offset in 0..arms.len() {
                let ai = (rotation + offset) % arms.len();
                let state = &mut states[ai];
                let before = state.scratch.alloc_snapshot();
                let start = Instant::now();
                let _ = run_mode_e2e_one(
                    ExecMode::DirectDenseScratch,
                    &state.index,
                    &mut state.scratch,
                    &query.text,
                    &query.witness_alternatives,
                    &query.semantic_foils,
                    &corpus,
                    &token_counts,
                    &packet,
                    &mut state.out_ids,
                    &mut state.scores,
                    &mut state.group_strengths,
                    &mut state.pool_ids,
                    &mut state.packed_ids,
                );
                samples[ai][qi].push(start.elapsed().as_nanos() as u64);
                if state.scratch.alloc_snapshot() != before {
                    growth[ai] += 1;
                }
            }
        }
    }
    let mut result = BTreeMap::new();
    for (ai, arm) in arms.iter().enumerate() {
        let mut query_medians = Vec::with_capacity(packet.queries.len());
        let mut by_query = BTreeMap::new();
        for (qi, query) in packet.queries.iter().enumerate() {
            let mut values = std::mem::take(&mut samples[ai][qi]);
            ensure!(
                values.len() == 11,
                "TIMING_SWEEP_COUNT_MISMATCH:{}:{}",
                arm.arm_id,
                query.query_id
            );
            values.sort_unstable();
            let median = values[values.len() / 2];
            query_medians.push(median);
            by_query.insert(query.query_id.clone(), median);
        }
        query_medians.sort_unstable();
        let p95 = crate::shared::pct_u64(&query_medians, 0.95) as f64 / 1_000.0;
        result.insert(
            arm.arm_id.to_string(),
            InterleavedTiming {
                p95_query_latency_us: p95,
                query_medians_ns: by_query,
                warm_scratch_growth_queries: growth[ai],
            },
        );
    }
    Ok(result)
}
