//! GEN-V4-01B verifier. Per query, on the same frozen admitted inventory (K_A = CANDIDATE_LIMIT):
//!   A0  historical V3-A, structural depth 10
//!   A1  historical V3-AB, structural depth 24
//!   A2  exhaustive structural evaluation of the admitted inventory (V3-AB config, depth unbounded)
//!   A3  competitive scalar top-10 over the same inventory
//!   A4  competitive scalar top-24 over the same inventory
//! Records snapshots as f64 bits, the competitive certificate and the per-candidate bound audit.
//! Batteries: R23 (60), S01 (40), CONTROLS (2). Usage: v4_01b_verify <out.json>

use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::BufReader;
use std::path::PathBuf;

use anyhow::{Context, Result};
use gen_engine::competitive::{BoundAudit, CompetitiveCertificate};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config,
};
use serde_json::{json, Value};

const ROOT: &str = r"C:\code land\clean-rust";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";
const S01_CORPUS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const S01_QUERIES: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const CONTROLS: &str = r"experiments\genesis-gen-04\gen-engine-t2a\controls\T2A_CONTROLS_V01.json";
const TOP_K: usize = 24;
const CANDIDATE_LIMIT: usize = 150;
const BYTE_BUDGET: usize = 32_768;
const TOKEN_BUDGET: usize = 1_500;

fn load(rel: &str) -> Result<Value> {
    let p = PathBuf::from(ROOT).join(rel);
    serde_json::from_reader(BufReader::new(File::open(&p).with_context(|| format!("open {}", p.display()))?))
        .with_context(|| format!("parse {}", p.display()))
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: TOP_K,
        budget: DeliveryBudget { items: TOP_K, bytes: BYTE_BUDGET, tokens: Some(TOKEN_BUDGET) },
    }
}

fn passages(docs: &[(String, String, String)]) -> Vec<PassageRecord> {
    docs.iter()
        .enumerate()
        .map(|(i, (_, t, x))| PassageRecord {
            id: i as u64,
            title: t.clone(),
            text: x.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect()
}

fn docs_of(v: &Value) -> Vec<(String, String, String)> {
    v["docs"]
        .as_array()
        .expect("docs")
        .iter()
        .map(|d| {
            (
                d["doc_id"].as_str().unwrap_or("").to_string(),
                d["title"].as_str().unwrap_or("").to_string(),
                d["text"].as_str().unwrap_or("").to_string(),
            )
        })
        .collect()
}

fn queries_of(v: &Value, list: &str, text_key: &str) -> Vec<(String, String)> {
    v[list]
        .as_array()
        .expect("queries")
        .iter()
        .map(|q| (q["query_id"].as_str().unwrap_or("").to_string(), q[text_key].as_str().unwrap_or("").to_string()))
        .collect()
}

/// Acquire and snapshot the scored candidates (external id, f64 score) in pool order.
fn acquire(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> Result<(Vec<(u64, f64)>, usize), &'static str> {
    let mut off = TelemetryOff;
    let scored = engine.acquire_score(plan(text), ws, &mut off)?;
    let gc = scored.group_count();
    let mut snap = Vec::new();
    scored.candidate_snapshot_into(&mut snap);
    Ok((snap, gc))
}

fn snap_json(snap: &[(u64, f64)]) -> Value {
    Value::Array(snap.iter().map(|(id, s)| json!([id, s.to_bits()])).collect())
}

fn cert_json(c: &CompetitiveCertificate) -> Value {
    json!({
        "version": c.version,
        "bound_contract": c.bound_contract,
        "scope": c.scope,
        "comparator": c.comparator,
        "k_requested": c.k_requested,
        "inventory_size": c.inventory_size,
        "evaluated": c.evaluated,
        "pruned": c.pruned,
        "excluded": c.excluded,
        "k_multiplier_bits": c.k_multiplier.to_bits(),
        "kth_exact_bits": c.kth_exact.map(|x| x.to_bits()),
        "max_remaining_upper_bits": c.max_remaining_upper.map(|x| x.to_bits()),
        "tie_boundary_evaluated": c.tie_boundary_evaluated,
        "termination": format!("{:?}", c.termination),
        "bound_violations": c.bound_violations,
        "exact_scalar_topk": c.exact_scalar_topk,
    })
}

fn audit_json(a: &BoundAudit) -> Value {
    json!({
        "evaluated": a.evaluated,
        "violations": a.violations,
        "unsupported": a.unsupported,
        "zero_key": a.zero_key,
        "max_final_over_key": a.max_final_over_key,
        "max_final_over_bound": a.max_final_over_bound,
        "min_slack": a.min_slack,
        "min_positive_key": a.min_positive_key,
    })
}

fn main() -> Result<()> {
    let out_path = PathBuf::from(std::env::args().nth(1).context("out path")?);
    let r23 = load(R23_CORPUS)?;
    let s01 = load(S01_CORPUS)?;
    let ctrl = load(CONTROLS)?;
    let batteries: Vec<(&str, Vec<(String, String, String)>, Vec<(String, String)>)> = vec![
        ("R23", docs_of(&r23), queries_of(&load(R23_QUESTIONS)?, "questions", "query_text")),
        ("S01", docs_of(&s01), queries_of(&load(S01_QUERIES)?, "queries", "query_text")),
        ("CONTROLS", docs_of(&ctrl), queries_of(&ctrl, "queries", "query_text")),
    ];
    let mut result: BTreeMap<String, Vec<Value>> = BTreeMap::new();
    for (name, docs, queries) in &batteries {
        let p = passages(docs);
        let e_a0 = GenEngine::build_v3(&p, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?;
        let e_ab = GenEngine::build_v3(&p, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
        let mut full_cfg = V3Config::v3_ab();
        full_cfg.structural_depth = usize::MAX;
        let e_full = GenEngine::build_v3(&p, true, full_cfg).map_err(anyhow::Error::msg)?;
        let mut ws_a0 = e_a0.workspace();
        let mut ws_ab = e_ab.workspace();
        let mut ws_x = e_full.workspace();
        let mut ws_c10 = e_full.workspace();
        let mut ws_c24 = e_full.workspace();
        ws_a0.set_bound_audit(true);
        ws_ab.set_bound_audit(true);
        ws_x.set_bound_audit(true);
        ws_c10.set_bound_audit(true);
        ws_c10.set_competitive_k(Some(10));
        ws_c24.set_bound_audit(true);
        ws_c24.set_competitive_k(Some(24));
        let mut rows = Vec::new();
        for (qid, text) in queries {
            let a0 = acquire(&e_a0, &mut ws_a0, text);
            let ab = acquire(&e_ab, &mut ws_ab, text);
            let x = acquire(&e_full, &mut ws_x, text);
            let c10 = acquire(&e_full, &mut ws_c10, text);
            let c24 = acquire(&e_full, &mut ws_c24, text);
            let row = match (x, c10, c24, a0, ab) {
                (Ok((xs, gc)), Ok((s10, _)), Ok((s24, _)), Ok((s0, _)), Ok((sab, _))) => {
                    let d = e_full.v3_diagnostics(&ws_x);
                    json!({
                        "battery": name, "query_id": qid, "refusal": Value::Null, "group_count": gc,
                        "inventory": {
                            "touched": d.touched, "eligible": d.eligible,
                            "eligible_tier1": d.eligible_tier1, "eligible_tier2": d.eligible_tier2,
                            "admitted": d.admitted,
                        },
                        "A0": {"snapshot": snap_json(&s0)},
                        "A1": {"snapshot": snap_json(&sab)},
                        "A2": {"snapshot": snap_json(&xs), "audit": audit_json(ws_x.bound_audit()), "cert": cert_json(ws_x.competitive_certificate())},
                        "A3": {"snapshot": snap_json(&s10), "audit": audit_json(ws_c10.bound_audit()), "cert": cert_json(ws_c10.competitive_certificate())},
                        "A4": {"snapshot": snap_json(&s24), "audit": audit_json(ws_c24.bound_audit()), "cert": cert_json(ws_c24.competitive_certificate())},
                    })
                }
                (Err(reason), _, _, _, _) | (_, Err(reason), _, _, _) | (_, _, Err(reason), _, _) => {
                    json!({"battery": name, "query_id": qid, "refusal": reason, "group_count": Value::Null})
                }
                (_, _, _, Err(reason), _) | (_, _, _, _, Err(reason)) => {
                    json!({"battery": name, "query_id": qid, "refusal": reason, "group_count": Value::Null})
                }
            };
            rows.push(row);
        }
        result.insert(name.to_string(), rows);
    }
    let doc = json!({
        "schema": "fob_v4_01b.verify/v1",
        "build": "v4-01b-isolated",
        "budgets": {"items": TOP_K, "bytes": BYTE_BUDGET, "tokens": TOKEN_BUDGET, "candidate_limit": CANDIDATE_LIMIT},
        "batteries": result,
    });
    fs::write(&out_path, serde_json::to_vec(&doc)?)?;
    println!("wrote {}", out_path.display());
    Ok(())
}
