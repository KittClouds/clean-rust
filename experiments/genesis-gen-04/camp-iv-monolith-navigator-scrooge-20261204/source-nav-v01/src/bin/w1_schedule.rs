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

fn digest_bytes(h: &mut u64, bytes: &[u8]) {
    for b in bytes {
        *h ^= u64::from(*b);
        *h = h.wrapping_mul(0x100000001b3);
    }
}

fn main() -> Result<()> {
    use std::sync::atomic::Ordering::Relaxed as R;
    let a: Vec<String> = std::env::args().skip(1).collect();
    let regime = a.first().context("regime")?.clone();
    let seed: u64 = a.get(1).context("seed")?.parse()?;
    let ndocs: usize = a.get(2).context("ndocs")?.parse()?;
    let nq: usize = a.get(3).context("queries")?.parse()?;
    let out = PathBuf::from(a.get(4).context("out")?);
    let (corp, _) = corpus(ndocs, 64, &regime, 0.1, 0.05, seed);
    let passages: Vec<PassageRecord> = corp.iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s.clone())).collect();
    let base_live = LIVE.load(R);
    let e = GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    // Width schedule: fixed-width 8 interleaved with narrow, mid and wide queries.
    let mut widths = vec![8usize, 1, 3, 8, 2, 5, 1, 8, 4, 6, 1, 7, 2, 8, 3];
    if let Ok(fw) = std::env::var("W1_FIXED_WIDTH") {
        let fw: usize = fw.parse()?;
        widths = vec![fw];
    }
    if let Ok(list) = std::env::var("W1_WIDTHS") {
        widths = list.split(',').map(|x| x.trim().parse::<usize>()).collect::<Result<Vec<_>, _>>()?;
    }
    let last_doc = std::env::var("W1_LAST_DOC").is_ok();
    let inject_refused = std::env::var("W1_INJECT_REFUSED").is_ok();
    let mut ws = e.workspace();
    let mut off = TelemetryOff;
    let mut buf: Vec<u64> = Vec::new();
    let mut rng = Rng(seed ^ 0x51AB_0C0D);
    let mut rows = Vec::new();
    let live0 = LIVE.load(R);
    for q in 0..nq {
        let w = widths[q % widths.len()];
        let (c0, b0) = snap();
        let text: String = {
            let d = if last_doc { corp.len() - 1 } else { (rng.next() as usize) % corp.len() };
            let words: Vec<&str> = corp[d].split(' ').collect();
            (0..w)
                .map(|j| if j % 4 == 3 { format!("zqx{}y{}", q, j) } else { words[(rng.next() as usize) % words.len()].to_string() })
                .collect::<Vec<_>>()
                .join(" ")
        };
        let text: String = if inject_refused && q % 7 == 3 {
            String::new()
        } else if inject_refused && q % 11 == 5 {
            (0..33).map(|j| format!("w{}", j)).collect::<Vec<_>>().join(" ")
        } else {
            text
        };
        let (mut cand, mut snap_h, mut pack_h, mut menu_len, mut feat_h, mut inv_h) = (0usize, 0u64, 0u64, 0usize, 0u64, 0u64);
        let mut acq_us = 0.0f64;
        {
            let mut feat: Vec<(u64, f64, Vec<f32>)> = Vec::new();
            let tq0 = std::time::Instant::now();
            let acq_res = e.acquire_score(plan(&text), &mut ws, &mut off);
            acq_us = tq0.elapsed().as_secs_f64() * 1e6;
            if let Ok(scored) = acq_res {
                cand = scored.candidate_count();
                let mut snap = Vec::new();
                scored.candidate_snapshot_into(&mut snap);
                scored.pool_features_into(&mut feat);
                let selected = scored.select_menu(&mut off);
                let packed_out = selected.pack(&[], &[], &mut off);
                let packed = packed_out.packed_ids().to_vec();
                drop(packed_out);
                let mut sb = Vec::new();
                for (id, sc) in &snap {
                    sb.extend_from_slice(&id.to_le_bytes());
                    sb.extend_from_slice(&sc.to_bits().to_le_bytes());
                }
                let mut pb = Vec::new();
                for id in &packed {
                    pb.extend_from_slice(&id.to_le_bytes());
                }
                let mut fb = Vec::new();
                for (id, score, strengths) in &feat {
                    fb.extend_from_slice(&id.to_le_bytes());
                    fb.extend_from_slice(&score.to_bits().to_le_bytes());
                    for g in strengths {
                        fb.extend_from_slice(&g.to_bits().to_le_bytes());
                    }
                }
                let (mut hs, mut hp, mut hf) = (0xcbf29ce484222325u64, 0xcbf29ce484222325u64, 0xcbf29ce484222325u64);
                digest_bytes(&mut hs, &sb);
                digest_bytes(&mut hp, &pb);
                digest_bytes(&mut hf, &fb);
                snap_h = hs;
                pack_h = hp;
                feat_h = hf;
                menu_len = ws.selected_menu().len();
            }
        }
        e.v3_inventory_into(&ws, &mut buf);
        let mut ib = Vec::new();
        for id in &buf {
            ib.extend_from_slice(&id.to_le_bytes());
        }
        let mut hi = 0xcbf29ce484222325u64;
        digest_bytes(&mut hi, &ib);
        inv_h = hi;
        let (c1, b1) = snap();
        let live_now = LIVE.load(R) - base_live;
        let (st, ct) = (ws.w1_storage(), ws.w1_counters()); let sst = ws.w1s_stats();
        rows.push(json!({
            "q": q, "width": w, "acq_us": acq_us, "alloc_calls": c1 - c0, "alloc_bytes": b1 - b0, "live_bytes": live_now, "candidate_count": cand, "snapshot_fnv64": snap_h, "packed_fnv64": pack_h,
            "menu_len": menu_len, "pool_features_fnv64": feat_h, "inventory_fnv64": inv_h, "inventory_len": buf.len(),
            "stride": st.stride, "score_len": st.score_len, "score_capacity": st.score_capacity,
            "ord_len": st.ord_len, "ord_capacity": st.ord_capacity,
            "w1_queries": ct.queries, "w1_width_transitions": ct.width_transitions, "w1_grow_events": ct.grow_events,
            "w1_shrink_events": ct.shrink_events, "w1_init_elements": ct.init_elements, "w1s_checks": sst.checks, "w1s_kind": sst.kind_mismatch, "w1s_occ": sst.occupancy_mismatch, "w1s_score": sst.score_mismatch, "w1s_qual": sst.qual_mismatch,
        }));
    }
    let doc = json!({
        "schema": "genesis_w1.width_schedule/v1",
        "build": std::env::var("OSEL_BUILD_LABEL").unwrap_or_default(),
        "regime": regime, "seed": seed, "docs": ndocs, "queries": nq,
        "widths": widths,
        "live_bytes_baseline": live0,
        "rows": rows,
    });
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
