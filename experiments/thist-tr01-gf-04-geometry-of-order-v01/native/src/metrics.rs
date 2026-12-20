//! Order fidelity, measured separately per relation class, against graph authority.
//!
//! The observer is asked "is y in the region of x?" (x the candidate ancestor). Pairs whose x is a root are
//! reported as root-policy pairs and are never counted as geometric predictions.

use crate::cone::Obs;
use crate::oracle::{Forest, Kin};
use serde::Serialize;

#[derive(Debug, Default, Clone, Serialize)]
pub struct OrderReport {
    pub nodes: usize,
    pub directed_nonself_pairs: u64,
    pub root_policy_pairs: u64,
    pub evaluated_pairs: u64,
    pub true_ancestor: u64,
    pub tp: u64,
    pub fp: u64,
    pub fn_: u64,
    pub precision: f64,
    pub recall_nonroot: f64,
    pub recall_with_root_policy: f64,
    pub direct_true: u64,
    pub direct_tp: u64,
    pub deep_true: u64,
    pub deep_tp: u64,
    pub fp_sibling: u64,
    pub fp_cousin: u64,
    pub fp_unrelated: u64,
    pub fp_reverse: u64,
    pub accepted_both_directions: u64,
    pub closure_audited: bool,
    pub two_step_opportunities: u64,
    pub transitivity_violations: u64,
    pub unresolved: u64,
    pub inapplicable: u64,
    pub boundary: u64,
}

pub fn evaluate(f: &Forest, mut observe: impl FnMut(usize, usize) -> Obs) -> OrderReport {
    let n = f.len();
    let w = n.div_ceil(64);
    let mut acc = vec![0u64; n * w];
    let mut r = OrderReport { nodes: n, directed_nonself_pairs: (n * (n - 1)) as u64, ..Default::default() };
    for x in 0..n {
        if f.is_root(x) {
            r.root_policy_pairs += f.subtree(x).len() as u64 - 1;
            continue;
        }
        for y in 0..n {
            if x == y {
                continue;
            }
            r.evaluated_pairs += 1;
            let truth = f.is_ancestor(x, y);
            let o = observe(x, y);
            match o {
                Obs::Unresolved => r.unresolved += 1,
                Obs::Inapplicable(_) => r.inapplicable += 1,
                Obs::Boundary => r.boundary += 1,
                _ => {}
            }
            let yes = o.accepts();
            if truth {
                r.true_ancestor += 1;
                let direct = f.parent[y] == x;
                r.direct_true += direct as u64;
                r.deep_true += !direct as u64;
                if yes {
                    r.tp += 1;
                    r.direct_tp += direct as u64;
                    r.deep_tp += !direct as u64;
                } else {
                    r.fn_ += 1;
                }
            } else if yes {
                r.fp += 1;
                match f.kin(x, y) {
                    Kin::Sibling => r.fp_sibling += 1,
                    Kin::Cousin => r.fp_cousin += 1,
                    Kin::Unrelated => r.fp_unrelated += 1,
                    Kin::Child | Kin::Descendant => r.fp_reverse += 1,
                    _ => {}
                }
            }
            if yes {
                acc[x * w + y / 64] |= 1 << (y % 64);
            }
        }
    }
    // Closure audit over accepted geometric pairs (root apexes excluded). Skipped, and marked so, when the
    // accepted relation is too large for the bitset walk.
    r.closure_audited = acc.iter().map(|w| w.count_ones() as u64).sum::<u64>() <= 3_000_000;
    for x in 0..if r.closure_audited { n } else { 0 } {
        for wi in 0..w {
            let mut bits = acc[x * w + wi];
            while bits != 0 {
                let y = wi * 64 + bits.trailing_zeros() as usize;
                bits &= bits - 1;
                if x < y && acc[y * w + x / 64] >> (x % 64) & 1 == 1 {
                    r.accepted_both_directions += 1;
                }
                for j in 0..w {
                    let mut reach = acc[y * w + j];
                    if j == x / 64 {
                        reach &= !(1 << (x % 64));
                    }
                    r.two_step_opportunities += reach.count_ones() as u64;
                    r.transitivity_violations += (reach & !acc[x * w + j]).count_ones() as u64;
                }
            }
        }
    }
    let div = |a: u64, b: u64| if b == 0 { -1.0 } else { a as f64 / b as f64 };
    r.precision = div(r.tp, r.tp + r.fp);
    r.recall_nonroot = div(r.tp, r.true_ancestor);
    r.recall_with_root_policy = div(r.tp + r.root_policy_pairs, r.true_ancestor + r.root_policy_pairs);
    r
}

#[derive(Debug, Default, Clone, Serialize)]
pub struct Distortion {
    pub pairs: u64,
    pub sampled: bool,
    pub fitted_scale: f64,
    pub mean_relative: f64,
    pub max_relative: f64,
    pub coincident_pairs: u64,
    pub non_finite: u64,
}

/// Mean relative error of d_geom against (fitted scale × tree distance). Exhaustive when `sample` is 0.
pub fn distortion(f: &Forest, sample: usize, seed: u64, d: impl Fn(usize, usize) -> f64) -> Distortion {
    let n = f.len();
    let mut pairs = Vec::new();
    if sample == 0 {
        for a in 0..n {
            for b in a + 1..n {
                pairs.push((a, b));
            }
        }
    } else {
        let mut rng = crate::rng::Rng::new(seed);
        while pairs.len() < sample {
            let (a, b) = (rng.below(n), rng.below(n));
            if a != b {
                pairs.push((a, b));
            }
        }
    }
    let mut out = Distortion { pairs: pairs.len() as u64, sampled: sample != 0, ..Default::default() };
    let vals: Vec<(f64, f64)> = pairs.iter().map(|&(a, b)| (d(a, b), f.tree_dist(a, b) as f64)).collect();
    let (mut gt, mut tt) = (0.0, 0.0);
    for &(g, t) in &vals {
        if !g.is_finite() {
            out.non_finite += 1;
            continue;
        }
        if g == 0.0 {
            out.coincident_pairs += 1;
        }
        gt += g * t;
        tt += t * t;
    }
    out.fitted_scale = gt / tt;
    let mut sum = 0.0;
    let mut cnt = 0u64;
    for &(g, t) in &vals {
        if g.is_finite() {
            let e = (g / (out.fitted_scale * t) - 1.0).abs();
            sum += e;
            cnt += 1;
            out.max_relative = f64::max(out.max_relative, e);
        }
    }
    out.mean_relative = sum / cnt.max(1) as f64;
    out
}
