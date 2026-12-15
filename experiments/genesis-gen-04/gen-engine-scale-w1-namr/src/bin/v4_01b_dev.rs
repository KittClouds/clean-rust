//! GEN-V4-01B developmental runner: SCALE-DEV-V01 configurations (generator reproduced from
//! fob-v4/fob0c_scale.rs) and LONGPROSE-DEV-V01 sections. Developmental only; no retrieval-quality claim.
//! Arms per query on the same admitted inventory (K_A = 150): A0 V3-A (K_R 10), A1 V3-AB (K_R 24),
//! A2 exhaustive, A3 competitive top-10, A4 competitive top-24, with per-candidate bound audit.
//! Usage:
//!   v4_01b_dev scale <label> <docs> <tokens_per_doc> <groups> <regime> <burst> <id_rate> <queries> <seed> <out.json>
//!   v4_01b_dev longprose <sections.json> <smoke_queries.json> <out.json>

use std::fs::{self, File};
use std::io::BufReader;
use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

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

// ---- GEN-V4-01B arms ----

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(150),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn passage(id: u64, text: String) -> PassageRecord {
    PassageRecord {
        id,
        title: String::new(),
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

type Snap = Vec<(u64, f64)>;

fn acquire(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> Result<Snap, &'static str> {
    let mut off = TelemetryOff;
    let scored = engine.acquire_score(plan(text), ws, &mut off)?;
    let mut snap = Vec::new();
    scored.candidate_snapshot_into(&mut snap);
    Ok(snap)
}

fn bits(s: &[(u64, f64)], k: usize) -> Vec<(u64, u64)> {
    s.iter().take(k).map(|(i, x)| (*i, x.to_bits())).collect()
}

fn run_dataset(
    label: &str,
    passages: &[PassageRecord],
    qs: &[(String, String)],
) -> Result<(Value, Value)> {
    let e_a0 = GenEngine::build_v3(passages, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?;
    let e_ab = GenEngine::build_v3(passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let mut full_cfg = V3Config::v3_ab();
    full_cfg.structural_depth = usize::MAX;
    let e_full = GenEngine::build_v3(passages, true, full_cfg).map_err(anyhow::Error::msg)?;
    let mut ws_a0 = e_a0.workspace();
    let mut ws_ab = e_ab.workspace();
    let mut ws_x = e_full.workspace();
    let mut ws_c10 = e_full.workspace();
    let mut ws_c24 = e_full.workspace();
    ws_x.set_bound_audit(true);
    ws_c10.set_bound_audit(true);
    ws_c10.set_competitive_k(Some(10));
    ws_c24.set_bound_audit(true);
    ws_c24.set_competitive_k(Some(24));

    let mut rows = Vec::with_capacity(qs.len());
    let mut refusals = 0usize;
    let mut tot = [0u64; 12];
    let mut max_ratio = 0.0f64;
    let mut min_slack: Option<f64> = None;
    let mut violations = 0u64;
    let mut evaluated_audited = 0u64;
    for (qid, text) in qs {
        let x = acquire(&e_full, &mut ws_x, text);
        let c10 = acquire(&e_full, &mut ws_c10, text);
        let c24 = acquire(&e_full, &mut ws_c24, text);
        let a0 = acquire(&e_a0, &mut ws_a0, text);
        let ab = acquire(&e_ab, &mut ws_ab, text);
        match (x, c10, c24, a0, ab) {
            (Ok(xs), Ok(s10), Ok(s24), Ok(s0), Ok(sab)) => {
                let d = e_full.v3_diagnostics(&ws_x);
                let cert10 = ws_c10.competitive_certificate().clone();
                let cert24 = ws_c24.competitive_certificate().clone();
                let au_x = ws_x.bound_audit().clone();
                let au10 = ws_c10.bound_audit().clone();
                let au24 = ws_c24.bound_audit().clone();
                violations += au_x.violations + au10.violations + au24.violations;
                evaluated_audited += au_x.evaluated + au10.evaluated + au24.evaluated;
                max_ratio = max_ratio.max(au_x.max_final_over_key).max(au10.max_final_over_key).max(au24.max_final_over_key);
                for m in [au_x.min_slack, au10.min_slack, au24.min_slack].into_iter().flatten() {
                    min_slack = Some(min_slack.map_or(m, |s| s.min(m)));
                }
                let p10 = bits(&s10, 10) == bits(&xs, 10);
                let p24 = bits(&s24, 24) == bits(&xs, 24);
                tot[0] += 1;
                tot[1] += u64::from(p10);
                tot[2] += u64::from(p24);
                tot[3] += xs.len() as u64;
                tot[4] += cert10.evaluated as u64;
                tot[5] += cert24.evaluated as u64;
                tot[6] += cert10.pruned as u64;
                tot[7] += cert24.pruned as u64;
                tot[8] += u64::from(bits(&s0, 10) == bits(&xs, 10));
                tot[9] += u64::from(bits(&sab, 24) == bits(&xs, 24));
                tot[10] += u64::from(cert10.bound_violations > 0 || cert24.bound_violations > 0);
                tot[11] += u64::from(cert10.exact_scalar_topk == "CERTIFIED_INVENTORY_RELATIVE" && cert24.exact_scalar_topk == "CERTIFIED_INVENTORY_RELATIVE");
                rows.push(json!({
                    "query_id": qid,
                    "refusal": Value::Null,
                    "admitted": d.admitted, "eligible": d.eligible, "touched": d.touched,
                    "A2_evaluated": xs.len(),
                    "A3_evaluated": cert10.evaluated, "A3_pruned": cert10.pruned, "A3_termination": format!("{:?}", cert10.termination),
                    "A4_evaluated": cert24.evaluated, "A4_pruned": cert24.pruned, "A4_termination": format!("{:?}", cert24.termination),
                    "parity_k10": p10, "parity_k24": p24,
                    "A0_top10_identical_to_A2": bits(&s0, 10) == bits(&xs, 10),
                    "A1_top24_identical_to_A2": bits(&sab, 24) == bits(&xs, 24),
                    "envelope_multiplier_bits": cert10.k_multiplier.to_bits(),
                }));
            }
            (x, c10, c24, a0, ab) => {
                let reason = [x.err(), c10.err(), c24.err(), a0.err(), ab.err()].into_iter().flatten().next().unwrap_or("UNKNOWN");
                refusals += 1;
                rows.push(json!({"query_id": qid, "refusal": reason}));
            }
        }
    }
    let summary = json!({
        "label": label,
        "queries": qs.len(),
        "refusals": refusals,
        "answered": tot[0],
        "k10_parity_identical": tot[1],
        "k24_parity_identical": tot[2],
        "A2_evaluated_total": tot[3],
        "A3_evaluated_total": tot[4],
        "A4_evaluated_total": tot[5],
        "A3_pruned_total": tot[6],
        "A4_pruned_total": tot[7],
        "A0_top10_identical_to_A2": tot[8],
        "A1_top24_identical_to_A2": tot[9],
        "queries_with_envelope_violation": tot[10],
        "queries_both_certified": tot[11],
        "audited_candidates": evaluated_audited,
        "envelope_violations": violations,
        "max_final_over_key": max_ratio,
        "min_slack": min_slack,
    });
    Ok((summary, Value::Array(rows)))
}

fn scale(args: &[String]) -> Result<()> {
    if args.len() != 10 {
        bail!("usage: scale <label> <docs> <tokens> <groups> <regime> <burst> <id_rate> <queries> <seed> <out>");
    }
    let label = &args[0];
    let docs: usize = args[1].parse()?;
    let len: usize = args[2].parse()?;
    let groups: usize = args[3].parse()?;
    let regime = args[4].as_str();
    let burst: f64 = args[5].parse()?;
    let id_rate: f64 = args[6].parse()?;
    let nq: usize = args[7].parse()?;
    let seed: u64 = args[8].parse()?;
    let out = PathBuf::from(&args[9]);
    if groups > 32 {
        bail!("groups {groups} > 32: generated but not executable under the cap-32 reference");
    }
    let (corp, ids_docs) = corpus(docs, len, regime, burst, id_rate, seed);
    let mut hasher = Sha256::new();
    for s in &corp {
        hasher.update(s.as_bytes());
        hasher.update(b"\n");
    }
    let corpus_sha = format!("{:x}", hasher.finalize());
    let qtexts = queries(&corp, groups, nq, seed);
    let qs: Vec<(String, String)> = qtexts.into_iter().enumerate().map(|(i, t)| (format!("Q{i:03}"), t)).collect();
    let passages: Vec<PassageRecord> = corp.into_iter().enumerate().map(|(i, s)| passage(i as u64, s)).collect();
    let (summary, rows) = run_dataset(label, &passages, &qs)?;
    let doc = json!({
        "schema": "fob_v4_01b.dev_scale/v1",
        "developmental_only": true,
        "corpus": {"docs": docs, "tokens_per_doc": len, "regime": regime, "burst_rate": burst,
                   "identifier_rate": id_rate, "identifier_docs": ids_docs, "seed": seed,
                   "corpus_sha256": corpus_sha},
        "queries": {"count": nq, "groups": groups, "seed": seed},
        "summary": summary,
        "per_query": rows,
    });
    fs::write(&out, serde_json::to_vec(&doc)?)?;
    println!("{}", serde_json::to_string(&doc["summary"])?);
    Ok(())
}

fn longprose(args: &[String]) -> Result<()> {
    if args.len() != 3 {
        bail!("usage: longprose <sections.json> <smoke_queries.json> <out>");
    }
    let sections: Value = serde_json::from_reader(BufReader::new(File::open(PathBuf::from(&args[0]))?))
        .context("sections")?;
    let smoke: Value = serde_json::from_reader(BufReader::new(File::open(PathBuf::from(&args[1]))?))
        .context("smoke")?;
    let passages: Vec<PassageRecord> = sections["sections"]
        .as_array()
        .context("sections list")?
        .iter()
        .enumerate()
        .map(|(i, s)| passage(i as u64, s["text"].as_str().unwrap_or("").to_string()))
        .collect();
    let qs: Vec<(String, String)> = smoke["queries"]
        .as_array()
        .context("queries list")?
        .iter()
        .map(|q| (q["smoke_id"].as_str().unwrap_or("").to_string(), q["text"].as_str().unwrap_or("").to_string()))
        .collect();
    let (summary, rows) = run_dataset("LONGPROSE-DEV-V01", &passages, &qs)?;
    let doc = json!({
        "schema": "fob_v4_01b.dev_longprose/v1",
        "developmental_only": true,
        "summary": summary,
        "per_query": rows,
    });
    fs::write(PathBuf::from(&args[2]), serde_json::to_vec(&doc)?)?;
    println!("{}", serde_json::to_string(&doc["summary"])?);
    Ok(())
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    match a.first().map(String::as_str) {
        Some("scale") => scale(&a[1..]),
        Some("longprose") => longprose(&a[1..]),
        _ => bail!("usage: v4_01b_dev scale|longprose ..."),
    }
}
