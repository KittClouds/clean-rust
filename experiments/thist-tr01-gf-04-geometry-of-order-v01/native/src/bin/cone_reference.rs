//! R03-B: the algebraic cone against exact, interval and independent references, plus adversarial fixtures.
//! usage: cone_reference <out_dir>

use std::collections::BTreeMap;
use std::io::Write;
use std::time::Instant;

use num_traits::{One, Signed, ToPrimitive};
use serde_json::{json, Value};
use thist_gf03::frame::from_poincare;
use thist_gf04::cone::*;
use thist_gf04::rng::Rng;

type Q = num_rational::BigRational;

fn name(o: Obs) -> String {
    match o {
        Obs::Inside => "inside".into(),
        Obs::Outside => "outside".into(),
        Obs::Boundary => "boundary".into(),
        Obs::Unresolved => "unresolved".into(),
        Obs::Inapplicable(w) => format!("inapplicable:{w:?}"),
    }
}

/// Grid point inside the disk (coordinates are exact multiples of 1/10000).
fn grid_point(rng: &mut Rng, rmax: f64) -> Vec<f64> {
    let r = rng.f() * rmax;
    let a = rng.f() * std::f64::consts::TAU;
    vec![(r * a.cos() * 10000.0).round() / 10000.0, (r * a.sin() * 10000.0).round() / 10000.0]
}

fn agree(a: Obs, truth: Obs) -> bool {
    match (a, truth) {
        (Obs::Inapplicable(_), Obs::Inapplicable(_)) => true,
        _ => a.accepts() == truth.accepts() && !matches!(a, Obs::Inapplicable(_) | Obs::Unresolved),
    }
}

fn cap_of_poincare(p: &[f64], k: K) -> Option<Cap> {
    Cap::of(&from_poincare(p), k)
}

fn observers(px: &[f64], py: &[f64], k: K) -> Vec<(&'static str, Obs)> {
    let o = vec![0.0, 0.0];
    let (hx, hy, ho) = (from_poincare(px), from_poincare(py), origin(2));
    let cap = match (cap_of_poincare(px, k), cap_of_poincare(py, k)) {
        (Some(a), Some(b)) => {
            if px == py {
                Obs::Inapplicable(Why::Coincident)
            } else if cap_contains(&a, &b) {
                Obs::Inside
            } else {
                Obs::Outside
            }
        }
        (None, _) => Obs::Inapplicable(Why::ApexInner),
        _ => Obs::Inapplicable(Why::TargetInner),
    };
    vec![
        ("C1_angle", c1_angle(&ho, &hx, &hy, k)),
        ("C2_algebraic", c2_algebraic(&ho, &hx, &hy, k, 0.0)),
        ("C3_apex", c3_apex(&ho, &hx, &hy, k)),
        ("C3b_cap", cap),
        ("C4_interval", c4_interval(&o, px, py, k)),
        ("C5_refined", c5_refined(&o, px, py, k).0),
    ]
}

#[derive(Default)]
struct Tally {
    total: u64,
    disagree: u64,
    unresolved: u64,
}

fn tally(map: &mut BTreeMap<&'static str, Tally>, nm: &'static str, o: Obs, truth: Obs) {
    let t = map.entry(nm).or_default();
    t.total += 1;
    if o == Obs::Unresolved {
        t.unresolved += 1;
    } else if !agree(o, truth) {
        t.disagree += 1;
    }
}

fn dump(map: &BTreeMap<&'static str, Tally>) -> Value {
    Value::Object(map.iter().map(|(k, t)| (k.to_string(), json!({"total": t.total, "disagree": t.disagree, "unresolved": t.unresolved}))).collect())
}

/// Reference reconstruction: 128 grid points, all directed nonself pairs, against the exact rational observer.
fn reference_128(seed: u64, k: K, jsonl: Option<&mut Vec<u8>>) -> Value {
    let mut rng = Rng::new(seed);
    let pts: Vec<Vec<f64>> = (0..128).map(|_| grid_point(&mut rng, 0.98)).collect();
    let o = vec![0.0, 0.0];
    let qo = qpoint(&o);
    let qs: Vec<Vec<Q>> = pts.iter().map(|p| qpoint(p)).collect();
    let mut map = BTreeMap::new();
    let (mut accepted, mut pairs, mut boundary, mut inapplicable, mut fallbacks) = (0u64, 0u64, 0u64, 0u64, 0u64);
    let mut out = jsonl;
    for i in 0..128 {
        for j in 0..128 {
            if i == j {
                continue;
            }
            pairs += 1;
            let truth = c6_exact(&qo, &qs[i], &qs[j], k);
            accepted += truth.accepts() as u64;
            boundary += (truth == Obs::Boundary) as u64;
            inapplicable += matches!(truth, Obs::Inapplicable(_)) as u64;
            fallbacks += c5_refined(&o, &pts[i], &pts[j], k).1 as u64;
            for (nm, obs) in observers(&pts[i], &pts[j], k) {
                tally(&mut map, nm, obs, truth);
            }
            if let Some(buf) = out.as_deref_mut() {
                writeln!(buf, "{}", json!({"x": pts[i], "y": pts[j], "k": [k.0, k.1], "exact": name(truth)})).unwrap();
            }
        }
    }
    json!({"seed": seed, "k": format!("{}/{}", k.0, k.1), "directed_pairs": pairs, "accepted_by_exact": accepted,
           "exact_boundary": boundary, "inapplicable": inapplicable, "interval_fallbacks_to_exact": fallbacks,
           "observers_vs_exact": dump(&map)})
}

/// Exact Klein boundary fixtures at K = 3/8 (t0 = 3/5): points on tangent lines of the inner circle.
fn boundary_fixtures() -> Value {
    let k: K = (3, 8);
    let q = |n: i64, d: i64| qr(n, d);
    let t0 = q(3, 5);
    let pyth: [(i64, i64, i64); 4] = [(3, 4, 5), (5, 12, 13), (8, 15, 17), (7, 24, 25)];
    let eps = Q::new(1.into(), num_bigint::BigInt::from(1u64) << 40u32);
    let mut cases: BTreeMap<String, BTreeMap<String, u64>> = BTreeMap::new();
    let mut fp_wrong: BTreeMap<&'static str, (u64, u64)> = BTreeMap::new();
    let note = |cases: &mut BTreeMap<String, BTreeMap<String, u64>>, key: &str, o: Obs| {
        *cases.entry(key.to_string()).or_default().entry(name(o)).or_default() += 1;
    };
    for &(a, b, c) in &pyth {
        for (sa, sb) in [(1i64, 1i64), (-1, 1), (1, -1), (-1, -1)] {
            let n = [q(sa * a, c), q(sb * b, c)];
            let t = [&t0 * &n[0], &t0 * &n[1]];
            let d = [-n[1].clone(), n[0].clone()];
            let on = |s: &Q| vec![&t[0] + s * &d[0], &t[1] + s * &d[1]];
            for (s1, s2) in [(q(1, 10), q(2, 10)), (q(1, 100), q(3, 4)), (q(1, 2), q(51, 100)), (q(1, 1000000), q(1, 2))] {
                let (x, y) = (on(&s1), on(&s2));
                let truth = klein_exact(&x, &y, k);
                note(&mut cases, "on_boundary", truth);
                note(&mut cases, "reversed", klein_exact(&y, &x, k));
                // Move y off the line. The cone lies on the +n side (away from the disk), so +n enters and −n leaves.
                for (key, sign) in [("nudged_away_from_disk", 1i64), ("nudged_toward_disk", -1)] {
                    let step = &eps * q(sign, 1);
                    let yy = vec![&y[0] + &step * &n[0], &y[1] + &step * &n[1]];
                    note(&mut cases, key, klein_exact(&x, &yy, k));
                }
                // What rounded FP64 copies of an exact boundary pair give.
                let f = |v: &[Q]| v.iter().map(|z| z.to_f64().unwrap()).collect::<Vec<_>>();
                let (fx, fy) = (f(&x), f(&y));
                let lift = |k_: &[f64]| {
                    let g = 1.0 / (1.0 - k_[0] * k_[0] - k_[1] * k_[1]).sqrt();
                    vec![g, g * k_[0], g * k_[1]]
                };
                let exact_of_rounded = klein_exact(&qpoint(&fx), &qpoint(&fy), k);
                note(&mut cases, "exact_on_rounded_inputs", exact_of_rounded);
                note(&mut cases, "interval_on_rounded_inputs", klein_interval(&fx, &fy, k));
                for (nm, obs) in [
                    ("C2_algebraic", c2_algebraic(&origin(2), &lift(&fx), &lift(&fy), k, 0.0)),
                    ("C2_tolerance_1e-12", c2_algebraic(&origin(2), &lift(&fx), &lift(&fy), k, 1e-12)),
                ] {
                    let e = fp_wrong.entry(nm).or_default();
                    e.0 += 1;
                    e.1 += (obs.accepts() != exact_of_rounded.accepts()) as u64;
                }
            }
        }
    }
    json!({"k": "3/8", "t0": "3/5", "fixtures": 64, "exact_outcomes": cases,
           "fp64_disagreements_with_exact_on_rounded_inputs": fp_wrong.iter().map(|(k, v)| (k.to_string(), json!({"total": v.0, "disagree": v.1}))).collect::<serde_json::Map<_, _>>()})
}

/// Interval certificate usefulness and numerical behaviour on harder strata.
fn strata(seed: u64) -> Value {
    let k: K = (2, 5);
    let mut rng = Rng::new(seed);
    let o = vec![0.0, 0.0];
    let qo = qpoint(&o);
    let t = t0(k);
    let mut out = serde_json::Map::new();
    for stratum in ["uniform", "near_coincident", "near_inner_circle", "deep_1e-4", "deep_1e-8", "deep_1e-12", "shared_long_prefix", "near_cone_boundary"] {
        let mut map: BTreeMap<&'static str, Tally> = BTreeMap::new();
        let (mut n, mut acc, mut fall, mut k_unres, mut k_dis) = (0u64, 0u64, 0u64, 0u64, 0u64);
        while n < 1500 {
            let a = rng.f() * std::f64::consts::TAU;
            let polar = |r: f64, a: f64| vec![r * a.cos(), r * a.sin()];
            // Poincaré radius of the inner circle: r = t / (1 + sqrt(1 − t²)).
            let rin = t / (1.0 + (1.0 - t * t).sqrt());
            let (px, py) = match stratum {
                "uniform" => (grid_point(&mut rng, 0.98), grid_point(&mut rng, 0.98)),
                "near_coincident" => {
                    let r = rin + rng.f() * (0.98 - rin);
                    let x = polar(r, a);
                    let y = vec![x[0] + (rng.f() - 0.5) * 1e-9, x[1] + (rng.f() - 0.5) * 1e-9];
                    (x, y)
                }
                "near_inner_circle" => {
                    let x = polar(rin * (1.0 + (rng.f() - 0.5) * 1e-9), a);
                    (x, polar(rin + rng.f() * (0.98 - rin), a + (rng.f() - 0.5) * 0.5))
                }
                "deep_1e-4" | "deep_1e-8" | "deep_1e-12" => {
                    let gap: f64 = stratum[5..].parse().unwrap();
                    let x = polar(1.0 - gap * (1.0 + rng.f()), a);
                    (x, polar(1.0 - gap * 0.5 * rng.f().max(1e-3), a + (rng.f() - 0.5) * gap * 2.0))
                }
                "shared_long_prefix" => {
                    let x = polar(1.0 - 1e-6, a);
                    let y = polar(1.0 - 1e-6 * (0.2 + rng.f()), a + (rng.f() - 0.5) * 1e-6);
                    (x, y)
                }
                _ => {
                    // Bisect a target onto the boundary of x's cap, then jitter by a few ulps.
                    let x = polar(rin + 0.05 + rng.f() * 0.6, a);
                    let r = 0.93;
                    let (mut lo, mut hi) = (0.0f64, std::f64::consts::PI);
                    for _ in 0..80 {
                        let mid = 0.5 * (lo + hi);
                        if c2_algebraic(&origin(2), &from_poincare(&x), &from_poincare(&polar(r, a + mid)), k, 0.0).accepts() {
                            lo = mid;
                        } else {
                            hi = mid;
                        }
                    }
                    (x, polar(r, a + lo + (rng.f() - 0.5) * 1e-15))
                }
            };
            let inside = |p: &[f64]| p.iter().map(|v| v * v).sum::<f64>() < 1.0;
            if !inside(&px) || !inside(&py) || px == py {
                continue;
            }
            n += 1;
            let truth = c6_exact(&qo, &qpoint(&px), &qpoint(&py), k);
            acc += truth.accepts() as u64;
            fall += c5_refined(&o, &px, &py, k).1 as u64;
            for (nm, obs) in observers(&px, &py, k) {
                tally(&mut map, nm, obs, truth);
            }
            // Klein arms take the rounded Klein coordinates as their own admitted input.
            let kx = klein_of(&from_poincare(&px));
            let ky = klein_of(&from_poincare(&py));
            if inside(&kx) && inside(&ky) {
                let kt = klein_exact(&qpoint(&kx), &qpoint(&ky), k);
                let ki = klein_interval(&kx, &ky, k);
                k_unres += (ki == Obs::Unresolved) as u64;
                k_dis += (ki != Obs::Unresolved && !agree(ki, kt)) as u64;
            } else {
                k_unres += 1;
            }
        }
        out.insert(stratum.into(), json!({"pairs": n, "accepted_by_exact": acc, "interval_fallbacks": fall,
            "observers_vs_exact": dump(&map), "klein_interval_unresolved": k_unres, "klein_interval_wrong": k_dis}));
    }
    Value::Object(out)
}

/// Exact invariances and refusals.
fn invariances(seed: u64) -> Value {
    let k: K = (2, 5);
    let mut rng = Rng::new(seed);
    let o = qpoint(&[0.0, 0.0]);
    let rot = |p: &[Q]| vec![qr(3, 5) * &p[0] - qr(4, 5) * &p[1], qr(4, 5) * &p[0] + qr(3, 5) * &p[1]];
    let (mut rot_changes, mut curv_changes, mut pairs) = (0u64, 0u64, 0u64);
    for _ in 0..2000 {
        let (x, y) = (grid_point(&mut rng, 0.98), grid_point(&mut rng, 0.98));
        if x == y {
            continue;
        }
        pairs += 1;
        let (qx, qy) = (qpoint(&x), qpoint(&y));
        let a = c6_exact(&o, &qx, &qy, k);
        rot_changes += (a != c6_exact(&o, &rot(&qx), &rot(&qy), k)) as u64;
        let base = c2_algebraic(&origin(2), &from_poincare(&x), &from_poincare(&y), k, 0.0);
        for kappa in [0.25f64, 1.0, 4.0] {
            // The same configuration drawn on curvature −κ, then normalised.
            let phys = |p: &[f64]| from_poincare(p).iter().map(|v| v / kappa.sqrt()).collect::<Vec<_>>();
            let n = |p: &[f64]| normalise_curvature(&phys(p), kappa);
            let b = c2_algebraic(&origin(2), &n(&x), &n(&y), k, 0.0);
            curv_changes += (b.accepts() != base.accepts()) as u64;
        }
    }
    let outside = qpoint(&[0.9, 0.9]);
    let ok = qpoint(&[0.5, 0.0]);
    json!({"random_pairs": pairs, "exact_verdict_changes_under_rational_rotation": rot_changes,
           "fp64_verdict_changes_under_curvature_normalisation": curv_changes,
           "refusals": {
               "origin_as_apex": name(c6_exact(&o, &o, &ok, k)),
               "origin_as_target": name(c6_exact(&o, &ok, &o, k)),
               "identical_coordinates": name(c6_exact(&o, &ok, &ok, k)),
               "point_outside_ball": name(c6_exact(&o, &outside, &ok, k)),
               "dimension_mismatch": name(c2_algebraic(&origin(2), &origin(3), &origin(2), k, 0.0)),
               "non_finite": name(c2_algebraic(&origin(2), &[f64::NAN, 0.0, 0.0], &from_poincare(&[0.5, 0.0]), k, 0.0)),
           }})
}

/// The squared inequality alone, without the sign of M, on the reference population.
fn sign_control(seed: u64) -> Value {
    let k: K = (2, 5);
    let mut rng = Rng::new(seed);
    let o = qpoint(&[0.0, 0.0]);
    let pts: Vec<Vec<f64>> = (0..128).map(|_| grid_point(&mut rng, 0.98)).collect();
    let (mut correct, mut extra) = (0u64, 0u64);
    let kv = qr(k.0 as i64, k.1 as i64);
    let four_k2 = qr(4, 1) * &kv * &kv;
    for i in &pts {
        for j in &pts {
            if i == j {
                continue;
            }
            let (x, y) = (qpoint(i), qpoint(j));
            let t = c6_exact(&o, &x, &y, k);
            if matches!(t, Obs::Inapplicable(_)) {
                continue;
            }
            let (a, b, c) = (cosh_q(&o, &x).unwrap(), cosh_q(&x, &y).unwrap(), cosh_q(&o, &y).unwrap());
            let m = &c - &a * &b;
            let one = Q::one();
            let squared = &m * &m >= (&a * &a - &one - &four_k2) * (&b * &b - &one);
            correct += t.accepts() as u64;
            extra += (squared && m.is_negative()) as u64;
        }
    }
    json!({"accepted_with_sign_test": correct, "additional_false_acceptances_without_it": extra})
}

fn timings() -> Value {
    let k: K = (2, 5);
    let mut rng = Rng::new(7);
    let pts: Vec<Vec<f64>> = (0..256).map(|_| grid_point(&mut rng, 0.98)).collect();
    let h: Vec<Vec<f64>> = pts.iter().map(|p| from_poincare(p)).collect();
    let kl: Vec<Vec<f64>> = h.iter().map(|p| klein_of(p)).collect();
    let caps: Vec<Option<Cap>> = h.iter().map(|p| Cap::of(p, k)).collect();
    let o = origin(2);
    let po = vec![0.0, 0.0];
    let qo = qpoint(&po);
    let qs: Vec<Vec<Q>> = pts.iter().map(|p| qpoint(p)).collect();
    let qk: Vec<Vec<Q>> = kl.iter().map(|p| qpoint(p)).collect();
    let time = |reps: usize, f: &dyn Fn(usize, usize) -> Obs| {
        let mut acc = 0u64;
        let t = Instant::now();
        for r in 0..reps {
            let (i, j) = (r % 256, (r * 101 + 7) % 256);
            acc += std::hint::black_box(f(i, j)).accepts() as u64;
        }
        std::hint::black_box(acc);
        t.elapsed().as_nanos() as f64 / reps as f64
    };
    json!({"unit": "ns per observation, single thread, coordinates prebuilt", "reps_fp": 2_000_000, "reps_exact": 20_000,
        "C1_angle": time(2_000_000, &|i, j| c1_angle(&o, &h[i], &h[j], k)),
        "C2_algebraic": time(2_000_000, &|i, j| c2_algebraic(&o, &h[i], &h[j], k, 0.0)),
        "C3_apex": time(2_000_000, &|i, j| c3_apex(&o, &h[i], &h[j], k)),
        "C3b_cap_prebuilt": time(2_000_000, &|i, j| match (&caps[i], &caps[j]) { (Some(a), Some(b)) if cap_contains(a, b) => Obs::Inside, _ => Obs::Outside }),
        "C4_interval_poincare": time(2_000_000, &|i, j| c4_interval(&po, &pts[i], &pts[j], k)),
        "C4k_interval_klein": time(2_000_000, &|i, j| klein_interval(&kl[i], &kl[j], k)),
        "C6_exact_poincare": time(20_000, &|i, j| c6_exact(&qo, &qs[i], &qs[j], k)),
        "C6k_exact_klein": time(20_000, &|i, j| klein_exact(&qk[i], &qk[j], k)),
    })
}

fn main() {
    let out = std::env::args().nth(1).expect("out dir");
    let mut jsonl = Vec::new();
    let mut refs = Vec::new();
    for (i, k) in [(1u64, 10u64), (2, 5), (1, 40)].iter().enumerate() {
        refs.push(reference_128(1000 + i as u64, *k, Some(&mut jsonl)));
    }
    for seed in [2001u64, 2002, 2003] {
        refs.push(reference_128(seed, (1, 10), None));
    }
    let report = json!({
        "reference_reconstruction_128": refs,
        "exact_boundary_fixtures": boundary_fixtures(),
        "strata_k_2_5": strata(31),
        "invariances_and_refusals": invariances(41),
        "sign_of_M_control": sign_control(1001),
        "timings": timings(),
    });
    std::fs::write(format!("{out}/cone-reference.json"), serde_json::to_string_pretty(&report).unwrap()).unwrap();
    std::fs::write(format!("{out}/cone-points.jsonl"), jsonl).unwrap();
    println!("ok");
}
