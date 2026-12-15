//! GEN-V4-01B clean timing harness (no observation hooks; audit and override off).
//! Arms: A0 V3-A, A1 V3-AB, A2 exhaustive, A3 competitive top-10, A4 competitive top-24, on one frozen
//! admitted inventory per query. Protocol follows the FOB measurement plan: 5 repeats, rotated arm order,
//! 31 timed sweeps per repeat, warm p50/p95/p99 over all timed query samples, cold first-query per arm,
//! counting-allocator calls and bytes per steady sweep. SINGLE_HOST_DESCRIPTIVE.
//! Usage:
//!   v4_01b_timing r23 <out.json>
//!   v4_01b_timing scale <label> <docs> <tokens_per_doc> <groups> <regime> <burst> <id_rate> <queries> <seed> <out.json>

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs::{self, File};
use std::hint::black_box;
use std::io::BufReader;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config,
};
use serde_json::{json, Value};

static COUNTING: AtomicBool = AtomicBool::new(false);
static CALLS: AtomicU64 = AtomicU64::new(0);
static BYTES: AtomicU64 = AtomicU64::new(0);

struct Counting;
unsafe impl GlobalAlloc for Counting {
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
    unsafe fn realloc(&self, p: *mut u8, l: Layout, new_size: usize) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            CALLS.fetch_add(1, Ordering::Relaxed);
            BYTES.fetch_add(new_size as u64, Ordering::Relaxed);
        }
        System.realloc(p, l, new_size)
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        System.dealloc(p, l)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

const CANDIDATE_LIMIT: usize = 150;
const REPEATS: usize = 5;
const SWEEPS: usize = 31;

// ---- generator (verbatim from fob-v4/fob0c_scale.rs) ----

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


// ---- measurement ----

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn passage(id: u64, text: String) -> PassageRecord {
    PassageRecord {
        id,
        title: String::new(),
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

struct Arm<'a> {
    name: &'static str,
    engine: &'a GenEngine,
    k: Option<usize>,
    ws: QueryWorkspace,
}

impl<'a> Arm<'a> {
    fn fresh(&self) -> QueryWorkspace {
        let mut ws = self.engine.workspace();
        ws.set_competitive_k(self.k);
        ws
    }
}

/// Acquisition only: returns the number of structurally scored candidates.
fn acquire_only(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> usize {
    let mut off = TelemetryOff;
    match engine.acquire_score(plan(text), ws, &mut off) {
        Err(_) => 0,
        Ok(scored) => scored.candidate_count(),
    }
}

/// End-to-end: acquisition, menu selection and packing on each arm's own scored pool.
fn end_to_end(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> usize {
    let mut off = TelemetryOff;
    match engine.acquire_score(plan(text), ws, &mut off) {
        Err(_) => 0,
        Ok(scored) => {
            let selected = scored.select_menu(&mut off);
            let out = selected.pack(&[], &[], &mut off);
            out.packed_ids().len()
        }
    }
}

fn pct(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return f64::NAN;
    }
    sorted[((sorted.len() as f64 - 1.0) * q).round() as usize]
}

fn summarize(mut v: Vec<f64>) -> Value {
    v.sort_by(|a, b| a.partial_cmp(b).unwrap());
    json!({"n": v.len(), "p50_us": pct(&v, 0.50), "p95_us": pct(&v, 0.95), "p99_us": pct(&v, 0.99),
           "mean_us": v.iter().sum::<f64>() / v.len().max(1) as f64})
}

fn measure(arms: &mut [Arm<'_>], qs: &[String]) -> Value {
    let n_arms = arms.len();
    // cold: first query on a fresh workspace, per arm, measured before any warm-up
    let mut cold = vec![0.0f64; n_arms];
    for (i, arm) in arms.iter().enumerate() {
        let mut ws = arm.fresh();
        let t = Instant::now();
        black_box(acquire_only(arm.engine, &mut ws, &qs[0]));
        cold[i] = t.elapsed().as_secs_f64() * 1e6;
    }
    // warm-up on the persistent workspaces
    for arm in arms.iter_mut() {
        for q in qs {
            black_box(acquire_only(arm.engine, &mut arm.ws, q));
            black_box(end_to_end(arm.engine, &mut arm.ws, q));
        }
    }
    let mut acq_samples: Vec<Vec<f64>> = vec![Vec::new(); n_arms];
    let mut e2e_samples: Vec<Vec<f64>> = vec![Vec::new(); n_arms];
    let mut acq_rep_p50: Vec<Vec<f64>> = vec![Vec::new(); n_arms];
    let mut e2e_rep_p50: Vec<Vec<f64>> = vec![Vec::new(); n_arms];
    for r in 0..REPEATS {
        for j in 0..n_arms {
            let idx = (j + r) % n_arms;
            let arm = &mut arms[idx];
            let mut acq_rep = Vec::new();
            let mut e2e_rep = Vec::new();
            for _ in 0..SWEEPS {
                for q in qs {
                    let t = Instant::now();
                    black_box(acquire_only(arm.engine, &mut arm.ws, q));
                    acq_rep.push(t.elapsed().as_secs_f64() * 1e6);
                    let t = Instant::now();
                    black_box(end_to_end(arm.engine, &mut arm.ws, q));
                    e2e_rep.push(t.elapsed().as_secs_f64() * 1e6);
                }
            }
            acq_rep_p50[idx].push(pct(&sorted(&acq_rep), 0.5));
            e2e_rep_p50[idx].push(pct(&sorted(&e2e_rep), 0.5));
            acq_samples[idx].extend(acq_rep);
            e2e_samples[idx].extend(e2e_rep);
        }
    }
    // counting pass (one steady sweep per arm, after timing) and structural-work accounting
    let mut out_arms = Vec::new();
    for (i, arm) in arms.iter_mut().enumerate() {
        let mut scored_total = 0usize;
        for q in qs {
            scored_total += acquire_only(arm.engine, &mut arm.ws, q);
        }
        CALLS.store(0, Ordering::SeqCst);
        BYTES.store(0, Ordering::SeqCst);
        COUNTING.store(true, Ordering::SeqCst);
        for q in qs {
            black_box(acquire_only(arm.engine, &mut arm.ws, q));
        }
        COUNTING.store(false, Ordering::SeqCst);
        let calls = CALLS.load(Ordering::SeqCst);
        let bytes = BYTES.load(Ordering::SeqCst);
        let cert = arm.ws.competitive_certificate().clone();
        out_arms.push(json!({
            "arm": arm.name,
            "competitive_k": arm.k,
            "cold_first_query_us": cold[i],
            "acquire": summarize(std::mem::take(&mut acq_samples[i])),
            "acquire_repeat_p50_us": acq_rep_p50[i],
            "end_to_end": summarize(std::mem::take(&mut e2e_samples[i])),
            "end_to_end_repeat_p50_us": e2e_rep_p50[i],
            "steady_alloc_calls_per_sweep": calls,
            "steady_alloc_bytes_per_sweep": bytes,
            "structurally_scored_per_sweep": scored_total,
            "last_query_pruned": cert.pruned,
            "last_query_termination": format!("{:?}", cert.termination),
        }));
    }
    json!({"repeats": REPEATS, "sweeps_per_repeat": SWEEPS, "queries": qs.len(), "arm_order": "rotated per repeat", "arms": out_arms})
}

fn sorted(v: &[f64]) -> Vec<f64> {
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.partial_cmp(b).unwrap());
    s
}

fn build_arms(passages: &[PassageRecord]) -> Result<(GenEngine, GenEngine, GenEngine)> {
    let e_a0 = GenEngine::build_v3(passages, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?;
    let e_ab = GenEngine::build_v3(passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let mut full_cfg = V3Config::v3_ab();
    full_cfg.structural_depth = usize::MAX;
    let e_full = GenEngine::build_v3(passages, true, full_cfg).map_err(anyhow::Error::msg)?;
    Ok((e_a0, e_ab, e_full))
}

fn run_timing(passages: &[PassageRecord], qs: &[String]) -> Result<Value> {
    let (e_a0, e_ab, e_full) = build_arms(passages)?;
    let mut arms = vec![
        Arm { name: "A0_V3-A_K_R10", engine: &e_a0, k: None, ws: e_a0.workspace() },
        Arm { name: "A1_V3-AB_K_R24", engine: &e_ab, k: None, ws: e_ab.workspace() },
        Arm { name: "A2_exhaustive", engine: &e_full, k: None, ws: e_full.workspace() },
        Arm { name: "A3_competitive_k10", engine: &e_full, k: Some(10), ws: e_full.workspace() },
        Arm { name: "A4_competitive_k24", engine: &e_full, k: Some(24), ws: e_full.workspace() },
    ];
    for arm in arms.iter_mut() {
        arm.ws.set_competitive_k(arm.k);
    }
    Ok(measure(&mut arms, qs))
}

fn load(rel: &str) -> Result<Value> {
    let p = PathBuf::from(r"C:\code land\clean-rust").join(rel);
    serde_json::from_reader(BufReader::new(File::open(&p).with_context(|| format!("open {}", p.display()))?))
        .with_context(|| format!("parse {}", p.display()))
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    match a.first().map(String::as_str) {
        Some("r23") => {
            let out = PathBuf::from(a.get(1).context("out")?);
            let r23 = load(r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json")?;
            let qv = load(r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json")?;
            let passages: Vec<PassageRecord> = r23["docs"]
                .as_array()
                .context("docs")?
                .iter()
                .enumerate()
                .map(|(i, d)| passage(i as u64, d["text"].as_str().unwrap_or("").to_string()))
                .collect();
            let qs: Vec<String> = qv["questions"]
                .as_array()
                .context("questions")?
                .iter()
                .map(|q| q["query_text"].as_str().unwrap_or("").to_string())
                .collect();
            let result = run_timing(&passages, &qs)?;
            let doc = json!({"schema": "fob_v4_01b.timing/v1", "dataset": "R23", "classification": "SINGLE_HOST_DESCRIPTIVE", "timing": result});
            fs::write(&out, serde_json::to_vec(&doc)?)?;
            println!("wrote {}", out.display());
            Ok(())
        }
        Some("scale") => {
            if a.len() != 11 {
                bail!("usage: scale <label> <docs> <tokens> <groups> <regime> <burst> <id_rate> <queries> <seed> <out>");
            }
            let docs: usize = a[2].parse()?;
            let len: usize = a[3].parse()?;
            let groups: usize = a[4].parse()?;
            let regime = a[5].as_str();
            let burst: f64 = a[6].parse()?;
            let id_rate: f64 = a[7].parse()?;
            let nq: usize = a[8].parse()?;
            let seed: u64 = a[9].parse()?;
            let out = PathBuf::from(&a[10]);
            let (corp, _ids) = corpus(docs, len, regime, burst, id_rate, seed);
            let qs = queries(&corp, groups, nq, seed);
            let passages: Vec<PassageRecord> = corp.into_iter().enumerate().map(|(i, s)| passage(i as u64, s)).collect();
            let result = run_timing(&passages, &qs)?;
            let doc = json!({"schema": "fob_v4_01b.timing/v1", "dataset": a[1], "classification": "SINGLE_HOST_DESCRIPTIVE",
                             "corpus": {"docs": docs, "tokens_per_doc": len, "regime": regime, "burst_rate": burst,
                                        "identifier_rate": id_rate, "seed": seed, "groups": groups},
                             "timing": result});
            fs::write(&out, serde_json::to_vec(&doc)?)?;
            println!("wrote {}", out.display());
            Ok(())
        }
        _ => bail!("usage: v4_01b_timing r23 <out> | scale ..."),
    }
}
