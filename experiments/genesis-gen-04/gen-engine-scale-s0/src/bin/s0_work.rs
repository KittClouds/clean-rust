//! GEN-V4-SCALE-S0-C measurement-only physical workload probe (cap-32 reference tree).
//!
//! For each query and each arm (V3-A depth 10, V3-AB depth 24, V3-AB unbounded depth) it runs two
//! persistent workspaces over the same query sequence: one with the work counters enabled and one with
//! them disabled. It records the counters, the candidate inventory, and whether the enabled and disabled
//! runs produce identical candidate identities and score bits (behavioural parity of the instrument).
//!
//! Usage:
//!   s0_work r23 <out.json>
//!   s0_work scale <label> <docs> <tokens_per_doc> <groups> <regime> <burst> <id_rate> <queries> <seed> <out.json>

use std::fs;
use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use gen_engine::direct_runtime::S0Counters;
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config,
};
use serde_json::{json, Value};

const ROOT: &str = r"C:\code land\clean-rust";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";
const CANDIDATE_LIMIT: usize = 150;

// ---- generator (verbatim from fob-v4/fob0c_scale.rs) ----

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

const VOCAB: usize = 50_000;

fn term(id: usize) -> String {
    let mut n = id;
    let mut s = String::from("t");
    let digits = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut buf = Vec::new();
    loop {
        buf.push(digits[n % 36]);
        n /= 36;
        if n == 0 {
            break;
        }
    }
    buf.reverse();
    s.push_str(std::str::from_utf8(&buf).unwrap());
    s
}

fn sample_id(regime: &str, rng: &mut Rng) -> usize {
    let u = rng.unit();
    let v = VOCAB as f64;
    match regime {
        "ubiquitous" => (100f64.powf(u)) as usize,
        "moderate" => (100.0 * 50f64.powf(u)) as usize,
        "rare" => 5_000 + (u * (v - 5_000.0)) as usize,
        _ => (v.powf(u)) as usize,
    }
    .min(VOCAB - 1)
}

fn corpus(docs: usize, len: usize, regime: &str, burst: f64, id_rate: f64, seed: u64) -> (Vec<String>, usize) {
    let mut rng = Rng(seed);
    let mut out = Vec::with_capacity(docs);
    let mut ids_docs = 0usize;
    for d in 0..docs {
        let mut toks: Vec<String> = (0..len).map(|_| term(sample_id(regime, &mut rng))).collect();
        if rng.unit() < burst {
            let t = term(sample_id(regime, &mut rng));
            for _ in 0..4 {
                let p = (rng.next() as usize) % len;
                toks[p] = t.clone();
            }
        }
        if rng.unit() < id_rate {
            let p = (rng.next() as usize) % len;
            toks[p] = format!("c{}-{}", d % 997, (rng.next() % 90) + 10);
            ids_docs += 1;
        }
        out.push(toks.join(" "));
    }
    (out, ids_docs)
}

fn queries(corp: &[String], groups: usize, n: usize, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..n)
        .map(|_| {
            let d = (rng.next() as usize) % corp.len();
            let words: Vec<&str> = corp[d].split(' ').collect();
            (0..groups).map(|_| words[(rng.next() as usize) % words.len()].to_string()).collect::<Vec<_>>().join(" ")
        })
        .collect()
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

struct Acq {
    gc: usize,
    cc: usize,
    pre: usize,
    snap: Vec<(u64, f64)>,
}

fn acquire(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> Result<Acq, &'static str> {
    let mut off = TelemetryOff;
    let scored = engine.acquire_score(plan(text), ws, &mut off)?;
    let gc = scored.group_count();
    let cc = scored.candidate_count();
    let pre = scored.pre_cap_candidate_count();
    let mut snap = Vec::new();
    scored.candidate_snapshot_into(&mut snap);
    Ok(Acq { gc, cc, pre, snap })
}

fn counters_json(c: &S0Counters) -> Value {
    json!({
        "posting_visits": c.posting_visits, "touched_first": c.touched_first, "occupied_slots": c.occupied_slots,
        "winner_updates": c.winner_updates, "additive_accumulations": c.additive_accumulations,
        "initial_max_assignments": c.initial_max_assignments, "max_replacements": c.max_replacements,
        "equal_impact_ties": c.equal_impact_ties, "quality_changing_replacements": c.quality_changing_replacements,
        "posting_length_changing_replacements": c.posting_length_changing_replacements,
        "groups": c.groups, "singleton_groups": c.singleton_groups, "singleton_posting_visits": c.singleton_posting_visits,
        "multi_groups": c.multi_groups, "multi_posting_visits": c.multi_posting_visits,
        "additive_groups": c.additive_groups, "maxpool_groups": c.maxpool_groups,
        "expansion_hist": c.expansion_hist.to_vec(),
    })
}

/// One arm: persistent observed and unobserved workspaces over the same query sequence.
fn run_arm(name: &str, engine: &GenEngine, queries: &[(String, String)]) -> Value {
    let mut ws_on = engine.workspace();
    let mut ws_off = engine.workspace();
    ws_on.set_s0_observation(true);
    ws_off.set_s0_observation(false);
    let mut rows = Vec::new();
    let mut mismatches = 0usize;
    for (qid, text) in queries {
        ws_on.s0_reset();
        let on = acquire(engine, &mut ws_on, text);
        let counters = ws_on.s0_counters();
        let off = acquire(engine, &mut ws_off, text);
        match (on, off) {
            (Ok(a), Ok(b)) => {
                let parity = a.snap == b.snap && a.gc == b.gc && a.cc == b.cc;
                if !parity {
                    mismatches += 1;
                }
                let d = engine.v3_diagnostics(&ws_on);
                rows.push(json!({
                    "query_id": qid, "refusal": Value::Null, "group_count": a.gc,
                    "candidate_count": a.cc, "pre_cap": a.pre, "snapshot_len": a.snap.len(),
                    "snapshot_fnv64": format!("{:016x}", fnv(&a.snap)),
                    "inventory": {"touched": d.touched as u64, "eligible": d.eligible as u64,
                                  "eligible_tier1": d.eligible_tier1 as u64, "eligible_tier2": d.eligible_tier2 as u64,
                                  "admitted": d.admitted as u64},
                    "counters": counters_json(&counters),
                    "observed_equals_unobserved": parity,
                }));
            }
            (Err(reason), _) | (_, Err(reason)) => {
                rows.push(json!({"query_id": qid, "refusal": reason}));
            }
        }
    }
    json!({"arm": name, "queries": rows.len(), "observation_parity_mismatches": mismatches, "rows": rows})
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let (passages, queries, out, dataset): (Vec<PassageRecord>, Vec<(String, String)>, PathBuf, Value) =
        match a.first().map(String::as_str) {
            Some("r23") => {
                let out = PathBuf::from(a.get(1).context("out")?);
                let load = |rel: &str| -> Result<Value> {
                    let p = PathBuf::from(ROOT).join(rel);
                    let text = fs::read_to_string(&p).with_context(|| format!("read {}", p.display()))?;
                    serde_json::from_str(&text).with_context(|| format!("parse {}", p.display()))
                };
                let corpus = load(R23_CORPUS)?;
                let qv = load(R23_QUESTIONS)?;
                let passages: Vec<PassageRecord> = corpus["docs"]
                    .as_array()
                    .context("docs")?
                    .iter()
                    .enumerate()
                    .map(|(i, d)| {
                        passage(
                            i as u64,
                            d["title"].as_str().unwrap_or("").to_string(),
                            d["text"].as_str().unwrap_or("").to_string(),
                        )
                    })
                    .collect();
                let qs: Vec<(String, String)> = qv["questions"]
                    .as_array()
                    .context("questions")?
                    .iter()
                    .map(|q| {
                        (
                            q["query_id"].as_str().unwrap_or("").to_string(),
                            q["query_text"].as_str().unwrap_or("").to_string(),
                        )
                    })
                    .collect();
                (passages, qs, out, json!({"dataset": "R23", "docs": corpus["docs"].as_array().map_or(0, |d| d.len())}))
            }
            Some("scale") => {
                if a.len() != 11 {
                    bail!("usage: scale <label> <docs> <tokens> <groups> <regime> <burst> <id_rate> <queries> <seed> <out>");
                }
                let docs: usize = a[2].parse()?;
                let len: usize = a[3].parse()?;
                let groups: usize = a[4].parse()?;
                let regime = a[5].as_str();
                let burst: f64 = a[6].parse()?;
                let id_rate: f64 = a[7].parse()?;
                let nq: usize = a[8].parse()?;
                let seed: u64 = a[9].parse()?;
                let out = PathBuf::from(&a[10]);
                let (corp, _ids) = corpus(docs, len, regime, burst, id_rate, seed);
                let qs = queries(&corp, groups, nq, seed);
                let passages: Vec<PassageRecord> =
                    corp.into_iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s)).collect();
                let qs: Vec<(String, String)> = qs.into_iter().enumerate().map(|(i, s)| (format!("SQ{:03}", i + 1), s)).collect();
                (
                    passages,
                    qs,
                    out,
                    json!({"dataset": a[1], "docs": docs, "tokens_per_doc": len, "groups": groups, "regime": regime,
                           "burst_rate": burst, "identifier_rate": id_rate, "seed": seed}),
                )
            }
            _ => bail!("usage: s0_work r23 <out> | scale ..."),
        };

    let e_a0 = GenEngine::build_v3(&passages, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?;
    let e_ab = GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let mut full_cfg = V3Config::v3_ab();
    full_cfg.structural_depth = usize::MAX;
    let e_full = GenEngine::build_v3(&passages, true, full_cfg).map_err(anyhow::Error::msg)?;

    let arms = vec![
        run_arm("A0_V3-A_K_R10", &e_a0, &queries),
        run_arm("A1_V3-AB_K_R24", &e_ab, &queries),
        run_arm("A2_exhaustive", &e_full, &queries),
    ];
    let doc = json!({
        "schema": "genesis_v4_scale_s0.work_counters/v1",
        "classification": "MEASUREMENT_ONLY_DIAGNOSTIC",
        "dataset": dataset,
        "arms": arms,
    });
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
