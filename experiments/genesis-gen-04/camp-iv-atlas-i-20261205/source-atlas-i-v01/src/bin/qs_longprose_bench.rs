//! Clean matched Q0/Q1/Q2 timing for the frozen LONGPROSE development workload.
//!
//! Usage: qs-longprose-bench <sections.json> <queries.json> <output.json> <arm> <block>

use std::fs;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{ensure, Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, TelemetryOff,
    V3Config,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const SECTIONS_SHA256: &str = "4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb";
const QUERIES_SHA256: &str = "cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c";
const EXPECTED_DOCS: usize = 101;
const EXPECTED_QUERIES: usize = 36;
const MEASURED_PASSES: usize = 5;

fn sha256(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn update_ids(hash: &mut Sha256, ids: &[u64]) {
    hash.update((ids.len() as u64).to_le_bytes());
    for id in ids { hash.update(id.to_le_bytes()); }
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(150),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    ensure!(args.len() == 5,
        "usage: qs-longprose-bench <sections.json> <queries.json> <output.json> <arm> <block>");
    let sections_path = PathBuf::from(&args[0]);
    let queries_path = PathBuf::from(&args[1]);
    let output_path = PathBuf::from(&args[2]);
    let arm = &args[3];
    let block: usize = args[4].parse().context("block number")?;

    let sections_bytes = fs::read(&sections_path)?;
    let queries_bytes = fs::read(&queries_path)?;
    let sections_sha = sha256(&sections_bytes);
    let queries_sha = sha256(&queries_bytes);
    ensure!(sections_sha == SECTIONS_SHA256, "section input identity mismatch: {sections_sha}");
    ensure!(queries_sha == QUERIES_SHA256, "query input identity mismatch: {queries_sha}");
    let sections: Value = serde_json::from_slice(&sections_bytes)?;
    let queries: Value = serde_json::from_slice(&queries_bytes)?;
    let section_rows = sections["sections"].as_array().context("sections array")?;
    let query_rows = queries["queries"].as_array().context("queries array")?;
    ensure!(section_rows.len() == EXPECTED_DOCS, "expected 101 frozen sections");
    ensure!(query_rows.len() == EXPECTED_QUERIES, "expected 36 frozen queries");

    let mut passages = Vec::with_capacity(section_rows.len());
    for (index, row) in section_rows.iter().enumerate() {
        passages.push(PassageRecord {
            id: index as u64,
            title: String::new(),
            text: row["text"].as_str().context("section text")?.to_owned(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        });
    }

    let build_started = Instant::now();
    let mut engine = GenEngine::build_v3(&passages, true, V3Config::v3_ab())
        .map_err(anyhow::Error::msg)?;
    engine.compact_exact_capacities();
    let build_ns = build_started.elapsed().as_nanos();
    let mut workspace = engine.workspace();
    let mut telemetry = TelemetryOff;
    for row in query_rows {
        let query = row["text"].as_str().context("query text")?;
        engine.run::<TelemetryOff>(plan(query), &mut workspace, &[], &[], &mut telemetry)
            .map_err(anyhow::Error::msg)?;
    }

    let mut elapsed_ns = Vec::with_capacity(EXPECTED_QUERIES * MEASURED_PASSES);
    let mut result_digest = Sha256::new();
    for pass in 0..MEASURED_PASSES {
        for (sequence, row) in query_rows.iter().enumerate() {
            let query_id = row["smoke_id"].as_str().context("query smoke_id")?;
            let query = row["text"].as_str().context("query text")?;
            let started = Instant::now();
            let result = engine.run::<TelemetryOff>(plan(query), &mut workspace, &[], &[], &mut telemetry)
                .map_err(anyhow::Error::msg)?;
            elapsed_ns.push(started.elapsed().as_nanos().min(u64::MAX as u128) as u64);
            result_digest.update((pass as u64).to_le_bytes());
            result_digest.update((sequence as u64).to_le_bytes());
            result_digest.update(query_id.as_bytes());
            update_ids(&mut result_digest, result.menu_ids());
            update_ids(&mut result_digest, result.packed_ids());
        }
    }

    let mut ranked_digest = Sha256::new();
    let mut candidates = Vec::with_capacity(150);
    for (sequence, row) in query_rows.iter().take(32).enumerate() {
        let query = row["text"].as_str().context("query text")?;
        let scored = engine.acquire_score(plan(query), &mut workspace, &mut telemetry)
            .map_err(anyhow::Error::msg)?;
        scored.candidate_snapshot_into(&mut candidates);
        ranked_digest.update((sequence as u64).to_le_bytes());
        ranked_digest.update((candidates.len() as u64).to_le_bytes());
        for &(id, score) in &candidates {
            ranked_digest.update(id.to_le_bytes());
            ranked_digest.update(score.to_bits().to_le_bytes());
        }
    }

    elapsed_ns.sort_unstable();
    let percentile = |p: usize| elapsed_ns[((elapsed_ns.len() - 1) * p).div_ceil(100)];
    let result = json!({
        "schema": "genesis.quicksilver.longprose-clean-timing/v1",
        "arm": arm,
        "paired_block": block,
        "input_sections_sha256": sections_sha,
        "input_queries_sha256": queries_sha,
        "documents": EXPECTED_DOCS,
        "unique_queries": EXPECTED_QUERIES,
        "warmup_passes": 1,
        "measured_passes": MEASURED_PASSES,
        "query_executions": elapsed_ns.len(),
        "capacity_compacted": true,
        "build_and_compaction_ns": build_ns.to_string(),
        "query_ns_sorted": elapsed_ns,
        "p50_ns": percentile(50),
        "p95_ns": percentile(95),
        "p99_ns": percentile(99),
        "menu_and_delivery_sha256": format!("{:x}", result_digest.finalize()),
        "ranked_candidates_first_32_sha256": format!("{:x}", ranked_digest.finalize()),
    });
    fs::write(&output_path, serde_json::to_vec_pretty(&result)?)?;
    println!("wrote {}", output_path.display());
    Ok(())
}
