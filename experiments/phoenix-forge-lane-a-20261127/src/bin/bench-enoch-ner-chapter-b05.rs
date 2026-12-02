use anyhow::{bail, ensure, Context, Result};
use phoenix_gliner25::{
    chunk::{chapter_windows, model_word_count},
    features::{FeatureEngine, RawMention},
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, OpenOptions},
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const MODEL_REVISION: &str = "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0";
const GLINER_RS_REVISION: &str = "a639bad1ee744a7884deea2bd01512fddd886b8d";
const CHUNK_WORDS: usize = 384;
const OVERLAP_WORDS: usize = 64;
const THRESHOLD: f32 = 0.5;
const WARMUP_RUNS: usize = 1;
const MEASURED_RUNS: usize = 3;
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
    ChapterBody,
}

impl RegionKind {
    fn tag(self) -> u8 {
        match self {
            Self::Preamble => 0,
            Self::ChapterBody => 1,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct BodyRegion {
    span: Span,
    kind: RegionKind,
    word_base: usize,
    word_count: usize,
}

struct AssetHash {
    name: String,
    bytes: u64,
    sha256: String,
}

#[derive(Serialize)]
struct PassSummary {
    inference_micros: u64,
    entity_count: usize,
    invalid_source_spans: usize,
    invalid_region_spans: usize,
    invalid_labels: usize,
    non_finite_scores: usize,
    output_fingerprint_blake3: String,
    counts_by_label: BTreeMap<String, usize>,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() != 5 {
        bail!("usage: bench-enoch-ner-chapter-b05 SOURCE MODEL_ROOT ORT_DLL OUTPUT_JSON THREADS");
    }
    let source_path = &args[0];
    let model_root = &args[1];
    let ort_path = &args[2];
    let output_path = &args[3];
    let threads: usize = args[4]
        .to_str()
        .context("thread count argument is not UTF-8")?
        .parse()
        .context("parse thread count")?;
    ensure!(
        threads > 0 && threads <= 64,
        "thread count must be in 1..=64"
    );
    ensure!(source_path.is_file(), "selected Enoch source is missing");
    ensure!(model_root.is_dir(), "GLiNER model directory is missing");
    ensure!(ort_path.is_file(), "ONNX Runtime DLL is missing");
    ensure!(
        std::env::var_os("ORT_DYLIB_PATH")
            .map(PathBuf::from)
            .as_ref()
            == Some(ort_path),
        "ORT_DYLIB_PATH must point to the qualified ONNX Runtime DLL"
    );

    let source_bytes = fs::read(source_path).context("read selected Enoch source")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "source byte count changed"
    );
    let source_sha256 = hex(&Sha256::digest(&source_bytes));
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let text = std::str::from_utf8(&source_bytes).context("source is not valid UTF-8")?;
    let structure = enoch_structure::parse_reference(text)?;
    let independent = enoch_structure::parse_memchr(text)?;
    ensure!(
        structure == independent,
        "independent Enoch parsers disagree"
    );
    ensure!(structure.books.len() == 5, "expected five Enoch books");
    ensure!(structure.chapters.len() == 25, "expected 25 Enoch chapters");
    enoch_structure::validate_structure(text, &structure)?;

    let regions = body_regions(text, &structure)?;
    ensure!(!regions.is_empty(), "no Enoch body regions were found");
    let source_words = model_word_count(text);
    let content_words: usize = regions.iter().map(|region| region.word_count).sum();
    ensure!(
        content_words <= source_words,
        "body word count exceeds source count"
    );
    let excluded_header_words = source_words - content_words;

    let mut window_count = 0usize;
    let mut covered_words = 0usize;
    for region in &regions {
        let region_text = &text[region.span.start..region.span.end];
        let word_count = model_word_count(region_text);
        let windows = chapter_windows(region_text, CHUNK_WORDS, OVERLAP_WORDS);
        ensure!(
            !windows.is_empty(),
            "nonempty body region produced no windows"
        );
        let mut coverage = vec![0_u8; word_count];
        for window in &windows {
            ensure!(
                (window.word_start as usize) < (window.word_end as usize)
                    && window.word_end as usize <= word_count,
                "window word range is outside its Enoch body region"
            );
            ensure!(
                region_text.is_char_boundary(window.byte_start)
                    && region_text.is_char_boundary(window.byte_end),
                "window byte range is not UTF-8 aligned"
            );
            ensure!(
                window.byte_start < window.byte_end
                    && region.span.start + window.byte_end <= region.span.end,
                "window byte range escapes its Enoch body region"
            );
            for count in &mut coverage[window.word_start as usize..window.word_end as usize] {
                *count = count.saturating_add(1);
            }
        }
        covered_words += coverage.iter().filter(|&&count| count > 0).count();
        ensure!(
            coverage.iter().all(|&count| count > 0),
            "an Enoch body region contains uncovered model words"
        );
        window_count += windows.len();
    }
    ensure!(
        covered_words == content_words,
        "body-word coverage count mismatch"
    );

    // Hash only allowlisted model asset metadata. Never copy model or source data.
    let model_assets = hash_model_assets(model_root)?;
    ensure!(
        !model_assets.is_empty(),
        "no sealed GLiNER assets were found"
    );
    let model_manifest_sha256 = hash_asset_manifest(&model_assets);
    let ort_bytes = fs::metadata(ort_path)?.len();
    let ort_sha256 = hash_file(ort_path)?;
    let benchmark_source_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("bin")
        .join("bench-enoch-ner-chapter-b05.rs");
    let parser_source_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("enoch_structure.rs");
    let benchmark_source_sha256 = hash_file(&benchmark_source_path)?;
    let parser_source_sha256 = hash_file(&parser_source_path)?;
    let cargo_lock_sha256 =
        hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock"))?;

    gliner25_rs::init("phoenix-forge-enoch-b05");
    let load_started = Instant::now();
    let mut engine =
        FeatureEngine::new(model_root, threads).context("load pinned GLiNER engine")?;
    let model_load_micros = elapsed_micros(load_started);
    let labels: Vec<String> = LABELS.iter().map(|label| (*label).to_owned()).collect();

    let mut warmups = Vec::with_capacity(WARMUP_RUNS);
    for _ in 0..WARMUP_RUNS {
        warmups.push(run_pass(&mut engine, text, &regions, &labels)?);
    }
    let mut trials = Vec::with_capacity(MEASURED_RUNS);
    for _ in 0..MEASURED_RUNS {
        trials.push(run_pass(&mut engine, text, &regions, &labels)?);
    }

    let reference_fingerprint = &warmups[0].output_fingerprint_blake3;
    let deterministic = trials.iter().all(|trial| {
        trial.output_fingerprint_blake3 == *reference_fingerprint
            && trial.entity_count == warmups[0].entity_count
            && trial.invalid_source_spans == 0
            && trial.invalid_region_spans == 0
            && trial.invalid_labels == 0
            && trial.non_finite_scores == 0
    });
    let all_spans_valid = trials.iter().all(|trial| {
        trial.invalid_source_spans == 0
            && trial.invalid_region_spans == 0
            && trial.invalid_labels == 0
            && trial.non_finite_scores == 0
    });
    let mut times: Vec<u64> = trials.iter().map(|trial| trial.inference_micros).collect();
    times.sort_unstable();
    let median_micros = times[times.len() / 2];
    let executable_path = std::env::current_exe().context("locate running benchmark executable")?;
    let executable_bytes = fs::metadata(&executable_path)?.len();
    let executable_sha256 = hash_file(&executable_path)?;
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_ner_chapter_b05_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B05_CHAPTER_BOUNDED_GLINER",
        "status": if deterministic && all_spans_valid { "PASS" } else { "FAIL" },
        "claim_scope": "single-source chapter-bounded NER inference and source-coordinate integrity; exploratory labels only; no semantic-quality claim and no winner claim",
        "source": {
            "basename": source_path.file_name().and_then(|name| name.to_str()).unwrap_or("THE COMPLETE Enoch.txt"),
            "bytes": source_bytes.len(),
            "sha256": source_sha256,
            "source_text_persisted": false,
            "source_copy_created": false
        },
        "build": {
            "benchmark_source_sha256": benchmark_source_sha256,
            "parser_source_sha256": parser_source_sha256,
            "cargo_lock_sha256": cargo_lock_sha256,
            "executable_basename": executable_path.file_name().and_then(|name| name.to_str()),
            "executable_bytes": executable_bytes,
            "executable_sha256": executable_sha256
        },
        "model": {
            "revision": MODEL_REVISION,
            "gliner25_rs_revision": GLINER_RS_REVISION,
            "threads": threads,
            "precision": "fp32",
            "device": "cpu",
            "model_load_micros": model_load_micros,
            "model_asset_count": model_assets.len(),
            "model_asset_bytes": model_assets.iter().map(|asset| asset.bytes).sum::<u64>(),
            "model_asset_manifest_sha256": model_manifest_sha256,
            "onnxruntime": { "path": ort_path, "bytes": ort_bytes, "sha256": ort_sha256 }
        },
        "segmentation": {
            "parser": "independent Enoch book/chapter parser; matched reference and memchr scans",
            "books": structure.books.len(),
            "chapters": structure.chapters.len(),
            "inference_regions": regions.len(),
            "region_policy": "preamble and chapter bodies only; book/chapter headings excluded; GLiNER windows reset within each body",
            "source_model_words": source_words,
            "inferred_body_model_words": content_words,
            "excluded_header_model_words": excluded_header_words,
            "uncovered_body_words": content_words.saturating_sub(covered_words)
        },
        "inference": {
            "labels": LABELS,
            "chunk_words": CHUNK_WORDS,
            "overlap_words": OVERLAP_WORDS,
            "threshold": THRESHOLD,
            "window_count": window_count,
            "warmup_runs": warmups,
            "measured_runs": trials,
            "median_inference_micros": median_micros,
            "min_inference_micros": times[0],
            "max_inference_micros": times[times.len() - 1],
            "outputs_deterministic": deterministic,
            "all_source_spans_valid": all_spans_valid,
            "entity_text_persisted": false,
            "parsed_document_data_persisted": false,
            "inference_intermediates_persisted": false
        }
    });

    let parent = output_path
        .parent()
        .context("receipt has no parent directory")?;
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
        "{}: regions={} windows={} body_words={} entities={} median_us={} deterministic={} spans_valid={}",
        receipt["status"].as_str().unwrap_or("UNKNOWN"),
        regions.len(),
        window_count,
        content_words,
        warmups[0].entity_count,
        median_micros,
        deterministic,
        all_spans_valid
    );
    Ok(())
}

fn body_regions(text: &str, structure: &enoch_structure::Structure) -> Result<Vec<BodyRegion>> {
    let mut regions = Vec::with_capacity(structure.chapters.len() + 1);
    if structure.preamble_bytes > 0 {
        regions.push(BodyRegion {
            span: Span {
                start: 0,
                end: structure.preamble_bytes,
            },
            kind: RegionKind::Preamble,
            word_base: 0,
            word_count: 0,
        });
    }
    for chapter in &structure.chapters {
        ensure!(chapter.body_start < chapter.end, "chapter body is empty");
        regions.push(BodyRegion {
            span: Span {
                start: chapter.body_start,
                end: chapter.end,
            },
            kind: RegionKind::ChapterBody,
            word_base: 0,
            word_count: 0,
        });
    }
    let mut source_cursor = 0;
    let mut word_cursor = 0;
    for region in &mut regions {
        word_cursor += model_word_count(
            text.get(source_cursor..region.span.start)
                .context("excluded heading range is not a UTF-8 boundary")?,
        );
        region.word_base = word_cursor;
        let body = text
            .get(region.span.start..region.span.end)
            .context("body region is not a UTF-8 boundary")?;
        region.word_count = model_word_count(body);
        word_cursor += region.word_count;
        source_cursor = region.span.end;
    }
    word_cursor += model_word_count(
        text.get(source_cursor..)
            .context("trailing excluded heading range is not UTF-8")?,
    );
    ensure!(
        word_cursor == model_word_count(text),
        "source word offsets do not reconcile"
    );
    Ok(regions)
}

fn run_pass(
    engine: &mut FeatureEngine,
    text: &str,
    regions: &[BodyRegion],
    labels: &[String],
) -> Result<PassSummary> {
    let started = Instant::now();
    let mut mentions = Vec::new();
    for region in regions {
        let body = text
            .get(region.span.start..region.span.end)
            .context("body region is not a source-aligned UTF-8 span")?;
        let mut found = engine
            .extract_entities_long(body, labels, CHUNK_WORDS, OVERLAP_WORDS, THRESHOLD)
            .with_context(|| format!("run GLiNER in {:?} body region", region.kind))?;
        lift_region_offsets(&mut found, region.span.start, region.word_base);
        mentions.extend(found);
    }
    mentions.sort_by(|a, b| {
        a.char_start
            .cmp(&b.char_start)
            .then(a.char_end.cmp(&b.char_end))
            .then(a.field.cmp(&b.field))
    });
    let inference_micros = elapsed_micros(started);

    let allowed: BTreeSet<&str> = labels.iter().map(String::as_str).collect();
    let mut invalid_source_spans = 0;
    let mut invalid_region_spans = 0;
    let mut invalid_labels = 0;
    let mut non_finite_scores = 0;
    let mut counts_by_label = BTreeMap::new();
    let mut digest = blake3::Hasher::new();
    for mention in &mentions {
        if text.get(mention.char_start..mention.char_end) != Some(mention.text.as_str()) {
            invalid_source_spans += 1;
        }
        if !regions.iter().any(|region| {
            mention.char_start >= region.span.start && mention.char_end <= region.span.end
        }) {
            invalid_region_spans += 1;
        }
        if !allowed.contains(mention.field.as_str()) {
            invalid_labels += 1;
        }
        if !mention.score.is_finite() {
            non_finite_scores += 1;
        }
        *counts_by_label.entry(mention.field.clone()).or_insert(0) += 1;
        digest.update(&(mention.char_start as u64).to_le_bytes());
        digest.update(&(mention.char_end as u64).to_le_bytes());
        digest.update(&[region_tag_for_span(regions, mention)]);
        digest.update(&(mention.field.len() as u64).to_le_bytes());
        digest.update(mention.field.as_bytes());
        digest.update(&mention.score.to_bits().to_le_bytes());
        digest.update(&(mention.text.len() as u64).to_le_bytes());
        digest.update(mention.text.as_bytes());
    }
    Ok(PassSummary {
        inference_micros,
        entity_count: mentions.len(),
        invalid_source_spans,
        invalid_region_spans,
        invalid_labels,
        non_finite_scores,
        output_fingerprint_blake3: digest.finalize().to_hex().to_string(),
        counts_by_label,
    })
}

fn lift_region_offsets(mentions: &mut [RawMention], byte_base: usize, word_base: usize) {
    for mention in mentions {
        mention.char_start += byte_base;
        mention.char_end += byte_base;
        mention.word_start += word_base;
        mention.word_end += word_base;
    }
}

fn region_tag_for_span(regions: &[BodyRegion], mention: &RawMention) -> u8 {
    regions
        .iter()
        .find(|region| {
            mention.char_start >= region.span.start && mention.char_end <= region.span.end
        })
        .map_or(u8::MAX, |region| region.kind.tag())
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
                .context("model asset filename is not UTF-8")?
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
    fn body_regions_exclude_structural_headings_and_preserve_source_spans() {
        let source = "Preamble café\r\nBook 1: First\r\nChapter 1\r\nBody one.\r\nChapter 2\r\nBody two.\r\nBook 2: Second\r\nChapter 1\r\nBody three.";
        let structure = enoch_structure::parse_reference(source).unwrap();
        let regions = body_regions(source, &structure).unwrap();
        let bodies: Vec<&str> = regions
            .iter()
            .map(|region| &source[region.span.start..region.span.end])
            .collect();
        assert_eq!(bodies.len(), 4);
        assert_eq!(bodies[0], "Preamble café\r\n");
        assert_eq!(bodies[1], "Body one.\r\n");
        assert_eq!(bodies[2], "Body two.\r\n");
        assert_eq!(bodies[3], "Body three.");
        for region in &regions {
            assert_eq!(
                region.word_base,
                model_word_count(&source[..region.span.start])
            );
            assert_eq!(
                region.word_count,
                model_word_count(&source[region.span.start..region.span.end])
            );
        }
        assert!(regions.iter().all(|region| {
            source.is_char_boundary(region.span.start) && source.is_char_boundary(region.span.end)
        }));
    }

    #[test]
    fn lifted_offsets_refer_to_original_utf8_source_bytes() {
        let mut mention = RawMention {
            text: "café".to_owned(),
            field: "place".to_owned(),
            logit: 1.0,
            score: 0.75,
            char_start: 0,
            char_end: "café".len(),
            word_start: 0,
            word_end: 1,
            query_id: 0,
        };
        lift_region_offsets(std::slice::from_mut(&mut mention), 17, 9);
        assert_eq!((mention.char_start, mention.char_end), (17, 22));
        assert_eq!((mention.word_start, mention.word_end), (9, 10));
    }

    #[test]
    fn region_tag_is_deterministic_for_contained_mentions() {
        let regions = [BodyRegion {
            span: Span { start: 4, end: 20 },
            kind: RegionKind::ChapterBody,
            word_base: 0,
            word_count: 0,
        }];
        let mention = RawMention {
            text: "Noah".to_owned(),
            field: "person".to_owned(),
            logit: 1.0,
            score: 0.75,
            char_start: 10,
            char_end: 14,
            word_start: 1,
            word_end: 2,
            query_id: 0,
        };
        assert_eq!(
            region_tag_for_span(&regions, &mention),
            RegionKind::ChapterBody.tag()
        );
    }
}
