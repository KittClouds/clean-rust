//! Required controls. Each names the claim it guards.

use num_traits::Zero;
use std::sync::Arc;
use thist_gf04::relation::{compose, Assertion, RelationId};
use thist_gf04::rng::Rng;
use thist_gf05::chains::*;
use thist_gf05::cycle::*;
use thist_gf05::dag::{Dag, EdgeError};
use thist_gf05::dim2::*;
use thist_gf05::gen;
use thist_gf05::guard::*;
use thist_gf05::lorentz::*;
use thist_gf05::membership::*;
use thist_gf05::metric::*;
use thist_gf05::occurrence::PathCounts;

fn all_pairs(g: &Dag, f: impl Fn(u32, u32) -> bool) -> usize {
    let c = g.closure();
    (0..g.n()).flat_map(|x| (0..g.n()).map(move |y| (x, y))).filter(|&(x, y)| f(x as u32, y as u32) != c.get(x, y)).count()
}

#[test]
fn c01_cycles_are_refused() {
    let mut g = Dag::from_edges(3, &[(0, 1), (1, 2)]).unwrap();
    assert_eq!(g.insert_edge(2, 0), Err(EdgeError::Cycle));
    assert_eq!(g.insert_edge(1, 1), Err(EdgeError::Cycle));
    assert!(Dag::from_edges(2, &[(0, 1), (1, 0)]).is_none());
}

#[test]
fn c02_closure_agrees_with_search_and_is_strict() {
    let g = gen::random_dag(40, 0.08, &mut Rng::new(1));
    assert_eq!(all_pairs(&g, |x, y| g.reaches(x, y)), 0);
    assert!((0..40).all(|x| !g.reaches(x, x)));
}

#[test]
fn c03_standard_examples_are_obstructed_from_three_up() {
    for n in 2..=7 {
        let c = gen::standard_example(n).closure();
        match recognize(&c) {
            Dim2::Realizer { first, second } => assert!(n == 2 && realizer_errors(&c, &first, &second) == 0),
            Dim2::Obstruction { chain } => assert!(n >= 3 && verify_witness(&c, &chain)),
        }
    }
}

#[test]
fn c04_a_tampered_witness_is_rejected() {
    let c = gen::standard_example(3).closure();
    let Dim2::Obstruction { mut chain } = recognize(&c) else { panic!("S3 has dimension three") };
    assert!(!verify_witness(&c, &chain[..chain.len() - 1]));
    chain.remove(chain.len() / 2);
    assert!(!verify_witness(&c, &chain));
}

#[test]
fn c05_planted_two_dimensional_orders_get_two_extensions() {
    let mut rng = Rng::new(2);
    for n in [5, 17, 90, 200] {
        let c = gen::planted_dim2(n, &mut rng).closure();
        let Dim2::Realizer { first, second } = recognize(&c) else { panic!("planted") };
        assert!(is_linear_extension(&c, &first) && is_linear_extension(&c, &second));
        assert_eq!(realizer_errors(&c, &first, &second), 0);
    }
}

#[test]
fn c06_every_chain_index_is_exact() {
    let mut rng = Rng::new(3);
    for g in [gen::random_dag(90, 0.05, &mut rng), gen::chain_bundle(90, 6, 0.5, &mut rng), gen::standard_example(20)] {
        let c = g.closure();
        let (min, antichain) = minimum_cover(&c);
        assert!(is_antichain(&c, &antichain) && antichain.len() == min.width());
        for cover in [min.clone(), path_cover(&g), ancestor_cover(&g)] {
            assert!(cover.verify(&c) && cover.width() >= min.width());
            let th = Thresholds::build(&g, &cover);
            let sparse = SparseThresholds::from_dense(&th);
            assert_eq!(all_pairs(&g, |x, y| th.reaches(&cover, x, y)), 0);
            assert_eq!(all_pairs(&g, |x, y| sparse.reaches(&cover, x, y)), 0);
        }
        let ix = IntervalIndex::build(&g);
        assert_eq!(all_pairs(&g, |x, y| ix.reaches(x, y)), 0);
        let atlas = SourceMaps::build(&c, &min, &g.topo().unwrap());
        assert_eq!(all_pairs(&g, |x, y| atlas.reaches(x, y)), 0);
        assert_eq!(all_pairs(&g, |x, y| atlas.full_reaches(x, y)), 0);
    }
}

#[test]
fn c07_a_partial_realizer_never_rejects_a_true_relation() {
    let mut rng = Rng::new(4);
    let g = gen::random_dag(70, 0.06, &mut rng);
    let c = g.closure();
    let a = dfs_extension(&g, &mut rng, None);
    let b = dfs_extension(&g, &mut rng, Some(&a));
    let d = random_extension(&g, &mut rng);
    for e in [&a, &b, &d] {
        assert!(is_linear_extension(&c, e));
    }
}

#[test]
fn c08_occurrences_are_addressed_without_unfolding() {
    let g = gen::serial_diamonds(90);
    let p = PathCounts::build(&g);
    let last = (g.n() - 1) as u32;
    assert_eq!(p.count[last as usize], Some(1u128 << 90));
    for r in [0, 1, 12345, (1u128 << 90) - 1] {
        let path = p.decode(&g, last, r).unwrap();
        assert_eq!(path.len(), 181);
        assert_eq!(p.encode(&g, &path), Some(r));
    }
    assert_eq!(p.decode(&g, last, 1 << 90), None);
    assert_eq!(PathCounts::build(&gen::serial_diamonds(130)).unfolded_size(), None);
}

#[test]
fn c09_sparse_overlap_is_not_a_metric() {
    let s = |v: Option<f64>| v.map_or(Slot::Unknown, |x| Slot::Present(point(x, 0.0)));
    let items = [[s(Some(0.0)), s(None), s(Some(0.0))], [s(Some(0.0)), s(Some(0.0)), s(None)], [s(None), s(Some(0.0)), s(Some(10.0))]];
    let lo = |i: usize, j: usize| match observe(&items[i], &items[j], &[1.0; 3], Absence::None) {
        Observation::ConditionalLower(v) => v,
        other => panic!("must not be reported as a distance: {other:?}"),
    };
    assert!(lo(0, 2) > lo(0, 1) + lo(1, 2) + 9.0);
}

#[test]
fn c10_closest_fails_and_hausdorff_holds_on_the_counterexample() {
    let (a, b, c) = ([0i64], [1, 99], [100i64]);
    assert!(closest(&a, &c) > closest(&a, &b) + closest(&b, &c));
    assert!(hausdorff(&a, &c) <= hausdorff(&a, &b) + hausdorff(&b, &c));
}

#[test]
fn c11_anchored_absence_keeps_present_distances() {
    let (p, q, n) = ([Slot::Present(point(2.0, 0.0))], [Slot::Present(point(2.0, 3.0))], [Slot::NotMember]);
    let exact = |o| match o {
        Observation::Exact(v) => v,
        other => panic!("{other:?}"),
    };
    let base = exact(observe(&p, &q, &[1.0], Absence::None));
    assert_eq!(exact(observe(&p, &q, &[1.0], Absence::Anchored(0.25))), base);
    assert_eq!(exact(observe(&p, &q, &[1.0], Absence::Truncated(0.25))), 0.5);
    assert_eq!(observe(&p, &n, &[1.0], Absence::None), Observation::OutsideContract);
    assert!(exact(observe(&p, &n, &[1.0], Absence::Anchored(0.25))) > 2.0);
}

#[test]
fn c12_inapplicable_and_unknown_are_not_silently_absent() {
    let p = [Slot::Present(point(1.0, 0.0))];
    assert_eq!(observe(&p, &[Slot::Inapplicable], &[1.0], Absence::Anchored(1.0)), Observation::OutsideContract);
    assert!(matches!(observe(&p, &[Slot::Unknown], &[1.0], Absence::Anchored(1.0)), Observation::ConditionalLower(_)));
    assert!(matches!(observe(&p, &[Slot::Stale], &[1.0], Absence::Anchored(1.0)), Observation::ConditionalLower(_)));
}

#[test]
fn c13_bounds_for_unacquired_factors_contain_the_truth() {
    let mut rng = Rng::new(5);
    for _ in 0..500 {
        let (p, q) = (point(rng.f() * 3.0, rng.f() * 6.28), point(rng.f() * 3.0, rng.f() * 6.28));
        let hidden = [Slot::Unacquired { radius: Some(dist(&q, &origin())) }];
        let Observation::Bounded(lo, hi) = observe(&[Slot::Present(p)], &hidden, &[1.0], Absence::None) else { panic!() };
        let d = dist(&p, &q);
        assert!(lo <= d + 1e-9 && d <= hi + 1e-9);
    }
}

#[test]
fn c14_exact_alignment_at_every_rank_and_its_ambiguity() {
    let mut rng = Rng::new(6);
    for r in 1..=4usize {
        let x: Vec<Vector> = (0..r).map(|_| random_point(3, &mut rng)).collect();
        let g = Isometry::random(3, 3, &mut rng);
        let y: Vec<Vector> = x.iter().map(|p| g.apply(p)).collect();
        let a = align(&x, &y).unwrap();
        assert_eq!((a.rank, a.unresolved), (rank(&x, 4), 4 - rank(&x, 4)));
        assert!(x.iter().zip(&y).all(|(x, y)| &a.map.apply(x) == y));
        assert!(a.map.mirrors.len() <= a.rank);
        // The generator used three reflections, so at full rank no proper solution exists.
        assert_eq!(a.proper.is_some(), a.rank < 4);
    }
}

#[test]
fn c15_incompatible_and_malformed_landmarks_are_refused() {
    let mut rng = Rng::new(7);
    let x: Vec<Vector> = (0..3).map(|_| random_point(3, &mut rng)).collect();
    let mut y = x.clone();
    y[2] = random_point(3, &mut rng);
    assert!(matches!(align(&x, &y), Err(Refusal::Incompatible(_, _))));
    y = x.clone();
    y[0][0] = -y[0][0].clone();
    assert_eq!(align(&x, &y).err(), Some(Refusal::NotOnHyperboloid));
    assert_eq!(align(&[], &[]).err(), Some(Refusal::Empty));
    assert_eq!(align(&x, &x[..2]).err(), Some(Refusal::Shape));
}

#[test]
fn c16_nearly_dependent_landmarks_stay_exact() {
    let x: Vec<Vector> = [[0i64, 0, 0], [1, 0, 0], [0, 1, 0], [0, 0, 1]]
        .iter()
        .map(|p| from_ball(&p.iter().map(|&c| q(c, 1_000_000_000)).collect::<Vec<_>>()))
        .collect();
    let g = Isometry::random(3, 2, &mut Rng::new(8));
    let y: Vec<Vector> = x.iter().map(|p| g.apply(p)).collect();
    let a = align(&x, &y).unwrap();
    assert_eq!(a.map.matrix(4), g.matrix(4));
}

fn triangle(a: Matrix, b: Matrix, c: Matrix) -> Vec<Edge> {
    vec![Edge { u: 0, v: 1, g: a }, Edge { u: 1, v: 2, g: b }, Edge { u: 0, v: 2, g: c }]
}

#[test]
fn c17_cycle_witnesses_for_reflection_rotation_and_boost() {
    let v = |a: [i64; 4]| a.iter().map(|&x| q(x, 1)).collect::<Vector>();
    let reflection = Isometry { mirrors: vec![v([0, 1, 0, 0])] }.matrix(4);
    let rotation = Isometry { mirrors: vec![v([0, 1, 0, 0]), v([0, 1, 1, 0])] }.matrix(4);
    let boost = Isometry { mirrors: vec![v([0, 1, 0, 0]), v([1, 3, 0, 0])] }.matrix(4);
    let id = Matrix::identity(4);
    for (d, negative) in [(reflection, true), (rotation, false), (boost, false)] {
        let a = audit(3, &triangle(id.clone(), id.clone(), d));
        assert_eq!(a.witnesses.len(), 1);
        assert_eq!(a.witnesses[0].1.determinant() < Zero::zero(), negative);
    }
    assert!(audit(3, &triangle(id.clone(), id.clone(), id.clone())).witnesses.is_empty());
}

#[test]
fn c18_one_fault_localises_to_its_series_class_and_two_can_hide() {
    let boost = Isometry { mirrors: vec![vec![q(0, 1), q(1, 1), q(0, 1), q(0, 1)], vec![q(1, 1), q(3, 1), q(0, 1), q(0, 1)]] }.matrix(4);
    let id = Matrix::identity(4);
    // A square with one diagonal: the diagonal is its own class, the two sides on each half are series pairs.
    let ends = [(0, 1), (1, 2), (2, 3), (3, 0), (0, 2)];
    let classes = series_classes(4, &ends);
    assert_eq!(classes.len(), 3);
    for e in 0..ends.len() {
        let mut edges: Vec<Edge> = ends.iter().map(|&(u, v)| Edge { u, v, g: id.clone() }).collect();
        edges[e].g = boost.clone();
        let violated: Vec<usize> = audit(4, &edges).witnesses.iter().map(|w| w.0).collect();
        let mut s = forest(4, &ends).suspects(&ends, &violated);
        s.sort_unstable();
        assert_eq!(&s, classes.iter().find(|c| c.contains(&e)).unwrap());
    }
    assert!(audit(3, &triangle(boost.clone(), boost.lorentz_inverse(), id)).witnesses.is_empty());
}

#[test]
fn c19_mutating_one_reality_leaves_the_others_and_publication_is_atomic() {
    let mut atlas = Atlas::new();
    let mut t = atlas.begin();
    let a = t.add_reality(Reality::new(RelationId::Parent, 1));
    let b = t.add_reality(Reality::new(RelationId::Before, 2));
    let x = t.reality(a).add_occurrence(7, &[]).unwrap();
    t.reality(b).add_occurrence(7, &[]).unwrap();
    atlas.commit(t, |_| Ok(())).unwrap();
    let before = atlas.clone();
    let mut t = atlas.begin();
    t.reality(a).add_occurrence(8, &[x]).unwrap();
    atlas.commit(t, |_| Ok(())).unwrap();
    assert!(Arc::ptr_eq(&before.realities[b], &atlas.realities[b]));
    assert_eq!(before.realities[a].structure.body.n(), 1);
    let mut t = atlas.begin();
    t.reality(a).add_occurrence(9, &[x]).unwrap();
    t.reality(b).add_occurrence(9, &[]).unwrap();
    assert!(atlas.commit(t, |_| Err("no")).is_err());
    assert_eq!(atlas.realities[a].structure.body.n(), 2);
    assert_eq!(atlas.realities[b].structure.body.n(), 1);
}

#[test]
fn c20_membership_lifecycle_and_relation_change() {
    let mut r = Reality::new(RelationId::Parent, 1);
    let a = r.add_occurrence(0, &[]).unwrap();
    let b = r.add_occurrence(1, &[a]).unwrap();
    assert!(r.link(b, a).is_err());
    assert_eq!(r.membership(2), Membership::Unknown);
    r.declare(2, Declared::NotMember).unwrap();
    assert!(r.add_occurrence(2, &[]).is_err());
    assert!(r.retire(a).is_err());
    r.retire(b).unwrap();
    assert!(r.place(b, origin()).is_err());
    assert_eq!(r.membership(1), Membership::Unknown);
    let revision = r.structure_revision;
    r.set_relation(RelationId::Before);
    assert!(r.structure_revision > revision);
}

#[test]
fn c21_incompatible_transitions_cannot_be_published() {
    let mut atlas = Atlas::new();
    let g = Isometry::random(3, 2, &mut Rng::new(9)).matrix(4);
    let h = Isometry::random(3, 2, &mut Rng::new(10)).matrix(4);
    let mut t = atlas.begin();
    t.set_transition(0, 1, g.clone());
    t.set_transition(1, 2, h.clone());
    t.set_transition(0, 2, g.mul(&h));
    atlas.commit(t, |_| Ok(())).unwrap();
    let mut t = atlas.begin();
    t.set_transition(0, 2, g.clone());
    assert_eq!(atlas.commit(t, |_| Ok(())), Err("transitions are not path independent"));
    assert_eq!(atlas.transitions.len(), 3);
}

#[test]
fn c22_insertion_delta_and_revision_polarity() {
    let mut rng = Rng::new(11);
    let mut g = gen::random_dag(50, 0.04, &mut rng);
    let before = g.closure();
    let (u, v) = (0..50u32)
        .flat_map(|u| (0..50u32).map(move |v| (u, v)))
        .find(|&(u, v)| u != v && !g.reaches(u, v) && !g.reaches(v, u))
        .unwrap();
    let (up, down) = (g.cone(u, false), g.cone(v, true));
    g.insert_edge(u, v).unwrap();
    let after = g.closure();
    for x in 0..50u32 {
        for y in 0..50u32 {
            let want = before.get(x as usize, y as usize) || (up.contains(&x) && down.contains(&y));
            assert_eq!(after.get(x as usize, y as usize), want);
        }
    }
    let mut guard = RevisionGuard::new(50);
    guard.changed(&g, u, true);
    let yes = Cached { x: u, y: v, reaches: true, revision: 0 };
    let no = Cached { x: u, y: v, reaches: false, revision: 0 };
    assert!(guard.sound(&yes) && !guard.sound(&no));
}

#[test]
fn c23_live_chain_index_survives_insertions_and_deletions() {
    let mut rng = Rng::new(12);
    let mut g = gen::chain_bundle(60, 5, 0.4, &mut rng);
    let cover = ancestor_cover(&g);
    let mut live = LiveChains::new(&g, cover);
    for step in 0..120 {
        if step % 2 == 0 {
            let (u, v) = (rng.below(60) as u32, rng.below(60) as u32);
            if u != v && g.insert_edge(u, v).is_ok() {
                live.inserted(&g, u, v);
            }
        } else if let Some(u) = (0..60).map(|_| rng.below(60)).find(|&u| !g.succ[u].is_empty()) {
            let v = g.succ[u][rng.below(g.succ[u].len())];
            g.delete_edge(u as u32, v);
            live.deleted(&g, u as u32, v);
        }
        assert!(live.cover.verify(&g.closure()));
        assert_eq!(all_pairs(&g, |x, y| live.th.reaches(&live.cover, x, y)), 0);
    }
}

#[test]
fn c24_union_of_orders_may_cycle_and_cross_context_composition_is_refused() {
    let a = Dag::from_edges(2, &[(0, 1)]).unwrap();
    let mut both = a.clone();
    assert_eq!(both.insert_edge(1, 0), Err(EdgeError::Cycle));
    let step = |a: usize, b: usize, context: u32| Assertion { rel: RelationId::Before, a, b, context, evidence: "e" };
    assert!(compose(&[step(0, 1, 1), step(1, 2, 2)]).is_err());
    assert!(compose(&[step(0, 1, 1), step(1, 2, 1)]).is_ok());
}
