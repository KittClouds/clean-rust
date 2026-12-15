//! Matched RF03 source-build versus whole-artifact-pinned reopen measurement.
//! Source text is accepted only from the explicit synthetic fixture and is never printed.

use std::fs::{self, File};
use std::io::Read;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::thread;
use std::time::Instant;

use genesis_core::{
    CompiledQuery, GenerationSpec, NativeIndex, NativeWorkspace, SearchBudget, SourceRevisionInput,
    SUPPORTED_CONFIGURATION_ID,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

const MAX_ARTIFACT_BYTES: u64 = 2 * 1024 * 1024 * 1024;

#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<CorpusDoc>,
}
#[derive(Deserialize)]
struct CorpusDoc {
    title: String,
    text: String,
}
#[derive(Deserialize)]
struct QueryFile {
    queries: Vec<QueryRow>,
}
#[derive(Deserialize)]
struct QueryRow {
    query_id: String,
    query_text: String,
}
#[derive(Deserialize, Serialize)]
struct ChildResult {
    schema: String,
    fresh_process: bool,
    open_us: u128,
    builder_calls_during_open: u64,
    first_query_us: u128,
    warm_query_us: Vec<u128>,
    hit_count: usize,
    query_result_sha256: String,
    artifact_bytes: u64,
    concurrent_reader_loads: Vec<ReaderLoad>,
    memory_before_open: Option<MemorySnapshot>,
    memory_after_read: Option<MemorySnapshot>,
    memory_after_open: Option<MemorySnapshot>,
    memory_after_input_release: Option<MemorySnapshot>,
    memory_after_queries: Option<MemorySnapshot>,
    memory_after_reader_release: Option<MemorySnapshot>,
}

#[derive(Deserialize, Serialize)]
struct ReaderLoad {
    independent_readers: usize,
    queries_per_reader: usize,
    total_queries: usize,
    elapsed_us: u128,
    us_per_query: u128,
}

#[derive(Deserialize, Serialize)]
struct MemorySnapshot {
    private_bytes: u64,
    working_set_bytes: u64,
    peak_working_set_bytes: u64,
    page_faults: u32,
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    if !cfg!(feature = "refinery_diagnostics") {
        return Err("run with refinery_diagnostics enabled".into());
    }
    let mut args = std::env::args().skip(1);
    match args.next().as_deref() {
        Some("child") => child(
            PathBuf::from(args.next().ok_or("missing artifact")?),
            parse_digest(&args.next().ok_or("missing artifact SHA-256")?)?,
            args.next().ok_or("missing generation id")?,
            args.next().ok_or("missing configuration id")?,
            parse_digest(&args.next().ok_or("missing generation manifest SHA-256")?)?,
            args.next().ok_or("missing query")?,
        ),
        Some("measure") => measure(
            PathBuf::from(args.next().ok_or("missing synthetic corpus JSON")?),
            PathBuf::from(args.next().ok_or("missing query JSON")?),
            PathBuf::from(args.next().ok_or("missing output artifact")?),
        ),
        _ => Err(
            "usage: native_lifecycle_rf03 measure <corpus.json> <queries.json> <artifact.gnr>"
                .into(),
        ),
    }
}

fn measure(
    corpus_path: PathBuf,
    query_path: PathBuf,
    artifact_path: PathBuf,
) -> Result<(), Box<dyn std::error::Error>> {
    if artifact_path.exists() {
        return Err(format!("refusing to overwrite {}", artifact_path.display()).into());
    }
    let memory_before_acquisition = memory_snapshot();
    let source_start = Instant::now();
    let corpus: CorpusFile = serde_json::from_slice(&fs::read(&corpus_path)?)?;
    let queries: QueryFile = serde_json::from_slice(&fs::read(&query_path)?)?;
    let query = queries.queries.first().ok_or("empty query fixture")?;
    let source_bytes = corpus
        .docs
        .iter()
        .map(|doc| doc.text.len() as u64)
        .sum::<u64>();
    let revisions = corpus
        .docs
        .into_iter()
        .enumerate()
        .map(|(doc_id, doc)| SourceRevisionInput {
            namespace: "genesis-refinery-s01".into(),
            resource_id: format!("s01-doc-{doc_id}"),
            doc_id: doc_id as u64,
            revision_id: 1,
            title: doc.title,
            text: doc.text,
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect::<Vec<_>>();
    let source_acquisition_us = source_start.elapsed().as_micros();
    let memory_after_acquisition = memory_snapshot();

    let builds_before = NativeIndex::source_index_build_count();
    let build_start = Instant::now();
    let index = NativeIndex::build(
        GenerationSpec {
            generation_id: "rf0102-s01-lifecycle-g1".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
        },
        revisions,
    )?;
    let source_identity_count = index.source_identities().len();
    let source_build_us = build_start.elapsed().as_micros();
    let memory_after_build = memory_snapshot();
    let source_builder_calls =
        NativeIndex::source_index_build_count().saturating_sub(builds_before);
    if source_builder_calls == 0 {
        return Err("source builder instrumentation did not fire".into());
    }
    let mut workspace = index.workspace();
    let (built_hit_count, built_result_sha256) =
        query_digest(&index, &mut workspace, &query.query_text)?;

    let write_start = Instant::now();
    index.write_compiled(&artifact_path)?;
    let write_sync_us = write_start.elapsed().as_micros();
    let artifact_bytes = fs::metadata(&artifact_path)?.len();
    let artifact_sha256 = hash_file(&artifact_path)?;
    let memory_after_write = memory_snapshot();
    let identity = index.identity().clone();
    drop(index);

    let child = Command::new(std::env::current_exe()?)
        .arg("child")
        .arg(&artifact_path)
        .arg(hex(&artifact_sha256))
        .arg(&identity.generation_id)
        .arg(&identity.configuration_id)
        .arg(hex(&identity.generation_sha256))
        .arg(&query.query_text)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output()?;
    if !child.status.success() {
        return Err(format!(
            "fresh-process open failed: {}",
            String::from_utf8_lossy(&child.stderr)
        )
        .into());
    }
    let reopened: ChildResult = serde_json::from_slice(&child.stdout)?;
    if reopened.builder_calls_during_open != 0
        || reopened.query_result_sha256 != built_result_sha256
        || reopened.hit_count != built_hit_count
    {
        return Err("reopened query differs from the source-built result".into());
    }
    let result = serde_json::json!({
        "schema": "genesis.refinery.rf03.lifecycle-measurement/v1",
        "population": "synthetic-s01",
        "query_id": query.query_id,
        "configuration_id": identity.configuration_id,
        "generation_id": identity.generation_id,
        "generation_manifest_sha256": hex(&identity.generation_sha256),
        "artifact_sha256": hex(&artifact_sha256),
        "documents": source_identity_count,
        "source_input_bytes": source_bytes,
        "source_acquisition_us": source_acquisition_us,
        "process_memory_before_acquisition": memory_before_acquisition,
        "process_memory_after_acquisition": memory_after_acquisition,
        "process_memory_after_build": memory_after_build,
        "process_memory_after_write": memory_after_write,
        "source_build_us": source_build_us,
        "snapshot_write_sync_us": write_sync_us,
        "compiled_artifact_bytes": artifact_bytes,
        "source_builder_calls_during_build": source_builder_calls,
        "fresh_process_open_us": reopened.open_us,
        "builder_calls_during_open": reopened.builder_calls_during_open,
        "first_query_after_open_us": reopened.first_query_us,
        "warm_queries_us": reopened.warm_query_us,
        "concurrent_reader_loads": reopened.concurrent_reader_loads,
        "hit_count": reopened.hit_count,
        "query_result_sha256": reopened.query_result_sha256,
        "query_result_projection": "doc_id_le || score_bits_le || content_blake3; matches RF0102 source example",
        "exact_query_parity": true,
        "raw_source_emitted": false
    });
    println!("{}", serde_json::to_string(&result)?);
    Ok(())
}

fn child(
    artifact: PathBuf,
    artifact_sha256: [u8; 32],
    generation_id: String,
    configuration_id: String,
    generation_manifest_sha256: [u8; 32],
    query: String,
) -> Result<(), Box<dyn std::error::Error>> {
    let before = NativeIndex::source_index_build_count();
    let open_start = Instant::now();
    let memory_before_open = memory_snapshot();
    let bytes = read_exact_bounded(&artifact, MAX_ARTIFACT_BYTES)?;
    let artifact_bytes = bytes.len() as u64;
    let memory_after_read = memory_snapshot();
    let index = NativeIndex::open_compiled_bytes(
        &bytes,
        &generation_id,
        &configuration_id,
        generation_manifest_sha256,
        artifact_sha256,
        MAX_ARTIFACT_BYTES,
    )?;
    let open_us = open_start.elapsed().as_micros();
    let memory_after_open = memory_snapshot();
    drop(bytes);
    let memory_after_input_release = memory_snapshot();
    let builder_calls_during_open = NativeIndex::source_index_build_count().saturating_sub(before);
    if builder_calls_during_open != 0 {
        return Err("compiled reopen called the source builder".into());
    }
    let mut workspace = index.workspace();
    let first_start = Instant::now();
    let (hit_count, query_result_sha256) = query_digest(&index, &mut workspace, &query)?;
    let first_query_us = first_start.elapsed().as_micros();
    let mut warm_query_us = Vec::with_capacity(9);
    for _ in 0..9 {
        let start = Instant::now();
        let (count, digest) = query_digest(&index, &mut workspace, &query)?;
        warm_query_us.push(start.elapsed().as_micros());
        if count != hit_count || digest != query_result_sha256 {
            return Err("warm query result changed".into());
        }
    }
    let mut concurrent_reader_loads = Vec::with_capacity(3);
    for reader_count in [1_usize, 2, 4] {
        let started = Instant::now();
        let observed = thread::scope(|scope| -> Result<(), String> {
            let mut handles = Vec::with_capacity(reader_count);
            for _ in 0..reader_count {
                handles.push(scope.spawn(|| {
                    let mut independent_workspace = index.workspace();
                    let mut final_digest = String::new();
                    for _ in 0..25 {
                        let (count, digest) =
                            query_digest(&index, &mut independent_workspace, &query)
                                .map_err(|error| error.to_string())?;
                        if count != hit_count || digest != query_result_sha256 {
                            return Err("concurrent reader result differs".into());
                        }
                        final_digest = digest;
                    }
                    Ok::<String, String>(final_digest)
                }));
            }
            for handle in handles {
                handle
                    .join()
                    .map_err(|_| "reader thread panicked".to_owned())??;
            }
            Ok(())
        });
        observed.map_err(|error| -> Box<dyn std::error::Error> { error.into() })?;
        let elapsed_us = started.elapsed().as_micros();
        let total_queries = reader_count * 25;
        concurrent_reader_loads.push(ReaderLoad {
            independent_readers: reader_count,
            queries_per_reader: 25,
            total_queries,
            elapsed_us,
            us_per_query: elapsed_us / total_queries as u128,
        });
    }
    let memory_after_queries = memory_snapshot();
    drop(workspace);
    drop(index);
    let memory_after_reader_release = memory_snapshot();
    println!(
        "{}",
        serde_json::to_string(&ChildResult {
            schema: "genesis.refinery.rf03.fresh-process/v1".into(),
            fresh_process: true,
            open_us,
            builder_calls_during_open,
            first_query_us,
            warm_query_us,
            hit_count,
            query_result_sha256,
            artifact_bytes,
            concurrent_reader_loads,
            memory_before_open,
            memory_after_read,
            memory_after_open,
            memory_after_input_release,
            memory_after_queries,
            memory_after_reader_release,
        })?
    );
    Ok(())
}

fn read_exact_bounded(path: &PathBuf, maximum: u64) -> Result<Vec<u8>, Box<dyn std::error::Error>> {
    let mut file = File::open(path)?;
    let declared = file.metadata()?.len();
    if declared == 0 || declared > maximum {
        return Err("artifact length is outside the admitted range".into());
    }
    let capacity = usize::try_from(declared)?;
    let mut bytes = Vec::new();
    bytes.try_reserve_exact(capacity)?;
    let mut chunk = [0_u8; 64 * 1024];
    loop {
        let count = file.read(&mut chunk)?;
        if count == 0 {
            break;
        }
        if bytes
            .len()
            .checked_add(count)
            .filter(|size| *size <= capacity)
            .is_none()
        {
            return Err("artifact grew beyond its admitted length".into());
        }
        bytes.extend_from_slice(&chunk[..count]);
    }
    if bytes.len() != capacity || file.metadata()?.len() != declared {
        return Err("artifact changed length during bounded read".into());
    }
    Ok(bytes)
}

fn query_digest(
    index: &NativeIndex,
    workspace: &mut NativeWorkspace,
    query: &str,
) -> Result<(usize, String), Box<dyn std::error::Error>> {
    let result = index.search(
        workspace,
        &CompiledQuery::from_text(query),
        SearchBudget {
            candidate_limit: 150,
        },
    )?;
    let mut hash = Sha256::new();
    let mut count = 0;
    for hit in result.hits() {
        hash.update(hit.source.doc_id.to_le_bytes());
        hash.update(hit.score_bits.to_le_bytes());
        hash.update(hit.source.content_blake3);
        count += 1;
    }
    Ok((count, hex(&hash.finalize())))
}

fn hash_file(path: &PathBuf) -> Result<[u8; 32], Box<dyn std::error::Error>> {
    let mut file = File::open(path)?;
    let mut hash = Sha256::new();
    let mut chunk = [0_u8; 64 * 1024];
    loop {
        let count = file.read(&mut chunk)?;
        if count == 0 {
            break;
        }
        hash.update(&chunk[..count]);
    }
    Ok(hash.finalize().into())
}

fn parse_digest(value: &str) -> Result<[u8; 32], Box<dyn std::error::Error>> {
    if value.len() != 64 {
        return Err("SHA-256 must have 64 hex characters".into());
    }
    let mut digest = [0; 32];
    for (i, pair) in value.as_bytes().chunks_exact(2).enumerate() {
        digest[i] = u8::from_str_radix(std::str::from_utf8(pair)?, 16)?;
    }
    Ok(digest)
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

#[cfg(windows)]
#[repr(C)]
struct ProcessMemoryCountersEx {
    cb: u32,
    page_fault_count: u32,
    peak_working_set_size: usize,
    working_set_size: usize,
    quota_peak_paged_pool_usage: usize,
    quota_paged_pool_usage: usize,
    quota_peak_non_paged_pool_usage: usize,
    quota_non_paged_pool_usage: usize,
    pagefile_usage: usize,
    peak_pagefile_usage: usize,
    private_usage: usize,
}

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn K32GetProcessMemoryInfo(
        process: isize,
        counters: *mut ProcessMemoryCountersEx,
        size: u32,
    ) -> i32;
}

#[cfg(windows)]
fn memory_snapshot() -> Option<MemorySnapshot> {
    let mut counters = ProcessMemoryCountersEx {
        cb: std::mem::size_of::<ProcessMemoryCountersEx>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
        private_usage: 0,
    };
    let ok = unsafe {
        K32GetProcessMemoryInfo(
            -1_isize,
            &mut counters,
            std::mem::size_of::<ProcessMemoryCountersEx>() as u32,
        )
    };
    (ok != 0).then_some(MemorySnapshot {
        private_bytes: counters.private_usage as u64,
        working_set_bytes: counters.working_set_size as u64,
        peak_working_set_bytes: counters.peak_working_set_size as u64,
        page_faults: counters.page_fault_count,
    })
}

#[cfg(not(windows))]
fn memory_snapshot() -> Option<MemorySnapshot> {
    None
}
