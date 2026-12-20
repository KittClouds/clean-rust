#[derive(Clone, Debug, Eq, PartialEq, serde::Serialize)]
pub struct CoverResult {
    pub cost: u128,
    pub left: Vec<usize>,
    pub right: Vec<usize>,
}

#[derive(Clone)]
struct Edge {
    to: usize,
    rev: usize,
    cap: u128,
}

pub fn minimum_weighted_bipartite_cover(
    left_weights: &[u64],
    right_weights: &[u64],
    conflicts: &[(usize, usize)],
) -> Result<CoverResult, &'static str> {
    let l = left_weights.len();
    let r = right_weights.len();
    if l + r > 32_768 || l == 0 || r == 0 {
        return Err("cover dimensions outside bounded contract");
    }
    if conflicts.iter().any(|&(a, b)| a >= l || b >= r) {
        return Err("conflict endpoint out of range");
    }
    let sum = left_weights
        .iter()
        .chain(right_weights)
        .try_fold(0u128, |s, &w| s.checked_add(u128::from(w)))
        .ok_or("weight sum overflow")?;
    let inf = sum.checked_add(1).ok_or("infinite capacity overflow")?;
    let source = l + r;
    let sink = source + 1;
    let mut g = vec![Vec::<Edge>::new(); sink + 1];
    for (i, &w) in left_weights.iter().enumerate() {
        add(&mut g, source, i, u128::from(w));
    }
    for (j, &w) in right_weights.iter().enumerate() {
        add(&mut g, l + j, sink, u128::from(w));
    }
    for &(i, j) in conflicts {
        add(&mut g, i, l + j, inf);
    }
    let flow = dinic(&mut g, source, sink);
    let mut reachable = vec![false; g.len()];
    let mut stack = vec![source];
    reachable[source] = true;
    while let Some(v) = stack.pop() {
        for e in &g[v] {
            if e.cap > 0 && !reachable[e.to] {
                reachable[e.to] = true;
                stack.push(e.to);
            }
        }
    }
    let left = (0..l).filter(|&i| !reachable[i]).collect::<Vec<_>>();
    let right = (0..r).filter(|&j| reachable[l + j]).collect::<Vec<_>>();
    if conflicts
        .iter()
        .any(|&(i, j)| !left.contains(&i) && !right.contains(&j))
    {
        return Err("min-cut extraction failed to cover a conflict");
    }
    Ok(CoverResult {
        cost: flow,
        left,
        right,
    })
}

fn add(g: &mut [Vec<Edge>], u: usize, v: usize, cap: u128) {
    let a = g[v].len();
    let b = g[u].len();
    g[u].push(Edge { to: v, rev: a, cap });
    g[v].push(Edge {
        to: u,
        rev: b,
        cap: 0,
    });
}
fn dinic(g: &mut [Vec<Edge>], s: usize, t: usize) -> u128 {
    let mut flow = 0u128;
    loop {
        let mut level = vec![-1i32; g.len()];
        level[s] = 0;
        let mut q = std::collections::VecDeque::from([s]);
        while let Some(v) = q.pop_front() {
            for e in &g[v] {
                if e.cap > 0 && level[e.to] < 0 {
                    level[e.to] = level[v] + 1;
                    q.push_back(e.to);
                }
            }
        }
        if level[t] < 0 {
            break;
        }
        let mut next = vec![0usize; g.len()];
        loop {
            let pushed = dfs(g, s, t, u128::MAX, &level, &mut next);
            if pushed == 0 {
                break;
            }
            flow = flow.saturating_add(pushed);
        }
    }
    flow
}
fn dfs(
    g: &mut [Vec<Edge>],
    v: usize,
    t: usize,
    push: u128,
    level: &[i32],
    next: &mut [usize],
) -> u128 {
    if v == t || push == 0 {
        return push;
    }
    while next[v] < g[v].len() {
        let i = next[v];
        let to = g[v][i].to;
        let cap = g[v][i].cap;
        if cap > 0 && level[to] == level[v] + 1 {
            let sent = dfs(g, to, t, push.min(cap), level, next);
            if sent > 0 {
                let rev = g[v][i].rev;
                g[v][i].cap -= sent;
                g[to][rev].cap += sent;
                return sent;
            }
        }
        next[v] += 1;
    }
    0
}

pub fn exhaustive_cover_cost(
    left_weights: &[u64],
    right_weights: &[u64],
    conflicts: &[(usize, usize)],
) -> Result<u128, &'static str> {
    let bits = left_weights.len() + right_weights.len();
    if bits > 24 {
        return Err("exhaustive reference cap is 24 vertices");
    }
    let mut best = u128::MAX;
    for mask in 0u64..(1u64 << bits) {
        let covers = conflicts
            .iter()
            .all(|&(i, j)| (mask & (1 << i)) != 0 || (mask & (1 << (left_weights.len() + j))) != 0);
        if !covers {
            continue;
        }
        let mut cost = 0u128;
        for (i, &w) in left_weights.iter().enumerate() {
            if mask & (1 << i) != 0 {
                cost += u128::from(w);
            }
        }
        for (j, &w) in right_weights.iter().enumerate() {
            if mask & (1 << (left_weights.len() + j)) != 0 {
                cost += u128::from(w);
            }
        }
        best = best.min(cost);
    }
    Ok(best)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mincut_matches_independent_exhaustion() {
        let l = [3, 2, 5];
        let r = [4, 1, 2];
        let e = [(0, 0), (0, 1), (1, 1), (2, 2)];
        let a = minimum_weighted_bipartite_cover(&l, &r, &e).unwrap();
        assert_eq!(a.cost, exhaustive_cover_cost(&l, &r, &e).unwrap());
    }
}
