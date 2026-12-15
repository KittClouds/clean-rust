//! R05-A, the numerical body. usage: e_numeric <out.json> <reference-cases.json> [seed]

use num_traits::{Signed, ToPrimitive};
use serde_json::{json, Value};
use std::fs;
use thist_gf03::compile::Gen;
use thist_gf03::rapidity::{rapidity_distance, rapidity_distance_uncompiled};
use thist_gf06::exact::{q, Q};
use thist_gf06::frames::{self, XGen};
use thist_gf06::logd::{self, LogObs};
use thist_gf06::route::{homogeneous_cost, homogeneous_cost_iv, Proposal, Route};
use thist_gf06::util::{timed, Rng};

fn random_route(rng: &mut Rng) -> (Route, f64) {
    let k = 1 + rng.below(6);
    let segs = (0..k).map(|_| ((1 + rng.below(400)) as f64 / 64.0, (32 + rng.below(400)) as f64 / 64.0)).collect();
    let dwell = if rng.below(2) == 0 { f64::INFINITY } else { (1 + rng.below(128)) as f64 / 64.0 };
    let theta = (1 + rng.below(640)) as f64 / 64.0;
    (Route { segs, vertex_dwell: dwell }, theta)
}

/// Plain f64 dual value (no outward rounding), the thing a fast solver would report.
fn naive_dual(r: &Route, theta: f64, j: f64) -> f64 {
    j * theta + r.segs.iter().map(|&(l, w)| l * (1.0 - (j / w) * (j / w)).sqrt()).sum::<f64>()
}

fn certificates(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let cases: Vec<(Route, f64)> = (0..3000).map(|_| random_route(&mut rng)).collect();
    let slack = Q::new(1.into(), num_bigint::BigInt::from(1u8) << 100u32);
    let (mut f64_fail, mut naive_above_exact_upper, mut naive_not_lower) = (0u64, 0u64, 0u64);
    let (mut max_w_f64, mut max_w_exact, mut dwell) = (0.0f64, 0.0f64, 0u64);
    for (r, th) in &cases {
        let p = r.propose(*th);
        let iv = r.verify_f64(*th, &p).expect("proposal admissible");
        let (lo, hi) = r.verify_exact(*th, &p, 140).expect("admissible");
        if q(iv.lo) > &lo + &slack || q(iv.hi) < &hi - &slack || lo > hi {
            f64_fail += 1;
        }
        let naive = naive_dual(r, *th, p.j);
        // a plain float "lower bound" that exceeds the certified lower bound may or may not be valid
        if q(naive) > hi {
            naive_above_exact_upper += 1;
        }
        if q(naive) > lo {
            naive_not_lower += 1;
        }
        max_w_f64 = max_w_f64.max(iv.width() / iv.lo.max(1e-300));
        max_w_exact = max_w_exact.max((&hi - &lo).to_f64().unwrap() / lo.to_f64().unwrap());
        if p.j == r.m() {
            dwell += 1;
        }
    }
    let (_, t_prop) = timed(|| cases.iter().map(|(r, th)| r.propose(*th).j).sum::<f64>());
    let props: Vec<Proposal> = cases.iter().map(|(r, th)| r.propose(*th)).collect();
    let (_, t_f64) = timed(|| cases.iter().zip(&props).map(|((r, th), p)| r.verify_f64(*th, p).unwrap().lo).sum::<f64>());
    let (_, t_exact) =
        timed(|| cases.iter().zip(&props).map(|((r, th), p)| r.verify_exact(*th, p, 140).unwrap().0.is_positive()).filter(|x| *x).count());

    // hostile proposals: the enclosure must still contain the optimum, or the proposal is refused
    let (mut bad_checked, mut bad_fail, mut refused_infeasible, mut infeasible_tried, mut refused_shape) = (0u64, 0u64, 0u64, 0u64, 0u64);
    let mut bad_width = 0.0f64;
    for (r, th) in cases.iter().take(1500) {
        let good = r.verify_exact(*th, &r.propose(*th), 140).unwrap();
        let m = r.m();
        let p = Proposal { j: rng.unit() * m, t: r.segs.iter().map(|_| rng.unit() * th).collect() };
        let iv = r.verify_f64(*th, &p).expect("admissible");
        bad_checked += 1;
        // the optimum lies in [good.0, good.1]; a sound enclosure must cover that whole bracket's intersection
        if q(iv.lo) > good.1 || q(iv.hi) < good.0 {
            bad_fail += 1;
        }
        bad_width = bad_width.max(iv.width() / iv.lo);
        infeasible_tried += 1;
        if r.verify_f64(*th, &Proposal { j: m.next_up(), t: p.t.clone() }).is_err() {
            refused_infeasible += 1;
        }
        if r.verify_f64(*th, &Proposal { j: 0.0, t: vec![] }).is_err() {
            refused_shape += 1;
        }
        let empty = r.verify_f64(*th, &Proposal { j: 0.0, t: vec![0.0; r.segs.len()] }).unwrap();
        if q(empty.hi) < good.0 {
            bad_fail += 1;
        }
    }

    // homogeneous closed form against the general verifier
    let (mut closed_fail, mut closed_cases) = (0u64, 0u64);
    for _ in 0..2000 {
        let w = (64 + rng.below(256)) as f64 / 64.0;
        let m = ((1 + rng.below(63)) as f64 / 64.0) * w;
        let l = (1 + rng.below(640)) as f64 / 64.0;
        let th = (1 + rng.below(320)) as f64 / 64.0;
        let r = Route { segs: vec![(l, w)], vertex_dwell: m };
        let (lo, hi) = r.verify_exact(th, &r.propose(th), 140).unwrap();
        let civ = homogeneous_cost_iv(l, w, m, th);
        closed_cases += 1;
        if q(civ.lo) > hi || q(civ.hi) < lo || !civ.contains(homogeneous_cost(l, w, m, th)) {
            closed_fail += 1;
        }
    }

    // parameter boxes: F is nondecreasing in every parameter, so the two corner certificates bracket the box
    let (mut boxes, mut samples, mut box_fail) = (0u64, 0u64, 0u64);
    for _ in 0..60 {
        let (lo_r, lo_th) = random_route(&mut rng);
        let grow = |x: f64, rng: &mut Rng| x * (1.0 + rng.unit() * 0.05);
        let hi_r = Route {
            segs: lo_r.segs.iter().map(|&(l, w)| (grow(l, &mut rng), grow(w, &mut rng))).collect(),
            vertex_dwell: grow(lo_r.vertex_dwell, &mut rng),
        };
        let hi_th = grow(lo_th, &mut rng);
        let lower = lo_r.certify(lo_th).unwrap().lo;
        let upper = hi_r.certify(hi_th).unwrap().hi;
        boxes += 1;
        for _ in 0..20 {
            let mix = |a: f64, b: f64, rng: &mut Rng| if a.is_infinite() { a } else { a + (b - a) * rng.unit() };
            let r = Route {
                segs: lo_r.segs.iter().zip(&hi_r.segs).map(|(a, b)| (mix(a.0, b.0, &mut rng), mix(a.1, b.1, &mut rng))).collect(),
                vertex_dwell: mix(lo_r.vertex_dwell, hi_r.vertex_dwell, &mut rng),
            };
            let c = r.certify(mix(lo_th, hi_th, &mut rng)).unwrap();
            samples += 1;
            if c.lo < lower || c.hi > upper {
                box_fail += 1;
            }
        }
    }

    // near ties and symbolic ties among algebraic costs
    let a = Route { segs: vec![(3.0, 2.0)], vertex_dwell: 0.5 };
    let b = Route { segs: vec![(3.0 + 2f64.powi(-51), 2.0)], vertex_dwell: 0.5 };
    let theta = 1e6;
    let (ia, ib) = (a.certify(theta).unwrap(), b.certify(theta).unwrap());
    let (pa, pb) = (a.propose(theta), b.propose(theta));
    let ea = a.verify_exact(theta, &pa, 200).unwrap();
    let eb = b.verify_exact(theta, &pb, 200).unwrap();
    let near = json!({
        "fp64_values_equal": homogeneous_cost(3.0, 2.0, 0.5, theta) == homogeneous_cost(3.0 + 2f64.powi(-51), 2.0, 0.5, theta),
        "f64_intervals_overlap": ia.hi >= ib.lo && ib.hi >= ia.lo,
        "exact_200bit_separates": ea.1 < eb.0,
        "exact_width_a": (&ea.1 - &ea.0).to_f64(),
    });
    json!({
        "cases": cases.len(), "dwell_cases": dwell,
        "f64_enclosure_failures_vs_exact_140bit": f64_fail,
        "plain_f64_dual_above_certified_lower": naive_not_lower,
        "plain_f64_dual_above_certified_upper": naive_above_exact_upper,
        "max_relative_width_f64": max_w_f64, "max_relative_width_exact": max_w_exact,
        "us_per_case": {"propose": 1e6*t_prop/cases.len() as f64, "verify_f64": 1e6*t_f64/cases.len() as f64, "verify_exact": 1e6*t_exact/cases.len() as f64},
        "hostile": {"checked": bad_checked, "containment_failures": bad_fail, "max_relative_width": bad_width,
                    "infeasible_multiplier_tried": infeasible_tried, "refused": refused_infeasible, "malformed_allocation_refused": refused_shape},
        "closed_form": {"cases": closed_cases, "failures": closed_fail},
        "parameter_boxes": {"boxes": boxes, "samples": samples, "failures": box_fail},
        "near_tie": near,
    })
}

fn log_observations(reference: &mut Vec<Value>) -> Value {
    // the Pass III counterexample
    let l = 2.0 * logd::ln_sinh_from_ln(10f64.ln());
    let true_new = 2.0 * logd::ln_sinh_from_ln(9f64.ln());
    let counter = json!({
        "L": l, "true_L_after": true_new,
        "additive_rule_lower": logd::additive_rule_on_half_angle(l, 0.9),
        "correct_transport": logd::transport_half_angle(l, 0.9),
    });
    // sweep: where does the additive rule actually fail?
    let mut sweep = vec![];
    for d in [1e-3, 0.1, 0.5, 1.0, 2.0, 5.0, 20.0, 200.0, 2000.0] {
        for a in [0.5, 0.9, 0.999] {
            let l = 2.0 * logd::ln_sinh_from_ln((0.5f64 * d).ln());
            let truth = 2.0 * logd::ln_sinh_from_ln((0.5 * a * d).ln());
            sweep.push(json!({"d": d, "a": a, "correct_error": logd::transport_half_angle(l, a) - truth,
                "additive_excludes_truth": logd::additive_rule_on_half_angle(l, a) > truth + 1e-12}));
            reference.push(json!({"kind": "transport", "d": d, "a": a, "value": logd::transport_half_angle(l, a)}));
        }
    }
    // positive distances far below f64, exact zero, very deep positions
    let mut tiny = vec![];
    for (lnd, lnt, h) in [(-1150.0, -1151.0, 0.0), (-1150.0, f64::NEG_INFINITY, 3.0), (f64::NEG_INFINITY, -1200.0, 900.0), (f64::NEG_INFINITY, f64::NEG_INFINITY, 900.0), (-5.0, -3.0, 2000.0)] {
        let obs = logd::cosh_warp(lnd, h, h, 0.0, lnt);
        let (tag, ln_d) = match obs {
            LogObs::ExactZero => ("exact_zero", f64::NEG_INFINITY),
            LogObs::HalfAngle(v) => ("half_angle", logd::ln_distance(v)),
            LogObs::LogDistance(v) => ("log_distance", v),
        };
        tiny.push(json!({"ln_db": lnd, "ln_theta": lnt, "h": h, "tag": tag, "ln_D": ln_d, "D_as_f64": ln_d.exp()}));
        if ln_d.is_finite() {
            reference.push(json!({"kind": "cosh", "ln_db": if lnd.is_finite() {json!(lnd)} else {Value::Null},
                "ln_theta": if lnt.is_finite() {json!(lnt)} else {Value::Null}, "h": h, "ln_D": ln_d}));
        }
    }
    // stable angle near 0 and near pi, against the naive acos(dot)
    let mut angles = vec![];
    for eps in [1e-3, 1e-7, 1e-9, 1e-12, 1e-150] {
        let u = [1.0, 0.0, 0.0];
        let v = [(1.0f64 - eps * eps).sqrt(), eps, 0.0];
        let t = logd::stable_angle(&u, &v, 1e-9).unwrap();
        let vn = [-v[0], -v[1], 0.0];
        let tn = logd::stable_angle(&u, &vn, 1e-9).unwrap();
        angles.push(json!({"eps": eps, "stable": t, "naive_acos": (u[0]*v[0]).clamp(-1.0,1.0).acos(), "antipodal_gap": std::f64::consts::PI - tn}));
        reference.push(json!({"kind": "angle", "eps": eps, "value": t}));
    }
    // quantized anchors: the angle error is bounded by the two representation angles
    let mut rng = Rng::new(91);
    let (mut q_cases, mut q_fail, mut q_max) = (0u64, 0u64, 0.0f64);
    for _ in 0..2000 {
        let unit = |v: Vec<f64>| {
            let n = v.iter().map(|x| x * x).sum::<f64>().sqrt();
            v.into_iter().map(|x| x / n).collect::<Vec<_>>()
        };
        let a = unit((0..32).map(|_| rng.range(-1.0, 1.0)).collect());
        let b = unit((0..32).map(|_| rng.range(-1.0, 1.0)).collect());
        let quant = |v: &[f64]| unit(v.iter().map(|x| (x * 31.0).round() / 31.0).collect());
        let (qa, qb) = (quant(&a), quant(&b));
        let ang = |x: &[f64], y: &[f64]| logd::stable_angle(x, y, 1e-9).unwrap();
        let err = (ang(&a, &b) - ang(&qa, &qb)).abs();
        let env = ang(&a, &qa) + ang(&b, &qb);
        q_cases += 1;
        if err > env + 1e-12 {
            q_fail += 1;
        }
        q_max = q_max.max(env);
    }
    let refusals = json!({
        "non_unit": format!("{:?}", logd::stable_angle(&[2.0, 0.0], &[1.0, 0.0], 1e-6).unwrap_err()),
        "nan": format!("{:?}", logd::stable_angle(&[f64::NAN, 0.0], &[1.0, 0.0], 1e-6).unwrap_err()),
    });
    json!({"pass3_counterexample": counter, "transport_sweep": sweep, "tiny": tiny, "angles": angles,
           "quantized_anchor_envelope": {"cases": q_cases, "failures": q_fail, "max_envelope_rad": q_max}, "refusals": refusals})
}

const M: usize = 3;

fn rand_boost(rng: &mut Rng, lo: i64, span: usize) -> XGen {
    let mut num = vec![0i64; M];
    let s = if rng.below(2) == 0 { 1 } else { -1 };
    num[rng.below(M)] = s * (lo + rng.below(span) as i64);
    XGen::Boost { num, den: 1000 }
}

fn rand_rot(rng: &mut Rng) -> XGen {
    let i = rng.below(M);
    let j = (i + 1 + rng.below(M - 1)) % M;
    XGen::Rot { i, j, a: 5 + rng.below(20) as i64, b: rng.below(7) as i64 - 3 }
}

fn gf03_word(w: &[XGen]) -> Vec<Gen> {
    w.iter().map(|g| g.to_gf03(M)).collect()
}

fn gf03_distance(w1: &[XGen], w2: &[XGen], compiled: bool) -> Value {
    let mut w: Vec<XGen> = w1.iter().rev().map(XGen::inverse).collect();
    w.extend_from_slice(w2);
    let g = gf03_word(&w);
    let r = if compiled { rapidity_distance(&g, M) } else { rapidity_distance_uncompiled(&g, M) };
    match r {
        Ok(d) if d.is_finite() => json!(d),
        Ok(d) => json!(format!("{d}")),
        Err(e) => json!(format!("{e:?}")),
    }
}

fn cert_json(c: frames::Certified) -> Value {
    json!({"lo": c.lo, "hi": c.hi, "bits": c.bits, "resolved": c.resolved})
}

fn frame_coupling(seed: u64, reference: &mut Vec<Value>) -> Value {
    let mut rng = Rng::new(seed);
    let mut deep = vec![];
    for depth in [10usize, 100, 400, 1000, 1500] {
        // long common prefix, short divergent tails: the cancellation-heavy case
        let prefix: Vec<XGen> = (0..depth)
            .map(|k| if k % 3 == 2 { rand_rot(&mut rng) } else { XGen::Boost { num: vec![700 + rng.below(200) as i64, 0, 0], den: 1000 } })
            .collect();
        let mut w1 = prefix.clone();
        w1.push(rand_boost(&mut rng, 100, 300));
        let mut w2 = prefix.clone();
        w2.push(rand_rot(&mut rng));
        w2.push(rand_boost(&mut rng, 100, 300));
        let (cert, t) = timed(|| frames::distance(&w1, &w2, M, 1e-12, 1 << 15));
        let (rad, tr) = timed(|| frames::distance(&[], &w1, M, 1e-12, 1 << 15));
        deep.push(json!({"depth": depth, "relative_certified": cert_json(cert), "seconds": t, "radius_certified": cert_json(rad), "radius_seconds": tr,
            "gf03_compiled_relative": gf03_distance(&w1, &w2, true), "gf03_uncompiled_relative": gf03_distance(&w1, &w2, false),
            "gf03_compiled_radius": gf03_distance(&[], &w1, true)}));
        if depth <= 100 {
            reference.push(json!({"kind": "word", "m": M, "word1": word_json(&w1), "word2": word_json(&w2), "lo": cert.lo, "hi": cert.hi}));
        }
    }
    // sensitivity below machine precision: B(P) B(tiny, transverse) B(-P)
    let mut silent = vec![];
    for (p, den_q) in [(999_999i64, 10_000_000_000_000_000i64), (999_000, 1_000_000_000_000_000_000)] {
        let big = XGen::Boost { num: vec![p, 0, 0], den: 1_000_000 };
        let tiny = XGen::Boost { num: vec![0, 1, 0], den: den_q };
        let w = vec![big.clone(), tiny, big.inverse()];
        let c = frames::distance(&[], &w, M, 1e-10, 1 << 14);
        let g = gf03_word(&w);
        let f64_compiled = rapidity_distance(&g, M).map_err(|e| format!("{e:?}"));
        let f64_uncompiled = rapidity_distance_uncompiled(&g, M).map_err(|e| format!("{e:?}"));
        silent.push(json!({"p": p, "tiny_den": den_q, "certified": cert_json(c),
            "gf03_compiled": format!("{f64_compiled:?}"), "gf03_uncompiled": format!("{f64_uncompiled:?}")}));
        reference.push(json!({"kind": "word", "m": M, "word1": [], "word2": word_json(&w), "lo": c.lo, "hi": c.hi}));
    }
    // two approximate paths that agree with each other and are both wrong
    let p = XGen::Boost { num: vec![999_999, 0, 0], den: 1_000_000 };
    let w_back: Vec<XGen> = vec![p.clone(), XGen::Boost { num: vec![1, 0, 0], den: 1 << 60 }, p.inverse()];
    let c = frames::distance(&[], &w_back, M, 1e-10, 1 << 14);
    let g = gf03_word(&w_back);
    let agreement = json!({"certified": cert_json(c), "gf03_compiled": format!("{:?}", rapidity_distance(&g, M)),
        "gf03_uncompiled": format!("{:?}", rapidity_distance_uncompiled(&g, M))});

    // intrinsic envelope versus the naive sum of parameter errors
    let (mut trials, mut env_fail, mut naive_fail) = (0u64, 0u64, 0u64);
    let (mut worst_naive, mut tight): (f64, Vec<f64>) = (0.0, vec![]);
    for _ in 0..150 {
        let n = 4 + rng.below(30);
        let word: Vec<XGen> = (0..n).map(|k| if k % 2 == 1 { rand_rot(&mut rng) } else { rand_boost(&mut rng, 300, 500) }).collect();
        let which = rng.below(n);
        let mut pert = word.clone();
        let mut delta = vec![0.0; n];
        match &word[which] {
            XGen::Boost { num, den } => {
                let mut num2: Vec<i64> = num.iter().map(|x| x * 1000).collect();
                let k = num2.iter().position(|x| *x != 0).unwrap();
                num2[k] += 1;
                let tau = |n: i64, d: i64| 2.0 * (n as f64 / d as f64).atanh();
                delta[which] = (tau(num2[k], den * 1000) - tau(num[k] * 1000, den * 1000)).abs() * (1.0 + 1e-6);
                pert[which] = XGen::Boost { num: num2, den: den * 1000 };
            }
            XGen::Rot { i, j, a, b } => {
                let (a2, b2) = (a * 1000, b * 1000 + 1);
                let ang = |a: i64, b: i64| 2.0 * (b as f64).atan2(a as f64);
                delta[which] = (ang(a2, b2) - ang(a * 1000, b * 1000)).abs() * (1.0 + 1e-6);
                pert[which] = XGen::Rot { i: *i, j: *j, a: a2, b: b2 };
            }
        }
        // displacement between W o and W' o, certified: d(o, W^-1 W' o)
        let actual = frames::distance(&word, &pert, M, 1e-9, 1 << 13);
        let env = frames::intrinsic_envelope(&word, &delta, M, 512);
        trials += 1;
        if actual.lo > env * (1.0 + 1e-9) {
            env_fail += 1;
        }
        let naive: f64 = delta.iter().sum();
        if actual.lo > naive {
            naive_fail += 1;
            worst_naive = worst_naive.max(actual.lo / naive);
        }
        if actual.lo > 0.0 {
            tight.push(env / actual.hi);
        }
    }
    // coupling into the analytic warps: certified d_B and radii, monotone interval propagation
    let mut coupled = vec![];
    for depth in [20usize, 300, 1200] {
        let base: Vec<XGen> = (0..depth).map(|_| XGen::Boost { num: vec![800, 0, 0], den: 1000 }).collect();
        let mut w1 = base.clone();
        w1.push(rand_rot(&mut rng));
        w1.push(rand_boost(&mut rng, 200, 200));
        let mut w2 = base.clone();
        w2.push(rand_boost(&mut rng, 200, 200));
        let db = frames::distance(&w1, &w2, M, 1e-12, 1 << 15);
        let h1 = frames::distance(&[], &w1, M, 1e-12, 1 << 15);
        let h2 = frames::distance(&[], &w2, M, 1e-12, 1 << 15);
        let theta: f64 = 0.25;
        let obs = |d: f64, a: f64, b: f64| match logd::cosh_warp(d.ln(), a, b, 0.0, theta.ln()) {
            LogObs::HalfAngle(v) => v,
            _ => f64::NAN,
        };
        let (llo, lhi) = (obs(db.lo, h1.lo, h2.lo), obs(db.hi, h1.hi, h2.hi));
        coupled.push(json!({"depth": depth, "d_base": cert_json(db), "h1": h1.lo, "h2": h2.lo, "half_angle_L": [llo, lhi],
            "ln_D": [logd::ln_distance(llo), logd::ln_distance(lhi)]}));
    }
    tight.sort_by(|a, b| a.total_cmp(b));
    json!({"deep_words": deep, "below_precision_sensitivity": silent, "agreement_is_not_a_certificate": agreement,
        "intrinsic_envelope": {"trials": trials, "envelope_violations": env_fail, "naive_sum_violations": naive_fail,
            "worst_actual_over_naive": worst_naive, "median_envelope_over_actual": tight.get(tight.len()/2)},
        "coupling_to_cosh_warp": coupled})
}

fn word_json(w: &[XGen]) -> Value {
    Value::Array(
        w.iter()
            .map(|g| match g {
                XGen::Boost { num, den } => json!({"boost": num, "den": den}),
                XGen::Rot { i, j, a, b } => json!({"rot": [i, j, a, b]}),
            })
            .collect(),
    )
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let seed: u64 = args.get(3).map_or(20261213, |s| s.parse().unwrap());
    let mut reference = vec![];
    let certs = certificates(seed);
    let logs = log_observations(&mut reference);
    let coupling = frame_coupling(seed ^ 0xA5A5, &mut reference);
    let out = json!({"seed": seed, "certificates": certs, "log_observations": logs, "frame_coupling": coupling});
    fs::write(&args[1], serde_json::to_string_pretty(&out).unwrap()).unwrap();
    fs::write(&args[2], serde_json::to_string(&Value::Array(reference)).unwrap()).unwrap();
    println!("ok");
}
