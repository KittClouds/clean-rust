//! GEN-V4-SCALE-O-SEL-1 allocation measurement (diagnostic build only).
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
// IDX-COLD-01: live heap bytes and their high-water mark (diagnostic only).
static LIVE_NOW: AtomicU64 = AtomicU64::new(0);
static LIVE_PEAK: AtomicU64 = AtomicU64::new(0);

#[inline]
fn live_add(n: u64) {
    let now = LIVE_NOW.fetch_add(n, Relaxed) + n;
    LIVE_PEAK.fetch_max(now, Relaxed);
}

#[inline]
fn live_sub(n: u64) {
    LIVE_NOW.fetch_sub(n, Relaxed);
}

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        live_add(layout.size() as u64);
        System.alloc(layout)
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        live_add(layout.size() as u64);
        System.alloc_zeroed(layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(new_size as u64, Relaxed);
        live_sub(layout.size() as u64);
        live_add(new_size as u64);
        System.realloc(ptr, layout, new_size)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        live_sub(layout.size() as u64);
        System.dealloc(ptr, layout)
    }
}

/// Resets the high-water mark to the current live size.
fn peak_reset() {
    LIVE_PEAK.store(LIVE_NOW.load(Relaxed), Relaxed);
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
    let out = PathBuf::from(a.get(3).context("out")?);
    let (corp, _) = corpus(ndocs, 64, &regime, 0.1, 0.05, seed);
    let qs = queries(&corp, 8, 200, seed);
    let passages: Vec<PassageRecord> = corp.into_iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s)).collect();
    let mut rows = Vec::new();
    for (name, cfg) in [("V3-AB_continuous", V3Config::v3_ab()), ("V3-B_tiered", V3Config::v3_b())] {
        let live0 = LIVE_NOW.load(Relaxed);
        peak_reset();
        let t_build = std::time::Instant::now();
        let e = GenEngine::build_v3(&passages, true, cfg).map_err(anyhow::Error::msg)?;
        let build_ms = t_build.elapsed().as_secs_f64() * 1e3;
        let build_peak_bytes = LIVE_PEAK.load(Relaxed).saturating_sub(live0);
        let engine_live_bytes = LIVE_NOW.load(Relaxed).saturating_sub(live0);
        let mut ws = e.workspace();
        let mut off = TelemetryOff;
        // Warm-up: every query once on both paths so that resident buffers reach their steady size.
        let mut buf: Vec<u64> = Vec::new();
        for q in &qs {
            let _ = e.acquire_score(plan(q), &mut ws, &mut off);
            e.v3_inventory_into(&ws, &mut buf);
        }
        // Retrieval path: allocation calls and requested bytes per query, after warm-up.
        let (mut ret_calls, mut ret_bytes) = (0u64, 0u64);
        let q_live0 = LIVE_NOW.load(Relaxed);
        peak_reset();
        #[cfg(feature = "idx_counters")]
        gen_engine::pos_store::counters::reset();
        for q in &qs {
            let (c0, b0) = snap();
            let _ = e.acquire_score(plan(q), &mut ws, &mut off);
            let (c1, b1) = snap();
            ret_calls += c1 - c0;
            ret_bytes += b1 - b0;
        }
        let query_peak_extra_bytes = LIVE_PEAK.load(Relaxed).saturating_sub(q_live0);
        #[cfg(feature = "idx_counters")]
        let dec = gen_engine::pos_store::counters::snapshot();
        #[cfg(not(feature = "idx_counters"))]
        let dec = [0u64; 4];
        let pos_scratch_bytes = ws.pos_buf_bytes();
        // Observation path: one accessor call per query, after an untimed acquisition.
        let (mut obs_calls, mut obs_bytes, mut obs_max_bytes) = (0u64, 0u64, 0u64);
        for q in &qs {
            let _ = e.acquire_score(plan(q), &mut ws, &mut off);
            let (c0, b0) = snap();
            e.v3_inventory_into(&ws, &mut buf);
            let (c1, b1) = snap();
            obs_calls += c1 - c0;
            obs_bytes += b1 - b0;
            obs_max_bytes = obs_max_bytes.max(b1 - b0);
        }
        #[cfg(feature = "osel_counters")]
        {
            // Retrieval-only pass: selection diagnostics and lazy-inventory calls (must be zero).
            let (mut sum_e, mut sum_a, mut sum_cmp, mut lazy) = (0u64, 0u64, 0u64, 0u64);
            ws.osel_reset();
            for q in &qs {
                let _ = e.acquire_score(plan(q), &mut ws, &mut off);
                let c = ws.osel_counters();
                sum_e += c.eligible_len;
                sum_a += c.admitted_len;
                sum_cmp += c.comparisons;
                lazy += c.lazy_inventory_calls.load(Relaxed);
                ws.osel_reset();
            }
            rows.push(json!({"arm": name, "osel_retrieval_only": true, "eligible_len_sum": sum_e,
                "admitted_len_sum": sum_a, "comparisons_sum": sum_cmp, "lazy_inventory_calls_retrieval": lazy}));
        }
        let nq = qs.len() as u64;
        rows.push(json!({
            "arm": name,
            "queries": nq,
            "retrieval_alloc_calls_total": ret_calls,
            "retrieval_alloc_bytes_total": ret_bytes,
            "observation_alloc_calls_total": obs_calls,
            "observation_alloc_bytes_total": obs_bytes,
            "observation_alloc_bytes_max_per_query": obs_max_bytes,
            "observation_alloc_calls_per_query_mean": obs_calls as f64 / nq as f64,
            "retrieval_alloc_calls_per_query_mean": ret_calls as f64 / nq as f64,
            "retrieval_alloc_bytes_per_query_mean": ret_bytes as f64 / nq as f64,
            "build_ms": build_ms,
            "engine_live_bytes": engine_live_bytes,
            "construction_peak_extra_bytes": build_peak_bytes,
            "query_peak_extra_bytes": query_peak_extra_bytes,
            "pos_scratch_bytes": pos_scratch_bytes,
            "decode_counters_enabled": cfg!(feature = "idx_counters"),
            "decode_spans": dec[0],
            "decode_occurrences": dec[1],
            "decode_bytes": dec[2],
            "decode_dir_steps": dec[3],
            "decode_spans_per_query_mean": dec[0] as f64 / nq as f64,
            "decode_occurrences_per_query_mean": dec[1] as f64 / nq as f64,
            "decode_bytes_per_query_mean": dec[2] as f64 / nq as f64,
            "decode_dir_steps_per_query_mean": dec[3] as f64 / nq as f64,
        }));
    }
    let doc = json!({"schema": "genesis_v4_scale_o_sel_1.allocation/v1", "build_label": std::env::var("OSEL_BUILD_LABEL").unwrap_or_default(),
        "dataset": {"regime": regime, "seed": seed, "docs": ndocs}, "rows": rows});
    fs::write(&out, serde_json::to_vec(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
