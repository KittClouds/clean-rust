//! Controls, with seeds that no experiment binary used. Each negative control must fail where it should.

use thist_gf06::field::{Chunked, Journal, Published, Radix, Snapshot};
use thist_gf06::forest::{distance, random_tree, Field, Tree};
use thist_gf06::logd::{additive_rule_on_half_angle, transport_half_angle};
use thist_gf06::route::Route;
use thist_gf06::util::Rng;
use thist_gf06::validity::{stateless_enum, stateless_front, LowerBound, Query, Witness, Work};

fn world(seed: u64, n: usize, shape: u32, wells: usize) -> (Tree, Field, Vec<Query>, Rng) {
    let mut rng = Rng::new(seed);
    let t = random_tree(n, shape, &mut rng);
    let mut f = Field::new(n, 3.0);
    while f.hubs().len() < wells {
        f.set(rng.below(n) as u32, (1 + rng.below(47)) as f64 / 16.0);
    }
    let qs = (0..5)
        .map(|_| Query {
            p: rng.below(n) as u32,
            cands: (0..n).map(|v| (v as u32, (1 + rng.below(200)) as f64 / 64.0)).collect(),
            k: 1 + rng.below(6),
        })
        .collect();
    (t, f, qs, rng)
}

#[test]
fn certificates_contain_the_exact_enclosure() {
    let mut rng = Rng::new(0xC0DE_0001);
    for _ in 0..200 {
        let segs: Vec<(f64, f64)> = (0..1 + rng.below(5)).map(|_| (rng.range(0.01, 4.0), rng.range(0.1, 8.0))).collect();
        let m = segs.iter().map(|s| s.1).fold(f64::INFINITY, f64::min);
        let r = Route { segs, vertex_dwell: m };
        let theta = rng.range(0.0, 3.14);
        let p = r.propose(theta);
        let iv = r.verify_f64(theta, &p).expect("own proposal");
        let (lo, hi) = r.verify_exact(theta, &p, 140).expect("own proposal");
        assert!(iv.lo <= thist_gf06::exact::to_f64_up(&lo), "lower");
        assert!(iv.hi >= thist_gf06::exact::to_f64_down(&hi), "upper");
    }
}

#[test]
fn every_sound_engine_equals_recomputation_under_fresh_edits() {
    for (seed, n, shape, wells) in [(0xC0DE_0010u64, 150, 0, 20), (0xC0DE_0011, 200, 1, 40), (0xC0DE_0012, 300, 2, 12), (0xC0DE_0013, 120, 3, 60)] {
        let (t, mut f, qs, mut rng) = world(seed, n, shape, wells);
        let mut w = Work::default();
        let mut lower: Vec<LowerBound> = qs.iter().map(|q| LowerBound::new(&t, &f, q, 0, &mut w)).collect();
        let mut eager: Vec<Witness> = qs.iter().map(|q| Witness::new(&t, &f, q, 0, true, &mut w)).collect();
        let mut lazy: Vec<Witness> = qs.iter().map(|q| Witness::new(&t, &f, q, 0, true, &mut w)).collect();
        let mut adaptive: Vec<Witness> = qs.iter().map(|q| Witness::new(&t, &f, q, 0, true, &mut w)).collect();
        for (e, a) in lazy.iter_mut().zip(&mut adaptive) {
            e.lazy = true;
            a.lazy = true;
            a.reseed_above = Some(0.0);
        }
        let mut fronted: Vec<Witness> = qs.iter().map(|q| Witness::from_front(&t, &f, q, 0, &mut w)).collect();
        let mut fronted_lower: Vec<LowerBound> = qs.iter().map(|q| LowerBound::from_front(&t, &f, q, 0, &mut w)).collect();
        let mut journal = vec![];
        for step in 0..150 {
            let z = if step % 2 == 0 && !f.hubs().is_empty() { f.hubs()[rng.below(f.hubs().len())] } else { rng.below(n) as u32 };
            let m = if f.well[z as usize].is_finite() && rng.below(2) == 0 { 3.0 } else { (1 + rng.below(47)) as f64 / 16.0 };
            journal.push((z, f.well[z as usize]));
            f.set(z, m);
            for (i, q) in qs.iter().enumerate() {
                let truth = stateless_enum(&t, &f, q, &mut w);
                assert_eq!(stateless_front(&t, &f, q, &mut w), truth, "front seed {seed} step {step}");
                // engines skip some observations, so their cursors lag by different amounts
                if (step + i) % 3 != 0 {
                    assert_eq!(lower[i].update(&t, &f, q, &journal, &mut w), &truth, "lower seed {seed} step {step}");
                    assert_eq!(eager[i].update(&t, &f, q, &journal, &mut w), &truth, "eager seed {seed} step {step}");
                    assert_eq!(lazy[i].update(&t, &f, q, &journal, &mut w), &truth, "lazy seed {seed} step {step}");
                    assert_eq!(fronted[i].update(&t, &f, q, &journal, &mut w), &truth, "front-built seed {seed} step {step}");
                    assert_eq!(fronted_lower[i].update(&t, &f, q, &journal, &mut w), &truth, "front-built lower seed {seed} step {step}");
                    assert_eq!(adaptive[i].update(&t, &f, q, &journal, &mut w), &truth, "adaptive seed {seed} step {step}");
                }
            }
        }
    }
}

#[test]
fn immunity_that_revalidates_the_cache_is_caught() {
    // the stale outsider: an immune edit makes an outsider cheaper, a later edit raises the winner
    let t = Tree::new(vec![u32::MAX, 0, 0], vec![0.0, 1.0, 2.0]);
    let mut f = Field::new(3, 3.0);
    f.set(1, 0.1);
    let q = Query { p: 0, cands: vec![(1, 0.8), (2, 1.0)], k: 1 };
    let mut w = Work::default();
    let mut sound = LowerBound::new(&t, &f, &q, 0, &mut w);
    let mut unsound = LowerBound::new(&t, &f, &q, 0, &mut w);
    unsound.unsound_immunity = true;
    let mut journal = vec![];
    let mut wrong = false;
    for (z, m) in [(2u32, 0.1), (1, 3.0)] {
        journal.push((z, f.well[z as usize]));
        f.set(z, m);
        let truth = stateless_enum(&t, &f, &q, &mut w);
        assert_eq!(sound.update(&t, &f, &q, &journal, &mut w), &truth);
        wrong |= unsound.update(&t, &f, &q, &journal, &mut w) != &truth;
    }
    assert!(wrong, "the negative control must fail");
    assert!(distance(&t, &f, 0, 2, 1.0).1 == 2);
}

#[test]
fn additive_log_rule_is_not_a_lower_bound() {
    for l in [0.0f64, 5.0, 18.0] {
        for a in [0.1, 0.5, 0.9] {
            assert!(additive_rule_on_half_angle(l, a) >= transport_half_angle(l, a) - 1e-12);
        }
    }
    assert!(additive_rule_on_half_angle(18.0, 0.9) - transport_half_angle(18.0, 0.9) > 1.0);
}

#[test]
fn published_generations_and_journal_refuse_stale_use() {
    let p = Published::new(Snapshot { generation: 0, skeleton_generation: 0, values: Chunked::new(1000, 3.0) });
    let old = p.pin();
    p.publish(0, old.values.with(999, 1.0), 0).unwrap();
    assert!(p.publish(0, old.values.with(1, 1.0), 0).is_err());
    assert_eq!(old.values.get(999), 3.0);
    assert_eq!(p.pin().values.get(999), 1.0);
    let mut r = Radix::new(70_000, 3.0);
    let keep = r.clone();
    r = r.with(69_999, 1.0);
    assert_eq!((keep.get(69_999), r.get(69_999)), (3.0, 1.0));
    let mut j = Journal::default();
    for v in 0..10 {
        j.push(v, 3.0);
    }
    j.compact(6);
    assert!(j.since(2).is_err());
    assert_eq!(j.since(8).unwrap().len(), 2);
}
