//! R04-D: exact and noisy frame compatibility, cycle audits, fault localisation and holonomy.
//! Usage: r04d <out.json> [seed]

use num_traits::{Signed, Zero};
use serde_json::{json, Value};
use std::time::Instant;
use thist_gf04::rng::Rng;
use thist_gf05::cycle::*;
use thist_gf05::lorentz::float as fl;
use thist_gf05::lorentz::*;

fn exact_alignment(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for m in [2usize, 3, 5, 8] {
        for r in 1..=m + 1 {
            let (mut fail, mut max_mirrors, mut ambiguity_ok, mut proper_ok, mut det_parity_ok) = (0u32, 0, true, true, true);
            let trials = 20;
            let (mut proper_found, mut us) = (0u32, 0.0);
            for trial in 0..trials {
                // r independent points, then dependent ones on the geodesic span are not needed: repeat a basis point.
                let mut x: Vec<Vector> = Vec::new();
                while x.len() < r {
                    let p = random_point(m, &mut rng);
                    x.push(p);
                    if rank(&x, m + 1) < x.len() {
                        x.pop();
                    }
                }
                x.push(x[0].clone());
                let truth = Isometry::random(m, 1 + (trial as usize % (m + 3)), &mut rng);
                let y: Vec<Vector> = x.iter().map(|p| truth.apply(p)).collect();
                let t = Instant::now();
                let a = align(&x, &y).expect("images of an isometry are compatible");
                us += t.elapsed().as_secs_f64() * 1e6;
                let f = a.map.matrix(m + 1);
                fail += (x.iter().zip(&y).any(|(x, y)| &a.map.apply(x) != y) || !f.is_lorentz() || !f.0[0][0].is_positive()) as u32;
                max_mirrors = max_mirrors.max(a.map.mirrors.len());
                ambiguity_ok &= a.rank == r && a.unresolved == m + 1 - r;
                det_parity_ok &= (f.determinant() > Q::zero()) == a.map.proper();
                // A proper solution must exist unless the unique map is improper.
                let must_exist = r <= m || truth.proper();
                proper_ok &= a.proper.is_some() == must_exist;
                if let Some(p) = a.proper {
                    proper_found += 1;
                    proper_ok &= x.iter().zip(&y).all(|(x, y)| &p.apply(x) == y) && p.matrix(m + 1).determinant() > Q::zero();
                }
                if r == m + 1 {
                    // Unique: the construction must return the generating map itself.
                    fail += (f != truth.matrix(m + 1)) as u32;
                }
            }
            rows.push(json!({"m": m, "rank": r, "unresolved_dimension": m + 1 - r, "trials": trials, "failures": fail,
                             "max_reflections": max_mirrors, "rank_and_ambiguity_correct": ambiguity_ok,
                             "determinant_equals_parity": det_parity_ok, "proper_existence_correct": proper_ok,
                             "proper_solutions": proper_found, "mean_us": us / trials as f64}));
        }
    }
    // Refusals.
    let mut r = Rng::new(seed ^ 9);
    let x: Vec<Vector> = (0..4).map(|_| random_point(3, &mut r)).collect();
    let g = Isometry::random(3, 2, &mut r);
    let good: Vec<Vector> = x.iter().map(|p| g.apply(p)).collect();
    let mut moved = good.clone();
    moved[2] = g.apply(&random_point(3, &mut r));
    let mut swapped = good.clone();
    swapped.swap(1, 3);
    let mut off = good.clone();
    off[0][1] += q(1, 1000);
    // A configuration with a symmetry: a wrong correspondence that is still an isometry cannot be detected.
    let sym: Vec<Vector> = [[q(1, 3), q(0, 1)], [q(-1, 3), q(0, 1)], [q(0, 1), q(1, 2)]].iter().map(|p| from_ball(p)).collect();
    let mirrored = vec![sym[1].clone(), sym[0].clone(), sym[2].clone()];
    let refusal = |a: &[Vector], b: &[Vector]| align(a, b).err().map(|e| format!("{e:?}"));
    json!({"rows": rows, "moved_landmark": refusal(&x, &moved), "swapped_correspondence": refusal(&x, &swapped),
           "off_hyperboloid": refusal(&x, &off),
           "symmetric_wrong_correspondence_accepted": align(&sym, &mirrored).is_ok()})
}

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(f64::total_cmp);
    v[v.len() / 2]
}

fn conditioning(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let methods = [
        "naive_linear", "reflections_fp64", "anchored_procrustes", "centroid_procrustes", "refined", "reflections_pivoted",
    ];
    let radii = [0.0, 1.0, 3.0];
    let mut rows = Vec::new();
    for noise in [1e-12, 1e-6] {
        for sep in [1.0, 1e-1, 1e-2, 1e-3, 1e-4, 1e-5, 1e-6] {
            for k in [5usize, 16] {
                let trials = 60;
                let mut err = vec![Vec::new(); methods.len()];
                let mut defect = vec![Vec::new(); methods.len()];
                let mut held = vec![vec![Vec::new(); radii.len()]; methods.len()];
                for _ in 0..trials {
                    let centre = fl::exp(fl::unit3(&mut rng).map(|c| c * 0.5));
                    let place = fl::boost(&centre);
                    let x: Vec<fl::V> =
                        (0..k).map(|_| fl::apply(&place, &fl::exp(fl::unit3(&mut rng).map(|c| c * sep * (0.25 + rng.f()))))).collect();
                    let shift = fl::exp(fl::unit3(&mut rng).map(|c| c * rng.f()));
                    let turn = fl::rotation(&fl::rotation_from(fl::unit3(&mut rng).map(|c| c * 3.0 * rng.f())));
                    let truth = fl::mul(&fl::boost(&shift), &turn);
                    // Noise on the manifold: move each target by a tangent Gaussian.
                    let y: Vec<fl::V> = x
                        .iter()
                        .map(|p| {
                            let q = fl::apply(&truth, p);
                            let d = [fl::gauss(&mut rng), fl::gauss(&mut rng), fl::gauss(&mut rng)].map(|c| c * noise);
                            fl::apply(&fl::boost(&q), &fl::exp(d))
                        })
                        .collect();
                    let (cx, cy) = (fl::centroid(&x), fl::centroid(&y));
                    let naive = fl::naive(&x, &y).unwrap_or_else(fl::identity);
                    let centred = fl::procrustes(&x, &y, &cx, &cy);
                    let maps = [
                        naive,
                        fl::mirrors(&x, &y),
                        fl::procrustes(&x, &y, &x[0], &y[0]),
                        centred,
                        fl::refine(centred, &x, &y, 8),
                        // Noise floor: ten times the injected noise, plus rounding.
                        fl::mirrors_pivoted(&x, &y, 10.0 * noise + 1e-14),
                    ];
                    let probes: Vec<Vec<fl::V>> = radii
                        .iter()
                        .map(|&r| {
                            (0..8)
                                .map(|_| {
                                    let radius = if r == 0.0 { sep } else { r };
                                    fl::apply(&place, &fl::exp(fl::unit3(&mut rng).map(|c| c * radius)))
                                })
                                .collect()
                        })
                        .collect();
                    let size = truth.iter().flatten().map(|v| v * v).sum::<f64>().sqrt();
                    for (i, f) in maps.iter().enumerate() {
                        let d = f.iter().flatten().zip(truth.iter().flatten()).map(|(a, b)| (a - b) * (a - b)).sum::<f64>();
                        err[i].push(d.sqrt() / size);
                        defect[i].push(fl::defect(f));
                        for (j, zs) in probes.iter().enumerate() {
                            let e = zs
                                .iter()
                                .map(|z| fl::dist(&fl::project(fl::apply(f, z)), &fl::apply(&truth, z)))
                                .sum::<f64>()
                                / zs.len() as f64;
                            held[i][j].push(e);
                        }
                    }
                }
                for (i, name) in methods.iter().enumerate() {
                    rows.push(json!({
                        "noise": noise, "separation": sep, "landmarks": k, "method": name,
                        "matrix_error_median": median(err[i].clone()),
                        "isometry_defect_median": median(defect[i].clone()),
                        "held_out_at_cluster": median(held[i][0].clone()),
                        "held_out_at_radius_1": median(held[i][1].clone()),
                        "held_out_at_radius_3": median(held[i][2].clone()),
                    }));
                }
            }
        }
    }
    json!(rows)
}

fn vector(v: &[i64]) -> Vector {
    v.iter().map(|&a| q(a, 1)).collect()
}

/// The three defect families of the study, as exact isometries of H^3.
fn defects() -> Vec<(&'static str, Matrix)> {
    let reflection = Isometry { mirrors: vec![vector(&[0, 1, 0, 0])] };
    let rotation = Isometry { mirrors: vec![vector(&[0, 1, 0, 0]), vector(&[0, 1, 1, 0])] };
    let boost = Isometry { mirrors: vec![vector(&[0, 1, 0, 0]), vector(&[1, 3, 0, 0])] };
    vec![("reflection", reflection.matrix(4)), ("rotation", rotation.matrix(4)), ("boost", boost.matrix(4))]
}

fn network(frames: usize, chords: usize, rng: &mut Rng) -> (Vec<Edge>, Vec<Matrix>) {
    let gauge: Vec<Matrix> = (0..frames).map(|_| Isometry::random(3, 2, rng).matrix(4)).collect();
    let mut ends: Vec<(usize, usize)> = (1..frames).map(|v| (rng.below(v), v)).collect();
    while ends.len() < frames - 1 + chords {
        let (a, b) = (rng.below(frames), rng.below(frames));
        if a != b {
            ends.push((a, b));
        }
    }
    let edges = ends
        .iter()
        .map(|&(u, v)| Edge { u, v, g: gauge[u].lorentz_inverse().mul(&gauge[v]) })
        .collect();
    (edges, gauge)
}

fn cycles(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for (frames, chords) in [(8usize, 2usize), (32, 8), (128, 32)] {
        let (edges, _) = network(frames, chords, &mut rng);
        let t = Instant::now();
        let clean = audit(frames, &edges);
        let ms = t.elapsed().as_secs_f64() * 1e3;
        let ends: Vec<_> = edges.iter().map(|e| (e.u, e.v)).collect();
        let f = forest(frames, &ends);
        let mut injected = Vec::new();
        for (name, d) in defects() {
            for place in ["chord", "tree_edge"] {
                let e = if place == "chord" {
                    f.chords[rng.below(f.chords.len())]
                } else {
                    // A tree edge that some cycle uses.
                    let sig = f.signatures(&ends);
                    let used: Vec<usize> = (0..edges.len()).filter(|&e| !f.chords.contains(&e) && !sig[e].is_empty()).collect();
                    used[rng.below(used.len())]
                };
                let mut bad = edges.clone();
                bad[e].g = bad[e].g.mul(&d);
                let a = audit(frames, &bad);
                let origin = vector(&[1, 0, 0, 0]);
                let violated: Vec<usize> = a.witnesses.iter().map(|w| w.0).collect();
                let suspects = f.suspects(&ends, &violated);
                injected.push(json!({
                    "defect": name, "place": place, "witnesses": a.witnesses.len(),
                    "seen_by_determinant": a.witnesses.iter().any(|w| w.1.determinant() < Q::zero()),
                    "seen_by_origin_point": a.witnesses.iter().any(|w| w.1.apply(&origin) != origin),
                    "seen_by_full_residual": !a.witnesses.is_empty(),
                    "suspect_edges": suspects.len(), "true_edge_among_suspects": suspects.contains(&e),
                }));
            }
        }
        rows.push(json!({"frames": frames, "chords": clean.chords, "components": clean.components,
                         "consistent_witnesses": clean.witnesses.len(), "audit_ms": ms, "max_gauge_bits": clean.max_bits,
                         "injected": injected}));
    }
    // Long path: exact arithmetic keeps a 200-edge loop exactly closed, at a growth cost.
    let (mut edges, gauge) = network(200, 0, &mut rng);
    for e in edges.iter_mut() {
        let (u, v) = (e.v - 1, e.v);
        *e = Edge { u, v, g: gauge[u].lorentz_inverse().mul(&gauge[v]) };
    }
    edges.push(Edge { u: 199, v: 0, g: gauge[199].lorentz_inverse().mul(&gauge[0]) });
    let t = Instant::now();
    let long = audit(200, &edges);
    let long = json!({"frames": 200, "witnesses": long.witnesses.len(), "max_gauge_bits": long.max_bits,
                      "audit_ms": t.elapsed().as_secs_f64() * 1e3});
    // Disconnected components are reported, not joined.
    let (mut a, _) = network(5, 1, &mut rng);
    let (b, _) = network(4, 1, &mut rng);
    a.extend(b.into_iter().map(|e| Edge { u: e.u + 5, v: e.v + 5, g: e.g }));
    let comp = audit(9, &a);
    json!({"networks": rows, "long_loop": long, "two_components": {"components": comp.components,
           "witnesses": comp.witnesses.len()}})
}

/// Every single-edge fault on random transition graphs: suspects against series classes found by exhaustion.
fn localisation(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let d = defects();
    let (mut faults, mut unique, mut silent, mut mismatch, mut bridges, mut graphs) = (0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
    for _ in 0..60 {
        let frames = 4 + rng.below(9);
        let chords = 1 + rng.below(8);
        let (edges, _) = network(frames, chords, &mut rng);
        let ends: Vec<_> = edges.iter().map(|e| (e.u, e.v)).collect();
        let f = forest(frames, &ends);
        let classes = series_classes(frames, &ends);
        graphs += 1;
        for e in 0..edges.len() {
            let mut bad = edges.clone();
            bad[e].g = bad[e].g.mul(&d[rng.below(3)].1);
            let violated: Vec<usize> = audit(frames, &bad).witnesses.iter().map(|w| w.0).collect();
            faults += 1;
            let class = classes.iter().find(|c| c.contains(&e));
            match class {
                None => {
                    bridges += 1;
                    mismatch += !violated.is_empty() as u64;
                    silent += violated.is_empty() as u64;
                }
                Some(c) => {
                    let mut s = f.suspects(&ends, &violated);
                    s.sort_unstable();
                    mismatch += (&s != c) as u64;
                    unique += (s.len() == 1) as u64;
                }
            }
        }
    }
    // Two faults can cancel: a two-edge path closing on itself, corrupted by a defect and its inverse.
    let id = Matrix::identity(4);
    let boost = d[2].1.clone();
    let tri = |a: Matrix, b: Matrix| {
        vec![Edge { u: 0, v: 1, g: a }, Edge { u: 1, v: 2, g: b }, Edge { u: 0, v: 2, g: id.clone() }]
    };
    let cancel = audit(3, &tri(boost.clone(), boost.lorentz_inverse())).witnesses.len();
    json!({"graphs": graphs, "single_faults": faults, "on_bridges_and_silent": silent, "bridges": bridges,
           "uniquely_localised": unique, "suspect_set_differs_from_series_class": mismatch,
           "witnesses_for_two_cancelling_faults": cancel})
}

/// Underdetermined overlaps and legitimate holonomy.
fn not_contradictions() -> Value {
    // Three charts share one landmark at the origin: each transition is free up to rotations about it.
    let rot = |a: [i64; 4], b: [i64; 4]| Isometry { mirrors: vec![vector(&a), vector(&b)] }.matrix(4);
    let chosen = vec![
        Edge { u: 0, v: 1, g: rot([0, 1, 0, 0], [0, 1, 1, 0]) },
        Edge { u: 1, v: 2, g: rot([0, 0, 1, 0], [0, 0, 1, 1]) },
        Edge { u: 0, v: 2, g: Matrix::identity(4) },
    ];
    let origin = vector(&[1, 0, 0, 0]);
    let every_edge_meets_the_landmark_contract = chosen.iter().all(|e| e.g.apply(&origin) == origin);
    let arbitrary = audit(3, &chosen).witnesses.len();
    let consistent: Vec<Edge> = chosen.iter().map(|e| Edge { u: e.u, v: e.v, g: Matrix::identity(4) }).collect();
    // Transport around a geodesic triangle: the composition is a rotation by the area (angle defect).
    let mut triangles = Vec::new();
    for side in [0.1, 0.5, 1.0, 2.0] {
        let p = [fl::exp([0.0, 0.0, 0.0]), fl::exp([side, 0.0, 0.0]), fl::exp([0.0, side, 0.0])];
        let transvect = |a: &fl::V, b: &fl::V| {
            // Boost along the geodesic from a to b: conjugate the boost at a.
            let ba = fl::boost(a);
            let local = fl::apply(&fl::inverse(&ba), b);
            fl::mul(&ba, &fl::mul(&fl::boost(&local), &fl::inverse(&ba)))
        };
        let loopback = fl::mul(&transvect(&p[2], &p[0]), &fl::mul(&transvect(&p[1], &p[2]), &transvect(&p[0], &p[1])));
        let trace = loopback[1][1] + loopback[2][2] + loopback[3][3];
        let angle = ((trace - 1.0) / 2.0).clamp(-1.0, 1.0).acos();
        let corner = |a: usize, b: usize, c: usize| {
            let at = fl::inverse(&fl::boost(&p[a]));
            let (u, v) = (fl::log(&fl::apply(&at, &p[b])), fl::log(&fl::apply(&at, &p[c])));
            let dot: f64 = (0..3).map(|i| u[i] * v[i]).sum();
            let n = |w: [f64; 3]| w.iter().map(|c| c * c).sum::<f64>().sqrt();
            (dot / (n(u) * n(v))).clamp(-1.0, 1.0).acos()
        };
        let area = std::f64::consts::PI - corner(0, 1, 2) - corner(1, 2, 0) - corner(2, 0, 1);
        let origin_moved = fl::dist(&fl::project(fl::apply(&loopback, &p[0])), &p[0]);
        triangles.push(json!({"leg": side, "loop_rotation_angle": angle, "triangle_area": area, "origin_displacement": origin_moved}));
    }
    json!({"single_landmark": {"each_edge_meets_contract": every_edge_meets_the_landmark_contract,
           "witnesses_for_arbitrary_choice": arbitrary, "witnesses_for_another_admissible_choice": audit(3, &consistent).witnesses.len()},
           "holonomy": triangles})
}

fn main() {
    let mut args = std::env::args().skip(1);
    let out = args.next().expect("output path");
    let seed: u64 = args.next().map_or(0x0D26_1213, |s| s.parse().expect("seed"));
    let v = json!({
        "seed": seed,
        "exact": exact_alignment(seed),
        "conditioning": conditioning(seed ^ 1),
        "cycles": cycles(seed ^ 2),
        "localisation": localisation(seed ^ 3),
        "not_contradictions": not_contradictions(),
    });
    std::fs::write(&out, serde_json::to_string_pretty(&v).unwrap()).unwrap();
    println!("written {out}");
}
