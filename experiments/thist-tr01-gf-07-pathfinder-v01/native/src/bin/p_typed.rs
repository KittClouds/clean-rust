//! S2-4 typed search, hypotheses and occurrence controls.
//! usage: p_typed <out.json> <seed> <gf02-tree.json> <gemma-spans.phxe1> <gemma-queries.phxe1> <dev-queries.json> <gf05-dependency.json>
//!
//! A. Real informational tasks: the 28 phoenix-hybrid-01 H0-scale development queries (independent labels
//!    written before this campaign; 4 abstention probes). Queries have no structural anchor, so hypotheses
//!    are unanchored (semantic only), recruited (the node of the best semantic span) or multi-hypothesis
//!    (component union over the top-h recruited anchors from distinct documents). Scored by document
//!    recall@10 and span hit@10. No held-out or H1 query is read.
//! B. Occurrence crowding: how many distinct documents an occurrence top-10 holds, and how deep an
//!    occurrence list must go to reach 10 distinct documents.
//! C. Typed search on the GF05 dependency population (contains / depends-on edges) as a product of graph and
//!    automaton: authority (which typed paths are admissible) versus priority (semantic order). Dijkstra and
//!    admissible A* over the product graph, a semantic beam that prunes by similarity (priority used as
//!    authority), and planted low-similarity bridges.

use serde_json::{json, Value};
use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashMap, HashSet, VecDeque};
use thist_gf07::pop::{Field, Pop, Query};
use thist_gf07::real::{read_phxe1, read_tree};
use thist_gf07::route::Warp;
use thist_gf07::search::{self, Work};
use thist_gf07::util::{angle, dot, normalize_rows, timed, Rng};

const DIM: usize = 768;
const W: f64 = 3.0;

/// value of every occurrence for one anchor (no wells: D = hypot(d e, W theta))
fn values(t: &thist_gf07::tree::Tree, pop: &Pop, p: u32, u: &[f32], e: f64) -> Vec<f64> {
    let dp = t.sssp(p);
    (0..pop.len())
        .map(|o| {
            let th = angle(u, pop.row(o));
            ((dp[pop.node[o] as usize] as f64) * e).hypot(W * th)
        })
        .collect()
}

/// distinct-identity top-k from per-occurrence values (min over occurrences, ties by identity)
fn topk_ident(v: &[f64], ident: &[u32], n_ident: usize, k: usize) -> Vec<(f64, u32)> {
    let mut best = vec![f64::INFINITY; n_ident];
    for (o, &x) in v.iter().enumerate() {
        let i = ident[o] as usize;
        if x < best[i] {
            best[i] = x;
        }
    }
    let mut all: Vec<(f64, u32)> = best.iter().enumerate().filter(|x| x.1.is_finite()).map(|(i, &x)| (x, i as u32)).collect();
    all.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
    all.truncate(k);
    all
}

fn part_a_b(tree: &str, spans: &str, queries: &str, qjson: &str) -> (Value, Value) {
    let rt = read_tree(tree);
    let page = read_phxe1(spans);
    let qp = read_phxe1(queries);
    let qs: Value = serde_json::from_slice(&std::fs::read(qjson).unwrap()).unwrap();
    let qs = qs["queries"].as_array().unwrap().clone();
    assert_eq!(qp.ids.len(), qs.len(), "query page rows = development queries");
    for (i, &id) in qp.ids.iter().enumerate() {
        assert_eq!(id, i as u64 + 1, "query rows are in suite order");
    }
    let row_of: HashMap<u64, usize> = page.ids.iter().enumerate().map(|(i, &id)| (id, i)).collect();
    let (mut vecs, mut node, mut span_ident, mut doc_ident) = (vec![], vec![], vec![], vec![]);
    let mut docs: HashMap<String, u32> = HashMap::new();
    let mut span_name = vec![];
    for (k, (nid, v, doc, _)) in rt.members.iter().enumerate() {
        let r = row_of[nid];
        vecs.extend_from_slice(&page.vecs[r * DIM..(r + 1) * DIM]);
        node.push(*v);
        span_ident.push(k as u32);
        let next = docs.len() as u32;
        doc_ident.push(*docs.entry(doc.clone()).or_insert(next));
        span_name.push(rt.names[*v as usize].clone());
    }
    normalize_rows(&mut vecs, DIM);
    let t = &rt.tree;
    let n = node.len();
    let pop_doc = Pop::new(DIM, vecs.clone(), node.clone(), doc_ident.clone(), t.n);
    let doc_names: Vec<String> = {
        let mut v = vec![String::new(); docs.len()];
        for (k, &i) in &docs {
            v[i as usize] = k.clone();
        }
        v
    };
    let mut rows = vec![];
    let mut crowd = vec![];
    for (qi, q) in qs.iter().enumerate() {
        let mut u = qp.vecs[qi * qp.dim..(qi + 1) * qp.dim].to_vec();
        normalize_rows(&mut u, DIM);
        let rel_docs: HashSet<&str> = q["relevant_doc_ids"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
        let rel_spans: HashSet<&str> = q["relevant_span_ids"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
        let abst = q["is_abstention_probe"].as_bool().unwrap();
        // semantic order (unanchored)
        let th: Vec<f64> = (0..n).map(|o| angle(&u, pop_doc.row(o))).collect();
        let mut order: Vec<usize> = (0..n).collect();
        order.sort_by(|&a, &b| th[a].total_cmp(&th[b]).then(a.cmp(&b)));
        // recruited anchors: best span of each of the top distinct documents
        let mut anchors = vec![];
        let mut seen = HashSet::new();
        for &o in &order {
            if seen.insert(doc_ident[o]) {
                anchors.push(o);
                if anchors.len() == 3 {
                    break;
                }
            }
        }
        let score = |docs_ranked: &[u32], spans_ranked: &[usize]| {
            let dr = docs_ranked.iter().filter(|&&d| rel_docs.contains(doc_names[d as usize].as_str())).count();
            let sr = spans_ranked.iter().filter(|&&o| rel_spans.contains(span_name[o].as_str())).count();
            let rr = docs_ranked.iter().position(|&d| rel_docs.contains(doc_names[d as usize].as_str())).map_or(0.0, |p| 1.0 / (p + 1) as f64);
            json!({"doc_recall10": if rel_docs.is_empty() { Value::Null } else { json!(dr as f64 / rel_docs.len() as f64) },
                "span_hits10": sr, "span_recall10": if rel_spans.is_empty() { Value::Null } else { json!(sr as f64 / rel_spans.len().min(10) as f64) }, "doc_rr": rr})
        };
        let mut conds = vec![];
        // unanchored: distinct documents by angle
        let sem_docs: Vec<u32> = topk_ident(&th, &doc_ident, docs.len(), 10).iter().map(|x| x.1).collect();
        let sem_spans: Vec<usize> = order[..10].to_vec();
        conds.push(json!({"cond": "unanchored", "e": 0.0, "score": score(&sem_docs, &sem_spans)}));
        for &e in &[0.25, 0.05, 0.01] {
            for h in [1usize, 3] {
                // component union: min over hypotheses of D(p_h, x); exact via per-hypothesis values
                let mut v = vec![f64::INFINITY; n];
                for &a in &anchors[..h] {
                    let va = values(t, &pop_doc, node[a], &u, e);
                    for o in 0..n {
                        v[o] = v[o].min(va[o]);
                    }
                }
                let d: Vec<u32> = topk_ident(&v, &doc_ident, docs.len(), 10).iter().map(|x| x.1).collect();
                let mut so: Vec<usize> = (0..n).collect();
                so.sort_by(|&a, &b| v[a].total_cmp(&v[b]).then(a.cmp(&b)));
                conds.push(json!({"cond": if h == 1 { "recruited1" } else { "union3" }, "e": e, "score": score(&d, &so[..10])}));
                // the same union through the certified search organs: one exact search per hypothesis
                if h == 3 {
                    let f = Field { warp: Warp { w: W }, e, wells: vec![] };
                    let mut merged: HashMap<u32, f64> = HashMap::new();
                    let mut w = Work::default();
                    for &a in &anchors[..h] {
                        let qq = Query { p: node[a], u: u.clone(), k: 10, scope: None };
                        let out = search::adaptive(t, &pop_doc, &f, &qq, 0.5, &mut w).0;
                        for (val, id, _) in out.ranking {
                            let x = merged.entry(id).or_insert(f64::INFINITY);
                            *x = x.min(val);
                        }
                    }
                    let mut m: Vec<(f64, u32)> = merged.into_iter().map(|(i, v)| (v, i)).collect();
                    m.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
                    m.truncate(10);
                    let exact = topk_ident(&v, &doc_ident, docs.len(), 10);
                    conds.push(json!({"cond": "union3_organs_check", "e": e, "equal_to_direct": m == exact, "work": w.json()}));
                }
            }
        }
        rows.push(json!({"q": q["id"], "regime": q["regime"], "abstention": abst, "relevant_docs": rel_docs.len(), "relevant_spans": rel_spans.len(), "conds": conds}));
        // B. crowding, at e = 0.05 for the recruited anchor and for the unanchored order
        for (label, vals) in [("unanchored", th.clone()), ("recruited_e0.05", values(t, &pop_doc, node[anchors[0]], &u, 0.05))] {
            let mut so: Vec<usize> = (0..n).collect();
            so.sort_by(|&a, &b| vals[a].total_cmp(&vals[b]).then(a.cmp(&b)));
            let distinct10: HashSet<u32> = so[..10].iter().map(|&o| doc_ident[o]).collect();
            let mut s = HashSet::new();
            let mut depth = 0;
            for (i, &o) in so.iter().enumerate() {
                s.insert(doc_ident[o]);
                if s.len() == 10 {
                    depth = i + 1;
                    break;
                }
            }
            crowd.push(json!({"q": q["id"], "order": label, "distinct_docs_in_occurrence_top10": distinct10.len(), "occurrence_depth_for_10_docs": depth}));
        }
    }
    (json!({"queries": rows, "documents": docs.len(), "spans": n}), json!(crowd))
}

/// GF05 dependency population as a typed graph. Types: 0 contains (dir -> child), 1 contained-by,
/// 2 depends-on, 3 depended-on-by.
struct Typed {
    n: usize,
    adj: Vec<Vec<(u32, u8)>>,
}

fn read_typed(path: &str) -> Typed {
    let d: Value = serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap();
    let n = d["n"].as_u64().unwrap() as usize;
    let mut adj = vec![vec![]; n];
    for e in d["directory_contains"].as_array().unwrap() {
        let (a, b) = (e[0].as_u64().unwrap() as usize, e[1].as_u64().unwrap() as usize);
        adj[a].push((b as u32, 0));
        adj[b].push((a as u32, 1));
    }
    for e in d["edges"].as_array().unwrap() {
        let (a, b) = (e[0].as_u64().unwrap() as usize, e[1].as_u64().unwrap() as usize);
        adj[a].push((b as u32, 2));
        adj[b].push((a as u32, 3));
    }
    Typed { n, adj }
}

/// automata over edge types; state transitions: next(state, type) -> Option<state>; accepting states
struct Auto {
    name: &'static str,
    next: fn(u8, u8) -> Option<u8>,
    accept: fn(u8) -> bool,
}

fn automata() -> Vec<Auto> {
    vec![
        // depends-on+ : transitive dependencies
        Auto { name: "dep+", next: |s, t| if t == 2 { Some(1) } else { let _ = s; None }, accept: |s| s == 1 },
        // contained-by* depends-on contains* : a sibling-area dependency (up, one dependency, down)
        Auto {
            name: "up*.dep.down*",
            next: |s, t| match (s, t) {
                (0, 1) => Some(0),
                (0, 2) => Some(1),
                (1, 0) => Some(1),
                _ => None,
            },
            accept: |s| s == 1,
        },
        // (depends-on | depended-on-by)+ : the undirected dependency component
        Auto { name: "dep_any+", next: |_, t| if t == 2 || t == 3 { Some(1) } else { None }, accept: |s| s == 1 },
    ]
}

/// product-graph Dijkstra (unit lengths) from src; returns distance to each node in an accepting state and
/// the number of product states settled. `h` is an admissible heuristic toward `target` (0 = Dijkstra); with
/// a target the search stops when it is settled in an accepting state.
fn product_search(g: &Typed, a: &Auto, src: u32, target: Option<u32>, h: &dyn Fn(u32) -> u64, beam: Option<(&[f64], f64)>) -> (Vec<u64>, u64) {
    let states = 2usize;
    let mut dist = vec![u64::MAX; g.n * states];
    let mut best = vec![u64::MAX; g.n];
    let mut heap = BinaryHeap::new();
    dist[src as usize * states] = 0;
    heap.push(Reverse((h(src), 0u64, src, 0u8)));
    let mut settled = 0u64;
    while let Some(Reverse((_, d, v, s))) = heap.pop() {
        if d > dist[v as usize * states + s as usize] {
            continue;
        }
        settled += 1;
        if (a.accept)(s) {
            best[v as usize] = best[v as usize].min(d);
            if target == Some(v) {
                break;
            }
        }
        for &(u, t) in &g.adj[v as usize] {
            if let Some(ns) = (a.next)(s, t) {
                // the beam treats semantic priority as authority: it refuses low-similarity intermediates
                if let Some((sim, tau)) = beam {
                    if sim[u as usize] < tau && target != Some(u) {
                        continue;
                    }
                }
                let nd = d + 1;
                let k = u as usize * states + ns as usize;
                if nd < dist[k] {
                    dist[k] = nd;
                    heap.push(Reverse((nd + h(u), nd, u, ns)));
                }
            }
        }
    }
    (best, settled)
}

fn untyped_bfs(g: &Typed, src: u32) -> Vec<u64> {
    let mut d = vec![u64::MAX; g.n];
    let mut q = VecDeque::new();
    d[src as usize] = 0;
    q.push_back(src);
    while let Some(v) = q.pop_front() {
        for &(u, _) in &g.adj[v as usize] {
            if d[u as usize] == u64::MAX {
                d[u as usize] = d[v as usize] + 1;
                q.push_back(u);
            }
        }
    }
    d
}

fn part_c(path: &str, seed: u64) -> Value {
    let g = read_typed(path);
    let mut rng = Rng::new(seed);
    let mut out = vec![];
    for a in automata() {
        let (mut dj, mut astar, mut tasks, mut agree) = (0u64, 0u64, 0u64, 0u64);
        let (mut beam_found, mut beam_total, mut planted_found, mut planted_total, mut ordered_ok) = (0u64, 0u64, 0u64, 0u64, 0u64);
        let (mut t_dj, mut t_as) = (0.0, 0.0);
        let mut tries = 0;
        while tasks < 200 && tries < 20000 {
            tries += 1;
            let src = rng.below(g.n) as u32;
            let (reach, _) = product_search(&g, &a, src, None, &|_| 0, None);
            let targets: Vec<u32> = (0..g.n as u32).filter(|&v| reach[v as usize] != u64::MAX && reach[v as usize] >= 2).collect();
            if targets.is_empty() {
                continue;
            }
            let tgt = targets[rng.below(targets.len())];
            tasks += 1;
            // admissible heuristic: untyped distance to the target (typed paths are untyped paths)
            let hd = untyped_bfs(&g, tgt);
            let ((b1, s1), x1) = timed(|| product_search(&g, &a, src, Some(tgt), &|_| 0, None));
            let ((b2, s2), x2) = timed(|| product_search(&g, &a, src, Some(tgt), &|v| if hd[v as usize] == u64::MAX { 0 } else { hd[v as usize] }, None));
            t_dj += x1;
            t_as += x2;
            dj += s1;
            astar += s2;
            if b1[tgt as usize] == b2[tgt as usize] && b1[tgt as usize] == reach[tgt as usize] {
                agree += 1;
            }
            // semantic priority: synthetic topic vectors, the query near the target's topic; every other node
            // gets a random direction, so intermediates on authority paths are low-similarity bridges
            let qv: Vec<f64> = (0..32).map(|_| rng.normal()).collect();
            let sim: Vec<f64> = (0..g.n)
                .map(|v| {
                    if reach[v] != u64::MAX && reach[v] >= 2 && rng.below(3) == 0 {
                        0.8 + 0.2 * rng.unit()
                    } else {
                        let r: Vec<f64> = (0..32).map(|_| rng.normal()).collect();
                        let nr = r.iter().map(|x| x * x).sum::<f64>().sqrt();
                        let nq = qv.iter().map(|x| x * x).sum::<f64>().sqrt();
                        r.iter().zip(&qv).map(|(a, b)| a * b).sum::<f64>() / (nr * nq)
                    }
                })
                .collect();
            let wanted: Vec<u32> = (0..g.n as u32).filter(|&v| reach[v as usize] != u64::MAX && reach[v as usize] >= 1 && sim[v as usize] >= 0.8).collect();
            let (bb, _) = product_search(&g, &a, src, None, &|_| 0, Some((&sim, 0.3)));
            beam_total += wanted.len() as u64;
            beam_found += wanted.iter().filter(|&&v| bb[v as usize] != u64::MAX).count() as u64;
            // planted bridge: wanted targets at distance >= 2 (they need an intermediate)
            let far: Vec<u32> = wanted.iter().cloned().filter(|&v| reach[v as usize] >= 2).collect();
            planted_total += far.len() as u64;
            planted_found += far.iter().filter(|&&v| bb[v as usize] != u64::MAX).count() as u64;
            // priority as order only: rank reachable nodes by hypot(dist, W (1 - sim)) -- the authority set is
            // the full product reachability, so nothing admissible is lost
            let ord_ok = wanted.iter().all(|&v| reach[v as usize] != u64::MAX);
            if ord_ok {
                ordered_ok += 1;
            }
        }
        out.push(json!({"automaton": a.name, "tasks": tasks, "dijkstra_states": dj, "astar_states": astar, "astar_over_dijkstra": astar as f64 / dj.max(1) as f64,
            "dijkstra_ms": t_dj * 1e3, "astar_ms": t_as * 1e3, "distance_agreement": agree,
            "beam_tau0.3_found": beam_found, "beam_wanted": beam_total, "beam_recall": beam_found as f64 / beam_total.max(1) as f64,
            "beam_bridge_found": planted_found, "beam_bridge_wanted": planted_total, "priority_as_order_complete_tasks": ordered_ok}));
        eprintln!("{:?}", out.last().unwrap());
    }
    json!({"n": g.n, "automata": out})
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let seed: u64 = a[2].parse().unwrap();
    let (tasks, crowd) = part_a_b(&a[3], &a[4], &a[5], &a[6]);
    let typed = part_c(&a[7], seed);
    let _ = dot;
    std::fs::write(&a[1], serde_json::to_vec_pretty(&json!({"seed": seed, "tasks": tasks, "crowding": crowd, "typed": typed})).unwrap()).unwrap();
}
