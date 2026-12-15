//! R05-D, the economics of change: whole query/edit lifecycles and field publication.
//! usage: e_life <out.json> <durable-scratch-dir> [seed]

use serde_json::{json, Value};
use std::collections::HashSet;
use std::fs;
use std::io::Write;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use thist_gf06::field::{Chunked, PublishError, Published, Radix, Snapshot, CHUNK};
use thist_gf06::forest::{random_tree, Field, Tree};
use thist_gf06::util::{timed, Rng};
use thist_gf06::validity::{stateless_enum, stateless_front, LowerBound, Query, Ranking, Witness, Work};

#[derive(Clone, Copy, PartialEq)]
enum Load {
    Remote,
    Central,
    Mixed,
}

fn edits(t: &Tree, f: &Field, qs: &[Query], load: Load, count: usize, rng: &mut Rng) -> Vec<(u32, f64)> {
    let n = t.n();
    let far: Vec<u32> = {
        let mut v: Vec<(f64, u32)> = (0..n as u32)
            .map(|z| (qs.iter().map(|q| t.dist(q.p, z)).fold(f64::INFINITY, f64::min), z))
            .collect();
        v.sort_by(|a, b| b.0.total_cmp(&a.0));
        v.into_iter().take(n / 20).map(|x| x.1).collect()
    };
    let mut field = f.clone();
    (0..count)
        .map(|i| {
            let z = match load {
                Load::Remote => far[rng.below(far.len())],
                Load::Central => rng.below(64.min(n)) as u32,
                Load::Mixed => {
                    if i % 3 == 0 && !field.hubs().is_empty() {
                        field.hubs()[rng.below(field.hubs().len())]
                    } else {
                        rng.below(n) as u32
                    }
                }
            };
            let m = if field.well[z as usize].is_finite() && rng.below(2) == 0 { field.w } else { (1 + rng.below(47)) as f64 / 16.0 };
            field.set(z, m);
            (z, m)
        })
        .collect()
}

fn lifecycle(n: usize, shape: u32, wells: usize, load: Load, enumerate: bool, seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let (t, t_skel) = timed(|| random_tree(n, shape, &mut rng));
    let mut f = Field::new(n, 3.0);
    while f.hubs().len() < wells {
        f.set(rng.below(n) as u32, (1 + rng.below(47)) as f64 / 16.0);
    }
    // six queries over the whole population, two over a scope far from the query
    let qs: Vec<Query> = (0..8)
        .map(|i| {
            let p = rng.below(n) as u32;
            let mut cands: Vec<(u32, f64)> = (0..n).map(|v| (v as u32, (1 + rng.below(200)) as f64 / 64.0)).collect();
            if i >= 6 {
                cands.sort_by(|a, b| t.dist(p, b.0).total_cmp(&t.dist(p, a.0)));
                cands.truncate(n / 5);
            }
            Query { p, cands, k: 10 }
        })
        .collect();
    let script = edits(&t, &f, &qs, load, 40, &mut rng);

    // reference rankings from the strongest stateless baseline, timed as an engine of its own
    let run_stateless = |enumer: bool| -> (Vec<Vec<Ranking>>, f64, u64) {
        let mut field = f.clone();
        let mut w = Work::default();
        let (out, secs) = timed(|| {
            script
                .iter()
                .map(|&(z, m)| {
                    field.set(z, m);
                    qs.iter()
                        .map(|q| if enumer { stateless_enum(&t, &field, q, &mut w) } else { stateless_front(&t, &field, q, &mut w) })
                        .collect()
                })
                .collect()
        });
        (out, secs, w.itineraries)
    };
    let (truth, t_front, w_front) = run_stateless(false);
    let mut engines = vec![json!({"engine": "stateless_front", "build_s": 0.0, "serve_s": t_front, "itineraries": w_front, "cache_bytes": 0, "wrong": 0})];
    if enumerate {
        let (res, secs, w) = run_stateless(true);
        let wrong = res.iter().zip(&truth).map(|(a, b)| a.iter().zip(b).filter(|(x, y)| x != y).count()).sum::<usize>();
        engines.push(json!({"engine": "stateless_enum", "build_s": 0.0, "serve_s": secs, "itineraries": w, "cache_bytes": 0, "wrong": wrong}));
    }
    let cands_total: usize = qs.iter().map(|q| q.cands.len()).sum();
        {
            let mut field = f.clone();
            let mut w = Work::default();
            let (mut wrong, mut serve, mut skipped) = (0usize, 0.0, 0u64);
            let (mut ranks, build) = timed(|| qs.iter().map(|q| stateless_front(&t, &field, q, &mut w)).collect::<Vec<Ranking>>());
            for (step, &(z, m)) in script.iter().enumerate() {
                let (_, s) = timed(|| {
                    field.set(z, m);
                    for (r, q) in ranks.iter_mut().zip(&qs) {
                        if r.len() == q.k && t.dist(q.p, z) > r[q.k - 1].0 {
                            skipped += 1;
                        } else {
                            *r = stateless_front(&t, &field, q, &mut w);
                        }
                    }
                });
                serve += s;
                wrong += ranks.iter().zip(&truth[step]).filter(|(a, b)| a != b).count();
            }
            engines.push(json!({"engine": "front_immune_control", "build_s": build, "serve_s": serve, "itineraries": w.itineraries,
                "immune": skipped, "cache_bytes": 0, "wrong": wrong}));
        }
    for name in ["lower_bound_transport", "witness_adaptive", "lower_bound_front_build", "witness_front_build"] {
        let mut field = f.clone();
        let mut w = Work::default();
        let mut wb = Work::default();
        let mut journal = vec![];
        let mut wrong = 0usize;
        let mut serve = 0.0;
        let build;
        if name.starts_with("lower_bound") {
            let (mut es, s) = timed(|| qs.iter().map(|q| if name.ends_with("front_build") { LowerBound::from_front(&t, &field, q, 0, &mut wb) } else { LowerBound::new(&t, &field, q, 0, &mut wb) }).collect::<Vec<_>>());
            build = s;
            for (step, &(z, m)) in script.iter().enumerate() {
                let (got, s) = timed(|| {
                    journal.push((z, field.well[z as usize]));
                    field.set(z, m);
                    es.iter_mut().zip(&qs).map(|(e, q)| e.update(&t, &field, q, &journal, &mut w).clone()).collect::<Vec<_>>()
                });
                serve += s;
                wrong += got.iter().zip(&truth[step]).filter(|(a, b)| a != b).count();
            }
        } else {
            let (mut es, s) = timed(|| qs.iter().map(|q| if name.ends_with("front_build") { Witness::from_front(&t, &field, q, 0, &mut wb) } else { Witness::new(&t, &field, q, 0, true, &mut wb) }).collect::<Vec<_>>());
            build = s;
            for e in &mut es {
                e.lazy = true;
                e.reseed_above = Some(4.0);
            }
            for (step, &(z, m)) in script.iter().enumerate() {
                let (got, s) = timed(|| {
                    journal.push((z, field.well[z as usize]));
                    field.set(z, m);
                    es.iter_mut().zip(&qs).map(|(e, q)| e.update(&t, &field, q, &journal, &mut w).clone()).collect::<Vec<_>>()
                });
                serve += s;
                wrong += got.iter().zip(&truth[step]).filter(|(a, b)| a != b).count();
            }
        }
        let per_pair = if name.starts_with("lower_bound") { 16 } else { 40 };
        engines.push(json!({"engine": name, "build_s": build, "serve_s": serve, "itineraries": w.itineraries, "build_itineraries": wb.itineraries,
            "immune": w.immune, "repaired": w.repaired, "full": w.full, "rescans": w.candidate_rescans,
            "cache_bytes": per_pair * cands_total, "wrong": wrong}));
    }
    json!({"n": n, "shape": shape, "wells": wells, "load": match load { Load::Remote => "remote", Load::Central => "central", Load::Mixed => "mixed" },
        "queries": 8, "edits": 40, "skeleton_build_s": t_skel, "engines": engines})
}

fn publication(n: usize) -> Value {
    let gens = 21usize;
    let mut rng = Rng::new(n as u64);
    let idx: Vec<usize> = (0..2000).map(|_| rng.below(n)).collect();
    let (_, t_dense) = timed(|| {
        let mut cur = vec![3.0f64; n];
        for &i in &idx {
            let mut next = cur.clone();
            next[i] = 1.0;
            cur = std::hint::black_box(next);
        }
    });
    let (_, t_chunk) = timed(|| {
        let mut cur = Chunked::new(n, 3.0);
        for &i in &idx {
            cur = std::hint::black_box(cur.with(i, 1.0));
        }
    });
    let (_, t_radix) = timed(|| {
        let mut cur = Radix::new(n, 3.0);
        for &i in &idx {
            cur = std::hint::black_box(cur.with(i, 1.0));
        }
    });
    let mut history = vec![Chunked::new(n, 3.0)];
    for &i in idx.iter().take(gens - 1) {
        let next = history.last().unwrap().with(i, 1.0);
        history.push(next);
    }
    let unique: HashSet<*const [f64; CHUNK]> = history.iter().flat_map(|g| g.chunks.iter().map(Arc::as_ptr)).collect();
    let directory = gens * history[0].chunks.len() * std::mem::size_of::<Arc<[f64; CHUNK]>>();
    let ok = history.last().unwrap().get(idx[gens - 2]) == 1.0 && history[0].get(idx[gens - 2]) == 3.0;
    json!({"n": n, "updates": idx.len(), "us_per_update": {"dense": 5e2 * t_dense, "chunked": 5e2 * t_chunk, "radix": 5e2 * t_radix},
        "retained_21_generations_bytes": {"dense": 8 * n * gens, "chunk_payload_unique": unique.len() * CHUNK * 8, "chunk_directories": directory},
        "old_generation_unchanged": ok})
}

/// Readers pin snapshots while a writer publishes; two far-apart entries must always equal the generation.
fn concurrency(torn: bool) -> Value {
    let n = 100_000;
    let (i, j) = (7usize, 90_000usize);
    let p = Arc::new(Published::new(Snapshot { generation: 0, skeleton_generation: 0, values: Chunked::new(n, 0.0) }));
    let stop = Arc::new(AtomicBool::new(false));
    let bad = Arc::new(AtomicU64::new(0));
    let reads = Arc::new(AtomicU64::new(0));
    let readers: Vec<_> = (0..3)
        .map(|_| {
            let (p, stop, bad, reads) = (p.clone(), stop.clone(), bad.clone(), reads.clone());
            std::thread::spawn(move || {
                while !stop.load(Ordering::Relaxed) {
                    let s = p.pin();
                    let (a, b) = (s.values.get(i), s.values.get(j));
                    // the pinned snapshot must not move under the reader either
                    std::thread::yield_now();
                    if a != b || s.values.get(i) != a {
                        bad.fetch_add(1, Ordering::Relaxed);
                    }
                    reads.fetch_add(1, Ordering::Relaxed);
                }
            })
        })
        .collect();
    let rounds = 20_000u64;
    let mut published = 0u64;
    while published < rounds {
        let s = p.pin();
        let g = s.generation;
        let v = (published + 1) as f64;
        if torn {
            // negative control: the two halves of one logical edit published separately
            p.publish(g, s.values.with(i, v), 0).unwrap();
            std::thread::yield_now();
            let s2 = p.pin();
            p.publish(s2.generation, s2.values.with(j, v), 0).unwrap();
        } else {
            p.publish(g, s.values.with(i, v).with(j, v), 0).unwrap();
        }
        published += 1;
    }
    stop.store(true, Ordering::Relaxed);
    for r in readers {
        r.join().unwrap();
    }
    let current = p.pin();
    let interrupted = {
        let _abandoned = current.values.with(i, -1.0); // built, never published
        p.pin().values.get(i) != -1.0
    };
    let stale = matches!(p.publish(current.generation - 1, current.values.clone(), 0), Err(PublishError::Stale { .. }));
    json!({"torn_control": torn, "publications": rounds, "reads": reads.load(Ordering::Relaxed), "inconsistent_reads": bad.load(Ordering::Relaxed),
        "abandoned_build_invisible": interrupted, "stale_base_refused": stale})
}

/// Optional durability: a synced 12-byte delta record per edit, against rewriting the whole field.
fn durable(dir: &str, n: usize) -> Value {
    fs::create_dir_all(dir).unwrap();
    let delta = format!("{dir}/delta.log");
    let full = format!("{dir}/full.bin");
    let mut log = fs::File::create(&delta).unwrap();
    let (_, t_delta) = timed(|| {
        for i in 0..40u32 {
            log.write_all(&i.to_le_bytes()).unwrap();
            log.write_all(&1.5f64.to_le_bytes()).unwrap();
            log.sync_data().unwrap();
        }
    });
    let bytes = vec![0u8; n * 8];
    let (_, t_full) = timed(|| {
        for _ in 0..40 {
            let tmp = format!("{full}.tmp");
            let mut h = fs::File::create(&tmp).unwrap();
            h.write_all(&bytes).unwrap();
            h.sync_all().unwrap();
            drop(h);
            fs::rename(&tmp, &full).unwrap();
        }
    });
    fs::remove_file(&delta).ok();
    fs::remove_file(&full).ok();
    json!({"n": n, "edits": 40, "ms_per_synced_delta": 1e3 * t_delta / 40.0, "ms_per_synced_full_snapshot": 1e3 * t_full / 40.0})
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let seed: u64 = args.get(3).map_or(777, |s| s.parse().unwrap());
    let mut runs = vec![];
    for (n, shape, wells, enumerate) in [(10_000usize, 0u32, 32usize, false), (10_000, 0, 1000, false), (100_000, 0, 32, false), (100_000, 0, 1000, false), (100_000, 1, 32, false)] {
        for load in [Load::Remote, Load::Central, Load::Mixed] {
            eprintln!("lifecycle n={n} wells={wells}");
            runs.push(lifecycle(n, shape, wells, load, enumerate, seed + n as u64 + wells as u64 + shape as u64));
        }
    }
    let out = json!({"seed": seed, "lifecycles": runs, "publication": [publication(10_000), publication(100_000), publication(1_000_000)],
        "concurrency": [concurrency(false), concurrency(true)], "durability": [durable(&args[2], 100_000)]});
    fs::write(&args[1], serde_json::to_string_pretty(&out).unwrap()).unwrap();
    println!("ok");
}
