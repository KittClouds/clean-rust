//! FOB-0B resource measurement: one source, three builds (reference clone; instrumented sink-off;
//! instrumented sink-on via `--cfg fob_sink`). Records allocation counts and bytes per public stage
//! (acquire_score = tokenization, group construction, pool, structural evaluation, observation when enabled;
//! select_menu; pack), separately for the first (cold) sweep and a later steady-state sweep, and warm
//! latency for the full query over rotated arm order, 5 repeats of 31 timed sweeps.
//! Single host, descriptive only. Usage: fob_resource <config-label> <out.json>

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs::{self, File};
use std::hint::black_box;
use std::io::BufReader;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{Context, Result};
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine, PassageRecord, QueryPlan, QueryWorkspace,
    TelemetryOff, V3Config,
};
use serde_json::{json, Value};

static COUNTING: AtomicBool = AtomicBool::new(false);
static CALLS: AtomicU64 = AtomicU64::new(0);
static BYTES: AtomicU64 = AtomicU64::new(0);

struct CountingAllocator;
unsafe impl GlobalAlloc for CountingAllocator {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            CALLS.fetch_add(1, Ordering::Relaxed);
            BYTES.fetch_add(l.size() as u64, Ordering::Relaxed);
        }
        System.alloc(l)
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            CALLS.fetch_add(1, Ordering::Relaxed);
            BYTES.fetch_add(l.size() as u64, Ordering::Relaxed);
        }
        System.alloc_zeroed(l)
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, n: usize) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            CALLS.fetch_add(1, Ordering::Relaxed);
            BYTES.fetch_add(n as u64, Ordering::Relaxed);
        }
        System.realloc(p, l, n)
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        System.dealloc(p, l)
    }
}
#[global_allocator]
static GLOBAL: CountingAllocator = CountingAllocator;

const ROOT: &str = r"C:\code land\clean-rust";
const TOP_K: usize = 24;
const CANDIDATE_LIMIT: usize = 150;
const TIMED_SWEEPS: usize = 31;
const REPEATS: usize = 5;

fn load(rel: &str) -> Result<Value> {
    let p = PathBuf::from(ROOT).join(rel);
    serde_json::from_reader(BufReader::new(File::open(&p).with_context(|| format!("open {}", p.display()))?))
        .with_context(|| format!("parse {}", p.display()))
}

fn plan(q: &str) -> QueryPlan<'_> {
    QueryPlan {
        query: q,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: TOP_K,
        budget: DeliveryBudget { items: TOP_K, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn pct(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return f64::NAN;
    }
    sorted[((sorted.len() as f64 - 1.0) * q).round() as usize]
}

#[derive(Default, Clone, Copy)]
struct StageAlloc {
    acquire_calls: u64,
    acquire_bytes: u64,
    menu_calls: u64,
    menu_bytes: u64,
    pack_calls: u64,
    pack_bytes: u64,
}

/// Workspace with the observation sink enabled only in the instrumented sink-on configuration.
fn new_ws(engine: &GenEngine, sink_on: bool) -> QueryWorkspace {
    let mut ws = engine.workspace();
    #[cfg(fob_sink)]
    if sink_on {
        ws.enable_fob_observation(4096);
    }
    #[cfg(not(fob_sink))]
    let _ = sink_on;
    ws
}

/// Runs every query once through the three public stages, counting allocations per stage.
fn stage_pass(engine: &GenEngine, ws: &mut QueryWorkspace, queries: &[String]) -> StageAlloc {
    let mut off = TelemetryOff;
    let mut acc = StageAlloc::default();
    for q in queries {
        CALLS.store(0, Ordering::SeqCst);
        BYTES.store(0, Ordering::SeqCst);
        COUNTING.store(true, Ordering::SeqCst);
        let scored = engine.acquire_score(plan(q), ws, &mut off);
        COUNTING.store(false, Ordering::SeqCst);
        acc.acquire_calls += CALLS.load(Ordering::SeqCst);
        acc.acquire_bytes += BYTES.load(Ordering::SeqCst);
        match scored {
            Err(_) => continue,
            Ok(s) => {
                CALLS.store(0, Ordering::SeqCst);
                BYTES.store(0, Ordering::SeqCst);
                COUNTING.store(true, Ordering::SeqCst);
                let sel = s.select_menu(&mut off);
                COUNTING.store(false, Ordering::SeqCst);
                acc.menu_calls += CALLS.load(Ordering::SeqCst);
                acc.menu_bytes += BYTES.load(Ordering::SeqCst);
                CALLS.store(0, Ordering::SeqCst);
                BYTES.store(0, Ordering::SeqCst);
                COUNTING.store(true, Ordering::SeqCst);
                let out = sel.pack(&[], &[], &mut off);
                black_box(out.packed_ids().len());
                drop(out);
                COUNTING.store(false, Ordering::SeqCst);
                acc.pack_calls += CALLS.load(Ordering::SeqCst);
                acc.pack_bytes += BYTES.load(Ordering::SeqCst);
            }
        }
    }
    acc
}

/// Warm latency of the full public query (acquire + menu + pack), per query, one arm, several sweeps.
fn timed(engine: &GenEngine, queries: &[String], sink_on: bool) -> Vec<f64> {
    let mut ws = new_ws(engine, sink_on);
    let mut off = TelemetryOff;
    let mut samples = Vec::new();
    for _ in 0..TIMED_SWEEPS {
        for q in queries {
            let start = Instant::now();
            let r = engine.run(plan(q), &mut ws, &[], &[], &mut off);
            if let Ok(o) = &r {
                black_box(o.packed_ids().len());
            }
            samples.push(start.elapsed().as_secs_f64() * 1e6);
        }
    }
    samples
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let label = args.get(1).cloned().unwrap_or_else(|| "unlabelled".into());
    let sink_on = label.contains("sink-on");
    let out = PathBuf::from(args.get(2).context("out")?);
    let r23 = load(r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json")?;
    let r23_q: Vec<String> = load(r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json")?["questions"]
        .as_array()
        .context("q")?
        .iter()
        .map(|q| q["query_text"].as_str().unwrap_or("").to_string())
        .collect();
    let s01 = load(r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json")?;
    let s01_q: Vec<String> = load(r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json")?["queries"]
        .as_array()
        .context("q")?
        .iter()
        .map(|q| q["query_text"].as_str().unwrap_or("").to_string())
        .collect();
    let mut queries = r23_q.clone();
    queries.extend(s01_q.clone());
    let docs_of = |v: &Value| -> Vec<PassageRecord> {
        v["docs"]
            .as_array()
            .expect("docs")
            .iter()
            .enumerate()
            .map(|(i, d)| PassageRecord {
                id: i as u64,
                title: d["title"].as_str().unwrap_or("").to_string(),
                text: d["text"].as_str().unwrap_or("").to_string(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            })
            .collect()
    };
    let r23_p = docs_of(&r23);
    let s01_p = docs_of(&s01);

    // Build engines per population. Arms: T1 GEN-ACQ v02, V3-AB (structural depth 24).
    let mut result = serde_json::Map::new();
    for (pop, passages, qs) in [("R23", &r23_p, &r23_q), ("S01", &s01_p, &s01_q)] {
        let arms: Vec<(&str, GenEngine)> = vec![
            ("T1", GenEngine::build_acq(passages, true, AcqV01Config::gen_acq_v02()).map_err(anyhow::Error::msg)?),
            ("V3-AB", GenEngine::build_v3(passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?),
        ];
        let mut pop_obj = serde_json::Map::new();
        for (name, engine) in &arms {
            // Cold first pass (initialization growth) and steady-state pass after a warm-up pass.
            let mut ws_cold = new_ws(engine, sink_on);
            let cold = stage_pass(engine, &mut ws_cold, qs);
            let mut ws_warm = new_ws(engine, sink_on);
            let _ = stage_pass(engine, &mut ws_warm, qs);
            let steady = stage_pass(engine, &mut ws_warm, qs);
            pop_obj.insert(name.to_string(), json!({
                "queries": qs.len(),
                "cold_stage_alloc": {"acquire_calls": cold.acquire_calls, "acquire_bytes": cold.acquire_bytes,
                                     "menu_calls": cold.menu_calls, "menu_bytes": cold.menu_bytes,
                                     "pack_calls": cold.pack_calls, "pack_bytes": cold.pack_bytes},
                "steady_stage_alloc": {"acquire_calls": steady.acquire_calls, "acquire_bytes": steady.acquire_bytes,
                                       "menu_calls": steady.menu_calls, "menu_bytes": steady.menu_bytes,
                                       "pack_calls": steady.pack_calls, "pack_bytes": steady.pack_bytes},
            }));
        }
        result.insert(pop.to_string(), Value::Object(pop_obj));
    }

    // Warm latency: rotated arm order over REPEATS repeats, combined population query list.
    let mut latency = serde_json::Map::new();
    let mut lat_runs: Vec<(String, Vec<f64>)> = Vec::new();
    let engines: Vec<(&str, GenEngine)> = vec![
        ("T1", GenEngine::build_acq(&r23_p, true, AcqV01Config::gen_acq_v02()).map_err(anyhow::Error::msg)?),
        ("V3-AB", GenEngine::build_v3(&r23_p, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?),
    ];
    let mut per: Vec<(String, Vec<Value>)> = vec![("T1".into(), vec![]), ("V3-AB".into(), vec![])];
    for r in 0..REPEATS {
        for k in 0..2 {
            let idx = (k + r) % 2;
            let (name, engine) = &engines[idx];
            let s = timed(engine, &r23_q, sink_on);
            let mut sorted = s.clone();
            sorted.sort_by(f64::total_cmp);
            per[idx].1.push(json!({"repeat": r, "p50_us": pct(&sorted, 0.5), "p95_us": pct(&sorted, 0.95), "p99_us": pct(&sorted, 0.99), "samples": sorted.len()}));
            lat_runs.push((name.to_string(), s));
        }
    }
    for (name, runs) in per {
        latency.insert(name, json!(runs));
    }
    let doc = json!({
        "schema": "fob_v4.resource/v1",
        "config": label,
        "build": if cfg!(fob_sink) { "instrumented, sink-enabled path compiled" } else { "reference or sink-disabled build" },
        "sink_on_requested": sink_on,
        "sink_compiled": cfg!(fob_sink),
        "host": "single host, descriptive only",
        "stage_allocation": result,
        "warm_latency_R23_queries_per_repeat": latency,
        "protocol": {"timed_sweeps": TIMED_SWEEPS, "repeats": REPEATS, "order": "rotated arm order", "population_for_latency": "R23 60 queries"},
    });
    fs::create_dir_all(out.parent().unwrap())?;
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
