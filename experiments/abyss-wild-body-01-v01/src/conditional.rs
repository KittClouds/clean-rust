use hashbrown::HashMap;
use serde::Serialize;

#[derive(Clone, Copy, Debug)]
pub struct World {
    pub values: [u8; 3],
    pub answer: u8,
    pub weight: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct ConditionalResult {
    pub layout: Vec<usize>,
    pub weighted_adaptive_cost: u128,
    pub total_weight: u128,
    pub full_fixed_cost: u128,
    pub states_visited: usize,
}

/// Exact finite-world acquisition-policy oracle for three binary observations and two physical blocks.
/// A block reveals every observation placed in it; observation values are the only runtime inputs.
pub fn solve_three_observation_worlds(
    worlds: &[World],
    layout: [usize; 3],
    block_costs: [u64; 2],
) -> Result<ConditionalResult, &'static str> {
    if worlds.is_empty() || worlds.len() > 63 || layout.iter().any(|&b| b > 1) {
        return Err("world or layout outside bounded exact model");
    }
    if [
        layout.iter().filter(|&&b| b == 0).count(),
        layout.iter().filter(|&&b| b == 1).count(),
    ]
    .contains(&0)
    {
        return Err("both blocks must be represented");
    }
    if layout.iter().filter(|&&b| b == 0).count() > 2
        || layout.iter().filter(|&&b| b == 1).count() > 2
    {
        return Err("block capacity exceeded");
    }
    let mut memo = HashMap::new();
    let all = (1_u64 << worlds.len()) - 1;
    let (weighted, states) = solve_state(worlds, layout, block_costs, all, 0, &mut memo)?;
    let total = worlds.iter().map(|w| w.weight as u128).sum::<u128>();
    let fixed: u128 = (0..2)
        .filter(|block| layout.iter().any(|&b| b == *block))
        .map(|b| block_costs[b] as u128)
        .sum();
    Ok(ConditionalResult {
        layout: layout.to_vec(),
        weighted_adaptive_cost: weighted,
        total_weight: total,
        full_fixed_cost: fixed * total,
        states_visited: states,
    })
}

fn solve_state(
    worlds: &[World],
    layout: [usize; 3],
    costs: [u64; 2],
    feasible: u64,
    acquired: u8,
    memo: &mut HashMap<(u64, u8), u128>,
) -> Result<(u128, usize), &'static str> {
    if feasible == 0 {
        return Err("impossible observation outcome");
    }
    let mut answers = None;
    let mut same = true;
    for (i, w) in worlds.iter().enumerate() {
        if feasible & (1 << i) == 0 {
            continue;
        }
        if let Some(a) = answers {
            if a != w.answer {
                same = false;
                break;
            }
        } else {
            answers = Some(w.answer);
        }
    }
    if same {
        return Ok((0, 1));
    }
    if let Some(value) = memo.get(&(feasible, acquired)) {
        return Ok((*value, 0));
    }
    let mut best = u128::MAX;
    let mut states = 1;
    for block in 0..2 {
        if acquired & (1 << block) != 0 {
            continue;
        }
        let obs_mask = (0..3)
            .filter(|&i| layout[i] == block)
            .fold(0_u8, |m, i| m | (1 << i));
        let mut groups: HashMap<u8, u64> = HashMap::new();
        for (i, w) in worlds.iter().enumerate() {
            if feasible & (1 << i) == 0 {
                continue;
            }
            let key = (0..3)
                .filter(|&o| obs_mask & (1 << o) != 0)
                .fold(0_u8, |k, o| k | ((w.values[o] & 1) << o));
            *groups.entry(key).or_default() |= 1 << i;
        }
        let mut branch_total = 0_u128;
        for mask in groups.values() {
            let (child, visited) =
                solve_state(worlds, layout, costs, *mask, acquired | (1 << block), memo)?;
            branch_total = branch_total
                .checked_add(child)
                .ok_or("conditional cost overflow")?;
            states += visited;
        }
        let weight_here = worlds
            .iter()
            .enumerate()
            .filter(|(i, _)| feasible & (1 << i) != 0)
            .map(|(_, w)| w.weight as u128)
            .sum::<u128>();
        let action = weight_here
            .checked_mul(costs[block] as u128)
            .ok_or("conditional cost overflow")?;
        best = best.min(
            action
                .checked_add(branch_total)
                .ok_or("conditional cost overflow")?,
        );
    }
    if best == u128::MAX {
        return Err("task unresolved under available observations");
    }
    memo.insert((feasible, acquired), best);
    Ok((best, states))
}

pub fn conditional_demo_worlds() -> Vec<World> {
    (0..8)
        .map(|x| {
            let bits = [(x & 1) as u8, ((x >> 1) & 1) as u8, ((x >> 2) & 1) as u8];
            World {
                values: bits,
                // Include branch identity so the root observation is always necessary.
                answer: if bits[0] == 0 { bits[1] } else { 2 + bits[2] },
                weight: 1,
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn conditional_policy_can_avoid_the_unneeded_branch_observation() {
        let worlds = conditional_demo_worlds();
        let grouped_with_common =
            solve_three_observation_worlds(&worlds, [0, 0, 1], [1, 1]).unwrap();
        let root_alone = solve_three_observation_worlds(&worlds, [0, 1, 1], [1, 1]).unwrap();
        assert_eq!(grouped_with_common.weighted_adaptive_cost, 12); // expected 1.5 blocks over 8 worlds
        assert_eq!(grouped_with_common.full_fixed_cost, 16);
        assert_eq!(root_alone.weighted_adaptive_cost, 16);
        assert_eq!(root_alone.full_fixed_cost, 16);
    }

    #[test]
    fn every_observation_is_needed_for_the_parity_task() {
        let worlds = (0..8)
            .map(|x| {
                let b = [(x & 1) as u8, ((x >> 1) & 1) as u8, ((x >> 2) & 1) as u8];
                World {
                    values: b,
                    answer: b[0] ^ b[1] ^ b[2],
                    weight: 1,
                }
            })
            .collect::<Vec<_>>();
        let got = solve_three_observation_worlds(&worlds, [0, 0, 1], [1, 1]).unwrap();
        assert_eq!(got.weighted_adaptive_cost, got.full_fixed_cost);
    }
}
