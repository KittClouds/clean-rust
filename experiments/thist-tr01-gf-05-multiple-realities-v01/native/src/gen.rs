//! Seeded synthetic populations.

use crate::dag::Dag;
use thist_gf04::rng::Rng;

fn relabel(n: usize, edges: Vec<(u32, u32)>, rng: &mut Rng) -> Dag {
    let mut label: Vec<u32> = (0..n as u32).collect();
    rng.shuffle(&mut label);
    let edges: Vec<_> = edges.iter().map(|&(u, v)| (label[u as usize], label[v as usize])).collect();
    Dag::from_edges(n, &edges).expect("generators only add forward edges")
}

/// Each forward pair is an edge with probability `p`.
pub fn random_dag(n: usize, p: f64, rng: &mut Rng) -> Dag {
    let mut e = Vec::new();
    for u in 0..n {
        for v in u + 1..n {
            if rng.f() < p {
                e.push((u as u32, v as u32));
            }
        }
    }
    relabel(n, e, rng)
}

/// Product order of two random permutations, so the dimension is at most two. Edges are the covering pairs.
pub fn planted_dim2(n: usize, rng: &mut Rng) -> Dag {
    let mut second: Vec<u32> = (0..n as u32).collect();
    rng.shuffle(&mut second);
    let mut e = Vec::new();
    for u in 0..n {
        // v covers u iff it is above in both and nothing lies between: sweep keeps the lowest second label.
        let mut ceiling = u32::MAX;
        for v in u + 1..n {
            if second[v] > second[u] && second[v] < ceiling {
                e.push((u as u32, v as u32));
                ceiling = second[v];
            }
        }
    }
    relabel(n, e, rng)
}

/// `w` chains with random forward cross edges.
pub fn chain_bundle(n: usize, w: usize, cross: f64, rng: &mut Rng) -> Dag {
    let mut e = Vec::new();
    for v in w..n {
        e.push(((v - w) as u32, v as u32));
    }
    for v in 1..n {
        if rng.f() < cross {
            let u = v - 1 - rng.below(v.min(2 * w));
            e.push((u as u32, v as u32));
        }
    }
    relabel(n, e, rng)
}

/// Random recursive tree plus `extra` additional forward edges (multiple parents).
pub fn tree_plus(n: usize, extra: usize, rng: &mut Rng) -> Dag {
    let mut e = Vec::new();
    for v in 1..n {
        e.push((rng.below(v) as u32, v as u32));
    }
    for _ in 0..extra {
        let v = 1 + rng.below(n - 1);
        e.push((rng.below(v) as u32, v as u32));
    }
    relabel(n, e, rng)
}

/// `layers` layers of `width`, each element with `k` parents in the previous layer.
pub fn layered(layers: usize, width: usize, k: usize, rng: &mut Rng) -> Dag {
    let n = layers * width;
    let mut e = Vec::new();
    for v in width..n {
        let base = (v / width - 1) * width;
        for _ in 0..k {
            e.push(((base + rng.below(width)) as u32, v as u32));
        }
    }
    relabel(n, e, rng)
}

/// `a_i < b_j` exactly when `i != j`; elements `a` are `0..n`, elements `b` are `n..2n`.
pub fn standard_example(n: usize) -> Dag {
    let e: Vec<_> = (0..n)
        .flat_map(|i| (0..n).filter(move |&j| j != i).map(move |j| (i as u32, (n + j) as u32)))
        .collect();
    Dag::from_edges(2 * n, &e).expect("bipartite")
}

/// `k` diamonds in series: `3k + 1` elements and `2^k` paths to the last one. Element 0 is the top.
pub fn serial_diamonds(k: usize) -> Dag {
    let mut e = Vec::new();
    for i in 0..k as u32 {
        let (s, l, r, t) = (3 * i, 3 * i + 1, 3 * i + 2, 3 * i + 3);
        e.extend([(s, l), (s, r), (l, t), (r, t)]);
    }
    Dag::from_edges(3 * k + 1, &e).expect("acyclic")
}
