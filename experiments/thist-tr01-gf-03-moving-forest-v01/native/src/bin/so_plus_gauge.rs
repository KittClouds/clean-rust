//! R02-A · Frame contracts on the real GF02 joined tree: O+ reflections versus SO+ after an explicit gauge.
//!
//! 1. Classify every GF02 edge G(parent ← v) under the two contracts. A det −1 edge is an O+ reflection and is
//!    refused by the SO+ contract. No edge is labelled SO+ without det = +1.
//! 2. Apply the sign-gauge H_v = diag(1,…,1,±1) chosen top-down so every edge G'_v = H_parent⁻¹ G_v H_v has det +1.
//! 3. Distances are checked with NON-ORIGIN local points (the earlier gauge control used only origin points, which
//!    the gauge fixes): ℓ'_v = H_v⁻¹ ℓ_v. Relative distances before and after must agree to rounding.
//! usage: so_plus_gauge <h0scale-tree.json> <out.json>

use std::collections::VecDeque;
use std::fs;

use serde_json::{json, Value};
use thist_gf03::compile::{Scene, Scratch};
use thist_gf03::contract::{admit, classify, gauge_edges, so_plus_gauge, Class, Contract};
use thist_gf03::frame::{from_poincare, Frame};
use thist_gf03::gf02;
use thist_gf03::tree::Tree;

struct Lcg(u64);
impl Lcg {
    fn next_u(&mut self, n: usize) -> usize {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        ((self.0 >> 33) as usize) % n
    }
    fn unit(&mut self) -> f64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        (self.0 >> 11) as f64 / (1u64 << 53) as f64
    }
}

const DIM: usize = 8;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let raw: Value = serde_json::from_slice(&fs::read(&args[1]).unwrap()).unwrap();
    let nodes: Vec<String> = raw["nodes"].as_array().unwrap().iter().map(|v| v.as_str().unwrap().to_string()).collect();
    let edges: Vec<(String, String, f64)> = raw["edges"]
        .as_array()
        .unwrap()
        .iter()
        .map(|e| (e[0].as_str().unwrap().to_string(), e[1].as_str().unwrap().to_string(), e[2].as_f64().unwrap()))
        .collect();
    let tree = Tree::new(&nodes, &edges).unwrap();
    let n = tree.len();
    let dirs = gf02::spherical_directions(&tree, DIM);
    let mut frames: Vec<Frame> = (0..n)
        .map(|v| if v == tree.root { Frame::identity(DIM) } else { gf02::gf02_edge(&dirs[v], 2.0 * tree.weight[v]) })
        .collect();
    // 1. classification under both contracts (root excluded: identity)
    let (mut o_plus_refl, mut so_plus_before, mut refused_so) = (0usize, 0usize, 0usize);
    for v in 0..n {
        if v == tree.root {
            continue;
        }
        match classify(&frames[v]) {
            Class::SoPlus => so_plus_before += 1,
            Class::OPlusReflection => {
                o_plus_refl += 1;
                if admit(&frames[v], Contract::SoPlus).is_err() {
                    refused_so += 1;
                }
            }
        }
        assert!(admit(&frames[v], Contract::OPlus).is_ok(), "GF02 edge must be a Lorentz isometry");
    }
    // oriented variant H·F (the GF02 oriented edge): classification
    let oriented: Vec<Frame> = (0..n).map(|v| if v == tree.root { Frame::identity(DIM) } else { gf02::gf02_edge_oriented(&dirs[v], 2.0 * tree.weight[v]) }).collect();
    let oriented_refl = (0..n).filter(|&v| v != tree.root && classify(&oriented[v]) == Class::OPlusReflection).count();

    // 2. top-down order (parents before children) and the SO+ gauge
    let mut top_down = Vec::with_capacity(n);
    let mut q = VecDeque::new();
    q.push_back(tree.root);
    while let Some(v) = q.pop_front() {
        top_down.push(v);
        for &c in &tree.children[v] {
            q.push_back(c);
        }
    }
    assert_eq!(top_down.len(), n);
    let h = so_plus_gauge(DIM, &tree.parent, tree.root, &top_down, &frames);
    let gauged = gauge_edges(&tree.parent, tree.root, &frames, &h);
    let so_after = (0..n).filter(|&v| v != tree.root && admit(&gauged[v], Contract::SoPlus).is_ok()).count();
    let gauge_reflections = h.iter().enumerate().filter(|(v, hv)| *v != tree.root && hv.det() < 0.0).count();

    // 3. distances with non-origin local points, before and after
    let mut rng = Lcg(0x50_11_0000_0001);
    let local_before: Vec<Vec<f64>> = (0..n)
        .map(|_| {
            let p: Vec<f64> = (0..DIM).map(|_| 0.12 * (rng.unit() - 0.5)).collect();
            from_poincare(&p)
        })
        .collect();
    let local_after: Vec<Vec<f64>> = (0..n).map(|v| if v == tree.root { local_before[v].clone() } else { h[v].inverse().apply(&local_before[v]) }).collect();
    // The root's own point transforms with H_root = I (unchanged).
    let mut scene_before = Scene::new(tree.clone(), DIM, frames.clone());
    scene_before.local = local_before.clone();
    let mut scene_after = Scene::new(tree.clone(), DIM, gauged.clone());
    scene_after.local = local_after.clone();
    let mut sc = Scratch::new(DIM);
    let pairs = 20000usize;
    let mut max_diff = 0.0_f64;
    let mut max_d = 0.0_f64;
    for _ in 0..pairs {
        let x = rng.next_u(n);
        let y = rng.next_u(n);
        if x == y {
            continue;
        }
        let a = scene_before.relative_distance_into(x, y, &mut sc);
        let b = scene_after.relative_distance_into(x, y, &mut sc);
        max_diff = max_diff.max((a - b).abs());
        max_d = max_d.max(a.abs());
    }
    // the root-fixed gauge check: the sign gauge is in O+ and self-inverse
    let max_gauge_residual = h.iter().map(|x| x.lorentz_residual()).fold(0.0_f64, f64::max);
    frames.clear();

    let out = json!({
        "tree": {"nodes": n, "dimension": DIM, "source": args[1]},
        "classification_before_gauge": {
            "non_root_edges": n - 1, "SO_plus": so_plus_before, "O_plus_reflection": o_plus_refl,
            "refused_by_SO_plus_contract": refused_so,
            "note": "the GF02 edge B(p)·diag(1,H) is a reflection (det −1) for every edge with dir ≠ e1",
        },
        "oriented_variant_H_times_F": {"O_plus_reflection": oriented_refl, "non_root_edges": n - 1},
        "so_plus_gauge": {
            "gauge_sign_flips": gauge_reflections,
            "edges_SO_plus_after": so_after, "non_root_edges": n - 1,
            "max_lorentz_residual_of_gauge_matrices": max_gauge_residual,
        },
        "distance_invariance_with_nonorigin_local_points": {
            "pairs_sampled": pairs, "max_abs_difference": max_diff, "max_distance_seen": max_d,
            "relative_difference": if max_d > 0.0 { max_diff / max_d } else { 0.0 },
        },
    });
    fs::write(&args[2], serde_json::to_string_pretty(&out).unwrap()).unwrap();
    println!("{}", serde_json::to_string_pretty(&out).unwrap());
}
