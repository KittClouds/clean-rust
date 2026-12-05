//! ROB-00A observation harness (read-only). For every (query, passage) pair of a world set, records the
//! observations the W1-H parent exports through its public, read-only accessors. No retrieval mathematics
//! is changed: observation extraction only reads workspace state after each query stage.
//!
//! Usage:
//!   rob00a_census census <worlds.json> <out.json>   observation table, observation-on
//!   rob00a_census parity <worlds.json> <out.json>   observation-off vs observation-on parity gate
//!
//! Passage id = index within its world. External ids never enter any observation (see the contract).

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

/// Per-query owned result of one full query, with or without observation extraction.
#[derive(Default, Debug, PartialEq)]
struct QueryObs {
    group_count: usize,
    /// (ext, score_bits, tier) for scored candidates.
    scored: Vec<(u64, u64, u8)>,
    /// ext -> per-group winner strengths, as f32 bit patterns.
    strengths: Vec<(u64, Vec<u32>)>,
    /// ext -> coverage bits, for touched documents.
    touched: Vec<(u64, u32)>,
    /// ext -> per-group winner positions (V2 export): (group, ns code, term id, occurrences).
    positions: Vec<(u64, Vec<(usize, u8, u32, Vec<(u16, u32, u16)>)>)>,
    inventory: Vec<u64>,
    selected: Vec<u64>,
    menu: Vec<u64>,
    delivered: Vec<u64>,
}

fn run_query(e: &GenEngine, ws: &mut QueryWorkspace, query: &str, observe: bool) -> Result<QueryObs> {
    let mut off = TelemetryOff;
    let mut out = QueryObs::default();
    let scored = e.acquire_score(plan(query), ws, &mut off).map_err(anyhow::Error::msg)?;
    if observe {
        out.group_count = scored.group_count();
        let mut tiers = Vec::new();
        scored.candidate_tiers_into(&mut tiers);
        out.scored = tiers.iter().map(|&(ext, s, t)| (ext, s.to_bits(), t)).collect();
        let mut feats = Vec::new();
        scored.pool_features_into(&mut feats);
        out.strengths = feats
            .into_iter()
            .map(|(ext, _s, v)| (ext, v.iter().map(|x| x.to_bits()).collect()))
            .collect();
        let mut cov = Vec::new();
        scored.touched_coverage_into(&mut cov);
        out.touched = cov.iter().map(|&(ext, c)| (ext, c.to_bits())).collect();
        scored.winner_positions_into(&mut out.positions);
    }
    let sel = scored.select_menu(&mut off);
    let packed = sel.pack(&[], &[], &mut off);
    let menu = packed.menu_ids().to_vec();
    let delivered = packed.packed_ids().to_vec();
    drop(packed);
    out.menu = menu;
    out.delivered = delivered;
    if observe {
        let mut inv = Vec::new();
        e.v3_inventory_into(ws, &mut inv);
        out.inventory = inv;
        let mut selv = Vec::new();
        e.v3_selected_into(ws, &mut selv);
        out.selected = selv;
    }
    Ok(out)
}

fn build_world(world: &Value) -> Result<(GenEngine, Vec<PassageRecord>)> {
    let passages: Vec<PassageRecord> = world["passages"]
        .as_array()
        .context("passages")?
        .iter()
        .enumerate()
        .map(|(i, p)| -> Result<PassageRecord> {
            Ok(PassageRecord {
                id: i as u64,
                title: p["title"].as_str().unwrap_or("").to_string(),
                text: p["text"].as_str().context("text")?.to_string(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            })
        })
        .collect::<Result<Vec<_>>>()?;
    let e = GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    Ok((e, passages))
}

fn census(worlds: &[Value]) -> Result<Vec<Value>> {
    let mut rows = Vec::new();
    for world in worlds {
        let wid = world["world_id"].as_str().context("world_id")?;
        let (e, passages) = build_world(world)?;
        let mut ws = e.workspace();
        for q in world["queries"].as_array().context("queries")? {
            let qid = q["qid"].as_str().context("qid")?;
            let text = q["text"].as_str().context("text")?;
            let obs = run_query(&e, &mut ws, text, true)?;
            let query_tokens = text.split_whitespace().count();
            for (pid, p) in passages.iter().enumerate() {
                let ext = pid as u64;
                let sc = obs.scored.iter().find(|x| x.0 == ext);
                let cov = obs.touched.iter().find(|x| x.0 == ext);
                let strength = obs.strengths.iter().find(|x| x.0 == ext);
                let rank = obs.inventory.iter().position(|&x| x == ext);
                // V2 export: null when the candidate is not scored (NA), else [group, ns, [[field,pos,seg],...]].
                let winpos = obs.positions.iter().find(|x| x.0 == ext).map(|x| {
                    x.1.iter()
                        .map(|(g, ns, _tid, occ)| json!([g, ns, occ.iter().map(|o| json!([o.0, o.1, o.2])).collect::<Vec<_>>()]))
                        .collect::<Vec<_>>()
                });
                rows.push(json!({
                    "winner_positions": winpos,
                    "world": wid, "qid": qid, "pid": pid,
                    "source_type": world["passages"][pid].get("source_type").cloned().unwrap_or(Value::Null),
                    "title_present": !p.title.is_empty(),
                    "query_tokens": query_tokens,
                    "group_count": obs.group_count,
                    "touched": cov.is_some(),
                    "coverage_bits": cov.map(|x| x.1),
                    "scored": sc.is_some(),
                    "tier": sc.map(|x| x.2),
                    "score_bits": sc.map(|x| x.1),
                    "strength_bits": strength.map(|x| x.1.clone()),
                    "inventory_rank": rank,
                    "in_menu": obs.menu.contains(&ext),
                    "selected": obs.selected.contains(&ext),
                    "delivered": obs.delivered.contains(&ext),
                }));
            }
        }
    }
    Ok(rows)
}

fn parity(worlds: &[Value]) -> Result<Value> {
    let (mut queries, mut mismatches) = (0usize, 0usize);
    let mut details = Vec::new();
    for world in worlds {
        let wid = world["world_id"].as_str().context("world_id")?;
        let (e, _passages) = build_world(world)?;
        let mut ws_on = e.workspace();
        let mut ws_off = e.workspace();
        for q in world["queries"].as_array().context("queries")? {
            let text = q["text"].as_str().context("text")?;
            let on = run_query(&e, &mut ws_on, text, true)?;
            let off = run_query(&e, &mut ws_off, text, false)?;
            queries += 1;
            let same = on.menu == off.menu && on.delivered == off.delivered;
            if !same {
                mismatches += 1;
                details.push(json!({"world": wid, "qid": q["qid"]}));
            }
        }
    }
    Ok(json!({"schema": "rob00a.parity/v1", "queries": queries, "mismatches": mismatches, "details": details}))
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let mode = a.first().context("mode")?.clone();
    let input = PathBuf::from(a.get(1).context("worlds.json")?);
    let out = PathBuf::from(a.get(2).context("out.json")?);
    let doc: Value = serde_json::from_slice(&fs::read(&input)?)?;
    let worlds = doc["worlds"].as_array().context("worlds")?.clone();
    let result = match mode.as_str() {
        "census" => json!({"schema": "rob00a.census_rows/v1", "rows": census(&worlds)?}),
        "parity" => parity(&worlds)?,
        _ => bail!("usage: rob00a_census census|parity <worlds.json> <out.json>"),
    };
    fs::write(&out, serde_json::to_vec(&result)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
