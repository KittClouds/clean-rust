//! ROB-00C flight (diagnostic). Non-gold depth orderings inside K_R = 24, versus the native path and
//! the ROB-00B oracle depth ordering (reference only). The non-gold arms never read gold grades: the
//! overlay carries only a depth key (and, for the coupled arm, the non-gold EO_OPEN admission set).
//! Grades are read only by the DO_REF reference arm and by post-run analysis.
//!
//! Usage:
//!   rob00c_flight <worlds.json> <oracle_gold.json> <out.json>
//!
//! Arms (per query), see ROB00C_PREREGISTRATION_V01.md:
//!   N, N_EMPTY, EO_OPEN                  native, plumbing control, feasible E relaxation
//!   D_COV, D_LEX, D_RARE                 non-gold depth keys (feasible)
//!   C_REV, C_COV_ANTI                    non-gold misordering controls
//!   EO_OPEN_D_COV                        coupled: EO_OPEN admission + D_COV ordering (feasible)
//!   DO_REF                               ROB-00B oracle depth ordering (reference only)

use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;

use anyhow::{Context, Result};
use gen_engine::direct_runtime::DiagOverlay;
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

#[derive(Default, Debug, Clone)]
struct ArmObs {
    touched: Vec<u64>,
    inventory: Vec<u64>,
    scored: Vec<u64>,
    menu: Vec<u64>,
    delivered: Vec<u64>,
    used_bytes: usize,
    used_tokens: usize,
    eligible: u32,
    admitted: u32,
    truncated_by_kr: u32,
}

fn run_arm(e: &GenEngine, ws: &mut QueryWorkspace, query: &str, overlay: Option<DiagOverlay>) -> Result<ArmObs> {
    let mut off = TelemetryOff;
    ws.set_diag_overlay(overlay);
    let scored = e.acquire_score(plan(query), ws, &mut off).map_err(anyhow::Error::msg)?;
    let mut tiers = Vec::new();
    scored.candidate_tiers_into(&mut tiers);
    let mut cov = Vec::new();
    scored.touched_coverage_into(&mut cov);
    let sel = scored.select_menu(&mut off);
    let menu: Vec<u64> = sel.ids().to_vec();
    let outcome = sel.pack(&[], &[], &mut off);
    let delivered = outcome.packed_ids().to_vec();
    let used_bytes = outcome.summary.used_bytes;
    let used_tokens = outcome.summary.used_tokens;
    drop(outcome);
    let mut inv = Vec::new();
    e.v3_inventory_into(ws, &mut inv);
    let diag = e.v3_diagnostics(ws);
    ws.set_diag_overlay(None);
    Ok(ArmObs {
        touched: cov.iter().map(|&(ext, _)| ext).collect(),
        inventory: inv,
        scored: tiers.iter().map(|&(ext, _, _)| ext).collect(),
        menu,
        delivered,
        used_bytes,
        used_tokens,
        eligible: diag.eligible,
        admitted: diag.admitted,
        truncated_by_kr: diag.truncated_by_kr,
    })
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

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let worlds_path = PathBuf::from(a.first().context("worlds.json")?);
    let gold_path = PathBuf::from(a.get(1).context("oracle_gold.json")?);
    let out_path = PathBuf::from(a.get(2).context("out.json")?);
    let doc: Value = serde_json::from_slice(&fs::read(&worlds_path)?)?;
    let gold_doc: Value = serde_json::from_slice(&fs::read(&gold_path)?)?;
    let mut out_rows: Vec<Value> = Vec::new();

    for world in doc["worlds"].as_array().context("worlds")? {
        let wid = world["world_id"].as_str().context("world_id")?;
        let (e, _passages) = build_world(world)?;
        let mut ws = e.workspace();
        for q in world["queries"].as_array().context("queries")? {
            let qid = q["qid"].as_str().context("qid")?;
            let text = q["text"].as_str().context("text")?;
            let gmap_raw = gold_doc[qid].as_object().context("gold for query")?;
            let gold: HashMap<u64, u8> = gmap_raw
                .iter()
                .map(|(k, v)| (k.parse::<u64>().unwrap(), v.as_u64().unwrap() as u8))
                .collect();

            // Native observation (arm N): defines the touched set and the non-gold EO_OPEN admission set.
            let native = run_arm(&e, &mut ws, text, None)?;
            let inv_set: std::collections::HashSet<u64> = native.inventory.iter().copied().collect();
            let mut touched_inel: Vec<u64> = native
                .touched
                .iter()
                .copied()
                .filter(|x| !inv_set.contains(x))
                .collect();
            touched_inel.sort_unstable();
            touched_inel.dedup();
            // Non-gold: all touched tier-ineligible documents (ROB-00B EO_OPEN definition).
            let eo_open = touched_inel.clone();
            // Reference only: ROB-00B oracle depth ordering (grade >= 2 class 0, grade 1 class 1).
            let mut prio_do: Vec<(u64, u8)> = gold
                .iter()
                .filter(|(_, &g)| g >= 1)
                .map(|(&p, &g)| (p, if g >= 2 { 0 } else { 1 }))
                .collect();
            prio_do.sort_unstable();

            let arms: Vec<(&str, Option<DiagOverlay>)> = vec![
                ("N", None),
                ("N_EMPTY", Some(DiagOverlay::default())),
                ("EO_OPEN", Some(DiagOverlay { admit_ineligible: eo_open.clone(), ..Default::default() })),
                ("D_COV", Some(DiagOverlay { depth_key: 1, ..Default::default() })),
                ("D_LEX", Some(DiagOverlay { depth_key: 2, ..Default::default() })),
                ("D_RARE", Some(DiagOverlay { depth_key: 3, ..Default::default() })),
                ("C_REV", Some(DiagOverlay { depth_key: 4, ..Default::default() })),
                ("C_COV_ANTI", Some(DiagOverlay { depth_key: 5, ..Default::default() })),
                ("EO_OPEN_D_COV", Some(DiagOverlay { admit_ineligible: eo_open.clone(), depth_key: 1, ..Default::default() })),
                ("DO_REF", Some(DiagOverlay { priority: prio_do.clone(), ..Default::default() })),
            ];

            for (name, ov) in arms {
                let obs = if name == "N" { native.clone() } else { run_arm(&e, &mut ws, text, ov)? };
                let inv_arm: std::collections::HashSet<u64> = obs.inventory.iter().copied().collect();
                let forced: Vec<u64> = match name {
                    "EO_OPEN" | "EO_OPEN_D_COV" => eo_open.iter().copied().filter(|p| inv_arm.contains(p)).collect(),
                    _ => vec![],
                };
                out_rows.push(json!({
                    "world": wid, "qid": qid, "arm": name,
                    "eligible": obs.eligible, "admitted": obs.admitted, "truncated_by_kr": obs.truncated_by_kr,
                    "touched_ineligible_offered": touched_inel.len(),
                    "touched_ineligible_admitted": forced.len(),
                    "forced_admitted_pids": forced,
                    "inventory_pids": obs.inventory,
                    "scored_pids": obs.scored,
                    "menu_pids": obs.menu,
                    "delivered_pids": obs.delivered,
                    "structural_evaluations": obs.scored.len(),
                    "used_bytes": obs.used_bytes, "used_tokens": obs.used_tokens, "items": obs.delivered.len(),
                }));
            }
        }
    }
    fs::write(&out_path, serde_json::to_vec(&json!({"schema": "rob00c.flight_rows/v1", "rows": out_rows}))?)?;
    println!("wrote {}", out_path.display());
    Ok(())
}
