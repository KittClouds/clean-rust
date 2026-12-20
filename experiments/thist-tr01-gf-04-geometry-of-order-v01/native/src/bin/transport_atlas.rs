//! R03-D: fixed-origin and co-moving-origin order under isometries, dependency invalidation, region transport,
//! local repair and cross-chart origins. All cone verdicts here are exact rational.
//! usage: transport_atlas <out_dir>

use std::time::Instant;

use num_traits::{One, Signed, ToPrimitive, Zero};
use serde_json::{json, Value};
use thist_gf04::cone::*;
use thist_gf04::invalidate::{check, pairwise_rule_stale, Dependency, Stamp, Verdict};
use thist_gf04::io;
use thist_gf04::oracle::{Forest, NONE};
use thist_gf04::place::*;
use thist_gf04::region::{self, Iso, TransportableOrderRegion, V3};
use thist_gf04::repair::{LaminarBody, RepairError};
use thist_gf04::rng::Rng;

type Q = num_rational::BigRational;
const K04: K = (2, 5);

fn hyp(p: &[Q]) -> V3 {
    let r2 = &p[0] * &p[0] + &p[1] * &p[1];
    let d = Q::one() - &r2;
    [(Q::one() + &r2) / &d, qr(2, 1) * &p[0] / &d, qr(2, 1) * &p[1] / &d]
}
fn disk(x: &V3) -> Vec<Q> {
    let d = Q::one() + &x[0];
    vec![&x[1] / &d, &x[2] / &d]
}
fn act(f: &Iso, p: &[Q]) -> Vec<Q> {
    disk(&f.apply(&hyp(p)))
}
/// A rational isometry: translation by a1 along axis 1 followed by a2 along axis 2.
fn iso(a1: (i64, i64), a2: (i64, i64)) -> Vec<Iso> {
    vec![Iso::boost(1, &qr(a1.0, a1.1)), Iso::boost(2, &qr(a2.0, a2.1))]
}
fn act_all(f: &[Iso], p: &[Q]) -> Vec<Q> {
    f.iter().fold(p.to_vec(), |q, g| act(g, &q))
}

fn counterexample() -> Value {
    let k: K = (1, 10);
    let (o, x, y) = (vec![qr(0, 1), qr(0, 1)], vec![qr(1, 3), qr(0, 1)], vec![qr(2, 3), qr(0, 1)]);
    let f = Iso::boost(1, &qr(-4, 5));
    let (o2, x2, y2) = (act(&f, &o), act(&f, &x), act(&f, &y));
    let s = |q: &Q| q.to_string();
    let n = |v: Obs| format!("{v:?}");
    json!({"k": "1/10", "x": "1/3", "y": "2/3", "a": "-4/5", "x_after": s(&x2[0]), "y_after": s(&y2[0]), "origin_after": s(&o2[0]),
        "cosh_d_before": s(&cosh_q(&x, &y).unwrap()), "cosh_d_after": s(&cosh_q(&x2, &y2).unwrap()),
        "fixed_origin_before": {"x_to_y": n(c6_exact(&o, &x, &y, k)), "y_to_x": n(c6_exact(&o, &y, &x, k))},
        "fixed_origin_after": {"x_to_y": n(c6_exact(&o, &x2, &y2, k)), "y_to_x": n(c6_exact(&o, &y2, &x2, k))},
        "co_moving_origin_after": {"x_to_y": n(c6_exact(&o2, &x2, &y2, k)), "y_to_x": n(c6_exact(&o2, &y2, &x2, k))}})
}

fn rational_points(f: &Forest, placement: &str) -> Vec<Vec<Q>> {
    let pts: Vec<Vec<f64>> = match placement {
        "distance_first" => distance_first(f, 2, 2.0),
        _ => cap_points(f, &cone_arc(f, K04, 0.05, 0.95, true), K04),
    };
    pts.iter().map(|p| qpoint(&poincare_of(p))).collect()
}

fn verdicts(o: &[Q], p: &[Vec<Q>], f: &Forest) -> Vec<bool> {
    let n = f.len();
    let mut v = vec![false; n * n];
    for x in 1..n {
        for y in 0..n {
            if x != y {
                v[x * n + y] = c6_exact(o, &p[x], &p[y], K04).accepts();
            }
        }
    }
    v
}

/// The 40-node subtree experiment, exact: a rational isometry moves one top-level subtree of the ternary tree.
fn subtree_motion() -> Value {
    let f = io::forest(io::kary(3, 4));
    let n = f.len();
    let origin_q = vec![qr(0, 1), qr(0, 1)];
    let s = f.children[0][0];
    let moved: Vec<bool> = {
        let mut m = vec![false; n];
        f.subtree(s).iter().for_each(|&v| m[v] = true);
        m
    };
    // Translations, plus a rotation about the origin (which fixes O) and a large translation.
    let rotation = {
        let z = || qr(0, 1);
        Iso([[qr(1, 1), z(), z()], [z(), qr(-3, 5), qr(-4, 5)], [z(), qr(4, 5), qr(-3, 5)]])
    };
    let isos: Vec<(&str, Vec<Iso>, bool)> = vec![
        ("translate 1/5", iso((1, 5), (0, 1)), false),
        ("translate -1/3,1/7", iso((-1, 3), (1, 7)), false),
        ("translate 1/50,1/50", iso((1, 50), (1, 50)), false),
        ("translate 1/2,-1/4", iso((1, 2), (-1, 4)), false),
        ("translate 9/10,1/10", iso((9, 10), (1, 10)), false),
        ("rotation cos -3/5 about origin", vec![rotation], true),
    ];
    let mut out = Vec::new();
    for placement in ["distance_first", "cone_arc"] {
        let p = rational_points(&f, placement);
        let before = verdicts(&origin_q, &p, &f);
        for (i, (iso_name, g, fixes_origin)) in isos.iter().enumerate() {
            let q: Vec<Vec<Q>> = (0..n).map(|v| if moved[v] { act_all(g, &p[v]) } else { p[v].clone() }).collect();
            let after = verdicts(&origin_q, &q, &f);
            let o2 = act_all(g, &origin_q);
            // An isometry that fixes O may also be recorded as moving the origin (stabiliser refinement).
            let (mut stab_invalidated, mut stab_omitted) = (0u64, 0u64);
            let (mut internal, mut external, mut crossing, mut internal_pairs, mut comoving) = (0u64, 0u64, 0u64, 0u64, 0u64);
            let (mut omitted, mut unnecessary, mut invalidated, mut pair_omitted, mut pair_invalidated, mut distances_changed) = (0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
            let stamp = |v: usize, m: bool| Stamp { motion: if m && moved[v] { i as u64 + 1 } else { 0 }, revision: 0 };
            for x in 1..n {
                for y in 0..n {
                    if x == y {
                        continue;
                    }
                    let changed = before[x * n + y] != after[x * n + y];
                    match (moved[x], moved[y]) {
                        (true, true) => {
                            internal_pairs += 1;
                            internal += changed as u64;
                            comoving += (c6_exact(&o2, &q[x], &q[y], K04).accepts() != before[x * n + y]) as u64;
                            distances_changed += (cosh_q(&q[x], &q[y]) != cosh_q(&p[x], &p[y])) as u64;
                        }
                        (false, false) => external += changed as u64,
                        _ => crossing += changed as u64,
                    }
                    let base = Dependency { origin: Stamp { motion: 0, revision: 0 }, apex: stamp(x, false), target: stamp(y, false), k_revision: 1, contract_revision: 1 };
                    let now = Dependency { apex: stamp(x, true), target: stamp(y, true), ..base };
                    let stale = matches!(check(&base, &now), Verdict::Stale(_));
                    invalidated += stale as u64;
                    omitted += (changed && !stale) as u64;
                    unnecessary += (stale && !changed) as u64;
                    if *fixes_origin {
                        // O is fixed by F, so it may be recorded as having undergone whichever motion both
                        // endpoints share.
                        let moved_origin = if moved[x] == moved[y] { Dependency { origin: now.apex, ..now } } else { now };
                        let st = matches!(check(&base, &moved_origin), Verdict::Stale(_));
                        stab_invalidated += st as u64;
                        stab_omitted += (changed && !st) as u64;
                    }
                    let ps = pairwise_rule_stale(&base, &now);
                    pair_invalidated += ps as u64;
                    pair_omitted += (changed && !ps) as u64;
                }
            }
            out.push(json!({"placement": placement, "isometry": iso_name,
                "origin_stabiliser_rule": if *fixes_origin { json!({"invalidated": stab_invalidated, "omitted_changes": stab_omitted}) } else { Value::Null },
                "moved_nodes": moved.iter().filter(|&&m| m).count(), "internal_directed_pairs": internal_pairs,
                "changed_internal_fixed_origin": internal, "changed_crossing": crossing, "changed_external": external,
                "changed_internal_co_moving_origin": comoving, "internal_exact_distances_changed": distances_changed,
                "order_invalidator": {"invalidated": invalidated, "omitted_changes": omitted, "unnecessary": unnecessary},
                "pairwise_distance_rule": {"invalidated": pair_invalidated, "omitted_changes": pair_omitted}}));
        }
    }
    Value::Array(out)
}

/// Repeated mixed motion on 40 nodes: active subtree moves, passive frame changes and lone origin moves. A
/// verdict cache is refreshed only where the invalidator says so and compared with a full recomputation.
fn mixed_motion(seed: u64) -> Value {
    let f = io::forest(io::kary(3, 3));
    let n = f.len();
    let mut p = rational_points(&f, "cone_arc");
    let mut o = vec![qr(0, 1), qr(0, 1)];
    let mut cache = verdicts(&o, &p, &f);
    let zero = Stamp { motion: 0, revision: 0 };
    let mut pos = vec![zero; n];
    let mut ost = zero;
    let mut recorded: Vec<Dependency> = (0..n * n)
        .map(|i| Dependency { origin: zero, apex: pos[i / n], target: pos[i % n], k_revision: 1, contract_revision: 1 })
        .collect();
    let mut rng = Rng::new(seed);
    let (mut recomputed, mut total, mut wrong, mut steps) = (0u64, 0u64, 0u64, Vec::new());
    for step in 0..24u64 {
        let a = (1 + rng.below(3) as i64, 17 + rng.below(9) as i64);
        let g = iso((if rng.below(2) == 0 { a.0 } else { -a.0 }, a.1), (1, 23 + rng.below(9) as i64));
        let tag = 1000 + step * step * step + 7 * step;
        let kind = ["active_subtree", "passive_frame", "origin_only", "active_subtree"][rng.below(4)];
        match kind {
            "active_subtree" => {
                for v in f.subtree(1 + rng.below(n - 1)) {
                    p[v] = act_all(&g, &p[v]);
                    pos[v].motion = pos[v].motion.wrapping_add(tag);
                }
            }
            "passive_frame" => {
                for v in 0..n {
                    p[v] = act_all(&g, &p[v]);
                    pos[v].motion = pos[v].motion.wrapping_add(tag);
                }
                o = act_all(&g, &o);
                ost.motion = ost.motion.wrapping_add(tag);
            }
            _ => {
                o = act_all(&g, &o);
                ost.motion = ost.motion.wrapping_add(tag);
            }
        }
        let fresh = verdicts(&o, &p, &f);
        let mut stale_now = 0u64;
        for x in 1..n {
            for y in 0..n {
                if x == y {
                    continue;
                }
                let i = x * n + y;
                let now = Dependency { origin: ost, apex: pos[x], target: pos[y], k_revision: 1, contract_revision: 1 };
                total += 1;
                if check(&recorded[i], &now) != Verdict::Valid {
                    cache[i] = fresh[i];
                    recorded[i] = now;
                    stale_now += 1;
                }
                wrong += (cache[i] != fresh[i]) as u64;
            }
        }
        recomputed += stale_now;
        steps.push(json!({"step": step, "kind": kind, "recomputed": stale_now}));
    }
    json!({"seed": seed, "nodes": n, "observations_checked": total, "recomputed": recomputed, "cache_disagreements_after_refresh": wrong, "steps": steps})
}

/// Half-space regions moved with a common rational isometry.
fn region_transport() -> Value {
    let f = io::forest(io::kary(3, 3));
    let n = f.len();
    let iv = laminar(&f, 1);
    let regions: Vec<TransportableOrderRegion> = (0..n)
        .map(|v| TransportableOrderRegion { node: v, normal: region::normal_of_interval(&qr(iv[v].0, 1), &qr(iv[v].1, 1)), generation: 0 })
        .collect();
    let anchors: Vec<V3> = iv.iter().map(|&(l, r)| region::point(&qr(l + r, 2), &qr(r - l, 2))).collect();
    let s = f.children[0][1];
    let moved: Vec<bool> = {
        let mut m = vec![false; n];
        f.subtree(s).iter().for_each(|&v| m[v] = true);
        m
    };
    let mut out = Vec::new();
    for (a1, a2) in [((1i64, 5i64), (0i64, 1i64)), ((-1, 3), (1, 7)), ((3, 4), (1, 3))] {
        let g = iso(a1, a2);
        let apply = |x: &V3| g.iter().fold(x.clone(), |v, h| h.apply(&v));
        let mut moved_regions = regions.clone();
        let mut moved_anchors = anchors.clone();
        for v in 0..n {
            if moved[v] {
                for h in &g {
                    moved_regions[v].transport(h);
                }
                moved_anchors[v] = apply(&anchors[v]);
            }
        }
        let (mut internal, mut internal_changed, mut member_changed, mut external_changed, mut crossing_changed) = (0u64, 0u64, 0u64, 0u64, 0u64);
        let mut sibling = [0u64; 3];
        for x in 0..n {
            for y in 0..n {
                if x == y {
                    continue;
                }
                let before = regions[x].holds(&regions[y]);
                let after = moved_regions[x].holds(&moved_regions[y]);
                match (moved[x], moved[y]) {
                    (true, true) => {
                        internal += 1;
                        internal_changed += (before != after) as u64;
                        member_changed += (region::member(&regions[x].normal, &anchors[y]) != region::member(&moved_regions[x].normal, &moved_anchors[y])) as u64;
                    }
                    (false, false) => external_changed += (before != after) as u64,
                    _ => crossing_changed += (before != after) as u64,
                }
            }
        }
        // Relation of the moved root region with its former siblings: nested, disjoint or overlapping.
        for &c in &f.children[0] {
            if c != s {
                let m = region::mink3(&moved_regions[s].normal, &moved_regions[c].normal);
                let idx = if m >= Q::one() { 0 } else if m <= -Q::one() { 1 } else { 2 };
                sibling[idx] += 1;
            }
        }
        // Attachment check: a transported region is accepted under the old parent only if still contained.
        let parent_region = &moved_regions[0];
        out.push(json!({"isometry": [format!("{}/{}", a1.0, a1.1), format!("{}/{}", a2.0, a2.1)],
            "internal_pairs": internal, "internal_containment_changes": internal_changed, "internal_anchor_membership_changes": member_changed,
            "external_changes": external_changed, "crossing_containment_changes": crossing_changed,
            "moved_root_vs_siblings_nested_disjoint_overlapping": sibling,
            "moved_region_still_attachable_to_old_parent": parent_region.holds(&moved_regions[s])}));
    }
    // Orientation: flipping the normal gives the complementary half-space and breaks containment.
    let flipped = TransportableOrderRegion { node: s, normal: std::array::from_fn(|i| -regions[s].normal[i].clone()), generation: 0 };
    let child = f.children[s][0];
    json!({"cases": out, "orientation": {"correct_normal_holds_child": regions[s].holds(&regions[child]),
        "flipped_normal_holds_child": flipped.holds(&regions[child]),
        "unit_norm_exact": regions.iter().all(|r| region::mink3(&r.normal, &r.normal) == Q::one())}})
}

/// Laminar relocation with the repair transaction, on a small tree with exhaustive exact checks.
fn repair_study(seed: u64, moves: u64) -> Value {
    let f = io::forest(io::kary(3, 4));
    let n = f.len();
    let mut body = LaminarBody::new(&f, &laminar(&f, 1));
    let mut rng = Rng::new(seed);
    let (mut done, mut cycles, mut rolled, mut moved_nodes, mut violations, mut stale_wrong, mut sibling_refusals) = (0u64, 0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
    let mut trace = Vec::new();
    let mut first_f64_collapse: Option<u64> = None;
    let mut repair_s = 0.0;
    while done < moves {
        let (s, p) = (1 + rng.below(n - 1), rng.below(n));
        let before_iv = body.iv.clone();
        let before_parent = body.parent.clone();
        match body.reparent(s, p) {
            Ok(()) => {}
            Err(RepairError::CycleRefused) => {
                cycles += 1;
                continue;
            }
            Err(_) => continue,
        }
        sibling_refusals += matches!(body.observe(0, 1), Err(RepairError::PendingRepair)) as u64;
        // What the unrepaired geometry would answer against the new graph.
        if done < 20 {
            let g = io::forest(body.parent.clone());
            for x in 0..n {
                for y in 0..n {
                    if x != y {
                        let geo = before_iv[x].0 < before_iv[y].0 && before_iv[y].1 < before_iv[x].1;
                        stale_wrong += (geo != g.is_ancestor(x, y)) as u64;
                    }
                }
            }
        }
        let inject = done % 25 == 24;
        let t = Instant::now();
        let r = body.repair(if inject { Some(1.min(n)) } else { None });
        repair_s += t.elapsed().as_secs_f64();
        match r {
            Ok(m) => moved_nodes += m as u64,
            Err(RepairError::InjectedFailure) => {
                rolled += 1;
                violations += (body.iv != before_iv || body.parent != before_parent) as u64;
            }
            // Single-node subtrees finish before the injection point and commit normally.
            Err(e) => panic!("repair failed: {e:?}"),
        }
        done += 1;
        if done % (moves / 20).max(1) == 0 {
            let g = io::forest(body.parent.clone());
            for x in 0..n {
                for y in 0..n {
                    if x != y {
                        violations += (body.observe(x, y).unwrap() != g.is_ancestor(x, y)) as u64;
                    }
                }
            }
            // The same intervals read through FP64 endpoints.
            let fp: Vec<(f64, f64)> = body.iv.iter().map(|(l, r)| (l.to_f64().unwrap_or(f64::NAN), r.to_f64().unwrap_or(f64::NAN))).collect();
            let mut bad = 0u64;
            for x in 0..n {
                for y in 0..n {
                    if x != y {
                        bad += ((fp[x].0 < fp[y].0 && fp[y].1 < fp[x].1) != g.is_ancestor(x, y)) as u64;
                    }
                }
            }
            if bad > 0 && first_f64_collapse.is_none() {
                first_f64_collapse = Some(done);
            }
            trace.push(json!({"moves": done, "max_bits": body.max_bits(), "fp64_endpoint_errors": bad}));
        }
    }
    json!({"seed": seed, "nodes": n, "moves": done, "cycle_refusals": cycles, "injected_rollbacks": rolled,
        "nodes_retransported": moved_nodes, "full_rebuild_nodes_equivalent": n as u64 * done,
        "mean_repair_us": repair_s * 1e6 / done as f64, "violations": violations,
        "observations_refused_while_pending": sibling_refusals, "stale_geometry_wrong_answers_first_20_moves": stale_wrong,
        "first_move_with_fp64_endpoint_error": first_f64_collapse, "trace": trace})
}

/// The cone body after relocation: give the moved subtree new product-order labels (insert as first child).
fn cone_label_repair(seed: u64, moves: u64) -> Value {
    let f = io::forest(io::kary(3, 4));
    let n = f.len();
    let mut parent = f.parent.clone();
    let mut a: Vec<Q> = f.pre.iter().map(|&v| qr(v as i64, 1)).collect();
    let mut b: Vec<Q> = f.pre_rev.iter().map(|&v| qr(v as i64, 1)).collect();
    let mut rng = Rng::new(seed);
    let (mut done, mut relabelled, mut violations) = (0u64, 0u64, 0u64);
    let mut trace = Vec::new();
    let mut first_fp: Option<u64> = None;
    while done < moves {
        let (s, p) = (1 + rng.below(n - 1), rng.below(n));
        let cur = io::forest(parent.clone());
        if s == p || cur.is_ancestor(s, p) {
            continue;
        }
        let sub = cur.subtree(s);
        let in_sub = |v: usize| sub.contains(&v);
        // a: just after p. b: just after p's remaining block (the largest b among p and its descendants).
        let lo_a = a[p].clone();
        let hi_a = (0..n).filter(|&v| !in_sub(v) && a[v] > lo_a).map(|v| a[v].clone()).min().unwrap_or(&lo_a + Q::one());
        let block: Vec<usize> = cur.subtree(p).into_iter().filter(|&v| !in_sub(v)).collect();
        let lo_b = block.iter().map(|&v| b[v].clone()).max().unwrap();
        let hi_b = (0..n).filter(|&v| !in_sub(v) && b[v] > lo_b).map(|v| b[v].clone()).min().unwrap_or(&lo_b + Q::one());
        for (labels, lo, hi) in [(&mut a, &lo_a, &hi_a), (&mut b, &lo_b, &hi_b)] {
            let mut order = sub.clone();
            order.sort_by(|&u, &v| labels[u].cmp(&labels[v]));
            let step = (hi - lo) / qr(order.len() as i64 + 1, 1);
            for (i, &v) in order.iter().enumerate() {
                labels[v] = lo + &step * qr(i as i64 + 1, 1);
            }
        }
        parent[s] = p;
        relabelled += sub.len() as u64;
        done += 1;
        if done % (moves / 20).max(1) == 0 {
            let g = io::forest(parent.clone());
            let fa: Vec<f64> = a.iter().map(|q| q.to_f64().unwrap_or(f64::NAN)).collect();
            let fb: Vec<f64> = b.iter().map(|q| q.to_f64().unwrap_or(f64::NAN)).collect();
            let mut bad = 0u64;
            for x in 0..n {
                for y in 0..n {
                    if x != y {
                        violations += ((a[x] < a[y] && b[x] < b[y]) != g.is_ancestor(x, y)) as u64;
                        bad += ((fa[x] < fa[y] && fb[x] < fb[y]) != g.is_ancestor(x, y)) as u64;
                    }
                }
            }
            if bad > 0 && first_fp.is_none() {
                first_fp = Some(done);
            }
            let bits = a.iter().chain(&b).map(|q| q.numer().bits().max(q.denom().bits())).max().unwrap();
            trace.push(json!({"moves": done, "max_bits": bits, "fp64_label_errors": bad}));
        }
    }
    json!({"seed": seed, "nodes": n, "moves": done, "nodes_relabelled": relabelled, "violations_exact": violations,
        "first_move_with_fp64_label_error": first_fp, "trace": trace})
}

/// Local origins: each apex judges with its own chart's origin. Search for a transitivity violation.
fn cross_chart(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let k: K = (1, 10);
    let pt = |rng: &mut Rng| {
        let r = rng.f() * 0.9;
        let t = rng.f() * std::f64::consts::TAU;
        vec![qr((r * t.cos() * 1000.0) as i64, 1000), qr((r * t.sin() * 1000.0) as i64, 1000)]
    };
    let o1 = vec![qr(0, 1), qr(0, 1)];
    let o2 = vec![qr(1, 4), qr(1, 10)];
    let pool: Vec<Vec<Q>> = (0..90).map(|_| pt(&mut rng)).collect();
    let inside = |o: &[Q], i: usize, j: usize| i != j && c6_exact(o, &pool[i], &pool[j], k).accepts();
    let n = pool.len();
    let m1: Vec<Vec<bool>> = (0..n).map(|i| (0..n).map(|j| inside(&o1, i, j)).collect()).collect();
    let m2: Vec<Vec<bool>> = (0..n).map(|i| (0..n).map(|j| inside(&o2, i, j)).collect()).collect();
    let (mut mixed_steps, mut violations, mut same_chart_steps, mut same_chart_violations) = (0u64, 0u64, 0u64, 0u64);
    let mut example = Value::Null;
    for x in 0..n {
        for y in 0..n {
            if !m1[x][y] {
                continue;
            }
            for z in 0..n {
                if z == x {
                    continue;
                }
                if m2[y][z] {
                    mixed_steps += 1;
                    if !m1[x][z] {
                        violations += 1;
                        if example.is_null() {
                            let s = |p: &[Q]| format!("({}, {})", p[0], p[1]);
                            example = json!({"o1": s(&o1), "o2": s(&o2), "x": s(&pool[x]), "y": s(&pool[y]), "z": s(&pool[z]),
                                "reading": "y in x's cone by chart 1, z in y's cone by chart 2, z not in x's cone by chart 1"});
                        }
                    }
                }
                if m1[y][z] {
                    same_chart_steps += 1;
                    same_chart_violations += (!m1[x][z]) as u64;
                }
            }
        }
    }
    let _ = (Q::zero().is_negative(), NONE);
    json!({"seed": seed, "points": n, "single_chart": {"two_step": same_chart_steps, "violations": same_chart_violations},
        "two_charts": {"two_step": mixed_steps, "violations": violations}, "exact_example": example})
}

fn main() {
    let out = std::env::args().nth(1).expect("out dir");
    let report = json!({
        "fixed_origin_counterexample": counterexample(),
        "subtree_motion_40_of_121": subtree_motion(),
        "mixed_motion_cache": [mixed_motion(8), mixed_motion(9)],
        "halfspace_transport": region_transport(),
        "laminar_repair": [repair_study(4, 400), repair_study(5, 400)],
        "cone_label_repair": [cone_label_repair(4, 400)],
        "cross_chart_origins": cross_chart(6),
    });
    std::fs::write(format!("{out}/transport-atlas.json"), serde_json::to_string_pretty(&report).unwrap()).unwrap();
    println!("ok");
}
