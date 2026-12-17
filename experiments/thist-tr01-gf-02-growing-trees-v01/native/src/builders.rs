//! Constructive placements. An embedding is one local edge frame per node (unit direction in the
//! parent's frame plus a length), so it never needs global coordinates to be exact.

use crate::geom::{angle, apply_edge, polar_scaled, Polar};
use crate::tree::{Tree, NONE};

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Construction {
    /// Equal angular slots with the parent direction holding one slot (2D; the Sarkar-style reference).
    EqualSlot,
    /// Dimension-general deterministic spherical code with the parent direction fixed.
    SphericalCode,
    /// 2D: angular sector proportional to the child's leaf count.
    LeafSector,
    /// Control: seeded random directions, no separation design.
    Random(u64),
}

impl Construction {
    pub fn name(self) -> String {
        match self {
            Self::EqualSlot => "equal_slot".into(),
            Self::SphericalCode => "spherical_code".into(),
            Self::LeafSector => "leaf_sector".into(),
            Self::Random(_) => "random_direction".into(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct Embedding {
    pub dim: usize,
    /// Unit direction of each node as seen in its parent's frame.
    pub dir: Vec<Vec<f64>>,
    /// Hyperbolic (unit-curvature) length of the edge to the parent.
    pub tau: Vec<f64>,
}

#[derive(Debug, PartialEq)]
pub enum BuildError {
    BadDimension(usize),
    NeedsTwoDimensions(&'static str),
    BadScale,
}

fn unit(v: &mut [f64]) {
    let n = v.iter().map(|x| x * x).sum::<f64>().sqrt();
    if n > 0.0 {
        v.iter_mut().for_each(|x| *x /= n);
    }
}

/// `k` directions on S^{dim-1} spread away from each other and from the fixed parent direction -e1.
pub fn spherical_code(dim: usize, k: usize) -> Vec<Vec<f64>> {
    if dim == 2 {
        return (1..=k)
            .map(|j| {
                let t = std::f64::consts::PI + 2.0 * std::f64::consts::PI * j as f64 / (k + 1) as f64;
                vec![t.cos(), t.sin()]
            })
            .collect();
    }
    let mut parent = vec![0.0; dim];
    parent[0] = -1.0;
    // Deterministic low-discrepancy start.
    let mut s: u64 = 0x9E37_79B9_7F4A_7C15 ^ ((dim as u64) << 32) ^ k as u64;
    let mut rnd = move || {
        s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        ((s >> 11) as f64 / (1u64 << 53) as f64) * 2.0 - 1.0
    };
    let mut pts: Vec<Vec<f64>> = (0..k)
        .map(|_| {
            let mut v: Vec<f64> = (0..dim).map(|_| rnd()).collect();
            unit(&mut v);
            v
        })
        .collect();
    // Repulsion with a soft-min energy; the parent point does not move.
    let iters = if k > 64 { 200 } else { 800 };
    for it in 0..iters {
        let step = 0.2 * (1.0 - it as f64 / iters as f64) + 0.002;
        let sharp = 8.0 + 56.0 * it as f64 / iters as f64;
        for i in 0..k {
            // nearest-neighbour weighted push
            let mut best = f64::INFINITY;
            let dist2 = |a: &[f64], b: &[f64]| a.iter().zip(b).map(|(x, y)| (x - y) * (x - y)).sum::<f64>();
            for j in 0..=k {
                if j != i {
                    let o = if j == k { &parent } else { &pts[j] };
                    best = best.min(dist2(&pts[i], o));
                }
            }
            let mut push = vec![0.0; dim];
            let mut total = 0.0;
            for j in 0..=k {
                if j != i {
                    let o = if j == k { &parent } else { &pts[j] };
                    let d2 = dist2(&pts[i], o);
                    let w = (-(d2 - best) * sharp).exp();
                    total += w;
                    let d = d2.sqrt().max(1e-9);
                    for t in 0..dim {
                        push[t] += w * (pts[i][t] - o[t]) / d;
                    }
                }
            }
            for t in 0..dim {
                pts[i][t] += step * push[t] / total.max(1e-12);
            }
            unit(&mut pts[i]);
        }
    }
    pts
}

/// Smallest angle between any two children, or between a child and the parent direction.
pub fn code_min_angle(pts: &[Vec<f64>]) -> f64 {
    let dim = pts.first().map_or(2, Vec::len);
    let mut parent = vec![0.0; dim];
    parent[0] = -1.0;
    let mut best = std::f64::consts::PI;
    for (i, a) in pts.iter().enumerate() {
        best = best.min(angle(a, &parent));
        for b in &pts[i + 1..] {
            best = best.min(angle(a, b));
        }
    }
    best
}

/// `tau_per_weight` is sqrt(c) * length for a unit-weight edge: the only dimensionless scale.
pub fn build(tree: &Tree, how: Construction, dim: usize, tau_per_weight: f64) -> Result<Embedding, BuildError> {
    if dim < 2 {
        return Err(BuildError::BadDimension(dim));
    }
    if !(tau_per_weight.is_finite() && tau_per_weight > 0.0) {
        return Err(BuildError::BadScale);
    }
    if dim != 2 && matches!(how, Construction::EqualSlot | Construction::LeafSector) {
        return Err(BuildError::NeedsTwoDimensions("equal_slot and leaf_sector are planar constructions"));
    }
    let n = tree.len();
    let mut dir = vec![{
        let mut e = vec![0.0; dim];
        e[0] = 1.0;
        e
    }; n];
    let tau: Vec<f64> = tree.weight.iter().map(|w| w * tau_per_weight).collect();
    let mut cache: std::collections::BTreeMap<usize, Vec<Vec<f64>>> = Default::default();
    let mut rs = match how {
        Construction::Random(seed) => seed,
        _ => 0,
    };
    for &v in &tree.order {
        let kids = &tree.children[v];
        let k = kids.len();
        if k == 0 {
            continue;
        }
        // The root has no parent slot: its children share the whole sphere.
        let is_root = v == tree.root;
        match how {
            Construction::EqualSlot | Construction::SphericalCode if dim == 2 => {
                for (j, &c) in kids.iter().enumerate() {
                    let t = if is_root {
                        2.0 * std::f64::consts::PI * j as f64 / k as f64
                    } else {
                        std::f64::consts::PI + 2.0 * std::f64::consts::PI * (j + 1) as f64 / (k + 1) as f64
                    };
                    dir[c] = vec![t.cos(), t.sin()];
                }
            }
            Construction::SphericalCode => {
                // For the root, spread k points using (k-1) code points plus the fixed direction.
                let m = if is_root { k - 1 } else { k };
                let pts = cache.entry(m).or_insert_with(|| spherical_code(dim, m)).clone();
                for (j, &c) in kids.iter().enumerate() {
                    dir[c] = if j < pts.len() {
                        pts[j].clone()
                    } else {
                        let mut e = vec![0.0; dim];
                        e[0] = -1.0;
                        e
                    };
                }
            }
            Construction::LeafSector => {
                let total: f64 = kids.iter().map(|&c| tree.leaves[c] as f64).sum();
                let reserve = if is_root { 0.0 } else { 2.0 * std::f64::consts::PI / (k + 1) as f64 };
                let span = 2.0 * std::f64::consts::PI - reserve;
                let mut at = if is_root { 0.0 } else { std::f64::consts::PI + reserve * 0.5 };
                for &c in kids {
                    // half uniform, half proportional: keeps small subtrees from vanishing angles
                    let share = span * (0.5 / k as f64 + 0.5 * tree.leaves[c] as f64 / total);
                    let t = at + share * 0.5;
                    dir[c] = vec![t.cos(), t.sin()];
                    at += share;
                }
            }
            Construction::Random(_) => {
                for &c in kids {
                    let mut x: Vec<f64> = (0..dim)
                        .map(|_| {
                            rs = rs.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                            ((rs >> 11) as f64 / (1u64 << 53) as f64) * 2.0 - 1.0
                        })
                        .collect();
                    unit(&mut x);
                    dir[c] = x;
                }
            }
            Construction::EqualSlot => unreachable!("planar only"),
        }
    }
    Ok(Embedding { dim, dir, tau })
}

/// Separation certificate. A boost by tau maps a boundary cone half-angle beta about the edge axis
/// to gamma with tan(gamma/2) = exp(-tau) tan(beta/2). If at every node the children's cones are
/// pairwise disjoint, miss the parent direction and stay within pi/2, sibling subtrees occupy
/// disjoint geodesic cones. Returns the smallest slack (radians); positive means certified.
pub fn certificate_slack(tree: &Tree, e: &Embedding) -> f64 {
    let n = tree.len();
    let mut beta = vec![0.0_f64; n];
    let mut slack = f64::INFINITY;
    let mut axis = vec![0.0; e.dim];
    axis[0] = 1.0;
    let mut back = vec![0.0; e.dim];
    back[0] = -1.0;
    for &v in tree.order.iter().rev() {
        let kids = &tree.children[v];
        let gam: Vec<f64> = kids.iter().map(|&c| 2.0 * ((-e.tau[c]).exp() * (beta[c] * 0.5).tan()).atan()).collect();
        for (i, &c) in kids.iter().enumerate() {
            beta[v] = beta[v].max((angle(&e.dir[c], &axis) + gam[i]).min(std::f64::consts::PI - 1e-12));
            slack = slack.min(std::f64::consts::FRAC_PI_2 - gam[i]);
            if v != tree.root {
                slack = slack.min(angle(&e.dir[c], &back) - gam[i]);
            }
            for j in i + 1..kids.len() {
                slack = slack.min(angle(&e.dir[c], &e.dir[kids[j]]) - gam[i] - gam[j]);
            }
        }
    }
    slack
}

/// Smallest uniform tau (by bisection) at which the certificate holds, if one exists below `max`.
pub fn certified_tau(tree: &Tree, how: Construction, dim: usize, max: f64) -> Option<f64> {
    let ok = |t: f64| certificate_slack(tree, &build(tree, how, dim, t).unwrap()) > 0.0;
    if !ok(max) {
        return None;
    }
    let (mut lo, mut hi) = (1e-3, max);
    for _ in 0..40 {
        let mid = 0.5 * (lo + hi);
        if ok(mid) {
            hi = mid;
        } else {
            lo = mid;
        }
    }
    Some(hi)
}

/// Coordinates of `node` in the frame of its ancestor `anc`, composed through local edge frames only.
pub fn in_frame(tree: &Tree, e: &Embedding, anc: usize, node: usize) -> Polar {
    let mut v = vec![0.0; e.dim + 1];
    v[0] = 1.0;
    let mut w = node;
    let mut log_scale = 0.0;
    while w != anc {
        debug_assert!(w != NONE);
        apply_edge(&mut v, &e.dir[w], e.tau[w]);
        w = tree.parent[w];
        if v[0] > 1e100 {
            // rescale so that depth cannot overflow the homogeneous vector
            let s = v[0];
            log_scale += s.ln();
            v.iter_mut().for_each(|x| *x /= s);
        }
    }
    polar_scaled(&v, log_scale)
}
