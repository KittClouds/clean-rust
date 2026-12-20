//! FOB-0B behavioural verifier. One source, two builds:
//!   reference clone (no sink API): built without `--cfg fob_sink`
//!   instrumented tree: built with `RUSTFLAGS="--cfg fob_sink"`, adds the sink-enabled run and observation dump.
//! Arms: T0 frozen Gen, T1 GEN-ACQ v02, V3-0, V3-A, V3-AB. Batteries: R23 (60), S01 (40), controls (2).
//! Records per query: refusal, group_count, every candidate score as f64 bits (acquire path), menu, delivery.
//! Usage: fob_verify <out.json> [--obs <obs.json>]

use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::BufReader;
use std::path::PathBuf;

use anyhow::{Context, Result};
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine, PassageRecord, QueryPlan, QueryWorkspace,
    TelemetryOff, V3Config,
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

/// One query through the public stages. Returns the per-query record.
fn run_one(engine: &GenEngine, ws: &mut QueryWorkspace, qid: &str, text: &str) -> Value {
    let mut off = TelemetryOff;
    match engine.acquire_score(plan(text), ws, &mut off) {
        Err(reason) => json!({"query_id": qid, "refusal": reason, "group_count": Value::Null, "scores": [], "menu": [], "delivered": []}),
        Ok(scored) => {
            let group_count = scored.group_count();
            let mut snap = Vec::new();
            scored.candidate_snapshot_into(&mut snap);
            let scores: Vec<Value> = snap.iter().map(|(id, s)| json!([id, s.to_bits()])).collect();
            let selected = scored.select_menu(&mut off);
            let out = selected.pack(&[], &[], &mut off);
            let menu: Vec<u64> = out.menu_ids().to_vec();
            let delivered: Vec<u64> = out.packed_ids().to_vec();
            drop(out);
            json!({"query_id": qid, "refusal": Value::Null, "group_count": group_count, "scores": scores, "menu": menu, "delivered": delivered})
        }
    }
}

#[cfg(fob_sink)]
fn run_one_sink(engine: &GenEngine, ws: &mut QueryWorkspace, qid: &str, text: &str) -> (Value, Value) {
    let mut off = TelemetryOff;
    match engine.acquire_score(plan(text), ws, &mut off) {
        Err(reason) => (json!({"query_id": qid, "refusal": reason, "group_count": Value::Null, "scores": [], "menu": [], "delivered": []}), Value::Null),
        Ok(scored) => {
            let group_count = scored.group_count();
            let mut snap = Vec::new();
            scored.candidate_snapshot_into(&mut snap);
            let scores: Vec<Value> = snap.iter().map(|(id, s)| json!([id, s.to_bits()])).collect();
            let selected = scored.select_menu(&mut off);
            let out = selected.pack(&[], &[], &mut off);
            let menu: Vec<u64> = out.menu_ids().to_vec();
            let delivered: Vec<u64> = out.packed_ids().to_vec();
            drop(out);
            let plain = json!({"query_id": qid, "refusal": Value::Null, "group_count": group_count, "scores": scores, "menu": menu, "delivered": delivered});
            let obs = match ws.fob_observation() {
                None => Value::Null,
                Some(o) => json!({
                    "query_id": qid,
                    "group_count": o.group_count,
                    "oov_groups": o.oov_groups,
                    "visible_groups": o.visible_groups,
                    "groups": o.groups.iter().map(|g| json!({
                        "index": g.index, "is_oov": g.is_oov, "item_count": g.item_count, "rarity": g.rarity,
                        "r_norm": g.r_norm, "r_uniform": g.r_uniform, "r_visible": g.r_visible})).collect::<Vec<_>>(),
                    "touched_total": o.touched_total,
                    "touched_truncated": o.touched_truncated,
                    "touched": o.touched.iter().map(|t| json!({
                        "doc": engine.fob_external_id(t.doc), "cov_weight": t.cov_weight, "cov_uniform": t.cov_uniform,
                        "cov_visible": t.cov_visible, "lexical": t.lexical, "matched_groups": t.matched_groups,
                        "min_winner_df": t.min_winner_df})).collect::<Vec<_>>(),
                    "coh_rows": o.coh.len(),
                    "pool_order": o.pool_order.iter().map(|p| json!({"doc": engine.fob_external_id(p.doc), "tier": p.tier, "final": p.final_score})).collect::<Vec<_>>(),
                    "v3_inventory": o.v3_inventory.iter().map(|d| engine.fob_external_id(*d)).collect::<Vec<_>>(),
                    "menu_obs": o.menu,
                    "delivered_obs": o.delivered,
                }),
            };
            (plain, obs)
        }
    }
}

#[cfg(fob_sink)]
fn touched_cap() -> usize {
    std::env::var("FOB_TOUCH_CAP").ok().and_then(|x| x.parse().ok()).unwrap_or(4096)
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let out_path = PathBuf::from(args.get(1).context("out path")?);
    let r23 = load(R23_CORPUS)?;
    let s01 = load(S01_CORPUS)?;
    let ctrl = load(CONTROLS)?;
    let batteries: Vec<(&str, Vec<(String, String, String)>, Vec<(String, String)>)> = vec![
        ("R23", docs_of(&r23), queries_of(&load(R23_QUESTIONS)?, "questions", "query_text")),
        ("S01", docs_of(&s01), queries_of(&load(S01_QUERIES)?, "queries", "query_text")),
        ("CONTROLS", docs_of(&ctrl), queries_of(&ctrl, "queries", "query_text")),
    ];
    let mut result = BTreeMap::new();
    #[cfg(fob_sink)]
    let mut obs_result = BTreeMap::new();
    #[cfg(fob_sink)]
    let mut on_result: BTreeMap<String, BTreeMap<&str, Vec<Value>>> = BTreeMap::new();
    for (name, docs, queries) in &batteries {
        let p = passages(docs);
        let mut arms: BTreeMap<&str, Vec<Value>> = BTreeMap::new();
        let engines: Vec<(&str, GenEngine)> = vec![
            ("T0", GenEngine::build(&p, true, FrozenProfile::Gen)),
            ("T1", GenEngine::build_acq(&p, true, AcqV01Config::gen_acq_v02()).map_err(anyhow::Error::msg)?),
            ("V3-0", GenEngine::build_v3(&p, true, V3Config::v3_0()).map_err(anyhow::Error::msg)?),
            ("V3-A", GenEngine::build_v3(&p, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?),
            ("V3-AB", GenEngine::build_v3(&p, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?),
        ];
        for (arm, engine) in &engines {
            let mut ws = engine.workspace();
            let rows: Vec<Value> = queries.iter().map(|(q, t)| run_one(engine, &mut ws, q, t)).collect();
            arms.insert(arm, rows);
        }
        #[cfg(fob_sink)]
        {
            let mut oarms: BTreeMap<&str, Vec<Value>> = BTreeMap::new();
            let mut on_arms: BTreeMap<&str, Vec<Value>> = BTreeMap::new();
            for (arm, engine) in &engines {
                let mut ws = engine.workspace();
                ws.enable_fob_observation(touched_cap());
                let mut plain_rows = Vec::new();
                let mut obs_rows = Vec::new();
                for (q, t) in queries {
                    let (plain, obs) = run_one_sink(engine, &mut ws, q, t);
                    plain_rows.push(plain);
                    obs_rows.push(obs);
                }
                on_arms.insert(arm, plain_rows);
                oarms.insert(arm, obs_rows);
            }
            obs_result.insert(name.to_string(), oarms);
            on_result.insert(name.to_string(), on_arms);
        }
        result.insert(name.to_string(), arms);
    }
    let doc = json!({"schema": "fob_v4.verify/v1", "build": if cfg!(fob_sink) { "sink-enabled" } else { "reference" },
                     "budgets": {"items": TOP_K, "bytes": BYTE_BUDGET, "tokens": TOKEN_BUDGET, "candidate_limit": CANDIDATE_LIMIT},
                     "batteries": result.iter().map(|(b, arms)| (b.clone(), json!(arms.iter().map(|(a, v)| (a.to_string(), json!(v))).collect::<BTreeMap<_, _>>()))).collect::<BTreeMap<_, _>>()});
    fs::write(&out_path, serde_json::to_vec(&doc)?)?;
    #[cfg(fob_sink)]
    {
        if let Some(i) = args.iter().position(|a| a == "--obs") {
            let op = PathBuf::from(args.get(i + 1).context("obs path")?);
            let od = json!({"schema": "fob_v4.obs/v1",
                "sink_disabled_plain": result.iter().map(|(b, arms)| (b.clone(), json!(arms.iter().map(|(a, v)| (a.to_string(), json!(v))).collect::<BTreeMap<_, _>>()))).collect::<BTreeMap<_, _>>(),
                "sink_enabled_plain": on_result.iter().map(|(b, arms)| (b.clone(), json!(arms.iter().map(|(a, v)| (a.to_string(), json!(v))).collect::<BTreeMap<_, _>>()))).collect::<BTreeMap<_, _>>(),
                "observations": obs_result.iter().map(|(b, arms)| (b.clone(), json!(arms.iter().map(|(a, v)| (a.to_string(), json!(v))).collect::<BTreeMap<_, _>>()))).collect::<BTreeMap<_, _>>()});
            fs::write(op, serde_json::to_vec(&od)?)?;
        }
    }
    println!("wrote {}", out_path.display());
    Ok(())
}
