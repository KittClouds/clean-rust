//! ROB-03B B2 resource harness (diagnostic; no retrieval mathematics changed).
//! Corpus and query generators are copied verbatim from `w2_census.rs` (Camp II census), so cells
//! are comparable with the Camp II measurements. Modes:
//!   counters <regime> <seed> <ndocs> <widths csv> <nq> <out>   work counters (needs feature s1_counters)
//!   timing   <regime> <seed> <ndocs> <widths csv> <nq> <reps> <out>  latency and allocation (uninstrumented)
//!   schedule <regime> <seed> <ndocs> <out>                      width-transition retention schedules
//!   multiws  <regime> <seed> <ndocs> <out>                      four-workspace retention

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::hint::black_box;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config};
use serde_json::{json, Value};

const CANDIDATE_LIMIT: usize = 150;
const VOCAB: usize = 50_000;

struct Counting;
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        System.alloc(layout)
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        System.alloc_zeroed(layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(new_size as u64, Relaxed);
        System.realloc(ptr, layout, new_size)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

fn snap() -> (u64, u64) {
    (ALLOC_CALLS.load(Relaxed), ALLOC_BYTES.load(Relaxed))
}

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

fn term(id: usize) -> String {
    let mut n = id;
    let mut s = String::from("t");
    let digits = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut buf = Vec::new();
    loop {
        buf.push(digits[n % 36]);
        n /= 36;
        if n == 0 {
            break;
        }
    }
    buf.reverse();
    s.push_str(std::str::from_utf8(&buf).unwrap());
    s
}

fn sample_id(regime: &str, rng: &mut Rng) -> usize {
    let u = rng.unit();
    let v = VOCAB as f64;
    match regime {
        "ubiquitous" => (100f64.powf(u)) as usize,
        "moderate" => (100.0 * 50f64.powf(u)) as usize,
        "rare" => 5_000 + (u * (v - 5_000.0)) as usize,
        _ => (v.powf(u)) as usize,
    }
    .min(VOCAB - 1)
}

fn corpus(docs: usize, len: usize, regime: &str, burst: f64, id_rate: f64, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed);
    let mut out = Vec::with_capacity(docs);
    for d in 0..docs {
        let mut toks: Vec<String> = (0..len).map(|_| term(sample_id(regime, &mut rng))).collect();
        if rng.unit() < burst {
            let t = term(sample_id(regime, &mut rng));
            for _ in 0..4 {
                let p = (rng.next() as usize) % len;
                toks[p] = t.clone();
            }
        }
        if rng.unit() < id_rate {
            let p = (rng.next() as usize) % len;
            toks[p] = format!("c{}-{}", d % 997, (rng.next() % 90) + 10);
        }
        out.push(toks.join(" "));
    }
    out
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn passage(id: usize, text: String) -> PassageRecord {
    PassageRecord {
        id: id as u64,
        title: String::new(),
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn build(regime: &str, seed: u64, ndocs: usize) -> Result<(GenEngine, Vec<String>)> {
    let corp = corpus(ndocs, 64, regime, 0.1, 0.05, seed);
    let passages: Vec<PassageRecord> = corp.iter().enumerate().map(|(i, s)| passage(i, s.clone())).collect();
    let e = GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    Ok((e, corp))
}

/// The Camp II query: `w` words sampled from a random document of the corpus.
fn census_query(corp: &[String], rng: &mut Rng, w: usize) -> String {
    let d = (rng.next() as usize) % corp.len();
    let words: Vec<&str> = corp[d].split(' ').collect();
    (0..w).map(|_| words[(rng.next() as usize) % words.len()]).collect::<Vec<_>>().join(" ")
}

/// One complete query: acquisition, menu selection, packing. Returns (candidates, delivered count).
fn full_query(e: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> (usize, usize) {
    let mut off = TelemetryOff;
    match e.acquire_score(plan(text), ws, &mut off) {
        Ok(s) => {
            let n = s.candidate_count();
            let sel = s.select_menu(&mut off);
            let packed = sel.pack(&[], &[], &mut off);
            (n, packed.packed_ids().len())
        }
        Err(_) => (0, 0),
    }
}

fn retained_bytes(ws: &QueryWorkspace) -> (usize, usize, usize) {
    let s = ws.w1_storage();
    // score: f32 per slot; ord: u8 per slot. Historical kind/qual arrays are not in the W1 report.
    (s.score_capacity * 4 + s.ord_capacity, s.score_capacity, s.ord_capacity)
}

fn counters(regime: &str, seed: u64, ndocs: usize, widths: &[usize], nq: usize, out: &PathBuf) -> Result<()> {
    let (e, corp) = build(regime, seed, ndocs)?;
    let mut ws = e.workspace();
    let mut rng = Rng(seed ^ 0xCE45_0001);
    let mut rows = Vec::new();
    for &w in widths {
        for q in 0..nq {
            let text = census_query(&corp, &mut rng, w);
            #[cfg(feature = "s1_counters")]
            ws.s1w_reset();
            let (a0, b0) = snap();
            let (cand, delivered) = full_query(&e, &mut ws, &text);
            let (a1, b1) = snap();
            #[cfg(feature = "s1_counters")]
            let c = ws.s1w_counters();
            let (rb, sc, oc) = retained_bytes(&ws);
            let mut row = json!({
                "width": w, "q": q, "candidate_count": cand, "delivered": delivered,
                "alloc_calls": a1 - a0, "alloc_bytes": b1 - b0,
                "retained_bytes": rb, "score_capacity": sc, "ord_capacity": oc,
            });
            #[cfg(feature = "s1_counters")]
            {
                row["touched_docs"] = json!(c.touched_first);
                row["posting_visits"] = json!(c.posting_visits);
                row["groups"] = json!(c.groups);
                row["winner_updates"] = json!(c.winner_updates);
            }
            rows.push(row);
        }
    }
    let doc = json!({"schema": "rob03b.resource_counters/v1", "regime": regime, "seed": seed, "docs": ndocs,
        "total_postings": e.total_postings(), "rows": rows});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("counters {regime} rows {}", rows_len(&doc));
    Ok(())
}

fn rows_len(d: &Value) -> usize {
    d["rows"].as_array().map_or(0, |r| r.len())
}

fn median(v: &mut Vec<f64>) -> f64 {
    v.sort_by(|a, b| a.total_cmp(b));
    v[v.len() / 2]
}

fn timing(regime: &str, seed: u64, ndocs: usize, widths: &[usize], nq: usize, reps: usize, out: &PathBuf) -> Result<()> {
    let (e, corp) = build(regime, seed, ndocs)?;
    let mut rng = Rng(seed ^ 0xCE45_0001);
    let mut rows = Vec::new();
    for &w in widths {
        let mut ws = e.workspace();
        for q in 0..nq {
            let text = census_query(&corp, &mut rng, w);
            // warm-up then allocation measurement on one run
            let _ = full_query(&e, &mut ws, &text);
            let (a0, b0) = snap();
            let _ = full_query(&e, &mut ws, &text);
            let (a1, b1) = snap();
            let mut times = Vec::with_capacity(reps);
            for _ in 0..reps {
                let t0 = Instant::now();
                black_box(full_query(&e, &mut ws, black_box(&text)));
                times.push(t0.elapsed().as_nanos() as f64 / 1000.0);
            }
            let med = median(&mut times.clone());
            rows.push(json!({"width": w, "q": q, "median_us": med, "times_us": times,
                "alloc_calls": a1 - a0, "alloc_bytes": b1 - b0}));
        }
    }
    let doc = json!({"schema": "rob03b.resource_timing/v1", "regime": regime, "seed": seed, "docs": ndocs,
        "reps": reps, "rows": rows});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("timing {regime} rows {}", rows_len(&doc));
    Ok(())
}

fn schedule(regime: &str, seed: u64, ndocs: usize, out: &PathBuf) -> Result<()> {
    let (e, corp) = build(regime, seed, ndocs)?;
    let plans: Vec<(&str, Vec<usize>)> = vec![
        ("8-32-8", vec![8, 32, 8]),
        ("8-128-8", vec![8, 128, 8]),
        ("32-64-32", vec![32, 64, 32]),
        ("128-16-128", vec![128, 16, 128]),
        ("128-refusal-8", vec![128, 129, 8]),
        ("repeat-128", vec![128, 128, 128, 128]),
    ];
    let mut rng = Rng(seed ^ 0x5CED_0001);
    let mut results = Vec::new();
    for (name, seq) in plans {
        let mut ws = e.workspace();
        let mut steps = Vec::new();
        for &w in &seq {
            let text = if w == 129 {
                (0..129).map(|i| term(i)).collect::<Vec<_>>().join(" ")
            } else {
                census_query(&corp, &mut rng, w)
            };
            let (a0, b0) = snap();
            let (cand, delivered) = full_query(&e, &mut ws, &text);
            let (a1, b1) = snap();
            let (rb, sc, oc) = retained_bytes(&ws);
            steps.push(json!({"width": w, "candidates": cand, "delivered": delivered,
                "alloc_calls": a1 - a0, "alloc_bytes": b1 - b0,
                "retained_bytes": rb, "score_capacity": sc, "ord_capacity": oc}));
        }
        results.push(json!({"schedule": name, "steps": steps}));
    }
    let doc = json!({"schema": "rob03b.resource_schedule/v1", "regime": regime, "seed": seed, "docs": ndocs,
        "w1_active_build": cfg!(feature = "w1_active"), "w1_e_build": cfg!(feature = "w1_e"), "schedules": results});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("schedule {regime} written");
    Ok(())
}

fn multiws(regime: &str, seed: u64, ndocs: usize, out: &PathBuf) -> Result<()> {
    let (e, corp) = build(regime, seed, ndocs)?;
    let mut rng = Rng(seed ^ 0x4_0001);
    let mut report = Vec::new();
    for &w in &[32usize, 128] {
        let mut wss: Vec<QueryWorkspace> = (0..4).map(|_| e.workspace()).collect();
        for ws in wss.iter_mut() {
            let text = census_query(&corp, &mut rng, w);
            let _ = full_query(&e, ws, &text);
        }
        let per: Vec<(usize, usize, usize)> = wss.iter().map(retained_bytes).collect();
        let total: usize = per.iter().map(|p| p.0).sum();
        report.push(json!({"width": w, "workspaces": 4, "retained_bytes_each": per.iter().map(|p| p.0).collect::<Vec<_>>(),
            "retained_bytes_total": total}));
    }
    let doc = json!({"schema": "rob03b.resource_multiws/v1", "regime": regime, "seed": seed, "docs": ndocs, "rows": report});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("multiws {regime} written");
    Ok(())
}

fn parse_widths(s: &str) -> Result<Vec<usize>> {
    s.split(',').map(|x| x.parse::<usize>().context("width")).collect()
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    match a.first().map(String::as_str) {
        Some("counters") if a.len() == 7 => counters(&a[1], a[2].parse()?, a[3].parse()?, &parse_widths(&a[4])?, a[5].parse()?, &PathBuf::from(&a[6])),
        Some("timing") if a.len() == 8 => timing(&a[1], a[2].parse()?, a[3].parse()?, &parse_widths(&a[4])?, a[5].parse()?, a[6].parse()?, &PathBuf::from(&a[7])),
        Some("schedule") if a.len() == 5 => schedule(&a[1], a[2].parse()?, a[3].parse()?, &PathBuf::from(&a[4])),
        Some("multiws") if a.len() == 5 => multiws(&a[1], a[2].parse()?, a[3].parse()?, &PathBuf::from(&a[4])),
        _ => bail!("usage: see module docs"),
    }
}
