//! V4-07R-T2a fragment accessibility isolation: developmental battery runner (isolated tree).
//!
//! Arms (configurations exactly as the registered harness constructs them):
//!   T0  FrozenProfile::Gen (historical frozen GEN)
//!   T1  GenEngine::build_acq(AcqV01Config::gen_acq_v02()) (GEN-ACQ v02, whole-identifier transport)
//!   T2a T1 plus the observation-only fragment route (with_fragment_observation(true)).
//! Batteries: R23 (200 excerpts, 60 frozen questions), S01 (150 documents, 40 queries), and the
//! synthetic identifier controls (11 documents, 2 queries; a separate corpus, never mixed in).
//!
//! Budgets: 24 items, 32,768 bytes, 1,500 tokens, candidate limit 150, as in gate4_v02_run.rs.
//! Output: per-query menus, deliveries, group counts, the T2a observation record, timing and
//! allocation counts. Metrics are computed by C_T2A_ANALYZE.py, not here.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::HashMap;
use std::fs::{self, File};
use std::hint::black_box;
use std::io::BufReader;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{Context, Result};
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine, PassageRecord, QueryPlan,
    QueryWorkspace, TelemetryOff,
};
use serde_json::{json, Value};

const ROOT: &str = r"C:\code land\clean-rust";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";
const S01_CORPUS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const S01_QUERIES: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const CONTROLS: &str = r"experiments\genesis-gen-04\gen-engine-t2a\controls\T2A_CONTROLS_V01.json";
const OUT: &str = r"experiments\genesis-gen-04\gen-engine\gen-v4-07r\raw\T2A_BATTERY_RAW_V01.json";

const TOP_K: usize = 24;
const CANDIDATE_LIMIT: usize = 150;
const BYTE_BUDGET: usize = 32_768;
const TOKEN_BUDGET: usize = 1_500;
const TIMED_SWEEPS: usize = 31;
const TIMING_REPEATS: usize = 5;

static COUNTING: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);

struct CountingAllocator;

unsafe impl GlobalAlloc for CountingAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        }
        System.alloc(layout)
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        }
        System.alloc_zeroed(layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(new_size as u64, Ordering::Relaxed);
        }
        System.realloc(ptr, layout, new_size)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }
}

#[global_allocator]
static GLOBAL: CountingAllocator = CountingAllocator;

struct Battery {
    name: &'static str,
    docs: Vec<(String, String, String)>, // (doc_id, title, text)
    queries: Vec<(String, String)>,      // (query_id, query_text)
}

fn load_json(rel: &str) -> Result<Value> {
    let p = PathBuf::from(ROOT).join(rel);
    serde_json::from_reader(BufReader::new(File::open(&p).with_context(|| format!("open {}", p.display()))?))
        .with_context(|| format!("parse {}", p.display()))
}

fn docs_of(v: &Value) -> Result<Vec<(String, String, String)>> {
    v["docs"]
        .as_array()
        .context("docs")?
        .iter()
        .map(|d| {
            Ok((
                d["doc_id"].as_str().context("doc_id")?.to_string(),
                d["title"].as_str().unwrap_or("").to_string(),
                d["text"].as_str().unwrap_or("").to_string(),
            ))
        })
        .collect()
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: TOP_K,
        budget: DeliveryBudget {
            items: TOP_K,
            bytes: BYTE_BUDGET,
            tokens: Some(TOKEN_BUDGET),
        },
    }
}

fn passages(docs: &[(String, String, String)]) -> Vec<PassageRecord> {
    docs.iter()
        .enumerate()
        .map(|(i, (_, title, text))| PassageRecord {
            id: i as u64,
            title: title.clone(),
            text: text.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect()
}

fn run_arm(engine: &GenEngine, queries: &[(String, String)], observe: bool) -> Vec<Value> {
    let mut ws: QueryWorkspace = engine.workspace();
    let mut off = TelemetryOff;
    let mut out = Vec::with_capacity(queries.len());
    for (qid, text) in queries {
        match engine.acquire_score(plan(text), &mut ws, &mut off) {
            Err(reason) => out.push(json!({"query_id": qid, "refusal": reason, "menu": [], "delivered": [], "group_count": null})),
            Ok(scored) => {
                let group_count = scored.group_count();
                let selected = scored.select_menu(&mut off);
                let delivered_out = selected.pack(&[], &[], &mut off);
                let menu: Vec<u64> = delivered_out.menu_ids().to_vec();
                let delivered: Vec<u64> = delivered_out.packed_ids().to_vec();
                drop(delivered_out);
                let (obs, scanned, already) = if observe {
                    let pairs = engine.last_fragment_observation(&ws);
                    let (scanned, already) = engine.last_fragment_stats(&ws);
                    (pairs, scanned, already)
                } else {
                    (Vec::new(), 0, 0)
                };
                out.push(json!({
                    "query_id": qid,
                    "refusal": Value::Null,
                    "group_count": group_count,
                    "menu": menu,
                    "delivered": delivered,
                    "observation": obs.iter().map(|&(d, t)| json!([d, t])).collect::<Vec<_>>(),
                    "postings_scanned": scanned,
                    "already_touched": already,
                }));
            }
        }
    }
    out
}

fn pct(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return f64::NAN;
    }
    sorted[((sorted.len() as f64 - 1.0) * q).round() as usize]
}

fn time_arm(engine: &GenEngine, queries: &[(String, String)]) -> Value {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    for (_, text) in queries {
        let _ = engine.run(plan(text), &mut ws, &[], &[], &mut off);
    }
    let mut pooled = Vec::new();
    let mut sweep_p95 = Vec::new();
    for _ in 0..TIMED_SWEEPS {
        let mut lat = Vec::with_capacity(queries.len());
        for (_, text) in queries {
            let start = Instant::now();
            let r = engine.run(plan(text), &mut ws, &[], &[], &mut off);
            if let Ok(o) = &r {
                black_box(o.packed_ids().len());
            }
            lat.push(start.elapsed().as_secs_f64() * 1e6);
        }
        lat.sort_by(f64::total_cmp);
        sweep_p95.push(pct(&lat, 0.95));
        pooled.extend(lat);
    }
    sweep_p95.sort_by(f64::total_cmp);
    pooled.sort_by(f64::total_cmp);
    // One counted sweep for allocation accounting (same work as the timed sweeps).
    ALLOC_CALLS.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    COUNTING.store(true, Ordering::SeqCst);
    for (_, text) in queries {
        let r = engine.run(plan(text), &mut ws, &[], &[], &mut off);
        if let Ok(o) = &r {
            black_box(o.packed_ids().len());
        }
    }
    COUNTING.store(false, Ordering::SeqCst);
    json!({
        "p50_us": pct(&pooled, 0.5),
        "p95_us": pct(&pooled, 0.95),
        "p99_us": pct(&pooled, 0.99),
        "median_sweep_p95_us": sweep_p95[sweep_p95.len() / 2],
        "timed_samples": pooled.len(),
        "allocation_calls_per_sweep": ALLOC_CALLS.load(Ordering::SeqCst),
        "allocated_bytes_per_sweep": ALLOC_BYTES.load(Ordering::SeqCst),
    })
}

fn run_battery(b: &Battery) -> Result<Value> {
    let p = passages(&b.docs);
    let t0 = GenEngine::build(&p, true, FrozenProfile::Gen);
    let t1 = GenEngine::build_acq(&p, true, AcqV01Config::gen_acq_v02()).map_err(anyhow::Error::msg)?;
    let t2a = GenEngine::build_acq(&p, true, AcqV01Config::gen_acq_v02())
        .map_err(anyhow::Error::msg)?
        .with_fragment_observation(true);
    let t0_q = run_arm(&t0, &b.queries, false);
    let t1_q = run_arm(&t1, &b.queries, false);
    let t2a_q = run_arm(&t2a, &b.queries, true);

    // Token strings for every observed token id (report only).
    let vocab: HashMap<u32, String> = t2a.vocab_pairs().into_iter().map(|(k, v)| (v, k)).collect();
    let mut tids = std::collections::BTreeSet::new();
    for q in &t2a_q {
        if let Some(arr) = q["observation"].as_array() {
            for o in arr {
                tids.insert(o[1].as_u64().unwrap_or(0) as u32);
            }
        }
    }
    let token_map: serde_json::Map<String, Value> = tids
        .iter()
        .map(|t| (t.to_string(), json!(vocab.get(t).cloned().unwrap_or_default())))
        .collect();

    // Rotated arm order across repeats, so that drift and cache state do not favour one arm.
    let mut reps: Vec<(String, Vec<Value>)> = vec![("T0".into(), vec![]), ("T1".into(), vec![]), ("T2a".into(), vec![])];
    for r in 0..TIMING_REPEATS {
        for k in 0..3 {
            let idx = (k + r) % 3;
            let v = match idx {
                0 => time_arm(&t0, &b.queries),
                1 => time_arm(&t1, &b.queries),
                _ => time_arm(&t2a, &b.queries),
            };
            reps[idx].1.push(v);
        }
    }
    let mut timing = serde_json::Map::new();
    for (name, runs) in reps {
        let med = |key: &str| -> f64 {
            let mut xs: Vec<f64> = runs.iter().map(|r| r[key].as_f64().unwrap_or(f64::NAN)).collect();
            xs.sort_by(f64::total_cmp);
            xs[xs.len() / 2]
        };
        timing.insert(name.clone(), json!({
            "per_repeat": runs,
            "median_p50_us": med("p50_us"),
            "median_p95_us": med("p95_us"),
            "median_p99_us": med("p99_us"),
            "allocation_calls_per_sweep": runs[0]["allocation_calls_per_sweep"],
            "allocated_bytes_per_sweep": runs[0]["allocated_bytes_per_sweep"],
        }));
    }
    let timing = Value::Object(timing);
    Ok(json!({
        "docs": b.docs.iter().enumerate().map(|(i, (id, _, _))| json!({"ext_id": i, "doc_id": id})).collect::<Vec<_>>(),
        "queries": b.queries.len(),
        "arms": {"T0": t0_q, "T1": t1_q, "T2a": t2a_q},
        "token_map": token_map,
        "timing": timing,
    }))
}

fn main() -> Result<()> {
    let r23 = load_json(R23_CORPUS)?;
    let r23_docs = docs_of(&r23)?;
    let r23_q: Vec<(String, String)> = load_json(R23_QUESTIONS)?["questions"]
        .as_array()
        .context("questions")?
        .iter()
        .map(|q| (q["query_id"].as_str().unwrap().to_string(), q["query_text"].as_str().unwrap().to_string()))
        .collect();
    let s01 = load_json(S01_CORPUS)?;
    let s01_docs = docs_of(&s01)?;
    let s01_q: Vec<(String, String)> = load_json(S01_QUERIES)?["queries"]
        .as_array()
        .context("queries")?
        .iter()
        .map(|q| (q["query_id"].as_str().unwrap().to_string(), q["query_text"].as_str().unwrap().to_string()))
        .collect();
    let ctrl = load_json(CONTROLS)?;
    let ctrl_docs: Vec<(String, String, String)> = ctrl["docs"]
        .as_array()
        .context("docs")?
        .iter()
        .map(|d| {
            (
                d["doc_id"].as_str().unwrap().to_string(),
                d["title"].as_str().unwrap().to_string(),
                d["text"].as_str().unwrap().to_string(),
            )
        })
        .collect();
    let ctrl_q: Vec<(String, String)> = ctrl["queries"]
        .as_array()
        .context("queries")?
        .iter()
        .map(|q| (q["query_id"].as_str().unwrap().to_string(), q["query_text"].as_str().unwrap().to_string()))
        .collect();

    let batteries = vec![
        Battery { name: "R23", docs: r23_docs, queries: r23_q },
        Battery { name: "S01", docs: s01_docs, queries: s01_q },
        Battery { name: "CONTROLS", docs: ctrl_docs, queries: ctrl_q },
    ];
    let mut out_b = serde_json::Map::new();
    for b in &batteries {
        println!("battery {} docs={} queries={}", b.name, b.docs.len(), b.queries.len());
        out_b.insert(b.name.to_string(), run_battery(b)?);
    }
    let out = json!({
        "schema": "genesis.v4_07r_t2a.battery_raw/v1",
        "budgets": {"items": TOP_K, "bytes": BYTE_BUDGET, "tokens": TOKEN_BUDGET, "candidate_limit": CANDIDATE_LIMIT},
        "arms_definition": {"T0": "FrozenProfile::Gen", "T1": "GenEngine::build_acq(AcqV01Config::gen_acq_v02())", "T2a": "T1 + with_fragment_observation(true)"},
        "batteries": out_b,
    });
    let outp = PathBuf::from(ROOT).join(OUT);
    fs::create_dir_all(outp.parent().unwrap())?;
    fs::write(&outp, serde_json::to_vec(&out)?)?;
    println!("wrote {}", outp.display());
    Ok(())
}
