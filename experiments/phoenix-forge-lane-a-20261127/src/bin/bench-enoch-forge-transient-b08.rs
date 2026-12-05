use anyhow::{bail, ensure, Context, Result};
use memchr::memchr_iter;
use phoenix_chunker_native::{build_chunks, split_sentence_ranges, ChunkerConfig};
use phoenix_gliner25::{
    chunk::model_word_count,
    features::{FeatureEngine, RawMention},
};
use phoenix_lexical_qps_ascii::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs::{self, File, OpenOptions},
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;
#[path = "../enoch_b08_fingerprint.rs"]
mod fingerprint;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const MODEL_REVISION: &str = "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0";
const GLINER_RS_REVISION: &str = "a639bad1ee744a7884deea2bd01512fddd886b8d";
const CHUNK_BYTES: usize = 500;
const CHUNK_OVERLAP_BYTES: usize = 100;
const NER_CHUNK_WORDS: usize = 384;
const NER_OVERLAP_WORDS: usize = 64;
const NER_THRESHOLD: f32 = 0.5;
const WARMUP_RUNS: usize = 1;
const MEASURED_RUNS: usize = 3;
const EXPECTED_BOOKS: usize = 5;
const EXPECTED_CHAPTERS: usize = 25;
const LABELS: &[&str] = &[
    "person",
    "place",
    "people group",
    "deity",
    "angel",
    "religious text",
    "event",
];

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
    qps: QpsIndex,
    mentions: Vec<RawMention>,
    timings: StageTimes,
    total_micros: u64,
}

#[derive(Clone, Copy, Default, Serialize, PartialEq, Eq)]
struct StageTimes {
    parse_micros: u64,
    structural_micros: u64,
    qps_build_micros: u64,
    ner_micros: u64,
}

#[derive(Clone, Serialize, PartialEq, Eq)]
struct PassSummary {
    total_micros: u64,
    stage_times: StageTimes,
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
    entities_by_label: BTreeMap<String, usize>,
    invalid_entity_source_spans: usize,
    invalid_entity_region_spans: usize,
    invalid_entity_labels: usize,
    non_finite_entity_scores: usize,
    structural_fingerprint_blake3: String,
    qps_fingerprint_blake3: String,
    ner_fingerprint_blake3: String,
    generation_fingerprint_blake3: String,
    all_checks_passed: bool,
}

struct QueryReceipt {
    fingerprint_blake3: String,
    query_count: usize,
    queries_with_hits: usize,
}

struct AssetHash {
    name: String,
    bytes: u64,
    sha256: String,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() != 5 {
        bail!(
            "usage: bench-enoch-forge-transient-b08 SOURCE MODEL_ROOT ORT_DLL OUTPUT_JSON THREADS"
        );
    }
    let source_path = &args[0];
    let model_root = &args[1];
    let ort_path = &args[2];
    let output_path = &args[3];
    let threads: usize = args[4]
        .to_str()
        .context("thread count is not UTF-8")?
        .parse()?;
    ensure!(
        threads == 8,
        "B08 is frozen at the best completed Enoch setting: 8 threads"
    );
    ensure!(source_path.is_file(), "selected Enoch source is missing");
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
        "ORT_DYLIB_PATH must equal the pinned ONNX Runtime DLL path"
    );

    // One owned immutable byte buffer is the shared source authority for every lane.
    let source_bytes = fs::read(source_path).context("read Complete Enoch once")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "source byte count changed"
    );
    let source_sha256 = hex(&Sha256::digest(&source_bytes));
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let source = std::str::from_utf8(&source_bytes).context("source is not UTF-8")?;
    let reference = enoch_structure::parse_reference(source)?;
    let independent = enoch_structure::parse_memchr(source)?;
    ensure!(
        reference == independent,
        "independent Enoch parsers disagree"
    );
    ensure!(
        reference.books.len() == EXPECTED_BOOKS,
        "book count changed"
    );
    ensure!(
        reference.chapters.len() == EXPECTED_CHAPTERS,
        "chapter count changed"
    );
    enoch_structure::validate_structure(source, &reference)?;
    let queries = make_queries(source, &reference);
    let model_assets = hash_model_assets(model_root)?;
    ensure!(!model_assets.is_empty(), "no pinned GLiNER assets found");
    let model_asset_manifest_sha256 = hash_asset_manifest(&model_assets);
    let ort_sha256 = hash_file(ort_path)?;
    let ort_bytes = fs::metadata(ort_path)?.len();
    let crate_source_sha256 = hash_file(
        &PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("phoenix-native")
            .join("crates")
            .join("phoenix-lexical-qps")
            .join("src")
            .join("lib.rs"),
    )?;
    let qps_fast_source_sha256 = hash_file(
        &PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("vendor")
            .join("phoenix-lexical-qps-ascii")
            .join("src")
            .join("lib.rs"),
    )?;
    let chunker_source_sha256 = hash_file(
        &PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("rust-native")
            .join("phoenix")
            .join("crates")
            .join("phoenix-chunker")
            .join("src")
            .join("lib.rs"),
    )?;
    let benchmark_source_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("bin")
        .join("bench-enoch-forge-transient-b08.rs");
    let parser_source_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("enoch_structure.rs");
    let fingerprint_source_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("enoch_b08_fingerprint.rs");
    let benchmark_source_sha256 = hash_file(&benchmark_source_path)?;
    let parser_source_sha256 = hash_file(&parser_source_path)?;
    let fingerprint_source_sha256 = hash_file(&fingerprint_source_path)?;
    let cargo_lock_sha256 =
        hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock"))?;

    gliner25_rs::init("phoenix-forge-enoch-b08");
    let model_load_started = Instant::now();
    let mut ner = FeatureEngine::new(model_root, threads).context("load pinned GLiNER model")?;
    let model_load_micros = elapsed_micros(model_load_started);
    let labels: Vec<String> = LABELS.iter().map(|label| (*label).to_owned()).collect();

    let warmup = run_generation(source, &reference, &mut ner, &labels)?;
    let warmup_summary = summarize_generation(source, warmup, &labels, &queries)?;
    let mut trials = Vec::with_capacity(MEASURED_RUNS);
    for _ in 0..MEASURED_RUNS {
        trials.push(summarize_generation(
            source,
            run_generation(source, &reference, &mut ner, &labels)?,
            &labels,
            &queries,
        )?);
    }
    let deterministic = trials.iter().all(|trial| {
        trial.generation_fingerprint_blake3 == warmup_summary.generation_fingerprint_blake3
            && trial.entity_count == warmup_summary.entity_count
            && trial.all_checks_passed
    });
    let all_checks_passed =
        warmup_summary.all_checks_passed && trials.iter().all(|trial| trial.all_checks_passed);
    let mut times: Vec<u64> = trials.iter().map(|trial| trial.total_micros).collect();
    times.sort_unstable();
    let median_micros = times[times.len() / 2];
    let executable = std::env::current_exe().context("locate release benchmark binary")?;
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_transient_b08_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B08_TRANSIENT_MULTI_LANE_GENERATION",
        "status": if deterministic && all_checks_passed { "PASS" } else { "FAIL" },
        "claim_scope": "single-source transient Lane A structure/chunks/QPS plus Lane B NER integration; no semantic-quality, throughput, GPU, scheduler, graph, ANN, persistence, or production-readiness claim",
        "source": {
            "basename": source_path.file_name().and_then(|name| name.to_str()),
            "bytes": source_bytes.len(),
            "sha256": source_sha256,
            "owned_source_buffers": 1,
            "source_read_count": 1,
            "source_text_persisted": false,
            "parsed_document_data_persisted": false,
            "entity_text_persisted": false,
            "index_persisted": false
        },
        "build": {
            "benchmark_source_sha256": benchmark_source_sha256,
            "parser_source_sha256": parser_source_sha256,
            "fingerprint_source_sha256": fingerprint_source_sha256,
            "cargo_lock_sha256": cargo_lock_sha256,
            "phoenix_qps_source_sha256": crate_source_sha256,
            "experiment_ascii_qps_source_sha256": qps_fast_source_sha256,
            "phoenix_chunker_source_sha256": chunker_source_sha256,
            "executable_basename": executable.file_name().and_then(|name| name.to_str()),
            "executable_bytes": fs::metadata(&executable)?.len(),
            "executable_sha256": hash_file(&executable)?
        },
        "model": {
            "revision": MODEL_REVISION,
            "gliner25_rs_revision": GLINER_RS_REVISION,
            "threads": threads,
            "precision": "fp32",
            "device": "cpu",
            "model_load_micros": model_load_micros,
            "asset_count": model_assets.len(),
            "asset_bytes": model_assets.iter().map(|asset| asset.bytes).sum::<u64>(),
            "asset_manifest_sha256": model_asset_manifest_sha256,
            "onnxruntime": { "bytes": ort_bytes, "sha256": ort_sha256 }
        },
        "pipeline": {
            "source_authority": "one immutable owned UTF-8 buffer borrowed by all stages",
            "lanes": ["A: explicit Enoch structure, sentences, chunks, QPS lexical index", "B: chapter-bounded GLiNER mentions"],
            "execution": "single-owner sequential; no scheduler/concurrency claim",
            "structural_chunk_bytes": CHUNK_BYTES,
            "structural_overlap_bytes": CHUNK_OVERLAP_BYTES,
            "ner_chunk_words": NER_CHUNK_WORDS,
            "ner_overlap_words": NER_OVERLAP_WORDS,
            "ner_threshold": NER_THRESHOLD,
            "ner_labels": LABELS,
            "qps_tokenizer": "isolated experiment-only ASCII fast path; prior full-index parity and paired speed result are recorded in B01",
            "qps_documents": warmup_summary.qps_documents,
            "qps_queries": warmup_summary.qps_query_count
        },
        "protocol": {
            "warmup_runs": WARMUP_RUNS,
            "measured_runs": trials.len(),
            "warmup": warmup_summary,
            "trials": trials,
            "median_total_micros": median_micros,
            "min_total_micros": times[0],
            "max_total_micros": times[times.len() - 1],
            "deterministic_output": deterministic,
            "all_correctness_checks_passed": all_checks_passed
        }
    });
    let parent = output_path.parent().context("receipt path has no parent")?;
    fs::create_dir_all(parent)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output_path)
        .context("refusing to overwrite an existing receipt")?;
    serde_json::to_writer_pretty(&mut output, &receipt)?;
    output.write_all(b"\n")?;
    output.flush()?;
    println!(
        "{}: source_read=1 books={} chapters={} regions={} chunks={} qps_docs={} entities={} median_s={:.3} deterministic={} valid={}",
        receipt["status"].as_str().unwrap_or("UNKNOWN"),
        warmup_summary.books,
        warmup_summary.chapters,
        warmup_summary.regions,
        warmup_summary.chunks,
        warmup_summary.qps_documents,
        warmup_summary.entity_count,
        median_micros as f64 / 1_000_000.0,
        deterministic,
        all_checks_passed
    );
    Ok(())
}

fn run_generation(
    source: &str,
    reference: &enoch_structure::Structure,
    ner: &mut FeatureEngine,
    labels: &[String],
) -> Result<Generation> {
    let total_started = Instant::now();
    let parse_started = Instant::now();
    let structure = enoch_structure::parse_memchr(source)?;
    enoch_structure::validate_structure(source, &structure)?;
    let parse_micros = elapsed_micros(parse_started);

    let structural_started = Instant::now();
    let lines = line_ranges(source);
    let regions = build_regions(reference)?;
    let (sentences, chunks) = build_structural_items(source, &regions)?;
    let structural_micros = elapsed_micros(structural_started);

    let qps_started = Instant::now();
    let qps = build_qps(source, &structure)?;
    let qps_build_micros = elapsed_micros(qps_started);

    let ner_started = Instant::now();
    let mentions = extract_mentions(source, &regions, ner, labels)?;
    let ner_micros = elapsed_micros(ner_started);
    let total_micros = elapsed_micros(total_started);

    ensure!(
        structure == *reference,
        "timed Enoch parse differs from frozen reference"
    );
    Ok(Generation {
        structure,
        lines,
        regions,
        sentences,
        chunks,
        qps,
        mentions,
        timings: StageTimes {
            parse_micros,
            structural_micros,
            qps_build_micros,
            ner_micros,
        },
        total_micros,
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
        let chapter_end = book.first_chapter + book.chapter_count;
        for chapter in structure
            .chapters
            .get(book.first_chapter..chapter_end)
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
            external_id: external_id(chapter.book, chapter.number),
            fields: &field_texts,
        })?;
    }
    Ok(builder.build()?)
}

fn extract_mentions(
    source: &str,
    regions: &[Region],
    engine: &mut FeatureEngine,
    labels: &[String],
) -> Result<Vec<RawMention>> {
    let mut mentions = Vec::new();
    for region in regions.iter().filter(|region| region.kind.has_content()) {
        let body = source
            .get(region.span.start..region.span.end)
            .context("invalid NER body")?;
        // Match B05's full-source prefix count exactly; the scan is tiny beside model inference.
        let word_base = model_word_count(&source[..region.span.start]);
        let mut found = engine.extract_entities_long(
            body,
            labels,
            NER_CHUNK_WORDS,
            NER_OVERLAP_WORDS,
            NER_THRESHOLD,
        )?;
        for mention in &mut found {
            mention.char_start += region.span.start;
            mention.char_end += region.span.start;
            mention.word_start += word_base;
            mention.word_end += word_base;
        }
        mentions.extend(found);
    }
    mentions.sort_by(|a, b| {
        a.char_start
            .cmp(&b.char_start)
            .then(a.char_end.cmp(&b.char_end))
            .then(a.field.cmp(&b.field))
    });
    Ok(mentions)
}

fn summarize_generation(
    source: &str,
    generation: Generation,
    labels: &[String],
    queries: &[String],
) -> Result<PassSummary> {
    let reference = enoch_structure::parse_reference(source)?;
    let qps_stats = generation.qps.stats();
    let qps_receipt = fingerprint::qps_fingerprint(&generation.qps, queries)?;
    let structural_fp = fingerprint::structural_fingerprint(source, &generation)?;
    let (ner_fp, entities_by_label, invalid_source, invalid_region, invalid_labels, non_finite) =
        fingerprint::ner_fingerprint(source, &generation.regions, &generation.mentions, labels);
    let generation_fp = fingerprint::hash_generation_fingerprint(
        &structural_fp,
        &qps_receipt.fingerprint_blake3,
        &ner_fp,
    );
    let lines_valid = contiguous_cover(&generation.lines, source.len())
        && generation
            .lines
            .iter()
            .all(|span| valid_span(source, *span));
    let regions_partition = contiguous_cover(
        &generation
            .regions
            .iter()
            .map(|region| region.span)
            .collect::<Vec<_>>(),
        source.len(),
    );
    let sentences_valid = generation.sentences.iter().all(|item| {
        valid_span(source, item.span)
            && generation
                .regions
                .get(item.region_index)
                .is_some_and(|region| region.kind.has_content() && contains(region.span, item.span))
    });
    let chunks_valid = generation.chunks.iter().all(|item| {
        valid_span(source, item.span)
            && generation
                .regions
                .get(item.region_index)
                .is_some_and(|region| region.kind.has_content() && contains(region.span, item.span))
    });
    let qps_stats_valid = qps_stats.documents == EXPECTED_CHAPTERS
        && qps_stats.terms == 4_992
        && qps_stats.posting_rows == 12_795
        && qps_stats.positions == 58_594
        && qps_stats.estimated_bytes == 846_232;
    let checks = generation.structure == reference
        && lines_valid
        && regions_partition
        && sentences_valid
        && chunks_valid
        && qps_stats_valid
        && qps_receipt.queries_with_hits == queries.len()
        && invalid_source == 0
        && invalid_region == 0
        && invalid_labels == 0
        && non_finite == 0;
    ensure!(
        checks,
        "integrated Forge generation failed one or more correctness checks"
    );
    Ok(PassSummary {
        total_micros: generation.total_micros,
        stage_times: generation.timings,
        books: generation.structure.books.len(),
        chapters: generation.structure.chapters.len(),
        physical_lines: generation.structure.physical_lines,
        regions: generation.regions.len(),
        sentences: generation.sentences.len(),
        chunks: generation.chunks.len(),
        qps_documents: qps_stats.documents,
        qps_terms: qps_stats.terms,
        qps_posting_rows: qps_stats.posting_rows,
        qps_positions: qps_stats.positions,
        qps_estimated_bytes: qps_stats.estimated_bytes,
        qps_query_count: qps_receipt.query_count,
        qps_queries_with_hits: qps_receipt.queries_with_hits,
        entity_count: generation.mentions.len(),
        entities_by_label,
        invalid_entity_source_spans: invalid_source,
        invalid_entity_region_spans: invalid_region,
        invalid_entity_labels: invalid_labels,
        non_finite_entity_scores: non_finite,
        structural_fingerprint_blake3: structural_fp,
        qps_fingerprint_blake3: qps_receipt.fingerprint_blake3,
        ner_fingerprint_blake3: ner_fp,
        generation_fingerprint_blake3: generation_fp,
        all_checks_passed: checks,
    })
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

fn external_id(book: u32, chapter: u32) -> u64 {
    (u64::from(book) << 32) | u64::from(chapter)
}

fn line_ranges(source: &str) -> Vec<Span> {
    let bytes = source.as_bytes();
    let mut lines = Vec::new();
    let mut start = 0;
    for newline in memchr_iter(b'\n', bytes) {
        lines.push(Span {
            start,
            end: newline + 1,
        });
        start = newline + 1;
    }
    if start < bytes.len() {
        lines.push(Span {
            start,
            end: bytes.len(),
        });
    }
    lines
}

fn valid_span(source: &str, span: Span) -> bool {
    span.start < span.end
        && span.end <= source.len()
        && source.is_char_boundary(span.start)
        && source.is_char_boundary(span.end)
}

fn contains(outer: Span, inner: Span) -> bool {
    inner.start >= outer.start && inner.end <= outer.end
}

fn contiguous_cover(spans: &[Span], expected_end: usize) -> bool {
    !spans.is_empty()
        && spans[0].start == 0
        && spans[spans.len() - 1].end == expected_end
        && spans.windows(2).all(|pair| pair[0].end == pair[1].start)
}

fn hash_model_assets(root: &Path) -> Result<Vec<AssetHash>> {
    let mut files: Vec<PathBuf> = fs::read_dir(root)?
        .map(|entry| entry.map(|entry| entry.path()))
        .collect::<std::io::Result<Vec<_>>>()?;
    files.retain(|path| {
        let name = path
            .file_name()
            .and_then(|name| name.to_str())
            .unwrap_or_default();
        path.is_file()
            && (name.ends_with(".json")
                || name.ends_with("_fp32.onnx")
                || name.ends_with("_fp32.onnx.data"))
    });
    files.sort();
    files
        .into_iter()
        .map(|path| {
            let name = path
                .file_name()
                .and_then(|name| name.to_str())
                .context("non-UTF8 model asset name")?
                .to_owned();
            Ok(AssetHash {
                name,
                bytes: fs::metadata(&path)?.len(),
                sha256: hash_file(&path)?,
            })
        })
        .collect()
}

fn hash_asset_manifest(assets: &[AssetHash]) -> String {
    let mut hash = Sha256::new();
    for asset in assets {
        hash.update(asset.name.as_bytes());
        hash.update([0]);
        hash.update(asset.bytes.to_le_bytes());
        hash.update(asset.sha256.as_bytes());
        hash.update([b'\n']);
    }
    hex(&hash.finalize())
}

fn hash_file(path: &Path) -> Result<String> {
    let mut reader = BufReader::new(File::open(path)?);
    let mut hash = Sha256::new();
    let mut buffer = [0_u8; 128 * 1024];
    loop {
        let read = reader.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        hash.update(&buffer[..read]);
    }
    Ok(hex(&hash.finalize()))
}

fn elapsed_micros(started: Instant) -> u64 {
    started.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for &byte in bytes {
        output.push(DIGITS[(byte >> 4) as usize] as char);
        output.push(DIGITS[(byte & 0x0f) as usize] as char);
    }
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn line_ranges_cover_utf8_and_newline_bytes() {
        let source = "One.\r\nCafé two.";
        let lines = line_ranges(source);
        assert_eq!(lines.len(), 2);
        assert!(contiguous_cover(&lines, source.len()));
        assert!(lines.iter().all(|span| valid_span(source, *span)));
    }

    #[test]
    fn regions_partition_and_body_views_exclude_headers() {
        let source =
            "Contents\nBook 1: First\nChapter 1\nBody one.\nBook 2: Second\nChapter 1\nBody two.";
        let structure = enoch_structure::parse_reference(source).unwrap();
        let regions = build_regions(&structure).unwrap();
        let spans: Vec<Span> = regions.iter().map(|region| region.span).collect();
        assert!(contiguous_cover(&spans, source.len()));
        let content: Vec<&str> = regions
            .iter()
            .filter(|region| region.kind.has_content())
            .map(|region| &source[region.span.start..region.span.end])
            .collect();
        assert_eq!(content, vec!["Contents\n", "Body one.\n", "Body two."]);
    }

    #[test]
    fn query_external_ids_bind_book_and_chapter() {
        assert_eq!(external_id(2, 7), (2_u64 << 32) | 7);
    }
}
