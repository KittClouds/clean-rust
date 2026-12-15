//! Discriminating controls: every arm must equal the exhaustive arm bit-for-bit, and each deliberately broken
//! instrument must be caught by the same comparison on at least one generated case.

use thist_gf07::pop::{random_wells, Field, Pop, Query};
use thist_gf07::route::{theta_max, Warp};
use thist_gf07::search::{self, Outcome, Work};
use thist_gf07::tree::{random_tree, Tree};
use thist_gf07::util::{normalize_rows, Rng};

const DIM: usize = 16;

struct Case {
    t: Tree,
    pop: Pop,
    f: Field,
    qs: Vec<Query>,
}

/// small random instance; `dup` occurrences per identity on average; `coarse` angles create exact ties
fn case(seed: u64, n: usize, wells: usize, dup: usize, coarse: bool, scoped: bool) -> Case {
    let mut rng = Rng::new(seed);
    let t = random_tree(n, 3, rng.below(4) as u32, &mut rng);
    let n_occ = n * dup.max(1);
    let n_ident = (n_occ / dup.max(1)).max(1);
    let mut vecs: Vec<f32> = (0..n_occ * DIM)
        .map(|_| if coarse { (rng.below(3) as f32) - 1.0 } else { rng.normal() as f32 })
        .collect();
    for r in vecs.chunks_exact_mut(DIM) {
        if r.iter().all(|&x| x == 0.0) {
            r[0] = 1.0;
        }
    }
    normalize_rows(&mut vecs, DIM);
    let node: Vec<u32> = (0..n_occ).map(|_| rng.below(n) as u32).collect();
    let ident: Vec<u32> = (0..n_occ).map(|o| if dup <= 1 { o as u32 } else { rng.below(n_ident) as u32 }).collect();
    let pop = Pop::new(DIM, vecs, node, ident, n);
    let e = [1.0, 0.25, 0.05, 0.01][rng.below(4)];
    let f = Field { warp: Warp { w: 3.0 }, e, wells: random_wells(&t, wells, 0.25, 3.0, None, &mut rng) };
    let qs = (0..4)
        .map(|_| {
            let mut u: Vec<f32> = (0..DIM).map(|_| if coarse { (rng.below(3) as f32) - 1.0 } else { rng.normal() as f32 }).collect();
            if u.iter().all(|&x| x == 0.0) {
                u[1] = 1.0;
            }
            normalize_rows(&mut u, DIM);
            let scope = scoped.then(|| (0..n_occ).map(|_| rng.below(3) > 0).collect());
            Query { p: rng.below(n) as u32, u, k: 1 + rng.below(10), scope }
        })
        .collect();
    Case { t, pop, f, qs }
}

fn arms(c: &Case, q: &Query) -> Vec<(&'static str, Outcome)> {
    let mut w = Work::default();
    vec![
        ("scan", search::scan(&c.t, &c.pop, &c.f, q, &mut w)),
        ("relaxed", search::relaxed(&c.t, &c.pop, &c.f, q, &mut w)),
        ("ball", search::ball(&c.t, &c.pop, &c.f, q, &mut w)),
        ("ball_inc", search::ball_inc(&c.t, &c.pop, &c.f, q, &mut w)),
        ("adaptive_cap5", search::adaptive(&c.t, &c.pop, &c.f, q, 0.05, &mut w).0),
        ("adaptive_cap50", search::adaptive(&c.t, &c.pop, &c.f, q, 0.5, &mut w).0),
        ("planner_cap1", search::planner(&c.t, &c.pop, &c.f, q, 0.01, &mut w).0),
        ("planner_cap25", search::planner(&c.t, &c.pop, &c.f, q, 0.25, &mut w).0),
        ("grouped1", search::grouped(&c.t, &c.pop, &c.f, q, 1, &mut w)),
        ("grouped4", search::grouped(&c.t, &c.pop, &c.f, q, 4, &mut w)),
        ("grouped_all", search::grouped(&c.t, &c.pop, &c.f, q, 1000, &mut w)),
        ("ta1", search::ta(&c.t, &c.pop, &c.f, q, 1, 4, &mut w)),
        ("ta8", search::ta(&c.t, &c.pop, &c.f, q, 8, 2, &mut w)),
        ("ta_adapt", search::ta(&c.t, &c.pop, &c.f, q, 0, 3, &mut w)),
    ]
}

fn all_values(c: &Case, q: &Query) -> Vec<f64> {
    // per-identity exact minimum by brute force over every route, independent of the arms' code paths
    let mut best = vec![f64::INFINITY; c.pop.n_ident];
    for o in 0..c.pop.len() {
        if !q.admits(o) {
            continue;
        }
        let th = thist_gf07::util::angle(&q.u, c.pop.row(o));
        let x = c.pop.node[o];
        let mut v = c.f.warp.direct(c.t.dist(q.p, x) as f64 * c.f.e, th);
        for &(z, m) in &c.f.wells {
            let l = (c.t.dist(q.p, z) + c.t.dist(z, x)) as f64 * c.f.e;
            v = v.min(c.f.warp.fm(l, m, th));
        }
        let i = c.pop.ident[o] as usize;
        best[i] = best[i].min(v);
    }
    best
}

#[test]
fn arms_match_exhaustive_and_floors_hold() {
    let mut checked = 0;
    for seed in 0..400u64 {
        let c = case(seed, 20 + (seed as usize % 7) * 30, (seed as usize % 9) * 4, 1 + (seed as usize % 3), seed % 5 == 0, seed % 4 == 1);
        for q in &c.qs {
            let mut w = Work::default();
            let truth = search::exhaustive(&c.t, &c.pop, &c.f, q, &mut w);
            let brute = all_values(&c, q);
            // the exhaustive ranking agrees with an independent brute force to rounding
            for &(v, i, _) in &truth.ranking {
                assert!((v - brute[i as usize]).abs() <= 1e-12 * v.max(1.0), "seed {seed}: brute {v} vs {}", brute[i as usize]);
            }
            for (name, out) in arms(&c, q) {
                assert_eq!(out.ranking, truth.ranking, "seed {seed} arm {name}");
                // the reported floor is a valid lower bound for every admitted identity outside the ranking
                for (i, &b) in brute.iter().enumerate() {
                    if b.is_finite() && !out.ranking.iter().any(|x| x.1 == i as u32) {
                        assert!(out.floor <= b * (1.0 + 1e-12), "seed {seed} arm {name}: floor {} > {b}", out.floor);
                    }
                }
                checked += 1;
            }
        }
    }
    assert!(checked > 10000);
}

#[test]
fn route_formula_is_monotone_and_inversion_is_tight() {
    let warp = Warp { w: 3.0 };
    let mut rng = Rng::new(7);
    for _ in 0..200_000 {
        let (l, m, th) = (rng.uniform(0.0, 5.0), rng.uniform(0.01, 3.0), rng.uniform(0.0, std::f64::consts::PI));
        let f = warp.fm(l, m, th);
        assert!(f >= l * (1.0 - 1e-15) && f <= warp.direct(l, th) * (1.0 + 1e-15));
        // variational definition on a grid never beats the closed form
        let phi = th * rng.unit();
        assert!((l * l + 9.0 * phi * phi).sqrt() + m * (th - phi) >= f * (1.0 - 1e-12));
        let dl = rng.uniform(0.0, 0.5);
        let dm = rng.uniform(0.0, 3.0 - m);
        let dt = rng.uniform(0.0, 0.5);
        assert!(warp.fm(l + dl, m, th) >= f * (1.0 - 1e-14));
        assert!(warp.fm(l, m + dm, th) >= f * (1.0 - 1e-14));
        assert!(warp.fm(l, m, th + dt) >= f * (1.0 - 1e-14));
        let iv = warp.f_iv(l, m, th);
        assert!(iv.lo <= f && f <= iv.hi);
        // budget inversion: F(l, m, theta) <= U  <=>  theta <= theta_max(l, m, U)
        let u = rng.uniform(0.0, 8.0);
        match theta_max(&warp, l, m, u) {
            None => assert!(l > u),
            Some(tm) => {
                if tm.is_finite() && tm > 1e-9 {
                    assert!(warp.fm(l, m, tm * (1.0 - 1e-9)) <= u * (1.0 + 1e-12), "inside");
                    assert!(warp.fm(l, m, tm * (1.0 + 1e-7) + 1e-12) > u * (1.0 - 1e-12) || tm > 10.0, "outside {l} {m} {u} {tm}");
                }
            }
        }
    }
}

#[test]
fn tree_organs_agree_with_traversal() {
    for seed in 0..60u64 {
        let mut rng = Rng::new(seed);
        let t = random_tree(50 + seed as usize * 13, 4, seed as u32 % 5, &mut rng);
        for _ in 0..5 {
            let s = rng.below(t.n) as u32;
            let d = t.sssp(s);
            for x in 0..t.n {
                assert_eq!(t.dist(s, x as u32), d[x]);
            }
            let ecc = *d.iter().max().unwrap();
            assert_eq!(t.eccentricity(s), ecc);
            // multi-source transform equals the brute minimum
            let srcs: Vec<(u32, u64)> = (0..4).map(|_| (rng.below(t.n) as u32, rng.below(20) as u64)).collect();
            let mut init = vec![u64::MAX; t.n];
            for &(v, a) in &srcs {
                init[v as usize] = init[v as usize].min(a);
            }
            t.transform(&mut init);
            for x in 0..t.n {
                let b = srcs.iter().map(|&(v, a)| a + t.dist(v, x as u32)).min().unwrap();
                assert_eq!(init[x], b);
            }
            // ball contains exactly the nodes within budget
            let bud = rng.below(30) as u64;
            let mut out = vec![];
            let mut vis = 0;
            t.ball(s, bud, &mut out, &mut vis);
            let want = d.iter().filter(|&&x| x <= bud).count();
            assert_eq!(out.len(), want);
            let r = rng.below(t.n) as u32;
            let v = rng.below(t.n) as u32;
            let sub_min = (0..t.n).filter(|&x| t.tin[r as usize] <= t.tin[x] && t.tin[x] < t.tout[r as usize]).map(|x| t.dist(v, x as u32)).min().unwrap();
            assert_eq!(t.dist_to_subtree(v, r), sub_min);
        }
    }
}

/// Broken instruments, each of which must be caught by the arm-vs-exhaustive comparison.
#[test]
fn broken_instruments_are_caught() {
    let mut caught = [0usize; 4];
    for seed in 1000..1600u64 {
        let c = case(seed, 60 + (seed as usize % 5) * 40, 8 + (seed as usize % 4) * 8, 2, false, false);
        for q in &c.qs {
            let mut w = Work::default();
            let truth = search::exhaustive(&c.t, &c.pop, &c.f, q, &mut w);
            // 1. occurrence top-k truncated before identity deduplication
            {
                let mut occ: Vec<(f64, u32, u32)> = vec![];
                let cx = search::Ctx::new(&c.t, &c.pop, &c.f, q, &mut w);
                for o in 0..c.pop.len() {
                    let th = cx.theta(o, &mut w);
                    let v = cx.exact(o, c.t.dist(q.p, c.pop.node[o]), th, &mut w);
                    occ.push((v, c.pop.ident[o], o as u32));
                }
                occ.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.2.cmp(&b.2)));
                occ.truncate(q.k);
                let mut ids: Vec<u32> = occ.iter().map(|x| x.1).collect();
                ids.dedup();
                let got: Vec<u32> = {
                    let mut s = vec![];
                    for i in ids {
                        if !s.contains(&i) {
                            s.push(i)
                        }
                    }
                    s
                };
                if got != truth.ranking.iter().map(|x| x.1).collect::<Vec<_>>() {
                    caught[0] += 1;
                }
            }
            // 2. envelope used as per-candidate dominance: only envelope wells evaluated
            {
                let cx = search::Ctx::new(&c.t, &c.pop, &c.f, q, &mut w);
                let env = search::envelope(&cx.wells);
                let mut top = search::TopK::new(q.k, c.pop.n_ident);
                for o in 0..c.pop.len() {
                    let th = cx.theta(o, &mut w);
                    let x = c.pop.node[o];
                    let mut v = cx.warp.direct(c.t.dist(q.p, x) as f64 * c.f.e, th);
                    for &(node, m, _, a) in &cx.wells {
                        if env.iter().any(|&(ea, em, _)| ea == a && em == m) {
                            v = v.min(cx.warp.fm((a + c.t.dist(node, x)) as f64 * c.f.e, m, th));
                        }
                    }
                    top.offer(v, c.pop.ident[o], o as u32);
                }
                if top.items.iter().map(|x| x.1).collect::<Vec<_>>() != truth.ranking.iter().map(|x| x.1).collect::<Vec<_>>() {
                    caught[1] += 1;
                }
            }
            // 3. ANN-style semantic stream: an approximate order that omits 20% of candidates
            {
                let cx = search::Ctx::new(&c.t, &c.pop, &c.f, q, &mut w);
                let mut top = search::TopK::new(q.k, c.pop.n_ident);
                let mut rng = Rng::new(seed);
                let kept: Vec<usize> = (0..c.pop.len()).filter(|_| rng.below(5) > 0).collect();
                for &o in &kept {
                    let th = cx.theta(o, &mut w);
                    let v = cx.exact(o, c.t.dist(q.p, c.pop.node[o]), th, &mut w);
                    top.offer(v, c.pop.ident[o], o as u32);
                }
                if top.items != truth.ranking {
                    caught[2] += 1;
                }
            }
            // 4. relaxed screen built from the most expensive warp instead of the cheapest
            {
                let cx = search::Ctx::new(&c.t, &c.pop, &c.f, q, &mut w);
                let m_bad = c.f.wells.iter().map(|x| x.1).fold(0.0f64, f64::max);
                let mut top = search::TopK::new(q.k, c.pop.n_ident);
                let mut cands: Vec<(f64, usize, u64, f64)> = (0..c.pop.len())
                    .map(|o| {
                        let th = cx.theta(o, &mut w);
                        let d = c.t.dist(q.p, c.pop.node[o]);
                        (cx.warp.fm(d as f64 * c.f.e, m_bad, th), o, d, th)
                    })
                    .collect();
                cands.sort_by(|a, b| a.0.total_cmp(&b.0));
                for (lb, o, d, th) in cands {
                    if thist_gf07::route::excluded(lb, top.u()) {
                        break;
                    }
                    let v = cx.exact(o, d, th, &mut w);
                    top.offer(v, c.pop.ident[o], o as u32);
                }
                if top.items != truth.ranking {
                    caught[3] += 1;
                }
            }
        }
    }
    println!("caught {caught:?}");
    assert!(caught.iter().all(|&x| x > 0), "a broken instrument was never caught: {caught:?}");
}
