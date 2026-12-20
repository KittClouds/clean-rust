//! ROB-03C C0 probe (feature `namr_observe` only): non-vacuity check of the pre-depth observation.
//!
//! Usage: namr_probe <worlds.json> <out.json>
//!
//! For every query of the ROB-03A instrument (shared history arm), records the admitted-prefix size
//! seen by the observation, how many admitted candidates lie beyond the K_R cut (rank >= K_R), and
//! how many have a non-empty group mask. Retrieval output is not changed by this probe.

use std::fs;
use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, V3Config};
use serde_json::{json, Value};

const CANDIDATE_LIMIT: usize = 150;
const K_R: usize = 24;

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

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    if a.len() != 2 {
        bail!("usage: namr_probe <worlds.json> <out.json>");
    }
    let doc: Value = serde_json::from_slice(&fs::read(PathBuf::from(&a[0]))?)?;
    let worlds = doc["worlds"].as_array().context("worlds")?.clone();
    let mut rows = Vec::new();
    for world in &worlds {
        let wid = world["world_id"].as_str().context("world_id")?;
        let e = build_world(world)?;
        let mut ws = e.workspace();
        for q in world["queries"].as_array().context("queries")? {
            let qid = q["qid"].as_str().context("qid")?;
            let text = q["text"].as_str().context("text")?;
            let plan = QueryPlan {
                query: text,
                pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
                menu_depth: 24,
                budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
            };
            let mut off = gen_engine::TelemetryOff;
            match e.acquire_score(plan, &mut ws, &mut off) {
                Err(msg) => rows.push(json!({"world": wid, "qid": qid, "refusal": msg.to_string()})),
                Ok(_) => {
                    let recs = ws.namr_predepth();
                    let beyond = recs.iter().filter(|r| r.rank as usize >= K_R).count();
                    let masked = recs.iter().filter(|r| r.mask != 0).count();
                    let wg_len = ws.namr_group_weights().len();
                    rows.push(json!({
                        "world": wid, "qid": qid, "refusal": null,
                        "admitted": recs.len(), "k_r": K_R,
                        "beyond_k_r": beyond, "nonempty_mask": masked,
                        "group_count": wg_len,
                    }));
                }
            }
        }
    }
    let out = json!({"schema": "namr.c0_probe/v1", "k_r": K_R, "k_a": CANDIDATE_LIMIT, "rows": rows});
    fs::write(PathBuf::from(&a[1]), serde_json::to_vec_pretty(&out)?)?;
    println!("queries={}", rows_len(&out));
    Ok(())
}

fn rows_len(v: &Value) -> usize {
    v["rows"].as_array().map(|r| r.len()).unwrap_or(0)
}
