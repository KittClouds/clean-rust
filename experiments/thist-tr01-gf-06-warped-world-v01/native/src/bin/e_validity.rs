//! R05-C, continued validity. usage: e_validity <out.json> <reference-trace.json> [seed]

use serde_json::{json, Value};
use std::fs;
use thist_gf06::field::Journal;
use thist_gf06::forest::{distance, eval_front, internal_distance, portal_front, random_tree, Field, Tree, NONE};
use thist_gf06::route::homogeneous_cost;
use thist_gf06::util::Rng;
use thist_gf06::validity::{stateless_enum, stateless_front, LowerBound, Query, Witness, Work};

/// Pass III, two edits: an immune query hides a stale outsider which the next edit makes the winner.
fn stale_outsider() -> Value {
    // 0 = query root, 1 = A (distance 1), 2 = B (distance 2)
    let t = Tree::new(vec![NONE, 0, 0], vec![0.0, 1.0, 2.0]);
    let mut f = Field::new(3, 3.0);
    f.set(1, 0.1);
    let q = Query { p: 0, cands: vec![(1, 0.8), (2, 1.0)], k: 1 };
    let mut j: Vec<(u32, f64)> = vec![];
    let mut w = Work::default();
    let mut sound = Witness::new(&t, &f, &q, 0, true, &mut w);
    let mut transport = LowerBound::new(&t, &f, &q, 0, &mut w);
    let mut broken = LowerBound::new(&t, &f, &q, 0, &mut w);
    broken.unsound_immunity = true;
    let mut steps = vec![];
    for (v, m) in [(2u32, 0.1), (1u32, 3.0)] {
        j.push((v, f.well[v as usize]));
        f.set(v, m);
        let truth = stateless_enum(&t, &f, &q, &mut w);
        let a = sound.update(&t, &f, &q, &j, &mut w).clone();
        let b = transport.update(&t, &f, &q, &j, &mut w).clone();
        let c = broken.update(&t, &f, &q, &j, &mut w).clone();
        steps.push(json!({"A": distance(&t, &f, 0, 1, 0.8).0, "B": distance(&t, &f, 0, 2, 1.0).0,
            "truth": truth[0].1, "witness_floor": a[0].1, "lower_bound_transport": b[0].1, "immunity_validates_cache": c[0].1}));
    }
    json!(steps)
}

struct Spec {
    n: usize,
    shape: u32,
    wells: usize,
    edits: usize,
    queries: usize,
    k: usize,
    /// alternate "remote decrease at a distant candidate" with "raise the well the current winner relies on"
    adversarial: bool,
}

fn random_edit(t: &Tree, f: &Field, qs: &[Query], rng: &mut Rng, history: &[(u32, f64)]) -> (u32, f64) {
    let n = t.n();
    match rng.below(10) {
        0 if !history.is_empty() => history[rng.below(history.len())], // oscillate: restore an earlier value
        1..=3 if !f.hubs().is_empty() => {
            // make an existing well more expensive or remove it
            let z = f.hubs()[rng.below(f.hubs().len())];
            (z, if rng.below(2) == 0 { f.w } else { f.well[z as usize] * 1.5 })
        }
        4 => (qs[rng.below(qs.len())].p, (1 + rng.below(47)) as f64 / 16.0), // at a query
        5 => {
            let q = &qs[rng.below(qs.len())];
            (q.cands[rng.below(q.cands.len())].0, 1.0 / 16.0)
        }
        _ => (rng.below(n) as u32, (1 + rng.below(47)) as f64 / 16.0),
    }
}

/// Three-step cycle: cheapen the winner's own well; cheapen an outsider just beyond the immunity radius (the
/// decision stays immune, the outsider's stored value goes stale); then remove the winner's well.
fn adversarial_edit(t: &Tree, f: &Field, qs: &[Query], last: &[Vec<u32>], step: usize, _rng: &mut Rng) -> (u32, f64) {
    let i = (step / 3) % qs.len();
    let q = &qs[i];
    let (winner, winner_theta) = q.cands[last[i][0] as usize];
    match step % 3 {
        0 => (winner, 1.0 / 16.0),
        1 => {
            let (wv, wt) = q.cands[*last[i].last().expect("non-empty") as usize];
            let u = distance(t, f, q.p, wv, wt).0;
            let z = q
                .cands
                .iter()
                .filter(|c| c.0 != winner && t.dist(q.p, c.0) > u && distance(t, f, q.p, c.0, c.1).0 > u)
                .min_by(|a, b| (t.dist(q.p, a.0) + a.1 / 16.0).total_cmp(&(t.dist(q.p, b.0) + b.1 / 16.0)))
                .map_or(winner, |c| c.0);
            (z, 1.0 / 16.0)
        }
        _ => match distance(t, f, q.p, winner, winner_theta).1 {
            NONE => (winner, f.w),
            z => (z, f.w),
        },
    }
}

fn sequences(s: &Spec, seed: u64, trace: Option<&mut Vec<Value>>) -> Value {
    let mut rng = Rng::new(seed);
    let t = random_tree(s.n, s.shape, &mut rng);
    let mut f = Field::new(s.n, 3.0);
    for _ in 0..s.wells {
        f.set(rng.below(s.n) as u32, (1 + rng.below(47)) as f64 / 16.0);
    }
    let qs: Vec<Query> = (0..s.queries)
        .map(|_| Query {
            p: rng.below(s.n) as u32,
            cands: (0..s.n).map(|v| (v as u32, (1 + rng.below(200)) as f64 / 64.0)).collect(),
            k: s.k,
        })
        .collect();
    let initial: Vec<(u32, f64)> = f.hubs().iter().map(|&z| (z, f.well[z as usize])).collect();
    let mut scratch = Work::default();
    let names = ["witness_immune", "witness_no_immunity", "lower_bound_transport", "lower_bound_ratio_only", "unsound_control", "witness_lazy", "witness_adaptive"];
    let mut work: Vec<Work> = (0..names.len()).map(|_| Work::default()).collect();
    let mut wrong = vec![0u64; names.len()];
    let mut violations = vec![0u64; 2];
    let mut base = Work::default();
    let mut front_work = Work::default();
    let mut wit: Vec<Witness> = qs.iter().map(|q| Witness::new(&t, &f, q, 0, true, &mut scratch)).collect();
    let mut wit2: Vec<Witness> = qs.iter().map(|q| Witness::new(&t, &f, q, 0, false, &mut scratch)).collect();
    let mut wit3: Vec<Witness> = qs.iter().map(|q| Witness::new(&t, &f, q, 0, true, &mut scratch)).collect();
    for e in &mut wit3 {
        e.lazy = true;
    }
    let mut wit4: Vec<Witness> = qs.iter().map(|q| Witness::new(&t, &f, q, 0, true, &mut scratch)).collect();
    for e in &mut wit4 {
        e.lazy = true;
        e.reseed_above = Some(4.0);
    }
    let mk = |structural: bool, unsound: bool, w: &mut Work| -> Vec<LowerBound> {
        qs.iter()
            .map(|q| {
                let mut e = LowerBound::new(&t, &f, q, 0, w);
                e.use_structural = structural;
                e.unsound_immunity = unsound;
                e
            })
            .collect()
    };
    let mut lb = mk(true, false, &mut scratch);
    let mut lb_ratio = mk(false, false, &mut scratch);
    let mut bad = mk(true, true, &mut scratch);
    let mut journal: Vec<(u32, f64)> = vec![];
    let mut changes = 0u64;
    let mut last: Vec<Vec<u32>> = wit.iter().map(|e| e.rank.iter().map(|x| x.1).collect()).collect();
    let mut tr_edits = vec![];
    for step in 0..s.edits {
        let (z, m) = if s.adversarial {
            adversarial_edit(&t, &f, &qs, &last, step, &mut rng)
        } else {
            random_edit(&t, &f, &qs, &mut rng, &journal)
        };
        journal.push((z, f.well[z as usize]));
        f.set(z, m.min(f.w));
        let mut tr_rank = vec![];
        for (i, q) in qs.iter().enumerate() {
            let truth = stateless_enum(&t, &f, q, &mut base);
            let fr = stateless_front(&t, &f, q, &mut front_work);
            assert_eq!(truth, fr, "front DP disagrees with enumeration");
            let now: Vec<u32> = truth.iter().map(|x| x.1).collect();
            changes += u64::from(now != last[i]);
            last[i] = now.clone();
            tr_rank.push(now);
            wrong[0] += u64::from(wit[i].update(&t, &f, q, &journal, &mut work[0]) != &truth);
            wrong[1] += u64::from(wit2[i].update(&t, &f, q, &journal, &mut work[1]) != &truth);
            let immune_before = work[2].immune;
            wrong[2] += u64::from(lb[i].update(&t, &f, q, &journal, &mut work[2]) != &truth);
            // after a real repair every stored value must be a lower bound for the current generation
            if step % 5 == 4 && work[2].immune == immune_before {
                violations[0] += lb[i].bound_violations(&t, &f, q) as u64;
                violations[1] += q.cands.len() as u64;
            }
            wrong[3] += u64::from(lb_ratio[i].update(&t, &f, q, &journal, &mut work[3]) != &truth);
            wrong[4] += u64::from(bad[i].update(&t, &f, q, &journal, &mut work[4]) != &truth);
            wrong[5] += u64::from(wit3[i].update(&t, &f, q, &journal, &mut work[5]) != &truth);
            wrong[6] += u64::from(wit4[i].update(&t, &f, q, &journal, &mut work[6]) != &truth);
        }
        tr_edits.push(json!({"z": z, "m": f.well[z as usize].is_finite().then(|| f.well[z as usize]), "rank": tr_rank}));
    }
    if let Some(tr) = trace {
        tr.push(json!({"parent": t.parent, "len": t.len, "W": f.w, "wells": initial,
            "queries": qs.iter().map(|q| json!({"p": q.p, "cands": q.cands, "k": q.k})).collect::<Vec<_>>(), "edits": tr_edits}));
    }
    let engines: Vec<Value> = names
        .iter()
        .zip(&work)
        .zip(&wrong)
        .map(|((n, w), bad)| {
            json!({"engine": n, "wrong_rankings": bad, "itineraries": w.itineraries, "immune": w.immune, "repaired": w.repaired,
                "full_bypass": w.full, "candidate_rescans": w.candidate_rescans})
        })
        .collect();
    json!({"n": s.n, "shape": s.shape, "wells_initial": initial.len(), "wells_final": f.hubs().len(), "edits": s.edits, "queries": s.queries, "k": s.k,
        "observations": s.edits * s.queries, "adversarial": s.adversarial, "ranking_changes": changes, "stateless_enum_itineraries": base.itineraries,
        "stateless_front_itineraries": front_work.itineraries, "engines": engines, "stored_bound_checks": violations[1], "stored_bound_violations": violations[0]})
}

fn reattachment(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let (mut pairs, mut structural, mut portal_test, mut changed, mut bad_structural, mut bad_portal_test, mut front_wrong) =
        (0u64, 0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
    let (mut fsize, mut fmax, mut moves) = (0usize, 0usize, 0u64);
    for _ in 0..300 {
        let n = 40 + rng.below(400);
        let t = random_tree(n, rng.below(2) as u32, &mut rng);
        let mut f = Field::new(n, 3.0);
        for _ in 0..n / 6 {
            f.set(rng.below(n) as u32, (1 + rng.below(47)) as f64 / 16.0);
        }
        // a subtree with some internal structure and a legal new parent outside it
        let r = (1 + rng.below(n - 1)) as u32;
        let inside: Vec<u32> = (0..n as u32).filter(|&v| t.in_subtree(v, r)).collect();
        let outside: Vec<u32> = (0..n as u32).filter(|&v| !t.in_subtree(v, r)).collect();
        if inside.len() < 3 || outside.len() < 2 {
            continue;
        }
        let np = outside[rng.below(outside.len())];
        let t2 = t.reattach(r, np, (1 + rng.below(8)) as f64 * 0.25);
        // the exterior environment may change as well
        let mut f2 = f.clone();
        for _ in 0..4 {
            f2.set(outside[rng.below(outside.len())], (1 + rng.below(47)) as f64 / 16.0);
        }
        moves += 1;
        let front_old = portal_front(&t, &f, r);
        let front_new = portal_front(&t2, &f2, r);
        fsize += front_new.len();
        fmax = fmax.max(front_new.len());
        for _ in 0..40 {
            let p = inside[rng.below(inside.len())];
            let q = inside[rng.below(inside.len())];
            let th = (1 + rng.below(400)) as f64 / 64.0;
            let ds = internal_distance(&t, &f, r, p, q, th);
            let br = t.dist(p, r) + t.dist(q, r);
            let old = distance(&t, &f, p, q, th).0;
            let new = distance(&t2, &f2, p, q, th).0;
            pairs += 1;
            changed += u64::from(old != new);
            // exact answer from the cached internal value and the new portal front alone
            let via_front = eval_front(&front_new, ds, br, f.w, th);
            front_wrong += u64::from((via_front - new).abs() > 1e-12 * new);
            front_wrong += u64::from((eval_front(&front_old, ds, br, f.w, th) - old).abs() > 1e-12 * old);
            // Pass III test 1: structural boundary immunity
            if br > ds {
                structural += 1;
                bad_structural += u64::from(old != new);
            }
            // Pass III test 2: exterior lower bound above the internal value, in both environments
            let excludes = |front: &[(f64, f64, u32)]| front.iter().all(|&(e, m, _)| (br + e).hypot(m * th) > ds);
            if br > ds || (excludes(&front_old) && excludes(&front_new)) {
                portal_test += 1;
                bad_portal_test += u64::from((old - new).abs() > 1e-12 * old);
            }
        }
    }
    // the restricted and global metrics answer different questions
    let t = Tree::new(vec![NONE, 0, 1, 1, 0], vec![0.0, 4.0, 1.0, 1.0, 6.0]);
    let mut f = Field::new(5, 3.0);
    f.set(4, 0.2);
    let t2 = t.reattach(4, 1, 0.25); // move the cheap exterior well next to the habitat boundary
    let example = json!({"restricted": internal_distance(&t, &f, 1, 2, 3, 3.0), "global_before": distance(&t, &f, 2, 3, 3.0).0,
        "global_after_moving_the_exterior_well_to_the_boundary": distance(&t2, &f, 2, 3, 3.0).0});
    json!({"moves": moves, "pairs": pairs, "global_distances_changed": changed, "structural_immune": structural,
        "structural_false_immunity": bad_structural, "portal_test_immune": portal_test, "portal_test_false_immunity": bad_portal_test,
        "portal_front_wrong": front_wrong, "mean_front": fsize as f64 / moves as f64, "max_front": fmax, "example": example})
}

fn envelopes(seed: u64) -> Value {
    // MetricRevisionEnvelope and two traps
    let mut rng = Rng::new(seed);
    let t = random_tree(200, 0, &mut rng);
    let mut f = Field::new(200, 3.0);
    for _ in 0..20 {
        f.set(rng.below(200) as u32, 1.0);
    }
    // ten disjoint 10% decreases
    let base = f.clone();
    let hubs: Vec<u32> = f.hubs().iter().copied().take(10).collect();
    for &z in &hubs {
        let m = f.well[z as usize];
        f.set(z, m * 0.9);
    }
    let (mut net_fail, mut chained_width, mut net_width, mut n) = (0u64, 0.0, 0.0, 0.0);
    for _ in 0..400 {
        let (p, q) = (rng.below(200) as u32, rng.below(200) as u32);
        let th = (1 + rng.below(200)) as f64 / 64.0;
        let (old, new) = (distance(&t, &base, p, q, th).0, distance(&t, &f, p, q, th).0);
        net_fail += u64::from(new < 0.9 * old * (1.0 - 1e-12) || new > old * (1.0 + 1e-12));
        chained_width += old * (1.0 - 0.9f64.powi(10));
        net_width += old * 0.1;
        n += 1.0;
    }
    // every fiber cost doubled: the base metric did not scale, so D' >= 2D is false
    let direct_pair = (5.0f64.hypot(1.0 * 0.5), 5.0f64.hypot(2.0 * 0.5));
    let dwell = (homogeneous_cost(1.0, 3.0, 0.5, 4.0), homogeneous_cost(1.0, 6.0, 1.0, 4.0));
    json!({"net_ratio_violations": net_fail, "mean_width_chaining_ten_ratios": chained_width / n, "mean_width_net_ratio": net_width / n,
        "warps_doubled": {"D_before": direct_pair.0, "D_after": direct_pair.1, "claimed_lower_2D": 2.0 * direct_pair.0,
            "dwell_D_before": dwell.0, "dwell_D_after": dwell.1}})
}

fn journal_compaction() -> Value {
    let mut j = Journal::default();
    for i in 0..10 {
        j.push(i, 1.0);
    }
    let old_cursor = 2u64;
    let pinned_ok = j.since(old_cursor).map(|s| s.len()).ok();
    j.compact(7);
    let expired = format!("{:?}", j.since(old_cursor));
    json!({"entries_for_cursor_2_before": pinned_ok, "after_compaction_to_7": expired, "still_held": j.len(), "head": j.head()})
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let seed: u64 = args.get(3).map_or(5150, |s| s.parse().unwrap());
    let specs = [
        Spec { n: 63, shape: 0, wells: 10, edits: 60, queries: 8, k: 1, adversarial: false },
        Spec { n: 127, shape: 1, wells: 16, edits: 60, queries: 8, k: 3, adversarial: false },
        Spec { n: 127, shape: 2, wells: 30, edits: 100, queries: 8, k: 5, adversarial: false },
        Spec { n: 2000, shape: 0, wells: 64, edits: 100, queries: 6, k: 10, adversarial: false },
        Spec { n: 2000, shape: 3, wells: 200, edits: 100, queries: 6, k: 10, adversarial: false },
        Spec { n: 2000, shape: 1, wells: 8, edits: 100, queries: 6, k: 10, adversarial: false },
        Spec { n: 127, shape: 0, wells: 40, edits: 240, queries: 8, k: 1, adversarial: true },
        Spec { n: 2000, shape: 0, wells: 300, edits: 240, queries: 6, k: 1, adversarial: true },
    ];
    let mut trace = vec![];
    let seqs: Vec<Value> = specs
        .iter()
        .enumerate()
        .map(|(i, s)| sequences(s, seed + i as u64, if i < 2 { Some(&mut trace) } else { None }))
        .collect();
    let out = json!({"seed": seed, "stale_outsider": stale_outsider(), "sequences": seqs, "reattachment": reattachment(seed + 100),
        "envelopes": envelopes(seed + 200), "journal_compaction": journal_compaction()});
    fs::write(&args[1], serde_json::to_string_pretty(&out).unwrap()).unwrap();
    fs::write(&args[2], serde_json::to_string(&Value::Array(trace)).unwrap()).unwrap();
    println!("ok");
}
