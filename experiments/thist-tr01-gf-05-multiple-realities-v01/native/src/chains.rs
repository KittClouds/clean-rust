//! Chain decompositions and the representations built from them.

use crate::dag::{ones, Closure, Dag};
use thist_gf04::rng::Rng;

pub const UNREACHED: u32 = u32::MAX;

/// A partition of the elements into chains, each listed bottom to top.
#[derive(Clone, Debug)]
pub struct Cover {
    pub chains: Vec<Vec<u32>>,
    pub chain_of: Vec<u32>,
    pub rank: Vec<u32>,
}

impl Cover {
    pub fn from_chains(n: usize, chains: Vec<Vec<u32>>) -> Cover {
        let mut chain_of = vec![u32::MAX; n];
        let mut rank = vec![0; n];
        for (j, c) in chains.iter().enumerate() {
            for (r, &v) in c.iter().enumerate() {
                chain_of[v as usize] = j as u32;
                rank[v as usize] = r as u32;
            }
        }
        Cover { chains, chain_of, rank }
    }
    pub fn width(&self) -> usize {
        self.chains.len()
    }
    /// Every element exactly once, and consecutive elements related.
    pub fn verify(&self, order: &Closure) -> bool {
        self.chain_of.iter().all(|&c| c != u32::MAX)
            && self.chains.iter().map(Vec::len).sum::<usize>() == order.n
            && self.chains.iter().all(|c| c.windows(2).all(|p| order.get(p[0] as usize, p[1] as usize)))
    }
}

/// Minimum chain cover (Dilworth) by Hopcroft-Karp on the closure, with a maximum antichain of the same size
/// (König) as the certificate that no smaller cover exists.
pub fn minimum_cover(order: &Closure) -> (Cover, Vec<u32>) {
    let n = order.n;
    let adj: Vec<Vec<u32>> = (0..n).map(|x| ones(order.row(x)).map(|y| y as u32).collect()).collect();
    let mut left = vec![u32::MAX; n];
    let mut right = vec![u32::MAX; n];
    let mut dist = vec![u32::MAX; n];
    loop {
        let mut queue: Vec<usize> = (0..n).filter(|&u| left[u] == u32::MAX).collect();
        dist.fill(u32::MAX);
        for &u in &queue {
            dist[u] = 0;
        }
        let mut head = 0;
        let mut found = false;
        while head < queue.len() {
            let u = queue[head];
            head += 1;
            for &v in &adj[u] {
                let w = right[v as usize];
                if w == u32::MAX {
                    found = true;
                } else if dist[w as usize] == u32::MAX {
                    dist[w as usize] = dist[u] + 1;
                    queue.push(w as usize);
                }
            }
        }
        if !found {
            break;
        }
        let mut next = vec![0usize; n];
        for root in 0..n {
            if left[root] != u32::MAX {
                continue;
            }
            // Iterative augmenting search along the layered graph.
            let mut stack = vec![root];
            let mut via: Vec<u32> = Vec::new();
            while let Some(&u) = stack.last() {
                if next[u] == adj[u].len() {
                    dist[u] = u32::MAX;
                    stack.pop();
                    via.pop();
                    continue;
                }
                let v = adj[u][next[u]] as usize;
                next[u] += 1;
                let w = right[v];
                if w == u32::MAX {
                    via.push(v as u32);
                    while let (Some(u), Some(v)) = (stack.pop(), via.pop()) {
                        left[u] = v;
                        right[v as usize] = u as u32;
                    }
                    break;
                }
                if dist[w as usize] == dist[u] + 1 {
                    via.push(v as u32);
                    stack.push(w as usize);
                }
            }
        }
    }
    let mut chains = Vec::new();
    for start in 0..n {
        if right[start] == u32::MAX {
            let mut c = vec![start as u32];
            let mut at = start;
            while left[at] != u32::MAX {
                at = left[at] as usize;
                c.push(at as u32);
            }
            chains.push(c);
        }
    }
    // Alternating reachability from unmatched left vertices gives the minimum vertex cover.
    let mut zl = vec![false; n];
    let mut zr = vec![false; n];
    let mut queue: Vec<usize> = (0..n).filter(|&u| left[u] == u32::MAX).collect();
    for &u in &queue {
        zl[u] = true;
    }
    let mut head = 0;
    while head < queue.len() {
        let u = queue[head];
        head += 1;
        for &v in &adj[u] {
            let v = v as usize;
            if !zr[v] {
                zr[v] = true;
                let w = right[v] as usize;
                if right[v] != u32::MAX && !zl[w] {
                    zl[w] = true;
                    queue.push(w);
                }
            }
        }
    }
    let antichain = (0..n as u32).filter(|&v| zl[v as usize] && !zr[v as usize]).collect();
    (Cover::from_chains(n, chains), antichain)
}

pub fn is_antichain(order: &Closure, set: &[u32]) -> bool {
    set.iter().all(|&x| set.iter().all(|&y| !order.get(x as usize, y as usize)))
}

/// Greedy path cover: extend a chain only along a direct edge. O(n + m), no closure.
pub fn path_cover(g: &Dag) -> Cover {
    let mut chains: Vec<Vec<u32>> = Vec::new();
    let mut tail_of: Vec<u32> = vec![u32::MAX; g.n()];
    for v in g.topo().expect("acyclic") {
        let slot = g.pred[v as usize].iter().find_map(|&p| {
            let j = tail_of[p as usize];
            (j != u32::MAX).then_some((p, j))
        });
        let j = match slot {
            Some((p, j)) => {
                tail_of[p as usize] = u32::MAX;
                chains[j as usize].push(v);
                j
            }
            None => {
                chains.push(vec![v]);
                (chains.len() - 1) as u32
            }
        };
        tail_of[v as usize] = j;
    }
    Cover::from_chains(g.n(), chains)
}

/// Greedy chain cover: extend any chain whose tail is an ancestor, known from the highest ancestor rank per
/// chain carried along a topological sweep. O(m * w) time, O(n * w) temporary space, no closure.
pub fn ancestor_cover(g: &Dag) -> Cover {
    let n = g.n();
    let mut chains: Vec<Vec<u32>> = Vec::new();
    // best[v][j] = 1 + highest rank of chain j among the strict ancestors of v, 0 if none.
    let mut best: Vec<Vec<u32>> = vec![Vec::new(); n];
    let mut placed = vec![(0u32, 0u32); n];
    for v in g.topo().expect("acyclic") {
        let mut mine: Vec<u32> = vec![0; chains.len()];
        for &p in &g.pred[v as usize] {
            let (pj, pr) = placed[p as usize];
            for (j, &b) in best[p as usize].iter().enumerate() {
                mine[j] = mine[j].max(b);
            }
            mine[pj as usize] = mine[pj as usize].max(pr + 1);
        }
        // Prefer the longest chain that can be extended.
        let pick = (0..chains.len())
            .filter(|&j| mine[j] as usize == chains[j].len())
            .max_by_key(|&j| (chains[j].len(), std::cmp::Reverse(j)));
        let j = pick.unwrap_or_else(|| {
            chains.push(Vec::new());
            chains.len() - 1
        });
        placed[v as usize] = (j as u32, chains[j].len() as u32);
        chains[j].push(v);
        best[v as usize] = mine;
    }
    Cover::from_chains(n, chains)
}

/// Lowest rank of each chain strictly reachable from each element. `x < y` iff `t[x][chain(y)] <= rank(y)`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Thresholds {
    pub n: usize,
    pub w: usize,
    pub t: Vec<u32>,
}

impl Thresholds {
    /// Built from the edges alone in reverse topological order: O(m * w).
    pub fn build(g: &Dag, cover: &Cover) -> Thresholds {
        let (n, w) = (g.n(), cover.width());
        let mut out = Thresholds { n, w, t: vec![UNREACHED; n * w] };
        for &u in g.topo().expect("acyclic").iter().rev() {
            out.recompute_row(g, cover, u);
        }
        out
    }
    /// Row of `u` from the rows of its direct successors.
    pub fn recompute_row(&mut self, g: &Dag, cover: &Cover, u: u32) {
        let w = self.w;
        let mut row = vec![UNREACHED; w];
        for &v in &g.succ[u as usize] {
            let j = cover.chain_of[v as usize] as usize;
            row[j] = row[j].min(cover.rank[v as usize]);
            for (r, &t) in row.iter_mut().zip(&self.t[v as usize * w..(v as usize + 1) * w]) {
                *r = (*r).min(t);
            }
        }
        self.t[u as usize * w..(u as usize + 1) * w].copy_from_slice(&row);
    }
    #[inline]
    pub fn reaches(&self, cover: &Cover, x: u32, y: u32) -> bool {
        self.t[x as usize * self.w + cover.chain_of[y as usize] as usize] <= cover.rank[y as usize]
    }
    pub fn finite_entries(&self) -> usize {
        self.t.iter().filter(|&&t| t != UNREACHED).count()
    }
}

/// Only the reachable chains are stored.
pub struct SparseThresholds {
    pub offset: Vec<u32>,
    pub entry: Vec<(u32, u32)>,
}

impl SparseThresholds {
    pub fn from_dense(d: &Thresholds) -> Self {
        let mut offset = vec![0];
        let mut entry = Vec::new();
        for x in 0..d.n {
            for j in 0..d.w {
                if d.t[x * d.w + j] != UNREACHED {
                    entry.push((j as u32, d.t[x * d.w + j]));
                }
            }
            offset.push(entry.len() as u32);
        }
        SparseThresholds { offset, entry }
    }
    #[inline]
    pub fn reaches(&self, cover: &Cover, x: u32, y: u32) -> bool {
        let row = &self.entry[self.offset[x as usize] as usize..self.offset[x as usize + 1] as usize];
        match row.binary_search_by_key(&cover.chain_of[y as usize], |e| e.0) {
            Ok(i) => row[i].1 <= cover.rank[y as usize],
            Err(_) => false,
        }
    }
}

/// Tree-cover interval index (Agrawal, Borgida and Jagadish, 1989): postorder numbers of a spanning forest,
/// and for each element the merged postorder intervals of everything it reaches, itself included.
pub struct IntervalIndex {
    pub post: Vec<u32>,
    pub offset: Vec<u32>,
    pub interval: Vec<(u32, u32)>,
}

impl IntervalIndex {
    pub fn build(g: &Dag) -> IntervalIndex {
        let n = g.n();
        let order = g.topo().expect("acyclic");
        // Tree parent: the direct predecessor deepest in the DAG.
        let mut depth = vec![0u32; n];
        let mut parent = vec![u32::MAX; n];
        for &v in &order {
            for &p in &g.pred[v as usize] {
                if parent[v as usize] == u32::MAX || depth[p as usize] + 1 > depth[v as usize] {
                    depth[v as usize] = depth[p as usize] + 1;
                    parent[v as usize] = p;
                }
            }
        }
        let mut kids = vec![Vec::new(); n];
        for v in 0..n {
            if parent[v] != u32::MAX {
                kids[parent[v] as usize].push(v as u32);
            }
        }
        let mut post = vec![0u32; n];
        let mut low = vec![0u32; n];
        let mut next = 0u32;
        for root in (0..n).filter(|&v| parent[v] == u32::MAX) {
            let mut stack = vec![(root as u32, 0usize)];
            low[root] = next;
            while let Some(&mut (u, ref mut i)) = stack.last_mut() {
                if let Some(&c) = kids[u as usize].get(*i) {
                    *i += 1;
                    low[c as usize] = next;
                    stack.push((c, 0));
                } else {
                    post[u as usize] = next;
                    next += 1;
                    stack.pop();
                }
            }
        }
        let mut sets: Vec<Vec<(u32, u32)>> = vec![Vec::new(); n];
        for &u in order.iter().rev() {
            let mut all = vec![(low[u as usize], post[u as usize])];
            for &v in &g.succ[u as usize] {
                all.extend_from_slice(&sets[v as usize]);
            }
            all.sort_unstable();
            let mut merged: Vec<(u32, u32)> = Vec::new();
            for (a, b) in all {
                match merged.last_mut() {
                    Some(last) if a <= last.1.saturating_add(1) => last.1 = last.1.max(b),
                    _ => merged.push((a, b)),
                }
            }
            sets[u as usize] = merged;
        }
        let mut offset = vec![0];
        let mut interval = Vec::new();
        for s in sets {
            interval.extend(s);
            offset.push(interval.len() as u32);
        }
        IntervalIndex { post, offset, interval }
    }
    #[inline]
    pub fn reaches(&self, x: u32, y: u32) -> bool {
        if x == y {
            return false;
        }
        let row = &self.interval[self.offset[x as usize] as usize..self.offset[x as usize + 1] as usize];
        let p = self.post[y as usize];
        let i = row.partition_point(|iv| iv.1 < p);
        i < row.len() && row[i].0 <= p
    }
    pub fn payload_bytes(&self) -> usize {
        4 * self.post.len() + 4 * self.offset.len() + 8 * self.interval.len()
    }
}

/// Linear extension that is exact for the successors of every element of `chain`: each other element goes
/// right after its chain predecessors and before the first chain element that is not one.
pub fn chain_tight_extension(order: &Closure, chain: &[u32], topo: &[u32]) -> Vec<u32> {
    let n = order.n;
    let mut key: Vec<(u32, u32, u32)> = vec![(0, 0, 0); n];
    for (t, &v) in topo.iter().enumerate() {
        let below = chain.iter().take_while(|&&c| order.get(c as usize, v as usize)).count() as u32;
        key[v as usize] = (below, 0, t as u32);
    }
    for (i, &c) in chain.iter().enumerate() {
        key[c as usize] = (i as u32, 1, key[c as usize].2);
    }
    let mut seq: Vec<u32> = (0..n as u32).collect();
    seq.sort_unstable_by_key(|&v| key[v as usize]);
    positions(&seq)
}

pub fn positions(seq: &[u32]) -> Vec<u32> {
    let mut pos = vec![0; seq.len()];
    for (i, &v) in seq.iter().enumerate() {
        pos[v as usize] = i as u32;
    }
    pos
}

pub fn is_linear_extension(order: &Closure, pos: &[u32]) -> bool {
    let mut seen = vec![false; order.n];
    pos.iter().all(|&p| (p as usize) < order.n && !std::mem::replace(&mut seen[p as usize], true))
        && (0..order.n).all(|x| ones(order.row(x)).all(|y| pos[x] < pos[y]))
}

/// Source-specific two-dimensional maps: chains are paired, each map holds the two tight extensions.
pub struct SourceMaps {
    pub extensions: Vec<Vec<u32>>,
    pub chain_of: Vec<u32>,
}

impl SourceMaps {
    pub fn build(order: &Closure, cover: &Cover, topo: &[u32]) -> SourceMaps {
        let extensions = cover.chains.iter().map(|c| chain_tight_extension(order, c, topo)).collect();
        SourceMaps { extensions, chain_of: cover.chain_of.clone() }
    }
    pub fn maps(&self) -> usize {
        self.extensions.len().div_ceil(2)
    }
    /// Observation through the one map assigned to the source.
    #[inline]
    pub fn reaches(&self, x: u32, y: u32) -> bool {
        let a = self.chain_of[x as usize] as usize & !1;
        let l1 = &self.extensions[a];
        let l2 = &self.extensions[(a + 1).min(self.extensions.len() - 1)];
        l1[x as usize] < l1[y as usize] && l2[x as usize] < l2[y as usize]
    }
    /// All extensions together realise the order, so its dimension is at most the width.
    pub fn full_reaches(&self, x: u32, y: u32) -> bool {
        self.extensions.iter().all(|l| l[x as usize] < l[y as usize])
    }
}

/// Random linear extensions: a failed comparison is a certain "no" for this revision, a pass is only "maybe".
pub fn random_extension(g: &Dag, rng: &mut Rng) -> Vec<u32> {
    let mut deg: Vec<u32> = g.pred.iter().map(|p| p.len() as u32).collect();
    let mut ready: Vec<u32> = (0..g.n() as u32).filter(|&v| deg[v as usize] == 0).collect();
    let mut pos = vec![0; g.n()];
    let mut i = 0;
    while !ready.is_empty() {
        let u = ready.swap_remove(rng.below(ready.len()));
        pos[u as usize] = i;
        i += 1;
        for &v in &g.succ[u as usize] {
            deg[v as usize] -= 1;
            if deg[v as usize] == 0 {
                ready.push(v);
            }
        }
    }
    pos
}

/// Depth-first linear extension (reverse postorder) with a random child order, optionally mirrored.
pub fn dfs_extension(g: &Dag, rng: &mut Rng, mirror: Option<&[u32]>) -> Vec<u32> {
    let n = g.n();
    let mut key: Vec<u64> = (0..n).map(|_| rng.next_u64()).collect();
    if let Some(prior) = mirror {
        // Visit in the opposite relative order to a previous extension.
        key = prior.iter().map(|&p| p as u64).collect();
    }
    let mut seen = vec![false; n];
    let mut finished = Vec::with_capacity(n);
    let mut roots: Vec<u32> = (0..n as u32).filter(|&v| g.pred[v as usize].is_empty()).collect();
    roots.sort_unstable_by_key(|&v| key[v as usize]);
    let kids: Vec<Vec<u32>> = g
        .succ
        .iter()
        .map(|s| {
            let mut s = s.clone();
            s.sort_unstable_by_key(|&v| key[v as usize]);
            s
        })
        .collect();
    for &r in &roots {
        let mut stack = vec![(r, 0usize)];
        seen[r as usize] = true;
        while let Some(&mut (u, ref mut i)) = stack.last_mut() {
            if let Some(&c) = kids[u as usize].get(*i) {
                *i += 1;
                if !seen[c as usize] {
                    seen[c as usize] = true;
                    stack.push((c, 0));
                }
            } else {
                finished.push(u);
                stack.pop();
            }
        }
    }
    finished.reverse();
    positions(&finished)
}
