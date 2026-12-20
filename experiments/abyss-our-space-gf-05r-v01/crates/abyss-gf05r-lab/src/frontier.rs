use crate::{score_scalar, score_simd, PopulationFixture, RankAction};
use hashbrown::HashMap;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::mem::size_of;
use std::time::Instant;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Policy {
    FullScan,
    FixedUnbounded,
    FixedCapacityRescan,
    RisingBoundary,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Key {
    score: i128,
    id: usize,
}

fn precedes(a: Key, b: Key) -> bool {
    a.score > b.score || (a.score == b.score && a.id < b.id)
}

fn sort_keys(keys: &mut [Key]) {
    keys.sort_unstable_by(|a, b| b.score.cmp(&a.score).then_with(|| a.id.cmp(&b.id)));
}

#[derive(Debug, Default, Clone, Serialize)]
pub struct PhaseNs {
    pub construction: u128,
    pub mutation_validation: u128,
    pub score_and_index_update: u128,
    pub cap_or_refill: u128,
    pub exact_output: u128,
    pub path_total: u128,
}

#[derive(Debug, Default, Clone, Serialize)]
pub struct Counters {
    pub actions: u64,
    pub score_evaluations: u64,
    pub coordinate_products: u64,
    pub full_scans: u64,
    pub capacity_rebases: u64,
    pub rising_trims: u64,
    pub refills: u64,
    pub peak_frontier_entries: usize,
    pub frontier_map_capacity: usize,
    pub exact_mismatches: u64,
    pub candidate_state_bytes_lower_bound: u64,
    pub source_vector_bytes: u64,
    pub index_bytes_lower_bound: u64,
    pub scalar_score_fallbacks: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct TimingDistribution {
    pub repeats: usize,
    pub min_ns: u128,
    pub median_ns: u128,
    pub p90_ns: u128,
    pub max_ns: u128,
}

#[derive(Debug, Clone, Serialize)]
pub struct PolicyResult {
    pub role: String,
    pub policy: Policy,
    pub capacity: Option<usize>,
    pub independent_oracle_ns: u128,
    pub timing: TimingDistribution,
    pub phase_median: PhaseNs,
    pub counters: Counters,
    pub observed_trace_sha256: String,
    pub oracle_trace_sha256: String,
    pub matches_independent_oracle: bool,
    pub exact_output_contract: String,
}

#[derive(Debug, Clone)]
pub struct OracleTrace {
    pub answers: Vec<Vec<usize>>,
    pub answer_sha256: String,
    pub elapsed_ns: u128,
    pub score_evaluations: u64,
}

#[derive(Debug)]
struct State {
    vectors: Vec<Vec<i32>>,
    active: Vec<bool>,
    query: Vec<i32>,
    frontier: HashMap<usize, Key>,
    boundary: Option<Key>,
    policy: Policy,
    capacity: Option<usize>,
    k: usize,
    reserve: usize,
    dimension: usize,
    counters: Counters,
    phases: PhaseNs,
}

pub fn capacities(f: &PopulationFixture) -> Vec<usize> {
    let n = f.candidate_vectors.len();
    let mut values = vec![f.topk, f.topk.saturating_add(8), f.topk + f.reserve];
    for width in [64usize, 256, 4096] {
        values.push(width.min(n));
    }
    values
        .into_iter()
        .map(|m| m.min(n))
        .filter(|&m| m >= f.topk)
        .fold(Vec::new(), |mut acc, m| {
            if !acc.contains(&m) {
                acc.push(m);
            }
            acc
        })
}

pub fn oracle_trace(f: &PopulationFixture) -> Result<OracleTrace, String> {
    crate::validate_fixture(f).map_err(str::to_owned)?;
    let start = Instant::now();
    let mut vectors = clone_vectors_guarded(&f.candidate_vectors)?;
    let mut active = vec_filled_guarded(vectors.len(), false)?;
    for &id in &f.initial_active {
        active[id] = true;
    }
    let mut answers = Vec::new();
    answers
        .try_reserve_exact(f.actions.len())
        .map_err(|_| "oracle trace allocation refused".to_string())?;
    let mut evals = 0u64;
    for action in &f.actions {
        apply_action(&mut vectors, &mut active, action, f.dimension)?;
        let mut keys = full_keys_scalar(&f.query, &vectors, &active)?;
        evals += active.iter().filter(|&&v| v).count() as u64;
        sort_keys(&mut keys);
        answers.push(ordered_topk(keys, f.topk)?);
    }
    let answer_sha256 = hash_answers(&answers);
    Ok(OracleTrace {
        answers,
        answer_sha256,
        elapsed_ns: start.elapsed().as_nanos(),
        score_evaluations: evals,
    })
}

pub fn run_policy(
    f: &PopulationFixture,
    oracle: &OracleTrace,
    policy: Policy,
    capacity: Option<usize>,
    repeats: usize,
) -> Result<PolicyResult, String> {
    if repeats < 3 || oracle.answers.len() != f.actions.len() {
        return Err("repeats or oracle trace contract".into());
    }
    if matches!(policy, Policy::FixedCapacityRescan | Policy::RisingBoundary)
        && capacity.map_or(true, |m| m < f.topk || m > f.candidate_vectors.len())
    {
        return Err("capacity must be between k and universe size".into());
    }
    let mut samples = Vec::new();
    samples
        .try_reserve_exact(repeats)
        .map_err(|_| "timing sample allocation refused".to_string())?;
    let mut phase_samples = Vec::new();
    phase_samples
        .try_reserve_exact(repeats)
        .map_err(|_| "phase sample allocation refused".to_string())?;
    let mut final_counters = Counters::default();
    let mut observed_digest = String::new();
    for _ in 0..repeats {
        let mut state = State::new(f, policy, capacity)?;
        let mut observed_answers = Vec::new();
        observed_answers
            .try_reserve_exact(f.actions.len())
            .map_err(|_| "observed trace allocation refused".to_string())?;
        for (step, action) in f.actions.iter().enumerate() {
            let update_start = Instant::now();
            apply_action(
                &mut state.vectors,
                &mut state.active,
                action,
                state.dimension,
            )?;
            state.phases.mutation_validation += update_start.elapsed().as_nanos();
            state.counters.actions += 1;

            if policy == Policy::FullScan {
                let scan_start = Instant::now();
                let mut keys = state.scan_simd()?;
                state.phases.score_and_index_update += scan_start.elapsed().as_nanos();
                state.counters.full_scans += 1;
                sort_keys(&mut keys);
                let output_start = Instant::now();
                let got = ordered_topk(keys, f.topk)?;
                state.phases.exact_output += output_start.elapsed().as_nanos();
                if got != oracle.answers[step] {
                    state.counters.exact_mismatches += 1;
                }
                observed_answers.push(got);
            } else {
                let index_start = Instant::now();
                let cap_before = state.phases.cap_or_refill;
                state.update_frontier(action)?;
                let index_ns = index_start.elapsed().as_nanos();
                state.phases.score_and_index_update +=
                    index_ns.saturating_sub(state.phases.cap_or_refill.saturating_sub(cap_before));
                let output_start = Instant::now();
                let got = state.frontier_topk()?;
                state.phases.exact_output += output_start.elapsed().as_nanos();
                if got != oracle.answers[step] {
                    state.counters.exact_mismatches += 1;
                }
                observed_answers.push(got);
            }
            state.counters.peak_frontier_entries = state
                .counters
                .peak_frontier_entries
                .max(state.frontier.len());
        }
        state.phases.path_total = state
            .phases
            .construction
            .saturating_add(state.phases.mutation_validation)
            .saturating_add(state.phases.score_and_index_update)
            .saturating_add(state.phases.cap_or_refill)
            .saturating_add(state.phases.exact_output);
        samples.push(state.phases.path_total);
        phase_samples.push(state.phases.clone());
        observed_digest = hash_answers(&observed_answers);
        final_counters = state.counters;
    }
    let phase_median = median_phase(&phase_samples);
    let timing = distribution(samples);
    Ok(PolicyResult {
        role: f.role.clone(),
        policy,
        capacity,
        independent_oracle_ns: oracle.elapsed_ns,
        timing,
        phase_median,
        counters: final_counters,
        matches_independent_oracle: observed_digest == oracle.answer_sha256,
        observed_trace_sha256: observed_digest,
        oracle_trace_sha256: oracle.answer_sha256.clone(),
        exact_output_contract: "current active identity set; exact score descending, id ascending; top min(k, active_count)".into(),
    })
}

impl State {
    fn new(f: &PopulationFixture, policy: Policy, capacity: Option<usize>) -> Result<Self, String> {
        let start = Instant::now();
        let mut state = Self {
            vectors: clone_vectors_guarded(&f.candidate_vectors)?,
            active: vec_filled_guarded(f.candidate_vectors.len(), false)?,
            query: clone_i32_guarded(&f.query)?,
            frontier: HashMap::new(),
            boundary: None,
            policy,
            capacity,
            k: f.topk,
            reserve: f.reserve,
            dimension: f.dimension,
            counters: Counters::default(),
            phases: PhaseNs::default(),
        };
        for &id in &f.initial_active {
            state.active[id] = true;
        }
        if policy != Policy::FullScan {
            let mut keys = state.scan_simd()?;
            sort_keys(&mut keys);
            state.counters.full_scans += 1;
            let width = match policy {
                Policy::FixedUnbounded => (f.topk + f.reserve).min(keys.len()),
                Policy::FixedCapacityRescan | Policy::RisingBoundary => {
                    capacity.unwrap_or(f.topk).min(keys.len())
                }
                Policy::FullScan => 0,
            };
            if width > 0 {
                state.boundary = Some(keys[width - 1]);
                state
                    .frontier
                    .try_reserve(width)
                    .map_err(|_| "frontier construction allocation refused".to_string())?;
                for key in keys.iter().take(width) {
                    state.frontier.insert(key.id, *key);
                }
            }
        }
        state.refresh_memory_accounting();
        state.phases.construction = start.elapsed().as_nanos();
        Ok(state)
    }

    fn scan_simd(&mut self) -> Result<Vec<Key>, String> {
        let mut keys = Vec::new();
        keys.try_reserve_exact(self.active.iter().filter(|&&x| x).count())
            .map_err(|_| "full-scan score buffer allocation refused".to_string())?;
        for (id, (&active, vector)) in self.active.iter().zip(&self.vectors).enumerate() {
            if active {
                if self
                    .query
                    .iter()
                    .chain(vector)
                    .any(|&v| !(-128..=127).contains(&v))
                {
                    self.counters.scalar_score_fallbacks += 1;
                }
                let score = score_simd(&self.query, vector)?;
                keys.push(Key { score, id });
            }
        }
        self.counters.score_evaluations += keys.len() as u64;
        self.counters.coordinate_products += (keys.len() * self.dimension) as u64;
        self.counters.scalar_score_fallbacks += 0;
        Ok(keys)
    }

    fn update_frontier(&mut self, action: &RankAction) -> Result<(), String> {
        let id = match action {
            RankAction::Insert { candidate_id, .. } | RankAction::Update { candidate_id, .. } => {
                *candidate_id
            }
            RankAction::Delete { candidate_id, .. } => *candidate_id,
        };
        self.frontier.remove(&id);
        if self.active[id] {
            if self
                .query
                .iter()
                .chain(&self.vectors[id])
                .any(|&v| !(-128..=127).contains(&v))
            {
                self.counters.scalar_score_fallbacks += 1;
            }
            let key = Key {
                score: score_simd(&self.query, &self.vectors[id])?,
                id,
            };
            self.counters.score_evaluations += 1;
            self.counters.coordinate_products += self.dimension as u64;
            if self.boundary.map_or(true, |b| precedes(key, b) || key == b) {
                if let Some(cap) = self.capacity.filter(|&cap| self.frontier.len() >= cap) {
                    let cap_start = Instant::now();
                    match self.policy {
                        Policy::FixedCapacityRescan => {
                            self.rebase(cap)?;
                            self.counters.capacity_rebases += 1;
                        }
                        Policy::RisingBoundary => {
                            if let Some(worst) = self.worst_frontier_key() {
                                if precedes(key, worst) {
                                    self.frontier.remove(&worst.id);
                                    self.frontier.insert(key.id, key);
                                    self.boundary = self.worst_frontier_key();
                                    self.counters.rising_trims += 1;
                                }
                            }
                        }
                        _ => self.insert_frontier(key)?,
                    }
                    self.phases.cap_or_refill += cap_start.elapsed().as_nanos();
                } else {
                    self.insert_frontier(key)?;
                }
            }
        }
        self.counters.peak_frontier_entries =
            self.counters.peak_frontier_entries.max(self.frontier.len());

        let active_count = self.active.iter().filter(|&&x| x).count();
        let required = self.k.min(active_count);
        if self.frontier.len() < required {
            let cap_start = Instant::now();
            let refill_cap = self.capacity.unwrap_or(self.k + self.reserve);
            self.rebase(refill_cap)?;
            self.counters.refills += 1;
            self.phases.cap_or_refill += cap_start.elapsed().as_nanos();
        }
        self.refresh_memory_accounting();
        Ok(())
    }

    fn insert_frontier(&mut self, key: Key) -> Result<(), String> {
        self.frontier
            .try_reserve(1)
            .map_err(|_| "frontier update allocation refused".to_string())?;
        self.frontier.insert(key.id, key);
        Ok(())
    }

    fn worst_frontier_key(&self) -> Option<Key> {
        let mut worst = None;
        for &candidate in self.frontier.values() {
            if worst.map_or(true, |current| precedes(current, candidate)) {
                worst = Some(candidate);
            }
        }
        worst
    }

    fn rebase(&mut self, width: usize) -> Result<(), String> {
        let mut keys = self.scan_simd()?;
        sort_keys(&mut keys);
        self.counters.full_scans += 1;
        keys.truncate(width.min(keys.len()));
        self.frontier.clear();
        self.frontier.shrink_to(keys.len());
        self.frontier
            .try_reserve(keys.len())
            .map_err(|_| "frontier rebase allocation refused".to_string())?;
        for key in keys.iter().copied() {
            self.frontier.insert(key.id, key);
        }
        self.boundary = keys.last().copied();
        Ok(())
    }

    fn frontier_topk(&self) -> Result<Vec<usize>, String> {
        let mut keys = Vec::new();
        keys.try_reserve_exact(self.frontier.len())
            .map_err(|_| "frontier output scratch allocation refused".to_string())?;
        keys.extend(self.frontier.values().copied());
        sort_keys(&mut keys);
        ordered_topk(keys, self.k)
    }

    fn refresh_memory_accounting(&mut self) {
        self.counters.frontier_map_capacity = self
            .counters
            .frontier_map_capacity
            .max(self.frontier.capacity());
        self.counters.source_vector_bytes = self
            .vectors
            .iter()
            .map(|v| (v.capacity() * size_of::<i32>()) as u64)
            .sum();
        let map_entries = self.frontier.capacity() as u64;
        let index_bytes = map_entries
            .saturating_mul(size_of::<(usize, Key)>() as u64)
            .saturating_add(map_entries);
        self.counters.index_bytes_lower_bound =
            self.counters.index_bytes_lower_bound.max(index_bytes);
        self.counters.candidate_state_bytes_lower_bound =
            self.counters.candidate_state_bytes_lower_bound.max(
                self.counters
                    .source_vector_bytes
                    .saturating_add(self.active.capacity() as u64)
                    .saturating_add(index_bytes),
            );
    }
}

fn apply_action(
    vectors: &mut [Vec<i32>],
    active: &mut [bool],
    action: &RankAction,
    dimension: usize,
) -> Result<(), String> {
    let (id, complete) = match action {
        RankAction::Insert {
            candidate_id,
            complete,
            ..
        }
        | RankAction::Update {
            candidate_id,
            complete,
            ..
        }
        | RankAction::Delete {
            candidate_id,
            complete,
            ..
        } => (*candidate_id, *complete),
    };
    if !complete || id >= vectors.len() {
        return Err("incomplete or out-of-range mutation".into());
    }
    match action {
        RankAction::Insert { vector, .. } => {
            if active[id] || vector.len() != dimension {
                return Err("insert must be complete and target an inactive identity".into());
            }
            vectors[id].copy_from_slice(vector);
            active[id] = true;
        }
        RankAction::Update { vector, .. } => {
            if !active[id] || vector.len() != dimension {
                return Err("update must target an active identity with matching dimension".into());
            }
            vectors[id].copy_from_slice(vector);
        }
        RankAction::Delete { .. } => {
            if !active[id] {
                return Err("delete must target an active identity".into());
            }
            active[id] = false;
        }
    }
    Ok(())
}

fn full_keys_scalar(
    query: &[i32],
    vectors: &[Vec<i32>],
    active: &[bool],
) -> Result<Vec<Key>, String> {
    let mut keys = Vec::new();
    keys.try_reserve_exact(active.iter().filter(|&&x| x).count())
        .map_err(|_| "independent oracle score buffer allocation refused".to_string())?;
    for (id, (&is_active, vector)) in active.iter().zip(vectors).enumerate() {
        if is_active {
            keys.push(Key {
                score: score_scalar(query, vector)?,
                id,
            });
        }
    }
    Ok(keys)
}

fn ordered_topk(keys: Vec<Key>, k: usize) -> Result<Vec<usize>, String> {
    let mut output = Vec::new();
    output
        .try_reserve_exact(k.min(keys.len()))
        .map_err(|_| "ranking output allocation refused".to_string())?;
    output.extend(keys.into_iter().take(k).map(|key| key.id));
    Ok(output)
}

fn clone_vectors_guarded(vectors: &[Vec<i32>]) -> Result<Vec<Vec<i32>>, String> {
    let mut output = Vec::new();
    output
        .try_reserve_exact(vectors.len())
        .map_err(|_| "candidate store allocation refused".to_string())?;
    for vector in vectors {
        let mut copy = Vec::new();
        copy.try_reserve_exact(vector.len())
            .map_err(|_| "candidate vector allocation refused".to_string())?;
        copy.extend_from_slice(vector);
        output.push(copy);
    }
    Ok(output)
}

fn clone_i32_guarded(values: &[i32]) -> Result<Vec<i32>, String> {
    let mut output = Vec::new();
    output
        .try_reserve_exact(values.len())
        .map_err(|_| "query vector allocation refused".to_string())?;
    output.extend_from_slice(values);
    Ok(output)
}

fn vec_filled_guarded<T: Clone>(len: usize, value: T) -> Result<Vec<T>, String> {
    let mut output = Vec::new();
    output
        .try_reserve_exact(len)
        .map_err(|_| "state bitmap allocation refused".to_string())?;
    output.resize(len, value);
    Ok(output)
}

fn distribution(mut samples: Vec<u128>) -> TimingDistribution {
    samples.sort_unstable();
    let at = |p: usize| samples[((samples.len() - 1) * p + 99) / 100];
    TimingDistribution {
        repeats: samples.len(),
        min_ns: samples[0],
        median_ns: samples[(samples.len() - 1) / 2],
        p90_ns: at(90),
        max_ns: samples[samples.len() - 1],
    }
}

fn median_phase(samples: &[PhaseNs]) -> PhaseNs {
    let pick = |f: fn(&PhaseNs) -> u128| {
        let mut values: Vec<u128> = samples.iter().map(f).collect();
        values.sort_unstable();
        values[(values.len() - 1) / 2]
    };
    PhaseNs {
        construction: pick(|x| x.construction),
        mutation_validation: pick(|x| x.mutation_validation),
        score_and_index_update: pick(|x| x.score_and_index_update),
        cap_or_refill: pick(|x| x.cap_or_refill),
        exact_output: pick(|x| x.exact_output),
        path_total: pick(|x| x.path_total),
    }
}

fn hash_answers(answers: &[Vec<usize>]) -> String {
    let mut hasher = Sha256::new();
    hasher.update((answers.len() as u64).to_le_bytes());
    for answer in answers {
        hasher.update((answer.len() as u32).to_le_bytes());
        for &id in answer {
            hasher.update((id as u64).to_le_bytes());
        }
    }
    format!("{:x}", hasher.finalize())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn burst_delete_fixture() -> PopulationFixture {
        PopulationFixture {
            schema: "gf05r.ranking.fixture.v1".into(),
            role: "CONTROL".into(),
            seed: 0xA005_0003,
            dimension: 1,
            candidate_vectors: vec![vec![10], vec![9], vec![8], vec![13], vec![12], vec![11]],
            initial_active: vec![0, 1, 2],
            query: vec![1],
            topk: 2,
            reserve: 1,
            actions: vec![
                RankAction::Insert {
                    step: 0,
                    candidate_id: 3,
                    vector: vec![13],
                    complete: true,
                },
                RankAction::Insert {
                    step: 1,
                    candidate_id: 4,
                    vector: vec![12],
                    complete: true,
                },
                RankAction::Insert {
                    step: 2,
                    candidate_id: 5,
                    vector: vec![11],
                    complete: true,
                },
                RankAction::Delete {
                    step: 3,
                    candidate_id: 3,
                    complete: true,
                },
                RankAction::Delete {
                    step: 4,
                    candidate_id: 4,
                    complete: true,
                },
            ],
        }
    }

    #[test]
    fn burst_then_deletion_preserves_exactness_and_exposes_refill_cost() {
        let f = burst_delete_fixture();
        let oracle = oracle_trace(&f).unwrap();
        let fixed = run_policy(&f, &oracle, Policy::FixedUnbounded, None, 3).unwrap();
        let capped = run_policy(&f, &oracle, Policy::FixedCapacityRescan, Some(3), 3).unwrap();
        let rising = run_policy(&f, &oracle, Policy::RisingBoundary, Some(3), 3).unwrap();
        assert_eq!(fixed.counters.exact_mismatches, 0);
        assert_eq!(capped.counters.exact_mismatches, 0);
        assert_eq!(rising.counters.exact_mismatches, 0);
        assert_eq!(rising.counters.refills, 1);
        assert_eq!(rising.counters.rising_trims, 3);
        assert!(capped.counters.capacity_rebases >= 3);
        assert!(fixed.counters.peak_frontier_entries > 3);
    }

    #[test]
    fn strict_tie_order_and_incomplete_delivery_are_exact_or_refused() {
        let mut f = burst_delete_fixture();
        f.actions = vec![RankAction::Insert {
            step: 0,
            candidate_id: 3,
            vector: vec![10],
            complete: true,
        }];
        let oracle = oracle_trace(&f).unwrap();
        let result = run_policy(&f, &oracle, Policy::RisingBoundary, Some(3), 3).unwrap();
        assert_eq!(result.counters.exact_mismatches, 0);
        f.actions[0] = RankAction::Insert {
            step: 0,
            candidate_id: 3,
            vector: vec![10],
            complete: false,
        };
        assert!(oracle_trace(&f).is_err());
    }
}
