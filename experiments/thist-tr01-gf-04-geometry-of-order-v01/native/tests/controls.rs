//! The 22 required controls (owner GO section 27). Test names carry the control number.

use num_rational::BigRational;
use num_traits::One;
use thist_gf04::cone::*;
use thist_gf04::invalidate::{check, pairwise_rule_stale, Dependency, Stamp, Verdict};
use thist_gf04::io;
use thist_gf04::legacy;
use thist_gf04::metrics::evaluate;
use thist_gf04::oracle::{Dag, Forest, GraphError, NONE};
use thist_gf04::place::*;
use thist_gf04::region::{self, Iso, TransportableOrderRegion, V3};
use thist_gf04::relation::*;
use thist_gf04::repair::{LaminarBody, RepairError};
use thist_gf04::rng::Rng;

type Q = BigRational;
const K04: K = (2, 5);

fn p(x: (i64, i64), y: (i64, i64)) -> Vec<Q> {
    vec![qr(x.0, x.1), qr(y.0, y.1)]
}
fn zero() -> Vec<Q> {
    p((0, 1), (0, 1))
}
fn hyp(v: &[Q]) -> V3 {
    let r2 = &v[0] * &v[0] + &v[1] * &v[1];
    let d = Q::one() - &r2;
    [(Q::one() + &r2) / &d, qr(2, 1) * &v[0] / &d, qr(2, 1) * &v[1] / &d]
}
fn act(f: &Iso, v: &[Q]) -> Vec<Q> {
    let x = f.apply(&hyp(v));
    let d = Q::one() + &x[0];
    vec![&x[1] / &d, &x[2] / &d]
}
/// Random rational Poincaré points.
fn points(n: usize, seed: u64) -> Vec<Vec<Q>> {
    let mut rng = Rng::new(seed);
    (0..n)
        .map(|_| {
            let (r, t) = (0.05 + 0.9 * rng.f(), rng.f() * std::f64::consts::TAU);
            p(((r * t.cos() * 4096.0) as i64, 4096), ((r * t.sin() * 4096.0) as i64, 4096))
        })
        .collect()
}
fn float(v: &[Q]) -> Vec<f64> {
    use num_traits::ToPrimitive;
    v.iter().map(|q| q.to_f64().unwrap()).collect()
}
fn lift(v: &[f64]) -> Vec<f64> {
    let r2: f64 = v.iter().map(|a| a * a).sum();
    let mut h = vec![(1.0 + r2) / (1.0 - r2)];
    h.extend(v.iter().map(|a| 2.0 * a / (1.0 - r2)));
    h
}
fn tree() -> Forest {
    io::forest(io::kary(3, 4))
}
fn cone_caps(f: &Forest) -> Vec<Option<Cap>> {
    let c = cone_arc(f, K04, 0.05, 0.95, true);
    (0..f.len()).map(|v| if f.is_root(v) { None } else { Some(c[v].clone()) }).collect()
}

#[test]
fn c01_exact_oracle_agreement() {
    for parent in [io::kary(3, 4), io::chain(64), io::random_tree(300, 3, 5), io::caterpillar(60)] {
        let f = io::forest(parent);
        for a in 0..f.len() {
            for b in 0..f.len() {
                assert_eq!(f.is_ancestor(a, b), f.is_ancestor_walk(a, b));
            }
        }
    }
}

#[test]
fn c02_algebraic_and_angular_observers_agree_away_from_the_boundary() {
    let pts = points(60, 2);
    let o = vec![1.0, 0.0, 0.0];
    let h: Vec<Vec<f64>> = pts.iter().map(|v| lift(&float(v))).collect();
    let (mut compared, mut accepted) = (0, 0);
    for i in 0..pts.len() {
        for j in 0..pts.len() {
            if i == j {
                continue;
            }
            let exact = c6_exact(&zero(), &pts[i], &pts[j], (1, 10));
            if exact == Obs::Boundary {
                continue;
            }
            let a = c1_angle(&o, &h[i], &h[j], (1, 10));
            let b = c2_algebraic(&o, &h[i], &h[j], (1, 10), 0.0);
            let c = c3_apex(&o, &h[i], &h[j], (1, 10));
            compared += 1;
            accepted += exact.accepts() as u32;
            assert_eq!(a.accepts(), exact.accepts());
            assert_eq!(b.accepts(), exact.accepts());
            assert_eq!(c.accepts(), exact.accepts());
        }
    }
    assert!(compared > 1000 && accepted > 20, "{compared} {accepted}");
}

#[test]
fn c03_sign_is_tested_before_squaring() {
    // Y on the far side of the origin from X: the squared inequality holds but M < 0.
    let (x, y) = (p((3, 5), (0, 1)), p((-9, 10), (0, 1)));
    let (a, b, c) = (cosh_q(&zero(), &x).unwrap(), cosh_q(&x, &y).unwrap(), cosh_q(&zero(), &y).unwrap());
    let m = &c - &a * &b;
    let four_k2 = qr(16, 25);
    assert!(m < qr(0, 1));
    assert!(&m * &m >= (&a * &a - Q::one() - four_k2) * (&b * &b - Q::one()));
    assert_eq!(c6_exact(&zero(), &x, &y, K04), Obs::Outside);
}

#[test]
fn c04_exact_boundary() {
    // K = 3/8 gives t0 = 3/5. From the tangent point of the boundary line x·(3/5) = ... the next point stays on it.
    let k: K = (3, 8);
    // Tangent line to the circle |v| = 3/5 at (9/25, 12/25) has direction (-4/5, 3/5); it is a geodesic in Klein.
    let at = |s: Q| vec![qr(9, 25) + qr(4, 5) * &s, qr(12, 25) - qr(3, 5) * &s];
    let (x, y) = (at(qr(1, 10)), at(qr(2, 5)));
    assert_eq!(klein_exact(&x, &y, k), Obs::Boundary);
    assert_eq!(klein_exact(&y, &x, k), Obs::Outside);
    let nudge = |v: &[Q], e: Q| vec![&v[0] + &e * qr(3, 5), &v[1] + &e * qr(4, 5)];
    assert_eq!(klein_exact(&x, &nudge(&y, qr(1, 1_000_000_000_000)), k), Obs::Inside);
    assert_eq!(klein_exact(&x, &nudge(&y, qr(-1, 1_000_000_000_000)), k), Obs::Outside);
}

#[test]
fn c05_inner_domain_refusal() {
    let (inner, outer) = (p((1, 100), (0, 1)), p((1, 2), (0, 1)));
    assert_eq!(c6_exact(&zero(), &inner, &outer, K04), Obs::Inapplicable(Why::ApexInner));
    assert_eq!(c6_exact(&zero(), &outer, &inner, K04), Obs::Inapplicable(Why::TargetInner));
    assert!(Cap::of(&lift(&float(&inner)), K04).is_none());
}

#[test]
fn c06_coincident_points_are_not_ancestors() {
    let x = p((3, 4), (0, 1));
    assert_eq!(c6_exact(&zero(), &x, &x.clone(), K04), Obs::Inapplicable(Why::Coincident));
    let h = lift(&float(&x));
    assert!(!c2_algebraic(&[1.0, 0.0, 0.0], &h, &h, K04, 0.0).accepts());
}

#[test]
fn c07_strict_asymmetry() {
    let pts = points(80, 7);
    for i in 0..pts.len() {
        for j in 0..pts.len() {
            if i != j && pts[i] != pts[j] && c6_exact(&zero(), &pts[i], &pts[j], (1, 10)) == Obs::Inside {
                assert!(!c6_exact(&zero(), &pts[j], &pts[i], (1, 10)).accepts());
            }
        }
    }
}

#[test]
fn c08_closure_audit_and_its_negative_control() {
    let f = tree();
    let caps = cone_caps(&f);
    let good = evaluate(&f, |x, y| cap_obs(&caps, x, y));
    assert!(good.closure_audited && good.two_step_opportunities > 0 && good.transitivity_violations == 0);
    let pl = semantic_radial(&f, 8, 0.35, 0.35, 17);
    let bad = evaluate(&f, |x, y| {
        if legacy::evaluate(&legacy::DOCUMENT_CONTAINMENT, &pl[x], &pl[y]).placement {
            Obs::Inside
        } else {
            Obs::Outside
        }
    });
    assert!(bad.transitivity_violations > 0, "the audit must be able to fail");
}

#[test]
fn c09_positive_coverage_is_nonvacuous() {
    let f = tree();
    let caps = cone_caps(&f);
    let r = evaluate(&f, |x, y| cap_obs(&caps, x, y));
    assert!(r.true_ancestor > 0 && r.tp == r.true_ancestor && r.deep_tp > 0);
    // Root pairs are reported apart and never counted as predictions.
    assert_eq!(r.root_policy_pairs as usize, f.len() - 1);
}

#[test]
fn c10_sibling_and_unrelated_negatives() {
    let f = tree();
    let caps = cone_caps(&f);
    let r = evaluate(&f, |x, y| cap_obs(&caps, x, y));
    assert_eq!((r.fp, r.fp_sibling, r.fp_cousin, r.fp_unrelated, r.fp_reverse), (0, 0, 0, 0, 0));
}

#[test]
fn c11_laminar_interval_and_halfspace_parity() {
    let f = tree();
    let iv = laminar(&f, 1);
    let n: Vec<V3> = iv.iter().map(|&(l, r)| region::normal_of_interval(&qr(l, 1), &qr(r, 1))).collect();
    let pt: Vec<V3> = iv.iter().map(|&(l, r)| region::point(&qr(l + r, 2), &qr(r - l, 2))).collect();
    for a in 0..f.len() {
        for b in 0..f.len() {
            if a != b {
                let by_iv = iv[a].0 < iv[b].0 && iv[b].1 < iv[a].1;
                assert_eq!(by_iv, f.is_ancestor(a, b));
                assert_eq!(region::contains(&n[a], &n[b]), by_iv);
                assert_eq!(region::member(&n[a], &pt[b]), anchor_in(iv[a], iv[b]));
            }
        }
    }
}

#[test]
fn c12_gauge_invariance_under_a_frame_rotation() {
    let z = || qr(0, 1);
    let rot = Iso([[qr(1, 1), z(), z()], [z(), qr(3, 5), qr(-4, 5)], [z(), qr(4, 5), qr(3, 5)]]);
    let pts = points(30, 12);
    let turned: Vec<Vec<Q>> = pts.iter().map(|v| act(&rot, v)).collect();
    for i in 0..pts.len() {
        for j in 0..pts.len() {
            assert_eq!(c6_exact(&zero(), &pts[i], &pts[j], (1, 10)), c6_exact(&zero(), &turned[i], &turned[j], (1, 10)));
        }
    }
}

#[test]
fn c13_fixed_origin_counterexample() {
    let k: K = (1, 10);
    let (x, y) = (p((1, 3), (0, 1)), p((2, 3), (0, 1)));
    let f = Iso::boost(1, &qr(-4, 5));
    let (x2, y2) = (act(&f, &x), act(&f, &y));
    assert_eq!((x2[0].clone(), y2[0].clone()), (qr(-7, 11), qr(-2, 7)));
    assert_eq!(cosh_q(&x, &y), Some(qr(29, 20)));
    assert_eq!(cosh_q(&x2, &y2), Some(qr(29, 20)));
    assert!(c6_exact(&zero(), &x, &y, k).accepts() && !c6_exact(&zero(), &y, &x, k).accepts());
    assert!(!c6_exact(&zero(), &x2, &y2, k).accepts() && c6_exact(&zero(), &y2, &x2, k).accepts());
}

#[test]
fn c14_co_moving_origin_invariance() {
    let pts = points(30, 14);
    let f = Iso::boost(2, &qr(2, 7));
    let o2 = act(&f, &zero());
    let moved: Vec<Vec<Q>> = pts.iter().map(|v| act(&f, v)).collect();
    for i in 0..pts.len() {
        for j in 0..pts.len() {
            assert_eq!(c6_exact(&zero(), &pts[i], &pts[j], (1, 10)), c6_exact(&o2, &moved[i], &moved[j], (1, 10)));
        }
    }
}

#[test]
fn c15_transported_region_membership_invariance() {
    let f = tree();
    let iv = laminar(&f, 1);
    let g = Iso::boost(1, &qr(2, 9));
    let mut regions: Vec<TransportableOrderRegion> = (0..f.len())
        .map(|v| TransportableOrderRegion { node: v, normal: region::normal_of_interval(&qr(iv[v].0, 1), &qr(iv[v].1, 1)), generation: 0 })
        .collect();
    let anchors: Vec<V3> = iv.iter().map(|&(l, r)| region::point(&qr(l + r, 2), &qr(r - l, 2))).collect();
    let before: Vec<bool> = (0..f.len()).flat_map(|a| (0..f.len()).map(move |b| (a, b))).map(|(a, b)| region::member(&regions[a].normal, &anchors[b])).collect();
    regions.iter_mut().for_each(|r| r.transport(&g));
    let moved: Vec<V3> = anchors.iter().map(|a| g.apply(a)).collect();
    let after: Vec<bool> = (0..f.len()).flat_map(|a| (0..f.len()).map(move |b| (a, b))).map(|(a, b)| region::member(&regions[a].normal, &moved[b])).collect();
    assert_eq!(before, after);
    assert!(before.iter().any(|&v| v) && regions.iter().all(|r| r.generation == 1));
}

#[test]
fn c16_order_specific_invalidation() {
    let z = Stamp { motion: 0, revision: 0 };
    let m = Stamp { motion: 5, revision: 0 };
    let base = Dependency { origin: z, apex: z, target: z, k_revision: 1, contract_revision: 1 };
    let both = Dependency { apex: m, target: m, ..base };
    // Endpoints move together and the origin stays: distance caches survive, order observations do not.
    assert!(!pairwise_rule_stale(&base, &both));
    assert!(matches!(check(&base, &both), Verdict::Stale(_)));
    assert_eq!(check(&base, &Dependency { origin: m, ..both }), Verdict::Valid);
    assert!(matches!(check(&base, &Dependency { k_revision: 2, ..base }), Verdict::Stale(_)));
    assert!(matches!(check(&base, &Dependency { apex: Stamp { motion: 0, revision: 1 }, ..base }), Verdict::Stale(_)));
}

#[test]
fn c17_transaction_rollback() {
    let f = tree();
    let mut body = LaminarBody::new(&f, &laminar(&f, 1));
    let (parent, iv, generation) = (body.parent.clone(), body.iv.clone(), body.generation);
    let (s, t) = (f.children[0][0], f.children[0][1]);
    body.reparent(s, t).unwrap();
    assert_eq!(body.observe(0, s), Err(RepairError::PendingRepair));
    assert_eq!(body.reparent(t, 0), Err(RepairError::PendingRepair));
    assert_eq!(body.repair(Some(3)), Err(RepairError::InjectedFailure));
    assert!(body.parent == parent && body.iv == iv && body.generation > generation);
    assert_eq!(body.reparent(s, f.children[s][0]), Err(RepairError::CycleRefused));
    assert_eq!(body.reparent(0, s), Err(RepairError::RootRefused));
    // And a committed move agrees with the graph everywhere.
    body.reparent(s, t).unwrap();
    body.repair(None).unwrap();
    let g = io::forest(body.parent.clone());
    for a in 0..g.len() {
        for b in 0..g.len() {
            if a != b {
                assert_eq!(body.observe(a, b).unwrap(), g.is_ancestor(a, b));
            }
        }
    }
}

#[test]
fn c18_typed_inverse_consistency() {
    for r in ALL {
        if let Some(i) = contract(r).inverse {
            assert_eq!(contract(i).inverse, Some(r));
        }
    }
    let mut s = Store::default();
    s.assert(1, RelationId::Parent, 2);
    assert_eq!(s.authority(2, RelationId::Child, 1), Authority::AdmittedPositive);
    assert_eq!(s.authority(2, RelationId::Parent, 1), Authority::Unknown);
}

#[test]
fn c19_unsupported_composition_refusal() {
    use RelationId::*;
    let a = |a, rel, b, context| Assertion { a, rel, b, context, evidence: "e" };
    assert_eq!(compose(&[a(0, Supports, 1, 1), a(1, Supports, 2, 1)]), Err(Obstruction::NoCompositionRule(Supports, Supports)));
    assert_eq!(compose(&[a(0, Before, 1, 1), a(1, Before, 2, 2)]), Err(Obstruction::ContextMismatch(1, 2)));
    assert_eq!(compose(&[a(0, Parent, 1, 1), a(3, Parent, 2, 1)]), Err(Obstruction::Disconnected));
    assert_eq!(compose(&[a(0, Parent, 1, 1), a(1, Parent, 2, 1)]).unwrap().rel, Ancestor);
}

#[test]
fn c20_open_world_unknown() {
    let mut s = Store::default();
    s.assert(0, RelationId::Ancestor, 1);
    assert_eq!(s.authority(1, RelationId::Ancestor, 9), Authority::Unknown);
    s.closed.insert(RelationId::Ancestor, [1, 9].into_iter().collect());
    assert_eq!(s.authority(1, RelationId::Ancestor, 9), Authority::AdmittedNegative);
    s.domain.insert(RelationId::Before, [1].into_iter().collect());
    assert_eq!(s.authority(1, RelationId::Before, 9), Authority::DomainIncompatible);
}

#[test]
fn c21_semantic_anchor_bytes_are_conserved() {
    let f = tree();
    let pl = semantic_radial(&f, 8, 0.35, 0.35, 17);
    let bytes = |v: &[(Vec<f32>, f32)]| v.iter().flat_map(|(d, r)| d.iter().chain(std::iter::once(r)).flat_map(|x| x.to_le_bytes())).collect::<Vec<u8>>();
    let before = bytes(&pl);
    for x in 0..f.len() {
        for y in 0..f.len() {
            legacy::evaluate(&legacy::TYPE_HIERARCHY, &pl[x], &pl[y]);
        }
    }
    let _ = (cone_arc(&f, K04, 0.05, 0.95, true), laminar(&f, 1), distance_first(&f, 8, 2.0));
    assert_eq!(before, bytes(&pl));
    assert_eq!(before, bytes(&semantic_radial(&f, 8, 0.35, 0.35, 17)));
}

#[test]
fn c22_malformed_and_incompatible_inputs_are_refused() {
    assert_eq!(Forest::new(vec![1, 0]).unwrap_err(), GraphError::Cycle);
    assert_eq!(Forest::new(vec![NONE, 7]).unwrap_err(), GraphError::ParentOutOfRange { node: 1, parent: 7 });
    assert!(Dag::new(vec![vec![1], vec![0]]).is_err());
    let o = [1.0, 0.0, 0.0];
    assert_eq!(c2_algebraic(&o, &[1.0, 0.0], &o, K04, 0.0), Obs::Inapplicable(Why::Dimension));
    assert_eq!(c2_algebraic(&o, &[f64::NAN, 0.0, 0.0], &o, K04, 0.0), Obs::Inapplicable(Why::NonFinite));
    let outside = p((3, 2), (0, 1));
    assert_eq!(c6_exact(&zero(), &outside, &p((1, 2), (0, 1)), K04), Obs::Inapplicable(Why::NonFinite));
}
