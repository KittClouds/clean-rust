//! V4-04C-01 isolated arms over the GEN-00 diagnostic G-E v02 packet (exposed, GEN-03 replay input).
//! C0 = historical text-first packing (atomic switch off). C1 = conservative atomic object packing
//! (atomic switch on). Gold witness alternatives are passed to the packer ONLY in the mutation test
//! (to show they do not influence selection or packing); all arms run with empty alternatives.
//! Outputs per query: menu order, delivered order, attachment-packed ids, timing and allocations.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs::{self, File};
use std::hint::black_box;
use std::io::BufReader;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{Context, Result};
use gen_engine::pack_eval::{SemanticFoil, SpanWitness};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff};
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

const PACKET: &str = r"experiments\genesis-gen-00\data\gen00-t1-diagnostic-ge-v02.json";
const OUT_DIR: &str = r"experiments\genesis-gen-04\gen-engine\gen-c-atomic\raw";
const TOP_K: usize = 24;
const CANDIDATE_LIMIT: usize = 150;
const TIMED_SWEEPS: usize = 11;

fn pct(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return f64::NAN;
    }
    sorted[((sorted.len() as f64 - 1.0) * q).round() as usize]
}

fn plan(query: &str, tokens: Option<usize>) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: TOP_K,
        budget: DeliveryBudget { items: TOP_K, bytes: 32_768, tokens },
    }
}

fn alts_of(q: &Value) -> Vec<Vec<SpanWitness>> {
    q["witness_alternatives"]
        .as_array()
        .map(|alts| {
            alts.iter()
                .map(|a| {
                    a.as_array()
                        .map(|spans| {
                            spans
                                .iter()
                                .map(|s| SpanWitness {
                                    passage_id: s["passage_id"].as_u64().unwrap(),
                                    start_byte: s["start_byte"].as_u64().unwrap_or(0) as usize,
                                    end_byte: s["end_byte"].as_u64().unwrap_or(0) as usize,
                                    requires_attachment: s["requires_attachment"].as_bool().unwrap_or(false),
                                })
                                .collect()
                        })
                        .unwrap_or_default()
                })
                .collect()
        })
        .unwrap_or_default()
}

fn foils_of(q: &Value) -> Vec<SemanticFoil> {
    q["semantic_foils"]
        .as_array()
        .map(|f| {
            f.iter()
                .map(|x| SemanticFoil {
                    passage_id: x["passage_id"].as_u64().unwrap(),
                    foil_reason: x["foil_reason"].as_str().unwrap_or("").to_string(),
                    stale_revision: x["stale_revision"].as_bool().unwrap_or(false),
                })
                .collect()
        })
        .unwrap_or_default()
}

/// One query through acquisition, menu selection and packing. Returns (menu, delivered, attachment ids).
fn run_query(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str, tokens: Option<usize>, alts: &[Vec<SpanWitness>], foils: &[SemanticFoil]) -> Result<(Vec<u64>, Vec<u64>, Vec<u64>)> {
    let mut off = TelemetryOff;
    let scored = engine.acquire_score(plan(text, tokens), ws, &mut off).map_err(anyhow::Error::msg)?;
    let sel = scored.select_menu(&mut off);
    let menu: Vec<u64> = sel.ids().to_vec();
    let out = sel.pack(alts, foils, &mut off);
    let delivered: Vec<u64> = out.packed_ids().to_vec();
    drop(out);
    let att = engine.last_pack_attachment_ids(ws);
    Ok((menu, delivered, att))
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"C:\code land\clean-rust");
    let packet: Value = serde_json::from_reader(BufReader::new(File::open(root.join(PACKET)).context("packet")?))?;
    let multi_field = packet["multi_field"].as_bool().unwrap_or(true);
    let tokens = packet["token_budget"].as_u64().map(|x| x as usize);
    let passages: Vec<PassageRecord> = packet["passages"]
        .as_array()
        .context("passages")?
        .iter()
        .map(|p| PassageRecord {
            id: p["id"].as_u64().unwrap(),
            title: p["title"].as_str().unwrap_or("").to_string(),
            text: p["text"].as_str().unwrap_or("").to_string(),
            attachment_bytes: p["attachment_bytes"].as_u64().unwrap_or(0) as usize,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: p["is_stale_revision"].as_bool().unwrap_or(false),
        })
        .collect();
    let queries = packet["queries"].as_array().context("queries")?.clone();
    let out_dir = root.join(OUT_DIR);
    fs::create_dir_all(&out_dir)?;

    let c0 = GenEngine::build(&passages, multi_field, FrozenProfile::Gen);
    let c1 = GenEngine::build(&passages, multi_field, FrozenProfile::Gen).with_atomic_objects(true);
    let costs = c0.doc_cost_table();
    let mut ws0 = c0.workspace();
    let mut ws1 = c1.workspace();

    let mut rows = Vec::new();
    let mut mutation = Vec::new();
    for q in &queries {
        let qid = q["query_id"].as_str().unwrap();
        let text = q["text"].as_str().unwrap();
        let alts = alts_of(q);
        let foils = foils_of(q);
        let (m0, d0, a0) = run_query(&c0, &mut ws0, text, tokens, &[], &[])?;
        let (m1, d1, a1) = run_query(&c1, &mut ws1, text, tokens, &[], &[])?;
        // Mutation test on the historical arm: gold alternatives and flags must not change anything.
        let (_, d_gold, a_gold) = run_query(&c0, &mut ws0, text, tokens, &alts, &foils)?;
        // Mutation keeps passage ids valid and flips only gold-only fields (flag and span bounds).
        let mut_alts: Vec<Vec<SpanWitness>> = alts
            .iter()
            .map(|a| a.iter().map(|s| SpanWitness { passage_id: s.passage_id, start_byte: 0, end_byte: 1, requires_attachment: !s.requires_attachment }).collect())
            .collect();
        let (_, d_mut, a_mut) = run_query(&c0, &mut ws0, text, tokens, &mut_alts, &[])?;
        // Same controls on the atomic arm C1.
        let (m1_gold, d1_gold, a1_gold) = run_query(&c1, &mut ws1, text, tokens, &alts, &foils)?;
        let (m1_mut, d1_mut, a1_mut) = run_query(&c1, &mut ws1, text, tokens, &mut_alts, &[])?;
        mutation.push(json!({"query_id": qid,
                             "c0_delivered_equal_with_gold": d0 == d_gold, "c0_attachments_equal_with_gold": a0 == a_gold,
                             "c0_delivered_equal_with_mutated_gold": d0 == d_mut, "c0_attachments_equal_with_mutated_gold": a0 == a_mut,
                             "c1_menu_equal_with_gold": m1 == m1_gold, "c1_delivered_equal_with_gold": d1 == d1_gold, "c1_attachments_equal_with_gold": a1 == a1_gold,
                             "c1_menu_equal_with_mutated_gold": m1 == m1_mut, "c1_delivered_equal_with_mutated_gold": d1 == d1_mut, "c1_attachments_equal_with_mutated_gold": a1 == a1_mut}));
        rows.push(json!({"query_id": qid, "menu": m0, "c0_delivered": d0, "c0_attachments": a0,
                         "c1_menu": m1, "c1_delivered": d1, "c1_attachments": a1,
                         "menu_equal": m0 == m1}));
    }

    // Timing and allocation for each arm over the full query set (warm, after one warm-up sweep).
    let mut timing = json!({});
    for (name, engine, ws) in [("C0", &c0, &mut ws0), ("C1", &c1, &mut ws1)] {
        let mut off = TelemetryOff;
        for q in &queries {
            let _ = engine.run(plan(q["text"].as_str().unwrap(), tokens), ws, &[], &[], &mut off);
        }
        let mut pooled = Vec::new();
        let mut sweep_p95 = Vec::new();
        for _ in 0..TIMED_SWEEPS {
            let mut lat = Vec::new();
            for q in &queries {
                let start = Instant::now();
                let r = engine.run(plan(q["text"].as_str().unwrap(), tokens), ws, &[], &[], &mut off);
                if let Ok(o) = &r {
                    black_box(o.packed_ids().len());
                }
                lat.push(start.elapsed().as_secs_f64() * 1e6);
            }
            lat.sort_by(f64::total_cmp);
            sweep_p95.push(pct(&lat, 0.95));
            pooled.extend(lat);
        }
        ALLOC_CALLS.store(0, Ordering::SeqCst);
        ALLOC_BYTES.store(0, Ordering::SeqCst);
        COUNTING.store(true, Ordering::SeqCst);
        for q in &queries {
            let r = engine.run(plan(q["text"].as_str().unwrap(), tokens), ws, &[], &[], &mut off);
            if let Ok(o) = &r {
                black_box(o.packed_ids().len());
            }
        }
        COUNTING.store(false, Ordering::SeqCst);
        pooled.sort_by(f64::total_cmp);
        sweep_p95.sort_by(f64::total_cmp);
        timing[name] = json!({"p50_us": pct(&pooled, 0.5), "p95_us": pct(&pooled, 0.95), "p99_us": pct(&pooled, 0.99),
                              "median_sweep_p95_us": sweep_p95[sweep_p95.len() / 2],
                              "allocation_calls_per_sweep": ALLOC_CALLS.load(Ordering::SeqCst),
                              "allocated_bytes_per_sweep": ALLOC_BYTES.load(Ordering::SeqCst)});
    }

    let doc = json!({"schema": "genesis.v4_04c01.raw/v1", "packet": "gen00-t1-diagnostic-ge-v02", "profile": "GEN frozen",
                     "budgets": {"items": TOP_K, "bytes": 32768, "tokens": tokens}, "candidate_limit": CANDIDATE_LIMIT,
                     "cost_table": costs.iter().map(|c| json!([c.0, c.1, c.2, c.3])).collect::<Vec<_>>(),
                     "queries": rows, "mutation_test": mutation, "timing": timing});
    fs::write(out_dir.join("C_ARMS_RAW.json"), serde_json::to_vec(&doc)?)?;
    println!("queries {} costs {} -> {}", queries.len(), costs.len(), out_dir.display());
    Ok(())
}
