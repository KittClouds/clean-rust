//! The archive's original Pass II and Pass III populations through the SHIPPED Rust crate (integer paths, which
//! the arithmetic and serialization fixes do not touch).
//!
//! "primitives": the shipped anchors, witness statuses and source provider, driven by the original certificate and
//! acquisition policy (ported here). "observer": the shipped `CoupledIntObserver` with its own policy.
use orig::le01_contract::*;
use orig::le02_memory_of_distinction::*;
use serde_json::{json, Map, Value};
use std::collections::BTreeSet;
use std::{fs, path::Path};

const LINK: &str = "link";

fn load(p: &Path) -> Value {
    serde_json::from_slice(&fs::read(p).unwrap()).unwrap()
}
fn i64s(v: &Value) -> Vec<i64> {
    v.as_array().unwrap().iter().map(|x| x.as_i64().unwrap()).collect()
}
fn arr(v: &Value) -> &Vec<Value> {
    v.as_array().unwrap()
}
fn edges_of(v: &Value) -> Vec<GraphEdge> {
    arr(v).iter().map(|e| GraphEdge { from: e[0].as_u64().unwrap() as usize, to: e[1].as_u64().unwrap() as usize, kind: LINK.into() }).collect()
}
fn pairs(set: &BTreeSet<(usize, usize)>) -> Vec<GraphEdge> {
    set.iter().map(|&(from, to)| GraphEdge { from, to, kind: LINK.into() }).collect()
}
fn pair_set(v: &Value) -> BTreeSet<(usize, usize)> {
    edges_of(v).into_iter().map(|e| (e.from, e.to)).collect()
}
fn universe(n: usize) -> (Vec<NodeMeta>, AuthorityScope) {
    let nodes: Vec<NodeMeta> = (0..n).map(|i| NodeMeta { id: format!("n-{i:03}"), domain: "notebook".into(), tier: AccessTier::DomainShared }).collect();
    let auth = AuthorityScope::from_universe(&nodes, vec!["notebook".into()], vec![AccessTier::DomainShared]);
    (nodes, auth)
}
fn witness(nodes: &[NodeMeta], auth: &AuthorityScope, edges: &[GraphEdge], target: usize, gen: u64) -> StructuralStatus {
    let none: Vec<Vec<i64>> = Vec::new();
    let mut p = IntSourceProvider { nodes, edges, vectors: &none, query: &[], auth, relation_filter: None, gen, stats: AcquisitionStats::default() };
    p.acquire_structural_witness(0, target).unwrap()
}
fn anchor(q: &[i64], x: &[i64]) -> IntNumericalAnchor {
    IntNumericalAnchor::from_exact(q, x, 0).unwrap()
}
/// strict total order (score, -row), decided by the shipped comparison on zero-padded ids
fn beats(nodes: &[NodeMeta], l: &[i128], u: &[i128], i: usize, j: usize) -> bool {
    int_interval_strictly_beats(ExactIntInterval { lower: l[i], upper: l[i] }, &nodes[i].id, ExactIntInterval { lower: u[j], upper: u[j] }, &nodes[j].id)
}

fn pass2_numerical(f: &Value) -> Value {
    let (n, d, k) = (f["n"].as_u64().unwrap() as usize, f["d"].as_u64().unwrap() as usize, f["k"].as_u64().unwrap() as usize);
    let (nodes, _) = universe(n);
    let methods = [("anchor", "anchor", AnchorMode::Anchored), ("rolling", "rolling", AnchorMode::Rolling),
        ("directional", "directional", AnchorMode::Directional), ("rolling_as_shipped", "rolling", AnchorMode::Rolling)];
    let mut out = Map::new();
    let mut totals = Map::new();
    for fam in arr(&f["families"]) {
        let mut row = Map::new();
        for (label, original, mode) in methods {
            let as_shipped = label == "rolling_as_shipped";
            let (mut tasks, mut zero, mut refreshes, mut checks, mut maxr) = (0u64, 0u64, 0u64, 0u64, 0u64);
            let (mut iv_diff, mut wider, mut order_diff, mut wrong, mut not_enclosing) = (0u64, 0u64, 0u64, 0u64, 0u64);
            for tr in arr(&fam["trials"]) {
                let mut prev_q = i64s(&tr["q"]);
                let mut x: Vec<Vec<i64>> = arr(&tr["X"]).iter().map(i64s).collect();
                assert_eq!((x.len(), prev_q.len()), (n, d));
                let mut a: Vec<IntNumericalAnchor> = x.iter().map(|v| anchor(&prev_q, v)).collect();
                for ev in arr(&tr["steps"]) {
                    let q = i64s(&ev["q"]);
                    let mut dx = vec![Vec::new(); n];
                    for e in arr(&ev["edits"]) {
                        let i = e[0].as_u64().unwrap() as usize;
                        dx[i] = i64s(&e[1]);
                        x[i] = x[i].iter().zip(&dx[i]).map(|(a, b)| a + b).collect();
                    }
                    let (mut l, mut u) = (vec![0i128; n], vec![0i128; n]);
                    for i in 0..n {
                        let dl1 = checked_l1_i128(&dx[i]).unwrap();
                        if mode == AnchorMode::Rolling && !as_shipped {
                            a[i].step_rolling(&prev_q, &q, dl1).unwrap();
                        }
                        if !dx[i].is_empty() {
                            a[i].apply_vector_edit(&dx[i]).unwrap();
                        }
                        if as_shipped {
                            a[i].step_rolling(&prev_q, &q, dl1).unwrap();
                        }
                        let iv = a[i].evaluate_interval(mode, &q).unwrap();
                        (l[i], u[i]) = (iv.lower, iv.upper);
                        let want = &ev["iv"][original][i];
                        let (wl, wu) = (want[0].as_i64().unwrap() as i128, want[1].as_i64().unwrap() as i128);
                        iv_diff += (iv.lower != wl || iv.upper != wu) as u64;
                        wider += (iv.upper - iv.lower > wu - wl) as u64;
                        not_enclosing += !iv.contains(checked_dot_i128(&q, &x[i]).unwrap()) as u64;
                        checks += 1;
                    }
                    let mut order = Vec::new();
                    let w = loop {
                        let mut w: Vec<usize> = (0..n).collect();
                        w.sort_by(|&i, &j| l[j].cmp(&l[i]).then(i.cmp(&j)));
                        w.truncate(k);
                        let certified = w.windows(2).all(|p| beats(&nodes, &l, &u, p[0], p[1]))
                            && (0..n).filter(|j| !w.contains(j)).all(|j| beats(&nodes, &l, &u, w[k - 1], j));
                        if certified {
                            break w;
                        }
                        let i = (0..n).filter(|&i| l[i] != u[i]).max_by(|&a, &b| u[a].cmp(&u[b]).then(b.cmp(&a))).expect("refreshable row");
                        a[i] = anchor(&q, &x[i]);
                        l[i] = a[i].s0;
                        u[i] = a[i].s0;
                        order.push(i as i64);
                    };
                    order_diff += (order != i64s(&ev["reads"][original])) as u64;
                    wrong += (w.iter().map(|&i| i as i64).collect::<Vec<_>>() != i64s(&ev["ref"])) as u64;
                    let reads = order.len() as u64;
                    tasks += 1;
                    refreshes += reads;
                    zero += (reads == 0) as u64;
                    maxr = maxr.max(reads);
                    prev_q = q;
                }
            }
            let got = json!({"tasks": tasks, "zero_read_certificates": zero, "exact_refreshes": refreshes, "initial_interval_checks": checks, "max_refreshes": maxr});
            row.insert(label.into(), json!({"got": got, "original": fam["expected"][original], "stats_equal": got == fam["expected"][original],
                "intervals_differing_from_original": iv_diff, "intervals_wider_than_original": wider, "steps_with_different_refresh_order": order_diff,
                "wrong_ordered_answers": wrong, "intervals_not_enclosing_exact": not_enclosing}));
            for (key, v) in [("interval_checks", checks), ("ordered_rank_checks", tasks), ("exact_refreshes", refreshes), ("intervals_differing_from_original", iv_diff),
                ("wrong_ordered_answers", wrong), ("intervals_not_enclosing_exact", not_enclosing)] {
                let slot = totals.entry(label.to_string()).or_insert_with(|| json!({}));
                slot[key] = json!(slot[key].as_u64().unwrap_or(0) + v);
            }
        }
        out.insert(fam["family"].as_str().unwrap().into(), Value::Object(row));
    }
    json!({"families": out, "totals": totals})
}

fn pass2_structural(f: &Value) -> Value {
    let n = f["n"].as_u64().unwrap() as usize;
    let (nodes, auth) = universe(n);
    let mut out = Map::new();
    for fam in arr(&f["families"]) {
        let (mut tasks, mut path, mut cut, mut re, mut unchanged, mut changes, mut checks) = (0u64, 0, 0, 0, 0, 0, 0);
        let (mut wrong, mut survive_diff) = (0u64, 0u64);
        for tr in arr(&fam["trials"]) {
            let mut e = pair_set(&tr["edges"]);
            let mut w = witness(&nodes, &auth, &pairs(&e), n - 1, 0);
            let mut last = matches!(w, StructuralStatus::Established { .. });
            for ev in arr(&tr["steps"]) {
                let (added, deleted) = (edges_of(&ev["added"]), edges_of(&ev["deleted"]));
                for x in &deleted {
                    e.remove(&(x.from, x.to));
                }
                for x in &added {
                    e.insert((x.from, x.to));
                }
                if !added.is_empty() {
                    w.apply_graph_insert(&added, true, &auth, &nodes, 0, None);
                }
                if !deleted.is_empty() {
                    w.apply_graph_delete(&deleted, true, &auth, &nodes, 0, None);
                }
                let survived = !matches!(w, StructuralStatus::Unresolved);
                survive_diff += (survived != ev["survived"].as_bool().unwrap()) as u64;
                match &w {
                    StructuralStatus::Established { .. } => path += 1,
                    StructuralStatus::Excluded { .. } => cut += 1,
                    StructuralStatus::Unresolved => {
                        w = witness(&nodes, &auth, &pairs(&e), n - 1, 0);
                        re += 1;
                        unchanged += (last == matches!(w, StructuralStatus::Established { .. })) as u64;
                    }
                }
                let got = matches!(w, StructuralStatus::Established { .. });
                let actual = ev["reach"].as_bool().unwrap();
                wrong += (got != actual) as u64;
                checks += 1;
                tasks += 1;
                changes += (last != actual) as u64;
                last = actual;
            }
        }
        let got = json!({"tasks": tasks, "retained_path": path, "retained_cut": cut, "reacquired": re, "repairs_with_unchanged_answer": unchanged, "answer_changes": changes, "checks": checks});
        out.insert(fam["family"].as_str().unwrap().into(), json!({"got": got, "original": fam["expected"], "stats_equal": got == fam["expected"],
            "wrong_answers": wrong, "steps_where_witness_survival_differs": survive_diff}));
    }
    Value::Object(out)
}

#[derive(Default)]
struct Stats {
    tasks: u64,
    structural: u64,
    score: u64,
    zero: u64,
    invalidated: u64,
    unresolved_after: u64,
    underfilled: u64,
    changed: u64,
}
impl Stats {
    fn json(&self) -> Value {
        json!({"tasks": self.tasks, "structural_acquisitions": self.structural, "score_acquisitions": self.score, "zero_acquisition": self.zero,
            "invalidated_witnesses": self.invalidated, "unresolved_after_delivery": self.unresolved_after, "underfilled": self.underfilled, "changed_answer": self.changed})
    }
}

/// positive paths lie in the graph and reach their node; negative cuts still separate it
fn witness_ok(st: &StructuralStatus, i: usize, e: &BTreeSet<(usize, usize)>, reach: &BTreeSet<usize>) -> bool {
    match st {
        StructuralStatus::Unresolved => true,
        StructuralStatus::Established { path } => {
            let mut at = 0;
            let linked = path.iter().all(|p| {
                let ok = p.from == at && e.contains(&(p.from, p.to));
                at = p.to;
                ok
            });
            linked && at == i && reach.contains(&i)
        }
        StructuralStatus::Excluded { closed_set } => {
            closed_set.contains(&0) && !closed_set.contains(&i) && !e.iter().any(|&(u, v)| closed_set.contains(&u) && !closed_set.contains(&v))
        }
    }
}

fn pass3_primitives(f: &Value) -> Value {
    let (n, k) = (f["n"].as_u64().unwrap() as usize, f["k"].as_u64().unwrap() as usize);
    let (nodes, auth) = universe(n + 1);
    let mut out = Map::new();
    let (mut ordered, mut initial, mut positive, mut negative, mut wrong, mut bad_witness, mut not_enclosing) = (0u64, 0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
    for fam in arr(&f["families"]) {
        let mut row = Map::new();
        for arm in ["structural_first", "coupled"] {
            let mut s = Stats::default();
            for tr in arr(&fam["trials"]) {
                let q0 = i64s(&tr["q"]);
                let mut x: Vec<Vec<i64>> = std::iter::once(vec![0; q0.len()]).chain(arr(&tr["X"]).iter().map(i64s)).collect();
                let mut e = pair_set(&tr["edges"]);
                let mut st: Vec<StructuralStatus> = vec![StructuralStatus::Unresolved; n + 1];
                let mut a: Vec<IntNumericalAnchor> = x.iter().map(|v| anchor(&q0, v)).collect();
                for i in 1..=n {
                    st[i] = witness(&nodes, &auth, &pairs(&e), i, 0);
                }
                let mut last = i64s(&tr["first"]);
                for ev in arr(&tr["steps"]) {
                    let q = i64s(&ev["q"]);
                    let (added, deleted) = (edges_of(&ev["added"]), edges_of(&ev["deleted"]));
                    for y in &deleted {
                        e.remove(&(y.from, y.to));
                    }
                    for y in &added {
                        e.insert((y.from, y.to));
                    }
                    for i in 1..=n {
                        let was = !matches!(st[i], StructuralStatus::Unresolved);
                        st[i].apply_graph_insert(&added, true, &auth, &nodes, 0, None);
                        st[i].apply_graph_delete(&deleted, true, &auth, &nodes, 0, None);
                        s.invalidated += (was && matches!(st[i], StructuralStatus::Unresolved)) as u64;
                    }
                    for y in arr(&ev["edits"]) {
                        let i = y[0].as_u64().unwrap() as usize;
                        let dx = i64s(&y[1]);
                        x[i] = x[i].iter().zip(&dx).map(|(a, b)| a + b).collect();
                        a[i].apply_vector_edit(&dx).unwrap();
                    }
                    let (mut l, mut u) = (vec![0i128; n + 1], vec![0i128; n + 1]);
                    for i in 1..=n {
                        let iv = a[i].evaluate_interval(AnchorMode::Directional, &q).unwrap();
                        (l[i], u[i]) = (iv.lower, iv.upper);
                        not_enclosing += !iv.contains(checked_dot_i128(&q, &x[i]).unwrap()) as u64;
                        initial += 1;
                    }
                    let (mut nw, mut ns) = (0u64, 0u64);
                    let edges = pairs(&e);
                    if arm == "structural_first" {
                        for i in 1..=n {
                            if matches!(st[i], StructuralStatus::Unresolved) {
                                st[i] = witness(&nodes, &auth, &edges, i, 0);
                                nw += 1;
                            }
                        }
                    }
                    let w = loop {
                        let m: Vec<usize> = (1..=n).filter(|&i| matches!(st[i], StructuralStatus::Established { .. })).collect();
                        let p: Vec<usize> = (1..=n).filter(|&i| !matches!(st[i], StructuralStatus::Excluded { .. })).collect();
                        let mut w = m.clone();
                        w.sort_by(|&i, &j| l[j].cmp(&l[i]).then(i.cmp(&j)));
                        w.truncate(k);
                        let certified = !(w.len() < k && m != p)
                            && w.windows(2).all(|c| beats(&nodes, &l, &u, c[0], c[1]))
                            && !(w.len() == k && p.iter().any(|&j| !w.contains(&j) && !beats(&nodes, &l, &u, w[k - 1], j)));
                        if certified {
                            break w;
                        }
                        let i = (1..=n)
                            .filter(|&i| match st[i] {
                                StructuralStatus::Unresolved => true,
                                StructuralStatus::Established { .. } => l[i] != u[i],
                                StructuralStatus::Excluded { .. } => false,
                            })
                            .max_by(|&a, &b| u[a].cmp(&u[b]).then(b.cmp(&a)))
                            .expect("available repair");
                        if matches!(st[i], StructuralStatus::Unresolved) {
                            st[i] = witness(&nodes, &auth, &edges, i, 0);
                            nw += 1;
                        } else {
                            a[i] = anchor(&q, &x[i]);
                            l[i] = a[i].s0;
                            u[i] = a[i].s0;
                            ns += 1;
                        }
                    };
                    let got: Vec<i64> = w.iter().map(|&i| i as i64).collect();
                    wrong += (got != i64s(&ev["ref"])) as u64;
                    ordered += 1;
                    let reach: BTreeSet<usize> = i64s(&ev["reach"]).iter().map(|&v| v as usize).collect();
                    for i in 1..=n {
                        match st[i] {
                            StructuralStatus::Unresolved => s.unresolved_after += 1,
                            StructuralStatus::Established { .. } => positive += 1,
                            StructuralStatus::Excluded { .. } => negative += 1,
                        }
                        bad_witness += !witness_ok(&st[i], i, &e, &reach) as u64;
                    }
                    s.tasks += 1;
                    s.structural += nw;
                    s.score += ns;
                    s.zero += (nw + ns == 0) as u64;
                    s.underfilled += (w.len() < k) as u64;
                    s.changed += (got != last) as u64;
                    last = i64s(&ev["ref"]);
                }
            }
            row.insert(arm.into(), json!({"got": s.json(), "original": fam["expected"][arm], "stats_equal": s.json() == fam["expected"][arm]}));
        }
        out.insert(fam["family"].as_str().unwrap().into(), Value::Object(row));
    }
    let checks = json!({"ordered": ordered, "initial_intervals": initial, "positive_witnesses": positive, "negative_witnesses": negative});
    json!({"families": out, "checks": checks, "original_checks": f["checks"], "checks_equal": checks == f["checks"],
        "wrong_ordered_answers": wrong, "invalid_witnesses": bad_witness, "intervals_not_enclosing_exact": not_enclosing})
}

/// The shipped observer. It ranks the root, which the original excludes, so the root row gets a reserved extra
/// dimension (query 1, root -1e9, everyone else 0) that keeps it last; it is dropped from delivered lists.
fn pass3_observer(f: &Value) -> Value {
    let (n, k) = (f["n"].as_u64().unwrap() as usize, f["k"].as_u64().unwrap() as usize);
    let (nodes, auth) = universe(n + 1);
    let widen = |v: &[i64], last: i64| -> Vec<i64> { v.iter().copied().chain([last]).collect() };
    let mut out = Map::new();
    let (mut ordered, mut wrong, mut bad_witness, mut not_enclosing, mut root_reacq, mut errors) = (0u64, 0u64, 0u64, 0u64, 0u64, Vec::<String>::new());
    for fam in arr(&f["families"]) {
        let mut row = Map::new();
        for (arm_name, arm) in [("structural_first", ObservationArm::StructuralFirst), ("coupled", ObservationArm::CoupledEye)] {
            let mut s = Stats::default();
            for (ti, tr) in arr(&fam["trials"]).iter().enumerate() {
                let q0 = widen(&i64s(&tr["q"]), 1);
                let d = q0.len();
                let mut root_x = vec![0i64; d];
                root_x[d - 1] = -1_000_000_000;
                let mut x: Vec<Vec<i64>> = std::iter::once(root_x).chain(arr(&tr["X"]).iter().map(|v| widen(&i64s(v), 0))).collect();
                let mut e = pair_set(&tr["edges"]);
                let mut ob = CoupledIntObserver::new(nodes.clone(), auth.clone(), 0, AnchorMode::Directional, q0.clone(), 0, None);
                for i in 0..=n {
                    ob.anchors[i] = Some(anchor(&q0, &x[i]));
                    ob.structural[i] = witness(&nodes, &auth, &pairs(&e), i, 0);
                }
                let mut last = i64s(&tr["first"]);
                for (si, ev) in arr(&tr["steps"]).iter().enumerate() {
                    let q = widen(&i64s(&ev["q"]), 1);
                    assert!(q[..d - 1].iter().any(|&v| v != 0), "reserved dimension would change the norm bound");
                    let (added, deleted) = (edges_of(&ev["added"]), edges_of(&ev["deleted"]));
                    for y in &deleted {
                        e.remove(&(y.from, y.to));
                    }
                    for y in &added {
                        e.insert((y.from, y.to));
                    }
                    let mut edits = Vec::new();
                    for y in arr(&ev["edits"]) {
                        let i = y[0].as_u64().unwrap() as usize;
                        let dx = widen(&i64s(&y[1]), 0);
                        x[i] = x[i].iter().zip(&dx).map(|(a, b)| a + b).collect();
                        edits.push((i, dx));
                    }
                    let before: Vec<bool> = ob.structural.iter().map(|s| !matches!(s, StructuralStatus::Unresolved)).collect();
                    let mut ops = Vec::new();
                    if !added.is_empty() {
                        ops.push(ReceiptOp::GraphEdgesInsert { edges: added, complete: true });
                    }
                    if !deleted.is_empty() {
                        ops.push(ReceiptOp::GraphEdgesDelete { edges: deleted, complete: true });
                    }
                    ops.push(ReceiptOp::VectorEditsInt { edits });
                    ops.push(ReceiptOp::QueryChange);
                    for op in ops {
                        let r = ChangeReceipt { from_gen: ob.gen, to_gen: ob.gen + 1, universe_hash: auth.universe_hash.clone(), authority_hash: auth.digest(), op };
                        ob.apply_receipt(&r, &q).unwrap();
                    }
                    s.invalidated += (0..=n).filter(|&i| before[i] && matches!(ob.structural[i], StructuralStatus::Unresolved)).count() as u64;
                    for i in 0..=n {
                        let iv = ob.anchors[i].as_ref().unwrap().evaluate_interval(AnchorMode::Directional, &q).unwrap();
                        not_enclosing += !iv.contains(checked_dot_i128(&q, &x[i]).unwrap()) as u64;
                    }
                    let edges = pairs(&e);
                    let task = TaskContract { root: 0, k, arithmetic: ArithmeticMode::ExactInteger, obligations: OutputObligations::default(), relation_filter: None };
                    let gen = ob.gen;
                    let mut p = IntSourceProvider { nodes: &nodes, edges: &edges, vectors: &x, query: &q, auth: &auth, relation_filter: None, gen, stats: AcquisitionStats::default() };
                    let res = ob.resolve_task(arm, &mut p, &task);
                    s.tasks += 1;
                    ordered += 1;
                    let got: Vec<i64> = match res {
                        Ok(out) => {
                            s.structural += out.stats.structural_acquisitions as u64;
                            s.score += out.stats.score_acquisitions as u64;
                            s.zero += (out.stats.structural_acquisitions + out.stats.score_acquisitions == 0) as u64;
                            out.ordered_ids.iter().map(|id| id[2..].parse::<i64>().unwrap()).filter(|&i| i != 0).collect()
                        }
                        Err(err) => {
                            errors.push(format!("{} {arm_name} trial {ti} step {}: {err}", fam["family"].as_str().unwrap(), si + 1));
                            Vec::new()
                        }
                    };
                    wrong += (got != i64s(&ev["ref"])) as u64;
                    let reach: BTreeSet<usize> = i64s(&ev["reach"]).iter().map(|&v| v as usize).collect();
                    for i in 1..=n {
                        s.unresolved_after += matches!(ob.structural[i], StructuralStatus::Unresolved) as u64;
                        bad_witness += !witness_ok(&ob.structural[i], i, &e, &reach) as u64;
                    }
                    root_reacq += (ob.anchors[0].as_ref().unwrap().q0 != q0) as u64;
                    s.underfilled += (got.len() < k) as u64;
                    s.changed += (got != last) as u64;
                    last = i64s(&ev["ref"]);
                }
            }
            row.insert(arm_name.into(), json!({"got": s.json(), "original": fam["expected"][arm_name]}));
        }
        out.insert(fam["family"].as_str().unwrap().into(), Value::Object(row));
    }
    let shown: Vec<String> = errors.iter().take(20).cloned().collect();
    json!({"families": out, "ordered_checks": ordered, "wrong_ordered_answers": wrong, "invalid_witnesses": bad_witness,
        "intervals_not_enclosing_exact": not_enclosing, "observer_errors": errors.len(), "first_errors": shown, "task_steps_with_root_reacquired": root_reacq})
}

pub fn run(fixtures: &Path, out: &Path) {
    let v = json!({
        "pass2_numerical": pass2_numerical(&load(&fixtures.join("pass2_numerical.json"))),
        "pass2_structural": pass2_structural(&load(&fixtures.join("pass2_structural.json"))),
        "pass3_primitives": pass3_primitives(&load(&fixtures.join("pass3.json"))),
        "pass3_observer": pass3_observer(&load(&fixtures.join("pass3.json"))),
    });
    fs::write(out, serde_json::to_vec_pretty(&v).unwrap()).unwrap();
}
