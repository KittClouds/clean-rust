//! O1 closeout: live workspace allocation (net requested bytes) at engine build, workspace
//! creation and after warm-up, on the same SCALE corpora as osel_alloc. Diagnostic only.
//!
//! A counting global allocator (this binary only) measures heap allocation calls and requested bytes
//! separately for (a) the retrieval path (`acquire_score`) and (b) the comprehensive observation path
//! (`v3_inventory_into`). Usage: osel_alloc <regime|r23> <seed> <ndocs> <out.json>
//! Corpus and query generators are copied verbatim from `osel_timing.rs`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

use anyhow::{Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config};
use serde_json::{json, Value};

const CANDIDATE_LIMIT: usize = 150;

struct Counting;
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
static LIVE: std::sync::atomic::AtomicI64 = std::sync::atomic::AtomicI64::new(0);

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        LIVE.fetch_add(layout.size() as i64, Relaxed);
        System.alloc(layout)
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        LIVE.fetch_add(layout.size() as i64, Relaxed);
        System.alloc_zeroed(layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(new_size as u64, Relaxed);
        LIVE.fetch_add(new_size as i64 - layout.size() as i64, Relaxed);
        System.realloc(ptr, layout, new_size)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        LIVE.fetch_sub(layout.size() as i64, Relaxed);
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

const VOCAB: usize = 50_000;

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

fn corpus(docs: usize, len: usize, regime: &str, burst: f64, id_rate: f64, seed: u64) -> (Vec<String>, usize) {
    let mut rng = Rng(seed);
    let mut out = Vec::with_capacity(docs);
    let mut ids_docs = 0usize;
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
            ids_docs += 1;
        }
        out.push(toks.join(" "));
    }
    (out, ids_docs)
}

fn queries(corp: &[String], groups: usize, n: usize, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..n)
        .map(|_| {
            let d = (rng.next() as usize) % corp.len();
            let words: Vec<&str> = corp[d].split(' ').collect();
            (0..groups).map(|_| words[(rng.next() as usize) % words.len()].to_string()).collect::<Vec<_>>().join(" ")
        })
        .collect()
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn passage(id: u64, title: String, text: String) -> PassageRecord {
    PassageRecord {
        id,
        title,
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

/// One timed sample: acquisition, select, pack (microseconds) and the stage marks of the acquisition.

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let regime = a.first().context("regime")?.clone();
    let seed: u64 = a.get(1).context("seed")?.parse()?;
    let ndocs: usize = a.get(2).context("ndocs")?.parse()?;
    let widths: Vec<usize> = a.get(3).context("widths")?.split(',').map(|x| x.parse()).collect::<Result<_, _>>()?;
    let nq: usize = a.get(4).context("queries per width")?.parse()?;
    let out = PathBuf::from(a.get(5).context("out")?);
    let (corp, _) = corpus(ndocs, 64, &regime, 0.1, 0.05, seed);
    let passages: Vec<PassageRecord> = corp.iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s.clone())).collect();
    let e = GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let postings = e.total_postings();
    let components: Vec<serde_json::Value> = e.component_bytes().into_iter().map(|(k, v)| json!({"component": k, "bytes": v})).collect();
    let mut ws = e.workspace();
    let mut off = TelemetryOff;
    let mut rng = Rng(seed ^ 0xCE45_0001);
    let mut rows = Vec::new();
    for &w in &widths {
        for q in 0..nq {
            let d = (rng.next() as usize) % corp.len();
            let words: Vec<&str> = corp[d].split(' ').collect();
            let text: String = (0..w).map(|_| words[(rng.next() as usize) % words.len()]).collect::<Vec<_>>().join(" ");
            ws.s1w_reset();
            let cand = match e.acquire_score(plan(&text), &mut ws, &mut off) {
                Ok(s) => s.candidate_count(),
                Err(_) => 0,
            };
            let c = ws.s1w_counters();
            rows.push(json!({
                "width": w, "q": q, "candidate_count": cand,
                "touched_docs": c.touched_first, "posting_visits": c.posting_visits,
                "singleton_posting_visits": c.singleton_posting_visits, "groups": c.groups,
                "singleton_groups": c.singleton_groups, "occupied_slots": c.occupied_slots,
                "winner_updates": c.winner_updates, "max_replacements": c.max_replacements,
                "additive_accumulations": c.additive_accumulations,
            }));
        }
    }
    let doc = json!({"schema": "genesis_w2.census/v1", "regime": regime, "seed": seed, "docs": ndocs,
        "total_postings": postings, "components": components, "rows": rows});
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
