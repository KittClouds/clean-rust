//! Enoch-only transient integration probe for ALEX, GLiNER, Dynamic Chunking,
//! and the graph compiler. It emits metadata-only receipts and never persists
//! source text, mention surfaces, parsed products, or the graph generation.

use anyhow::{bail, ensure, Context, Result};
use compact_str_graph::CompactString as GraphCompactString;
use phoenix_alex::{api, SurfaceHit, SurfaceHitKind};
use phoenix_chunker_native::{
    build_lens_chunks, build_structural_substrate, ChunkerConfig, LensChunkHint, LensChunkHintKind,
    LensChunkHintSource, LensChunkInput, LensChunkerConfig, LensMention, LensMentionEdge,
    LensMentionEdgeKind, LensMentionGraph, LensMentionKind, LensSurfaceHit, LensSurfaceHitKind,
    LensVoteReason,
};
use phoenix_gliner25::chunk::model_word_count;
use phoenix_graph_rebuild::{
    assert_graph_compile_invariants, compile_graph_snapshot, GraphChunk, GraphCompilerInput,
    GraphMention, GraphScopeKind,
};
use phoenix_types::{EntityId, EntityKind, LexiconEntry, ScopeKey, TextRange};
use serde::Serialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    ffi::OsStr,
    fs::{self, File, OpenOptions},
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
    sync::Arc,
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;
#[path = "../forge_c01_scheduler.rs"]
mod scheduler;

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const B08_RECEIPT_SHA256: &str = "7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645";
const B08_NER_FINGERPRINT: &str =
    "e243fc22d87dcc5bd3be9b13e6556b5d938db4dd29bd9329379a267b1be91e1e";
const B08_MODEL_MANIFEST_SHA256: &str =
    "dc7cc1e05603f8a5066f000c14245ec0759abf640c3887e54ed4473098b3cb4c";
const EXPECTED_ORT_SHA256: &str =
    "5e58353170677b13f05d867f93648c8783b11ac9146f330651d281701180c186";
const MODEL_REVISION: &str = "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0";
const GLINER_REVISION: &str = "a639bad1ee744a7884deea2bd01512fddd886b8d";
const GRAPH_TRIALS: usize = 5;
const LEXICON_TRAIN_FRACTION_NUM: usize = 4;
const LEXICON_TRAIN_FRACTION_DEN: usize = 5;

fn invalid(message: impl std::fmt::Display) -> anyhow::Error {
    anyhow::anyhow!(message.to_string())
}

fn parse_pool_config(workers: &OsStr, threads_per_worker: &OsStr) -> Result<(usize, usize)> {
    let parse_positive = |name: &str, value: &OsStr| -> Result<usize> {
        let value = value
            .to_str()
            .with_context(|| format!("{name} is not valid UTF-8"))?;
        let parsed = value
            .parse::<usize>()
            .with_context(|| format!("{name} must be a positive integer"))?;
        ensure!(parsed > 0, "{name} must be positive");
        Ok(parsed)
    };
    let workers = parse_positive("workers", workers)?;
    let threads_per_worker = parse_positive("threads per worker", threads_per_worker)?;
    ensure!(
        workers.saturating_mul(threads_per_worker) <= 16,
        "worker/thread product exceeds the measured 16 logical processors"
    );
    Ok((workers, threads_per_worker))
}

#[derive(Clone, Copy, Debug)]
struct ContentRegion {
    start: usize,
    end: usize,
    kind: u8,
}

fn main() -> Result<()> {
    let args = std::env::args_os()
        .skip(1)
        .map(PathBuf::from)
        .collect::<Vec<_>>();
    if args.len() != 5 && args.len() != 7 {
        bail!(
            "usage: bench-enoch-integration-f04-f06 SOURCE MODEL_ROOT ORT_DLL B08_RECEIPT OUTPUT [WORKERS THREADS_PER_WORKER]"
        );
    }
    let (workers, threads_per_worker) = if args.len() == 7 {
        parse_pool_config(args[5].as_os_str(), args[6].as_os_str())?
    } else {
        (2, 4)
    };
    if let Err(error) = run(
        &args[0],
        &args[1],
        &args[2],
        &args[3],
        &args[4],
        workers,
        threads_per_worker,
    ) {
        let failure = json!({
            "schema":"phoenix_forge_enoch_integration_f04_f06_v01",
            "benchmark_id":"PHOENIX_FORGE_ENOCH_INTEGRATION_F04_F06",
            "status":"FAIL",
            "failure_class":"preflight_or_correctness",
            "failure_detail":error.to_string(),
            "failure_sha256":sha256(error.to_string().as_bytes()),
            "source_text_persisted":false,
            "parsed_document_data_persisted":false,
            "mention_surfaces_persisted":false,
            "graph_generation_persisted":false
        });
        let _ = write_receipt(&args[4], &failure);
        return Err(error);
    }
    Ok(())
}

fn run(
    source_path: &Path,
    model_root: &Path,
    ort_path: &Path,
    b08_path: &Path,
    output_path: &Path,
    workers: usize,
    threads_per_worker: usize,
) -> Result<()> {
    ensure!(workers > 0, "worker count must be positive");
    ensure!(
        threads_per_worker > 0,
        "threads per worker must be positive"
    );
    ensure!(
        workers.saturating_mul(threads_per_worker) <= 16,
        "worker/thread product exceeds the measured 16 logical processors"
    );
    ensure!(source_path.is_file(), "Complete Enoch source missing");
    ensure!(model_root.is_dir(), "pinned GLiNER model directory missing");
    ensure!(ort_path.is_file(), "pinned CPU ONNX Runtime missing");
    ensure!(b08_path.is_file(), "frozen B08 receipt missing");
    ensure!(
        !output_path.exists(),
        "refusing to overwrite an existing receipt"
    );
    ensure!(
        std::env::var_os("ORT_DYLIB_PATH")
            .map(PathBuf::from)
            .as_deref()
            == Some(ort_path),
        "ORT_DYLIB_PATH must equal the pinned CPU runtime DLL"
    );
    let ort_sha256 = hash_file(ort_path)?;
    ensure!(
        ort_sha256 == EXPECTED_ORT_SHA256,
        "pinned CPU runtime identity changed"
    );

    let total_started = Instant::now();
    let source_bytes = fs::read(source_path).context("read only THE COMPLETE Enoch.txt")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "Complete Enoch byte count changed"
    );
    let source_sha256 = sha256(&source_bytes);
    ensure!(
        source_sha256 == SOURCE_SHA256,
        "Complete Enoch source identity changed"
    );
    let source = Arc::new(String::from_utf8(source_bytes).context("source is not UTF-8")?);
    let parse_started = Instant::now();
    let structure = enoch_structure::parse_reference(&source)?;
    ensure!(
        structure == enoch_structure::parse_memchr(&source)?,
        "independent structural parsers disagree"
    );
    ensure!(
        structure.books.len() == 5 && structure.chapters.len() == 25,
        "frozen Enoch structure changed"
    );
    enoch_structure::validate_structure(&source, &structure)?;
    let content_regions = content_regions(&structure)?;
    ensure!(content_regions.len() == 26, "content region count changed");
    let parse_micros = elapsed(parse_started);

    let model_assets = hash_model_assets(model_root)?;
    let (asset_bytes, asset_manifest_sha256) = model_manifest(&model_assets);
    ensure!(
        model_assets.len() == 75
            && asset_bytes == 1_124_912_579
            && asset_manifest_sha256 == B08_MODEL_MANIFEST_SHA256,
        "pinned GLiNER asset manifest changed"
    );
    let b08_bytes = fs::read(b08_path)?;
    let b08_sha256 = sha256(&b08_bytes);
    ensure!(
        b08_sha256 == B08_RECEIPT_SHA256,
        "frozen B08 receipt identity changed"
    );
    let b08: Value = serde_json::from_slice(&b08_bytes)?;
    ensure!(b08["status"] == "PASS", "frozen B08 baseline did not pass");
    ensure!(
        b08["protocol"]["warmup"]["ner_fingerprint_blake3"] == B08_NER_FINGERPRINT,
        "B08 NER reference changed"
    );

    let work_regions =
        Arc::<[scheduler::WorkRegion]>::from(build_work_regions(&source, &content_regions));
    let labels = Arc::<[String]>::from(
        scheduler::C01_LABELS
            .iter()
            .map(|label| (*label).to_owned())
            .collect::<Vec<_>>(),
    );
    let (mut model_pool, model_pool_startup_micros) = scheduler::ModelPool::start(
        workers,
        threads_per_worker,
        model_root.to_path_buf(),
        Arc::clone(&source),
        Arc::clone(&work_regions),
        Arc::clone(&labels),
    )?;
    let ner_started = Instant::now();
    let ner_output = model_pool.run_generation(&work_regions)?;
    let ner_micros = elapsed(ner_started);
    ensure!(
        ner_output.metrics.completed_regions == work_regions.len(),
        "NER region coverage incomplete"
    );
    ensure!(
        ner_output.metrics.simultaneous_budget_violations == 0,
        "NER scheduler exceeded its byte budget"
    );
    let (ner_fingerprint, ner_counts, invalid_source, invalid_region, invalid_labels, non_finite) =
        ner_fingerprint(&source, &content_regions, &ner_output.mentions, &labels);
    ensure!(
        invalid_source == 0 && invalid_region == 0 && invalid_labels == 0 && non_finite == 0,
        "NER returned invalid spans, labels, or scores"
    );
    ensure!(
        ner_fingerprint == B08_NER_FINGERPRINT,
        "NER output does not exactly match frozen B08 reference"
    );

    let train_region_count =
        (content_regions.len() * LEXICON_TRAIN_FRACTION_NUM) / LEXICON_TRAIN_FRACTION_DEN;
    ensure!(
        train_region_count > 0 && train_region_count < content_regions.len(),
        "invalid deterministic lexicon split"
    );
    let heldout_start = content_regions[train_region_count].start;

    let alex_build_started = Instant::now();
    let lexicon_entries =
        seed_lexicon_entries(&ner_output.mentions, &content_regions, train_region_count);
    ensure!(
        !lexicon_entries.is_empty(),
        "training split produced no provisional lexical entries"
    );
    let lexicon = api::build_lexicon(&lexicon_entries)?;
    let alex_build_micros = elapsed(alex_build_started);

    let alex_scan_started = Instant::now();
    let scope = ScopeKey::default();
    let alex_batch = api::scan_surface_hits(&lexicon, &source, &scope);
    let alex_known = api::scan_text(&lexicon, &source, &scope);
    let alex_scan_micros = elapsed(alex_scan_started);
    let invalid_alex_ranges = alex_batch
        .hits
        .iter()
        .filter(|hit| {
            source.get(hit.source_range.start as usize..hit.source_range.end as usize)
                != Some(hit.surface.as_str())
        })
        .count();
    ensure!(
        invalid_alex_ranges == 0,
        "ALEX emitted an invalid source-backed span"
    );
    let heldout_known = alex_known
        .iter()
        .filter(|hit| {
            (hit.range.start as usize) >= heldout_start
                && content_regions[train_region_count..].iter().any(|region| {
                    hit.range.start as usize >= region.start && hit.range.end as usize <= region.end
                })
        })
        .collect::<Vec<_>>();
    let heldout_model = ner_output
        .mentions
        .iter()
        .filter(|mention| mention.char_start >= heldout_start)
        .collect::<Vec<_>>();
    let heldout_model_spans = heldout_model
        .iter()
        .map(|mention| (mention.char_start, mention.char_end))
        .collect::<BTreeSet<_>>();
    let heldout_alex_spans = heldout_known
        .iter()
        .map(|hit| (hit.range.start as usize, hit.range.end as usize))
        .collect::<BTreeSet<_>>();
    let exact_span_intersections = heldout_alex_spans
        .intersection(&heldout_model_spans)
        .count();
    let heldout_entity_hit_count = heldout_known.len();
    let heldout_surface_hit_count = alex_batch
        .hits
        .iter()
        .filter(|hit| {
            hit.kind == SurfaceHitKind::EntityAlias
                && (hit.source_range.start as usize) >= heldout_start
                && content_regions[train_region_count..].iter().any(|region| {
                    hit.source_range.start as usize >= region.start
                        && hit.source_range.end as usize <= region.end
                })
        })
        .count();

    let chunk_started = Instant::now();
    let substrate = build_structural_substrate(&source, &ChunkerConfig::default());
    let substrate_micros = elapsed(chunk_started);
    ensure!(
        !substrate.sentences.is_empty() && !substrate.base_chunks.is_empty(),
        "structural chunk substrate is empty"
    );
    let mut lens_mentions = Vec::with_capacity(ner_output.mentions.len());
    let mut cross_sentence_mentions = 0usize;
    for (index, raw) in ner_output.mentions.iter().enumerate() {
        ensure!(
            source.get(raw.char_start..raw.char_end) == Some(raw.text.as_str()),
            "invalid GLiNER byte coordinates"
        );
        let sentence_index = substrate
            .sentences
            .partition_point(|sentence| sentence.end <= raw.char_start);
        let sentence = substrate
            .sentences
            .get(sentence_index)
            .context("mention has no source sentence")?;
        ensure!(
            raw.char_start >= sentence.start,
            "mention begins before assigned sentence"
        );
        // Keep the full model span and assign its sentence index by the start
        // coordinate. A valid model span may cross sentence punctuation; the
        // chunker indexes it by byte-range overlap, so truncating or rejecting
        // that source-backed span would lose evidence.
        cross_sentence_mentions += usize::from(raw.char_end > sentence.end);
        lens_mentions.push(LensMention {
            mention_id: u64::try_from(index + 1)?,
            range: TextRange {
                start: u32::try_from(raw.char_start)?,
                end: u32::try_from(raw.char_end)?,
            },
            sentence_index: u32::try_from(sentence_index)?,
            surface: raw.text.clone(),
            normalized: raw.text.to_ascii_lowercase(),
            mention_kind: LensMentionKind::Named,
            vote_reasons: vec![LensVoteReason::ModelSpan, LensVoteReason::ModelLabel],
        });
    }
    let mut lens_surface_hits = Vec::with_capacity(alex_batch.hits.len());
    for hit in &alex_batch.hits {
        lens_surface_hits.push(to_lens_surface_hit(hit));
    }
    let (mention_graph, repeated_surface_edge_count) =
        build_surface_only_mention_graph(&lens_mentions);
    let ner_hints = build_dense_sentence_hints(&source, &substrate.sentences, &lens_mentions)?;
    let lens_input = LensChunkInput {
        text: &source,
        base_chunks: &substrate.base_chunks,
        mentions: &lens_mentions,
        ner_hints: &ner_hints,
        mention_graph: &mention_graph,
        surface_hits: &lens_surface_hits,
    };
    let lens_started = Instant::now();
    let lens_chunks = build_lens_chunks(&lens_input, &LensChunkerConfig::default());
    let lens_micros = elapsed(lens_started);
    let invalid_lens_chunks = lens_chunks
        .iter()
        .filter(|chunk| {
            chunk.start > chunk.end
                || source.get(chunk.start..chunk.end).is_none()
                || chunk.mention_ids.iter().any(|id| {
                    !lens_mentions
                        .iter()
                        .any(|mention| mention.mention_id == *id)
                })
                || chunk
                    .surface_hit_ids
                    .iter()
                    .any(|id| !lens_surface_hits.iter().any(|hit| hit.id == *id))
        })
        .count();
    ensure!(
        invalid_lens_chunks == 0,
        "Dynamic Chunking emitted invalid source spans or dangling IDs"
    );
    let lens_kind_counts =
        lens_chunks
            .iter()
            .fold(BTreeMap::<String, usize>::new(), |mut counts, chunk| {
                *counts.entry(format!("{:?}", chunk.lens)).or_default() += 1;
                counts
            });

    let graph_chunks = substrate
        .base_chunks
        .iter()
        .enumerate()
        .map(|(ordinal, chunk)| -> Result<GraphChunk> {
            Ok(GraphChunk {
                id: format!("complete-enoch:base:{ordinal}").into(),
                note_id: GraphCompactString::from("complete-enoch-local"),
                start: u32::try_from(chunk.start)?,
                end: u32::try_from(chunk.end)?,
                ordinal: u32::try_from(ordinal)?,
                source: GraphCompactString::from("phoenix-chunker-structural"),
            })
        })
        .collect::<Result<Vec<_>>>()?;
    let graph_mentions = ner_output
        .mentions
        .iter()
        .enumerate()
        .map(|(ordinal, mention)| -> Result<GraphMention> {
            let start = u32::try_from(mention.char_start)?;
            let end = u32::try_from(mention.char_end)?;
            let chunk_id = graph_chunks
                .iter()
                .find(|chunk| chunk.start <= start && end <= chunk.end)
                .map(|chunk| chunk.id.clone());
            Ok(GraphMention {
                id: format!("enoch-mention:{ordinal}:{start}:{end}").into(),
                note_id: GraphCompactString::from("complete-enoch-local"),
                chunk_id,
                surface: GraphCompactString::default(),
                source_start: start,
                source_end: end,
                source: format!("gliner-candidate:{}", mention.field).into(),
                confidence: mention.score,
                entity_id: None,
                status: GraphCompactString::from("unresolved_candidate"),
            })
        })
        .collect::<Result<Vec<_>>>()?;
    let graph_note_id = GraphCompactString::from("complete-enoch-local");
    let note_ids = [graph_note_id.clone()];
    let graph_started = Instant::now();
    let graph_warmup = run_graph_trial(
        &graph_note_id,
        &note_ids,
        &graph_chunks,
        &graph_mentions,
        &alex_batch.hits,
        &mention_graph,
        &lens_chunks,
    )?;
    let mut graph_trials = Vec::with_capacity(GRAPH_TRIALS);
    for index in 0..GRAPH_TRIALS {
        graph_trials.push(
            run_graph_trial(
                &graph_note_id,
                &note_ids,
                &graph_chunks,
                &graph_mentions,
                &alex_batch.hits,
                &mention_graph,
                &lens_chunks,
            )
            .with_context(|| format!("graph compile trial {index}"))?,
        );
    }
    let graph_stage_micros = elapsed(graph_started);
    let graph_exact_repeatability = graph_trials
        .iter()
        .all(|trial| trial.fingerprint == graph_warmup.fingerprint);
    ensure!(
        graph_exact_repeatability,
        "graph output changed across exact same-input repeats"
    );
    ensure!(
        graph_warmup.invariant_failures == 0,
        "graph compiler invariant failed"
    );
    ensure!(
        graph_warmup.facts == 0
            && graph_warmup.roles == 0
            && graph_warmup.semantic_projected_edges == 0,
        "evidence-only input unexpectedly promoted semantic relations"
    );

    let graph_median_micros = median(
        graph_trials
            .iter()
            .map(|trial| trial.elapsed_micros)
            .collect(),
    );
    let total_micros = elapsed(total_started);
    let graph_fingerprint = graph_warmup.fingerprint.clone();
    let graph_atoms = graph_warmup.atoms;
    let graph_evidence = graph_warmup.evidence_anchors;
    let graph_bundles = graph_warmup.bundles;
    let graph_facts = graph_warmup.facts;
    let graph_roles = graph_warmup.roles;
    let graph_edges = graph_warmup.projected_edges;
    let graph_invariants = graph_warmup.invariant_failures;
    let alex_entity_hits = alex_batch
        .hits
        .iter()
        .filter(|hit| hit.kind == SurfaceHitKind::EntityAlias)
        .count();
    let alex_cue_hits = alex_batch.hits.len().saturating_sub(alex_entity_hits);
    let all_span_count = ner_output.mentions.len();
    let invalid_mentions = ner_output
        .mentions
        .iter()
        .filter(|mention| {
            source.get(mention.char_start..mention.char_end) != Some(mention.text.as_str())
        })
        .count();
    ensure!(invalid_mentions == 0, "final source-coordinate gate failed");

    let runner_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("bin")
        .join("bench-enoch-integration-f04-f06.rs");
    let chunker_source = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../rust-native/phoenix/crates/phoenix-chunker/src/lens.rs");
    let alex_source = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../rust-native/phoenix/crates/phoenix-alex/src/lib.rs");
    let receipt = json!({
        "schema":"phoenix_forge_enoch_integration_f04_f06_v01",
        "benchmark_id":"PHOENIX_FORGE_ENOCH_INTEGRATION_F04_F06",
        "status":"PASS_INTEGRATED_EVIDENCE_ONLY",
        "claim_scope":"Complete Enoch only; ALEX lexical evidence and GLiNER candidates share source byte coordinates, feed Dynamic Chunking, and compile into an invariant-checked transient evidence graph; weak same-surface evidence projections are counted separately; no semantic quality or entity-resolution claim",
        "source":{"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":source_sha256,"read_count":1,"text_persisted":false,"parsed_data_persisted":false},
        "baseline":{"receipt_sha256":b08_sha256,"ner_fingerprint_blake3":B08_NER_FINGERPRINT,"ner_exact_to_frozen_b08":true},
        "model":{"revision":MODEL_REVISION,"gliner25_rs_revision":GLINER_REVISION,"provider":"CPUExecutionProvider","precision":"FP32","threads_per_worker":threads_per_worker,"workers":workers,"total_intra_threads":workers*threads_per_worker,"asset_count":model_assets.len(),"asset_bytes":asset_bytes,"asset_manifest_sha256":asset_manifest_sha256,"onnxruntime_sha256":ort_sha256},
        "protocol":{
            "parse_micros":parse_micros,
            "lexicon_split":{"policy":"first 80 percent of ordered content regions seed provisional surface entries; final 20 percent held out from lexicon construction","training_regions":train_region_count,"heldout_regions":content_regions.len()-train_region_count,"heldout_start_byte":heldout_start,"entry_count":lexicon_entries.len(),"identity_semantics":"surface-hash provisional IDs only; no canonical entity resolution"},
            "ner":{"model_pool_startup_micros":model_pool_startup_micros,"inference_micros":ner_micros,"regions":work_regions.len(),"completed_regions":ner_output.metrics.completed_regions,"mentions":all_span_count,"by_label":ner_counts,"fingerprint_blake3":ner_fingerprint,"exact_frozen_b08":true,"invalid_spans":invalid_mentions,"invalid_labels":invalid_labels,"non_finite_scores":non_finite},
            "alex":{"lexicon_build_micros":alex_build_micros,"full_source_scan_micros":alex_scan_micros,"entity_surface_hits":alex_entity_hits,"cue_surface_hits":alex_cue_hits,"invalid_source_ranges":invalid_alex_ranges,"heldout_entity_hits":heldout_entity_hit_count,"heldout_entity_surface_hits":heldout_surface_hit_count,"heldout_exact_span_intersections_with_gliner":exact_span_intersections,"heldout_gliner_unique_spans":heldout_model_spans.len(),"heldout_alex_unique_spans":heldout_alex_spans.len(),"overlap_is_component_agreement_not_gold_quality":true},
            "dynamic_chunking":{"structural_substrate_micros":substrate_micros,"base_chunks":substrate.base_chunks.len(),"sentences":substrate.sentences.len(),"input_mentions":lens_mentions.len(),"cross_sentence_model_mentions_assigned_by_start":cross_sentence_mentions,"model_dense_sentence_hints":ner_hints.len(),"unresolved_same_surface_edges":repeated_surface_edge_count,"surface_hits":lens_surface_hits.len(),"meaning_frames":lens_chunks.len(),"frames_by_lens":lens_kind_counts,"lens_micros":lens_micros,"invalid_frames_or_references":invalid_lens_chunks},
            "graph":{"warmup_micros":graph_warmup.elapsed_micros,"measured_trials":graph_trials,"median_compile_micros":graph_median_micros,"stage_total_micros":graph_stage_micros,"exact_repeatability":graph_exact_repeatability,"fingerprint_blake3":graph_fingerprint,"atoms":graph_atoms,"evidence_anchors":graph_evidence,"bundles":graph_bundles,"facts":graph_facts,"roles":graph_roles,"projected_edges":graph_edges,"weak_evidence_projections":graph_warmup.weak_evidence_projections,"semantic_projected_edges":graph_warmup.semantic_projected_edges,"invariant_failures":graph_invariants},
            "end_to_end_micros":total_micros,
            "scheduler":{"queue_capacity":ner_output.metrics.queue_capacity,"max_in_flight_source_bytes":ner_output.metrics.max_in_flight_source_bytes,"source_byte_budget":scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET,"simultaneous_budget_violations":ner_output.metrics.simultaneous_budget_violations,"oversized_jobs_admitted_alone":ner_output.metrics.oversized_jobs_admitted_alone}
        },
        "authority_boundary":{"ner_mentions":"unresolved candidate evidence","alex_ids":"provisional exact-surface seed identities","canonical_entity_ids_assigned":false,"semantic_facts_emitted":false,"roles_emitted":false,"semantic_relationships_emitted":false,"graph_written":false,"custody_or_production_accessed":false},
        "retention":{"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"lexicon_persisted":false,"temporary_indexes_persisted":false,"lens_frames_persisted":false,"graph_generation_persisted":false,"receipt_contains_only_metadata_counts_hashes_timings_and_boundaries":true},
        "build":{"runner_sha256":hash_file(&runner_path)?,"alex_source_sha256":hash_file(&alex_source)?,"chunker_lens_source_sha256":hash_file(&chunker_source)?,"cargo_lock_sha256":hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock"))?,"executable_sha256":hash_file(&std::env::current_exe()?)?},
        "limitations":[
            "The ALEX seed dictionary is induced from GLiNER outputs on the training split; held-out comparison is a cross-component consistency check, not independent labeling or semantic-quality scoring.",
            "ALEX surface IDs are provisional exact-string keys. No identity resolution, fact extraction, roles, or semantic relations are qualified.",
            "The graph compiler receives only source-backed mentions, ALEX hits, mention links, and Dynamic Chunking frames. It is deliberately blocked from turning co-occurrence into a relation.",
            "F01 CUDA is placed and faster in the matched ORT 1.30 arm, but output parity with the frozen CPU reference remains failed; F02 window batching remains unqualified.",
            "No parsed Enoch data or graph generation was retained. Only this metadata receipt was written."
        ]
    });

    drop(model_pool);
    drop(heldout_known);
    drop(heldout_model);
    drop(heldout_model_spans);
    drop(heldout_alex_spans);
    drop(ner_output);
    drop(alex_known);
    drop(lexicon_entries);
    drop(lexicon);
    drop(alex_batch);
    drop(substrate);
    drop(lens_mentions);
    drop(lens_surface_hits);
    drop(mention_graph);
    drop(ner_hints);
    drop(lens_chunks);
    drop(graph_chunks);
    drop(graph_mentions);
    drop(note_ids);
    drop(graph_trials);
    drop(graph_warmup);
    drop(graph_fingerprint);
    drop(work_regions);
    drop(labels);
    drop(content_regions);
    drop(structure);
    drop(source);
    write_receipt(output_path, &receipt)?;
    println!(
        "PASS_INTEGRATED_EVIDENCE_ONLY: ner={} alex={} frames={} graph={} facts=0 roles=0 exact_b08=true",
        all_span_count, alex_entity_hits, graph_atoms, graph_facts
    );
    Ok(())
}

fn content_regions(structure: &enoch_structure::Structure) -> Result<Vec<ContentRegion>> {
    let mut regions = Vec::with_capacity(structure.chapters.len() + 1);
    if structure.preamble_bytes > 0 {
        regions.push(ContentRegion {
            start: 0,
            end: structure.preamble_bytes,
            kind: 0,
        });
    }
    for book in &structure.books {
        let end = book.first_chapter + book.chapter_count;
        for chapter in structure
            .chapters
            .get(book.first_chapter..end)
            .context("invalid book chapter range")?
        {
            regions.push(ContentRegion {
                start: chapter.body_start,
                end: chapter.end,
                kind: 3,
            });
        }
    }
    Ok(regions)
}

fn build_work_regions(source: &str, regions: &[ContentRegion]) -> Vec<scheduler::WorkRegion> {
    regions
        .iter()
        .enumerate()
        .map(|(ordinal, region)| scheduler::WorkRegion {
            ordinal,
            start: region.start,
            end: region.end,
            region_tag: region.kind,
            word_base: model_word_count(&source[..region.start]),
            estimated_words: model_word_count(&source[region.start..region.end]),
        })
        .collect()
}

fn seed_lexicon_entries(
    mentions: &[phoenix_gliner25::features::RawMention],
    regions: &[ContentRegion],
    train_region_count: usize,
) -> Vec<LexiconEntry> {
    let mut unique = BTreeMap::<(String, String), LexiconEntry>::new();
    for mention in mentions {
        let region_index = regions.partition_point(|region| region.end <= mention.char_start);
        if region_index >= train_region_count {
            continue;
        }
        let region = &regions[region_index];
        if mention.char_start < region.start || mention.char_end > region.end {
            continue;
        }
        let normalized = phoenix_alex::normalize_raw(&mention.text);
        if normalized.chars().count() < 2 {
            continue;
        }
        let key = (mention.field.clone(), normalized.clone());
        unique.entry(key).or_insert_with(|| {
            let surface_hash = blake3::hash(normalized.as_bytes()).to_hex();
            let entity_id = EntityId(format!(
                "surface-seed:{}:{}",
                mention.field.replace(' ', "_"),
                &surface_hash[..20]
            ));
            LexiconEntry {
                entity_id,
                label: mention.text.clone(),
                aliases: Vec::new(),
                kind: Some(entity_kind(&mention.field)),
                gender: None,
                number: None,
                scope: ScopeKey::default(),
            }
        });
    }
    unique.into_values().collect()
}

fn entity_kind(label: &str) -> EntityKind {
    match label {
        "person" => EntityKind::Character,
        "place" => EntityKind::Location,
        "people group" => EntityKind::Organization,
        "event" => EntityKind::Event,
        "religious text" => EntityKind::Concept,
        _ => EntityKind::Other,
    }
}

fn to_lens_surface_hit(hit: &SurfaceHit) -> LensSurfaceHit {
    let kind = match hit.kind {
        SurfaceHitKind::EntityAlias => LensSurfaceHitKind::EntityAlias,
        SurfaceHitKind::RelationCue => LensSurfaceHitKind::RelationCue,
        SurfaceHitKind::TemporalCue => LensSurfaceHitKind::TemporalCue,
        SurfaceHitKind::CausalCue => LensSurfaceHitKind::CausalCue,
        SurfaceHitKind::EvidenceCue => LensSurfaceHitKind::EvidenceCue,
        SurfaceHitKind::StructureCue => LensSurfaceHitKind::StructureCue,
        SurfaceHitKind::GuardCue => LensSurfaceHitKind::GuardCue,
    };
    LensSurfaceHit {
        id: format!(
            "alex:{}:{}:{}",
            hit.pattern_id.0, hit.source_range.start, hit.source_range.end
        ),
        kind,
        range: hit.source_range,
        surface: hit.surface.to_string(),
        normalized: hit.normalized.to_string(),
    }
}

fn build_surface_only_mention_graph(mentions: &[LensMention]) -> (LensMentionGraph, usize) {
    let mut previous = BTreeMap::<String, u64>::new();
    let mut edges = Vec::new();
    for mention in mentions {
        if let Some(left) = previous.insert(mention.normalized.clone(), mention.mention_id) {
            edges.push(LensMentionEdge {
                left,
                right: mention.mention_id,
                kind: LensMentionEdgeKind::SameNormalizedSurface,
                weight: 1.0,
            });
        }
    }
    let count = edges.len();
    (LensMentionGraph { edges }, count)
}

fn build_dense_sentence_hints(
    source: &str,
    sentences: &[phoenix_chunker_native::SentenceSpan],
    mentions: &[LensMention],
) -> Result<Vec<LensChunkHint>> {
    let mut members = BTreeMap::<usize, Vec<&LensMention>>::new();
    for mention in mentions {
        members
            .entry(mention.sentence_index as usize)
            .or_default()
            .push(mention);
    }
    let mut hints = Vec::new();
    for (sentence_index, mentions) in members {
        if mentions.len() < 2 {
            continue;
        }
        let sentence = sentences
            .get(sentence_index)
            .context("dense hint sentence index missing")?;
        let text = source
            .get(sentence.start..sentence.end)
            .context("dense hint source range invalid")?;
        let mut mention_ids = Vec::with_capacity(mentions.len());
        let mut surfaces = Vec::with_capacity(mentions.len());
        for mention in mentions {
            mention_ids.push(mention.mention_id);
            surfaces.push(mention.surface.clone());
        }
        hints.push(LensChunkHint {
            id: format!("enoch-entity-dense:{sentence_index}"),
            kind: LensChunkHintKind::EntityDenseRegion,
            source: LensChunkHintSource::ModelDiscovery,
            range: TextRange {
                start: u32::try_from(sentence.start)?,
                end: u32::try_from(sentence.end)?,
            },
            sentence_start: u32::try_from(sentence_index)?,
            sentence_end: u32::try_from(sentence_index + 1)?,
            mention_ids,
            surfaces,
            score_millis: 0,
        });
        ensure!(!text.is_empty(), "empty dense sentence hint");
    }
    Ok(hints)
}

#[derive(Serialize)]
struct GraphTrial {
    elapsed_micros: u64,
    atoms: usize,
    evidence_anchors: usize,
    bundles: usize,
    facts: usize,
    roles: usize,
    projected_edges: usize,
    weak_evidence_projections: usize,
    semantic_projected_edges: usize,
    invariant_failures: usize,
    fingerprint: String,
}

fn run_graph_trial(
    note_id: &GraphCompactString,
    note_ids: &[GraphCompactString],
    chunks: &[GraphChunk],
    mentions: &[GraphMention],
    surface_hits: &[SurfaceHit],
    mention_graph: &LensMentionGraph,
    lens_frames: &[phoenix_chunker_native::LensChunk],
) -> Result<GraphTrial> {
    let started = Instant::now();
    let graph = compile_graph_snapshot(GraphCompilerInput {
        scope_kind: GraphScopeKind::Note,
        scope_id: note_id,
        built_at: 0,
        note_ids,
        chunks,
        surface_hits,
        mentions,
        mention_graph: Some(mention_graph),
        lens_frames,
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
    let elapsed_micros = elapsed(started);
    assert_graph_compile_invariants(&graph).map_err(|error| anyhow::anyhow!(error.to_string()))?;
    ensure!(
        graph.facts.is_empty() && graph.roles.is_empty(),
        "unresolved evidence was promoted to semantic facts or roles"
    );
    let weak_evidence_projections = graph
        .projected_edges
        .iter()
        .filter(|edge| {
            edge.projection_kind == "mentionGraph"
                && edge.source_fact_id.is_none()
                && edge.source_bundle_id.is_some()
        })
        .count();
    let semantic_projected_edges = graph
        .projected_edges
        .len()
        .saturating_sub(weak_evidence_projections);
    ensure!(
        semantic_projected_edges == 0,
        "evidence-only graph emitted a fact-backed or non-mention projection"
    );
    let invariant_failures = graph.receipts.invariant_failures.len();
    let fingerprint = blake3::hash(&serde_json::to_vec(&graph)?)
        .to_hex()
        .to_string();
    Ok(GraphTrial {
        elapsed_micros,
        atoms: graph.atoms.len(),
        evidence_anchors: graph.evidence_anchors.len(),
        bundles: graph.bundles.len(),
        facts: graph.facts.len(),
        roles: graph.roles.len(),
        projected_edges: graph.projected_edges.len(),
        weak_evidence_projections,
        semantic_projected_edges,
        invariant_failures,
        fingerprint,
    })
}

fn ner_fingerprint(
    source: &str,
    regions: &[ContentRegion],
    mentions: &[phoenix_gliner25::features::RawMention],
    labels: &[String],
) -> (String, BTreeMap<String, usize>, usize, usize, usize, usize) {
    let allowed = labels.iter().map(String::as_str).collect::<BTreeSet<_>>();
    let mut counts = BTreeMap::new();
    let (mut invalid_source, mut invalid_region, mut invalid_labels, mut non_finite) = (0, 0, 0, 0);
    let mut hasher = blake3::Hasher::new_derive_key("phoenix-forge/enoch-b08-ner-v1");
    for mention in mentions {
        if source.get(mention.char_start..mention.char_end) != Some(mention.text.as_str()) {
            invalid_source += 1;
        }
        let region = regions
            .iter()
            .find(|region| mention.char_start >= region.start && mention.char_end <= region.end);
        if region.is_none() {
            invalid_region += 1;
        }
        if !allowed.contains(mention.field.as_str()) {
            invalid_labels += 1;
        }
        if !mention.score.is_finite() {
            non_finite += 1;
        }
        *counts.entry(mention.field.clone()).or_insert(0) += 1;
        hasher.update(&(mention.char_start as u64).to_le_bytes());
        hasher.update(&(mention.char_end as u64).to_le_bytes());
        hasher.update(&[region.map_or(u8::MAX, |region| region.kind)]);
        hasher.update(&(mention.field.len() as u64).to_le_bytes());
        hasher.update(mention.field.as_bytes());
        hasher.update(&mention.score.to_bits().to_le_bytes());
        hasher.update(&(mention.text.len() as u64).to_le_bytes());
        hasher.update(mention.text.as_bytes());
    }
    (
        hasher.finalize().to_hex().to_string(),
        counts,
        invalid_source,
        invalid_region,
        invalid_labels,
        non_finite,
    )
}

fn model_manifest(assets: &[(String, u64, String)]) -> (u64, String) {
    let mut bytes = 0u64;
    let mut hasher = Sha256::new();
    for (name, size, digest) in assets {
        bytes = bytes.saturating_add(*size);
        hasher.update(name.as_bytes());
        hasher.update([0]);
        hasher.update(size.to_le_bytes());
        hasher.update(digest.as_bytes());
        hasher.update([b'\n']);
    }
    (bytes, hex(&hasher.finalize()))
}

fn hash_model_assets(root: &Path) -> Result<Vec<(String, u64, String)>> {
    let mut files = fs::read_dir(root)?
        .filter_map(|entry| entry.ok().map(|entry| entry.path()))
        .filter(|path| {
            if !path.is_file() {
                return false;
            }
            let name = path
                .file_name()
                .and_then(|name| name.to_str())
                .unwrap_or_default();
            name.ends_with(".json")
                || name.ends_with("_fp32.onnx")
                || name.ends_with("_fp32.onnx.data")
        })
        .collect::<Vec<_>>();
    files.sort();
    files
        .into_iter()
        .map(|path| {
            let name = path
                .file_name()
                .and_then(|name| name.to_str())
                .context("model filename is not UTF-8")?
                .to_owned();
            let size = fs::metadata(&path)?.len();
            Ok((name, size, hash_file(&path)?))
        })
        .collect()
}

fn hash_file(path: &Path) -> Result<String> {
    let mut reader = BufReader::new(File::open(path)?);
    let mut hasher = Sha256::new();
    let mut buffer = [0u8; 128 * 1024];
    loop {
        let read = reader.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        hasher.update(&buffer[..read]);
    }
    Ok(hex(&hasher.finalize()))
}

fn write_receipt(path: &Path, value: &Value) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    serde_json::to_writer_pretty(&mut file, value)?;
    file.write_all(b"\n")?;
    file.flush()?;
    Ok(())
}

fn median(mut values: Vec<u64>) -> u64 {
    values.sort_unstable();
    values[values.len() / 2]
}

fn elapsed(started: Instant) -> u64 {
    started.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn hex(bytes: &[u8]) -> String {
    const TABLE: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(TABLE[(byte >> 4) as usize] as char);
        output.push(TABLE[(byte & 0x0f) as usize] as char);
    }
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pool_config_accepts_paired_eight_thread_shapes() {
        assert_eq!(
            parse_pool_config(OsStr::new("2"), OsStr::new("4")).unwrap(),
            (2, 4)
        );
        assert_eq!(
            parse_pool_config(OsStr::new("4"), OsStr::new("2")).unwrap(),
            (4, 2)
        );
    }

    #[test]
    fn pool_config_rejects_zero_and_overcommit() {
        assert!(parse_pool_config(OsStr::new("0"), OsStr::new("4")).is_err());
        assert!(parse_pool_config(OsStr::new("4"), OsStr::new("5")).is_err());
    }

    #[test]
    fn surface_seed_ids_are_deterministic_and_not_canonical() {
        let mentions = vec![phoenix_gliner25::features::RawMention {
            char_start: 0,
            char_end: 5,
            word_start: 0,
            word_end: 1,
            field: "person".to_owned(),
            text: "Enoch".to_owned(),
            logit: 0.9,
            score: 0.9,
            query_id: 0,
        }];
        let regions = [ContentRegion {
            start: 0,
            end: 10,
            kind: 3,
        }];
        let first = seed_lexicon_entries(&mentions, &regions, 1);
        let second = seed_lexicon_entries(&mentions, &regions, 1);
        assert_eq!(first, second);
        assert!(first[0].entity_id.0.starts_with("surface-seed:person:"));
    }

    #[test]
    fn same_surface_edges_remain_explicitly_non_resolving() {
        let make = |mention_id, start| LensMention {
            mention_id,
            range: TextRange {
                start,
                end: start + 5,
            },
            sentence_index: 0,
            surface: "Enoch".to_owned(),
            normalized: "enoch".to_owned(),
            mention_kind: LensMentionKind::Named,
            vote_reasons: vec![LensVoteReason::ModelSpan],
        };
        let (graph, edge_count) = build_surface_only_mention_graph(&[make(1, 0), make(2, 10)]);
        assert_eq!(edge_count, 1);
        assert_eq!(
            graph.edges[0].kind,
            LensMentionEdgeKind::SameNormalizedSurface
        );
    }
}
