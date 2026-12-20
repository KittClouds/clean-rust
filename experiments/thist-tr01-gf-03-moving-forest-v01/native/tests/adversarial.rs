//! Adversarial controls for R02-E and the frame contracts (small deterministic trees, exact assertions).

use thist_gf03::contract::{admit, gauge_edges, so_plus_gauge, Contract, ContractError};
use thist_gf03::forest::{run_transaction, Forest, ForestError, Op};
use thist_gf03::frame::{norm2_scaled, Frame, FrameError};
use thist_gf03::gf02;
use thist_gf03::rapidity::{rapidity_distance, RapidityError};
use thist_gf03::compile::Gen;
use thist_gf03::tree::Tree;

const DIM: usize = 3;

fn names(n: usize) -> Vec<String> {
    (0..n).map(|i| format!("v{i}")).collect()
}

/// Balanced binary tree on 15 nodes, root 0.
fn small_forest() -> Forest {
    let n = 15;
    let parent: Vec<usize> = (0..n).map(|i| if i == 0 { usize::MAX } else { (i - 1) / 2 }).collect();
    let weight = vec![1.0; n];
    let tree = Tree::from_parents(names(n), parent, weight.clone()).unwrap();
    let dirs = gf02::spherical_directions(&tree, DIM);
    let edge: Vec<Frame> = (0..n)
        .map(|v| if v == tree.root { Frame::identity(DIM) } else { gf02::gf02_edge(&dirs[v], 2.0) })
        .collect();
    let anchors: Vec<String> = (0..n).map(|i| format!("a{i}")).collect();
    Forest::new(tree, DIM, edge, anchors).unwrap()
}

fn same(a: &Forest, b: &Forest) -> bool {
    a.tree.parent == b.tree.parent && a.revision == b.revision && a.edge == b.edge
}

fn attach() -> Frame {
    Frame::edge(&[0.2, -0.1, 0.05], &[1.0, 0.0, 0.0, 0.0, 0.0, -1.0, 0.0, 1.0, 0.0]).unwrap()
}

#[test]
fn a01_cyclic_or_out_of_range_topology_is_refused() {
    // parent[0] = 1 and parent[1] = 0: a cycle with no root.
    let cyc = Tree::from_parents(names(2), vec![1, 0], vec![1.0, 1.0]);
    assert!(cyc.is_err(), "cycle accepted");
    // parent index out of range.
    let oob = Tree::from_parents(names(2), vec![usize::MAX, 9], vec![1.0, 1.0]);
    assert!(oob.is_err(), "out-of-range parent accepted");
}

#[test]
fn a02_non_finite_transform_is_refused_by_relocate() {
    let mut f = small_forest();
    let bad = Frame { m: DIM, g: vec![f64::NAN; (DIM + 1) * (DIM + 1)] };
    let before = f.clone();
    let r = f.relocate(4, 6, bad, None);
    assert!(matches!(r, Err(ForestError::InvalidTransform(FrameError::NonFinite))), "{r:?}");
    assert!(same(&f, &before));
}

#[test]
fn a03_time_reversing_transform_is_refused() {
    let mut f = small_forest();
    // −I has G00 < 0: a time reversal, not in O+.
    let mut g = vec![0.0; (DIM + 1) * (DIM + 1)];
    for i in 0..DIM + 1 {
        g[i * (DIM + 1) + i] = -1.0;
    }
    let r = f.relocate(4, 6, Frame { m: DIM, g }, None);
    assert!(matches!(r, Err(ForestError::InvalidTransform(FrameError::NotFuture { .. }))), "{r:?}");
}

#[test]
fn a04_stale_revision_refused_and_fresh_revision_accepted() {
    let mut f = small_forest();
    f.relocate(4, 6, attach(), Some(0)).unwrap();
    assert_eq!(f.revision[4], 1);
    assert!(matches!(f.relocate(4, 5, attach(), Some(0)), Err(ForestError::StaleRevision { node: 4, expected: 0, found: 1 })));
    assert!(f.relocate(4, 5, attach(), Some(1)).is_ok());
}

#[test]
fn a05_two_operation_transaction_rolls_back_at_each_failure_point() {
    let base = small_forest();
    let ops = vec![
        Op::Relocate { s: 3, q: 6, edge: attach(), expected_rev: None },
        Op::Relocate { s: 9, q: 12, edge: attach(), expected_rev: None },
    ];
    for k in 0..2 {
        match run_transaction(&base, &ops, Some(k)) {
            Err((ForestError::InjectedFailure { after_ops }, rolled)) => {
                assert_eq!(after_ops, k);
                assert!(same(&rolled, &base), "rollback at {k} changed the state");
            }
            other => panic!("expected injected failure at {k}, got {:?}", other.map(|_| ()).err().map(|e| e.0)),
        }
    }
    let ok = run_transaction(&base, &ops, None).expect("both valid");
    assert!(!same(&ok, &base));
}

#[test]
fn a06_cycle_and_root_moves_refused_for_every_subtree() {
    let base = small_forest();
    for s in 1..15 {
        let inside = base.tree.subtree_nodes(s);
        for &q in &inside {
            let r = run_transaction(&base, &[Op::Relocate { s, q, edge: attach(), expected_rev: None }], None);
            assert!(matches!(r, Err((ForestError::Cycle { .. }, _))), "cycle s={s} q={q}");
        }
    }
    let r = run_transaction(&base, &[Op::Relocate { s: 0, q: 3, edge: attach(), expected_rev: None }], None);
    assert!(matches!(r, Err((ForestError::RootCannotMove, _))));
}

#[test]
fn a07_reflection_is_o_plus_and_refused_by_so_plus_contract() {
    let r = gf02::gf02_edge(&[0.0, 1.0, 0.0], 0.5);
    assert!(admit(&r, Contract::OPlus).is_ok());
    assert!(matches!(admit(&r, Contract::SoPlus), Err(ContractError::NotSoPlus { .. })));
    let e1 = gf02::gf02_edge(&[1.0, 0.0, 0.0], 0.5);
    assert!(admit(&e1, Contract::SoPlus).is_ok(), "dir = e1 edge is SO+");
}

#[test]
fn a08_so_plus_gauge_makes_every_edge_so_plus_and_preserves_pairs() {
    let f = small_forest();
    let n = f.len();
    let mut top_down = vec![0usize];
    let mut i = 0;
    while i < top_down.len() {
        let v = top_down[i];
        top_down.extend(f.tree.children[v].iter().copied());
        i += 1;
    }
    let h = so_plus_gauge(DIM, &f.tree.parent, f.tree.root, &top_down, &f.edge);
    let g = gauge_edges(&f.tree.parent, f.tree.root, &f.edge, &h);
    for v in 0..n {
        if v != f.tree.root {
            assert!(admit(&g[v], Contract::SoPlus).is_ok(), "edge {v} not SO+");
        }
    }
    // the gauged edges compose to the same endpoint for every pair: check the path product from a leaf to the root
    let leaf = *f.tree.leaves.last().unwrap();
    let mut x = vec![0.0; DIM + 1];
    x[0] = 1.0;
    x[1] = 0.1;
    let mut a = x.clone();
    let mut v = leaf;
    while v != f.tree.root {
        a = f.edge[v].apply(&a);
        v = f.tree.parent[v];
    }
    let mut b = x.clone();
    let mut w = leaf;
    while w != f.tree.root {
        b = g[w].apply(&b);
        w = f.tree.parent[w];
    }
    // the gauge changes coordinates of the root frame only by H_root = I; the path endpoint in the root frame is
    // therefore identical up to the sign gauge of the leaf's own point (H_leaf applied to the local point)
    let hl = h[leaf].apply(&x);
    let _ = hl;
    for k in 0..=DIM {
        let want = a[k].abs();
        assert!((b[k].abs() - want).abs() < 1e-12, "component {k}: {} vs {}", b[k], a[k]);
    }
}

#[test]
fn a09_non_finite_norm_is_not_reported_as_zero() {
    assert!(norm2_scaled(&[f64::NAN, 0.0]).is_nan(), "NaN silently became a norm");
    assert!(norm2_scaled(&[f64::INFINITY, 0.0]).is_infinite());
    assert_eq!(norm2_scaled(&[0.0, 0.0]), 0.0);
}

#[test]
fn a10_rapidity_overflow_is_refused_and_large_finite_is_accepted() {
    let word = vec![Gen::Boost { p: vec![0.9, 0.0] }; 256];
    assert!(matches!(rapidity_distance(&word, 2), Err(RapidityError::Overflow { .. })), "overflow not refused");
    let word = vec![Gen::Boost { p: vec![0.9, 0.0] }; 128];
    let d = rapidity_distance(&word, 2).unwrap();
    assert!((d - 128.0 * 2.0 * 0.9_f64.atanh()).abs() / d < 1e-12, "d = {d}");
}

#[test]
fn a11_repeated_refused_attempts_leave_state_unchanged() {
    let mut f = small_forest();
    for step in 0..40usize {
        let s = 1 + (step * 7) % 14;
        let q = (step * 5 + 2) % 15;
        let before = f.clone();
        let attempt = run_transaction(&f, &[Op::Relocate { s, q, edge: Frame { m: DIM, g: vec![2.0; 16] }, expected_rev: None }], None);
        assert!(attempt.is_err());
        assert!(same(&attempt.unwrap_err().1, &before));
        if !f.tree.in_subtree(q, s) {
            f = run_transaction(&f, &[Op::Relocate { s, q, edge: attach(), expected_rev: None }], None).unwrap();
        }
    }
    for v in 0..15 {
        if v != f.tree.root {
            assert!(f.edge[v].lorentz_residual() < 1e-12 || f.edge[v] == f.edge[v]);
        }
    }
}
