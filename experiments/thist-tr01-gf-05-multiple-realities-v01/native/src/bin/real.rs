//! Real recorded relations of this repository: commit lineage, Git object containment, crate dependency.
//! Usage: real <data-dir> <out.json>

use serde::Deserialize;
use serde_json::{json, Value};
use std::time::Instant;
use thist_gf04::rng::Rng;
use thist_gf05::chains::*;
use thist_gf05::dag::{Closure, Dag, Scratch};
use thist_gf05::dim2::*;
use thist_gf05::occurrence::PathCounts;

#[derive(Deserialize)]
struct Export {
    commit: String,
    n: usize,
    edges: Vec<(u32, u32)>,
    #[serde(default)]
    tracked_entries: u64,
    #[serde(default)]
    same_object_twice_in_one_directory: u64,
    #[serde(default)]
    shadowed_paths: u64,
    #[serde(default)]
    unresolved_path_dependencies: std::collections::BTreeMap<String, u64>,
    #[serde(default)]
    edges_leaving_the_population: u64,
    #[serde(default)]
    directory_contains: Vec<(u32, u32)>,
}

fn shape(g: &Dag) -> Value {
    let multi = g.pred.iter().filter(|p| p.len() > 1).count();
    let (roots, sinks) = (g.pred.iter().filter(|p| p.is_empty()).count(), g.succ.iter().filter(|s| s.is_empty()).count());
    let max_parents = g.pred.iter().map(Vec::len).max().unwrap_or(0);
    json!({"nodes": g.n(), "edges": g.edges(), "roots": roots, "sinks": sinks, "nodes_with_several_parents": multi,
           "max_parents": max_parents, "closure_bytes_packed": g.n() * g.n().div_ceil(8)})
}

/// Full treatment, for graphs small enough to close.
fn small(g: &Dag) -> Value {
    let c: Closure = g.closure();
    let (min, antichain) = minimum_cover(&c);
    let anc = ancestor_cover(g);
    let th = Thresholds::build(g, &anc);
    let sparse = SparseThresholds::from_dense(&th);
    let ix = IntervalIndex::build(g);
    let n = g.n() as u32;
    let mut wrong = 0u64;
    for x in 0..n {
        for y in 0..n {
            let truth = c.get(x as usize, y as usize);
            wrong += (th.reaches(&anc, x, y) != truth) as u64
                + (sparse.reaches(&anc, x, y) != truth) as u64
                + (ix.reaches(x, y) != truth) as u64;
        }
    }
    let t = Instant::now();
    let recognised = recognize(&c);
    let ms = t.elapsed().as_secs_f64() * 1e3;
    let dimension = match recognised {
        Dim2::Realizer { first, second } => {
            json!({"result": "dim <= 2", "realizer_errors": realizer_errors(&c, &first, &second), "recognise_ms": ms})
        }
        Dim2::Obstruction { chain } => {
            json!({"result": "dim >= 3", "witness_length": chain.len(), "witness_verified": verify_witness(&c, &chain),
                   "recognise_ms": ms})
        }
    };
    json!({"relations": c.count(), "width": min.width(), "antichain_verified": is_antichain(&c, &antichain),
           "antichain_size": antichain.len(), "ancestor_chains": anc.width(), "path_chains": path_cover(g).width(),
           "wrong_answers": wrong, "dimension": dimension,
           "bytes": {"closure": c.payload_bytes(), "thresholds_dense": 2 * (th.n * th.w + 2 * th.n),
                     "thresholds_sparse": 4 * sparse.entry.len() + 4 * (th.n + 1) + 4 * th.n,
                     "intervals": ix.payload_bytes(), "two_labels_if_dim2": 4 * th.n}})
}

/// The containment DAG is too large to close: interval index and path counts, verified on sampled pairs.
fn large(g: &Dag, e: &Export) -> Value {
    let t = Instant::now();
    let ix = IntervalIndex::build(g);
    let build_ms = t.elapsed().as_secs_f64() * 1e3;
    let mut rng = Rng::new(0x5EA1);
    let mut scratch = Scratch::new(g.n());
    let mut pairs = Vec::new();
    // Half the pairs are true by construction (random walks), half uniform.
    while pairs.len() < 5_000 {
        let x = rng.below(g.n()) as u32;
        let mut y = x;
        for _ in 0..1 + rng.below(8) {
            let s = &g.succ[y as usize];
            if s.is_empty() {
                break;
            }
            y = s[rng.below(s.len())];
        }
        if x != y {
            pairs.push((x, y));
        }
    }
    pairs.extend((0..5_000).map(|_| (rng.below(g.n()) as u32, rng.below(g.n()) as u32)));
    let t = Instant::now();
    let truth: Vec<bool> = pairs.iter().map(|&(x, y)| g.reaches_with(&mut scratch, x, y)).collect();
    let bfs_us = t.elapsed().as_secs_f64() * 1e6 / pairs.len() as f64;
    let wrong = pairs.iter().zip(&truth).filter(|(&(x, y), &t)| ix.reaches(x, y) != t).count();
    let t = Instant::now();
    for _ in 0..20 {
        for &(x, y) in &pairs {
            std::hint::black_box(ix.reaches(x, y));
        }
    }
    let ix_us = t.elapsed().as_secs_f64() * 1e6 / (20 * pairs.len()) as f64;
    let paths = PathCounts::build(g);
    let occurrences = paths.unfolded_size().expect("fits u128");
    // Every tracked path is one occurrence, except repeats of one object inside one directory (one edge here).
    let cover = path_cover(g);
    json!({"interval_index": {"bytes": ix.payload_bytes(), "intervals": ix.interval.len(), "build_ms": build_ms,
                              "query_us": ix_us}, "sampled_pairs": pairs.len(), "true_pairs": truth.iter().filter(|&&t| t).count(),
           "wrong_answers": wrong, "traversal_us": bfs_us, "path_chains": cover.width(),
           "occurrences_by_path_count": occurrences.to_string(),
           "tracked_entries_plus_root": e.tracked_entries + 1,
           "same_object_twice_in_one_directory": e.same_object_twice_in_one_directory,
           "shadowed_paths": e.shadowed_paths,
           "occurrences_reconcile": occurrences + e.shadowed_paths as u128 == e.tracked_entries as u128 + 1,
           "adjacency_bytes": 4 * g.edges() + 4 * (g.n() + 1)})
}

fn cross(e: &Export, g: &Dag) -> Value {
    let c = g.closure();
    let n = e.n;
    let contains = Dag::from_edges(n, &e.directory_contains).expect("directory containment is acyclic");
    let dir = contains.closure();
    let (mut both, mut opposite) = (0u64, 0u64);
    for x in 0..n {
        for y in 0..n {
            both += (dir.get(x, y) && c.get(x, y)) as u64;
            opposite += (dir.get(x, y) && c.get(y, x)) as u64;
        }
    }
    let mut union: Vec<(u32, u32)> = e.edges.clone();
    union.extend(&e.directory_contains);
    json!({"directory_contains_pairs": dir.count(), "depends_reachability_pairs": c.count(),
           "pairs_in_both_same_direction": both, "pairs_in_both_opposite_direction": opposite,
           "union_is_acyclic": Dag::from_edges(n, &union).is_some()})
}

fn main() {
    let mut args = std::env::args().skip(1);
    let data = args.next().expect("data dir");
    let out = args.next().expect("output path");
    let load = |name: &str| -> Export {
        serde_json::from_slice(&std::fs::read(format!("{data}/{name}.json")).expect(name)).expect("export")
    };
    let graph = |e: &Export| Dag::from_edges(e.n, &e.edges).expect("recorded relation is acyclic");
    let (l, c, d) = (load("lineage"), load("containment"), load("dependency"));
    let core = load("dependency_core");
    let (lg, cg, dg, kg) = (graph(&l), graph(&c), graph(&d), graph(&core));
    let v = json!({
        "commit": l.commit,
        "lineage": {"shape": shape(&lg), "analysis": small(&lg)},
        "containment": {"shape": shape(&cg), "analysis": large(&cg, &c)},
        "dependency": {"shape": shape(&dg), "analysis": small(&dg),
                       "unresolved_path_dependencies": d.unresolved_path_dependencies},
        "dependency_core": {"shape": shape(&kg), "analysis": small(&kg),
                            "edges_leaving_the_population": core.edges_leaving_the_population},
        "cross_reality_on_crates": cross(&d, &dg),
        "cross_reality_on_core_crates": cross(&core, &kg),
    });
    std::fs::write(&out, serde_json::to_string_pretty(&v).unwrap()).unwrap();
    println!("{}", serde_json::to_string(&v).unwrap());
}
