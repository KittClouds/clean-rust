//! Control suite for the Moving Forest organs. Each test states the control it checks.

use thist_gf03::compile::{compile, concat, invert_word, product_word, Gen, Scene};
use thist_gf03::forest::{crossing_pairs, pair_depends_on_edge, run_transaction, Forest, ForestError, Op};
use thist_gf03::frame::{dist_origin, from_poincare, stable_distance, to_poincare, Frame, FrameError};
use thist_gf03::lightcone::{lightcone_distance_from_origin, LightConeResult};
use thist_gf03::observe::{compare, Outcome, ScoreObservation};
use thist_gf03::tree::Tree;

struct Lcg(u64);
impl Lcg {
    fn next(&mut self) -> f64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        ((self.0 >> 11) as f64 / (1u64 << 53) as f64) * 2.0 - 1.0
    }
}

fn rand_orthogonal(m: usize, rng: &mut Lcg) -> Vec<f64> {
    let mut cols: Vec<Vec<f64>> = (0..m).map(|_| (0..m).map(|_| rng.next()).collect()).collect();
    for i in 0..m {
        for j in 0..i {
            let d: f64 = (0..m).map(|k| cols[i][k] * cols[j][k]).sum();
            for k in 0..m {
                cols[i][k] -= d * cols[j][k];
            }
        }
        let n: f64 = cols[i].iter().map(|x| x * x).sum::<f64>().sqrt();
        for k in 0..m {
            cols[i][k] /= n;
        }
    }
    let mut r = vec![0.0; m * m];
    for i in 0..m {
        for j in 0..m {
            r[i * m + j] = cols[j][i];
        }
    }
    r
}

fn rand_small_point(m: usize, rng: &mut Lcg, scale: f64) -> Vec<f64> {
    let mut p: Vec<f64> = (0..m).map(|_| rng.next()).collect();
    let n: f64 = p.iter().map(|x| x * x).sum::<f64>().sqrt();
    for x in p.iter_mut() {
        *x *= scale / n.max(1e-12) * (0.5 + 0.5 * rng.next().abs());
    }
    p
}

/// Seven-node tree: 0 root; 1,2 children of 0; 3,4 children of 1; 5 child of 3; 6 child of 2.
fn small_tree() -> Tree {
    let names: Vec<String> = (0..7).map(|i| format!("n{i}")).collect();
    let parent = vec![usize::MAX, 0, 0, 1, 1, 3, 2];
    let weight = vec![0.0, 1.0, 1.0, 0.5, 0.5, 0.25, 0.75];
    Tree::from_parents(names, parent, weight).expect("small tree")
}

fn random_scene(m: usize, seed: u64) -> (Tree, Vec<Frame>) {
    let tree = small_tree();
    let mut rng = Lcg(seed);
    let mut edges = Vec::new();
    for v in 0..tree.len() {
        if v == tree.root {
            edges.push(Frame::identity(m));
        } else {
            let p = rand_small_point(m, &mut rng, 0.35);
            let r = rand_orthogonal(m, &mut rng);
            edges.push(Frame::edge(&p, &r).unwrap());
        }
    }
    (tree, edges)
}

fn random_local(m: usize, rng: &mut Lcg, n: usize) -> Vec<Vec<f64>> {
    (0..n).map(|_| from_poincare(&rand_small_point(m, rng, 0.4))).collect()
}

// ---------- FrameIsometry ----------------------------------------------------------------------------------------

#[test]
fn c01_boost_matches_closed_form_rapidity() {
    let p = 0.4_f64;
    let f = Frame::boost(&[p, 0.0]).unwrap();
    let tau = 2.0 * p.atanh();
    let x = f.apply(&[1.0, 0.0, 0.0]);
    assert!((x[1] - tau.sinh()).abs() < 1e-12);
    assert!((x[0] - tau.cosh()).abs() < 1e-12);
}

#[test]
fn c02_refuses_non_lorentz_and_bad_domain() {
    assert!(matches!(Frame::boost(&[1.2, 0.0]), Err(FrameError::OutsideBall { .. })));
    let mut bad = Frame::identity(2).g;
    bad[1] = 0.5;
    assert!(Frame::from_matrix(2, bad).is_err());
    assert!(matches!(Frame::from_matrix(2, vec![f64::NAN; 9]), Err(FrameError::NonFinite)));
}

#[test]
fn c03_composition_is_associative_and_inverse_is_group_inverse() {
    let mut rng = Lcg(11);
    for _ in 0..50 {
        let a = Frame::edge(&rand_small_point(3, &mut rng, 0.3), &rand_orthogonal(3, &mut rng)).unwrap();
        let b = Frame::edge(&rand_small_point(3, &mut rng, 0.3), &rand_orthogonal(3, &mut rng)).unwrap();
        let c = Frame::edge(&rand_small_point(3, &mut rng, 0.3), &rand_orthogonal(3, &mut rng)).unwrap();
        let l = a.compose(&b).compose(&c);
        let r = a.compose(&b.compose(&c));
        for (x, y) in l.g.iter().zip(&r.g) {
            assert!((x - y).abs() < 1e-12);
        }
        let id = a.compose(&a.inverse());
        for (k, x) in id.g.iter().enumerate() {
            let n = 4;
            let want = if k / n == k % n { 1.0 } else { 0.0 };
            assert!((x - want).abs() < 1e-10, "inverse residual {}", x - want);
        }
    }
}

#[test]
fn c04_orientation_detected_and_sign_flip_is_reflection() {
    let f = Frame::rotation(&[1.0, 0.0, 0.0, -1.0], 2).unwrap();
    assert!((f.det() + 1.0).abs() < 1e-12);
    assert!(!f.is_orientation_preserving());
}

// ---------- RelativePathCompiler ---------------------------------------------------------------------------------

#[test]
fn c05_identity_generators_removed() {
    let w = vec![Gen::Boost { p: vec![0.0, 0.0] }, Gen::Rot { m: 2, r: vec![1.0, 0.0, 0.0, 1.0] }];
    let (out, st) = compile(&w);
    assert!(out.is_empty());
    assert_eq!(st.identity_removed, 2);
}

#[test]
fn c06_adjacent_exact_inverse_pair_cancels() {
    let b = Gen::Boost { p: vec![0.3, 0.1] };
    let w = vec![b.clone(), b.inverse()];
    let (out, _) = compile(&w);
    assert!(out.is_empty(), "adjacent exact inverses should vanish");
}

#[test]
fn c07_non_adjacent_inverses_are_not_cancelled() {
    // B(p) R B(-p): the rotation between them blocks cancellation (transverse conjugation).
    let b = Gen::Boost { p: vec![0.3, 0.0] };
    let r = Gen::Rot { m: 2, r: vec![0.0, -1.0, 1.0, 0.0] };
    let w = vec![b.clone(), r.clone(), b.inverse()];
    let (out, _) = compile(&w);
    assert_eq!(out.len(), 3, "non-adjacent inverses must not be cancelled");
    let before = dist_origin(&product_word(&w, 2));
    let after = dist_origin(&product_word(&out, 2));
    assert!((before - after).abs() < 1e-12);
}

#[test]
fn c08_no_reordering_of_non_collinear_word() {
    let w = vec![
        Gen::Boost { p: vec![0.2, 0.0] },
        Gen::Boost { p: vec![0.0, 0.2] },
        Gen::Rot { m: 2, r: vec![0.0, -1.0, 1.0, 0.0] },
    ];
    let (out, _) = compile(&w);
    assert_eq!(out.len(), 3);
    assert_eq!(out[0], w[0]);
    assert_eq!(out[1], w[1]);
}

#[test]
fn c09_collinear_boosts_merge_by_rapidity_addition() {
    let p1 = 0.25;
    let p2 = 0.4;
    let w = vec![Gen::Boost { p: vec![p1, 0.0] }, Gen::Boost { p: vec![p2, 0.0] }];
    let (out, st) = compile(&w);
    assert_eq!(out.len(), 1);
    assert_eq!(st.boosts_merged, 1);
    let want = 2.0 * p1.atanh() + 2.0 * p2.atanh();
    let got = dist_origin(&product_word(&out, 2));
    assert!((got - want).abs() < 1e-12, "{got} vs {want}");
}

#[test]
fn c10_rotation_merge_is_matrix_product() {
    let mut rng = Lcg(5);
    let r1 = rand_orthogonal(3, &mut rng);
    let r2 = rand_orthogonal(3, &mut rng);
    let w = vec![Gen::Rot { m: 3, r: r1.clone() }, Gen::Rot { m: 3, r: r2.clone() }];
    let (out, st) = compile(&w);
    assert_eq!(out.len(), 1);
    assert_eq!(st.rotations_merged, 1);
    let a = product_word(&w, 3);
    let b = product_word(&out, 3);
    for (x, y) in a.iter().zip(&b) {
        assert!((x - y).abs() < 1e-12);
    }
}

#[test]
fn c11_compiled_word_matches_original_on_random_words() {
    let mut rng = Lcg(99);
    for _ in 0..30 {
        let mut w = Vec::new();
        for _ in 0..6 {
            if rng.next() > 0.0 {
                w.push(Gen::Boost { p: rand_small_point(2, &mut rng, 0.3) });
            } else {
                w.push(Gen::Rot { m: 2, r: rand_orthogonal(2, &mut rng) });
            }
        }
        let (out, _) = compile(&w);
        let a = product_word(&w, 2);
        let b = product_word(&out, 2);
        for (x, y) in a.iter().zip(&b) {
            assert!((x - y).abs() < 1e-10);
        }
    }
}

// ---------- Observers ---------------------------------------------------------------------------------------------

#[test]
fn c12_relative_observer_matches_global_poincare_and_stable_formula() {
    let (tree, edges) = random_scene(3, 2024);
    let mut rng = Lcg(3);
    let local = random_local(3, &mut rng, tree.len());
    let mut scene = Scene::new(tree.clone(), 3, edges);
    scene.local = local;
    for x in 0..tree.len() {
        for y in x + 1..tree.len() {
            let rel = scene.relative_distance(x, y);
            let glo = scene.global_poincare_distance(x, y);
            let stb = scene.global_stable_distance(x, y);
            assert!((rel - stb).abs() < 1e-9 * (1.0 + rel), "rel {rel} stable {stb} at {x},{y}");
            assert!((rel - glo).abs() < 1e-6 * (1.0 + rel), "rel {rel} global {glo} at {x},{y}");
        }
    }
}

#[test]
fn c13_relative_distance_is_symmetric() {
    let (tree, edges) = random_scene(3, 7);
    let mut scene = Scene::new(tree.clone(), 3, edges);
    let mut rng = Lcg(8);
    scene.local = random_local(3, &mut rng, tree.len());
    for x in 0..tree.len() {
        for y in 0..tree.len() {
            let a = scene.relative_distance(x, y);
            let b = scene.relative_distance(y, x);
            assert!((a - b).abs() < 1e-8 * (1.0 + a), "{a} vs {b}");
        }
    }
}

#[test]
fn c14_lightcone_observer_admits_collinear_and_refuses_transverse() {
    let w = vec![Gen::Boost { p: vec![0.2, 0.0] }, Gen::Boost { p: vec![0.1, 0.0] }];
    let LightConeResult::Value(d) = lightcone_distance_from_origin(&w) else { panic!("contract") };
    let want = 2.0 * 0.2_f64.atanh() + 2.0 * 0.1_f64.atanh();
    assert!((d - want).abs() < 1e-12);
    let t = vec![Gen::Boost { p: vec![0.0, 0.2] }];
    assert!(matches!(lightcone_distance_from_origin(&t), LightConeResult::OutsideContract(_)));
    let r = vec![Gen::Rot { m: 2, r: vec![0.0, -1.0, 1.0, 0.0] }];
    assert!(matches!(lightcone_distance_from_origin(&r), LightConeResult::OutsideContract(_)));
}

#[test]
fn c15_score_observations_never_tie_on_overlap_and_refuse_invalid() {
    let a = ScoreObservation::Bounded { lo: 1.0, hi: 2.0 };
    let b = ScoreObservation::Bounded { lo: 1.5, hi: 2.5 };
    assert_eq!(compare(&a, &b), Outcome::Unresolved);
    let c = ScoreObservation::Bounded { lo: 3.0, hi: 4.0 };
    assert_eq!(compare(&a, &c), Outcome::Less);
    let e = ScoreObservation::Exact(1.25);
    assert_eq!(compare(&e, &ScoreObservation::Exact(1.25)), Outcome::ExactTie);
    let bad = ScoreObservation::Invalid { reason: "dimension".into() };
    assert_eq!(compare(&bad, &e), Outcome::Invalid);
}

// ---------- SubtreeRelocator and StructuralMutationTransaction ---------------------------------------------------

fn forest_fixture(seed: u64) -> Forest {
    let (tree, edges) = random_scene(3, seed);
    let anchors: Vec<String> = (0..tree.len()).map(|i| format!("anchor-{i}")).collect();
    let mut f = Forest::new(tree.clone(), 3, edges, anchors).unwrap();
    let mut rng = Lcg(seed + 1);
    f.local = random_local(3, &mut rng, tree.len());
    f
}

fn pair_table(f: &Forest) -> Vec<f64> {
    let scene = Scene { tree: f.tree.clone(), m: f.m, edge: f.edge.clone(), local: f.local.clone() };
    let n = f.len();
    let mut out = Vec::new();
    for x in 0..n {
        for y in x + 1..n {
            out.push(scene.relative_distance(x, y));
        }
    }
    out
}

#[test]
fn c16_relocation_preserves_internal_pairs_and_changes_crossing_pairs() {
    let f = forest_fixture(41);
    let before = pair_table(&f);
    let mut g = f.clone();
    // Move subtree of node 1 (contains 3, 4, 5) under node 2 with a new attachment edge.
    let mut rng = Lcg(77);
    let att = Frame::edge(&rand_small_point(3, &mut rng, 0.3), &rand_orthogonal(3, &mut rng)).unwrap();
    g.relocate(1, 2, att, None).unwrap();
    let after = pair_table(&g);
    let n = f.len();
    let mut k = 0;
    let mut internal_ok = true;
    let mut cross_changed = 0usize;
    for x in 0..n {
        for y in x + 1..n {
            let inside_x = f.tree.in_subtree(x, 1);
            let inside_y = f.tree.in_subtree(y, 1);
            let (a, b) = (before[k], after[k]);
            if inside_x == inside_y {
                if inside_x {
                    internal_ok &= (a - b).abs() < 1e-9 * (1.0 + a);
                }
            } else if (a - b).abs() > 1e-9 {
                cross_changed += 1;
            }
            k += 1;
        }
    }
    assert!(internal_ok, "internal pair distances must be preserved");
    assert!(cross_changed > 0, "crossing pairs should change under a new attachment");
}

#[test]
fn c17_cycle_is_refused() {
    let mut f = forest_fixture(42);
    let mut rng = Lcg(1);
    let att = Frame::edge(&rand_small_point(3, &mut rng, 0.2), &rand_orthogonal(3, &mut rng)).unwrap();
    assert!(matches!(f.relocate(1, 3, att, None), Err(ForestError::Cycle { .. })));
}

#[test]
fn c18_root_cannot_move_and_stale_revision_refused() {
    let mut f = forest_fixture(43);
    let att = Frame::identity(3);
    assert_eq!(f.relocate(0, 1, att.clone(), None).unwrap_err(), ForestError::RootCannotMove);
    assert!(matches!(f.relocate(2, 1, att, Some(5)), Err(ForestError::StaleRevision { .. })));
}

#[test]
fn c19_invalid_transform_and_dimension_refused() {
    let mut f = forest_fixture(44);
    let mut bad = Frame::identity(3);
    bad.g[1] = 0.9;
    assert!(matches!(f.relocate(2, 0, bad, None), Err(ForestError::InvalidTransform(_))));
    let wrong = Frame::identity(2);
    assert!(matches!(f.relocate(2, 0, wrong, None), Err(ForestError::DimensionMismatch { .. })));
}

#[test]
fn c20_transaction_rolls_back_on_injected_failure_and_commits_on_success() {
    let base = forest_fixture(45);
    let mut rng = Lcg(2);
    let att = Frame::edge(&rand_small_point(3, &mut rng, 0.2), &rand_orthogonal(3, &mut rng)).unwrap();
    let ops = vec![
        Op::Relocate { s: 2, q: 1, edge: att.clone(), expected_rev: None },
        Op::Relocate { s: 6, q: 4, edge: att.clone(), expected_rev: None },
    ];
    let before_parent = base.tree.parent.clone();
    match run_transaction(&base, &ops, Some(1)) {
        Err((ForestError::InjectedFailure { .. }, restored)) => assert_eq!(restored.tree.parent, before_parent),
        other => panic!("expected injected failure, got {:?}", other.is_ok()),
    }
    let ok = run_transaction(&base, &ops, None).expect("commit");
    assert_eq!(ok.generation, base.generation + 2);
}

#[test]
fn c21_anchors_are_immutable_under_structure_and_gauge() {
    let base = forest_fixture(46);
    let mut rng = Lcg(3);
    let att = Frame::edge(&rand_small_point(3, &mut rng, 0.2), &rand_orthogonal(3, &mut rng)).unwrap();
    let ops = vec![Op::Relocate { s: 2, q: 1, edge: att, expected_rev: None }];
    let moved = run_transaction(&base, &ops, None).unwrap();
    assert_eq!(moved.anchor, base.anchor);
    let mut g = base.clone();
    let hs: Vec<Frame> = (0..g.len()).map(|_| Frame::identity(3)).collect();
    g.gauge(&hs).unwrap();
    assert_eq!(g.anchor, base.anchor);
}

// ---------- GaugeTransform -----------------------------------------------------------------------------------------

#[test]
fn c22_gauge_preserves_intrinsic_distances_with_nonorigin_local_points() {
    let f = forest_fixture(47);
    let before = pair_table(&f);
    let mut rng = Lcg(4);
    let hs: Vec<Frame> = (0..f.len())
        .map(|_| Frame::edge(&rand_small_point(3, &mut rng, 0.3), &rand_orthogonal(3, &mut rng)).unwrap())
        .collect();
    let mut g = f.clone();
    g.gauge(&hs).unwrap();
    let after = pair_table(&g);
    for (a, b) in before.iter().zip(&after) {
        assert!((a - b).abs() < 1e-8 * (1.0 + a), "gauge changed a distance: {a} vs {b}");
    }
}

#[test]
fn c23_gauge_transforms_local_points_consistently_not_reset() {
    let f = forest_fixture(48);
    let mut rng = Lcg(5);
    let hs: Vec<Frame> = (0..f.len())
        .map(|_| Frame::edge(&rand_small_point(3, &mut rng, 0.3), &rand_orthogonal(3, &mut rng)).unwrap())
        .collect();
    let mut g = f.clone();
    g.gauge(&hs).unwrap();
    for v in 0..f.len() {
        let want = hs[v].inverse().apply(&f.local[v]);
        for (x, y) in g.local[v].iter().zip(&want) {
            assert!((x - y).abs() < 1e-12);
        }
        let origin_like = g.local[v].iter().skip(1).all(|x| x.abs() < 1e-12);
        assert!(!origin_like || f.local[v].iter().skip(1).all(|x| x.abs() < 1e-12), "local point reset to origin");
    }
}

// ---------- BoundaryInvalidator ------------------------------------------------------------------------------------

#[test]
fn c24_crossing_pair_count_is_s_times_n_minus_s() {
    let tree = small_tree();
    for s in 0..tree.len() {
        let k = tree.subtree_nodes(s).len() as u64;
        let n = tree.len() as u64;
        assert_eq!(crossing_pairs(&tree, s), k * (n - k));
    }
}

#[test]
fn c25_dependency_rule_uses_path_edges() {
    let tree = small_tree();
    // pair (5, 6) path passes through edge 3, 1, 2, 6 ... so depends on edge 1 and on edge 6
    assert!(pair_depends_on_edge(&tree, 5, 6, 1));
    assert!(!pair_depends_on_edge(&tree, 3, 4, 2));
}

#[test]
fn c26_root_fixed_rotation_descendant_displacement_formula() {
    // A descendant at hyperbolic distance r from the subtree root, rotated by θ about that root.
    let r = 5.0_f64;
    let theta = 10.0_f64.to_radians();
    let x = vec![r.cosh(), r.sinh(), 0.0];
    let rot = Frame::rotation(&[theta.cos(), -theta.sin(), theta.sin(), theta.cos()], 2).unwrap();
    let rx = rot.apply(&x);
    let d = stable_distance(&x, &rx);
    let formula = 2.0 * (r.sinh() * (theta / 2.0).sin()).asinh();
    assert!((d - formula).abs() < 1e-9, "{d} vs {formula}");
    // subtree root at the origin is fixed by the rotation: displacement zero
    let o = vec![1.0, 0.0, 0.0];
    assert!(dist_origin(&rot.apply(&o)).abs() < 1e-12);
}

// ---------- Words and exact inverses -------------------------------------------------------------------------------

#[test]
fn c27_invert_word_is_group_inverse_of_product() {
    let mut rng = Lcg(21);
    let w = concat(&[
        &[Gen::Boost { p: rand_small_point(2, &mut rng, 0.3) }],
        &[Gen::Rot { m: 2, r: rand_orthogonal(2, &mut rng) }],
    ]);
    let mut full = w.clone();
    full.extend(invert_word(&w));
    let d = dist_origin(&product_word(&full, 2));
    assert!(d < 1e-12, "w w^-1 should be identity, got distance {d}");
}

#[test]
fn c28_poincare_round_trip() {
    let mut rng = Lcg(31);
    for _ in 0..20 {
        let p = rand_small_point(3, &mut rng, 0.5);
        let back = to_poincare(&from_poincare(&p));
        for (a, b) in p.iter().zip(&back) {
            assert!((a - b).abs() < 1e-12);
        }
    }
}

#[test]
fn c29_exact_reversal_tie_is_symmetric() {
    let mut rng = Lcg(51);
    let p = rand_small_point(2, &mut rng, 0.4);
    let w = vec![Gen::Boost { p: p.clone() }];
    let r = invert_word(&w);
    let d1 = dist_origin(&product_word(&w, 2));
    let d2 = dist_origin(&product_word(&r, 2));
    assert!((d1 - d2).abs() < 1e-12);
}

#[test]
fn c30_relocation_receipt_counts_topology_nodes() {
    let mut f = forest_fixture(60);
    let mut rng = Lcg(6);
    let att = Frame::edge(&rand_small_point(3, &mut rng, 0.2), &rand_orthogonal(3, &mut rng)).unwrap();
    let rec = f.relocate(1, 2, att, None).unwrap();
    assert_eq!(rec.edges_written, 1);
    assert_eq!(rec.topology_nodes_touched, 4); // subtree of 1 is {1,3,4,5}
    assert_eq!(rec.generation, 1);
}
