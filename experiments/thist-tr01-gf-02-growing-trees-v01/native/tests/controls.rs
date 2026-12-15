use thist_tr01::builders::*;
use thist_tr01::diag::{evaluate, for_each_pair};
use thist_tr01::geom::*;
use thist_tr01::tree::*;

fn s(x: &[&str]) -> Vec<String> {
    x.iter().map(|v| v.to_string()).collect()
}
fn e(p: &str, c: &str, w: f64) -> (String, String, f64) {
    (p.into(), c.into(), w)
}

#[test]
fn malformed_trees_are_refused() {
    let n = s(&["a", "b", "c"]);
    assert_eq!(Tree::new(&[], &[]).unwrap_err(), TreeError::Empty);
    assert_eq!(Tree::new(&s(&["a", "a"]), &[]).unwrap_err(), TreeError::DuplicateNode("a".into()));
    assert_eq!(Tree::new(&n, &[e("a", "b", 1.0), e("c", "b", 1.0)]).unwrap_err(), TreeError::MultipleParents("b".into()));
    assert_eq!(Tree::new(&n, &[e("a", "b", 1.0), e("b", "c", 1.0), e("c", "a", 1.0)]).unwrap_err(), TreeError::Cycle);
    assert_eq!(Tree::new(&n, &[e("a", "a", 1.0)]).unwrap_err(), TreeError::SelfLoop("a".into()));
    assert_eq!(Tree::new(&n, &[e("a", "b", 1.0)]).unwrap_err(), TreeError::NotSingleRoot(2));
    assert_eq!(Tree::new(&n, &[e("a", "b", 0.0), e("a", "c", 1.0)]).unwrap_err(), TreeError::BadWeight("b".into()));
    assert_eq!(Tree::new(&n, &[e("a", "b", f64::NAN), e("a", "c", 1.0)]).unwrap_err(), TreeError::BadWeight("b".into()));
    assert_eq!(Tree::new(&n, &[e("a", "z", 1.0)]).unwrap_err(), TreeError::UnknownNode("z".into()));
}

#[test]
fn builders_refuse_incompatible_dimensions_and_scales() {
    let t = Tree::complete(3, 2);
    assert!(build(&t, Construction::EqualSlot, 3, 1.0).is_err());
    assert!(build(&t, Construction::SphericalCode, 1, 1.0).is_err());
    assert!(build(&t, Construction::SphericalCode, 3, 0.0).is_err());
    assert!(build(&t, Construction::SphericalCode, 3, f64::INFINITY).is_err());
}

#[test]
fn edges_have_exact_length_and_siblings_obey_the_closed_form() {
    for dim in [2, 3, 8] {
        for tau in [0.5, 2.0, 6.0] {
            let t = Tree::complete(3, 3);
            let emb = build(&t, Construction::SphericalCode, dim, tau).unwrap();
            for v in 1..t.len() {
                assert!((in_frame(&t, &emb, t.parent[v], v).a - tau).abs() < 1e-9);
            }
            let p = t.children[t.root][0];
            let (a, b) = (t.children[p][0], t.children[p][1]);
            let theta = angle(&emb.dir[a], &emb.dir[b]);
            let want = (1.0 + 2.0 * f64::sinh(tau).powi(2) * (theta / 2.0).sin().powi(2)).acosh();
            let got = polar_distance(&in_frame(&t, &emb, p, a), &in_frame(&t, &emb, p, b));
            assert!((got - want).abs() < 1e-8, "dim {dim} tau {tau}: {got} {want}");
        }
    }
}

#[test]
fn local_frames_agree_with_global_coordinates_when_shallow() {
    let t = Tree::random(60, 4, 7, true);
    let emb = build(&t, Construction::SphericalCode, 4, 0.8).unwrap();
    let global: Vec<Vec<f64>> = (0..t.len()).map(|v| to_lorentz(&in_frame(&t, &emb, t.root, v))).collect();
    let mut worst = 0.0_f64;
    for_each_pair(&t, &emb, |u, v, _, d| worst = worst.max((d - lorentz_distance_f64(&global[u], &global[v])).abs()));
    assert!(worst < 1e-6, "{worst}");
}

#[test]
fn geometry_is_invariant_to_identifiers_and_input_order() {
    let names = s(&["r", "a", "b", "a1", "a2", "b1"]);
    let edges = [e("r", "a", 1.0), e("r", "b", 1.0), e("a", "a1", 1.0), e("a", "a2", 2.0), e("b", "b1", 1.0)];
    let t = Tree::new(&names, &edges).unwrap();
    let renamed = |x: &str| format!("zz-{}", x.chars().rev().collect::<String>());
    let mut n2: Vec<String> = names.iter().map(|n| renamed(n)).collect();
    n2.reverse();
    let e2: Vec<_> = edges.iter().rev().map(|(p, c, w)| (renamed(p), renamed(c), *w)).collect();
    let u = Tree::new(&n2, &e2).unwrap();
    let dists = |t: &Tree| {
        let emb = build(t, Construction::SphericalCode, 3, 1.3).unwrap();
        let mut d = Vec::new();
        for_each_pair(t, &emb, |_, _, _, x| d.push((x * 1e9).round() as i64));
        d.sort();
        d
    };
    assert_eq!(dists(&t), dists(&u));
}

#[test]
fn path_incidence_squared_euclidean_equals_tree_distance() {
    let t = Tree::random(80, 5, 3, true);
    for a in 0..t.len() {
        for b in 0..t.len() {
            assert!((t.path_incidence_sq(a, b) - t.distance(a, b)).abs() < 1e-9);
        }
    }
}

#[test]
fn certificate_implies_no_collision_and_bounded_contraction() {
    let t = Tree::complete(3, 4);
    let tau = certified_tau(&t, Construction::EqualSlot, 2, 40.0).unwrap();
    let emb = build(&t, Construction::EqualSlot, 2, tau).unwrap();
    assert!(certificate_slack(&t, &emb) > 0.0);
    let d = evaluate(&t, &emb, tau);
    assert_eq!(d.collisions, 0);
    assert!(d.rho_max <= 1.0 + 1e-9, "{}", d.rho_max);
    assert_eq!(d.pairs, 7260);
}

#[test]
fn hybrid_refuses_missing_or_incompatible_structure_and_keeps_semantic_parity() {
    use thist_tr01::hybrid::*;
    let tree = Tree::complete(3, 2);
    let embedding = build(&tree, Construction::SphericalCode, 4, 2.0).unwrap();
    let f = Frame { id: "f".into(), tree, embedding, tau_per_weight: 2.0 };
    let a = Membership { frame: "f".into(), node: 1 };
    let other = Membership { frame: "g".into(), node: 1 };
    assert_eq!(structural_distance(&f, Some(&a), None), Err(Refusal::MissingStructure));
    assert_eq!(structural_distance(&f, Some(&a), Some(&other)), Err(Refusal::IncompatibleFrames));
    assert_eq!(product_distance(0.5, None, 1.0, 0.1), Err(Refusal::MissingStructure));
    assert_eq!(product_distance(0.5, None, 1.0, 0.0), Ok(0.5));
    assert_eq!(product_distance(0.5, Some(1.0), 0.0, 0.0), Err(Refusal::BadWeights));
    // same anchor, different branches: zero semantic, positive structural distance
    let b = Membership { frame: "f".into(), node: f.tree.len() - 1 };
    let v = [0.6_f32, 0.8];
    assert!(semantic_angle(&v, &v) < 1e-3);
    assert!(structural_distance(&f, Some(&a), Some(&b)).unwrap() > 1.0);
}

#[test]
fn dag_projection_reports_every_excluded_edge() {
    let edges: Vec<(String, String)> = [("a", "b"), ("c", "b"), ("b", "d"), ("d", "a")].iter().map(|(p, c)| (p.to_string(), c.to_string())).collect();
    let (kept, excluded) = thist_tr01::hybrid::project_dag(&edges);
    assert_eq!(kept.len() + excluded.len(), edges.len());
    assert!(excluded.contains(&("c".to_string(), "b".to_string())));
    assert_eq!(excluded.len(), 2);
}
