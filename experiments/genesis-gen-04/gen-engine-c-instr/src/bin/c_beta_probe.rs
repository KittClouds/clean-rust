//! V4-04C-01 closeout probe (read-only): per attachment-bearing query, the acquisition scores of the
//! attachment-bearing passages (beta records). Tests whether identical beta records tie on score.
use std::fs::File;
use std::io::BufReader;
use std::path::PathBuf;

use anyhow::{Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine, PassageRecord, QueryPlan, TelemetryOff};
use serde_json::{json, Value};

const TOP_K: usize = 24;

fn main() -> Result<()> {
    let root = PathBuf::from(r"C:\code land\clean-rust");
    let packet: Value = serde_json::from_reader(BufReader::new(File::open(root.join(r"experiments\genesis-gen-00\data\gen00-t1-diagnostic-ge-v02.json")).context("packet")?))?;
    let tokens = packet["token_budget"].as_u64().map(|x| x as usize);
    let passages: Vec<PassageRecord> = packet["passages"]
        .as_array()
        .context("passages")?
        .iter()
        .map(|p| PassageRecord {
            id: p["id"].as_u64().unwrap(),
            title: p["title"].as_str().unwrap_or("").to_string(),
            text: p["text"].as_str().unwrap_or("").to_string(),
            attachment_bytes: p["attachment_bytes"].as_u64().unwrap_or(0) as usize,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: p["is_stale_revision"].as_bool().unwrap_or(false),
        })
        .collect();
    let beta: Vec<u64> = passages.iter().filter(|p| p.attachment_bytes > 0).map(|p| p.id).collect();
    let engine = GenEngine::build(&passages, packet["multi_field"].as_bool().unwrap_or(true), FrozenProfile::Gen);
    let mut ws = engine.workspace();
    let mut out_rows = Vec::new();
    for q in packet["queries"].as_array().context("queries")? {
        let qid = q["query_id"].as_str().unwrap();
        let text = q["text"].as_str().unwrap();
        let has_att = q["witness_alternatives"].to_string().contains("\"requires_attachment\":true") || q["witness_alternatives"].to_string().contains("requires_attachment': True");
        if !has_att {
            continue;
        }
        let plan = QueryPlan {
            query: text,
            pool: CandidatePoolPolicy::ExactLimit(150),
            menu_depth: TOP_K,
            budget: DeliveryBudget { items: TOP_K, bytes: 32_768, tokens },
        };
        let mut off = TelemetryOff;
        let scored = engine.acquire_score(plan, &mut ws, &mut off).map_err(anyhow::Error::msg)?;
        let mut snap = Vec::new();
        scored.candidate_snapshot_into(&mut snap);
        let beta_scores: Vec<(u64, f64)> = snap.iter().filter(|(id, _)| beta.contains(id)).cloned().collect();
        let distinct: std::collections::BTreeSet<u64> = beta_scores.iter().map(|(_, s)| s.to_bits()).collect();
        out_rows.push(json!({"query_id": qid, "beta_in_pool": beta_scores.len(), "distinct_beta_scores": distinct.len(),
                             "beta_scores": beta_scores.iter().map(|(id, s)| json!([id, s])).collect::<Vec<_>>()}));
    }
    let outp = root.join(r"experiments\genesis-gen-04\gen-engine\gen-c-atomic\raw\C_BETA_PROBE.json");
    std::fs::write(&outp, serde_json::to_vec_pretty(&json!({"schema": "genesis.v4_04c01.beta_probe/v1", "rows": out_rows}))?)?;
    println!("wrote {}", outp.display());
    Ok(())
}
