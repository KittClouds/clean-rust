//! GEN-V4-SCALE-S0-C measurement-only retained-state probe (cap-32 reference tree).
//!
//! Runs controlled query sequences on one persistent workspace and records, after every query, the
//! logical lengths and allocated capacities of the per-query growable buffers (the fixed winner arrays
//! are constant and reported once). No shrink policy is applied; this only observes growth.
//! Usage: s0_highwater <out.json>

use std::fs;
use std::path::PathBuf;

use anyhow::{Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config};
use serde_json::{json, Value};

const ROOT: &str = r"C:\code land\clean-rust";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";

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
        pool: CandidatePoolPolicy::ExactLimit(150),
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

/// Acquire and return (refusal, group count, candidate count, touched, admitted).
fn step(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> (Option<&'static str>, usize, usize) {
    let mut off = TelemetryOff;
    match engine.acquire_score(plan(text), ws, &mut off) {
        Err(reason) => (Some(reason), 0, 0),
        Ok(scored) => (None, scored.group_count(), scored.candidate_count()),
    }
}

fn caps(ws: &QueryWorkspace) -> Value {
    let s = ws.scratch_capacity_snapshot();
    json!({"touched_cap": s.0, "pool_cands_cap": s.1, "pool_scored_cap": s.2, "by_field_cap": s.3,
           "menu_remaining_cap": s.4, "out_docs_cap": s.5})
}

fn run_sequence(name: &str, engine: &GenEngine, ws: &mut QueryWorkspace, seq: &[(String, String)]) -> Value {
    let mut steps = Vec::new();
    for (i, (label, text)) in seq.iter().enumerate() {
        let (refusal, g, cc) = step(engine, ws, text);
        let mut snapshot = caps(ws);
        snapshot["step"] = json!(i);
        snapshot["label"] = json!(label);
        snapshot["group_count"] = json!(g);
        snapshot["candidate_count"] = json!(cc);
        snapshot["refusal"] = json!(refusal);
        steps.push(snapshot);
    }
    json!({"sequence": name, "steps": steps})
}

fn integrity_json(engine: &GenEngine) -> Value {
    Value::Array(
        engine
            .s0_posting_integrity()
            .into_iter()
            .map(|(fam, lists, entries, unsorted, dup, oor, maxlen)| {
                json!({"family": fam, "lists": lists, "entries": entries, "lists_out_of_order": unsorted,
                       "adjacent_duplicate_doc_ids": dup, "entries_doc_id_out_of_range": oor, "longest_list": maxlen})
            })
            .collect(),
    )
}

fn main() -> Result<()> {
    let out = PathBuf::from(std::env::args().nth(1).context("out path")?);
    let load = |rel: &str| -> Result<Value> {
        let p = PathBuf::from(ROOT).join(rel);
        let text = fs::read_to_string(&p).with_context(|| format!("read {}", p.display()))?;
        serde_json::from_str(&text).with_context(|| format!("parse {}", p.display()))
    };
    let r23 = load(R23_CORPUS)?;
    let qv = load(R23_QUESTIONS)?;
    let passages: Vec<PassageRecord> = r23["docs"]
        .as_array()
        .context("docs")?
        .iter()
        .enumerate()
        .map(|(i, d)| passage(i as u64, d["title"].as_str().unwrap_or("").to_string(), d["text"].as_str().unwrap_or("").to_string()))
        .collect();
    let qs: Vec<(String, String)> = qv["questions"]
        .as_array()
        .context("questions")?
        .iter()
        .map(|q| (q["query_id"].as_str().unwrap_or("").to_string(), q["query_text"].as_str().unwrap_or("").to_string()))
        .collect();

    // Scale regimes for rare/ubiquitous contrast (same generator and seeds as the timing harness).
    let (corp_u, _) = corpus(10_000, 64, "ubiquitous", 0.1, 0.05, 401);
    let ubiq_qs = queries(&corp_u, 8, 200, 401);
    let (corp_m, _) = corpus(10_000, 64, "mixed", 0.1, 0.05, 102);
    let mixed_qs = queries(&corp_m, 8, 200, 102);
    let scale_u_pass: Vec<PassageRecord> = corp_u.into_iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s)).collect();
    let scale_m_pass: Vec<PassageRecord> = corp_m.into_iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s)).collect();

    // R23: rare = fewest touched documents on the first pass, ubiquitous = most.
    let e_r23 = GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let mut touch: Vec<(usize, usize)> = Vec::new();
    {
        let mut ws = e_r23.workspace();
        let mut off = TelemetryOff;
        for (i, (_, t)) in qs.iter().enumerate() {
            if let Ok(s) = e_r23.acquire_score(plan(t), &mut ws, &mut off) {
                let _ = s.candidate_count();
            }
            let d = e_r23.v3_diagnostics(&ws);
            touch.push((d.touched as usize, i));
        }
    }
    touch.sort();
    let rare = &qs[touch.first().context("no queries")?.1];
    let ubiq = &qs[touch.last().context("no queries")?.1];
    let refused = qs.iter().find(|(id, _)| id == "Q43").cloned().unwrap_or_else(|| ("Q43".into(), String::new()));
    let empty = ("EMPTY".to_string(), String::new());
    let short = (qs.iter().min_by_key(|(_, t)| t.split_whitespace().count()).context("q")?).clone();
    let longest = (qs.iter().max_by_key(|(_, t)| t.split_whitespace().count()).context("q")?).clone();

    let mut sequences = Vec::new();
    {
        let mut ws = e_r23.workspace();
        let r = ("RARE".to_string(), rare.1.clone());
        let u = ("UBIQ".to_string(), ubiq.1.clone());
        let mut repeat_rare: Vec<(String, String)> = (0..20).map(|_| r.clone()).collect();
        sequences.push(run_sequence("R23_repeated_rare_x20", &e_r23, &mut ws, &repeat_rare));
        ws = e_r23.workspace();
        let repeat_u: Vec<(String, String)> = (0..20).map(|_| u.clone()).collect();
        sequences.push(run_sequence("R23_repeated_ubiquitous_x20", &e_r23, &mut ws, &repeat_u));
        ws = e_r23.workspace();
        let mut rur: Vec<(String, String)> = Vec::new();
        rur.extend((0..5).map(|_| r.clone()));
        rur.extend((0..5).map(|_| u.clone()));
        rur.extend((0..5).map(|_| r.clone()));
        sequences.push(run_sequence("R23_rare_ubiquitous_rare", &e_r23, &mut ws, &rur));
        ws = e_r23.workspace();
        let mut sms: Vec<(String, String)> = vec![("SHORT".into(), short.1.clone())];
        sms.push(("LONGEST".into(), longest.1.clone()));
        sms.push(("SHORT".into(), short.1.clone()));
        sms.push(refused.clone());
        sms.push(empty.clone());
        sms.push(("SHORT".into(), short.1.clone()));
        sequences.push(run_sequence("R23_short_longest_short_refused_empty", &e_r23, &mut ws, &sms));
    }
    // Scale: ubiquitous and mixed sequences on 10K documents.
    let e_u = GenEngine::build_v3(&scale_u_pass, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let e_m = GenEngine::build_v3(&scale_m_pass, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    {
        let mut ws = e_m.workspace();
        let mixed_seq: Vec<(String, String)> = mixed_qs.iter().take(40).enumerate().map(|(i, t)| (format!("M{i}"), t.clone())).collect();
        sequences.push(run_sequence("SCALE_10K_mixed_first40", &e_m, &mut ws, &mixed_seq));
        let mut ws2 = e_u.workspace();
        let mut rmu: Vec<(String, String)> = Vec::new();
        rmu.extend(mixed_qs.iter().take(10).enumerate().map(|(i, t)| (format!("M{i}"), t.clone())));
        rmu.extend(ubiq_qs.iter().take(10).enumerate().map(|(i, t)| (format!("U{i}"), t.clone())));
        rmu.extend(mixed_qs.iter().take(10).enumerate().map(|(i, t)| (format!("M{i}"), t.clone())));
        sequences.push(run_sequence("SCALE_10K_mixed_ubiquitous_mixed_on_ubiquitous_index", &e_u, &mut ws2, &rmu));
    }

    let doc = json!({
        "schema": "genesis_v4_scale_s0.high_water/v1",
        "classification": "MEASUREMENT_ONLY_DIAGNOSTIC",
        "policy": "no shrink policy; capacities observed only",
        "fixed_arrays_note": "winners_score, winners_qual, winners_kind, lexical, cov_weight, doc_stamp, doc_final_scores, doc_tier, cov_uniform, cov_visible, doc_prerank and winner state are allocated at with_capacity(n_docs) and never resized",
        "sequences": sequences,
        "posting_integrity": {
            "R23_v3_ab": integrity_json(&e_r23),
            "SCALE_10K_mixed": integrity_json(&e_m),
            "SCALE_10K_ubiquitous": integrity_json(&e_u)
        },
    });
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
