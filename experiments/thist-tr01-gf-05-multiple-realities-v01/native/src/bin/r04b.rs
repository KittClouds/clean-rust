//! R04-B: recognising simple orders, the representation frontier, partial realizers and occurrences.
//! Usage: r04b <out.json> [seed]

use serde_json::{json, Value};
use std::hint::black_box;
use std::time::Instant;
use thist_gf04::rng::Rng;
use thist_gf05::chains::*;
use thist_gf05::dag::{ones, Closure, Dag, Scratch};
use thist_gf05::dim2::*;
use thist_gf05::gen;
use thist_gf05::occurrence::PathCounts;

/// All naturally labelled orders on n elements: element k is added above any down-closed set of the earlier ones.
fn exhaust(n: usize, k: usize, order: u64, stats: &mut [u64; 5]) {
    if k == n {
        let mut c = Closure::empty(n);
        for x in 0..n {
            for y in 0..n {
                if order >> (8 * x + y) & 1 == 1 {
                    c.set(x, y);
                }
            }
        }
        let truth = brute_dim_le_2(n, order);
        stats[0] += 1;
        match recognize(&c) {
            Dim2::Realizer { first, second } => {
                stats[1] += 1;
                stats[3] += (!truth || realizer_errors(&c, &first, &second) != 0) as u64;
            }
            Dim2::Obstruction { chain } => {
                stats[2] += 1;
                stats[3] += (truth || !verify_witness(&c, &chain)) as u64;
                stats[4] = stats[4].max(chain.len() as u64);
            }
        }
        return;
    }
    for down in 0u32..1 << k {
        let closed = (0..k).all(|y| {
            down >> y & 1 == 0 || (0..k).all(|x| order >> (8 * x + y) & 1 == 0 || down >> x & 1 == 1)
        });
        if closed {
            let mut next = order;
            for x in 0..k {
                if down >> x & 1 == 1 {
                    next |= 1 << (8 * x + k);
                }
            }
            exhaust(n, k + 1, next, stats);
        }
    }
}

fn exhaustive(max: usize) -> Value {
    let rows: Vec<Value> = (2..=max)
        .map(|n| {
            let mut s = [0u64; 5];
            let t = Instant::now();
            exhaust(n, 0, 0, &mut s);
            json!({"n": n, "naturally_labelled_orders": s[0], "dim_at_most_2": s[1], "obstructed": s[2],
                   "disagreements_or_bad_certificates": s[3], "longest_witness": s[4], "seconds": t.elapsed().as_secs_f64()})
        })
        .collect();
    json!(rows)
}

fn recognise_row(name: &str, g: &Dag) -> Value {
    let t = Instant::now();
    let c = g.closure();
    let closure_ms = t.elapsed().as_secs_f64() * 1e3;
    let inc_edges = incomparability(&c).count() / 2;
    let t = Instant::now();
    let r = recognize(&c);
    let ms = t.elapsed().as_secs_f64() * 1e3;
    let mut row = json!({"population": name, "n": g.n(), "relations": c.count(), "incomparable_pairs": inc_edges,
                         "closure_ms": closure_ms, "recognise_ms": ms});
    match r {
        Dim2::Realizer { first, second } => {
            row["result"] = json!("dim <= 2");
            row["realizer_errors"] = json!(realizer_errors(&c, &first, &second));
            row["both_linear_extensions"] = json!(is_linear_extension(&c, &first) && is_linear_extension(&c, &second));
        }
        Dim2::Obstruction { chain } => {
            row["result"] = json!("dim >= 3");
            row["witness_length"] = json!(chain.len());
            row["witness_verified"] = json!(verify_witness(&c, &chain));
        }
    }
    row
}

fn recognition(seed: u64) -> Value {
    let mut rows = Vec::new();
    for n in 2..=8 {
        rows.push(recognise_row(&format!("standard_S{n}"), &gen::standard_example(n)));
    }
    for n in [16, 32, 64] {
        rows.push(recognise_row(&format!("standard_S{n}"), &gen::standard_example(n)));
    }
    let mut rng = Rng::new(seed);
    for n in [12, 24, 32, 64, 128, 256, 512, 1024] {
        for rep in 0..3 {
            let mut row = recognise_row("planted_dim2", &gen::planted_dim2(n, &mut rng));
            row["rep"] = json!(rep);
            rows.push(row);
        }
    }
    for n in [64, 128, 256, 512] {
        rows.push(recognise_row("random_p_0.05", &gen::random_dag(n, 0.05, &mut rng)));
        rows.push(recognise_row("random_recursive_tree", &gen::tree_plus(n, 0, &mut rng)));
        rows.push(recognise_row("tree_plus_2pct_edges", &gen::tree_plus(n, n / 50, &mut rng)));
    }
    json!(rows)
}

/// Pairs on which `f` differs from the closure, and the number of pairs checked.
fn check(c: &Closure, f: impl Fn(u32, u32) -> bool) -> (u64, u64) {
    let n = c.n;
    let mut wrong = 0;
    for x in 0..n {
        for y in 0..n {
            wrong += (f(x as u32, y as u32) != c.get(x, y)) as u64;
        }
    }
    (wrong, (n * n) as u64)
}

fn ns_per(queries: &[(u32, u32)], mut f: impl FnMut(u32, u32) -> bool) -> f64 {
    let mut best = f64::INFINITY;
    for _ in 0..5 {
        let t = Instant::now();
        let mut hits = 0u64;
        for &(x, y) in queries {
            hits += f(black_box(x), black_box(y)) as u64;
        }
        black_box(hits);
        best = best.min(t.elapsed().as_secs_f64() * 1e9 / queries.len() as f64);
    }
    best
}

fn timed<T>(f: impl FnOnce() -> T) -> (T, f64) {
    let t = Instant::now();
    let v = f();
    (v, t.elapsed().as_secs_f64() * 1e3)
}

fn representation_row(name: &str, g: &Dag, rng: &mut Rng) -> Value {
    let n = g.n();
    let (c, closure_ms) = timed(|| g.closure());
    let ((min, antichain), min_ms) = timed(|| minimum_cover(&c));
    let (path, path_ms) = timed(|| path_cover(g));
    let (anc, anc_ms) = timed(|| ancestor_cover(g));
    let queries: Vec<(u32, u32)> = (0..200_000).map(|_| (rng.below(n) as u32, rng.below(n) as u32)).collect();
    let mut covers = Vec::new();
    for (label, cover, build) in [("minimum", &min, closure_ms + min_ms), ("path", &path, path_ms), ("ancestor", &anc, anc_ms)] {
        let (th, th_ms) = timed(|| Thresholds::build(g, cover));
        let sparse = SparseThresholds::from_dense(&th);
        let rank_bytes = if n < 65_535 { 2 } else { 4 };
        let mut lengths: Vec<usize> = cover.chains.iter().map(Vec::len).collect();
        lengths.sort_unstable();
        // Thresholds need only the rank width, which one byte covers for chains shorter than 255.
        let longest = *lengths.last().unwrap_or(&0);
        let narrow_width = if longest < 255 { 1 } else { 2 };
        covers.push(json!({
            "cover": label, "chains": cover.width(), "cover_verified": cover.verify(&c),
            "cover_ms": build, "threshold_build_ms": th_ms,
            "dense_bytes": rank_bytes * (th.n * th.w + 2 * n),
            "dense_bytes_narrow_ranks": narrow_width * th.n * th.w + 2 * rank_bytes * n,
            "chain_length": {"longest": longest, "median": lengths[lengths.len() / 2],
                             "singletons": lengths.iter().filter(|&&l| l == 1).count()},
            "sparse_bytes": 2 * rank_bytes * sparse.entry.len() + 4 * (n + 1) + 2 * rank_bytes * n,
            "finite_fraction": th.finite_entries() as f64 / (th.n * th.w) as f64,
            "dense_wrong": check(&c, |x, y| th.reaches(cover, x, y)).0,
            "sparse_wrong": check(&c, |x, y| sparse.reaches(cover, x, y)).0,
            "dense_ns": ns_per(&queries, |x, y| th.reaches(cover, x, y)),
            "sparse_ns": ns_per(&queries, |x, y| sparse.reaches(cover, x, y)),
        }));
    }
    let (ix, ix_ms) = timed(|| IntervalIndex::build(g));
    let mut scratch = Scratch::new(n);
    let dim2 = (n <= 1024).then(|| {
        let (r, ms) = timed(|| recognize(&c));
        match r {
            Dim2::Realizer { first, second } => {
                let ok = |x: u32, y: u32| {
                    let (x, y) = (x as usize, y as usize);
                    first[x] < first[y] && second[x] < second[y]
                };
                json!({"applies": true, "bytes": if n <= 65_536 { 4 * n } else { 8 * n }, "build_ms": closure_ms + ms,
                       "wrong": check(&c, ok).0, "ns": ns_per(&queries, ok)})
            }
            Dim2::Obstruction { .. } => json!({"applies": false, "build_ms": closure_ms + ms}),
        }
    });
    json!({
        "population": name, "n": n, "edges": g.edges(), "relations": c.count(),
        "width": min.width(), "antichain_certificate": antichain.len(), "antichain_verified": is_antichain(&c, &antichain),
        "closure_bytes": c.payload_bytes(), "closure_ms": closure_ms,
        "closure_ns": ns_per(&queries, |x, y| c.get(x as usize, y as usize)),
        "traversal_ns": ns_per(&queries[..4_000], |x, y| g.reaches_with(&mut scratch, x, y)),
        "adjacency_bytes": 4 * g.edges() + 4 * (n + 1),
        "covers": covers,
        "intervals": {"bytes": ix.payload_bytes(), "intervals": ix.interval.len(), "build_ms": ix_ms,
                      "wrong": check(&c, |x, y| ix.reaches(x, y)).0, "ns": ns_per(&queries, |x, y| ix.reaches(x, y))},
        "two_labels": dim2,
    })
}

fn populations(n: usize, rng: &mut Rng) -> Vec<(&'static str, Dag)> {
    vec![
        ("random_tree", gen::tree_plus(n, 0, rng)),
        ("tree_plus_5pct", gen::tree_plus(n, n / 20, rng)),
        ("planted_dim2", gen::planted_dim2(n, rng)),
        ("narrow_8_chains", gen::chain_bundle(n, 8, 0.5, rng)),
        ("wide_n/8_chains", gen::chain_bundle(n, n / 8, 0.5, rng)),
        ("layered_2_parents", gen::layered(n / 32, 32, 2, rng)),
        ("random_sparse", gen::random_dag(n, 3.0 / n as f64, rng)),
        ("random_dense", gen::random_dag(n, 0.05, rng)),
        ("serial_diamonds", gen::serial_diamonds((n - 1) / 3)),
        ("standard_example", gen::standard_example(n / 2)),
    ]
}

fn representations(sizes: &[usize], seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for &n in sizes {
        for (name, g) in populations(n, &mut rng) {
            rows.push(representation_row(name, &g, &mut rng));
        }
    }
    json!(rows)
}

/// Source-specific two-dimensional maps and the width-sized full realizer, against the chain threshold index.
fn atlases(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for n in [64, 128, 256, 512] {
        for name in ["planted_dim2", "random_p_0.05"] {
            let g = if name == "planted_dim2" { gen::planted_dim2(n, &mut rng) } else { gen::random_dag(n, 0.05, &mut rng) };
            let c = g.closure();
            let (cover, _) = minimum_cover(&c);
            let topo = g.topo().unwrap();
            let (atlas, ms) = timed(|| SourceMaps::build(&c, &cover, &topo));
            let all_linear = atlas.extensions.iter().all(|e| is_linear_extension(&c, e));
            rows.push(json!({
                "population": name, "n": n, "width": cover.width(), "maps": atlas.maps(), "build_ms": ms,
                "all_linear_extensions": all_linear,
                "source_map_wrong": check(&c, |x, y| atlas.reaches(x, y)).0,
                "full_realizer_wrong": check(&c, |x, y| atlas.full_reaches(x, y)).0,
                "atlas_ranks_per_element": 2 * atlas.maps(),
                "threshold_ranks_per_element": cover.width(),
                "atlas_bytes": 2 * 2 * atlas.maps() * n + 2 * n,
                "threshold_bytes": 2 * n * cover.width() + 4 * n,
            }));
        }
    }
    json!(rows)
}

/// The first study's search, kept as a baseline: add random linear extensions that reverse something new until
/// every incomparable pair is reversed, on orders that two extensions realise.
fn greedy_baseline(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for n in [64usize, 128, 256] {
        let g = gen::planted_dim2(n, &mut rng);
        let c = g.closure();
        let mut open: Vec<(u32, u32)> = (0..n as u32)
            .flat_map(|x| (0..n as u32).map(move |y| (x, y)))
            .filter(|&(x, y)| x != y && !c.get(x as usize, y as usize) && !c.get(y as usize, x as usize))
            .collect();
        let (mut kept, mut drawn) = (0u64, 0u64);
        while !open.is_empty() && drawn < 100_000 {
            let e = random_extension(&g, &mut rng);
            drawn += 1;
            let before = open.len();
            // (x, y) is done once some kept extension places y before x.
            open.retain(|&(x, y)| e[x as usize] < e[y as usize]);
            kept += (open.len() < before) as u64;
        }
        rows.push(json!({"n": n, "extensions_drawn": drawn, "extensions_kept": kept, "pairs_left": open.len(),
                         "recogniser_extensions": 2}));
    }
    json!(rows)
}

fn partial(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    let n = 2048;
    for (name, g) in populations(n, &mut rng) {
        let c = g.closure();
        let negatives: Vec<(u32, u32)> = std::iter::repeat_with(|| (rng.below(g.n()) as u32, rng.below(g.n()) as u32))
            .filter(|&(x, y)| x != y && !c.get(x as usize, y as usize))
            .take(100_000)
            .collect();
        for k in [1, 2, 4, 8] {
            for kind in ["random_order", "depth_first", "depth_first_mirrored"] {
                let mut ext: Vec<Vec<u32>> = Vec::new();
                for i in 0..k {
                    let e = match kind {
                        "random_order" => random_extension(&g, &mut rng),
                        "depth_first" => dfs_extension(&g, &mut rng, None),
                        _ => {
                            let prior = (i % 2 == 1).then(|| ext[i - 1].clone());
                            dfs_extension(&g, &mut rng, prior.as_deref())
                        }
                    };
                    ext.push(e);
                }
                let pass = |x: u32, y: u32| ext.iter().all(|e| e[x as usize] < e[y as usize]);
                let rejected = negatives.iter().filter(|&&(x, y)| !pass(x, y)).count();
                let false_rejections =
                    (0..g.n()).map(|x| ones(c.row(x)).filter(|&y| !pass(x as u32, y as u32)).count()).sum::<usize>();
                rows.push(json!({"population": name, "n": g.n(), "k": k, "kind": kind,
                                 "all_linear_extensions": ext.iter().all(|e| is_linear_extension(&c, e)),
                                 "negative_queries_rejected": rejected as f64 / negatives.len() as f64,
                                 "false_rejections": false_rejections, "bytes": 2 * k * g.n()}));
            }
        }
    }
    json!(rows)
}

fn occurrences(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for k in [1usize, 4, 10, 20, 40, 80, 120, 130] {
        let g = gen::serial_diamonds(k);
        let p = PathCounts::build(&g);
        let last = (g.n() - 1) as u32;
        let paths = p.count[last as usize];
        let mut roundtrip_failures = 0;
        let mut ns = None;
        if let Some(total) = paths {
            let ranks: Vec<u128> = (0..2000).map(|_| ((rng.next_u64() as u128) << 64 | rng.next_u64() as u128) % total).collect();
            let t = Instant::now();
            for &r in &ranks {
                let path = p.decode(&g, last, r).expect("in range");
                black_box(&path);
            }
            ns = Some(t.elapsed().as_secs_f64() * 1e9 / ranks.len() as f64);
            for &r in &ranks {
                let path = p.decode(&g, last, r).expect("in range");
                roundtrip_failures += (p.encode(&g, &path) != Some(r)) as u32;
            }
        }
        rows.push(json!({
            "diamonds": k, "identities": g.n(), "paths_to_last": paths.map(|v| v.to_string()),
            "eager_unfolded_occurrences": p.unfolded_size().map(|v| v.to_string()),
            "implicit_bytes": 16 * g.n(), "decode_ns": ns, "roundtrip_failures": roundtrip_failures,
        }));
    }
    json!(rows)
}

fn main() {
    let mut args = std::env::args().skip(1);
    let out = args.next().expect("output path");
    let seed: u64 = args.next().map_or(0x0526_1213, |s| s.parse().expect("seed"));
    let v = json!({
        "seed": seed,
        "exhaustive": exhaustive(8),
        "recognition": recognition(seed),
        "representations": representations(&[256, 1024, 4096], seed ^ 1),
        "atlases": atlases(seed ^ 2),
        "partial_realizers": partial(seed ^ 3),
        "occurrences": occurrences(seed ^ 4),
        "greedy_baseline": greedy_baseline(seed ^ 5),
    });
    std::fs::write(&out, serde_json::to_string_pretty(&v).unwrap()).unwrap();
    println!("written {out}");
}
