//! thist-instrument run <config.json> <out.json>
//!
//! Executes retrieval arms single-threaded over one population and one query batch. Every arm's
//! timing boundary includes query preparation, envelopes, scanning, bounds, exact refinement and
//! top-k materialization. Per query, the minimum of `reps` repetitions is reported.
use phoenix_turboquant_owned::{
    write_quantized_artifact_new, ArtifactAuthority, SearchExecution, SearchHit, SearchKernel,
    SearchScratch, VerifiedQuantizedIndex,
};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::time::Instant;
use thist_atlas::*;

fn arr_usize(v: &Value) -> Vec<usize> {
    v.as_array().unwrap().iter().map(|x| x.as_u64().unwrap() as usize).collect()
}

struct TqPart {
    index: VerifiedQuantizedIndex,
    offset: usize,
}

fn tq_topk(index: &VerifiedQuantizedIndex, q: &[f32], k: usize, sc: &mut SearchScratch, out: &mut Vec<SearchHit>) {
    index.prepare_query(q, sc).unwrap();
    index
        .search_prepared_with_execution_into(k.min(index.len()), SearchKernel::Auto, SearchExecution::Serial, sc, out)
        .unwrap();
}

fn authority() -> ArtifactAuthority {
    ArtifactAuthority {
        source_artifact_hash: [1; 32],
        generation_hash: [2; 32],
        source_set_hash: [3; 32],
        model_identity_hash: [4; 32],
        model_asset_hash: [5; 32],
        embedding_config_hash: [6; 32],
    }
}

enum Arm {
    Exact64,
    Exact32,
    Fb { parts: Vec<TqPart>, depth: Option<usize> },
    Atlas { atlas: Atlas, mode: String, quant: bool, depth: usize },
    TqAtlas { atlas: Atlas, parts: Vec<VerifiedQuantizedIndex>, depth: Option<usize> },
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    assert_eq!(a.get(1).map(String::as_str), Some("run"), "usage: thist-instrument run <config> <out>");
    let cfg: Value = serde_json::from_slice(&std::fs::read(&a[2]).unwrap()).unwrap();
    let d = cfg["d"].as_u64().unwrap() as usize;
    let x = read_f32(Path::new(cfg["vectors"].as_str().unwrap()));
    let n = x.len() / d;
    assert_eq!(n, cfg["n"].as_u64().unwrap() as usize, "population size mismatch");
    let flat = Flat { n, d, x };
    let qall = read_f32(Path::new(cfg["queries"].as_str().unwrap()));
    let qidx = arr_usize(&cfg["query_index"]);
    let k = cfg["k"].as_u64().unwrap() as usize;
    let reps = cfg["reps"].as_u64().unwrap() as usize;
    let scratch_dir = PathBuf::from(cfg["scratch"].as_str().unwrap());
    std::fs::create_dir_all(&scratch_dir).unwrap();
    let mut results = Vec::new();
    for spec in cfg["arms"].as_array().unwrap() {
        let name = spec["name"].as_str().unwrap().to_owned();
        let build_start = Instant::now();
        let arm = match spec["kind"].as_str().unwrap() {
            "exact64" => Arm::Exact64,
            "exact32" => Arm::Exact32,
            "fb" => {
                let files = spec["payloads"].as_array().unwrap();
                let offs = arr_usize(&spec["offsets"]);
                let parts = files
                    .iter()
                    .zip(offs)
                    .map(|(f, offset)| TqPart {
                        index: VerifiedQuantizedIndex::open_owned_bytes(&std::fs::read(f.as_str().unwrap()).unwrap(), None)
                            .expect("live PHXTQ001 payload refused"),
                        offset,
                    })
                    .collect();
                Arm::Fb { parts, depth: spec["depth"].as_u64().map(|v| v as usize) }
            }
            "atlas" => Arm::Atlas {
                atlas: load_atlas(Path::new(spec["atlas"].as_str().unwrap()), d),
                mode: spec["mode"].as_str().unwrap().to_owned(),
                quant: spec["quant"].as_bool().unwrap_or(false),
                depth: spec["depth"].as_u64().unwrap_or(0) as usize,
            },
            "tqatlas" => {
                let atlas = load_atlas(Path::new(spec["atlas"].as_str().unwrap()), d);
                assert_eq!(atlas.shared_rank, 0, "codec composition is defined for unshared charts only");
                let mut parts = Vec::new();
                for (ci, ch) in atlas.charts.iter().enumerate() {
                    let kk = ch.local_rank;
                    let ids: Vec<u64> = (1..=ch.rows.len() as u64).collect();
                    let safe: String = name.chars().map(|c| if c.is_ascii_alphanumeric() || c == '-' { c } else { '_' }).collect();
                    let path = scratch_dir.join(format!("{safe}-c{ci:03}.phxq1"));
                    let _ = std::fs::remove_file(&path);
                    parts.push(write_quantized_artifact_new(&path, authority(), &ids, &ch.z, kk, 4).expect("codec refused coordinates"));
                }
                Arm::TqAtlas { atlas, parts, depth: spec["depth"].as_u64().map(|v| v as usize) }
            }
            other => panic!("unknown arm kind {other}"),
        };
        let build_ms = build_start.elapsed().as_secs_f64() * 1e3;
        let mut per_query = Vec::new();
        let mut sc = SearchScratch::new(d, k);
        let mut out = Vec::new();
        for &qi in &qidx {
            let q = &qall[qi * d..(qi + 1) * d];
            let mut best = u128::MAX;
            let mut hits = Vec::new();
            let mut stats = Value::Null;
            for _ in 0..reps {
                let t = Instant::now();
                let (h, s) = match &arm {
                    Arm::Exact64 => (flat.exact64(q, k), Value::Null),
                    Arm::Exact32 => (flat.exact32(q, k), Value::Null),
                    Arm::Fb { parts, depth } => {
                        let mut top = TopK::new(k);
                        for p in parts {
                            let kk = depth.unwrap_or(k);
                            tq_topk(&p.index, q, kk, &mut sc, &mut out);
                            for h in &out {
                                let row = (p.offset + h.row) as u32;
                                let score = if depth.is_some() { dot64(q, flat.row(row as usize)) } else { h.score as f64 };
                                top.push(Hit { row, score });
                            }
                        }
                        (top.into_sorted(), Value::Null)
                    }
                    Arm::Atlas { atlas, mode, quant, depth } => match mode.as_str() {
                        "approx" => (atlas.approx(q, k, *quant), Value::Null),
                        "shortlist" => (atlas.shortlist(q, k, *depth, *quant, &flat), Value::Null),
                        "cert" | "cert_noenv" => {
                            let (h, st) = atlas.certified(q, k, *quant, &flat, mode == "cert");
                            (h, serde_json::to_value(st).unwrap())
                        }
                        m => panic!("unknown atlas mode {m}"),
                    },
                    Arm::TqAtlas { atlas, parts, depth } => {
                        let mut top = TopK::new(k);
                        let mut pq = Vec::new();
                        for (ci, ch) in atlas.charts.iter().enumerate() {
                            let c = dot64(q, &ch.mu);
                            pq.clear();
                            for j in 0..ch.local_rank {
                                pq.push(dot64(q, &ch.local[j * d..(j + 1) * d]) as f32);
                            }
                            tq_topk(&parts[ci], &pq, depth.unwrap_or(k), &mut sc, &mut out);
                            for h in &out {
                                let row = ch.rows[h.row];
                                let score = if depth.is_some() { dot64(q, flat.row(row as usize)) } else { c + h.score as f64 };
                                top.push(Hit { row, score });
                            }
                        }
                        (top.into_sorted(), Value::Null)
                    }
                };
                let el = t.elapsed().as_nanos();
                if el < best {
                    best = el;
                }
                hits = h;
                stats = s;
            }
            per_query.push(json!({
                "q": qi, "ns": best as u64,
                "rows": hits.iter().map(|h| h.row).collect::<Vec<_>>(),
                "scores": hits.iter().map(|h| h.score).collect::<Vec<_>>(),
                "stats": stats,
            }));
        }
        eprintln!("{name}: {} queries, build {:.1} ms", qidx.len(), build_ms);
        results.push(json!({"name": name, "spec": spec, "build_ms": build_ms, "queries": per_query}));
    }
    std::fs::write(&a[3], serde_json::to_vec(&json!({"population": cfg["population"], "k": k, "reps": reps, "arms": results})).unwrap()).unwrap();
}
