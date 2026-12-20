use crate::vertex_cover::{CoverResult, minimum_weighted_bipartite_cover};
use std::collections::{HashMap, HashSet};

#[derive(Clone, Debug)]
pub struct IntervalCandidate {
    pub id: u32,
    pub lower: i128,
    pub upper: i128,
    pub cost: u64,
}

pub trait ExactScoreSource {
    fn acquire(&mut self, id: u32) -> Result<i128, &'static str>;
}

#[derive(Clone, Debug, serde::Serialize)]
pub struct RefinementOracle {
    pub realized_winners: Vec<u32>,
    pub mandatory_ids: Vec<u32>,
    pub either_endpoint_edges: Vec<(u32, u32)>,
    pub min_cost: u128,
    pub cover: CoverResult,
    pub interval_obligations: usize,
}

#[derive(Clone, Copy, Debug)]
pub enum Policy {
    FixedId,
    Widest,
    UnresolvedPerCost,
    AmbiguousPerCost,
    SetupAware,
}

#[derive(Clone, Debug, serde::Serialize)]
pub struct SelectorResult {
    pub policy: String,
    pub acquired_ids: Vec<u32>,
    pub output_ids: Vec<u32>,
    pub exact_scores: Vec<i128>,
    pub cost: u128,
    pub setup_cost: u128,
    pub stopping_certificate: String,
}

pub fn ex_post_oracle(
    candidates: &[IntervalCandidate],
    realized: &HashMap<u32, i128>,
    k: usize,
) -> Result<RefinementOracle, &'static str> {
    validate(candidates, k)?;
    if realized.len() != candidates.len()
        || candidates.iter().any(|c| !realized.contains_key(&c.id))
    {
        return Err("oracle score coverage incomplete");
    }
    if candidates
        .iter()
        .any(|c| realized[&c.id] < c.lower || realized[&c.id] > c.upper)
    {
        return Err("realized score falls outside interval");
    }
    let mut ranked = candidates.to_vec();
    ranked.sort_unstable_by(|a, b| {
        realized[&b.id]
            .cmp(&realized[&a.id])
            .then_with(|| a.id.cmp(&b.id))
    });
    let winners: Vec<u32> = ranked[..k].iter().map(|x| x.id).collect();
    let winner_set: HashSet<u32> = winners.iter().copied().collect();
    let by_id: HashMap<u32, &IntervalCandidate> = candidates.iter().map(|c| (c.id, c)).collect();
    let mut mandatory = HashSet::new();
    let mut either = Vec::new();
    let mut obligations = 0usize;

    for w in candidates.iter().filter(|x| winner_set.contains(&x.id)) {
        for o in candidates.iter().filter(|x| !winner_set.contains(&x.id)) {
            if outranks(w.lower, w.id, o.upper, o.id) {
                continue;
            }
            obligations += 1;
            let winner_alone = outranks(realized[&w.id], w.id, o.upper, o.id);
            let outsider_alone = outranks(w.lower, w.id, realized[&o.id], o.id);
            match (winner_alone, outsider_alone) {
                (true, true) => either.push((w.id, o.id)),
                (true, false) => {
                    mandatory.insert(w.id);
                }
                (false, true) => {
                    mandatory.insert(o.id);
                }
                (false, false) => {
                    mandatory.insert(w.id);
                    mandatory.insert(o.id);
                }
            }
        }
    }
    let mut mandatory_ids: Vec<u32> = mandatory.iter().copied().collect();
    mandatory_ids.sort_unstable();
    let mandatory_cost = mandatory_ids
        .iter()
        .try_fold(0u128, |sum, id| sum.checked_add(u128::from(by_id[id].cost)))
        .ok_or("mandatory refinement cost overflow")?;
    let filtered: Vec<(u32, u32)> = either
        .into_iter()
        .filter(|(w, o)| !mandatory.contains(w) && !mandatory.contains(o))
        .collect();
    let left_ids = winners.clone();
    let right_ids: Vec<u32> = candidates
        .iter()
        .filter(|c| !winner_set.contains(&c.id))
        .map(|c| c.id)
        .collect();
    let left_costs: Vec<u64> = left_ids.iter().map(|id| by_id[id].cost).collect();
    let right_costs: Vec<u64> = right_ids.iter().map(|id| by_id[id].cost).collect();
    let edges: Vec<(usize, usize)> = filtered
        .iter()
        .filter_map(|(w, o)| {
            Some((
                left_ids.iter().position(|x| x == w)?,
                right_ids.iter().position(|x| x == o)?,
            ))
        })
        .collect();
    let cover = if edges.is_empty() {
        CoverResult {
            cost: 0,
            left: vec![],
            right: vec![],
        }
    } else {
        minimum_weighted_bipartite_cover(&left_costs, &right_costs, &edges)?
    };
    let min_cost = mandatory_cost
        .checked_add(cover.cost)
        .ok_or("refinement oracle cost overflow")?;
    Ok(RefinementOracle {
        realized_winners: winners,
        mandatory_ids,
        either_endpoint_edges: filtered,
        min_cost,
        cover,
        interval_obligations: obligations,
    })
}

pub fn run_selector(
    candidates: &[IntervalCandidate],
    k: usize,
    policy: Policy,
    setup_fee: u64,
    source: &mut dyn ExactScoreSource,
) -> Result<SelectorResult, &'static str> {
    validate(candidates, k)?;
    let mut current = candidates.to_vec();
    let mut acquired = HashMap::<u32, i128>::new();
    let mut active_setup = HashSet::new();
    let mut base_cost = 0u128;
    let mut setup_cost = 0u128;
    let mut acquisitions = 0usize;
    loop {
        if let Some(winners) = certified_winners(&current, k) {
            for id in &winners {
                if !acquired.contains_key(id) {
                    let c = current
                        .iter()
                        .find(|c| c.id == *id)
                        .ok_or("winner missing")?;
                    let exact = source.acquire(*id)?;
                    if exact < c.lower || exact > c.upper {
                        return Err("exact observation contradicts certified interval");
                    }
                    acquired.insert(*id, exact);
                    base_cost = base_cost
                        .checked_add(u128::from(c.cost))
                        .ok_or("selector cost overflow")?;
                    if matches!(policy, Policy::SetupAware) && active_setup.insert(c.id % 4) {
                        setup_cost = setup_cost
                            .checked_add(u128::from(setup_fee))
                            .ok_or("setup cost overflow")?;
                    }
                }
            }
            let mut output: Vec<(u32, i128)> = winners
                .iter()
                .map(|id| (*id, *acquired.get(id).expect("winner score acquired")))
                .collect();
            output.sort_unstable_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            let ids = output.iter().map(|x| x.0).collect();
            let scores = output.iter().map(|x| x.1).collect();
            let total = base_cost
                .checked_add(setup_cost)
                .ok_or("selector total cost overflow")?;
            return Ok(SelectorResult {
                policy: policy_name(policy).into(),
                acquired_ids: sorted_ids(&acquired.keys().copied().collect()),
                output_ids: ids,
                exact_scores: scores,
                cost: total,
                setup_cost,
                stopping_certificate:
                    "interval membership certified; exact winner scores completed".into(),
            });
        }
        if acquisitions >= candidates.len() {
            return Err("all exact observations acquired without a certificate");
        }
        let acquired_ids: HashSet<u32> = acquired.keys().copied().collect();
        let id = choose_candidate(&current, k, &acquired_ids, &active_setup, policy, setup_fee)
            .ok_or("no admissible refinement operation")?;
        let c = current
            .iter()
            .find(|c| c.id == id)
            .ok_or("selected candidate missing")?;
        if acquired.contains_key(&id) {
            return Err("selector repeated an acquired observation");
        }
        let exact = source.acquire(id)?;
        if exact < c.lower || exact > c.upper {
            return Err("exact observation contradicts certified interval");
        }
        acquired.insert(id, exact);
        base_cost = base_cost
            .checked_add(u128::from(c.cost))
            .ok_or("selector cost overflow")?;
        if matches!(policy, Policy::SetupAware) && active_setup.insert(id % 4) {
            setup_cost = setup_cost
                .checked_add(u128::from(setup_fee))
                .ok_or("setup cost overflow")?;
        }
        acquisitions += 1;
        let selected = current
            .iter_mut()
            .find(|x| x.id == id)
            .ok_or("selected candidate missing")?;
        selected.lower = exact;
        selected.upper = exact;
    }
}

fn choose_candidate(
    candidates: &[IntervalCandidate],
    k: usize,
    acquired: &HashSet<u32>,
    setups: &HashSet<u32>,
    policy: Policy,
    setup_fee: u64,
) -> Option<u32> {
    let tentative = tentative_winners(candidates, k)?;
    let mut incident = HashMap::<u32, u64>::new();
    for w in candidates.iter().filter(|x| tentative.contains(&x.id)) {
        for o in candidates.iter().filter(|x| !tentative.contains(&x.id)) {
            if !outranks(w.lower, w.id, o.upper, o.id) {
                *incident.entry(w.id).or_default() += 1;
                *incident.entry(o.id).or_default() += 1;
            }
        }
    }
    candidates
        .iter()
        .filter(|x| !acquired.contains(&x.id) && x.lower != x.upper)
        .max_by(|a, b| {
            let wa = incident.get(&a.id).copied().unwrap_or(0);
            let wb = incident.get(&b.id).copied().unwrap_or(0);
            match policy {
                Policy::FixedId => b.id.cmp(&a.id),
                Policy::Widest => a
                    .upper
                    .saturating_sub(a.lower)
                    .cmp(&b.upper.saturating_sub(b.lower))
                    .then_with(|| b.id.cmp(&a.id)),
                Policy::UnresolvedPerCost => wa.cmp(&wb).then_with(|| b.id.cmp(&a.id)),
                Policy::AmbiguousPerCost | Policy::SetupAware => {
                    let ca = u128::from(a.cost)
                        + if matches!(policy, Policy::SetupAware) && !setups.contains(&(a.id % 4)) {
                            u128::from(setup_fee)
                        } else {
                            0
                        };
                    let cb = u128::from(b.cost)
                        + if matches!(policy, Policy::SetupAware) && !setups.contains(&(b.id % 4)) {
                            u128::from(setup_fee)
                        } else {
                            0
                        };
                    (u128::from(wa) * cb)
                        .cmp(&(u128::from(wb) * ca))
                        .then_with(|| b.id.cmp(&a.id))
                }
            }
        })
        .map(|x| x.id)
}

fn certified_winners(candidates: &[IntervalCandidate], k: usize) -> Option<Vec<u32>> {
    let mut order: Vec<&IntervalCandidate> = candidates.iter().collect();
    order.sort_unstable_by(|a, b| b.lower.cmp(&a.lower).then_with(|| a.id.cmp(&b.id)));
    let winners = &order[..k];
    let boundary = winners[k - 1];
    order[k..]
        .iter()
        .all(|o| outranks(boundary.lower, boundary.id, o.upper, o.id))
        .then(|| winners.iter().map(|x| x.id).collect())
}

fn tentative_winners(candidates: &[IntervalCandidate], k: usize) -> Option<HashSet<u32>> {
    let mut order: Vec<&IntervalCandidate> = candidates.iter().collect();
    order.sort_unstable_by(|a, b| b.lower.cmp(&a.lower).then_with(|| a.id.cmp(&b.id)));
    Some(order[..k].iter().map(|x| x.id).collect())
}

fn outranks(a: i128, aid: u32, b: i128, bid: u32) -> bool {
    a > b || (a == b && aid < bid)
}

fn validate(candidates: &[IntervalCandidate], k: usize) -> Result<(), &'static str> {
    if k == 0
        || k >= candidates.len()
        || candidates.iter().any(|x| x.lower > x.upper || x.cost == 0)
    {
        return Err("invalid interval-ranking candidate contract");
    }
    if candidates
        .iter()
        .map(|x| x.id)
        .collect::<HashSet<_>>()
        .len()
        != candidates.len()
    {
        return Err("duplicate candidate identity");
    }
    Ok(())
}

fn policy_name(policy: Policy) -> &'static str {
    match policy {
        Policy::FixedId => "fixed-id-order",
        Policy::Widest => "widest-interval",
        Policy::UnresolvedPerCost => "unresolved-comparison-count",
        Policy::AmbiguousPerCost => "cost-aware-ambiguity",
        Policy::SetupAware => "setup-aware-ambiguity",
    }
}

fn sorted_ids(set: &HashSet<u32>) -> Vec<u32> {
    let mut out: Vec<u32> = set.iter().copied().collect();
    out.sort_unstable();
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn selectors_are_exact_and_regret_nonnegative() {
        let c = vec![
            IntervalCandidate {
                id: 0,
                lower: 7,
                upper: 13,
                cost: 3,
            },
            IntervalCandidate {
                id: 1,
                lower: 5,
                upper: 11,
                cost: 4,
            },
            IntervalCandidate {
                id: 2,
                lower: 1,
                upper: 8,
                cost: 2,
            },
            IntervalCandidate {
                id: 3,
                lower: -1,
                upper: 4,
                cost: 1,
            },
        ];
        struct Scores(HashMap<u32, i128>);
        impl ExactScoreSource for Scores {
            fn acquire(&mut self, id: u32) -> Result<i128, &'static str> {
                self.0.get(&id).copied().ok_or("not admitted")
            }
        }
        let realized = HashMap::from([(0, 10), (1, 9), (2, 5), (3, 0)]);
        let oracle = ex_post_oracle(&c, &realized, 1).unwrap();
        for policy in [
            Policy::FixedId,
            Policy::Widest,
            Policy::UnresolvedPerCost,
            Policy::AmbiguousPerCost,
            Policy::SetupAware,
        ] {
            let mut source = Scores(realized.clone());
            let got = run_selector(&c, 1, policy, 2, &mut source).unwrap();
            assert_eq!(got.output_ids, vec![0]);
            assert_eq!(got.exact_scores, vec![10]);
            assert!(got.cost >= oracle.min_cost);
        }
    }

    #[test]
    fn strict_tie_obligation_respects_canonical_id() {
        assert!(outranks(4, 1, 4, 2));
        assert!(!outranks(4, 2, 4, 1));
    }
}
