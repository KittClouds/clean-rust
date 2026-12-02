//! Enoch-only B04 partial qualification: Lane A and bounded Lane B overlap.
//! Receipts retain metadata and fingerprints only, never parsed document data.

use anyhow::{bail, ensure, Context, Result};
use memchr::memchr_iter;
use phoenix_chunker_native::{build_chunks, split_sentence_ranges, ChunkerConfig};
use phoenix_gliner25::chunk::model_word_count;
use phoenix_lexical_qps_ascii::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    sync::{Arc, Barrier},
    thread,
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;
#[path = "../enoch_b08_fingerprint.rs"]
mod fingerprint;
#[path = "../forge_c01_scheduler.rs"]
mod scheduler;

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const B08_RECEIPT_SHA256: &str = "63acac4499ccad29ff32d7b91255a70512b9c328680f8c59547fd537889c3dda";
const B08_ENTITY_COUNT: usize = 4_427;
const MEASURED_RUNS: usize = 3;
const NER_WORKERS: usize = 2;
const NER_THREADS_PER_WORKER: usize = 4;
const CHUNK_BYTES: usize = 500;
const CHUNK_OVERLAP_BYTES: usize = 100;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct Span {
    start: usize,
    end: usize,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum RegionKind {
    Preamble,
    BookHeader,
    ChapterHeader,
    ChapterBody,
}

impl RegionKind {
    fn tag(self) -> u8 {
        match self {
            Self::Preamble => 0,
            Self::BookHeader => 1,
            Self::ChapterHeader => 2,
            Self::ChapterBody => 3,
        }
    }

    fn has_content(self) -> bool {
        matches!(self, Self::Preamble | Self::ChapterBody)
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct Region {
    span: Span,
    kind: RegionKind,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct IndexedSpan {
    span: Span,
    region_index: usize,
}

struct Generation {
    structure: enoch_structure::Structure,
    lines: Vec<Span>,
    regions: Vec<Region>,
    sentences: Vec<IndexedSpan>,
    chunks: Vec<IndexedSpan>,
}

struct QueryReceipt {
    fingerprint_blake3: String,
    query_count: usize,
    queries_with_hits: usize,
}

struct LaneAOutput {
    generation: Generation,
    qps: QpsIndex,
    structural_micros: u64,
    qps_build_micros: u64,
}

#[derive(Serialize)]
struct TrialReceipt {
    phase: String,
    lane_a_start_nanos: u64,
    lane_a_end_nanos: u64,
    lane_a_elapsed_micros: u64,
    ner_start_nanos: u64,
    ner_end_nanos: u64,
    ner_elapsed_micros: u64,
    lane_overlap_nanos: u64,
    concurrent_generation_nanos: u64,
    structural_micros: u64,
    qps_build_micros: u64,
    books: usize,
    chapters: usize,
    physical_lines: usize,
    regions: usize,
    sentences: usize,
    chunks: usize,
    qps_documents: usize,
    qps_terms: usize,
    qps_posting_rows: usize,
    qps_positions: usize,
    qps_estimated_bytes: usize,
    qps_query_count: usize,
    qps_queries_with_hits: usize,
    entity_count: usize,
    invalid_entity_source_spans: usize,
    invalid_entity_region_spans: usize,
    invalid_entity_labels: usize,
    non_finite_entity_scores: usize,
    completed_ner_regions: usize,
    ner_queue_capacity: usize,
    max_in_flight_source_bytes: usize,
    in_flight_source_byte_budget: usize,
    simultaneous_budget_violations: usize,
    structural_fingerprint_blake3: String,
    qps_fingerprint_blake3: String,
    ner_fingerprint_blake3: String,
    generation_fingerprint_blake3: String,
    exact_b08_parity: bool,
    lanes_overlapped: bool,
}

#[derive(Serialize)]
struct Protocol {
    parser_preflight_micros: u64,
    model_pool_startup_micros: u64,
    peak_working_set_bytes: Option<u64>,
    warmup: TrialReceipt,
    measured_runs: Vec<TrialReceipt>,
    all_runs_exact_b08_parity: bool,
    all_runs_overlapped: bool,
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() != 5 {
        bail!("usage: bench-enoch-concurrent-lanes-b04 SOURCE MODEL_ROOT ORT_DLL B08_RECEIPT OUTPUT_JSON");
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
    let b08_sha256 = sha256(&b08_bytes);
    ensure!(
        b08_sha256 == B08_RECEIPT_SHA256,
        "frozen B08 receipt changed"
    );
    let b08: serde_json::Value = serde_json::from_slice(&b08_bytes)?;
    ensure!(b08["status"] == "PASS", "B08 baseline did not pass");
    let expected_structural = receipt_hash(&b08, "structural_fingerprint_blake3")?;
    let expected_qps = receipt_hash(&b08, "qps_fingerprint_blake3")?;
    let expected_ner = receipt_hash(&b08, "ner_fingerprint_blake3")?;
    let expected_generation = receipt_hash(&b08, "generation_fingerprint_blake3")?;

    // The source authority owns one immutable UTF-8 buffer for both lanes.
    let source_bytes = fs::read(source_path).context("read Complete Enoch once")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "source byte count changed"
    );
    let source_sha256 = sha256(&source_bytes);
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let source = Arc::new(String::from_utf8(source_bytes).context("source is not UTF-8")?);

    let parser_started = Instant::now();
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
    let parser_preflight_micros = elapsed_micros(parser_started);

    let source_structure = Arc::new(reference.clone());
    let regions = build_regions(&reference)?;
    let work_regions =
        Arc::<[scheduler::WorkRegion]>::from(build_ner_work_regions(&source, &regions)?);
    ensure!(work_regions.len() == 26, "NER region count changed");
    let queries = Arc::<[String]>::from(make_queries(&source, &reference));
    let labels = Arc::<[String]>::from(
        scheduler::C01_LABELS
            .iter()
            .map(|label| (*label).to_owned())
            .collect::<Vec<_>>(),
    );

    let (mut pool, model_pool_startup_micros) = scheduler::ModelPool::start(
        NER_WORKERS,
        NER_THREADS_PER_WORKER,
        model_root.clone(),
        Arc::clone(&source),
        Arc::clone(&work_regions),
        Arc::clone(&labels),
    )?;
    let warmup = run_concurrent_trial(
        "warmup",
        &mut pool,
        Arc::clone(&source),
        Arc::clone(&source_structure),
        Arc::clone(&work_regions),
        Arc::clone(&queries),
        &regions,
        &labels,
        &expected_structural,
        &expected_qps,
        &expected_ner,
        &expected_generation,
    )?;
    let mut measured_runs = Vec::with_capacity(MEASURED_RUNS);
    for index in 0..MEASURED_RUNS {
        measured_runs.push(run_concurrent_trial(
            &format!("measured_{index}"),
            &mut pool,
            Arc::clone(&source),
            Arc::clone(&source_structure),
            Arc::clone(&work_regions),
            Arc::clone(&queries),
            &regions,
            &labels,
            &expected_structural,
            &expected_qps,
            &expected_ner,
            &expected_generation,
        )?);
    }

    let all_runs_exact_b08_parity =
        warmup.exact_b08_parity && measured_runs.iter().all(|trial| trial.exact_b08_parity);
    let all_runs_overlapped =
        warmup.lanes_overlapped && measured_runs.iter().all(|trial| trial.lanes_overlapped);
    let status = if all_runs_exact_b08_parity && all_runs_overlapped {
        "PASS"
    } else {
        "FAIL"
    };
    let peak_working_set_bytes = peak_working_set_bytes();
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_concurrent_lanes_b04_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_CONCURRENT_LANES_B04",
        "status": status,
        "plan_mapping": {
            "flight": "B04 concurrent lanes",
            "coverage": "Lane A structural and QPS construction overlapped with bounded CPU Lane B NER; two resident models with 4 ORT threads each",
            "not_covered": ["GPU scheduling", "ALEX", "Lane C entity-aware frames", "multi-document scaling", "production qualification"]
        },
        "source": { "basename": "THE COMPLETE Enoch.txt", "bytes": SOURCE_BYTES, "sha256": source_sha256, "source_read_count": 1, "parsed_data_persisted": false },
        "model": { "revision": "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0", "provider": "CPU", "worker_count": NER_WORKERS, "threads_per_worker": NER_THREADS_PER_WORKER },
        "baseline": { "benchmark_id": "PHOENIX_FORGE_ENOCH_B08_TRANSIENT_MULTI_LANE_GENERATION", "receipt_sha256": b08_sha256, "expected_entity_count": B08_ENTITY_COUNT, "expected_generation_fingerprint_blake3": expected_generation },
        "protocol": Protocol {
            parser_preflight_micros,
            model_pool_startup_micros,
            peak_working_set_bytes,
            warmup,
            measured_runs,
            all_runs_exact_b08_parity,
            all_runs_overlapped,
        },
        "resource_policy": { "queue_capacity": NER_WORKERS * 2, "source_byte_budget": scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET, "oversized_region_policy": "one oversized job may run alone" },
        "retention": {
            "source_text_persisted": false,
            "parsed_document_data_persisted": false,
            "query_text_persisted": false,
            "entity_text_persisted": false,
            "mentions_or_surfaces_persisted": false,
            "index_persisted": false,
            "receipt_contains_only_metadata_counts_hashes_and_timings": true
        },
        "limitations": [
            "Only Complete Enoch was in scope; no Bible or story corpus was opened.",
            "The common parser preflight runs once before both dependent lanes; only downstream Lane A construction and Lane B inference are overlapped.",
            "The pinned ONNX Runtime build is CPU-only, so this is partial CPU B04 evidence, not full CPU/GPU qualification."
        ],
        "build": {
            "runner_sha256": hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src").join("bin").join("bench-enoch-concurrent-lanes-b04.rs"))?,
            "scheduler_sha256": hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src").join("forge_c01_scheduler.rs"))?,
            "fingerprint_sha256": hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src").join("enoch_b08_fingerprint.rs"))?,
            "executable_sha256": hash_file(&std::env::current_exe()?)?,
            "onnxruntime_sha256": hash_file(ort_path)?
        }
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "{}: runs={} overlap_us={} structural={} qps={} ner={} full_b08_parity={} peak_ws_gib={:.2}",
        status,
        MEASURED_RUNS,
        receipt["protocol"]["measured_runs"][0]["lane_overlap_nanos"].as_u64().unwrap_or_default() / 1_000,
        expected_structural,
        expected_qps,
        expected_ner,
        all_runs_exact_b08_parity,
        peak_working_set_bytes.unwrap_or_default() as f64 / (1024.0 * 1024.0 * 1024.0)
    );
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn run_concurrent_trial(
    phase: &str,
    pool: &mut scheduler::ModelPool,
    source: Arc<String>,
    structure: Arc<enoch_structure::Structure>,
    work_regions: Arc<[scheduler::WorkRegion]>,
    queries: Arc<[String]>,
    ner_regions: &[Region],
    labels: &[String],
    expected_structural: &str,
    expected_qps: &str,
    expected_ner: &str,
    expected_generation: &str,
) -> Result<TrialReceipt> {
    let epoch = Instant::now();
    let barrier = Arc::new(Barrier::new(2));
    let lane_barrier = Arc::clone(&barrier);
    let lane_epoch = epoch;
    let lane_source = Arc::clone(&source);
    let lane_structure = Arc::clone(&structure);
    let lane_queries = Arc::clone(&queries);
    let lane_a = thread::spawn(move || {
        lane_barrier.wait();
        let start_nanos = elapsed_nanos(lane_epoch);
        let started = Instant::now();
        let output = build_lane_a(&lane_source, &lane_structure);
        let end_nanos = elapsed_nanos(lane_epoch);
        (
            start_nanos,
            end_nanos,
            elapsed_micros(started),
            output,
            lane_queries,
        )
    });

    barrier.wait();
    let ner_start_nanos = elapsed_nanos(epoch);
    let ner_started = Instant::now();
    let ner_output = pool.run_generation(&work_regions)?;
    let ner_elapsed_micros = elapsed_micros(ner_started);
    let ner_end_nanos = elapsed_nanos(epoch);
    let (lane_a_start_nanos, lane_a_end_nanos, lane_a_elapsed_micros, lane_a_output, lane_queries) =
        lane_a
            .join()
            .map_err(|_| anyhow::anyhow!("Lane A thread panicked"))?;
    let lane_a_output = lane_a_output?;
    ensure!(
        ner_output.metrics.completed_regions == work_regions.len(),
        "NER scheduler missed Enoch source regions"
    );
    ensure!(
        ner_output.metrics.simultaneous_budget_violations == 0,
        "NER scheduler exceeded the simultaneous source-byte budget"
    );

    let structural_fingerprint =
        fingerprint::structural_fingerprint(&source, &lane_a_output.generation)?;
    let qps_receipt = fingerprint::qps_fingerprint(&lane_a_output.qps, &lane_queries)?;
    let (
        ner_fingerprint,
        entities_by_label,
        invalid_source,
        invalid_region,
        invalid_labels,
        non_finite,
    ) = fingerprint::ner_fingerprint(&source, ner_regions, &ner_output.mentions, labels);
    let generation_fingerprint = fingerprint::hash_generation_fingerprint(
        &structural_fingerprint,
        &qps_receipt.fingerprint_blake3,
        &ner_fingerprint,
    );
    let lane_overlap_nanos = overlap_nanos(
        lane_a_start_nanos,
        lane_a_end_nanos,
        ner_start_nanos,
        ner_end_nanos,
    );
    let concurrent_generation_nanos = lane_a_end_nanos
        .max(ner_end_nanos)
        .saturating_sub(lane_a_start_nanos.min(ner_start_nanos));
    let qps_stats = lane_a_output.qps.stats();
    let entity_count: usize = entities_by_label.values().sum();
    let exact_b08_parity = structural_fingerprint == expected_structural
        && qps_receipt.fingerprint_blake3 == expected_qps
        && ner_fingerprint == expected_ner
        && generation_fingerprint == expected_generation
        && entity_count == B08_ENTITY_COUNT
        && invalid_source == 0
        && invalid_region == 0
        && invalid_labels == 0
        && non_finite == 0;
    ensure!(
        exact_b08_parity,
        "concurrent generation differs from frozen B08 outputs"
    );
    ensure!(
        lane_overlap_nanos > 0,
        "Lane A and Lane B did not overlap in this trial"
    );

    Ok(TrialReceipt {
        phase: phase.to_owned(),
        lane_a_start_nanos,
        lane_a_end_nanos,
        lane_a_elapsed_micros,
        ner_start_nanos,
        ner_end_nanos,
        ner_elapsed_micros,
        lane_overlap_nanos,
        concurrent_generation_nanos,
        structural_micros: lane_a_output.structural_micros,
        qps_build_micros: lane_a_output.qps_build_micros,
        books: lane_a_output.generation.structure.books.len(),
        chapters: lane_a_output.generation.structure.chapters.len(),
        physical_lines: lane_a_output.generation.structure.physical_lines,
        regions: lane_a_output.generation.regions.len(),
        sentences: lane_a_output.generation.sentences.len(),
        chunks: lane_a_output.generation.chunks.len(),
        qps_documents: qps_stats.documents,
        qps_terms: qps_stats.terms,
        qps_posting_rows: qps_stats.posting_rows,
        qps_positions: qps_stats.positions,
        qps_estimated_bytes: qps_stats.estimated_bytes,
        qps_query_count: qps_receipt.query_count,
        qps_queries_with_hits: qps_receipt.queries_with_hits,
        entity_count,
        invalid_entity_source_spans: invalid_source,
        invalid_entity_region_spans: invalid_region,
        invalid_entity_labels: invalid_labels,
        non_finite_entity_scores: non_finite,
        completed_ner_regions: ner_output.metrics.completed_regions,
        ner_queue_capacity: ner_output.metrics.queue_capacity,
        max_in_flight_source_bytes: ner_output.metrics.max_in_flight_source_bytes,
        in_flight_source_byte_budget: scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET,
        simultaneous_budget_violations: ner_output.metrics.simultaneous_budget_violations,
        structural_fingerprint_blake3: structural_fingerprint,
        qps_fingerprint_blake3: qps_receipt.fingerprint_blake3,
        ner_fingerprint_blake3: ner_fingerprint,
        generation_fingerprint_blake3: generation_fingerprint,
        exact_b08_parity,
        lanes_overlapped: lane_overlap_nanos > 0,
    })
}

fn build_lane_a(source: &str, structure: &enoch_structure::Structure) -> Result<LaneAOutput> {
    let structural_started = Instant::now();
    let lines = line_ranges(source);
    let regions = build_regions(structure)?;
    let (sentences, chunks) = build_structural_items(source, &regions)?;
    let structural_micros = elapsed_micros(structural_started);
    let qps_started = Instant::now();
    let qps = build_qps(source, structure)?;
    let qps_build_micros = elapsed_micros(qps_started);
    Ok(LaneAOutput {
        generation: Generation {
            structure: structure.clone(),
            lines,
            regions,
            sentences,
            chunks,
        },
        qps,
        structural_micros,
        qps_build_micros,
    })
}

fn build_regions(structure: &enoch_structure::Structure) -> Result<Vec<Region>> {
    let mut regions = Vec::with_capacity(structure.chapters.len() * 2 + structure.books.len() + 1);
    if structure.preamble_bytes > 0 {
        regions.push(Region {
            span: Span {
                start: 0,
                end: structure.preamble_bytes,
            },
            kind: RegionKind::Preamble,
        });
    }
    for book in &structure.books {
        let first = structure
            .chapters
            .get(book.first_chapter)
            .context("missing first chapter")?;
        if book.start < first.heading_start {
            regions.push(Region {
                span: Span {
                    start: book.start,
                    end: first.heading_start,
                },
                kind: RegionKind::BookHeader,
            });
        }
        let end = book.first_chapter + book.chapter_count;
        for chapter in structure
            .chapters
            .get(book.first_chapter..end)
            .context("bad book chapter slice")?
        {
            regions.push(Region {
                span: Span {
                    start: chapter.heading_start,
                    end: chapter.body_start,
                },
                kind: RegionKind::ChapterHeader,
            });
            regions.push(Region {
                span: Span {
                    start: chapter.body_start,
                    end: chapter.end,
                },
                kind: RegionKind::ChapterBody,
            });
        }
    }
    Ok(regions)
}

fn build_structural_items(
    source: &str,
    regions: &[Region],
) -> Result<(Vec<IndexedSpan>, Vec<IndexedSpan>)> {
    let config = ChunkerConfig {
        chunk_size: CHUNK_BYTES,
        overlap: CHUNK_OVERLAP_BYTES,
    };
    let mut sentences = Vec::new();
    let mut chunks = Vec::new();
    for (region_index, region) in regions.iter().enumerate() {
        if !region.kind.has_content() {
            continue;
        }
        let body = source
            .get(region.span.start..region.span.end)
            .context("invalid content region")?;
        for (start, end) in split_sentence_ranges(body) {
            sentences.push(IndexedSpan {
                span: Span {
                    start: region.span.start + start,
                    end: region.span.start + end,
                },
                region_index,
            });
        }
        for chunk in build_chunks(body, &config) {
            chunks.push(IndexedSpan {
                span: Span {
                    start: region.span.start + chunk.start,
                    end: region.span.start + chunk.end,
                },
                region_index,
            });
        }
    }
    Ok((sentences, chunks))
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

fn build_ner_work_regions(source: &str, regions: &[Region]) -> Result<Vec<scheduler::WorkRegion>> {
    let mut output = Vec::with_capacity(regions.len());
    for region in regions.iter().filter(|region| region.kind.has_content()) {
        let body = source
            .get(region.span.start..region.span.end)
            .context("invalid NER region")?;
        output.push(scheduler::WorkRegion {
            ordinal: output.len(),
            start: region.span.start,
            end: region.span.end,
            region_tag: region.kind.tag(),
            word_base: model_word_count(&source[..region.span.start]),
            estimated_words: model_word_count(body),
        });
    }
    Ok(output)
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

fn line_ranges(source: &str) -> Vec<Span> {
    let mut lines = Vec::new();
    let mut start = 0;
    for newline in memchr_iter(b'\n', source.as_bytes()) {
        lines.push(Span {
            start,
            end: newline + 1,
        });
        start = newline + 1;
    }
    if start < source.len() {
        lines.push(Span {
            start,
            end: source.len(),
        });
    }
    lines
}

fn overlap_nanos(a_start: u64, a_end: u64, b_start: u64, b_end: u64) -> u64 {
    a_end.min(b_end).saturating_sub(a_start.max(b_start))
}

fn receipt_hash(receipt: &serde_json::Value, name: &str) -> Result<String> {
    receipt["protocol"]["warmup"][name]
        .as_str()
        .map(str::to_owned)
        .with_context(|| format!("B08 {name} missing"))
}

fn elapsed_micros(start: Instant) -> u64 {
    start.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn elapsed_nanos(start: Instant) -> u64 {
    start.elapsed().as_nanos().min(u64::MAX as u128) as u64
}

fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn hash_file(path: &Path) -> Result<String> {
    let bytes = fs::read(path)?;
    Ok(sha256(&bytes))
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
        "schema": "phoenix_forge_enoch_concurrent_lanes_b04_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_CONCURRENT_LANES_B04",
        "status": "FAIL",
        "failure": message,
        "source_text_persisted": false,
        "parsed_document_data_persisted": false,
        "index_persisted": false
    });
    write_receipt(path, &value)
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
    struct Counters {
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
        fn GetProcessMemoryInfo(process: *mut c_void, counters: *mut Counters, size: u32) -> i32;
    }
    let mut counters = Counters {
        cb: std::mem::size_of::<Counters>() as u32,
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
    // SAFETY: Uses the current-process pseudo-handle and a correctly sized initialized counter struct.
    let ok = unsafe {
        GetProcessMemoryInfo(
            GetCurrentProcess(),
            &mut counters,
            std::mem::size_of::<Counters>() as u32,
        )
    };
    (ok != 0).then_some(counters.peak_working_set_size as u64)
}

#[cfg(not(windows))]
fn peak_working_set_bytes() -> Option<u64> {
    None
}

#[cfg(test)]
mod tests {
    use super::overlap_nanos;

    #[test]
    fn overlap_uses_intersection_of_measured_intervals() {
        assert_eq!(overlap_nanos(10, 30, 20, 40), 10);
        assert_eq!(overlap_nanos(10, 20, 20, 40), 0);
        assert_eq!(overlap_nanos(30, 40, 10, 20), 0);
    }
}
