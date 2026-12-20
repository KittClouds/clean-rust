//! GEN-V4-02D structural-depth decoupling: replay of arms D0-D3 over S01 and exposed R23 (isolated
//! instrumented tree). Exports per query: menu, delivery, structural-inventory trace (pre-structural
//! rank, tier, scored, final rank), touched count, plus warm timing and allocation counts.
//! Relevance is not read here; it is joined offline.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs::{self, File};
use std::hint::black_box;
use std::io::BufReader;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{ensure, Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, TelemetryOff, V3Config};
use serde::Deserialize;
use serde_json::{json, Value};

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

const ROOT: &str = r"C:\code land\clean-rust";
const OUT_DIR: &str = r"experiments\genesis-gen-04\gen-engine\gen-v4-02d\raw";
const S01_CORPUS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const S01_QUERIES: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";

const TOP_K: usize = 24;
const BYTE_BUDGET: usize = 32_768;
const CANDIDATE_LIMIT: usize = 150;
const WARM: usize = 1;
const SWEEPS: usize = 11;

#[derive(Deserialize)]
struct Corpus {
    docs: Vec<CDoc>,
}
#[derive(Deserialize)]
struct CDoc {
    title: String,
    text: String,
}
#[derive(Deserialize)]
struct QFile {
    #[serde(default)]
    queries: Option<Vec<QRow>>,
    #[serde(default)]
    questions: Option<Vec<QRow>>,
}
#[derive(Deserialize, Clone)]
struct QRow {
    query_id: String,
    query_text: String,
}

fn load_passages(path: &Path) -> Result<Vec<PassageRecord>> {
    let c: Corpus = serde_json::from_reader(BufReader::new(File::open(path).context("corpus")?))?;
    Ok(c.docs
        .iter()
        .enumerate()
        .map(|(i, d)| PassageRecord {
            id: i as u64,
            title: d.title.clone(),
            text: d.text.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect())
}

fn plan(query: &str, tokens: Option<usize>) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: TOP_K,
        budget: DeliveryBudget { items: TOP_K, bytes: BYTE_BUDGET, tokens },
    }
}

fn arm_config(arm: &str) -> Result<V3Config> {
    Ok(match arm {
        "D0" => V3Config::v3_a(),
        "D1" => V3Config::v3_ab(),
        "D2" => V3Config::v4_d2(),
        "D3" => V3Config::v3_ab(),
        other => anyhow::bail!("unknown arm {other}"),
    })
}

fn pct(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return f64::NAN;
    }
    sorted[((sorted.len() as f64 - 1.0) * q).round() as usize]
}

fn run(pop: &str, passages: &[PassageRecord], qs: &[QRow], tokens: Option<usize>, out: &Path) -> Result<()> {
    for arm in ["D0", "D1", "D2", "D3"] {
        let engine = GenEngine::build_v3(passages, true, arm_config(arm)?).map_err(anyhow::Error::msg)?;
        let mut ws = engine.workspace();
        let mut off = TelemetryOff;
        let mut rows = Vec::with_capacity(qs.len());
        let mut trace = Vec::new();
        for q in qs {
            let scored = match engine.acquire_score(plan(&q.query_text, tokens), &mut ws, &mut off) {
                Ok(sc) => sc,
                Err(reason) => {
                    rows.push(json!({"query_id": q.query_id, "refusal": reason, "touched": 0, "trace": [], "menu": [], "delivered": []}));
                    continue;
                }
            };
            let mut touched = Vec::new();
            scored.touched_coverage_into(&mut touched);
            scored.v4_trace_into(&mut trace);
            let sel = scored.select_menu(&mut off);
            let packed = sel.pack(&[], &[], &mut off);
            let menu: Vec<u64> = packed.menu_ids().to_vec();
            let delivered: Vec<u64> = packed.packed_ids().to_vec();
            drop(packed);
            rows.push(json!({
                "query_id": q.query_id,
                "touched": touched.len(),
                "trace": trace.iter().map(|t| json!([t.ext_id, t.prerank, t.tier, t.scored, t.final_rank])).collect::<Vec<_>>(),
                "menu": menu,
                "delivered": delivered,
            }));
        }
        // Timing and allocation (warm). Pooled per-query latency across timed sweeps.
        for _ in 0..WARM {
            for q in qs {
                let _ = engine.run(plan(&q.query_text, tokens), &mut ws, &[], &[], &mut off);
            }
        }
        let cap_before = ws.buffer_capacity_snapshot();
        let scratch_before = ws.scratch_capacity_snapshot();
        let mut pooled = Vec::new();
        let mut sweep_p95 = Vec::new();
        for _ in 0..SWEEPS {
            let mut lat = Vec::with_capacity(qs.len());
            for q in qs {
                let start = Instant::now();
                let r = engine.run(plan(&q.query_text, tokens), &mut ws, &[], &[], &mut off);
                if let Ok(o) = &r {
                    black_box(o.packed_ids().len());
                }
                lat.push(start.elapsed().as_secs_f64() * 1e6);
            }
            lat.sort_by(f64::total_cmp);
            sweep_p95.push(pct(&lat, 0.95));
            pooled.extend(lat);
        }
        let cap_after = ws.buffer_capacity_snapshot();
        let scratch_after = ws.scratch_capacity_snapshot();
        // Allocation count over one warm sweep (counting allocator on).
        ALLOC_CALLS.store(0, Ordering::SeqCst);
        ALLOC_BYTES.store(0, Ordering::SeqCst);
        COUNTING.store(true, Ordering::SeqCst);
        for q in qs {
            let r = engine.run(plan(&q.query_text, tokens), &mut ws, &[], &[], &mut off);
            if let Ok(o) = &r {
                black_box(o.packed_ids().len());
            }
        }
        COUNTING.store(false, Ordering::SeqCst);
        let allocs = ALLOC_CALLS.load(Ordering::SeqCst);
        let alloc_bytes = ALLOC_BYTES.load(Ordering::SeqCst);
        pooled.sort_by(f64::total_cmp);
        sweep_p95.sort_by(f64::total_cmp);
        let timing = json!({
            "sweeps": SWEEPS,
            "p50_us": pct(&pooled, 0.50), "p95_us": pct(&pooled, 0.95), "p99_us": pct(&pooled, 0.99),
            "median_sweep_p95_us": sweep_p95[sweep_p95.len() / 2],
            "warm_buffer_capacity_stable": cap_before == cap_after,
            "warm_scratch_capacity_stable": scratch_before == scratch_after,
            "allocation_calls_per_warm_sweep": allocs,
            "allocated_bytes_per_warm_sweep": alloc_bytes,
            "host_note": "single host; not a portable benchmark",
        });
        let doc = json!({"schema": "genesis.v4_02d.raw/v1", "population": pop, "arm": arm,
                         "arm_label": match arm { "D0" => "V3-A (depth 10)", "D1" => "fixed depth 24", "D2" => "dynamic Tier-1 protection", "D3" => "historical V3-AB reference", _ => "" },
                         "tokens_budget": tokens, "queries": rows, "timing": timing});
        fs::write(out.join(format!("V4_{pop}_{arm}.json")), serde_json::to_vec(&doc)?)?;
        println!("{pop} {arm} p50={:.1} p95={:.1} p99={:.1} allocs={allocs}", pct(&pooled, 0.5), pct(&pooled, 0.95), pct(&pooled, 0.99));
    }
    Ok(())
}

fn main() -> Result<()> {
    let root = PathBuf::from(ROOT);
    let out = root.join(OUT_DIR);
    fs::create_dir_all(&out)?;
    let s01 = load_passages(&root.join(S01_CORPUS))?;
    ensure!(s01.len() == 150, "S01 corpus size");
    let s01q: Value = serde_json::from_reader(BufReader::new(File::open(root.join(S01_QUERIES))?))?;
    let s01_queries: Vec<QRow> = serde_json::from_value(s01q["queries"].clone())?;
    ensure!(s01_queries.len() == 40, "S01 queries");
    run("S01", &s01, &s01_queries, None, &out)?;
    let r23 = load_passages(&root.join(R23_CORPUS))?;
    ensure!(r23.len() == 200, "R23 corpus size");
    let qf: QFile = serde_json::from_reader(BufReader::new(File::open(root.join(R23_QUESTIONS))?))?;
    let r23_queries = qf.questions.or(qf.queries).context("R23 questions")?;
    ensure!(r23_queries.len() == 60, "R23 questions");
    run("R23", &r23, &r23_queries, Some(1_500), &out)?;
    println!("done");
    Ok(())
}
