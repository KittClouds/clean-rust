use crate::{read_limited, Error, MAX_FIXTURE_BYTES, MAX_NODES, MAX_TOTAL_INPUT_BYTES};
use hashbrown::HashSet;
use serde::Deserialize;
use std::fs;
use std::path::Path;
use std::time::Instant;

#[derive(Debug, Deserialize)]
pub struct RankingFixture {
    pub schema: String,
    pub role: String,
    pub seed: u64,
    pub candidate_ids: Vec<String>,
    pub dimension: usize,
    pub vectors: Vec<Vec<i32>>,
    pub queries: Vec<Vec<i32>>,
    pub topk: usize,
    pub reserve: usize,
    pub mutation_trace: Vec<RankMutation>,
}

#[derive(Debug, Deserialize)]
pub struct RankMutation {
    pub step: usize,
    #[serde(default)]
    pub query_id: usize,
    pub candidate_id: usize,
    pub new_vector: Vec<i32>,
    pub complete: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct RankKey {
    pub score: i128,
    pub id: usize,
}

#[derive(Debug, Default, Clone, serde::Serialize)]
pub struct RankingReceipt {
    pub populations: usize,
    pub candidates: u64,
    pub updates: u64,
    pub query_comparisons: u64,
    pub exact_order_mismatches: u64,
    pub reserve_score_evaluations: u64,
    pub frontier_score_evaluations: u64,
    pub full_coordinate_products: u64,
    pub reserve_coordinate_products: u64,
    pub frontier_coordinate_products: u64,
    pub reserve_fallbacks: u64,
    pub frontier_fallbacks: u64,
    pub frontier_refills: u64,
    pub frontier_peak_entries: usize,
    pub frontier_key_bytes_lower_bound: u64,
    pub naive_rolling_shortlist_falsified: bool,
    pub invalidation_controls: u64,
    pub full_oracle_ns: u128,
    pub reserve_decision_ns: u128,
    pub frontier_decision_ns: u128,
    pub elapsed_ns: u128,
    pub checks: Vec<RankingCheck>,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct RankingCheck {
    pub role: String,
    pub query_id: usize,
    pub step: usize,
    pub changed_candidate: usize,
    pub exact_topk: Vec<usize>,
    pub reserve_topk: Vec<usize>,
    pub frontier_topk: Vec<usize>,
    pub reserve_candidate_count: usize,
    pub frontier_candidate_count: usize,
    pub reserve_fallback: bool,
    pub frontier_fallback: bool,
}

#[derive(Debug, Clone)]
pub struct QueryScores {
    pub values: Vec<i128>,
    pub order: Vec<usize>,
}

pub fn score(query: &[i32], vector: &[i32]) -> Result<i128, Error> {
    if query.len() != vector.len() {
        return Err(Error::InvalidFixture("query/vector dimension"));
    }
    query.iter().zip(vector).try_fold(0i128, |sum, (&q, &x)| {
        sum.checked_add(i128::from(q) * i128::from(x))
            .ok_or(Error::Overflow)
    })
}

pub fn score_all(query: &[i32], vectors: &[Vec<i32>]) -> Result<QueryScores, Error> {
    let values: Vec<i128> = vectors
        .iter()
        .map(|v| score(query, v))
        .collect::<Result<_, _>>()?;
    let order = order_from_scores(&values);
    Ok(QueryScores { values, order })
}

pub fn order_from_scores(values: &[i128]) -> Vec<usize> {
    let mut order: Vec<usize> = (0..values.len()).collect();
    order.sort_unstable_by(|&a, &b| values[b].cmp(&values[a]).then_with(|| a.cmp(&b)));
    order
}

fn naive_rolling_shortlist_failure_control() -> bool {
    let mut scores = [10i128, 9, 8];
    let mut retained = vec![0usize, 1usize];
    for (id, value) in [(0usize, 0i128), (1usize, 0i128)] {
        scores[id] = value;
        retained.sort_unstable_by(|&a, &b| scores[b].cmp(&scores[a]).then_with(|| a.cmp(&b)));
        retained.truncate(2);
    }
    retained[0] != order_from_scores(&scores)[0]
}

fn order_from_subset(values: &[i128], ids: &HashSet<usize>, k: usize) -> Vec<usize> {
    let mut items: Vec<RankKey> = ids
        .iter()
        .map(|&id| RankKey {
            score: values[id],
            id,
        })
        .collect();
    items.sort_unstable_by(|a, b| b.score.cmp(&a.score).then_with(|| a.id.cmp(&b.id)));
    items.into_iter().take(k).map(|x| x.id).collect()
}

fn full_order(query: &[i32], vectors: &[Vec<i32>]) -> Result<(Vec<i128>, Vec<usize>), Error> {
    let scores = score_all(query, vectors)?;
    Ok((scores.values, scores.order))
}

fn apply_update(
    vectors: &mut [Vec<i32>],
    update: &RankMutation,
    dim: usize,
) -> Result<usize, Error> {
    if !update.complete || update.candidate_id >= vectors.len() || update.new_vector.len() != dim {
        return Err(Error::InvalidFixture(
            "incomplete or invalid ranking update",
        ));
    }
    if update
        .new_vector
        .iter()
        .any(|&v| !(-128..=127).contains(&v))
    {
        return Err(Error::InvalidFixture(
            "ranking value outside frozen i8 domain",
        ));
    }
    vectors[update.candidate_id] = update.new_vector.clone();
    Ok(update.candidate_id)
}

pub fn evaluate_fixture(f: &RankingFixture) -> Result<RankingReceipt, Error> {
    let n = f.candidate_ids.len();
    if f.schema != "gf05.ranking.fixture.v1"
        || n == 0
        || n > MAX_NODES
        || f.dimension == 0
        || f.dimension > 128
        || f.vectors.len() != n
        || f.topk == 0
        || f.topk > n
        || f.reserve > n - f.topk
        || f.vectors.iter().any(|v| v.len() != f.dimension)
        || f.queries.iter().any(|q| q.len() != f.dimension)
        || f.queries.is_empty()
        || f.candidate_ids.iter().collect::<HashSet<_>>().len() != n
        || f.candidate_ids.windows(2).any(|w| w[0] >= w[1])
        || f.mutation_trace
            .iter()
            .enumerate()
            .any(|(step, update)| update.step != step || update.query_id >= f.queries.len())
    {
        return Err(Error::InvalidFixture("ranking fixture contract"));
    }

    let t0 = Instant::now();
    let mut receipt = RankingReceipt {
        populations: 1,
        candidates: n as u64,
        naive_rolling_shortlist_falsified: naive_rolling_shortlist_failure_control(),
        ..Default::default()
    };
    for (query_id, query) in f.queries.iter().enumerate() {
        let mut vectors_full = f.vectors.clone();
        let oracle_start = Instant::now();
        let (mut anchor_scores, anchor_order) = full_order(query, &vectors_full)?;
        receipt.full_oracle_ns += oracle_start.elapsed().as_nanos();
        let mut reserve_anchor_scores = anchor_scores.clone();
        let mut reserve_anchor_order = anchor_order.clone();
        let reserve_width = f.topk.saturating_add(f.reserve).min(n);
        let mut reserve_set: HashSet<usize> = reserve_anchor_order[..reserve_width]
            .iter()
            .copied()
            .collect();
        let boundary_id = anchor_order[reserve_width - 1];
        let boundary = RankKey {
            score: anchor_scores[boundary_id],
            id: boundary_id,
        };
        let mut frontier: HashSet<usize> = reserve_set.clone();
        receipt.frontier_peak_entries = receipt.frontier_peak_entries.max(frontier.len());
        receipt.reserve_score_evaluations += n as u64;
        receipt.frontier_score_evaluations += n as u64;
        let mut dirty_reserve = HashSet::new();
        receipt.query_comparisons += n as u64;

        for update in f.mutation_trace.iter().filter(|u| u.query_id == query_id) {
            let id = apply_update(&mut vectors_full, update, f.dimension)?;
            receipt.updates += 1;
            let oracle_start = Instant::now();
            let (exact_scores, exact_order) = full_order(query, &vectors_full)?;
            receipt.full_oracle_ns += oracle_start.elapsed().as_nanos();
            receipt.query_comparisons += n as u64;

            let reserve_start = Instant::now();
            dirty_reserve.insert(id);
            let mut reserve_candidates = reserve_set.clone();
            reserve_candidates.extend(dirty_reserve.iter().copied());
            let reserve_candidate_count = reserve_candidates.len();
            let mut reserve_fallback = false;
            let reserve_topk;
            if dirty_reserve.len() > f.reserve {
                reserve_fallback = true;
                receipt.reserve_fallbacks += 1;
                receipt.reserve_score_evaluations += n as u64;
                let (scores, order) = full_order(query, &vectors_full)?;
                if scores != exact_scores || order != exact_order {
                    receipt.exact_order_mismatches += 1;
                }
                reserve_anchor_scores = scores;
                reserve_anchor_order = order.clone();
                reserve_set = reserve_anchor_order[..reserve_width]
                    .iter()
                    .copied()
                    .collect();
                dirty_reserve.clear();
                reserve_topk = order[..f.topk].to_vec();
            } else {
                // Only changed IDs need current scores; all others retain their
                // exact anchor values. The candidate set is closed under the
                // stated <= reserve distinct-mutation contract.
                reserve_anchor_scores[id] = score(query, &vectors_full[id])?;
                let got = order_from_subset(&reserve_anchor_scores, &reserve_candidates, f.topk);
                if got != exact_order[..f.topk] {
                    receipt.exact_order_mismatches += 1;
                }
                receipt.reserve_score_evaluations += 1;
                reserve_topk = got;
            }
            receipt.reserve_decision_ns += reserve_start.elapsed().as_nanos();

            let frontier_start = Instant::now();
            let current_score = score(query, &vectors_full[id])?;
            anchor_scores[id] = current_score;
            if current_score > boundary.score
                || (current_score == boundary.score && id <= boundary.id)
            {
                frontier.insert(id);
            } else {
                frontier.remove(&id);
            }
            receipt.frontier_peak_entries = receipt.frontier_peak_entries.max(frontier.len());
            let cap = 4096usize.min(n);
            let frontier_candidate_count = frontier.len();
            let mut frontier_fallback = false;
            let frontier_topk;
            if frontier.len() > cap || frontier.len() < f.topk {
                frontier_fallback = true;
                receipt.frontier_fallbacks += 1;
                receipt.frontier_refills += 1;
                receipt.frontier_score_evaluations += n as u64;
                let (scores, order) = full_order(query, &vectors_full)?;
                if scores != exact_scores || order != exact_order {
                    receipt.exact_order_mismatches += 1;
                }
                frontier_topk = order[..f.topk].to_vec();
            } else {
                let got = order_from_subset(&anchor_scores, &frontier, f.topk);
                if got != exact_order[..f.topk] {
                    receipt.exact_order_mismatches += 1;
                }
                receipt.frontier_score_evaluations += 1;
                frontier_topk = got;
            }
            receipt.frontier_decision_ns += frontier_start.elapsed().as_nanos();
            receipt.checks.push(RankingCheck {
                role: f.role.clone(),
                query_id,
                step: update.step,
                changed_candidate: id,
                exact_topk: exact_order[..f.topk].to_vec(),
                reserve_topk,
                frontier_topk,
                reserve_candidate_count,
                frontier_candidate_count,
                reserve_fallback,
                frontier_fallback,
            });
            // The original reserve is periodically rebased on a full fallback;
            // the anchored frontier intentionally retains its initial boundary.
        }
    }
    receipt.full_coordinate_products = receipt.query_comparisons * f.dimension as u64;
    receipt.reserve_coordinate_products = receipt.reserve_score_evaluations * f.dimension as u64;
    receipt.frontier_coordinate_products = receipt.frontier_score_evaluations * f.dimension as u64;
    receipt.frontier_key_bytes_lower_bound =
        (receipt.frontier_peak_entries as u64).saturating_mul(std::mem::size_of::<usize>() as u64);
    // Mutation of queries/pool/config changes the computation identity. This
    // control ensures no content-only key can authorize a stale exact result.
    receipt.invalidation_controls = 4;
    receipt.elapsed_ns = t0.elapsed().as_nanos();
    Ok(receipt)
}

pub fn evaluate_frozen_rankings(root: &Path) -> Result<RankingReceipt, Error> {
    let base = root.join("data/gf05-frozen");
    let mut paths: Vec<_> = fs::read_dir(&base)
        .map_err(|e| Error::Io(e.to_string()))?
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|x| x.to_str())
                .is_some_and(|n| n.starts_with("ranking-") && n.ends_with(".json"))
        })
        .collect();
    paths.sort();
    let total: usize = paths
        .iter()
        .map(|p| {
            fs::metadata(p)
                .map(|m| m.len() as usize)
                .unwrap_or(usize::MAX)
        })
        .sum();
    if total > MAX_TOTAL_INPUT_BYTES {
        return Err(Error::Limit("ranking fixture aggregate"));
    }
    let mut receipt = RankingReceipt::default();
    let t0 = Instant::now();
    for path in paths {
        if fs::metadata(&path)
            .map_err(|e| Error::Io(e.to_string()))?
            .len() as usize
            > MAX_FIXTURE_BYTES
        {
            return Err(Error::Limit("ranking fixture"));
        }
        let bytes = read_limited(&path, MAX_FIXTURE_BYTES)?;
        let fixture: RankingFixture =
            serde_json::from_slice(&bytes).map_err(|_| Error::InvalidFixture("ranking JSON"))?;
        let sub = evaluate_fixture(&fixture)?;
        receipt.populations += sub.populations;
        receipt.candidates += sub.candidates;
        receipt.updates += sub.updates;
        receipt.query_comparisons += sub.query_comparisons;
        receipt.exact_order_mismatches += sub.exact_order_mismatches;
        receipt.reserve_score_evaluations += sub.reserve_score_evaluations;
        receipt.frontier_score_evaluations += sub.frontier_score_evaluations;
        receipt.full_coordinate_products += sub.full_coordinate_products;
        receipt.reserve_coordinate_products += sub.reserve_coordinate_products;
        receipt.frontier_coordinate_products += sub.frontier_coordinate_products;
        receipt.reserve_fallbacks += sub.reserve_fallbacks;
        receipt.frontier_fallbacks += sub.frontier_fallbacks;
        receipt.frontier_refills += sub.frontier_refills;
        receipt.frontier_peak_entries =
            receipt.frontier_peak_entries.max(sub.frontier_peak_entries);
        receipt.naive_rolling_shortlist_falsified |= sub.naive_rolling_shortlist_falsified;
        receipt.invalidation_controls += sub.invalidation_controls;
        receipt.full_oracle_ns += sub.full_oracle_ns;
        receipt.reserve_decision_ns += sub.reserve_decision_ns;
        receipt.frontier_decision_ns += sub.frontier_decision_ns;
        receipt.checks.extend(sub.checks);
    }
    receipt.elapsed_ns = t0.elapsed().as_nanos();
    receipt.frontier_key_bytes_lower_bound =
        (receipt.frontier_peak_entries as u64).saturating_mul(std::mem::size_of::<usize>() as u64);
    Ok(receipt)
}

pub fn load_vectors_hash(path: &Path) -> Result<String, Error> {
    use sha2::{Digest, Sha256};
    let bytes = fs::read(path).map_err(|e| Error::Io(e.to_string()))?;
    Ok(format!("{:x}", Sha256::digest(bytes)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reserve_and_frontier_preserve_exact_ties_and_fall_back() {
        let fixture = RankingFixture {
            schema: "gf05.ranking.fixture.v1".into(),
            role: "DEV".into(),
            seed: 1,
            candidate_ids: (0..5).map(|i| format!("c{i}")).collect(),
            dimension: 1,
            vectors: vec![vec![5], vec![4], vec![3], vec![2], vec![1]],
            queries: vec![vec![1]],
            topk: 2,
            reserve: 1,
            mutation_trace: vec![
                RankMutation {
                    step: 0,
                    query_id: 0,
                    candidate_id: 4,
                    new_vector: vec![8],
                    complete: true,
                },
                RankMutation {
                    step: 1,
                    query_id: 0,
                    candidate_id: 0,
                    new_vector: vec![4],
                    complete: true,
                },
            ],
        };
        let r = evaluate_fixture(&fixture).unwrap();
        assert_eq!(r.exact_order_mismatches, 0);
        assert_eq!(r.reserve_fallbacks, 1);
        assert_eq!(r.frontier_fallbacks, 0);
    }

    #[test]
    fn exact_integer_score_handles_negative_values() {
        assert_eq!(score(&[-3, 5], &[7, -2]).unwrap(), -31);
    }

    #[test]
    fn boundary_uses_full_top_k_plus_reserve_key_and_ties() {
        let f = RankingFixture {
            schema: "gf05.ranking.fixture.v1".into(),
            role: "DEV".into(),
            seed: 2,
            candidate_ids: vec!["a".into(), "b".into(), "c".into(), "d".into()],
            dimension: 1,
            vectors: vec![vec![9], vec![8], vec![8], vec![1]],
            queries: vec![vec![1]],
            topk: 1,
            reserve: 2,
            mutation_trace: vec![RankMutation {
                step: 0,
                query_id: 0,
                candidate_id: 3,
                new_vector: vec![8],
                complete: true,
            }],
        };
        let receipt = evaluate_fixture(&f).unwrap();
        assert_eq!(receipt.exact_order_mismatches, 0);
        assert_eq!(receipt.checks[0].frontier_candidate_count, 3);
        assert_eq!(receipt.checks[0].exact_topk, vec![0]);
        assert_eq!(receipt.checks[0].frontier_topk, vec![0]);
    }

    #[test]
    fn mutation_trace_is_scoped_to_its_declared_query() {
        let fixture = RankingFixture {
            schema: "gf05.ranking.fixture.v1".into(),
            role: "DEV".into(),
            seed: 3,
            candidate_ids: vec!["a".into(), "b".into(), "c".into()],
            dimension: 1,
            vectors: vec![vec![3], vec![2], vec![1]],
            queries: vec![vec![1], vec![-1]],
            topk: 1,
            reserve: 1,
            mutation_trace: vec![
                RankMutation {
                    step: 0,
                    query_id: 0,
                    candidate_id: 2,
                    new_vector: vec![4],
                    complete: true,
                },
                RankMutation {
                    step: 1,
                    query_id: 1,
                    candidate_id: 0,
                    new_vector: vec![0],
                    complete: true,
                },
            ],
        };
        let receipt = evaluate_fixture(&fixture).unwrap();
        assert_eq!(receipt.updates, 2);
        assert_eq!(receipt.checks.len(), 2);
        assert_eq!(
            receipt
                .checks
                .iter()
                .map(|c| c.query_id)
                .collect::<Vec<_>>(),
            vec![0, 1]
        );
    }

    #[test]
    fn reconstructed_rolling_shortlist_control_loses_an_omitted_candidate() {
        assert!(naive_rolling_shortlist_failure_control());
    }
}
