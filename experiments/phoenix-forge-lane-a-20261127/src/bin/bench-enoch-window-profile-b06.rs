use anyhow::{ensure, Context, Result};
use phoenix_gliner25::chunk::{chapter_windows, model_word_count, Chunk};
use serde::{Deserialize, Serialize};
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

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const CHUNK_WORDS: usize = 384;
const OVERLAP_WORDS: usize = 64;

#[derive(Deserialize)]
struct ModelManifest {
    length_buckets: Vec<usize>,
}

#[derive(Clone, Copy)]
struct Span {
    start: usize,
    end: usize,
}

#[derive(Serialize)]
struct WindowProfile {
    window_count: usize,
    logical_region_count: usize,
    content_words: usize,
    uncovered_words: usize,
    windows_with_synthetic_period: usize,
    words_by_window_size: BTreeMap<String, usize>,
    count_by_model_bucket: BTreeMap<String, usize>,
    total_model_bucket_slots: usize,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    ensure!(
        args.len() == 3,
        "usage: bench-enoch-window-profile-b06 SOURCE MODEL_MANIFEST OUTPUT_JSON"
    );
    let source_path = &args[0];
    let manifest_path = &args[1];
    let output_path = &args[2];
    let source = fs::read(source_path).context("read selected Enoch source")?;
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

    let model_bytes = fs::read(manifest_path).context("read pinned GLiNER manifest")?;
    let model_manifest_sha256 = hex(&Sha256::digest(&model_bytes));
    let mut manifest: ModelManifest = serde_json::from_slice(&model_bytes)?;
    manifest.length_buckets.sort_unstable();
    manifest.length_buckets.dedup();
    ensure!(
        !manifest.length_buckets.is_empty(),
        "model manifest has no length buckets"
    );

    let all_source = [Span {
        start: 0,
        end: text.len(),
    }];
    let started = Instant::now();
    let baseline = profile(text, &all_source, &manifest.length_buckets)?;
    let mut body_regions = Vec::with_capacity(structure.chapters.len() + 1);
    if structure.preamble_bytes > 0 {
        body_regions.push(Span {
            start: 0,
            end: structure.preamble_bytes,
        });
    }
    body_regions.extend(structure.chapters.iter().map(|chapter| Span {
        start: chapter.body_start,
        end: chapter.end,
    }));
    let candidate = profile(text, &body_regions, &manifest.length_buckets)?;
    let profile_elapsed_micros = started.elapsed().as_micros() as u64;
    let benchmark_source = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("bin")
        .join("bench-enoch-window-profile-b06.rs");
    let benchmark_source_sha256 = hash_file(&benchmark_source)?;
    let parser_source = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("enoch_structure.rs");
    let parser_source_sha256 = hash_file(&parser_source)?;
    let cargo_lock_sha256 =
        hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock"))?;
    let executable = std::env::current_exe()?;
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_window_profile_b06_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B06_GLINER_WINDOW_BUCKET_DIAGNOSTIC",
        "status": "PASS",
        "claim_scope": "metadata-only model input-shape diagnostic; no inference, performance, or semantic-quality claim",
        "source": { "basename": source_path.file_name().and_then(|name| name.to_str()), "bytes": source.len(), "sha256": source_sha256, "source_text_persisted": false },
        "build": {
            "benchmark_source_sha256": benchmark_source_sha256,
            "parser_source_sha256": parser_source_sha256,
            "cargo_lock_sha256": cargo_lock_sha256,
            "executable_sha256": hash_file(&executable)?,
            "model_manifest_sha256": model_manifest_sha256
        },
        "config": { "chunk_words": CHUNK_WORDS, "overlap_words": OVERLAP_WORDS, "terminal_punctuation_matches_feature_engine": true, "length_buckets": manifest.length_buckets },
        "whole_source_baseline": baseline,
        "chapter_body_candidate": candidate,
        "diagnostic_elapsed_micros": profile_elapsed_micros,
        "source_text_persisted": false,
        "parsed_document_data_persisted": false
    });
    let parent = output_path
        .parent()
        .context("receipt has no parent directory")?;
    fs::create_dir_all(parent)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output_path)?;
    serde_json::to_writer_pretty(&mut output, &receipt)?;
    output.write_all(b"\n")?;
    output.flush()?;
    println!(
        "PASS: baseline_windows={} candidate_windows={} baseline_bucket_slots={} candidate_bucket_slots={} diagnostic_us={}",
        receipt["whole_source_baseline"]["window_count"],
        receipt["chapter_body_candidate"]["window_count"],
        receipt["whole_source_baseline"]["total_model_bucket_slots"],
        receipt["chapter_body_candidate"]["total_model_bucket_slots"],
        profile_elapsed_micros
    );
    Ok(())
}

fn profile(text: &str, regions: &[Span], buckets: &[usize]) -> Result<WindowProfile> {
    let mut windows_by_size = BTreeMap::new();
    let mut count_by_bucket = BTreeMap::new();
    let mut window_count = 0usize;
    let mut windows_with_synthetic_period = 0usize;
    let mut total_model_bucket_slots = 0usize;
    let mut content_words = 0usize;
    let mut uncovered_words = 0usize;
    for region in regions {
        ensure!(region.start < region.end, "empty source region");
        let region_text = text
            .get(region.start..region.end)
            .context("invalid UTF-8 region")?;
        let words = model_word_count(region_text);
        content_words += words;
        let mut covered = vec![false; words];
        let windows = chapter_windows(region_text, CHUNK_WORDS, OVERLAP_WORDS);
        for window in &windows {
            validate_window(region_text, *window, words)?;
            for bit in &mut covered[window.word_start as usize..window.word_end as usize] {
                *bit = true;
            }
            let window_text = window.text(region_text);
            let caller_words = model_word_count(window_text);
            let needs_period = !window_text.ends_with(['.', '!', '?']);
            let model_text = if needs_period {
                format!("{window_text}.")
            } else {
                window_text.to_owned()
            };
            let model_words = model_word_count(&model_text);
            let bucket = buckets
                .iter()
                .copied()
                .find(|&value| value >= model_words)
                .with_context(|| {
                    format!("window of {model_words} model words exceeds known buckets")
                })?;
            *windows_by_size.entry(caller_words.to_string()).or_insert(0) += 1;
            *count_by_bucket.entry(bucket.to_string()).or_insert(0) += 1;
            total_model_bucket_slots += bucket;
            windows_with_synthetic_period += usize::from(needs_period);
            window_count += 1;
        }
        uncovered_words += covered.iter().filter(|&&covered| !covered).count();
    }
    Ok(WindowProfile {
        window_count,
        logical_region_count: regions.len(),
        content_words,
        uncovered_words,
        windows_with_synthetic_period,
        words_by_window_size: windows_by_size,
        count_by_model_bucket: count_by_bucket,
        total_model_bucket_slots,
    })
}

fn validate_window(text: &str, window: Chunk, word_count: usize) -> Result<()> {
    ensure!(
        window.word_start < window.word_end,
        "empty chunk word range"
    );
    ensure!(
        window.word_end as usize <= word_count,
        "chunk word range exceeds region"
    );
    ensure!(
        window.byte_start < window.byte_end && window.byte_end <= text.len(),
        "chunk byte range exceeds region"
    );
    ensure!(
        text.is_char_boundary(window.byte_start) && text.is_char_boundary(window.byte_end),
        "chunk is not UTF-8 aligned"
    );
    Ok(())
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
    fn synthetic_terminal_period_uses_the_same_bucket_logic_as_trace() {
        let text = (0..384)
            .map(|i| format!("word{i}"))
            .collect::<Vec<_>>()
            .join(" ");
        let profile = profile(
            &text,
            &[Span {
                start: 0,
                end: text.len(),
            }],
            &[64, 128, 256, 320, 384, 448],
        )
        .unwrap();
        assert_eq!(profile.window_count, 1);
        assert_eq!(profile.windows_with_synthetic_period, 1);
        assert_eq!(profile.count_by_model_bucket.get("448"), Some(&1));
        assert_eq!(profile.uncovered_words, 0);
    }
}
