//! Bounded RF04/RF05 source-build, capacity-treatment, persistence and reopen measurement.
//! Receipts contain identities, counters and digests only; source and query text are never emitted.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs::{self, File, OpenOptions};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use genesis_core::{
    CompiledQuery, GenerationSpec, NativeIndex, NativeWorkspace, SearchBudget,
    SourceRevisionInput, SUPPORTED_CONFIGURATION_ID,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const MAX_ARTIFACT_BYTES: u64 = 2 * 1024 * 1024 * 1024;
const SCALE_SOURCE_SHA256: &str = "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef";

struct Counting;
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
static LIVE_BYTES: AtomicI64 = AtomicI64::new(0);
static PEAK_LIVE_BYTES: AtomicI64 = AtomicI64::new(0);

fn record_delta(delta: i64) {
    let live = LIVE_BYTES.fetch_add(delta, Ordering::Relaxed) + delta;
    PEAK_LIVE_BYTES.fetch_max(live, Ordering::Relaxed);
}

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        let ptr = System.alloc(layout);
        if !ptr.is_null() { record_delta(layout.size() as i64); }
        ptr
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        let ptr = System.alloc_zeroed(layout);
        if !ptr.is_null() { record_delta(layout.size() as i64); }
        ptr
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
        ALLOC_BYTES.fetch_add(new_size as u64, Ordering::Relaxed);
        let new_ptr = System.realloc(ptr, layout, new_size);
        if !new_ptr.is_null() { record_delta(new_size as i64 - layout.size() as i64); }
        new_ptr
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        LIVE_BYTES.fetch_sub(layout.size() as i64, Ordering::Relaxed);
        System.dealloc(ptr, layout)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

#[derive(Deserialize)]
struct CorpusFile {
    #[serde(default)] docs: Vec<CorpusDoc>,
    #[serde(default)] sections: Vec<CorpusSection>,
}
#[derive(Deserialize)]
struct CorpusDoc { title: String, text: String }
#[derive(Deserialize)]
struct CorpusSection { section_id: String, text: String }
#[derive(Deserialize, Serialize)]
struct QueryFile { queries: Vec<QueryRow> }
#[derive(Deserialize, Serialize)]
struct QueryRow {
    #[serde(alias = "smoke_id")]
    query_id: String,
    #[serde(alias = "text")]
    query_text: String,
}

#[derive(Clone, Copy)]
struct AllocSnapshot { calls: u64, requested_bytes: u64, live_bytes: i64 }

fn alloc_snapshot() -> AllocSnapshot {
    AllocSnapshot {
        calls: ALLOC_CALLS.load(Ordering::Relaxed),
        requested_bytes: ALLOC_BYTES.load(Ordering::Relaxed),
        live_bytes: LIVE_BYTES.load(Ordering::Relaxed),
    }
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("measure-json") if args.len() == 7 => measure_json(&args[1..]),
        Some("measure-scale") if args.len() == 5 => measure_scale(&args[1..]),
        Some("measure-json-v2") if args.len() == 7 => measure_json_v2(&args[1..]),
        Some("measure-scale-v2") if args.len() == 5 => measure_scale_v2(&args[1..]),
        Some("open") if args.len() == 8 => open_child(&args[1..]),
        Some("open-v2") if args.len() == 8 => open_v2_child(&args[1..]),
        Some("open-mapped") if args.len() == 8 => open_mapped_child(&args[1..]),
        _ => bail!("usage: polish_measure measure-json|measure-json-v2 <population> <corpus.json> <queries.json> <artifact> <receipt> <none|exact_capacity> | measure-scale|measure-scale-v2 <artifact> <receipt> <none|exact_capacity> <query_count> | open|open-v2|open-mapped <artifact> <artifact_sha256> <generation_id> <configuration_id> <manifest_sha256> <queries.json> <compact:true|false>"),
    }
}

fn measure_json(args: &[String]) -> Result<()> {
    let population = &args[0];
    let corpus_path = PathBuf::from(&args[1]);
    let query_path = PathBuf::from(&args[2]);
    let artifact_path = PathBuf::from(&args[3]);
    let receipt_path = PathBuf::from(&args[4]);
    let treatment = parse_treatment(&args[5])?;
    let raw = fs::read(&corpus_path)?;
    let parsed: CorpusFile = serde_json::from_slice(&raw)?;
    let docs: Vec<(String, String)> = if !parsed.docs.is_empty() {
        parsed.docs.into_iter().map(|doc| (doc.title, doc.text)).collect()
    } else {
        parsed.sections.into_iter().map(|row| (row.section_id, row.text)).collect()
    };
    ensure!(!docs.is_empty(), "corpus fixture has no documents or sections");
    let queries: QueryFile = serde_json::from_slice(&fs::read(&query_path)?)?;
    ensure!(!queries.queries.is_empty(), "query fixture is empty");
    let revisions = revisions(docs);
    let source_sha = revision_source_sha256(&revisions);
    run_build(population, source_sha, revisions, queries, artifact_path, receipt_path, treatment, 0, false)
}

fn measure_json_v2(args: &[String]) -> Result<()> {
    let population = &args[0];
    let raw = fs::read(&args[1])?;
    let parsed: CorpusFile = serde_json::from_slice(&raw)?;
    let docs: Vec<(String, String)> = if !parsed.docs.is_empty() {
        parsed.docs.into_iter().map(|doc| (doc.title, doc.text)).collect()
    } else {
        parsed.sections.into_iter().map(|row| (row.section_id, row.text)).collect()
    };
    ensure!(!docs.is_empty(), "corpus fixture has no documents or sections");
    let query_bytes = fs::read(&args[2])?;
    let queries: QueryFile = serde_json::from_slice(&query_bytes)?;
    ensure!(!queries.queries.is_empty(), "query fixture is empty");
    let revisions = revisions(docs);
    let source_sha = revision_source_sha256(&revisions);
    run_build(population, source_sha, revisions, queries,
        PathBuf::from(&args[3]), PathBuf::from(&args[4]), parse_treatment(&args[5])?, 0, true)
}

fn measure_scale(args: &[String]) -> Result<()> {
    let artifact_path = PathBuf::from(&args[0]);
    let receipt_path = PathBuf::from(&args[1]);
    let treatment = parse_treatment(&args[2])?;
    let query_count: usize = args[3].parse()?;
    ensure!(query_count > 0 && query_count <= 2_000, "query_count outside [1, 2000]");
    let corpus = scale_corpus(100_000, 64, 102);
    let source_sha = passage_source_sha256(&corpus);
    ensure!(source_sha == SCALE_SOURCE_SHA256, "regenerated SCALE100K binding differs from inherited fixture: expected {}, observed {}", SCALE_SOURCE_SHA256, source_sha);
    let queries = scale_queries(&corpus, 5, query_count, 102);
    let revisions = revisions(corpus.into_iter().map(|row| (row.1, row.2)).collect());
    let query_path = receipt_path.with_extension("queries.synthetic.json");
    let query_bytes = serde_json::to_vec(&QueryFile { queries })?;
    write_new(&query_path, &query_bytes)?;
    run_build("scale100k-mixed-seed102", source_sha, revisions,
        serde_json::from_slice(&query_bytes)?, artifact_path, receipt_path, treatment, 32, false)
}

fn measure_scale_v2(args: &[String]) -> Result<()> {
    let artifact_path = PathBuf::from(&args[0]);
    let receipt_path = PathBuf::from(&args[1]);
    let treatment = parse_treatment(&args[2])?;
    let query_count: usize = args[3].parse()?;
    ensure!(query_count > 0 && query_count <= 2_000, "query_count outside [1, 2000]");
    let corpus = scale_corpus(100_000, 64, 102);
    let source_sha = passage_source_sha256(&corpus);
    ensure!(source_sha == SCALE_SOURCE_SHA256,
        "regenerated SCALE100K binding differs from inherited fixture: expected {}, observed {}",
        SCALE_SOURCE_SHA256, source_sha);
    let queries = scale_queries(&corpus, 5, query_count, 102);
    let revisions = revisions(corpus.into_iter().map(|row| (row.1, row.2)).collect());
    let query_path = receipt_path.with_extension("queries.synthetic.json");
    let query_bytes = serde_json::to_vec(&QueryFile { queries })?;
    write_new(&query_path, &query_bytes)?;
    run_build("scale100k-mixed-seed102", source_sha, revisions,
        serde_json::from_slice(&query_bytes)?, artifact_path, receipt_path, treatment, 32, true)
}

fn run_build(
    population: &str,
    source_sha256: String,
    revisions: Vec<SourceRevisionInput>,
    query_file: QueryFile,
    artifact_path: PathBuf,
    receipt_path: PathBuf,
    treatment: &str,
    warmup_count: usize,
    binary_v2: bool,
) -> Result<()> {
    ensure!(!binary_v2 || treatment == "none",
        "GNRF v2 C1 must remain separate from the Scrooge capacity treatment");
    ensure!(!artifact_path.exists(), "refusing to replace artifact {}", artifact_path.display());
    ensure!(!receipt_path.exists(), "refusing to replace receipt {}", receipt_path.display());
    let compiled_queries: Vec<(String, CompiledQuery)> = query_file.queries.into_iter()
        .map(|row| (row.query_id, CompiledQuery::from_text(row.query_text))).collect();
    ensure!(warmup_count <= compiled_queries.len(), "warmup count exceeds fixed query schedule");
    let document_count = revisions.len();
    let input_live_base = LIVE_BYTES.load(Ordering::Relaxed);
    PEAK_LIVE_BYTES.store(input_live_base, Ordering::Relaxed);
    let alloc_before_build = alloc_snapshot();
    // The logical generation identity is treatment-neutral so C0/C1 compare
    // physical representations of the same source/configuration generation.
    let generation_id = format!("rf04rf05-{population}-g1");
    let build_started = Instant::now();
    let mut index = NativeIndex::build(GenerationSpec {
        generation_id: generation_id.clone(),
        configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
        multi_field: true,
    }, revisions)?;
    let build_ns = build_started.elapsed().as_nanos();
    let alloc_after_build = alloc_snapshot();
    let build_peak_extra_bytes = PEAK_LIVE_BYTES.load(Ordering::Relaxed) - input_live_base;
    let before_rows = anatomy(index.gen_engine().allocation_anatomy());
    let before_live = LIVE_BYTES.load(Ordering::Relaxed);

    let treatment_started = Instant::now();
    if treatment == "exact_capacity" { index.compact_exact_capacities(); }
    let treatment_ns = treatment_started.elapsed().as_nanos();
    let after_live = LIVE_BYTES.load(Ordering::Relaxed);
    let treatment_rows = anatomy(index.gen_engine().allocation_anatomy());
    let treatment_peak_extra_bytes = PEAK_LIVE_BYTES.load(Ordering::Relaxed) - input_live_base;
    let post_treatment = alloc_snapshot();

    let mut workspace = index.workspace();
    let workspace_live = LIVE_BYTES.load(Ordering::Relaxed);
    let warmup_started = Instant::now();
    let warmup_results = execute_queries(&index, &mut workspace, &compiled_queries[..warmup_count])?;
    let warmup_ns = warmup_started.elapsed().as_nanos();
    let build_query_results = execute_queries(&index, &mut workspace, &compiled_queries)?;
    let query_alloc_after = alloc_snapshot();
    drop(workspace);
    let after_workspace_drop_live = LIVE_BYTES.load(Ordering::Relaxed);

    let write_alloc_before = alloc_snapshot();
    PEAK_LIVE_BYTES.store(write_alloc_before.live_bytes, Ordering::Relaxed);
    let write_started = Instant::now();
    let v2_identity = if binary_v2 {
        Some(index.write_compiled_v2(&artifact_path, MAX_ARTIFACT_BYTES)?)
    } else {
        index.write_compiled(&artifact_path)?;
        None
    };
    let write_sync_ns = write_started.elapsed().as_nanos();
    let write_alloc_after = alloc_snapshot();
    let write_peak_extra_bytes = PEAK_LIVE_BYTES.load(Ordering::Relaxed)
        - write_alloc_before.live_bytes;
    let artifact_sha256 = v2_identity.as_ref().map_or_else(
        || sha256_file(&artifact_path),
        |identity| Ok(identity.artifact_sha256),
    )?;
    let artifact_bytes = fs::metadata(&artifact_path)?.len();
    let identity = index.identity().clone();
    if let Some(v2) = &v2_identity {
        ensure!(v2.generation_sha256 == identity.generation_sha256,
            "GNRF v2 logical generation identity differs from source build");
        ensure!(v2.artifact_bytes == artifact_bytes,
            "GNRF v2 writer byte count differs from file length");
    }
    let index_after_write_live = LIVE_BYTES.load(Ordering::Relaxed);
    drop(index);

    let exe = std::env::current_exe()?;
    let query_path = receipt_path.with_extension("queries.replay.json");
    let query_replay = serde_json::to_vec(&QueryFile {
        queries: compiled_queries.iter().map(|(id, query)| QueryRow {
            query_id: id.clone(), query_text: query.as_str().to_owned(),
        }).collect(),
    })?;
    write_new(&query_path, &query_replay)?;
    let child = Command::new(&exe).args([
        if binary_v2 { "open-v2" } else { "open" }, artifact_path.to_str().context("artifact path is not UTF-8")?,
        &hex(&artifact_sha256), &identity.generation_id, &identity.configuration_id,
        &hex(&identity.generation_sha256), query_path.to_str().context("query path is not UTF-8")?,
        if treatment == "exact_capacity" { "true" } else { "false" },
    ]).stdout(Stdio::piped()).stderr(Stdio::piped()).output()?;
    ensure!(child.status.success(), "fresh-process reopen failed: {}", String::from_utf8_lossy(&child.stderr));
    let child_json: Value = serde_json::from_slice(&child.stdout)?;
    let child_query_results = child_json.get("query_results").context("open child omitted query results")?;
    let exact_query_parity = stable_query_projection(child_query_results.as_array().context("child query results were not an array")?)
        == stable_query_projection(&build_query_results);
    ensure!(exact_query_parity, "fresh-process query outputs differ from source build");

    let (mapped_json, mapped_query_parity) = if binary_v2 {
        (None, None)
    } else {
        let mapped_child = Command::new(exe).args([
            "open-mapped", artifact_path.to_str().context("artifact path is not UTF-8")?,
            &hex(&artifact_sha256), &identity.generation_id, &identity.configuration_id,
            &hex(&identity.generation_sha256), query_path.to_str().context("query path is not UTF-8")?,
            if treatment == "exact_capacity" { "true" } else { "false" },
        ]).stdout(Stdio::piped()).stderr(Stdio::piped()).output()?;
        ensure!(mapped_child.status.success(), "fresh-process mapped reopen failed: {}", String::from_utf8_lossy(&mapped_child.stderr));
        let mapped_json: Value = serde_json::from_slice(&mapped_child.stdout)?;
        let mapped_query_results = mapped_json.get("query_results").context("mapped open child omitted query results")?;
        let mapped_query_parity = stable_query_projection(mapped_query_results.as_array().context("mapped child query results were not an array")?)
            == stable_query_projection(&build_query_results);
        ensure!(mapped_query_parity, "mapped fresh-process query outputs differ from source build");
        (Some(mapped_json), Some(mapped_query_parity))
    };

    let receipt = json!({
        "schema": "genesis.refinery.casting.build-measurement/v1",
        "population": population,
        "population_source_sha256": source_sha256,
        "document_count": document_count,
        "configuration_id": identity.configuration_id,
        "generation_id": identity.generation_id,
        "generation_manifest_sha256": hex(&identity.generation_sha256),
        "artifact_sha256": hex(&artifact_sha256),
        "compiled_format_version": if binary_v2 { 2 } else { 1 },
        "artifact_bytes": artifact_bytes,
        "artifact_sections": artifact_anatomy(&artifact_path)?,
        "treatment": treatment,
        "build_ns": build_ns,
        "build_allocator": allocator_delta(alloc_before_build, alloc_after_build, input_live_base, build_peak_extra_bytes),
        "index_allocation_anatomy_before": before_rows,
        "capacity_treatment_ns": treatment_ns,
        "capacity_treatment_live_delta_bytes": after_live - before_live,
        "capacity_treatment_peak_extra_bytes": treatment_peak_extra_bytes,
        "index_allocation_anatomy_after": treatment_rows,
        "allocator_state_after_treatment": {"calls": post_treatment.calls, "requested_bytes": post_treatment.requested_bytes, "live_bytes": post_treatment.live_bytes},
        "workspace_live_delta_bytes": workspace_live - after_live,
        "workspace_live_after_drop_delta_bytes": after_workspace_drop_live - after_live,
        "warmup_query_count": warmup_count,
        "warmup_elapsed_ns": warmup_ns,
        "warmup_result_digest": digest_query_rows(&warmup_results),
        "query_schedule_count": build_query_results.len(),
        "query_result_digest": digest_query_rows(&build_query_results),
        "query_results": build_query_results,
        "query_allocator_gross_calls": query_alloc_after.calls - post_treatment.calls,
        "query_allocator_gross_requested_bytes": query_alloc_after.requested_bytes - post_treatment.requested_bytes,
        "snapshot_write_sync_ns": write_sync_ns,
        "snapshot_write_allocator": allocator_delta(
            write_alloc_before,
            write_alloc_after,
            write_alloc_before.live_bytes,
            write_peak_extra_bytes,
        ),
        "allocator_live_bytes_after_snapshot_write_minus_input_baseline": index_after_write_live - input_live_base,
        "fresh_process_open": child_json,
        "fresh_process_exact_query_parity": exact_query_parity,
        "fresh_process_mapped_open": mapped_json,
        "fresh_process_mapped_exact_query_parity": mapped_query_parity,
        "raw_source_emitted": false
    });
    write_new(&receipt_path, &serde_json::to_vec_pretty(&receipt)?)?;
    println!("{{\"receipt\":\"{}\",\"artifact_sha256\":\"{}\",\"format_version\":{},\"exact_query_parity\":true,\"mapped_query_parity\":{}}}", receipt_path.display(), hex(&artifact_sha256), if binary_v2 { 2 } else { 1 }, mapped_query_parity.map_or_else(|| "null".to_owned(), |value| value.to_string()));
    Ok(())
}

fn open_child(args: &[String]) -> Result<()> {
    let artifact_path = PathBuf::from(&args[0]);
    let artifact_sha = parse_digest(&args[1])?;
    let generation_id = &args[2];
    let configuration_id = &args[3];
    let generation_sha = parse_digest(&args[4])?;
    let query_file: QueryFile = serde_json::from_slice(&fs::read(&args[5])?)?;
    let apply_compaction = args[6] == "true";
    ensure!(args[6] == "true" || args[6] == "false", "compaction flag must be true or false");
    let queries: Vec<(String, CompiledQuery)> = query_file.queries.into_iter()
        .map(|row| (row.query_id, CompiledQuery::from_text(row.query_text))).collect();
    let memory_before_read = memory_snapshot();
    let read_started = Instant::now();
    let bytes = read_bounded(&artifact_path, MAX_ARTIFACT_BYTES)?;
    let read_ns = read_started.elapsed().as_nanos();
    let memory_after_read = memory_snapshot();
    let builder_before = NativeIndex::source_index_build_count();
    let open_started = Instant::now();
    let mut index = NativeIndex::open_compiled_bytes(
        &bytes, generation_id, configuration_id, generation_sha, artifact_sha, MAX_ARTIFACT_BYTES,
    )?;
    let open_ns = open_started.elapsed().as_nanos();
    let memory_after_open = memory_snapshot();
    let builder_calls_during_open = NativeIndex::source_index_build_count() - builder_before;
    drop(bytes);
    let memory_after_input_release = memory_snapshot();
    let capacity_before_compaction = anatomy(index.gen_engine().allocation_anatomy());
    let compact_started = Instant::now();
    if apply_compaction { index.compact_exact_capacities(); }
    let compaction_ns = compact_started.elapsed().as_nanos();
    let capacity_after_compaction = anatomy(index.gen_engine().allocation_anatomy());
    let memory_after_compaction = memory_snapshot();
    let mut workspace = index.workspace();
    let query_results = execute_queries(&index, &mut workspace, &queries)?;
    let memory_after_queries = memory_snapshot();
    ensure!(builder_calls_during_open == 0, "compiled open invoked source builder");
    println!("{}", serde_json::to_string(&json!({
        "schema": "genesis.refinery.rf04-rf05.polish-open-measurement/v1",
        "fresh_process": true,
        "artifact_bytes": fs::metadata(&artifact_path)?.len(),
        "artifact_sha256": hex(&artifact_sha),
        "read_ns": read_ns,
        "open_ns": open_ns,
        "builder_calls_during_open": builder_calls_during_open,
        "input_buffer_released_before_query": true,
        "capacity_treatment_applied_after_open": apply_compaction,
        "capacity_treatment_ns": compaction_ns,
        "capacity_before_compaction": capacity_before_compaction,
        "capacity_after_compaction": capacity_after_compaction,
        "memory_before_read": memory_before_read,
        "memory_after_read": memory_after_read,
        "memory_after_open": memory_after_open,
        "memory_after_input_release": memory_after_input_release,
        "memory_after_compaction": memory_after_compaction,
        "memory_after_queries": memory_after_queries,
        "query_results": query_results
    }))?);
    Ok(())
}

fn open_v2_child(args: &[String]) -> Result<()> {
    let artifact_path = PathBuf::from(&args[0]);
    let artifact_sha = parse_digest(&args[1])?;
    let generation_id = &args[2];
    let configuration_id = &args[3];
    let generation_sha = parse_digest(&args[4])?;
    let query_file: QueryFile = serde_json::from_slice(&fs::read(&args[5])?)?;
    ensure!(args[6] == "false", "v2 measurement does not apply the Scrooge capacity treatment");
    let queries: Vec<(String, CompiledQuery)> = query_file.queries.into_iter()
        .map(|row| (row.query_id, CompiledQuery::from_text(row.query_text))).collect();
    let memory_before_read = memory_snapshot();
    let read_started = Instant::now();
    let bytes = read_bounded(&artifact_path, MAX_ARTIFACT_BYTES)?;
    let read_ns = read_started.elapsed().as_nanos();
    let memory_after_read = memory_snapshot();
    let builder_before = NativeIndex::source_index_build_count();
    let open_started = Instant::now();
    let index = NativeIndex::open_compiled_v2_bytes(
        &bytes,
        generation_id,
        configuration_id,
        generation_sha,
        artifact_sha,
        genesis_core::CompiledAdmissionLimits {
            max_artifact_bytes: MAX_ARTIFACT_BYTES,
            max_section_bytes: MAX_ARTIFACT_BYTES,
            max_decoded_state_bytes: 8 * 1024 * 1024 * 1024,
            max_records: 128 * 1024 * 1024,
            max_string_bytes: 16 * 1024 * 1024,
        },
    )?;
    let open_ns = open_started.elapsed().as_nanos();
    let memory_after_open = memory_snapshot();
    let builder_calls_during_open = NativeIndex::source_index_build_count() - builder_before;
    drop(bytes);
    let memory_after_input_release = memory_snapshot();
    let mut workspace = index.workspace();
    let query_results = execute_queries(&index, &mut workspace, &queries)?;
    let memory_after_queries = memory_snapshot();
    ensure!(builder_calls_during_open == 0, "GNRF v2 activation invoked source builder");
    println!("{}", serde_json::to_string(&json!({
        "schema": "genesis.foundry.casting.open-measurement/v1",
        "format_version": 2,
        "fresh_process": true,
        "artifact_bytes": fs::metadata(&artifact_path)?.len(),
        "artifact_sha256": hex(&artifact_sha),
        "read_ns": read_ns,
        "open_ns": open_ns,
        "builder_calls_during_open": builder_calls_during_open,
        "input_buffer_released_before_query": true,
        "memory_before_read": memory_before_read,
        "memory_after_read": memory_after_read,
        "memory_after_open": memory_after_open,
        "memory_after_input_release": memory_after_input_release,
        "memory_after_queries": memory_after_queries,
        "query_results": query_results
    }))?);
    Ok(())
}

fn open_mapped_child(args: &[String]) -> Result<()> {
    let artifact_path = PathBuf::from(&args[0]);
    let artifact_sha = parse_digest(&args[1])?;
    let generation_id = &args[2];
    let configuration_id = &args[3];
    let generation_sha = parse_digest(&args[4])?;
    let query_file: QueryFile = serde_json::from_slice(&fs::read(&args[5])?)?;
    let apply_compaction = args[6] == "true";
    ensure!(args[6] == "true" || args[6] == "false", "compaction flag must be true or false");
    let queries: Vec<(String, CompiledQuery)> = query_file.queries.into_iter()
        .map(|row| (row.query_id, CompiledQuery::from_text(row.query_text))).collect();
    let file_len = fs::metadata(&artifact_path)?.len();
    ensure!(file_len > 0 && file_len <= MAX_ARTIFACT_BYTES, "mapped artifact outside admitted byte range");
    let memory_before_hash = memory_snapshot();
    let hash_started = Instant::now();
    let actual_sha = sha256_file(&artifact_path)?;
    let hash_ns = hash_started.elapsed().as_nanos();
    ensure!(actual_sha == artifact_sha, "whole-artifact digest does not match expected identity");
    let memory_after_hash = memory_snapshot();
    let builder_before = NativeIndex::source_index_build_count();
    let open_started = Instant::now();
    let mut index = NativeIndex::open_compiled(
        &artifact_path, generation_id, configuration_id, generation_sha,
    )?;
    let open_ns = open_started.elapsed().as_nanos();
    let memory_after_open = memory_snapshot();
    let builder_calls_during_open = NativeIndex::source_index_build_count() - builder_before;
    let recheck_started = Instant::now();
    let post_open_sha = sha256_file(&artifact_path)?;
    let recheck_ns = recheck_started.elapsed().as_nanos();
    ensure!(post_open_sha == artifact_sha, "artifact bytes changed during mapped open");
    let memory_after_identity_recheck = memory_snapshot();
    let capacity_before_compaction = anatomy(index.gen_engine().allocation_anatomy());
    let compact_started = Instant::now();
    if apply_compaction { index.compact_exact_capacities(); }
    let compaction_ns = compact_started.elapsed().as_nanos();
    let capacity_after_compaction = anatomy(index.gen_engine().allocation_anatomy());
    let memory_after_compaction = memory_snapshot();
    let mut workspace = index.workspace();
    let query_results = execute_queries(&index, &mut workspace, &queries)?;
    let memory_after_queries = memory_snapshot();
    ensure!(builder_calls_during_open == 0, "mapped compiled open invoked source builder");
    println!("{}", serde_json::to_string(&json!({
        "schema": "genesis.refinery.rf04-rf05.polish-mapped-open-measurement/v1",
        "fresh_process": true,
        "artifact_bytes": file_len,
        "artifact_sha256": hex(&artifact_sha),
        "whole_artifact_hash_before_open_ns": hash_ns,
        "open_ns": open_ns,
        "whole_artifact_hash_recheck_ns": recheck_ns,
        "whole_artifact_hash_rechecked_after_open": true,
        "builder_calls_during_open": builder_calls_during_open,
        "capacity_treatment_applied_after_open": apply_compaction,
        "capacity_treatment_ns": compaction_ns,
        "capacity_before_compaction": capacity_before_compaction,
        "capacity_after_compaction": capacity_after_compaction,
        "memory_before_hash": memory_before_hash,
        "memory_after_hash": memory_after_hash,
        "memory_after_open": memory_after_open,
        "memory_after_identity_recheck": memory_after_identity_recheck,
        "memory_after_compaction": memory_after_compaction,
        "memory_after_queries": memory_after_queries,
        "query_results": query_results
    }))?);
    Ok(())
}

fn execute_queries(index: &NativeIndex, workspace: &mut NativeWorkspace, queries: &[(String, CompiledQuery)]) -> Result<Vec<Value>> {
    let mut rows = Vec::with_capacity(queries.len());
    for (query_id, query) in queries {
        let started = Instant::now();
        let result = index.search(workspace, query, SearchBudget { candidate_limit: 150 })?;
        let elapsed_ns = started.elapsed().as_nanos();
        let mut hasher = Sha256::new();
        let mut hit_count = 0_u64;
        for hit in result.hits() {
            hasher.update(hit.source.namespace.as_bytes());
            hasher.update(hit.source.doc_id.to_le_bytes());
            hasher.update(hit.source.revision_id.to_le_bytes());
            hasher.update(hit.source.content_blake3);
            hasher.update(hit.binding.span.start_byte.to_le_bytes());
            hasher.update(hit.binding.span.end_byte.to_le_bytes());
            hasher.update(hit.score_bits.to_le_bytes());
            hit_count += 1;
        }
        let digest = hex(&hasher.finalize());
        rows.push(json!({"query_id":query_id,"elapsed_ns":elapsed_ns,"hit_count":hit_count,"result_sha256":digest}));
    }
    Ok(rows)
}

fn revisions(docs: Vec<(String, String)>) -> Vec<SourceRevisionInput> {
    docs.into_iter().enumerate().map(|(doc_id, (title, text))| SourceRevisionInput {
        namespace: "genesis-refinery-rf04-rf05-synthetic".into(),
        resource_id: format!("doc-{doc_id}"),
        doc_id: doc_id as u64,
        revision_id: 1,
        title,
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }).collect()
}

fn revision_source_sha256(revisions: &[SourceRevisionInput]) -> String {
    let mut hash = Sha256::new();
    for (id, source) in revisions.iter().enumerate() {
        hash.update((id as u64).to_le_bytes());
        hash.update((source.title.len() as u64).to_le_bytes());
        hash.update(source.title.as_bytes());
        hash.update((source.text.len() as u64).to_le_bytes());
        hash.update(source.text.as_bytes());
    }
    hex(&hash.finalize())
}

fn anatomy(rows: Vec<(String, usize, usize)>) -> Vec<Value> {
    rows.into_iter().map(|(component, len, capacity)| json!({
        "component":component,"logical_bytes":len,"capacity_bytes":capacity,
        "reported_slack_bytes":capacity.saturating_sub(len)
    })).collect()
}

fn artifact_anatomy(path: &Path) -> Result<Value> {
    let mut file = File::open(path)?;
    let mut prefix = [0_u8; 184];
    file.read_exact(&mut prefix)?;
    let total = fs::metadata(path)?.len();
    if &prefix[..8] == b"GNRF0001" {
        let metadata = u64::from_le_bytes(prefix[12..20].try_into()?);
        let state = u64::from_le_bytes(prefix[20..28].try_into()?);
        Ok(json!({"framing":"GNRF v1","header_bytes":156,"metadata_bytes":metadata,
            "query_state_bytes":state,"total_bytes":total,
            "sections_sum_exact":156+metadata+state==total}))
    } else {
        ensure!(&prefix[..8] == b"GNRF0002", "unexpected compiled format framing");
        let metadata = u64::from_le_bytes(prefix[56..64].try_into()?);
        let state = u64::from_le_bytes(prefix[128..136].try_into()?);
        let metadata_offset = u64::from_le_bytes(prefix[48..56].try_into()?);
        let state_offset = u64::from_le_bytes(prefix[120..128].try_into()?);
        Ok(json!({"framing":"GNRF v2","header_and_directory_bytes":184,
            "metadata_bytes":metadata,"state_bytes":state,"metadata_offset":metadata_offset,
            "state_offset":state_offset,"padding_bytes":state_offset-(metadata_offset+metadata),
            "total_bytes":total,"sections_sum_exact":state_offset+state==total}))
    }
}

fn allocator_delta(before: AllocSnapshot, after: AllocSnapshot, base_live: i64, peak_extra: i64) -> Value {
    json!({"gross_calls":after.calls-before.calls,"gross_requested_bytes":after.requested_bytes-before.requested_bytes,
        "live_bytes_after_build_minus_prebuild":after.live_bytes-base_live,"peak_live_bytes_above_prebuild":peak_extra})
}

fn stable_query_projection(rows: &[Value]) -> Vec<Value> {
    rows.iter().map(|row| json!({
        "query_id": row.get("query_id"),
        "hit_count": row.get("hit_count"),
        "result_sha256": row.get("result_sha256")
    })).collect()
}
fn digest_query_rows(rows: &[Value]) -> String {
    hex(&Sha256::digest(serde_json::to_vec(&stable_query_projection(rows)).unwrap_or_default()))
}
fn parse_treatment(value: &str) -> Result<&'static str> { match value { "none" => Ok("none"), "exact_capacity" => Ok("exact_capacity"), _ => bail!("treatment must be none or exact_capacity") } }
fn write_new(path: &Path, bytes: &[u8]) -> Result<()> {
    if let Some(parent) = path.parent() { fs::create_dir_all(parent)?; }
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    use std::io::Write;
    file.write_all(bytes)?;
    file.sync_all()?;
    Ok(())
}
fn sha256_file(path: &Path) -> Result<[u8; 32]> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut chunk = [0_u8; 64 * 1024];
    loop { let n = file.read(&mut chunk)?; if n == 0 { break; } hasher.update(&chunk[..n]); }
    Ok(hasher.finalize().into())
}
fn read_bounded(path: &Path, maximum: u64) -> Result<Vec<u8>> {
    let mut file = File::open(path)?;
    let expected = file.metadata()?.len();
    ensure!(expected > 0 && expected <= maximum, "artifact outside admitted byte range");
    let mut bytes = Vec::new();
    bytes.try_reserve_exact(usize::try_from(expected)?)?;
    let mut chunk = [0_u8; 64 * 1024];
    loop {
        let n = file.read(&mut chunk)?;
        if n == 0 { break; }
        ensure!(bytes.len().checked_add(n).is_some_and(|length| length as u64 <= expected), "artifact grew while reading");
        bytes.extend_from_slice(&chunk[..n]);
    }
    ensure!(bytes.len() as u64 == expected && file.metadata()?.len() == expected, "artifact changed during read");
    Ok(bytes)
}
fn parse_digest(value: &str) -> Result<[u8; 32]> {
    ensure!(value.len() == 64, "SHA-256 must have 64 hex characters");
    let mut out = [0_u8; 32];
    for (i, pair) in value.as_bytes().chunks_exact(2).enumerate() { out[i] = u8::from_str_radix(std::str::from_utf8(pair)?, 16)?; }
    Ok(out)
}
fn hex(bytes: &[u8]) -> String { bytes.iter().map(|byte| format!("{byte:02x}")).collect() }

#[derive(Clone)]
struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn unit(&mut self) -> f64 { (self.next() >> 11) as f64 / (1u64 << 53) as f64 }
}

fn scale_corpus(docs: usize, len: usize, seed: u64) -> Vec<(u64, String, String)> {
    const VOCAB: usize = 50_000;
    let mut rng = Rng(seed);
    let mut out = Vec::with_capacity(docs);
    for doc in 0..docs {
        let mut tokens: Vec<String> = (0..len).map(|_| scale_term(((VOCAB as f64).powf(rng.unit()) as usize).min(VOCAB - 1))).collect();
        if rng.unit() < 0.1 {
            let repeated = scale_term(((VOCAB as f64).powf(rng.unit()) as usize).min(VOCAB - 1));
            for _ in 0..4 { let position = rng.next() as usize % len; tokens[position] = repeated.clone(); }
        }
        if rng.unit() < 0.05 {
            let position = rng.next() as usize % len;
            tokens[position] = format!("c{}-{}", doc % 997, rng.next() % 90 + 10);
        }
        out.push((doc as u64, String::new(), tokens.join(" ")));
    }
    out
}

fn scale_term(mut id: usize) -> String {
    const BASE36: &[u8] = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut bytes = Vec::with_capacity(8);
    loop { bytes.push(BASE36[id % 36]); id /= 36; if id == 0 { break; } }
    bytes.reverse();
    let mut term = String::with_capacity(bytes.len() + 1);
    term.push('t');
    term.push_str(std::str::from_utf8(&bytes).expect("base36 digits are UTF-8"));
    term
}

fn passage_source_sha256(passages: &[(u64, String, String)]) -> String {
    let mut hash = Sha256::new();
    for (id, title, text) in passages {
        hash.update(id.to_le_bytes());
        hash.update((title.len() as u64).to_le_bytes());
        hash.update(title.as_bytes());
        hash.update((text.len() as u64).to_le_bytes());
        hash.update(text.as_bytes());
    }
    hex(&hash.finalize())
}

fn scale_queries(corpus: &[(u64, String, String)], groups: usize, count: usize, seed: u64) -> Vec<QueryRow> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..count).map(|i| {
        let doc = (rng.next() as usize) % corpus.len();
        let words: Vec<&str> = corpus[doc].2.split(' ').collect();
        let query = (0..groups).map(|_| words[(rng.next() as usize) % words.len()]).collect::<Vec<_>>().join(" ");
        QueryRow { query_id: format!("Q-{i:05}"), query_text: query }
    }).collect()
}

#[derive(Serialize)]
struct MemorySnapshot { private_bytes: u64, working_set_bytes: u64, peak_working_set_bytes: u64, page_faults: u32 }

#[cfg(windows)]
#[repr(C)]
struct ProcessMemoryCountersEx { cb:u32, page_fault_count:u32, peak_working_set_size:usize, working_set_size:usize,
    quota_peak_paged_pool_usage:usize, quota_paged_pool_usage:usize, quota_peak_non_paged_pool_usage:usize,
    quota_non_paged_pool_usage:usize, pagefile_usage:usize, peak_pagefile_usage:usize, private_usage:usize }

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" { fn K32GetProcessMemoryInfo(process:isize, counters:*mut ProcessMemoryCountersEx, size:u32) -> i32; }

#[cfg(windows)]
fn memory_snapshot() -> Option<MemorySnapshot> {
    let mut c = ProcessMemoryCountersEx { cb:std::mem::size_of::<ProcessMemoryCountersEx>() as u32,
        page_fault_count:0, peak_working_set_size:0, working_set_size:0, quota_peak_paged_pool_usage:0,
        quota_paged_pool_usage:0, quota_peak_non_paged_pool_usage:0, quota_non_paged_pool_usage:0,
        pagefile_usage:0, peak_pagefile_usage:0, private_usage:0 };
    let ok = unsafe { K32GetProcessMemoryInfo(-1_isize, &mut c, std::mem::size_of::<ProcessMemoryCountersEx>() as u32) };
    (ok != 0).then_some(MemorySnapshot { private_bytes:c.private_usage as u64, working_set_bytes:c.working_set_size as u64,
        peak_working_set_bytes:c.peak_working_set_size as u64, page_faults:c.page_fault_count })
}

#[cfg(not(windows))]
fn memory_snapshot() -> Option<MemorySnapshot> { None }
