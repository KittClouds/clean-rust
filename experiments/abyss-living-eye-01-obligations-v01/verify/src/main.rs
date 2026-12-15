//! Verification driver for the Living Eye I obligations. Reads the predecessor crates as libraries;
//! writes only under the output directory given on the command line.
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{fs, path::Path};

mod fixtures;

fn sha(b: &[u8]) -> String {
    format!("{:x}", Sha256::digest(b))
}

macro_rules! variant {
    ($m:ident, $c:ident) => {
        mod $m {
            use super::{json, sha, Value};
            use std::{fs, path::Path};
            use $c::le01_contract::*;
            use $c::le02_memory_of_distinction::{AcquisitionStats, ObservationArm};
            use $c::le05_inhabited_eye::*;

            const ARMS: [(&str, ObservationArm); 3] = [
                ("coupled", ObservationArm::CoupledEye),
                ("structural_first", ObservationArm::StructuralFirst),
                ("fresh", ObservationArm::FreshExact),
            ];

            struct World {
                edges: Vec<GraphEdge>,
                vecs: Vec<Vec<f32>>,
                query: Vec<f32>,
                task: TaskContract,
                op: Option<ReceiptOp>,
            }

            /// The external sources at `step`, rebuilt from the admitted cohort alone (same edits as run_le05_suite).
            fn world(c: &WildBodyCohort, step: usize) -> World {
                let root = c.rel_task_roots.first().map(|x| x.1).unwrap_or(0);
                let mut underfill = root;
                for r in 0..c.rows {
                    let reach = exact_bfs_reachable(c.rows, &c.edges, r, None, &c.auth, &c.nodes).unwrap();
                    let n = reach.iter().filter(|&&b| b).count();
                    if (2..=4).contains(&n) {
                        underfill = r;
                        break;
                    }
                }
                let mut w = World {
                    edges: c.edges.clone(),
                    vecs: c.vectors.clone(),
                    query: c.w1_queries[0].clone(),
                    task: TaskContract {
                        root,
                        k: 5,
                        arithmetic: ArithmeticMode::FiniteReal,
                        obligations: OutputObligations { membership_and_order: true, exact_scores: false, structural_witnesses: false },
                        relation_filter: None,
                    },
                    op: None,
                };
                let q0 = w.query.clone();
                for s in 1..=step {
                    match s {
                        1 => {
                            for j in 0..8 {
                                w.query[j] += 1e-4;
                            }
                            w.op = Some(ReceiptOp::QueryChange);
                        }
                        2 => {
                            w.query = q0.clone();
                            w.op = Some(ReceiptOp::QueryChange);
                        }
                        3 => {
                            let reach = exact_bfs_reachable(c.rows, &w.edges, w.task.root, None, &c.auth, &c.nodes).unwrap();
                            let mut edit = vec![0.0f32; c.dim];
                            edit[0] = 0.05;
                            let mut mods = Vec::new();
                            if let Some(u) = reach.iter().position(|&b| !b) {
                                for j in 0..c.dim {
                                    w.vecs[u][j] += edit[j];
                                }
                                mods.push((u, edit.clone()));
                            }
                            let mut boost = vec![0.0f32; c.dim];
                            for j in 0..16 {
                                boost[j] = 0.02 * w.query[j];
                            }
                            if let Some(r) = reach.iter().rposition(|&b| b) {
                                for j in 0..c.dim {
                                    w.vecs[r][j] += boost[j];
                                }
                                mods.push((r, boost));
                            }
                            w.op = Some(ReceiptOp::VectorEditsReal { edits: mods });
                        }
                        4 => {
                            let pos = w.edges.iter().position(|e| e.from == w.task.root).expect("root edge");
                            let removed = w.edges.remove(pos);
                            w.op = Some(ReceiptOp::GraphEdgesDelete { edges: vec![removed], complete: true });
                        }
                        5 => {
                            w.task.root = underfill;
                            w.task.k = 6;
                            w.task.obligations.exact_scores = true;
                            w.task.obligations.structural_witnesses = true;
                            w.op = Some(ReceiptOp::TaskChange { new_task: w.task.clone() });
                        }
                        _ => unreachable!(),
                    }
                }
                w
            }

            fn step(c: &WildBodyCohort, k: usize, name: &str, arm: ObservationArm, st: &mut LivingEyeRealState) -> Value {
                let w = world(c, k);
                if let Some(op) = w.op.clone() {
                    let r = ChangeReceipt {
                        from_gen: st.generation,
                        to_gen: st.generation + 1,
                        universe_hash: c.auth.universe_hash.clone(),
                        authority_hash: c.auth.digest(),
                        op,
                    };
                    st.apply_receipt_atomic(&r, &w.query).expect("receipt");
                }
                let mut p = RealSourceProvider {
                    nodes: &c.nodes,
                    edges: &w.edges,
                    vectors: &w.vecs,
                    query: &w.query,
                    auth: &c.auth,
                    relation_filter: w.task.relation_filter.as_deref(),
                    gen: st.generation,
                    stats: AcquisitionStats::default(),
                };
                let t = st.observe(arm, Some(&mut p));
                let d = t.delivered.expect("delivery");
                let bytes = st.to_json_bytes().unwrap();
                let back = LivingEyeRealState::from_json_bytes(&bytes).unwrap();
                let mut anchors = Vec::new();
                for (row, a) in st.retained_anchors.iter().enumerate() {
                    if let Some(a) = a {
                        for dir in [false, true] {
                            let iv = a.evaluate_interval(dir, &w.query).unwrap();
                            anchors.push(json!([row, dir, iv.lower.to_bits(), iv.upper.to_bits()]));
                        }
                    }
                }
                json!({
                    "step": k, "arm": name, "generation": st.generation,
                    "ids": d.ordered_ids, "underfilled": d.underfilled,
                    "scores_bits": d.exact_scores.map(|v| v.into_iter().map(|(i, s)| json!([i, s.to_bits()])).collect::<Vec<_>>()),
                    "witnesses": d.witnesses.map(|v| v.into_iter().map(|(i, p)| json!([i, p.into_iter().map(|e| json!([e.from, e.to])).collect::<Vec<_>>()])).collect::<Vec<_>>()),
                    "struct_acq": d.stats.structural_acquisitions, "score_acq": d.stats.score_acquisitions,
                    "state_sha256": sha(&bytes), "state_bytes": bytes.len(),
                    "reload_reserialises_identically": back.to_json_bytes().unwrap() == bytes,
                    "reload_debug_identical": format!("{back:?}") == format!("{st:?}"),
                    "anchors": anchors,
                })
            }

            fn fresh(c: &WildBodyCohort) -> LivingEyeRealState {
                let w = world(c, 0);
                LivingEyeRealState::new(c.nodes.clone(), c.auth.clone(), w.task, true, w.query)
            }

            fn cohort() -> WildBodyCohort {
                load_wild_body_cohort(Path::new(WILD_BODY_BUNDLE_DIR)).unwrap()
            }

            /// one process, state kept in memory
            pub fn warm(out: &Path) {
                let c = cohort();
                let mut rows = Vec::new();
                for (name, arm) in ARMS {
                    let mut st = fresh(&c);
                    for k in 0..6 {
                        rows.push(step(&c, k, name, arm, &mut st));
                    }
                }
                fs::write(out.join("warm.json"), serde_json::to_vec(&rows).unwrap()).unwrap();
            }

            /// one process per step: the only carried input is the serialized state file
            pub fn cold(out: &Path, k: usize) {
                let c = cohort();
                for (name, arm) in ARMS {
                    let f = out.join(format!("state-{name}.json"));
                    let mut st = if k == 0 { fresh(&c) } else { LivingEyeRealState::from_json_bytes(&fs::read(&f).unwrap()).unwrap() };
                    let mut rec = step(&c, k, name, arm, &mut st);
                    rec["pid"] = json!(std::process::id());
                    fs::write(&f, st.to_json_bytes().unwrap()).unwrap();
                    fs::write(out.join(format!("cold-{name}-{k}.json")), serde_json::to_vec(&rec).unwrap()).unwrap();
                }
            }

            /// the library's own reference dot and comparison, on the admitted pairs and on constructed ties
            pub fn dots(out: &Path) {
                let c = cohort();
                let vals: Vec<Vec<u64>> = c
                    .w1_queries
                    .iter()
                    .map(|q| c.vectors.iter().map(|x| exact_real_dot_f32(q, x).unwrap().to_bits()).collect())
                    .collect();
                // q = ones, b = a permutation of a: exact dots are equal. Then nudge one element of b up by one ulp: b > a.
                let mut s = 0x9E37_79B9_7F4A_7C15u64;
                let mut rnd = move || {
                    s ^= s << 13;
                    s ^= s >> 7;
                    s ^= s << 17;
                    s
                };
                let (mut tie_wrong, mut nudge_wrong) = (0u32, 0u32);
                let trials = 20_000u32;
                for _ in 0..trials {
                    let n = 8;
                    let a: Vec<f32> = (0..n)
                        .map(|_| {
                            let e = (rnd() % 48) as i32 - 30;
                            let m = 1.0 + (rnd() % (1 << 23)) as f32 / (1u32 << 23) as f32;
                            let v = m * 2f32.powi(e);
                            if rnd() & 1 == 0 { v } else { -v }
                        })
                        .collect();
                    let mut b = a.clone();
                    for i in (1..n).rev() {
                        b.swap(i, (rnd() % (i as u64 + 1)) as usize);
                    }
                    let q = vec![1.0f32; n];
                    if cmp_exact_real_dots(&q, &a, &b).unwrap() != std::cmp::Ordering::Equal {
                        tie_wrong += 1;
                    }
                    let i = (rnd() % n as u64) as usize;
                    let bits = b[i].to_bits();
                    b[i] = f32::from_bits(if b[i] > 0.0 { bits + 1 } else { bits - 1 });
                    if cmp_exact_real_dots(&q, &a, &b).unwrap() != std::cmp::Ordering::Less {
                        nudge_wrong += 1;
                    }
                }
                let v = json!({"dots_bits": vals, "constructed_trials": trials, "exact_ties_reported_unequal": tie_wrong, "one_ulp_greater_misordered": nudge_wrong});
                fs::write(out.join("dots.json"), serde_json::to_vec(&v).unwrap()).unwrap();
            }
        }
    };
}
variant!(shipped, orig);
variant!(corrected, fixed);

fn afe_dump(out: &Path) {
    use afe::{e3_optimized_eye::*, AdmittedData};
    let data = AdmittedData::load().unwrap();
    let meta = EyeGenMeta::build(&data);
    let mut s = EyeScratch::new(data.rows, data.dimension);
    let mut rows: Vec<Value> = Vec::new();
    for qm in &data.query_meta {
        for (kernel, o) in [
            ("e3d2_u8", run_e3d2_native_lut_query(&data, &meta, &mut s, qm.query_index, &qm.query)),
        ] {
            rows.push(json!({"kernel": kernel, "query": qm.query_index, "order": o.certified_order,
                "lows": s.lows.iter().map(|x| x.to_bits()).collect::<Vec<_>>(), "highs": s.highs.iter().map(|x| x.to_bits()).collect::<Vec<_>>()}));
        }
        let o = run_e3d8_dual_u8_ymm_query(&data, &meta, &mut s, qm.query_index, &qm.query);
        rows.push(json!({"kernel": "e3d8_dual_u8", "query": qm.query_index, "order": o.certified_order,
            "lows": s.lows.iter().map(|x| x.to_bits()).collect::<Vec<_>>(), "highs": s.highs.iter().map(|x| x.to_bits()).collect::<Vec<_>>()}));
    }
    let v = json!({"keys": data.keys, "rows": rows});
    fs::write(out.join("afe.json"), serde_json::to_vec(&v).unwrap()).unwrap();
}

/// The archive's Pass I population through the SHIPPED LE04 compiler: conflict sets, witnesses, partitions, probe subsets.
fn creative(pop: &Path, out: &Path) {
    use orig::le04_creative_eye::{all_set_partitions, FiniteWorldSystem};
    let pop: Vec<Value> = serde_json::from_slice(&fs::read(pop).unwrap()).unwrap();
    let parts = all_set_partitions(6);
    let vv = |v: &Value| -> Vec<Vec<usize>> { serde_json::from_value(v.clone()).unwrap() };
    let (mut sets, mut set_bad, mut witnesses, mut witness_bad, mut partition, mut partition_bad, mut subsets, mut subset_bad) = (0u64, 0u64, 0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
    for s in &pop {
        let g: Vec<usize> = serde_json::from_value(s["g"].clone()).unwrap();
        let probes = vv(&s["P"]);
        for (_, reg) in s["regimes"].as_object().unwrap() {
            let sys = FiniteWorldSystem { num_worlds: 6, num_actions: 3, transitions: vv(&s["T"]), present_ans: g.clone(), receipt_kind: vv(&reg["R"]) };
            let levels = sys.compute_conflicts(4);
            for (d, level) in levels.iter().enumerate() {
                let want: Vec<(usize, usize)> = serde_json::from_value(reg["levels"][d].clone()).unwrap();
                sets += 1;
                set_bad += (level.edges.keys().copied().collect::<Vec<_>>() != want) as u64;
                for (&(u, v), word) in &level.edges {
                    let (mut x, mut y, mut same) = (u, v, word.len() <= d);
                    for &a in word {
                        same &= sys.receipt_kind[a][x] == sys.receipt_kind[a][y];
                        x = sys.transitions[a][x];
                        y = sys.transitions[a][y];
                    }
                    witnesses += 1;
                    witness_bad += !(same && g[x] != g[y]) as u64;
                }
                let separates = |sig: &[usize]| want.iter().all(|&(u, v)| sig[u] != sig[v]);
                for p in &parts {
                    partition += 1;
                    partition_bad += (sys.first_unresolved_conflict(p, level).is_none() != separates(p)) as u64;
                }
                for mask in 0..16usize {
                    let sig: Vec<usize> = (0..6).map(|w| (0..4).fold(g[w], |k, i| k * 2 + if mask >> i & 1 == 1 { probes[i][w] } else { 0 })).collect();
                    subsets += 1;
                    subset_bad += (sys.first_unresolved_conflict(&sig, level).is_none() != separates(&sig)) as u64;
                }
            }
        }
    }
    let v = json!({"systems": pop.len(), "conflict_sets": sets, "conflict_set_mismatches": set_bad, "witness_words": witnesses, "invalid_witness_words": witness_bad,
        "partition_checks": partition, "partition_mismatches": partition_bad, "probe_subset_checks": subsets, "probe_subset_mismatches": subset_bad});
    fs::write(out, serde_json::to_vec_pretty(&v).unwrap()).unwrap();
    println!("{v}");
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    if a[1] == "fixtures" {
        fixtures::run(Path::new(&a[2]), Path::new(&a[3]));
        return;
    }
    if a[1] == "creative" {
        creative(Path::new(&a[2]), Path::new(&a[3]));
        return;
    }
    let (mode, variant, out) = (a[1].as_str(), a[2].as_str(), Path::new(&a[3]));
    fs::create_dir_all(out).unwrap();
    match (mode, variant) {
        ("warm", "shipped") => shipped::warm(out),
        ("warm", "corrected") => corrected::warm(out),
        ("cold", "shipped") => shipped::cold(out, a[4].parse().unwrap()),
        ("cold", "corrected") => corrected::cold(out, a[4].parse().unwrap()),
        ("dots", "shipped") => shipped::dots(out),
        ("dots", "corrected") => corrected::dots(out),
        ("afe", _) => afe_dump(out),
        _ => panic!("usage"),
    }
}
