//! O1 lifecycle with observation (compact authoritative storage, whole-query fallback).
//!
//! Engine: V3-AB (continuous admission) over the GEN-ACQ v01 compound configuration, so that the
//! observation path (`v3_inventory_into`, which needs V3 state) and additive fragment groups (which
//! trigger fallback) are both present on the same workspace.
//!
//! Measurement discipline: the measured loop writes only plain numbers into a pre-reserved vector;
//! JSON is built after the loop. The observation output buffer is reserved before the baseline.
//! Live requested bytes come from the counting global allocator in this binary only; gross
//! requested bytes count every allocation request (not net). Schema: genesis_o1_lifecycle/v3.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::io::Read;
use std::path::PathBuf;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering::Relaxed};

use anyhow::{Context, Result};
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace,
    TelemetryOff, V3Config,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const CANDIDATE_LIMIT: usize = 150;

fn sha256_file(path: &std::path::Path) -> Result<(u64, String)> {
    let mut file =
        std::fs::File::open(path).with_context(|| format!("open identity file {}", path.display()))?;
    let bytes = file.metadata()?.len();
    let mut hash = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hash.update(&buf[..n]);
    }
    Ok((bytes, format!("{:x}", hash.finalize())))
}

fn build_identity() -> Result<Value> {
    let executable = std::env::current_exe().context("resolve lifecycle executable")?;
    let (executable_bytes, executable_sha256) = sha256_file(&executable)?;
    Ok(json!({
        "package": env!("CARGO_PKG_NAME"),
        "package_version": env!("CARGO_PKG_VERSION"),
        "executable_path": executable.to_string_lossy().into_owned(),
        "executable_bytes": executable_bytes,
        "executable_sha256": executable_sha256,
        "manifest_sha256": env!("PHOENIX_BUILD_MANIFEST_SHA256"),
        "lockfile_sha256": env!("PHOENIX_BUILD_LOCKFILE_SHA256"),
        "source_tree_sha256": env!("PHOENIX_BUILD_SOURCE_TREE_SHA256"),
        "source_file_count": env!("PHOENIX_BUILD_SOURCE_FILE_COUNT").parse::<usize>()?,
        "target_arch": std::env::consts::ARCH,
        "target_os": std::env::consts::OS,
        "debug_assertions": cfg!(debug_assertions),
    }))
}

struct Counting;
static LIVE: AtomicI64 = AtomicI64::new(0);
static GROSS: AtomicU64 = AtomicU64::new(0);

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        LIVE.fetch_add(layout.size() as i64, Relaxed);
        GROSS.fetch_add(layout.size() as u64, Relaxed);
        System.alloc(layout)
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        LIVE.fetch_add(layout.size() as i64, Relaxed);
        GROSS.fetch_add(layout.size() as u64, Relaxed);
        System.alloc_zeroed(layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        LIVE.fetch_add(new_size as i64 - layout.size() as i64, Relaxed);
        if new_size > layout.size() {
            GROSS.fetch_add((new_size - layout.size()) as u64, Relaxed);
        }
        System.realloc(ptr, layout, new_size)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        LIVE.fetch_sub(layout.size() as i64, Relaxed);
        System.dealloc(ptr, layout)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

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

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn fnv(bytes: &[u8]) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for b in bytes {
        h ^= u64::from(*b);
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

/// Retrieval digests for one query, or None when the engine refuses the query.
fn retrieve(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> Option<((u64, u64, usize), usize)> {
    let mut off = TelemetryOff;
    let scored = engine.acquire_score(plan(text), ws, &mut off).ok()?;
    let cand = scored.candidate_count();
    let mut snap = Vec::new();
    scored.candidate_snapshot_into(&mut snap);
    let selected = scored.select_menu(&mut off);
    let out = selected.pack(&[], &[], &mut off);
    let packed = out.packed_ids().to_vec();
    drop(out);
    let menu_len = ws.selected_menu().len();
    let mut sb = Vec::new();
    for (id, sc) in &snap {
        sb.extend_from_slice(&id.to_le_bytes());
        sb.extend_from_slice(&sc.to_bits().to_le_bytes());
    }
    let mut pb = Vec::new();
    for id in &packed {
        pb.extend_from_slice(&id.to_le_bytes());
    }
    Some(((fnv(&sb), fnv(&pb), menu_len), cand))
}

/// Observation path: `v3_inventory_into` on the current workspace state. Returns (digest, length).
fn observe(engine: &GenEngine, ws: &QueryWorkspace, buf: &mut Vec<u64>) -> (u64, usize) {
    engine.v3_inventory_into(ws, buf);
    let mut h: u64 = 0xcbf29ce484222325;
    for id in buf.iter() {
        for b in id.to_le_bytes() {
            h ^= u64::from(b);
            h = h.wrapping_mul(0x100000001b3);
        }
    }
    (h, buf.len())
}

fn corpus() -> Vec<PassageRecord> {
    let texts = [
        ("Data pipeline", "the data source is clean and the source files are stable"),
        ("Source notes", "source code review of the data loader and the source map"),
        ("Mydata flows", "mydata flows through the pipeline into a dataset archive"),
        ("Alpha beta", "alpha beta gamma delta and the epsilon routing table"),
        ("Gamma rays", "gamma rays and beta decay in the source region"),
        ("Dataset loader", "dataset loader reads data and source records in batches"),
        ("Archive", "archive of data sources kept for audit with source hashes"),
        ("Routing", "routing table for alpha services and gamma workers"),
    ];
    texts.iter().enumerate().map(|(i, (t, x))| passage(i as u64, t.to_string(), x.to_string())).collect()
}

#[cfg(feature = "o1_counters")]
fn o1_counts(ws: &QueryWorkspace) -> [u64; 4] {
    let c = ws.o1_counters();
    [c.compact_queries, c.fallback_queries, c.historical_alloc_events, c.reclaim_events]
}

#[cfg(not(feature = "o1_counters"))]
fn o1_counts(_ws: &QueryWorkspace) -> [u64; 4] {
    [0; 4]
}

/// One measured step, plain numbers only (no allocation inside the measured loop).
#[derive(Clone, Copy, Default)]
struct Rec {
    retrieval_ok: bool,
    candidate_count: usize,
    snap: u64,
    packed: u64,
    menu_len: usize,
    observation_run: bool,
    obs_fnv: u64,
    obs_len: usize,
    obs_gross: u64,
    live_before: i64,
    live_after_query: i64,
    live_after_obs: i64,
    stride: usize,
    score_len: usize,
    score_capacity: usize,
    ord_len: usize,
    ord_capacity: usize,
    counters_before: [u64; 4],
    counters_after_query: [u64; 4],
    counters_after_obs: [u64; 4],
}

fn main() -> Result<()> {
    let out = PathBuf::from(std::env::args().nth(1).context("out path")?);
    let passages = corpus();
    let base = LIVE.load(Relaxed);
    let v3 = V3Config { acq: AcqV01Config::gen_acq_v01(), ..V3Config::v3_ab() };
    let engine = GenEngine::build_v3(&passages, true, v3).map_err(anyhow::Error::msg)?;
    let engine_live = LIVE.load(Relaxed) - base;
    let mut ws = engine.workspace();
    // Pre-reserve everything the measured loop writes to, so the loop itself does not grow buffers.
    let mut obs_buf: Vec<u64> = Vec::with_capacity(passages.len());
    let mut recs: Vec<Rec> = vec![Rec::default(); 16];
    let long: String = (0..4000).map(|i| format!("word{} ", i)).collect();
    // compact -> historical fallback -> observation -> compact, plus boundary steps.
    let steps: Vec<(&str, String, bool)> = vec![
        ("compact_plain", "data".to_string(), true),
        ("fallback_compound", "data-source".to_string(), true),
        ("observe_only_after_fallback", String::new(), false),
        ("compact_after_fallback", "alpha beta".to_string(), true),
        ("empty_query", String::new(), true),
        ("fallback_again", "data_source loader".to_string(), true),
        ("mixed_width", "data-source gamma data".to_string(), true),
        ("refused_oversize", long, true),
        ("compact_final", "gamma routing".to_string(), true),
    ];
    let baseline_live = LIVE.load(Relaxed) - base;
    let mut n = 0usize;
    for (_name, q, retrieve_step) in steps.iter() {
        let r = &mut recs[n];
        r.counters_before = o1_counts(&ws);
        r.live_before = LIVE.load(Relaxed) - base;
        if *retrieve_step {
            if let Some((d, c)) = retrieve(&engine, &mut ws, q) {
                r.retrieval_ok = true;
                r.candidate_count = c;
                r.snap = d.0;
                r.packed = d.1;
                r.menu_len = d.2;
            }
        }
        r.counters_after_query = o1_counts(&ws);
        r.live_after_query = LIVE.load(Relaxed) - base;
        // Observation runs after every successful retrieval, and once more on the fallback workspace.
        r.observation_run = r.retrieval_ok || !*retrieve_step;
        if r.observation_run {
            let g0 = GROSS.load(Relaxed);
            let (h, l) = observe(&engine, &ws, &mut obs_buf);
            r.obs_gross = GROSS.load(Relaxed) - g0;
            r.obs_fnv = h;
            r.obs_len = l;
        }
        r.live_after_obs = LIVE.load(Relaxed) - base;
        let st = ws.w1_storage();
        r.stride = st.stride;
        r.score_len = st.score_len;
        r.score_capacity = st.score_capacity;
        r.ord_len = st.ord_len;
        r.ord_capacity = st.ord_capacity;
        r.counters_after_obs = o1_counts(&ws);
        n += 1;
    }
    let mut rows = Vec::new();
    for (i, (name, q, _)) in steps.iter().enumerate() {
        let r = recs[i];
        rows.push(json!({
            "step": name,
            "query": q,
            "retrieval_ok": r.retrieval_ok,
            "candidate_count": r.candidate_count,
            "snapshot_fnv64": r.snap,
            "packed_fnv64": r.packed,
            "menu_len": r.menu_len,
            "observation_run": r.observation_run,
            "observation_fnv64": r.obs_fnv,
            "observation_len": r.obs_len,
            "observation_gross_requested_bytes": r.obs_gross,
            "live_bytes_before_step": r.live_before,
            "live_bytes_after_query": r.live_after_query,
            "live_bytes_after_observation": r.live_after_obs,
            "storage": {"stride": r.stride, "score_len": r.score_len, "score_capacity": r.score_capacity, "ord_len": r.ord_len, "ord_capacity": r.ord_capacity},
            "counters_before": r.counters_before,
            "counters_after_query": r.counters_after_query,
            "counters_after_observation": r.counters_after_obs,
        }));
    }
    let doc = json!({
        "schema": "genesis_o1_lifecycle/v3",
        "build": std::env::var("OSEL_BUILD_LABEL").unwrap_or_default(),
        "engine": "V3-AB continuous over GEN-ACQ v01 compound configuration",
        "build_identity": build_identity()?,
        "build_features": {
            "o1_compact": cfg!(feature = "o1_compact"),
            "o1_shadow": cfg!(feature = "o1_shadow"),
            "o1_counters": cfg!(feature = "o1_counters"),
        },
        "engine_construction_live_bytes": engine_live,
        "baseline_live_bytes_after_workspace": baseline_live,
        "counter_fields": ["compact_queries", "fallback_queries", "historical_alloc_events", "reclaim_events"],
        "steps": rows,
    });
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
