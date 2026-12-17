//! Persistent-search controls: the stale-outsider sequence, randomized edit streams with skipping readers and
//! duplicate occurrences, and query motion. Correct engines must match a fresh scan on every read; the two
//! broken engines must be caught.

use thist_gf07::persist::{self, apply, current, motion_reuse, ByIdent, Edit, Frontier, Immune};
use thist_gf07::pop::{random_wells, Field, Pop, Query};
use thist_gf07::route::Warp;
use thist_gf07::search::{self, Work};
use thist_gf07::tree::random_tree;
use thist_gf07::util::{normalize_rows, Rng};

const DIM: usize = 16;

#[test]
fn stale_outsider_sequence() {
    let (t, pop, mut f, q, edits) = persist::stale_outsider_case();
    let by = ByIdent::new(&pop);
    let mut w = Work::default();
    let start = search::scan(&t, &pop, &f, &q, &mut w);
    assert!((start.ranking[0].0 - 1.079444).abs() < 1e-5, "A at start {}", start.ranking[0].0);
    assert!((start.floor - 3.605551).abs() < 1e-5, "B at start {}", start.floor);
    let mut fr = Frontier { last: start.clone(), cursor: 0, stale: false, immune: 0, repaired: 0, recomputed: 0 };
    let mut st = Frontier { last: start, cursor: 0, stale: true, immune: 0, repaired: 0, recomputed: 0 };
    let mut journal = vec![];
    for ed in &edits {
        apply(&mut f, ed);
        journal.push(*ed);
        fr.read(&t, &pop, &by, &f, &q, &journal, &mut w);
        st.read(&t, &pop, &by, &f, &q, &journal, &mut w);
    }
    let truth = search::scan(&t, &pop, &f, &q, &mut w);
    assert_eq!(truth.ranking[0].1, 1, "B must win");
    assert!((truth.ranking[0].0 - 2.098889).abs() < 1e-5);
    assert_eq!(fr.last.ranking, truth.ranking);
    assert_ne!(st.last.ranking, truth.ranking, "the stale control must fail");
}

#[test]
fn edit_streams_and_motion() {
    let (mut checks, mut stale_caught, mut latest_caught, mut reused) = (0u64, 0u64, 0u64, 0u64);
    for seed in 0..120u64 {
        let mut rng = Rng::new(seed);
        let n = 30 + rng.below(200);
        let t = random_tree(n, 3, rng.below(4) as u32, &mut rng);
        let n_occ = n * 2;
        let mut vecs: Vec<f32> = (0..n_occ * DIM).map(|_| rng.normal() as f32).collect();
        normalize_rows(&mut vecs, DIM);
        let node: Vec<u32> = (0..n_occ).map(|_| rng.below(n) as u32).collect();
        let ident: Vec<u32> = (0..n_occ).map(|_| rng.below(n) as u32).collect();
        let pop = Pop::new(DIM, vecs, node, ident, n);
        let by = ByIdent::new(&pop);
        let eta = persist::norm_dev(&pop.vecs, DIM);
        let e = [1.0, 0.25, 0.05][rng.below(3)];
        let mut f = Field { warp: Warp { w: 3.0 }, e, wells: random_wells(&t, 1 + rng.below(12), 0.25, 3.0, None, &mut rng) };
        let qs: Vec<Query> = (0..4)
            .map(|_| {
                let mut u: Vec<f32> = (0..DIM).map(|_| rng.normal() as f32).collect();
                normalize_rows(&mut u, DIM);
                Query { p: rng.below(n) as u32, u, k: 1 + rng.below(6), scope: None }
            })
            .collect();
        let mut w = Work::default();
        let start: Vec<_> = qs.iter().map(|q| search::scan(&t, &pop, &f, q, &mut w)).collect();
        let mut imm: Vec<Immune> = start.iter().map(|o| Immune { last: o.clone(), cursor: 0, latest_only: false, immune: 0, recomputed: 0 }).collect();
        let mut iml: Vec<Immune> = start.iter().map(|o| Immune { last: o.clone(), cursor: 0, latest_only: true, immune: 0, recomputed: 0 }).collect();
        let mut fr: Vec<Frontier> = start.iter().map(|o| Frontier { last: o.clone(), cursor: 0, stale: false, immune: 0, repaired: 0, recomputed: 0 }).collect();
        let mut frs: Vec<Frontier> = start.iter().map(|o| Frontier { last: o.clone(), cursor: 0, stale: true, immune: 0, repaired: 0, recomputed: 0 }).collect();
        let mut journal: Vec<Edit> = vec![];
        for _ in 0..40 {
            let z = rng.below(n) as u32;
            let old = current(&f, z);
            let new = if old.is_finite() && rng.below(3) == 0 { f64::INFINITY } else { rng.uniform(0.25, 3.0) };
            let ed = Edit { z, old, new };
            apply(&mut f, &ed);
            journal.push(ed);
            for (r, q) in qs.iter().enumerate() {
                if rng.below(3) == 0 {
                    continue; // this reader skips the revision
                }
                let truth = search::scan(&t, &pop, &f, q, &mut w);
                let ok_floor = |fl: f64| fl <= truth.floor * (1.0 + 1e-9) + 1e-12;
                let a = imm[r].read(&t, &pop, &f, q, &journal, &mut w).clone();
                assert_eq!(a.ranking, truth.ranking, "immune seed {seed}");
                let b = fr[r].read(&t, &pop, &by, &f, q, &journal, &mut w).clone();
                assert_eq!(b.ranking, truth.ranking, "frontier seed {seed}");
                assert!(ok_floor(b.floor), "frontier floor seed {seed}");
                if frs[r].read(&t, &pop, &by, &f, q, &journal, &mut w).ranking != truth.ranking {
                    stale_caught += 1;
                }
                if iml[r].read(&t, &pop, &f, q, &journal, &mut w).ranking != truth.ranking {
                    latest_caught += 1;
                }
                checks += 1;
            }
        }
        // query motion: one structural step and a small rotation
        for q in &qs {
            let last = search::scan(&t, &pop, &f, q, &mut w);
            let v = q.p as usize;
            let nb = &t.adj[t.off[v] as usize..t.off[v + 1] as usize];
            if nb.is_empty() {
                continue;
            }
            for trial in 0..10 {
            let (pn, wn) = if trial % 2 == 0 { nb[rng.below(nb.len())] } else { (q.p, 0) };
            let mut u: Vec<f32> = q.u.iter().map(|&x| x + [0.002f32, 1e-4][trial % 2] * rng.normal() as f32).collect();
            normalize_rows(&mut u, DIM);
            let nq = Query { p: pn, u: u.clone(), k: q.k, scope: None };
            let shift = wn as f64 * e + 3.0 * persist::motion_alpha(eta, &q.u, &u);
            let truth = search::scan(&t, &pop, &f, &nq, &mut w);
            if let Some(o) = motion_reuse(&t, &pop, &by, &f, &nq, &last, shift, &mut w) {
                reused += 1;
                assert_eq!(o.ranking, truth.ranking, "motion seed {seed}");
                assert!(o.floor <= truth.floor * (1.0 + 1e-9) + 1e-12);
            }
            checks += 1;
            }
        }
    }
    eprintln!("checks {checks}, stale caught {stale_caught}, latest-only caught {latest_caught}, motion reused {reused}");
    assert!(stale_caught > 0 && latest_caught > 0 && reused > 0);
}
