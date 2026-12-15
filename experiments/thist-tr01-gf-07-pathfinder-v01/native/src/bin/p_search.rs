//! S2-1/S2-2: search anatomy and the stateless search portfolio on synthetic and real admitted populations.
//! usage: p_search <out.json> <seed> <gf02-tree.json> <gemma-spans.phxe1> <set: dev|confirm|quick> [arm,arm,...]
//!
//! For every (population, scale, query): the census of the query's anatomy (computed outside timing) and,
//! for every arm, the minimum wall time over `reps` single-threaded repetitions, its work counters, and
//! whether its ranking equals the exhaustive arm's bit-for-bit.

use serde_json::{json, Value};
use std::collections::HashMap;
use std::hint::black_box;
use thist_gf07::pop::{random_wells, synthetic_query, synthetic_vectors, Field, Pop, Query};
use thist_gf07::real::{read_phxe1, read_tree};
use thist_gf07::route::{excluded, Warp};
use thist_gf07::search::{self, Ctx, Outcome, Work};
use thist_gf07::tree::{binary_tree, random_tree, Tree};
use thist_gf07::util::{angle, normalize_rows, quantiles, timed, Rng};

const DIM: usize = 768;
const W: f64 = 3.0;

struct Spec {
    name: String,
    t: Tree,
    pop: Pop,
    wells: Vec<(u32, f64)>,
    queries: Vec<Query>,
    scales: Vec<f64>,
    reps: usize,
    family: &'static str,
}

fn synthetic(name: &str, t: Tree, kind: &str, wells: usize, nq: usize, anchors: Option<Vec<u32>>, reps: usize, seed: u64) -> Spec {
    let mut rng = Rng::new(seed);
    let n = t.n;
    let (vecs, centres, labels) = synthetic_vectors(n, DIM, kind, &mut rng);
    let pop = Pop::new(DIM, vecs, (0..n as u32).collect(), (0..n as u32).collect(), n);
    let wells = random_wells(&t, wells, 0.25, 2.8, Some((t.preorder[0], 0.25)), &mut rng);
    let anchors = anchors.unwrap_or_else(|| (0..nq).map(|_| rng.below(n) as u32).collect());
    let queries = anchors
        .iter()
        .map(|&p| Query { p, u: synthetic_query(DIM, kind, &centres, labels[p as usize] as usize, &mut rng), k: 10, scope: None })
        .collect();
    Spec { name: name.into(), t, pop, wells, queries, scales: vec![1.0, 0.25, 0.05, 0.01], reps, family: "synthetic" }
}

/// GF02 h0-scale tree with canonical span anchors. identity: "span" (one per occurrence, duplicate contents
/// merged by content hash) or "doc" (469 documents, every span an occurrence of its document).
fn gf02(tree_path: &str, page_path: &str, identity: &str, n_wells: usize, nq: usize, reps: usize, seed: u64) -> Spec {
    let rt = read_tree(tree_path);
    let page = read_phxe1(page_path);
    assert_eq!(page.dim, DIM);
    let row_of: HashMap<u64, usize> = page.ids.iter().enumerate().map(|(i, &id)| (id, i)).collect();
    let mut vecs = Vec::with_capacity(rt.members.len() * DIM);
    let mut node = vec![];
    let mut ident = vec![];
    let mut keys: HashMap<String, u32> = HashMap::new();
    for (nid, v, doc, sha) in &rt.members {
        let r = row_of[nid];
        vecs.extend_from_slice(&page.vecs[r * DIM..(r + 1) * DIM]);
        node.push(*v);
        let key = if identity == "doc" { doc.clone() } else { sha.clone() };
        let next = keys.len() as u32;
        ident.push(*keys.entry(key).or_insert(next));
    }
    normalize_rows(&mut vecs, DIM);
    let t = rt.tree;
    let pop = Pop::new(DIM, vecs, node, ident, t.n);
    let mut rng = Rng::new(seed);
    let wells = random_wells(&t, n_wells, 0.25, 2.8, Some((t.preorder[0], 0.25)), &mut rng);
    // span-anchored queries: a span's own node and anchor; its own identity is not admitted
    let queries = (0..nq)
        .map(|_| {
            let s = rng.below(pop.len());
            let me = pop.ident[s];
            let scope = Some((0..pop.len()).map(|o| pop.ident[o] != me).collect());
            Query { p: pop.node[s], u: pop.row(s).to_vec(), k: 10, scope }
        })
        .collect();
    Spec { name: format!("gf02-{identity}-w{n_wells}"), t, pop, wells, queries, scales: vec![1.0, 0.25, 0.05, 0.01], reps, family: "real" }
}

type ArmFn = fn(&Tree, &Pop, &Field, &Query, &mut Work) -> Outcome;

fn arms() -> Vec<(&'static str, ArmFn)> {
    vec![
        ("exhaustive", search::exhaustive),
        ("scan", search::scan),
        ("relaxed", search::relaxed),
        ("ball", search::ball),
        ("ball_inc", search::ball_inc),
        ("adaptive50", |t, p, f, q, w| search::adaptive(t, p, f, q, 0.5, w).0),
        ("planner02", |t, p, f, q, w| search::planner(t, p, f, q, 0.02, w).0),
        ("planner05", |t, p, f, q, w| search::planner(t, p, f, q, 0.05, w).0),
        ("planner10", |t, p, f, q, w| search::planner(t, p, f, q, 0.10, w).0),
        ("planner25", |t, p, f, q, w| search::planner(t, p, f, q, 0.25, w).0),
        ("grouped4", |t, p, f, q, w| search::grouped(t, p, f, q, 4, w)),
        ("grouped16", |t, p, f, q, w| search::grouped(t, p, f, q, 16, w)),
        ("ta1", |t, p, f, q, w| search::ta(t, p, f, q, 1, 16, w)),
        ("ta8", |t, p, f, q, w| search::ta(t, p, f, q, 8, 16, w)),
        ("ta_adapt", |t, p, f, q, w| search::ta(t, p, f, q, 0, 16, w)),
    ]
}

/// query anatomy against the exact result (outside timing)
fn census(s: &Spec, f: &Field, q: &Query, truth: &Outcome) -> Value {
    let t = &s.t;
    let k = q.k;
    let u = truth.ranking.last().map_or(f64::INFINITY, |x| x.0);
    let mut w = Work::default();
    let cx = Ctx::new(t, &s.pop, f, q, &mut w);
    let dp = t.sssp(q.p);
    let adm: Vec<usize> = (0..s.pop.len()).filter(|&o| q.admits(o)).collect();
    let th: Vec<f64> = adm.iter().map(|&o| angle(&q.u, s.pop.row(o))).collect();
    let cosv: Vec<f64> = th.iter().map(|x| x.cos()).collect();
    let mut ths = th.clone();
    ths.sort_by(|a, b| a.total_cmp(b));
    let ecc = t.eccentricity(q.p) as f64 * f.e;
    let diam = t.diameter() as f64 * f.e;
    let in_ball = adm.iter().filter(|&&o| !excluded(dp[s.pop.node[o] as usize] as f64 * f.e, u)).count();
    let relaxed_surv = adm.iter().zip(&th).filter(|(&o, &x)| !excluded(cx.relaxed(dp[s.pop.node[o] as usize], x, &mut w), u)).count();
    let comp_wells = cx.wells.iter().filter(|x| !excluded(x.3 as f64 * f.e, u)).count();
    // winner anatomy: does the winning value come from the direct route?
    let direct_wins = truth
        .ranking
        .iter()
        .filter(|&&(v, _, o)| {
            let o = o as usize;
            cx.warp.direct(dp[s.pop.node[o] as usize] as f64 * f.e, angle(&q.u, s.pop.row(o))) == v
        })
        .count();
    // seed quality: structural seeds' kth value against the true U
    let mut w2 = Work::default();
    let u_seed = {
        let mut top = search::TopK::new(k, s.pop.n_ident);
        let mut order: Vec<usize> = adm.clone();
        order.sort_by_key(|&o| (dp[s.pop.node[o] as usize], o));
        let mut ids = std::collections::HashSet::new();
        for &o in &order {
            if ids.len() >= k {
                break;
            }
            ids.insert(s.pop.ident[o]);
            let x = cx.theta(o, &mut w2);
            top.offer(cx.exact(o, dp[s.pop.node[o] as usize], x, &mut w2), s.pop.ident[o], o as u32);
        }
        top.u()
    };
    let u_sem = {
        let mut top = search::TopK::new(k, s.pop.n_ident);
        let mut order: Vec<(f64, usize)> = th.iter().cloned().zip(adm.iter().cloned()).collect();
        order.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
        let mut ids = std::collections::HashSet::new();
        for &(x, o) in &order {
            if ids.len() >= k {
                break;
            }
            ids.insert(s.pop.ident[o]);
            top.offer(cx.exact(o, dp[s.pop.node[o] as usize], x, &mut w2), s.pop.ident[o], o as u32);
        }
        top.u()
    };
    let qc = quantiles(cosv, &[0.0, 0.01, 0.5, 0.99, 1.0]);
    json!({"u_k": u, "floor": truth.floor, "margin": truth.floor - u, "ecc": ecc, "diam": diam, "rho_ecc": u / ecc, "rho_diam": u / diam,
        "admitted": adm.len(), "ball_frac": in_ball as f64 / adm.len() as f64, "relaxed_frac": relaxed_surv as f64 / adm.len() as f64,
        "competitive_wells": comp_wells, "wells": cx.wells.len(), "direct_winners": direct_wins,
        "theta_k": ths.get(k - 1), "theta_margin": ths.get(k).zip(ths.get(k - 1)).map(|(a, b)| a - b),
        "cos_q": qc, "u_seed_structural": u_seed, "u_seed_semantic": u_sem})
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let seed: u64 = a[2].parse().unwrap();
    let set = a[5].as_str();
    // optional arm filter (comma list); the exhaustive truth is always computed, outside timing
    let only: Option<Vec<String>> = a.get(6).map(|x| x.split(',').map(|s| s.to_string()).collect());
    let mut rng = Rng::new(seed);
    let study_anchors = vec![0u32, 7, 127, 1023, 4095, 6000, 2345, 3456];
    let mut specs: Vec<Spec> = vec![];
    let nq = if set == "quick" { 2 } else { 8 };
    for kind in ["diffuse", "clustered"] {
        let anchors = if set == "dev" { Some(study_anchors.clone()) } else { None };
        specs.push(synthetic(&format!("bin8191-{kind}-w32"), binary_tree(8191), kind, 32, nq, anchors, 3, seed ^ 1));
        specs.push(synthetic(&format!("irr8191-{kind}-w32"), random_tree(8191, 3, 3, &mut rng), kind, 32, nq, None, 3, seed ^ 2));
        specs.push(synthetic(&format!("irr8191-{kind}-w1024"), random_tree(8191, 3, 3, &mut rng), kind, 1024, nq, None, 3, seed ^ 3));
        if set != "quick" {
            specs.push(synthetic(&format!("irr65536-{kind}-w32"), random_tree(65536, 3, 3, &mut rng), kind, 32, nq / 2, None, 1, seed ^ 4));
            specs.push(synthetic(&format!("irr65536-{kind}-w1024"), random_tree(65536, 3, 3, &mut rng), kind, 1024, nq / 2, None, 1, seed ^ 5));
        }
    }
    for (ident, wells) in [("span", 32usize), ("span", 512), ("doc", 32)] {
        specs.push(gf02(&a[3], &a[4], ident, wells, if set == "quick" { 2 } else { 16 }, 3, seed ^ 6));
    }
    let mut rows = vec![];
    let mut mismatches = 0u64;
    for s in &specs {
        for &e in &s.scales {
            let f = Field { warp: Warp { w: W }, e, wells: s.wells.clone() };
            for (qi, q) in s.queries.iter().enumerate() {
                let mut w0 = Work::default();
                let truth = search::exhaustive(&s.t, &s.pop, &f, q, &mut w0);
                let cen = census(s, &f, q, &truth);
                let mut arm_rows = vec![];
                for (name, arm) in arms().into_iter().filter(|(n, _)| only.as_ref().map_or(true, |o| o.iter().any(|x| x == n))) {
                    let mut best = f64::INFINITY;
                    let mut out = None;
                    let mut work = Work::default();
                    for _ in 0..s.reps {
                        let mut w = Work::default();
                        let (o, secs) = timed(|| black_box(arm(&s.t, &s.pop, &f, q, &mut w)));
                        best = best.min(secs);
                        out = Some(o);
                        work = w;
                    }
                    let out = out.unwrap();
                    let same = out.ranking == truth.ranking;
                    let floor_ok = out.floor <= truth.floor * (1.0 + 1e-12);
                    if !same || !floor_ok {
                        mismatches += 1;
                        eprintln!("MISMATCH {} e={e} q={qi} arm={name} same={same} floor_ok={floor_ok}", s.name);
                    }
                    arm_rows.push(json!({"arm": name, "ms": best * 1e3, "same": same, "floor_ok": floor_ok, "floor": out.floor, "work": work.json()}));
                }
                rows.push(json!({"spec": s.name, "family": s.family, "n_nodes": s.t.n, "n_occ": s.pop.len(), "n_ident": s.pop.n_ident,
                    "e": e, "q": qi, "p": q.p, "census": cen, "arms": arm_rows}));
            }
            eprintln!("{} e={e} done", s.name);
        }
    }
    let out = json!({"seed": seed, "set": set, "W": W, "dim": DIM, "k": 10, "mismatches": mismatches, "rows": rows});
    std::fs::write(&a[1], serde_json::to_vec_pretty(&out).unwrap()).unwrap();
    eprintln!("mismatches {mismatches}");
}
