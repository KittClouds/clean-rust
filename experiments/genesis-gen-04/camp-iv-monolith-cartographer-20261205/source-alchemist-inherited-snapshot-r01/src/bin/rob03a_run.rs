//! ROB-03A native execution harness (read-only observation; no retrieval mathematics changed).
//!
//! Mirrors the ROB-00A census path (`rob00a_census.rs`) with three additions required by ROB-03A:
//! per-query refusal capture (a refused query is a recorded outcome, not a crash), a per-query
//! observation-off / observation-on parity check, and one record per query instead of per pair.
//!
//! Usage:
//!   rob03a_run run <worlds.json> <out.json>
//!
//! Input: {"worlds": [{"world_id": str, "passages": [{"text": str}], "queries": [{"qid": str, "text": str}]}]}
//! Queries run in the order listed, on one workspace per world (shared history, deterministic schedule).
//! Passage id = index within its world.

use std::fs;
use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config};
use serde_json::{json, Value};

const CANDIDATE_LIMIT: usize = 150;

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

#[derive(Debug, Default, PartialEq)]
struct Outcome {
    refusal: Option<String>,
    group_count: usize,
    touched: Vec<(u64, u32)>,
    scored: Vec<(u64, u64, u8)>,
    inventory: Vec<u64>,
    selected: Vec<u64>,
    menu: Vec<u64>,
    delivered: Vec<u64>,
}

fn run_query(e: &GenEngine, ws: &mut QueryWorkspace, query: &str, observe: bool) -> Outcome {
    let mut off = TelemetryOff;
    let mut out = Outcome::default();
    let scored = match e.acquire_score(plan(query), ws, &mut off) {
        Ok(s) => s,
        Err(msg) => {
            out.refusal = Some(msg.to_string());
            return out;
        }
    };
    if observe {
        out.group_count = scored.group_count();
        let mut tiers = Vec::new();
        scored.candidate_tiers_into(&mut tiers);
        out.scored = tiers.iter().map(|&(ext, s, t)| (ext, s.to_bits(), t)).collect();
        let mut cov = Vec::new();
        scored.touched_coverage_into(&mut cov);
        out.touched = cov.iter().map(|&(ext, c)| (ext, c.to_bits())).collect();
    }
    let sel = scored.select_menu(&mut off);
    let packed = sel.pack(&[], &[], &mut off);
    out.menu = packed.menu_ids().to_vec();
    out.delivered = packed.packed_ids().to_vec();
    drop(packed);
    if observe {
        let mut inv = Vec::new();
        e.v3_inventory_into(ws, &mut inv);
        out.inventory = inv;
        let mut selv = Vec::new();
        e.v3_selected_into(ws, &mut selv);
        out.selected = selv;
    }
    out
}

fn build_world(world: &Value) -> Result<GenEngine> {
    let passages: Vec<PassageRecord> = world["passages"]
        .as_array()
        .context("passages")?
        .iter()
        .enumerate()
        .map(|(i, p)| -> Result<PassageRecord> {
            Ok(PassageRecord {
                id: i as u64,
                title: String::new(),
                text: p["text"].as_str().context("text")?.to_string(),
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

fn run(worlds: &[Value], fresh: bool) -> Result<Vec<Value>> {
    let mut records = Vec::new();
    for world in worlds {
        let wid = world["world_id"].as_str().context("world_id")?;
        let e = build_world(world)?;
        let mut ws = e.workspace();
        let mut ws_off = e.workspace();
        for q in world["queries"].as_array().context("queries")? {
            let qid = q["qid"].as_str().context("qid")?;
            let text = q["text"].as_str().context("text")?;
            // fresh: every query gets a new workspace (isolation arm); shared: one workspace per world
            // in listed order (history arm).
            if fresh {
                ws = e.workspace();
                ws_off = e.workspace();
            }
            let on = run_query(&e, &mut ws, text, true);
            // Parity gate: observation-off on a separate workspace must reproduce delivery exactly.
            let off = run_query(&e, &mut ws_off, text, false);
            let parity_ok = on.refusal == off.refusal && on.menu == off.menu && on.delivered == off.delivered;
            records.push(json!({
                "world": wid, "qid": qid,
                "refusal": on.refusal,
                "group_count": on.group_count,
                "touched": on.touched.iter().map(|x| json!([x.0, x.1])).collect::<Vec<_>>(),
                "scored": on.scored.iter().map(|x| json!([x.0, x.1, x.2])).collect::<Vec<_>>(),
                "inventory": on.inventory,
                "selected": on.selected,
                "menu": on.menu,
                "delivered": on.delivered,
                "parity_obs_on_off": parity_ok,
            }));
        }
    }
    Ok(records)
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    if a.len() != 4 || a[0] != "run" || (a[1] != "fresh" && a[1] != "shared") {
        bail!("usage: rob03a_run run fresh|shared <worlds.json> <out.json>");
    }
    let fresh = a[1] == "fresh";
    let input = PathBuf::from(&a[2]);
    let out = PathBuf::from(&a[3]);
    let doc: Value = serde_json::from_slice(&fs::read(&input)?)?;
    let worlds = doc["worlds"].as_array().context("worlds")?.clone();
    let records = run(&worlds, fresh)?;
    let mismatches = records.iter().filter(|r| r["parity_obs_on_off"] == json!(false)).count();
    let result = json!({"schema": "rob03a.native_run/v1", "mode": a[1], "queries": records.len(), "parity_mismatches": mismatches, "records": records});
    fs::write(&out, serde_json::to_vec(&result)?)?;
    println!("queries {} parity_mismatches {} wrote {}", records.len(), mismatches, out.display());
    Ok(())
}
