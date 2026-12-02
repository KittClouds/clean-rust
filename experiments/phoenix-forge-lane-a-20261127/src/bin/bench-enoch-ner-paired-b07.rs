use anyhow::{bail, ensure, Context, Result};
use phoenix_gliner25::{
    chunk::{chapter_windows, model_word_count},
    features::FeatureEngine,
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
const PAIRS: usize = 3;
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
    word_base: usize,
}

#[derive(Serialize)]
struct RunSummary {
    arm: &'static str,
    elapsed_micros: u64,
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
        bail!("usage: bench-enoch-ner-paired-b07 SOURCE MODEL_ROOT ORT_DLL OUTPUT_JSON THREADS");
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
        threads == 8,
        "paired diagnostic is frozen at the qualified 8-thread setting"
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

    let source = fs::read(source_path)?;
    ensure!(source.len() == SOURCE_BYTES, "source byte count changed");
    let source_sha256 = hex(&Sha256::digest(&source));
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let text = std::str::from_utf8(&source).context("source is not valid UTF-8")?;
    let structure = enoch_structure::parse_reference(text)?;
    ensure!(
        structure == enoch_structure::parse_memchr(text)?,
        "independent Enoch parsers disagree"
    );
    ensure!(
        structure.books.len() == 5 && structure.chapters.len() == 25,
        "Enoch structure changed"
    );
    enoch_structure::validate_structure(text, &structure)?;

    let flat = [Span {
        start: 0,
        end: text.len(),
        word_base: 0,
    }];
    let mut chapter_bodies = Vec::with_capacity(structure.chapters.len() + 1);
    if structure.preamble_bytes > 0 {
        chapter_bodies.push(Span {
            start: 0,
            end: structure.preamble_bytes,
            word_base: 0,
        });
    }
    chapter_bodies.extend(structure.chapters.iter().map(|chapter| Span {
        start: chapter.body_start,
        end: chapter.end,
        word_base: model_word_count(&text[..chapter.body_start]),
    }));
    let source_words = model_word_count(text);
    let body_words: usize = chapter_bodies
        .iter()
        .map(|span| model_word_count(&text[span.start..span.end]))
        .sum();
    ensure!(
        body_words <= source_words,
        "body-word count exceeds source-word count"
    );
    let flat_windows = window_count(text, &flat)?;
    let chapter_windows_count = chapter_bodies
        .iter()
        .map(|span| window_count(text, std::slice::from_ref(span)))
        .collect::<Result<Vec<_>>>()?
        .into_iter()
        .sum::<usize>();
    let manifest_assets = hash_model_assets(model_root)?;
    ensure!(
        !manifest_assets.is_empty(),
        "no pinned GLiNER model assets found"
    );
    let model_manifest_sha256 = hash_asset_manifest(&manifest_assets);
    let ort_bytes = fs::metadata(ort_path)?.len();
    let ort_sha256 = hash_file(ort_path)?;
    let benchmark_source = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("bin")
        .join("bench-enoch-ner-paired-b07.rs");
    let parser_source = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("enoch_structure.rs");
    let benchmark_source_sha256 = hash_file(&benchmark_source)?;
    let parser_source_sha256 = hash_file(&parser_source)?;
    let cargo_lock_sha256 =
        hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock"))?;

    gliner25_rs::init("phoenix-forge-enoch-b07-paired");
    let load_started = Instant::now();
    let mut engine =
        FeatureEngine::new(model_root, threads).context("load pinned GLiNER engine")?;
    let model_load_micros = elapsed_micros(load_started);
    let labels: Vec<String> = LABELS.iter().map(|label| (*label).to_owned()).collect();

    // Warm each strategy so lazily loaded ONNX buckets are not charged only to
    // the first measured arm. Measurements alternate order to reduce drift.
    let flat_warmup = run_arm(&mut engine, text, &flat, &labels, "whole_source")?;
    let chapter_warmup = run_arm(
        &mut engine,
        text,
        &chapter_bodies,
        &labels,
        "chapter_bodies",
    )?;
    let mut whole_source_runs = Vec::with_capacity(PAIRS);
    let mut chapter_body_runs = Vec::with_capacity(PAIRS);
    let mut execution_order = Vec::with_capacity(PAIRS * 2);
    for pair in 0..PAIRS {
        if pair % 2 == 0 {
            whole_source_runs.push(run_arm(&mut engine, text, &flat, &labels, "whole_source")?);
            execution_order.push("whole_source");
            chapter_body_runs.push(run_arm(
                &mut engine,
                text,
                &chapter_bodies,
                &labels,
                "chapter_bodies",
            )?);
            execution_order.push("chapter_bodies");
        } else {
            chapter_body_runs.push(run_arm(
                &mut engine,
                text,
                &chapter_bodies,
                &labels,
                "chapter_bodies",
            )?);
            execution_order.push("chapter_bodies");
            whole_source_runs.push(run_arm(&mut engine, text, &flat, &labels, "whole_source")?);
            execution_order.push("whole_source");
        }
    }
    let deterministic = is_stable(&flat_warmup, &whole_source_runs)
        && is_stable(&chapter_warmup, &chapter_body_runs);
    let all_valid = std::iter::once(&flat_warmup)
        .chain(std::iter::once(&chapter_warmup))
        .chain(whole_source_runs.iter())
        .chain(chapter_body_runs.iter())
        .all(|run| {
            run.invalid_source_spans == 0
                && run.invalid_region_spans == 0
                && run.invalid_labels == 0
                && run.non_finite_scores == 0
        });
    let paired_speedups: Vec<f64> = (0..PAIRS)
        .map(|index| {
            1.0 - chapter_body_runs[index].elapsed_micros as f64
                / whole_source_runs[index].elapsed_micros as f64
        })
        .collect();
    let executable = std::env::current_exe()?;
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_ner_paired_b07_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B07_PAIRED_NER_SEGMENTATION_DIAGNOSTIC",
        "status": if deterministic && all_valid { "PASS" } else { "FAIL" },
        "claim_scope": "same-process alternating timing diagnostic for two different segmentation contracts; not a semantic-quality comparison or candidate winner qualification",
        "source": { "basename": source_path.file_name().and_then(|name| name.to_str()), "bytes": source.len(), "sha256": source_sha256, "source_text_persisted": false },
        "build": {
            "benchmark_source_sha256": benchmark_source_sha256,
            "parser_source_sha256": parser_source_sha256,
            "cargo_lock_sha256": cargo_lock_sha256,
            "executable_basename": executable.file_name().and_then(|name| name.to_str()),
            "executable_bytes": fs::metadata(&executable)?.len(),
            "executable_sha256": hash_file(&executable)?,
            "model_asset_manifest_sha256": model_manifest_sha256
        },
        "model": {
            "revision": MODEL_REVISION,
            "gliner25_rs_revision": GLINER_RS_REVISION,
            "threads": threads,
            "precision": "fp32",
            "device": "cpu",
            "model_load_micros": model_load_micros,
            "model_asset_count": manifest_assets.len(),
            "model_asset_bytes": manifest_assets.iter().map(|asset| asset.bytes).sum::<u64>(),
            "onnxruntime": { "bytes": ort_bytes, "sha256": ort_sha256 }
        },
        "protocol": {
            "warmups_per_arm": 1,
            "measured_pairs": PAIRS,
            "execution_order": execution_order,
            "chunk_words": CHUNK_WORDS,
            "overlap_words": OVERLAP_WORDS,
            "threshold": THRESHOLD,
            "labels": LABELS,
            "flat_window_count": flat_windows,
            "chapter_body_window_count": chapter_windows_count,
            "source_words": source_words,
            "chapter_body_words": body_words,
            "excluded_heading_words": source_words - body_words
        },
        "whole_source_arm": { "warmup": flat_warmup, "runs": whole_source_runs },
        "chapter_body_arm": { "warmup": chapter_warmup, "runs": chapter_body_runs },
        "paired_speedup_fractions": paired_speedups,
        "outputs_deterministic_within_each_arm": deterministic,
        "all_returned_spans_valid": all_valid,
        "source_text_persisted": false,
        "parsed_document_data_persisted": false,
        "entity_text_persisted": false
    });
    let output_parent = output_path
        .parent()
        .context("receipt has no parent directory")?;
    fs::create_dir_all(output_parent)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output_path)?;
    serde_json::to_writer_pretty(&mut output, &receipt)?;
    output.write_all(b"\n")?;
    output.flush()?;
    println!(
        "{}: flat_windows={} chapter_windows={} flat_median_us={} chapter_median_us={} deterministic={} valid={}",
        receipt["status"].as_str().unwrap_or("UNKNOWN"),
        flat_windows,
        chapter_windows_count,
        median(&whole_source_runs),
        median(&chapter_body_runs),
        deterministic,
        all_valid
    );
    Ok(())
}

fn window_count(text: &str, regions: &[Span]) -> Result<usize> {
    let mut count = 0;
    for span in regions {
        let region = text
            .get(span.start..span.end)
            .context("invalid UTF-8 region")?;
        let words = model_word_count(region);
        let windows = chapter_windows(region, CHUNK_WORDS, OVERLAP_WORDS);
        for window in &windows {
            ensure!(
                window.word_start < window.word_end,
                "empty inference window"
            );
            ensure!(
                window.word_end as usize <= words,
                "window exceeds region words"
            );
            ensure!(
                region.is_char_boundary(window.byte_start)
                    && region.is_char_boundary(window.byte_end),
                "window is not UTF-8 aligned"
            );
        }
        count += windows.len();
    }
    Ok(count)
}

fn run_arm(
    engine: &mut FeatureEngine,
    text: &str,
    regions: &[Span],
    labels: &[String],
    arm: &'static str,
) -> Result<RunSummary> {
    let started = Instant::now();
    let mut mentions = Vec::new();
    for span in regions {
        let content = text
            .get(span.start..span.end)
            .context("invalid UTF-8 source region")?;
        let mut extracted = engine
            .extract_entities_long(content, labels, CHUNK_WORDS, OVERLAP_WORDS, THRESHOLD)
            .with_context(|| format!("run GLiNER arm {arm}"))?;
        for mention in &mut extracted {
            mention.char_start += span.start;
            mention.char_end += span.start;
            mention.word_start += span.word_base;
            mention.word_end += span.word_base;
        }
        mentions.extend(extracted);
    }
    mentions.sort_by(|a, b| {
        a.char_start
            .cmp(&b.char_start)
            .then(a.char_end.cmp(&b.char_end))
            .then(a.field.cmp(&b.field))
    });
    let elapsed_micros = started.elapsed().as_micros().min(u64::MAX as u128) as u64;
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
        if !regions
            .iter()
            .any(|span| mention.char_start >= span.start && mention.char_end <= span.end)
        {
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
        digest.update(&(mention.field.len() as u64).to_le_bytes());
        digest.update(mention.field.as_bytes());
        digest.update(&mention.score.to_bits().to_le_bytes());
        digest.update(&(mention.text.len() as u64).to_le_bytes());
        digest.update(mention.text.as_bytes());
    }
    Ok(RunSummary {
        arm,
        elapsed_micros,
        entity_count: mentions.len(),
        invalid_source_spans,
        invalid_region_spans,
        invalid_labels,
        non_finite_scores,
        output_fingerprint_blake3: digest.finalize().to_hex().to_string(),
        counts_by_label,
    })
}

fn is_stable(warmup: &RunSummary, runs: &[RunSummary]) -> bool {
    runs.iter().all(|run| {
        run.entity_count == warmup.entity_count
            && run.output_fingerprint_blake3 == warmup.output_fingerprint_blake3
    })
}

fn median(runs: &[RunSummary]) -> u64 {
    let mut times: Vec<u64> = runs.iter().map(|run| run.elapsed_micros).collect();
    times.sort_unstable();
    times[times.len() / 2]
}

struct AssetHash {
    name: String,
    bytes: u64,
    sha256: String,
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
    fn body_word_bases_retain_original_source_coordinates() {
        let text = "Preface words.\nBook 1: Alpha\nChapter 1\nFirst body.\nBook 2: Beta\nChapter 1\nSecond body.";
        let structure = enoch_structure::parse_reference(text).unwrap();
        let second = &structure.chapters[1];
        let span = Span {
            start: second.body_start,
            end: second.end,
            word_base: model_word_count(&text[..second.body_start]),
        };
        assert_eq!(span.word_base, model_word_count(&text[..span.start]));
        assert_eq!(&text[span.start..span.end], "Second body.");
    }
}
