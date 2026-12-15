//! S2-5 persistent search: edit streams with readers at different cadences, the stale-outsider sequence,
//! and query motion. Every read is checked against the canonical scan of the current field.
//! usage: p_persist <out.json> <seed> <gf02-tree.json> <gemma-spans.phxe1> <dev|confirm|quick>
//!
//! Engines per reader: stateless (recompute on every read), immune (reuse when every pending edit is
//! structurally out of reach, else recompute), frontier (immunity + outsider frontier repair + circuit
//! breaker), and two broken controls: frontier_stale (never lowers its floor, ignores decreased wells) and
//! immune_latest (validates only the newest journal entry; a reader that skipped revisions).

use serde_json::{json, Value};
use std::collections::HashMap;
use thist_gf07::persist::{self, apply, current, ByIdent, Edit, Frontier, Immune};
use thist_gf07::pop::{random_wells, synthetic_query, synthetic_vectors, Field, Pop, Query};
use thist_gf07::real::{read_phxe1, read_tree};
use thist_gf07::route::Warp;
use thist_gf07::search::{self, Outcome, Work};
use thist_gf07::tree::{binary_tree, random_tree, Tree};
use thist_gf07::util::{normalize_rows, timed, Rng};

const DIM: usize = 768;
const W: f64 = 3.0;

struct Spec {
    name: String,
    t: Tree,
    pop: Pop,
    wells: Vec<(u32, f64)>,
    queries: Vec<Query>,
    /// for motion: per occurrence topic (synthetic) to draw nearby queries
    centres: Option<(Vec<f32>, Vec<u32>)>,
}

fn synthetic(name: &str, t: Tree, kind: &str, wells: usize, nq: usize, seed: u64) -> Spec {
    let mut rng = Rng::new(seed);
    let n = t.n;
    let (vecs, centres, labels) = synthetic_vectors(n, DIM, kind, &mut rng);
    let pop = Pop::new(DIM, vecs, (0..n as u32).collect(), (0..n as u32).collect(), n);
    let wells = random_wells(&t, wells, 0.25, 2.8, Some((t.preorder[0], 0.25)), &mut rng);
    let queries = (0..nq)
        .map(|_| {
            let p = rng.below(n) as u32;
            Query { p, u: synthetic_query(DIM, kind, &centres, labels[p as usize] as usize, &mut rng), k: 10, scope: None }
        })
        .collect();
    Spec { name: name.into(), t, pop, wells, queries, centres: Some((centres, labels)) }
}

fn gf02(tree_path: &str, page_path: &str, n_wells: usize, nq: usize, seed: u64) -> Spec {
    let rt = read_tree(tree_path);
    let page = read_phxe1(page_path);
    let row_of: HashMap<u64, usize> = page.ids.iter().enumerate().map(|(i, &id)| (id, i)).collect();
    let (mut vecs, mut node, mut ident) = (vec![], vec![], vec![]);
    let mut keys: HashMap<String, u32> = HashMap::new();
    for (nid, v, _, sha) in &rt.members {
        let r = row_of[nid];
        vecs.extend_from_slice(&page.vecs[r * DIM..(r + 1) * DIM]);
        node.push(*v);
        let next = keys.len() as u32;
        ident.push(*keys.entry(sha.clone()).or_insert(next));
    }
    normalize_rows(&mut vecs, DIM);
    let t = rt.tree;
    let pop = Pop::new(DIM, vecs, node, ident, t.n);
    let mut rng = Rng::new(seed);
    let wells = random_wells(&t, n_wells, 0.25, 2.8, Some((t.preorder[0], 0.25)), &mut rng);
    let queries = (0..nq)
        .map(|_| {
            let s = rng.below(pop.len());
            let me = pop.ident[s];
            Query { p: pop.node[s], u: pop.row(s).to_vec(), k: 10, scope: Some((0..pop.len()).map(|o| pop.ident[o] != me).collect()) }
        })
        .collect();
    Spec { name: format!("gf02-span-w{n_wells}"), t, pop, wells, queries, centres: None }
}

fn reference(s: &Spec, f: &Field, q: &Query) -> Outcome {
    let mut w = Work::default();
    search::scan(&s.t, &s.pop, f, q, &mut w)
}

/// one edit drawn from a regime; wells stay in [0.25, 2.8] so every warp is <= W
fn draw_edit(s: &Spec, f: &Field, regime: &str, rng: &mut Rng) -> Edit {
    let near = |rng: &mut Rng| {
        let q = &s.queries[rng.below(s.queries.len())];
        let mut out = vec![];
        let mut v = 0u64;
        s.t.ball(q.p, 6, &mut out, &mut v);
        out[rng.below(out.len())].0
    };
    let local = match regime {
        "remote" => false,
        "local" => true,
        _ => rng.below(4) == 0,
    };
    let kind = rng.below(3);
    if kind == 0 || f.wells.len() <= 2 {
        // add (or overwrite) a well
        let z = if local { near(rng) } else { rng.below(s.t.n) as u32 };
        let m = rng.uniform(0.25, 2.8);
        Edit { z, old: current(f, z), new: m }
    } else {
        // change or remove an existing well, preferring local ones in local regimes
        let cand: Vec<usize> = if local {
            let mut out = vec![];
            let mut v = 0u64;
            let q = &s.queries[rng.below(s.queries.len())];
            s.t.ball(q.p, 12, &mut out, &mut v);
            let set: std::collections::HashSet<u32> = out.iter().map(|x| x.0).collect();
            (0..f.wells.len()).filter(|&i| set.contains(&f.wells[i].0)).collect()
        } else {
            vec![]
        };
        let i = if cand.is_empty() { rng.below(f.wells.len()) } else { cand[rng.below(cand.len())] };
        let (z, m) = f.wells[i];
        let new = if kind == 1 { (m * rng.uniform(0.4, 2.5)).clamp(0.25, 2.8) } else { f64::INFINITY };
        Edit { z, old: m, new }
    }
}

fn lifecycle(s: &Spec, e: f64, regime: &str, cadence: f64, n_edits: usize, seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let by = ByIdent::new(&s.pop);
    let mut f = Field { warp: Warp { w: W }, e, wells: s.wells.clone() };
    let nr = s.queries.len();
    let names = ["stateless", "immune", "frontier", "frontier_stale", "immune_latest"];
    let mut secs = vec![0.0f64; names.len()];
    let mut work: Vec<Work> = (0..names.len()).map(|_| Work::default()).collect();
    let mut wrong = vec![0u64; names.len()];
    let mut floor_bad = vec![0u64; names.len()];
    // build: one stateless solve per reader, charged to every engine
    let mut imm = vec![];
    let mut fr = vec![];
    let mut frs = vec![];
    let mut iml = vec![];
    let mut build_s = 0.0;
    for q in &s.queries {
        let mut w = Work::default();
        let (o, t0) = timed(|| persist::stateless(&s.t, &s.pop, &f, q, &mut w));
        build_s += t0;
        imm.push(Immune { last: o.clone(), cursor: 0, latest_only: false, immune: 0, recomputed: 0 });
        iml.push(Immune { last: o.clone(), cursor: 0, latest_only: true, immune: 0, recomputed: 0 });
        fr.push(Frontier { last: o.clone(), cursor: 0, stale: false, immune: 0, repaired: 0, recomputed: 0 });
        frs.push(Frontier { last: o, cursor: 0, stale: true, immune: 0, repaired: 0, recomputed: 0 });
    }
    let mut journal: Vec<Edit> = vec![];
    let (mut reads, mut immune_edits) = (0u64, 0u64);
    for _ in 0..n_edits {
        let ed = draw_edit(s, &f, regime, &mut rng);
        // census: is this edit immune for every reader's current truth (structurally out of reach)?
        apply(&mut f, &ed);
        journal.push(ed);
        for r in 0..nr {
            if rng.unit() >= cadence {
                continue;
            }
            reads += 1;
            let q = &s.queries[r];
            let truth = reference(s, &f, q);
            if truth.ranking.last().map_or(false, |x| (s.t.dist(q.p, ed.z) as f64) * e > x.0) {
                immune_edits += 1;
            }
            let check = |o: &Outcome, i: usize, wrong: &mut Vec<u64>, floor_bad: &mut Vec<u64>| {
                if o.ranking != truth.ranking {
                    wrong[i] += 1;
                }
                if !(o.floor <= truth.floor * (1.0 + 1e-9) + 1e-12) {
                    floor_bad[i] += 1;
                }
            };
            let (o, t0) = timed(|| persist::stateless(&s.t, &s.pop, &f, q, &mut work[0]));
            secs[0] += t0;
            check(&o, 0, &mut wrong, &mut floor_bad);
            let (o, t0) = timed(|| imm[r].read(&s.t, &s.pop, &f, q, &journal, &mut work[1]).clone());
            secs[1] += t0;
            check(&o, 1, &mut wrong, &mut floor_bad);
            let (o, t0) = timed(|| fr[r].read(&s.t, &s.pop, &by, &f, q, &journal, &mut work[2]).clone());
            secs[2] += t0;
            check(&o, 2, &mut wrong, &mut floor_bad);
            let (o, t0) = timed(|| frs[r].read(&s.t, &s.pop, &by, &f, q, &journal, &mut work[3]).clone());
            secs[3] += t0;
            check(&o, 3, &mut wrong, &mut floor_bad);
            let (o, t0) = timed(|| iml[r].read(&s.t, &s.pop, &f, q, &journal, &mut work[4]).clone());
            secs[4] += t0;
            check(&o, 4, &mut wrong, &mut floor_bad);
        }
    }
    let engines: Vec<Value> = names
        .iter()
        .enumerate()
        .map(|(i, n)| {
            let (im, rep, rec) = match i {
                1 => (imm.iter().map(|x| x.immune).sum::<u64>(), 0, imm.iter().map(|x| x.recomputed).sum::<u64>()),
                2 => (fr.iter().map(|x| x.immune).sum(), fr.iter().map(|x| x.repaired).sum(), fr.iter().map(|x| x.recomputed).sum()),
                3 => (frs.iter().map(|x| x.immune).sum(), frs.iter().map(|x| x.repaired).sum(), frs.iter().map(|x| x.recomputed).sum()),
                4 => (iml.iter().map(|x| x.immune).sum::<u64>(), 0, iml.iter().map(|x| x.recomputed).sum::<u64>()),
                _ => (0, 0, reads),
            };
            json!({"engine": n, "serve_s": secs[i], "lifecycle_s": build_s + secs[i], "wrong_reads": wrong[i], "floor_violations": floor_bad[i],
                "immune_reads": im, "repaired_reads": rep, "recomputed_reads": rec, "work": work[i].json()})
        })
        .collect();
    eprintln!("{} e={e} {regime} cadence={cadence}: reads {reads}, wrong {:?}", s.name, wrong);
    json!({"spec": s.name, "e": e, "regime": regime, "cadence": cadence, "edits": n_edits, "readers": nr, "reads": reads,
        "reads_with_immune_latest_edit": immune_edits, "build_s": build_s, "engines": engines})
}

fn stale_outsider() -> Value {
    let (t, pop, mut f, q, edits) = persist::stale_outsider_case();
    let by = ByIdent::new(&pop);
    let mut w = Work::default();
    let start = search::scan(&t, &pop, &f, &q, &mut w);
    let mut fr = Frontier { last: start.clone(), cursor: 0, stale: false, immune: 0, repaired: 0, recomputed: 0 };
    let mut st = Frontier { last: start.clone(), cursor: 0, stale: true, immune: 0, repaired: 0, recomputed: 0 };
    let mut im = Immune { last: start.clone(), cursor: 0, latest_only: false, immune: 0, recomputed: 0 };
    let mut steps = vec![json!({"step": "start", "truth": start.ranking, "floor": start.floor})];
    let mut journal = vec![];
    for (i, ed) in edits.iter().enumerate() {
        apply(&mut f, ed);
        journal.push(*ed);
        let truth = search::scan(&t, &pop, &f, &q, &mut w);
        let a = fr.read(&t, &pop, &by, &f, &q, &journal, &mut w).clone();
        let b = st.read(&t, &pop, &by, &f, &q, &journal, &mut w).clone();
        let c = im.read(&t, &pop, &f, &q, &journal, &mut w).clone();
        steps.push(json!({"step": i + 1, "edit": format!("{:?}", ed), "truth": truth.ranking, "truth_floor": truth.floor,
            "frontier": a.ranking, "frontier_floor": a.floor, "frontier_ok": a.ranking == truth.ranking,
            "stale": b.ranking, "stale_floor": b.floor, "stale_ok": b.ranking == truth.ranking,
            "immune": c.ranking, "immune_ok": c.ranking == truth.ranking}));
    }
    json!({"case": "stale_outsider", "steps": steps})
}

/// query motion: random walks of the query (structural step to a neighbour, semantic step towards a fresh
/// query of the same topic or a small random rotation); reuse when 2 * shift < floor - U
fn motion(s: &Spec, e: f64, step: &str, n_steps: usize, seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let by = ByIdent::new(&s.pop);
    let f = Field { warp: Warp { w: W }, e, wells: s.wells.clone() };
    let mmax = f.wells.iter().map(|x| x.1).fold(W, f64::max);
    let eta = persist::norm_dev(&s.pop.vecs, DIM);
    let (mut reuse, mut total, mut wrong, mut floor_bad) = (0u64, 0u64, 0u64, 0u64);
    let (mut t_state, mut t_reuse) = (0.0, 0.0);
    // post-hoc: moves by kind (null, structural, semantic, both) -> (moves, reused)
    let mut kinds: std::collections::BTreeMap<&str, (u64, u64)> = Default::default();
    let (mut w_s, mut w_r) = (Work::default(), Work::default());
    for q0 in &s.queries {
        let mut q = q0.clone();
        let mut last = persist::stateless(&s.t, &s.pop, &f, &q, &mut Work::default());
        for _ in 0..n_steps {
            let mut nq = q.clone();
            let mut delta = 0u64;
            if step != "semantic" && rng.below(2) == 0 {
                let v = q.p as usize;
                let nb = &s.t.adj[s.t.off[v] as usize..s.t.off[v + 1] as usize];
                let (u, wu) = nb[rng.below(nb.len())];
                nq.p = u;
                delta = wu as u64;
            }
            if step != "structural" {
                let eps = if step == "semantic" { 0.02 } else { 0.01 };
                let mut u: Vec<f32> = q.u.iter().map(|&x| x + (eps * rng.normal() / (DIM as f64).sqrt()) as f32).collect();
                normalize_rows(&mut u, DIM);
                nq.u = u;
            }
            let alpha = persist::motion_alpha(eta, &q.u, &nq.u);
            let shift = delta as f64 * e + mmax * alpha;
            total += 1;
            let truth = reference(s, &f, &nq);
            let (o0, a) = timed(|| persist::stateless(&s.t, &s.pop, &f, &nq, &mut w_s));
            t_state += a;
            let (o, b) = timed(|| match persist::motion_reuse(&s.t, &s.pop, &by, &f, &nq, &last, shift, &mut w_r) {
                Some(o) => (o, true),
                None => (persist::stateless(&s.t, &s.pop, &f, &nq, &mut w_r), false),
            });
            t_reuse += b;
            let kind = match (delta > 0, nq.u != q.u) { (false, false) => "null", (true, false) => "structural", (false, true) => "semantic", _ => "both" };
            let kk = kinds.entry(kind).or_insert((0, 0));
            kk.0 += 1;
            if o.1 {
                reuse += 1;
                kk.1 += 1;
            }
            if o.0.ranking != truth.ranking || o0.ranking != truth.ranking {
                wrong += 1;
            }
            if !(o.0.floor <= truth.floor * (1.0 + 1e-9) + 1e-12) {
                floor_bad += 1;
            }
            last = o.0;
            q = nq;
        }
    }
    eprintln!("{} motion e={e} {step}: reuse {reuse}/{total}, wrong {wrong}", s.name);
    json!({"spec": s.name, "e": e, "step": step, "norm_dev": eta, "moves": total, "reused": reuse, "by_kind": kinds.iter().map(|(k, v)| (k.to_string(), json!({"moves": v.0, "reused": v.1}))).collect::<serde_json::Map<String, Value>>(), "wrong": wrong, "floor_violations": floor_bad,
        "stateless_s": t_state, "motion_s": t_reuse, "stateless_work": w_s.json(), "motion_work": w_r.json()})
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let seed: u64 = a[2].parse().unwrap();
    let set = a[5].as_str();
    let (nq, n_edits, n_steps) = match set {
        "quick" => (4, 30, 10),
        "motion" => (12, 0, 40),
        _ => (12, 120, 40),
    };
    let mut rng = Rng::new(seed);
    let specs = vec![
        synthetic("bin8191-clustered-w32", binary_tree(8191), "clustered", 32, nq, seed ^ 1),
        synthetic("irr8191-clustered-w32", random_tree(8191, 3, 3, &mut rng), "clustered", 32, nq, seed ^ 2),
        synthetic("irr8191-diffuse-w256", random_tree(8191, 3, 3, &mut rng), "diffuse", 256, nq, seed ^ 3),
        gf02(&a[3], &a[4], 32, nq, seed ^ 4),
    ];
    let mut life = vec![];
    let mut mot = vec![];
    let mut k = 0u64;
    let motion_only = set == "motion";
    for s in &specs {
        for &e in &[0.25, 0.05] {
            for regime in ["remote", "mixed", "local"] {
                if motion_only {
                    break;
                }
                for &cad in &[1.0, 0.2] {
                    k += 1;
                    life.push(lifecycle(s, e, regime, cad, n_edits, seed ^ (1000 + k)));
                }
            }
            for step in ["structural", "semantic", "both"] {
                k += 1;
                mot.push(motion(s, e, step, n_steps, seed ^ (5000 + k)));
            }
        }
        let _ = &s.centres;
    }
    let out = json!({"seed": seed, "set": set, "stale_outsider": stale_outsider(), "lifecycle": life, "motion": mot});
    std::fs::write(&a[1], serde_json::to_vec_pretty(&out).unwrap()).unwrap();
}
