//! R02-A · Frame anatomy: what GF02 stores, whether orientation matters, and whether an orientation-preserving
//! variant is a passive gauge change (distances unchanged).
//!
//! usage: frame_anatomy <tree.json> <out.json>

use std::fs;

use serde_json::{json, Value};
use thist_gf03::compile::{Scene, Scratch};
use thist_gf03::forest::Forest;
use thist_gf03::frame::{norm2, Frame};
use thist_gf03::gf02;
use thist_gf03::tree::Tree;

/// GF02 `apply_edge`, transcribed literally (boost along e1, then Householder reflection) for comparison.
fn gf02_apply_edge(v: &mut [f64], dir: &[f64], tau: f64) {
    let (ch, sh) = (tau.cosh(), tau.sinh());
    let (t, x) = (v[0], v[1]);
    v[0] = ch * t + sh * x;
    v[1] = sh * t + ch * x;
    let mut ww = 0.0;
    let mut wv = 0.0;
    for (i, &d) in dir.iter().enumerate() {
        let w = if i == 0 { 1.0 - d } else { -d };
        ww += w * w;
        wv += w * v[i + 1];
    }
    if ww > 1e-30 {
        let k = 2.0 * wv / ww;
        for (i, &d) in dir.iter().enumerate() {
            let w = if i == 0 { 1.0 - d } else { -d };
            v[i + 1] -= k * w;
        }
    }
}

fn lcg(s: &mut u64) -> f64 {
    *s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
    ((*s >> 11) as f64 / (1u64 << 53) as f64) * 2.0 - 1.0
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mut report = json!({});

    // 1 · GF02 edge equivalence on random directions and scales.
    let mut seed = 7u64;
    let mut worst_eq = 0.0_f64;
    let mut det_neg = 0usize;
    let mut det_pos = 0usize;
    for dim in [2usize, 3, 4, 8] {
        for _ in 0..400 {
            let mut d: Vec<f64> = (0..dim).map(|_| lcg(&mut seed)).collect();
            let nrm = norm2(&d);
            d.iter_mut().for_each(|x| *x /= nrm);
            let tau = 0.05 + 3.0 * (lcg(&mut seed) * 0.5 + 0.5);
            let f = gf02::gf02_edge(&d, tau);
            for k in 0..dim {
                let mut q = vec![0.0; dim + 1];
                q[0] = 1.0;
                q[k + 1] = 0.3;
                let mut lit = q.clone();
                gf02_apply_edge(&mut lit, &d, tau);
                let via = f.apply(&q);
                let e = lit.iter().zip(&via).map(|(a, b)| (a - b).abs()).fold(0.0_f64, f64::max) / (1.0 + lit[0].abs());
                worst_eq = worst_eq.max(e);
            }
            if f.is_orientation_preserving() {
                det_pos += 1;
            } else {
                det_neg += 1;
            }
        }
    }
    report["gf02_edge_equivalence"] = json!({
        "samples": 1600,
        "worst_relative_action_difference_vs_literal_apply_edge": worst_eq,
        "edges_det_negative_reflection": det_neg,
        "edges_det_positive": det_pos,
        "note": "det = +1 only when dir = e1 (Householder is the identity). Otherwise GF02's edge is an O+(1,m) reflection, not an SO+ rotation."
    });

    // 2 · Orientation experiment: two child frames with the SAME child origin and different spatial orientation;
    //     identical grandchild displacement attached in the child frame.
    let m = 2usize;
    let child_p = vec![0.5, 0.0];
    let grand_p = vec![0.5, 0.0];
    let r_id = vec![1.0, 0.0, 0.0, 1.0];
    let r_quarter = vec![0.0, -1.0, 1.0, 0.0];
    let c1 = Frame::edge(&child_p, &r_id).unwrap();
    let c2 = Frame::edge(&child_p, &r_quarter).unwrap();
    let gc = Frame::edge(&grand_p, &r_id).unwrap();
    let o = {
        let mut v = vec![0.0; m + 1];
        v[0] = 1.0;
        v
    };
    let child_pos_1 = c1.apply(&o);
    let child_pos_2 = c2.apply(&o);
    let child_sep = thist_gf03::frame::stable_distance(&child_pos_1, &child_pos_2);
    let g1 = c1.compose(&gc).apply(&o);
    let g2 = c2.compose(&gc).apply(&o);
    let grand_sep = thist_gf03::frame::stable_distance(&g1, &g2);
    report["orientation_experiment"] = json!({
        "child_boost_poincare": child_p,
        "grandchild_boost_poincare": grand_p,
        "child_frames": {"A": "identity rotation", "B": "90 degree rotation in the spatial plane"},
        "child_origin_separation": child_sep,
        "grandchild_origin_separation": grand_sep,
        "scientist_reported_grandchild_separation": 1.131273,
        "note": "Exact scientist fixture not recovered. Parameters above are our own; the qualitative phenomenon (identical child origin, different descendant position) is reproduced. A position-only edge (GF02 dir, tau) cannot represent frame A and frame B separately, because it has no rotation parameter at all."
    });

    // 3 · Orientation-preserving variant as a passive gauge change on the real tree (distances must not change).
    let raw: Value = serde_json::from_slice(&fs::read(&args[1]).expect("tree")).expect("parse");
    let nodes: Vec<String> = raw["nodes"].as_array().unwrap().iter().map(|v| v.as_str().unwrap().to_string()).collect();
    let edges: Vec<(String, String, f64)> = raw["edges"]
        .as_array()
        .unwrap()
        .iter()
        .map(|e| (e[0].as_str().unwrap().to_string(), e[1].as_str().unwrap().to_string(), e[2].as_f64().unwrap()))
        .collect();
    let tree = Tree::new(&nodes, &edges).unwrap();
    let n = tree.len();
    let dim = 8usize;
    let dirs = gf02::spherical_directions(&tree, dim);
    let gf02_edges: Vec<Frame> = (0..n)
        .map(|v| if v == tree.root { Frame::identity(dim) } else { gf02::gf02_edge(&dirs[v], 2.0 * tree.weight[v]) })
        .collect();
    let oriented_raw: Vec<Frame> = (0..n)
        .map(|v| if v == tree.root { Frame::identity(dim) } else { gf02::gf02_edge_oriented(&dirs[v], 2.0 * tree.weight[v]) })
        .collect();
    let det_oriented_all = (0..n).filter(|&v| v != tree.root).all(|v| oriented_raw[v].is_orientation_preserving());
    // Which edges are not SO+ under H·F? Expect exactly those with dir = e1 (H is the identity there).
    let bad: Vec<usize> = (0..n).filter(|&v| v != tree.root && !oriented_raw[v].is_orientation_preserving()).collect();
    let bad_dir_is_e1 = bad.iter().filter(|&&v| {
        dirs[v].iter().enumerate().all(|(i, d)| if i == 0 { (d - 1.0).abs() < 1e-12 } else { d.abs() < 1e-12 })
    }).count();
    // Passive gauge: H_root = I, H_v = F for every other node, so E'_v = H_parent⁻¹ E_v H_v.
    let mut f = Frame::identity(dim);
    for i in 0..dim {
        f.g[(i + 1) * (dim + 1) + (i + 1)] = if i == dim - 1 { -1.0 } else { 1.0 };
    }
    let h: Vec<Frame> = (0..n).map(|v| if v == tree.root { Frame::identity(dim) } else { f.clone() }).collect();
    let anchors: Vec<String> = (0..n).map(|i| format!("anchor-{i}")).collect();
    let mut forest = Forest::new(tree.clone(), dim, gf02_edges.clone(), anchors.clone()).unwrap();
    forest.gauge(&h).unwrap();
    let gauged_edges = forest.edge.clone();
    let gauge_det_all = (0..n).filter(|&v| v != tree.root).all(|v| gauged_edges[v].is_orientation_preserving());
    let scene_a = Scene::new(tree.clone(), dim, gf02_edges.clone());
    let scene_b = Scene::new(tree.clone(), dim, gauged_edges);
    let mut sc = Scratch::new(dim);
    let mut sc2 = Scratch::new(dim);
    let mut worst = 0.0_f64;
    let mut pairs = 0u64;
    let mut worst_pair = (0usize, 0usize);
    for x in 0..n {
        for y in x + 1..n {
            let da = scene_a.relative_distance_into(x, y, &mut sc);
            let db = scene_b.relative_distance_into(x, y, &mut sc2);
            let e = (da - db).abs();
            if e > worst {
                worst = e;
                worst_pair = (x, y);
            }
            pairs += 1;
        }
    }
    // The oriented edges are NOT the gauge variant: they differ from GF02 by a right-multiplied F only.
    report["orientation_preserving_variant"] = json!({
        "tree": "GF02 h0scale joined tree (exported), dim 8, tau 2",
        "pairs_compared_exhaustively": pairs,
        "max_abs_distance_difference_gf02_vs_gauge_oriented": worst,
        "worst_pair": worst_pair,
        "all_oriented_edges_det_plus_one": det_oriented_all,
        "oriented_edges_not_det_plus_one": bad.len(),
        "of_which_dir_equals_e1": bad_dir_is_e1,
        "gauge_edges_det_plus_one": gauge_det_all,
        "construction": "H_root = I; H_v = F = diag(1,...,1,-1) for every other node; E'_v = H_parent^-1 E_v H_v. Local points are the origin, which F fixes, so all intrinsic distances are preserved by construction; the test checks the implementation."
    });
    report["anchor_count"] = json!(anchors.len());
    let text = serde_json::to_string_pretty(&report).unwrap();
    fs::write(&args[2], &text).unwrap();
    println!("{text}");
}
