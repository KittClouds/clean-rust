//! O1 engine-level lifecycle fixture (compact authoritative storage, whole-query fallback).
//!
//! A GEN-ACQ v01 engine (compound fragment credit enabled) produces additive fragment groups for
//! compound queries. The fixture drives one persistent workspace through a mixed sequence and
//! records, per step: retrieval digests, observation digests, storage mode (from counters when the
//! build enables them), and live requested bytes (counting global allocator in this binary only).

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::io::Read;
use std::path::PathBuf;
use std::sync::atomic::{AtomicI64, Ordering::Relaxed};

use anyhow::{Context, Result};
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace,
    TelemetryOff,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const CANDIDATE_LIMIT: usize = 150;

fn sha256_file(path: &std::path::Path) -> Result<(u64, String)> {
    let mut file =
        fs::File::open(path).with_context(|| format!("open identity file {}", path.display()))?;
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
    let executable = std::env::current_exe().context("resolve O1 fixture executable")?;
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

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        LIVE.fetch_add(layout.size() as i64, Relaxed);
        System.alloc(layout)
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        LIVE.fetch_add(layout.size() as i64, Relaxed);
        System.alloc_zeroed(layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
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

const CANDIDATE_LIMIT_DUMMY: usize = 0;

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

fn digest_query(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> ((u64, u64, usize), usize) {
    let mut off = TelemetryOff;
    let scored = match engine.acquire_score(plan(text), ws, &mut off) {
        Ok(s) => s,
        Err(_) => return ((0, 0, 0), 0),
    };
    let cand = scored.candidate_count();
    let mut snap = Vec::new();
    scored.candidate_snapshot_into(&mut snap);
    let selected = scored.select_menu(&mut off);
    let out = selected.pack(&[], &[], &mut off);
    let packed = out.packed_ids().to_vec();
    drop(out);
    let menu_len = ws.selected_menu().len();
    let fnv = |bytes: &mut Vec<u8>| -> u64 {
        let mut h: u64 = 0xcbf29ce484222325;
        for b in bytes.iter() {
            h ^= u64::from(*b);
            h = h.wrapping_mul(0x100000001b3);
        }
        h
    };
    let mut sb = Vec::new();
    for (id, sc) in &snap {
        sb.extend_from_slice(&id.to_le_bytes());
        sb.extend_from_slice(&sc.to_bits().to_le_bytes());
    }
    let mut pb = Vec::new();
    for id in &packed {
        pb.extend_from_slice(&id.to_le_bytes());
    }
    ((fnv(&mut sb), fnv(&mut pb), menu_len), cand)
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

fn fnv_bytes(b: &[u8]) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for x in b {
        h ^= u64::from(*x);
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

#[cfg(feature = "o1_counters")]
fn o1_totals(ws: &QueryWorkspace) -> (u64, u64) {
    let c = ws.o1_counters();
    (c.compact_queries, c.fallback_queries)
}

#[cfg(not(feature = "o1_counters"))]
fn o1_totals(_ws: &QueryWorkspace) -> (u64, u64) {
    (0, 0)
}

fn main() -> Result<()> {
    let out = PathBuf::from(std::env::args().nth(1).context("out path")?);
    let passages = corpus();
    let base_live_before_engine = LIVE.load(Relaxed);
    let engine = GenEngine::build_acq(&passages, true, AcqV01Config::gen_acq_v01()).map_err(anyhow::Error::msg)?;
    let engine_live = LIVE.load(Relaxed) - base_live_before_engine;
    let mut ws = engine.workspace();
    let long: String = (0..4000).map(|i| format!("word{} ", i)).collect();
    let steps: Vec<(&str, String)> = vec![
        ("compact_plain", "data".to_string()),
        ("fallback_compound", "data-source".to_string()),
        ("observe_after_fallback_compound", "data-source".to_string()),
        ("compact_after_fallback", "alpha beta".to_string()),
        ("empty_query", "".to_string()),
        ("fallback_again", "data_source loader".to_string()),
        ("mixed_width", "data-source gamma data".to_string()),
        ("refused_oversize", long),
        ("compact_final", "gamma routing".to_string()),
    ];
    let mut rows = Vec::new();
    let mut baseline_live: Option<i64> = None;
    for (name, q) in steps.iter() {
        let (c0, f0) = o1_totals(&ws);
        let (digest, cand) = digest_query(&engine, &mut ws, q);
        let (c1, f1) = o1_totals(&ws);
        let live = LIVE.load(Relaxed) - base_live_before_engine;
        if name == &"compact_plain" {
            baseline_live = Some(live);
        }
        rows.push(json!({
            "step": name,
            "query": q,
            "candidate_count": cand,
            "snapshot_fnv64": digest.0,
            "packed_fnv64": digest.1,
            "menu_len": digest.2,
            "mode_delta_compact": c1 - c0,
            "mode_delta_fallback": f1 - f0,
            "live_bytes_after_step": live,
        }));
    }
    let doc = json!({
        "schema": "genesis_o1_fixture/v2",
        "build": std::env::var("OSEL_BUILD_LABEL").unwrap_or_default(),
        "build_identity": build_identity()?,
        "build_features": {
            "o1_compact": cfg!(feature = "o1_compact"),
            "o1_shadow": cfg!(feature = "o1_shadow"),
            "o1_counters": cfg!(feature = "o1_counters"),
            "o1_defect_c1": cfg!(feature = "o1_defect_c1"),
            "o1_defect_c2": cfg!(feature = "o1_defect_c2"),
        },
        "engine_construction_live_bytes": engine_live,
        "baseline_live_bytes_after_first_compact_query": baseline_live,
        "steps": rows,
    });
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
