//! R01 real hierarchies and the rescued hybrid (development data only; no authority is created).
//! usage: r01_real <repo-root> <data-dir> <out-dir>
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::io::Write as _;
use std::path::PathBuf;
use std::time::Instant;

use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;
use serde_json::{json, Value};
use thist_tr01::builders::*;
use thist_tr01::diag::{evaluate, for_each_pair};
use thist_tr01::hybrid::*;
use thist_tr01::tree::Tree;

fn load_tree(v: &Value) -> Tree {
    let nodes: Vec<String> = v["nodes"].as_array().unwrap().iter().map(|x| x.as_str().unwrap().into()).collect();
    let edges: Vec<(String, String, f64)> = v["edges"].as_array().unwrap().iter()
        .map(|e| (e[0].as_str().unwrap().into(), e[1].as_str().unwrap().into(), e[2].as_f64().unwrap())).collect();
    Tree::new(&nodes, &edges).expect("admitted heading tree")
}

fn subtree(t: &Tree, top: usize) -> Option<Tree> {
    let mut ids = vec![top];
    let mut i = 0;
    while i < ids.len() {
        ids.extend_from_slice(&t.children[ids[i]]);
        i += 1;
    }
    if ids.len() < 2 {
        return None;
    }
    let names: Vec<String> = ids.iter().map(|&v| t.names[v].clone()).collect();
    let edges: Vec<(String, String, f64)> = ids[1..].iter().map(|&v| (t.names[t.parent[v]].clone(), t.names[v].clone(), t.weight[v])).collect();
    Some(Tree::new(&names, &edges).unwrap())
}

fn ndcg(hits: &[String], gold: &HashSet<String>) -> (f64, f64) {
    let dcg: f64 = hits.iter().take(10).enumerate().filter(|(_, h)| gold.contains(*h)).map(|(i, _)| 1.0 / ((i + 2) as f64).log2()).sum();
    let ideal: f64 = (0..gold.len().min(10)).map(|i| 1.0 / ((i + 2) as f64).log2()).sum();
    let r = hits.iter().take(10).filter(|h| gold.contains(*h)).count() as f64 / gold.len() as f64;
    (r, dcg / ideal)
}

struct Sink(std::io::BufWriter<fs::File>);
impl Sink {
    fn row(&mut self, v: Value) {
        writeln!(self.0, "{v}").unwrap();
        self.0.flush().unwrap();
    }
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let exp = PathBuf::from(&a[1]).join("experiments/phoenix-hybrid-01");
    let (data, out) = (PathBuf::from(&a[2]), PathBuf::from(&a[3]));
    let mut s = Sink(std::io::BufWriter::new(fs::File::create(out.join("real.jsonl")).unwrap()));
    for (tag, qfile, pages) in [("h0", "queries/dev_queries_h0.json", "indexes/phxe1"), ("h0scale", "queries/dev_queries_h0_scale.json", "indexes/h0_scale/phxe1")] {
        let src: Value = serde_json::from_slice(&fs::read(data.join(format!("{tag}-tree.json"))).unwrap()).unwrap();
        let tree = load_tree(&src);
        s.row(json!({"set": tag, "stage": "topology", "topology": src["topology"], "checks": src["checks"]}));

        // --- joined tree (synthetic ROOT) ---
        let dims: &[usize] = if tag == "h0" { &[2, 4, 8, 16] } else { &[2, 8, 16] };
        for &dim in dims {
            let cert = certified_tau(&tree, Construction::SphericalCode, dim, 64.0);
            s.row(json!({"set": tag, "stage": "certified_tau", "dim": dim, "tau": cert}));
            let mut taus = vec![2.0, 4.0];
            if let Some(t) = cert {
                taus.push(t);
            }
            for tau in taus {
                let t0 = Instant::now();
                let e = build(&tree, Construction::SphericalCode, dim, tau).unwrap();
                let build_s = t0.elapsed().as_secs_f64();
                let d = evaluate(&tree, &e, tau);
                s.row(json!({"set": tag, "stage": "joined", "dim": dim, "tau": tau, "certified": Some(tau) == cert, "build_seconds": build_s,
                    "max_root_radius_bound": tau * *tree.depth.iter().max().unwrap() as f64, "diag": d}));
            }
        }
        // --- one frame per document: cross-document distance is refused, not invented ---
        for (dim, tau) in [(2usize, 2.0_f64), (2, 4.0), (8, 1.5), (8, 2.0), (8, 4.0)] {
            let (mut frames, mut worst, mut col, mut pairs) = (0usize, 1.0_f64, 0u64, 0u64);
            let (mut maps, mut ds) = (Vec::new(), Vec::new());
            for &doc in &tree.children[tree.root] {
                let Some(t) = subtree(&tree, doc) else { continue };
                let e = build(&t, Construction::SphericalCode, dim, tau).unwrap();
                let d = evaluate(&t, &e, tau);
                frames += 1;
                pairs += d.pairs;
                col += d.collisions;
                worst = worst.min(d.rho_min);
                maps.push(d.neighbor_map);
                ds.push(d.distortion);
            }
            ds.sort_by(f64::total_cmp);
            s.row(json!({"set": tag, "stage": "per_document", "dim": dim, "tau": tau, "frames": frames, "pairs": pairs, "collisions": col,
                "worst_rho_min": worst, "median_distortion": ds[ds.len() / 2], "p99_distortion": ds[ds.len() * 99 / 100], "max_distortion": ds[ds.len() - 1],
                "mean_neighbor_map": maps.iter().sum::<f64>() / maps.len() as f64}));
        }

        // --- rescued hybrid ---
        let sp = VerifiedEmbeddingPagesV1::open(exp.join(pages).join("gemma300_q4.spans.phxe1")).unwrap();
        let qp = VerifiedEmbeddingPagesV1::open(exp.join(pages).join("gemma300_q4.queries.phxe1")).unwrap();
        let dim = sp.header().dimension as usize;
        let vectors = sp.vectors().unwrap();
        let rows = sp.rows().unwrap();
        let anchor = |i: usize| &vectors[i * dim..(i + 1) * dim];
        let node_of: HashMap<&str, usize> = tree.names.iter().enumerate().map(|(i, n)| (n.as_str(), i)).collect();
        let mem: HashMap<u64, &Value> = src["membership"].as_array().unwrap().iter().map(|m| (m["numeric_id"].as_u64().unwrap(), m)).collect();
        let n = rows.len();
        let node: Vec<usize> = rows.iter().map(|r| node_of[mem[&r.subject_id]["node"].as_str().unwrap()]).collect();
        let span_id: Vec<String> = node.iter().map(|&v| tree.names[v].clone()).collect();
        let doc: Vec<&str> = rows.iter().map(|r| mem[&r.subject_id]["doc"].as_str().unwrap()).collect();
        let content: Vec<&str> = rows.iter().map(|r| mem[&r.subject_id]["content_sha256"].as_str().unwrap_or("")).collect();
        let section: Vec<usize> = node.iter().map(|&v| tree.parent[v]).collect();

        let tau = certified_tau(&tree, Construction::SphericalCode, 8, 64.0).unwrap();
        let frame = Frame { id: format!("{tag}-heading-tree"), embedding: build(&tree, Construction::SphericalCode, 8, tau).unwrap(), tree: tree.clone(), tau_per_weight: tau };
        let mships: Vec<Membership> = node.iter().map(|&v| Membership { frame: frame.id.clone(), node: v }).collect();
        // all node-pair hyperbolic distances restricted to spans, in tree-weight units
        let mut span_of = vec![usize::MAX; tree.len()];
        for (i, &v) in node.iter().enumerate() {
            span_of[v] = i;
        }
        let mut hyp = vec![0.0_f32; n * n];
        for_each_pair(&frame.tree, &frame.embedding, |u, v, _, d| {
            let (i, j) = (span_of[u], span_of[v]);
            if i != usize::MAX && j != usize::MAX {
                hyp[i * n + j] = (d / tau) as f32;
                hyp[j * n + i] = (d / tau) as f32;
            }
        });
        let dt = |i: usize, j: usize| frame.tree.distance(node[i], node[j]);
        // the public pairwise API must agree with the bulk evaluator
        let mut api_err = 0.0_f64;
        for k in 0..500 {
            let (i, j) = ((k * 7919) % n, (k * 104729 + 1) % n);
            if i != j {
                api_err = api_err.max((structural_distance(&frame, Some(&mships[i]), Some(&mships[j])).unwrap() - hyp[i * n + j] as f64).abs());
            }
        }
        let perm = tree.shuffled_positions(4242);
        let shuffled_dt: Vec<usize> = {
            // membership permuted among spans: same topology and anchors, wrong placement
            let mut order: Vec<usize> = (0..n).collect();
            order.sort_by_key(|&i| perm[node[i]]);
            order
        };
        let step = if tag == "h0" { 1 } else { 5 };
        let arms: Vec<(&str, f64, u8)> = vec![
            ("semantic_only", 0.0, 0), ("structure_only_hyperbolic", 1.0, 1), ("structure_only_exact_tree", 1.0, 2),
            ("product_hyperbolic_b0.01", 0.01, 0), ("product_hyperbolic_b0.05", 0.05, 0), ("product_hyperbolic_b0.2", 0.2, 0),
            ("product_exact_tree_b0.01", 0.01, 3), ("product_exact_tree_b0.05", 0.05, 3), ("product_exact_tree_b0.2", 0.2, 3),
            ("product_shuffled_membership_b0.05", 0.05, 4),
        ];
        let score = |kind: u8, beta: f64, theta: f64, i: usize, j: usize| -> f64 {
            match kind {
                0 => product_distance(theta, Some(hyp[i * n + j] as f64), 1.0, beta).unwrap(),
                1 => hyp[i * n + j] as f64,
                2 => dt(i, j),
                3 => product_distance(theta, Some(dt(i, j)), 1.0, beta).unwrap(),
                _ => product_distance(theta, Some(hyp[shuffled_dt[i] * n + shuffled_dt[j]] as f64), 1.0, beta).unwrap(),
            }
        };
        let mut lists: BTreeMap<&str, Vec<Vec<usize>>> = BTreeMap::new();
        for i in (0..n).step_by(step) {
            let theta: Vec<f64> = (0..n).map(|j| semantic_angle(anchor(i), anchor(j))).collect();
            for &(name, beta, kind) in &arms {
                let mut d: Vec<(f64, u64, usize)> = (0..n).filter(|&j| j != i).map(|j| (score(kind, beta, theta[j], i, j), rows[j].subject_id, j)).collect();
                d.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
                lists.entry(name).or_default().push(d.into_iter().take(10).map(|x| x.2).collect());
            }
        }
        let queries: Vec<usize> = (0..n).step_by(step).collect();
        for &(name, beta, _) in &arms {
            let l = &lists[name];
            let mut m = [0.0_f64; 6];
            for (k, &i) in queries.iter().enumerate() {
                for &j in &l[k] {
                    m[0] += f64::from(u8::from(section[i] == section[j]));
                    m[1] += f64::from(u8::from(doc[i] == doc[j]));
                    m[2] += dt(i, j);
                    m[3] += semantic_angle(anchor(i), anchor(j));
                    m[4] += f64::from(u8::from(lists["semantic_only"][k].contains(&j)));
                    let exact = if beta == 0.01 { "product_exact_tree_b0.01" } else if beta == 0.05 { "product_exact_tree_b0.05" } else if beta == 0.2 { "product_exact_tree_b0.2" } else { "structure_only_exact_tree" };
                    m[5] += f64::from(u8::from(lists[exact][k].contains(&j)));
                }
            }
            let t = (queries.len() * 10) as f64;
            s.row(json!({"set": tag, "stage": "anchored_neighbourhood", "arm": name, "anchors": queries.len(), "same_section": m[0] / t, "same_document": m[1] / t,
                "mean_tree_distance": m[2] / t, "mean_semantic_angle": m[3] / t, "overlap_with_semantic_only": m[4] / t, "overlap_with_exact_tree_counterpart": m[5] / t}));
        }

        // counterfactual pairs that exist naturally in the corpus
        let mut by_content: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
        for i in 0..n {
            if !content[i].is_empty() {
                by_content.entry(content[i]).or_default().push(i);
            }
        }
        let (mut dup_pairs, mut dup_cross, mut th, mut hd) = (0u64, 0u64, 0.0_f64, f64::INFINITY);
        for g in by_content.values() {
            for x in 0..g.len() {
                for y in x + 1..g.len() {
                    dup_pairs += 1;
                    dup_cross += u64::from(doc[g[x]] != doc[g[y]]);
                    th = th.max(semantic_angle(anchor(g[x]), anchor(g[y])));
                    hd = hd.min(hyp[g[x] * n + g[y]] as f64);
                }
            }
        }
        let (mut sib, mut sib_far, mut near_unrel) = (0u64, 0u64, 0u64);
        for i in 0..n {
            for j in i + 1..n {
                let t = semantic_angle(anchor(i), anchor(j));
                if section[i] == section[j] {
                    sib += 1;
                    sib_far += u64::from(t > 1.0);
                } else if doc[i] != doc[j] && t < 0.35 {
                    near_unrel += 1;
                }
            }
        }
        s.row(json!({"set": tag, "stage": "counterfactuals", "identical_content_pairs": dup_pairs, "identical_content_cross_document_pairs": dup_cross,
            "max_semantic_angle_among_identical_content": th, "min_hyperbolic_structural_distance_among_identical_content": if dup_pairs > 0 { json!(hd) } else { Value::Null },
            "same_section_pairs": sib, "same_section_pairs_with_angle_above_1rad": sib_far, "cross_document_pairs_with_angle_below_0.35rad": near_unrel,
            "api_vs_bulk_max_abs_error": api_err}));

        // dev queries: free text has no structural coordinate; an anchor is acquired independently (cosine top-1)
        let q: Value = serde_json::from_slice(&fs::read(exp.join(qfile)).unwrap()).unwrap();
        let qv = qp.vectors().unwrap();
        for &(name, beta, kind) in &arms {
            if name.starts_with("structure_only") {
                continue;
            }
            let (mut r, mut g, mut cnt) = (0.0, 0.0, 0usize);
            for (qi, query) in q["queries"].as_array().unwrap().iter().enumerate() {
                let gold: HashSet<String> = query["relevant_span_ids"].as_array().unwrap().iter().map(|x| x.as_str().unwrap().into()).collect();
                if gold.is_empty() || query["is_abstention_probe"].as_bool().unwrap_or(false) {
                    continue;
                }
                let theta: Vec<f64> = (0..n).map(|j| semantic_angle(&qv[qi * dim..(qi + 1) * dim], anchor(j))).collect();
                let top = (0..n).min_by(|&a, &b| theta[a].total_cmp(&theta[b]).then(rows[a].subject_id.cmp(&rows[b].subject_id))).unwrap();
                let mut d: Vec<(f64, u64, usize)> = (0..n).map(|j| {
                    let v = if beta == 0.0 { theta[j] } else if j == top { theta[j] } else { score(kind, beta, theta[j], top, j) };
                    (v, rows[j].subject_id, j)
                }).collect();
                d.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
                let hits: Vec<String> = d.iter().take(10).map(|x| span_id[x.2].clone()).collect();
                let (rr, nn) = ndcg(&hits, &gold);
                r += rr;
                g += nn;
                cnt += 1;
            }
            s.row(json!({"set": tag, "stage": "dev_queries_independent_anchor", "arm": name, "answerable": cnt, "recall_at_10": r / cnt as f64, "ndcg_at_10": g / cnt as f64}));
        }
        s.row(json!({"set": tag, "stage": "storage", "nodes": tree.len(), "embedding_dim": dim, "raw_anchor_bytes_per_span": dim * 4,
            "local_frame_bytes_per_node_general": 8 * 8 + 8 + 4, "local_frame_bytes_per_node_with_codebook": 2 + 4 + 4, "global_f64_bytes_per_node_dim8": 8 * 8,
            "structural_tau": tau}));
    }
    // DAG refusal and declared projection on the only typed graph in the corpus folder.
    for f in ["corpus/kammi_v3_authorized_graph.json", "corpus/h0_scale_v3_graph.json"] {
        let g: Value = serde_json::from_slice(&fs::read(exp.join(f)).unwrap()).unwrap();
        let id = |v: &Value| v.as_str().map(String::from).unwrap_or_else(|| v.to_string());
        let nodes: Vec<String> = g["nodes"].as_array().unwrap().iter().map(|n| id(&n["graph_id"])).collect();
        let edges: Vec<(String, String)> = g["edges"].as_array().unwrap().iter().map(|e| (id(&e["source"]), id(&e["target"]))).collect();
        let weighted: Vec<(String, String, f64)> = edges.iter().map(|(p, c)| (p.clone(), c.clone(), 1.0)).collect();
        let refusal = Tree::new(&nodes, &weighted).map(|_| "accepted".to_string()).unwrap_or_else(|e| e.to_string());
        let (kept, excluded) = project_dag(&edges);
        s.row(json!({"set": f, "stage": "dag", "nodes": nodes.len(), "edges": edges.len(), "tree_refusal": refusal, "projected_edges": kept.len(), "excluded_edges": excluded}));
    }
}
