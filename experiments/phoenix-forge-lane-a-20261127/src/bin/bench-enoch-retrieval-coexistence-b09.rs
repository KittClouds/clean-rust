//! Plan B09 diagnostic: measure transient QPS response while Enoch NER runs.
//! The receipt contains hashes, counts, timings, and no query or document text.

use anyhow::{bail, ensure, Context, Result};
use blake3::Hasher as Blake3;
use phoenix_gliner25::{chunk::model_word_count, features::RawMention};
use phoenix_lexical_qps_ascii::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeSet,
    fs::{self, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Barrier,
    },
    thread,
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;
#[path = "../forge_b09_query.rs"]
mod query;
#[path = "../forge_c01_scheduler.rs"]
mod scheduler;

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const B08_RECEIPT_SHA256: &str = "63acac4499ccad29ff32d7b91255a70512b9c328680f8c59547fd537889c3dda";
const B08_ENTITY_COUNT: usize = 4_427;
const EXPECTED_B08_NER: &str = "e243fc22d87dcc5bd3be9b13e6556b5d938db4dd29bd9329379a267b1be91e1e";
const MODEL_REVISION: &str = "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0";
use query::QueryRun;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() != 5 {
        bail!("usage: bench-enoch-retrieval-coexistence-b09 SOURCE MODEL_ROOT ORT_DLL B08_RECEIPT OUTPUT_JSON");
    }
    if let Err(error) = run(&args) {
        let _ = write_failure_receipt(&args[4], &format!("{error:#}"));
        return Err(error);
    }
    Ok(())
}

fn run(args: &[PathBuf]) -> Result<()> {
    let source_path = &args[0];
    let model_root = &args[1];
    let ort_path = &args[2];
    let b08_path = &args[3];
    let output_path = &args[4];
    ensure!(source_path.is_file(), "Complete Enoch source is missing");
    ensure!(
        model_root.is_dir(),
        "pinned GLiNER model directory is missing"
    );
    ensure!(ort_path.is_file(), "pinned ONNX Runtime DLL is missing");
    ensure!(
        std::env::var_os("ORT_DYLIB_PATH")
            .map(PathBuf::from)
            .as_ref()
            == Some(ort_path),
        "ORT_DYLIB_PATH must equal the pinned ONNX Runtime DLL"
    );

    let b08_bytes = fs::read(b08_path)?;
    ensure!(
        sha256(&b08_bytes) == B08_RECEIPT_SHA256,
        "frozen B08 receipt hash changed"
    );
    let b08: serde_json::Value = serde_json::from_slice(&b08_bytes)?;
    ensure!(b08["status"] == "PASS", "B08 baseline did not pass");
    let b08_qps = b08["protocol"]["warmup"]["qps_fingerprint_blake3"]
        .as_str()
        .context("B08 QPS fingerprint missing")?;

    // One owned read is the canonical source buffer for parsing, QPS, and NER.
    let source_bytes = fs::read(source_path).context("read Complete Enoch once")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "source byte count changed"
    );
    let source_sha256 = sha256(&source_bytes);
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let source = Arc::new(String::from_utf8(source_bytes).context("source is not UTF-8")?);
    let reference = enoch_structure::parse_reference(&source)?;
    ensure!(
        reference == enoch_structure::parse_memchr(&source)?,
        "independent parsers disagree"
    );
    ensure!(
        reference.books.len() == 5 && reference.chapters.len() == 25,
        "structure counts changed"
    );
    enoch_structure::validate_structure(&source, &reference)?;

    let queries = Arc::<[String]>::from(make_queries(&source, &reference));
    ensure!(queries.len() == 25, "frozen query count changed");
    let query_set_blake3 = query::query_set_fingerprint(&queries);
    let index = Arc::new(build_qps(&source, &reference)?);
    let qps_stats = index.stats();
    let qps_query_receipt = query::baseline_result_signatures(&index, &queries)?;
    ensure!(
        qps_query_receipt.2 == queries.len(),
        "frozen chapter-prefix query set no longer has complete hit coverage"
    );
    ensure!(
        qps_query_receipt.0 == b08_qps,
        "transient QPS generation differs from frozen B08"
    );
    let expected_signatures = Arc::<[String]>::from(qps_query_receipt.1);
    let expected_result_fingerprint = query::signatures_fingerprint(&expected_signatures);

    // Baseline two simultaneous readers so the comparison holds query concurrency constant.
    let baseline_workers = query::fixed_query_workers(
        Arc::clone(&index),
        Arc::clone(&queries),
        Arc::clone(&expected_signatures),
        query::BASELINE_QUERIES_PER_WORKER,
    )?;
    let baseline = query::summarize_workers(baseline_workers)?;

    let labels = Arc::<[String]>::from(
        scheduler::C01_LABELS
            .iter()
            .map(|label| (*label).to_owned())
            .collect::<Vec<_>>(),
    );
    let work_regions =
        Arc::<[scheduler::WorkRegion]>::from(build_work_regions(&source, &reference)?);
    ensure!(
        !work_regions.is_empty(),
        "NER workload has no source regions"
    );
    let coexistence_inputs = CoexistenceInputs {
        model_root: model_root.clone(),
        source,
        regions: work_regions,
        labels,
        index,
        queries: Arc::clone(&queries),
        expected_signatures,
    };
    let eight_thread_arm = run_coexistence_arm(8, &coexistence_inputs)?;
    let six_thread_arm = run_coexistence_arm(6, &coexistence_inputs)?;

    let ner_correct = eight_thread_arm.ner_fingerprint == EXPECTED_B08_NER
        && six_thread_arm.ner_fingerprint == EXPECTED_B08_NER
        && eight_thread_arm.ner_entity_count == B08_ENTITY_COUNT
        && six_thread_arm.ner_entity_count == B08_ENTITY_COUNT;
    let qps_correct = baseline.result_mismatches == 0
        && baseline.expected_hit_count == baseline.query_count
        && eight_thread_arm.queries.result_mismatches == 0
        && six_thread_arm.queries.result_mismatches == 0
        && eight_thread_arm.queries.expected_hit_count == eight_thread_arm.queries.query_count
        && six_thread_arm.queries.expected_hit_count == six_thread_arm.queries.query_count;
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_retrieval_coexistence_b09_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_RETRIEVAL_COEXISTENCE_B09",
        "status": if ner_correct && qps_correct { "PASS" } else { "FAIL" },
        "plan_mapping": {
            "flight": "B09 retrieval coexistence",
            "coverage": "two concurrent QPS readers during a complete source-backed CPU NER pass",
            "not_covered": ["retrieval relevance", "GPU", "multi-document scaling", "production serving"]
        },
        "source": { "bytes": SOURCE_BYTES, "sha256": source_sha256, "read_count": 1 },
        "model": { "revision": MODEL_REVISION, "ner_thread_arms": [8, 6], "provider": "CPU" },
        "qps": {
            "documents": qps_stats.documents,
            "terms": qps_stats.terms,
            "posting_rows": qps_stats.posting_rows,
            "positions": qps_stats.positions,
            "estimated_bytes": qps_stats.estimated_bytes,
            "query_count": queries.len(),
            "query_set_blake3": query_set_blake3,
            "baseline_result_fingerprint_blake3": expected_result_fingerprint,
            "frozen_b08_fingerprint_match": qps_query_receipt.0 == b08_qps
        },
        "protocol": {
            "query_workers": query::QUERY_WORKERS,
            "baseline_queries_per_worker": query::BASELINE_QUERIES_PER_WORKER,
            "baseline": baseline,
            "arms": [eight_thread_arm, six_thread_arm],
            "exact_qps_result_parity": qps_correct,
            "exact_b08_ner_parity": ner_correct,
            "peak_working_set_bytes": peak_working_set_bytes()
        },
        "retention": {
            "source_text_persisted": false,
            "parsed_document_data_persisted": false,
            "query_text_persisted": false,
            "entity_text_persisted": false,
            "mentions_or_surfaces_persisted": false,
            "index_persisted": false,
            "receipt_has_only_metadata_counts_hashes_and_timings": true
        },
        "limitations": [
            "The chapter-prefix query set is a responsiveness workload, not a relevance evaluation.",
            "The two-model-worker versus one-model-worker comparison is outside this B09 test; arms reserve two CPU threads for retrieval by reducing NER intra-op threads.",
            "No GPU execution is available in the pinned ONNX Runtime build."
        ]
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "{}: baseline_p95_us={} 8t_ner_p95_us={} 6t_ner_p95_us={} qps_parity={} ner_parity={} peak_ws_gib={:.2}",
        receipt["status"].as_str().unwrap_or("UNKNOWN"),
        receipt["protocol"]["baseline"]["latency"]["p95_micros"].as_u64().unwrap_or_default(),
        receipt["protocol"]["arms"][0]["queries"]["latency"]["p95_micros"].as_u64().unwrap_or_default(),
        receipt["protocol"]["arms"][1]["queries"]["latency"]["p95_micros"].as_u64().unwrap_or_default(),
        qps_correct,
        ner_correct,
        receipt["protocol"]["peak_working_set_bytes"].as_u64().unwrap_or_default() as f64 / (1024.0 * 1024.0 * 1024.0)
    );
    Ok(())
}

#[derive(Serialize)]
struct ArmReceipt {
    ner_intra_op_threads: usize,
    model_load_micros: u64,
    ner_elapsed_micros: u64,
    ner_entity_count: usize,
    ner_fingerprint: String,
    ner_matches_b08: bool,
    completed_regions: usize,
    max_in_flight_source_bytes: usize,
    in_flight_source_byte_budget: usize,
    queue_capacity: usize,
    simultaneous_budget_violations: usize,
    queries: QueryRun,
}

struct CoexistenceInputs {
    model_root: PathBuf,
    source: Arc<String>,
    regions: Arc<[scheduler::WorkRegion]>,
    labels: Arc<[String]>,
    index: Arc<QpsIndex>,
    queries: Arc<[String]>,
    expected_signatures: Arc<[String]>,
}

fn run_coexistence_arm(ner_threads: usize, inputs: &CoexistenceInputs) -> Result<ArmReceipt> {
    let (mut pool, model_load_micros) = scheduler::ModelPool::start(
        1,
        ner_threads,
        inputs.model_root.clone(),
        Arc::clone(&inputs.source),
        Arc::clone(&inputs.regions),
        Arc::clone(&inputs.labels),
    )?;
    let stop = Arc::new(AtomicBool::new(false));
    let barrier = Arc::new(Barrier::new(query::QUERY_WORKERS + 1));
    let inference_stop = Arc::clone(&stop);
    let inference_barrier = Arc::clone(&barrier);
    let inference_regions = Arc::clone(&inputs.regions);
    let inference = thread::spawn(move || {
        inference_barrier.wait();
        let started = Instant::now();
        let output = pool.run_generation(&inference_regions);
        let elapsed_micros = elapsed_micros(started);
        inference_stop.store(true, Ordering::Release);
        output.map(|output| (elapsed_micros, output))
    });

    let mut query_handles = Vec::with_capacity(query::QUERY_WORKERS);
    for _ in 0..query::QUERY_WORKERS {
        let stop = Arc::clone(&stop);
        let barrier = Arc::clone(&barrier);
        let index = Arc::clone(&inputs.index);
        let queries = Arc::clone(&inputs.queries);
        let expected = Arc::clone(&inputs.expected_signatures);
        query_handles.push(thread::spawn(move || {
            query::query_until_stop(&index, &queries, &expected, stop, barrier)
        }));
    }

    let (ner_elapsed_micros, output) = inference
        .join()
        .map_err(|_| anyhow::anyhow!("NER inference thread panicked"))??;
    let mut workers = Vec::with_capacity(query_handles.len());
    for handle in query_handles {
        workers.push(
            handle
                .join()
                .map_err(|_| anyhow::anyhow!("retrieval worker panicked"))??,
        );
    }
    ensure!(
        output.metrics.completed_regions == inputs.regions.len(),
        "NER arm did not cover every source region"
    );
    ensure!(
        output.metrics.simultaneous_budget_violations == 0,
        "NER scheduler exceeded its source-byte budget"
    );
    let (ner_fingerprint, ner_entity_count, invalid_spans, invalid_labels, non_finite) =
        fingerprint_ner(
            &inputs.source,
            &inputs.regions,
            &output.mentions,
            &inputs.labels,
        );
    ensure!(
        invalid_spans == 0 && invalid_labels == 0 && non_finite == 0,
        "NER source validation failed"
    );
    let queries = query::summarize_workers(workers)?;
    Ok(ArmReceipt {
        ner_intra_op_threads: ner_threads,
        model_load_micros,
        ner_elapsed_micros,
        ner_entity_count,
        ner_matches_b08: ner_fingerprint == EXPECTED_B08_NER
            && ner_entity_count == B08_ENTITY_COUNT,
        ner_fingerprint,
        completed_regions: output.metrics.completed_regions,
        max_in_flight_source_bytes: output.metrics.max_in_flight_source_bytes,
        in_flight_source_byte_budget: scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET,
        queue_capacity: output.metrics.queue_capacity,
        simultaneous_budget_violations: output.metrics.simultaneous_budget_violations,
        queries,
    })
}

fn build_qps(source: &str, structure: &enoch_structure::Structure) -> Result<QpsIndex> {
    let fields = [FieldConfig::new("chapter", 1.0, 0.75, 0.0)];
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), QpsConfig::default())?;
    for chapter in &structure.chapters {
        let field_texts = [&source[chapter.body_start..chapter.end]];
        builder.insert(DocumentInput {
            external_id: (u64::from(chapter.book) << 32) | u64::from(chapter.number),
            fields: &field_texts,
        })?;
    }
    Ok(builder.build()?)
}

fn make_queries(source: &str, structure: &enoch_structure::Structure) -> Vec<String> {
    structure
        .chapters
        .iter()
        .map(|chapter| {
            source[chapter.body_start..chapter.end]
                .split_whitespace()
                .take(6)
                .collect::<Vec<_>>()
                .join(" ")
        })
        .collect()
}

fn build_work_regions(
    source: &str,
    structure: &enoch_structure::Structure,
) -> Result<Vec<scheduler::WorkRegion>> {
    let mut regions = Vec::with_capacity(structure.chapters.len() + 1);
    if structure.preamble_bytes > 0 {
        regions.push(work_region(source, 0, structure.preamble_bytes, 0, 0)?);
    }
    for chapter in &structure.chapters {
        regions.push(work_region(
            source,
            chapter.body_start,
            chapter.end,
            3,
            regions.len(),
        )?);
    }
    Ok(regions)
}

fn work_region(
    source: &str,
    start: usize,
    end: usize,
    tag: u8,
    ordinal: usize,
) -> Result<scheduler::WorkRegion> {
    let body = source.get(start..end).context("invalid NER source range")?;
    Ok(scheduler::WorkRegion {
        ordinal,
        start,
        end,
        region_tag: tag,
        word_base: model_word_count(&source[..start]),
        estimated_words: model_word_count(body),
    })
}

fn fingerprint_ner(
    source: &str,
    regions: &[scheduler::WorkRegion],
    mentions: &[RawMention],
    labels: &[String],
) -> (String, usize, usize, usize, usize) {
    let allowed: BTreeSet<&str> = labels.iter().map(String::as_str).collect();
    let mut invalid_spans = 0;
    let mut invalid_labels = 0;
    let mut non_finite = 0;
    let mut hasher = Blake3::new_derive_key("phoenix-forge/enoch-b08-ner-v1");
    for mention in mentions {
        if source.get(mention.char_start..mention.char_end) != Some(mention.text.as_str())
            || !regions
                .iter()
                .any(|region| mention.char_start >= region.start && mention.char_end <= region.end)
        {
            invalid_spans += 1;
        }
        if !allowed.contains(mention.field.as_str()) {
            invalid_labels += 1;
        }
        if !mention.score.is_finite() {
            non_finite += 1;
        }
        hasher.update(&(mention.char_start as u64).to_le_bytes());
        hasher.update(&(mention.char_end as u64).to_le_bytes());
        let region = regions
            .iter()
            .find(|item| mention.char_start >= item.start && mention.char_end <= item.end);
        hasher.update(&[region.map_or(u8::MAX, |item| item.region_tag)]);
        hasher.update(&(mention.field.len() as u64).to_le_bytes());
        hasher.update(mention.field.as_bytes());
        hasher.update(&mention.score.to_bits().to_le_bytes());
        hasher.update(&(mention.text.len() as u64).to_le_bytes());
        hasher.update(mention.text.as_bytes());
    }
    (
        hex(hasher.finalize().as_bytes()),
        mentions.len(),
        invalid_spans,
        invalid_labels,
        non_finite,
    )
}

fn elapsed_micros(started: Instant) -> u64 {
    started.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn write_receipt(path: &Path, value: &serde_json::Value) -> Result<()> {
    let parent = path.parent().context("receipt has no parent directory")?;
    fs::create_dir_all(parent)?;
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    serde_json::to_writer_pretty(&mut file, value)?;
    file.write_all(b"\n")?;
    file.flush()?;
    Ok(())
}

fn write_failure_receipt(path: &Path, message: &str) -> Result<()> {
    let value = serde_json::json!({
        "schema": "phoenix_forge_enoch_retrieval_coexistence_b09_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_RETRIEVAL_COEXISTENCE_B09",
        "status": "FAIL",
        "failure": message,
        "retention": { "source_text_persisted": false, "parsed_document_data_persisted": false, "index_persisted": false }
    });
    write_receipt(path, &value)
}

fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn hex(bytes: &[u8]) -> String {
    const TABLE: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for &byte in bytes {
        output.push(TABLE[(byte >> 4) as usize] as char);
        output.push(TABLE[(byte & 0x0f) as usize] as char);
    }
    output
}

#[cfg(windows)]
fn peak_working_set_bytes() -> Option<u64> {
    use std::ffi::c_void;
    #[repr(C)]
    struct ProcessMemoryCounters {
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
    }
    #[link(name = "kernel32")]
    extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
    }
    #[link(name = "psapi")]
    extern "system" {
        fn GetProcessMemoryInfo(
            process: *mut c_void,
            counters: *mut ProcessMemoryCounters,
            size: u32,
        ) -> i32;
    }
    let mut counters = ProcessMemoryCounters {
        cb: std::mem::size_of::<ProcessMemoryCounters>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
    };
    // SAFETY: This uses the current-process pseudo-handle and a correctly-sized initialized struct.
    let success = unsafe {
        GetProcessMemoryInfo(
            GetCurrentProcess(),
            &mut counters,
            std::mem::size_of::<ProcessMemoryCounters>() as u32,
        )
    };
    (success != 0).then_some(counters.peak_working_set_size as u64)
}

#[cfg(not(windows))]
fn peak_working_set_bytes() -> Option<u64> {
    None
}
