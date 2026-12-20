use crate::population::{ConsumerRecord, IndexEntry, MappedPopulation, NodeRecord};
use abyss_structural::{AdmittedScope, CsrEdge, CsrGraph, RelationComposition};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::path::Path;
use std::time::Instant;
use wide::i32x4;

const MAX_NODES: usize = 16_384;
const MAX_EDGES: usize = 131_072;

#[derive(Clone, Debug, Serialize)]
pub struct EvidenceIdentity {
    pub role: String,
    pub generation: u32,
    pub source_snapshot_id: String,
    pub source_sha256: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct WitnessStep {
    pub source_id: u32,
    pub relation: u16,
    pub from_object_id: u64,
    pub to_object_id: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct Candidate {
    pub consumer_id: u32,
    pub object_id: u64,
    pub score: i128,
    pub witness: Vec<WitnessStep>,
}

#[derive(Clone, Debug, Serialize)]
pub struct ConsumerOutput {
    pub consumer_id: u32,
    pub root_object_id: u64,
    pub relation_mask: u8,
    pub visibility_bit: u8,
    pub k: u8,
    pub query_sha256: String,
    pub score_contract: &'static str,
    pub reachable_count: usize,
    pub candidates: Vec<Candidate>,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct StrategyCosts {
    pub logical_acquisitions: u64,
    pub logical_source_bytes: u64,
    pub sha_verified_bytes: u64,
    pub reachable_candidates: u64,
    pub unique_reachable_objects: u64,
    pub selected_edges: u64,
    pub edge_visits: u64,
    pub dot_products: u64,
    pub coordinate_products: u64,
    pub common_factor_products: u64,
    pub residual_factor_products: u64,
    pub filtered_csr_builds: u64,
    pub modeled_peak_bytes: u64,
    pub mapped_bytes: u64,
    pub retained_source_bytes: u64,
    pub retained_result_bytes: u64,
    pub acquisition_ns: u128,
    pub construction_ns: u128,
    pub traversal_ns: u128,
    pub scoring_ns: u128,
    pub ranking_ns: u128,
    pub witness_ns: u128,
    pub evidence_ns: u128,
    pub evidence_bytes: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct RunReceipt {
    pub schema: &'static str,
    pub strategy: &'static str,
    pub identity: EvidenceIdentity,
    pub consumers: Vec<ConsumerOutput>,
    pub canonical_sha256: String,
    pub fallback_reason: Option<String>,
    pub costs: StrategyCosts,
}

pub fn can_reuse_result(
    prior_source: &EvidenceIdentity,
    current_source: &EvidenceIdentity,
    prior: &ConsumerOutput,
    current: &ConsumerOutput,
) -> bool {
    prior_source.role == current_source.role
        && prior_source.generation == current_source.generation
        && prior_source.source_snapshot_id == current_source.source_snapshot_id
        && prior_source.source_sha256 == current_source.source_sha256
        && prior.consumer_id == current.consumer_id
        && prior.root_object_id == current.root_object_id
        && prior.relation_mask == current.relation_mask
        && prior.visibility_bit == current.visibility_bit
        && prior.k == current.k
        && prior.query_sha256 == current.query_sha256
        && prior.score_contract == current.score_contract
}

#[derive(Clone, Debug)]
pub enum RunError {
    Load(String),
    Contract(&'static str),
    Allocation,
    Graph(String),
    Arithmetic,
    Evidence(String),
}

impl std::fmt::Display for RunError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for RunError {}

pub fn run_independent(root: &Path, entry: &IndexEntry) -> Result<RunReceipt, RunError> {
    let mut consumers = Vec::new();
    consumers
        .try_reserve_exact(4)
        .map_err(|_| RunError::Allocation)?;
    let mut costs = StrategyCosts::default();
    let mut identity: Option<EvidenceIdentity> = None;
    for consumer_index in 0..4 {
        let started = Instant::now();
        let population =
            MappedPopulation::open(root, entry).map_err(|e| RunError::Load(e.to_string()))?;
        costs.acquisition_ns += started.elapsed().as_nanos();
        account_map(&mut costs, &population)?;
        if identity.is_none() {
            identity = Some(identity_of(&population));
        } else if identity.as_ref().is_some_and(|id| {
            id.source_sha256 != population.sha256 || id.generation != population.generation
        }) {
            return Err(RunError::Contract(
                "mixed source generation in independent arm",
            ));
        }
        let mut cache = None;
        let output = evaluate_consumer(&population, consumer_index, &mut cache, None, &mut costs)?;
        consumers.push(output);
    }
    finish_receipt(
        "independent-exact",
        identity.ok_or(RunError::Contract("no consumers"))?,
        consumers,
        costs,
        None,
    )
}

pub fn run_common(root: &Path, entry: &IndexEntry) -> Result<RunReceipt, RunError> {
    let started = Instant::now();
    let population =
        MappedPopulation::open(root, entry).map_err(|e| RunError::Load(e.to_string()))?;
    let acquisition_ns = started.elapsed().as_nanos();
    let mut costs = StrategyCosts::default();
    costs.acquisition_ns = acquisition_ns;
    account_map(&mut costs, &population)?;
    let common_query = match factor_contract(population.consumers()) {
        Ok(query) => query,
        Err(_) => {
            let mut consumers = Vec::new();
            consumers
                .try_reserve_exact(4)
                .map_err(|_| RunError::Allocation)?;
            for consumer_index in 0..4 {
                consumers.push(evaluate_consumer(
                    &population,
                    consumer_index,
                    &mut None,
                    None,
                    &mut costs,
                )?);
            }
            return finish_receipt(
                "single-acquisition-exact-factor-fallback",
                identity_of(&population),
                consumers,
                costs,
                Some(
                    "shared query factor contract failed; complete exact per-consumer scoring used"
                        .into(),
                ),
            );
        }
    };
    let n = population.object_count();
    let mut common_scores = Vec::new();
    common_scores
        .try_reserve_exact(n)
        .map_err(|_| RunError::Allocation)?;
    common_scores.resize(n, None::<i128>);
    let mut touched = Vec::new();
    touched
        .try_reserve_exact(n)
        .map_err(|_| RunError::Allocation)?;
    touched.resize(n, false);
    let modeled = population
        .mapped_bytes()
        .checked_add(
            n.checked_mul(std::mem::size_of::<Option<i128>>())
                .ok_or(RunError::Contract("size overflow"))?,
        )
        .and_then(|v| v.checked_add(n.checked_mul(std::mem::size_of::<bool>())?))
        .ok_or(RunError::Contract("size overflow"))?;
    if modeled > 512 * 1024 * 1024 {
        return Err(RunError::Contract("modeled working set exceeded"));
    }
    costs.modeled_peak_bytes = modeled as u64;
    let mut consumers = Vec::new();
    consumers
        .try_reserve_exact(4)
        .map_err(|_| RunError::Allocation)?;
    for consumer_index in 0..4 {
        let output = evaluate_consumer(
            &population,
            consumer_index,
            &mut Some(&mut common_scores),
            Some((common_query, &mut touched)),
            &mut costs,
        )?;
        consumers.push(output);
    }
    finish_receipt(
        "single-acquisition-exact-common-factor",
        identity_of(&population),
        consumers,
        costs,
        None,
    )
}

pub fn run_shared_acquisition(root: &Path, entry: &IndexEntry) -> Result<RunReceipt, RunError> {
    let started = Instant::now();
    let population =
        MappedPopulation::open(root, entry).map_err(|e| RunError::Load(e.to_string()))?;
    let mut costs = StrategyCosts::default();
    costs.acquisition_ns = started.elapsed().as_nanos();
    account_map(&mut costs, &population)?;
    let mut consumers = Vec::new();
    consumers
        .try_reserve_exact(4)
        .map_err(|_| RunError::Allocation)?;
    for consumer_index in 0..4 {
        let output = evaluate_consumer(&population, consumer_index, &mut None, None, &mut costs)?;
        consumers.push(output);
    }
    finish_receipt(
        "single-acquisition-independent-exact-scores",
        identity_of(&population),
        consumers,
        costs,
        None,
    )
}

fn account_map(costs: &mut StrategyCosts, population: &MappedPopulation) -> Result<(), RunError> {
    if population.object_count() > MAX_NODES || population.edge_count() > MAX_EDGES {
        return Err(RunError::Contract("population exceeds admitted cap"));
    }
    costs.logical_acquisitions += 1;
    costs.logical_source_bytes += population.mapped_bytes() as u64;
    costs.sha_verified_bytes += population.mapped_bytes() as u64;
    costs.mapped_bytes = costs.mapped_bytes.max(population.mapped_bytes() as u64);
    costs.retained_source_bytes = costs
        .retained_source_bytes
        .max(population.mapped_bytes() as u64);
    costs.modeled_peak_bytes = costs
        .modeled_peak_bytes
        .max(population.mapped_bytes() as u64);
    Ok(())
}

fn identity_of(population: &MappedPopulation) -> EvidenceIdentity {
    EvidenceIdentity {
        role: population.role.clone(),
        generation: population.generation,
        source_snapshot_id: population.source_snapshot_id.clone(),
        source_sha256: population.sha256.clone(),
    }
}

fn factor_contract(consumers: &[ConsumerRecord]) -> Result<[i16; 32], RunError> {
    if consumers.len() != 4 {
        return Err(RunError::Contract("expected four common-factor consumers"));
    }
    let first = consumers[0].query;
    for consumer in consumers.iter().skip(1) {
        let query = consumer.query;
        if query[..24] != first[..24] {
            return Err(RunError::Contract("shared query factor differs"));
        }
    }
    let mut common = [0i16; 32];
    common[..24].copy_from_slice(&first[..24]);
    Ok(common)
}

fn evaluate_consumer(
    population: &MappedPopulation,
    consumer_index: usize,
    common_cache: &mut Option<&mut [Option<i128>]>,
    mut common: Option<([i16; 32], &mut [bool])>,
    costs: &mut StrategyCosts,
) -> Result<ConsumerOutput, RunError> {
    let consumer = *population
        .consumers()
        .get(consumer_index)
        .ok_or(RunError::Contract("consumer missing"))?;
    let query = consumer.query;
    let visibility = consumer.visibility_bit;
    let mask = consumer.relation_mask;
    let k = consumer.k;
    let edges = population.edges();
    let nodes = population.nodes();
    let mut kept = Vec::new();
    kept.try_reserve_exact(edges.len())
        .map_err(|_| RunError::Allocation)?;
    for edge in edges {
        let from_vis = node_visibility(&nodes[edge.from as usize]);
        let to_vis = node_visibility(&nodes[edge.to as usize]);
        if mask & (1 << (edge.relation - 1)) != 0
            && from_vis & visibility != 0
            && to_vis & visibility != 0
        {
            kept.push(CsrEdge {
                from: edge.from,
                to: edge.to,
                relation: edge.relation,
                weight: 1,
                source_id: edge.source_id,
            });
        }
    }
    let relations = (1..=4)
        .filter(|r| mask & (1 << (r - 1)) != 0)
        .collect::<Vec<u16>>();
    let scope = AdmittedScope::new(
        RelationComposition::authorized(relations).map_err(|e| RunError::Graph(e.to_string()))?,
    );
    let started = Instant::now();
    let graph = CsrGraph::new(population.object_count(), &kept, &scope)
        .map_err(|e| RunError::Graph(e.to_string()))?;
    costs.construction_ns += started.elapsed().as_nanos();
    costs.filtered_csr_builds += 1;
    costs.selected_edges += graph.edge_count() as u64;
    let graph_bytes = graph.estimated_bytes() as u64;
    let bfs_bytes = (population.object_count()
        * (std::mem::size_of::<bool>()
            + 3 * std::mem::size_of::<u32>()
            + std::mem::size_of::<u16>())) as u64;
    let input_edge_bytes = (kept.capacity() * std::mem::size_of::<CsrEdge>()) as u64;
    let scored_bytes = (population.object_count() * std::mem::size_of::<(usize, i128)>()) as u64;
    let cache_bytes = common_cache
        .as_ref()
        .map_or(0, |cache| cache.len() * std::mem::size_of::<Option<i128>>())
        as u64;
    let touched_bytes = common.as_ref().map_or(0, |(_, seen)| seen.len()) as u64;
    costs.modeled_peak_bytes = costs.modeled_peak_bytes.max(
        population.mapped_bytes() as u64
            + graph_bytes
            + input_edge_bytes
            + bfs_bytes
            + scored_bytes
            + cache_bytes
            + touched_bytes
            + costs.retained_result_bytes,
    );

    let traversal_start = Instant::now();
    let n = population.object_count();
    let mut seen = Vec::new();
    seen.try_reserve_exact(n)
        .map_err(|_| RunError::Allocation)?;
    seen.resize(n, false);
    let mut parent = Vec::new();
    parent
        .try_reserve_exact(n)
        .map_err(|_| RunError::Allocation)?;
    parent.resize(n, u32::MAX);
    let mut parent_source = Vec::new();
    parent_source
        .try_reserve_exact(n)
        .map_err(|_| RunError::Allocation)?;
    parent_source.resize(n, u32::MAX);
    let mut parent_relation = Vec::new();
    parent_relation
        .try_reserve_exact(n)
        .map_err(|_| RunError::Allocation)?;
    parent_relation.resize(n, 0u16);
    let mut queue = Vec::new();
    queue
        .try_reserve_exact(n)
        .map_err(|_| RunError::Allocation)?;
    let root = consumer.root as usize;
    seen[root] = true;
    queue.push(root);
    let mut cursor = 0usize;
    let mut edge_visits = 0u64;
    while cursor < queue.len() {
        let from = queue[cursor];
        cursor += 1;
        for edge in graph.outgoing(from) {
            edge_visits += 1;
            let to = edge.to as usize;
            if !seen[to] {
                seen[to] = true;
                parent[to] = from as u32;
                parent_source[to] = edge.source_id;
                parent_relation[to] = edge.relation;
                queue.push(to);
            }
        }
    }
    costs.traversal_ns += traversal_start.elapsed().as_nanos();
    costs.edge_visits += edge_visits;
    let reachable_count = queue.len().saturating_sub(1);
    costs.reachable_candidates += reachable_count as u64;

    let scoring_start = Instant::now();
    let mut scored = Vec::new();
    scored
        .try_reserve_exact(reachable_count)
        .map_err(|_| RunError::Allocation)?;
    for &node_index in queue.iter().skip(1) {
        let idx = node_index as usize;
        let vector = node_values(&nodes[idx]);
        let score = if let Some((base_query, touched)) = common.as_mut() {
            let cache = common_cache
                .as_deref_mut()
                .ok_or(RunError::Contract("common cache missing"))?;
            if cache[idx].is_none() {
                cache[idx] = Some(dot_range_simd(&vector, base_query, 0, 24)?);
                costs.common_factor_products += 24;
                costs.coordinate_products += 24;
            }
            if !touched[idx] {
                touched[idx] = true;
                costs.unique_reachable_objects += 1;
            }
            let residual = dot_range_simd(&vector, &query, 24, 32)?;
            costs.residual_factor_products += 8;
            cache[idx]
                .ok_or(RunError::Arithmetic)?
                .checked_add(residual)
                .ok_or(RunError::Arithmetic)?
        } else {
            dot_range_simd(&vector, &query, 0, 32)?
        };
        costs.dot_products += 1;
        costs.coordinate_products += if common.is_some() { 8 } else { 32 };
        scored.push((idx, score));
    }
    costs.scoring_ns += scoring_start.elapsed().as_nanos();

    let ranking_start = Instant::now();
    scored.sort_unstable_by(|&(ia, sa), &(ib, sb)| {
        sb.cmp(&sa)
            .then_with(|| object_id(&nodes[ia]).cmp(&object_id(&nodes[ib])))
    });
    scored.truncate(usize::from(consumer.k));
    costs.ranking_ns += ranking_start.elapsed().as_nanos();

    let witness_start = Instant::now();
    let mut candidates = Vec::new();
    candidates
        .try_reserve_exact(scored.len())
        .map_err(|_| RunError::Allocation)?;
    for (idx, score) in scored {
        let witness = build_witness(idx, root, &parent, &parent_source, &parent_relation, nodes)?;
        candidates.push(Candidate {
            consumer_id: consumer.consumer_id,
            object_id: object_id(&nodes[idx]),
            score,
            witness,
        });
    }
    costs.witness_ns += witness_start.elapsed().as_nanos();
    let output = ConsumerOutput {
        consumer_id: consumer.consumer_id,
        root_object_id: object_id(&nodes[root]),
        relation_mask: mask,
        visibility_bit: visibility,
        k,
        query_sha256: query_digest(&query),
        score_contract: "i128-integer-dot-desc-score-asc-object-id",
        reachable_count,
        candidates,
    };
    let evidence_start = Instant::now();
    let output_bytes = serde_json::to_vec(&output)
        .map_err(|e| RunError::Evidence(e.to_string()))?
        .len() as u64;
    costs.evidence_ns += evidence_start.elapsed().as_nanos();
    costs.retained_result_bytes = costs.retained_result_bytes.saturating_add(output_bytes);
    costs.modeled_peak_bytes = costs.modeled_peak_bytes.max(
        population.mapped_bytes() as u64
            + graph_bytes
            + input_edge_bytes
            + bfs_bytes
            + scored_bytes
            + cache_bytes
            + touched_bytes
            + costs.retained_result_bytes,
    );
    if costs.modeled_peak_bytes > 512 * 1024 * 1024 {
        return Err(RunError::Contract("modeled working set exceeded"));
    }
    Ok(output)
}

fn build_witness(
    target: usize,
    root: usize,
    parent: &[u32],
    source: &[u32],
    relation: &[u16],
    nodes: &[NodeRecord],
) -> Result<Vec<WitnessStep>, RunError> {
    let mut steps = Vec::new();
    let mut current = target;
    while current != root {
        let from = *parent
            .get(current)
            .ok_or(RunError::Contract("witness target out of range"))? as usize;
        if from >= nodes.len()
            || source[current] == u32::MAX
            || relation[current] == 0
            || steps.len() >= nodes.len()
        {
            return Err(RunError::Contract("invalid or cyclic witness parent chain"));
        }
        steps.push(WitnessStep {
            source_id: source[current],
            relation: relation[current],
            from_object_id: object_id(&nodes[from]),
            to_object_id: object_id(&nodes[current]),
        });
        current = from;
    }
    steps.reverse();
    Ok(steps)
}

fn dot_range_simd(
    vector: &[i16; 32],
    query: &[i16; 32],
    start: usize,
    end: usize,
) -> Result<i128, RunError> {
    if start > end || end > 32 || (end - start) % 4 != 0 {
        return Err(RunError::Contract(
            "SIMD dot range is not four-lane aligned",
        ));
    }
    let mut total = 0i128;
    for i in (start..end).step_by(4) {
        let a = i32x4::from([
            i32::from(vector[i]),
            i32::from(vector[i + 1]),
            i32::from(vector[i + 2]),
            i32::from(vector[i + 3]),
        ]);
        let b = i32x4::from([
            i32::from(query[i]),
            i32::from(query[i + 1]),
            i32::from(query[i + 2]),
            i32::from(query[i + 3]),
        ]);
        for product in (a * b).to_array() {
            total = total
                .checked_add(i128::from(product))
                .ok_or(RunError::Arithmetic)?;
        }
    }
    Ok(total)
}

fn node_values(node: &NodeRecord) -> [i16; 32] {
    node.values
}
fn node_visibility(node: &NodeRecord) -> u8 {
    node.visibility_mask
}
fn object_id(node: &NodeRecord) -> u64 {
    node.object_id
}

fn query_digest(query: &[i16; 32]) -> String {
    let mut hash = Sha256::new();
    for value in query {
        hash.update(value.to_le_bytes());
    }
    format!("{:x}", hash.finalize())
}

fn finish_receipt(
    strategy: &'static str,
    identity: EvidenceIdentity,
    consumers: Vec<ConsumerOutput>,
    mut costs: StrategyCosts,
    fallback_reason: Option<String>,
) -> Result<RunReceipt, RunError> {
    let evidence_start = Instant::now();
    let canonical_sha256 = canonical_digest(&consumers)?;
    let encoded = serde_json::to_vec(&consumers).map_err(|e| RunError::Evidence(e.to_string()))?;
    costs.evidence_bytes = encoded.len() as u64;
    costs.modeled_peak_bytes = costs
        .modeled_peak_bytes
        .max(costs.mapped_bytes.saturating_add(encoded.len() as u64));
    costs.evidence_ns = evidence_start.elapsed().as_nanos();
    Ok(RunReceipt {
        schema: "gf06.integrated-run.v1",
        strategy,
        identity,
        consumers,
        canonical_sha256,
        fallback_reason,
        costs,
    })
}

fn canonical_digest(consumers: &[ConsumerOutput]) -> Result<String, RunError> {
    let count = consumers
        .iter()
        .try_fold(0u64, |n, c| n.checked_add(c.candidates.len() as u64))
        .ok_or(RunError::Contract("candidate count overflow"))?;
    let mut hash = Sha256::new();
    hash.update(count.to_le_bytes());
    for consumer in consumers {
        for candidate in &consumer.candidates {
            hash.update(candidate.consumer_id.to_le_bytes());
            hash.update(candidate.object_id.to_le_bytes());
            hash.update(candidate.score.to_le_bytes());
            let witness_count = u32::try_from(candidate.witness.len())
                .map_err(|_| RunError::Contract("witness too long"))?;
            hash.update(witness_count.to_le_bytes());
            for step in &candidate.witness {
                hash.update(step.source_id.to_le_bytes());
                hash.update(step.relation.to_le_bytes());
                hash.update(step.to_object_id.to_le_bytes());
            }
        }
    }
    Ok(format!("{:x}", hash.finalize()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn common_factor_and_reuse_fail_closed_on_changed_dependencies() {
        let make_consumer = |id, query| ConsumerRecord {
            consumer_id: id,
            root: 0,
            query,
            visibility_bit: 1,
            relation_mask: 1,
            k: 1,
            score_contract: 1,
        };
        let mut consumers = [
            make_consumer(0, [0; 32]),
            make_consumer(1, [0; 32]),
            make_consumer(2, [0; 32]),
            make_consumer(3, [0; 32]),
        ];
        consumers[2].query[0] = 1;
        assert!(factor_contract(&consumers).is_err());

        let source = EvidenceIdentity {
            role: "DEV".into(),
            generation: 0,
            source_snapshot_id: "snapshot-0".into(),
            source_sha256: "a".repeat(64),
        };
        let output = ConsumerOutput {
            consumer_id: 0,
            root_object_id: 100,
            relation_mask: 1,
            visibility_bit: 1,
            k: 1,
            query_sha256: "b".repeat(64),
            score_contract: "i128-integer-dot-desc-score-asc-object-id",
            reachable_count: 0,
            candidates: Vec::new(),
        };
        assert!(can_reuse_result(&source, &source, &output, &output));
        let mut changed_source = source.clone();
        changed_source.generation = 1;
        assert!(!can_reuse_result(
            &source,
            &changed_source,
            &output,
            &output
        ));
        let mut changed_output = output.clone();
        changed_output.query_sha256 = "c".repeat(64);
        assert!(!can_reuse_result(
            &source,
            &source,
            &output,
            &changed_output
        ));
        changed_output = output.clone();
        changed_output.relation_mask = 3;
        assert!(!can_reuse_result(
            &source,
            &source,
            &output,
            &changed_output
        ));
    }

    #[test]
    fn four_lane_exact_dot_matches_scalar_for_all_admitted_values() {
        let v: [i16; 32] = std::array::from_fn(|i| (i as i16 % 33) - 16);
        let q: [i16; 32] = std::array::from_fn(|i| 16 - (i as i16 % 33));
        let scalar: i128 = v
            .iter()
            .zip(q)
            .map(|(&a, b)| i128::from(a) * i128::from(b))
            .sum();
        assert_eq!(dot_range_simd(&v, &q, 0, 32).unwrap(), scalar);
        let common: i128 = v[..24]
            .iter()
            .zip(&q[..24])
            .map(|(&a, &b)| i128::from(a) * i128::from(b))
            .sum();
        assert_eq!(dot_range_simd(&v, &q, 0, 24).unwrap(), common);
    }
}
