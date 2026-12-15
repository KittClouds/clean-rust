//! Distortion diagnostics over every unordered node pair, grouped by lowest common ancestor.

use serde::Serialize;

use crate::builders::{in_frame, Embedding};
use crate::geom::polar_distance;
use crate::tree::{Tree, NONE};

/// Calls `f(u, v, lca, distance)` once per unordered pair, evaluating each pair in its LCA's frame.
pub fn for_each_pair(tree: &Tree, e: &Embedding, mut f: impl FnMut(usize, usize, usize, f64)) {
    for &l in &tree.order {
        let mut groups = Vec::with_capacity(tree.children[l].len());
        for &c in &tree.children[l] {
            let mut stack = vec![c];
            let mut group = Vec::new();
            while let Some(v) = stack.pop() {
                group.push((v, in_frame(tree, e, l, v)));
                stack.extend_from_slice(&tree.children[v]);
            }
            groups.push(group);
        }
        for (i, g) in groups.iter().enumerate() {
            for (v, p) in g {
                f(l, *v, l, p.a);
                for h in &groups[i + 1..] {
                    for (w, q) in h {
                        f(*v, *w, l, polar_distance(p, q));
                    }
                }
            }
        }
    }
}

#[derive(Debug, Serialize, Default, Clone)]
pub struct Distortion {
    pub pairs: u64,
    /// rho = d / (tau_per_weight * d_T); exact-length constructions cannot exceed 1.
    pub rho_min: f64,
    pub rho_max: f64,
    pub rho_mean: f64,
    pub rho_median: f64,
    pub rho_p01: f64,
    pub rho_p99: f64,
    /// max rho / min rho (infinite on collision).
    pub distortion: f64,
    pub collisions: u64,
    pub worst_contracted: (String, String, f64, f64),
    pub worst_expanded: (String, String, f64, f64),
    pub mean_abs_relative_error: f64,
    pub sibling_rho_mean: f64,
    pub cousin_rho_mean: f64,
    pub cross_root_branch_rho_min: f64,
    pub ancestor_pair_rho_min: f64,
    /// Fraction of (node, ancestor step) where distance grows as the ancestor moves up.
    pub ancestor_monotonicity: f64,
    /// Mean average precision of tree neighbours (parent and children) by embedded distance.
    pub neighbor_map: f64,
    pub edge_length_max_abs_error: f64,
}

const BINS: usize = 20000;

pub fn evaluate(tree: &Tree, e: &Embedding, tau_per_weight: f64) -> Distortion {
    let n = tree.len();
    let mut hist = vec![0u64; BINS + 1];
    let mut d = Distortion { rho_min: f64::INFINITY, rho_max: 0.0, cross_root_branch_rho_min: f64::INFINITY, ancestor_pair_rho_min: f64::INFINITY, ..Default::default() };
    let (mut sum, mut err) = (0.0, 0.0);
    let (mut ss, mut sn, mut cs, mut cn) = (0.0, 0u64, 0.0, 0u64);
    let mut worst = (NONE, NONE, 0.0, 0.0);
    let mut best = (NONE, NONE, 0.0, 0.0);
    // For neighbour MAP: keep the distances of each node's tree neighbours, then count closer non-neighbours.
    let nb: Vec<Vec<usize>> = (0..n)
        .map(|v| {
            let mut x = tree.children[v].clone();
            if tree.parent[v] != NONE {
                x.push(tree.parent[v]);
            }
            x
        })
        .collect();
    let mut nbd: Vec<Vec<f64>> = (0..n)
        .map(|v| {
            let mut x: Vec<f64> = nb[v]
                .iter()
                .map(|&w| {
                    let (p, c) = if tree.parent[w] == v { (v, w) } else { (w, v) };
                    in_frame(tree, e, p, c).a
                })
                .collect();
            x.sort_by(f64::total_cmp);
            x
        })
        .collect();
    for v in 0..n {
        if tree.parent[v] != NONE {
            let got = in_frame(tree, e, tree.parent[v], v).a;
            d.edge_length_max_abs_error = d.edge_length_max_abs_error.max((got - e.tau[v]).abs());
        }
    }
    let mut closer: Vec<Vec<u64>> = nbd.iter().map(|x| vec![0; x.len() + 1]).collect();
    for_each_pair(tree, e, |u, v, l, dist| {
        let dt = tree.root_dist[u] + tree.root_dist[v] - 2.0 * tree.root_dist[l];
        let rho = dist / (tau_per_weight * dt);
        d.pairs += 1;
        sum += rho;
        err += (rho - 1.0).abs();
        if dist < 1e-9 {
            d.collisions += 1;
        }
        if rho < d.rho_min {
            d.rho_min = rho;
            worst = (u, v, dt, dist);
        }
        if rho > d.rho_max {
            d.rho_max = rho;
            best = (u, v, dt, dist);
        }
        hist[((rho.clamp(0.0, 1.0)) * BINS as f64) as usize] += 1;
        if u == l || v == l {
            d.ancestor_pair_rho_min = d.ancestor_pair_rho_min.min(rho);
        } else if tree.parent[u] == l && tree.parent[v] == l {
            ss += rho;
            sn += 1;
        } else if tree.depth[u] == tree.depth[l] + 2 && tree.depth[v] == tree.depth[l] + 2 {
            cs += rho;
            cn += 1;
        }
        if l == tree.root && u != l && v != l {
            d.cross_root_branch_rho_min = d.cross_root_branch_rho_min.min(rho);
        }
        for (a, b) in [(u, v), (v, u)] {
            if tree.parent[a] != b && tree.parent[b] != a {
                // non-neighbour b of a: record how many neighbours of a it precedes
                let at = nbd[a].partition_point(|&x| x < dist - 1e-12);
                closer[a][at] += 1;
            }
        }
    });
    let pairs = d.pairs.max(1) as f64;
    d.rho_mean = sum / pairs;
    d.mean_abs_relative_error = err / pairs;
    let quant = |q: f64| {
        let mut acc = 0u64;
        for (i, &h) in hist.iter().enumerate() {
            acc += h;
            if acc as f64 >= q * pairs {
                return i as f64 / BINS as f64;
            }
        }
        1.0
    };
    d.rho_median = quant(0.5);
    d.rho_p01 = quant(0.01);
    d.rho_p99 = quant(0.99);
    d.distortion = if d.collisions > 0 { f64::INFINITY } else { d.rho_max / d.rho_min };
    let name = |i: usize| if i == NONE { String::new() } else { tree.names[i].clone() };
    d.worst_contracted = (name(worst.0), name(worst.1), worst.2, worst.3);
    d.worst_expanded = (name(best.0), name(best.1), best.2, best.3);
    d.sibling_rho_mean = if sn > 0 { ss / sn as f64 } else { f64::NAN };
    d.cousin_rho_mean = if cn > 0 { cs / cn as f64 } else { f64::NAN };
    let (mut ap, mut apn) = (0.0, 0u64);
    for v in 0..n {
        if nbd[v].is_empty() {
            continue;
        }
        // closer[v][i] counts non-neighbours that rank ahead of neighbour i (and all later ones).
        let mut ahead = 0u64;
        let mut s = 0.0;
        for i in 0..nbd[v].len() {
            ahead += closer[v][i];
            s += (i + 1) as f64 / ((i + 1) as u64 + ahead) as f64;
        }
        ap += s / nbd[v].len() as f64;
        apn += 1;
    }
    d.neighbor_map = ap / apn.max(1) as f64;
    nbd.clear();
    let (mut up, mut steps) = (0u64, 0u64);
    for v in 0..n {
        let mut a = tree.parent[v];
        let mut prev = 0.0;
        while a != NONE {
            let dist = in_frame(tree, e, a, v).a;
            if prev > 0.0 {
                steps += 1;
                up += u64::from(dist > prev);
            }
            prev = dist;
            a = tree.parent[a];
        }
    }
    d.ancestor_monotonicity = if steps > 0 { up as f64 / steps as f64 } else { 1.0 };
    d
}
