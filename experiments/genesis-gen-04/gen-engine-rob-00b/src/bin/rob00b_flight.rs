//! ROB-00B intervention flight (diagnostic). Runs the frozen W1-H V3-AB native pipeline once per query
//! (arm N) and once per evaluator-only intervention arm. The overlays are built here from gold grades that
//! the native path never reads: the engine executes the native code path with an overlay that only admits
//! listed documents (arm E) or reorders the admitted prefix before K_R truncation (arm D).
//!
//! Usage:
//!   rob00b_flight <worlds.json> <oracle_gold.json> <out.json>
//!
//! oracle_gold.json: { "<qid>": { "<pid>": grade, ... }, ... }   (evaluator-only; written by the analysis script)
//!
//! Arms (per query):
//!   N                  native (no overlay)
//!   N_EMPTY            empty overlay installed (plumbing control; must equal N)
//!   EO_OPEN            E: admit ALL touched tier-ineligible documents (no gold; feasible)
//!   EO_ORACLE          E: admit touched tier-ineligible documents with grade >= 1 (ceiling)
//!   EO_ORACLE_STRONG   E: admit touched tier-ineligible documents with grade >= 2 (sensitivity)
//!   DO                 D: prefer grade >= 2 (class 0), then grade 1 (class 1) within the admitted prefix (ceiling)
//!   DO_STRONG          D: prefer grade >= 2 only (class 0)
//!   DO_ANTI            D control: prefer eligible grade-0 documents (class 0); must lose relevant pairs
//!   EO_ORACLE_DO       E oracle + D oracle (joint)
//!   EO_OPEN_DO         E open + D oracle (joint, E without gold)
//!   EO_ANTI            E control: admit touched tier-ineligible grade-0 documents (must not recover relevant pairs)
//!   P_ORACLE           P: gold class as primary key of the native density packer (headroom probe)
//!   DO_P / EO_ORACLE_DO_P / EO_OPEN_DO_P   D and/or E with P oracle packing order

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
    /// Lexically touched external ids (with coverage bits).
    touched: Vec<u64>,
    /// Eligible inventory (external ids, admission order).
    inventory: Vec<u64>,
    /// Structurally scored pool (external ids).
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

fn pids_where(gold: &HashMap<u64, u8>, pred: impl Fn(u8) -> bool) -> Vec<u64> {
    let mut v: Vec<u64> = gold.iter().filter(|(_, &g)| pred(g)).map(|(&p, _)| p).collect();
    v.sort_unstable();
    v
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

            // Native observation (arm N): defines the touched and eligible sets used to build the overlays.
            let native = run_arm(&e, &mut ws, text, None)?;
            let touched_set: std::collections::HashSet<u64> = native.touched.iter().copied().collect();
            let inv_set: std::collections::HashSet<u64> = native.inventory.iter().copied().collect();
            let touched_inel: Vec<u64> = {
                let mut v: Vec<u64> = touched_set.iter().filter(|x| !inv_set.contains(x)).copied().collect();
                v.sort_unstable();
                v
            };
            let eo_open = touched_inel.clone();
            let eo_oracle: Vec<u64> = touched_inel.iter().copied().filter(|p| gold.get(p).copied().unwrap_or(0) >= 1).collect();
            let eo_oracle_strong: Vec<u64> = touched_inel.iter().copied().filter(|p| gold.get(p).copied().unwrap_or(0) >= 2).collect();
            let eo_anti: Vec<u64> = touched_inel.iter().copied().filter(|p| gold.get(p).copied().unwrap_or(0) == 0).collect();
            let prio_do: Vec<(u64, u8)> = pids_where(&gold, |g| g >= 1)
                .into_iter()
                .map(|p| (p, if gold[&p] >= 2 { 0 } else { 1 }))
                .collect();
            let prio_do_strong: Vec<(u64, u8)> = pids_where(&gold, |g| g >= 2).into_iter().map(|p| (p, 0)).collect();
            let prio_anti: Vec<(u64, u8)> = {
                let mut v: Vec<u64> = native.inventory.iter().copied().filter(|p| gold.get(p).copied().unwrap_or(0) == 0).collect();
                v.sort_unstable();
                v.into_iter().map(|p| (p, 0)).collect()
            };

            let arms: Vec<(&str, Option<DiagOverlay>)> = vec![
                ("N", None),
                ("N_EMPTY", Some(DiagOverlay::default())),
                ("EO_OPEN", Some(DiagOverlay { admit_ineligible: eo_open.clone(), ..Default::default() })),
                ("EO_ORACLE", Some(DiagOverlay { admit_ineligible: eo_oracle.clone(), ..Default::default() })),
                ("EO_ORACLE_STRONG", Some(DiagOverlay { admit_ineligible: eo_oracle_strong.clone(), ..Default::default() })),
                ("DO", Some(DiagOverlay { priority: prio_do.clone(), ..Default::default() })),
                ("DO_STRONG", Some(DiagOverlay { priority: prio_do_strong.clone(), ..Default::default() })),
                ("DO_ANTI", Some(DiagOverlay { priority: prio_anti.clone(), ..Default::default() })),
                ("EO_ORACLE_DO", Some(DiagOverlay { admit_ineligible: eo_oracle.clone(), priority: prio_do.clone(), ..Default::default() })),
                ("EO_OPEN_DO", Some(DiagOverlay { admit_ineligible: eo_open.clone(), priority: prio_do.clone(), ..Default::default() })),
                ("EO_ANTI", Some(DiagOverlay { admit_ineligible: eo_anti.clone(), ..Default::default() })),
                ("P_ORACLE", Some(DiagOverlay { pack_priority: prio_do.clone(), ..Default::default() })),
                ("DO_P", Some(DiagOverlay { priority: prio_do.clone(), pack_priority: prio_do.clone(), ..Default::default() })),
                ("EO_ORACLE_DO_P", Some(DiagOverlay { admit_ineligible: eo_oracle.clone(), priority: prio_do.clone(), pack_priority: prio_do.clone(), ..Default::default() })),
                ("EO_OPEN_DO_P", Some(DiagOverlay { admit_ineligible: eo_open.clone(), priority: prio_do.clone(), pack_priority: prio_do.clone(), ..Default::default() })),
            ];

            for (name, ov) in arms {
                let obs = if name == "N" { native.clone() } else { run_arm(&e, &mut ws, text, ov)? };
                let inv_arm: std::collections::HashSet<u64> = obs.inventory.iter().copied().collect();
                let forced: Vec<u64> = match name {
                    "EO_OPEN" | "EO_OPEN_DO" => eo_open.iter().copied().filter(|p| inv_arm.contains(p)).collect(),
                    "EO_ORACLE" | "EO_ORACLE_DO" => eo_oracle.iter().copied().filter(|p| inv_arm.contains(p)).collect(),
                    "EO_ORACLE_STRONG" => eo_oracle_strong.iter().copied().filter(|p| inv_arm.contains(p)).collect(),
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
    fs::write(&out_path, serde_json::to_vec(&json!({"schema": "rob00b.flight_rows/v1", "rows": out_rows}))?)?;
    println!("wrote {}", out_path.display());
    Ok(())
}
