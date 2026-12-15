//! RG01 native census runner: counting allocator, monotonic timers, stage observation and parity.
//!
//! PREPARATION BUILD. This binary is compiled and frozen; it is not executed by this work.
//! Census execution requires separate owner authorisation (see the readiness receipt).
//!
//! Configuration is the historical ROB-03A native binding (verified in gen-engine-scale-w1):
//!   GenEngine::build_v3(passages, multi_field = true, V3Config::v3_ab())
//!   CandidatePoolPolicy::ExactLimit(150); menu_depth 24;
//!   DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) }.
//!   Raw query-token refusal (> 32 raw tokens) is the engine's own QueryTooLarge boundary.
//!
//! Passes (each runs the 96 development formulations exactly once; no retries):
//!   A  uninstrumented: no stage observation; delivery identities recorded.
//!   B  deterministic repeat of A: identical schedule, identical outputs required.
//!   C  instrumented: stage observation on; delivery identities must equal A.
//! The counting allocator is part of this binary in every pass (constant overhead, disclosed).
//! Pass C reports allocator and stage data; Passes A and B do not read stage observations.
//!
//! Usage:
//!   census_run pass <A|B|C> <runtime_packet.json> <out.json>
//!   census_run compare <A.json> <B.json> <C.json>

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config};
use serde_json::{json, Value};

const CANDIDATE_LIMIT: usize = 150;
const SCHEMA: &str = "census_run.pass/v02";

// ---------------------------------------------------------------------------------------------
// Counting allocator (constant overhead in every pass; disclosed).
// ---------------------------------------------------------------------------------------------

struct CountingAlloc;

static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
static LIVE_BYTES: AtomicI64 = AtomicI64::new(0);
static PEAK_BYTES: AtomicI64 = AtomicI64::new(0);

unsafe impl GlobalAlloc for CountingAlloc {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let p = System.alloc(layout);
        if !p.is_null() {
            let sz = layout.size() as i64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(sz as u64, Ordering::Relaxed);
            let live = LIVE_BYTES.fetch_add(sz, Ordering::Relaxed) + sz;
            PEAK_BYTES.fetch_max(live, Ordering::Relaxed);
        }
        p
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        LIVE_BYTES.fetch_sub(layout.size() as i64, Ordering::Relaxed);
        System.dealloc(ptr, layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let p = System.realloc(ptr, layout, new_size);
        if !p.is_null() {
            let delta = new_size as i64 - layout.size() as i64;
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            if delta > 0 {
                ALLOC_BYTES.fetch_add(delta as u64, Ordering::Relaxed);
            }
            let live = LIVE_BYTES.fetch_add(delta, Ordering::Relaxed) + delta;
            PEAK_BYTES.fetch_max(live, Ordering::Relaxed);
        }
        p
    }
}

#[global_allocator]
static GLOBAL: CountingAlloc = CountingAlloc;

fn alloc_snapshot() -> Value {
    json!({
        "alloc_calls": ALLOC_CALLS.load(Ordering::Relaxed),
        "alloc_bytes_cumulative": ALLOC_BYTES.load(Ordering::Relaxed),
        "live_bytes": LIVE_BYTES.load(Ordering::Relaxed),
        "peak_live_bytes_since_start": PEAK_BYTES.load(Ordering::Relaxed),
        "private_or_resident_memory": "UNAVAILABLE (no platform memory query in this build)",
    })
}

// ---------------------------------------------------------------------------------------------
// Query plan and per-query observation.
// ---------------------------------------------------------------------------------------------

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

struct QueryResult {
    refusal: Option<String>,
    group_count: usize,
    touched: Vec<(u64, u32)>,
    scored: Vec<(u64, u64, u8)>,
    inventory: Vec<u64>,
    selected: Vec<u64>,
    menu: Vec<u64>,
    delivered: Vec<u64>,
    ns_acquire: u128,
    ns_observe: u128,
    ns_select_pack: u128,
}

fn run_query(e: &GenEngine, ws: &mut QueryWorkspace, query: &str, observe: bool) -> QueryResult {
    let mut off = TelemetryOff;
    let mut out = QueryResult {
        refusal: None,
        group_count: 0,
        touched: Vec::new(),
        scored: Vec::new(),
        inventory: Vec::new(),
        selected: Vec::new(),
        menu: Vec::new(),
        delivered: Vec::new(),
        ns_acquire: 0,
        ns_observe: 0,
        ns_select_pack: 0,
    };
    let t0 = Instant::now();
    let scored = match e.acquire_score(plan(query), ws, &mut off) {
        Ok(s) => s,
        Err(msg) => {
            out.refusal = Some(msg.to_string());
            out.ns_acquire = t0.elapsed().as_nanos();
            return out;
        }
    };
    out.ns_acquire = t0.elapsed().as_nanos();
    if observe {
        let t1 = Instant::now();
        out.group_count = scored.group_count();
        let mut tiers = Vec::new();
        scored.candidate_tiers_into(&mut tiers);
        out.scored = tiers.iter().map(|&(ext, s, t)| (ext, s.to_bits(), t)).collect();
        let mut cov = Vec::new();
        scored.touched_coverage_into(&mut cov);
        out.touched = cov.iter().map(|&(ext, c)| (ext, c.to_bits())).collect();
        out.ns_observe += t1.elapsed().as_nanos();
    }
    let t2 = Instant::now();
    let sel = scored.select_menu(&mut off);
    let packed = sel.pack(&[], &[], &mut off);
    out.menu = packed.menu_ids().to_vec();
    out.delivered = packed.packed_ids().to_vec();
    drop(packed);
    out.ns_select_pack = t2.elapsed().as_nanos();
    if observe {
        let t3 = Instant::now();
        let mut inv = Vec::new();
        e.v3_inventory_into(ws, &mut inv);
        out.inventory = inv;
        let mut selv = Vec::new();
        e.v3_selected_into(ws, &mut selv);
        out.selected = selv;
        out.ns_observe += t3.elapsed().as_nanos();
    }
    out
}

// ---------------------------------------------------------------------------------------------
// Pass execution.
// ---------------------------------------------------------------------------------------------

fn build_root(root: &Value) -> Result<GenEngine> {
    let passages: Vec<PassageRecord> = root["windows"]
        .as_array()
        .context("windows")?
        .iter()
        .enumerate()
        .map(|(i, w)| -> Result<PassageRecord> {
            Ok(PassageRecord {
                id: i as u64,
                title: String::new(),
                text: w["text"].as_str().context("text")?.to_string(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            })
        })
        .collect::<Result<Vec<_>>>()?;
    GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)
}

fn run_pass(pass: &str, packet_path: &PathBuf) -> Result<Value> {
    ensure!(matches!(pass, "A" | "B" | "C"), "pass must be A, B or C");
    let observe = pass == "C";
    let bytes = fs::read(packet_path)?;
    let packet: Value = serde_json::from_slice(&bytes)?;
    let roots = packet["roots"].as_array().context("roots")?;
    let forms = packet["formulations"].as_array().context("formulations")?;

    let mut records: Vec<Value> = Vec::new();
    let mut build_records: Vec<Value> = Vec::new();
    let mut invocations = 0usize;
    let wall0 = Instant::now();
    let snap_start = alloc_snapshot();

    for root in roots {
        let rid = root["root_id"].as_str().context("root_id")?;
        let before = alloc_snapshot();
        let tb = Instant::now();
        let e = build_root(root)?;
        let build_ns = tb.elapsed().as_nanos();
        let after = alloc_snapshot();
        build_records.push(json!({"root": rid, "build_ns": build_ns, "alloc_before": before, "alloc_after": after}));

        let mut ws = e.workspace();
        for f in forms.iter().filter(|f| f["root"].as_str() == Some(rid)) {
            let qid = format!("{}#{}", f["need_id"].as_str().unwrap_or(""), f["formulation"]);
            let text = f["text"].as_str().context("text")?;
            invocations += 1;
            ensure!(invocations <= 288, "invocation ceiling exceeded");
            let r = run_query(&e, &mut ws, text, observe);
            records.push(json!({
                "qid": qid,
                "root": rid,
                "refusal": r.refusal,
                "group_count": r.group_count,
                "touched": r.touched.iter().map(|x| json!([x.0, x.1])).collect::<Vec<_>>(),
                "scored": r.scored.iter().map(|x| json!([x.0, x.1, x.2])).collect::<Vec<_>>(),
                "inventory": r.inventory,
                "selected": r.selected,
                "menu": r.menu,
                "delivered": r.delivered,
                "ns_acquire": r.ns_acquire.to_string(),
                "ns_observe": r.ns_observe.to_string(),
                "ns_select_pack": r.ns_select_pack.to_string(),
            }));
        }
    }

    let wall_ns = wall0.elapsed().as_nanos();
    let snap_end = alloc_snapshot();
    ensure!(invocations == 96, "pass must run exactly 96 invocations, ran {invocations}");

    Ok(json!({
        "schema": SCHEMA,
        "pass": pass,
        "observation_on": observe,
        "invocations": invocations,
        "wall_ns_total": wall_ns.to_string(),
        "alloc_start": snap_start,
        "alloc_end": snap_end,
        "builds": build_records,
        "queries": records,
        "resource_unavailable": ["private_or_resident_memory", "posting_visits", "per_token_identities"],
    }))
}

// ---------------------------------------------------------------------------------------------
// Output-parity contract.
// ---------------------------------------------------------------------------------------------

fn delivery_key(q: &Value) -> Value {
    json!({
        "qid": q["qid"],
        "refusal": q["refusal"],
        "menu": q["menu"],
        "delivered": q["delivered"],
    })
}

fn compare(a: &Value, b: &Value, c: &Value) -> Value {
    let qa = a["queries"].as_array().cloned().unwrap_or_default();
    let qb = b["queries"].as_array().cloned().unwrap_or_default();
    let qc = c["queries"].as_array().cloned().unwrap_or_default();
    let ab_mismatch = qa.iter().zip(qb.iter()).filter(|(x, y)| delivery_key(x) != delivery_key(y)).count();
    let ac_mismatch = qa.iter().zip(qc.iter()).filter(|(x, y)| delivery_key(x) != delivery_key(y)).count();
    let counts_ok = qa.len() == 96 && qb.len() == 96 && qc.len() == 96;
    let ids_aligned = qa.iter().zip(qc.iter()).all(|(x, y)| x["qid"] == y["qid"]);
    json!({
        "schema": "census_run.parity/v02",
        "counts": {"A": qa.len(), "B": qb.len(), "C": qc.len()},
        "counts_ok_96_each": counts_ok,
        "qid_alignment_A_C": ids_aligned,
        "A_vs_B_delivery_mismatches": ab_mismatch,
        "A_vs_C_delivery_mismatches": ac_mismatch,
        "parity_ok": counts_ok && ids_aligned && ab_mismatch == 0 && ac_mismatch == 0,
        "compared_fields": ["qid", "refusal", "menu", "delivered"],
        "stage_fields_only_in": "C",
    })
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(|s| s.as_str()) {
        Some("pass") if args.len() == 4 => {
            let out = run_pass(&args[1], &PathBuf::from(&args[2]))?;
            fs::write(&args[3], serde_json::to_vec_pretty(&out)?)?;
            println!("pass {} invocations {} wrote {}", args[1], out["invocations"], args[3]);
            Ok(())
        }
        Some("compare") if args.len() == 4 => {
            let load = |p: &str| -> Result<Value> { Ok(serde_json::from_slice(&fs::read(p)?)?) };
            let res = compare(&load(&args[1])?, &load(&args[2])?, &load(&args[3])?);
            println!("{}", serde_json::to_string_pretty(&res)?);
            Ok(())
        }
        _ => bail!("usage: census_run pass <A|B|C> <runtime_packet.json> <out.json> | census_run compare <A> <B> <C>"),
    }
}
