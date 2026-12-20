//! R04-E: revision-safe observations, incremental repair under mutation, and lifecycle cost.
//! Usage: r04e <out.json> [seed]

use serde_json::{json, Value};
use std::hint::black_box;
use std::time::Instant;
use thist_gf04::rng::Rng;
use thist_gf05::chains::*;
use thist_gf05::dag::{ones, Closure, Dag, Scratch};
use thist_gf05::gen;
use thist_gf05::guard::*;

fn incomparable_pair(g: &Dag, rng: &mut Rng) -> (u32, u32) {
    loop {
        let (u, v) = (rng.below(g.n()) as u32, rng.below(g.n()) as u32);
        if u != v && !g.reaches(u, v) && !g.reaches(v, u) {
            return (u, v);
        }
    }
}

fn some_edge(g: &Dag, rng: &mut Rng) -> Option<(u32, u32)> {
    let edges: Vec<(u32, u32)> =
        (0..g.n()).flat_map(|u| g.succ[u].iter().map(move |&v| (u as u32, v))).collect();
    (!edges.is_empty()).then(|| edges[rng.below(edges.len())])
}

/// The study's experiment with our own seeds: the insertion delta formula, stale filters and stale positives.
fn single_edge(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let (mut added, mut delta_mismatch, mut invalid, mut stale_no, mut stale_yes) = (0u64, 0u64, 0u64, 0u64, 0u64);
    let trials = 100;
    for _ in 0..trials {
        let g = gen::random_dag(64, 0.05, &mut rng);
        let before = g.closure();
        let filter = random_extension(&g, &mut rng);
        // Insertion: P' = P union Pred*(u) x Succ*(v).
        let (u, v) = incomparable_pair(&g, &mut rng);
        let mut grown = g.clone();
        grown.insert_edge(u, v).expect("incomparable");
        let after = grown.closure();
        let mut predicted = before.clone();
        for &x in &g.cone(u, false) {
            for &y in &g.cone(v, true) {
                predicted.set(x as usize, y as usize);
            }
        }
        delta_mismatch += (0..predicted.bits.len()).map(|i| (predicted.bits[i] ^ after.bits[i]).count_ones() as u64).sum::<u64>();
        added += after.count() - before.count();
        if !extension_survives_insert(&filter, u, v) {
            invalid += 1;
            stale_no += (0..64)
                .map(|x| ones(after.row(x)).filter(|&y| !before.get(x, y) && filter[x] > filter[y]).count() as u64)
                .sum::<u64>();
        }
        // Deletion of an existing edge.
        if let Some((a, b)) = some_edge(&g, &mut rng) {
            let mut shrunk = g.clone();
            shrunk.delete_edge(a, b);
            stale_yes += before.count() - shrunk.closure().count();
        }
    }
    json!({"trials": trials, "new_relations": added, "delta_formula_mismatches": delta_mismatch,
           "insertions_invalidating_the_old_extension": invalid, "stale_false_negatives_if_kept": stale_no,
           "stale_positives_after_deletions": stale_yes})
}

/// Cached observations through long mutation histories under four invalidation rules.
fn guard_rules(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let n = 128;
    let mut rows = Vec::new();
    for (label, insert_share) in [("mostly_inserts", 0.8), ("balanced", 0.5), ("mostly_deletes", 0.2)] {
        let mut g = gen::random_dag(n, 0.03, &mut rng);
        let mut guard = RevisionGuard::new(n);
        let c0 = g.closure();
        let cache: Vec<Cached> = (0..4000)
            .map(|_| {
                let (x, y) = (rng.below(n) as u32, rng.below(n) as u32);
                Cached { x, y, reaches: c0.get(x as usize, y as usize), revision: 0 }
            })
            .collect();
        let rules = ["no_guard", "global_revision", "per_source", "per_source_and_polarity"];
        let mut used = [0u64; 4];
        let mut wrong = [0u64; 4];
        let mut touched = vec![0u64; n];
        let mut checks = 0u64;
        for _ in 0..200 {
            let insert = rng.f() < insert_share;
            let changed = if insert {
                let (u, v) = incomparable_pair(&g, &mut rng);
                g.insert_edge(u, v).expect("incomparable");
                Some(u)
            } else {
                some_edge(&g, &mut rng).map(|(u, v)| {
                    g.delete_edge(u, v);
                    u
                })
            };
            let Some(u) = changed else { continue };
            guard.changed(&g, u, insert);
            for x in g.cone(u, false) {
                touched[x as usize] = guard.revision;
            }
            let now = g.closure();
            for c in &cache {
                let truth = now.get(c.x as usize, c.y as usize);
                let allow = [true, guard.revision == c.revision, touched[c.x as usize] <= c.revision, guard.sound(c)];
                checks += 1;
                for i in 0..4 {
                    if allow[i] {
                        used[i] += 1;
                        wrong[i] += (truth != c.reaches) as u64;
                    }
                }
            }
        }
        for i in 0..4 {
            rows.push(json!({"history": label, "rule": rules[i], "observations": checks,
                             "served_from_cache": used[i] as f64 / checks as f64, "wrong_answers_served": wrong[i]}));
        }
    }
    json!(rows)
}

/// Incremental chain thresholds against a fresh closure after every mutation.
fn live_chains(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for (name, n) in [("random", 256), ("narrow", 256), ("layered", 256), ("planted", 256)] {
        let mut g = match name {
            "random" => gen::random_dag(n, 0.02, &mut rng),
            "narrow" => gen::chain_bundle(n, 8, 0.5, &mut rng),
            "layered" => gen::layered(8, 32, 2, &mut rng),
            _ => gen::planted_dim2(n, &mut rng),
        };
        let start = ancestor_cover(&g);
        let initial = start.width();
        let mut live = LiveChains::new(&g, start);
        let (mut wrong, mut broken_cover, mut mutations) = (0u64, 0u64, 0u64);
        let mut growth = Vec::new();
        for step in 0..400 {
            if step % 2 == 0 {
                let (u, v) = incomparable_pair(&g, &mut rng);
                g.insert_edge(u, v).expect("incomparable");
                live.inserted(&g, u, v);
            } else if let Some((u, v)) = some_edge(&g, &mut rng) {
                g.delete_edge(u, v);
                live.deleted(&g, u, v);
            }
            mutations += 1;
            let c = g.closure();
            broken_cover += !live.cover.verify(&c) as u64;
            for x in 0..n {
                for y in 0..n {
                    wrong += (live.th.reaches(&live.cover, x as u32, y as u32) != c.get(x, y)) as u64;
                }
            }
            if step % 50 == 49 {
                growth.push(json!({"after": step + 1, "maintained_chains": live.cover.width(),
                                   "fresh_chains": ancestor_cover(&g).width()}));
            }
        }
        rows.push(json!({"population": name, "n": n, "mutations": mutations, "initial_chains": initial,
                         "chain_splits": live.splits, "wrong_answers": wrong, "invalid_covers": broken_cover,
                         "rows_written_per_mutation": live.rows_written as f64 / mutations as f64, "growth": growth}));
    }
    json!(rows)
}

/// Closure maintained under mutation, the simplest incremental competitor.
struct LiveClosure(Closure);

impl LiveClosure {
    fn inserted(&mut self, g: &Dag, u: u32, v: u32) {
        let mut gain = self.0.row(v as usize).to_vec();
        gain[v as usize / 64] |= 1 << (v % 64);
        for x in g.cone(u, false) {
            let w = self.0.words;
            for (t, &b) in self.0.bits[x as usize * w..(x as usize + 1) * w].iter_mut().zip(&gain) {
                *t |= b;
            }
        }
    }
    fn deleted(&mut self, g: &Dag, u: u32) {
        let mut affected = vec![false; g.n()];
        for x in g.cone(u, false) {
            affected[x as usize] = true;
        }
        let w = self.0.words;
        for &x in g.topo().expect("acyclic").iter().rev() {
            if affected[x as usize] {
                let mut row = vec![0u64; w];
                for &v in &g.succ[x as usize] {
                    for (r, &b) in row.iter_mut().zip(self.0.row(v as usize)) {
                        *r |= b;
                    }
                    row[v as usize / 64] |= 1 << (v % 64);
                }
                self.0.bits[x as usize * w..(x as usize + 1) * w].copy_from_slice(&row);
            }
        }
    }
}

fn lifecycle(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for (name, n) in [("narrow", 2048), ("narrow", 8192), ("planted", 2048), ("planted", 8192), ("layered", 2048), ("layered", 8192)] {
        let mut g = match name {
            "narrow" => gen::chain_bundle(n, 8, 0.5, &mut rng),
            "planted" => gen::planted_dim2(n, &mut rng),
            _ => gen::layered(n / 32, 32, 2, &mut rng),
        };
        let mut closure = LiveClosure(g.closure());
        let cover = ancestor_cover(&g);
        let chains_before = cover.width();
        let mut live = LiveChains::new(&g, cover);
        // Time each maintenance strategy on the same mutation sequence.
        let (mut chain_us, mut closure_us, mut rebuild_us, mut interval_us) = (0.0, 0.0, 0.0, 0.0);
        let mutations = 60;
        let mut wrong = 0u64;
        for step in 0..mutations {
            let change = if step % 2 == 0 {
                let (u, v) = incomparable_pair(&g, &mut rng);
                g.insert_edge(u, v).expect("incomparable");
                Some((u, v, true))
            } else {
                some_edge(&g, &mut rng).map(|(u, v)| {
                    g.delete_edge(u, v);
                    (u, v, false)
                })
            };
            let Some((u, v, inserted)) = change else { continue };
            let t = Instant::now();
            if inserted { live.inserted(&g, u, v) } else { live.deleted(&g, u, v) }
            chain_us += t.elapsed().as_secs_f64() * 1e6;
            let t = Instant::now();
            if inserted { closure.inserted(&g, u, v) } else { closure.deleted(&g, u) }
            closure_us += t.elapsed().as_secs_f64() * 1e6;
            let t = Instant::now();
            let fresh = ancestor_cover(&g);
            black_box(Thresholds::build(&g, &fresh));
            rebuild_us += t.elapsed().as_secs_f64() * 1e6;
            let t = Instant::now();
            black_box(IntervalIndex::build(&g));
            interval_us += t.elapsed().as_secs_f64() * 1e6;
            for _ in 0..200 {
                let (x, y) = (rng.below(n) as u32, rng.below(n) as u32);
                let truth = closure.0.get(x as usize, y as usize);
                wrong += (live.th.reaches(&live.cover, x, y) != truth) as u64;
            }
        }
        wrong += (closure.0 != g.closure()) as u64;
        let queries: Vec<(u32, u32)> = (0..2000).map(|_| (rng.below(n) as u32, rng.below(n) as u32)).collect();
        let mut scratch = Scratch::new(n);
        let t = Instant::now();
        for &(x, y) in &queries {
            black_box(g.reaches_with(&mut scratch, x, y));
        }
        let traversal = t.elapsed().as_secs_f64() * 1e6 / queries.len() as f64;
        let t = Instant::now();
        for _ in 0..50 {
            for &(x, y) in &queries {
                black_box(live.th.reaches(&live.cover, black_box(x), black_box(y)));
            }
        }
        let lookup = t.elapsed().as_secs_f64() * 1e6 / (50 * queries.len()) as f64;
        let per = |total: f64| total / mutations as f64;
        // Queries per mutation above which an index costs less than traversing every time.
        let breakeven = |maintain: f64| maintain / (traversal - lookup).max(1e-9);
        rows.push(json!({
            "population": name, "n": n, "chains_before": chains_before, "chains_after": live.cover.width(),
            "wrong_answers": wrong, "traversal_us": traversal, "index_lookup_us": lookup,
            "mutation_us": {"incremental_chains": per(chain_us), "incremental_closure": per(closure_us),
                            "rebuild_chains": per(rebuild_us), "rebuild_intervals": per(interval_us)},
            "queries_per_mutation_to_repay": {"incremental_chains": breakeven(per(chain_us)),
                            "incremental_closure": breakeven(per(closure_us)),
                            "rebuild_intervals": breakeven(per(interval_us))},
            "bytes": {"chains_dense": 2 * live.th.n * live.th.w + 4 * n, "closure": closure.0.payload_bytes()},
        }));
    }
    json!(rows)
}

fn main() {
    let mut args = std::env::args().skip(1);
    let out = args.next().expect("output path");
    let seed: u64 = args.next().map_or(0x0E26_1213, |s| s.parse().expect("seed"));
    let v = json!({
        "seed": seed,
        "single_edge": single_edge(seed),
        "guard_rules": guard_rules(seed ^ 1),
        "live_chains": live_chains(seed ^ 2),
        "lifecycle": lifecycle(seed ^ 3),
    });
    std::fs::write(&out, serde_json::to_string_pretty(&v).unwrap()).unwrap();
    println!("written {out}");
}
