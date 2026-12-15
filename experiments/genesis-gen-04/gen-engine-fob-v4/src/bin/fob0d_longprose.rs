//! FOB-0C LONGPROSE-DEV baseline runner (developmental; computational stress instrument).
//! Frozen V3-A and V3-AB over the 101 prepared sections and 36 smoke queries. Counts use the sink (build with
//! `--cfg fob_sink`); latency and allocation are measured with the sink disabled in a separate pass.
//! Usage: fob0d_longprose <sections.json> <smoke.json> <out.json>

use std::fs;
use std::hint::black_box;
use std::time::Instant;

use anyhow::{Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, TelemetryOff, V3Config};
use serde_json::{json, Value};

fn plan(q: &str) -> QueryPlan<'_> {
    QueryPlan {
        query: q,
        pool: CandidatePoolPolicy::ExactLimit(150),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn pct(s: &[f64], q: f64) -> f64 {
    if s.is_empty() {
        return f64::NAN;
    }
    s[((s.len() as f64 - 1.0) * q).round() as usize]
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().collect();
    let sections: Value = serde_json::from_str(&fs::read_to_string(&a[1])?)?;
    let smoke: Value = serde_json::from_str(&fs::read_to_string(&a[2])?)?;
    let secs = sections["sections"].as_array().context("sections")?;
    let passages: Vec<PassageRecord> = secs
        .iter()
        .enumerate()
        .map(|(i, s)| PassageRecord {
            id: i as u64,
            title: s["section_id"].as_str().unwrap_or("").to_string(),
            text: s["text"].as_str().unwrap_or("").to_string(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect();
    let qs: Vec<(String, String, usize)> = smoke["queries"]
        .as_array()
        .context("queries")?
        .iter()
        .map(|q| (q["smoke_id"].as_str().unwrap_or("").into(), q["text"].as_str().unwrap_or("").into(), q["groups"].as_u64().unwrap_or(0) as usize))
        .collect();
    let total_tokens: usize = passages.iter().map(|p| p.text.split_whitespace().count()).sum();
    let mut vocab = std::collections::HashSet::new();
    let mut postings = 0usize;
    for p in &passages {
        let mut seen = std::collections::HashSet::new();
        for t in p.text.split(|c: char| !(c.is_alphanumeric() || c == '_')).filter(|s| !s.is_empty()) {
            let l = t.to_lowercase();
            vocab.insert(l.clone());
            seen.insert(l);
        }
        postings += seen.len();
    }
    let mut arms = serde_json::Map::new();
    for (name, cfg) in [("V3-A", V3Config::v3_a()), ("V3-AB", V3Config::v3_ab())] {
        let engine = GenEngine::build_v3(&passages, true, cfg).map_err(anyhow::Error::msg)?;
        let mut off = TelemetryOff;
        // Latency and allocation (sink off, this build): warm sweeps over the smoke set.
        let mut ws = engine.workspace();
        for (_, q, _) in &qs {
            let _ = engine.run(plan(q), &mut ws, &[], &[], &mut off);
        }
        let mut lat = Vec::new();
        for _ in 0..11 {
            for (_, q, _) in &qs {
                let st = Instant::now();
                let r = engine.run(plan(q), &mut ws, &[], &[], &mut off);
                if let Ok(o) = &r {
                    black_box(o.packed_ids().len());
                }
                lat.push(st.elapsed().as_secs_f64() * 1e6);
            }
        }
        lat.sort_by(f64::total_cmp);
        // Structural and acceptance counts per query (sink on in the instrumented build).
        let mut per = Vec::new();
        #[cfg(fob_sink)]
        {
            let mut sws = engine.workspace();
            sws.enable_fob_observation(1 << 16);
            for (id, q, g) in &qs {
                let deliv = match engine.run(plan(q), &mut sws, &[], &[], &mut off) {
                    Ok(o) => o.packed_ids().len(),
                    Err(_) => 0,
                };
                let ob = sws.fob_observation().expect("obs");
                per.push(json!({"smoke_id": id, "groups": g, "touched": ob.touched_total, "v3_eligible": ob.v3_inventory.len(),
                                "structurally_scored": ob.pool_order.len(), "menu": ob.menu.len(), "delivered": deliv}));
            }
        }
        #[cfg(not(fob_sink))]
        {
            let _ = &mut per;
        }
        arms.insert(
            name.to_string(),
            json!({"warm_p50_us": pct(&lat, 0.5), "warm_p95_us": pct(&lat, 0.95), "warm_p99_us": pct(&lat, 0.99), "samples": lat.len(), "per_query": per}),
        );
    }
    let doc = json!({
        "schema": "fob_v4.longprose_run/v1", "developmental_only": true,
        "collection": {"sections": passages.len(), "total_words": total_tokens, "distinct_terms": vocab.len(), "postings_distinct_section_term": postings,
                       "posting_density_postings_per_term": postings as f64 / vocab.len().max(1) as f64},
        "smoke_queries": qs.len(), "arms": arms,
        "bound_compression": "UNCOMPUTED: no bound-compression telemetry is exported for this collection",
        "retrieval_quality": "not claimed (computational stress instrument)"
    });
    fs::write(&a[3], serde_json::to_vec_pretty(&doc)?)?;
    println!("longprose: sections={} words={} vocab={} postings={} -> {}", passages.len(), total_tokens, vocab.len(), postings, a[3]);
    Ok(())
}
