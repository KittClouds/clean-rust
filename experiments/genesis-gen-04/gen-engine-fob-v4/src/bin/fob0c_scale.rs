//! FOB-0C SCALE-DEV-V01: deterministic synthetic corpus generator and resource-accounted baseline runner.
//! Frozen V3-A (K_R 10) and V3-AB (K_R 24) only. Developmental only; no retrieval-quality claims.
//! Usage: fob0c_scale <out.json> <label> <docs> <tokens_per_doc> <query_groups> <regime> <burst_rate> <id_rate> <queries> <seed> <ceiling_mb>
//! Regimes: mixed | ubiquitous | moderate | rare.  Groups > 32 are generated and preserved but not executed.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::hint::black_box;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::time::Instant;

use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, TelemetryOff, V3Config,
};
use serde_json::json;
use sha2::{Digest, Sha256};

static TRACK: AtomicBool = AtomicBool::new(false);
static CUR: AtomicUsize = AtomicUsize::new(0);
static PEAK: AtomicUsize = AtomicUsize::new(0);
static COUNT: AtomicBool = AtomicBool::new(false);
static CALLS: AtomicU64 = AtomicU64::new(0);
static BYTES: AtomicU64 = AtomicU64::new(0);

struct Alloc;
unsafe impl GlobalAlloc for Alloc {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        if COUNT.load(Ordering::Relaxed) {
            CALLS.fetch_add(1, Ordering::Relaxed);
            BYTES.fetch_add(l.size() as u64, Ordering::Relaxed);
        }
        if TRACK.load(Ordering::Relaxed) {
            let c = CUR.fetch_add(l.size(), Ordering::Relaxed) + l.size();
            PEAK.fetch_max(c, Ordering::Relaxed);
        }
        System.alloc(l)
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        if COUNT.load(Ordering::Relaxed) {
            CALLS.fetch_add(1, Ordering::Relaxed);
            BYTES.fetch_add(l.size() as u64, Ordering::Relaxed);
        }
        if TRACK.load(Ordering::Relaxed) {
            let c = CUR.fetch_add(l.size(), Ordering::Relaxed) + l.size();
            PEAK.fetch_max(c, Ordering::Relaxed);
        }
        System.alloc_zeroed(l)
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, n: usize) -> *mut u8 {
        if COUNT.load(Ordering::Relaxed) {
            CALLS.fetch_add(1, Ordering::Relaxed);
            BYTES.fetch_add(n as u64, Ordering::Relaxed);
        }
        if TRACK.load(Ordering::Relaxed) {
            if n >= l.size() {
                let c = CUR.fetch_add(n - l.size(), Ordering::Relaxed) + (n - l.size());
                PEAK.fetch_max(c, Ordering::Relaxed);
            } else {
                CUR.fetch_sub(l.size() - n, Ordering::Relaxed);
            }
        }
        System.realloc(p, l, n)
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        if TRACK.load(Ordering::Relaxed) {
            CUR.fetch_sub(l.size(), Ordering::Relaxed);
        }
        System.dealloc(p, l)
    }
}
#[global_allocator]
static GLOBAL: Alloc = Alloc;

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
    // base-36 spelling of the term id, prefixed so that tokens are alphanumeric and never numeric-only.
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
        "ubiquitous" => (100f64.powf(u)) as usize, // log-uniform over [1, 100]
        "moderate" => (100.0 * 50f64.powf(u)) as usize, // log-uniform over [100, 5000]
        "rare" => 5_000 + (u * (v - 5_000.0)) as usize,
        _ => (v.powf(u)) as usize, // mixed: log-uniform over [1, V]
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

fn tokens_of(text: &str) -> usize {
    text.split(|c: char| !(c.is_alphanumeric() || c == '_')).filter(|s| !s.is_empty()).count()
}

fn pct(s: &[f64], q: f64) -> f64 {
    if s.is_empty() {
        return f64::NAN;
    }
    s[((s.len() as f64 - 1.0) * q).round() as usize]
}

fn plan(q: &str) -> QueryPlan<'_> {
    QueryPlan {
        query: q,
        pool: CandidatePoolPolicy::ExactLimit(150),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let out = &a[1];
    let label = &a[2];
    let docs: usize = a[3].parse().unwrap();
    let len: usize = a[4].parse().unwrap();
    let groups: usize = a[5].parse().unwrap();
    let regime = a[6].as_str();
    let burst: f64 = a[7].parse().unwrap();
    let id_rate: f64 = a[8].parse().unwrap();
    let nq: usize = a[9].parse().unwrap();
    let seed: u64 = a[10].parse().unwrap();
    let ceiling_mb: f64 = a[11].parse().unwrap();

    // Preflight: estimated index bytes from measured per-posting constants (see findings); abort if over ceiling.
    let est_tokens = docs * len;
    let est_mb = (est_tokens as f64 * 8.0 * 2.5 + docs as f64 * 512.0) / 1.0e6 + (est_tokens as f64 * 9.0) / 1.0e6;
    if est_mb > ceiling_mb {
        let doc = json!({"label": label, "status": "SKIPPED_RESOURCE", "docs": docs, "estimated_peak_mb": est_mb, "ceiling_mb": ceiling_mb});
        fs::write(out, serde_json::to_vec_pretty(&doc).unwrap()).unwrap();
        println!("SKIPPED {label}: estimate {est_mb:.0} MB > ceiling {ceiling_mb} MB");
        return;
    }

    // Corpus generation (build-time memory is the corpus itself; measured separately).
    let (corp, ids_docs) = corpus(docs, len, regime, burst, id_rate, seed);
    let corpus_bytes: usize = corp.iter().map(|s| s.len()).sum();
    let mut hasher = Sha256::new();
    for s in &corp {
        hasher.update(s.as_bytes());
        hasher.update(b"\n");
    }
    let corpus_sha = format!("{:x}", hasher.finalize());
    let total_tokens: usize = corp.iter().map(|s| tokens_of(s)).sum();
    let mut vocab = std::collections::HashSet::new();
    let mut postings = 0usize;
    for s in &corp {
        let mut seen = std::collections::HashSet::new();
        for t in s.split(' ') {
            vocab.insert(t.to_string());
            seen.insert(t.to_string());
        }
        postings += seen.len();
    }
    let qs = queries(&corp, groups, nq, seed);
    let passages: Vec<PassageRecord> = corp
        .into_iter()
        .enumerate()
        .map(|(i, s)| PassageRecord {
            id: i as u64,
            title: String::new(),
            text: s,
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect();
    let executable = groups <= 32;

    let mut arms = serde_json::Map::new();
    for (name, cfg) in [("V3-A", V3Config::v3_a()), ("V3-AB", V3Config::v3_ab())] {
        // Index build: measured time and retained memory, peak during build.
        CUR.store(0, Ordering::SeqCst);
        PEAK.store(0, Ordering::SeqCst);
        TRACK.store(true, Ordering::SeqCst);
        let t0 = Instant::now();
        let engine = GenEngine::build_v3(&passages, true, cfg).expect("build");
        let build_ms = t0.elapsed().as_secs_f64() * 1e3;
        let index_retained = CUR.load(Ordering::SeqCst);
        let build_peak = PEAK.load(Ordering::SeqCst);
        // Workspace memory
        CUR.store(index_retained, Ordering::SeqCst);
        PEAK.store(index_retained, Ordering::SeqCst);
        let mut ws = engine.workspace();
        let ws_retained = CUR.load(Ordering::SeqCst) - index_retained;
        let ws_peak_extra = PEAK.load(Ordering::SeqCst) - index_retained;
        TRACK.store(false, Ordering::SeqCst);

        let mut off = TelemetryOff;
        let mut cold_lat = Vec::new();
        let mut warm_lat = Vec::new();
        let mut counts = serde_json::Map::new();
        if executable {
            // Counts pass with the observation sink (accessibility and stage counts; latency not used here).
            let mut c_touched = 0u64;
            let mut c_eligible = 0u64;
            let mut c_scored = 0u64;
            let mut c_menu = 0u64;
            let mut c_deliv = 0u64;
            // Cold: first query of a fresh workspace.
            let mut cws = engine.workspace();
            let start = Instant::now();
            let _ = engine.run(plan(&qs[0]), &mut cws, &[], &[], &mut off);
            cold_lat.push(start.elapsed().as_secs_f64() * 1e6);
            for q in &qs {
                let start = Instant::now();
                let r = engine.run(plan(q), &mut ws, &[], &[], &mut off);
                if let Ok(o) = &r {
                    black_box(o.packed_ids().len());
                }
                warm_lat.push(start.elapsed().as_secs_f64() * 1e6);
            }
            for _ in 0..3 {
                for q in &qs {
                    let start = Instant::now();
                    let r = engine.run(plan(q), &mut ws, &[], &[], &mut off);
                    if let Ok(o) = &r {
                        black_box(o.packed_ids().len());
                    }
                    warm_lat.push(start.elapsed().as_secs_f64() * 1e6);
                }
            }
            // Steady-state allocation of one warm sweep.
            COUNT.store(true, Ordering::SeqCst);
            CALLS.store(0, Ordering::SeqCst);
            BYTES.store(0, Ordering::SeqCst);
            for q in &qs {
                let r = engine.run(plan(q), &mut ws, &[], &[], &mut off);
                if let Ok(o) = &r {
                    black_box(o.packed_ids().len());
                }
            }
            COUNT.store(false, Ordering::SeqCst);
            let steady_calls = CALLS.load(Ordering::SeqCst);
            let steady_bytes = BYTES.load(Ordering::SeqCst);
            // Accessibility and stage counts through the sink.
            let mut sws = engine.workspace();
            sws.enable_fob_observation(1 << 20);
            for q in &qs {
                if let Ok(scored) = engine.acquire_score(plan(q), &mut sws, &mut off) {
                    let _ = scored;
                }
                if let Some(o) = sws.fob_observation() {
                    c_touched += o.touched_total as u64;
                    c_eligible += o.v3_inventory.len() as u64;
                    c_scored += o.pool_order.len() as u64;
                }
                let deliv = match engine.run(plan(q), &mut sws, &[], &[], &mut off) {
                    Ok(o) => o.packed_ids().len() as u64,
                    Err(_) => 0,
                };
                if let Some(ob) = sws.fob_observation() {
                    c_menu += ob.menu.len() as u64;
                    c_deliv += deliv;
                }
            }
            counts.insert("touched_documents_total".into(), json!(c_touched));
            counts.insert("touched_fraction_of_corpus".into(), json!(c_touched as f64 / (docs * qs.len()) as f64));
            counts.insert("v3_eligible_inventory_total".into(), json!(c_eligible));
            counts.insert("structurally_scored_total".into(), json!(c_scored));
            counts.insert("menu_items_total".into(), json!(c_menu));
            counts.insert("delivered_items_total".into(), json!(c_deliv));
            counts.insert("steady_calls_per_sweep".into(), json!(steady_calls));
            counts.insert("steady_bytes_per_sweep".into(), json!(steady_bytes));
        } else {
            counts.insert("status".into(), json!("generated and preserved; NOT EXECUTED (groups exceed cap-32 reference capacity)"));
        }
        let mut sorted = warm_lat.clone();
        sorted.sort_by(f64::total_cmp);
        arms.insert(
            name.to_string(),
            json!({
                "index_build_ms": build_ms,
                "index_retained_bytes": index_retained,
                "index_build_peak_bytes": build_peak,
                "workspace_retained_bytes": ws_retained,
                "workspace_peak_extra_bytes": ws_peak_extra,
                "cold_first_query_us": cold_lat,
                "warm_p50_us": pct(&sorted, 0.5),
                "warm_p95_us": pct(&sorted, 0.95),
                "warm_p99_us": pct(&sorted, 0.99),
                "warm_samples": sorted.len(),
                "counts": counts,
            }),
        );
    }
    let doc = json!({
        "schema": "fob_v4.scale_dev_run/v1",
        "label": label,
        "status": "EXECUTED",
        "developmental_only": true,
        "corpus": {"docs": docs, "tokens_per_doc_target": len, "total_tokens": total_tokens, "corpus_bytes": corpus_bytes,
                   "vocabulary_distinct_tokens": vocab.len(), "postings_distinct_doc_term": postings,
                   "identifier_docs": ids_docs, "regime": regime, "burst_rate": burst, "identifier_rate": id_rate,
                   "seed": seed, "corpus_sha256": corpus_sha},
        "queries": {"count": nq, "groups": groups, "executed": executable},
        "preflight": {"estimated_peak_mb": est_mb, "ceiling_mb": ceiling_mb},
        "arms": arms,
        "ordinary_retrieval_cost_note": "latency and allocation are measured with tracking off; count pass uses the sink",
    });
    fs::write(out, serde_json::to_vec_pretty(&doc).unwrap()).unwrap();
    println!("{label}: docs={docs} tokens={total_tokens} vocab={} postings={postings} written {out}", vocab.len());
}
