use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};
use smallvec::SmallVec;

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Request {
    pub items: Vec<u32>,
    #[serde(default = "one")]
    pub weight: u64,
}
fn one() -> u64 {
    1
}
#[derive(Clone, Debug)]
pub struct Workload {
    pub requests: Vec<Request>,
}
impl Workload {
    pub fn validate(&self, n: usize) -> Result<(), &'static str> {
        if self.requests.len() > 50_000 {
            return Err("RESOURCE_REFUSED_REQUEST_COUNT");
        }
        if self
            .requests
            .iter()
            .any(|r| r.items.iter().any(|&x| x as usize >= n))
        {
            return Err("INVALID_ITEM_ID");
        }
        Ok(())
    }
    pub fn total_weight(&self) -> u128 {
        self.requests.iter().map(|r| r.weight as u128).sum()
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Placement {
    pub item_to_page: Vec<u32>,
    pub page_capacity: usize,
    pub order: Vec<u32>,
}
impl Placement {
    pub fn from_order(order: Vec<u32>, page_capacity: usize) -> Result<Self, &'static str> {
        if page_capacity == 0
            || order.is_empty()
            || order.len() > crate::MAX_OBJECTS
            || order.len() % page_capacity != 0
        {
            return Err("INVALID_PLACEMENT_SHAPE");
        }
        let mut map = vec![u32::MAX; order.len()];
        for (slot, &id) in order.iter().enumerate() {
            let i = id as usize;
            if i >= map.len() || map[i] != u32::MAX {
                return Err("INVALID_PLACEMENT_PERMUTATION");
            }
            map[i] = (slot / page_capacity) as u32;
        }
        if map.iter().any(|&x| x == u32::MAX) {
            return Err("INVALID_PLACEMENT_PERMUTATION");
        }
        Ok(Self {
            item_to_page: map,
            page_capacity,
            order,
        })
    }
    pub fn request_pages(&self, items: &[u32]) -> u32 {
        let mut pages = SmallVec::<[u32; 16]>::new();
        for &i in items {
            let p = self.item_to_page[i as usize];
            if !pages.contains(&p) {
                pages.push(p)
            }
        }
        pages.len() as u32
    }
    pub fn weighted_touches(&self, w: &Workload) -> u128 {
        w.requests
            .iter()
            .map(|r| self.request_pages(&r.items) as u128 * r.weight as u128)
            .sum()
    }
    pub fn distinct_pages(&self, items: &[u32]) -> Vec<u32> {
        let mut s: HashSet<u32> = items
            .iter()
            .map(|&i| self.item_to_page[i as usize])
            .collect();
        let mut v: Vec<u32> = s.drain().collect();
        v.sort_unstable();
        v
    }
}

#[derive(Clone, Debug)]
pub struct ExactPlacement {
    pub placement: Placement,
    pub objective: u128,
    pub partitions: u64,
}
fn objective(groups: &[Vec<u32>], w: &Workload) -> u128 {
    let mut page_of = vec![0u32; groups.iter().map(Vec::len).sum()];
    for (p, g) in groups.iter().enumerate() {
        for &i in g {
            page_of[i as usize] = p as u32;
        }
    }
    w.requests
        .iter()
        .map(|r| {
            let mut seen = SmallVec::<[u32; 16]>::new();
            for &i in &r.items {
                let p = page_of[i as usize];
                if !seen.contains(&p) {
                    seen.push(p)
                }
            }
            seen.len() as u128 * r.weight as u128
        })
        .sum()
}
fn visit_partitions(
    items: &[u32],
    cap: usize,
    groups: &mut Vec<Vec<u32>>,
    w: &Workload,
    best: &mut Option<ExactPlacement>,
    count: &mut u64,
) -> Result<(), &'static str> {
    let pages = items.len() / cap;
    if pages == 1 {
        *count += 1;
        if *count > crate::MAX_STATES as u64 {
            return Err("RESOURCE_REFUSED_PARTITION_BUDGET");
        }
        let mut all = groups.clone();
        all.push(items.to_vec());
        let cost = objective(&all, w);
        let order = all.into_iter().flatten().collect();
        let p = Placement::from_order(order, cap)?;
        if best.as_ref().is_none_or(|b| cost < b.objective) {
            *best = Some(ExactPlacement {
                placement: p,
                objective: cost,
                partitions: *count,
            });
        }
        return Ok(());
    }
    let anchor = items[0];
    let mut chosen = vec![anchor];
    fn choose(
        items: &[u32],
        cap: usize,
        pos: usize,
        chosen: &mut Vec<u32>,
        groups: &mut Vec<Vec<u32>>,
        w: &Workload,
        best: &mut Option<ExactPlacement>,
        count: &mut u64,
    ) -> Result<(), &'static str> {
        if chosen.len() == cap {
            let mut marked = vec![false; items.len()];
            for &x in chosen.iter() {
                let p = items.binary_search(&x).unwrap();
                marked[p] = true;
            }
            let rest: Vec<u32> = items
                .iter()
                .zip(marked)
                .filter_map(|(&x, m)| if m { None } else { Some(x) })
                .collect();
            groups.push(chosen.clone());
            let r = visit_partitions(&rest, cap, groups, w, best, count);
            groups.pop();
            return r;
        }
        let need = cap - chosen.len();
        if items.len().saturating_sub(pos) < need {
            return Ok(());
        }
        for i in pos..items.len() {
            let x = items[i];
            if chosen.contains(&x) {
                continue;
            }
            chosen.push(x);
            choose(items, cap, i + 1, chosen, groups, w, best, count)?;
            chosen.pop();
        }
        Ok(())
    }
    choose(items, cap, 1, &mut chosen, groups, w, best, count)
}
pub fn exact_balanced(n: usize, cap: usize, w: &Workload) -> Result<ExactPlacement, &'static str> {
    if n == 0 || n > 16 || cap == 0 || n % cap != 0 || n / cap > 8 {
        return Err("EXACT_SCOPE_REFUSED");
    }
    let items: Vec<u32> = (0..n as u32).collect();
    let mut best = None;
    let mut count = 0;
    visit_partitions(&items, cap, &mut Vec::new(), w, &mut best, &mut count)?;
    let mut result = best.ok_or("NO_FEASIBLE_PLACEMENT")?;
    result.partitions = count;
    Ok(result)
}

pub fn pairwise_greedy(n: usize, cap: usize, w: &Workload) -> Result<Placement, &'static str> {
    if n == 0 || cap == 0 || n % cap != 0 {
        return Err("INVALID_PLACEMENT_SHAPE");
    }
    if n > 128 {
        return Err("RESOURCE_REFUSED_PAIRWISE_SCOPE");
    }
    w.validate(n)?;
    let mut pair = HashMap::<(u32, u32), u64>::new();
    for r in &w.requests {
        let mut ids = r.items.clone();
        ids.sort_unstable();
        ids.dedup();
        for a in 0..ids.len() {
            for b in a + 1..ids.len() {
                let e = pair.entry((ids[a], ids[b])).or_default();
                *e = e.saturating_add(r.weight);
            }
        }
    }
    let mut groups: Vec<Vec<u32>> = (0..n as u32).map(|x| vec![x]).collect();
    while groups.len() > n / cap {
        let mut pick = None;
        let mut score = 0u128;
        for i in 0..groups.len() {
            for j in i + 1..groups.len() {
                if groups[i].len() + groups[j].len() > cap {
                    continue;
                }
                let mut s = 0u128;
                for a in &groups[i] {
                    for b in &groups[j] {
                        let k = if a < b { (*a, *b) } else { (*b, *a) };
                        s += pair.get(&k).copied().unwrap_or(0) as u128;
                    }
                }
                if pick.is_none() || s > score {
                    pick = Some((i, j));
                    score = s;
                }
            }
        }
        let (i, j) = pick.ok_or("PAIRWISE_NO_MERGE")?;
        let rhs = groups.remove(j);
        groups[i].extend(rhs);
        groups[i].sort_unstable();
    }
    Placement::from_order(groups.into_iter().flatten().collect(), cap)
}

pub fn hyperedge_greedy(n: usize, cap: usize, w: &Workload) -> Result<Placement, &'static str> {
    if n == 0 || cap == 0 || n % cap != 0 {
        return Err("INVALID_PLACEMENT_SHAPE");
    }
    if n > 128 {
        return Err("RESOURCE_REFUSED_HYPEREDGE_SCOPE");
    }
    w.validate(n)?;
    let target = n / cap;
    let mut groups: Vec<Vec<u32>> = (0..n as u32).map(|x| vec![x]).collect();
    while groups.len() > target {
        let mut best = None;
        let mut best_cost = u128::MAX;
        for i in 0..groups.len() {
            for j in i + 1..groups.len() {
                if groups[i].len() + groups[j].len() > cap {
                    continue;
                }
                let mut merged = groups.clone();
                let rhs = merged.remove(j);
                merged[i].extend(rhs);
                merged[i].sort_unstable();
                let c = cluster_touch_cost(&merged, w);
                if c < best_cost {
                    best = Some((i, j));
                    best_cost = c;
                }
            }
        }
        let (i, j) = best.ok_or("HYPEREDGE_NO_MERGE")?;
        let rhs = groups.remove(j);
        groups[i].extend(rhs);
        groups[i].sort_unstable();
    }
    Placement::from_order(groups.into_iter().flatten().collect(), cap)
}
fn cluster_touch_cost(groups: &[Vec<u32>], w: &Workload) -> u128 {
    let mut map = vec![0u32; groups.iter().map(Vec::len).sum()];
    for (p, g) in groups.iter().enumerate() {
        for &i in g {
            map[i as usize] = p as u32;
        }
    }
    w.requests
        .iter()
        .map(|r| {
            let mut x = SmallVec::<[u32; 16]>::new();
            for &i in &r.items {
                if !x.contains(&map[i as usize]) {
                    x.push(map[i as usize])
                }
            }
            x.len() as u128 * r.weight as u128
        })
        .sum()
}

pub fn local_swap(
    mut p: Placement,
    w: &Workload,
    max_evaluations: u64,
) -> Result<(Placement, u64), &'static str> {
    let pages = p.item_to_page.iter().copied().max().unwrap_or(0) as usize + 1;
    let mut eval = 0;
    loop {
        let mut best_cost = p.weighted_touches(w);
        let mut best_pair = None;
        for a in 0..p.order.len() {
            for b in a + 1..p.order.len() {
                if p.order[a] as usize == p.order[b] as usize
                    || a / p.page_capacity == b / p.page_capacity
                {
                    continue;
                }
                if eval >= max_evaluations {
                    return Ok((p, eval));
                }
                eval += 1;
                let mut q = p.order.clone();
                q.swap(a, b);
                let cand = Placement::from_order(q, p.page_capacity)?;
                let c = cand.weighted_touches(w);
                if c < best_cost {
                    best_cost = c;
                    best_pair = Some((a, b));
                }
            }
        }
        let Some((a, b)) = best_pair else {
            return Ok((p, eval));
        };
        let mut order = p.order.clone();
        order.swap(a, b);
        p = Placement::from_order(order, p.page_capacity)?;
        if pages <= 1 {
            return Ok((p, eval));
        }
    }
}

pub fn whole_request_order(n: usize, cap: usize, w: &Workload) -> Result<Placement, &'static str> {
    if n == 0 || n > crate::MAX_OBJECTS || cap == 0 || n % cap != 0 {
        return Err("INVALID_PLACEMENT_SHAPE");
    }
    w.validate(n)?;
    let mut seen = vec![false; n];
    let mut order = Vec::with_capacity(n);
    for r in &w.requests {
        for &id in &r.items {
            let i = id as usize;
            if !seen[i] {
                seen[i] = true;
                order.push(id);
            }
        }
    }
    for (i, was_seen) in seen.iter().enumerate() {
        if !was_seen {
            order.push(i as u32);
        }
    }
    Placement::from_order(order, cap)
}

/// Pairwise layout with a bounded per-request sample. Sampling changes only the learned layout objective; runtime output remains exact and IDs remain canonical.
pub fn pairwise_sampled(
    n: usize,
    cap: usize,
    w: &Workload,
    max_items_per_request: usize,
) -> Result<Placement, &'static str> {
    if n == 0 || n > crate::MAX_OBJECTS || cap == 0 || n % cap != 0 || max_items_per_request < 2 {
        return Err("INVALID_PAIRWISE_SCOPE");
    }
    w.validate(n)?;
    let mut pair = HashMap::<(u32, u32), u32>::new();
    for r in &w.requests {
        let mut ids = r.items.clone();
        ids.sort_unstable();
        ids.dedup();
        if ids.len() > max_items_per_request {
            let step = ids.len().div_ceil(max_items_per_request);
            ids = ids
                .into_iter()
                .step_by(step)
                .take(max_items_per_request)
                .collect();
        }
        for a in 0..ids.len() {
            for b in a + 1..ids.len() {
                let e = pair.entry((ids[a], ids[b])).or_default();
                *e = e.saturating_add(r.weight.min(u32::MAX as u64) as u32);
            }
        }
    }
    let mut adj = vec![Vec::<(u32, u32)>::new(); n];
    let mut degree = vec![0u64; n];
    for ((a, b), weight) in pair {
        adj[a as usize].push((b, weight));
        adj[b as usize].push((a, weight));
        degree[a as usize] = degree[a as usize].saturating_add(weight as u64);
        degree[b as usize] = degree[b as usize].saturating_add(weight as u64);
    }
    let mut placed = vec![false; n];
    let mut order = Vec::with_capacity(n);
    for _page in 0..n / cap {
        let mut score = degree.clone();
        for _ in 0..cap {
            let mut best = None;
            for i in 0..n {
                if !placed[i] && best.is_none_or(|(s, j)| score[i] > s || (score[i] == s && i < j))
                {
                    best = Some((score[i], i));
                }
            }
            let (_, id) = best.ok_or("PAIRWISE_EXHAUSTED")?;
            placed[id] = true;
            order.push(id as u32);
            for &(j, wgt) in &adj[id] {
                if !placed[j as usize] {
                    score[j as usize] = score[j as usize].saturating_add(wgt as u64);
                }
            }
        }
    }
    Placement::from_order(order, cap)
}

/// Deterministic bounded swap search. The supplied workload is the only fitting data; callers record its identity separately.
pub fn bounded_swap_search(
    mut p: Placement,
    w: &Workload,
    budget: u64,
    seed: u64,
) -> Result<(Placement, u64), &'static str> {
    let n = p.order.len();
    if n > crate::MAX_OBJECTS {
        return Err("RESOURCE_REFUSED_COUNT");
    }
    let mut rng = seed | 1;
    let mut score = p.weighted_touches(w);
    let mut used = 0;
    while used < budget {
        rng ^= rng << 13;
        rng ^= rng >> 7;
        rng ^= rng << 17;
        let a = (rng as usize) % n;
        rng ^= rng << 13;
        rng ^= rng >> 7;
        rng ^= rng << 17;
        let b = (rng as usize) % n;
        used += 1;
        if a == b || a / p.page_capacity == b / p.page_capacity {
            continue;
        }
        let mut order = p.order.clone();
        order.swap(a, b);
        let q = Placement::from_order(order, p.page_capacity)?;
        let next = q.weighted_touches(w);
        if next < score {
            p = q;
            score = next;
        }
    }
    Ok((p, used))
}

pub fn hierarchy_frontier(selected: &[u32], leaves: usize) -> Result<(u64, u64), &'static str> {
    if leaves == 0
        || !leaves.is_power_of_two()
        || leaves > crate::MAX_OBJECTS
        || selected.iter().any(|&i| i as usize >= leaves)
    {
        return Err("INVALID_HIERARCHY_SCOPE");
    }
    let mut occupied = vec![false; leaves];
    for &i in selected {
        occupied[i as usize] = true
    }
    let k = occupied.iter().filter(|&&x| x).count() as u64;
    if k == 0 {
        return Ok((0, 0));
    }
    let mut level = occupied;
    let mut proof = 0u64;
    let mut internal = 0u64;
    while level.len() > 1 {
        let mut next = vec![false; level.len() / 2];
        for p in 0..next.len() {
            let l = level[2 * p];
            let r = level[2 * p + 1];
            next[p] = l || r;
            if l || r {
                internal += 1;
                if l ^ r {
                    proof += 1
                }
            }
        }
        level = next;
    }
    Ok((proof, internal))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn exact_partition_and_heuristics_are_valid() {
        let w = Workload {
            requests: vec![
                Request {
                    items: vec![0, 1, 4, 5],
                    weight: 3,
                },
                Request {
                    items: vec![2, 3, 6, 7],
                    weight: 2,
                },
            ],
        };
        let e = exact_balanced(8, 4, &w).unwrap();
        let p = pairwise_greedy(8, 4, &w).unwrap();
        let h = hyperedge_greedy(8, 4, &w).unwrap();
        assert!(e.objective <= p.weighted_touches(&w));
        assert!(e.objective <= h.weighted_touches(&w));
        assert_eq!(e.partitions, 35);
    }
    #[test]
    fn quadratic_placement_comparators_refuse_unbounded_scale() {
        let w = Workload {
            requests: Vec::new(),
        };
        assert_eq!(
            pairwise_greedy(256, 16, &w).unwrap_err(),
            "RESOURCE_REFUSED_PAIRWISE_SCOPE"
        );
        assert_eq!(
            hyperedge_greedy(256, 16, &w).unwrap_err(),
            "RESOURCE_REFUSED_HYPEREDGE_SCOPE"
        );
        assert!(pairwise_greedy(16, 0, &w).is_err());
    }
    #[test]
    fn hierarchy_identity_holds() {
        let (proof, internal) = hierarchy_frontier(&[0, 1, 2, 3, 8, 9], 16).unwrap();
        assert_eq!(internal, 8);
        assert_eq!(proof, 3);
    }
    #[test]
    fn local_search_never_worsens() {
        let w = Workload {
            requests: vec![
                Request {
                    items: vec![0, 2, 4, 6],
                    weight: 1,
                },
                Request {
                    items: vec![1, 3, 5, 7],
                    weight: 1,
                },
            ],
        };
        let p = Placement::from_order((0..8).collect(), 4).unwrap();
        let before = p.weighted_touches(&w);
        let (q, _) = local_swap(p, &w, 1000).unwrap();
        assert!(q.weighted_touches(&w) <= before);
    }
}

pub type AcquisitionHypergraph = Workload;
pub struct PlacementCompiler;
