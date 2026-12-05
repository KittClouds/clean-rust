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
use gen_engine::pos_store::{round_trip, FlatIdx, PosLayout, SpanIdx, StreamIdx, NestedIdx};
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

const DEV_ROOT: &str = r"C:\code land\clean-rust";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const S01_CORPUS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const LP_SECTIONS: &str = r"experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SECTIONS.json";

fn load_json(root: &str, rel: &str) -> Result<serde_json::Value> {
    let p = PathBuf::from(root).join(rel);
    Ok(serde_json::from_slice(&fs::read(&p).with_context(|| format!("read {}", p.display()))?)?)
}

fn pos_rows(rows: &[(String, usize, usize)]) -> (usize, usize) {
    let mut len = 0;
    let mut cap = 0;
    for (name, l, c) in rows {
        if name.contains("doc_directory") || name.contains("position_pool") || name.contains("position_stream") || name.contains("stream_") {
            len += l;
            cap += c;
        }
    }
    (len, cap)
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let regime = a.first().context("regime")?.clone();
    let seed: u64 = a.get(1).context("seed")?.parse()?;
    let ndocs: usize = a.get(2).context("ndocs")?.parse()?;
    let out = PathBuf::from(a.get(3).context("out")?);
    let passages: Vec<PassageRecord> = match regime.as_str() {
        "r23" => {
            let c = load_json(DEV_ROOT, R23_CORPUS)?;
            c["docs"].as_array().context("docs")?.iter().enumerate()
                .map(|(i, d)| passage(i as u64, d["title"].as_str().unwrap_or("").to_string(), d["text"].as_str().unwrap_or("").to_string()))
                .collect()
        }
        "s01" => {
            let c = load_json(DEV_ROOT, S01_CORPUS)?;
            let docs = c["docs"].as_array().or_else(|| c.as_array()).context("docs")?;
            docs.iter().enumerate()
                .map(|(i, d)| passage(i as u64, d["title"].as_str().unwrap_or("").to_string(), d["text"].as_str().unwrap_or("").to_string()))
                .collect()
        }
        "longprose" => {
            let s = load_json(DEV_ROOT, LP_SECTIONS)?;
            s["sections"].as_array().context("sections")?.iter().enumerate()
                .map(|(i, d)| passage(i as u64, String::new(), d["text"].as_str().unwrap_or("").to_string()))
                .collect()
        }
        _ => {
            let (corp, _) = corpus(ndocs, 64, &regime, 0.1, 0.05, seed);
            corp.iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s.clone())).collect()
        }
    };
    let ndocs = passages.len();
    let e = GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let reference: NestedIdx = e.pos_reference().context("nested reference build")?.clone();
    let (ref_len, ref_cap) = {
        let rows: Vec<(String, usize, usize)> = e.allocation_anatomy();
        pos_rows(&rows)
    };
    let mut segment_histogram = std::collections::BTreeMap::<u16, u64>::new();
    let mut field_histogram = [0u64; 2];
    let mut nonzero_seg_delta_spans = 0u64;
    for n in reference.ns.iter() {
        for d in n.dir.iter() {
            for &(_, st, ln) in d {
                let mut prev = 0u16;
                let mut any = false;
                for o in &n.pool[st as usize..(st + ln) as usize] {
                    *segment_histogram.entry(o.seg).or_insert(0) += 1;
                    field_histogram[(o.field.min(1)) as usize] += 1;
                    if o.seg != prev { any = true; }
                    prev = o.seg;
                }
                if any { nonzero_seg_delta_spans += 1; }
            }
        }
    }
    let mut results = Vec::new();
    // Flattened CSR (IDX-P0)
    let t0 = std::time::Instant::now();
    let p0 = FlatIdx::from_nested(reference.clone()).map_err(|x| anyhow::anyhow!("{x:?}"))?;
    let p0_ms = t0.elapsed().as_secs_f64() * 1e3;
    let (s0, o0, b0, e0) = round_trip(&reference, &p0);
    let (l0, c0) = pos_rows(&p0.anatomy());
    results.push(json!({"layout": "flat_csr_p0", "spans": s0, "occurrences": o0, "mismatched_spans": b0, "decode_errors": e0, "positional_len_bytes": l0, "positional_capacity_bytes": c0, "build_ms": p0_ms}));
    // Span codec (IDX-P1)
    let t1 = std::time::Instant::now();
    let p1 = SpanIdx::from_nested(&reference).map_err(|x| anyhow::anyhow!("{x:?}"))?;
    let p1_ms = t1.elapsed().as_secs_f64() * 1e3;
    let (s1, o1, b1, e1) = round_trip(&reference, &p1);
    let (l1, c1) = pos_rows(&p1.anatomy());
    results.push(json!({"layout": "span_codec_p1", "spans": s1, "occurrences": o1, "mismatched_spans": b1, "decode_errors": e1, "positional_len_bytes": l1, "positional_capacity_bytes": c1, "build_ms": p1_ms}));
    // Document stream (IDX-P2)
    let t2 = std::time::Instant::now();
    let p2 = StreamIdx::from_nested(&reference).map_err(|x| anyhow::anyhow!("{x:?}"))?;
    let p2_ms = t2.elapsed().as_secs_f64() * 1e3;
    let (s2, o2, b2, e2) = round_trip(&reference, &p2);
    let (l2, c2) = pos_rows(&p2.anatomy());
    results.push(json!({"layout": "document_stream_p2", "spans": s2, "occurrences": o2, "mismatched_spans": b2, "decode_errors": e2, "positional_len_bytes": l2, "positional_capacity_bytes": c2, "build_ms": p2_ms}));
    let doc = json!({
        "schema": "genesis_idx_cold_01.roundtrip/v1",
        "regime": regime, "seed": seed, "docs": ndocs,
        "reference_nested_positional_len_bytes": ref_len,
        "reference_nested_positional_capacity_bytes": ref_cap,
        "segment_values_observed": segment_histogram.len(),
        "segment_max": segment_histogram.keys().max().copied().unwrap_or(0),
        "spans_with_nonzero_segment_changes": nonzero_seg_delta_spans,
        "field_occurrences": {"field0": field_histogram[0], "field1": field_histogram[1]},
        "layouts": results,
    });
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
