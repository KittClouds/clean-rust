//! S2-3 scoped acquisition: admitted scopes of 0.1%, 1%, 10% and 50% of the population, as random bitmaps,
//! unions of subtrees (Euler intervals) and overlapping unions of both.
//! usage: p_scope <out.json> <seed> <gf02-tree.json> <gemma-spans.phxe1> <scratch-dir> <nq>

use phoenix_turboquant_owned::SearchScratch;
use serde_json::json;
use std::hint::black_box;
use thist_gf07::pop::{Field, Query};
use thist_gf07::route::{excluded, Warp};
use thist_gf07::search::{self, Ctx, Outcome, TopK, Work};
use thist_gf07::util::{timed, Rng};
use thist_gf07_fb::*;

/// subtree-union scope: (bitmap, roots)
fn subtree_scope(s: &Spec, frac: f64, near: Option<u32>, rng: &mut Rng) -> (Vec<bool>, Vec<u32>) {
    let n = s.pop.len();
    let target = ((n as f64) * frac).ceil() as usize;
    let mut mark = vec![false; n];
    let mut roots = vec![];
    let mut count = 0;
    let mut tries = 0;
    while count < target && tries < 100_000 {
        tries += 1;
        // near: subtrees rooted on the query's root path or close to it; otherwise anywhere
        let r = match near {
            Some(p) if rng.below(2) == 0 => {
                let mut v = p;
                for _ in 0..rng.below(4) {
                    if s.t.parent[v as usize] != thist_gf07::tree::NONE {
                        v = s.t.parent[v as usize];
                    }
                }
                let kids: Vec<u32> = s.t.adj[s.t.off[v as usize] as usize..s.t.off[v as usize + 1] as usize].iter().map(|x| x.0).filter(|&c| s.t.parent[c as usize] == v).collect();
                if kids.is_empty() { v } else { kids[rng.below(kids.len())] }
            }
            _ => rng.below(s.t.n) as u32,
        };
        let (a, b) = (s.t.tin[r as usize] as usize, s.t.tout[r as usize] as usize);
        let mut add = 0;
        for &v in &s.t.preorder[a..b] {
            for &o in s.pop.occ_at(v) {
                if !mark[o as usize] {
                    add += 1;
                }
            }
        }
        if add == 0 || count + add > target * 2 + 8 {
            continue;
        }
        for &v in &s.t.preorder[a..b] {
            for &o in s.pop.occ_at(v) {
                if !mark[o as usize] {
                    mark[o as usize] = true;
                    count += 1;
                }
            }
        }
        roots.push(r);
    }
    (mark, roots)
}

/// region exclusion over subtree roots with the FB frontier: a whole subtree is skipped when
/// F(d(p, T_r) e, m*, theta0) is excluded; this is the shell threshold theta0 > theta_max(l_min, m*, U).
fn fb_regions(s: &Spec, f: &Field, q: &Query, roots: &[u32], kp: usize, sc: &mut SearchScratch, hits: &mut Vec<phoenix_turboquant_owned::SearchHit>, w: &mut Work, skipped: &mut u64) -> Outcome {
    let (t, pop) = (&s.t, &s.pop);
    let cx = Ctx::new(t, pop, f, q, w);
    kernel(&s.codec, &q.u, kp, sc, hits);
    let n = pop.len();
    let mut acquired = vec![false; n];
    let mut top = TopK::new(q.k, pop.n_ident);
    let mut tau = f64::INFINITY;
    for h in hits.iter() {
        acquired[h.row] = true;
        tau = tau.min(h.score as f64);
        if q.admits(h.row) {
            let th = cx.theta(h.row, w);
            w.route_tests += 1;
            let d = t.dist(q.p, pop.node[h.row]);
            top.offer(cx.exact(h.row, d, th, w), pop.ident[h.row], h.row as u32);
        }
    }
    let theta0 = if hits.len() >= n {
        std::f64::consts::PI
    } else {
        let e = s.codec.e0(&q.u) * s.codec.scale_max + EPS_R * s.codec.xh_max;
        theta_floor(Codec::s_bounds(tau, tau + e, s.codec.r_max, s.codec.eta_max).1)
    };
    // regions ordered by their structural lower bound
    let mut regs: Vec<(u64, u32)> = roots.iter().map(|&r| { w.route_tests += 1; (t.dist_to_subtree(q.p, r), r) }).collect();
    regs.sort();
    let mut floor = f64::INFINITY;
    let mut seen = vec![false; n];
    for (dr, r) in regs {
        let lr = cx.relaxed(dr, theta0, w);
        let (a, b) = (t.tin[r as usize] as usize, t.tout[r as usize] as usize);
        if excluded(lr, top.u()) {
            floor = floor.min(lr);
            for &v in &t.preorder[a..b] {
                *skipped += pop.occ_at(v).len() as u64;
            }
            continue;
        }
        for &v in &t.preorder[a..b] {
            for &o in pop.occ_at(v) {
                let o = o as usize;
                if acquired[o] || seen[o] || !q.admits(o) {
                    continue;
                }
                seen[o] = true;
                w.route_tests += 1;
                let d = t.dist(q.p, v);
                if excluded(cx.relaxed(d, theta0, w), top.u()) {
                    floor = floor.min(cx.relaxed(d, theta0, w));
                    continue;
                }
                let th = cx.theta(o, w);
                let l1 = cx.relaxed(d, th, w);
                if excluded(l1, top.u()) {
                    floor = floor.min(l1);
                    continue;
                }
                top.offer(cx.exact(o, d, th, w), pop.ident[o], o as u32);
            }
        }
    }
    let fl = floor.min(top.outside_min());
    Outcome { ranking: top.items, floor: fl }
}

fn fb_postfilter(s: &Spec, f: &Field, q: &Query, kp: usize, sc: &mut SearchScratch, hits: &mut Vec<phoenix_turboquant_owned::SearchHit>, w: &mut Work) -> Outcome {
    let cx = Ctx::new(&s.t, &s.pop, f, q, w);
    kernel(&s.codec, &q.u, kp, sc, hits);
    let mut top = TopK::new(q.k, s.pop.n_ident);
    for h in hits.iter() {
        if q.admits(h.row) {
            let th = cx.theta(h.row, w);
            w.route_tests += 1;
            let d = s.t.dist(q.p, s.pop.node[h.row]);
            top.offer(cx.exact(h.row, d, th, w), s.pop.ident[h.row], h.row as u32);
        }
    }
    Outcome { ranking: top.items, floor: f64::NAN }
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let seed: u64 = a[2].parse().unwrap();
    let nq: usize = a[6].parse().unwrap();
    let specs = vec![gf02(&a[3], &a[4], 32, nq, &a[5], seed ^ 21), synthetic("clustered", nq, &a[5], seed ^ 22)];
    let mut rows = vec![];
    let mut mismatches = 0u64;
    let mut rng = Rng::new(seed);
    for s in &specs {
        for &e in &[0.25, 0.05] {
            let f = Field { warp: Warp { w: W }, e, wells: s.wells.clone() };
            for &frac in &[0.001, 0.01, 0.1, 0.5] {
                for kind in ["random", "subtree_far", "subtree_near", "overlap"] {
                    for (qi, q0) in s.queries.iter().enumerate() {
                        let n = s.pop.len();
                        let (mut mask, roots) = match kind {
                            "random" => ((0..n).map(|_| rng.unit() < frac).collect::<Vec<bool>>(), vec![]),
                            "subtree_far" => subtree_scope(s, frac, None, &mut rng),
                            "subtree_near" => subtree_scope(s, frac, Some(q0.p), &mut rng),
                            _ => {
                                let (m1, r1) = subtree_scope(s, frac / 2.0, Some(q0.p), &mut rng);
                                let m2: Vec<bool> = (0..n).map(|_| rng.unit() < frac / 2.0).collect();
                                (m1.iter().zip(&m2).map(|(a, b)| *a || *b).collect(), r1)
                            }
                        };
                        if let Some(base) = &q0.scope {
                            for (m, b) in mask.iter_mut().zip(base) {
                                *m = *m && *b;
                            }
                        }
                        let admitted = mask.iter().filter(|&&x| x).count();
                        if admitted < q0.k {
                            continue;
                        }
                        let q = Query { scope: Some(mask), ..q0.clone() };
                        let mut w0 = Work::default();
                        let truth = search::exhaustive(&s.t, &s.pop, &f, &q, &mut w0);
                        let ids: Vec<u32> = truth.ranking.iter().map(|x| x.1).collect();
                        let mut arms = vec![];
                        let mut sc = SearchScratch::new(DIM, 512);
                        let mut hits = vec![];
                        let mut run = |name: &str, exact: bool, arm: &mut dyn FnMut(&mut Work, &mut u64) -> Outcome| {
                            let (mut best, mut out, mut work, mut sk) = (f64::INFINITY, None, Work::default(), 0u64);
                            for _ in 0..3 {
                                let mut w = Work::default();
                                let mut k = 0u64;
                                let (o, secs) = timed(|| black_box(arm(&mut w, &mut k)));
                                best = best.min(secs);
                                out = Some(o);
                                work = w;
                                sk = k;
                            }
                            let o = out.unwrap();
                            let same = o.ranking == truth.ranking;
                            let recall = o.ranking.iter().filter(|x| ids.contains(&x.1)).count() as f64 / ids.len() as f64;
                            let floor_ok = o.floor.is_nan() || o.floor <= truth.floor * (1.0 + 1e-12);
                            arms.push(json!({"arm": name, "ms": best * 1e3, "same": same, "floor_ok": floor_ok, "recall": recall, "region_skipped": sk, "work": work.json()}));
                            !exact || (same && floor_ok)
                        };
                        let (t, pop) = (&s.t, &s.pop);
                        let mut ok = true;
                        ok &= run("scoped_relaxed", true, &mut |w, _| search::relaxed(t, pop, &f, &q, w));
                        ok &= run("ball_inc", true, &mut |w, _| search::ball_inc(t, pop, &f, &q, w));
                        ok &= run("adaptive50", true, &mut |w, _| search::adaptive(t, pop, &f, &q, 0.5, w).0);
                        ok &= run("fb_frontier128", true, &mut |w, st| { let mut s2 = (0u64, 0u64); let o = fb_frontier(s, &f, &q, 128, &mut sc, &mut hits, w, &mut s2); *st = s2.0; o });
                        if !roots.is_empty() && kind != "overlap" {
                            ok &= run("fb_regions128", true, &mut |w, st| fb_regions(s, &f, &q, &roots, 128, &mut sc, &mut hits, w, st));
                        }
                        run("fb_postfilter512", false, &mut |w, _| fb_postfilter(s, &f, &q, 512, &mut sc, &mut hits, w));
                        if !ok {
                            mismatches += 1;
                            eprintln!("MISMATCH {} e={e} {kind} {frac} q{qi}", s.name);
                        }
                        rows.push(json!({"spec": s.name, "e": e, "frac": frac, "kind": kind, "q": qi, "admitted": admitted, "regions": roots.len(), "arms": arms}));
                    }
                }
                eprintln!("{} e={e} frac={frac} done", s.name);
            }
        }
    }
    std::fs::write(&a[1], serde_json::to_vec_pretty(&json!({"seed": seed, "mismatches": mismatches, "rows": rows})).unwrap()).unwrap();
    eprintln!("mismatches {mismatches}");
}
