//! One-pass, fail-closed IG-01M LONGPROSE P2 access trace.
//!
//! Usage: ig01m-longprose <sections.json> <queries.json> <output.jsonl> <attempt-id>
//! The inputs are content-bound to the frozen LONGPROSE-DEV-V01 identities. Query text is never
//! persisted; each trace stores its stable public query id and SHA-256 digest.

use std::fs;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use gen_engine::ig01m_output::{ExpectedPopulation, Observation, PopulationWriter};
use gen_engine::pos_store::{counters, ig01m_trace_begin_query, ig01m_trace_end_query};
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

fn file_sha256(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn source_binding(sections_sha: &str, queries_sha: &str) -> String {
    let mut h = Sha256::new();
    h.update(b"IG01M-LONGPROSE-DEV-V01-P2\0");
    h.update(sections_sha.as_bytes());
    h.update(b"\0");
    h.update(queries_sha.as_bytes());
    format!("{:x}", h.finalize())
}

fn access_event_json(event: gen_engine::pos_store::Ig01mAccessEvent) -> Value {
    json!({
        "workload": event.workload,
        "query_seq": event.query_seq,
        "query_digest": hex_digest(&event.query_digest),
        "operation_seq": event.operation_seq,
        "parent_event": event.parent_event,
        "operation": format!("{:?}", event.operation),
        "namespace": event.namespace,
        "doc": event.doc,
        "term_id": event.term_id,
        "classification": format!("{:?}", event.classification),
        "outcome": format!("{:?}", event.outcome),
        "header_visits": event.header_visits,
        "header_bytes_inspected": event.header_bytes_inspected,
        "payload_bytes_accessed": event.payload_bytes_accessed,
        "materialized_spans": event.materialized_spans,
        "materialized_occurrences": event.materialized_occurrences,
        "scratch_bytes_before": event.scratch_bytes_before,
        "scratch_bytes_after": event.scratch_bytes_after,
        "navigator_reused_prefix": event.navigator_reused_prefix,
        "navigator_scanned_headers": event.navigator_scanned_headers,
        "navigator_fallback": event.navigator_fallback,
        "navigator_cached_entries": event.navigator_cached_entries,
        "navigator_cached_blocks": event.navigator_cached_blocks,
        "navigator_cached_chunks": event.navigator_cached_chunks,
        "navigator_reserved_bytes": event.navigator_reserved_bytes,
    })
}

fn hex_digest(bytes: &[u8; 32]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    ensure!(
        args.len() == 4,
        "usage: ig01m-longprose <sections.json> <queries.json> <output.jsonl> <attempt-id>"
    );
    let sections_path = PathBuf::from(&args[0]);
    let queries_path = PathBuf::from(&args[1]);
    let output_path = PathBuf::from(&args[2]);
    let attempt_id = args[3].clone();

    let section_bytes = fs::read(&sections_path)
        .with_context(|| format!("read sections {}", sections_path.display()))?;
    let query_bytes = fs::read(&queries_path)
        .with_context(|| format!("read queries {}", queries_path.display()))?;
    let sections_sha = file_sha256(&section_bytes);
    let queries_sha = file_sha256(&query_bytes);
    ensure!(
        sections_sha == SECTIONS_SHA256,
        "sections input identity mismatch: {sections_sha}"
    );
    ensure!(
        queries_sha == QUERIES_SHA256,
        "queries input identity mismatch: {queries_sha}"
    );

    let sections: Value = serde_json::from_slice(&section_bytes).context("parse sections")?;
    let queries: Value = serde_json::from_slice(&query_bytes).context("parse queries")?;
    let section_rows = sections["sections"].as_array().context("sections array")?;
    let query_rows = queries["queries"].as_array().context("queries array")?;
    ensure!(
        section_rows.len() == EXPECTED_DOCS,
        "document count mismatch: {}",
        section_rows.len()
    );
    ensure!(
        query_rows.len() == EXPECTED_QUERIES,
        "query count mismatch: {}",
        query_rows.len()
    );

    let mut passages = Vec::with_capacity(section_rows.len());
    for (i, row) in section_rows.iter().enumerate() {
        passages.push(PassageRecord {
            id: i as u64,
            title: String::new(),
            text: row["text"].as_str().context("section text")?.to_owned(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        });
    }

    let source_sha = source_binding(&sections_sha, &queries_sha);
    let workload_id = if cfg!(feature = "idx_p2_restart") {
        "ig01m-longprose-dev-v01:p2:v3-ab:every-8-span-restart-v01"
    } else if cfg!(feature = "idx_p2_nav_reuse") {
        "ig01m-longprose-dev-v01:p2:v3-ab:bounded-query-local-chunked-nav-v02"
    } else {
        "ig01m-longprose-dev-v01:p2:v3-ab:reference-walk-v01"
    }
    .to_owned();
    let expected = ExpectedPopulation {
        attempt_id: attempt_id.clone(),
        workload_id: workload_id.clone(),
        source_sha256: source_sha.clone(),
        observation_count: EXPECTED_QUERIES as u64,
    };
    let engine =
        GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let mut workspace = engine.workspace();
    let mut telemetry = TelemetryOff;
    let mut writer = PopulationWriter::create(&output_path, expected.clone())
        .with_context(|| format!("create output {}", output_path.display()))?;
    let mut aggregate = [0_u64; 4];
    let mut total_events = 0_u64;
    let mut failed_queries = Vec::new();
    let campaign_started = Instant::now();

    for (sequence, row) in query_rows.iter().enumerate() {
        let query_id = row["smoke_id"].as_str().context("query smoke_id")?;
        let query_text = row["text"].as_str().context("query text")?;
        ensure!(
            !query_id.is_empty(),
            "empty query id at sequence {sequence}"
        );
        let query_digest: [u8; 32] = Sha256::digest(query_text.as_bytes()).into();
        let query_digest_hex = hex_digest(&query_digest);
        counters::reset();
        ig01m_trace_begin_query(1, sequence as u32, query_digest).map_err(anyhow::Error::msg)?;
        let query_started = Instant::now();
        let plan = QueryPlan {
            query: query_text,
            pool: CandidatePoolPolicy::ExactLimit(150),
            menu_depth: 24,
            budget: DeliveryBudget {
                items: 24,
                bytes: 32_768,
                tokens: Some(1_500),
            },
        };

        let execution = engine.acquire_score(plan, &mut workspace, &mut telemetry);
        let (status, candidate_count, menu_ids, packed_ids, packing, error) = match execution {
            Ok(scored) => {
                let candidate_count = scored.candidate_count();
                let menu = scored.select_menu(&mut telemetry);
                let menu_ids = menu.ids().to_vec();
                let outcome = menu.pack(&[], &[], &mut telemetry);
                let summary = outcome.summary;
                (
                    "completed",
                    candidate_count,
                    menu_ids,
                    outcome.packed_ids().to_vec(),
                    json!({
                        "complete": summary.complete,
                        "used_bytes": summary.used_bytes,
                        "used_tokens": summary.used_tokens,
                        "n_foils_packed": summary.n_foils_packed,
                        "n_stale_packed": summary.n_stale_packed,
                        "stale_evidence_excluded": summary.stale_evidence_excluded,
                    }),
                    Value::Null,
                )
            }
            Err(error) => {
                failed_queries.push(query_id.to_owned());
                (
                    "query_error",
                    0,
                    Vec::new(),
                    Vec::new(),
                    Value::Null,
                    json!(error),
                )
            }
        };
        let elapsed_ns = query_started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
        let events = ig01m_trace_end_query().map_err(anyhow::Error::msg)?;
        let native = counters::snapshot();
        let mut event_totals = [0_u64; 4];
        for (i, event) in events.iter().enumerate() {
            ensure!(
                event.query_seq == sequence as u32,
                "trace query sequence mismatch"
            );
            ensure!(
                event.query_digest == query_digest,
                "trace query digest mismatch"
            );
            ensure!(
                event.operation_seq == i as u32,
                "trace operation sequence mismatch"
            );
            event_totals[0] += event.materialized_spans;
            event_totals[1] += event.materialized_occurrences;
            event_totals[2] += event.payload_bytes_accessed;
            event_totals[3] += event.header_visits;
        }
        ensure!(
            event_totals == native,
            "event/native counter mismatch for {query_id}: {event_totals:?} != {native:?}"
        );
        for i in 0..4 {
            aggregate[i] = aggregate[i].saturating_add(native[i]);
        }
        total_events = total_events.saturating_add(events.len() as u64);
        let scratch = workspace.scratch_capacity_snapshot();
        writer
            .append(&Observation {
                attempt_id: attempt_id.clone(),
                workload_id: workload_id.clone(),
                source_sha256: source_sha.clone(),
                sequence: sequence as u64,
                payload: json!({
                    "query_id": query_id,
                    "query_sequence": sequence,
                    "query_sha256": query_digest_hex,
                    "status": status,
                    "error": error,
                    "elapsed_ns": elapsed_ns,
                    "candidate_count": candidate_count,
                    "menu_ids": menu_ids,
                    "packed_ids": packed_ids,
                    "packing": packing,
                    "workspace_scratch_capacity_bytes": scratch,
                    "navigator_workspace_capacity_bytes": workspace.navigator_capacity_bytes(),
                    "native_counters": {
                        "materialized_spans": native[0],
                        "materialized_occurrences": native[1],
                        "payload_bytes": native[2],
                        "header_visits": native[3],
                    },
                    "event_count": events.len(),
                    "events": events.into_iter().map(access_event_json).collect::<Vec<_>>(),
                }),
            })
            .map_err(anyhow::Error::msg)?;
    }

    let elapsed_ms = campaign_started.elapsed().as_millis() as u64;
    let receipt = writer.finish().map_err(anyhow::Error::msg)?;
    println!(
        "{}",
        json!({
            "schema": "genesis.ig01m.longprose-trace-summary/v2",
            "attempt_id": attempt_id,
            "workload_id": workload_id,
            "sections_sha256": sections_sha,
            "queries_sha256": queries_sha,
            "source_sha256": source_sha,
            "execution_identity": {
                "crate_source_tree_sha256": env!("PHOENIX_BUILD_SOURCE_TREE_SHA256"),
                "cargo_manifest_sha256": env!("PHOENIX_BUILD_MANIFEST_SHA256"),
                "cargo_lock_sha256": env!("PHOENIX_BUILD_LOCKFILE_SHA256"),
                "compiled_source_file_count": env!("PHOENIX_BUILD_SOURCE_FILE_COUNT"),
                "features": if cfg!(feature = "idx_p2_restart") {
                    vec!["o1_compact", "w1_active", "idx_p2", "idx_p2_restart", "ig01m_instrument"]
                } else if cfg!(feature = "idx_p2_nav_reuse") {
                    vec!["o1_compact", "w1_active", "idx_p2", "idx_p2_nav_reuse", "ig01m_instrument"]
                } else {
                    vec!["o1_compact", "w1_active", "idx_p2", "ig01m_instrument"]
                },
                "navigation_policy": if cfg!(feature = "idx_p2_restart") {
                    "static_exact_every_8_span_restart_directory_v01"
                } else if cfg!(feature = "idx_p2_nav_reuse") {
                    "bounded_query_local_chunked_prefix_cache_v02"
                } else {
                    "unchanged_p2_walk_block_reference"
                }
            },
            "documents": passages.len(),
            "queries": EXPECTED_QUERIES,
            "trace_events": total_events,
            "failed_queries": failed_queries,
            "aggregate_native_counters": {
                "materialized_spans": aggregate[0],
                "materialized_occurrences": aggregate[1],
                "payload_bytes": aggregate[2],
                "header_visits": aggregate[3],
            },
            "elapsed_ms": elapsed_ms,
            "observation_count": receipt.observation_count,
            "observation_sha256": receipt.observation_sha256,
            "output_bytes": receipt.file_bytes,
            "output_path": output_path,
        })
    );
    ensure!(
        failed_queries.is_empty(),
        "one or more queries failed; population preserved but incomplete"
    );
    if receipt.observation_count != EXPECTED_QUERIES as u64 {
        bail!("persisted observation count mismatch");
    }
    Ok(())
}
