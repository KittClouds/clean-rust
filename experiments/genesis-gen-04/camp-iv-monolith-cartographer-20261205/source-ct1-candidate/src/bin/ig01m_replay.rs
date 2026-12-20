//! A003 M5: build-only P2 geometry extraction plus deterministic replay of a frozen trace.
//!
//! This binary does not issue retrieval queries or alter the index. It reconstructs the frozen
//! LONGPROSE P2 generation, independently enumerates its encoded headers, validates the earlier
//! one-pass access trace, and evaluates offline restart/reuse models against that trace.

use std::collections::{HashMap, HashSet};
use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader};
use std::path::PathBuf;

use anyhow::{bail, ensure, Context, Result};
use gen_engine::pos_store::{Ig01mStreamBlock, Ig01mStreamHeader};
use gen_engine::{GenEngine, PassageRecord, V3Config};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const SECTIONS_SHA256: &str =
    "4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb";
const QUERIES_SHA256: &str =
    "cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c";
const TRACE_ATTEMPT: &str = "ig01m-a003-longprose-p2-r02";
const TRACE_WORKLOAD: &str = "ig01m-longprose-dev-v01:p2:v3-ab:single-pass";
const EXPECTED_DOCS: usize = 101;
const EXPECTED_QUERIES: usize = 36;
const QUERY_LOCAL_SCRATCH_BUDGET: u64 = 1_048_576;

type StreamKey = (u32, u8);
type OccurrenceKey = (u32, u8, u32);

#[derive(Clone, Copy, Default)]
struct Metrics {
    header_visits: u64,
    header_bytes: u64,
    payload_bytes: u64,
    spans: u64,
    occurrences: u64,
}

#[derive(Clone)]
struct Access {
    sequence: u32,
    operation_sequence: u32,
    parent_event: Option<u32>,
    operation: String,
    classification: String,
    outcome: String,
    stream: StreamKey,
    term_id: Option<u32>,
    query_digest: String,
    actual: Metrics,
}

#[derive(Clone, Copy)]
struct ScanResult {
    metrics: Metrics,
    stop_exclusive: usize,
    found_index: Option<usize>,
    expected_outcome: &'static str,
}

fn sha256(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn source_binding(sections_sha: &str, queries_sha: &str) -> String {
    let mut hash = Sha256::new();
    hash.update(b"IG01M-LONGPROSE-DEV-V01-P2\0");
    hash.update(sections_sha.as_bytes());
    hash.update(b"\0");
    hash.update(queries_sha.as_bytes());
    format!("{:x}", hash.finalize())
}

fn read_jsonl(path: &PathBuf) -> Result<Vec<Value>> {
    BufReader::new(File::open(path).with_context(|| format!("open {}", path.display()))?)
        .lines()
        .enumerate()
        .map(|(line_number, line)| {
            let line = line.with_context(|| format!("read {} line {}", path.display(), line_number + 1))?;
            serde_json::from_str(&line)
                .with_context(|| format!("parse {} line {}", path.display(), line_number + 1))
        })
        .collect()
}

fn u64_at(value: &Value, field: &str) -> Result<u64> {
    value[field]
        .as_u64()
        .with_context(|| format!("missing unsigned field {field}"))
}

fn string_at<'a>(value: &'a Value, field: &str) -> Result<&'a str> {
    value[field]
        .as_str()
        .with_context(|| format!("missing string field {field}"))
}

fn parse_access(sequence: u32, value: &Value) -> Result<Access> {
    let term_id = match value.get("term_id") {
        Some(Value::Null) | None => None,
        Some(value) => Some(
            value
                .as_u64()
                .context("term_id is not an unsigned integer")?
                .try_into()
                .context("term_id exceeds u32")?,
        ),
    };
    let parent_event = match value.get("parent_event") {
        Some(Value::Null) | None => None,
        Some(value) => Some(
            value
                .as_u64()
                .context("parent_event is not an unsigned integer")?
                .try_into()
                .context("parent_event exceeds u32")?,
        ),
    };
    Ok(Access {
        sequence,
        operation_sequence: u64_at(value, "operation_seq")?
            .try_into()
            .context("operation_seq exceeds u32")?,
        parent_event,
        operation: string_at(value, "operation")?.to_owned(),
        classification: string_at(value, "classification")?.to_owned(),
        outcome: string_at(value, "outcome")?.to_owned(),
        stream: (
            u64_at(value, "doc")?.try_into().context("doc exceeds u32")?,
            u64_at(value, "namespace")?
                .try_into()
                .context("namespace exceeds u8")?,
        ),
        term_id,
        query_digest: string_at(value, "query_digest")?.to_owned(),
        actual: Metrics {
            header_visits: u64_at(value, "header_visits")?,
            header_bytes: u64_at(value, "header_bytes_inspected")?,
            payload_bytes: u64_at(value, "payload_bytes_accessed")?,
            spans: u64_at(value, "materialized_spans")?,
            occurrences: u64_at(value, "materialized_occurrences")?,
        },
    })
}

fn read_trace(path: &PathBuf, expected_source: &str) -> Result<(Vec<Access>, Value)> {
    let rows = read_jsonl(path)?;
    ensure!(rows.len() == EXPECTED_QUERIES + 2, "trace must have header, 36 observations, and completion row");
    let header = &rows[0];
    ensure!(string_at(header, "record_type")? == "header", "trace header missing");
    ensure!(string_at(header, "attempt_id")? == TRACE_ATTEMPT, "trace attempt binding mismatch");
    ensure!(string_at(header, "workload_id")? == TRACE_WORKLOAD, "trace workload binding mismatch");
    ensure!(string_at(header, "source_sha256")? == expected_source, "trace source binding mismatch");
    ensure!(u64_at(header, "expected_observations")? == EXPECTED_QUERIES as u64, "trace observation target mismatch");
    let complete = rows.last().context("trace completion row missing")?;
    ensure!(string_at(complete, "record_type")? == "complete", "trace did not complete");
    ensure!(u64_at(complete, "observation_count")? == EXPECTED_QUERIES as u64, "trace completion count mismatch");

    let mut accesses = Vec::new();
    for (index, row) in rows[1..rows.len() - 1].iter().enumerate() {
        ensure!(string_at(row, "record_type")? == "observation", "non-observation trace row");
        ensure!(string_at(row, "attempt_id")? == TRACE_ATTEMPT, "observation attempt mismatch");
        ensure!(string_at(row, "workload_id")? == TRACE_WORKLOAD, "observation workload mismatch");
        ensure!(string_at(row, "source_sha256")? == expected_source, "observation source mismatch");
        ensure!(u64_at(row, "sequence")? == index as u64, "observation sequence gap");
        let payload = &row["payload"];
        ensure!(u64_at(payload, "query_sequence")? == index as u64, "payload query sequence mismatch");
        let query_digest = string_at(payload, "query_sha256")?;
        let events = payload["events"].as_array().context("trace events array missing")?;
        for event in events {
            ensure!(string_at(event, "query_digest")? == query_digest, "event/query digest mismatch");
            accesses.push(parse_access(index as u32, event)?);
        }
    }
    Ok((accesses, complete.clone()))
}

fn ids(value: &Value) -> Result<Vec<u64>> {
    value
        .as_array()
        .context("expected ID array")?
        .iter()
        .map(|item| item.as_u64().context("ID array contains non-integer"))
        .collect()
}

fn historical_observations(path: &PathBuf) -> Result<Vec<Value>> {
    let observations: Vec<Value> = read_jsonl(path)?
        .into_iter()
        .filter(|row| row["record_type"] == "observation")
        .collect();
    ensure!(observations.len() == EXPECTED_QUERIES, "historical observation count mismatch: {}", observations.len());
    Ok(observations)
}

fn compare_projection(current: &[Value], historical: &[Value], include_work: bool) -> Result<(u64, Vec<Value>)> {
    ensure!(current.len() == historical.len(), "projection population size mismatch");
    let mut matches = 0_u64;
    let mut mismatches = Vec::new();
    for (sequence, (row, old)) in current.iter().zip(historical).enumerate() {
        let payload = &row["payload"];
        let current_digest = string_at(payload, "query_sha256")?;
        let old_digest = string_at(old, "query_sha256")?;
        let mut equal = current_digest == old_digest
            && u64_at(payload, "candidate_count")? == u64_at(old, "candidate_count")?
            && ids(&payload["menu_ids"])? == ids(&old["menu_ids"])?
            && ids(&payload["packed_ids"])? == ids(&old["delivered_ids"])?;
        if include_work {
            let counters = &payload["native_counters"];
            let work = &old["position_work"];
            equal &= u64_at(counters, "header_visits")? == u64_at(work, "directory_steps")?
                && u64_at(counters, "materialized_spans")? == u64_at(work, "spans")?
                && u64_at(counters, "materialized_occurrences")? == u64_at(work, "occurrences")?
                && u64_at(counters, "payload_bytes")? == u64_at(work, "bytes")?;
        }
        if equal {
            matches += 1;
        } else {
            mismatches.push(json!({"sequence": sequence, "old_query_sha256": old_digest, "new_query_sha256": current_digest}));
        }
    }
    Ok((matches, mismatches))
}

fn scan_result(
    block: Ig01mStreamBlock,
    headers: &[Ig01mStreamHeader],
    operation: &str,
    term_id: Option<u32>,
    occurrence_counts: &HashMap<OccurrenceKey, u32>,
    start: usize,
    include_prefix: bool,
) -> Result<ScanResult> {
    if operation == "FullEnumeration" {
        let mut metrics = Metrics {
            header_bytes: if include_prefix { u64::from(block.count_prefix_bytes) } else { 0 },
            spans: headers.len() as u64,
            ..Metrics::default()
        };
        for header in headers {
            metrics.header_visits += 1;
            metrics.header_bytes += u64::from(header.header_bytes);
            metrics.payload_bytes += u64::from(header.encoded_payload_bytes);
            metrics.occurrences += u64::from(
                *occurrence_counts
                    .get(&(header.doc, header.namespace, header.key_after))
                    .context("header missing occurrence census record")?,
            );
        }
        return Ok(ScanResult { metrics, stop_exclusive: headers.len(), found_index: None, expected_outcome: "Completed" });
    }

    let Some(term) = term_id else {
        return Ok(ScanResult {
            metrics: Metrics::default(),
            stop_exclusive: 0,
            found_index: None,
            expected_outcome: "Failed",
        });
    };
    let insertion = headers.partition_point(|header| header.key_after < term);
    let stop_exclusive = if insertion < headers.len() { insertion + 1 } else { headers.len() };
    let mut metrics = Metrics {
        header_bytes: if include_prefix { u64::from(block.count_prefix_bytes) } else { 0 },
        ..Metrics::default()
    };
    for header in headers.iter().take(stop_exclusive).skip(start) {
        metrics.header_visits += 1;
        metrics.header_bytes += u64::from(header.header_bytes);
    }
    let found_index = (insertion < headers.len() && headers[insertion].key_after == term).then_some(insertion);
    let expected_outcome = if operation == "SpanCount" { "Completed" } else if found_index.is_some() { "Hit" } else { "Miss" };
    if let Some(index) = found_index {
        if operation != "SpanCount" {
            let header = headers[index];
            metrics.payload_bytes = u64::from(header.encoded_payload_bytes);
            metrics.spans = 1;
            metrics.occurrences = u64::from(
                *occurrence_counts
                    .get(&(header.doc, header.namespace, header.key_after))
                    .context("hit missing occurrence census record")?,
            );
        }
    }
    Ok(ScanResult { metrics, stop_exclusive, found_index, expected_outcome })
}

fn add_metrics(target: &mut Metrics, add: Metrics) {
    target.header_visits = target.header_visits.saturating_add(add.header_visits);
    target.header_bytes = target.header_bytes.saturating_add(add.header_bytes);
    target.payload_bytes = target.payload_bytes.saturating_add(add.payload_bytes);
    target.spans = target.spans.saturating_add(add.spans);
    target.occurrences = target.occurrences.saturating_add(add.occurrences);
}

fn metric_json(metrics: Metrics) -> Value {
    json!({
        "header_visits": metrics.header_visits,
        "header_bytes_inspected": metrics.header_bytes,
        "payload_bytes_accessed": metrics.payload_bytes,
        "materialized_spans": metrics.spans,
        "materialized_occurrences": metrics.occurrences,
    })
}

fn replay_restart(
    interval: usize,
    accesses: &[Access],
    baselines: &[ScanResult],
    blocks: &HashMap<StreamKey, Ig01mStreamBlock>,
    headers: &HashMap<StreamKey, Vec<Ig01mStreamHeader>>,
    occurrence_counts: &HashMap<OccurrenceKey, u32>,
) -> Result<Value> {
    let mut directory: HashMap<StreamKey, Vec<Ig01mStreamHeader>> = HashMap::new();
    let mut checkpoint_count = 0_u64;
    let mut state_valid = true;
    let mut nonempty_streams = 0_u64;
    for (key, rows) in headers {
        if rows.is_empty() {
            continue;
        }
        nonempty_streams += 1;
        let mut entries = Vec::new();
        for (index, header) in rows.iter().enumerate().step_by(interval) {
            state_valid &= header.ordinal as usize == index
                && header.key_before.checked_add(header.key_delta) == Some(header.key_after)
                && header.header_start <= header.payload_start
                && header.payload_start <= header.payload_end
                && header.payload_end <= blocks.get(key).context("checkpoint block missing")?.end
                && header.payload_end - header.payload_start == header.encoded_payload_bytes;
            entries.push(*header);
        }
        checkpoint_count += entries.len() as u64;
        directory.insert(*key, entries);
    }

    let mut actual_total = Metrics::default();
    let mut replay_total = Metrics::default();
    let mut query_rows: Vec<Metrics> = vec![Metrics::default(); EXPECTED_QUERIES];
    let mut comparisons = 0_u64;
    let mut exact_results = 0_u64;
    let mut first_mismatch = None;
    let mut enumeration_events = 0_u64;

    for (index, access) in accesses.iter().enumerate() {
        add_metrics(&mut actual_total, access.actual);
        if access.operation == "FullEnumeration" {
            enumeration_events += 1;
        }
        let block = *blocks.get(&access.stream).context("trace stream block absent from P2 generation")?;
        let stream_headers = headers.get(&access.stream).map(Vec::as_slice).unwrap_or(&[]);
        let baseline = baselines[index];
        let Some(term) = access.term_id else {
            let replay = scan_result(block, stream_headers, &access.operation, None, occurrence_counts, 0, false)?;
            add_metrics(&mut replay_total, replay.metrics);
            add_metrics(&mut query_rows[access.sequence as usize], replay.metrics);
            if replay.metrics.header_visits != access.actual.header_visits { first_mismatch.get_or_insert(index); }
            continue;
        };

        let entries = directory.get(&access.stream).map(Vec::as_slice).unwrap_or(&[]);
        let mut lo = 0usize;
        let mut hi = entries.len();
        while lo < hi {
            let mid = lo + (hi - lo) / 2;
            comparisons += 1;
            if entries[mid].key_after <= term { lo = mid + 1; } else { hi = mid; }
        }
        let checkpoint = if lo == 0 { 0 } else { lo - 1 };
        let start = entries.get(checkpoint).map_or(0, |header| header.ordinal as usize);
        let replay = scan_result(block, stream_headers, &access.operation, Some(term), occurrence_counts, start, false)?;
        let same = replay.expected_outcome == access.outcome
            && replay.metrics.payload_bytes == access.actual.payload_bytes
            && replay.metrics.spans == access.actual.spans
            && replay.metrics.occurrences == access.actual.occurrences;
        if same { exact_results += 1; } else { first_mismatch.get_or_insert(index); }
        add_metrics(&mut replay_total, replay.metrics);
        add_metrics(&mut query_rows[access.sequence as usize], replay.metrics);
        let _ = baseline;
    }

    let state_bytes = checkpoint_count.saturating_mul(29);
    let directory_entry_bytes = checkpoint_count.saturating_mul(8);
    let stream_directory_bytes = nonempty_streams.saturating_mul(13);
    let reduction = actual_total.header_visits.saturating_sub(replay_total.header_visits);
    let reduction_pct = if actual_total.header_visits == 0 { 0.0 } else { 100.0 * reduction as f64 / actual_total.header_visits as f64 };
    let recoverable_pct = if actual_total.header_visits == 0 { 0.0 } else { 100.0 * reduction as f64 / actual_total.header_visits as f64 };
    Ok(json!({
        "interval_spans": interval,
        "checkpoint_count": checkpoint_count,
        "nonempty_stream_count": nonempty_streams,
        "complete_restart_state": {
            "fields": ["document_id:u32", "namespace_id:u8", "stream_block_end:u32", "span_ordinal:u32", "previous_term_key:u32", "header_start:u32", "payload_start:u32", "payload_end:u32"],
            "packed_state_width_bytes": 29,
            "checkpoint_directory_entry_fields": ["key_after:u32", "checkpoint_ordinal:u32"],
            "checkpoint_directory_entry_width_bytes": 8,
            "per_stream_directory_descriptor_width_bytes": 13,
            "restart_states_valid": state_valid
        },
        "modeled_metadata_bytes": {
            "restart_states": state_bytes,
            "checkpoint_directory_entries": directory_entry_bytes,
            "stream_directory_descriptors": stream_directory_bytes,
            "total": state_bytes + directory_entry_bytes + stream_directory_bytes,
            "allocator_and_alignment_overhead_measured": false
        },
        "baseline_header_visits": actual_total.header_visits,
        "restart_header_visits": replay_total.header_visits,
        "recovered_header_visits": reduction,
        "predicted_reduction_percent": reduction_pct,
        "recovered_share_of_observed_header_visits_percent": recoverable_pct,
        "directory_key_comparisons": comparisons,
        "directory_comparison_bytes_at_four_bytes_per_key": comparisons.saturating_mul(4),
        "enumeration_events_unchanged": enumeration_events,
        "exact_access_result_matches": exact_results,
        "required_access_result_matches": accesses.len() as u64,
        "first_mismatch_event": first_mismatch,
        "query_level_header_visits": query_rows.iter().enumerate().map(|(query, metrics)| json!({"query_sequence": query, "header_visits": metrics.header_visits})).collect::<Vec<_>>(),
        "trigger_screen": {
            "predicted_reduction_at_least_50_percent": reduction_pct >= 50.0,
            "recovered_visits_at_least_25_percent_of_observed": recoverable_pct >= 25.0,
            "current_matched_p1_p2_allocator_live_screen_available": false,
            "classification": "UNEVALUABLE_FROM_AVAILABLE_EVIDENCE",
            "reason": "The current matched 100K P1/P2 retained-allocation measurements did not publish because the compact-sidecar comparison attempts failed; modeled metadata is reported but cannot replace the required measured memory screen."
        }
    }))
}

fn replay_query_local_reuse(
    accesses: &[Access],
    baselines: &[ScanResult],
    blocks: &HashMap<StreamKey, Ig01mStreamBlock>,
    headers: &HashMap<StreamKey, Vec<Ig01mStreamHeader>>,
    occurrence_counts: &HashMap<OccurrenceKey, u32>,
) -> Result<Value> {
    let mut modeled_visits = 0_u64;
    let mut baseline_visits = 0_u64;
    let mut repeated_key_events = 0_u64;
    let mut repeated_key_saved = 0_u64;
    let mut same_stream_new_key_events = 0_u64;
    let mut same_stream_saved = 0_u64;
    let mut descriptor_reuses = 0_u64;
    let mut descriptor_bytes_saved = 0_u64;
    let mut cache_hit_results = 0_u64;
    let mut uncached_fallbacks = 0_u64;
    let mut peak_scratch = 0_u64;
    let mut query_maxima = vec![0_u64; EXPECTED_QUERIES];
    let mut replay_matches = 0_u64;

    let mut active_query = None;
    let mut stream_prefixes: HashMap<StreamKey, usize> = HashMap::new();
    let mut seen_keys: HashSet<OccurrenceKey> = HashSet::new();
    let mut cached_header_count = 0_u64;
    let mut cached_key_count = 0_u64;
    let mut current_scratch = 0_u64;

    for (index, access) in accesses.iter().enumerate() {
        if active_query != Some(access.sequence) {
            active_query = Some(access.sequence);
            stream_prefixes.clear();
            seen_keys.clear();
            cached_header_count = 0;
            cached_key_count = 0;
            current_scratch = 0;
        }
        let baseline = baselines[index];
        baseline_visits = baseline_visits.saturating_add(access.actual.header_visits);
        if access.operation != "SelectiveLookup" || access.term_id.is_none() {
            modeled_visits = modeled_visits.saturating_add(access.actual.header_visits);
            continue;
        }
        let term = access.term_id.context("selective access has no term")?;
        let key = (access.stream.0, access.stream.1, term);
        let block = *blocks.get(&access.stream).context("reuse stream block missing")?;
        let stream_headers = headers.get(&access.stream).map(Vec::as_slice).unwrap_or(&[]);
        let scan = scan_result(block, stream_headers, "SelectiveLookup", Some(term), occurrence_counts, 0, true)?;
        let was_repeated_key = seen_keys.contains(&key);
        if access.classification == "RepeatedKey" { repeated_key_events += 1; }

        let existing_prefix = stream_prefixes.get(&access.stream).copied();
        let descriptor_reused = existing_prefix.is_some();
        if descriptor_reused {
            descriptor_reuses += 1;
            descriptor_bytes_saved += u64::from(block.count_prefix_bytes);
        }
        let mut new_header_count = 0usize;
        let mut header_visits = scan.metrics.header_visits;
        let mut repeated_saved_pending = 0_u64;
        let mut same_stream_saved_pending = 0_u64;
        if was_repeated_key {
            header_visits = 0;
            repeated_saved_pending = scan.metrics.header_visits;
        } else if let Some(prefix_len) = existing_prefix {
            if scan.stop_exclusive <= prefix_len {
                header_visits = 0;
                same_stream_saved_pending = scan.metrics.header_visits;
            } else {
                new_header_count = scan.stop_exclusive.saturating_sub(prefix_len);
                header_visits = new_header_count as u64;
                same_stream_saved_pending = scan.metrics.header_visits.saturating_sub(header_visits);
            }
        } else {
            new_header_count = scan.stop_exclusive;
        }

        let needs_descriptor = !descriptor_reused;
        let needs_key_entry = !was_repeated_key;
        let additional = if needs_descriptor { 13 } else { 0 }
            + (new_header_count as u64).saturating_mul(16)
            + if needs_key_entry { 16 } else { 0 };
        if current_scratch.saturating_add(additional) > QUERY_LOCAL_SCRATCH_BUDGET {
            // Cache saturation is fail-open: this request uses the exact original traversal.
            header_visits = scan.metrics.header_visits;
            uncached_fallbacks += 1;
        } else {
            if was_repeated_key {
                cache_hit_results += 1;
                repeated_key_saved += repeated_saved_pending;
            } else if existing_prefix.is_some() {
                same_stream_new_key_events += 1;
                same_stream_saved += same_stream_saved_pending;
            }
            current_scratch += additional;
            if needs_descriptor {
                stream_prefixes.insert(access.stream, 0);
            }
            if new_header_count > 0 {
                let old_len = stream_prefixes.get(&access.stream).copied().unwrap_or(0);
                stream_prefixes.insert(access.stream, old_len + new_header_count);
                cached_header_count += new_header_count as u64;
            }
            if needs_key_entry {
                seen_keys.insert(key);
                cached_key_count += 1;
            }
            if header_visits <= scan.metrics.header_visits
                && scan.expected_outcome == access.outcome
                && scan.metrics.payload_bytes == access.actual.payload_bytes
                && scan.metrics.spans == access.actual.spans
                && scan.metrics.occurrences == access.actual.occurrences
            {
                replay_matches += 1;
            }
        }
        modeled_visits = modeled_visits.saturating_add(header_visits);
        peak_scratch = peak_scratch.max(current_scratch);
        query_maxima[access.sequence as usize] = query_maxima[access.sequence as usize].max(current_scratch);
        let _ = baseline;
    }

    let recovered = baseline_visits.saturating_sub(modeled_visits);
    let recovered_pct = if baseline_visits == 0 { 0.0 } else { 100.0 * recovered as f64 / baseline_visits as f64 };
    Ok(json!({
        "model": "per-query contiguous decoded-header prefix cache plus exact key-result index; cache reset after each query; no cross-query state",
        "serving_data_structure_model": {
            "stream_descriptor_bytes": 13,
            "decoded_header_entry_bytes": 16,
            "exact_key_result_entry_bytes": 16,
            "scratch_budget_bytes": QUERY_LOCAL_SCRATCH_BUDGET,
            "metadata_widths_are_packed_logical_bytes": true,
            "allocator_and_hash_table_overhead_measured": false,
            "payload_materialization": "preserved; cached keys retain immutable-generation offsets and payloads are decoded in original request order"
        },
        "baseline_header_visits": baseline_visits,
        "modeled_header_visits": modeled_visits,
        "recovered_header_visits": recovered,
        "recoverable_share_of_observed_header_visits_percent": recovered_pct,
        "repeated_key_events": repeated_key_events,
        "repeated_key_cache_hits": cache_hit_results,
        "repeated_key_saved_header_visits": repeated_key_saved,
        "same_stream_new_key_accesses": same_stream_new_key_events,
        "same_stream_prefix_saved_header_visits": same_stream_saved,
        "stream_descriptor_reuses": descriptor_reuses,
        "modeled_count_prefix_bytes_not_revisited": descriptor_bytes_saved,
        "modeled_cached_header_entries_created": cached_header_count,
        "modeled_exact_key_entries_created": cached_key_count,
        "query_local_peak_scratch_bytes": peak_scratch,
        "query_peak_scratch_bytes": query_maxima,
        "budget_fallbacks": uncached_fallbacks,
        "exact_semantic_replay_matches": replay_matches,
        "expected_semantic_replay_matches": accesses.iter().filter(|access| access.operation == "SelectiveLookup").count() as u64,
        "trigger_screen": {
            "recoverable_visits_at_least_25_percent": recovered_pct >= 25.0,
            "preserves_operation_order_outcomes_and_payload_consumption": replay_matches == accesses.iter().filter(|access| access.operation == "SelectiveLookup").count() as u64,
            "scratch_at_most_one_mib_per_worker": peak_scratch <= QUERY_LOCAL_SCRATCH_BUDGET,
            "classification": if recovered_pct >= 25.0 && replay_matches == accesses.iter().filter(|access| access.operation == "SelectiveLookup").count() as u64 && peak_scratch <= QUERY_LOCAL_SCRATCH_BUDGET { "SUPPORTED_FOR_TREATMENT_PROPOSAL" } else { "NOT_SUPPORTED_WITHIN_OBSERVED_DOMAIN" },
            "scope": "offline trace replay only; no treatment was implemented or timed"
        }
    }))
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    ensure!(args.len() == 7, "usage: ig01m-replay <sections.json> <queries.json> <trace.jsonl> <historical-r0.jsonl> <historical-p2.jsonl> <output.json> <attempt-id>");
    let sections_path = PathBuf::from(&args[0]);
    let queries_path = PathBuf::from(&args[1]);
    let trace_path = PathBuf::from(&args[2]);
    let historical_r0_path = PathBuf::from(&args[3]);
    let historical_p2_path = PathBuf::from(&args[4]);
    let output_path = PathBuf::from(&args[5]);
    let attempt_id = args[6].clone();

    let section_bytes = fs::read(&sections_path).with_context(|| format!("read {}", sections_path.display()))?;
    let query_bytes = fs::read(&queries_path).with_context(|| format!("read {}", queries_path.display()))?;
    let sections_sha = sha256(&section_bytes);
    let queries_sha = sha256(&query_bytes);
    ensure!(sections_sha == SECTIONS_SHA256, "LONGPROSE section source hash mismatch: {sections_sha}");
    ensure!(queries_sha == QUERIES_SHA256, "LONGPROSE query source hash mismatch: {queries_sha}");
    let source_sha = source_binding(&sections_sha, &queries_sha);

    let sections: Value = serde_json::from_slice(&section_bytes).context("parse sections")?;
    let queries: Value = serde_json::from_slice(&query_bytes).context("parse queries")?;
    let section_rows = sections["sections"].as_array().context("sections array missing")?;
    let query_rows = queries["queries"].as_array().context("queries array missing")?;
    ensure!(section_rows.len() == EXPECTED_DOCS, "LONGPROSE document count mismatch");
    ensure!(query_rows.len() == EXPECTED_QUERIES, "LONGPROSE query count mismatch");

    let passages: Vec<PassageRecord> = section_rows
        .iter()
        .enumerate()
        .map(|(index, row)| {
            Ok(PassageRecord {
                id: index as u64,
                title: String::new(),
                text: row["text"].as_str().context("section text missing")?.to_owned(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            })
        })
        .collect::<Result<_>>()?;

    let (accesses, trace_complete) = read_trace(&trace_path, &source_sha)?;
    ensure!(!accesses.is_empty(), "trace has no access events");
    let mut next_operation = [0_u32; EXPECTED_QUERIES];
    for event in &accesses {
        ensure!(event.operation_sequence == next_operation[event.sequence as usize], "local operation sequence gap or duplicate");
        next_operation[event.sequence as usize] += 1;
        if let Some(parent) = event.parent_event {
            ensure!(parent < event.operation_sequence, "parent event is not earlier than its child");
        }
    }

    let engine = GenEngine::build_v3(&passages, true, V3Config::v3_ab())
        .map_err(|error| anyhow::anyhow!("engine build failed: {error:?}"))?;
    let mut blocks: HashMap<StreamKey, Ig01mStreamBlock> = HashMap::new();
    let mut headers: HashMap<StreamKey, Vec<Ig01mStreamHeader>> = HashMap::new();
    let mut block_geometry_hash = Sha256::new();
    let mut header_geometry_hash = Sha256::new();
    engine
        .ig01m_visit_stream_headers(
            |block| {
                block_geometry_hash.update(block.doc.to_le_bytes());
                block_geometry_hash.update([block.namespace]);
                block_geometry_hash.update(block.start.to_le_bytes());
                block_geometry_hash.update(block.end.to_le_bytes());
                block_geometry_hash.update(block.span_count.to_le_bytes());
                block_geometry_hash.update([block.count_prefix_bytes]);
                blocks.insert((block.doc, block.namespace), block);
            },
            |header| {
                header_geometry_hash.update(header.doc.to_le_bytes());
                header_geometry_hash.update([header.namespace]);
                header_geometry_hash.update(header.ordinal.to_le_bytes());
                header_geometry_hash.update(header.header_start.to_le_bytes());
                header_geometry_hash.update(header.payload_start.to_le_bytes());
                header_geometry_hash.update(header.payload_end.to_le_bytes());
                header_geometry_hash.update(header.key_before.to_le_bytes());
                header_geometry_hash.update(header.key_delta.to_le_bytes());
                header_geometry_hash.update(header.key_after.to_le_bytes());
                header_geometry_hash.update(header.encoded_payload_bytes.to_le_bytes());
                header_geometry_hash.update([header.header_bytes]);
                headers.entry((header.doc, header.namespace)).or_default().push(header);
            },
        )
        .map_err(|error| anyhow::anyhow!("stream-header census failed: {error:?}"))?;
    let mut geometry_hash = Sha256::new();
    geometry_hash.update(block_geometry_hash.finalize());
    geometry_hash.update(header_geometry_hash.finalize());

    let mut occurrence_counts: HashMap<OccurrenceKey, u32> = HashMap::new();
    let mut occurrence_census_error = false;
    engine
        .ig01m_visit_occurrence_spans(|namespace, external_doc, term_id, rows| {
            if let Ok(doc) = u32::try_from(external_doc) {
                if u32::try_from(rows.len()).is_ok() {
                    if occurrence_counts.insert((doc, namespace, term_id), rows.len() as u32).is_some() {
                        occurrence_census_error = true;
                    }
                } else {
                    occurrence_census_error = true;
                }
            } else {
                occurrence_census_error = true;
            }
        })
        .map_err(|error| anyhow::anyhow!("occurrence-span census failed: {error:?}"))?;
    ensure!(!occurrence_census_error, "occurrence census had overflow or duplicate logical keys");
    ensure!(blocks.len() == EXPECTED_DOCS * 5, "P2 block census incomplete");

    let mut geometry_invariants = true;
    let mut header_count = 0_u64;
    let mut stream_bytes = 0_u64;
    let mut header_bytes = 0_u64;
    let mut payload_bytes = 0_u64;
    for (key, block) in &blocks {
        stream_bytes += u64::from(block.end - block.start);
        let rows = headers.get(key).map(Vec::as_slice).unwrap_or(&[]);
        geometry_invariants &= rows.len() == block.span_count as usize;
        let mut prior_key = None;
        for (index, header) in rows.iter().enumerate() {
            geometry_invariants &= header.ordinal as usize == index
                && header.doc == block.doc
                && header.namespace == block.namespace
                && header.header_start <= header.payload_start
                && header.payload_start <= header.payload_end
                && header.payload_end <= block.end
                && header.payload_end - header.payload_start == header.encoded_payload_bytes
                && header.key_before.checked_add(header.key_delta) == Some(header.key_after)
                && prior_key.map_or(true, |previous| previous < header.key_after)
                && occurrence_counts.contains_key(&(header.doc, header.namespace, header.key_after));
            prior_key = Some(header.key_after);
            header_count += 1;
            header_bytes += u64::from(header.header_bytes);
            payload_bytes += u64::from(header.encoded_payload_bytes);
        }
    }
    ensure!(geometry_invariants, "P2 geometry validation failed");

    let mut baselines = Vec::with_capacity(accesses.len());
    let mut baseline_matches = 0_u64;
    let mut first_baseline_mismatch = None;
    let mut baseline_total = Metrics::default();
    let mut per_query_native = vec![Metrics::default(); EXPECTED_QUERIES];
    let mut query_statuses: HashMap<String, u64> = HashMap::new();
    let mut repeated_key_count = 0_u64;
    let mut operation_counts: HashMap<String, u64> = HashMap::new();
    for (index, access) in accesses.iter().enumerate() {
        let block = *blocks.get(&access.stream).context("trace references unknown stream block")?;
        let stream_headers = headers.get(&access.stream).map(Vec::as_slice).unwrap_or(&[]);
        let replay = scan_result(block, stream_headers, &access.operation, access.term_id, &occurrence_counts, 0, true)?;
        let exact = replay.expected_outcome == access.outcome && replay.metrics.header_visits == access.actual.header_visits
            && replay.metrics.header_bytes == access.actual.header_bytes
            && replay.metrics.payload_bytes == access.actual.payload_bytes
            && replay.metrics.spans == access.actual.spans
            && replay.metrics.occurrences == access.actual.occurrences;
        if exact { baseline_matches += 1; } else { first_baseline_mismatch.get_or_insert(index); }
        add_metrics(&mut baseline_total, access.actual);
        add_metrics(&mut per_query_native[access.sequence as usize], access.actual);
        *query_statuses.entry(access.outcome.clone()).or_insert(0) += 1;
        *operation_counts.entry(access.operation.clone()).or_insert(0) += 1;
        if access.classification == "RepeatedKey" { repeated_key_count += 1; }
        baselines.push(replay);
    }
    ensure!(baseline_matches == accesses.len() as u64, "independent baseline replay did not reconcile exactly");

    let current_rows: Vec<Value> = read_jsonl(&trace_path)?
        .into_iter()
        .filter(|row| row["record_type"] == "observation")
        .collect();
    let historical_r0 = historical_observations(&historical_r0_path)?;
    let historical_p2 = historical_observations(&historical_p2_path)?;
    let (r0_matches, r0_mismatches) = compare_projection(&current_rows, &historical_r0, false)?;
    let (p2_matches, p2_mismatches) = compare_projection(&current_rows, &historical_p2, true)?;

    let restart_models = [8usize, 16, 32]
        .into_iter()
        .map(|interval| replay_restart(interval, &accesses, &baselines, &blocks, &headers, &occurrence_counts))
        .collect::<Result<Vec<_>>>()?;
    let query_local_reuse = replay_query_local_reuse(&accesses, &baselines, &blocks, &headers, &occurrence_counts)?;
    let scratch_values: Vec<u64> = current_rows
        .iter()
        .flat_map(|row| row["payload"]["workspace_scratch_capacity_bytes"].as_array().into_iter().flatten())
        .filter_map(Value::as_u64)
        .collect();

    let report = json!({
        "schema": "genesis.ig01m.a003.m5-offline-replay/v1",
        "attempt_id": attempt_id,
        "parent_stop_run": "research:run:genesis-gen-04-camp-iv-ig01m:a003-capacity-stop-20261204t131151z-r02:a001",
        "continuation_kind": "append_only_after_operational_flexibility_amendment",
        "classification": "developmental_only",
        "source_identity": {
            "crate_source_tree_sha256": env!("PHOENIX_BUILD_SOURCE_TREE_SHA256"),
            "cargo_manifest_sha256": env!("PHOENIX_BUILD_MANIFEST_SHA256"),
            "cargo_lock_sha256": env!("PHOENIX_BUILD_LOCKFILE_SHA256"),
            "compiled_source_file_count": env!("PHOENIX_BUILD_SOURCE_FILE_COUNT"),
            "profile": "debug",
            "features": ["o1_compact", "w1_active", "idx_p2", "ig01m_instrument"]
        },
        "input_bindings": {
            "sections_path": sections_path,
            "sections_bytes": section_bytes.len(),
            "sections_sha256": sections_sha,
            "queries_path": queries_path,
            "queries_bytes": query_bytes.len(),
            "queries_sha256": queries_sha,
            "query_hash_pin_authority": "IG01M-SOURCE-PIN-ERRATUM-V01 corrected_sha256",
            "trace_path": trace_path,
            "trace_attempt_id": TRACE_ATTEMPT,
            "trace_workload_id": TRACE_WORKLOAD,
            "trace_source_sha256": source_sha,
            "trace_sha256": sha256(&fs::read(&args[2])?),
            "trace_completion_record": trace_complete,
            "historical_r0_observations_path": historical_r0_path,
            "historical_r0_observations_sha256": sha256(&fs::read(&args[3])?),
            "historical_p2_observations_path": historical_p2_path,
            "historical_p2_observations_sha256": sha256(&fs::read(&args[4])?),
            "historical_observation_population": EXPECTED_QUERIES
        },
        "generation_geometry": {
            "documents": passages.len(),
            "queries_in_frozen_input": query_rows.len(),
            "p2_blocks": blocks.len(),
            "nonempty_p2_blocks": blocks.values().filter(|block| block.span_count > 0).count(),
            "empty_p2_blocks": blocks.values().filter(|block| block.span_count == 0).count(),
            "p2_span_headers": header_count,
            "p2_stream_bytes": stream_bytes,
            "encoded_header_bytes": header_bytes,
            "encoded_payload_bytes": payload_bytes,
            "geometry_sha256": format!("{:x}", geometry_hash.finalize()),
            "all_block_boundaries_keys_payloads_and_occurrence_bindings_valid": geometry_invariants
        },
        "m3_observed_access": {
            "query_count": EXPECTED_QUERIES,
            "access_event_count": accesses.len(),
            "operations": operation_counts,
            "outcomes": query_statuses,
            "repeated_key_events": repeated_key_count,
            "parented_nested_events": accesses.iter().filter(|event| event.parent_event.is_some()).count(),
            "counter_convention": "All observed events have no parent_event; therefore each event's native counters are exclusive and inclusive totals are identical for this trace.",
            "native_instrumentation": {
                "total_header_visits": baseline_total.header_visits,
                "total_header_bytes_inspected": baseline_total.header_bytes,
                "total_payload_bytes_accessed": baseline_total.payload_bytes,
                "total_materialized_spans": baseline_total.spans,
                "total_materialized_occurrences": baseline_total.occurrences,
                "header_visits_per_materialized_span": if baseline_total.spans == 0 { Value::Null } else { json!(baseline_total.header_visits as f64 / baseline_total.spans as f64) },
                "max_workspace_scratch_capacity_component_bytes": scratch_values.iter().max().copied().unwrap_or(0),
                "per_query_scratch_capacity_components_recorded": true,
                "per_event_allocator_call_count_recorded": false
            },
            "independent_baseline_replay": {
                "exactly_reconciled_events": baseline_matches,
                "required_events": accesses.len(),
                "first_mismatch_event": first_baseline_mismatch,
                "status": if baseline_matches == accesses.len() as u64 { "PASS" } else { "FAIL" },
                "method": "Decode every P2 block header once; independently lower-bound each requested term key, reproduce the native early-stop scan and prefix/header/payload byte accounting, and compare per-event outcome and counters."
            }
        },
        "historical_result_projection_reconciliation": {
            "r0": { "exact_rows": r0_matches, "required_rows": EXPECTED_QUERIES, "mismatches": r0_mismatches, "status": if r0_matches == EXPECTED_QUERIES as u64 { "PASS" } else { "FAIL" } },
            "p2": { "exact_rows_including_position_work": p2_matches, "required_rows": EXPECTED_QUERIES, "mismatches": p2_mismatches, "status": if p2_matches == EXPECTED_QUERIES as u64 { "PASS" } else { "FAIL" } }
        },
        "restart_replay": restart_models,
        "query_local_reuse_replay": query_local_reuse,
        "limitations": [
            "The A003 P1 and P2 SCALE100K record-comparison attempts did not publish complete M4 allocation receipts; current matched P1/P2 memory screening therefore remains unevaluable.",
            "Restart and cache costs are offline models, not implemented treatments or latency measurements.",
            "Workspace scratch capacities are recorded, but per-event allocator call counts were not instrumented in M3.",
            "Historical R0/P2 projection equality is a reproducibility check on exposed developmental material, not independent population evidence."
        ],
        "scientific_authority": "No treatment implementation or promotion authorized by this replay; thresholds only determine whether a bounded treatment proposal is supported."
    });
    let report_bytes = serde_json::to_vec_pretty(&report)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&output_path)
        .with_context(|| format!("create {} without overwriting an earlier attempt", output_path.display()))?;
    use std::io::Write;
    output.write_all(&report_bytes)?;
    output.sync_all()?;
    println!("{}", json!({
        "schema": "genesis.ig01m.a003.m5-replay-summary/v1",
        "attempt_id": report["attempt_id"],
        "source_tree_sha256": report["source_identity"]["crate_source_tree_sha256"],
        "trace_event_count": accesses.len(),
        "baseline_header_visits": baseline_total.header_visits,
        "restart_intervals": 3,
        "r0_projection_matches": r0_matches,
        "p2_projection_matches": p2_matches,
        "output_path": output_path,
        "output_bytes": fs::metadata(&output_path)?.len(),
        "output_sha256": sha256(&fs::read(&output_path)?)
    }));
    if r0_matches != EXPECTED_QUERIES as u64 || p2_matches != EXPECTED_QUERIES as u64 {
        bail!("historical result projection mismatch; report preserved");
    }
    Ok(())
}
