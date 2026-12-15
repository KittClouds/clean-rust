use hashbrown::HashMap;
use serde::Deserialize;
use std::collections::HashMap as StdHashMap;

const MAX_WORLDS: usize = 128;
const MAX_OPS: usize = 63;
const MAX_STATES: usize = 100_000;
const MAX_TRANSITIONS: usize = 1_000_000;

#[derive(Clone, Debug, Deserialize)]
pub struct WorldFixture {
    pub id: String,
    pub worlds: Vec<serde_json::Value>,
    pub observations: Vec<Observation>,
    pub task_values: Vec<i64>,
    pub weights: Vec<u64>,
    #[serde(default)]
    pub setup_costs: StdHashMap<String, u64>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Observation {
    pub id: String,
    pub outcomes: Vec<i64>,
    pub cost: u64,
    pub setup: Option<String>,
}

#[derive(Clone, Debug)]
struct PreparedObservation {
    outcomes: Vec<i64>,
    cost: u128,
    setup: Option<(u8, u128)>,
}

#[derive(Clone, Debug, serde::Serialize)]
pub struct PlanResult {
    pub id: String,
    pub status: String,
    pub world_count: usize,
    pub observation_count: usize,
    pub total_weight: u128,
    pub adaptive_expected_cost_num: Option<u128>,
    pub fixed_expected_cost_num: Option<u128>,
    pub expected_cost_den: u128,
    pub adaptive_vs_fixed_ratio: Option<f64>,
    pub memo_states: usize,
    pub transitions: usize,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
struct State {
    worlds: u128,
    setups: u64,
    acquired: u64,
}

pub fn solve_fixture(f: &WorldFixture) -> Result<PlanResult, &'static str> {
    let n = f.worlds.len();
    if n == 0 || n > MAX_WORLDS || f.task_values.len() != n || f.weights.len() != n {
        return Err("world shape exceeds bounded planner contract");
    }
    if f.observations.is_empty()
        || f.observations.len() > MAX_OPS
        || f.observations.iter().any(|o| o.outcomes.len() != n)
    {
        return Err("observation shape exceeds bounded planner contract");
    }
    if f.weights.iter().any(|&w| w == 0) {
        return Err("world weights must be positive");
    }
    let total_weight = f
        .weights
        .iter()
        .try_fold(0u128, |s, &w| s.checked_add(u128::from(w)))
        .ok_or("weight overflow")?;
    let mut setup_names: Vec<&str> = f
        .observations
        .iter()
        .filter_map(|o| o.setup.as_deref())
        .collect();
    setup_names.sort_unstable();
    setup_names.dedup();
    if setup_names.len() > 63 {
        return Err("setup count exceeds bitmask capacity");
    }
    let prepared: Vec<PreparedObservation> = f
        .observations
        .iter()
        .map(|o| {
            let setup = o.setup.as_deref().map(|name| {
                let i = setup_names.binary_search(&name).expect("listed setup");
                (i as u8, u128::from(*f.setup_costs.get(name).unwrap_or(&0)))
            });
            PreparedObservation {
                outcomes: o.outcomes.clone(),
                cost: u128::from(o.cost),
                setup,
            }
        })
        .collect();
    let all = if n == 128 {
        u128::MAX
    } else {
        (1u128 << n) - 1
    };
    let mut solver = DynamicSolver {
        values: &f.task_values,
        weights: &f.weights,
        observations: &prepared,
        memo: HashMap::new(),
        transitions: 0,
    };
    let adaptive = solver.solve(State {
        worlds: all,
        setups: 0,
        acquired: 0,
    })?;
    let fixed = best_fixed_cost(&f.task_values, &f.weights, &prepared, &setup_names)?;
    let ratio = adaptive.zip(fixed).and_then(|(a, b)| {
        if a == 0 {
            None
        } else {
            Some(b as f64 / a as f64)
        }
    });
    Ok(PlanResult {
        id: f.id.clone(),
        status: if adaptive.is_some() {
            "EXACT_PLAN".into()
        } else {
            "UNRESOLVED_NO_ADMITTED_PLAN".into()
        },
        world_count: n,
        observation_count: prepared.len(),
        total_weight,
        adaptive_expected_cost_num: adaptive,
        fixed_expected_cost_num: fixed,
        expected_cost_den: total_weight,
        adaptive_vs_fixed_ratio: ratio,
        memo_states: solver.memo.len(),
        transitions: solver.transitions,
    })
}

struct DynamicSolver<'a> {
    values: &'a [i64],
    weights: &'a [u64],
    observations: &'a [PreparedObservation],
    memo: HashMap<State, Option<u128>>,
    transitions: usize,
}

impl DynamicSolver<'_> {
    fn solve(&mut self, state: State) -> Result<Option<u128>, &'static str> {
        if let Some(&v) = self.memo.get(&state) {
            return Ok(v);
        }
        if self.memo.len() >= MAX_STATES {
            return Err("planner state budget exhausted");
        }
        let first = first_bit(state.worlds).ok_or("empty feasible-world set")?;
        let resolved = each_bit(state.worlds).all(|i| self.values[i] == self.values[first]);
        if resolved {
            self.memo.insert(state, Some(0));
            return Ok(Some(0));
        }
        let total = weight_sum(state.worlds, self.weights)?;
        let mut best = None;
        for op_i in 0..self.observations.len() {
            let op = self.observations[op_i].clone();
            let bit = 1u64 << op_i;
            if state.acquired & bit != 0 {
                continue;
            }
            self.transitions += 1;
            if self.transitions > MAX_TRANSITIONS {
                return Err("planner transition budget exhausted");
            }
            let (setup_bit, setup_cost) = op.setup.map(|(i, c)| (1u64 << i, c)).unwrap_or((0, 0));
            let first_open = setup_bit != 0 && state.setups & setup_bit == 0;
            let call_cost = op
                .cost
                .checked_add(if first_open { setup_cost } else { 0 })
                .ok_or("action cost overflow")?;
            let mut groups: HashMap<i64, u128> = HashMap::new();
            for i in each_bit(state.worlds) {
                *groups.entry(op.outcomes[i]).or_insert(0) |= 1u128 << i;
            }
            let mut candidate = call_cost
                .checked_mul(total)
                .ok_or("weighted cost overflow")?;
            let next = State {
                worlds: 0,
                setups: state.setups | setup_bit,
                acquired: state.acquired | bit,
            };
            let mut feasible = true;
            for child_mask in groups.into_values() {
                self.transitions += 1;
                if self.transitions > MAX_TRANSITIONS {
                    return Err("planner transition budget exhausted");
                }
                let child = self.solve(State {
                    worlds: child_mask,
                    ..next
                })?;
                match child {
                    Some(v) => {
                        candidate = candidate.checked_add(v).ok_or("expected cost overflow")?
                    }
                    None => {
                        feasible = false;
                        break;
                    }
                }
            }
            if feasible && best.map_or(true, |b| candidate < b) {
                best = Some(candidate);
            }
        }
        self.memo.insert(state, best);
        Ok(best)
    }
}

fn best_fixed_cost(
    values: &[i64],
    weights: &[u64],
    ops: &[PreparedObservation],
    setup_names: &[&str],
) -> Result<Option<u128>, &'static str> {
    if ops.len() > 12 {
        return Err("fixed-order comparator cap is 12 operations");
    }
    let n = values.len();
    let all = if n == 128 {
        u128::MAX
    } else {
        (1u128 << n) - 1
    };
    let mut best = None;
    let mut sequence = Vec::with_capacity(ops.len());
    enumerate_sequences(0, ops.len(), &mut sequence, &mut |seq| {
        if let Some(cost) =
            fixed_sequence_cost(all, 0, 0, 0, seq, values, weights, ops, setup_names)?
        {
            if best.map_or(true, |b| cost < b) {
                best = Some(cost);
            }
        }
        Ok(())
    })?;
    Ok(best)
}

fn enumerate_sequences<F>(
    mask: u64,
    n: usize,
    seq: &mut Vec<usize>,
    f: &mut F,
) -> Result<(), &'static str>
where
    F: FnMut(&[usize]) -> Result<(), &'static str>,
{
    f(seq)?;
    if seq.len() == n {
        return Ok(());
    }
    for i in 0..n {
        let bit = 1u64 << i;
        if mask & bit == 0 {
            seq.push(i);
            enumerate_sequences(mask | bit, n, seq, f)?;
            seq.pop();
        }
    }
    Ok(())
}

fn fixed_sequence_cost(
    worlds: u128,
    index: usize,
    setups: u64,
    acquired: u64,
    seq: &[usize],
    values: &[i64],
    weights: &[u64],
    ops: &[PreparedObservation],
    _setup_names: &[&str],
) -> Result<Option<u128>, &'static str> {
    let first = first_bit(worlds).ok_or("empty fixed comparator state")?;
    if each_bit(worlds).all(|i| values[i] == values[first]) {
        return Ok(Some(0));
    }
    if index >= seq.len() {
        return Ok(None);
    }
    let op_i = seq[index];
    let op = &ops[op_i];
    let bit = 1u64 << op_i;
    if acquired & bit != 0 {
        return Err("fixed plan repeated observation");
    }
    let (setup_bit, setup_cost) = op.setup.map(|(i, c)| (1u64 << i, c)).unwrap_or((0, 0));
    let call_cost = op
        .cost
        .checked_add(if setup_bit != 0 && setups & setup_bit == 0 {
            setup_cost
        } else {
            0
        })
        .ok_or("fixed action cost overflow")?;
    let mut total = call_cost
        .checked_mul(weight_sum(worlds, weights)?)
        .ok_or("fixed weighted cost overflow")?;
    let mut groups: HashMap<i64, u128> = HashMap::new();
    for i in each_bit(worlds) {
        *groups.entry(op.outcomes[i]).or_insert(0) |= 1u128 << i;
    }
    for child in groups.into_values() {
        match fixed_sequence_cost(
            child,
            index + 1,
            setups | setup_bit,
            acquired | bit,
            seq,
            values,
            weights,
            ops,
            _setup_names,
        )? {
            Some(v) => total = total.checked_add(v).ok_or("fixed expected cost overflow")?,
            None => return Ok(None),
        }
    }
    Ok(Some(total))
}

fn first_bit(mask: u128) -> Option<usize> {
    (mask != 0).then(|| mask.trailing_zeros() as usize)
}
fn each_bit(mut mask: u128) -> impl Iterator<Item = usize> {
    std::iter::from_fn(move || {
        if mask == 0 {
            None
        } else {
            let i = mask.trailing_zeros() as usize;
            mask &= mask - 1;
            Some(i)
        }
    })
}
fn weight_sum(mask: u128, weights: &[u64]) -> Result<u128, &'static str> {
    each_bit(mask).try_fold(0u128, |s, i| {
        s.checked_add(u128::from(weights[i]))
            .ok_or("weight sum overflow")
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn xor_requires_both_complementary_reads() {
        let raw = include_str!("../../../data/frozen/reference-worlds-v01.json");
        let doc: serde_json::Value = serde_json::from_str(raw).unwrap();
        let fixture: WorldFixture = serde_json::from_value(doc["fixtures"][0].clone()).unwrap();
        let result = solve_fixture(&fixture).unwrap();
        assert_eq!(result.adaptive_expected_cost_num, Some(8));
        assert_eq!(result.fixed_expected_cost_num, Some(8));
    }
    #[test]
    fn impossible_task_stays_unresolved() {
        let raw = include_str!("../../../data/frozen/reference-worlds-v01.json");
        let doc: serde_json::Value = serde_json::from_str(raw).unwrap();
        let fixture: WorldFixture = serde_json::from_value(doc["fixtures"][4].clone()).unwrap();
        assert_eq!(
            solve_fixture(&fixture).unwrap().adaptive_expected_cost_num,
            None
        );
    }
}
