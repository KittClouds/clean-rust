//! Deterministic C0 versus Slipstream economics on authorized S01 and synthetic populations.
//! Receipts contain hashes and measurements only; they never contain document or query text.

use std::fs;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use genesis_core::pipeline::QueryWorkspace;
use genesis_core::profile::FrozenProfile;
use genesis_core::telemetry::TelemetryOff;
use genesis_core::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

#[cfg(feature = "slipstream_alloc_probe")]
mod alloc_probe {
    use std::alloc::{GlobalAlloc, Layout, System};
    use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};

    pub struct Counting;
    static CALLS: AtomicU64 = AtomicU64::new(0);
    static REQUESTED: AtomicU64 = AtomicU64::new(0);
    static LIVE: AtomicI64 = AtomicI64::new(0);
    static PEAK: AtomicI64 = AtomicI64::new(0);

    fn delta(bytes: i64) {
        let live = LIVE.fetch_add(bytes, Ordering::Relaxed) + bytes;
        PEAK.fetch_max(live, Ordering::Relaxed);
    }

    unsafe impl GlobalAlloc for Counting {
        unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
            CALLS.fetch_add(1, Ordering::Relaxed);
            REQUESTED.fetch_add(layout.size() as u64, Ordering::Relaxed);
            let ptr = unsafe { System.alloc(layout) };
            if !ptr.is_null() {
                delta(layout.size() as i64);
            }
            ptr
        }
        unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
            CALLS.fetch_add(1, Ordering::Relaxed);
            REQUESTED.fetch_add(layout.size() as u64, Ordering::Relaxed);
            let ptr = unsafe { System.alloc_zeroed(layout) };
            if !ptr.is_null() {
                delta(layout.size() as i64);
            }
            ptr
        }
        unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, size: usize) -> *mut u8 {
            CALLS.fetch_add(1, Ordering::Relaxed);
            REQUESTED.fetch_add(size as u64, Ordering::Relaxed);
            let next = unsafe { System.realloc(ptr, layout, size) };
            if !next.is_null() {
                delta(size as i64 - layout.size() as i64);
            }
            next
        }
        unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
            LIVE.fetch_sub(layout.size() as i64, Ordering::Relaxed);
            unsafe { System.dealloc(ptr, layout) };
        }
    }

    #[global_allocator]
    static GLOBAL: Counting = Counting;

    #[derive(Clone, Copy)]
    pub struct Snapshot {
        pub calls: u64,
        pub requested: u64,
        pub live: i64,
        pub peak: i64,
    }

    pub fn snapshot() -> Snapshot {
        Snapshot {
            calls: CALLS.load(Ordering::Relaxed),
            requested: REQUESTED.load(Ordering::Relaxed),
            live: LIVE.load(Ordering::Relaxed),
            peak: PEAK.load(Ordering::Relaxed),
        }
    }

    pub fn reset_peak() {
        PEAK.store(LIVE.load(Ordering::Relaxed), Ordering::Relaxed);
    }
}

#[derive(Deserialize)]
struct S01Corpus {
    docs: Vec<S01Doc>,
}
#[derive(Deserialize)]
struct S01Doc {
    title: String,
    text: String,
}
#[derive(Deserialize)]
struct S01Queries {
    queries: Vec<S01Query>,
}
#[derive(Deserialize)]
struct S01Query {
    query_id: String,
    query_text: String,
}

#[derive(Clone)]
struct LabeledQuery {
    label: String,
    text: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct InventoryDigest {
    query_label: String,
    touched_documents: usize,
    sha256: String,
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("synthetic") if args.len() == 3 => {
            let documents = args[1].parse::<usize>()?;
            let output = PathBuf::from(&args[2]);
            ensure!(documents >= 256, "synthetic population must contain at least 256 documents");
            measure(format!("slipstream-synthetic-{documents}-v1"), generated(documents), synthetic_queries(), output)
        }
        Some("s01") if args.len() == 4 => {
            let corpus_path = PathBuf::from(&args[1]);
            let queries_path = PathBuf::from(&args[2]);
            let output = PathBuf::from(&args[3]);
            let corpus: S01Corpus = serde_json::from_slice(&fs::read(&corpus_path)?)?;
            let queries: S01Queries = serde_json::from_slice(&fs::read(&queries_path)?)?;
            let passages = corpus.docs.into_iter().enumerate().map(|(i, doc)| passage(i as u64, doc.title, doc.text)).collect();
            let schedule = queries.queries.into_iter().map(|q| LabeledQuery { label: q.query_id, text: q.query_text }).collect();
            measure("neon-s01-exhaustive-inherited".to_owned(), passages, schedule, output)
        }
        _ => bail!("usage: slipstream_measure synthetic <documents> <new-receipt.json> | s01 <corpus.json> <queries.json> <new-receipt.json>"),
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

fn generated(count: usize) -> Vec<PassageRecord> {
    (0..count)
        .map(|i| {
            let mut text = format!(
                "common lane{} sector{} type{} repeat{}",
                i % 64,
                i % 257,
                i % 31,
                (i / 17) % 1024
            );
            if i % 16_384 == 0 || i + 1 == count {
                text.push_str(" boundaryanchor");
            }
            passage(i as u64, String::new(), text)
        })
        .collect()
}

fn synthetic_queries() -> Vec<LabeledQuery> {
    vec![
        LabeledQuery {
            label: "ubiquitous".into(),
            text: "common".into(),
        },
        LabeledQuery {
            label: "medium_df".into(),
            text: "lane17".into(),
        },
        LabeledQuery {
            label: "mixed".into(),
            text: "common lane17 sector65".into(),
        },
        LabeledQuery {
            label: "sparse".into(),
            text: "boundaryanchor".into(),
        },
        LabeledQuery {
            label: "valid_empty".into(),
            text: "slipstreamabsent".into(),
        },
    ]
}

fn measure(
    population_id: String,
    passages: Vec<PassageRecord>,
    queries: Vec<LabeledQuery>,
    output: PathBuf,
) -> Result<()> {
    ensure!(
        !output.exists(),
        "refusing to overwrite {}",
        output.display()
    );
    ensure!(
        !passages.is_empty() && !queries.is_empty(),
        "population and query schedule must be nonempty"
    );
    let source_sha = source_digest(&passages);
    let count = passages.len();
    #[cfg(feature = "slipstream_alloc_probe")]
    let before_build = alloc_probe::snapshot();
    #[cfg(feature = "slipstream_alloc_probe")]
    alloc_probe::reset_peak();
    let build_start = Instant::now();
    let engine = GenEngine::build(&passages, false, FrozenProfile::Gen);
    let build_ns = build_start.elapsed().as_nanos();
    #[cfg(feature = "slipstream_alloc_probe")]
    let after_build = alloc_probe::snapshot();
    #[cfg(feature = "slipstream_alloc_probe")]
    let build_allocator = allocation_delta(before_build, after_build);
    #[cfg(not(feature = "slipstream_alloc_probe"))]
    let build_allocator = json!({ "available": false });
    drop(passages);

    let index_anatomy: Vec<Value> = engine
        .allocation_anatomy()
        .into_iter()
        .map(|(name, len, cap)| {
            json!({
                "component": name, "logical_bytes": len, "capacity_bytes": cap,
            })
        })
        .collect();
    let dense_before = allocation_marks();
    reset_allocation_peak();
    let mut dense = engine.workspace();
    warm_workspace(&engine, &mut dense, &queries)?;
    let dense_storage = workspace_record(&dense, None, allocation_delta_from(dense_before));
    let dense_reference: Vec<Value> = queries
        .iter()
        .map(|query| snapshot_query(&engine, &mut dense, query))
        .collect();
    let (dense_timings, dense_allocs) = time_workspace(&engine, &mut dense, &queries, 21)?;
    let (dense_inventory_capture, dense_inventory_digests, dense_inventory_allocs) =
        measure_touched_inventory(&engine, &mut dense, &queries, 21)?;

    let mut window_results = Vec::new();
    for width in [256_usize, 2_048, 16_384] {
        let allocation_before = allocation_marks();
        reset_allocation_peak();
        let mut workspace = engine
            .windowed_workspace(width)
            .map_err(|error| anyhow::anyhow!("construct windowed workspace: {error}"))?;
        warm_workspace(&engine, &mut workspace, &queries)?;
        let storage = workspace_record(
            &workspace,
            Some(width),
            allocation_delta_from(allocation_before),
        );
        let actual: Vec<Value> = queries
            .iter()
            .map(|query| snapshot_query(&engine, &mut workspace, query))
            .collect();
        ensure!(
            actual == dense_reference,
            "exact candidate/menu/packed-output mismatch at window {width}"
        );
        let (timings, allocs) = time_workspace(&engine, &mut workspace, &queries, 21)?;
        workspace.set_complete_touched_inventory_capture(true);
        let (inventory_capture, inventory_digests, inventory_allocs) =
            measure_touched_inventory(&engine, &mut workspace, &queries, 21)?;
        ensure!(
            inventory_digests == dense_inventory_digests,
            "ordered touched-document inventory mismatch at window {width}"
        );
        let captured_order_capacity = workspace.touched_inventory_capture_capacity();
        window_results.push(json!({
            "window_docs": width,
            "workspace": storage,
            "query_results_match_dense": true,
            "query_result_digests": actual,
            "timing": timings,
            "allocator_during_queries": allocs,
            "complete_touched_inventory_capture": inventory_capture,
            "touched_inventory_capture_capacity": captured_order_capacity,
            "touched_inventory_capture_capacity_bytes": captured_order_capacity * std::mem::size_of::<(u64, u32)>(),
            "touched_inventory_capture_allocator": inventory_allocs,
        }));
    }

    let reader_memory = measure_workspace_readers(&engine, &queries[0], &[1, 2, 4, 8])?;
    let output_value = json!({
        "schema": "genesis.refinery.slipstream.economics/v1",
        "population_id": population_id,
        "source_population_sha256": source_sha,
        "document_count": count,
        "profile": "GEN / W1-H / IDX-P1 / raw exact impacts",
        "index_build_ns": build_ns,
        "index_total_postings": engine.total_postings(),
        "index_allocation_anatomy": index_anatomy,
        "allocator_probe": cfg!(feature = "slipstream_alloc_probe"),
        "build_allocator": build_allocator,
        "dense": {
            "workspace": dense_storage,
            "query_result_digests": dense_reference,
            "timing": dense_timings,
            "allocator_during_queries": dense_allocs,
            "complete_touched_inventory_capture": dense_inventory_capture,
            "touched_inventory_capture_allocator": dense_inventory_allocs,
        },
        "windowed": window_results,
        "simultaneously_allocated_reader_workspaces": reader_memory,
        "limitations": [
            "Synthetic document records and query schedule; does not establish corpus-general economics.",
            "Per-process memory counters, allocator live bytes and component capacities are distinct measures.",
            "No hardware cache counters are collected; locality explanations remain hypotheses.",
            "Complete touched-document diagnostics are opt-in and retain one ordered entry per touched document; capture and returned-output buffers are included in the separate diagnostic measurement.",
            "Disk serialization and compiled activation are outside this query-workspace measurement.",
        ],
    });
    let bytes = serde_json::to_vec_pretty(&output_value)?;
    fs::write(&output, &bytes).with_context(|| format!("write {}", output.display()))?;
    println!("{{\"receipt\":{:?},\"source_population_sha256\":{:?},\"documents\":{},\"output_bytes\":{}}}", output.display().to_string(), source_sha, count, bytes.len());
    Ok(())
}

fn source_digest(passages: &[PassageRecord]) -> String {
    let mut hash = Sha256::new();
    for row in passages {
        hash.update(row.id.to_le_bytes());
        hash.update((row.title.len() as u64).to_le_bytes());
        hash.update(row.title.as_bytes());
        hash.update((row.text.len() as u64).to_le_bytes());
        hash.update(row.text.as_bytes());
    }
    format!("{:x}", hash.finalize())
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(128),
        menu_depth: 24,
        budget: DeliveryBudget {
            items: 24,
            bytes: 32_768,
            tokens: None,
        },
    }
}

fn warm_workspace(
    engine: &GenEngine,
    workspace: &mut QueryWorkspace,
    queries: &[LabeledQuery],
) -> Result<()> {
    let mut off = TelemetryOff;
    for query in queries.iter().take(3) {
        if let Ok(result) = engine.run(plan(&query.text), workspace, &[], &[], &mut off) {
            std::hint::black_box(
                result
                    .packed_ids()
                    .iter()
                    .fold(0_u64, |sum, id| sum.wrapping_add(*id)),
            );
        }
    }
    Ok(())
}

fn snapshot_query(
    engine: &GenEngine,
    workspace: &mut QueryWorkspace,
    query: &LabeledQuery,
) -> Value {
    let mut off = TelemetryOff;
    let scored = match engine.acquire_score(plan(&query.text), workspace, &mut off) {
        Ok(value) => value,
        Err(error) => {
            return json!({ "query_label": query.label, "status": "refused", "reason": error })
        }
    };
    let mut hash = Sha256::new();
    let mut candidates = Vec::new();
    let mut tiers = Vec::new();
    let mut features = Vec::new();
    let mut positions = Vec::new();
    scored.candidate_snapshot_into(&mut candidates);
    scored.candidate_tiers_into(&mut tiers);
    scored.pool_features_into(&mut features);
    scored.winner_positions_into(&mut positions);
    let candidate_count = candidates.len();
    for (id, score) in candidates {
        hash.update(id.to_le_bytes());
        hash.update(score.to_bits().to_le_bytes());
    }
    hash.update(b"|tiers|");
    for (id, score, tier) in tiers {
        hash.update(id.to_le_bytes());
        hash.update(score.to_bits().to_le_bytes());
        hash.update([tier]);
    }
    hash.update(b"|winner-scores|");
    for (id, score, values) in features {
        hash.update(id.to_le_bytes());
        hash.update(score.to_bits().to_le_bytes());
        for value in values {
            hash.update(value.to_bits().to_le_bytes());
        }
    }
    hash.update(b"|winner-positions|");
    for (id, groups) in positions {
        hash.update(id.to_le_bytes());
        for (group, ordinal, term, occurrences) in groups {
            hash.update((group as u64).to_le_bytes());
            hash.update([ordinal]);
            hash.update(term.to_le_bytes());
            for (field, position, segment) in occurrences {
                hash.update(field.to_le_bytes());
                hash.update(position.to_le_bytes());
                hash.update(segment.to_le_bytes());
            }
        }
    }
    let selected = scored.select_menu(&mut off);
    hash.update(b"|menu|");
    for id in selected.ids() {
        hash.update(id.to_le_bytes());
    }
    let outcome = selected.pack(&[], &[], &mut off);
    hash.update(b"|packed|");
    for id in outcome.packed_ids() {
        hash.update(id.to_le_bytes());
    }
    let summary = outcome.summary;
    hash.update(summary.used_bytes.to_le_bytes());
    hash.update(summary.used_tokens.to_le_bytes());
    hash.update([summary.complete as u8]);
    json!({
        "query_label": query.label,
        "status": "completed",
        "candidate_count": candidate_count,
        "result_sha256": format!("{:x}", hash.finalize()),
        "complete": summary.complete,
        "packed_count": outcome.packed_ids().len(),
    })
}

fn time_workspace(
    engine: &GenEngine,
    workspace: &mut QueryWorkspace,
    queries: &[LabeledQuery],
    repeats: usize,
) -> Result<(Value, Value)> {
    let mut samples: Vec<Vec<u64>> = queries
        .iter()
        .map(|_| Vec::with_capacity(repeats))
        .collect();
    let allocation_before = allocation_marks();
    reset_allocation_peak();
    let mut off = TelemetryOff;
    let mut checksum = 0_u64;
    for repetition in 0..repeats {
        for (i, query) in queries.iter().enumerate() {
            let started = Instant::now();
            match engine.run(plan(&query.text), workspace, &[], &[], &mut off) {
                Ok(result) => {
                    checksum = checksum.wrapping_add(
                        result
                            .packed_ids()
                            .iter()
                            .fold(repetition as u64, |sum, id| sum.wrapping_add(*id)),
                    )
                }
                Err(error) => {
                    checksum = checksum.wrapping_add(
                        error
                            .bytes()
                            .fold(0_u64, |sum, byte| sum.wrapping_add(byte as u64)),
                    )
                }
            }
            samples[i].push(started.elapsed().as_nanos().min(u64::MAX as u128) as u64);
        }
    }
    std::hint::black_box(checksum);
    let allocation_after = allocation_marks();
    let rows: Vec<Value> = queries
        .iter()
        .zip(samples)
        .map(|(query, mut values)| {
            values.sort_unstable();
            let count = values.len();
            json!({
                "query_label": query.label,
                "repeats": count,
                "p50_ns": percentile(&values, 0.50),
                "p95_ns": percentile(&values, 0.95),
                "p99_ns": percentile(&values, 0.99),
                "min_ns": values.first().copied().unwrap_or(0),
                "max_ns": values.last().copied().unwrap_or(0),
                "samples_ns": values,
            })
        })
        .collect();
    Ok((
        json!({ "timing_boundary": "acquire_score+menu+pack with reused workspace; excludes source acquisition", "checksum": checksum, "queries": rows }),
        allocation_delta_from_pair(allocation_before, allocation_after),
    ))
}

fn measure_touched_inventory(
    engine: &GenEngine,
    workspace: &mut QueryWorkspace,
    queries: &[LabeledQuery],
    repeats: usize,
) -> Result<(Value, Vec<InventoryDigest>, Value)> {
    let allocation_before = allocation_marks();
    reset_allocation_peak();
    let mut touched = Vec::new();
    let mut off = TelemetryOff;
    let mut acquire_samples: Vec<Vec<u64>> = queries
        .iter()
        .map(|_| Vec::with_capacity(repeats))
        .collect();
    let mut inventory_samples: Vec<Vec<u64>> = queries
        .iter()
        .map(|_| Vec::with_capacity(repeats))
        .collect();
    let mut full_samples: Vec<Vec<u64>> = queries
        .iter()
        .map(|_| Vec::with_capacity(repeats))
        .collect();
    let mut digests: Vec<Option<InventoryDigest>> = vec![None; queries.len()];
    let mut checksum = 0_u64;

    for repetition in 0..repeats {
        for (index, query) in queries.iter().enumerate() {
            let full_started = Instant::now();
            let acquire_started = Instant::now();
            let scored = engine
                .acquire_score(plan(&query.text), workspace, &mut off)
                .map_err(|error| anyhow::anyhow!("inventory query refused: {error}"))?;
            acquire_samples[index]
                .push(acquire_started.elapsed().as_nanos().min(u64::MAX as u128) as u64);

            let inventory_started = Instant::now();
            scored.touched_coverage_into(&mut touched);
            inventory_samples[index]
                .push(inventory_started.elapsed().as_nanos().min(u64::MAX as u128) as u64);
            let mut hash = Sha256::new();
            for &(id, coverage) in &touched {
                hash.update(id.to_le_bytes());
                hash.update(coverage.to_bits().to_le_bytes());
            }
            let digest = InventoryDigest {
                query_label: query.label.clone(),
                touched_documents: touched.len(),
                sha256: format!("{:x}", hash.finalize()),
            };
            if let Some(expected) = &digests[index] {
                ensure!(
                    expected == &digest,
                    "touched inventory changed across repeats for {}",
                    query.label
                );
            } else {
                digests[index] = Some(digest);
            }

            let selected = scored.select_menu(&mut off);
            let outcome = selected.pack(&[], &[], &mut off);
            checksum = checksum.wrapping_add(
                outcome
                    .packed_ids()
                    .iter()
                    .fold(repetition as u64, |sum, id| sum.wrapping_add(*id)),
            );
            full_samples[index]
                .push(full_started.elapsed().as_nanos().min(u64::MAX as u128) as u64);
        }
    }
    std::hint::black_box(checksum);
    let allocator = allocation_delta_from_pair(allocation_before, allocation_marks());
    let rows: Vec<Value> = queries
        .iter()
        .enumerate()
        .map(|(index, query)| {
            let digest = digests[index].as_ref().expect("each query was measured");
            let mut acquire = acquire_samples[index].clone();
            let mut inventory = inventory_samples[index].clone();
            let mut full = full_samples[index].clone();
            acquire.sort_unstable();
            inventory.sort_unstable();
            full.sort_unstable();
            json!({
                "query_label": query.label,
                "touched_documents": digest.touched_documents,
                "ordered_inventory_sha256": digest.sha256,
                "repeats": repeats,
                "acquire_p50_ns": percentile(&acquire, 0.50),
                "inventory_materialization_p50_ns": percentile(&inventory, 0.50),
                "complete_query_with_inventory_p50_ns": percentile(&full, 0.50),
                "acquire_samples_ns": acquire,
                "inventory_materialization_samples_ns": inventory,
                "complete_query_with_inventory_samples_ns": full,
            })
        })
        .collect();
    let digest_rows: Vec<InventoryDigest> = digests
        .into_iter()
        .map(|row| row.expect("each query was measured"))
        .collect();
    let report = json!({
        "capture_complete": workspace.diagnostic_inventory_is_complete(),
        "timing_boundary": "acquire_score, ordered touched-inventory materialization, menu and pack using a reused workspace and output Vec",
        "returned_inventory_buffer_capacity": touched.capacity(),
        "returned_inventory_buffer_capacity_bytes": touched.capacity() * std::mem::size_of::<(u64, f32)>(),
        "checksum": checksum,
        "queries": rows,
    });
    Ok((report, digest_rows, allocator))
}

fn percentile(values: &[u64], percentile: f64) -> u64 {
    if values.is_empty() {
        return 0;
    }
    let rank = ((values.len() as f64 * percentile).ceil() as usize).max(1);
    values[rank.saturating_sub(1).min(values.len() - 1)]
}

fn workspace_record(workspace: &QueryWorkspace, window: Option<usize>, allocator: Value) -> Value {
    let w1 = workspace.w1_storage();
    json!({
        "configured_window_docs": window,
        "window_capacity": workspace.window_capacity(),
        "active_document_stamp_slots": w1.docs,
        "active_stride": w1.stride,
        "winner_score_len": w1.score_len,
        "winner_score_capacity": w1.score_capacity,
        "winner_score_capacity_bytes": w1.score_capacity * std::mem::size_of::<f32>(),
        "winner_ordinal_len": w1.ord_len,
        "winner_ordinal_capacity": w1.ord_capacity,
        "winner_ordinal_capacity_bytes": w1.ord_capacity * std::mem::size_of::<u8>(),
        "other_buffer_capacity_snapshot": workspace.buffer_capacity_snapshot(),
        "winner_observation_complete": workspace.winner_observation_is_complete(),
        "diagnostic_inventory_complete": workspace.diagnostic_inventory_is_complete(),
        "retained_winner_documents": workspace.retained_winner_document_count(),
        "allocator_workspace_creation_and_warmup": allocator,
    })
}

fn measure_workspace_readers(
    engine: &GenEngine,
    query: &LabeledQuery,
    ladder: &[usize],
) -> Result<Vec<Value>> {
    let mut held: Vec<QueryWorkspace> = Vec::with_capacity(*ladder.last().unwrap_or(&0));
    let baseline = allocation_marks();
    let mut out = Vec::new();
    for &target in ladder {
        while held.len() < target {
            let mut workspace = engine
                .windowed_workspace(2_048)
                .map_err(|error| anyhow::anyhow!("allocate reader workspace: {error}"))?;
            warm_workspace(engine, &mut workspace, std::slice::from_ref(query))?;
            held.push(workspace);
        }
        let total_capacity: usize = held
            .iter()
            .map(|workspace| {
                let row = workspace.w1_storage();
                row.score_capacity * std::mem::size_of::<f32>()
                    + row.ord_capacity * std::mem::size_of::<u8>()
            })
            .sum();
        out.push(json!({
            "readers": target,
            "simultaneously_allocated": true,
            "simultaneously_executed": false,
            "workspace_count": held.len(),
            "aggregate_winner_array_capacity_bytes": total_capacity,
            "allocator_live_delta_from_engine": allocation_delta_from(baseline),
        }));
    }
    while held.pop().is_some() {}
    Ok(out)
}

#[derive(Clone, Copy)]
struct AllocationMarks {
    calls: i64,
    requested: i64,
    live: i64,
    peak: i64,
}

fn allocation_marks() -> Option<AllocationMarks> {
    #[cfg(feature = "slipstream_alloc_probe")]
    {
        let row = alloc_probe::snapshot();
        Some(AllocationMarks {
            calls: row.calls.min(i64::MAX as u64) as i64,
            requested: row.requested.min(i64::MAX as u64) as i64,
            live: row.live,
            peak: row.peak,
        })
    }
    #[cfg(not(feature = "slipstream_alloc_probe"))]
    {
        None
    }
}

fn reset_allocation_peak() {
    #[cfg(feature = "slipstream_alloc_probe")]
    alloc_probe::reset_peak();
}

fn allocation_delta_from(before: Option<AllocationMarks>) -> Value {
    match (before, allocation_marks()) {
        (Some(before), Some(after)) => allocation_record(before, after),
        _ => json!({ "available": false }),
    }
}

fn allocation_delta_from_pair(
    before: Option<AllocationMarks>,
    after: Option<AllocationMarks>,
) -> Value {
    match (before, after) {
        (Some(before), Some(after)) => allocation_record(before, after),
        _ => json!({ "available": false }),
    }
}

fn allocation_record(before: AllocationMarks, after: AllocationMarks) -> Value {
    json!({
        "available": true,
        "allocator_calls": after.calls.saturating_sub(before.calls),
        "gross_requested_bytes": after.requested.saturating_sub(before.requested),
        "live_bytes_delta": after.live.saturating_sub(before.live),
        "peak_live_bytes_above_baseline": after.peak.saturating_sub(before.live),
    })
}

#[cfg(feature = "slipstream_alloc_probe")]
fn allocation_delta(before: alloc_probe::Snapshot, after: alloc_probe::Snapshot) -> Value {
    allocation_record(
        AllocationMarks {
            calls: before.calls.min(i64::MAX as u64) as i64,
            requested: before.requested.min(i64::MAX as u64) as i64,
            live: before.live,
            peak: before.peak,
        },
        AllocationMarks {
            calls: after.calls.min(i64::MAX as u64) as i64,
            requested: after.requested.min(i64::MAX as u64) as i64,
            live: after.live,
            peak: after.peak,
        },
    )
}
