//! V4-01A capacity battery (isolated tree). Boundary tests at 31, 32, 33, 64, 127, 128, 129 query
//! groups for the historical capacity (32) and the V4 capacity (128); group-index tests across the
//! 64-bit word boundary; duplicate and OOV groups; Q43 evaluation; memory, allocation and latency.
//! Prints one JSON object. No relevance judgments are used for the synthetic tests.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs::File;
use std::hint::black_box;
use std::io::BufReader;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use gen_engine::v3_math::V3Config;
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, TelemetryOff};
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
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";

const TOP_K: usize = 24;
const BYTE_BUDGET: usize = 32_768;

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
    questions: Vec<QRow>,
}
#[derive(Deserialize, Clone)]
struct QRow {
    query_id: String,
    query_text: String,
}

fn plan(query: &str, tokens: Option<usize>) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(150),
        menu_depth: TOP_K,
        budget: DeliveryBudget { items: TOP_K, bytes: BYTE_BUDGET, tokens },
    }
}

/// Synthetic corpus: vocabulary term qgNNN (NNN < 200). Doc j contains term i iff i % 3 == j % 3.
/// Doc 0 ("full") contains every term, so it is the expected top-ranked document for queries made of
/// the first N terms. Doc 1 contains a late-index subset (terms 64..127) to exercise bits above 63.
fn synthetic_corpus() -> Vec<PassageRecord> {
    let mut out = Vec::new();
    for j in 0..200_usize {
        let mut words = Vec::new();
        for i in 0..200_usize {
            let include = if j == 0 {
                true
            } else if j == 1 {
                (64..128).contains(&i)
            } else {
                i % 3 == j % 3
            };
            if include {
                words.push(format!("qg{i:03}"));
            }
        }
        out.push(PassageRecord {
            id: j as u64,
            title: format!("doc {j}"),
            text: words.join(" "),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        });
    }
    out
}

fn query_of(n: usize) -> String {
    (0..n).map(|i| format!("qg{i:03}")).collect::<Vec<_>>().join(" ")
}

fn boundary(cap: usize, passages: &[PassageRecord]) -> Vec<Value> {
    let mut rows = Vec::new();
    for &n in &[31_usize, 32, 33, 64, 127, 128, 129] {
        let engine = GenEngine::build_v3(passages, true, V3Config::v3_a())
            .map_err(anyhow::Error::msg)
            .unwrap()
            .with_query_group_capacity(cap);
        let mut ws = engine.workspace();
        let mut off = TelemetryOff;
        let q = query_of(n);
        match engine.acquire_score(plan(&q, None), &mut ws, &mut off) {
            Err(reason) => rows.push(json!({"query_groups_requested": n, "capacity": cap, "status": "refused", "reason": reason})),
            Ok(scored) => {
                let groups = scored.group_count();
                let sel = scored.select_menu(&mut off);
                let packed = sel.pack(&[], &[], &mut off);
                let delivered: Vec<u64> = packed.packed_ids().to_vec();
                let top1 = delivered.first().copied();
                rows.push(json!({"query_groups_requested": n, "capacity": cap, "status": "executed",
                                 "group_count": groups, "delivered": delivered.len(), "top1_doc": top1,
                                 "full_doc_ranked_first": top1 == Some(0)}));
            }
        }
    }
    rows
}

fn edge_cases(passages: &[PassageRecord]) -> Vec<Value> {
    let engine = GenEngine::build_v3(passages, true, V3Config::v3_a())
        .map_err(anyhow::Error::msg)
        .unwrap()
        .with_query_group_capacity(128);
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let cases = [
        ("duplicate_groups", format!("{} {}", query_of(10), query_of(10))),
        ("oov_groups", format!("{} zzoovterm1 zzoovterm2", query_of(12))),
        ("word_boundary_63_65", "qg063 qg064 qg065".to_string()),
        ("late_bits_only", "qg070 qg071 qg072 qg090".to_string()),
    ];
    let mut out = Vec::new();
    for (name, q) in cases {
        match engine.acquire_score(plan(&q, None), &mut ws, &mut off) {
            Err(reason) => out.push(json!({"case": name, "status": "refused", "reason": reason})),
            Ok(scored) => {
                let g = scored.group_count();
                let sel = scored.select_menu(&mut off);
                let packed = sel.pack(&[], &[], &mut off);
                let d: Vec<u64> = packed.packed_ids().to_vec();
                out.push(json!({"case": name, "status": "executed", "group_count": g, "delivered": d.len(), "top1": d.first().copied()}));
            }
        }
    }
    out
}

fn q43_eval(passages: &[PassageRecord], questions: &[QRow]) -> Value {
    let q43 = questions.iter().find(|x| x.query_id == "Q43").expect("Q43");
    let mut arms = Vec::new();
    for (name, cfg) in [("V3-A", V3Config::v3_a()), ("V3-AB", V3Config::v3_ab())] {
        for cap in [32_usize, 128] {
            let engine = GenEngine::build_v3(passages, true, cfg.clone())
                .map_err(anyhow::Error::msg)
                .unwrap()
                .with_query_group_capacity(cap);
            let mut ws = engine.workspace();
            let mut off = TelemetryOff;
            match engine.acquire_score(plan(&q43.query_text, Some(1500)), &mut ws, &mut off) {
                Err(reason) => arms.push(json!({"arm": name, "capacity": cap, "status": "refused", "reason": reason})),
                Ok(scored) => {
                    let g = scored.group_count();
                    let sel = scored.select_menu(&mut off);
                    let packed = sel.pack(&[], &[], &mut off);
                    let d: Vec<u64> = packed.packed_ids().to_vec();
                    let strong = [32_u64, 33, 34, 35]; // G4V2-DOC-033..036 (0-based external ids)
                    let strong_hit: Vec<u64> = strong.iter().copied().filter(|x| d.contains(x)).collect();
                    arms.push(json!({"arm": name, "capacity": cap, "status": "executed", "group_count": g,
                                     "delivered": d.len(), "strong_delivered_ids": strong_hit,
                                     "strong_delivered": strong_hit.len()}));
                }
            }
        }
    }
    json!({"query_id": "Q43", "query_groups_requested": q43.query_text.split_whitespace().count(), "arms": arms})
}

fn latency_and_memory(passages: &[PassageRecord]) -> Value {
    let mut out = Vec::new();
    for cap in [32_usize, 128] {
        let engine = GenEngine::build_v3(passages, true, V3Config::v3_a())
            .map_err(anyhow::Error::msg)
            .unwrap()
            .with_query_group_capacity(cap);
        let init_cap = engine.workspace().scratch_capacity_snapshot();
        let mut ws = engine.workspace();
        let mut off = TelemetryOff;
        for n in [8_usize, 32, 64, 128] {
            if n > cap {
                continue;
            }
            let q = query_of(n);
            for _ in 0..2 {
                let _ = engine.run(plan(&q, None), &mut ws, &[], &[], &mut off);
            }
            let cap_before = ws.scratch_capacity_snapshot();
            let mut lat = Vec::new();
            for _ in 0..200 {
                let start = Instant::now();
                let r = engine.run(plan(&q, None), &mut ws, &[], &[], &mut off);
                if let Ok(o) = &r {
                    black_box(o.packed_ids().len());
                }
                lat.push(start.elapsed().as_secs_f64() * 1e6);
            }
            lat.sort_by(f64::total_cmp);
            let pct = |p: f64| lat[((lat.len() as f64 - 1.0) * p).round() as usize];
            ALLOC_CALLS.store(0, Ordering::SeqCst);
            ALLOC_BYTES.store(0, Ordering::SeqCst);
            COUNTING.store(true, Ordering::SeqCst);
            for _ in 0..50 {
                let r = engine.run(plan(&q, None), &mut ws, &[], &[], &mut off);
                if let Ok(o) = &r {
                    black_box(o.packed_ids().len());
                }
            }
            COUNTING.store(false, Ordering::SeqCst);
            out.push(json!({"capacity": cap, "query_groups": n,
                            "warm_p50_us": pct(0.5), "warm_p95_us": pct(0.95), "warm_p99_us": pct(0.99),
                            "warm_allocation_calls_per_query": ALLOC_CALLS.load(Ordering::SeqCst) as f64 / 50.0,
                            "warm_allocated_bytes_per_query": ALLOC_BYTES.load(Ordering::SeqCst) as f64 / 50.0,
                            "scratch_capacity_stable_after_warm": cap_before == ws.scratch_capacity_snapshot(),
                            "initial_scratch_capacity": format!("{:?}", init_cap)}));
        }
    }
    json!(out)
}

fn present(j: usize, i: usize) -> bool {
    if j == 0 {
        true
    } else if j == 1 {
        (64..128).contains(&i)
    } else {
        i % 3 == j % 3
    }
}

/// Independent bit-level oracle: matched-group counts from the touched-ledger (bitmask popcount)
/// must equal the count computed directly from the synthetic term presence, for every touched doc.
fn bit_oracle(cap: usize, passages: &[PassageRecord]) -> Vec<Value> {
    let mut out = Vec::new();
    for &n in &[31_usize, 32, 33, 64, 65, 127, 128] {
        if n > cap {
            continue;
        }
        let engine = GenEngine::build_v3(passages, true, V3Config::v3_a())
            .map_err(anyhow::Error::msg)
            .unwrap()
            .with_query_group_capacity(cap);
        let mut ws = engine.workspace();
        let mut off = TelemetryOff;
        let q = query_of(n);
        let scored = match engine.acquire_score(plan(&q, None), &mut ws, &mut off) {
            Ok(s) => s,
            Err(r) => {
                out.push(json!({"query_groups": n, "status": r}));
                continue;
            }
        };
        let mut rows = Vec::new();
        scored.touched_ledger_into(&mut rows);
        let mut checked = 0_usize;
        let mut mismatches = 0_usize;
        let mut max_matched = 0_u32;
        for r in &rows {
            let j = r.ext_id as usize;
            let expected = (0..n).filter(|&i| present(j, i)).count() as u32;
            checked += 1;
            max_matched = max_matched.max(r.matched_groups);
            if expected != r.matched_groups {
                mismatches += 1;
            }
        }
        out.push(json!({"query_groups": n, "capacity": cap, "touched_docs_checked": checked,
                        "matched_group_mismatches": mismatches, "max_matched_groups_observed": max_matched}));
    }
    out
}

fn main() {
    let passages = synthetic_corpus();
    let mut result = json!({"schema": "genesis.v4_01a.capacity/v1"});
    result["boundary_historical_cap32"] = json!(boundary(32, &passages));
    result["boundary_v4_cap128"] = json!(boundary(128, &passages));
    result["edge_cases_v4_cap128"] = json!(edge_cases(&passages));
    result["bit_oracle_historical_cap32"] = json!(bit_oracle(32, &passages));
    result["bit_oracle_v4_cap128"] = json!(bit_oracle(128, &passages));
    let root = std::path::PathBuf::from(ROOT);
    let r23: Corpus = serde_json::from_reader(BufReader::new(File::open(root.join(R23_CORPUS)).expect("r23"))).expect("r23 json");
    let r23p: Vec<PassageRecord> = r23
        .docs
        .iter()
        .enumerate()
        .map(|(i, d)| PassageRecord { id: i as u64, title: d.title.clone(), text: d.text.clone(), attachment_bytes: 0,
                                       validity_from_ms: None, validity_to_ms: None, revision_group: None, is_stale_revision: false })
        .collect();
    let qf: QFile = serde_json::from_reader(BufReader::new(File::open(root.join(R23_QUESTIONS)).expect("q"))).expect("q json");
    result["q43"] = q43_eval(&r23p, &qf.questions);
    result["latency_and_memory"] = latency_and_memory(&r23p);
    println!("{}", serde_json::to_string_pretty(&result).expect("json"));
}
