use hashbrown::HashMap;

#[derive(Clone, Debug)]
pub struct World {
    pub prior: u16,
    pub answer: u8,
    pub facts: u64,
}
#[derive(Clone, Debug)]
pub struct Observation {
    pub fact_bit: u8,
    pub setup_group: u8,
    pub required_fact: Option<(u8, bool)>,
}
#[derive(Clone, Debug)]
pub struct Scenario {
    pub worlds: Vec<World>,
    pub observations: Vec<Observation>,
    pub block_bytes: u64,
    pub setup_bytes: u64,
}
#[derive(Clone, Copy, Debug, Eq, PartialEq, Hash)]
struct State {
    worlds: u64,
    observed: u32,
    open_groups: u64,
}
#[derive(Clone, Debug)]
pub struct Policy {
    pub next: HashMap<(u64, u32, u64), u8>,
    pub expected_numerator: u128,
    pub denominator: u128,
    pub states: u64,
    pub transitions: u64,
    pub construction_cost: u64,
}

impl Scenario {
    pub fn validate(&self) -> Result<(), &'static str> {
        if self.worlds.is_empty()
            || self.worlds.len() > 64
            || self.observations.len() > 32
            || self.block_bytes == 0
        {
            return Err("INVALID_CONDITIONAL_SCOPE");
        }
        if self.worlds.iter().any(|w| w.prior == 0) {
            return Err("INVALID_PRIOR");
        }
        if self
            .observations
            .iter()
            .any(|o| o.fact_bit >= 64 || o.setup_group >= 32)
        {
            return Err("INVALID_OBSERVATION_ID");
        }
        Ok(())
    }
    fn answer_sufficient(&self, mask: u64) -> bool {
        let mut it = self
            .worlds
            .iter()
            .enumerate()
            .filter(|(i, _)| mask & (1u64 << i) != 0)
            .map(|(_, w)| w.answer);
        let Some(a) = it.next() else { return false };
        it.all(|x| x == a)
    }
    fn weight(&self, mask: u64) -> u128 {
        self.worlds
            .iter()
            .enumerate()
            .filter(|(i, _)| mask & (1u64 << i) != 0)
            .map(|(_, w)| w.prior as u128)
            .sum()
    }
    fn lawful(&self, obs: usize, mask: u64, observed: u32) -> bool {
        match self.observations[obs].required_fact {
            None => true,
            Some((bit, value)) => {
                let exists = self
                    .observations
                    .iter()
                    .enumerate()
                    .any(|(i, o)| o.fact_bit == bit && observed & (1u32 << i) != 0);
                if !exists {
                    return false;
                }
                let first = self
                    .worlds
                    .iter()
                    .enumerate()
                    .find(|(i, _)| mask & (1u64 << i) != 0)
                    .map(|(_, w)| w.facts & (1u64 << bit) != 0);
                first == Some(value)
            }
        }
    }
    fn feasible_after(&self, mask: u64, obs: usize, value: bool) -> u64 {
        let bit = 1u64 << self.observations[obs].fact_bit;
        self.worlds
            .iter()
            .enumerate()
            .filter(|(i, w)| mask & (1u64 << i) != 0 && ((w.facts & bit != 0) == value))
            .fold(0u64, |m, (i, _)| m | (1u64 << i))
    }
}

pub fn solve(s: &Scenario, placement: &[u8], build_cost: u64) -> Result<Policy, &'static str> {
    s.validate()?;
    if placement.len() != s.observations.len() {
        return Err("PLACEMENT_LENGTH_MISMATCH");
    }
    if placement.iter().any(|&b| b >= 32) {
        return Err("PLACEMENT_BLOCK_LIMIT");
    }
    let initial = (1u64 << s.worlds.len()) - 1;
    let denom = s.weight(initial);
    let mut memo = HashMap::<State, u128>::new();
    let mut policy = HashMap::new();
    let mut transitions = 0u64;
    fn rec(
        s: &Scenario,
        place: &[u8],
        state: State,
        memo: &mut HashMap<State, u128>,
        policy: &mut HashMap<(u64, u32, u64), u8>,
        trans: &mut u64,
    ) -> Result<u128, &'static str> {
        if let Some(&v) = memo.get(&state) {
            return Ok(v);
        }
        if memo.len() >= crate::MAX_STATES {
            return Err("RESOURCE_REFUSED_STATE_BUDGET");
        }
        if s.answer_sufficient(state.worlds) {
            memo.insert(state, 0);
            return Ok(0);
        }
        let total = s.weight(state.worlds);
        let mut best = None;
        for i in 0..s.observations.len() {
            if state.observed & (1u32 << i) != 0 || !s.lawful(i, state.worlds, state.observed) {
                continue;
            }
            let bit = 1u64 << s.observations[i].fact_bit;
            let zero = state.worlds & s.worlds_mask_without(bit);
            let one = state.worlds & !zero;
            if zero == 0 || one == 0 {
                continue;
            }
            *trans = trans.checked_add(2).ok_or("TRANSITION_OVERFLOW")?;
            if *trans > crate::MAX_TRANSITIONS {
                return Err("RESOURCE_REFUSED_TRANSITION_BUDGET");
            }
            let new_obs = state.observed | (1u32 << i);
            let group = 1u64 << s.observations[i].setup_group;
            let mut inc = 0u128;
            if state.open_groups & group == 0 {
                inc += s.setup_bytes as u128
            }
            let block_group = 1u64 << (place[i] as u32 + 32);
            if state.open_groups & block_group == 0 {
                inc += s.block_bytes as u128
            }
            let next0 = State {
                worlds: zero,
                observed: new_obs,
                open_groups: state.open_groups | group | block_group,
            };
            let next1 = State {
                worlds: one,
                observed: new_obs,
                open_groups: state.open_groups | group | block_group,
            };
            let branch0 = rec(s, place, next0, memo, policy, trans)?;
            let branch1 = rec(s, place, next1, memo, policy, trans)?;
            let cost = total
                .checked_mul(inc)
                .ok_or("EXPECTED_COST_OVERFLOW")?
                .checked_add(branch0)
                .and_then(|x| x.checked_add(branch1))
                .ok_or("EXPECTED_COST_OVERFLOW")?;
            if best.is_none_or(|(c, _)| cost < c) {
                best = Some((cost, i as u8));
            }
        }
        let (cost, action) = best.ok_or("UNRESOLVED_NO_LAWFUL_SUFFICIENT_OBSERVATION")?;
        policy.insert((state.worlds, state.observed, state.open_groups), action);
        memo.insert(state, cost);
        Ok(cost)
    }
    let num = rec(
        s,
        placement,
        State {
            worlds: initial,
            observed: 0,
            open_groups: 0,
        },
        &mut memo,
        &mut policy,
        &mut transitions,
    )?;
    Ok(Policy {
        next: policy,
        expected_numerator: num,
        denominator: denom,
        states: memo.len() as u64,
        transitions,
        construction_cost: build_cost,
    })
}
impl Scenario {
    fn worlds_mask_without(&self, bit: u64) -> u64 {
        self.worlds
            .iter()
            .enumerate()
            .filter(|(_, w)| w.facts & bit == 0)
            .fold(0u64, |m, (i, _)| m | (1u64 << i))
    }
}
impl Policy {
    pub fn expected_bytes(&self) -> f64 {
        self.expected_numerator as f64 / self.denominator as f64
    }
    pub fn execute(
        &self,
        s: &Scenario,
        placement: &[u8],
        world_index: usize,
    ) -> Result<(Vec<u8>, u64), &'static str> {
        if world_index >= s.worlds.len() {
            return Err("INVALID_WORLD_INDEX");
        }
        let mut mask = (1u64 << s.worlds.len()) - 1;
        let mut obs = 0u32;
        let mut opened = 0u64;
        let mut cost = 0u64;
        let mut trace = Vec::new();
        while !s.answer_sufficient(mask) {
            let i = *self
                .next
                .get(&(mask, obs, opened))
                .ok_or("UNRESOLVED_POLICY_STATE")? as usize;
            let spec = &s.observations[i];
            if !s.lawful(i, mask, obs) {
                return Err("POLICY_SELECTED_UNLAWFUL_OBSERVATION");
            }
            let group = 1u64 << spec.setup_group;
            let block_group = 1u64 << (placement[i] as u32 + 32);
            if opened & group == 0 {
                cost = cost.checked_add(s.setup_bytes).ok_or("COST_OVERFLOW")?
            }
            if opened & block_group == 0 {
                cost = cost.checked_add(s.block_bytes).ok_or("COST_OVERFLOW")?
            }
            opened |= group | block_group;
            obs |= 1u32 << i;
            let actual = s.worlds[world_index].facts & (1u64 << spec.fact_bit) != 0;
            mask = s.feasible_after(mask, i, actual);
            trace.push(i as u8);
            if mask == 0 {
                return Err("INVALID_OBSERVATION_TRANSITION");
            }
        }
        Ok((trace, cost))
    }
}

#[derive(Clone, Debug)]
pub struct AdaptiveTrace {
    pub observations: Vec<u8>,
    pub acquired_bytes: u64,
    pub terminal_answer: u8,
    pub states_visited: u64,
}
fn greedy_next(
    s: &Scenario,
    placement: &[u8],
    mask: u64,
    observed: u32,
    opened: u64,
) -> Result<usize, &'static str> {
    let total = s.weight(mask);
    let mut best = None;
    for i in 0..s.observations.len() {
        if observed & (1u32 << i) != 0 || !s.lawful(i, mask, observed) {
            continue;
        }
        let bit = 1u64 << s.observations[i].fact_bit;
        let zero = mask & s.worlds_mask_without(bit);
        let one = mask & !zero;
        if zero == 0 || one == 0 {
            continue;
        }
        let o = &s.observations[i];
        let group = 1u64 << o.setup_group;
        let block = 1u64 << (placement[i] as u32 + 32);
        let cost = (if opened & group == 0 {
            s.setup_bytes
        } else {
            0
        }) + (if opened & block == 0 {
            s.block_bytes
        } else {
            0
        });
        let ambiguous = (s.weight(zero) * s.weight(zero) + s.weight(one) * s.weight(one)) as f64
            / (total.max(1) as f64);
        let score = cost as f64 + ambiguous;
        if best.is_none_or(|(v, _)| score < v) {
            best = Some((score, i));
        }
    }
    best.map(|(_, i)| i)
        .ok_or("UNRESOLVED_NO_LAWFUL_SUFFICIENT_OBSERVATION")
}
/// Runtime selector sees only the current feasible-world set and observations already admitted. The actual world is consulted only after the chosen observation, to simulate its lawful result.
pub fn adaptive_execute(
    s: &Scenario,
    placement: &[u8],
    world_index: usize,
) -> Result<AdaptiveTrace, &'static str> {
    s.validate()?;
    if placement.len() != s.observations.len() || placement.iter().any(|&b| b >= 32) {
        return Err("PLACEMENT_LENGTH_MISMATCH");
    }
    if world_index >= s.worlds.len() {
        return Err("INVALID_WORLD_INDEX");
    }
    let mut mask = (1u64 << s.worlds.len()) - 1;
    let mut observed = 0u32;
    let mut opened = 0u64;
    let mut bytes = 0u64;
    let mut trace = Vec::new();
    let mut states = 0;
    while !s.answer_sufficient(mask) {
        let i = greedy_next(s, placement, mask, observed, opened)?;
        let o = &s.observations[i];
        let group = 1u64 << o.setup_group;
        let block = 1u64 << (placement[i] as u32 + 32);
        if opened & group == 0 {
            bytes = bytes.checked_add(s.setup_bytes).ok_or("COST_OVERFLOW")?
        }
        if opened & block == 0 {
            bytes = bytes.checked_add(s.block_bytes).ok_or("COST_OVERFLOW")?
        }
        opened |= group | block;
        observed |= 1u32 << i;
        let value = s.worlds[world_index].facts & (1u64 << o.fact_bit) != 0;
        mask = s.feasible_after(mask, i, value);
        if mask == 0 {
            return Err("INVALID_OBSERVATION_TRANSITION");
        }
        trace.push(i as u8);
        states += 1;
        if states > s.observations.len() as u64 {
            return Err("OBSERVATION_CYCLE");
        }
    }
    Ok(AdaptiveTrace {
        observations: trace,
        acquired_bytes: bytes,
        terminal_answer: s.worlds[world_index].answer,
        states_visited: states,
    })
}

pub fn enumerate_balanced_placements(
    n: usize,
    blocks: usize,
) -> Result<Vec<Vec<u8>>, &'static str> {
    if n == 0 || n > 12 || blocks == 0 || blocks > 32 {
        return Err("JOINT_ORACLE_SCOPE_REFUSED");
    }
    let min = n / blocks;
    let max = min + usize::from(n % blocks != 0);
    let mut out = Vec::new();
    let mut assign = vec![0u8; n];
    fn rec(
        i: usize,
        n: usize,
        b: usize,
        min: usize,
        max: usize,
        counts: &mut [usize],
        a: &mut [u8],
        out: &mut Vec<Vec<u8>>,
    ) {
        if i == n {
            let lo = *counts.iter().min().unwrap();
            let hi = *counts.iter().max().unwrap();
            if hi - lo <= 1 && counts.iter().all(|&x| x >= min && x <= max) {
                out.push(a.to_vec())
            }
            return;
        }
        for p in 0..b {
            if counts[p] < max {
                counts[p] += 1;
                a[i] = p as u8;
                rec(i + 1, n, b, min, max, counts, a, out);
                counts[p] -= 1
            }
        }
    }
    rec(
        0,
        n,
        blocks,
        min,
        max,
        &mut vec![0; blocks],
        &mut assign,
        &mut out,
    );
    out.sort();
    out.dedup();
    if out.len() > crate::MAX_STATES {
        return Err("RESOURCE_REFUSED_PLACEMENT_ENUMERATION");
    }
    Ok(out)
}
pub fn joint_oracle(
    s: &Scenario,
    observations: usize,
    blocks: usize,
) -> Result<(Vec<u8>, Policy, u128), &'static str> {
    let candidates = enumerate_balanced_placements(observations, blocks)?;
    let mut best = None;
    for p in candidates {
        if let Ok(pol) = solve(s, &p, 0) {
            let cost = pol.expected_numerator;
            if best.as_ref().is_none_or(|(c, _, _, _)| cost < *c) {
                best = Some((cost, p, pol, 0u64));
            }
        }
    }
    let (c, p, pol, _) = best.ok_or("JOINT_ORACLE_NO_FEASIBLE_POLICY")?;
    Ok((p, pol, c))
}

#[cfg(test)]
mod tests {
    use super::*;
    fn toy() -> Scenario {
        Scenario {
            worlds: vec![
                World {
                    prior: 1,
                    answer: 0,
                    facts: 0,
                },
                World {
                    prior: 1,
                    answer: 0,
                    facts: 1,
                },
                World {
                    prior: 1,
                    answer: 1,
                    facts: 2,
                },
                World {
                    prior: 1,
                    answer: 1,
                    facts: 3,
                },
            ],
            observations: vec![
                Observation {
                    fact_bit: 0,
                    setup_group: 0,
                    required_fact: None,
                },
                Observation {
                    fact_bit: 1,
                    setup_group: 1,
                    required_fact: Some((0, false)),
                },
                Observation {
                    fact_bit: 1,
                    setup_group: 1,
                    required_fact: Some((0, true)),
                },
            ],
            block_bytes: 4,
            setup_bytes: 1,
        }
    }
    #[test]
    fn adaptive_policy_observes_only_lawful_paths() {
        let s = toy();
        let p = solve(&s, &[0, 1, 1], 0).unwrap();
        let (a, _) = p.execute(&s, &[0, 1, 1], 0).unwrap();
        let (b, _) = p.execute(&s, &[0, 1, 1], 3).unwrap();
        assert_eq!(a, vec![0, 1]);
        assert_eq!(b, vec![0, 2]);
    }
    #[test]
    fn unavailable_lawful_observation_refuses() {
        let s = Scenario {
            worlds: vec![
                World {
                    prior: 1,
                    answer: 0,
                    facts: 0,
                },
                World {
                    prior: 1,
                    answer: 1,
                    facts: 1,
                },
            ],
            observations: vec![],
            block_bytes: 4,
            setup_bytes: 1,
        };
        assert_eq!(
            solve(&s, &[], 0).unwrap_err(),
            "UNRESOLVED_NO_LAWFUL_SUFFICIENT_OBSERVATION"
        );
    }
    #[test]
    fn joint_oracle_is_bounded_and_exact() {
        let s = toy();
        let (p, pol, _) = joint_oracle(&s, 3, 2).unwrap();
        assert_eq!(p.len(), 3);
        assert!(pol.expected_numerator > 0);
        assert!(pol.states <= crate::MAX_STATES as u64);
    }
}
