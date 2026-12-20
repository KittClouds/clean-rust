//! Enoch-only B05 convergence baseline: compile QPS and unlinked mention
//! evidence into an in-memory Phoenix graph view, validate it, and discard it.
//! No mention surface or parsed document payload is written to disk.

use anyhow::{bail, ensure, Context};
use compact_str_graph::CompactString as GraphCompactString;
use memchr::memchr_iter;
use phoenix_chunker_native::{build_chunks, split_sentence_ranges, ChunkerConfig};
use phoenix_gliner25::{chunk::model_word_count, features::RawMention};
use phoenix_graph_rebuild::{
    assert_graph_compile_invariants, compile_graph_snapshot, GraphChunk, GraphCompilerInput,
    GraphMention, GraphScopeKind,
};
use phoenix_lexical_qps_ascii::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    sync::Arc,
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
const NER_WORKERS: usize = 2;
const NER_THREADS_PER_WORKER: usize = 4;
const CHUNK_BYTES: usize = 500;
const CHUNK_OVERLAP_BYTES: usize = 100;
const MEASURED_RUNS: usize = 3;

type Result<T> = anyhow::Result<T>;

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

#[derive(Clone, Debug, Serialize)]
struct CompilerTrial {
    phase: String,
    elapsed_micros: u64,
    atoms: usize,
    evidence_anchors: usize,
    bundles: usize,
    facts: usize,
    roles: usize,
    projected_edges: usize,
    invariant_failures: usize,
    unlinked_mentions: usize,
    mentions_without_containing_chunk: usize,
    graph_fingerprint_blake3: String,
    exact_warmup_parity: bool,
    no_entity_or_relation_promotion: bool,
}

#[derive(Serialize)]
struct Protocol {
    parser_preflight_micros: u64,
    qps_build_micros: u64,
    model_pool_startup_micros: u64,
    ner_elapsed_micros: u64,
    graph_input_build_micros: u64,
    graph_warmup: CompilerTrial,
    measured_runs: Vec<CompilerTrial>,
    all_runs_exact_graph_parity: bool,
    exact_b08_ner_parity: bool,
    exact_b08_qps_parity: bool,
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() != 5 {
        bail!(
            "usage: bench-enoch-convergence-b05 SOURCE MODEL_ROOT ORT_DLL B08_RECEIPT OUTPUT_JSON"
        );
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

    // One immutable UTF-8 source buffer feeds every in-memory representation.
    let source_bytes = fs::read(source_path).context("read Complete Enoch once")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "source byte count changed"
    );
    let source_sha256 = sha256(&source_bytes);
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let source = Arc::new(String::from_utf8(source_bytes).context("source is not UTF-8")?);

    let parser_started = Instant::now();
    let structure = enoch_structure::parse_reference(&source)?;
    ensure!(
        structure == enoch_structure::parse_memchr(&source)?,
        "independent parsers disagree"
    );
    ensure!(
        structure.books.len() == 5 && structure.chapters.len() == 25,
        "structure counts changed"
    );
    enoch_structure::validate_structure(&source, &structure)?;
    let parser_preflight_micros = elapsed_micros(parser_started);
    let regions = build_regions(&structure)?;
    let generation = build_generation(&source, structure, regions)?;
    let qps_started = Instant::now();
    let qps = build_qps(&source, &generation.structure)?;
    let qps_build_micros = elapsed_micros(qps_started);
    let queries = make_queries(&source, &generation.structure);
    let qps_receipt = fingerprint::qps_fingerprint(&qps, &queries)?;
    ensure!(
        qps_receipt.fingerprint_blake3 == expected_qps,
        "QPS differs from frozen B08"
    );

    let ner_regions =
        Arc::<[scheduler::WorkRegion]>::from(build_ner_work_regions(&source, &generation.regions)?);
    ensure!(ner_regions.len() == 26, "NER region count changed");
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
        Arc::clone(&ner_regions),
        Arc::clone(&labels),
    )?;
    let ner_started = Instant::now();
    let ner_output = pool.run_generation(&ner_regions)?;
    let ner_elapsed_micros = elapsed_micros(ner_started);
    ensure!(
        ner_output.metrics.completed_regions == ner_regions.len(),
        "NER region coverage incomplete"
    );
    ensure!(
        ner_output.metrics.simultaneous_budget_violations == 0,
        "NER byte budget exceeded"
    );
    let (
        ner_fingerprint,
        entities_by_label,
        invalid_source,
        invalid_region,
        invalid_labels,
        non_finite,
    ) = fingerprint::ner_fingerprint(&source, &generation.regions, &ner_output.mentions, &labels);
    let entity_count: usize = entities_by_label.values().sum();
    ensure!(
        ner_fingerprint == expected_ner,
        "NER differs from frozen B08"
    );
    ensure!(
        entity_count == B08_ENTITY_COUNT,
        "entity count differs from frozen B08"
    );
    ensure!(
        invalid_source == 0 && invalid_region == 0 && invalid_labels == 0 && non_finite == 0,
        "invalid NER output"
    );
    let structural_fingerprint = fingerprint::structural_fingerprint(&source, &generation)?;
    ensure!(
        structural_fingerprint == expected_structural,
        "structural output differs from frozen B08"
    );
    let generation_fingerprint = fingerprint::hash_generation_fingerprint(
        &structural_fingerprint,
        &qps_receipt.fingerprint_blake3,
        &ner_fingerprint,
    );
    ensure!(
        generation_fingerprint == expected_generation,
        "full B08 generation fingerprint changed"
    );

    // Keep model outputs unlinked: they carry source evidence only and do not
    // create canonical entity IDs, semantic facts, or projected relations.
    let graph_input_started = Instant::now();
    let note_id = GraphCompactString::from("complete-enoch-local");
    let (graph_chunks, graph_mentions, mentions_without_containing_chunk) =
        make_graph_inputs(&note_id, &generation.chunks, ner_output.mentions)?;
    let graph_input_build_micros = elapsed_micros(graph_input_started);
    ensure!(
        graph_mentions.len() == entity_count,
        "graph input mention count changed"
    );
    let note_ids = [note_id.clone()];
    let expected_graph: Option<String> = None;
    let graph_warmup = run_compiler_trial(
        "warmup",
        &note_id,
        &note_ids,
        &graph_chunks,
        &graph_mentions,
        mentions_without_containing_chunk,
        &expected_graph,
    )?;
    let expected_graph = graph_warmup.graph_fingerprint_blake3.clone();
    let mut measured_runs = Vec::with_capacity(MEASURED_RUNS);
    for index in 0..MEASURED_RUNS {
        measured_runs.push(run_compiler_trial(
            &format!("measured_{index}"),
            &note_id,
            &note_ids,
            &graph_chunks,
            &graph_mentions,
            mentions_without_containing_chunk,
            &Some(expected_graph.clone()),
        )?);
    }
    let all_runs_exact_graph_parity = measured_runs.iter().all(|trial| trial.exact_warmup_parity)
        && graph_warmup.no_entity_or_relation_promotion
        && measured_runs
            .iter()
            .all(|trial| trial.no_entity_or_relation_promotion);
    ensure!(
        all_runs_exact_graph_parity,
        "graph compiler parity or authority boundary failed"
    );
    let warmup_atom_count = graph_warmup.atoms;
    let warmup_evidence_count = graph_warmup.evidence_anchors;

    // The graph view and query index are dropped without writing either one.
    let qps_stats = qps.stats();
    drop(graph_mentions);
    drop(graph_chunks);
    drop(qps);
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_convergence_b05_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_CONVERGENCE_B05",
        "status": "PASS",
        "plan_mapping": {
            "flight": "B05 convergence",
            "coverage": "Transient QPS identity plus Phoenix graph compiler evidence view from one Enoch source generation",
            "not_covered": ["semantic fact extraction", "canonical entity resolution", "persistent graph generation", "atomic publication", "ANN"]
        },
        "source": { "basename": "THE COMPLETE Enoch.txt", "bytes": SOURCE_BYTES, "sha256": source_sha256, "source_read_count": 1 },
        "baseline": { "benchmark_id": "PHOENIX_FORGE_ENOCH_B08_TRANSIENT_MULTI_LANE_GENERATION", "receipt_sha256": b08_sha256, "expected_entity_count": B08_ENTITY_COUNT, "expected_generation_fingerprint_blake3": expected_generation },
        "model": { "revision": "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0", "provider": "CPU", "worker_count": NER_WORKERS, "threads_per_worker": NER_THREADS_PER_WORKER },
        "source_generation": {
            "structural_fingerprint_blake3": structural_fingerprint,
            "qps_fingerprint_blake3": qps_receipt.fingerprint_blake3,
            "ner_fingerprint_blake3": ner_fingerprint,
            "generation_fingerprint_blake3": generation_fingerprint,
            "books": generation.structure.books.len(),
            "chapters": generation.structure.chapters.len(),
            "chunks": generation.chunks.len(),
            "entities_transient": entity_count,
            "qps_documents": qps_stats.documents,
            "qps_terms": qps_stats.terms,
            "qps_estimated_bytes": qps_stats.estimated_bytes,
            "qps_query_count": qps_receipt.query_count,
            "qps_queries_with_hits": qps_receipt.queries_with_hits
        },
        "ner_scheduler": {
            "completed_regions": ner_output.metrics.completed_regions,
            "queue_capacity": ner_output.metrics.queue_capacity,
            "max_in_flight_source_bytes": ner_output.metrics.max_in_flight_source_bytes,
            "source_byte_budget": scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET,
            "simultaneous_budget_violations": ner_output.metrics.simultaneous_budget_violations
        },
        "protocol": Protocol {
            parser_preflight_micros,
            qps_build_micros,
            model_pool_startup_micros,
            ner_elapsed_micros,
            graph_input_build_micros,
            graph_warmup,
            measured_runs,
            all_runs_exact_graph_parity,
            exact_b08_ner_parity: ner_fingerprint == expected_ner,
            exact_b08_qps_parity: qps_receipt.fingerprint_blake3 == expected_qps,
        },
        "authority_boundary": {
            "mentions_are_unlinked_evidence_only": true,
            "chunk_link_policy": "attach only when one structural chunk fully contains the mention span; otherwise preserve the span as unlinked evidence",
            "mentions_without_containing_chunk": mentions_without_containing_chunk,
            "canonical_entity_ids_assigned": false,
            "semantic_facts_emitted": false,
            "projected_relations_emitted": false,
            "graph_view_written": false
        },
        "retention": {
            "source_text_persisted": false,
            "parsed_document_data_persisted": false,
            "query_text_persisted": false,
            "entity_text_persisted": false,
            "mention_surfaces_persisted": false,
            "graph_view_persisted": false,
            "qps_index_persisted": false,
            "receipt_contains_only_metadata_counts_hashes_and_timings": true
        },
        "limitations": [
            "Only Complete Enoch was in scope; no Bible or manuscript/story corpus was opened.",
            "This establishes graph compiler convergence for structural nodes and unlinked mention evidence only, not semantic relations or promotion quality.",
            "The pinned ONNX Runtime is CPU-only; no GPU performance claim is made."
        ],
        "build": {
            "runner_sha256": hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src").join("bin").join("bench-enoch-convergence-b05.rs"))?,
            "scheduler_sha256": hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src").join("forge_c01_scheduler.rs"))?,
            "fingerprint_sha256": hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src").join("enoch_b08_fingerprint.rs"))?,
            "executable_sha256": hash_file(&std::env::current_exe()?)?,
            "onnxruntime_sha256": hash_file(ort_path)?
        }
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "PASS: graph_runs={} graph_ms_median={:.3} atoms={} evidence={} facts=0 relations=0 exact_b08=true peak_ws_gib=not_sampled",
        MEASURED_RUNS,
        median_micros(&receipt["protocol"]["measured_runs"])? as f64 / 1000.0,
        warmup_atom_count,
        warmup_evidence_count,
    );
    Ok(())
}

fn run_compiler_trial(
    phase: &str,
    note_id: &GraphCompactString,
    note_ids: &[GraphCompactString],
    chunks: &[GraphChunk],
    mentions: &[GraphMention],
    mentions_without_containing_chunk: usize,
    expected_fingerprint: &Option<String>,
) -> Result<CompilerTrial> {
    let started = Instant::now();
    let output = compile_graph_snapshot(GraphCompilerInput {
        scope_kind: GraphScopeKind::Note,
        scope_id: note_id,
        built_at: 0,
        note_ids,
        chunks,
        surface_hits: &[],
        mentions,
        mention_graph: None,
        lens_frames: &[],
        entity_anchors: &[],
        nodes: &[],
        relationships: &[],
        events: &[],
        temporal_edges: &[],
        causal_edges: &[],
        memory_state: &[],
        calendar_registry: None,
        document_sidecar: None,
        document_compiler: None,
        legacy_edges: &[],
        bundle_compression: None,
        bundle_commitment: None,
    });
    let elapsed_micros = elapsed_micros(started);
    assert_graph_compile_invariants(&output).map_err(|error| anyhow::anyhow!(error.to_string()))?;
    let no_entity_or_relation_promotion = output.facts.is_empty()
        && output.roles.is_empty()
        && output.projected_edges.is_empty()
        && output.bundles.is_empty()
        && output.atoms.iter().all(|atom| {
            !matches!(
                atom.kind,
                phoenix_graph_rebuild::GraphAtomKind::Entity
                    | phoenix_graph_rebuild::GraphAtomKind::Concept
            )
        });
    ensure!(
        no_entity_or_relation_promotion,
        "evidence-only graph emitted semantic promotion"
    );
    ensure!(
        output.receipts.counters.invariant_failures == 0,
        "graph compiler reported invariant failures"
    );
    let fingerprint = graph_fingerprint(&output);
    let exact_warmup_parity = expected_fingerprint
        .as_ref()
        .is_none_or(|expected| expected == &fingerprint);
    ensure!(
        exact_warmup_parity,
        "graph compiler output differs from warmup"
    );
    let trial = CompilerTrial {
        phase: phase.to_owned(),
        elapsed_micros,
        atoms: output.atoms.len(),
        evidence_anchors: output.evidence_anchors.len(),
        bundles: output.bundles.len(),
        facts: output.facts.len(),
        roles: output.roles.len(),
        projected_edges: output.projected_edges.len(),
        invariant_failures: output.receipts.counters.invariant_failures,
        unlinked_mentions: mentions.len(),
        mentions_without_containing_chunk,
        graph_fingerprint_blake3: fingerprint,
        exact_warmup_parity,
        no_entity_or_relation_promotion,
    };
    drop(output);
    Ok(trial)
}

fn graph_fingerprint(output: &phoenix_graph_rebuild::GraphCompilerOutput) -> String {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"phoenix-forge-enoch-b05-graph\0");
    hash_u64(&mut hasher, output.built_at);
    hash_text(&mut hasher, output.schema_version.as_str());
    hash_text(&mut hasher, output.scope_id.as_str());
    for atom in &output.atoms {
        hash_text(&mut hasher, &format!("{:?}", atom.kind));
        hash_text(&mut hasher, atom.id.as_str());
        hash_text(&mut hasher, atom.source_id.as_str());
        hash_text(&mut hasher, atom.label.as_str());
        hash_option(&mut hasher, atom.note_id.as_deref());
        hash_option(&mut hasher, atom.chunk_id.as_deref());
        for evidence_id in &atom.evidence_ids {
            hash_text(&mut hasher, evidence_id.as_str());
        }
    }
    for evidence in &output.evidence_anchors {
        hash_text(&mut hasher, &format!("{:?}", evidence.kind));
        hash_text(&mut hasher, evidence.id.as_str());
        hash_option(&mut hasher, evidence.note_id.as_deref());
        hash_option(&mut hasher, evidence.chunk_id.as_deref());
        hash_text(&mut hasher, evidence.source_id.as_str());
        if let Some(range) = evidence.source_range {
            hash_u64(&mut hasher, u64::from(range.start));
            hash_u64(&mut hasher, u64::from(range.end));
        }
        hash_u64(&mut hasher, u64::from(evidence.confidence.to_bits()));
    }
    for count in [
        output.bundles.len(),
        output.facts.len(),
        output.roles.len(),
        output.projected_edges.len(),
        output.receipts.counters.invariant_failures,
    ] {
        hash_u64(&mut hasher, count as u64);
    }
    let mut roots = output.receipts.roots.iter().collect::<Vec<_>>();
    roots.sort_by_key(|root| format!("{:?}", root.lane));
    for root in roots {
        hash_text(&mut hasher, &format!("{:?}", root.lane));
        for count in [
            root.atoms,
            root.evidence_anchors,
            root.bundles,
            root.facts,
            root.roles,
            root.projected_edges,
        ] {
            hash_u64(&mut hasher, count as u64);
        }
    }
    hex(hasher.finalize().as_bytes())
}

fn make_graph_inputs(
    note_id: &GraphCompactString,
    spans: &[IndexedSpan],
    mut raw_mentions: Vec<RawMention>,
) -> Result<(Vec<GraphChunk>, Vec<GraphMention>, usize)> {
    let graph_chunks = spans
        .iter()
        .enumerate()
        .map(|(ordinal, indexed)| {
            Ok(GraphChunk {
                id: format!("{}:chunk:{ordinal}", note_id).into(),
                note_id: note_id.clone(),
                start: u32::try_from(indexed.span.start)?,
                end: u32::try_from(indexed.span.end)?,
                ordinal: u32::try_from(ordinal)?,
                source: "enoch-structural-view".into(),
            })
        })
        .collect::<Result<Vec<_>>>()?;
    raw_mentions.sort_by(|a, b| {
        a.char_start
            .cmp(&b.char_start)
            .then_with(|| a.char_end.cmp(&b.char_end))
            .then_with(|| a.field.cmp(&b.field))
            .then_with(|| a.text.cmp(&b.text))
            .then_with(|| a.score.total_cmp(&b.score))
    });
    let mut missing_chunk = 0;
    let mut graph_mentions = Vec::with_capacity(raw_mentions.len());
    for (ordinal, raw) in raw_mentions.iter().enumerate() {
        let start = u32::try_from(raw.char_start)?;
        let end = u32::try_from(raw.char_end)?;
        let chunk_id = graph_chunks
            .iter()
            .find(|chunk| chunk.start <= start && end <= chunk.end)
            .map(|chunk| chunk.id.clone());
        missing_chunk += usize::from(chunk_id.is_none());
        graph_mentions.push(GraphMention {
            id: format!("enoch-mention:{ordinal}:{start}:{end}").into(),
            note_id: note_id.clone(),
            chunk_id,
            surface: GraphCompactString::default(),
            source_start: start,
            source_end: end,
            source: "gliner-unlinked-span".into(),
            confidence: raw.score,
            entity_id: None,
            status: "candidate".into(),
        });
    }
    Ok((graph_chunks, graph_mentions, missing_chunk))
}

fn build_generation(
    source: &str,
    structure: enoch_structure::Structure,
    regions: Vec<Region>,
) -> Result<Generation> {
    let lines = line_ranges(source);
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
    Ok(Generation {
        structure,
        lines,
        regions,
        sentences,
        chunks,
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

fn receipt_hash(receipt: &serde_json::Value, name: &str) -> Result<String> {
    receipt["protocol"]["warmup"][name]
        .as_str()
        .map(str::to_owned)
        .with_context(|| format!("B08 {name} missing"))
}

fn median_micros(runs: &serde_json::Value) -> Result<u64> {
    let values = runs
        .as_array()
        .context("measured_runs missing")?
        .iter()
        .map(|run| {
            run["elapsed_micros"]
                .as_u64()
                .context("elapsed_micros missing")
        })
        .collect::<Result<Vec<_>>>()?;
    let mut values = values;
    values.sort_unstable();
    values
        .get(values.len() / 2)
        .copied()
        .context("no measured runs")
}

fn hash_text(hasher: &mut blake3::Hasher, value: &str) {
    hash_u64(hasher, value.len() as u64);
    hasher.update(value.as_bytes());
}

fn hash_option(hasher: &mut blake3::Hasher, value: Option<&str>) {
    match value {
        Some(value) => {
            hasher.update(&[1]);
            hash_text(hasher, value);
        }
        None => {
            hasher.update(&[0]);
        }
    }
}

fn hash_u64(hasher: &mut blake3::Hasher, value: u64) {
    hasher.update(&value.to_le_bytes());
}

fn elapsed_micros(start: Instant) -> u64 {
    start.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn hash_file(path: &Path) -> Result<String> {
    Ok(sha256(&fs::read(path)?))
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
    write_receipt(
        path,
        &serde_json::json!({
            "schema": "phoenix_forge_enoch_convergence_b05_v01", "benchmark_id": "PHOENIX_FORGE_ENOCH_CONVERGENCE_B05",
            "status": "FAIL", "failure": message, "source_text_persisted": false,
            "parsed_document_data_persisted": false, "graph_view_persisted": false
        }),
    )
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
