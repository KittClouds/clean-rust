use anyhow::{bail, ensure, Context, Result};
use phoenix_gliner25::{
    chunk::{chapter_windows, model_word_count},
    features::FeatureEngine,
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs::{self, File, OpenOptions},
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
    time::Instant,
};

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const MODEL_REVISION: &str = "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0";
const GLINER_RS_REVISION: &str = "a639bad1ee744a7884deea2bd01512fddd886b8d";
const DEFAULT_CHUNK_WORDS: usize = 384;
const DEFAULT_OVERLAP_WORDS: usize = 64;
const THRESHOLD: f32 = 0.5;
const MEASURED_TRIALS: usize = 3;

// Frozen exploratory schema. It is a performance/coordinate baseline, not a
// gold annotation and does not support an entity-quality claim.
const LABELS: &[&str] = &[
    "person",
    "place",
    "people group",
    "deity",
    "angel",
    "religious text",
    "event",
];

#[derive(Serialize)]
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
    invalid_labels: usize,
    non_finite_scores: usize,
    output_fingerprint_blake3: String,
    counts_by_label: BTreeMap<String, usize>,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() != 5 {
        bail!("usage: bench-enoch-ner-baseline SOURCE MODEL_ROOT ORT_DLL OUTPUT_JSON THREADS");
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
    let chunk_words = DEFAULT_CHUNK_WORDS;
    let overlap_words = DEFAULT_OVERLAP_WORDS;

    ensure!(source_path.is_file(), "source file is missing");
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

    let windows = chapter_windows(text, chunk_words, overlap_words);
    let word_count = model_word_count(text);
    ensure!(!windows.is_empty(), "source produced no inference windows");
    let mut coverage = vec![0_u8; word_count];
    for window in &windows {
        ensure!(
            window.word_end as usize <= word_count,
            "window exceeds source words"
        );
        ensure!(
            text.is_char_boundary(window.byte_start) && text.is_char_boundary(window.byte_end),
            "window boundary is not a UTF-8 boundary"
        );
        for count in &mut coverage[window.word_start as usize..window.word_end as usize] {
            *count = count.saturating_add(1);
        }
    }
    let uncovered_words = coverage.iter().filter(|&&count| count == 0).count();
    ensure!(uncovered_words == 0, "inference windows omit source words");
    let chunker_region_count = windows
        .iter()
        .map(|window| window.chapter)
        .collect::<std::collections::BTreeSet<_>>()
        .len();

    // Mirror the sealed worker's asset allowlist and fingerprint all files the
    // decoder could load, but persist hashes only (never parsed source or spans).
    let model_assets = hash_model_assets(model_root)?;
    ensure!(
        !model_assets.is_empty(),
        "no sealed GLiNER assets were found"
    );
    let ort_bytes = fs::metadata(ort_path)?.len();
    let ort_sha256 = hash_file(ort_path)?;

    gliner25_rs::init("phoenix-forge-enoch-b02");
    let load_started = Instant::now();
    let mut engine =
        FeatureEngine::new(model_root, threads).context("load pinned GLiNER engine")?;
    let model_load_micros = elapsed_micros(load_started);
    let labels: Vec<String> = LABELS.iter().map(|label| (*label).to_owned()).collect();

    let warmup = run_pass(&mut engine, text, &labels, chunk_words, overlap_words)?;
    let mut trials = Vec::with_capacity(MEASURED_TRIALS);
    for _ in 0..MEASURED_TRIALS {
        trials.push(run_pass(
            &mut engine,
            text,
            &labels,
            chunk_words,
            overlap_words,
        )?);
    }

    let deterministic = trials.iter().all(|trial| {
        trial.output_fingerprint_blake3 == warmup.output_fingerprint_blake3
            && trial.entity_count == warmup.entity_count
            && trial.invalid_source_spans == 0
            && trial.invalid_labels == 0
            && trial.non_finite_scores == 0
    });
    let all_spans_valid = trials.iter().all(|trial| {
        trial.invalid_source_spans == 0 && trial.invalid_labels == 0 && trial.non_finite_scores == 0
    });
    let mut times: Vec<u64> = trials.iter().map(|trial| trial.inference_micros).collect();
    times.sort_unstable();
    let median_micros = times[times.len() / 2];

    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_ner_baseline_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B02_GLINER_BASELINE",
        "status": if deterministic && all_spans_valid { "PASS" } else { "FAIL" },
        "claim_scope": "single-source exploratory inference and source-coordinate integrity; no semantic-quality claim",
        "source": {
            "basename": source_path.file_name().and_then(|name| name.to_str()).unwrap_or("THE COMPLETE Enoch.txt"),
            "bytes": source_bytes.len(),
            "sha256": source_sha256,
            "source_text_persisted": false,
            "source_copy_created": false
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
            "model_asset_manifest_sha256": hash_asset_manifest(&model_assets),
            "model_assets": model_assets,
            "onnxruntime": { "path": ort_path, "bytes": ort_bytes, "sha256": ort_sha256 }
        },
        "inference": {
            "labels": LABELS,
            "chunk_words": chunk_words,
            "overlap_words": overlap_words,
            "threshold": THRESHOLD,
            "window_count": windows.len(),
            "chunker_regions": chunker_region_count,
            "source_word_count": word_count,
            "uncovered_source_words": uncovered_words,
            "warmup": warmup,
            "measured_trials": trials,
            "median_inference_micros": median_micros,
            "min_inference_micros": times[0],
            "max_inference_micros": times[times.len() - 1],
            "outputs_deterministic": deterministic,
            "all_source_spans_valid": all_spans_valid,
            "extracted_text_persisted": false,
            "parsed_document_data_persisted": false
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
        "{}: windows={} entities={} median_us={} deterministic={} spans_valid={}",
        receipt["status"].as_str().unwrap_or("UNKNOWN"),
        windows.len(),
        warmup.entity_count,
        median_micros,
        deterministic,
        all_spans_valid
    );
    Ok(())
}

fn run_pass(
    engine: &mut FeatureEngine,
    text: &str,
    labels: &[String],
    chunk_words: usize,
    overlap_words: usize,
) -> Result<PassSummary> {
    let started = Instant::now();
    let mentions = engine
        .extract_entities_long(text, labels, chunk_words, overlap_words, THRESHOLD)
        .context("run full Enoch inference")?;
    let inference_micros = elapsed_micros(started);

    let allowed: std::collections::BTreeSet<&str> = labels.iter().map(String::as_str).collect();
    let mut invalid_source_spans = 0;
    let mut invalid_labels = 0;
    let mut non_finite_scores = 0;
    let mut counts_by_label = BTreeMap::new();
    let mut digest = blake3::Hasher::new();
    for mention in &mentions {
        let span = text.get(mention.char_start..mention.char_end);
        if span != Some(mention.text.as_str()) {
            invalid_source_spans += 1;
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
        invalid_labels,
        non_finite_scores,
        output_fingerprint_blake3: digest.finalize().to_hex().to_string(),
        counts_by_label,
    })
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
            let bytes = fs::metadata(&path)?.len();
            Ok(AssetHash {
                name,
                bytes,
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
