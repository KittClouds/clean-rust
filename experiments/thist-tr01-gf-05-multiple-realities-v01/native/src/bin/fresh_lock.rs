//! Confirmation after the source lock, on families not used in development whose answers are known from theory.
//! Usage: fresh_lock <out.json>

use serde_json::{json, Value};
use thist_gf04::rng::Rng;
use thist_gf05::chains::*;
use thist_gf05::dag::Dag;
use thist_gf05::dim2::*;
use thist_gf05::guard::LiveChains;
use thist_gf05::lorentz::float as fl;
use thist_gf05::lorentz::*;

/// Product of chains with the given lengths: dimension equals the number of factors of length at least two.
fn grid(sides: &[usize]) -> Dag {
    let n: usize = sides.iter().product();
    let mut edges = Vec::new();
    for v in 0..n {
        let (mut rest, mut step) = (v, 1);
        for &s in sides {
            if rest % s + 1 < s {
                edges.push((v as u32, (v + step) as u32));
            }
            rest /= s;
            step *= s;
        }
    }
    Dag::from_edges(n, &edges).expect("grid")
}

/// Random series-parallel order: dimension at most two.
fn series_parallel(n: usize, rng: &mut Rng) -> Dag {
    // Blocks as (minimal elements, maximal elements); compose until one remains.
    let mut blocks: Vec<(Vec<u32>, Vec<u32>)> = (0..n as u32).map(|v| (vec![v], vec![v])).collect();
    let mut edges = Vec::new();
    while blocks.len() > 1 {
        let a = blocks.swap_remove(rng.below(blocks.len()));
        let b = blocks.swap_remove(rng.below(blocks.len()));
        if rng.f() < 0.45 {
            for &x in &a.1 {
                edges.extend(b.0.iter().map(|&y| (x, y)));
            }
            blocks.push((a.0, b.1));
        } else {
            blocks.push(([a.0, b.0].concat(), [a.1, b.1].concat()));
        }
    }
    Dag::from_edges(n, &edges).expect("series-parallel")
}

fn orders(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut families: Vec<(String, Dag, bool)> = Vec::new();
    for sides in [vec![17, 23], vec![2, 200], vec![31, 31], vec![3, 3, 3], vec![2, 4, 40], vec![8, 8, 8]] {
        let two = sides.len() <= 2;
        families.push((format!("chain_product_{sides:?}"), grid(&sides), two));
    }
    for k in 2..=8 {
        families.push((format!("boolean_lattice_{k}"), grid(&vec![2; k]), k <= 2));
    }
    for n in [50, 200, 700, 1500] {
        families.push((format!("series_parallel_{n}"), series_parallel(n, &mut rng), true));
    }
    let rows: Vec<Value> = families
        .into_iter()
        .map(|(name, g, expect_two)| {
            let c = g.closure();
            let (got_two, certificate_ok) = match recognize(&c) {
                Dim2::Realizer { first, second } => (true, realizer_errors(&c, &first, &second) == 0),
                Dim2::Obstruction { chain } => (false, verify_witness(&c, &chain)),
            };
            let (min, antichain) = minimum_cover(&c);
            let cover = ancestor_cover(&g);
            let th = Thresholds::build(&g, &cover);
            let sparse = SparseThresholds::from_dense(&th);
            let ix = IntervalIndex::build(&g);
            let mut wrong = 0u64;
            for x in 0..g.n() as u32 {
                for y in 0..g.n() as u32 {
                    let t = c.get(x as usize, y as usize);
                    wrong += (th.reaches(&cover, x, y) != t) as u64
                        + (sparse.reaches(&cover, x, y) != t) as u64
                        + (ix.reaches(x, y) != t) as u64;
                }
            }
            json!({"family": name, "n": g.n(), "expected_dim_le_2": expect_two, "got_dim_le_2": got_two,
                   "certificate_verified": certificate_ok, "width": min.width(), "antichain": antichain.len(),
                   "ancestor_chains": cover.width(), "index_errors": wrong})
        })
        .collect();
    json!(rows)
}

fn mutation(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for (name, mut g) in [("grid_12x12", grid(&[12, 12])), ("boolean_lattice_7", grid(&[2; 7])), ("series_parallel_200", series_parallel(200, &mut rng))] {
        let n = g.n();
        let cover = ancestor_cover(&g);
        let mut live = LiveChains::new(&g, cover);
        let mut wrong = 0u64;
        for step in 0..300 {
            if step % 3 == 0 {
                let (u, v) = (rng.below(n) as u32, rng.below(n) as u32);
                if u != v && g.insert_edge(u, v).is_ok() {
                    live.inserted(&g, u, v);
                }
            } else {
                let edges: Vec<(u32, u32)> = (0..n).flat_map(|u| g.succ[u].iter().map(move |&v| (u as u32, v))).collect();
                if !edges.is_empty() {
                    let (u, v) = edges[rng.below(edges.len())];
                    g.delete_edge(u, v);
                    live.deleted(&g, u, v);
                }
            }
            let c = g.closure();
            wrong += !live.cover.verify(&c) as u64;
            for x in 0..n {
                for y in 0..n {
                    wrong += (live.th.reaches(&live.cover, x as u32, y as u32) != c.get(x, y)) as u64;
                }
            }
        }
        rows.push(json!({"population": name, "mutations": 300, "errors": wrong, "chain_splits": live.splits}));
    }
    json!(rows)
}

fn frames(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut rows = Vec::new();
    for m in [4usize, 6, 9] {
        let (mut failures, mut trials) = (0u32, 0u32);
        for i in 0..30 {
            let k = 1 + rng.below(m + 3);
            let x: Vec<Vector> = (0..k).map(|_| random_point(m, &mut rng)).collect();
            let truth = Isometry::random(m, 1 + i % (m + 2), &mut rng);
            let y: Vec<Vector> = x.iter().map(|p| truth.apply(p)).collect();
            let a = align(&x, &y).expect("compatible");
            let r = rank(&x, m + 1);
            let f = a.map.matrix(m + 1);
            trials += 1;
            failures += (!f.is_lorentz()
                || x.iter().zip(&y).any(|(x, y)| &a.map.apply(x) != y)
                || a.rank != r
                || a.map.mirrors.len() > r
                || a.proper.is_some() != (r <= m || truth.proper())) as u32;
        }
        rows.push(json!({"m": m, "trials": trials, "failures": failures}));
    }
    // Noisy H^3 alignment at separations and noise levels not used in development.
    let mut noisy = Vec::new();
    for (noise, sep) in [(1e-9, 0.3), (1e-9, 3e-4), (1e-4, 0.3), (1e-4, 0.03)] {
        let mut err = [Vec::new(), Vec::new(), Vec::new()];
        for _ in 0..60 {
            let place = fl::boost(&fl::exp(fl::unit3(&mut rng).map(|c| c * 0.8)));
            let x: Vec<fl::V> =
                (0..7).map(|_| fl::apply(&place, &fl::exp(fl::unit3(&mut rng).map(|c| c * sep * (0.25 + rng.f()))))).collect();
            let truth = fl::mul(&fl::boost(&fl::exp(fl::unit3(&mut rng))), &fl::rotation(&fl::rotation_from(fl::unit3(&mut rng))));
            let y: Vec<fl::V> = x
                .iter()
                .map(|p| {
                    let q = fl::apply(&truth, p);
                    let d = [fl::gauss(&mut rng), fl::gauss(&mut rng), fl::gauss(&mut rng)].map(|c| c * noise);
                    fl::apply(&fl::boost(&q), &fl::exp(d))
                })
                .collect();
            let maps = [
                fl::naive(&x, &y).unwrap_or_else(fl::identity),
                fl::procrustes(&x, &y, &fl::centroid(&x), &fl::centroid(&y)),
                fl::mirrors_pivoted(&x, &y, 10.0 * noise + 1e-14),
            ];
            let size = truth.iter().flatten().map(|v| v * v).sum::<f64>().sqrt();
            for (e, f) in err.iter_mut().zip(&maps) {
                e.push(f.iter().flatten().zip(truth.iter().flatten()).map(|(a, b)| (a - b) * (a - b)).sum::<f64>().sqrt() / size);
            }
        }
        let median = |v: &mut Vec<f64>| {
            v.sort_by(f64::total_cmp);
            v[v.len() / 2]
        };
        noisy.push(json!({"noise": noise, "separation": sep, "naive_linear": median(&mut err[0]),
                          "centroid_procrustes": median(&mut err[1]), "reflections_pivoted": median(&mut err[2])}));
    }
    json!({"exact": rows, "noisy": noisy})
}

fn main() {
    let out = std::env::args().nth(1).expect("output path");
    let seed = 0x7E57_F00D_2026_1213u64;
    let v = json!({"seed": seed.to_string(), "orders": orders(seed), "mutation": mutation(seed ^ 1), "frames": frames(seed ^ 2)});
    std::fs::write(&out, serde_json::to_string_pretty(&v).unwrap()).unwrap();
    println!("{}", serde_json::to_string(&v).unwrap());
}
