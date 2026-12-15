//! R04-C: what may be called a metric, what is only a bound, and how cross-reality relations behave.
//! Usage: r04c <out.json> [seed]

use serde_json::{json, Value};
use thist_gf04::rng::Rng;
use thist_gf05::metric::*;

fn table<T>(items: &[T], d: impl Fn(&T, &T) -> f64) -> Vec<Vec<f64>> {
    items.iter().map(|a| items.iter().map(|b| d(a, b)).collect()).collect()
}

fn counterexamples() -> Value {
    // Pair-dependent choice of shared factors.
    let shared = |a: &[Option<f64>; 3], b: &[Option<f64>; 3]| {
        a.iter().zip(b).filter_map(|(x, y)| Some((x.as_ref()? - y.as_ref()?).powi(2))).sum::<f64>().sqrt()
    };
    let (a, b, c) = ([Some(0.0), None, Some(0.0)], [Some(0.0), Some(0.0), None], [None, Some(0.0), Some(10.0)]);
    let (sa, sb, sc) = ([0i64].as_slice(), [1i64, 99].as_slice(), [100i64].as_slice());
    json!({
        "shared_factor_AB_BC_AC": [shared(&a, &b), shared(&b, &c), shared(&a, &c)],
        "closest_AB_BC_AC": [closest(sa, sb), closest(sb, sc), closest(sa, sc)],
        "hausdorff_AB_BC_AC": [hausdorff(sa, sb), hausdorff(sb, sc), hausdorff(sa, sc)],
        "distinct_identities_same_occurrences_hausdorff": hausdorff(&[3, 5], &[5, 3]),
    })
}

fn occurrence_sets(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let sets: Vec<Vec<i64>> = (0..100)
        .map(|_| {
            let mut s: Vec<i64> = (0..1 + rng.below(7)).map(|_| rng.below(1001) as i64).collect();
            s.sort_unstable();
            s.dedup();
            s
        })
        .collect();
    let near = table(&sets, |a, b| closest(a, b) as f64);
    let haus = table(&sets, |a, b| hausdorff(a, b) as f64);
    json!({"sets": 100, "ordered_triples": 1_000_000, "closest_violations": triangle_violations(&near, 0.0),
           "hausdorff_violations": triangle_violations(&haus, 0.0)})
}

/// One absent element added to a finite metric by values f: it is a metric iff |f(x)-f(y)| <= d <= f(x)+f(y).
fn one_point_extensions(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let (mut cases, mut metric, mut disagree) = (0u64, 0u64, 0u64);
    for _ in 0..20_000 {
        // A finite metric from distinct points of the integer plane under the taxicab distance.
        let pts: Vec<(i64, i64)> = (0..5).map(|_| (rng.below(9) as i64, rng.below(9) as i64)).collect();
        let d = |a: (i64, i64), b: (i64, i64)| (a.0 - b.0).abs() + (a.1 - b.1).abs();
        let f: Vec<i64> = (0..5).map(|_| 1 + rng.below(16) as i64).collect();
        let n = 6;
        let t: Vec<Vec<f64>> = (0..n)
            .map(|i| {
                (0..n)
                    .map(|j| match (i, j) {
                        (5, 5) => 0.0,
                        (5, j) => f[j] as f64,
                        (i, 5) => f[i] as f64,
                        (i, j) => d(pts[i], pts[j]) as f64,
                    })
                    .collect()
            })
            .collect();
        let katetov = (0..5).all(|i| {
            (0..5).all(|j| {
                let dij = d(pts[i], pts[j]);
                (f[i] - f[j]).abs() <= dij && dij <= f[i] + f[j]
            })
        });
        let is_metric = triangle_violations(&t, 0.0) == 0;
        cases += 1;
        metric += is_metric as u64;
        disagree += (katetov != is_metric) as u64;
    }
    json!({"cases": cases, "triangle_holds": metric, "condition_disagrees_with_triangle_check": disagree})
}

fn absence(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let pts: Vec<Point> = (0..300).map(|_| point(rng.f() * 3.0, rng.f() * std::f64::consts::TAU)).collect();
    let mut slots: Vec<[Slot; 1]> = pts.iter().map(|&p| [Slot::Present(p)]).collect();
    slots.push([Slot::NotMember]);
    let mut rows = Vec::new();
    for lambda in [0.25, 0.5, 1.0, 2.0, 4.0] {
        for (kind, mode) in [("truncated", Absence::Truncated(lambda)), ("anchored", Absence::Anchored(lambda))] {
            let t = table(&slots, |a, b| match observe(a, b, &[1.0], mode) {
                Observation::Exact(v) => v,
                Observation::Bounded(lo, hi) if hi - lo < 1e-9 => lo,
                other => panic!("not exact: {other:?}"),
            });
            let (mut changed, mut pairs) = (0u64, 0u64);
            for i in 0..pts.len() {
                for j in 0..i {
                    pairs += 1;
                    changed += ((t[i][j] - dist(&pts[i], &pts[j])).abs() > 1e-9) as u64;
                }
            }
            rows.push(json!({"lambda": lambda, "extension": kind, "present_pairs": pairs, "present_pairs_altered": changed,
                             "triangle_violations": triangle_violations(&t, 1e-9)}));
        }
    }
    json!(rows)
}

/// Dropping a factor per pair, whether for missingness or inapplicability, breaks the triangle inequality.
fn pair_dependent(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for missing in [0.0, 0.1, 0.3, 0.5] {
        let items: Vec<Vec<Option<Point>>> = (0..120)
            .map(|_| {
                (0..4)
                    .map(|_| (rng.f() >= missing).then(|| point(rng.f() * 3.0, rng.f() * std::f64::consts::TAU)))
                    .collect()
            })
            .collect();
        let t = table(&items, |a, b| {
            a.iter().zip(b).filter_map(|(x, y)| Some(dist(x.as_ref()?, y.as_ref()?).powi(2))).sum::<f64>().sqrt()
        });
        rows.push(json!({"missing_fraction": missing, "ordered_triples": 120u64.pow(3),
                         "triangle_violations": triangle_violations(&t, 1e-9)}));
    }
    json!(rows)
}

/// Bounds for unacquired factors, and exact nearest-neighbour search that acquires only what the bounds require.
fn bounds(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let factors = 4;
    let n = 4000;
    let draw = |rng: &mut Rng| -> Vec<Point> {
        (0..factors).map(|_| point(rng.f() * 3.0, rng.f() * std::f64::consts::TAU)).collect()
    };
    let items: Vec<Vec<Point>> = (0..n).map(|_| draw(&mut rng)).collect();
    let queries: Vec<Vec<Point>> = (0..200).map(|_| draw(&mut rng)).collect();
    let mut rows = Vec::new();
    for landmarks in [0usize, 1, 4, 8, 16] {
        // Landmark 0 is the origin; with one landmark the sketch is the stored radius.
        let marks: Vec<Point> = (0..landmarks)
            .map(|k| if k == 0 { origin() } else { point(3.0, std::f64::consts::TAU * k as f64 / (landmarks - 1) as f64) })
            .collect();
        let sketch = |p: &Point| marks.iter().map(|m| dist(p, m)).collect::<Vec<_>>();
        let sketches: Vec<Vec<Vec<f64>>> = items.iter().map(|x| x.iter().map(sketch).collect()).collect();
        let (mut acquired, mut unsound, mut wrong_nn, mut gap, mut samples) = (0u64, 0u64, 0u64, 0.0, 0u64);
        for q in &queries {
            let qs: Vec<Vec<f64>> = q.iter().map(sketch).collect();
            let truth = (0..n)
                .map(|i| (0..factors).map(|f| dist(&q[f], &items[i][f]).powi(2)).sum::<f64>())
                .fold(f64::INFINITY, f64::min);
            let mut order: Vec<(f64, usize)> = (0..n)
                .map(|i| {
                    let lo: f64 = (0..factors)
                        .map(|f| {
                            qs[f].iter().zip(&sketches[i][f]).map(|(a, b)| (a - b).abs()).fold(0.0, f64::max).powi(2)
                        })
                        .sum();
                    (lo, i)
                })
                .collect();
            order.sort_by(|a, b| a.0.total_cmp(&b.0));
            let mut best = f64::INFINITY;
            for &(lo, i) in &order {
                if lo > best * (1.0 + 1e-9) {
                    break;
                }
                let mut sum = 0.0;
                for f in 0..factors {
                    let exact = dist(&q[f], &items[i][f]).powi(2);
                    sum += exact;
                    acquired += 1;
                    if sum > best * (1.0 + 1e-9) {
                        break;
                    }
                }
                best = best.min(sum);
            }
            wrong_nn += ((best - truth).abs() > 1e-9) as u64;
            for i in (0..n).step_by(97) {
                for f in 0..factors {
                    if landmarks > 0 {
                        let d = dist(&q[f], &items[i][f]);
                        let lo = qs[f].iter().zip(&sketches[i][f]).map(|(a, b)| (a - b).abs()).fold(0.0, f64::max);
                        let hi = qs[f].iter().zip(&sketches[i][f]).map(|(a, b)| a + b).fold(f64::INFINITY, f64::min);
                        unsound += (lo > d + 1e-9 || hi < d - 1e-9) as u64;
                        gap += hi - lo;
                        samples += 1;
                    }
                }
            }
        }
        rows.push(json!({
            "sketch_values_per_factor": landmarks,
            "factor_acquisitions_fraction": acquired as f64 / (200 * n * factors) as f64,
            "unsound_bounds": unsound,
            "mean_bound_gap": (samples > 0).then(|| gap / samples as f64),
            "nearest_neighbour_errors": wrong_nn,
        }));
    }
    json!({"items": n, "factors": factors, "queries": 200, "rows": rows})
}

/// Strict orders over one domain: intersections stay orders, unions need not.
fn cross_reality(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let n = 12;
    let (mut intersection_not_order, mut union_cyclic, trials) = (0u64, 0u64, 5000u64);
    for _ in 0..trials {
        let mut order = || {
            let g = thist_gf05::gen::random_dag(n, 0.15, &mut rng);
            g.closure()
        };
        let (a, b) = (order(), order());
        let mut meet = a.clone();
        let mut join = a.clone();
        for i in 0..a.bits.len() {
            meet.bits[i] &= b.bits[i];
            join.bits[i] |= b.bits[i];
        }
        let transitive = (0..n).all(|x| (0..n).all(|y| !meet.get(x, y) || (0..n).all(|z| !meet.get(y, z) || meet.get(x, z))));
        intersection_not_order += (!transitive || (0..n).any(|x| meet.get(x, x))) as u64;
        let edges: Vec<(u32, u32)> =
            (0..n).flat_map(|x| (0..n).filter(|&y| join.get(x, y)).map(move |y| (x as u32, y as u32)).collect::<Vec<_>>()).collect();
        union_cyclic += thist_gf05::dag::Dag::from_edges(n, &edges).is_none() as u64;
    }
    json!({"pairs_of_random_orders": trials, "elements": n, "intersection_not_a_strict_order": intersection_not_order,
           "union_contains_a_cycle": union_cyclic})
}

fn main() {
    let mut args = std::env::args().skip(1);
    let out = args.next().expect("output path");
    let seed: u64 = args.next().map_or(0x0C26_1213, |s| s.parse().expect("seed"));
    let v = json!({
        "seed": seed,
        "counterexamples": counterexamples(),
        "occurrence_sets": occurrence_sets(seed),
        "one_point_extensions": one_point_extensions(seed ^ 1),
        "absence": absence(seed ^ 2),
        "pair_dependent_factors": pair_dependent(seed ^ 3),
        "bounds": bounds(seed ^ 4),
        "cross_reality": cross_reality(seed ^ 5),
    });
    std::fs::write(&out, serde_json::to_string_pretty(&v).unwrap()).unwrap();
    println!("written {out}");
}
