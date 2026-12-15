//! GEN-V4-SCALE-S0-A measurement-only reconciliation of the V4-01B R23 structural work counts.
//!
//! Reads the public API only. It never edits engine state. It reproduces the two historical protocols
//! on R23 (correctness verifier and clean timing harness), each with and without document titles, plus
//! a fresh-workspace-per-query control, and exports per-query, per-arm rows.
//!
//! Variants:
//!   verify_titled        verifier protocol, titles present, bound audit on, persistent workspaces
//!   verify_untitled      verifier protocol, titles blanked (timing-harness corpus), audit on
//!   timing_untitled      timing-harness protocol (warm-up with end_to_end, 5x31 sweeps, rotated arms,
//!                        counting pass), titles blanked, audit off
//!   timing_titled        timing-harness protocol, titles present, audit off
//!   fresh_titled         fresh workspace per query and arm, titles present, audit on
//!   fresh_untitled       fresh workspace per query and arm, titles blanked, audit on
//!
//! Usage: s0_reconcile <out.json>

use std::fs;
use std::hint::black_box;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config,
};
use serde_json::{json, Value};

const ROOT: &str = r"C:\code land\clean-rust";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";
const CANDIDATE_LIMIT: usize = 150;
const ARMS: [&str; 5] = ["A0_V3-A_K_R10", "A1_V3-AB_K_R24", "A2_exhaustive", "A3_competitive_k10", "A4_competitive_k24"];
const REPEATS: usize = 5;
const SWEEPS: usize = 31;

fn load(rel: &str) -> Result<Value> {
    let p = PathBuf::from(ROOT).join(rel);
    let text = fs::read_to_string(&p).with_context(|| format!("read {}", p.display()))?;
    serde_json::from_str(&text).with_context(|| format!("parse {}", p.display()))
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

#[derive(Clone, Debug)]
struct Row {
    qid: String,
    refusal: Option<&'static str>,
    group_count: usize,
    candidate_count: usize,
    pre_cap: usize,
    touched: u64,
    eligible: u64,
    eligible_tier1: u64,
    eligible_tier2: u64,
    admitted: u64,
    snap_len: usize,
    snap_hash: u64,
    cert_evaluated: usize,
    cert_pruned: usize,
    cert_excluded: usize,
    termination: String,
    audit_evaluated: u64,
}

fn fnv(snap: &[(u64, f64)]) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for (id, s) in snap {
        for b in id.to_le_bytes().iter().chain(s.to_bits().to_le_bytes().iter()) {
            h ^= u64::from(*b);
            h = h.wrapping_mul(0x100000001b3);
        }
    }
    h
}

/// Acquire, record every counter this study compares, and return the row. Mirrors the verifier's
/// acquisition exactly (`acquire_score` with the frozen plan), without any telemetry.
fn acquire_row(engine: &GenEngine, ws: &mut QueryWorkspace, qid: &str, text: &str) -> Row {
    let mut off = TelemetryOff;
    let refusal_row = |reason: &'static str| Row {
        qid: qid.to_string(),
        refusal: Some(reason),
        group_count: 0,
        candidate_count: 0,
        pre_cap: 0,
        touched: 0,
        eligible: 0,
        eligible_tier1: 0,
        eligible_tier2: 0,
        admitted: 0,
        snap_len: 0,
        snap_hash: 0,
        cert_evaluated: 0,
        cert_pruned: 0,
        cert_excluded: 0,
        termination: String::new(),
        audit_evaluated: 0,
    };
    let (gc, cc, pre, snap) = match engine.acquire_score(plan(text), ws, &mut off) {
        Err(reason) => return refusal_row(reason),
        Ok(scored) => {
            let gc = scored.group_count();
            let cc = scored.candidate_count();
            let pre = scored.pre_cap_candidate_count();
            let mut snap = Vec::new();
            scored.candidate_snapshot_into(&mut snap);
            (gc, cc, pre, snap)
        }
    };
    let d = engine.v3_diagnostics(ws);
    let cert = ws.competitive_certificate().clone();
    Row {
        qid: qid.to_string(),
        refusal: None,
        group_count: gc,
        candidate_count: cc,
        pre_cap: pre,
        touched: d.touched as u64,
        eligible: d.eligible as u64,
        eligible_tier1: d.eligible_tier1 as u64,
        eligible_tier2: d.eligible_tier2 as u64,
        admitted: d.admitted as u64,
        snap_len: snap.len(),
        snap_hash: fnv(&snap),
        cert_evaluated: cert.evaluated,
        cert_pruned: cert.pruned,
        cert_excluded: cert.excluded,
        termination: format!("{:?}", cert.termination),
        audit_evaluated: ws.bound_audit().evaluated,
    }
}

/// End-to-end path used only by the timing protocol's warm-up and sweeps (menu selection and packing).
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

fn acquire_only(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> usize {
    let mut off = TelemetryOff;
    match engine.acquire_score(plan(text), ws, &mut off) {
        Err(_) => 0,
        Ok(scored) => scored.candidate_count(),
    }
}

struct Engines {
    e_a0: GenEngine,
    e_ab: GenEngine,
    e_full: GenEngine,
}

fn build(passages: &[PassageRecord]) -> Result<Engines> {
    let e_a0 = GenEngine::build_v3(passages, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?;
    let e_ab = GenEngine::build_v3(passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let mut full_cfg = V3Config::v3_ab();
    full_cfg.structural_depth = usize::MAX;
    let e_full = GenEngine::build_v3(passages, true, full_cfg).map_err(anyhow::Error::msg)?;
    Ok(Engines { e_a0, e_ab, e_full })
}

/// Persistent workspace per arm, as both historical harnesses use them.
fn persistent_ws<'a>(e: &'a Engines, audit: bool) -> Vec<(&'a GenEngine, Option<usize>, QueryWorkspace)> {
    let spec: [(&GenEngine, Option<usize>); 5] = [(&e.e_a0, None), (&e.e_ab, None), (&e.e_full, None), (&e.e_full, Some(10)), (&e.e_full, Some(24))];
    spec.iter()
        .map(|(eng, k)| {
            let mut ws = eng.workspace();
            ws.set_bound_audit(audit);
            ws.set_competitive_k(*k);
            (*eng, *k, ws)
        })
        .collect()
}

/// Verifier protocol: for each query, every arm acquires on its persistent workspace in arm order.
fn verify_protocol(passages: &[PassageRecord], qs: &[(String, String)]) -> Result<Vec<Vec<Row>>> {
    let e = build(passages)?;
    let mut arms = persistent_ws(&e, true);
    let mut out: Vec<Vec<Row>> = vec![Vec::new(); 5];
    for (qid, text) in qs {
        for (i, (eng, _k, ws)) in arms.iter_mut().enumerate() {
            out[i].push(acquire_row(*eng, ws, qid, text));
        }
    }
    Ok(out)
}

/// Fresh workspace for every query and arm: removes any cross-query state.
fn fresh_protocol(passages: &[PassageRecord], qs: &[(String, String)]) -> Result<Vec<Vec<Row>>> {
    let e = build(passages)?;
    let mut out: Vec<Vec<Row>> = vec![Vec::new(); 5];
    for (qid, text) in qs {
        for (i, (eng, k)) in [(&e.e_a0, None), (&e.e_ab, None), (&e.e_full, None), (&e.e_full, Some(10)), (&e.e_full, Some(24))]
            .into_iter()
            .enumerate()
        {
            let mut ws = eng.workspace();
            ws.set_bound_audit(true);
            ws.set_competitive_k(k);
            out[i].push(acquire_row(eng, &mut ws, qid, text));
        }
    }
    Ok(out)
}

/// Timing-harness protocol, reproduced statement for statement from `make_timing_bin.py::measure`:
/// cold pass on fresh workspaces, warm-up (acquire + end_to_end on every query per arm), then
/// REPEATS x rotated arms x SWEEPS x queries of acquire + end_to_end, then the counting pass per arm.
/// Only the counting-pass candidate_count is exported per query.
fn timing_protocol(passages: &[PassageRecord], qs: &[(String, String)]) -> Result<Vec<Vec<Row>>> {
    let e = build(passages)?;
    let mut arms = persistent_ws(&e, false);
    let texts: Vec<&str> = qs.iter().map(|(_, t)| t.as_str()).collect();
    // cold pass (fresh workspace, first query) — does not touch the persistent workspaces
    for (eng, k) in [(&e.e_a0, None), (&e.e_ab, None), (&e.e_full, None), (&e.e_full, Some(10)), (&e.e_full, Some(24))] {
        let mut ws = eng.workspace();
        ws.set_competitive_k(k);
        black_box(acquire_only(eng, &mut ws, texts[0]));
    }
    // warm-up
    for (eng, _k, ws) in arms.iter_mut() {
        for q in &texts {
            black_box(acquire_only(*eng, ws, q));
            black_box(end_to_end(*eng, ws, q));
        }
    }
    // timed sweeps (rotated arm order)
    let n_arms = arms.len();
    let mut sink = 0usize;
    for r in 0..REPEATS {
        for j in 0..n_arms {
            let idx = (j + r) % n_arms;
            let (eng, _k, ws) = &mut arms[idx];
            for _ in 0..SWEEPS {
                for q in &texts {
                    let t = Instant::now();
                    sink = sink.wrapping_add(acquire_only(*eng, ws, q));
                    black_box(t.elapsed());
                    let t = Instant::now();
                    sink = sink.wrapping_add(end_to_end(*eng, ws, q));
                    black_box(t.elapsed());
                }
            }
        }
    }
    black_box(sink);
    // counting pass: one per arm, rows exported, acquisition only
    let mut out: Vec<Vec<Row>> = vec![Vec::new(); 5];
    for (i, (eng, _k, ws)) in arms.iter_mut().enumerate() {
        for (qid, text) in qs {
            out[i].push(acquire_row(*eng, ws, qid, text));
        }
    }
    Ok(out)
}

fn totals(rows: &[Vec<Row>]) -> Value {
    let mut m = serde_json::Map::new();
    for (i, arm) in ARMS.iter().enumerate() {
        let cc: usize = rows[i].iter().filter(|r| r.refusal.is_none()).map(|r| r.candidate_count).sum();
        let snap: usize = rows[i].iter().filter(|r| r.refusal.is_none()).map(|r| r.snap_len).sum();
        let ev: usize = rows[i].iter().filter(|r| r.refusal.is_none()).map(|r| r.cert_evaluated).sum();
        let au: u64 = rows[i].iter().filter(|r| r.refusal.is_none()).map(|r| r.audit_evaluated).sum();
        m.insert(
            (*arm).to_string(),
            json!({"candidate_count_sum": cc, "snapshot_len_sum": snap, "cert_evaluated_sum": ev, "audit_evaluated_sum": au}),
        );
    }
    Value::Object(m)
}

fn rows_json(rows: &[Vec<Row>]) -> Value {
    let mut m = serde_json::Map::new();
    for (i, arm) in ARMS.iter().enumerate() {
        let v: Vec<Value> = rows[i]
            .iter()
            .map(|r| {
                json!({
                    "query_id": r.qid, "refusal": r.refusal, "group_count": r.group_count,
                    "candidate_count": r.candidate_count, "pre_cap": r.pre_cap,
                    "touched": r.touched, "eligible": r.eligible, "eligible_tier1": r.eligible_tier1,
                    "eligible_tier2": r.eligible_tier2, "admitted": r.admitted,
                    "snapshot_len": r.snap_len, "snapshot_fnv64": format!("{:016x}", r.snap_hash),
                    "cert_evaluated": r.cert_evaluated, "cert_pruned": r.cert_pruned,
                    "cert_excluded": r.cert_excluded, "termination": r.termination,
                    "audit_evaluated": r.audit_evaluated,
                })
            })
            .collect();
        m.insert((*arm).to_string(), Value::Array(v));
    }
    Value::Object(m)
}

fn main() -> Result<()> {
    let out_path = PathBuf::from(std::env::args().nth(1).context("out path")?);
    let corpus = load(R23_CORPUS)?;
    let qv = load(R23_QUESTIONS)?;
    let docs: Vec<(String, String)> = corpus["docs"]
        .as_array()
        .context("docs")?
        .iter()
        .map(|d| (d["title"].as_str().unwrap_or("").to_string(), d["text"].as_str().unwrap_or("").to_string()))
        .collect();
    let qs: Vec<(String, String)> = qv["questions"]
        .as_array()
        .context("questions")?
        .iter()
        .map(|q| (q["query_id"].as_str().unwrap_or("").to_string(), q["query_text"].as_str().unwrap_or("").to_string()))
        .collect();
    let titled: Vec<PassageRecord> = docs.iter().enumerate().map(|(i, (t, x))| passage(i as u64, t.clone(), x.clone())).collect();
    let untitled: Vec<PassageRecord> = docs.iter().enumerate().map(|(i, (_, x))| passage(i as u64, String::new(), x.clone())).collect();

    let mut variants = serde_json::Map::new();
    let runs: Vec<(&str, Result<Vec<Vec<Row>>>)> = vec![
        ("verify_titled", verify_protocol(&titled, &qs)),
        ("verify_untitled", verify_protocol(&untitled, &qs)),
        ("timing_untitled", timing_protocol(&untitled, &qs)),
        ("timing_titled", timing_protocol(&titled, &qs)),
        ("fresh_titled", fresh_protocol(&titled, &qs)),
        ("fresh_untitled", fresh_protocol(&untitled, &qs)),
    ];
    for (name, res) in runs {
        let rows = res?;
        eprintln!("{name}: done");
        variants.insert(
            name.to_string(),
            json!({"totals": totals(&rows), "per_query": rows_json(&rows)}),
        );
    }
    let doc = json!({
        "schema": "genesis_v4_scale_s0.reconcile/v1",
        "dataset": "R23",
        "queries": qs.len(),
        "docs": docs.len(),
        "classification": "MEASUREMENT_ONLY_DIAGNOSTIC",
        "variants": Value::Object(variants),
    });
    fs::write(&out_path, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out_path.display());
    Ok(())
}
