//! R01 synthetic anatomy: constructions x tree families x dimensionless scale, with controls.
//! usage: r01_sweep <out-dir>
use std::io::Write as _;
use std::time::Instant;

use serde_json::{json, Value};
use thist_tr01::builders::*;
use thist_tr01::diag::{evaluate, for_each_pair};
use thist_tr01::geom::{poincare_distance_f64, to_poincare};
use thist_tr01::tree::Tree;

/// Same edge directions, flat translations: the matched-dimension Euclidean construction.
fn euclidean(tree: &Tree, e: &Embedding) -> Vec<Vec<f64>> {
    (0..tree.len())
        .map(|node| {
            let mut y = vec![0.0; e.dim];
            let mut w = node;
            while w != tree.root {
                // y -> H_dir(y) + tau * dir
                let dir = &e.dir[w];
                let (mut ww, mut wy) = (0.0, 0.0);
                for i in 0..e.dim {
                    let x = if i == 0 { 1.0 - dir[i] } else { -dir[i] };
                    ww += x * x;
                    wy += x * y[i];
                }
                for i in 0..e.dim {
                    let x = if i == 0 { 1.0 - dir[i] } else { -dir[i] };
                    if ww > 1e-30 {
                        y[i] -= 2.0 * wy / ww * x;
                    }
                    y[i] += e.tau[w] * dir[i];
                }
                w = tree.parent[w];
            }
            y
        })
        .collect()
}

/// (rho_min, rho_max, distortion, collisions) for an arbitrary distance over the same pairs.
fn control(tree: &Tree, scale: f64, mut d: impl FnMut(usize, usize) -> f64) -> Value {
    let (mut lo, mut hi, mut col) = (f64::INFINITY, 0.0_f64, 0u64);
    for u in 0..tree.len() {
        for v in u + 1..tree.len() {
            let x = d(u, v);
            let r = x / (scale * tree.distance(u, v));
            lo = lo.min(r);
            hi = hi.max(r);
            col += u64::from(x < 1e-9);
        }
    }
    json!({"rho_min": lo, "rho_max": hi, "distortion": if col > 0 { Value::Null } else { json!(hi / lo) }, "collisions": col})
}

fn f32_global_error(tree: &Tree, e: &Embedding) -> (f64, u64) {
    let pos: Vec<Vec<f64>> = (0..tree.len())
        .map(|v| to_poincare(&in_frame(tree, e, tree.root, v)).iter().map(|&x| x as f32 as f64).collect())
        .collect();
    let (mut worst, mut bad) = (0.0_f64, 0u64);
    for_each_pair(tree, e, |u, v, _, d| {
        let g = poincare_distance_f64(&pos[u], &pos[v]);
        if g.is_finite() {
            worst = worst.max((g - d).abs());
        } else {
            bad += 1;
        }
    });
    (worst, bad)
}

struct Sink(std::io::BufWriter<std::fs::File>);
impl Sink {
    fn row(&mut self, v: Value) {
        writeln!(self.0, "{v}").unwrap();
        self.0.flush().unwrap();
    }
}

fn row(sink: &mut Sink, stage: &str, tree_name: &str, tree: &Tree, how: Construction, dim: usize, tau: f64, extra: bool) {
    let t0 = Instant::now();
    let e = build(tree, how, dim, tau).unwrap();
    let d = evaluate(tree, &e, tau);
    let slack = certificate_slack(tree, &e);
    let mut v = json!({"stage": stage, "tree": tree_name, "nodes": tree.len(), "max_depth": tree.depth.iter().max(),
        "construction": how.name(), "dim": dim, "tau": tau, "certificate_slack": slack, "diag": d});
    if extra {
        let (err, outside) = f32_global_error(tree, &e);
        v["global_poincare_f32_max_abs_distance_error"] = json!(err);
        v["global_poincare_f32_outside_ball_pairs"] = json!(outside);
    }
    v["seconds"] = json!(t0.elapsed().as_secs_f64());
    sink.row(v);
}

fn main() {
    let out = std::path::PathBuf::from(std::env::args().nth(1).expect("out dir"));
    std::fs::create_dir_all(&out).unwrap();
    let mut s = Sink(std::io::BufWriter::new(std::fs::File::create(out.join("sweep.jsonl")).unwrap()));
    let t34 = Tree::complete(3, 4);
    assert_eq!((t34.len(), t34.len() * (t34.len() - 1) / 2), (121, 7260));

    // Stage 1: the 121-node ternary reference, plus small scales to expose the Euclidean limit.
    for tau in [0.001, 0.01, 0.1, 0.25, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 6.0, 8.0, 12.0] {
        row(&mut s, "reference", "ternary_d4", &t34, Construction::EqualSlot, 2, tau, true);
        let e = build(&t34, Construction::EqualSlot, 2, tau).unwrap();
        let y = euclidean(&t34, &e);
        let flat = |u: usize, v: usize| y[u].iter().zip(&y[v]).map(|(a, b)| (a - b) * (a - b)).sum::<f64>().sqrt();
        s.row(json!({"stage": "control", "tree": "ternary_d4", "control": "euclidean_same_directions", "dim": 2, "tau": tau, "diag": control(&t34, tau, flat)}));
    }
    // Stage 2: construction and dimension at fixed tree.
    for tau in [0.5, 1.0, 2.0, 3.0, 4.0, 6.0] {
        row(&mut s, "construction", "ternary_d4", &t34, Construction::LeafSector, 2, tau, false);
        for dim in [2, 3, 4, 8, 16] {
            row(&mut s, "construction", "ternary_d4", &t34, Construction::SphericalCode, dim, tau, dim == 3 || dim == 8);
        }
        for dim in [2, 8] {
            row(&mut s, "construction", "ternary_d4", &t34, Construction::Random(17), dim, tau, false);
        }
    }
    // Stage 3: tree families. Scales: fixed values and each construction's certified minimum.
    let families: Vec<(&str, Tree)> = vec![
        ("binary_d4", Tree::complete(2, 4)),
        ("binary_d8", Tree::complete(2, 8)),
        ("ternary_d6", Tree::complete(3, 6)),
        ("quaternary_d5", Tree::complete(4, 5)),
        ("8ary_d3", Tree::complete(8, 3)),
        ("16ary_d2", Tree::complete(16, 2)),
        ("chain_64", Tree::chain(64)),
        ("star_64", Tree::star(64)),
        ("star_512", Tree::star(512)),
        ("caterpillar_d48_b3", Tree::caterpillar(48, 3)),
        ("random_1500_deg4", Tree::random(1500, 4, 11, false)),
        ("random_1500_deg16", Tree::random(1500, 16, 12, false)),
        ("random_1500_hetero", Tree::random(1500, 8, 13, true)),
    ];
    for (name, tree) in &families {
        let mut combos = vec![(Construction::SphericalCode, 2), (Construction::SphericalCode, 4), (Construction::SphericalCode, 8), (Construction::LeafSector, 2)];
        combos.push((Construction::Random(17), 8));
        for (how, dim) in combos {
            for tau in [1.0, 2.0, 4.0] {
                row(&mut s, "family", name, tree, how, dim, tau, false);
            }
            let cert = if matches!(how, Construction::Random(_)) { None } else { certified_tau(tree, how, dim, 64.0) };
            s.row(json!({"stage": "certified_tau", "tree": name, "construction": how.name(), "dim": dim, "tau": cert}));
            if let Some(t) = cert {
                row(&mut s, "certified", name, tree, how, dim, t, true);
            }
        }
    }
    // Stage 4: matched controls on three families.
    for (name, tree) in [("ternary_d4", t34.clone()), ("binary_d8", Tree::complete(2, 8)), ("random_1500_deg4", Tree::random(1500, 4, 11, false))] {
        s.row(json!({"stage": "control", "tree": name, "control": "exact_tree", "diag": control(&tree, 1.0, |u, v| tree.distance(u, v))}));
        s.row(json!({"stage": "control", "tree": name, "control": "path_incidence_plain_euclidean", "diag": control(&tree, 1.0, |u, v| tree.path_incidence_sq(u, v).sqrt())}));
        s.row(json!({"stage": "control", "tree": name, "control": "scalar_depth", "diag": control(&tree, 1.0, |u, v| (tree.root_dist[u] - tree.root_dist[v]).abs())}));
        for dim in [2, 8] {
            for tau in [1.0, 4.0] {
                let e = build(&tree, Construction::SphericalCode, dim, tau).unwrap();
                let y = euclidean(&tree, &e);
                s.row(json!({"stage": "control", "tree": name, "control": "euclidean_same_directions", "dim": dim, "tau": tau,
                    "diag": control(&tree, tau, |u, v| y[u].iter().zip(&y[v]).map(|(a, b)| (a - b) * (a - b)).sum::<f64>().sqrt())}));
                // Topology-shuffled: the same geometry with identities reassigned to other positions.
                let perm = tree.shuffled_positions(99);
                let mut dist = vec![0.0_f64; tree.len() * tree.len()];
                let n = tree.len();
                for_each_pair(&tree, &e, |u, v, _, d| {
                    dist[u * n + v] = d;
                    dist[v * n + u] = d;
                });
                s.row(json!({"stage": "control", "tree": name, "control": "topology_shuffled_positions", "dim": dim, "tau": tau,
                    "diag": control(&tree, tau, |u, v| dist[perm[u] * n + perm[v]])}));
            }
        }
    }
    // Stage 5: deep binary (8191 nodes, 33.5M pairs).
    let deep = Tree::complete(2, 12);
    for (how, dim) in [(Construction::SphericalCode, 2), (Construction::SphericalCode, 8)] {
        for tau in [2.0, 4.0] {
            row(&mut s, "deep", "binary_d12", &deep, how, dim, tau, false);
        }
        let cert = certified_tau(&deep, how, dim, 64.0);
        s.row(json!({"stage": "certified_tau", "tree": "binary_d12", "construction": how.name(), "dim": dim, "tau": cert}));
    }
    // Stage 6: curvature enters only through tau = sqrt(c) * length.
    for c in [0.25_f64, 0.5, 1.0, 2.0, 4.0] {
        for ell in [0.5, 1.0, 2.0] {
            let tau = c.sqrt() * ell;
            let e = build(&t34, Construction::EqualSlot, 2, tau).unwrap();
            let d = evaluate(&t34, &e, tau);
            s.row(json!({"stage": "curvature", "tree": "ternary_d4", "c": c, "length": ell, "tau": tau, "rho_min": d.rho_min, "distortion": d.distortion,
                "raw_worst_contracted_distance": d.worst_contracted.3 / c.sqrt()}));
        }
    }
}
