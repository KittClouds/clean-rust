//! ROB-01A native export (read-only). For each world: the lexical namespace view (dictionary, postings and
//! positional occurrences), per-query compound spans with segment token ids, the native V3-AB observation
//! (touched, scored, menu, delivered), and the T2a-style fragment observation route (F), together with a
//! parity check that the observation route leaves native outputs unchanged.
//!
//! Usage: rob01a_export <worlds.json> <out.json>
//! Writes no scoring state; the observation route is enabled only on a separate acquisition.

use std::fs;
use std::path::PathBuf;

use anyhow::{Context, Result};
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

struct Native {
    touched: Vec<u64>,
    scored: Vec<u64>,
    menu: Vec<u64>,
    delivered: Vec<u64>,
    eligible: u32,
}

fn run_native(e: &GenEngine, ws: &mut QueryWorkspace, query: &str) -> Result<Native> {
    let mut off = TelemetryOff;
    let scored = e.acquire_score(plan(query), ws, &mut off).map_err(anyhow::Error::msg)?;
    let mut tiers = Vec::new();
    scored.candidate_tiers_into(&mut tiers);
    let mut cov = Vec::new();
    scored.touched_coverage_into(&mut cov);
    let sel = scored.select_menu(&mut off);
    let menu: Vec<u64> = sel.ids().to_vec();
    let outcome = sel.pack(&[], &[], &mut off);
    let delivered = outcome.packed_ids().to_vec();
    drop(outcome);
    let diag = e.v3_diagnostics(ws);
    Ok(Native {
        touched: cov.iter().map(|&(ext, _)| ext).collect(),
        scored: tiers.iter().map(|&(ext, _, _)| ext).collect(),
        menu,
        delivered,
        eligible: diag.eligible,
    })
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let worlds_path = PathBuf::from(a.first().context("worlds.json")?);
    let out_path = PathBuf::from(a.get(1).context("out.json")?);
    let doc: Value = serde_json::from_slice(&fs::read(&worlds_path)?)?;
    let mut out_worlds: Vec<Value> = Vec::new();
    let mut parity_mismatch = 0usize;
    let mut parity_checked = 0usize;

    for world in doc["worlds"].as_array().context("worlds")? {
        let wid = world["world_id"].as_str().context("world_id")?;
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
        let view = e.rob01a_lex_view();
        let mut ws = e.workspace();
        let mut queries: Vec<Value> = Vec::new();
        for q in world["queries"].as_array().context("queries")? {
            let qid = q["qid"].as_str().context("qid")?;
            let text = q["text"].as_str().context("text")?;
            // Native (observation disabled).
            ws.rob01a_set_obs(false);
            let n = run_native(&e, &mut ws, text)?;
            // Same query with the observation route enabled: native outputs must be identical.
            ws.rob01a_set_obs(true);
            let n_obs = run_native(&e, &mut ws, text)?;
            let (f_pairs, f_scanned, f_touched) = ws.rob01a_last_obs(&e);
            ws.rob01a_set_obs(false);
            parity_checked += 1;
            if n.menu != n_obs.menu || n.delivered != n_obs.delivered || n.scored != n_obs.scored || n.touched != n_obs.touched {
                parity_mismatch += 1;
            }
            let spans = e.rob01a_query_spans(text);
            queries.push(json!({
                "qid": qid,
                "text": text,
                "spans": spans.iter().map(|(s, segs)| json!({
                    "span": s,
                    "segments": segs.iter().map(|(g, t)| json!([g, t])).collect::<Vec<_>>(),
                })).collect::<Vec<_>>(),
                "native": {
                    "eligible": n.eligible,
                    "touched": n.touched,
                    "scored": n.scored,
                    "menu": n.menu,
                    "delivered": n.delivered,
                },
                "obs_parity_equal": n.menu == n_obs.menu && n.delivered == n_obs.delivered && n.scored == n_obs.scored && n.touched == n_obs.touched,
                "fragment_observation": {
                    "pairs": f_pairs.iter().map(|(d, t)| json!([d, t])).collect::<Vec<_>>(),
                    "postings_scanned": f_scanned,
                    "already_touched": f_touched,
                },
            }));
        }
        out_worlds.push(json!({
            "world_id": wid,
            "n_passages": passages.len(),
            "lex": {
                "external_ids": view.external_ids.clone(),
                "tokens": view.tokens.iter().map(|(t, id)| json!([t, id])).collect::<Vec<_>>(),
                "occurrences": view.occurrences.iter().map(|(tid, doc, occ)| json!([tid, doc, occ.iter().map(|(f, p, s)| json!([f, p, s])).collect::<Vec<_>>()])).collect::<Vec<_>>(),
            },
            "queries": queries,
        }));
    }
    let out = json!({
        "schema": "rob01a.native_export/v1",
        "parity": {"checked_queries": parity_checked, "obs_mismatch_queries": parity_mismatch},
        "worlds": out_worlds,
    });
    fs::write(&out_path, serde_json::to_vec(&out)?)?;
    println!("wrote {} parity_checked={} obs_mismatch={}", out_path.display(), parity_checked, parity_mismatch);
    Ok(())
}
